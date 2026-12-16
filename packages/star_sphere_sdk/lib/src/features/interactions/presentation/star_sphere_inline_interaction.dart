import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// An interaction (a list, a form, a review) as a card in the conversation,
/// at its place, answered there: the chat's layout for a typed
/// conversation. Nothing slides over the chat by itself; a long list shows
/// its first rows and "Show all" opens the rest on the user's tap.
///
/// A replaced interaction leaves nothing (its newer one is shown).
class StarSphereInlineInteraction extends StatelessWidget {
  const StarSphereInlineInteraction({
    required this.controller,
    required this.interactionId,
    this.onOpenUrl,
    super.key,
  });

  final StarSphereInteractionController controller;
  final String interactionId;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// Rows a list shows in the conversation before "Show all".
  static const peekItems = 3;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final e = controller.interaction(interactionId);
        if (e == null || e.view.state == InteractionState.superseded) {
          return const SizedBox.shrink();
        }
        final d = e.view.document;
        final total = d is CardsDocument ? d.items.length : 0;
        final long = total > peekItems;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            StarSphereInteractionCard(
              controller: controller,
              interactionId: interactionId,
              onOpenUrl: onOpenUrl,
              cardsMaxItems: long ? peekItems : null,
              collapseReviewLines: true,
            ),
            if (long)
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  key: Key('ix_inline_all_$interactionId'),
                  onPressed: () => _showAll(context),
                  icon: const Icon(Icons.expand_more_rounded, size: 20),
                  label: Text(
                    NexaLocalizations.of(context).ixSurfaceShowAll(total),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }

  /// The whole list in a sheet the user opened (and closes).
  Future<void> _showAll(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // The chat's theme, localisations and direction (the sheet is built in
    // the root navigator).
    builder: (_) => _Inherited(
      from: context,
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.95,
        builder: (context, scroll) => SingleChildScrollView(
          key: Key('ix_inline_sheet_$interactionId'),
          controller: scroll,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: StarSphereInteractionCard(
            controller: controller,
            interactionId: interactionId,
            onOpenUrl: onOpenUrl,
            frameless: true,
          ),
        ),
      ),
    ),
  );
}

/// Carries [from]'s theme, localisations and text direction into a route
/// built elsewhere.
class _Inherited extends StatelessWidget {
  const _Inherited({required this.from, required this.child});

  final BuildContext from;
  final Widget child;

  @override
  Widget build(BuildContext context) => Localizations.override(
    context: context,
    locale: Localizations.localeOf(from),
    delegates: NexaLocale.delegatesOf(from),
    child: Directionality(
      textDirection: Directionality.of(from),
      child: Theme(data: Theme.of(from), child: child),
    ),
  );
}
