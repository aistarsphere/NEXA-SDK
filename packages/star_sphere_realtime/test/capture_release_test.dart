// Microphone release after a call (Huawei "mic reopens after end",
// MIC_DISTORTION_FIX_2026-11-26 item 5). Real capture needs a device; these
// tests pin the SDK side: the explicit engine stop on Android only, and a
// join that was in flight when the call was torn down never joins.
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';

/// Blocks the first platform read until [gate] completes (a slow device
/// read while the user taps "end").
final class _SlowPlatform implements NexaCallAudioPlatform {
  final gate = Completer<void>();
  bool entered = false;

  @override
  Future<Map<String, Object?>?> state() async {
    entered = true;
    await gate.future;
    return {'platform': 'android', 'model': 'test'};
  }

  @override
  Future<String?> reassertCommunicationMode() async => null;
  @override
  Future<bool> acquireFocus() async => true;
  @override
  Future<void> releaseFocus() async {}
}

final class _CountingRelease extends LocalCaptureRelease {
  int calls = 0;
  @override
  Future<void> release() async => calls++;
}

VoiceGrant _grant() => VoiceGrant(
  voiceSessionId: 'vs',
  liveKitUrl: Uri.parse('ws://127.0.0.1:1'),
  participantToken: 't',
  roomName: 'r',
  participantIdentity: 'u',
  tokenExpiresAt: DateTime.now().add(const Duration(minutes: 5)),
  eventAlgorithm: VoiceEventAlgorithm.ed25519,
  eventKey: Uint8List(32),
  maxSeconds: 60,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LocalCaptureRelease', () {
    final calls = <MethodCall>[];
    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(LocalCaptureRelease.channel, (call) async {
            calls.add(call);
            return null;
          });
    });
    tearDown(
      () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(LocalCaptureRelease.channel, null),
    );

    test('Android: asks the engine to stop the prewarmed capture', () async {
      await const LocalCaptureRelease(
        platform: TargetPlatform.android,
      ).release();
      expect(calls.map((c) => c.method), ['stopLocalRecording']);
    });

    test('iOS: nothing is sent (unconditional stop there)', () async {
      await const LocalCaptureRelease(platform: TargetPlatform.iOS).release();
      expect(calls, isEmpty);
    });

    test('a platform error is swallowed', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(
            LocalCaptureRelease.channel,
            (call) async => throw PlatformException(code: 'stopLocalRecording'),
          );
      await const LocalCaptureRelease(
        platform: TargetPlatform.android,
      ).release();
    });
  });

  test('a join in flight when the call is torn down never joins', () async {
    final platform = _SlowPlatform();
    var rooms = 0;
    final release = _CountingRelease();
    final t = LiveKitVoiceTransport(
      logger: const NoopNexaLogger(),
      devicePlatform: platform,
      captureRelease: release,
      ignoreLoopbackNetworks: false,
      roomFactory: () {
        rooms++;
        throw StateError('no room may be created after the end');
      },
    );
    final join = t.connect(_grant());
    await Future<void>.delayed(Duration.zero);
    expect(platform.entered, isTrue);
    await t.disconnect(); // the user ends while the join is starting
    platform.gate.complete();
    await expectLater(join, throwsA(isA<CancelledException>()));
    expect(rooms, 0);
    expect(t.room, isNull);
    await t.dispose();
  });
}
