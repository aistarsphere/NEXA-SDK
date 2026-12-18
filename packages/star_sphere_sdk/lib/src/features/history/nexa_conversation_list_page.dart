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
class NexaConversationListPage extends StatefulWidget {
  const NexaConversationListPage({
    required this.history,
    required this.onNew,
    required this.onOpen,
    this.onCall,
    this.onOpenSettings,
    this.onDeleted,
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
  final Widget? title;

  @override
  State<NexaConversationListPage> createState() =>
      _NexaConversationListPageState();
}

class _NexaConversationListPageState extends State<NexaConversationListPage> {
  final _scroll = ScrollController();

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
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Confirm, delete (device, then server), then reload the list: a row the
  /// server did not delete comes back.
  Future<void> _delete(NexaHistoryEntry entry) async {
    var ran = false;
    await showNexaDeletionFlow(
      context,
      widget.history,
      NexaDeletionScope.conversation,
      conversation: entry,
      deleteLocalMedia: () async => 0, // a conversation keeps no device media
      onDeleted: (_) async {
        ran = true;
        await widget.onDeleted?.call(entry);
      },
    );
    // Also after a retry in the sheet, and however the sheet was closed.
    if (ran) await widget.history.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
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
              if (e.count > 0 || (e.title?.trim().isNotEmpty ?? false)) e,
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
          final q = _query.trim().toLowerCase();
          final shown = q.isEmpty
              ? entries
              : [
                  for (final e in entries)
                    if ((e.displayTitle ?? '').toLowerCase().contains(q) ||
                        (_preview(e) ?? '').toLowerCase().contains(q))
                      e,
                ];
          return RefreshIndicator(
            onRefresh: h.refresh,
            child: ListView(
              key: const Key('nexa_list'),
              controller: _scroll,
              physics: const AlwaysScrollableScrollPhysics(),
              padding: EdgeInsetsDirectional.fromSTEB(16, 8, 16, 96 + lift),
              children: [
                _SearchField(
                  hint: l10n.listSearchHint,
                  onChanged: (v) => setState(() => _query = v),
                ),
                const SizedBox(height: 14),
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
                if (shown.isEmpty && q.isNotEmpty)
                  Padding(
                    key: const Key('nexa_list_no_matches'),
                    padding: const EdgeInsets.symmetric(vertical: 24),
                    child: Text(
                      l10n.listNoMatches,
                      textAlign: TextAlign.center,
                      style: TextStyle(color: StarSphereSkin.of(context).muted),
                    ),
                  )
                else if (shown.isNotEmpty)
                  StarSphereSkinSurface(
                    radius: BorderRadius.circular(18),
                    child: Column(
                      children: [
                        for (final (i, e) in shown.indexed)
                          _row(context, e, divider: i > 0),
                      ],
                    ),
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

  String _query = '';

  /// The last line of the conversation (what the row shows under the title).
  static String? _preview(NexaHistoryEntry e) {
    final last = e.messages.lastOrNull?.text.trim();
    return last == null || last.isEmpty ? null : last.split('\n').first;
  }

  /// Today: the time; yesterday; this week: the weekday; else day + month.
  static String _when(BuildContext context, DateTime t) {
    final l10n = NexaLocalizations.of(context);
    final locale = Localizations.localeOf(context).toLanguageTag();
    final local = t.toLocal();
    final now = DateTime.now();
    final day = DateTime(local.year, local.month, local.day);
    final today = DateTime(now.year, now.month, now.day);
    final days = today.difference(day).inDays;
    if (days <= 0) {
      return MaterialLocalizations.of(
        context,
      ).formatTimeOfDay(TimeOfDay.fromDateTime(local));
    }
    if (days == 1) return l10n.listYesterday;
    if (days < 7) return DateFormat.EEEE(locale).format(local);
    return DateFormat.MMMd(locale).format(local);
  }

  Future<void> _rename(NexaHistoryEntry e) async {
    final l10n = NexaLocalizations.of(context);
    final controller = TextEditingController(text: e.displayTitle);
    final title = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(l10n.historyRename),
        content: TextField(
          key: const Key('nexa_list_rename_field'),
          controller: controller,
          autofocus: true,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(l10n.cancel),
          ),
          FilledButton(
            key: const Key('nexa_list_rename_save'),
            onPressed: () => Navigator.pop(dialogContext, controller.text),
            child: Text(l10n.listRenameSave),
          ),
        ],
      ),
    );
    controller.dispose();
    if (title == null || title.trim().isEmpty) return;
    await widget.history.rename(e, title.trim());
  }

  Widget _row(
    BuildContext context,
    NexaHistoryEntry e, {
    required bool divider,
  }) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final preview = _preview(e);
    return InkWell(
      key: Key('nexa_list_${e.id}'),
      onTap: () => widget.onOpen(e),
      onLongPress: () => unawaited(_delete(e)),
      child: Container(
        constraints: const BoxConstraints(minHeight: 68),
        decoration: BoxDecoration(
          border: divider ? Border(top: BorderSide(color: skin.line)) : null,
        ),
        padding: const EdgeInsetsDirectional.fromSTEB(14, 8, 6, 8),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    e.displayTitle ?? l10n.historyUntitled,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 15,
                      height: 1.4,
                      fontWeight: FontWeight.w600,
                      color: skin.ink,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    preview ?? l10n.historyMessages(e.count),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 13,
                      height: 1.45,
                      color: skin.muted,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 12),
            Text(
              _when(context, e.updatedAt),
              style: TextStyle(fontSize: 12, color: skin.muted),
            ),
            PopupMenuButton<void>(
              key: Key('nexa_list_menu_${e.id}'),
              tooltip: l10n.listMore,
              icon: Icon(Icons.more_horiz_rounded, color: skin.ink),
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

/// The pill search field of the list (filters as the user types).
class _SearchField extends StatelessWidget {
  const _SearchField({required this.hint, required this.onChanged});

  final String hint;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return SizedBox(
      height: 46,
      child: TextField(
        key: const Key('nexa_list_search'),
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        style: TextStyle(fontSize: 14.5, color: skin.ink),
        decoration: InputDecoration(
          hintText: hint,
          hintStyle: TextStyle(fontSize: 14.5, color: skin.muted),
          prefixIcon: Icon(Icons.search_rounded, color: skin.muted, size: 20),
          contentPadding: const EdgeInsets.symmetric(horizontal: 16),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(23),
            borderSide: BorderSide.none,
          ),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(23),
            borderSide: BorderSide.none,
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(23),
            borderSide: BorderSide.none,
          ),
          filled: true,
          fillColor: skin.surface2,
        ),
      ),
    );
  }
}
