import 'dart:async';

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/ui/notification_strings.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart' show NexaColors;

/// Makes the notification service and the app's destinations available to
/// the signed-in app (bell, Notification Center, Settings).
class NotificationsScope extends InheritedNotifier<AmeerNotificationService> {
  const NotificationsScope({
    required AmeerNotificationService service,
    required this.destinations,
    required super.child,
    super.key,
  }) : super(notifier: service);

  final NotificationDestinations destinations;

  AmeerNotificationService get service => notifier!;

  static NotificationsScope? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<NotificationsScope>();
}

/// The Notification Center path. `open=<id>` shows that notification's
/// details; `gone=1` adds "no longer available".
const notificationsPath = '/notifications';

String notificationsLocation({String? openId, bool gone = false}) => Uri(
  path: notificationsPath,
  queryParameters: {'open': ?openId, if (gone) 'gone': '1'},
).toString();

/// Registers the signed-in app's opener: a tapped notification goes to its
/// destination with the app's router, else to its details in the Center.
class NotificationOpenerHost extends StatefulWidget {
  const NotificationOpenerHost({
    required this.service,
    required this.destinations,
    required this.router,
    required this.child,
    super.key,
  });

  final AmeerNotificationService service;
  final NotificationDestinations destinations;
  final GoRouter router;
  final Widget child;

  @override
  State<NotificationOpenerHost> createState() => _NotificationOpenerHostState();
}

class _NotificationOpenerHostState extends State<NotificationOpenerHost> {
  late final NotificationOpener _opener = _open;

  @override
  void initState() {
    super.initState();
    // After the first frame: the router has its initial route.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.service.setOpener(_opener);
    });
  }

  @override
  void dispose() {
    widget.service.clearOpener(_opener);
    super.dispose();
  }

  Future<void> _open(AmeerNotification? n) async {
    final router = widget.router;
    if (n == null) {
      unawaited(router.push<void>(notificationsPath));
      return;
    }
    final result = await widget.destinations.open(router, n);
    if (result == NotificationOpenResult.opened) return;
    unawaited(
      router.push<void>(
        notificationsLocation(
          openId: n.id,
          gone: result == NotificationOpenResult.unavailable,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The header bell with the unread count (SDK `headerBadge` slot).
class NotificationBell extends StatelessWidget {
  const NotificationBell({this.onPressed, super.key});

  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final scope = NotificationsScope.maybeOf(context);
    if (scope == null) return const SizedBox.shrink();
    final s = NotificationStrings.of(context);
    final unread = scope.service.unreadCount;
    return IconButton(
      key: const Key('notifications_bell'),
      tooltip: unread == 0 ? s.title : s.unreadBadge(unread),
      visualDensity: VisualDensity.compact,
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 36, height: 36),
      onPressed:
          onPressed ?? () => unawaited(context.push<void>(notificationsPath)),
      icon: Badge(
        isLabelVisible: unread > 0,
        label: Text(unread > 99 ? '99+' : '$unread'),
        child: Icon(
          unread > 0
              ? Icons.notifications_rounded
              : Icons.notifications_none_rounded,
          size: 22,
        ),
      ),
    );
  }
}

/// Icon and colours of a notification (generic: by the backend's `icon`,
/// else its `category`; urgent uses the error roles).
abstract final class NotificationVisuals {
  static const _icons = <String, IconData>{
    'chat': Icons.chat_bubble_outline_rounded,
    'message': Icons.chat_bubble_outline_rounded,
    'order': Icons.receipt_long_outlined,
    'reservation': Icons.event_available_outlined,
    'booking': Icons.event_available_outlined,
    'delivery': Icons.local_shipping_outlined,
    'payment': Icons.payments_outlined,
    'account': Icons.person_outline_rounded,
    'security': Icons.shield_outlined,
    'reminder': Icons.alarm_rounded,
    'promotion': Icons.local_offer_outlined,
    'offer': Icons.local_offer_outlined,
    'system': Icons.info_outline_rounded,
    'alert': Icons.warning_amber_rounded,
  };

  static IconData icon(AmeerNotification n) =>
      _icons[n.icon] ??
      _icons[n.category] ??
      _icons[n.resource?.type] ??
      (n.priority == NotificationPriority.urgent
          ? Icons.warning_amber_rounded
          : Icons.notifications_none_rounded);

  /// (background, foreground) of the leading icon.
  static (Color, Color) iconColors(BuildContext context, AmeerNotification n) {
    final cs = Theme.of(context).colorScheme;
    return switch (n.priority) {
      NotificationPriority.urgent => (cs.errorContainer, cs.onErrorContainer),
      NotificationPriority.high => (cs.primaryContainer, cs.onPrimaryContainer),
      _ => (cs.surfaceContainerHighest, cs.onSurfaceVariant),
    };
  }

  /// (background, foreground) of a status chip.
  static (Color, Color) toneColors(BuildContext context, NotificationTone t) {
    final cs = Theme.of(context).colorScheme;
    final roles = NexaColors.of(context);
    return switch (t) {
      NotificationTone.success => (roles.successContainer, roles.success),
      NotificationTone.warning => (roles.warningContainer, roles.warning),
      NotificationTone.error => (cs.errorContainer, cs.onErrorContainer),
      NotificationTone.info => (roles.infoContainer, roles.info),
      NotificationTone.neutral => (
        cs.surfaceContainerHighest,
        cs.onSurfaceVariant,
      ),
    };
  }
}

/// Shows pushes that arrive while the app is open as a banner at the top
/// (FCM shows no system notification then). Tap opens; swipe dismisses.
class NotificationBannerHost extends StatefulWidget {
  const NotificationBannerHost({
    required this.service,
    required this.child,
    this.duration = const Duration(seconds: 5),
    super.key,
  });

  final AmeerNotificationService service;
  final Widget child;
  final Duration duration;

  @override
  State<NotificationBannerHost> createState() => _NotificationBannerHostState();
}

class _NotificationBannerHostState extends State<NotificationBannerHost> {
  StreamSubscription<AmeerNotification>? _sub;
  AmeerNotification? _current;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    _sub = widget.service.banners.listen(_show);
  }

  void _show(AmeerNotification n) {
    _timer?.cancel();
    setState(() => _current = n);
    _timer = Timer(widget.duration, _hide);
  }

  void _hide() {
    _timer?.cancel();
    if (mounted) setState(() => _current = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final n = _current;
    return Stack(
      children: [
        widget.child,
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: SafeArea(
            bottom: false,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 220),
              transitionBuilder: (child, a) => SlideTransition(
                position: Tween(
                  begin: const Offset(0, -1),
                  end: Offset.zero,
                ).animate(a),
                child: FadeTransition(opacity: a, child: child),
              ),
              child: n == null
                  ? const SizedBox.shrink()
                  : _Banner(
                      key: ValueKey(n.id),
                      notification: n,
                      onTap: () {
                        _hide();
                        unawaited(widget.service.openNotification(n));
                      },
                      onDismiss: _hide,
                    ),
            ),
          ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({
    required this.notification,
    required this.onTap,
    required this.onDismiss,
    super.key,
  });

  final AmeerNotification notification;
  final VoidCallback onTap;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final n = notification;
    final (bg, fg) = NotificationVisuals.iconColors(context, n);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
      child: Dismissible(
        key: ValueKey('banner_${n.id}'),
        direction: DismissDirection.up,
        onDismissed: (_) => onDismiss(),
        child: Semantics(
          liveRegion: true,
          child: Material(
            key: const Key('notification_banner'),
            elevation: 6,
            shadowColor: cs.shadow.withValues(alpha: 0.3),
            color: cs.surfaceContainerHigh,
            borderRadius: BorderRadius.circular(18),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 20,
                      backgroundColor: bg,
                      foregroundColor: fg,
                      child: Icon(NotificationVisuals.icon(n), size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (n.title.isNotEmpty)
                            Text(
                              n.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          if (n.body.isNotEmpty)
                            Text(
                              n.body,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: cs.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
