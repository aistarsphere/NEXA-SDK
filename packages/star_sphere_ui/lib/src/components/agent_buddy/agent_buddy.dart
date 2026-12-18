// AgentBuddy — the voice agent character, drawn in code.
//
// One widget, four states (greet, listen, think, speak). Everything is painted
// with a CustomPainter, so there are no asset files: the background is
// transparent, colours come from [AgentBuddyColors], and changing [state]
// cross-fades the screen content smoothly at any moment.
//
// No dependencies beyond the Flutter SDK. See AGENT_BUDDY.md for usage.

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// What the agent is doing. The screen on its face shows a different
/// animation for each one.
enum AgentBuddyState {
  /// Happy eyes, a smile, one arm waving.
  greet,

  /// Two round eyes that blink and glance; the body leans with the glance.
  listen,

  /// Three dots bouncing in turn.
  think,

  /// Five sound bars that follow the voice level.
  speak,
}

/// The character's palette. Everything is derived from the brand colour, so
/// a theme switch is one new [AgentBuddyColors].
@immutable
class AgentBuddyColors {
  const AgentBuddyColors({
    this.main = const Color(0xFFE62F0A),
    this.accent = const Color(0xFFFF7A4D),
    this.glow = const Color(0xFFFFC2A6),
    this.deep = const Color(0xFFA81C03),
    this.screen = const Color(0xFF170C09),
    this.ink = const Color(0xFFFFF4EE),
  });

  /// Builds the whole palette from one colour (for example the active
  /// theme's primary colour).
  factory AgentBuddyColors.fromMain(Color main) {
    final hsl = HSLColor.fromColor(main);
    Color light(double delta) => hsl
        .withLightness((hsl.lightness + delta).clamp(0.0, 1.0).toDouble())
        .toColor();
    return AgentBuddyColors(
      main: main,
      accent: light(0.18),
      glow: light(0.36),
      deep: light(-0.13),
      screen: hsl.withLightness(0.06).withSaturation(0.45).toColor(),
      ink: hsl.withLightness(0.97).toColor(),
    );
  }

  /// Body colour.
  final Color main;

  /// Lighter body tone: cheeks, belly light, screen glow.
  final Color accent;

  /// Lightest tone: the tuft and the rim light.
  final Color glow;

  /// Shadow side of the body. Keep it a deeper shade of [main], not brown.
  final Color deep;

  /// The dark screen.
  final Color screen;

  /// What is drawn on the screen: eyes, dots, bars.
  final Color ink;

  @override
  bool operator ==(Object other) =>
      other is AgentBuddyColors &&
      other.main == main &&
      other.accent == accent &&
      other.glow == glow &&
      other.deep == deep &&
      other.screen == screen &&
      other.ink == ink;

  @override
  int get hashCode => Object.hash(main, accent, glow, deep, screen, ink);
}

/// The animated agent character.
class AgentBuddy extends StatefulWidget {
  /// Off: the avatar draws one still frame (widget tests, which wait for
  /// the screen to settle). On by default.
  static bool animate = true;

  const AgentBuddy({
    super.key,
    required this.state,
    this.size = 240,
    this.colors = const AgentBuddyColors(),
    this.level,
    this.lookX,
    this.showShadow = true,
    this.semanticLabel,
  });

  /// The current state. Change it whenever the call state changes; the
  /// widget eases to the new one in about a third of a second.
  final AgentBuddyState state;

  /// Width and height in logical pixels.
  final double size;

  final AgentBuddyColors colors;

  /// Live voice level, 0 to 1 (for example the agent's audio level). It
  /// drives the sound bars and the body's bounce while speaking. When null a
  /// built-in simulated level is used.
  final ValueListenable<double>? level;

  /// Where the eyes look while listening, -1 (left) to 1 (right). When null
  /// the character glances slowly from side to side by itself.
  final double? lookX;

  /// The soft contact shadow under the feet.
  final bool showShadow;

  /// Read by screen readers. Describe the state, e.g. "The assistant is
  /// listening".
  final String? semanticLabel;

  @override
  State<AgentBuddy> createState() => _AgentBuddyState();
}

class _AgentBuddyState extends State<AgentBuddy>
    with SingleTickerProviderStateMixin {
  late final Ticker _ticker;
  final _Frame _frame = _Frame();
  Duration _last = Duration.zero;

  @override
  void initState() {
    super.initState();
    _frame.mix[widget.state.index] = 1;
    _ticker = createTicker(_onTick);
    if (AgentBuddy.animate) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    final dt = ((elapsed - _last).inMicroseconds / 1e6)
        .clamp(0.0, 0.1)
        .toDouble();
    _last = elapsed;
    _frame.advance(
      elapsed.inMicroseconds / 1e6,
      dt,
      widget.state,
      widget.level?.value,
      widget.lookX,
    );
  }

  @override
  void dispose() {
    _ticker.dispose();
    _frame.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: widget.semanticLabel,
      image: true,
      child: RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(
            painter: _BuddyPainter(_frame, widget.colors, widget.showShadow),
          ),
        ),
      ),
    );
  }
}

/// The values one frame is drawn from. Only the painter listens, so a tick
/// repaints without rebuilding any widget.
class _Frame extends ChangeNotifier {
  double t = 0;
  final List<double> mix = <double>[0, 0, 0, 0];
  double level = 0;
  double look = 0;

  void advance(
    double time,
    double dt,
    AgentBuddyState state,
    double? liveLevel,
    double? lookX,
  ) {
    t = time;
    final k = 1 - math.exp(-dt * 9);
    for (var i = 0; i < mix.length; i++) {
      mix[i] += ((i == state.index ? 1.0 : 0.0) - mix[i]) * k;
    }
    final simulated =
        (0.5 + 0.5 * math.sin(t * 2 * math.pi * 1.55)) *
        (0.6 + 0.4 * math.sin(t * 2 * math.pi * 0.45 + 1));
    final targetLevel = (liveLevel ?? simulated).clamp(0.0, 1.0).toDouble();
    level += (targetLevel - level) * (1 - math.exp(-dt * 14));
    final targetLook = (lookX ?? math.sin(t * 0.8) * 0.8)
        .clamp(-1.0, 1.0)
        .toDouble();
    look += (targetLook - look) * (1 - math.exp(-dt * 6));
    notifyListeners();
  }
}

class _BuddyPainter extends CustomPainter {
  _BuddyPainter(this.f, this.c, this.showShadow) : super(repaint: f);

  final _Frame f;
  final AgentBuddyColors c;
  final bool showShadow;

  static const double _tau = math.pi * 2;
  static const Color _white = Color(0xFFFFFFFF);
  static const Color _black = Color(0xFF000000);

  static Color _a(Color color, double opacity) =>
      color.withAlpha((opacity.clamp(0.0, 1.0) * 255).round());

  static Color _mix(Color a, Color b, double k) => Color.lerp(a, b, k)!;

  /// A soft round light: [color] at [opacity] in the middle, fading to clear.
  void _glow(Canvas canvas, Offset o, double r, Color color, double opacity) {
    if (r <= 0 || opacity <= 0) return;
    final paint = Paint()
      ..shader = ui.Gradient.radial(o, r, <Color>[
        _a(color, opacity),
        _a(color, 0),
      ]);
    canvas.drawCircle(o, r, paint);
  }

  void _oval(Canvas canvas, double x, double y, double rx, double ry, Paint p) {
    canvas.drawOval(
      Rect.fromCenter(center: Offset(x, y), width: rx * 2, height: ry * 2),
      p,
    );
  }

  Path _bodyPath() => Path()
    ..moveTo(0, -112)
    ..cubicTo(72, -112, 102, -62, 98, -10)
    ..cubicTo(96, 20, 80, 36, 76, 62)
    ..cubicTo(86, 112, 60, 150, 0, 150)
    ..cubicTo(-60, 150, -86, 112, -76, 62)
    ..cubicTo(-80, 36, -96, 20, -98, -10)
    ..cubicTo(-102, -62, -72, -112, 0, -112)
    ..close();

  void _arm(Canvas canvas, double x, double y, double angle) {
    canvas.save();
    canvas.translate(x, y);
    canvas.rotate(angle);
    _oval(
      canvas,
      0,
      22,
      14,
      26,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-14, 0),
          const Offset(14, 48),
          <Color>[_mix(c.main, c.accent, 0.45), _mix(c.main, c.deep, 0.6)],
        ),
    );
    _oval(canvas, -4, 14, 5, 12, Paint()..color = _a(_white, 0.16));
    canvas.restore();
  }

  /// What the screen shows. Drawn twice: once blurred as a glow, once crisp.
  void _screenContent(Canvas canvas, Color color, MaskFilter? blur) {
    final t = f.t;
    final greet = f.mix[0], listen = f.mix[1], think = f.mix[2];
    final speak = f.mix[3];
    final a = f.level;
    const cy = -44.0;
    final ex = listen * f.look * 8;

    if (greet > 0.01) {
      final eyes = Paint()
        ..color = _a(color, greet)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 7
        ..maskFilter = blur;
      canvas.drawPath(
        Path()
          ..moveTo(-36, cy + 5)
          ..quadraticBezierTo(-24, cy - 13, -12, cy + 5)
          ..moveTo(12, cy + 5)
          ..quadraticBezierTo(24, cy - 13, 36, cy + 5),
        eyes,
      );
      canvas.drawPath(
        Path()
          ..moveTo(-8, cy + 20)
          ..quadraticBezierTo(0, cy + 29, 8, cy + 20),
        eyes..strokeWidth = 5,
      );
    }

    if (listen > 0.01) {
      final bp = t % 3.4;
      final blink = bp < 0.2 ? 1 - 0.88 * math.sin(math.pi * bp / 0.2) : 1.0;
      final p = Paint()
        ..color = _a(color, listen)
        ..maskFilter = blur;
      final ry = math.max(1.5, 12 * blink);
      _oval(canvas, -24 + ex, cy - 2, 12, ry, p);
      _oval(canvas, 24 + ex, cy - 2, 12, ry, p);
      canvas.drawCircle(Offset(ex * 0.5, cy + 24), 3.5, p);
    }

    if (think > 0.01) {
      final p = Paint()
        ..color = _a(color, think)
        ..maskFilter = blur;
      for (var i = 0; i < 3; i++) {
        final hop = math.max(0.0, math.sin(t * _tau * 0.8 - i * 0.9)) * 10;
        canvas.drawCircle(Offset((i - 1) * 24.0, cy + 4 - hop), 7, p);
      }
    }

    if (speak > 0.01) {
      final p = Paint()
        ..color = _a(color, speak)
        ..maskFilter = blur;
      const heights = <double>[18, 40, 56, 34, 20];
      for (var i = 0; i < 5; i++) {
        final wobble = math
            .sin(t * _tau * (0.6 + 0.1 * i) + i * 1.3)
            .abs()
            .toDouble();
        final h = math.max(
          10.0,
          heights[i] * (0.4 + 0.6 * wobble) * (0.65 + 0.35 * a),
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromCenter(
              center: Offset((i - 2) * 21.0, cy + 2),
              width: 10,
              height: h,
            ),
            const Radius.circular(5),
          ),
          p,
        );
      }
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    final t = f.t;
    final greet = f.mix[0], listen = f.mix[1], think = f.mix[2];
    final speak = f.mix[3];
    final a = f.level;
    final gx = listen * f.look;
    final bob = math.sin(t * _tau * 0.4) * 3;

    // The character is designed in a 415-unit square around its middle.
    final s = size.shortestSide / 415;
    canvas.save();
    canvas.translate(size.width / 2, size.height * 0.481);
    canvas.scale(s);

    if (showShadow) {
      canvas.save();
      canvas.translate(0, 172);
      canvas.scale(1, 0.13);
      _glow(canvas, Offset.zero, 96 - bob * 2, _black, 0.34);
      canvas.restore();
    }

    // Feet stay planted.
    for (final sx in <double>[-1, 1]) {
      _oval(
        canvas,
        sx * 32,
        160,
        27,
        14,
        Paint()
          ..shader = ui.Gradient.linear(
            const Offset(0, 146),
            const Offset(0, 174),
            <Color>[_mix(c.main, c.deep, 0.35), _mix(c.main, c.deep, 0.85)],
          ),
      );
      _oval(canvas, sx * 32 - 6, 154, 10, 4, Paint()..color = _a(_white, 0.12));
    }

    // The body leans and bounces about its feet.
    canvas.translate(0, bob + listen * 3);
    canvas.translate(0, 150);
    canvas.rotate(gx * 0.035 + greet * math.sin(t * math.pi) * 0.02);
    canvas.scale(1, 1 + speak * a * 0.025);
    canvas.translate(0, -150);

    _arm(canvas, -72, 52, 0.45 + speak * a * 0.14 + think * 0.1);
    _arm(
      canvas,
      72,
      52,
      -0.45 - greet * (1.85 + 0.3 * math.sin(t * _tau * 2)) - speak * a * 0.14,
    );

    // The tuft on top sways.
    canvas.save();
    canvas.translate(4, -110);
    canvas.rotate(
      0.28 +
          math.sin(t * _tau * 0.25) * 0.12 +
          think * math.sin(t * _tau) * 0.06,
    );
    canvas.drawPath(
      Path()
        ..moveTo(0, 6)
        ..cubicTo(-18, -12, -9, -42, 7, -46)
        ..cubicTo(16, -30, 13, -8, 0, 6)
        ..close(),
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(-10, -46),
          const Offset(10, 6),
          <Color>[c.glow, c.accent],
        ),
    );
    canvas.restore();

    // The body: lit from the top left, a deeper shade of the same hue below.
    final body = _bodyPath();
    canvas.drawPath(
      body,
      Paint()
        ..shader = ui.Gradient.radial(
          const Offset(-36, -72),
          270,
          <Color>[
            _mix(c.main, _white, 0.38),
            _mix(c.main, c.accent, 0.4),
            c.main,
            _mix(c.main, c.deep, 0.75),
          ],
          const <double>[0, 0.3, 0.68, 1],
        ),
    );
    canvas.save();
    canvas.clipPath(body);
    canvas.save();
    canvas.translate(0, 46);
    canvas.scale(1, 0.35);
    _glow(canvas, Offset.zero, 90, c.deep, 0.3); // soft crease under the head
    canvas.restore();
    _glow(canvas, const Offset(-22, 92), 70, c.accent, 0.35);
    _glow(canvas, const Offset(70, 120), 60, c.deep, 0.35);
    _glow(canvas, const Offset(-76, 18), 15, c.accent, 0.85); // cheeks
    _glow(canvas, const Offset(76, 18), 15, c.accent, 0.85);
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 12
        ..color = _a(c.glow, 0.22),
    );
    canvas.save();
    canvas.translate(-60, -88);
    canvas.rotate(-0.6);
    canvas.scale(1, 0.42);
    _glow(canvas, Offset.zero, 22, _white, 0.8); // highlight
    canvas.restore();
    canvas.restore();

    // The screen.
    final screen = RRect.fromRectAndRadius(
      const Rect.fromLTWH(-70, -86, 140, 86),
      const Radius.circular(38),
    );
    canvas.drawRRect(
      screen,
      Paint()
        ..shader = ui.Gradient.linear(
          const Offset(0, -86),
          Offset.zero,
          <Color>[_mix(c.screen, c.deep, 0.22), c.screen],
        ),
    );
    canvas.save();
    canvas.clipRRect(screen);
    canvas.drawPath(
      Path()
        ..moveTo(-70, -86)
        ..lineTo(-10, -86)
        ..lineTo(-50, 0)
        ..lineTo(-70, 0)
        ..close(),
      Paint()..color = _a(_white, 0.06),
    );
    _glow(canvas, const Offset(0, -43), 60, c.accent, 0.10 + 0.08 * speak * a);
    _screenContent(
      canvas,
      _a(c.accent, 0.9),
      const MaskFilter.blur(BlurStyle.normal, 6),
    );
    _screenContent(canvas, c.ink, null);
    canvas.restore();
    canvas.drawRRect(
      screen,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..shader = ui.Gradient.linear(
          const Offset(-70, -86),
          const Offset(70, 0),
          <Color>[_a(c.glow, 0.95), _a(c.accent, 0.55)],
        ),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(_BuddyPainter old) =>
      old.c != c || old.showShadow != showShadow || old.f != f;
}
