import 'dart:async';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history_view.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_overlay.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The conversation list: the root screen of an assistant that keeps one
/// persistent conversation history. Server pages (newest first) with pull
/// to refresh and infinite scroll; "New conversation" and "Call" are always
/// one tap away. Navigation stays with the host through the callbacks.
///
/// Rows are grouped by their last activity (today, yesterday, this week,
/// earlier). Each row shows an icon for what the chat was about, its
/// title, the last line and who said it, the time, and, when the server
/// sends them, a status pill and an unread count.
class NexaConversationListPage extends StatefulWidget {
  const NexaConversationListPage({
    required this.history,
    required this.onNew,
    required this.onOpen,
    this.onCall,
    this.onOpenSettings,
    this.onDeleted,
    this.lastMessageOf,
    this.assistantName,
    this.title,
    this.actions = const [],
    super.key,
  });

  /// Extra header actions of the host (e.g. its notifications bell).
  final List<Widget> actions;

  final NexaHistoryController history;

  /// Starts a new conversation (the host opens its chat).
  final VoidCallback onNew;

  /// Starts a call; null hides the Call actions.
  final VoidCallback? onCall;

  /// Opens [entry] (the host resumes it and shows the chat).
  final void Function(NexaHistoryEntry entry) onOpen;

  final VoidCallback? onOpenSettings;

  /// Called after the user deleted [entry] (the host leaves that
  /// conversation if it is the open one).
  final Future<void> Function(NexaHistoryEntry entry)? onDeleted;

  /// The last message of a conversation kept on this device, for the
  /// row's last line (null: not known here).
  final NexaHistoryMessage? Function(String conversationId)? lastMessageOf;

  /// The assistant's name before its last lines ("AMEER: …"); null: the
  /// generic name.
  final String? assistantName;

  final Widget? title;

  @override
  State<NexaConversationListPage> createState() =>
      _NexaConversationListPageState();
}

/// The last line of a row and who said it.
typedef _Preview = ({bool fromUser, String text});

enum _Group { today, yesterday, thisWeek, earlier }

/// The kind filter chips (shown only when some row has a kind).
enum _Filter { all, orders, bookings, calls }

class _NexaConversationListPageState extends State<NexaConversationListPage> {
  final _scroll = ScrollController();
  final _search = TextEditingController();
  String _query = '';
  _Filter _filter = _Filter.all;

  /// Rows deleted while their Undo is still offered: hidden here, deleted
  /// for real when the SnackBar closes without Undo.
  final Set<String> _pendingDelete = {};

  /// The rows of [_pendingDelete] whose deletion has not started yet (each
  /// starts once: when its SnackBar closes or when the page goes).
  final Map<String, NexaHistoryEntry> _awaitingUndo = {};
  ScaffoldMessengerState? _messenger;

  @override
  void initState() {
    super.initState();
    unawaited(widget.history.refresh());
    _scroll.addListener(() {
      if (_scroll.position.extentAfter < 300) {
        unawaited(widget.history.loadMore());
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _messenger = ScaffoldMessenger.maybeOf(context);
    final above = ModalRoute.of(context)?.secondaryAnimation;
    if (above != _above) {
      _above?.removeStatusListener(_onAbove);
      _above = above?..addStatusListener(_onAbove);
    }
  }

  /// The route above this page (a chat) animates on top of it.
  Animation<double>? _above;

  /// Back from a chat: the list shows what changed there (a new chat, its
  /// last line, its time).
  void _onAbove(AnimationStatus status) {
    if (status == AnimationStatus.dismissed && mounted) {
      unawaited(widget.history.refresh());
    }
  }

  @override
  void dispose() {
    _above?.removeStatusListener(_onAbove);
    // A pending deletion goes through now: its Undo leaves with the page.
    if (_awaitingUndo.isNotEmpty) {
      for (final e in _awaitingUndo.values.toList()) {
        unawaited(_commitDelete(e, null));
      }
      // Its Undo can no longer help: it goes after this frame (not while
      // the tree is torn down), if the messenger is still there.
      if (_messenger case final m?) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (m.mounted) m.hideCurrentSnackBar();
        });
      }
    }
    _scroll.dispose();
    _search.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------- deletion

  /// Asks once, hides the row and offers Undo. The deletion (device, then
  /// server) runs when the SnackBar closes without Undo; the list then
  /// reloads, so a row the server did not delete comes back.
  Future<void> _delete(NexaHistoryEntry entry) async {
    final h = widget.history;
    if (h.deletionBlock(NexaDeletionScope.conversation, conversation: entry) !=
        null) {
      // A live call owns it: the deletion sheet says why.
      await showNexaDeletionFlow(
        context,
        h,
        NexaDeletionScope.conversation,
        conversation: entry,
        deleteLocalMedia: () async => 0,
      );
      return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => nexaScoped(context, const _DeleteDialog()),
    );
    if (confirmed != true || !mounted) return;
    final messenger = _messenger;
    // One Undo at a time: an earlier pending deletion goes through first.
    messenger?.hideCurrentSnackBar();
    setState(() => _pendingDelete.add(entry.id));
    _awaitingUndo[entry.id] = entry;
    final l10n = NexaLocalizations.of(context);
    if (messenger == null) {
      unawaited(_commitDelete(entry, null));
      return;
    }
    final closed = messenger
        .showSnackBar(
          SnackBar(
            key: Key('nexa_list_deleted_${entry.id}'),
            content: Text(l10n.chatsDeleted),
            behavior: SnackBarBehavior.floating,
            persist: false,
            action: SnackBarAction(
              key: const Key('nexa_list_undo'),
              label: l10n.chatsUndo,
              onPressed: () {},
            ),
          ),
        )
        .closed;
    final reason = await closed;
    if (reason == SnackBarClosedReason.action) {
      if (_awaitingUndo.remove(entry.id) == null) return;
      _pendingDelete.remove(entry.id);
      if (mounted) setState(() {});
      return;
    }
    await _commitDelete(entry, messenger, l10n: l10n);
  }

  Future<void> _commitDelete(
    NexaHistoryEntry entry,
    ScaffoldMessengerState? messenger, {
    NexaLocalizations? l10n,
  }) async {
    // Once per row (the SnackBar closing and the page going both ask).
    if (_awaitingUndo.remove(entry.id) == null) return;
    // Kept before the await: the page may be gone when the deletion ends.
    final h = widget.history;
    final onDeleted = widget.onDeleted;
    NexaDeletionOutcome? outcome;
    try {
      outcome = await h.delete(
        NexaDeletionScope.conversation,
        conversation: entry,
      );
    } on Object {
      outcome = null;
    }
    final ran = outcome != null && outcome.blocked == null;
    if (ran) await onDeleted?.call(entry);
    _pendingDelete.remove(entry.id);
    if (mounted) setState(() {});
    final failed =
        outcome == null ||
        outcome.blocked != null ||
        (outcome.serverAvailable && !outcome.serverConfirmed);
    if (failed && l10n != null) {
      messenger?.showSnackBar(
        SnackBar(
          key: const Key('nexa_list_delete_failed'),
          content: Text(
            outcome?.blocked != null
                ? l10n.callBlocksDeleteConversation
                : l10n.deletionServerFailed,
          ),
          behavior: SnackBarBehavior.floating,
        ),
      );
    }
    if (ran && mounted) {
      try {
        await h.refresh();
      } on Object {
        // The list shows its own error state.
      }
    }
  }

  // --------------------------------------------------------------- rename

  Future<void> _rename(NexaHistoryEntry e) async {
    final title = await showDialog<String>(
      context: context,
      builder: (_) =>
          nexaScoped(context, _RenameDialog(initial: e.displayTitle ?? '')),
    );
    if (title == null || title.trim().isEmpty) return;
    await widget.history.rename(e, title.trim());
  }

  // ---------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final h = widget.history;
    // The floating call control sits over the bottom of every route: the
    // "new conversation" button and the last rows stay above it.
    final callControl = StarSphereCallControlInsets.of(context).bottom;
    final lift = callControl > 0
        ? (callControl - MediaQuery.viewPaddingOf(context).bottom).clamp(
            0.0,
            double.infinity,
          )
        : 0.0;
    return Scaffold(
      appBar: AppBar(
        titleSpacing: 20,
        titleTextStyle: TextStyle(
          fontSize: 24,
          fontWeight: FontWeight.w800,
          color: skin.ink,
        ),
        title: widget.title ?? Text(l10n.listTitle),
        actions: [
          ...widget.actions,
          if (widget.onCall != null)
            IconButton(
              key: const Key('nexa_list_call'),
              tooltip: l10n.assistantLiveVoice,
              onPressed: widget.onCall,
              icon: const Icon(Icons.graphic_eq_rounded),
            ),
          if (widget.onOpenSettings != null)
            IconButton(
              key: const Key('nexa_list_settings'),
              tooltip: l10n.assistantSettings,
              onPressed: widget.onOpenSettings,
              icon: const Icon(Icons.settings_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: lift),
        child: FloatingActionButton.extended(
          key: const Key('nexa_list_new'),
          heroTag: null, // an extended FAB overflows while hero-flying
          tooltip: l10n.assistantNewConversation,
          onPressed: widget.onNew,
          icon: const Icon(Icons.edit_outlined),
          label: Text(l10n.assistantNewConversation),
        ),
      ),
      body: ListenableBuilder(
        listenable: h,
        builder: (context, _) {
          // A conversation with no messages and no title is what a failed call
          // start leaves behind; it is not worth a row.
          final entries = [
            for (final e in h.entries)
              if ((e.count > 0 || (e.title?.trim().isNotEmpty ?? false)) &&
                  !_pendingDelete.contains(e.id))
                e,
          ];
          if (entries.isEmpty && h.error != null) {
            return StarSphereEmptyState(
              key: const Key('nexa_list_error'),
              icon: Icons.cloud_off_outlined,
              title: l10n.historyLoadFailed,
              action: TextButton(
                key: const Key('nexa_list_retry'),
                onPressed: h.refresh,
                child: Text(l10n.retry),
              ),
            );
          }
          if (entries.isEmpty && h.loading) {
            return ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
              children: const [
                StarSphereSkinSurface(child: StarSphereSkeletonRows()),
              ],
            );
          }
          if (entries.isEmpty) {
            return StarSphereEmptyState(
              key: const Key('nexa_list_empty'),
              icon: Icons.edit_outlined,
              title: l10n.listEmptyTitle,
              body: l10n.listEmptyBody,
              action: Wrap(
                spacing: 12,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  FilledButton.icon(
                    key: const Key('nexa_list_empty_chat'),
                    onPressed: widget.onNew,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(l10n.assistantNewConversation),
                  ),
                  if (widget.onCall != null)
                    OutlinedButton.icon(
                      key: const Key('nexa_list_empty_call'),
                      onPressed: widget.onCall,
                      icon: const Icon(Icons.graphic_eq_rounded),
                      label: Text(l10n.assistantStartVoice),
                    ),
                ],
              ),
            );
          }
          // The device's copy of each conversation (server rows carry no
          // messages): its last message is the row's last line.
          final cached = {
            for (final c in h.cachedEntries)
              if (c.messages.isNotEmpty) c.sessionId: c.messages,
          };
          _Preview? previewOf(NexaHistoryEntry e) => _preview(e, cached);

          final showChips = entries.any((e) => e.topic != null);
          final filter = showChips ? _filter : _Filter.all;
          final q = _query.trim().toLowerCase();
          final shown = [
            for (final e in entries)
              if (_matchesFilter(e, filter) &&
                  (q.isEmpty ||
                      (e.displayTitle ?? '').toLowerCase().contains(q) ||
                      (previewOf(e)?.text ?? '').toLowerCase().contains(q)))
                e,
          ];
          final searching = q.isNotEmpty;
          return RefreshIndicator(
            onRefresh: h.refresh,
            child: ListView(
              key: const Key('nexa_list'),
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96 + lift),
              children: [
                _SearchField(
                  controller: _search,
                  hint: l10n.listSearchHint,
                  clearLabel: l10n.chatsClearSearch,
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 10),
                if (showChips) ...[
                  _FilterChips(
                    selected: filter,
                    onSelected: (f) => setState(() => _filter = f),
                  ),
                  const SizedBox(height: 10),
                ],
                if (h.error != null) ...[
                  StarSphereNotice(
                    key: const Key('nexa_list_offline'),
                    tone: StarSphereTone.warn,
                    icon: Icons.wifi_off_rounded,
                    text: l10n.listOffline,
                    actionLabel: l10n.retry,
                    onAction: h.refresh,
                  ),
                  const SizedBox(height: 14),
                ],
                if (shown.isEmpty && (searching || filter != _Filter.all))
                  Padding(
                    key: const Key('nexa_list_no_matches'),
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      l10n.listNoMatches,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: skin.muted),
                    ),
                  )
                else if (searching)
                  // Search results: one block under the count.
                  ..._block(
                    context,
                    key: const Key('nexa_list_results'),
                    label: l10n.chatsResults(shown.length),
                    rows: shown,
                    previewOf: previewOf,
                    query: q,
                  )
                else
                  for (final g in _Group.values)
                    if (shown.where((e) => _groupOf(e) == g).toList()
                        case final rows when rows.isNotEmpty)
                      ..._block(
                        context,
                        key: Key('nexa_list_group_${g.name}'),
                        label: _groupLabel(l10n, g),
                        rows: rows,
                        previewOf: previewOf,
                        query: q,
                      ),
                if (h.loading)
                  const Padding(
                    padding: EdgeInsets.all(16),
                    child: Center(child: CircularProgressIndicator()),
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  /// A quiet label over one rounded block of rows.
  List<Widget> _block(
    BuildContext context, {
    required Key key,
    required String label,
    required List<NexaHistoryEntry> rows,
    required _Preview? Function(NexaHistoryEntry) previewOf,
    required String query,
  }) {
    final skin = StarSphereSkin.of(context);
    return [
      Padding(
        key: key,
        padding: const EdgeInsetsDirectional.fromSTEB(6, 4, 6, 8),
        child: Semantics(
          header: true,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: skin.muted,
            ),
          ),
        ),
      ),
      StarSphereSkinSurface(
        radius: BorderRadius.circular(18),
        child: Column(
          children: [
            for (final (i, e) in rows.indexed)
              _row(context, e, previewOf(e), query: query, divider: i > 0),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ];
  }

  static String _groupLabel(NexaLocalizations l10n, _Group g) => switch (g) {
    _Group.today => l10n.chatsToday,
    _Group.yesterday => l10n.chatsYesterday,
    _Group.thisWeek => l10n.chatsThisWeek,
    _Group.earlier => l10n.chatsEarlier,
  };

  /// Days between the row's last activity and today, in local time.
  static int _daysAgo(DateTime t) {
    final local = t.toLocal();
    final now = DateTime.now();
    final day = DateTime(local.year, local.month, local.day);
    final today = DateTime(now.year, now.month, now.day);
    // Calendar days (a DST change makes a day 23 or 25 hours long).
    return (today.difference(day).inHours / 24).round();
  }

  static _Group _groupOf(NexaHistoryEntry e) {
    final days = _daysAgo(e.updatedAt);
    if (days <= 0) return _Group.today;
    if (days == 1) return _Group.yesterday;
    if (days < 7) return _Group.thisWeek;
    return _Group.earlier;
  }

  /// What the row is about: the server's topic, else a voice conversation
  /// is a call.
  static NexaHistoryTopic? _topicOf(NexaHistoryEntry e) =>
      e.topic ??
      (e.kind == NexaHistoryKind.voice ? NexaHistoryTopic.call : null);

  static bool _matchesFilter(NexaHistoryEntry e, _Filter f) => switch (f) {
    _Filter.all => true,
    _Filter.orders => e.topic == NexaHistoryTopic.order,
    _Filter.bookings => e.topic == NexaHistoryTopic.booking,
    _Filter.calls => _topicOf(e) == NexaHistoryTopic.call,
  };

  /// The last line: the server's, else the device's copy (the host's
  /// lookup, the entry's cached messages, the history cache).
  _Preview? _preview(
    NexaHistoryEntry e,
    Map<String, List<NexaHistoryMessage>> cached,
  ) {
    _Preview? of(bool fromUser, String text) {
      final line = text.trim().split('\n').first.trim();
      return line.isEmpty ? null : (fromUser: fromUser, text: line);
    }

    if (e.lastMessage case final m?) {
      if (of(m.fromUser, m.text) case final p?) return p;
    }
    final m =
        widget.lastMessageOf?.call(e.conversationId) ??
        e.messages.lastOrNull ??
        cached[e.sessionId]?.lastOrNull;
    return m == null ? null : of(m.fromUser, m.text);
  }

  /// Today: the time; yesterday; this week: the weekday; else day + month.
  static String _when(BuildContext context, DateTime t) {
    final l10n = NexaLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final local = t.toLocal();
    final days = _daysAgo(t);
    if (days <= 0) {
      return MaterialLocalizations.of(
        context,
      ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    }
    if (days == 1) return l10n.listYesterday;
    if (days < 7) return DateFormat.EEEE(locale).format(local);
    return DateFormat.MMMd(locale).format(local);
  }

  Widget _row(
    BuildContext context,
    NexaHistoryEntry e,
    _Preview? preview, {
    required String query,
    required bool divider,
  }) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final unread = (e.unreadCount ?? 0) > 0 ? e.unreadCount! : 0;
    final title = e.displayTitle ?? l10n.historyUntitled;
    final match = TextStyle(
      backgroundColor: skin.accentSoft,
      color: skin.accentInk,
    );
    return InkWell(
      key: Key('nexa_list_${e.id}'),
      onTap: () => widget.onOpen(e),
      onLongPress: () => unawaited(_delete(e)),
      child: Container(
        constraints: const BoxConstraints(minHeight: 76),
        decoration: BoxDecoration(
          border: divider ? Border(top: BorderSide(color: skin.line)) : null,
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
        child: Row(
          children: [
            _KindTile(key: Key('nexa_list_tile_${e.id}'), topic: _topicOf(e)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text.rich(
                          key: Key('nexa_list_title_${e.id}'),
                          _highlight(title, query, match),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            height: 1.4,
                            fontWeight: unread > 0
                                ? FontWeight.w800
                                : FontWeight.w700,
                            color: skin.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _when(context, e.updatedAt),
                        key: Key('nexa_list_time_${e.id}'),
                        style: TextStyle(
                          fontSize: 11.5,
                          fontWeight: unread > 0
                              ? FontWeight.w700
                              : FontWeight.w400,
                          color: unread > 0 ? skin.accentInk : skin.muted,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Expanded(
                        child: preview == null
                            ? Text(
                                l10n.historyMessages(e.count),
                                key: Key('nexa_list_preview_${e.id}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12.5,
                                  height: 1.45,
                                  color: skin.muted,
                                ),
                              )
                            : Text.rich(
                                key: Key('nexa_list_preview_${e.id}'),
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text:
                                          '${preview.fromUser ? l10n.chatsSpeakerYou : widget.assistantName ?? l10n.chatsSpeakerAssistant}: ',
                                    ),
                                    // The message keeps its own direction.
                                    const TextSpan(text: '\u2068'),
                                    _highlight(preview.text, query, match),
                                    const TextSpan(text: '\u2069'),
                                  ],
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 13,
                                  height: 1.45,
                                  color: unread > 0 ? skin.ink : skin.muted,
                                ),
                              ),
                      ),
                      if (e.status case final s?) ...[
                        const SizedBox(width: 8),
                        _StatusPill(key: Key('nexa_list_status_${e.id}'), s),
                      ],
                      if (unread > 0) ...[
                        const SizedBox(width: 8),
                        _UnreadBadge(
                          key: Key('nexa_list_unread_${e.id}'),
                          count: unread,
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            PopupMenuButton<void>(
              key: Key('nexa_list_menu_${e.id}'),
              tooltip: l10n.listMore,
              icon: Icon(Icons.more_horiz_rounded, color: skin.muted, size: 20),
              itemBuilder: (context) => [
                if (widget.history.server.canRename)
                  PopupMenuItem<void>(
                    key: Key('nexa_list_rename_${e.id}'),
                    onTap: () => unawaited(_rename(e)),
                    child: _MenuRow(
                      icon: Icons.edit_outlined,
                      text: l10n.historyRename,
                      color: skin.ink,
                    ),
                  ),
                PopupMenuItem<void>(
                  key: Key('nexa_list_delete_${e.id}'),
                  onTap: () => unawaited(_delete(e)),
                  child: _MenuRow(
                    icon: Icons.delete_outline_rounded,
                    text: l10n.listDelete,
                    color: skin.error,
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  /// [text] with every case-insensitive run of [query] marked.
  static TextSpan _highlight(String text, String query, TextStyle match) {
    final lower = text.toLowerCase();
    // Lowercasing changed the length (rare letters): no marks, still found.
    if (query.isEmpty || lower.length != text.length) {
      return TextSpan(text: text);
    }
    final spans = <TextSpan>[];
    var at = 0;
    while (true) {
      final i = lower.indexOf(query, at);
      if (i < 0) break;
      if (i > at) spans.add(TextSpan(text: text.substring(at, i)));
      spans.add(
        TextSpan(text: text.substring(i, i + query.length), style: match),
      );
      at = i + query.length;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return TextSpan(children: spans);
  }
}

/// The icon tile at the start of a row: what the chat was about, or a
/// plain chat icon.
class _KindTile extends StatelessWidget {
  const _KindTile({required this.topic, super.key});

  final NexaHistoryTopic? topic;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final icon = switch (topic) {
      NexaHistoryTopic.order => Icons.shopping_bag_outlined,
      NexaHistoryTopic.booking => Icons.calendar_today_outlined,
      NexaHistoryTopic.call => Icons.call_outlined,
      NexaHistoryTopic.search => Icons.storefront_outlined,
      null => Icons.chat_bubble_outline_rounded,
    };
    return ExcludeSemantics(
      child: Container(
        width: 46,
        height: 46,
        decoration: BoxDecoration(
          color: skin.accentSoft,
          borderRadius: BorderRadius.circular(15),
        ),
        child: Icon(icon, size: 21, color: skin.accentInk),
      ),
    );
  }
}

class _StatusPill extends StatelessWidget {
  const _StatusPill(this.status, {super.key});

  final NexaHistoryStatus status;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final (bg, fg) = switch (status.tone) {
      NexaHistoryStatusTone.ok => (skin.okSoft, skin.ok),
      NexaHistoryStatusTone.info => (skin.infoSoft, skin.info),
      NexaHistoryStatusTone.warn => (skin.warnSoft, skin.warn),
      NexaHistoryStatusTone.error => (skin.errorSoft, skin.error),
      NexaHistoryStatusTone.neutral => (skin.chip, skin.muted),
    };
    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 120),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(
          color: bg,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(color: fg, shape: BoxShape.circle),
            ),
            const SizedBox(width: 5),
            Flexible(
              child: Text(
                status.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 12,
                  height: 1.5,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UnreadBadge extends StatelessWidget {
  const _UnreadBadge({required this.count, super.key});

  final int count;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    return Semantics(
      label: l10n.chatsUnread(count),
      excludeSemantics: true,
      child: Container(
        constraints: const BoxConstraints(minWidth: 20, minHeight: 20),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: skin.accent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          count > 99 ? '99+' : '$count',
          style: TextStyle(
            fontSize: 11.5,
            fontWeight: FontWeight.w800,
            color: skin.onAccent,
          ),
        ),
      ),
    );
  }
}

class _FilterChips extends StatelessWidget {
  const _FilterChips({required this.selected, required this.onSelected});

  final _Filter selected;
  final ValueChanged<_Filter> onSelected;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final f in _Filter.values)
          Semantics(
            button: true,
            selected: f == selected,
            child: Material(
              key: Key('nexa_list_filter_${f.name}'),
              color: f == selected ? skin.ink : skin.surface2,
              shape: const StadiumBorder(),
              child: InkWell(
                customBorder: const StadiumBorder(),
                onTap: () => onSelected(f),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          switch (f) {
                            _Filter.all => l10n.chatsFilterAll,
                            _Filter.orders => l10n.chatsFilterOrders,
                            _Filter.bookings => l10n.chatsFilterBookings,
                            _Filter.calls => l10n.chatsFilterCalls,
                          },
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: f == selected ? skin.bg : skin.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _MenuRow extends StatelessWidget {
  const _MenuRow({required this.icon, required this.text, required this.color});

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(icon, color: color, size: 20),
      const SizedBox(width: 12),
      Flexible(
        child: Text(text, style: TextStyle(color: color)),
      ),
    ],
  );
}

/// The card of the list's dialogs (rename, delete): the skin's sheet.
class _ListDialog extends StatelessWidget {
  const _ListDialog({
    required this.title,
    required this.body,
    required this.actions,
    this.titleKey,
    super.key,
  });

  final String title;
  final Key? titleKey;
  final List<Widget> body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.symmetric(horizontal: 28, vertical: 24),
      child: StarSphereSkinSurface(
        sheet: true,
        radius: BorderRadius.circular(26),
        padding: const EdgeInsetsDirectional.fromSTEB(20, 22, 20, 14),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                key: titleKey,
                style: TextStyle(
                  fontSize: 18,
                  height: 26 / 18,
                  fontWeight: FontWeight.w700,
                  color: StarSphereSkin.of(context).ink,
                ),
              ),
              const SizedBox(height: 10),
              ...body,
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: Wrap(
                  alignment: WrapAlignment.end,
                  spacing: 8,
                  runSpacing: 8,
                  children: actions,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.initial});

  final String initial;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final field = OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: BorderSide(color: skin.line),
    );
    return _ListDialog(
      key: const Key('nexa_list_rename_dialog'),
      title: l10n.chatsRenameTitle,
      body: [
        Text(
          l10n.chatsRenameLabel,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: skin.ink,
          ),
        ),
        const SizedBox(height: 5),
        TextField(
          key: const Key('nexa_list_rename_field'),
          controller: _controller,
          autofocus: true,
          textInputAction: TextInputAction.done,
          onSubmitted: (v) => Navigator.pop(context, v),
          style: TextStyle(fontSize: 14.5, color: skin.ink),
          decoration: InputDecoration(
            isDense: true,
            filled: true,
            fillColor: skin.surface2,
            constraints: const BoxConstraints(minHeight: 48),
            contentPadding: const EdgeInsets.symmetric(
              horizontal: 16,
              vertical: 13,
            ),
            border: field,
            enabledBorder: field,
            focusedBorder: field.copyWith(
              borderSide: BorderSide(color: skin.accentLine, width: 1.5),
            ),
          ),
        ),
      ],
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: skin.accentInk,
            minimumSize: const Size(44, 44),
          ),
          onPressed: () => Navigator.pop(context),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('nexa_list_rename_save'),
          style: starSpherePrimaryStyle(skin),
          onPressed: () => Navigator.pop(context, _controller.text),
          child: Text(l10n.listRenameSave),
        ),
      ],
    );
  }
}

/// Asks once before a conversation is deleted (Undo follows).
class _DeleteDialog extends StatelessWidget {
  const _DeleteDialog();

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    return _ListDialog(
      key: const Key('nexa_list_delete_dialog'),
      titleKey: const Key('nexa_deletion_title'),
      title: l10n.deletionQuestion(l10n.scopeConversation),
      body: [
        Text(
          l10n.scopeNoteDefault,
          style: TextStyle(
            fontSize: 14.5,
            height: 22 / 14.5,
            color: skin.muted,
          ),
        ),
      ],
      actions: [
        TextButton(
          style: TextButton.styleFrom(
            foregroundColor: skin.accentInk,
            minimumSize: const Size(44, 44),
          ),
          onPressed: () => Navigator.pop(context, false),
          child: Text(l10n.cancel),
        ),
        FilledButton(
          key: const Key('nexa_deletion_confirm'),
          style: FilledButton.styleFrom(
            backgroundColor: skin.errorSoft,
            foregroundColor: skin.error,
            minimumSize: const Size(44, 44),
          ),
          onPressed: () => Navigator.pop(context, true),
          child: Text(l10n.deleteAction),
        ),
      ],
    );
  }
}

/// The pill search field of the list (filters as the user types).
class _SearchField extends StatelessWidget {
  const _SearchField({
    required this.controller,
    required this.hint,
    required this.clearLabel,
    required this.onChanged,
  });

  final TextEditingController controller;
  final String hint;
  final String clearLabel;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final none = OutlineInputBorder(
      borderRadius: BorderRadius.circular(23),
      borderSide: BorderSide.none,
    );
    return TextField(
      key: const Key('nexa_list_search'),
      controller: controller,
      onChanged: onChanged,
      textInputAction: TextInputAction.search,
      style: TextStyle(fontSize: 14.5, color: skin.ink),
      decoration: InputDecoration(
        hintText: hint,
        hintStyle: TextStyle(fontSize: 14.5, color: skin.muted),
        prefixIcon: Icon(Icons.search_rounded, color: skin.muted, size: 20),
        suffixIcon: controller.text.isEmpty
            ? null
            : IconButton(
                key: const Key('nexa_list_search_clear'),
                tooltip: clearLabel,
                icon: Icon(Icons.close_rounded, color: skin.muted, size: 18),
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        constraints: const BoxConstraints(minHeight: 46),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 12,
        ),
        border: none,
        enabledBorder: none,
        focusedBorder: none,
        filled: true,
        fillColor: skin.surface2,
      ),
    );
  }
}
