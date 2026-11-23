// The capture-mode fields are experimental in livekit_client 2.13.
// ignore_for_file: experimental_member_use

import 'package:flutter_test/flutter_test.dart';
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:nexa_core/nexa_core.dart';
import 'package:nexa_realtime/nexa_realtime.dart';

final class _Platform implements NexaCallAudioPlatform {
  _Platform(this.facts);
  Map<String, Object?> facts;
  Map<String, String> processing = const {'aec': 'platform'};

  @override
  Future<bool> acquireFocus() async => true;
  @override
  Future<void> releaseFocus() async {}
  @override
  Future<Map<String, Object?>?> state() async => Map.of(facts);
  @override
  Future<String?> reassertCommunicationMode() async => 'in_communication';
}

void main() {
  tearDown(() => NexaAudioProcessingPolicy.devOverride.value = null);

  group('NexaAudioProcessingPolicy', () {
    test('default keeps the engine automatic choice', () {
      final d = const NexaAudioProcessingPolicy().resolve(
        model: 'nubia NX679J',
        android: true,
      );
      expect(d.mode, NexaAudioProcessingMode.automatic);
      expect(d.reason, 'default');
    });

    test('the shipped device list is empty (no unmeasured entries)', () {
      expect(
        NexaAudioProcessingPolicy.defaultSoftwareEchoCancellerDevices,
        isEmpty,
      );
    });

    test('a listed Android device gets the software canceller', () {
      const p = NexaAudioProcessingPolicy(
        softwareEchoCancellerDevices: {'acme phone'},
      );
      final d = p.resolve(model: 'ACME Phone 7', android: true);
      expect(
        d,
        const NexaAudioProcessingDecision(
          NexaAudioProcessingMode.software,
          'device_list',
        ),
      );
      // Not on iOS (voice processing I/O is the only sane path there) and
      // not for other models.
      expect(
        p.resolve(model: 'ACME Phone 7', android: false).mode,
        NexaAudioProcessingMode.automatic,
      );
      expect(
        p.resolve(model: 'Other 1', android: true).mode,
        NexaAudioProcessingMode.automatic,
      );
      expect(
        p.resolve(model: null, android: true).mode,
        NexaAudioProcessingMode.automatic,
      );
    });

    test('an explicit option wins over the device list', () {
      const p = NexaAudioProcessingPolicy(
        mode: NexaAudioProcessingMode.platform,
        softwareEchoCancellerDevices: {'acme'},
      );
      final d = p.resolve(model: 'acme 1', android: true);
      expect(d.mode, NexaAudioProcessingMode.platform);
      expect(d.reason, 'option');
    });

    test('the development override wins over everything', () {
      NexaAudioProcessingPolicy.devOverride.value =
          NexaAudioProcessingMode.software;
      final d = const NexaAudioProcessingPolicy(
        mode: NexaAudioProcessingMode.platform,
      ).resolve(model: 'x', android: true);
      expect(d.mode, NexaAudioProcessingMode.software);
      expect(d.reason, 'dev_override');
    });

    test('parse', () {
      expect(
        NexaAudioProcessingMode.parse('software'),
        NexaAudioProcessingMode.software,
      );
      expect(NexaAudioProcessingMode.parse(''), isNull);
      expect(NexaAudioProcessingMode.parse(null), isNull);
    });
  });

  group('LiveKitAudioSetup.captureFor', () {
    test('automatic is the shipped capture (all modes automatic)', () {
      final c = LiveKitAudioSetup.captureFor(NexaAudioProcessingMode.automatic);
      expect(identical(c, LiveKitAudioSetup.capture), isTrue);
      expect(c.echoCancellationMode, lk.AudioProcessingMode.automatic);
    });

    test('software switches AEC, NS and AGC together', () {
      final c = LiveKitAudioSetup.captureFor(NexaAudioProcessingMode.software);
      expect(c.echoCancellation, isTrue);
      expect(c.noiseSuppression, isTrue);
      expect(c.autoGainControl, isTrue);
      expect(c.echoCancellationMode, lk.AudioProcessingMode.software);
      expect(c.noiseSuppressionMode, lk.AudioProcessingMode.software);
      expect(c.autoGainControlMode, lk.AudioProcessingMode.software);
      expect(c.processing.toMap()['echoCancellationMode'], 'software');
    });

    test('platform never pairs platform AEC with software NS', () {
      final c = LiveKitAudioSetup.captureFor(NexaAudioProcessingMode.platform);
      expect(c.echoCancellationMode, lk.AudioProcessingMode.platform);
      expect(c.noiseSuppressionMode, lk.AudioProcessingMode.platform);
      expect(c.autoGainControlMode, lk.AudioProcessingMode.automatic);
    });
  });

  group('energyDeltaDbfs', () {
    test('mean power over the interval in dBFS', () {
      // 0.01 energy over 1 s of samples = mean square 0.01 = -20 dBFS.
      final db = energyDeltaDbfs(
        energyBefore: 1.0,
        energy: 1.01,
        durationBefore: 10,
        duration: 11,
      );
      expect(db, closeTo(-20, 1e-6));
    });

    test('unavailable is null, never zero', () {
      expect(
        energyDeltaDbfs(
          energyBefore: null,
          energy: 1,
          durationBefore: 0,
          duration: 1,
        ),
        isNull,
      );
      // Counter reset (new track) or no time elapsed.
      expect(
        energyDeltaDbfs(
          energyBefore: 2,
          energy: 1,
          durationBefore: 0,
          duration: 1,
        ),
        isNull,
      );
      expect(
        energyDeltaDbfs(
          energyBefore: 1,
          energy: 1,
          durationBefore: 3,
          duration: 3,
        ),
        isNull,
      );
    });

    test('digital silence is the floor', () {
      expect(
        energyDeltaDbfs(
          energyBefore: 1,
          energy: 1,
          durationBefore: 0,
          duration: 1,
        ),
        -120,
      );
    });
  });

  group('NexaCallAudio processing and capture facts', () {
    test('re-reads the processing on every poll and records changes', () async {
      final platform = _Platform({
        'platform': 'android',
        'model': 'Test',
        'mode': 'in_communication',
        'route': 'speaker',
        'capture': {'source': 'voice_communication', 'vol': 5, 'vol_max': 7},
      });
      var processing = {'aec': 'platform', 'ns': 'platform'};
      final diag = MemoryNexaDiagnostics();
      final audio = NexaCallAudio(
        platform: platform,
        setSpeaker: (_) async {},
        readProcessing: () async => processing,
        diagnostics: diag,
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(audio.dispose);
      await audio.beginCall();
      await audio.afterConnect();
      expect(audio.state.value.capture['source'], 'voice_communication');
      expect(audio.state.value.capture['vol'], '5');
      final state = diag.records.lastWhere((r) => r.$1 == 'voice.audio_state');
      expect(state.$2['model'], 'Test');
      expect(state.$2['cap_vol_max'], '7');
      expect(state.$2['apm_aec'], 'platform');

      // The microphone is republished with the software canceller.
      processing = {'aec': 'software', 'ns': 'software'};
      await audio.refresh();
      expect(audio.state.value.processing['aec'], 'software');
      final changed = diag.records
          .where((r) => r.$1 == 'voice.audio_processing_state')
          .toList();
      expect(changed.last.$2['aec'], 'software');
      final before = changed.length;
      await audio.refresh(); // no change: no new record
      expect(
        diag.records.where((r) => r.$1 == 'voice.audio_processing_state'),
        hasLength(before),
      );
    });

    test('an empty processing read keeps the last known state', () async {
      final platform = _Platform({'platform': 'android', 'route': 'speaker'});
      var processing = <String, String>{'aec': 'platform'};
      final audio = NexaCallAudio(
        platform: platform,
        setSpeaker: (_) async {},
        readProcessing: () async => processing,
        pollInterval: const Duration(hours: 1),
      );
      addTearDown(audio.dispose);
      await audio.beginCall();
      await audio.afterConnect();
      processing = {};
      await audio.refresh();
      expect(audio.state.value.processing['aec'], 'platform');
    });
  });
}
