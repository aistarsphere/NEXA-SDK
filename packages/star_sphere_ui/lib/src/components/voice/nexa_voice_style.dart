import 'package:flutter/material.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Theme fields of voice messages (design "Components, tokens & capability
/// split"). Colours default to the active skin ([StarSphereSkin]); the
/// live recording is drawn in the skin's error tone unless [recordColor]
/// overrides it.
///
/// Install as a `ThemeData.extensions` entry, or pass it to the widgets.
@immutable
class NexaVoiceMessageStyle extends ThemeExtension<NexaVoiceMessageStyle> {
  const NexaVoiceMessageStyle({
    this.voiceBubbleWidth = 280,
    this.maxBubbleFraction = 0.84,
    this.waveformBars = 30,
    this.compactWaveformBars = 16,
    this.recordColor,
    this.maxVoiceDuration = const Duration(seconds: 60),
    this.maxVoiceBytes = 10 * 1024 * 1024,
    this.warnBefore = const Duration(seconds: 10),
    this.accent,
  });

  /// Bubble width (at most [maxBubbleFraction] of the screen).
  final double voiceBubbleWidth;
  final double maxBubbleFraction;

  /// Waveform bars (3 px, 2 px gap); [compactWaveformBars] at large text.
  final int waveformBars;
  final int compactWaveformBars;

  /// The red dot and live waveform of a recording in progress (default:
  /// the skin's error tone, see [recordColorOf]).
  final Color? recordColor;

  /// [recordColor], or the skin's error tone.
  Color recordColorOf(BuildContext context) =>
      recordColor ?? StarSphereSkin.of(context).error;

  /// Longest recording (the platform's `NEXA_CHAT_VOICE_MAX_SECONDS`,
  /// 60 s by default). Recording stops into the preview at this length.
  final Duration maxVoiceDuration;

  /// Largest recording (`NEXA_CHAT_VOICE_MAX_BYTES`, 10 MB by default).
  final int maxVoiceBytes;

  /// The warning banner shows this long before [maxVoiceDuration].
  final Duration warnBefore;

  /// Play button and played bars inside the user's bubble (default: the
  /// bubble's ink, so it contrasts with any user bubble tint).
  final Color? accent;

  static NexaVoiceMessageStyle of(BuildContext context) =>
      Theme.of(context).extension<NexaVoiceMessageStyle>() ??
      const NexaVoiceMessageStyle();

  @override
  NexaVoiceMessageStyle copyWith({
    double? voiceBubbleWidth,
    double? maxBubbleFraction,
    int? waveformBars,
    int? compactWaveformBars,
    Color? recordColor,
    Duration? maxVoiceDuration,
    int? maxVoiceBytes,
    Duration? warnBefore,
    Color? accent,
  }) => NexaVoiceMessageStyle(
    voiceBubbleWidth: voiceBubbleWidth ?? this.voiceBubbleWidth,
    maxBubbleFraction: maxBubbleFraction ?? this.maxBubbleFraction,
    waveformBars: waveformBars ?? this.waveformBars,
    compactWaveformBars: compactWaveformBars ?? this.compactWaveformBars,
    recordColor: recordColor ?? this.recordColor,
    maxVoiceDuration: maxVoiceDuration ?? this.maxVoiceDuration,
    maxVoiceBytes: maxVoiceBytes ?? this.maxVoiceBytes,
    warnBefore: warnBefore ?? this.warnBefore,
    accent: accent ?? this.accent,
  );

  @override
  NexaVoiceMessageStyle lerp(NexaVoiceMessageStyle? other, double t) {
    if (other == null) return this;
    return t < 0.5
        ? this
        : other.copyWith(
            recordColor: Color.lerp(recordColor, other.recordColor, t),
            accent: Color.lerp(accent, other.accent, t),
          );
  }
}

/// `m:ss` (durations under an hour), always with Western digits so the
/// LTR media row reads the same in both languages.
String nexaVoiceClock(Duration d) {
  final s = d.inSeconds < 0 ? 0 : d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}
