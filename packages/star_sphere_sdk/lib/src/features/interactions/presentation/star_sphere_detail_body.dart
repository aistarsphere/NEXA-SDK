import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// A `detail` document (contract §15.2, `interactions.detail/1`): one
/// entity in full (design "Detail"). Top to bottom: the gallery (≤ 8, a
/// counter and dots), title, subtitle, status and badges on one wrapping
/// line with the price (19 / 700, its struck original) at the end, the
/// facts as a chip line, the body, the sections (a section header, then
/// label / value rows and action-less item rows), then the footer with
/// the actions. Without a picture it simply starts at the title.
///
/// Display and callbacks only: a `select` names its action id, an `invoke`
/// names only its action (the platform owns what runs), `open_url` opens
/// an https link. An action whose callback is null is not drawn, so a
/// display-only detail (a voice call, a closed one) has no dead button.
class StarSphereDetailBody extends StatelessWidget {
  const StarSphereDetailBody({
    required this.document,
    this.showTitle = true,
    this.chosenActionId,
    this.onSelect,
    this.selectEnabled = true,
    this.busyActionId,
    this.onInvoke,
    this.invokeEnabled = true,
    this.invokeDisabledReason,
    this.onOpenUrl,
    this.pinFooter = false,
    super.key,
  });

  final DetailDocument document;

  /// The content scrolls and the footer stays pinned under it (a sheet
  /// or the call panel; needs a bounded height from the parent).
  final bool pinFooter;

  /// Show the title (off when a surface header carries it).
  final bool showTitle;

  /// The recorded choice (`outcome.selected.action_id`): marked, and no
  /// action is drawn any more.
  final String? chosenActionId;

  final void Function(InteractionCardAction action)? onSelect;
  final bool selectEnabled;

  /// The action on its way (a `select` or an `invoke`): its spinner.
  final String? busyActionId;

  final void Function(InteractionCardAction action)? onInvoke;
  final bool invokeEnabled;

  /// Why `invoke` is disabled (after a 429).
  final String? invokeDisabledReason;

  final void Function(Uri url)? onOpenUrl;

  static Uri? _https(InteractionCardAction a) {
    final uri = Uri.tryParse(a.url ?? '');
    return uri != null && uri.scheme == 'https' && uri.host.isNotEmpty
        ? uri
        : null;
  }

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final d = document;
    final values = StarSphereTypedValuesScope.of(context);
    final images = d.images.take(InteractionCaps.detailImages).toList();
    final chosen = chosenActionId == null ? null : d.action(chosenActionId!);
    final badges = d.badges.take(InteractionCaps.cardBadges).toList();
    final hasBadges = badges.isNotEmpty || (values && d.status != null);

    final actions = chosenActionId == null
        ? _actions(context, loc)
        : const <Widget>[];

    final price = d.price == null
        ? null
        : StarSphereIxMoney(
            d.price!,
            key: const Key('ix_detail_price'),
            original: values ? d.originalPrice : null,
            size: 19,
          );

    // Design "Detail": 10 between blocks.
    final blocks = <Widget>[
      if (images.isNotEmpty) _Gallery(images: images, name: d.title.pick(loc)),
      if (showTitle || d.subtitle != null)
        Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (showTitle)
              StarSphereBidiText(
                d.title.pick(loc),
                key: const Key('ix_detail_title'),
                style: starSphereIxText(
                  context,
                  17,
                  FontWeight.w800,
                  skin.ink,
                  height: 24,
                ),
              ),
            if (d.subtitle != null)
              StarSphereBidiText(
                d.subtitle!.pick(loc),
                key: const Key('ix_detail_subtitle'),
                style: starSphereIxText(
                  context,
                  12.5,
                  FontWeight.w400,
                  skin.muted,
                ),
              ),
          ],
        ),
      // The price, then the status and badges, on one wrapping line.
      if (hasBadges || price != null)
        Wrap(
          spacing: 8,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            ?price,
            if (hasBadges)
              StarSphereItemBadges(badges: badges, status: d.status),
          ],
        ),
      if (d.facts.isNotEmpty)
        StarSphereIxFactLine(
          children: [
            for (final (i, f) in d.facts.indexed)
              KeyedSubtree(
                key: Key('ix_detail_fact_$i'),
                child: starSphereIxFactChip(context, f),
              ),
          ],
        ),
      if (d.body != null)
        StarSphereBidiText(
          d.body!.pick(loc),
          key: const Key('ix_detail_body'),
          style: starSphereIxText(
            context,
            14,
            FontWeight.w400,
            skin.muted,
            height: 23,
          ),
        ),
      for (final (n, s)
          in d.sections.take(InteractionCaps.detailSections).indexed)
        _Section(key: Key('ix_detail_section_$n'), section: s, locale: loc),
      if (chosen != null)
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: StarSphereIxStatusPill(
            key: Key('ix_detail_chosen_${chosen.id}'),
            label: chosen.label.pick(loc),
            tone: InteractionTone.positive,
            icon: Icons.check_rounded,
          ),
        ),
    ];

    final content = [
      for (final (i, b) in blocks.indexed) ...[
        if (i > 0) const SizedBox(height: 10),
        b,
      ],
    ];
    if (pinFooter) {
      return Column(
        key: const Key('ix_detail'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: content,
              ),
            ),
          ),
          if (actions.isNotEmpty)
            StarSphereIxFooter(
              key: const Key('ix_detail_actions'),
              padding: const EdgeInsetsDirectional.only(top: 12, bottom: 4),
              actions: actions,
            ),
        ],
      );
    }
    return Column(
      key: const Key('ix_detail'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        ...content,
        if (actions.isNotEmpty) ...[
          if (blocks.isNotEmpty) const SizedBox(height: 12),
          // Design "Sticky footer": one primary pill, secondary pills, icon
          // actions as 52 px round buttons; up to 4.
          StarSphereIxFooter(
            key: const Key('ix_detail_actions'),
            padding: const EdgeInsetsDirectional.only(top: 12),
            actions: actions,
          ),
        ],
      ],
    );
  }

  /// The footer's buttons: the `select` first (the wide accent pill),
  /// then the others. A link beside a labelled action is a 52 px round
  /// button (its label is its tooltip and its name); alone it keeps its
  /// label.
  List<Widget> _actions(BuildContext context, String loc) {
    final skin = StarSphereSkin.of(context);
    // At a very large text size the footer stacks its buttons full width.
    final stacked = MediaQuery.textScalerOf(context).scale(10) > 15;
    Widget spinner(String name) => SizedBox.square(
      dimension: 16,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: skin.muted,
        semanticsLabel: name,
      ),
    );

    final shown = <InteractionCardAction>[
      for (final a in document.actions.take(InteractionCaps.detailActions))
        if (switch (a.kind) {
          InteractionCardActionKind.select => onSelect != null,
          InteractionCardActionKind.invoke => onInvoke != null,
          InteractionCardActionKind.openUrl => onOpenUrl != null,
        })
          a,
    ];
    final labelled = shown.any(
      (a) => a.kind != InteractionCardActionKind.openUrl,
    );
    // The wide one: the choice, else the first labelled action.
    final wide =
        shown
            .where((a) => a.kind == InteractionCardActionKind.select)
            .firstOrNull ??
        shown
            .where(
              (a) => !labelled || a.kind != InteractionCardActionKind.openUrl,
            )
            .firstOrNull;
    final ordered = [?wide, ...shown.where((a) => a != wide)];

    final out = <Widget>[];
    for (final a in ordered) {
      final name = a.label.pick(loc);
      final busy = busyActionId == a.id;
      Widget button;
      var round = false;
      switch (a.kind) {
        case InteractionCardActionKind.select:
          button = FilledButton(
            key: Key('ix_detail_select_${a.id}'),
            style: starSphereIxPrimaryStyle(context),
            onPressed: selectEnabled && busyActionId == null
                ? () => onSelect!(a)
                : null,
            child: busy ? spinner(name) : StarSphereBidiText(name),
          );
        case InteractionCardActionKind.invoke:
          final on = invokeEnabled && busyActionId == null;
          final reason = invokeDisabledReason;
          final b = FilledButton(
            key: Key('ix_detail_invoke_${a.id}'),
            style: starSphereIxSecondaryStyle(context),
            onPressed: on ? () => onInvoke!(a) : null,
            child: busy ? spinner(name) : StarSphereBidiText(name),
          );
          button = reason == null || on || busy
              ? b
              : Tooltip(
                  message: reason,
                  child: Semantics(hint: reason, child: b),
                );
        case InteractionCardActionKind.openUrl:
          final uri = _https(a);
          round = labelled && !stacked;
          button = round
              ? Tooltip(
                  message: name,
                  child: FilledButton(
                    key: Key('ix_detail_open_${a.id}'),
                    style: starSphereIxSecondaryStyle(context).copyWith(
                      fixedSize: const WidgetStatePropertyAll(Size(52, 52)),
                      minimumSize: const WidgetStatePropertyAll(Size(52, 52)),
                      padding: const WidgetStatePropertyAll(EdgeInsets.zero),
                      shape: const WidgetStatePropertyAll(CircleBorder()),
                    ),
                    onPressed: uri == null ? null : () => onOpenUrl!(uri),
                    child: Icon(
                      Icons.north_east_rounded,
                      size: 20,
                      semanticLabel: name,
                    ),
                  ),
                )
              : FilledButton.icon(
                  key: Key('ix_detail_open_${a.id}'),
                  style: starSphereIxSecondaryStyle(context),
                  onPressed: uri == null ? null : () => onOpenUrl!(uri),
                  icon: const Icon(Icons.north_east_rounded, size: 18),
                  label: StarSphereBidiText(name),
                );
      }
      // Only the wide one flexes; the others keep their own width (a long
      // label wraps inside 160).
      out.add(
        stacked || round
            ? button
            : a == wide
            ? Expanded(child: button)
            : ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 160),
                child: button,
              ),
      );
    }
    return out;
  }
}

/// The gallery (design "Detail"): full width, radius 18, one picture at a
/// time; with more than one, a "1 / 5" counter at the end and dots at the
/// start, on the picture's lower edge. Swiping turns the pages.
class _Gallery extends StatefulWidget {
  const _Gallery({required this.images, required this.name});

  final List<InteractionImage> images;

  /// The entity's name: its initial is a picture's fallback.
  final String name;

  @override
  State<_Gallery> createState() => _GalleryState();
}

class _GalleryState extends State<_Gallery> {
  final _pages = PageController();
  int _page = 0;

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final height = StarSphereInteractionTheme.of(context).headerImageHeight;
    final images = widget.images;
    Widget page(int i) => StarSphereIxImageTile(
      key: Key('ix_detail_image_$i'),
      image: images[i],
      name: widget.name,
      height: height,
      width: double.infinity,
      radius: 18,
    );
    if (images.length == 1) return page(0);
    final count = starSphereDigits(context, '${_page + 1} / ${images.length}');
    return SizedBox(
      height: height,
      child: Stack(
        children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(18),
            child: PageView.builder(
              key: const Key('ix_detail_gallery'),
              controller: _pages,
              itemCount: images.length,
              onPageChanged: (p) => setState(() => _page = p),
              itemBuilder: (context, i) => page(i),
            ),
          ),
          PositionedDirectional(
            bottom: 8,
            end: 8,
            child: ExcludeSemantics(
              child: Container(
                key: const Key('ix_detail_gallery_count'),
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
                decoration: BoxDecoration(
                  color: skin.sheet,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  count,
                  textDirection: TextDirection.ltr,
                  textScaler: TextScaler.noScaling,
                  style: starSphereIxText(
                    context,
                    12,
                    FontWeight.w700,
                    skin.ink,
                  ),
                ),
              ),
            ),
          ),
          PositionedDirectional(
            bottom: 10,
            start: 12,
            child: ExcludeSemantics(
              child: Row(
                children: [
                  for (var i = 0; i < images.length; i++) ...[
                    if (i > 0) const SizedBox(width: 4),
                    AnimatedContainer(
                      duration: StarSphereIxMotion.tint,
                      width: i == _page ? 14 : 6,
                      height: 6,
                      decoration: BoxDecoration(
                        color: skin.ink.withValues(alpha: i == _page ? 1 : 0.4),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// A detail section: its header (14 / 700), body, label / value rows and
/// action-less item rows (the list row look, 64 px image).
class _Section extends StatelessWidget {
  const _Section({required this.section, required this.locale, super.key});

  final InteractionDetailSection section;
  final String locale;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final s = section;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (s.title != null)
          StarSphereIxSectionHeader(title: s.title!.pick(locale)),
        if (s.body != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: StarSphereBidiText(
              s.body!.pick(locale),
              style: starSphereIxText(context, 14, FontWeight.w400, skin.ink),
            ),
          ),
        if (s.facts.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final (i, f) in s.facts.indexed)
                  StarSphereFactRow(f, divider: i < s.facts.length - 1),
              ],
            ),
          ),
        // Sub-items never have actions (contract §15.2).
        for (final (k, i) in s.items.indexed) ...[
          if (k > 0) Divider(height: 1, thickness: 1, color: skin.line),
          StarSphereCardItemRow(i),
        ],
      ],
    );
  }
}
