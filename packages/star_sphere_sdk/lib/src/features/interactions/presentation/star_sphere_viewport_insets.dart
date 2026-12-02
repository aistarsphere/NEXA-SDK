import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_overlay.dart';

/// What a conversation surface keeps free inside its own box so that it
/// uses the whole conversation viewport and nothing more:
///
/// * [top]: the part of the box under the status bar (0 below an app bar);
/// * [bottom]: the part of the box under the floating call control
///   (`StarSphereCallControlInsets`: the control with what it stands on,
///   the keyboard included), 0 when no control floats.
@immutable
final class StarSphereViewportInsets {
  const StarSphereViewportInsets({this.top = 0, this.bottom = 0});

  final double top;
  final double bottom;

  @override
  bool operator ==(Object other) =>
      other is StarSphereViewportInsets &&
      other.top == top &&
      other.bottom == bottom;

  @override
  int get hashCode => Object.hash(top, bottom);
}

/// Builds [builder] with the [StarSphereViewportInsets] of this widget's
/// own box.
///
/// The call control's inset is given from the lower edge of the screen;
/// this converts it to the box (a page inside a `Scaffold` that resizes
/// for the keyboard already ends above the keyboard) by measuring where
/// the box sits in its route after each frame. Until the first frame is
/// measured the insets are the largest they can be (the box is taken to
/// reach both edges), so nothing is ever drawn under the control first.
class StarSphereViewportInsetsBuilder extends StatefulWidget {
  const StarSphereViewportInsetsBuilder({required this.builder, super.key});

  final Widget Function(BuildContext context, StarSphereViewportInsets insets)
  builder;

  @override
  State<StarSphereViewportInsetsBuilder> createState() =>
      _StarSphereViewportInsetsBuilderState();
}

class _StarSphereViewportInsetsBuilderState
    extends State<StarSphereViewportInsetsBuilder> {
  /// From the top of the route (the screen) to the top of this box.
  double _above = 0;

  /// From the bottom of this box to the bottom of the route.
  double _below = 0;
  bool _scheduled = false;

  void _measure() {
    _scheduled = false;
    if (!mounted) return;
    final box = context.findRenderObject();
    if (box is! RenderBox || !box.hasSize || !box.attached) return;
    // Inside the route, so a page transition's transform does not count.
    final route = ModalRoute.of(context)?.subtreeContext?.findRenderObject();
    final double above;
    final double below;
    if (route is RenderBox && route.hasSize && route.attached) {
      above = box.localToGlobal(Offset.zero, ancestor: route).dy;
      below = route.size.height - above - box.size.height;
    } else {
      final view = View.maybeOf(context);
      if (view == null) return;
      above = box.localToGlobal(Offset.zero).dy;
      below =
          view.physicalSize.height / view.devicePixelRatio -
          above -
          box.size.height;
    }
    if ((above - _above).abs() > 0.5 || (below - _below).abs() > 0.5) {
      setState(() {
        _above = above;
        _below = below;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final control = StarSphereCallControlInsets.of(context);
    final view = View.maybeOf(context);
    final status = view == null
        ? MediaQuery.paddingOf(context).top
        : MediaQueryData.fromView(view).padding.top;
    if ((control.visible || status > 0) && !_scheduled) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _measure());
    }
    return widget.builder(
      context,
      StarSphereViewportInsets(
        top: math.max(0, status - math.max(0, _above)),
        bottom: control.visible
            ? math.max(0, control.bottom - math.max(0, _below))
            : 0,
      ),
    );
  }
}
