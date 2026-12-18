// Proposed incoming-call-v1 (§3, §5): answering an invitation, declining it
// and registering the push token. FIXTURE-BASED: the grant is the voice
// handoff's create fixture; no live backend is involved.
import 'dart:convert';
import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';

import 'gateway_voice_provisioner_test.dart'
    show FixtureAdapter, concretize, fixture, make;

Object? grant() => concretize(fixture('rest/create_session.201.json')['body']);

/// The Engine's voice-calls/v1 fixtures (draft.4, release 869e43f).
const engine = '../../docs/contracts/voice-calls-v1/draft4-869e43f/fixtures';

Map<String, Object?> engineFixture(String path) =>
    jsonDecode(File('$engine/$path').readAsStringSync())
        as Map<String, Object?>;

Map<String, Object?> error(String code) => {
  'error': {'code': code, 'message': 'x'},
};

void main() {
  group('accept (POST /v1/sdk/voice/invitations/{id}/accept)', () {
    test('an answered invitation sends only the draft.2 fields', () async {
      final adapter = FixtureAdapter((_) => (201, grant(), const {}));
      final g = await make(adapter).create(
        languageTag: 'ar',
        chatSessionId: const SessionId('chat_1'),
        conversationId: 'conv_1',
        clientTools: const ['device.flashlight'],
        requestedCapabilities: const ['interactions'],
        invitationId: 'inv_1',
      );
      final req = adapter.requests.single;
      expect(req.path, '/v1/sdk/voice/invitations/inv_1/accept');
      expect(req.data, {
        'language_tag': 'ar',
        'client_tools': ['device.flashlight'],
        'requested_capabilities': ['interactions'],
      });
      expect(g.voiceSessionId, 'vs_FIXTURE01');
    });

    test('the accept 201 (Engine fixture: the create grant plus call_id and '
        'conversation_id) carries the call\'s conversation', () async {
      final accept = engineFixture('valid/accept-response.json');
      final body = {
        ...(grant()! as Map<String, Object?>),
        'call_id': accept['call_id'],
        'conversation_id': accept['conversation_id'],
      };
      final adapter = FixtureAdapter((_) => (201, body, const {}));
      final g = await make(
        adapter,
      ).create(languageTag: 'ar', invitationId: accept['call_id']! as String);
      expect(g.conversationId, 'cv_Q2m9xK4pLr7sT1vW');
      expect(g.toString(), isNot(contains('header.payload.signature')));
    });

    test('an ordinary create has no call conversation', () async {
      final adapter = FixtureAdapter((_) => (201, grant(), const {}));
      final g = await make(adapter).create(languageTag: 'ar');
      expect(g.conversationId, isNull);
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

    test('decline never throws; 410 means already ended', () async {
      status = 404;
      expect(await api.declineIncomingCall('inv_1'), isFalse);
      status = 410;
      expect(await api.declineIncomingCall('inv_1'), isTrue);
    });

    test('push tokens are registered per installation', () async {
      expect(
        await api.registerPushTokens(
          installationId: 'ins_A',
          platform: 'ios',
          tokens: {'apns_voip': 'v', 'apns': 'a'},
        ),
        isTrue,
      );
      final req = adapter.requests.single;
      expect(req.method, 'PUT');
      expect(req.path, '/v1/sdk/push-tokens');
      expect(req.data, {
        'installation_id': 'ins_A',
        'platform': 'ios',
        'tokens': [
          {'kind': 'apns_voip', 'token': 'v'},
          {'kind': 'apns', 'token': 'a'},
        ],
      });
    });

    test('the Android body has the Engine fixture\'s shape', () async {
      final fixture = engineFixture('valid/push-token.android.json');
      await api.registerPushTokens(
        installationId: fixture['installation_id']! as String,
        platform: 'android',
        tokens: {'fcm': 'TEST-FCM-TOKEN-NOT-REAL'},
      );
      final sent = adapter.requests.single.data as Map<String, Object?>;
      // app_version is optional and not sent.
      expect(sent, {...fixture}..remove('app_version'));
    });

    test('registration never throws and skips empty tokens', () async {
      status = 404;
      expect(
        await api.registerPushTokens(
          installationId: 'ins_A',
          platform: 'android',
          tokens: {'fcm': 't'},
        ),
        isFalse,
      );
      expect(
        await api.registerPushTokens(
          installationId: 'ins_A',
          platform: 'android',
          tokens: {'fcm': ''},
        ),
        isFalse,
      );
      expect(adapter.requests, hasLength(1));
    });

    test('unregister deletes this installation', () async {
      expect(await api.unregisterPushTokens('ins_A'), isTrue);
      final req = adapter.requests.single;
      expect(req.method, 'DELETE');
      expect(req.path, '/v1/sdk/push-tokens/ins_A');
      status = 500;
      expect(await api.unregisterPushTokens('ins_A'), isFalse);
    });
  });
}
