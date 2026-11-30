import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/notifications/notification_models.dart';

void main() {
  group('AmeerNotification.fromJson', () {
    test('full history item', () {
      final n = AmeerNotification.fromJson({
        'id': 'ntf_1',
        'type': 'order.status_changed',
        'category': 'order',
        'priority': 'high',
        'title': 'Order ready',
        'body': 'Pick it up',
        'status': {'code': 'ready', 'label': 'جاهز', 'tone': 'success'},
        'resource': {'type': 'order', 'id': '42', 'service': 'restaurant'},
        'destination': {'kind': 'resource'},
        'created_at': '2026-11-30T10:00:00Z',
        'read_at': null,
        'expires_at': '2026-12-01T10:00:00Z',
        'some_future_field': {'x': 1},
      })!;
      expect(n.id, 'ntf_1');
      expect(n.priority, NotificationPriority.high);
      expect(n.status!.display, 'جاهز');
      expect(n.status!.tone, NotificationTone.success);
      expect(n.resource!.service, 'restaurant');
      expect(n.destination!.kind, 'resource');
      expect(n.isRead, isFalse);
      expect(n.createdAt, DateTime.utc(2026, 11, 30, 10));
      expect(n.isExpired(DateTime.utc(2026, 12, 2)), isTrue);
      expect(n.isExpired(DateTime.utc(2026, 11, 30, 12)), isFalse);
    });

    test('unknown enum values fall back; missing id or text is rejected', () {
      final n = AmeerNotification.fromJson({
        'id': 'a',
        'title': 'T',
        'priority': 'stellar',
        'status': {'code': 'x', 'tone': 'neon'},
      })!;
      expect(n.priority, NotificationPriority.normal);
      expect(n.status!.tone, NotificationTone.neutral);
      expect(n.type, 'general');
      expect(AmeerNotification.fromJson({'title': 'no id'}), isNull);
      expect(AmeerNotification.fromJson({'id': 'x'}), isNull);
    });

    test('round trip through toJson', () {
      final n = AmeerNotification.fromJson({
        'id': 'r',
        'title': 'T',
        'body': 'B',
        'destination': {
          'kind': 'conversation',
          'id': 'c1',
          'params': {'a': 1},
        },
        'created_at': '2026-11-30T10:00:00Z',
        'read_at': '2026-11-30T11:00:00Z',
      })!;
      final back = AmeerNotification.fromJson(n.toJson())!;
      expect(back.toJson(), n.toJson());
      expect(back.destination!.params, {'a': '1'});
      expect(back.isRead, isTrue);
    });
  });

  group('AmeerNotification.fromPush (FCM data: string values)', () {
    test('structured payload as a JSON string', () {
      final n = AmeerNotification.fromPush(
        messageId: 'm1',
        data: {
          'ameer_notification': jsonEncode({
            'id': 'ntf_9',
            'title': 'Hi',
            'recipient_id': 'usr_1',
            'created_at': '2026-11-30T09:00:00Z',
          }),
        },
      )!;
      expect(n.id, 'ntf_9');
      expect(n.recipientId, 'usr_1');
    });

    test('flat keys with nested JSON strings and epoch millis', () {
      final n = AmeerNotification.fromPush(
        data: {
          'notification_id': 'ntf_2',
          'priority': 'urgent',
          'destination': '{"kind":"conversation","id":"conv_1"}',
          'status': '{"code":"late","tone":"warning"}',
          'created_at': '1764496800000',
        },
        title: 'System title',
        body: 'System body',
      )!;
      expect(n.id, 'ntf_2');
      expect(n.title, 'System title', reason: 'falls back to notification');
      expect(n.priority, NotificationPriority.urgent);
      expect(n.destination!.id, 'conv_1');
      expect(n.status!.tone, NotificationTone.warning);
      expect(n.createdAt.millisecondsSinceEpoch, 1764496800000);
    });

    test('a plain FCM notification without AMEER data still shows', () {
      final n = AmeerNotification.fromPush(
        data: const {},
        messageId: '0:123',
        title: 'Hello',
        sentAt: DateTime.utc(2026, 11, 30),
      )!;
      expect(n.id, '0:123');
      expect(n.destination, isNull);
      expect(n.createdAt, DateTime.utc(2026, 11, 30));
    });

    test('bare destination kind', () {
      final n = AmeerNotification.fromPush(
        data: {'id': 'x', 'title': 't', 'destination': 'chat'},
      )!;
      expect(n.destination!.kind, 'chat');
    });
  });
}
