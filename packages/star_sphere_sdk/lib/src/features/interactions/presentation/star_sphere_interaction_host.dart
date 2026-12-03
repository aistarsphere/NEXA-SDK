import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/physics.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_ui_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ui_document_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_viewport_insets.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_ui_document.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_overlay.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Hosts the Active Interaction Surface for one conversation surface
/// (design "Active surface state model"):
///
/// * Peek and the minimised pill are docked: [builder] receives the surface
///   and places it above its composer;
/// * Sheet is drawn over the whole conversation, composer included, with a
///   scrim (design "Expanded results"). A scrim tap collapses a list Sheet
///   to Peek or minimises a light review. Android back does the same
///   instead of leaving the screen.
/// * Focus takes the whole app screen (design "Checkout · focused review"):
///   it is painted in the root [Overlay] above the host app's own app bar
///   and navigation, below the status bar, with its own ⌄ app bar. The
///   surface stays at its place in the element tree ([OverlayPortal]), so
///   it is still the same element. Only ⌄ and back minimise it; it is never
///   dragged closed.
/// * While a review is approved / executing
///   ([StarSphereActiveInteractionController.locked]) neither the scrim nor
///   back hides it (back stays in the chat and does nothing).
///
/// Size: a Sheet takes what its content needs, up to the whole
/// conversation viewport ([overlayHeight], less the part of this host
/// that lies under the status bar); Focus takes the screen. The floating
/// call control (`StarSphereCallControlInsets`) is never covered: a Sheet
/// and Focus end above it, so their buttons stay visible and tappable.
///
/// Motion (design "Transitions & motion"): an overlay rises and fades in
/// in 280 ms (emphasized-decelerate) and leaves, fading, in 240 ms
/// (minimise); a list's Peek
/// and Sheet are resized by dragging the header, following the finger
/// with the scrim tied to the drag, and released on a spring (a fling
/// faster than 800 px/s snaps to the next detent). With reduced motion
/// these become 120 ms fades or jumps.
///
/// The surface is one element in every state, so form drafts, sends in
/// flight and the Confirm arming survive a detent change. Nothing here
/// sends anything: closing is always client-only.
class StarSphereInteractionHost extends StatefulWidget {
  const StarSphereInteractionHost({
    required this.active,
    required this.dockedHeight,
    required this.overlayHeight,
    required this.builder,
    this.bottomInset = 0,
    this.onOpenUrl,
    this.documents,
    this.openExternal,
    this.fromCall = false,
    this.focusOverApp = true,
    this.overlayShown,
    super.key,
  });

  /// Set to whether a Sheet / Focus (or its exit, or a drag) is drawn over
  /// the conversation, after the frame that shows it. The chat moves its
  /// call pill above the overlay with it, so mute and end stay reachable.
  final ValueNotifier<bool>? overlayShown;

  /// Focus covers the whole app screen (root overlay). False keeps it over
  /// this host's own area: e.g. while a call pill above the chat must stay
  /// one tap away (call controls are always visible).
  final bool focusOverApp;

  /// The hosted interactions are a live call's, shown over the chat
  /// ([StarSphereInteractionSurface.fromCall]).
  final bool fromCall;

  final StarSphereActiveInteractionController active;

  /// `nexa.ui/1` documents shown through the same surface (null: none).
  /// An active interaction always wins; a document shows only while no
  /// interaction is active.
  final StarSphereActiveUiDocumentController? documents;

  /// Opens a document's https links outside the app.
  final NexaExternalOpener? openExternal;

  /// The height the docked surface sizes Peek from (the space above the
  /// composer).
  final double dockedHeight;

  /// The height a Sheet may take: the conversation viewport, from the
  /// top of this host down to [bottomInset] (Focus takes the whole
  /// screen). The host itself keeps the status bar and the floating call
  /// control free.
  final double overlayHeight;

  /// Keyboard inset the overlay stays above (when the host's content is not
  /// already resized by a Scaffold).
  final double bottomInset;

  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// Builds the conversation; `docked` is the surface to place above the
  /// composer, or null while it is drawn as an overlay.
  final Widget Function(BuildContext context, Widget? docked) builder;

  @override
  State<StarSphereInteractionHost> createState() =>
      _StarSphereInteractionHostState();
}

class _StarSphereInteractionHostState extends State<StarSphereInteractionHost>
    with TickerProviderStateMixin, WidgetsBindingObserver
    implements StarSphereSurfaceGestures {
  final GlobalKey _surfaceKey = GlobalKey(debugLabel: 'ix_surface');
  final GlobalKey _documentKey = GlobalKey(debugLabel: 'ui_surface');
  final OverlayPortalController _portal = OverlayPortalController();

  /// 0 = overlay hidden, 1 = shown (rises in, slides out).
  late final AnimationController _presence = AnimationController(
    vsync: this,
    duration: StarSphereMotion.open,
  );

  /// The scrim of a Sheet / Focus whose interaction was replaced by a
  /// docked one: it fades out (1 → 0) instead of being cut.
  late final AnimationController _scrimOut = AnimationController(
    vsync: this,
    duration: StarSphereMotion.replace,
  );

  /// The drag-to-resize spring (height in px).
  late final AnimationController _spring = AnimationController.unbounded(
    vsync: this,
  );

  _Shown _was = const _Shown(null, false, false);

  /// The overlay stays for the exit of an interaction that closed in it.
  _Exit? _exit;

  /// A dismiss animation runs (no taps meanwhile).
  bool _dismissing = false;

  /// The next overlay appears without its entrance (it was dragged open).
  bool _skipEnter = false;

  // Drag-to-resize (lists only, chat only).
  double? _dragH;
  bool _dragFromSheet = false;
  double _peekH = 0;
  double _sheetH = 0;
  double _gap = 0;
  double? _lastPeekH;
  double? _lastGap;

  /// A fold flying into its chip (removed if this host goes away).
  StarSphereFoldFlightHandle? _flight;

  /// Whether the last build drew an overlay ([widget.overlayShown]).
  bool _overlayNow = false;

  /// Bumped by each new drag: a release spring that was interrupted (the
  /// finger grabbed it again) does not commit its old target.
  int _dragGeneration = 0;

  StarSphereActiveInteractionController get _active => widget.active;

  /// What this host keeps free of its own box (status bar, the floating
  /// call control), as of the last build.
  StarSphereViewportInsets _viewport = const StarSphereViewportInsets();

  /// The inset every overlay ends above: the keyboard ([widget.bottomInset])
  /// or the floating call control, whichever reaches higher.
  double get _inset => math.max(widget.bottomInset, _viewport.bottom);

  /// The height a Sheet may take: the conversation viewport.
  double get _overlayHeight => math.max(
    0,
    widget.overlayHeight - (_inset - widget.bottomInset) - _viewport.top,
  );

  /// The height the docked surface sizes Peek from.
  double get _dockedHeight =>
      math.max(0, widget.dockedHeight - (_inset - widget.bottomInset));

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _portal.show();
    _spring.addListener(() {
      if (_spring.isAnimating && mounted) {
        setState(() => _dragH = _spring.value);
      }
    });
    _listen(widget.active, widget.documents);
    _was = _shown();
    _presence.value = _was.overlay ? 1 : 0;
  }

  @override
  void didUpdateWidget(StarSphereInteractionHost old) {
    super.didUpdateWidget(old);
    if (old.active != widget.active || old.documents != widget.documents) {
      _unlisten(old.active, old.documents);
      _listen(widget.active, widget.documents);
      _changed();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _flight?.remove();
    _unlisten(widget.active, widget.documents);
    _presence.dispose();
    _scrimOut.dispose();
    _spring.dispose();
    super.dispose();
  }

  @override
  void didChangeMetrics() {
    // Focus reads the window's insets (status bar, keyboard) itself.
    if (mounted && _was.focus) setState(() {});
  }

  void _listen(
    StarSphereActiveInteractionController a,
    StarSphereActiveUiDocumentController? d,
  ) {
    a.addListener(_changed);
    a.interactions.addListener(_changed);
    d?.addListener(_changed);
  }

  void _unlisten(
    StarSphereActiveInteractionController a,
    StarSphereActiveUiDocumentController? d,
  ) {
    a.removeListener(_changed);
    a.interactions.removeListener(_changed);
    d?.removeListener(_changed);
  }

  bool _tall(StarSphereSurfaceDetent? d) =>
      d == StarSphereSurfaceDetent.sheet || d == StarSphereSurfaceDetent.focus;

  /// What the controllers ask for now.
  _Shown _shown() {
    final a = _active;
    final docs = widget.documents;
    final interaction = starSphereInteractionShown(a);
    if (interaction) {
      final tall = _tall(a.detent);
      return _Shown(
        a.activeId,
        tall,
        tall && a.detent == StarSphereSurfaceDetent.focus,
      );
    }
    if (docs?.activeId != null && _tall(docs!.detent)) {
      return _Shown(
        null,
        true,
        docs.detent == StarSphereSurfaceDetent.focus,
        document: true,
      );
    }
    return const _Shown(null, false, false);
  }

  bool get _reduce => StarSphereMotion.reduce(context);

  void _changed() {
    if (!mounted) return;
    final now = _shown();
    final was = _was;
    _was = now;
    // Another interaction took the surface while the previous one was
    // still leaving its overlay, and it is docked: the exit is over (the
    // new one fades in at the dock; the scrim fades out).
    if (_exit != null && !now.overlay && starSphereInteractionShown(_active)) {
      _exit = null;
      _scrimOut.duration = _reduce
          ? StarSphereMotion.reduced
          : StarSphereMotion.replace;
      _scrimOut.reverse(from: _presence.value);
      _presence.value = 0;
    }
    if (!was.overlay && now.overlay) {
      _exit = null;
      if (_skipEnter || _dragH != null) {
        _presence.value = 1;
      } else {
        _presence.duration = _reduce
            ? StarSphereMotion.reduced
            : StarSphereMotion.open;
        _presence.forward(from: 0);
      }
    } else if (was.overlay && !now.overlay) {
      final gone =
          !was.document &&
          was.id != null &&
          _active.activeId == null &&
          !_active.minimised;
      if (gone && !_dismissing) {
        // The interaction closed while drawn over the chat: the overlay
        // stays for its exit (success folds, the rest slides down).
        final exit = starSphereSurfaceExitFor(
          _active.interactions,
          was.id!,
          null,
        );
        final d = starSphereExitDuration(exit, _reduce);
        final e = _Exit(was.focus, exit);
        // A choice made in the Sheet (or a success there): the proxy flies
        // into the chip, measured now, launched after the frame.
        if (exit == StarSphereSurfaceExit.fold && !_reduce) {
          final box = _surfaceKey.currentContext?.findRenderObject();
          final flight = starSphereFoldFlightFor(context, _active);
          final id = was.id!;
          if (box is RenderBox &&
              box.hasSize &&
              box.attached &&
              starSphereHasFoldTarget(flight, id)) {
            final from = box.localToGlobal(Offset.zero) & box.size;
            WidgetsBinding.instance.addPostFrameCallback((_) {
              if (!mounted) return;
              _flight?.remove();
              _flight = starSphereLaunchFold(
                context,
                flight,
                id,
                from,
                onDone: () => _flight = null,
              );
            });
          }
        }
        _exit = e;
        _presence.animateBack(0, duration: d).whenCompleteOrCancel(() {
          if (mounted && identical(_exit, e)) setState(() => _exit = null);
        });
      } else if (!_dismissing) {
        _presence.value = 0;
        // Replaced by an interaction that is docked: the new one fades
        // in at the dock (the surface's own switcher); the scrim fades
        // out with it.
        final next = _active.activeId;
        if (!was.document &&
            was.id != null &&
            next != null &&
            next != was.id &&
            !_active.minimised) {
          _scrimOut.duration = _reduce
              ? StarSphereMotion.reduced
              : StarSphereMotion.replace;
          _scrimOut.reverse(from: 1);
        }
      }
    }
    _skipEnter = false;
    setState(() {});
  }

  /// Hides the overlay (240 ms), then [commit]s (minimise / collapse /
  /// close). A running review is never hidden.
  void _dismissAnimated(VoidCallback commit) {
    if (_dismissing) return;
    if (!_was.document && _active.locked) return;
    if (_reduce || !_was.overlay) {
      commit();
      return;
    }
    _dismissing = true;
    final id = _active.activeId;
    final doc = widget.documents?.activeId;
    setState(() {});
    _presence
        .animateBack(0, duration: StarSphereMotion.minimise)
        .whenCompleteOrCancel(() {
          if (!mounted) return;
          _dismissing = false;
          // Only what the user dismissed: something else may be shown now.
          if (_active.activeId == id && widget.documents?.activeId == doc) {
            commit();
          }
          // Refused (locked meanwhile): show it again.
          if (_shown().overlay) _presence.value = 1;
          setState(() {});
        });
  }

  void _dismiss() {
    final s = _was;
    final docs = widget.documents;
    if (s.document && docs != null) {
      _dismissAnimated(() => docs.expanded ? docs.collapse() : docs.close());
      return;
    }
    if (_active.locked) return;
    final isCards = _active.active?.view.kind == InteractionKind.cards;
    if (isCards &&
        !_active.fullViewport &&
        _active.detent == StarSphereSurfaceDetent.sheet) {
      collapse();
    } else {
      _dismissAnimated(_active.dismiss);
    }
  }

  // ------------------------------------------------- StarSphereSurfaceGestures

  @override
  void minimise() => _dismissAnimated(_active.dismiss);

  @override
  void collapse() {
    // Full-viewport layer: there is no Peek to collapse to; it is dismissed
    // to its pill with the fade.
    if (_active.fullViewport) {
      minimise();
      return;
    }
    if (_reduce || _surfaceHeight() == null) {
      _active.collapse();
      return;
    }
    _beginResize();
    _release(0, target: _Target.peek);
  }

  double? _surfaceHeight() {
    final box = _surfaceKey.currentContext?.findRenderObject();
    return box is RenderBox && box.hasSize ? box.size.height : null;
  }

  double get _sheetMax {
    final style = StarSphereInteractionTheme.of(context);
    final h = _overlayHeight;
    return (h * style.sheetMaxHeight).clamp(160.0, math.max(160.0, h));
  }

  void _beginResize() {
    final h = _surfaceHeight();
    if (h == null) return;
    _dragGeneration++;
    _spring.stop();
    // Grabbed again while springing: keep the detents measured before.
    if (_dragH != null) return;
    final fromSheet = _active.detent == StarSphereSurfaceDetent.sheet;
    _dragFromSheet = fromSheet;
    _sheetH = _sheetMax;
    if (fromSheet) {
      _peekH = math.min(_lastPeekH ?? _overlayHeight * 0.4, h);
      _gap = _lastGap ?? (_overlayHeight - _dockedHeight);
    } else {
      _peekH = h;
      _gap = _dockedGap() ?? (_overlayHeight - _dockedHeight);
      _lastPeekH = h;
      _lastGap = _gap;
    }
    _gap = _gap.clamp(0.0, _overlayHeight);
    setState(() => _dragH = h);
  }

  /// Space between the docked surface's bottom and the host's (the
  /// composer).
  double? _dockedGap() {
    final s = _surfaceKey.currentContext?.findRenderObject();
    final me = context.findRenderObject();
    if (s is! RenderBox || me is! RenderBox || !s.hasSize || !me.hasSize) {
      return null;
    }
    final sb = s.localToGlobal(Offset(0, s.size.height)).dy;
    final mb = me.localToGlobal(Offset(0, me.size.height)).dy;
    return math.max(0, mb - sb - _inset);
  }

  @override
  void dragStart() {
    if (_active.locked) return;
    _beginResize();
  }

  @override
  void dragUpdate(double dy) {
    final h = _dragH;
    if (h == null || _spring.isAnimating) return;
    setState(() {
      _dragH = (h - dy).clamp(0.0, _overlayHeight);
    });
  }

  @override
  void dragEnd(double velocityY) {
    if (_dragH == null || _spring.isAnimating) return;
    _release(velocityY);
  }

  /// Snaps a released drag: a fling faster than 800 px/s goes to the next
  /// detent in its direction; otherwise the nearest one. Below half of
  /// Peek it minimises.
  void _release(double velocityY, {_Target? target}) {
    final h = _dragH;
    if (h == null) return;
    final up = -velocityY;
    final t = _progress(h);
    final to =
        target ??
        (up > StarSphereMotion.snapVelocity
            ? _Target.sheet
            : up < -StarSphereMotion.snapVelocity
            ? (_dragFromSheet && h > _peekH + 1 ? _Target.peek : _Target.pill)
            : h < _peekH * 0.5
            ? _Target.pill
            : t >= 0.5
            ? _Target.sheet
            : _Target.peek);
    final end = switch (to) {
      _Target.sheet => _sheetH,
      _Target.peek => _peekH,
      _Target.pill => math.min(52.0, _peekH),
    };
    final generation = _dragGeneration;
    void commit() {
      if (!mounted || generation != _dragGeneration) return;
      _spring.stop();
      _skipEnter = true;
      setState(() => _dragH = null);
      final a = _active;
      switch (to) {
        case _Target.sheet:
          if (!a.expanded) a.expand();
        case _Target.peek:
          if (a.expanded) a.collapse();
        case _Target.pill:
          if (a.expanded) a.collapse();
          a.minimise();
      }
      _skipEnter = false;
      if (_shown().overlay) _presence.value = 1;
    }

    if (_reduce) {
      commit();
      return;
    }
    _spring.value = h;
    _spring
        .animateWith(
          SpringSimulation(StarSphereMotion.spring, h, end, up.toDouble()),
        )
        .whenCompleteOrCancel(commit);
  }

  double _progress(double h) {
    final span = _sheetH - _peekH;
    if (span <= 1) return h >= _sheetH ? 1 : 0;
    return ((h - _peekH) / span).clamp(0.0, 1.0);
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) => StarSphereViewportInsetsBuilder(
    builder: (_, viewport) {
      _viewport = viewport;
      return _build(context);
    },
  );

  Widget _build(BuildContext context) {
    final docs = widget.documents;
    final active = _active;
    final dragH = _dragH;
    final interaction = starSphereInteractionShown(active);
    final document = !interaction && docs?.activeId != null;
    final exit = _exit;
    final resizing = dragH != null && interaction;
    final ixOverlay =
        (interaction && (_tall(active.detent) || resizing)) ||
        (exit != null && !document);
    final docOverlay = document && _tall(docs!.detent);
    final overlay = ixOverlay || docOverlay;
    final focus = resizing
        ? false
        : exit != null
        ? exit.focus
        : ixOverlay
        ? active.detent == StarSphereSurfaceDetent.focus
        : docOverlay && docs.detent == StarSphereSurfaceDetent.focus;
    // A running review action cannot be hidden (scrim, back).
    final locked = ixOverlay && active.locked;
    final rootOverlay = Overlay.maybeOf(context, rootOverlay: true);
    // Hosts composed inside one another (a call's around the chat's): one
    // Focus on the whole screen at a time; the outer one wins and an inner
    // Focus stays over its own area, behind it.
    final claimed =
        context.dependOnInheritedWidgetOfExactType<_FocusClaim>()?.claimed ??
        false;
    final inRoot =
        focus && rootOverlay != null && !claimed && widget.focusOverApp;

    // Focus: the whole window less the status bar and the keyboard.
    final view = View.maybeOf(context);
    final viewData = view == null
        ? MediaQuery.of(context)
        : MediaQueryData.fromView(view);
    final focusTop = inRoot ? viewData.padding.top : 0.0;
    // The floating call control stays above the keyboard and the safe
    // area; Focus ends above the control (its inset is given from the
    // lower edge of the screen, like the other two).
    final control = StarSphereCallControlInsets.of(context);
    final focusBottom = inRoot
        ? math.max(
            math.max(viewData.viewInsets.bottom, viewData.padding.bottom),
            control.visible ? control.bottom : 0.0,
          )
        : 0.0;
    final focusHeight = inRoot
        ? math.max(0.0, viewData.size.height - focusTop - focusBottom)
        : _overlayHeight;

    final ixSurface = StarSphereInteractionSurface(
      key: _surfaceKey,
      active: active,
      availableHeight: ixOverlay
          ? (focus ? focusHeight : _overlayHeight)
          : _dockedHeight,
      overlay: ixOverlay,
      onOpenUrl: widget.onOpenUrl,
      fromCall: widget.fromCall,
      gestures: this,
      dragHeight: resizing ? dragH : null,
    );
    final docSurface = docs == null
        ? null
        : StarSphereUiDocumentSurface(
            key: _documentKey,
            documents: docs,
            availableHeight: docOverlay
                ? (focus ? focusHeight : _overlayHeight)
                : _dockedHeight,
            hidden: interaction,
            openExternal: widget.openExternal,
          );
    // The one that is shown takes the space that is there (it scrolls
    // inside); the other one has no height.
    Widget stack(List<Widget> ws) => ws.length == 1
        ? ws.single
        : Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final w in ws)
                Flexible(
                  flex: identical(w, ixSurface) == interaction ? 1 : 0,
                  child: w,
                ),
            ],
          );
    // The interaction and the document each keep one element (GlobalKey)
    // whether docked, drawn over the conversation or over the whole app.
    final Widget? docked = ixOverlay
        ? null
        : docOverlay
        ? ixSurface
        : stack([ixSurface, ?docSurface]);
    final Widget? surface = ixOverlay
        ? stack([ixSurface, ?docSurface])
        : docOverlay
        ? docSurface
        : null;

    final scrimMax = StarSphereMotion.scrim(context);
    final t = resizing ? _progress(dragH) : 1.0;
    final blockTaps = _dismissing || exit != null;

    Widget moving(Widget child) => AnimatedBuilder(
      animation: _presence,
      child: child,
      builder: (context, child) {
        final v = _presence.value;
        if (v >= 1 || resizing) return child!;
        if (_reduce) return Opacity(opacity: v, child: child);
        if (exit != null && exit.exit == StarSphereSurfaceExit.fold) {
          return Opacity(
            opacity: v,
            child: Transform.scale(
              scale: 0.94 + 0.06 * v,
              alignment: Alignment.topCenter,
              child: child,
            ),
          );
        }
        final reverse = _presence.status == AnimationStatus.reverse;
        // Full-viewport layer: it fades in place over the conversation
        // (no rise), and fades out the same way.
        if (_active.fullViewport && !document) {
          return Opacity(
            opacity:
                (reverse ? Curves.easeInCubic : Easing.emphasizedDecelerate)
                    .transform(v),
            alwaysIncludeSemantics: !reverse,
            child: child,
          );
        }
        final c = reverse
            ? Curves.easeInCubic.transform(v)
            : Easing.emphasizedDecelerate.transform(v);
        // Rises while it fades in; fades out while it leaves.
        return Opacity(
          opacity: starSphereSurfaceFade(v),
          alwaysIncludeSemantics: !reverse,
          child: FractionalTranslation(
            translation: Offset(0, 1 - c),
            child: child,
          ),
        );
      },
    );

    // Modal for assistive technology too: what is painted under the scrim
    // (the conversation; under Focus the whole app) leaves the semantics
    // tree while it is up. A scrim that minimises says so.
    Widget scrim({required Color color, required bool tappable}) =>
        BlockSemantics(
          child: AnimatedBuilder(
            animation: _presence,
            builder: (context, _) {
              final canTap = tappable && !blockTaps;
              return Semantics(
                container: true,
                button: canTap ? true : null,
                label: canTap
                    ? NexaLocalizations.of(context).duiMinimize
                    : null,
                child: GestureDetector(
                  key: const Key('ix_scrim'),
                  behavior: HitTestBehavior.opaque,
                  onTap: canTap ? _dismiss : null,
                  child: ColoredBox(
                    color: color.withValues(
                      alpha: color.a * (resizing ? t : _presence.value),
                    ),
                  ),
                ),
              );
            },
          ),
        );

    final black = Colors.black.withValues(alpha: scrimMax);

    // Sheet (and Focus without a root overlay): over the conversation.
    final inPlace = overlay && !inRoot;
    final bottomGap = resizing ? _gap * (1 - t) : 0.0;
    final content = _FocusClaim(
      claimed: claimed || inRoot,
      // A Sheet over the conversation blocks the semantics of this host's
      // own area only (its own semantic container), never the page around
      // it.
      child: Semantics(
        container: true,
        child: Stack(
          children: [
            widget.builder(context, docked),
            if (!inPlace)
              Positioned.fill(
                child: IgnorePointer(
                  child: AnimatedBuilder(
                    animation: _scrimOut,
                    builder: (context, _) => _scrimOut.value == 0
                        ? const SizedBox.shrink()
                        : ColoredBox(
                            key: const Key('ix_scrim_out'),
                            color: black.withValues(
                              alpha: black.a * _scrimOut.value,
                            ),
                          ),
                  ),
                ),
              ),
            if (inPlace) ...[
              Positioned.fill(
                child: scrim(color: black, tappable: !focus && !locked),
              ),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: blockTaps,
                  child: Padding(
                    padding: EdgeInsets.only(bottom: _inset + bottomGap),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: moving(surface!),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );

    // Focus: the whole app screen, painted in the root overlay.
    final Widget focusLayer;
    if (inRoot) {
      final bg = starSphereSurfaceColor(context);
      final dark = ThemeData.estimateBrightnessForColor(bg) == Brightness.dark;
      focusLayer = AnnotatedRegion<SystemUiOverlayStyle>(
        value: dark ? SystemUiOverlayStyle.light : SystemUiOverlayStyle.dark,
        child: SizedBox.expand(
          child: Stack(
            children: [
              Positioned.fill(child: scrim(color: black, tappable: false)),
              Positioned.fill(
                child: IgnorePointer(
                  ignoring: blockTaps,
                  child: moving(
                    ColoredBox(
                      key: const Key('ix_focus_layer'),
                      color: bg,
                      child: Padding(
                        padding: EdgeInsets.only(
                          top: focusTop,
                          bottom: focusBottom,
                        ),
                        child: Align(
                          alignment: Alignment.bottomCenter,
                          child: surface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      focusLayer = const SizedBox.shrink();
    }

    if (interaction &&
        !overlay &&
        active.detent == StarSphereSurfaceDetent.peek) {
      // Remember where Peek sits, for a drag that starts from the Sheet.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || _was.overlay || _dragH != null) return;
        final h = _surfaceHeight();
        final g = _dockedGap();
        if (h != null && h > 0) _lastPeekH = h;
        if (g != null) _lastGap = g;
      });
    }

    _overlayNow = overlay;
    final shown = widget.overlayShown;
    if (shown != null && shown.value != overlay) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) shown.value = _overlayNow;
      });
    }

    // One tree in every state, so the conversation keeps its scroll
    // position and the composer its text when an overlay opens.
    return PopScope(
      canPop: !overlay,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && overlay && exit == null) _dismiss();
      },
      // Without an Overlay (a bare widget test) Focus stays over the chat.
      child: rootOverlay == null
          ? content
          : OverlayPortal(
              controller: _portal,
              overlayLocation: OverlayChildLocation.rootOverlay,
              overlayChildBuilder: (_) => focusLayer,
              child: content,
            ),
    );
  }
}

/// Marks that a host above already shows its Focus in the root overlay.
class _FocusClaim extends InheritedWidget {
  const _FocusClaim({required this.claimed, required super.child});

  final bool claimed;

  @override
  bool updateShouldNotify(_FocusClaim old) => old.claimed != claimed;
}

enum _Target { sheet, peek, pill }

@immutable
final class _Shown {
  const _Shown(this.id, this.overlay, this.focus, {this.document = false});
  final String? id;
  final bool overlay;
  final bool focus;
  final bool document;
}

final class _Exit {
  _Exit(this.focus, this.exit);
  final bool focus;
  final StarSphereSurfaceExit exit;
}
