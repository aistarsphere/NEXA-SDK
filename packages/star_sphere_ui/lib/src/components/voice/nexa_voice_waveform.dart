import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// Waveform of a voice message (design `VoiceWaveform`): [bars] bars, 3 px
/// wide with a 2 px gap and radius 2; the played part in [playedColor],
/// the rest in [color]. Always laid out left to right (time flows LTR in
/// both languages). With [onSeek], a tap or drag seeks (0..1).
class NexaVoiceWaveform extends StatelessWidget {
  const NexaVoiceWaveform({
    required this.peaks,
    required this.color,
    this.playedColor,
    this.progress = 0,
    this.bars = 30,
    this.height = 28,
    this.onSeek,
    this.onSeekEnd,
    this.semanticsLabel,
    this.semanticsValue,
    super.key,
  });

  /// 0..1 values (resampled to [bars]).
  final List<double> peaks;
  final Color color;
  final Color? playedColor;

  /// 0..1 of the recording played.
  final double progress;
  final int bars;
  final double height;
  final ValueChanged<double>? onSeek;

  /// The drag ended (e.g. to announce the position).
  final VoidCallback? onSeekEnd;
  final String? semanticsLabel;
  final String? semanticsValue;

  static const barWidth = 3.0;
  static const gap = 2.0;

  static double widthFor(int bars) => bars * barWidth + (bars - 1) * gap;

  @override
  Widget build(BuildContext context) {
    final values = VoiceWav.resample(peaks, bars);
    // Its own layer: a progress or level tick repaints the bars only.
    final paint = RepaintBoundary(
      child: CustomPaint(
        size: Size(widthFor(bars), height),
        painter: _WaveformPainter(
          values,
          color: color,
          played: playedColor ?? color,
          progress: progress.clamp(0.0, 1.0),
        ),
      ),
    );
    final seek = onSeek;
    if (seek == null) {
      return ExcludeSemantics(
        child: Directionality(textDirection: TextDirection.ltr, child: paint),
      );
    }
    void at(Offset local) => seek((local.dx / widthFor(bars)).clamp(0.0, 1.0));
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Semantics(
        label: semanticsLabel,
        value: semanticsValue,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapUp: (d) {
            at(d.localPosition);
            onSeekEnd?.call();
          },
          onHorizontalDragUpdate: (d) => at(d.localPosition),
          onHorizontalDragEnd: (_) => onSeekEnd?.call(),
          // Taller hit target than the bars (≥ 44 px row).
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: paint,
          ),
        ),
      ),
    );
  }
}

class _WaveformPainter extends CustomPainter {
  _WaveformPainter(
    this.values, {
    required this.color,
    required this.played,
    required this.progress,
  });

  final List<double> values;
  final Color color;
  final Color played;
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final n = values.length;
    final playedBars = progress * n;
    for (var i = 0; i < n; i++) {
      final h = (values[i].clamp(0.08, 1.0)) * size.height;
      final x = i * (NexaVoiceWaveform.barWidth + NexaVoiceWaveform.gap);
      final rect = RRect.fromRectAndRadius(
        Rect.fromLTWH(x, (size.height - h) / 2, NexaVoiceWaveform.barWidth, h),
        const Radius.circular(2),
      );
      canvas.drawRRect(rect, Paint()..color = i < playedBars ? played : color);
    }
  }

  @override
  bool shouldRepaint(_WaveformPainter old) =>
      old.progress != progress ||
      old.color != color ||
      old.played != played ||
      !identical(old.values, values);
}
