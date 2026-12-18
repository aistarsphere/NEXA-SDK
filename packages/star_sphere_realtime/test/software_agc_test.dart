// Software AGC off on listed Android devices when the platform echo
// canceller is active (docs/voice/MIC_DISTORTION_2026-11-26.md, phase 5).
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';

const _platform = {'aec': 'platform', 'ns': 'platform', 'agc': 'software'};
const _nubia = 'nubia NX679J';

void main() {
  group('LiveKitAudioSetup.platformAecCapture', () {
    test('only the AGC differs from the call capture options', () {
      const a = LiveKitAudioSetup.platformAecCapture;
      const c = LiveKitAudioSetup.capture;
      expect(a.autoGainControl, isFalse);
      expect(c.autoGainControl, isTrue, reason: 'publish default unchanged');
      expect(a.echoCancellation, c.echoCancellation);
      expect(a.noiseSuppression, c.noiseSuppression);
      expect(a.highPassFilter, c.highPassFilter);
      expect(a.echoCancellationMode, c.echoCancellationMode);
      expect(a.noiseSuppressionMode, c.noiseSuppressionMode);
      expect(a.autoGainControlMode, c.autoGainControlMode);
      expect(a.typingNoiseDetection, c.typingNoiseDetection);
    });

    test('the default build drops the AGC (A/B flag off)', () {
      expect(LiveKitAudioSetup.softwareAgcWithPlatformAec, isFalse);
    });
  });

  group('NexaAudioProcessingPolicy.disablesSoftwareAgc', () {
    const policy = NexaAudioProcessingPolicy();
    bool decide({
      String? model = _nubia,
      bool android = true,
      NexaAudioProcessingMode mode = NexaAudioProcessingMode.automatic,
      Map<String, String> state = _platform,
      NexaAudioProcessingPolicy p = policy,
    }) => p.disablesSoftwareAgc(
      model: model,
      android: android,
      mode: mode,
      state: state,
    );

    test('only the measured device is listed', () {
      expect(NexaAudioProcessingPolicy.defaultNoSoftwareAgcDevices, {
        'nubia nx679j',
      });
    });

    test('listed Android device + automatic + platform AEC: AGC off', () {
      expect(decide(), isTrue);
    });

    test('other phones keep the AGC (not measured)', () {
      expect(decide(model: 'samsung SM-A515F'), isFalse);
      expect(decide(model: null), isFalse);
    });

    test('a host can list more devices', () {
      const p = NexaAudioProcessingPolicy(noSoftwareAgcDevices: {'acme'});
      expect(decide(model: 'ACME Phone', p: p), isTrue);
      expect(decide(p: p), isFalse, reason: 'replaces the default list');
    });

    test('never on iOS', () => expect(decide(android: false), isFalse));

    test('not for forced modes', () {
      for (final m in NexaAudioProcessingMode.values) {
        if (m == NexaAudioProcessingMode.automatic) continue;
        expect(decide(mode: m), isFalse, reason: m.wire);
      }
    });

    test('not when the engine resolved the software canceller', () {
      expect(
        decide(state: const {'aec': 'software', 'agc': 'software'}),
        isFalse,
      );
    });

    test('nothing to do when the AGC is already off or unknown', () {
      expect(
        decide(state: const {'aec': 'platform', 'agc': 'disabled'}),
        isFalse,
      );
      expect(decide(state: const {}), isFalse);
    });

    test('the list is part of policy equality', () {
      expect(
        const NexaAudioProcessingPolicy(noSoftwareAgcDevices: {}),
        isNot(policy),
      );
    });
  });

  group('disableSoftwareAgcOnPlatformAec', () {
    bool platformAec(Map<String, String> s) =>
        s['aec'] == 'platform' && s['agc'] == 'software';

    test('applies once and reports the read-back', () async {
      var applied = 0;
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: platformAec,
        state: _platform,
        apply: () async => applied++,
        read: () async => {..._platform, 'agc': 'disabled'},
        keepSoftwareAgc: false,
      );
      expect(applied, 1);
      expect(out.result, 'off');
      expect(out.state['agc'], 'disabled');
      expect(out.state['aec'], 'platform', reason: 'echo canceller untouched');
    });

    test('waits for the engine read-back after a publish', () async {
      var reads = 0;
      var applied = 0;
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: platformAec,
        state: const {},
        apply: () async => applied++,
        read: () async {
          reads++;
          if (reads < 2) return const {};
          return applied == 0 ? _platform : {..._platform, 'agc': 'disabled'};
        },
        keepSoftwareAgc: false,
        retryDelay: Duration.zero,
      );
      expect(applied, 1);
      expect(out.result, 'off');
    });

    test('no read-back at all: undecided, nothing applied', () async {
      var applied = 0;
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: platformAec,
        state: const {},
        apply: () async => applied++,
        read: () async => const {},
        keepSoftwareAgc: false,
        retryDelay: Duration.zero,
      );
      expect(applied, 0);
      expect(out.result, 'undecided');
    });

    test('does nothing when not needed', () async {
      var applied = 0;
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: (_) => false,
        state: _platform,
        apply: () async => applied++,
        read: () async => const {},
        keepSoftwareAgc: false,
      );
      expect(applied, 0);
      expect(out.result, isNull);
      expect(out.state, _platform);
    });

    test('the A/B flag keeps the AGC', () async {
      var applied = 0;
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: platformAec,
        state: _platform,
        apply: () async => applied++,
        read: () async => const {},
        keepSoftwareAgc: true,
      );
      expect(applied, 0);
      expect(out.result, isNull);
    });

    test('an engine that keeps the AGC is reported, not hidden', () async {
      final out = await disableSoftwareAgcOnPlatformAec(
        decide: platformAec,
        state: _platform,
        apply: () async {},
        read: () async => _platform,
        keepSoftwareAgc: false,
      );
      expect(out.result, 'not_applied');
    });

    test(
      'a failing apply never throws (the microphone keeps working)',
      () async {
        final out = await disableSoftwareAgcOnPlatformAec(
          decide: platformAec,
          state: _platform,
          apply: () async => throw StateError('engine'),
          read: () async => const {},
          keepSoftwareAgc: false,
        );
        expect(out.result, 'failed_StateError');
        expect(out.state, _platform);
      },
    );
  });
}
