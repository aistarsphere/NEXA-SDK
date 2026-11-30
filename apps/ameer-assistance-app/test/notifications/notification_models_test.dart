// `ameer.notification/1` parsing: the handoff's examples, push data,
// language fallback, forward compatibility and preferences.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// The order example from the AMEER handoff (§3), verbatim.
const _order = {
  'schema': 'ameer.notification/1',
  'id': 'ntf_fWH8QRu2t_PM_q0e',
  'cursor': 2,
  'type': 'order.accepted',
  'category': 'orders',
  'source': 'maida',
  'title': {'en': 'Order R-000260 accepted', 'ar': 'المطعم قبل طلبك R-000260'},
  'body': {
    'en': 'The restaurant accepted your order.',
    'ar': 'المطعم قبل طلبك وراح يبدي يحضّره.',
  },
  'resource': {
    'type': 'order',
    'id': '808f6994-3b1e-4c55-9a51-2f0d6c1e7a10',
    'version': 2,
    'revision': 2,
    'number': 'R-000260',
    'status': 'ACCEPTED',
    'restaurant_id': '413641aa-6d2f-4e8b-a7c1-0b9e5f3d2c84',
  },
  'destination': {
    'kind': 'order',
    'id': '808f6994-3b1e-4c55-9a51-2f0d6c1e7a10',
    'conversation_id': 'cnv_7Hq2LmXw0aRt',
  },
  'data': {
    'actor': 'RESTAURANT',
    'previous_status': 'PLACED',
    'order_type': 'DELIVERY',
    'payment_status': 'UNPAID',
  },
  'occurred_at': '2026-11-30T21:30:52.000Z',
  'created_at': '2026-11-30T21:32:52Z',
  'read': false,
  'stale': false,
};

void main() {
  test('the handoff order example', () {
    final n = AmeerNotification.fromJson(_order)!;
    expect(n.id, 'ntf_fWH8QRu2t_PM_q0e');
    expect(n.cursor, 2);
    expect(n.type, 'order.accepted');
    expect(n.category, 'orders');
    expect(n.titleIn('ar'), 'المطعم قبل طلبك R-000260');
    expect(n.titleIn('en'), 'Order R-000260 accepted');
    expect(n.resource!.number, 'R-000260');
    expect(n.resource!.version, 2);
    expect(n.destination.kind, 'order');
    expect(n.destination.conversationId, 'cnv_7Hq2LmXw0aRt');
    expect(n.data['actor'], 'RESTAURANT');
    expect(n.occurredAt, DateTime.utc(2026, 11, 30, 21, 30, 52));
    expect(n.createdAt, DateTime.utc(2026, 11, 30, 21, 32, 52));
    expect(n.isUnread, isTrue);
  });

  test('round trip through the device cache', () {
    final n = AmeerNotification.fromJson(_order)!;
    final back = AmeerNotification.fromJson(n.toJson())!;
    expect(back.toJson(), n.toJson());
  });

  test('language: app language, then en, then ar', () {
    final n = AmeerNotification.fromJson({
      ..._order,
      'title': {'ar': 'عربي فقط'},
    })!;
    expect(n.titleIn('fr'), 'عربي فقط');
    expect(n.titleIn('en-US'), 'عربي فقط');
    expect(
      AmeerNotification.fromJson(_order)!.titleIn('ar_IQ'),
      contains('المطعم'),
    );
    expect(
      AmeerNotification.fromJson(_order)!.titleIn('ckb'),
      'Order R-000260 accepted',
    );
  });

  test('forward compatible: unknown fields, kinds, types; null resource', () {
    final n = AmeerNotification.fromJson({
      ..._order,
      'type': 'loyalty.points_added',
      'category': 'loyalty',
      'resource': null,
      'destination': {'kind': 'wallet', 'id': 'w1'},
      'future_field': {'x': 1},
    })!;
    expect(n.resource, isNull);
    expect(n.destination.kind, 'wallet');
    expect(n.category, 'loyalty');
  });

  test('another schema is skipped; a missing id is unusable', () {
    expect(
      AmeerNotification.fromJson({..._order, 'schema': 'ameer.notification/2'}),
      isNull,
    );
    expect(AmeerNotification.fromJson({..._order}..remove('id')), isNull);
  });

  test('stale: never unread', () {
    final n = AmeerNotification.fromJson({..._order, 'stale': true})!;
    expect(n.isUnread, isFalse);
  });

  group('push data (§7)', () {
    const data = {
      'schema': 'ameer.notification/1',
      'notification_id': 'ntf_fWH8QRu2t_PM_q0e',
      'type': 'order.accepted',
      'category': 'orders',
      'cursor': '2',
      'destination_kind': 'order',
      'destination_id': '808f6994-3b1e-4c55-9a51-2f0d6c1e7a10',
      'conversation_id': 'cnv_7Hq2LmXw0aRt',
    };

    test('builds the tap target from string data', () {
      final n = AmeerNotification.fromPush(
        data: data,
        title: 'المطعم قبل طلبك R-000260',
        body: 'b',
      )!;
      expect(n.id, 'ntf_fWH8QRu2t_PM_q0e');
      expect(n.destination.kind, 'order');
      expect(n.destination.id, '808f6994-3b1e-4c55-9a51-2f0d6c1e7a10');
      expect(n.destination.conversationId, 'cnv_7Hq2LmXw0aRt');
      expect(n.titleIn('en'), 'المطعم قبل طلبك R-000260');
    });

    test('empty strings mean absent; no text needed for a tap', () {
      final n = AmeerNotification.fromPush(
        data: {...data, 'destination_id': '', 'conversation_id': ''},
      )!;
      expect(n.destination.id, isNull);
      expect(n.destination.conversationId, isNull);
      expect(n.title.isEmpty, isTrue);
    });

    test('not ours: no notification_id, or another schema', () {
      expect(AmeerNotification.fromPush(data: {'foo': 'bar'}), isNull);
      expect(
        AmeerNotification.fromPush(
          data: {...data, 'schema': 'ameer.notification/2'},
        ),
        isNull,
      );
    });
  });

  test('preferences: an empty object counts as push on', () {
    final p = NotificationPreferences.fromJson({
      'categories': {
        'orders': {'push': false},
        'reservations': <String, Object?>{},
        'assistant': {'push': true},
      },
    });
    expect(p.push, {'orders': false, 'reservations': true, 'assistant': true});
  });
}
