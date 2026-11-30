import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// Design "Star Sphere SDK — Chat & Dynamic Interactions", Phase 1: the
// history keeps one quiet line per tool call and one chip per interaction;
// a single Active Interaction Surface above the composer (or the call
// controls) is where the user acts. Everything keys on kind, state, risk,
// answerable and layout, never on tool names.

IconData _kindIcon(InteractionView v) => switch (v.document) {
  final CardsDocument d => switch (d.layout) {
    InteractionCardsLayout.grid => Icons.grid_view_rounded,
    InteractionCardsLayout.carousel => Icons.view_carousel_outlined,
    InteractionCardsLayout.list => Icons.format_list_bulleted_rounded,
  },
  final ProposalDocument p =>
    p.form != null ? Icons.edit_note_rounded : Icons.receipt_long_outlined,
  _ => Icons.auto_awesome_outlined,
};

String _title(InteractionView v, String loc) => switch (v.document) {
  final CardsDocument d =>
    d.title?.pick(loc) ??
        (d.items.isEmpty ? '' : d.items.first.title.pick(loc)),
  final ProposalDocument p => p.title.pick(loc),
  _ => '',
};

/// A state pill: label and tone from the lifecycle state (one mapping for
/// chips, headers and the voice panel). Null when nothing needs saying.
({String label, Color fg, Color bg, IconData? icon})? _pill(
  BuildContext context,
  StarSphereInteraction e, {
  required bool active,
  required bool minimised,
}) {
  final l10n = NexaLocalizations.of(context);
  final scheme = Theme.of(context).colorScheme;
  final colors = NexaColors.of(context);
  final v = e.view;
  final neutral = (fg: scheme.onSurfaceVariant, bg: scheme.surface);
  final ok = (fg: colors.success, bg: colors.success.withValues(alpha: 0.14));
  final warn = (fg: colors.warning, bg: colors.warning.withValues(alpha: 0.16));
  final bad = (fg: scheme.error, bg: scheme.error.withValues(alpha: 0.12));
  ({String label, Color fg, Color bg, IconData? icon}) p(
    String label,
    ({Color fg, Color bg}) tone, [
    IconData? icon,
  ]) => (label: label, fg: tone.fg, bg: tone.bg, icon: icon);
  if (v.kind == InteractionKind.cards && v.outcome?.selected != null) {
    return p(l10n.ixChosen, ok, Icons.check_rounded);
  }
  if (e.closedLocally &&
      v.state != InteractionState.succeeded &&
      v.state != InteractionState.failed) {
    return p(l10n.ixRefSessionEnded, neutral);
  }
  // Expired on the device clock; the platform's event follows.
  if (v.kind == InteractionKind.proposal &&
      InteractionLifecycle.rank(v.state) <= 1 &&
      e.isExpired()) {
    return p(l10n.ixStateExpired, neutral);
  }
  return switch (v.state) {
    InteractionState.pending || InteractionState.presented =>
      active && !minimised ? null : p(l10n.ixRefOpen, warn),
    InteractionState.approved => p(
      v.approvedVia == 'voice'
          ? l10n.ixStateApprovedVoice
          : l10n.ixStateApproved,
      ok,
      Icons.check_rounded,
    ),
    InteractionState.executing => p(l10n.ixStateInProgress, neutral),
    InteractionState.succeeded => p(
      l10n.ixStateSucceeded,
      ok,
      Icons.check_rounded,
    ),
    InteractionState.failed => p(l10n.ixStateFailed, bad),
    InteractionState.outcomeUnknown => p(
      l10n.ixStateOutcomeUnknown,
      warn,
      Icons.help_outline_rounded,
    ),
    InteractionState.rejected => p(l10n.ixStateRejected, neutral),
    InteractionState.expired => p(l10n.ixStateExpired, neutral),
    InteractionState.cancelled => p(l10n.ixStateCancelled, neutral),
    InteractionState.superseded => p(l10n.ixRefReplaced, neutral),
    InteractionState.unknown => null,
  };
}

class _Pill extends StatelessWidget {
  const _Pill(this.pill);
  final ({String label, Color fg, Color bg, IconData? icon}) pill;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: pill.fg,
      fontWeight: FontWeight.w600,
    );
    return Container(
      constraints: const BoxConstraints(maxWidth: 160),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: pill.bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (pill.icon != null) ...[
            Icon(pill.icon, size: 13, color: pill.fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              pill.label,
              style: style,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}

/// The interaction's one-line meta: item count and the choice, or the
/// review's revision / summary.
String _meta(
  BuildContext context,
  StarSphereInteraction e, {
  required bool live,
}) {
  final l10n = NexaLocalizations.of(context);
  final loc = starSphereInteractionLocale(context);
  final v = e.view;
  switch (v.document) {
    case final CardsDocument d:
      final parts = <String>[l10n.ixRefCount(d.items.length)];
      final chosen = v.outcome?.selected;
      if (chosen != null) {
        final item = d.items.where((i) => i.id == chosen.itemId).firstOrNull;
        if (item != null) parts.add(l10n.ixRefChosen(item.title.pick(loc)));
      } else if (live) {
        parts.add(l10n.ixRefOpenBelow);
      }
      return parts.join(' · ');
    case final ProposalDocument p:
      return v.revision > 1
          ? '${l10n.ixRefRevision(v.revision)} · ${p.summary.pick(loc)}'
          : p.summary.pick(loc);
    default:
      return '';
  }
}

/// Opens a read-only view of an interaction that is no longer open (a
/// closed chip). Nothing in it can be answered: the controller refuses
/// every action of a closed interaction.
Future<void> showStarSphereInteractionSnapshot(
  BuildContext context,
  StarSphereInteractionController controller,
  String interactionId, {
  StarSphereInteractionUrlOpener? onOpenUrl,
}) {
  final style = StarSphereInteractionTheme.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(style.surfaceRadius),
      ),
    ),
    builder: (context) {
      final e = controller.interaction(interactionId);
      final loc = starSphereInteractionLocale(context);
      final theme = Theme.of(context);
      return ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * style.sheetMaxHeight,
        ),
        child: SingleChildScrollView(
          key: Key('ix_snapshot_$interactionId'),
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (e != null)
                StarSphereBidiText(
                  _title(e.view, loc),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(top: 2, bottom: 12),
                child: Text(
                  NexaLocalizations.of(context).ixSnapshotReadOnly,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              StarSphereInteractionCard(
                controller: controller,
                interactionId: interactionId,
                onOpenUrl: onOpenUrl,
                frameless: true,
                showCardsTitle: false,
              ),
            ],
          ),
        ),
      );
    },
  );
}

/// The only trace an interaction leaves in the history (design "Reference
/// chip"): kind icon, title, count or chosen item, state. Borderless; the
/// live one has an accent ring. Tapping it re-opens the interaction in the
/// surface while it is open, or a read-only snapshot after it closed.
class StarSphereInteractionReference extends StatelessWidget {
  const StarSphereInteractionReference({
    required this.active,
    required this.interactionId,
    this.onOpenUrl,
    super.key,
  });

  final StarSphereActiveInteractionController active;
  final String interactionId;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([active, active.interactions]),
      builder: (context, _) {
        final e = active.interactions.interaction(interactionId);
        if (e == null) return const SizedBox.shrink();
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final style = StarSphereInteractionTheme.of(context);
        final loc = starSphereInteractionLocale(context);
        final live = active.isActive(interactionId);
        final pill = _pill(
          context,
          e,
          active: live,
          minimised: active.minimised,
        );
        final meta = _meta(context, e, live: live && !active.minimised);
        return Material(
          key: Key('ix_ref_$interactionId'),
          color: style.chipColor ?? scheme.surfaceContainerHigh,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(style.chipRadius),
            side: live
                ? BorderSide(color: scheme.primary, width: 1.5)
                : BorderSide.none,
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              if (!active.open(interactionId)) {
                showStarSphereInteractionSnapshot(
                  context,
                  active.interactions,
                  interactionId,
                  onOpenUrl: onOpenUrl,
                );
              }
            },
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
                        _kindIcon(e.view),
                        size: 18,
                        color: live
                            ? scheme.onPrimaryContainer
                            : scheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          StarSphereBidiText(
                            _title(e.view, loc),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          if (meta.isNotEmpty)
                            StarSphereBidiText(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (pill != null) ...[
                      const SizedBox(width: 8),
                      _Pill(pill),
                    ],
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

/// One quiet line per tool call (design "Activity line"): the provider's
/// progress phrase with a spinner while it runs, a check and the result
/// count when it finished. Used only for calls that need nothing from the
/// user (see [StarSphereToolCallCard.isQuiet]).
class StarSphereActivityLine extends StatelessWidget {
  const StarSphereActivityLine({
    required this.controller,
    required this.toolCallId,
    this.interactions,
    super.key,
  });

  final StarSphereToolCallController controller;
  final String toolCallId;
  final StarSphereInteractionController? interactions;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?interactions]),
      builder: (context, _) {
        final a = controller.activity(toolCallId);
        if (a == null) return const SizedBox.shrink();
        final l10n = NexaLocalizations.of(context);
        final theme = Theme.of(context);
        final scheme = theme.colorScheme;
        final colors = NexaColors.of(context);
        final loc = starSphereInteractionLocale(context);
        final c = a.call;
        final title = starSphereToolTitle(l10n, c.tool);
        final phrase = interactions?.progressMessages[toolCallId]?.message.pick(
          loc,
        );
        final count = [
          for (final e
              in interactions?.forToolCall(toolCallId) ??
                  const <StarSphereInteraction>[])
            if (e.view.document case final CardsDocument d) d.items.length,
        ].lastOrNull;
        final running = !c.status.terminal;
        final failed = switch (c.status) {
          NexaToolCallStatus.failed ||
          NexaToolCallStatus.denied ||
          NexaToolCallStatus.expired ||
          NexaToolCallStatus.cancelled => true,
          _ => false,
        };
        final Widget glyph = running
            ? const SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(strokeWidth: 1.8),
              )
            : Icon(
                failed ? Icons.error_outline_rounded : Icons.check_rounded,
                size: 16,
                color: failed ? scheme.error : colors.success,
              );
        final text = failed
            ? (c.status == NexaToolCallStatus.failed
                  ? l10n.ixActivityFailed(title)
                  : '$title · ${switch (c.status) {
                      NexaToolCallStatus.denied => l10n.tcDenied,
                      NexaToolCallStatus.expired => l10n.tcExpired,
                      _ => l10n.tcCancelled,
                    }}')
            : running
            ? (phrase ?? '${l10n.panelWorking} $title')
            : title;
        return Semantics(
          liveRegion: running,
          child: Padding(
            key: Key('labeeb_activity_$toolCallId'),
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Row(
              children: [
                glyph,
                const SizedBox(width: 8),
                Flexible(
                  child: StarSphereBidiText(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: failed ? scheme.error : scheme.onSurface,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (!running && !failed && count != null)
                  Text(
                    ' · ${l10n.ixRefCount(count)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The single Active Interaction Surface (design): docked above the
/// composer (chat) or above the call controls (voice). Peek shows the first
/// rows of a list; Sheet most of [availableHeight]; Focus all of it with
/// the review's own sticky actions; minimised, a 44 px pill. The body is
/// the existing renderer ([StarSphereInteractionCard], frameless), mounted
/// once, so answers, arming, stale revisions and form drafts behave as
/// before. ✕ only minimises: nothing is ever sent from the chrome.
class StarSphereInteractionSurface extends StatelessWidget {
  const StarSphereInteractionSurface({
    required this.active,
    required this.availableHeight,
    this.onOpenUrl,
    this.voice = false,
    this.overlay = false,
    super.key,
  });

  final StarSphereActiveInteractionController active;

  /// Drawn by the host over the conversation (Sheet / Focus) rather than
  /// docked: no size animation there, so a surface moved back to the dock
  /// does not animate down from the overlay's height.
  final bool overlay;

  /// The height the surface may take (the conversation area plus itself).
  final double availableHeight;

  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// Voice call: capped at 42 % (70 % expanded), rows numbered, cards
  /// read-only (the platform answers `select` with 409 in a call).
  final bool voice;

  static const _peekRows = 2;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([active, active.interactions]),
      builder: (context, _) {
        final e = active.active;
        final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
        final duration = Duration(milliseconds: reduce ? 120 : 280);
        return _SurfaceHost(
          animate: !overlay,
          duration: duration,
          child: e == null
              ? const SizedBox(width: double.infinity)
              : _surface(context, e, duration),
        );
      },
    );
  }

  Widget _surface(
    BuildContext context,
    StarSphereInteraction e,
    Duration duration,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final detent = active.detent ?? StarSphereSurfaceDetent.peek;
    final minimised = active.minimised;
    final v = e.view;
    final cards = v.document is CardsDocument
        ? v.document! as CardsDocument
        : null;
    // A review keeps its confirmation footer pinned (design "sticky
    // Confirm"); its own content scrolls above it.
    final review = v.document is ProposalDocument;
    final focus = detent == StarSphereSurfaceDetent.focus && !voice;
    // Voice: every kind starts at 42 %; only the user's tap expands it.
    final expandedVoice = voice && active.expanded;
    final fraction = voice
        ? (expandedVoice ? 0.70 : 0.42)
        : switch (detent) {
            StarSphereSurfaceDetent.peek => style.peekMaxHeight,
            StarSphereSurfaceDetent.sheet => style.sheetMaxHeight,
            StarSphereSurfaceDetent.focus => 1.0,
          };
    final peek = !voice && detent == StarSphereSurfaceDetent.peek;
    final more = cards != null && peek && cards.items.length > _peekRows
        ? cards.items.length
        : null;
    final pill = _pill(context, e, active: true, minimised: false);
    // Presented while still `pending` (nothing answerable yet, maybe no
    // document): a skeleton shaped like the declared layout until the
    // view is read.
    final loading =
        !e.closedLocally &&
        (v.state == InteractionState.pending || v.document == null);
    final metaText = loading
        ? l10n.ixSurfaceLoading
        : voice && cards != null
        ? '${_meta(context, e, live: false)} · ${l10n.ixVoiceViewOnly}'
        : _meta(context, e, live: false);
    final meta = metaText;
    final titleText = _title(v, loc).isEmpty && loading
        ? l10n.ixSurfaceLoading
        : _title(v, loc);
    // A real action runs: nothing in the chrome can hide it.
    final locked = active.locked;
    final ix = active.interactions;
    final open = !v.isTerminal && !e.closedLocally;
    final banner = !open
        ? null
        : ix.offline
        ? l10n.ixOffline
        : ix.resyncing
        ? l10n.ixResyncing
        : null;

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

    final canExpand = cards != null || voice;
    final header = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragEnd:
          (detent == StarSphereSurfaceDetent.focus && !voice) || locked
          ? null
          : (d) {
              final vy = d.primaryVelocity ?? 0;
              if (vy < -300 && canExpand) {
                active.expand();
              } else if (vy > 300) {
                if (detent == StarSphereSurfaceDetent.sheet && cards != null) {
                  active.collapse();
                } else {
                  active.minimise();
                }
              }
            },
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (detent != StarSphereSurfaceDetent.focus || voice)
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
                    _kindIcon(v),
                    size: 17,
                    color: starSphereAccentInk(context),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StarSphereBidiText(
                        titleText,
                        key: const Key('ix_surface_title'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 15,
                          height: 21 / 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if ((cards != null || loading) && meta.isNotEmpty)
                        StarSphereBidiText(
                          meta,
                          key: const Key('ix_surface_meta'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            height: 17 / 12.5,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                    ],
                  ),
                ),
                if (pill != null) ...[_Pill(pill), const SizedBox(width: 6)],
                if (canExpand && (peek || (voice && !expandedVoice))) ...[
                  iconButton(
                    'ix_surface_expand',
                    Icons.open_in_full_rounded,
                    l10n.duiExpand,
                    active.expand,
                  ),
                  const SizedBox(width: 6),
                ] else if (canExpand &&
                        detent == StarSphereSurfaceDetent.sheet ||
                    expandedVoice) ...[
                  iconButton(
                    'ix_surface_collapse',
                    Icons.close_fullscreen_rounded,
                    l10n.duiMinimize,
                    active.collapse,
                  ),
                  const SizedBox(width: 6),
                ],
                if (!locked)
                  iconButton(
                    'ix_surface_close',
                    // Voice "⌄" (to the pill), Focus "⌄" (its own app bar),
                    // chat Peek / Sheet "✕"; all only minimise.
                    voice || detent == StarSphereSurfaceDetent.focus
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.close_rounded,
                    v.state == InteractionState.outcomeUnknown
                        ? l10n.ixUnknownAcknowledge
                        : l10n.duiMinimize,
                    active.minimise,
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    final Widget body = loading
        ? StarSphereInteractionSkeleton(
            key: ValueKey('ix_surface_skeleton_${v.interactionId}'),
            document: v.document,
            kind: v.kind,
          )
        : StarSphereInteractionCard(
            key: ValueKey('ix_surface_body_${v.interactionId}'),
            controller: active.interactions,
            interactionId: v.interactionId,
            onOpenUrl: onOpenUrl,
            frameless: true,
            showCardsTitle: false,
            cardsMaxItems: peek ? _peekRows : null,
            ordinals: voice,
            cardsDense: peek,
            cardsReadOnly: voice,
            stickyActions: review,
            onDone: active.minimise,
          );

    // Peek is sized like the design (≈ 40 % of the screen, two rows), not
    // 40 % of the space left above the composer.
    final basis = peek
        ? MediaQuery.sizeOf(
            context,
          ).height.clamp(0.0, availableHeight / fraction)
        : availableHeight;
    var maxHeight = (basis * fraction).clamp(160.0, availableHeight);
    // With the keyboard up the space above the composer is small: Peek
    // takes at most 60 % of it so the conversation stays readable.
    if (peek) {
      maxHeight = math.min(maxHeight, math.max(160, availableHeight * 0.6));
    }
    // Chat: docked to the composer, rounded at the top only. Voice: a
    // floating card inset 10 px above the call controls (design "Results
    // during a call"), rounded all round.
    final panel = Material(
      key: const Key('ix_surface'),
      color: style.surfaceColor ?? scheme.surfaceContainerLow,
      elevation: voice ? 4 : 8,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: voice
            ? BorderRadius.circular(style.surfaceRadius - 2)
            : focus
            // Focus is a full screen of its own (design "Checkout ·
            // focused review").
            ? BorderRadius.zero
            : BorderRadius.vertical(top: Radius.circular(style.surfaceRadius)),
        // Separates the surface from the history also in dark themes,
        // where the shadow does not show.
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.7)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        label: l10n.ixSurfaceRegion,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxHeight,
            minHeight: detent == StarSphereSurfaceDetent.focus && !voice
                ? maxHeight
                : 0,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              header,
              if (banner != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: _OfflineBanner(text: banner, offline: ix.offline),
                ),
              Flexible(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: review && !loading
                      ? Padding(
                          key: ValueKey('ix_surface_review_${v.interactionId}'),
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: body,
                        )
                      : SingleChildScrollView(
                          key: ValueKey('ix_surface_scroll_${v.interactionId}'),
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                          child: body,
                        ),
                ),
              ),
              if (more != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  child: FilledButton.tonalIcon(
                    key: const Key('ix_surface_show_all'),
                    style: FilledButton.styleFrom(
                      backgroundColor: scheme.surfaceContainerHigh,
                      foregroundColor: scheme.onSurface,
                      minimumSize: const Size.fromHeight(44),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onPressed: active.expand,
                    icon: const Icon(Icons.expand_less_rounded, size: 18),
                    label: Text(l10n.ixSurfaceShowAll(more)),
                  ),
                ),
              if (voice && cards != null)
                Container(
                  key: const Key('ix_surface_voice_hint'),
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                  decoration: BoxDecoration(
                    border: Border(
                      top: BorderSide(
                        color: scheme.outlineVariant.withValues(alpha: 0.5),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.mic_none_rounded,
                        size: 16,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          l10n.ixVoiceSayHint,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 13,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );

    final minimisedPill = Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 4),
      child: Material(
        key: const Key('ix_surface_pill'),
        color: style.chipColor ?? scheme.surfaceContainerHigh,
        shape: StadiumBorder(side: BorderSide(color: scheme.primary)),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: active.restore,
          child: SizedBox(
            height: 44,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Row(
                children: [
                  Icon(_kindIcon(v), size: 18, color: scheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: StarSphereBidiText(
                      titleText,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelLarge,
                    ),
                  ),
                  _Pill(_pill(context, e, active: true, minimised: true)!),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.expand_less_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );

    // The panel stays mounted while minimised (form drafts, sending state).
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (minimised) minimisedPill,
        Offstage(
          offstage: minimised,
          child: voice
              ? Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                  child: panel,
                )
              : panel,
        ),
      ],
    );
  }
}

/// Keeps the surface's content (one element: form drafts, sends in flight,
/// arming) under a stable key whether or not it is size-animated.
class _SurfaceHost extends StatefulWidget {
  const _SurfaceHost({
    required this.animate,
    required this.duration,
    required this.child,
  });

  final bool animate;
  final Duration duration;
  final Widget child;

  @override
  State<_SurfaceHost> createState() => _SurfaceHostState();
}

class _SurfaceHostState extends State<_SurfaceHost> {
  final GlobalKey _content = GlobalKey(debugLabel: 'ix_surface_content');

  @override
  Widget build(BuildContext context) {
    final content = KeyedSubtree(key: _content, child: widget.child);
    if (!widget.animate) return content;
    return AnimatedSize(
      duration: widget.duration,
      curve: Curves.easeOutCubic,
      alignment: Alignment.bottomCenter,
      child: content,
    );
  }
}

/// "Offline — actions come back when you're connected" (or "refreshing"
/// right after the connection came back) inside the surface: every answer
/// is disabled meanwhile and nothing is queued.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.text, required this.offline});

  final String text;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final fg = offline ? colors.warning : scheme.onSurfaceVariant;
    return Semantics(
      liveRegion: true,
      child: Container(
        key: Key(offline ? 'ix_surface_offline' : 'ix_surface_resyncing'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: offline
              ? colors.warningContainer
              : scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(
              offline ? Icons.cloud_off_rounded : Icons.sync_rounded,
              size: 16,
              color: fg,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: offline ? null : fg,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The placeholder of an interaction presented while still `pending`
/// (design "Loading"): shaped like the declared layout (list rows, grid or
/// carousel tiles, or a review block); a list when nothing is declared
/// yet. Announced as loading; a soft pulse that is static under reduced
/// motion. Replaced when the document / the view's re-read arrives.
class StarSphereInteractionSkeleton extends StatefulWidget {
  const StarSphereInteractionSkeleton({
    required this.kind,
    this.document,
    super.key,
  });

  final InteractionKind kind;
  final InteractionDocument? document;

  @override
  State<StarSphereInteractionSkeleton> createState() =>
      _StarSphereInteractionSkeletonState();
}

class _StarSphereInteractionSkeletonState
    extends State<StarSphereInteractionSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (reduce) {
      _pulse
        ..stop()
        ..value = 0;
    } else if (!_pulse.isAnimating) {
      _pulse.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final base = scheme.surfaceContainerHighest;
    Widget bar(double w, double h, {double r = 6}) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: base,
        borderRadius: BorderRadius.circular(r),
      ),
    );
    Widget line(double f, double h) =>
        FractionallySizedBox(widthFactor: f, child: bar(double.infinity, h));
    final doc = widget.document;
    final Widget shape;
    final String key;
    if (doc is ProposalDocument || widget.kind == InteractionKind.proposal) {
      key = 'review';
      shape = Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          line(0.9, 16),
          const SizedBox(height: 8),
          line(0.6, 16),
          const SizedBox(height: 18),
          for (var i = 0; i < 3; i++) ...[
            Row(
              children: [
                Expanded(child: line(0.7, 12)),
                const SizedBox(width: 24),
                bar(64, 12),
              ],
            ),
            const SizedBox(height: 12),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              bar(88, 48, r: 24),
              const SizedBox(width: 8),
              Expanded(child: bar(double.infinity, 48, r: 24)),
            ],
          ),
        ],
      );
    } else if (doc is CardsDocument &&
        doc.layout != InteractionCardsLayout.list) {
      key = doc.layout.name;
      Widget tile() => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          bar(double.infinity, style.tileImageHeight, r: 12),
          const SizedBox(height: 8),
          line(0.8, 12),
          const SizedBox(height: 6),
          line(0.5, 10),
        ],
      );
      shape = doc.layout == InteractionCardsLayout.carousel
          ? SizedBox(
              height: style.tileImageHeight + 48,
              child: Row(
                children: [
                  for (var i = 0; i < 2; i++) ...[
                    SizedBox(width: 148, child: tile()),
                    const SizedBox(width: 10),
                  ],
                ],
              ),
            )
          : Row(
              children: [
                Expanded(child: tile()),
                const SizedBox(width: 10),
                Expanded(child: tile()),
              ],
            );
    } else {
      key = 'list';
      shape = Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  bar(style.rowThumbSize, style.rowThumbSize, r: 12),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        line(0.7, 14),
                        const SizedBox(height: 8),
                        line(0.45, 10),
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    return Semantics(
      container: true,
      liveRegion: true,
      label: NexaLocalizations.of(context).ixSurfaceLoading,
      excludeSemantics: true,
      child: FadeTransition(
        key: Key('ix_skeleton_$key'),
        opacity: Tween<double>(begin: 1, end: 0.55).animate(_pulse),
        child: Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 8),
          child: shape,
        ),
      ),
    );
  }
}
