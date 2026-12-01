import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// What opening a notification did.
enum NotificationOpenResult {
  /// Navigated to the destination.
  opened,

  /// Nothing to open in this app: show it in the Notification Center.
  details,

  /// The destination can't be opened (bad id): show it in the Center with
  /// "no longer available".
  unavailable,
}

/// Opens one kind of destination with the app's router.
typedef NotificationDestinationHandler =
    FutureOr<NotificationOpenResult> Function(
      GoRouter router,
      AmeerNotification notification,
      NotificationDestination destination,
    );

/// How a destination kind is opened, independent of which provider
/// produced the notification.
enum DestinationBehavior {
  /// Its `conversation_id` when present, else the Center.
  conversationFirst,

  /// `conversation_id`, else `id`, as a conversation.
  conversation,
}

/// The destination kinds `ameer.notification/1` gives a tap rule (§6 of
/// the contract). The backend maps every provider's events onto these
/// kinds; any other kind (`none`, kinds the contract names without a rule
/// for this app, and kinds added later) opens the Notification Center.
/// Changes only with the contract version, never per provider.
const ameerNotificationV1Destinations = <String, DestinationBehavior>{
  'order': DestinationBehavior.conversationFirst,
  'reservation': DestinationBehavior.conversationFirst,
  'conversation': DestinationBehavior.conversation,
};

/// Opens a notification's destination with the app's router, from generic
/// metadata only (`kind`, `id`, `conversation_id`). No provider or domain
/// logic: a screen the app adds later [register]s its kind.
final class NotificationDestinations {
  NotificationDestinations({
    Map<String, NotificationDestinationHandler>? kinds,
    this.behaviors = ameerNotificationV1Destinations,
  }) : _kinds = {...?kinds};

  factory NotificationDestinations.standard() => NotificationDestinations();

  static final _safeSegment = RegExp(r'^[A-Za-z0-9_\-:.]{1,128}$');

  final Map<String, NotificationDestinationHandler> _kinds;
  final Map<String, DestinationBehavior> behaviors;

  /// A screen for [kind] (takes precedence over the contract behaviour).
  void register(String kind, NotificationDestinationHandler handler) =>
      _kinds[kind] = handler;

  String? _conversationOf(NotificationDestination d) =>
      switch (behaviors[d.kind]) {
        DestinationBehavior.conversation => d.conversationId ?? d.id,
        DestinationBehavior.conversationFirst => d.conversationId,
        null => null,
      };

  /// Whether [n] leads somewhere other than the Center (the list shows a
  /// chevron only then).
  bool canOpen(AmeerNotification n) {
    final d = n.destination;
    if (_kinds.containsKey(d.kind)) return true;
    final conv = _conversationOf(d);
    return conv != null && _safeSegment.hasMatch(conv);
  }

  Future<NotificationOpenResult> open(
    GoRouter router,
    AmeerNotification n,
  ) async {
    final d = n.destination;
    try {
      if (_kinds[d.kind] case final handler?) {
        return await handler(router, n, d);
      }
      final conv = _conversationOf(d);
      if (conv == null) {
        return behaviors[d.kind] == DestinationBehavior.conversation
            ? NotificationOpenResult.unavailable
            : NotificationOpenResult.details;
      }
      if (!_safeSegment.hasMatch(conv)) {
        return NotificationOpenResult.unavailable;
      }
      // The SDK recovers a conversation that is gone on the server.
      unawaited(router.push<void>('/c/$conv'));
      return NotificationOpenResult.opened;
    } on Object {
      return NotificationOpenResult.unavailable;
    }
  }
}
