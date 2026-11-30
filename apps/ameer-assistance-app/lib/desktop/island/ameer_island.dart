import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/desktop/island/island_model.dart';
import 'package:nexa_example/desktop/island/island_session.dart';
import 'package:nexa_example/desktop/island/island_strings.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER's desktop island: the mobile voice panel's identity (voice orb,
/// brand colours, state labels, tool cards) folded into a dark pill that
/// hangs from the notch (or the top of a display without one). Tap the
/// pill to switch between the compact strip and the detailed view.
///
/// It fills the window it is given; the host sizes the window from
/// [IslandSession.size] so nothing outside the pill covers the screen.
class AmeerIsland extends StatelessWidget {
  const AmeerIsland({
    required this.session,
    required this.onOpenInApp,
    this.onOpenSettings,
    super.key,
  });

  final IslandSession session;

  /// Opens the full AMEER window on the current conversation.
  final VoidCallback onOpenInApp;
  final VoidCallback? onOpenSettings;

  static const black = Color(0xFF000000);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: session,
    builder: (context, _) {
      final notch = session.notch;
      final detail = session.detail;
      final size = session.size;
      final radius = detail == IslandDetail.compact ? 14.0 : 26.0;
      final shape = notch == null
          ? RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius))
          : RoundedRectangleBorder(
              borderRadius: BorderRadius.vertical(
                bottom: Radius.circular(radius),
              ),
            );
      return Align(
        alignment: Alignment.topCenter,
        child: AnimatedContainer(
          key: const Key('ameer_island'),
          duration: const Duration(milliseconds: 240),
          curve: Curves.easeOutCubic,
          width: size.width,
          height: size.height,
          decoration: ShapeDecoration(color: black, shape: shape),
          clipBehavior: Clip.antiAlias,
          child: Material(
            type: MaterialType.transparency,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: session.toggleExpanded,
              // Content is laid out at the target size and clipped while
              // the pill animates (no overflow mid-transition).
              child: OverflowBox(
                alignment: Alignment.topCenter,
                minWidth: size.width,
                maxWidth: size.width,
                minHeight: size.height,
                maxHeight: size.height,
                child: Padding(
                  padding: EdgeInsets.only(top: notch?.height ?? 0),
                  child: detail == IslandDetail.compact
                      ? _Compact(session: session)
                      : _Detailed(
                          session: session,
                          onOpenInApp: onOpenInApp,
                          onOpenSettings: onOpenSettings,
                        ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}

NexaOrbMode _orbMode(IslandSession s) => switch (s.phase) {
  IslandPhase.waking => NexaOrbMode.wake,
  IslandPhase.error => NexaOrbMode.error,
  _ => nexaOrbModeFor(s.voice.state.value.phase),
};

/// The live-activity strip: orb in the left ear, waveform in the right
/// (with a notch the middle is the notch itself).
class _Compact extends StatelessWidget {
  const _Compact({required this.session});
  final IslandSession session;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final notch = session.notch;
    final s = IslandStrings.of(context);
    final status = s.phase(session.phase, muted: session.muted);
    final orb = NexaVoiceOrb(
      mode: _orbMode(session),
      level: session.level,
      size: 30,
      semanticLabel: status,
    );
    final wave = IslandWaveform(
      level: session.level,
      color: session.phase == IslandPhase.speaking
          ? scheme.primary
          : scheme.onSurface,
      active:
          session.phase == IslandPhase.listening ||
          session.phase == IslandPhase.speaking,
    );
    // The notch strip has no height to spare: content sits in the ears.
    if (notch != null) {
      return Row(
        key: const Key('ameer_island_compact'),
        children: [
          SizedBox(width: 64, child: Center(child: orb)),
          const Spacer(),
          SizedBox(width: 64, child: Center(child: wave)),
        ],
      );
    }
    return Padding(
      key: const Key('ameer_island_compact'),
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Row(
        children: [
          orb,
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              status,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.labelLarge?.copyWith(color: scheme.onSurface),
            ),
          ),
          wave,
          const SizedBox(width: 6),
        ],
      ),
    );
  }
}

class _Detailed extends StatelessWidget {
  const _Detailed({
    required this.session,
    required this.onOpenInApp,
    this.onOpenSettings,
  });

  final IslandSession session;
  final VoidCallback onOpenInApp;
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = IslandStrings.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final phase = session.phase;
    final voiceState = session.voice.state.value;
    final status = s.phase(phase, muted: session.muted);
    final active = voiceState.isActive;
    final micDenied = voiceState.phase == VoiceState.microphoneDenied;
    final preview = session.previewToolCallId;
    final caption = session.caption;

    final header = Row(
      children: [
        NexaVoiceOrb(
          key: const Key('ameer_island_orb'),
          mode: _orbMode(session),
          level: session.level,
          size: 48,
          semanticLabel: status,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                Labeeb.name(lang),
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.primary,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Semantics(
                liveRegion: true,
                child: Text(
                  micDenied ? s.micDenied : status,
                  key: const Key('ameer_island_status'),
                  maxLines: micDenied ? 2 : 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        IslandWaveform(
          level: session.level,
          color: phase == IslandPhase.speaking
              ? scheme.primary
              : scheme.onSurface,
          active:
              phase == IslandPhase.listening || phase == IslandPhase.speaking,
        ),
        const SizedBox(width: 4),
        if (phase == IslandPhase.error) ...[
          if (micDenied && onOpenSettings != null)
            _IslandButton(
              key: const Key('ameer_island_settings'),
              icon: Icons.settings_rounded,
              label: s.openSettings,
              onPressed: onOpenSettings,
            )
          else
            _IslandButton(
              key: const Key('ameer_island_retry'),
              icon: Icons.refresh_rounded,
              label: s.retry,
              onPressed: () => unawaited(session.retry()),
            ),
        ] else
          _IslandButton(
            key: const Key('ameer_island_mute'),
            icon: session.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
            label: session.muted ? s.unmute : s.mute,
            selected: session.muted,
            onPressed: active ? () => unawaited(session.toggleMute()) : null,
          ),
        _IslandButton(
          key: const Key('ameer_island_end'),
          icon: Icons.close_rounded,
          label: s.end,
          danger: true,
          onPressed: () => unawaited(session.end(IslandEndReason.userEnded)),
        ),
      ],
    );

    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 10, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          header,
          if (preview != null) ...[
            const SizedBox(height: 8),
            Expanded(
              child: SingleChildScrollView(
                child: StarSphereToolCallCard(
                  key: ValueKey('ameer_island_preview_$preview'),
                  toolCallId: preview,
                  controller: session.tools!,
                  compact: true,
                ),
              ),
            ),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: const Key('ameer_island_open'),
                onPressed: onOpenInApp,
                icon: const Icon(Icons.open_in_new_rounded, size: 16),
                label: Text(s.openInApp),
              ),
            ),
          ] else if (caption != null) ...[
            const SizedBox(height: 6),
            Expanded(
              child: Text(
                caption.text,
                key: const Key('ameer_island_caption'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: caption.speaker == VoiceSpeaker.user
                      ? scheme.onSurfaceVariant
                      : scheme.onSurface,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _IslandButton extends StatelessWidget {
  const _IslandButton({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.selected = false,
    this.danger = false,
    super.key,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;
  final bool selected;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SizedBox.square(
      dimension: 36,
      child: IconButton(
        tooltip: label,
        isSelected: selected,
        onPressed: onPressed,
        padding: EdgeInsets.zero,
        style: IconButton.styleFrom(
          backgroundColor: danger
              ? scheme.error.withValues(alpha: 0.9)
              : scheme.onSurface.withValues(alpha: 0.12),
          foregroundColor: danger ? scheme.onError : scheme.onSurface,
        ),
        icon: Icon(icon, size: 18),
      ),
    );
  }
}

/// Five bars following the real speaking level (repaints only when the
/// level changes; still when idle).
class IslandWaveform extends StatelessWidget {
  const IslandWaveform({
    required this.level,
    required this.color,
    required this.active,
    super.key,
  });

  final ValueListenable<double> level;
  final Color color;
  final bool active;

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: CustomPaint(
      key: const Key('ameer_island_wave'),
      size: const Size(30, 22),
      painter: _WavePainter(level, color, active),
    ),
  );
}

class _WavePainter extends CustomPainter {
  _WavePainter(this.level, this.color, this.active) : super(repaint: level);

  final ValueListenable<double> level;
  final Color color;
  final bool active;
  static const _shape = [0.45, 0.75, 1.0, 0.75, 0.45];

  @override
  void paint(Canvas canvas, Size size) {
    final l = active ? level.value.clamp(0.0, 1.0) : 0.0;
    final paint = Paint()
      ..color = color.withValues(alpha: active ? 0.95 : 0.4)
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 3;
    final step = size.width / _shape.length;
    for (var i = 0; i < _shape.length; i++) {
      final h = (3 + (size.height - 3) * _shape[i] * l).clamp(3.0, size.height);
      final x = step * (i + 0.5);
      canvas.drawLine(
        Offset(x, size.height / 2 - h / 2 + 1.5),
        Offset(x, size.height / 2 + h / 2 - 1.5),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_WavePainter old) =>
      old.color != color || old.active != active || old.level != level;
}
