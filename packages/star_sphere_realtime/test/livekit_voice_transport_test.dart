// The LiveKit engine needs a platform WebRTC implementation, so a real room
// join is exercised on a simulator (the AMEER app's integration_test, aistarsphere/ameer).
// These tests cover the transport's guards that run before the engine.
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' show ConnectionQuality;
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';

VoiceGrant grant({Duration ttl = const Duration(minutes: 5)}) => VoiceGrant(
  voiceSessionId: 'vs',
  liveKitUrl: Uri.parse('ws://127.0.0.1:1'),
  participantToken: 't',
  roomName: 'r',
  participantIdentity: 'u',
  tokenExpiresAt: DateTime.now().add(ttl),
  eventAlgorithm: VoiceEventAlgorithm.ed25519,
  eventKey: Uint8List(32),
  maxSeconds: 60,
);

void main() {
  group('LiveKitVoiceTransport guards', () {
    test('refuses a join token expired beyond the ±60 s skew', () async {
      var roomsCreated = 0;
      final t = LiveKitVoiceTransport(
        logger: const NoopNexaLogger(),
        roomFactory: () {
          roomsCreated++;
          throw StateError('must not be called');
        },
      );
      await expectLater(
        t.connect(grant(ttl: -const Duration(seconds: 61))),
        throwsA(isA<SessionExpiredException>()),
      );
      expect(roomsCreated, 0);
      expect(t.isMicrophoneEnabled, isFalse);
      await t.dispose();
    });

    test('microphone toggle without a room is a transport error', () async {
      final t = LiveKitVoiceTransport(logger: const NoopNexaLogger());
      await expectLater(
        t.setMicrophoneEnabled(enabled: true),
        throwsA(isA<TransportException>()),
      );
      await t.disconnect(); // no-op when not connected
      await t.dispose();
      await t.dispose(); // idempotent
      expect(() => t.interrupt(), throwsA(isA<NotInitializedException>()));
    });

    test('audio setup is voice-only (no video, speech capture options)', () {
      final options = LiveKitAudioSetup.roomOptions();
      expect(options.adaptiveStream, isFalse);
      expect(options.dynacast, isFalse);
      expect(options.defaultAudioCaptureOptions.echoCancellation, isTrue);
      expect(options.defaultAudioCaptureOptions.noiseSuppression, isTrue);
      expect(options.defaultAudioCaptureOptions.autoGainControl, isTrue);
      expect(
        options.defaultAudioOutputOptions.speakerOn,
        isNull,
        reason: 'a per-room speakerOn resets the user choice on rejoin',
      );
    });
  });

  test('server-measured poor/lost media quality counts as weak network', () {
    expect(isWeakConnectionQuality(ConnectionQuality.lost), isTrue);
    expect(isWeakConnectionQuality(ConnectionQuality.poor), isTrue);
    expect(isWeakConnectionQuality(ConnectionQuality.good), isFalse);
    expect(isWeakConnectionQuality(ConnectionQuality.excellent), isFalse);
    expect(isWeakConnectionQuality(ConnectionQuality.unknown), isFalse);
  });
}
