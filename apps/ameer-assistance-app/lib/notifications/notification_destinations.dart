import 'dart:async';

import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// What opening a notification did.
enum NotificationOpenResult {
  /// Navigated to the destination.
  opened,

  /// No screen for it in this app: show it in the Notification Center.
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

/// Maps destination kinds (`ameer.notification/1`) to this app's screens:
///
/// * `order`, `reservation`: the AMEER conversation where it was made
///   (`conversation_id`; the assistant shows the live status there), else
///   a registered handler for the kind, else the Center.
/// * `conversation`: that conversation.
/// * `restaurant`, `none`, unknown kinds: a registered handler, else the
///   Center.
///
/// Nothing is service-specific: when the app gets an order or restaurant
/// screen, it [register]s a handler for that kind.
final class NotificationDestinations {
  NotificationDestinations({Map<String, NotificationDestinationHandler>? kinds})
    : _kinds = {...?kinds};

  factory NotificationDestinations.standard() => NotificationDestinations();

  static final _safeSegment = RegExp(r'^[A-Za-z0-9_\-:.]{1,128}$');

  /// Kinds whose `conversation_id` is opened first.
  static const _viaConversation = {'order', 'reservation'};

  final Map<String, NotificationDestinationHandler> _kinds;

  void register(String kind, NotificationDestinationHandler handler) =>
      _kinds[kind] = handler;

  static String? _conversationOf(NotificationDestination d) => switch (d.kind) {
    'conversation' => d.conversationId ?? d.id,
    final k when _viaConversation.contains(k) => d.conversationId,
    _ => null,
  };

  /// Whether [n] leads somewhere other than the Center (the list shows a
  /// chevron only then).
  bool canOpen(AmeerNotification n) {
    final d = n.destination;
    final conv = _conversationOf(d);
    if (conv != null) return _safeSegment.hasMatch(conv);
    return _kinds.containsKey(d.kind);
  }

  Future<NotificationOpenResult> open(
    GoRouter router,
    AmeerNotification n,
  ) async {
    final d = n.destination;
    try {
      final conv = _conversationOf(d);
      if (conv != null) {
        if (!_safeSegment.hasMatch(conv)) {
          return NotificationOpenResult.unavailable;
        }
        // The SDK recovers a conversation that is gone on the server.
        unawaited(router.push<void>('/c/$conv'));
        return NotificationOpenResult.opened;
      }
      if (d.kind == 'conversation') return NotificationOpenResult.unavailable;
      final handler = _kinds[d.kind];
      return handler == null
          ? NotificationOpenResult.details
          : await handler(router, n, d);
    } on Object {
      return NotificationOpenResult.unavailable;
    }
  }
}
