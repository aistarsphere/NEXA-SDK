import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_playback.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_recorder.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_style.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_waveform.dart';
import 'package:star_sphere_ui/src/theme/nexa_motion.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Voice-message mode of `NexaComposer` (design "Composer & recording
/// controls"). Only given when the session was granted `voiceMessages`;
/// without it the composer is exactly the text composer.
@immutable
final class NexaComposerVoice {
  const NexaComposerVoice({
    required this.controller,
    this.playback,
    this.onOpenSettings,
    this.style,
  });

  /// The recorder state machine (owned by the chat).
  final NexaVoiceRecorderController controller;

  /// Plays the preview (the chat's single player).
  final NexaVoicePlayback? playback;

  /// Opens the OS settings after a microphone denial (banner's Settings).
  final VoidCallback? onOpenSettings;
  final NexaVoiceMessageStyle? style;
}

/// Haptic ticks of the recorder (they stay under reduced motion).
abstract final class NexaVoiceHaptics {
  static void start() => unawaited(HapticFeedback.lightImpact());
  static void send() => unawaited(HapticFeedback.mediumImpact());
  static void cancel() => unawaited(HapticFeedback.heavyImpact());
}

/// The composer's microphone: tap to record (accessible default), hold for
/// hold mode (slide toward the start edge to cancel, up to lock).
class NexaVoiceMicButton extends StatelessWidget {
  const NexaVoiceMicButton({
    required this.voice,
    required this.enabled,
    required this.barWidth,
    this.busy = false,
    this.inField = false,
    super.key,
  });

  final NexaComposerVoice voice;
  final bool enabled;

  /// Drawn inside the text field (a quiet icon) until it is held.
  final bool inField;

  /// Disabled with a reason: a live call holds the microphone.
  final bool busy;

  /// Width of the hold bar (the cancel threshold is a fraction of it).
  final double barWidth;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final c = voice.controller;
    final on = enabled && !busy;
    final armed = c.cancelArmed;
    final holding = c.holding || c.phase == NexaVoiceRecorderPhase.starting;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final quiet = inField && !holding;
    final background = quiet
        ? Colors.transparent
        : !on
        ? skin.surface2
        : armed
        ? skin.error
        : skin.accent;
    final foreground = quiet
        ? (on ? skin.ink : skin.muted)
        : !on
        ? skin.muted
        : skin.onAccent;
    // The held microphone wears a soft halo (design "Recording · hold
    // mode"): accent while recording, error once the cancel is armed.
    final halo = holding && on && !quiet
        ? [
            BoxShadow(
              color: (armed ? skin.error : skin.accent).withValues(
                alpha: 0.22,
              ),
              spreadRadius: 8,
            ),
          ]
        : null;
    final label = busy ? l10n.composerMicBusy : l10n.vmRecord;
    return Semantics(
      button: true,
      enabled: on,
      label: label,
      excludeSemantics: true,
      onTap: on ? () => _tap(c) : null,
      child: Tooltip(
        message: label,
        // A pointer cancel after the long press was accepted reaches no
        // GestureDetector callback: fall back to the locked bar.
        child: Listener(
          onPointerCancel: (_) => c.holdCancelled(),
          child: GestureDetector(
            onTap: on ? () => _tap(c) : null,
            onLongPressStart: on
                ? (_) {
                    NexaVoiceHaptics.start();
                    unawaited(voice.playback?.pause());
                    unawaited(c.holdStart());
                  }
                : null,
            onLongPressMoveUpdate: on
                ? (d) {
                    final dx = d.offsetFromOrigin.dx;
                    final toward =
                        (rtl ? dx : -dx) / (barWidth <= 0 ? 1 : barWidth);
                    final wasArmed = c.cancelArmed;
                    c.holdMove(towardStart: toward, up: -d.offsetFromOrigin.dy);
                    if (c.cancelArmed && !wasArmed) {
                      unawaited(HapticFeedback.selectionClick());
                    }
                  }
                : null,
            onLongPressEnd: on
                ? (_) {
                    if (c.cancelArmed) {
                      NexaVoiceHaptics.cancel();
                    } else if (c.holding) {
                      NexaVoiceHaptics.send();
                    }
                    unawaited(c.holdEnd());
                  }
                : null,
            child: AnimatedContainer(
              duration: NexaMotion.of(context, NexaMotion.short),
              curve: NexaMotion.emphasized,
              width: holding ? 60 : (inField ? 44 : 52),
              height: holding ? 60 : (inField ? 44 : 52),
              decoration: BoxDecoration(
                color: background,
                shape: BoxShape.circle,
                boxShadow: halo,
              ),
              child: Icon(
                busy ? Icons.mic_off_rounded : Icons.mic_none_rounded,
                color: foreground,
              ),
            ),
          ),
        ),
      ),
    );
  }

  void _tap(NexaVoiceRecorderController c) {
    NexaVoiceHaptics.start();
    unawaited(voice.playback?.pause());
    unawaited(c.tapMic());
  }
}

/// Hold mode: `● 0:04 · ‹ Slide to cancel`, or the danger state "Release
/// to cancel" past the threshold. The lock sits above the microphone.
class NexaVoiceHoldBar extends StatelessWidget {
  const NexaVoiceHoldBar({required this.voice, super.key});

  final NexaComposerVoice voice;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final theme = Theme.of(context);
    final style = voice.style ?? NexaVoiceMessageStyle.of(context);
    final c = voice.controller;
    final armed = c.cancelArmed;
    return AnimatedContainer(
      key: const Key('nexa_voice_hold_bar'),
      duration: NexaMotion.of(context, NexaMotion.short),
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsetsDirectional.symmetric(horizontal: 14),
      decoration: BoxDecoration(
        color: armed ? skin.errorSoft : skin.surface2,
        borderRadius: BorderRadius.circular(24),
      ),
      child: armed
          ? Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(
                  Icons.delete_outline_rounded,
                  color: skin.error,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Text(
                  l10n.vmReleaseToCancel,
                  key: const Key('nexa_voice_release_to_cancel'),
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontSize: 14,
                    color: skin.error,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ],
            )
          : Row(
              children: [
                _Timer(
                  elapsed: c.elapsed,
                  color: style.recordColorOf(context),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    '‹ ${l10n.vmSlideToCancel}',
                    key: const Key('nexa_voice_slide_to_cancel'),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontSize: 13.5,
                      color: skin.muted,
                    ),
                  ),
                ),
              ],
            ),
    );
  }
}

/// The lock target above a held microphone (slide up 60 px).
class NexaVoiceLockHint extends StatelessWidget {
  const NexaVoiceLockHint({
    required this.progress,
    required this.onLock,
    super.key,
  });

  /// 0..1 of the way to the lock.
  final double progress;

  /// Tap alternative of sliding up.
  final VoidCallback onLock;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    return Semantics(
      button: true,
      label: l10n.vmLock,
      onTap: onLock,
      excludeSemantics: true,
      child: GestureDetector(
        onTap: onLock,
        child: Container(
          key: const Key('nexa_voice_lock'),
          width: 44,
          height: 92,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(22),
            boxShadow: [
              BoxShadow(
                color: skin.shadow.withValues(alpha: 0.16),
                blurRadius: 16,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: StarSphereSkinSurface(
            radius: BorderRadius.circular(22),
            padding: const EdgeInsets.symmetric(vertical: 10),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Icon(
                  progress >= 1
                      ? Icons.lock_rounded
                      : Icons.lock_outline_rounded,
                  size: 18,
                  color: progress >= 1 ? skin.accentInk : skin.muted,
                ),
                Transform.translate(
                  offset: Offset(0, -12 * progress),
                  child: Icon(
                    Icons.keyboard_arrow_up_rounded,
                    size: 16,
                    color: skin.muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Tap mode (or locked): 🗑 · [● timer + live waveform] · ■ · ↑.
class NexaVoiceRecorderBar extends StatelessWidget {
  const NexaVoiceRecorderBar({required this.voice, super.key});

  final NexaComposerVoice voice;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final style = voice.style ?? NexaVoiceMessageStyle.of(context);
    final record = style.recordColorOf(context);
    final c = voice.controller;
    final busy = c.phase == NexaVoiceRecorderPhase.finishing;
    // Announced politely every 5 s, not every second.
    final spoken = Duration(seconds: c.elapsed.inSeconds ~/ 5 * 5);
    return Row(
      key: const Key('nexa_voice_recorder_bar'),
      children: [
        _IconAction(
          key: const Key('nexa_voice_delete'),
          icon: Icons.delete_outline_rounded,
          tooltip: l10n.vmDelete,
          onPressed: busy
              ? null
              : () {
                  NexaVoiceHaptics.cancel();
                  unawaited(c.discard());
                },
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Semantics(
            liveRegion: true,
            label: l10n.vmRecordingStatus(nexaVoiceClock(spoken)),
            excludeSemantics: true,
            child: Container(
              constraints: const BoxConstraints(minHeight: 48),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              decoration: BoxDecoration(
                color: skin.surface2,
                borderRadius: BorderRadius.circular(24),
              ),
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    _Timer(
                      elapsed: c.elapsed,
                      color: record,
                      warning: c.nearLimit,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: LayoutBuilder(
                        builder: (context, box) {
                          final bars =
                              ((box.maxWidth + NexaVoiceWaveform.gap) /
                                      (NexaVoiceWaveform.barWidth +
                                          NexaVoiceWaveform.gap))
                                  .floor()
                                  .clamp(4, 40);
                          final levels = c.levels;
                          final shown = [
                            for (var i = 0; i < bars; i++)
                              i < bars - levels.length
                                  ? 0.08
                                  : levels[levels.length - (bars - i)],
                          ];
                          return NexaVoiceWaveform(
                            peaks: shown,
                            bars: bars,
                            color: record,
                            height: 26,
                          );
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
        const SizedBox(width: 6),
        _IconAction(
          key: const Key('nexa_voice_stop'),
          icon: Icons.stop_rounded,
          iconColor: skin.error,
          tooltip: l10n.vmStop,
          onPressed: busy ? null : () => unawaited(c.stopToPreview()),
        ),
        const SizedBox(width: 6),
        _SendAction(
          tooltip: l10n.vmSend,
          onPressed: busy
              ? null
              : () {
                  NexaVoiceHaptics.send();
                  unawaited(c.send());
                },
        ),
      ],
    );
  }
}

/// Preview: 🗑 · [▶ / scrub waveform · duration] · ↑. Nothing is uploaded
/// until ↑.
class NexaVoicePreviewBar extends StatelessWidget {
  const NexaVoicePreviewBar({
    required this.voice,
    this.canSend = true,
    super.key,
  });

  final NexaComposerVoice voice;

  /// ↑ is disabled while the chat cannot send (the take stays here).
  final bool canSend;

  static const previewId = 'nexa_voice_preview';

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final c = voice.controller;
    final draft = c.draft;
    if (draft == null) return const SizedBox.shrink();
    final source = NexaVoiceSource(
      id: '$previewId:${draft.path}',
      localPath: draft.path,
      duration: draft.duration,
    );
    final playback = voice.playback;
    Widget row(NexaVoicePlaybackState? p) {
      final active = p != null && p.isActive(source.id);
      final playing = active && p.playing;
      final total = active && p.duration > Duration.zero
          ? p.duration
          : draft.duration;
      final position = active ? p.position : Duration.zero;
      final progress = total.inMilliseconds == 0
          ? 0.0
          : position.inMilliseconds / total.inMilliseconds;
      return Row(
        key: const Key('nexa_voice_preview_bar'),
        children: [
          _IconAction(
            key: const Key('nexa_voice_preview_delete'),
            icon: Icons.delete_outline_rounded,
            tooltip: l10n.vmDelete,
            onPressed: () {
              NexaVoiceHaptics.cancel();
              unawaited(playback?.release(source.id));
              unawaited(c.discard());
            },
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Semantics(
              container: true,
              label: l10n.vmPreviewLabel(nexaVoiceClock(draft.duration)),
              child: Container(
                constraints: const BoxConstraints(minHeight: 48),
                padding: const EdgeInsets.only(left: 2, right: 12),
                decoration: BoxDecoration(
                  color: skin.surface2,
                  borderRadius: BorderRadius.circular(24),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      _PlayButton(
                        key: const Key('nexa_voice_preview_play'),
                        playing: playing,
                        background: skin.accent,
                        foreground: skin.onAccent,
                        size: 40,
                        onPressed: playback == null
                            ? null
                            : () => unawaited(playback.toggle(source)),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, box) {
                            final bars =
                                ((box.maxWidth + NexaVoiceWaveform.gap) /
                                        (NexaVoiceWaveform.barWidth +
                                            NexaVoiceWaveform.gap))
                                    .floor()
                                    .clamp(4, 30);
                            return NexaVoiceWaveform(
                              peaks: draft.peaks,
                              bars: bars,
                              progress: progress,
                              playedColor: skin.accentLine,
                              color: skin.accentInk.withValues(alpha: 0.32),
                              semanticsLabel: l10n.vmPosition,
                              semanticsValue: nexaVoiceClock(position),
                              onSeek: playback == null
                                  ? null
                                  : (f) => unawaited(playback.seek(source, f)),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        nexaVoiceClock(
                          playing || position > Duration.zero
                              ? position
                              : total,
                        ),
                        style: Theme.of(context).textTheme.labelMedium
                            ?.copyWith(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: skin.muted,
                            ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          _SendAction(
            tooltip: l10n.vmSend,
            onPressed: canSend
                ? () {
                    NexaVoiceHaptics.send();
                    unawaited(playback?.release(source.id));
                    unawaited(c.send());
                  }
                : null,
          ),
        ],
      );
    }

    if (playback == null) return row(null);
    return ValueListenableBuilder<NexaVoicePlaybackState>(
      valueListenable: playback,
      builder: (context, p, _) => row(p),
    );
  }
}

/// One-line notices above the composer: near the limit, too short,
/// microphone blocked (with Settings), deleted (with Undo), mic failure.
class NexaVoiceNoticeBanner extends StatelessWidget {
  const NexaVoiceNoticeBanner({required this.voice, super.key});

  final NexaComposerVoice voice;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final c = voice.controller;
    final (IconData, String, Color, Color, Widget?)? spec;
    if (c.nearLimit) {
      spec = (
        Icons.schedule_rounded,
        l10n.vmSecondsLeft(c.remaining.inSeconds.clamp(0, 999)),
        skin.warnSoft,
        skin.warn,
        null,
      );
    } else if (c.canUndo) {
      spec = (
        Icons.delete_outline_rounded,
        l10n.vmDeleted,
        skin.surface2,
        skin.ink,
        _BannerButton(
          key: const Key('nexa_voice_undo'),
          label: l10n.vmUndo,
          onPressed: () => unawaited(c.undoDelete()),
        ),
      );
    } else {
      spec = switch (c.notice) {
        NexaVoiceNotice.tooShort => (
          Icons.info_outline_rounded,
          l10n.vmTooShort,
          skin.infoSoft,
          skin.info,
          null,
        ),
        NexaVoiceNotice.permissionDenied => (
          Icons.mic_off_rounded,
          l10n.vmMicBlocked,
          skin.errorSoft,
          skin.error,
          voice.onOpenSettings == null
              ? null
              : _BannerButton(
                  key: const Key('nexa_voice_open_settings'),
                  label: l10n.vmOpenSettings,
                  onPressed: voice.onOpenSettings!,
                ),
        ),
        NexaVoiceNotice.failed => (
          Icons.error_outline_rounded,
          l10n.vmRecordFailed,
          skin.errorSoft,
          skin.error,
          null,
        ),
        null => null,
      };
    }
    final s = spec;
    return AnimatedSize(
      duration: NexaMotion.of(context, NexaMotion.short),
      alignment: Alignment.bottomCenter,
      child: s == null
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
              child: Semantics(
                liveRegion: true,
                container: true,
                child: Container(
                  key: const Key('nexa_voice_notice'),
                  constraints: const BoxConstraints(minHeight: 36),
                  padding: const EdgeInsetsDirectional.fromSTEB(12, 4, 8, 4),
                  decoration: BoxDecoration(
                    color: s.$3,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Row(
                    children: [
                      Icon(s.$1, size: 16, color: s.$4),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          s.$2,
                          style: Theme.of(context).textTheme.labelLarge
                              ?.copyWith(
                                fontSize: 13,
                                height: 19 / 13,
                                color: s.$4,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      ?s.$5,
                      if (s.$5 == null) const SizedBox(height: 28),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class _BannerButton extends StatelessWidget {
  const _BannerButton({
    required this.label,
    required this.onPressed,
    super.key,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: skin.surface,
        foregroundColor: skin.ink,
        minimumSize: const Size(56, 32),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        shape: const StadiumBorder(),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
      ),
    );
  }
}

/// `● 0:07` (15/700 tabular); the warning tone near the limit.
class _Timer extends StatelessWidget {
  const _Timer({
    required this.elapsed,
    required this.color,
    this.warning = false,
  });

  final Duration elapsed;
  final Color color;
  final bool warning;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _Blink(
            enabled: !NexaMotion.reduced(context),
            child: Container(
              width: 10,
              height: 10,
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: color.withValues(alpha: 0.18),
                    spreadRadius: 4,
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            nexaVoiceClock(elapsed),
            key: const Key('nexa_voice_timer'),
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              fontFeatures: const [FontFeature.tabularFigures()],
              color: warning ? skin.warn : skin.ink,
            ),
          ),
        ],
      ),
    );
  }
}

class _Blink extends StatefulWidget {
  const _Blink({required this.child, required this.enabled});
  final Widget child;
  final bool enabled;

  @override
  State<_Blink> createState() => _BlinkState();
}

class _BlinkState extends State<_Blink> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void initState() {
    super.initState();
    if (widget.enabled) _c.repeat(reverse: true);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.enabled
      ? FadeTransition(
          opacity: Tween(begin: 1.0, end: 0.35).animate(_c),
          child: widget.child,
        )
      : widget.child;
}

class _IconAction extends StatelessWidget {
  const _IconAction({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.iconColor,
    super.key,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final Color? iconColor;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return SizedBox.square(
      dimension: 44,
      child: IconButton(
        tooltip: tooltip,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          backgroundColor: skin.surface2,
          disabledBackgroundColor: skin.surface2,
          minimumSize: const Size.square(44),
        ),
        icon: Icon(
          icon,
          size: 20,
          color: onPressed == null ? skin.muted : (iconColor ?? skin.ink),
        ),
      ),
    );
  }
}

class _SendAction extends StatelessWidget {
  const _SendAction({required this.tooltip, required this.onPressed});

  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: Material(
          key: const Key('nexa_voice_send'),
          color: onPressed == null ? skin.surface2 : skin.accent,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: 48,
              child: Icon(
                Icons.arrow_upward_rounded,
                color: onPressed == null ? skin.muted : skin.onAccent,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// ▶ / ❚❚ (40 px) used by the preview and the bubble.
class _PlayButton extends StatelessWidget {
  const _PlayButton({
    required this.playing,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.size = 40,
    super.key,
  });

  final bool playing;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final double size;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final label = playing ? l10n.vmPause : l10n.vmPlay;
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: label,
      excludeSemantics: true,
      child: Tooltip(
        message: label,
        child: SizedBox.square(
          // ≥ 44 px target around the 40 px disc.
          dimension: 44,
          child: Center(
            child: Material(
              color: onPressed == null
                  ? background.withValues(alpha: 0.38)
                  : background,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onPressed,
                child: SizedBox.square(
                  dimension: size,
                  child: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                    color: foreground,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Public alias of the play button for the bubble.
class NexaVoicePlayButton extends _PlayButton {
  const NexaVoicePlayButton({
    required super.playing,
    required super.background,
    required super.foreground,
    required super.onPressed,
    super.size,
    super.key,
  });
}
