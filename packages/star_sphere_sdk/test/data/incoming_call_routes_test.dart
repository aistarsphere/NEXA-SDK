// Proposed incoming-call-v1 (§3, §5): answering an invitation, declining it
// and registering the push token. FIXTURE-BASED: the grant is the voice
// handoff's create fixture; no live backend is involved.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';

import 'gateway_voice_provisioner_test.dart'
    show FixtureAdapter, concretize, fixture, make;

Object? grant() => concretize(fixture('rest/create_session.201.json')['body']);

Map<String, Object?> error(String code) => {
  'error': {'code': code, 'message': 'x'},
};

void main() {
  group('accept (POST /v1/sdk/voice/invitations/{id}/accept)', () {
    test('an answered invitation is accepted with the create body', () async {
      final adapter = FixtureAdapter((_) => (201, grant(), const {}));
      final g = await make(adapter).create(
        languageTag: 'ar',
        conversationId: 'conv_1',
        invitationId: 'inv_1',
      );
      final req = adapter.requests.single;
      expect(req.path, '/v1/sdk/voice/invitations/inv_1/accept');
      expect(req.data, {
        'language_tag': 'ar',
        'conversation_id': 'conv_1',
        'tools': true,
      });
      expect(g.voiceSessionId, 'vs_FIXTURE01');
    });

    test('a gateway without the route gets an ordinary create', () async {
      final adapter = FixtureAdapter(
        (o) => o.path.contains('/invitations/')
            ? (404, null, const {})
            : (201, grant(), const {}),
      );
      final g = await make(
        adapter,
      ).create(languageTag: 'ar', invitationId: 'inv_1');
      expect(adapter.requests.map((r) => r.path), [
        '/v1/sdk/voice/invitations/inv_1/accept',
        '/v1/sdk/voice/sessions',
      ]);
      expect(g.voiceSessionId, 'vs_FIXTURE01');
    });

    test('405 also falls back', () async {
      final adapter = FixtureAdapter(
        (o) => o.path.contains('/invitations/')
            ? (405, null, const {})
            : (201, grant(), const {}),
      );
      await make(adapter).create(languageTag: 'en', invitationId: 'inv_1');
      expect(adapter.requests.last.path, '/v1/sdk/voice/sessions');
    });

    for (final (status, code) in [
      (410, 'invitation_ended'),
      (404, 'invitation_not_found'),
    ]) {
      test('$status $code is thrown, no ordinary call', () async {
        final adapter = FixtureAdapter((_) => (status, error(code), const {}));
        await expectLater(
          make(adapter).create(languageTag: 'ar', invitationId: 'inv_1'),
          throwsA(
            isA<ServerException>()
                .having((e) => e.statusCode, 'status', status)
                .having((e) => e.serverCode, 'code', code),
          ),
        );
        expect(adapter.requests, hasLength(1));
      });
    }

    test('the id is one path segment', () async {
      final adapter = FixtureAdapter((_) => (201, grant(), const {}));
      await make(adapter).create(languageTag: 'ar', invitationId: 'a/../b');
      expect(adapter.requests.single.uri.path, isNot(contains('/../')));
    });
  });

  group('decline and push token (REST client)', () {
    late FixtureAdapter adapter;
    late StarSphereSdkClient api;
    var status = 204;

    setUp(() {
      status = 204;
      adapter = FixtureAdapter((_) => (status, null, const {}));
      api = StarSphereSdkClient(
        Dio(BaseOptions(baseUrl: 'https://gw.example'))
          ..httpClientAdapter = adapter,
      );
    });

    test('decline posts an empty body', () async {
      expect(await api.declineIncomingCall('inv_1'), isTrue);
      final req = adapter.requests.single;
      expect(req.method, 'POST');
      expect(req.path, '/v1/sdk/voice/invitations/inv_1/decline');
      expect(req.data, <String, Object?>{});
    });

    test('decline never throws', () async {
      status = 404;
      expect(await api.declineIncomingCall('inv_1'), isFalse);
    });

    test('the push token is registered with its platform and kind', () async {
      expect(
        await api.registerPushToken(
          platform: 'android',
          kind: 'fcm',
          token: 'tok',
        ),
        isTrue,
      );
      final req = adapter.requests.single;
      expect(req.method, 'PUT');
      expect(req.path, '/v1/sdk/push-tokens');
      expect(req.data, {'platform': 'android', 'kind': 'fcm', 'token': 'tok'});
    });

    test('registration never throws and skips an empty token', () async {
      status = 404;
      expect(
        await api.registerPushToken(platform: 'ios', kind: 'voip', token: 't'),
        isFalse,
      );
      expect(
        await api.registerPushToken(platform: 'ios', kind: 'voip', token: ''),
        isFalse,
      );
      expect(adapter.requests, hasLength(1));
    });

    test('unregister deletes this installation\'s tokens', () async {
      expect(await api.unregisterPushTokens(), isTrue);
      final req = adapter.requests.single;
      expect(req.method, 'DELETE');
      expect(req.path, '/v1/sdk/push-tokens');
      status = 500;
      expect(await api.unregisterPushTokens(), isFalse);
    });
  });
}
