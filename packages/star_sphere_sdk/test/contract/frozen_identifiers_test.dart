// Pins the wire, native and on-device identifiers that must never be renamed
// (ADR 0009; the Star Sphere rename changes package and type names only).
//
// * Behaviour: the HTTP headers the SDK sends, the `/v1/sdk/*` paths under
//   the `/nexa/api` base, and the opaque bearer token.
// * Constants: contract ids.
// * Sources (rename-proof: searched across `packages/*`): native channel
//   names, Android namespaces, plugin classes and storage keys.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Capture implements HttpClientAdapter {
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    return ResponseBody.fromString(
      jsonEncode({'items': <Object>[], 'next_cursor': null}),
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final class _OpaqueToken implements StarSphereAuthProvider {
  _OpaqueToken(this.token);
  final String token;

  @override
  Future<SessionCredential> fetchSessionCredential() async => SessionCredential(
    token: token,
    expiresAt: DateTime.now().toUtc().add(const Duration(minutes: 15)),
  );
}

Directory _repoRoot() {
  var dir = Directory.current.absolute;
  while (true) {
    final pubspec = File('${dir.path}/pubspec.yaml');
    if (pubspec.existsSync() &&
        pubspec.readAsStringSync().contains('\nworkspace:')) {
      return dir;
    }
    final parent = dir.parent;
    if (parent.path == dir.path) {
      throw StateError('workspace root not found from ${Directory.current}');
    }
    dir = parent;
  }
}

/// Files under `packages/*/<sub>` with one of [extensions].
List<File> _sources(String sub, List<String> extensions) {
  final packages = Directory('${_repoRoot().path}/packages');
  return [
    for (final pkg in packages.listSync().whereType<Directory>())
      if (Directory('${pkg.path}/$sub').existsSync())
        for (final f in Directory('${pkg.path}/$sub').listSync(recursive: true))
          if (f is File && extensions.any(f.path.endsWith)) f,
  ];
}

void _expectSomewhere(String literal, String sub, List<String> extensions) {
  final hits = [
    for (final f in _sources(sub, extensions))
      if (f.readAsStringSync().contains(literal)) f.path,
  ];
  expect(
    hits,
    isNotEmpty,
    reason: '`$literal` must stay in packages/*/$sub ($extensions)',
  );
}

void main() {
  group('frozen wire identifiers', () {
    tearDown(() async {
      if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    });

    test('headers, /v1/sdk paths under /nexa/api, opaque token', () async {
      // Not an nxs_ token: the SDK must treat tokens as opaque (ADR 0015).
      const token = 'eyJhbGciOiJFZERTQSJ9.opaque-signed-token.sig';
      final client = await StarSphere.initialize(
        config: StarSphereConfig(
          applicationId: 'app_pin',
          gatewayBaseUri: Uri.parse('https://gw.example/nexa/api'),
        ),
        auth: _OpaqueToken(token),
        overrides: NexaOverrides(chatTransport: MockChatTransport()),
      );
      final capture = _Capture();
      client.injector<Dio>().httpClientAdapter = capture;
      await client.api.conversations();
      final r = capture.requests.single;
      expect(r.uri.path, '/nexa/api/v1/sdk/conversations');
      final headers = {
        for (final e in r.headers.entries) e.key.toLowerCase(): e.value,
      };
      expect(headers['authorization'], 'Bearer $token');
      expect(headers['x-nexa-app-id'], 'app_pin');
      expect(headers['x-nexa-sdk-version'], nexaSdkVersion);
      expect(headers['x-nexa-installation-id'], client.installation.id);
      // Exact spelling of the header names as sent.
      expect(
        r.headers.keys,
        containsAll(<String>[
          'X-Nexa-App-Id',
          'X-Nexa-Sdk-Version',
          'X-Nexa-Installation-Id',
        ]),
      );
    });

    test('contract ids', () {
      expect(labeebSdkContractV1, 'labeeb.sdk/1');
      expect(nexaUiSchema, 'nexa.ui/1');
      expect(voiceContractV1, 'nexa.voice.v1');
      expect(clientToolContractV1, 'nexa.client_tool.v1');
      expect(placesContractV1, 'nexa.places.v1');
    });

    test('voice grant defaults: events topic and resume RPC', () {
      final grant = VoiceGrant(
        voiceSessionId: 'vs_pin',
        liveKitUrl: Uri.parse('wss://lk.example'),
        roomName: 'nexa-vs_pin',
        participantIdentity: 'nexa-user-vs_pin',
        participantToken: 'jwt',
        tokenExpiresAt: DateTime.now().add(const Duration(minutes: 5)),
        eventAlgorithm: VoiceEventAlgorithm.ed25519,
        eventKey: Uint8List(32),
        maxSeconds: 60,
      );
      expect(grant.eventsTopic, 'nexa.voice.events');
      expect(grant.resumeRpc, 'nexa.voice.resume');
    });
  });

  group('frozen native identifiers', () {
    test('method and event channel names (Dart and native)', () {
      for (final name in ['nexa_assistant/methods', 'nexa_assistant/events']) {
        _expectSomewhere("'$name'", 'lib', ['.dart']);
        _expectSomewhere('"$name"', 'android', ['.kt']);
      }
      _expectSomewhere("'nexa_realtime/call_audio'", 'lib', ['.dart']);
      _expectSomewhere('"nexa_realtime/call_audio"', 'android', ['.kt']);
      _expectSomewhere('"nexa_realtime/call_audio"', 'ios', ['.swift']);
    });

    test('Android namespaces and plugin classes', () {
      for (final ns in ['com.nexa.assistant', 'com.nexa.realtime']) {
        _expectSomewhere('namespace = "$ns"', 'android', ['.kts']);
      }
      final pubspecs = [
        for (final d in Directory('${_repoRoot().path}/packages').listSync())
          if (File('${d.path}/pubspec.yaml').existsSync())
            File('${d.path}/pubspec.yaml').readAsStringSync(),
      ];
      bool declared(String text) => pubspecs.any((p) => p.contains(text));
      expect(declared('package: com.nexa.assistant'), isTrue);
      expect(declared('pluginClass: NexaAssistantPlugin'), isTrue);
      expect(declared('package: com.nexa.realtime'), isTrue);
      expect(declared('pluginClass: NexaRealtimePlugin'), isTrue);
      _expectSomewhere('class NexaRealtimePlugin', 'ios', ['.swift']);
      // One plugin declaration each: a compatibility shim must stay pure
      // Dart, or the plugin would register twice.
      expect(
        pubspecs.where((p) => p.contains('pluginClass: NexaAssistantPlugin')),
        hasLength(1),
      );
      expect(
        pubspecs.where((p) => p.contains('package: com.nexa.realtime')),
        hasLength(1),
      );
    });

    test('on-device storage keys and persistent ids', () {
      _expectSomewhere("/nexa_media'", 'lib', ['.dart']);
      _expectSomewhere(r'/history_$h.json', 'lib', ['.dart']);
      // Storage of the removed wake / assistant feature: the one-time
      // cleanup must keep deleting exactly these names.
      for (final legacy in [
        'listOf("nexa_assistant", "nexa_voice_setup")',
        'PROFILE_DIR = "nexa_assistant"',
        'KEY_ALIAS = "nexa_assistant_voice_profile"',
        'listOf("voice_setup", "wake_bench", "wake_dry_run", "models")',
      ]) {
        _expectSomewhere(legacy, 'android', ['.kt']);
      }
      // Android notification channel id (renaming creates a second channel).
      _expectSomewhere('CHANNEL = "nexa_call"', 'android', ['.kt']);
      // Voice client_info `sdk` value on the wire.
      _expectSomewhere("'sdk': 'nexa_flutter'", 'lib', ['.dart']);
    });
  });
}
