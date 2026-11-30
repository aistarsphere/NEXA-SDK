// AmeerNotificationsApi on the wire (AMEER Backend `5e6f409`): paths,
// query parameters, strict request bodies, responses and errors.
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/notifications/notification_backend.dart';

import 'fakes.dart' show fakeAuthorized;

void main() {
  late List<http.Request> requests;
  late Map<String, http.Response Function(http.Request)> routes;

  AmeerNotificationsApi api() => AmeerNotificationsApi(
    AmeerApi(
      baseUri: Uri.parse('https://ameer.test/ameer'),
      client: MockClient((req) async {
        requests.add(req);
        final key = '${req.method} ${req.url.path}';
        final h = routes[key];
        return h == null
            ? http.Response('{"error":{"code":"not_found"}}', 404)
            : h(req);
      }),
    ),
  );

  http.Response ok(Object body) => http.Response(
    jsonEncode(body),
    200,
    headers: {'content-type': 'application/json; charset=utf-8'},
  );

  Map<String, Object?> item(String id, int cursor) => {
    'schema': 'ameer.notification/1',
    'id': id,
    'cursor': cursor,
    'type': 'order.accepted',
    'category': 'orders',
    'source': 'maida',
    'title': {'en': 'T', 'ar': 'ع'},
    'body': {'en': 'B', 'ar': 'ن'},
    'resource': null,
    'destination': {'kind': 'none'},
    'data': <String, Object?>{},
    'occurred_at': '2026-11-30T21:30:52.000Z',
    'created_at': '2026-11-30T21:32:52Z',
    'read': false,
    'stale': false,
  };

  setUp(() {
    requests = [];
    routes = {};
  });

  test('history: GET /v1/notifications?limit[&before]', () async {
    routes['GET /ameer/v1/notifications'] = (_) => ok({
      'schema': 'ameer.notification/1',
      'items': [
        item('ntf_b', 3),
        item('ntf_a', 2),
        {'schema': 'x/2', 'id': 'skip'},
      ],
      'cursor': 3,
      'next_before': 2,
      'unread_count': 3,
    });
    final p = await api().history(authorized: fakeAuthorized, before: 9);
    expect(requests.single.url.queryParameters, {'limit': '50', 'before': '9'});
    expect(requests.single.headers['Authorization'], 'Bearer acc_test');
    expect(p.items.map((n) => n.id), ['ntf_b', 'ntf_a']);
    expect((p.cursor, p.nextBefore, p.unreadCount), (3, 2, 3));
  });

  test('sync: after=<cursor>; has_more; next_before null', () async {
    routes['GET /ameer/v1/notifications'] = (_) => ok({
      'schema': 'ameer.notification/1',
      'items': [item('ntf_c', 4)],
      'cursor': 4,
      'has_more': true,
      'unread_count': 2,
    });
    final p = await api().sync(authorized: fakeAuthorized, after: 3);
    expect(requests.single.url.queryParameters, {'after': '3', 'limit': '50'});
    expect((p.cursor, p.hasMore, p.unreadCount), (4, true, 2));
  });

  test('read: {"ids": [...]} or {"all": true} only', () async {
    routes['POST /ameer/v1/notifications/read'] = (_) =>
        ok({'updated': 1, 'unread_count': 2, 'cursor': 99});
    final a = api();
    expect(await a.markRead(authorized: fakeAuthorized, ids: ['ntf_a']), 2);
    await a.markRead(authorized: fakeAuthorized, all: true);
    expect(jsonDecode(requests[0].body), {
      'ids': ['ntf_a'],
    });
    expect(jsonDecode(requests[1].body), {'all': true});
  });

  test('preferences: GET; PUT always sends push', () async {
    final body = {
      'categories': {
        'orders': {'push': false},
        'reservations': {'push': true},
        'assistant': {'push': true},
        'account': {'push': true},
      },
    };
    routes['GET /ameer/v1/notifications/preferences'] = (_) => ok(body);
    routes['PUT /ameer/v1/notifications/preferences'] = (_) => ok(body);
    final a = api();
    final p = await a.preferences(authorized: fakeAuthorized);
    expect(p.push['orders'], isFalse);
    await a.setPreferences(authorized: fakeAuthorized, push: {'orders': false});
    expect(jsonDecode(requests.last.body), {
      'categories': {
        'orders': {'push': false},
      },
    });
  });

  test('device: POST /v1/push/devices with the four fields only', () async {
    routes['POST /ameer/v1/push/devices'] = (_) =>
        ok({'device_id': 'dev_1', 'push_enabled': true});
    await api().register(
      authorized: fakeAuthorized,
      registration: const PushDeviceRegistration(
        platform: 'android',
        token: 'fcm_token_abcdefghijklmnopqrstuvwxyz',
        locale: 'ar',
        appId: 'com.starsphere.ameer',
      ),
    );
    expect(jsonDecode(requests.single.body), {
      'platform': 'android',
      'token': 'fcm_token_abcdefghijklmnopqrstuvwxyz',
      'locale': 'ar',
      'app_id': 'com.starsphere.ameer',
    });
  });

  test('unregister: DELETE /v1/push/devices/current, 204', () async {
    routes['DELETE /ameer/v1/push/devices/current'] = (_) =>
        http.Response('', 204);
    await api().unregister(accessToken: 'acc_last');
    expect(requests.single.headers['Authorization'], 'Bearer acc_last');
    expect(requests.single.body, isEmpty);
  });

  test('errors surface as AmeerApiException with the server code', () async {
    routes['POST /ameer/v1/notifications/read'] = (_) => http.Response(
      jsonEncode({
        'error': {
          'code': 'invalid_request',
          'message': 'Give ids or all=true',
          'retryable': false,
        },
      }),
      400,
    );
    await expectLater(
      api().markRead(authorized: fakeAuthorized),
      throwsA(
        isA<AmeerApiException>()
            .having((e) => e.status, 'status', 400)
            .having((e) => e.code, 'code', 'invalid_request'),
      ),
    );
  });
}
