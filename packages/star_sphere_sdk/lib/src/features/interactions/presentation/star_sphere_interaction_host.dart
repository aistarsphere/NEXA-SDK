import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';

/// Hosts the Active Interaction Surface for one conversation surface
/// (design "Active surface state model"):
///
/// * Peek and the minimised pill are docked: [builder] receives the surface
///   and places it above its composer;
/// * Sheet and Focus are drawn over the whole conversation, composer
///   included, with a scrim (design "Expanded results", "Checkout ·
///   focused review"). A scrim tap collapses a list Sheet to Peek or
///   minimises a light review; Focus ignores it. Android back does the
///   same instead of leaving the screen.
/// * While a review is approved / executing
///   ([StarSphereActiveInteractionController.locked]) neither the scrim nor
///   back hides it (back stays in the chat and does nothing).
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
    super.key,
  });

  final StarSphereActiveInteractionController active;

  /// The height the docked surface sizes Peek from (the space above the
  /// composer).
  final double dockedHeight;

  /// The height an overlay (Sheet, Focus) may take.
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

class _StarSphereInteractionHostState extends State<StarSphereInteractionHost> {
  final GlobalKey _surfaceKey = GlobalKey(debugLabel: 'ix_surface');

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.active, widget.active.interactions]),
      builder: (context, _) {
        final active = widget.active;
        final detent = active.detent;
        final overlay =
            active.activeId != null &&
            !active.minimised &&
            (detent == StarSphereSurfaceDetent.sheet ||
                detent == StarSphereSurfaceDetent.focus);
        final focus = detent == StarSphereSurfaceDetent.focus;
        final isCards = active.active?.view.kind == InteractionKind.cards;
        final locked = active.locked;
        void dismiss() {
          if (active.locked) return;
          isCards ? active.collapse() : active.minimise();
        }

        final surface = StarSphereInteractionSurface(
          key: _surfaceKey,
          active: active,
          availableHeight: overlay ? widget.overlayHeight : widget.dockedHeight,
          overlay: overlay,
          onOpenUrl: widget.onOpenUrl,
        );
        final dark = Theme.of(context).brightness == Brightness.dark;
        // One tree in every state, so the conversation keeps its scroll
        // position and the composer its text when an overlay opens.
        return PopScope(
          canPop: !overlay,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop && overlay) dismiss();
          },
          child: Stack(
            children: [
              widget.builder(context, overlay ? null : surface),
              if (overlay) ...[
                Positioned.fill(
                  child: GestureDetector(
                    key: const Key('ix_scrim'),
                    behavior: HitTestBehavior.opaque,
                    onTap: focus || locked ? null : dismiss,
                    child: ColoredBox(
                      color: Colors.black.withValues(alpha: dark ? 0.56 : 0.36),
                    ),
                  ),
                ),
                Positioned.fill(
                  child: Padding(
                    padding: EdgeInsets.only(bottom: widget.bottomInset),
                    child: Align(
                      alignment: Alignment.bottomCenter,
                      child: surface,
                    ),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}
