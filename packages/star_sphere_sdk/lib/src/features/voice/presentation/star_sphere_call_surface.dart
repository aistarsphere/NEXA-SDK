import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_surfaces.dart';

/// Tells the client that [child] shows the live call while it is on
/// screen, so `StarSphereCallOverlay` hides its floating control there (no
/// second set of call buttons) and shows it again when [child] is covered
/// by another route, hidden (an inactive tab) or disposed.
///
/// The SDK's own call views (`StarSphereClient.voiceView`, the call page,
/// the compact panel, the chat's call pill) are wrapped already. Wrap a
/// call screen of your own that has its own hang-up button.
///
/// It only reports visibility: the call never depends on it.
class StarSphereCallSurface extends StatefulWidget {
  const StarSphereCallSurface({
    required this.voice,
    required this.child,
    this.kind = StarSphereCallSurfaceKind.callView,
    super.key,
  });

  final NexaVoiceController voice;
  final StarSphereCallSurfaceKind kind;
  final Widget child;

  @override
  State<StarSphereCallSurface> createState() => _StarSphereCallSurfaceState();
}

class _StarSphereCallSurfaceState extends State<StarSphereCallSurface> {
  final Object _owner = Object();
  bool? _reported;

  /// Applied after the frame: the registry notifies widgets, which must
  /// not happen while the tree is being built or torn down.
  void _report(bool visible) {
    if (_reported == visible) return;
    _reported = visible;
    final surfaces = widget.voice.callSurfaces;
    final kind = widget.kind;
    final owner = _owner;
    SchedulerBinding.instance
      ..addPostFrameCallback((_) {
        try {
          visible ? surfaces.show(owner, kind) : surfaces.hide(owner);
        } on FlutterError {
          // The client was disposed in the meantime.
        }
      })
      ..ensureVisualUpdate();
  }

  @override
  void didUpdateWidget(StarSphereCallSurface old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice || old.kind != widget.kind) {
      final surfaces = old.voice.callSurfaces;
      final owner = _owner;
      SchedulerBinding.instance.addPostFrameCallback((_) {
        try {
          surfaces.hide(owner);
        } on FlutterError {
          // Disposed.
        }
      });
      _reported = null;
    }
  }

  @override
  void dispose() {
    _report(false);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Off for a route under an opaque route (the navigator stops its
    // tickers) and for a hidden child of an `IndexedStack` / `Visibility`.
    _report(TickerMode.valuesOf(context).enabled && Visibility.of(context));
    return widget.child;
  }
}
