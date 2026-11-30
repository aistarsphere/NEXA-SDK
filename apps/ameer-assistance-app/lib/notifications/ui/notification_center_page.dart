import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/host_permission_handler.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/push_messaging.dart';
import 'package:nexa_example/notifications/ui/notification_strings.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';

/// Development-build actions in the Center's menu (sample data). Null in
/// production builds.
typedef NotificationDebugActions =
    List<(String, void Function())> Function(AmeerNotificationService service);

/// The Notification Center: history (newest first, grouped by day),
/// unread filter, mark read / all read, delete with undo, details, and the
/// "notifications are off" prompt.
class NotificationCenterPage extends StatefulWidget {
  const NotificationCenterPage({
    this.openId,
    this.gone = false,
    this.debugActions,
    this.now,
    super.key,
  });

  /// Show this notification's details on arrival (a tap whose destination
  /// could not be opened).
  final String? openId;
  final bool gone;
  final NotificationDebugActions? debugActions;
  final DateTime Function()? now;

  @override
  State<NotificationCenterPage> createState() => _NotificationCenterPageState();
}

class _NotificationCenterPageState extends State<NotificationCenterPage> {
  bool _unreadOnly = false;
  bool _shownInitial = false;

  DateTime _now() => (widget.now ?? DateTime.now)();

  @override
  void initState() {
    super.initState();
    // Opening the Center syncs.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final scope = NotificationsScope.maybeOf(context);
      if (scope != null) unawaited(scope.service.refresh());
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final scope = NotificationsScope.maybeOf(context);
    final id = widget.openId;
    if (_shownInitial || scope == null || id == null) return;
    // A tapped push may arrive before its item is synced: this runs again
    // when the service changes, and shows the details once it is there.
    final n = scope.service.byId(id);
    if (n == null) return;
    _shownInitial = true;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        unawaited(_showDetails(context, scope, n, gone: widget.gone));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scope = NotificationsScope.maybeOf(context);
    final s = NotificationStrings.of(context);
    if (scope == null) {
      return Scaffold(appBar: AppBar(title: Text(s.title)));
    }
    final service = scope.service;
    final all = service.items;
    final shown = _unreadOnly
        ? [
            for (final n in all)
              if (n.isUnread) n,
          ]
        : all;
    final debug = widget.debugActions?.call(service);
    return Scaffold(
      key: const Key('notification_center'),
      appBar: AppBar(
        title: Text(s.title),
        actions: [
          if (service.unreadCount > 0)
            IconButton(
              key: const Key('notifications_mark_all'),
              tooltip: s.markAllRead,
              onPressed: () => unawaited(service.markAllRead()),
              icon: const Icon(Icons.done_all_rounded),
            ),
          if (service.syncsWithBackend)
            IconButton(
              key: const Key('notifications_preferences'),
              tooltip: s.preferences,
              onPressed: () =>
                  unawaited(context.push<void>(notificationPreferencesPath)),
              icon: const Icon(Icons.tune_rounded),
            ),
          if (debug != null && debug.isNotEmpty)
            PopupMenuButton<int>(
              key: const Key('notifications_debug_menu'),
              onSelected: (i) => debug[i].$2(),
              itemBuilder: (_) => [
                for (var i = 0; i < debug.length; i++)
                  PopupMenuItem(value: i, child: Text(debug[i].$1)),
              ],
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: service.refresh,
        child: CustomScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          slivers: [
            if (service.pushAvailable && !service.permission.allowed)
              SliverToBoxAdapter(child: _PermissionCard(service: service)),
            if (all.isNotEmpty)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: SegmentedButton<bool>(
                      key: const Key('notifications_filter'),
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(value: false, label: Text(s.all)),
                        ButtonSegment(
                          value: true,
                          label: Text(
                            service.unreadCount == 0
                                ? s.unread
                                : '${s.unread} (${service.unreadCount})',
                          ),
                        ),
                      ],
                      selected: {_unreadOnly},
                      onSelectionChanged: (v) =>
                          setState(() => _unreadOnly = v.first),
                    ),
                  ),
                ),
              ),
            if (service.load == NotificationsLoad.failed && all.isNotEmpty)
              SliverToBoxAdapter(
                child: _InlineError(
                  text: s.refreshFailed,
                  action: s.tryAgain,
                  onRetry: () => unawaited(service.refresh()),
                ),
              ),
            ..._body(context, scope, shown, all.isEmpty),
            if (service.hasMore && !_unreadOnly)
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Center(
                    child: TextButton(
                      onPressed: () => unawaited(service.loadMore()),
                      child: Text(s.loadMore),
                    ),
                  ),
                ),
              ),
            const SliverToBoxAdapter(child: SizedBox(height: 24)),
          ],
        ),
      ),
    );
  }

  List<Widget> _body(
    BuildContext context,
    NotificationsScope scope,
    List<AmeerNotification> shown,
    bool historyEmpty,
  ) {
    final s = NotificationStrings.of(context);
    final service = scope.service;
    if (historyEmpty && service.load == NotificationsLoad.loading) {
      return const [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (historyEmpty && service.load == NotificationsLoad.failed) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _EmptyState(
            key: const Key('notifications_error'),
            icon: Icons.cloud_off_rounded,
            title: s.loadFailedTitle,
            body: s.loadFailedBody,
            action: FilledButton.tonal(
              onPressed: () => unawaited(service.refresh()),
              child: Text(s.tryAgain),
            ),
          ),
        ),
      ];
    }
    if (shown.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: _unreadOnly && !historyEmpty
              ? _EmptyState(
                  key: const Key('notifications_caught_up'),
                  icon: Icons.task_alt_rounded,
                  title: s.caughtUpTitle,
                  body: s.caughtUpBody,
                )
              : _EmptyState(
                  key: const Key('notifications_empty'),
                  icon: Icons.notifications_none_rounded,
                  title: s.emptyTitle,
                  body: s.emptyBody,
                ),
        ),
      ];
    }
    final groups = <String, List<AmeerNotification>>{};
    for (final n in shown) {
      groups.putIfAbsent(_group(s, n.occurredAt), () => []).add(n);
    }
    return [
      for (final e in groups.entries) ...[
        SliverToBoxAdapter(child: _GroupHeader(e.key)),
        SliverList.list(
          children: [
            for (final n in e.value)
              _NotificationTile(
                key: ValueKey('notification_${n.id}'),
                notification: n,
                now: _now(),
                openable: scope.destinations.canOpen(n),
                onTap: () => unawaited(_open(context, scope, n)),
                onDelete: () => _delete(context, service, n),
              ),
          ],
        ),
      ],
    ];
  }

  String _group(NotificationStrings s, DateTime at) {
    final now = _now();
    final today = DateTime(now.year, now.month, now.day);
    final local = at.toLocal();
    final day = DateTime(local.year, local.month, local.day);
    final diff = today.difference(day).inDays;
    if (diff <= 0) return s.today;
    if (diff == 1) return s.yesterday;
    if (diff < 7) return s.thisWeek;
    return s.earlier;
  }

  Future<void> _open(
    BuildContext context,
    NotificationsScope scope,
    AmeerNotification n,
  ) async {
    final router = GoRouter.of(context);
    unawaited(scope.service.markRead(n.id));
    final result = await scope.destinations.open(router, n);
    if (result == NotificationOpenResult.opened || !context.mounted) return;
    await _showDetails(
      context,
      scope,
      n,
      gone: result == NotificationOpenResult.unavailable,
    );
  }

  void _delete(
    BuildContext context,
    AmeerNotificationService service,
    AmeerNotification n,
  ) {
    final s = NotificationStrings.of(context);
    unawaited(service.remove(n.id));
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(s.deleted),
          action: SnackBarAction(
            label: s.undo,
            onPressed: () => service.restore(n),
          ),
        ),
      );
  }

  Future<void> _showDetails(
    BuildContext context,
    NotificationsScope scope,
    AmeerNotification n, {
    bool gone = false,
  }) {
    unawaited(scope.service.markRead(n.id));
    return showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => _DetailsSheet(
        notification: n,
        now: _now(),
        gone: gone,
        canOpen: !gone && scope.destinations.canOpen(n),
        onOpen: () {
          Navigator.of(sheet).pop();
          unawaited(scope.destinations.open(GoRouter.of(context), n));
        },
      ),
    );
  }
}

class _PermissionCard extends StatelessWidget {
  const _PermissionCard({required this.service});

  final AmeerNotificationService service;

  @override
  Widget build(BuildContext context) {
    final s = NotificationStrings.of(context);
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final denied = service.permission == PushPermission.denied;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: Card(
        key: const Key('notifications_permission_card'),
        elevation: 0,
        color: cs.secondaryContainer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.notifications_off_outlined,
                    color: cs.onSecondaryContainer,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      s.offTitle,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: cs.onSecondaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                s.offBody,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: cs.onSecondaryContainer,
                ),
              ),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  onPressed: () async {
                    // Denied before: the OS no longer shows the prompt.
                    if (denied) {
                      await HostPermissionHandler.openSettings();
                      return;
                    }
                    final p = await service.requestPermission();
                    if (p == PushPermission.denied) {
                      await HostPermissionHandler.openSettings();
                    }
                  },
                  child: Text(denied ? s.openSettings : s.turnOn),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _GroupHeader extends StatelessWidget {
  const _GroupHeader(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(20, 16, 20, 6),
      child: Semantics(
        header: true,
        child: Text(
          text,
          style: theme.textTheme.labelLarge?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}

class _NotificationTile extends StatelessWidget {
  const _NotificationTile({
    required this.notification,
    required this.now,
    required this.openable,
    required this.onTap,
    required this.onDelete,
    super.key,
  });

  final AmeerNotification notification;
  final DateTime now;
  final bool openable;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = NotificationStrings.of(context);
    final n = notification;
    final lang = Localizations.localeOf(context).languageCode;
    final title = n.titleIn(lang);
    final body = n.bodyIn(lang);
    final unread = n.isUnread;
    final (bg, fg) = NotificationVisuals.iconColors(context, n);
    final tile = Material(
      color: unread
          ? cs.primaryContainer.withValues(alpha: 0.35)
          : Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: bg,
                foregroundColor: fg,
                child: Icon(NotificationVisuals.icon(n), size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            title.isEmpty ? body : title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: unread
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          _relative(context, s, n.occurredAt, now),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: unread ? cs.primary : cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    if (title.isNotEmpty && body.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                    if (_chips(s, n) case final chips
                        when chips.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(spacing: 6, runSpacing: 6, children: chips),
                    ],
                  ],
                ),
              ),
              SizedBox(
                width: 20,
                child: Column(
                  children: [
                    if (unread)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Container(
                          key: const Key('notification_unread_dot'),
                          width: 9,
                          height: 9,
                          decoration: BoxDecoration(
                            color: cs.primary,
                            shape: BoxShape.circle,
                          ),
                        ),
                      )
                    else if (openable)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(
                          Icons.chevron_right_rounded,
                          size: 18,
                          color: cs.onSurfaceVariant,
                          textDirection: Directionality.of(context),
                        ),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return Semantics(
      label: unread ? s.unread : null,
      child: Dismissible(
        key: ValueKey('dismiss_${n.id}'),
        direction: DismissDirection.endToStart,
        onDismissed: (_) => onDelete(),
        background: Container(
          color: cs.errorContainer,
          alignment: AlignmentDirectional.centerEnd,
          padding: const EdgeInsetsDirectional.only(end: 24),
          child: Icon(Icons.delete_outline_rounded, color: cs.onErrorContainer),
        ),
        // Stale: history only, never the latest status.
        child: Opacity(opacity: n.stale ? 0.6 : 1, child: tile),
      ),
    );
  }
}

List<Widget> _chips(NotificationStrings s, AmeerNotification n) => [
  if (n.resource?.number case final number?) _Chip(number, outlined: true),
  if (n.stale) _Chip(s.stale),
];

class _Chip extends StatelessWidget {
  const _Chip(this.text, {this.outlined = false});

  final String text;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: outlined ? null : cs.surfaceContainerHighest,
        border: outlined ? Border.all(color: cs.outlineVariant) : null,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: theme.textTheme.labelSmall?.copyWith(
          color: cs.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
    super.key,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 40, vertical: 32),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            width: 72,
            height: 72,
            decoration: BoxDecoration(
              color: cs.surfaceContainerHigh,
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 34, color: cs.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          Text(
            title,
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: cs.onSurfaceVariant,
            ),
          ),
          if (action != null) ...[const SizedBox(height: 16), action!],
        ],
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({
    required this.text,
    required this.action,
    required this.onRetry,
  });

  final String text;
  final String action;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Row(
        children: [
          Icon(Icons.cloud_off_rounded, size: 18, color: cs.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onRetry, child: Text(action)),
        ],
      ),
    );
  }
}

class _DetailsSheet extends StatelessWidget {
  const _DetailsSheet({
    required this.notification,
    required this.now,
    required this.gone,
    required this.canOpen,
    required this.onOpen,
  });

  final AmeerNotification notification;
  final DateTime now;
  final bool gone;
  final bool canOpen;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final s = NotificationStrings.of(context);
    final n = notification;
    final lang = Localizations.localeOf(context).languageCode;
    final title = n.titleIn(lang);
    final body = n.bodyIn(lang);
    final (bg, fg) = NotificationVisuals.iconColors(context, n);
    final local = n.occurredAt.toLocal();
    final ml = MaterialLocalizations.of(context);
    final when =
        '${ml.formatFullDate(local)} · '
        '${ml.formatTimeOfDay(TimeOfDay.fromDateTime(local))}';
    final chips = _chips(s, n);
    return SafeArea(
      child: SingleChildScrollView(
        key: const Key('notification_details'),
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                CircleAvatar(
                  radius: 24,
                  backgroundColor: bg,
                  foregroundColor: fg,
                  child: Icon(NotificationVisuals.icon(n)),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Text(
                    when,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (title.isNotEmpty)
              Text(
                title,
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            if (body.isNotEmpty) ...[
              const SizedBox(height: 8),
              SelectableText(body, style: theme.textTheme.bodyLarge),
            ],
            if (chips.isNotEmpty) ...[
              const SizedBox(height: 14),
              Wrap(spacing: 6, runSpacing: 6, children: chips),
            ],
            if (gone || n.stale) ...[
              const SizedBox(height: 16),
              Container(
                key: Key(gone ? 'notification_gone' : 'notification_stale'),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: cs.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 20,
                      color: cs.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        gone ? s.unavailable : s.staleNote,
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 20),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(s.close),
                  ),
                ),
                if (canOpen) ...[
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton(
                      key: const Key('notification_open'),
                      onPressed: onOpen,
                      child: Text(s.openAction),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ),
      ),
    );
  }
}

String _relative(
  BuildContext context,
  NotificationStrings s,
  DateTime at,
  DateTime now,
) {
  final d = now.toUtc().difference(at.toUtc());
  if (d.inMinutes < 1) return s.justNow;
  if (d.inMinutes < 60) return s.minutesAgo(d.inMinutes);
  final local = at.toLocal();
  final n = now.toLocal();
  final sameDay =
      local.year == n.year && local.month == n.month && local.day == n.day;
  if (sameDay) return s.hoursAgo(d.inHours);
  final ml = MaterialLocalizations.of(context);
  final days = DateTime(
    n.year,
    n.month,
    n.day,
  ).difference(DateTime(local.year, local.month, local.day)).inDays;
  // Under "Yesterday" the time says more than the date.
  if (days == 1) return ml.formatTimeOfDay(TimeOfDay.fromDateTime(local));
  return ml.formatShortMonthDay(local);
}
