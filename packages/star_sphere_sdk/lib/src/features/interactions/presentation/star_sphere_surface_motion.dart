import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show lerpDouble;

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// Design "Transitions & motion" (one vocabulary): every number below is the
// board's. With reduced motion every transition becomes a 120 ms fade (or a
// jump), and the Confirm arming hold stays: it is a safety rule, not
// decoration.

/// The motion tokens of the Active Interaction Surface.
abstract final class StarSphereMotion {
  /// Open: the surface rises from the composer edge.
  static const open = Duration(milliseconds: 360);

  /// Every surface that appears, grows or shrinks (open, minimise,
  /// restore): starts gently and lands softly. A front-loaded curve (M3
  /// emphasized decelerate) spent most of its travel while the first frame
  /// of a new panel was still being built, so on a phone the panel seemed
  /// to pop in with no motion.
  static const Curve enter = Curves.easeInOutCubic;

  /// Open: the live chip fades in after the surface started.
  static const chipFade = Duration(milliseconds: 150);
  static const chipDelay = Duration(milliseconds: 80);

  /// Reduced motion: every transition.
  static const reduced = Duration(milliseconds: 120);

  /// Select: the chosen row's success tint.
  static const tint = Duration(milliseconds: 120);

  /// Select / success: the surface folds into its chip.
  static const fold = Duration(milliseconds: 300);

  /// Replace (`new_cards`): cross-fade and slide toward the reading
  /// direction; the one-time notice stays this long.
  static const replace = Duration(milliseconds: 200);
  static const replaceSlide = 8.0;
  static const replaceNotice = Duration(seconds: 3);

  /// Revision: changed values flash once.
  static const flash = Duration(milliseconds: 150);

  /// ✕ / swipe → pill.
  static const minimise = Duration(milliseconds: 300);

  /// Reject / cancel / expire: the surface slides down.
  static const close = Duration(milliseconds: 260);

  /// Expand / collapse: a release faster than this snaps to the next
  /// detent in its direction (px/s).
  static const snapVelocity = 800.0;

  /// Expand / collapse: the release spring (stiffness 400, damping 0.9).
  static final spring = SpringDescription.withDampingRatio(
    mass: 1,
    stiffness: 400,
    ratio: 0.9,
  );

  /// Scrim opacity of an expanded surface (dark themes need more).
  static double scrim(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? 0.56 : 0.36;

  /// The platform asks for reduced motion.
  static bool reduce(BuildContext context) =>
      MediaQuery.maybeDisableAnimationsOf(context) ?? false;
}

/// Opacity of a surface that is [t] (0 → 1) through appearing (read
/// backwards: disappearing). It is opaque well before it stops moving, so
/// the fade reads as arriving, not as a ghost.
double starSphereSurfaceFade(double t) =>
    Curves.easeOut.transform((t / 0.6).clamp(0.0, 1.0));

/// What the surface's chrome asks of its host (drag-to-resize, animated
/// minimise / collapse). Without a host the surface acts on its controller
/// directly.
abstract interface class StarSphereSurfaceGestures {
  /// The header started a vertical drag (a list in Peek or Sheet).
  void dragStart();

  /// The finger moved by [dy] px (down is positive).
  void dragUpdate(double dy);

  /// Released at [velocityY] px/s (down is positive).
  void dragEnd(double velocityY);

  /// ✕ / ⌄ / swipe down: to the pill (animated). Client-only.
  void minimise();

  /// ⤡: Sheet → Peek (animated).
  void collapse();
}

/// How an interaction leaves the surface.
enum StarSphereSurfaceExit {
  /// A choice or a success: the surface folds into its chip.
  fold,

  /// Reject, cancel, expire (or anything else): it slides down.
  close,

  /// Another interaction takes its place: cross-fade.
  replace,
}

/// The exit for the active interaction [oldId] when [newId] (or nothing)
/// takes its place.
StarSphereSurfaceExit starSphereSurfaceExitFor(
  StarSphereInteractionController ix,
  String oldId,
  String? newId,
) {
  if (newId != null) return StarSphereSurfaceExit.replace;
  final v = ix.interaction(oldId)?.view;
  if (v == null) return StarSphereSurfaceExit.close;
  // A choice (a list's, a detail's) or a submitted form folds into its
  // chip.
  if (v.kind != InteractionKind.proposal && (v.outcome?.isRecorded ?? false)) {
    return StarSphereSurfaceExit.fold;
  }
  if (v.state == InteractionState.succeeded) return StarSphereSurfaceExit.fold;
  return StarSphereSurfaceExit.close;
}

/// Duration of [exit] (reduced motion: 120 ms).
Duration starSphereExitDuration(StarSphereSurfaceExit exit, bool reduce) =>
    reduce
    ? StarSphereMotion.reduced
    : switch (exit) {
        StarSphereSurfaceExit.fold => StarSphereMotion.fold,
        StarSphereSurfaceExit.close => StarSphereMotion.close,
        StarSphereSurfaceExit.replace => StarSphereMotion.replace,
      };

/// Whether list [newId] replaced list [oldId] in the surface (design
/// "Replace (new_cards)"): both are cards, and the old one was superseded
/// by it or is older and still waiting.
bool starSphereIsListReplacement(
  StarSphereInteractionController ix,
  String oldId,
  String newId,
) {
  final o = ix.interaction(oldId);
  final n = ix.interaction(newId);
  if (o == null || n == null) return false;
  if (o.view.kind != InteractionKind.cards ||
      n.view.kind != InteractionKind.cards) {
    return false;
  }
  if (o.view.supersededBy == newId || n.view.supersedes == oldId) return true;
  if (o.view.state == InteractionState.superseded) return true;
  // Presented first, superseded a moment later: the newer list took over.
  final all = ix.interactions;
  final oi = all.indexWhere((e) => e.id == oldId);
  final ni = all.indexWhere((e) => e.id == newId);
  return o.view.outcome?.selected == null &&
      !o.view.isTerminal &&
      oi >= 0 &&
      ni > oi;
}

/// Once-only effects per conversation surface (they survive a remount of
/// the widget showing them, e.g. a chip scrolled out and back).
final class _Once {
  /// The last list the surface showed (a later list may have replaced it,
  /// even with a frame of nothing in between).
  String? lastList;
  final Set<String> chips = {};

  /// The chip on screen for each interaction (the fold flies to it).
  final Map<String, _StarSphereChipFadeInState> anchors = {};
  final Set<String> replaced = {};
  final Set<String> replacedShown = {};
}

final Expando<_Once> _once = Expando('star_sphere_once');

_Once _onceFor(Object owner) => _once[owner] ??= _Once();

/// Records that list [newId] is shown in [owner]'s surface; when it
/// replaced the list shown before it (directly, or after the old one was
/// superseded and the new one arrived a moment later), its notice shows
/// once.
void starSphereNoteListShown(
  StarSphereActiveInteractionController owner,
  String newId,
) {
  final o = _onceFor(owner);
  final ix = owner.interactions;
  if (ix.interaction(newId)?.view.kind != InteractionKind.cards) return;
  final last = o.lastList;
  if (last != null &&
      last != newId &&
      starSphereIsListReplacement(ix, last, newId)) {
    o.replaced.add(newId);
  }
  o.lastList = newId;
}

/// Whether the replace notice of [id] still has to show.
bool starSphereReplaceNoticePending(
  StarSphereActiveInteractionController owner,
  String id,
) {
  final o = _onceFor(owner);
  return o.replaced.contains(id) && !o.replacedShown.contains(id);
}

/// Keeps the surface's content while it changes interaction: the leaving
/// one folds, slides down or cross-fades out; the arriving one rises
/// (first open) or cross-fades in with an 8 px slide toward the reading
/// direction (replace). The leaving content is inert (no taps, no
/// semantics). [hold]: the host animates an overlay's exit itself, so the
/// leaving content only stays for that time.
class StarSphereSurfaceSwitcher extends StatefulWidget {
  const StarSphereSurfaceSwitcher({
    required this.id,
    required this.child,
    required this.exitFor,
    this.hold = false,
    this.onShown,
    this.flight,
    super.key,
  });

  /// A docked fold flies into the interaction's history chip (see
  /// [starSphereLaunchFold]); null keeps the in-place fold.
  final StarSphereFoldFlight? flight;

  /// The interaction shown (null: nothing).
  final String? id;
  final Widget child;
  final StarSphereSurfaceExit Function(String oldId, String? newId) exitFor;
  final bool hold;

  /// [id] arrived (also on first build): decides about the replace notice
  /// before its content is built.
  final void Function(String id)? onShown;

  @override
  State<StarSphereSurfaceSwitcher> createState() =>
      _StarSphereSurfaceSwitcherState();
}

class _Outgoing {
  _Outgoing(this.id, this.child, this.exit, this.controller);
  final String id;
  final Widget child;
  final StarSphereSurfaceExit exit;
  final AnimationController controller;
  bool hold = false;

  /// A proxy flies to the chip: the surface itself only fades and closes.
  bool flying = false;
}

class _StarSphereSurfaceSwitcherState extends State<StarSphereSurfaceSwitcher>
    with TickerProviderStateMixin {
  _Outgoing? _out;
  late final AnimationController _in = AnimationController(
    vsync: this,
    value: 1,
    duration: StarSphereMotion.open,
  );
  bool _inReplace = false;
  bool _inOpen = false;

  @override
  void initState() {
    super.initState();
    final id = widget.id;
    if (id != null) widget.onShown?.call(id);
  }

  @override
  void didUpdateWidget(StarSphereSurfaceSwitcher old) {
    super.didUpdateWidget(old);
    if (old.id == widget.id) return;
    final reduce = StarSphereMotion.reduce(context);
    final oldId = old.id;
    final newId = widget.id;
    // Content built for an overlay (Sheet / Focus) never lays out in the
    // dock: when the next interaction is docked, the old one just goes.
    if (oldId != null && !(old.hold && !widget.hold)) {
      final exit = widget.exitFor(oldId, newId);
      _out?.controller.dispose();
      final c = AnimationController(
        vsync: this,
        duration: starSphereExitDuration(exit, reduce),
      );
      final out = _Outgoing(oldId, old.child, exit, c)
        ..hold = widget.hold && newId == null;
      // Docked choice / success: a proxy flies into the chip. Measured
      // now (before this frame's layout), launched after the frame (the
      // overlay and the chip cannot change during a build).
      final flight = widget.flight;
      final box = context.findRenderObject();
      if (flight != null &&
          exit == StarSphereSurfaceExit.fold &&
          !out.hold &&
          !reduce &&
          starSphereHasFoldTarget(flight, oldId) &&
          box is RenderBox &&
          box.hasSize &&
          box.attached) {
        final from = box.localToGlobal(Offset.zero) & box.size;
        out.flying = true;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || !identical(_out, out)) return;
          _flight?.remove();
          _flight = starSphereLaunchFold(
            context,
            flight,
            oldId,
            from,
            onDone: () => _flight = null,
          );
          if (_flight == null) setState(() => out.flying = false);
        });
      }
      _out = out;
      c.forward().whenCompleteOrCancel(() {
        if (!mounted || !identical(_out, out)) return;
        setState(() => _out = null);
        c.dispose();
      });
    } else if (oldId != null) {
      _out?.controller.dispose();
      _out = null;
    }
    if (newId != null) {
      widget.onShown?.call(newId);
      _inReplace = oldId != null;
      _inOpen = oldId == null && !widget.hold;
      if (_inReplace || _inOpen) {
        _in.duration = reduce
            ? StarSphereMotion.reduced
            : _inReplace
            ? StarSphereMotion.replace
            : StarSphereMotion.open;
        _in.forward(from: 0);
      } else {
        _in.value = 1;
      }
    }
  }

  /// The running flight (removed if this goes away mid-flight).
  StarSphereFoldFlightHandle? _flight;

  @override
  void dispose() {
    _flight?.remove();
    _out?.controller.dispose();
    _in.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = StarSphereMotion.reduce(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final out = _out;
    // One constant structure (the content keeps its element when it starts
    // leaving, and nothing is remounted when an animation ends).
    return Stack(
      fit: StackFit.passthrough,
      alignment: Alignment.bottomCenter,
      children: [
        if (out != null)
          _layer(
            out.id,
            out.child,
            out.controller,
            leaving: true,
            builder: (t) => _exit(out, t, reduce, rtl),
          ),
        _layer(
          widget.id ?? '\u0000none',
          widget.child,
          _in,
          leaving: false,
          builder: (t) => _enter(t, reduce, rtl),
        ),
      ],
    );
  }

  Widget _layer(
    String id,
    Widget child,
    Animation<double> animation, {
    required bool leaving,
    required _Frame Function(double t) builder,
  }) => KeyedSubtree(
    key: ValueKey<String>(id),
    child: IgnorePointer(
      ignoring: leaving,
      child: ExcludeSemantics(
        excluding: leaving,
        child: AnimatedBuilder(
          animation: animation,
          child: child,
          builder: (context, child) {
            final f = builder(animation.value);
            return ClipRect(
              clipBehavior: f.clip ? Clip.hardEdge : Clip.none,
              child: Align(
                alignment: Alignment.topCenter,
                heightFactor: f.height,
                child: Opacity(
                  opacity: f.opacity,
                  // What arrives is announced at once, not when its fade
                  // ends.
                  alwaysIncludeSemantics: !leaving,
                  child: FractionalTranslation(
                    translation: Offset(0, f.dy),
                    child: Transform(
                      alignment: Alignment.topCenter,
                      transform: Matrix4.translationValues(f.dx, 0, 0)
                        ..scaleByDouble(f.scale, f.scale, 1, 1),
                      child: child,
                    ),
                  ),
                ),
              ),
            );
          },
        ),
      ),
    ),
  );

  _Frame _enter(double t, bool reduce, bool rtl) {
    if (t >= 1) return const _Frame();
    if (reduce) return _Frame(opacity: t);
    if (_inReplace) {
      // Arrives from the reading direction's start side.
      final dx = (1 - t) * StarSphereMotion.replaceSlide;
      return _Frame(opacity: t, dx: rtl ? -dx : dx);
    }
    if (_inOpen) {
      // Rises from the composer edge while it fades in.
      return _Frame(
        opacity: starSphereSurfaceFade(t),
        dy: 1 - StarSphereMotion.enter.transform(t),
      );
    }
    return const _Frame();
  }

  _Frame _exit(_Outgoing out, double t, bool reduce, bool rtl) {
    if (out.hold) return const _Frame();
    if (reduce) return _Frame(opacity: 1 - t);
    switch (out.exit) {
      case StarSphereSurfaceExit.replace:
        final dx = t * StarSphereMotion.replaceSlide;
        return _Frame(opacity: 1 - t, dx: rtl ? dx : -dx);
      case StarSphereSurfaceExit.fold when out.flying:
        // The proxy carries the fold to the chip; the panel makes room.
        final c = Curves.easeInOutCubic.transform(t);
        return _Frame(
          clip: true,
          height: 1 - c,
          opacity: (1 - t * 3).clamp(0.0, 1.0),
        );
      case StarSphereSurfaceExit.fold:
        // Without a chip to fly to (not built, no overlay): the surface
        // shrinks toward the history while it fades.
        final c = Curves.easeInOutCubic.transform(t);
        return _Frame(
          clip: true,
          height: 1 - c,
          opacity: (1 - c * 1.4).clamp(0.0, 1.0),
          scale: 1 - 0.06 * c,
        );
      case StarSphereSurfaceExit.close:
        // Slides down while it fades out.
        final c = Curves.easeInCubic.transform(t);
        return _Frame(
          clip: true,
          height: 1 - c,
          dy: c,
          opacity: starSphereSurfaceFade(1 - t),
        );
    }
  }
}

/// One frame of a surface transition.
final class _Frame {
  const _Frame({
    this.opacity = 1,
    this.dx = 0,
    this.dy = 0,
    this.scale = 1,
    this.height = 1,
    this.clip = false,
  });

  final double opacity;
  final double dx;

  /// Fraction of the child's height.
  final double dy;
  final double scale;
  final double height;
  final bool clip;
}

/// "Replaced the previous list with this one": shown once inside the new
/// list for 3 s (design "Replace (new_cards)").
class StarSphereReplacedNotice extends StatefulWidget {
  const StarSphereReplacedNotice({
    required this.owner,
    required this.interactionId,
    super.key,
  });

  final StarSphereActiveInteractionController owner;
  final String interactionId;

  @override
  State<StarSphereReplacedNotice> createState() =>
      _StarSphereReplacedNoticeState();
}

class _StarSphereReplacedNoticeState extends State<StarSphereReplacedNotice> {
  Timer? _timer;
  bool _visible = false;

  @override
  void initState() {
    super.initState();
    _check();
  }

  @override
  void didUpdateWidget(StarSphereReplacedNotice old) {
    super.didUpdateWidget(old);
    if (old.interactionId != widget.interactionId) _check();
  }

  void _check() {
    if (!starSphereReplaceNoticePending(widget.owner, widget.interactionId)) {
      return;
    }
    _onceFor(widget.owner).replacedShown.add(widget.interactionId);
    _visible = true;
    _timer?.cancel();
    _timer = Timer(StarSphereMotion.replaceNotice, () {
      if (mounted) setState(() => _visible = false);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
    final reduce = StarSphereMotion.reduce(context);
    return AnimatedSize(
      duration: reduce ? StarSphereMotion.reduced : StarSphereMotion.replace,
      alignment: Alignment.topCenter,
      child: !_visible
          ? const SizedBox(width: double.infinity)
          : Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Semantics(
                liveRegion: true,
                child: Container(
                  key: Key('ix_replaced_notice_${widget.interactionId}'),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: scheme.primaryContainer.withValues(alpha: 0.6),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.swap_vert_rounded,
                        size: 16,
                        color: scheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          NexaLocalizations.of(context).ixListReplaced,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onPrimaryContainer,
                            fontWeight: FontWeight.w600,
                          ),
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

/// The live chip fades in once, 80 ms after its surface started opening
/// (150 ms; reduced motion: 120 ms). Never replays: not on scroll-back, not
/// for a stored snapshot or an interaction seen before.
class StarSphereChipFadeIn extends StatefulWidget {
  const StarSphereChipFadeIn({
    required this.owner,
    required this.interaction,
    required this.live,
    required this.child,
    super.key,
  });

  final StarSphereActiveInteractionController owner;
  final StarSphereInteraction interaction;
  final bool live;
  final Widget child;

  @override
  State<StarSphereChipFadeIn> createState() => _StarSphereChipFadeInState();
}

class _StarSphereChipFadeInState extends State<StarSphereChipFadeIn>
    with SingleTickerProviderStateMixin {
  AnimationController? _c;
  late final Animation<double> _opacity;

  @override
  void initState() {
    super.initState();
    final e = widget.interaction;
    final seen = e.firstSeenAt;
    final fresh =
        widget.live &&
        !e.stored &&
        !e.restored &&
        seen != null &&
        clock.now().toUtc().difference(seen).abs() < const Duration(seconds: 2);
    if (_onceFor(widget.owner).chips.add(e.id) && fresh) {
      _c = AnimationController(vsync: this);
    }
    _onceFor(widget.owner).anchors[e.id] = this;
  }

  /// A fold is flying here: the chip appears when it lands.
  bool _landing = false;

  set landing(bool v) {
    if (mounted && v != _landing) setState(() => _landing = v);
  }

  /// The chip's rect in [ancestor]'s coordinates, or null when not laid out.
  Rect? rectIn(RenderBox ancestor) {
    final box = mounted ? context.findRenderObject() : null;
    if (box is! RenderBox || !box.hasSize || !box.attached) return null;
    return box.localToGlobal(Offset.zero, ancestor: ancestor) & box.size;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final c = _c;
    if (c == null || c.isAnimating || c.value > 0) return;
    final reduce = StarSphereMotion.reduce(context);
    final delay = reduce ? Duration.zero : StarSphereMotion.chipDelay;
    final fade = reduce ? StarSphereMotion.reduced : StarSphereMotion.chipFade;
    final total = delay + fade;
    c.duration = total;
    _opacity = CurvedAnimation(
      parent: c,
      curve: Interval(
        delay.inMicroseconds / total.inMicroseconds,
        1,
        curve: Curves.easeOut,
      ),
    );
    c.forward();
  }

  @override
  void dispose() {
    final anchors = _onceFor(widget.owner).anchors;
    if (identical(anchors[widget.interaction.id], this)) {
      anchors.remove(widget.interaction.id);
    }
    _c?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final child = _c == null
        ? widget.child
        : FadeTransition(opacity: _opacity, child: widget.child);
    return Opacity(opacity: _landing ? 0 : 1, child: child);
  }
}

/// A value that changed in the revision on screen flashes once (150 ms):
/// a soft accent tint that comes and goes. [token] identifies the
/// revision, so the same revision never flashes twice.
class StarSphereValueFlash extends StatefulWidget {
  const StarSphereValueFlash({
    required this.on,
    required this.token,
    required this.child,
    super.key,
  });

  final bool on;
  final Object token;
  final Widget child;

  @override
  State<StarSphereValueFlash> createState() => _StarSphereValueFlashState();
}

class _StarSphereValueFlashState extends State<StarSphereValueFlash>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: StarSphereMotion.flash,
  );
  Object? _flashed;

  @override
  void initState() {
    super.initState();
    _maybeFlash();
  }

  @override
  void didUpdateWidget(StarSphereValueFlash old) {
    super.didUpdateWidget(old);
    _maybeFlash();
  }

  void _maybeFlash() {
    if (!widget.on || _flashed == widget.token) return;
    _flashed = widget.token;
    _c.forward(from: 0);
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.on) return widget.child;
    final tint = Theme.of(context).colorScheme.primary;
    return AnimatedBuilder(
      animation: _c,
      child: widget.child,
      builder: (context, child) {
        final t = _c.value;
        final a = _c.isAnimating ? math.sin(math.pi * t) * 0.22 : 0.0;
        return DecoratedBox(
          key: widget.key == null ? const Key('ix_value_flash') : null,
          decoration: BoxDecoration(
            color: tint.withValues(alpha: a),
            borderRadius: BorderRadius.circular(6),
          ),
          child: child,
        );
      },
    );
  }
}

/// Confirm's arming hold made visible (design "Confirm button"): a fill
/// grows across the button for the hold, then the button is ready. Purely
/// visual: the button is enabled only by
/// [StarSphereInteraction.canAnswer] (the controller's timer), never by
/// this animation. Screen readers hear "Confirm getting ready". Reduced
/// motion: no fill animation, the hold stays.
class StarSphereArmingFill extends StatefulWidget {
  const StarSphereArmingFill({
    required this.armedAt,
    required this.from,
    required this.child,
    this.color,
    this.track,
    super.key,
  });

  /// The button's own fill while it arms, drawn under the fill and the
  /// label (the child's background is then clear). Null: the fill is laid
  /// over the child.
  final Color? track;

  /// When the hold ends (device clock).
  final DateTime armedAt;

  /// When the hold started (device clock); null: unknown (fill from the
  /// remaining time).
  final DateTime? from;
  final Widget child;
  final Color? color;

  @override
  State<StarSphereArmingFill> createState() => _StarSphereArmingFillState();
}

class _StarSphereArmingFillState extends State<StarSphereArmingFill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _start();
  }

  @override
  void didUpdateWidget(StarSphereArmingFill old) {
    super.didUpdateWidget(old);
    if (old.armedAt != widget.armedAt || old.from != widget.from) _start();
  }

  void _start() {
    if (StarSphereMotion.reduce(context)) {
      _c.stop();
      return;
    }
    final now = clock.now();
    final left = widget.armedAt.difference(now);
    if (left <= Duration.zero) {
      _c.value = 1;
      return;
    }
    final from = widget.from;
    final total = from == null ? left : widget.armedAt.difference(from);
    final done = total.inMicroseconds <= 0
        ? 1.0
        : (1 - left.inMicroseconds / total.inMicroseconds).clamp(0.0, 1.0);
    _c
      ..value = done
      ..duration = total;
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduce = StarSphereMotion.reduce(context);
    final color =
        widget.color ??
        Theme.of(context).colorScheme.primary.withValues(alpha: 0.32);
    return Semantics(
      container: true,
      button: true,
      enabled: false,
      label: NexaLocalizations.of(context).ixConfirmArming,
      excludeSemantics: true,
      child: Stack(
        fit: StackFit.passthrough,
        children: [
          if (widget.track == null) widget.child,
          Positioned.fill(
            child: IgnorePointer(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(999),
                child: ColoredBox(
                  color: widget.track ?? const Color(0x00000000),
                  child: reduce
                      ? null
                      : AnimatedBuilder(
                          animation: _c,
                          builder: (context, _) => Align(
                            alignment: AlignmentDirectional.centerStart,
                            child: FractionallySizedBox(
                              widthFactor: _c.value,
                              heightFactor: 1,
                              child: ColoredBox(color: color),
                            ),
                          ),
                        ),
                ),
              ),
            ),
          ),
          // The label stays above the fill, readable all the way.
          if (widget.track != null) widget.child,
        ],
      ),
    );
  }
}

/// What a fold flight needs from its surface: whose chips to look up, and
/// what the proxy shows (the interaction's title and kind icon).
final class StarSphereFoldFlight {
  const StarSphereFoldFlight({required this.owner, required this.describe});

  final StarSphereActiveInteractionController owner;
  final ({String title, IconData icon})? Function(String id) describe;
}

/// Whether a chip of [id] is on screen for a fold to fly to.
bool starSphereHasFoldTarget(StarSphereFoldFlight flight, String id) =>
    _onceFor(flight.owner).anchors[id]?.mounted ?? false;

/// A running fold flight.
final class StarSphereFoldFlightHandle {
  StarSphereFoldFlightHandle._(this._entry, this._anchor);

  final OverlayEntry _entry;
  final _StarSphereChipFadeInState _anchor;
  bool _removed = false;

  void remove() {
    if (_removed) return;
    _removed = true;
    _anchor.landing = false;
    _entry.remove();
  }
}

/// Design "Select → collapse" / "Succeeded": the surface folds into its
/// history chip. A stateless proxy (the chip's shape: kind icon and title)
/// flies in the root [Overlay] from [from] (global) to the chip's live
/// position (re-read every frame: the history scrolls as the surface
/// closes) in 300 ms, morphing radius, height and fill; the chip shows
/// when it lands. Nothing real moves (no element leaves its place, no
/// image capture). Returns null — the caller keeps the in-place fold —
/// when there is no overlay, no chip laid out for [id], or reduced motion.
StarSphereFoldFlightHandle? starSphereLaunchFold(
  BuildContext context,
  StarSphereFoldFlight flight,
  String id,
  Rect from, {
  VoidCallback? onDone,
}) {
  if (StarSphereMotion.reduce(context)) return null;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  final anchor = _onceFor(flight.owner).anchors[id];
  final look = flight.describe(id);
  if (overlay == null || anchor == null || !anchor.mounted || look == null) {
    return null;
  }
  final overlayBox = overlay.context.findRenderObject();
  if (overlayBox is! RenderBox || !overlayBox.hasSize) return null;
  final to = anchor.rectIn(overlayBox);
  if (to == null) return null;
  // Only a chip that is (at least partly) on screen.
  if (!(Offset.zero & overlayBox.size).overlaps(to)) return null;
  final start = Rect.fromPoints(
    overlayBox.globalToLocal(from.topLeft),
    overlayBox.globalToLocal(from.bottomRight),
  );
  final theme = Theme.of(context);
  final style = StarSphereInteractionTheme.of(context);
  final fromColor = starSphereSurfaceColor(context);
  final toColor = style.chipColor ?? theme.colorScheme.surfaceContainerHigh;
  late final StarSphereFoldFlightHandle handle;
  final entry = OverlayEntry(
    builder: (_) => _FoldFlight(
      start: start,
      end: () => anchor.rectIn(overlayBox),
      lastEnd: to,
      fromRadius: style.surfaceRadius,
      toRadius: style.chipRadius,
      fromColor: fromColor,
      toColor: toColor,
      title: look.title,
      icon: look.icon,
      theme: theme,
      textDirection: Directionality.of(context),
      onDone: () {
        handle.remove();
        onDone?.call();
      },
    ),
  );
  handle = StarSphereFoldFlightHandle._(entry, anchor);
  anchor.landing = true;
  overlay.insert(entry);
  return handle;
}

class _FoldFlight extends StatefulWidget {
  const _FoldFlight({
    required this.start,
    required this.end,
    required this.lastEnd,
    required this.fromRadius,
    required this.toRadius,
    required this.fromColor,
    required this.toColor,
    required this.title,
    required this.icon,
    required this.theme,
    required this.textDirection,
    required this.onDone,
  });

  final Rect start;
  final Rect? Function() end;
  final Rect lastEnd;
  final double fromRadius;
  final double toRadius;
  final Color fromColor;
  final Color toColor;
  final String title;
  final IconData icon;
  final ThemeData theme;
  final TextDirection textDirection;
  final VoidCallback onDone;

  @override
  State<_FoldFlight> createState() => _FoldFlightState();
}

class _FoldFlightState extends State<_FoldFlight>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    duration: StarSphereMotion.fold,
  );
  late Rect _end = widget.lastEnd;

  @override
  void initState() {
    super.initState();
    _c.forward().whenCompleteOrCancel(() {
      if (mounted) widget.onDone();
    });
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _c,
          builder: (context, _) {
            _end = widget.end() ?? _end;
            final t = StarSphereMotion.enter.transform(_c.value);
            final r = Rect.lerp(widget.start, _end, t)!;
            final radius = lerpDouble(widget.fromRadius, widget.toRadius, t)!;
            final scheme = widget.theme.colorScheme;
            return Stack(
              children: [
                Positioned.fromRect(
                  rect: r,
                  child: Material(
                    key: const Key('ix_fold_flight'),
                    color: Color.lerp(widget.fromColor, widget.toColor, t),
                    elevation: 8 * (1 - t),
                    shadowColor: Colors.black.withValues(alpha: 0.25),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(radius),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Directionality(
                      textDirection: widget.textDirection,
                      child: Opacity(
                        // The chip's content appears as it lands.
                        opacity: Curves.easeIn.transform(t),
                        child: Padding(
                          padding: const EdgeInsetsDirectional.fromSTEB(
                            8,
                            8,
                            10,
                            8,
                          ),
                          child: Row(
                            children: [
                              Icon(
                                widget.icon,
                                size: 18,
                                color: scheme.onSurfaceVariant,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  widget.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.clip,
                                  style: widget.theme.textTheme.titleSmall
                                      ?.copyWith(fontWeight: FontWeight.w600),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
