import 'dart:async';

import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/push_messaging.dart';

/// DEVELOPMENT BUILDS ONLY: sample `ameer.notification/1` items for the
/// Center's debug menu. Sample data, not real records: kept on this device
/// only (the backend ignores their ids); never in production builds (the
/// caller checks `ExampleConfig.devTools`).
List<(String, void Function())> devNotificationActions(
  AmeerNotificationService service, {
  required bool arabic,
  String? conversationId,
}) => [
  (
    arabic ? 'إضافة إشعارات تجريبية' : 'Add sample notifications',
    () => service.debugAdd(devSampleNotifications(conversationId)),
  ),
  (
    arabic ? 'محاكاة إشعار أثناء فتح التطبيق' : 'Simulate push while open',
    () => service.debugSimulateForeground(
      PushMessage(
        // The data keys AMEER Backend sends (all strings).
        data: {
          'schema': ameerNotificationSchema,
          'notification_id': 'dev_fg_${DateTime.now().millisecondsSinceEpoch}',
          'type': 'order.ready',
          'category': 'orders',
          'cursor': '0',
          'destination_kind': 'order',
          'destination_id': 'dev-order-1',
          'conversation_id': conversationId ?? '',
        },
        title: arabic ? 'طلبك جاهز (تجريبي)' : 'Your order is ready (sample)',
        body: arabic
            ? 'يمكنك استلام الطلب الآن. بيانات تجريبية.'
            : 'You can pick it up now. Sample data.',
        sentAt: DateTime.now().toUtc(),
      ),
    ),
  ),
  (
    arabic ? 'طباعة رمز الإشعارات في السجل' : 'Log push token',
    () => unawaited(service.debugLogPushToken()),
  ),
];

List<AmeerNotification> devSampleNotifications(String? conversationId) {
  final now = DateTime.now().toUtc();
  return [
    _sample(
      id: 'dev_order_accepted',
      at: now.subtract(const Duration(minutes: 3)),
      type: 'order.accepted',
      category: 'orders',
      title: (
        'Order R-000001 accepted (sample)',
        'المطعم قبل طلبك R-000001 (تجريبي)',
      ),
      body: (
        'The restaurant accepted your order.',
        'المطعم قبل طلبك وراح يبدي يحضّره.',
      ),
      resource: {'type': 'order', 'id': 'dev-order-1', 'number': 'R-000001'},
      destination: {
        'kind': 'order',
        'id': 'dev-order-1',
        'conversation_id': ?conversationId,
      },
    ),
    _sample(
      id: 'dev_order_preparing_stale',
      at: now.subtract(const Duration(minutes: 5)),
      type: 'order.preparing',
      category: 'orders',
      title: (
        'Order R-000001 is being prepared (sample)',
        'طلبك R-000001 قيد التحضير (تجريبي)',
      ),
      body: ('The restaurant is preparing your order.', 'المطعم يحضّر طلبك.'),
      resource: {'type': 'order', 'id': 'dev-order-1', 'number': 'R-000001'},
      destination: {'kind': 'order', 'id': 'dev-order-1'},
      stale: true,
    ),
    _sample(
      id: 'dev_reservation_modified',
      at: now.subtract(const Duration(days: 1, hours: 2)),
      type: 'reservation.modified',
      category: 'reservations',
      title: (
        'Booking RSV-000001 changed (sample)',
        'تغيّر حجزك RSV-000001 (تجريبي)',
      ),
      body: (
        'The restaurant changed your booking: now 20:30.',
        'المطعم غيّر حجزك: صار الساعة 20:30.',
      ),
      resource: {
        'type': 'reservation',
        'id': 'dev-rsv-1',
        'number': 'RSV-000001',
      },
      destination: {'kind': 'reservation', 'id': 'dev-rsv-1'},
      read: true,
    ),
    _sample(
      id: 'dev_restaurant',
      at: now.subtract(const Duration(days: 3)),
      type: 'restaurant.sample',
      category: 'account',
      title: (
        'A restaurant you like is open (sample)',
        'مطعم تحبه مفتوح الآن (تجريبي)',
      ),
      body: (
        'No screen for restaurants yet: this opens here.',
        'لا توجد شاشة للمطاعم بعد: يُفتح هنا.',
      ),
      destination: {'kind': 'restaurant', 'id': 'dev-restaurant-1'},
      read: true,
    ),
  ];
}

AmeerNotification _sample({
  required String id,
  required DateTime at,
  required String type,
  required String category,
  required (String, String) title,
  required (String, String) body,
  required Map<String, Object?> destination,
  Map<String, Object?>? resource,
  bool read = false,
  bool stale = false,
}) => AmeerNotification.fromJson({
  'schema': ameerNotificationSchema,
  'id': id,
  'type': type,
  'category': category,
  'source': 'dev',
  'title': {'en': title.$1, 'ar': title.$2},
  'body': {'en': body.$1, 'ar': body.$2},
  'resource': resource,
  'destination': destination,
  'occurred_at': at.toIso8601String(),
  'created_at': at.toIso8601String(),
  'read': read,
  'stale': stale,
})!;
