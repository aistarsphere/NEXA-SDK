import 'dart:async';

import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';

/// DEVELOPMENT BUILDS ONLY: sample `ameer.notification/1` items (several
/// services, priorities, destinations, an expired one), for the Center's
/// debug menu. Sample data, not real records; never in production builds
/// (the caller checks `ExampleConfig.devTools`).
List<(String, void Function())> devNotificationActions(
  AmeerNotificationService service, {
  required bool arabic,
  String? conversationId,
}) => [
  (
    arabic ? 'إضافة إشعارات تجريبية' : 'Add sample notifications',
    () => service.debugAdd(
      devSampleNotifications(arabic: arabic, conversationId: conversationId),
    ),
  ),
  (
    arabic ? 'محاكاة إشعار أثناء فتح التطبيق' : 'Simulate push while open',
    () => service.debugSimulateForeground(
      _sample(
        id: 'dev_fg_${DateTime.now().millisecondsSinceEpoch}',
        at: DateTime.now().toUtc(),
        priority: 'high',
        category: 'order',
        title: arabic ? 'طلبك جاهز' : 'Your order is ready',
        body: arabic
            ? 'يمكنك استلام الطلب الآن (بيانات تجريبية).'
            : 'You can pick it up now (sample data).',
        status: {
          'code': 'ready',
          'label': arabic ? 'جاهز' : 'Ready',
          'tone': 'success',
        },
        resource: {'type': 'order', 'id': 'dev-1042', 'service': 'restaurant'},
      ),
    ),
  ),
  (
    arabic ? 'طباعة رمز الإشعارات في السجل' : 'Log push token',
    () => unawaited(service.debugLogPushToken()),
  ),
];

List<AmeerNotification> devSampleNotifications({
  required bool arabic,
  String? conversationId,
}) {
  final now = DateTime.now().toUtc();
  String t(String en, String ar) => arabic ? ar : en;
  return [
    _sample(
      id: 'dev_order_status',
      at: now.subtract(const Duration(minutes: 3)),
      priority: 'high',
      category: 'order',
      title: t('Order #1042 is on its way', 'الطلب رقم 1042 في الطريق'),
      body: t(
        'The driver left the restaurant. Estimated arrival in 20 minutes.',
        'غادر السائق المطعم. الوصول المتوقع خلال 20 دقيقة.',
      ),
      status: {
        'code': 'out_for_delivery',
        'label': t('On the way', 'في الطريق'),
        'tone': 'info',
      },
      resource: {
        'type': 'order',
        'id': 'dev-1042',
        'service': 'restaurant',
        'label': t('Order #1042', 'الطلب 1042'),
      },
    ),
    _sample(
      id: 'dev_reply',
      at: now.subtract(const Duration(minutes: 40)),
      category: 'chat',
      title: t('AMEER replied', 'ردّ أمير'),
      body: t(
        'I found three tables for four tonight. Want me to book one?',
        'وجدت ثلاث طاولات لأربعة أشخاص الليلة. هل أحجز واحدة؟',
      ),
      destination: conversationId == null
          ? {'kind': 'chat'}
          : {'kind': 'conversation', 'id': conversationId},
    ),
    _sample(
      id: 'dev_payment',
      at: now.subtract(const Duration(hours: 3)),
      priority: 'urgent',
      category: 'payment',
      title: t('Payment failed', 'فشل الدفع'),
      body: t(
        'We could not charge your card for the clinic appointment.',
        'تعذّر خصم المبلغ من بطاقتك لموعد العيادة.',
      ),
      status: {
        'code': 'payment_failed',
        'label': t('Action needed', 'يتطلب إجراء'),
        'tone': 'error',
      },
      resource: {
        'type': 'appointment',
        'id': 'dev-77',
        'service': 'clinic',
        'label': t('Appointment', 'موعد'),
      },
    ),
    _sample(
      id: 'dev_reservation',
      at: now.subtract(const Duration(days: 1, hours: 2)),
      category: 'reservation',
      title: t('Reservation confirmed', 'تم تأكيد الحجز'),
      body: t(
        'Friday 8:30 PM, table for 4.',
        'الجمعة 8:30 مساءً، طاولة لأربعة أشخاص.',
      ),
      status: {
        'code': 'confirmed',
        'label': t('Confirmed', 'مؤكد'),
        'tone': 'success',
      },
      resource: {
        'type': 'reservation',
        'id': 'dev-r-9',
        'service': 'restaurant',
      },
      read: true,
    ),
    _sample(
      id: 'dev_settings',
      at: now.subtract(const Duration(days: 3)),
      priority: 'low',
      category: 'account',
      title: t('Choose your assistant voice', 'اختر صوت مساعدك'),
      body: t(
        'You can change how AMEER sounds in Settings.',
        'يمكنك تغيير صوت أمير من الإعدادات.',
      ),
      destination: {'kind': 'route', 'path': '/settings'},
      read: true,
    ),
    _sample(
      id: 'dev_expired',
      at: now.subtract(const Duration(days: 9)),
      category: 'promotion',
      title: t('Weekend offer', 'عرض نهاية الأسبوع'),
      body: t(
        '20% off delivery this weekend.',
        'خصم 20٪ على التوصيل في نهاية هذا الأسبوع.',
      ),
      expiresAt: now.subtract(const Duration(days: 2)),
      destination: {'kind': 'chat'},
    ),
  ];
}

AmeerNotification _sample({
  required String id,
  required DateTime at,
  required String title,
  required String body,
  String priority = 'normal',
  String? category,
  Map<String, Object?>? status,
  Map<String, Object?>? resource,
  Map<String, Object?>? destination,
  DateTime? expiresAt,
  bool read = false,
}) => AmeerNotification.fromJson({
  'id': id,
  'type': '${category ?? 'general'}.sample',
  'category': category,
  'priority': priority,
  'title': title,
  'body': body,
  'status': status,
  'resource': resource,
  'destination': destination,
  'created_at': at.toIso8601String(),
  'expires_at': expiresAt?.toIso8601String(),
  'read_at': read ? at.toIso8601String() : null,
})!;
