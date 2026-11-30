import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_ui_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_ui_document.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Whether an interaction is on screen (active and not minimised): it
/// wins over a `nexa.ui/1` document.
bool starSphereInteractionShown(StarSphereActiveInteractionController? a) =>
    a != null && a.activeId != null && !a.minimised;

/// Makes room for document [uiId] in the surface: an open list steps aside
/// to its pill (client-only, nothing sent). A review on screen never
/// yields: the document then opens as a sheet above it (nothing about the
/// review changes). Returns whether the surface shows it.
bool starSphereShowUiDocument(
  BuildContext context,
  StarSphereActiveUiDocumentController documents,
  String uiId, {
  StarSphereActiveInteractionController? interactions,
  NexaExternalOpener? openExternal,
}) {
  if (starSphereInteractionShown(interactions)) {
    if (interactions!.active?.view.kind == InteractionKind.cards) {
      interactions.yieldToPrompt();
    } else {
      unawaited(
        showNexaUi(
          context,
          documents.toolCalls,
          uiId,
          openExternal: openExternal,
          as: NexaUiPresentation.bottomSheet,
        ),
      );
      return false;
    }
  }
  documents.open(uiId);
  return true;
}

String _uiTitle(BuildContext context, NexaUiDocument d) =>
    d.titleFor(Localizations.localeOf(context).languageCode) ??
    NexaLocalizations.of(context).ixUiDocument;

/// A `nexa.ui/1` document in the Active Interaction Surface: the same
/// chrome as an interaction (grabber, kind badge, title, expand / collapse,
/// ✕) around the unchanged renderer ([NexaUiView]), mounted once so its
/// sending state, retry and inputs survive a detent change. ✕ closes it to
/// its history chip; nothing is sent from the chrome.
class StarSphereUiDocumentSurface extends StatelessWidget {
  const StarSphereUiDocumentSurface({
    required this.documents,
    required this.availableHeight,
    this.hidden = false,
    this.openExternal,
    super.key,
  });

  final StarSphereActiveUiDocumentController documents;

  /// The height the surface may take.
  final double availableHeight;

  /// An interaction is active (it wins): stay mounted but not shown.
  final bool hidden;

  final NexaExternalOpener? openExternal;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: documents,
      builder: (context, _) {
        final d = documents.document;
        if (d == null) return const SizedBox(width: double.infinity);
        return Offstage(offstage: hidden, child: _panel(context, d));
      },
    );
  }

  Widget _panel(BuildContext context, NexaUiDocument d) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final detent = documents.detent ?? StarSphereSurfaceDetent.peek;
    final peek = detent == StarSphereSurfaceDetent.peek;
    final focus = detent == StarSphereSurfaceDetent.focus;
    final fraction = switch (detent) {
      StarSphereSurfaceDetent.peek => style.peekMaxHeight,
      StarSphereSurfaceDetent.sheet => style.sheetMaxHeight,
      StarSphereSurfaceDetent.focus => 1.0,
    };
    final basis = peek
        ? MediaQuery.sizeOf(
            context,
          ).height.clamp(0.0, availableHeight / fraction)
        : availableHeight;
    var maxHeight = (basis * fraction).clamp(160.0, availableHeight);
    if (peek) {
      maxHeight = math.min(maxHeight, math.max(160, availableHeight * 0.6));
    }

    Widget iconButton(String key, IconData icon, String tip, VoidCallback f) =>
        IconButton(
          key: Key(key),
          tooltip: tip,
          style: IconButton.styleFrom(
            backgroundColor: scheme.surfaceContainerHigh,
            minimumSize: const Size(40, 40),
          ),
          onPressed: f,
          icon: Icon(icon, size: 18),
        );

    final header = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd: focus
          ? null
          : (e) {
              final vy = e.primaryVelocity ?? 0;
              if (vy < -300) {
                documents.expand();
              } else if (vy > 300) {
                documents.expanded ? documents.collapse() : documents.close();
              }
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (!focus)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 2),
              child: Container(
                width: 40,
                height: 5,
                decoration: BoxDecoration(
                  color: scheme.outlineVariant,
                  borderRadius: BorderRadius.circular(3),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 6, 12, 8),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: starSphereAccentSoft(context),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(
                    Icons.dashboard_customize_outlined,
                    size: 17,
                    color: starSphereAccentInk(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: StarSphereBidiText(
                    _uiTitle(context, d),
                    key: const Key('ui_surface_title'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontSize: 15,
                      height: 21 / 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                if (documents.canExpand && peek) ...[
                  iconButton(
                    'ui_surface_expand',
                    Icons.open_in_full_rounded,
                    l10n.duiExpand,
                    documents.expand,
                  ),
                  const SizedBox(width: 6),
                ] else if (documents.expanded) ...[
                  iconButton(
                    'ui_surface_collapse',
                    Icons.close_fullscreen_rounded,
                    l10n.duiMinimize,
                    documents.collapse,
                  ),
                  const SizedBox(width: 6),
                ],
                iconButton(
                  'ui_surface_close',
                  focus
                      ? Icons.keyboard_arrow_down_rounded
                      : Icons.close_rounded,
                  l10n.duiMinimize,
                  documents.close,
                ),
              ],
            ),
          ),
        ],
      ),
    );

    return Material(
      key: const Key('ui_surface'),
      color: style.surfaceColor ?? scheme.surfaceContainerLow,
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: focus
            ? BorderRadius.zero
            : BorderRadius.vertical(top: Radius.circular(style.surfaceRadius)),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        label: l10n.ixSurfaceRegion,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxHeight,
            minHeight: focus ? maxHeight : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              Flexible(
                child: SingleChildScrollView(
                  key: ValueKey('ui_surface_scroll_${d.id}'),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  child: NexaUiView(
                    key: ValueKey('ui_surface_body_${d.id}'),
                    uiId: d.id,
                    controller: documents.toolCalls,
                    openExternal: openExternal,
                    onDismiss: documents.close,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// The history trace of a `nexa.ui/1` document (design "Reference chip"):
/// icon and title; the one in the surface has the accent ring. Tapping it
/// shows the document in the surface again.
class StarSphereUiDocumentReference extends StatelessWidget {
  const StarSphereUiDocumentReference({
    required this.documents,
    required this.uiId,
    this.interactions,
    this.openExternal,
    super.key,
  });

  final StarSphereActiveUiDocumentController documents;
  final String uiId;

  /// The surface's interactions: an open list steps aside when the chip is
  /// tapped; a review on screen keeps its place.
  final StarSphereActiveInteractionController? interactions;
  final NexaExternalOpener? openExternal;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        documents,
        documents.toolCalls,
        ?interactions,
      ]),
      builder: (context, _) {
        final d = documents.toolCalls.document(uiId);
        if (d == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final style = StarSphereInteractionTheme.of(context);
        // The ring only while the surface really shows it.
        final live =
            documents.isActive(uiId) &&
            !starSphereInteractionShown(interactions);
        return Material(
          key: Key('ui_ref_$uiId'),
          color: style.chipColor ?? scheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(style.chipRadius),
            side: live
                ? BorderSide(color: scheme.primary, width: 1.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => starSphereShowUiDocument(
              context,
              documents,
              uiId,
              interactions: interactions,
              openExternal: openExternal,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 52),
              child: Padding(
                padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 10, 8),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: live
                            ? scheme.primaryContainer
                            : scheme.surfaceContainerLowest,
                        borderRadius: BorderRadius.circular(11),
                      ),
                      child: Icon(
                        Icons.dashboard_customize_outlined,
                        size: 18,
                        color: live
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: StarSphereBidiText(
                        _uiTitle(context, d),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: scheme.onSurfaceVariant,
                      textDirection: Directionality.of(context),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}
