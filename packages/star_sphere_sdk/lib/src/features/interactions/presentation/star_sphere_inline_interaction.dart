import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_local_filter.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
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

  /// A card that arrived this recently enters with motion; an older one
  /// (history, scrolled back into view) is simply there.
  static const fresh = Duration(seconds: 3);

  @override
  Widget build(BuildContext context) {
    final seen = controller.interaction(interactionId)?.firstSeenAt;
    final arriving =
        seen != null && clock.now().toUtc().difference(seen) < fresh;
    return _Arrival(
      animate: arriving,
      child: ListenableBuilder(
        listenable: controller,
        builder: (context, _) => _phases(context, _content(context)),
      ),
    );
  }

  /// Skeleton → card → gone (replaced): cross-faded while the height
  /// follows.
  Widget _phases(BuildContext context, (String, Widget) content) {
    final reduce = StarSphereMotion.reduce(context);
    final d = reduce ? StarSphereMotion.reduced : StarSphereMotion.open;
    return AnimatedSize(
      duration: d,
      curve: StarSphereMotion.enter,
      alignment: Alignment.topCenter,
      child: AnimatedSwitcher(
        duration: d,
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeIn,
        layoutBuilder: (current, previous) => Stack(
          alignment: Alignment.topCenter,
          children: [...previous, ?current],
        ),
        child: KeyedSubtree(key: ValueKey(content.$1), child: content.$2),
      ),
    );
  }

  (String, Widget) _content(BuildContext context) {
    final e = controller.interaction(interactionId);
    if (e == null || e.view.state == InteractionState.superseded) {
      return ('none', const SizedBox(width: double.infinity));
    }
    final d = e.view.document;
    if (d == null && !e.closedLocally) {
      // Announced before its content (design "While a tool runs"): a
      // card with a skeleton shaped like the kind, in its place.
      return (
        'skeleton',
        StarSphereSkinSurface(
          key: Key('ix_inline_skeleton_$interactionId'),
          padding: StarSphereInteractionTheme.of(context).padding,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              StarSphereCardHeader(
                icon: e.view.kind == InteractionKind.proposal
                    ? Icons.receipt_long_outlined
                    : Icons.format_list_bulleted_rounded,
                title: NexaLocalizations.of(context).ixSurfaceLoading,
              ),
              const SizedBox(height: 12),
              StarSphereInteractionSkeleton(kind: e.view.kind),
            ],
          ),
        ),
      );
    }
    final total = d is CardsDocument ? d.items.length : 0;
    final long = total > peekItems;
    final skin = StarSphereSkin.of(context);
    // Design "A list card in the conversation": "Show all (n)" is the
    // card's last row, a full-width secondary pill with a chevron.
    return (
      'card',
      StarSphereInlineCardScope(
        child: StarSphereInteractionCard(
          controller: controller,
          interactionId: interactionId,
          onOpenUrl: onOpenUrl,
          cardsMaxItems: long ? peekItems : null,
          collapseReviewLines: true,
          cardsFooter: long
              ? FilledButton(
                  key: Key('ix_inline_all_$interactionId'),
                  style: FilledButton.styleFrom(
                    backgroundColor: skin.surface2,
                    foregroundColor: skin.ink,
                    minimumSize: const Size.fromHeight(44),
                    shape: const StadiumBorder(),
                    elevation: 0,
                    textStyle: Theme.of(context).textTheme.labelLarge?.copyWith(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onPressed: () => _showAll(context),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Flexible(
                        child: Text(
                          starSphereDigits(
                            context,
                            NexaLocalizations.of(
                              context,
                            ).ixSurfaceShowAll(total),
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      const Icon(Icons.chevron_right_rounded, size: 18),
                    ],
                  ),
                )
              : null,
        ),
      ),
    );
  }

  /// The whole list in a sheet the user opened (and closes): a sticky
  /// header (title, count, ✕), "Search in results" over the loaded items,
  /// then the rows (design "Show all opens the full list"). A choice made
  /// here closes the sheet; the card in the chat shows it.
  Future<void> _showAll(BuildContext context) => showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // The chat's theme, localisations and direction (the sheet is built in
    // the root navigator).
    builder: (_) => _Inherited(
      from: context,
      child: StarSphereInlineCardScope(
        child: FractionallySizedBox(
          heightFactor: 0.85,
          child: _AllSheet(
            controller: controller,
            interactionId: interactionId,
            onOpenUrl: onOpenUrl,
          ),
        ),
      ),
    ),
  );
}

class _AllSheet extends StatefulWidget {
  const _AllSheet({
    required this.controller,
    required this.interactionId,
    required this.onOpenUrl,
  });

  final StarSphereInteractionController controller;
  final String interactionId;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  @override
  State<_AllSheet> createState() => _AllSheetState();
}

class _AllSheetState extends State<_AllSheet> {
  /// Whether a choice was already recorded when the sheet opened.
  late final bool _chosenAtOpen = _chosen;
  bool _closing = false;

  bool get _chosen =>
      widget.controller
          .interaction(widget.interactionId)
          ?.view
          .outcome
          ?.selected !=
      null;

  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    // Picking a row closes the sheet (once): back to the same spot in the
    // chat, where the card now marks the chosen row.
    if (!mounted || _closing) return;
    if (_chosenAtOpen || !_chosen) {
      // The header's count follows the list ("Show more").
      setState(() {});
      return;
    }
    _closing = true;
    Navigator.maybeOf(context)?.maybePop();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final e = widget.controller.interaction(widget.interactionId);
    final d = e?.view.document;
    final cards = d is CardsDocument ? d : null;
    final title = cards?.title?.pick(loc);
    final count = cards == null
        ? null
        : starSphereDigits(
            context,
            l10n.ixRefCount(cards.page?.total ?? cards.items.length),
          );
    return StarSphereLocalFilterHost(
      enabled: cards != null,
      builder: (context, query, text, focus) {
        bool matches(InteractionCardItem i) =>
            starSphereCardItemMatches(i, query);
        final filtered = query.isEmpty || cards == null
            ? null
            : cards.items.where(matches).toList();
        final lazy = cards?.layout == InteractionCardsLayout.list;
        final card = StarSphereInteractionCard(
          controller: widget.controller,
          interactionId: widget.interactionId,
          onOpenUrl: widget.onOpenUrl,
          frameless: true,
          showCardsTitle: cards == null,
          cardsFilter: filtered == null ? null : matches,
          cardsLazy: lazy,
        );
        return Column(
          key: Key('ix_inline_sheet_${widget.interactionId}'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(16, 0, 12, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (title != null)
                          StarSphereBidiText(
                            title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontSize: 17,
                              height: 24 / 17,
                              fontWeight: FontWeight.w700,
                              color: skin.ink,
                            ),
                          ),
                        if (count != null)
                          Text(
                            count,
                            style: theme.textTheme.bodySmall?.copyWith(
                              fontSize: 12.5,
                              color: skin.muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('ix_inline_sheet_close_${widget.interactionId}'),
                    tooltip: MaterialLocalizations.of(
                      context,
                    ).closeButtonTooltip,
                    style: IconButton.styleFrom(
                      backgroundColor: skin.surface2,
                      foregroundColor: skin.ink,
                      fixedSize: const Size(40, 40),
                      minimumSize: const Size(40, 40),
                    ),
                    onPressed: () => Navigator.maybeOf(context)?.maybePop(),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                ],
              ),
            ),
            if (cards != null)
              StarSphereLocalFilterField(
                controller: text,
                focusNode: focus,
                matches: [
                  for (final i in filtered ?? const <InteractionCardItem>[])
                    i.title.pick(loc),
                ],
              ),
            if (filtered != null && filtered.isEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                child: StarSphereBidiText(
                  l10n.ixFilterEmpty(query),
                  key: const Key('ix_filter_empty'),
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: skin.muted,
                  ),
                ),
              ),
            Expanded(
              child: lazy
                  // A list: its rows scroll, the selection bar (Send
                  // selection, the count) stays pinned at the bottom.
                  ? Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: card,
                    )
                  : SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                      child: card,
                    ),
            ),
          ],
        );
      },
    );
  }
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

/// A card that just arrived in the conversation: it opens from nothing
/// (the messages below make room), fades in and rises a little. Reduced
/// motion: a short fade.
class _Arrival extends StatefulWidget {
  const _Arrival({required this.animate, required this.child});

  final bool animate;
  final Widget child;

  @override
  State<_Arrival> createState() => _ArrivalState();
}

class _ArrivalState extends State<_Arrival>
    with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(
    vsync: this,
    value: widget.animate ? 0 : 1,
  );
  late final Animation<double> _size = CurvedAnimation(
    parent: _c,
    curve: StarSphereMotion.enter,
  );
  late final Animation<double> _fade = CurvedAnimation(
    parent: _c,
    curve: const Interval(0.2, 1, curve: Curves.easeOut),
  );
  late final Animation<Offset> _rise = Tween(
    begin: const Offset(0, 0.08),
    end: Offset.zero,
  ).animate(_size);
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started || !widget.animate) return;
    _started = true;
    _c.duration = StarSphereMotion.reduce(context)
        ? StarSphereMotion.reduced
        : StarSphereMotion.open;
    _c.forward();
  }

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (StarSphereMotion.reduce(context)) {
      return FadeTransition(opacity: _c, child: widget.child);
    }
    return SizeTransition(
      sizeFactor: _size,
      alignment: Alignment.topCenter,
      child: FadeTransition(
        opacity: _fade,
        child: SlideTransition(position: _rise, child: widget.child),
      ),
    );
  }
}
