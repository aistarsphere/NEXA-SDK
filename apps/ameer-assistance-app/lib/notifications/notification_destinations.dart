import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// What opening a notification did.
enum NotificationOpenResult {
  /// Navigated to the destination.
  opened,

  /// No handler for it (or none needed): show the notification's details.
  details,

  /// The destination no longer exists or can't be opened now: show the
  /// details with a "no longer available" note.
  unavailable,
}

/// Opens one kind of destination with the app's router.
typedef NotificationDestinationHandler =
    FutureOr<NotificationOpenResult> Function(
      GoRouter router,
      AmeerNotification notification,
      NotificationDestination destination,
    );

/// Maps destination kinds (and, for `resource`, resource types) to the
/// app's own navigation. Nothing here is service-specific: a new service
/// (orders, reservations, tickets, …) registers a handler for its resource
/// type when the app has a page for it; until then those notifications
/// open their details in the Notification Center.
final class NotificationDestinations {
  NotificationDestinations({
    Map<String, NotificationDestinationHandler>? kinds,
    Map<String, NotificationDestinationHandler>? resources,
    this.allowedRoutes = const [],
    DateTime Function()? now,
  }) : _kinds = {...?kinds},
       _resources = {...?resources},
       _now = now ?? DateTime.now;

  /// The handlers this app ships: a conversation, a new chat, an
  /// allowlisted app route. [allowedRoutes] are path prefixes a `route`
  /// destination may open (anything else shows the details).
  factory NotificationDestinations.standard({
    List<String> allowedRoutes = const ['/settings', '/notifications'],
    DateTime Function()? now,
  }) => NotificationDestinations(
    allowedRoutes: allowedRoutes,
    now: now,
    kinds: {
      'conversation': (router, _, d) {
        final id = d.id ?? d.params['conversation_id'];
        if (id == null || !_safeSegment.hasMatch(id)) {
          return NotificationOpenResult.unavailable;
        }
        // The SDK recovers a conversation that is gone on the server.
        unawaited(router.push<void>('/c/$id'));
        return NotificationOpenResult.opened;
      },
      'chat': (router, _, _) {
        unawaited(router.push<void>('/c/new'));
        return NotificationOpenResult.opened;
      },
      'center': (_, _, _) => NotificationOpenResult.details,
    },
  );

  static final _safeSegment = RegExp(r'^[A-Za-z0-9_\-:.]{1,128}$');

  final Map<String, NotificationDestinationHandler> _kinds;
  final Map<String, NotificationDestinationHandler> _resources;
  final List<String> allowedRoutes;
  final DateTime Function() _now;

  void register(String kind, NotificationDestinationHandler handler) =>
      _kinds[kind] = handler;

  /// For `{kind: resource}` destinations (and notifications with only a
  /// resource): [resourceType] is `NotificationResource.type`.
  void registerResource(
    String resourceType,
    NotificationDestinationHandler handler,
  ) => _resources[resourceType] = handler;

  /// Whether [n] has a destination this app can open (the list shows a
  /// chevron only then).
  bool canOpen(AmeerNotification n) {
    if (n.isExpired(_now().toUtc())) return false;
    final d = _destinationOf(n);
    if (d == null) return false;
    return switch (d.kind) {
      'route' => _routeAllowed(d.path),
      'resource' => _resources.containsKey(n.resource?.type),
      'center' => false,
      final k => _kinds.containsKey(k),
    };
  }

  Future<NotificationOpenResult> open(
    GoRouter router,
    AmeerNotification n,
  ) async {
    // Outdated: never navigate to something that may have changed since.
    if (n.isExpired(_now().toUtc())) return NotificationOpenResult.details;
    final d = _destinationOf(n);
    if (d == null) return NotificationOpenResult.details;
    try {
      switch (d.kind) {
        case 'route':
          final path = d.path;
          if (path == null || !_routeAllowed(path)) {
            return NotificationOpenResult.details;
          }
          unawaited(router.push<void>(path));
          return NotificationOpenResult.opened;
        case 'resource':
          final handler = _resources[n.resource?.type];
          return handler == null
              ? NotificationOpenResult.details
              : await handler(router, n, d);
        default:
          final handler = _kinds[d.kind];
          return handler == null
              ? NotificationOpenResult.details
              : await handler(router, n, d);
      }
    } on Object {
      return NotificationOpenResult.unavailable;
    }
  }

  /// The explicit destination, else the resource (if any).
  static NotificationDestination? _destinationOf(AmeerNotification n) =>
      n.destination ??
      (n.resource == null
          ? null
          : const NotificationDestination(kind: 'resource'));

  bool _routeAllowed(String? path) {
    if (path == null || !path.startsWith('/') || path.contains('..')) {
      return false;
    }
    final uri = Uri.tryParse(path);
    if (uri == null || uri.hasScheme || uri.hasAuthority) return false;
    return allowedRoutes.any(
      (p) => uri.path == p || uri.path.startsWith('$p/'),
    );
  }
}
