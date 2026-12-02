import 'dart:math' as math;

import 'package:flutter/foundation.dart';

/// Which echo canceller / noise suppressor the call's microphone uses.
///
/// The engine (LiveKit's WebRTC fork) runs **one** echo canceller per path:
/// either the platform's (Android `AcousticEchoCanceler` / `NoiseSuppressor`
/// effects on the voice-communication capture; iOS voice processing I/O) or
/// WebRTC's software APM (AEC3 + NS). Echo cancellation and noise
/// suppression are always switched together: the engine rejects platform
/// echo cancellation with software noise suppression.
enum NexaAudioProcessingMode {
  /// The engine decides: the platform implementation when the device offers
  /// one (the shipped behaviour), software otherwise.
  automatic,

  /// Force the platform implementation (diagnostics / A-B tests only).
  platform,

  /// Force WebRTC's software APM (AEC3 + NS + AGC). On Android the capture
  /// stays on the voice-communication source, so the device's audio HAL may
  /// still apply its own processing below WebRTC; that part cannot be read.
  software,

  /// No echo cancellation and no noise suppression (gain control stays).
  /// **Diagnostics only**: the control run that measures the raw echo, so
  /// the other modes' suppression can be stated as a difference. Never
  /// chosen by the policy itself.
  off;

  /// Short form for diagnostics.
  String get wire => name;

  static NexaAudioProcessingMode? parse(String? value) {
    for (final m in values) {
      if (m.name == value) return m;
    }
    return null;
  }
}

/// The mode used for one call and why.
@immutable
final class NexaAudioProcessingDecision {
  const NexaAudioProcessingDecision(this.mode, this.reason);

  final NexaAudioProcessingMode mode;

  /// `default`, `option`, `device_list` or `dev_override`.
  final String reason;

  @override
  bool operator ==(Object other) =>
      other is NexaAudioProcessingDecision &&
      other.mode == mode &&
      other.reason == reason;

  @override
  int get hashCode => Object.hash(mode, reason);

  @override
  String toString() => '${mode.wire} ($reason)';
}

/// Capability-aware choice of [NexaAudioProcessingMode] for the device.
///
/// * [mode] is the host's choice ([NexaAudioProcessingMode.automatic] by
///   default: no change from the shipped behaviour).
/// * With [NexaAudioProcessingMode.automatic], Android devices matched by
///   [softwareEchoCancellerDevices] use the software path instead (devices
///   whose platform echo canceller is measured to be broken). The list is
///   empty until a device measurement justifies an entry
///   (`docs/voice/AUDIO_AEC_INVESTIGATION_2026-11-23.md`).
/// * Development builds can override everything with [devOverride] (debug
///   panel) or the build flag `NEXA_AUDIO_PROCESSING=automatic|platform|
///   software`.
/// * Android devices matched by [noSoftwareAgcDevices] drop WebRTC's
///   software AGC once the platform echo canceller is active
///   ([disablesSoftwareAgc]): devices whose platform path is measured to
///   level the voice already.
@immutable
final class NexaAudioProcessingPolicy {
  const NexaAudioProcessingPolicy({
    this.mode = NexaAudioProcessingMode.automatic,
    this.softwareEchoCancellerDevices = defaultSoftwareEchoCancellerDevices,
    this.noSoftwareAgcDevices = defaultNoSoftwareAgcDevices,
  });

  final NexaAudioProcessingMode mode;

  /// Lower-case `"manufacturer model"` prefixes (as the call-audio plugin
  /// reports the model, e.g. `"nubia nx679j"`).
  final Set<String> softwareEchoCancellerDevices;

  /// Measured-broken platform echo cancellers. Empty: no device has been
  /// measured as broken yet.
  static const Set<String> defaultSoftwareEchoCancellerDevices = {};

  /// Lower-case `"manufacturer model"` prefixes whose platform (HAL) echo
  /// canceller path levels the voice itself, so WebRTC's software AGC on
  /// top only adds gain wander and lifts noise / residual echo.
  final Set<String> noSoftwareAgcDevices;

  /// Measured devices only (docs/voice/MIC_DISTORTION_2026-11-26.md). Not
  /// extended to every Android phone: where the platform path does not
  /// level the voice, the software AGC is the only make-up gain (+11 dB
  /// measured on quiet input).
  static const Set<String> defaultNoSoftwareAgcDevices = {'nubia nx679j'};

  /// Whether the running microphone should switch to
  /// `LiveKitAudioSetup.platformAecCapture`: a listed Android device, the
  /// automatic mode, and the engine read-back ([state], keys of
  /// `readLiveKitAudioProcessing`) shows the platform echo canceller with
  /// the software AGC. Never on iOS, never for a forced mode, and not when
  /// the engine fell back to its software canceller.
  bool disablesSoftwareAgc({
    required String? model,
    required bool android,
    required NexaAudioProcessingMode mode,
    required Map<String, String> state,
  }) =>
      mayDisableSoftwareAgc(model: model, android: android, mode: mode) &&
      state['aec'] == 'platform' &&
      state['agc'] == 'software';

  /// The device / mode half of [disablesSoftwareAgc] (no engine state yet).
  bool mayDisableSoftwareAgc({
    required String? model,
    required bool android,
    required NexaAudioProcessingMode mode,
  }) {
    final m = model?.toLowerCase().trim();
    return android &&
        m != null &&
        noSoftwareAgcDevices.any((d) => m.startsWith(d)) &&
        mode == NexaAudioProcessingMode.automatic;
  }

  /// Development override (debug panel); applies from the next microphone
  /// publish, and live to a running call's microphone.
  static final ValueNotifier<NexaAudioProcessingMode?> devOverride =
      ValueNotifier(
        NexaAudioProcessingMode.parse(
          const String.fromEnvironment('NEXA_AUDIO_PROCESSING'),
        ),
      );

  NexaAudioProcessingDecision resolve({
    required String? model,
    required bool android,
  }) {
    final dev = devOverride.value;
    if (dev != null) return NexaAudioProcessingDecision(dev, 'dev_override');
    if (mode != NexaAudioProcessingMode.automatic) {
      return NexaAudioProcessingDecision(mode, 'option');
    }
    final m = model?.toLowerCase().trim();
    if (android &&
        m != null &&
        softwareEchoCancellerDevices.any((d) => m.startsWith(d))) {
      return const NexaAudioProcessingDecision(
        NexaAudioProcessingMode.software,
        'device_list',
      );
    }
    return const NexaAudioProcessingDecision(
      NexaAudioProcessingMode.automatic,
      'default',
    );
  }

  @override
  bool operator ==(Object other) =>
      other is NexaAudioProcessingPolicy &&
      other.mode == mode &&
      setEquals(
        other.softwareEchoCancellerDevices,
        softwareEchoCancellerDevices,
      ) &&
      setEquals(other.noSoftwareAgcDevices, noSoftwareAgcDevices);

  @override
  int get hashCode => Object.hash(
    mode,
    Object.hashAllUnordered(softwareEchoCancellerDevices),
    Object.hashAllUnordered(noSoftwareAgcDevices),
  );
}

/// Mean power (0..1 full scale) between two cumulative energy readings of
/// WebRTC stats (`totalAudioEnergy` over `totalSamplesDuration`), in dBFS.
/// Null when unavailable (missing values, counters reset, no time elapsed);
/// [floorDb] for digital silence (a real reading, not "unavailable").
double? energyDeltaDbfs({
  required double? energyBefore,
  required double? energy,
  required double? durationBefore,
  required double? duration,
  double floorDb = -120,
}) {
  if (energyBefore == null ||
      energy == null ||
      durationBefore == null ||
      duration == null) {
    return null;
  }
  final dt = duration - durationBefore;
  final de = energy - energyBefore;
  if (dt <= 0 || de < 0) return null;
  final power = de / dt;
  if (power <= 0) return floorDb;
  final db = 10 * _log10(power);
  return db < floorDb ? floorDb : db;
}

double _log10(double x) => math.log(x) / math.ln10;
