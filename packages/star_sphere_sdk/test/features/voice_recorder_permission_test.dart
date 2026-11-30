// VOICE-20: the voice-message recorder asks for the microphone through the
// host's NexaPermissionHandler (the SDK rule), not through the recording
// plugin's own OS prompt.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Mic implements NexaMicrophoneRecorder {
  int asked = 0;
  @override
  Future<bool> requestPermission() async {
    asked++;
    return true;
  }

  @override
  Future<void> start() async {}
  @override
  Stream<double> get level => const Stream.empty();
  @override
  Future<File?> stop() async => null;
  @override
  Future<void> cancel() async {}
  @override
  Future<void> dispose() async {}
}

final class _Handler implements NexaPermissionHandler {
  _Handler({this.grant = true});
  final bool grant;
  final asked = <NexaPermission>[];
  @override
  Future<bool> request(NexaPermission permission) async {
    asked.add(permission);
    return grant;
  }
}

void main() {
  group('StarSphereVoiceRecorderPort', () {
    test('asks the host request when one is given, never the plugin', () async {
      final mic = _Mic();
      var asked = 0;
      final port = StarSphereVoiceRecorderPort(
        recorder: () => mic,
        requestMicrophone: () async {
          asked++;
          return false;
        },
      );
      expect(await port.requestPermission(), isFalse);
      expect(asked, 1);
      expect(mic.asked, 0);
    });

    test('without a host request it asks the recorder as before', () async {
      final mic = _Mic();
      final port = StarSphereVoiceRecorderPort(recorder: () => mic);
      expect(await port.requestPermission(), isTrue);
      expect(mic.asked, 1);
    });
  });

  group('NexaVoiceController.microphonePermissionRequest', () {
    test('is the host handler\'s microphone request', () async {
      final handler = _Handler(grant: false);
      final client = await StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: fastMock(),
          voiceTransport: MockRealtimeVoiceTransport(),
          voiceProvisioner: MockVoiceProvisioner(),
          permissionHandler: handler,
        ),
      );
      addTearDown(client.dispose);
      final ask = client.voice.microphonePermissionRequest;
      expect(ask, isNotNull);
      expect(await ask!(), isFalse);
      expect(handler.asked, [NexaPermission.microphone]);
    });

    test('is null when the host supplied no handler', () async {
      final client = await StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: fastMock(),
          voiceTransport: MockRealtimeVoiceTransport(),
          voiceProvisioner: MockVoiceProvisioner(),
        ),
      );
      addTearDown(client.dispose);
      expect(client.voice.microphonePermissionRequest, isNull);
    });
  });

  group('chat view', () {
    late Directory tmp;
    setUp(() async {
      tmp = await Directory.systemTemp.createTemp('vm_perm_test');
      SdkTempFiles.root = tmp;
    });
    tearDown(() async {
      SdkTempFiles.root = null;
      if (tmp.existsSync()) await tmp.delete(recursive: true);
    });

    testWidgets('the record button asks the host handler for the microphone', (
      tester,
    ) async {
      final handler = _Handler(grant: false);
      final client = await tester.runAsync(
        () => StarSphere.initialize(
          config: testConfig().copyWith(
            requestedCapabilities: const {
              NexaCapability.textChat,
              NexaCapability.liveVoice,
              NexaCapability.voiceMessages,
            },
          ),
          auth: MockAuthProvider(),
          overrides: NexaOverrides(
            chatTransport: MockChatTransport(
              tokenDelay: Duration.zero,
              thinkDelay: Duration.zero,
              grantedCapabilities: {
                NexaCapability.textChat,
                NexaCapability.voiceMessages,
              },
            ),
            voiceTransport: MockRealtimeVoiceTransport(),
            voiceProvisioner: MockVoiceProvisioner(),
            permissionHandler: handler,
          ),
        ),
      );
      addTearDown(client!.dispose);
      client.injector<SessionManager>().conversationId = 'cnv_1';
      // The SDK's own recorder port (no test port): the default path.
      client.voiceMessages = const StarSphereVoiceMessageOptions();
      await tester.pumpWidget(
        MaterialApp(home: Scaffold(body: client.chatView())),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nexa_composer_mic')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(handler.asked, [NexaPermission.microphone]);
      // Denied by the host: nothing records.
      expect(find.byKey(const Key('nexa_voice_recorder_bar')), findsNothing);
    });
  });
}
