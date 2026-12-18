import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show OverflowBoxFit;
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_local_filter.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_overlay.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// Design "Star Sphere SDK — Chat & Dynamic Interactions", Phase 1: the
// history keeps one quiet line per tool call and one chip per interaction;
// a single Active Interaction Surface above the composer (or the call
// controls) is where the user acts. Everything keys on kind, state, risk,
// answerable and layout, never on tool names.

/// The fold flight of [active]'s surface: the proxy shows the
/// interaction's kind icon and title.
StarSphereFoldFlight starSphereFoldFlightFor(
  BuildContext context,
  StarSphereActiveInteractionController active,
) {
  final loc = starSphereInteractionLocale(context);
  return StarSphereFoldFlight(
    owner: active,
    describe: (id) {
      final x = active.interactions.interaction(id);
      if (x == null) return null;
      return (title: _title(x.view, loc), icon: _kindIcon(x.view));
    },
  );
}

/// Lists with at least this many items build their rows lazily in the
/// chat surface (the contract caps a list at 50).
const starSphereLazyListMinItems = 12;

/// Lists with at most this many items show as horizontal tiles in Peek.
const starSphereTilesInPeekMaxItems = 3;

/// Height cap of the read-only snapshot sheet, as a fraction of the screen.
const starSphereSnapshotMaxHeight = 0.85;

/// Call screen: the share of the screen a list opens with (it expands to
/// the whole space above the call controls on demand).
const starSphereCallListShare = 0.42;

/// Peek never takes more than this share of the space above the composer,
/// however large the text is.
const _peekShareMax = 0.85;

IconData _kindIcon(InteractionView v) => switch (v.document) {
  final CardsDocument d => switch (d.layout) {
    InteractionCardsLayout.grid => Icons.grid_view_rounded,
    InteractionCardsLayout.carousel => Icons.view_carousel_outlined,
    InteractionCardsLayout.list => Icons.format_list_bulleted_rounded,
  },
  final ProposalDocument p =>
    p.form != null ? Icons.edit_note_rounded : Icons.receipt_long_outlined,
  DetailDocument() => Icons.article_outlined,
  FormDocument() => Icons.edit_note_rounded,
  ReceiptDocument() => Icons.receipt_outlined,
  _ => Icons.auto_awesome_outlined,
};

String _title(InteractionView v, String loc) => switch (v.document) {
  final CardsDocument d =>
    d.title?.pick(loc) ??
        (d.items.isEmpty ? '' : d.items.first.title.pick(loc)),
  final ProposalDocument p => p.title.pick(loc),
  final DetailDocument d => d.title.pick(loc),
  final FormDocument f =>
    f.title?.pick(loc) ??
        (f.fields.isEmpty ? '' : f.fields.first.label.pick(loc)),
  final ReceiptDocument r => r.title.pick(loc),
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
  if ((v.kind == InteractionKind.cards || v.kind == InteractionKind.detail) &&
      v.outcome?.selected != null) {
    return p(l10n.ixChosen, ok, Icons.check_rounded);
  }
  // A submitted standalone form is a record of what was sent.
  if (v.kind == InteractionKind.form && v.outcome?.submitted != null) {
    return p(l10n.ixSent, ok, Icons.check_rounded);
  }
  // A list, detail or form past its time on the device clock (the
  // platform's event follows).
  if (v.kind != InteractionKind.proposal &&
      !v.isTerminal &&
      !e.closedLocally &&
      !(v.outcome?.isRecorded ?? false) &&
      e.isExpired()) {
    return p(l10n.ixStateExpired, neutral, Icons.timer_off_outlined);
  }
  // Ended with its session: a review that was still waiting reads
  // "cancelled" (its meta says the session ended before confirming); other
  // kinds say "session ended". A final state reached before the end (also
  // from a stored snapshot) keeps its own pill.
  final endedWithSession =
      e.closedLocally &&
      (!v.isTerminal || v.reason == _sessionEndedReason) &&
      v.state != InteractionState.succeeded &&
      v.state != InteractionState.failed;
  if (endedWithSession) {
    return v.kind == InteractionKind.proposal &&
            v.state == InteractionState.cancelled
        ? p(l10n.ixStateCancelled, neutral)
        : p(l10n.ixRefSessionEnded, neutral);
  }
  // Label, colour and icon of a lifecycle state come from the one table
  // the review's own state line uses ([starSphereInteractionStateLabel]);
  // the pill only adds its background.
  ({String label, Color fg, Color bg, IconData? icon})? fromTable(
    Color bg, {
    bool expiredLocally = false,
  }) {
    final s = starSphereInteractionStateLabel(
      context,
      v,
      expiredLocally: expiredLocally,
      compact: true,
    );
    return s == null ? null : (label: s.$1, fg: s.$2, bg: bg, icon: s.$3);
  }

  // Expired on the device clock; the platform's event follows.
  if (v.kind == InteractionKind.proposal &&
      InteractionLifecycle.rank(v.state) <= 1 &&
      e.isExpired()) {
    return fromTable(neutral.bg, expiredLocally: true);
  }
  return switch (v.state) {
    InteractionState.pending || InteractionState.presented =>
      active && !minimised ? null : p(l10n.ixRefOpen, warn),
    InteractionState.approved || InteractionState.succeeded => fromTable(ok.bg),
    InteractionState.failed => fromTable(bad.bg),
    InteractionState.outcomeUnknown => fromTable(warn.bg),
    InteractionState.executing ||
    InteractionState.rejected ||
    InteractionState.expired ||
    InteractionState.cancelled ||
    InteractionState.superseded => fromTable(neutral.bg),
    InteractionState.unknown => null,
  };
}

class _Pill extends StatelessWidget {
  const _Pill(this.pill, {super.key});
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

const _sessionEndedReason = 'session_ended';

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
      if (e.closedLocally &&
          v.state == InteractionState.cancelled &&
          v.reason == _sessionEndedReason) {
        return l10n.ixRefEndedBeforeConfirm;
      }
      return v.revision > 1
          ? '${l10n.ixRefRevision(v.revision)} · ${p.summary.pick(loc)}'
          : p.summary.pick(loc);
    case final DetailDocument d:
      final chosen = v.outcome?.selected;
      final action = chosen == null ? null : d.action(chosen.actionId);
      return action?.label.pick(loc) ?? d.subtitle?.pick(loc) ?? '';
    case final FormDocument f:
      return f.description?.pick(loc) ?? '';
    case final ReceiptDocument r:
      return r.summary?.pick(loc) ?? '';
    default:
      return '';
  }
}

/// Opens a read-only view of an interaction that is no longer open (a
/// closed chip, or a stored snapshot of an earlier session: "Session ended
/// — view only"). Nothing in it can be answered: the controller refuses
/// every action of a closed or stored interaction, and list actions are
/// not drawn.
Future<void> showStarSphereInteractionSnapshot(
  BuildContext context,
  StarSphereInteractionController controller,
  String interactionId, {
  StarSphereInteractionUrlOpener? onOpenUrl,
}) {
  final style = StarSphereInteractionTheme.of(context);
  // Resolved here: the sheet's route sits above the host's interaction
  // theme.
  final surface = starSphereSurfaceColor(context);
  // [full]: the full-viewport layout's read-only page (no strip of the
  // page above it); otherwise the sheet's 85 % bound.
  Widget content(BuildContext context, {bool full = false}) {
    final e = controller.interaction(interactionId);
    final loc = starSphereInteractionLocale(context);
    final theme = Theme.of(context);
    final l10n = NexaLocalizations.of(context);
    // A stored snapshot, or one closed by the end of its session.
    final ended = e != null && (e.stored || e.closedLocally);
    final pill = e == null
        ? null
        : _pill(context, e, active: false, minimised: false);
    return ConstrainedBox(
      constraints: BoxConstraints(
        // A read-only modal of its own, not the active surface: it
        // keeps a strip of the page above it.
        maxHeight: full
            ? double.infinity
            : MediaQuery.sizeOf(context).height *
                  math.min(style.sheetMaxHeight, starSphereSnapshotMaxHeight),
      ),
      child: SingleChildScrollView(
        key: Key('ix_snapshot_$interactionId'),
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            // The surface's header row: kind badge, title, meta, state.
            Padding(
              key: const Key('ix_snapshot_header'),
              padding: const EdgeInsets.only(bottom: 12),
              child: Row(
                children: [
                  if (e != null) ...[
                    Container(
                      width: 32,
                      height: 32,
                      decoration: BoxDecoration(
                        color: starSphereAccentSoft(context),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        _kindIcon(e.view),
                        size: 17,
                        color: starSphereAccentInk(context),
                      ),
                    ),
                    const SizedBox(width: 10),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (e != null)
                          StarSphereBidiText(
                            _title(e.view, loc),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontSize: 15,
                              height: 21 / 15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        Text(
                          ended
                              ? l10n.ixSnapshotSessionEnded
                              : l10n.ixSnapshotReadOnly,
                          key: const Key('ix_snapshot_label'),
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontSize: 12.5,
                            height: 17 / 12.5,
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (pill != null) ...[
                    const SizedBox(width: 8),
                    _Pill(pill, key: const Key('ix_snapshot_state')),
                  ],
                ],
              ),
            ),
            StarSphereInteractionCard(
              controller: controller,
              interactionId: interactionId,
              onOpenUrl: onOpenUrl,
              frameless: true,
              showCardsTitle: false,
              // A snapshot shows what was there; it has no actions.
              cardsHideActions: true,
            ),
          ],
        ),
      ),
    );
  }

  if (StarSphereActiveInteractionController.defaultLayout ==
      StarSphereSurfaceLayout.fullViewport) {
    // The full-viewport layer's read-only twin: the whole screen below the
    // status bar, fading in and out; ✕ or back closes it. The floating call
    // control (above every route) keeps its row free.
    return showGeneralDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierLabel: NexaLocalizations.of(context).duiMinimize,
      transitionDuration: StarSphereMotion.reduce(context)
          ? StarSphereMotion.reduced
          : StarSphereMotion.open,
      transitionBuilder: (context, a, _, child) =>
          FadeTransition(opacity: a, child: child),
      pageBuilder: (context, _, _) {
        final control = StarSphereCallControlInsets.of(context);
        return Material(
          key: Key('ix_snapshot_page_$interactionId'),
          color: surface,
          child: SafeArea(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: control.visible ? control.bottom : 0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: IconButton(
                      key: const Key('ix_snapshot_close'),
                      tooltip: NexaLocalizations.of(context).duiMinimize,
                      onPressed: () => Navigator.of(context).maybePop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ),
                  Expanded(child: content(context, full: true)),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    // The same fill as the surface the chip opened while it was live.
    backgroundColor: surface,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(
        top: Radius.circular(style.surfaceRadius),
      ),
    ),
    builder: content,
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
    this.fromCall = false,
    super.key,
  });

  final StarSphereActiveInteractionController active;
  final String interactionId;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// The interaction came from a voice call: the meta line starts with
  /// "From the call" (also for a stored snapshot marked so).
  final bool fromCall;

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
        final baseMeta = _meta(context, e, live: live && !active.minimised);
        final meta = fromCall || e.fromCall
            ? [
                NexaLocalizations.of(context).ixFromCall,
                if (baseMeta.isNotEmpty) baseMeta,
              ].join(' · ')
            : baseMeta;
        return StarSphereChipFadeIn(
          owner: active,
          interaction: e,
          live: live,
          // A tap that cannot open the list says why (see [_chip]).
          child: _RefusedTapHint(
            builder: (context, hint) => _chip(
              context,
              e,
              live,
              pill,
              meta,
              style,
              scheme,
              theme,
              loc,
              hint,
            ),
          ),
        );
      },
    );
  }

  Widget _chip(
    BuildContext context,
    StarSphereInteraction e,
    bool live,
    ({String label, Color fg, Color bg, IconData? icon})? pill,
    String meta,
    StarSphereInteractionStyle style,
    ColorScheme scheme,
    ThemeData theme,
    String loc,
    void Function(String message) hint,
  ) {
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
            return;
          }
          // Open, but a review that must stay visible (running, failed
          // and unread, or of unknown outcome) keeps the surface: say so
          // instead of doing nothing.
          final holder = active.active;
          if (holder == null || holder.id == interactionId) return;
          final l10n = NexaLocalizations.of(context);
          hint(switch (holder.view.state) {
            InteractionState.failed => l10n.ixStateFailed,
            InteractionState.outcomeUnknown => l10n.ixStateOutcomeUnknown,
            _ => l10n.ixExecuting,
          });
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
                if (pill != null) ...[const SizedBox(width: 8), _Pill(pill)],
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
  }
}

/// Shows a short message next to [builder]'s child when asked to (the
/// framework tooltip, shown by code, never on hover or long-press): the
/// answer to a tap that could not do what it normally does.
class _RefusedTapHint extends StatefulWidget {
  const _RefusedTapHint({required this.builder});

  final Widget Function(
    BuildContext context,
    void Function(String message) hint,
  )
  builder;

  @override
  State<_RefusedTapHint> createState() => _RefusedTapHintState();
}

class _RefusedTapHintState extends State<_RefusedTapHint> {
  final _tip = GlobalKey<TooltipState>();
  String _message = '';
  Timer? _hide;

  void _hint(String message) {
    setState(() => _message = message);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _tip.currentState?.ensureTooltipVisible();
      // Shown by code, so it is also taken away by code.
      _hide?.cancel();
      _hide = Timer(const Duration(seconds: 2), Tooltip.dismissAllToolTips);
    });
  }

  @override
  void dispose() {
    _hide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Tooltip(
    key: _tip,
    message: _message,
    triggerMode: TooltipTriggerMode.manual,
    // Not a description of the chip: only the answer to a refused tap.
    excludeFromSemantics: true,
    child: widget.builder(context, _hint),
  );
}

/// One quiet line per tool call, or per turn (design "Activity line"):
/// while a call runs, a spinner and the latest provider phrase
/// (`tool_call_progress`); when every call finished, a check with the last
/// call's phrase (kept after it finished) or its title and the total result
/// count ("No results" when a list came back empty); when one failed, the
/// error line with an optional retry chip ([onRetry]: the host sends the
/// user's message again, visibly). Used only for calls that need nothing
/// from the user (see [StarSphereToolCallCard.isQuiet]).
class StarSphereActivityLine extends StatelessWidget {
  const StarSphereActivityLine({
    required this.controller,
    required this.toolCallId,
    this.interactions,
    this.onRetry,
    super.key,
  }) : toolCallIds = null;

  /// Several calls of one assistant turn merged into one line.
  StarSphereActivityLine.merged({
    required this.controller,
    required List<String> this.toolCallIds,
    this.interactions,
    this.onRetry,
    super.key,
  }) : assert(toolCallIds.isNotEmpty, 'at least one tool call'),
       toolCallId = toolCallIds.first;

  final StarSphereToolCallController controller;

  /// The (first) tool call of the line; it keys the line.
  final String toolCallId;

  /// Every tool call of the line, in order (null: [toolCallId] only).
  final List<String>? toolCallIds;
  final StarSphereInteractionController? interactions;

  /// Shown as a "Try again" chip on a failed line. Never resends anything
  /// hidden: the host sends a visible user message.
  final VoidCallback? onRetry;

  static bool _failed(NexaToolCallStatus s) => switch (s) {
    NexaToolCallStatus.failed ||
    NexaToolCallStatus.denied ||
    NexaToolCallStatus.expired ||
    NexaToolCallStatus.cancelled => true,
    _ => false,
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([controller, ?interactions]),
      builder: (context, _) {
        final acts = [
          for (final id in toolCallIds ?? [toolCallId])
            ?controller.activity(id),
        ];
        if (acts.isEmpty) return const SizedBox.shrink();
        final l10n = NexaLocalizations.of(context);
        final theme = Theme.of(context);
        final loc = starSphereInteractionLocale(context);
        final ix = interactions;
        final running = acts.where((a) => !a.call.status.terminal).toList();
        final failedAct = acts.where((a) => _failed(a.call.status)).lastOrNull;
        final failed = failedAct != null;

        // Result count: every list of the line's calls (the newest of each
        // call); null when none presented a list.
        int? count;
        for (final a in acts) {
          final lists = [
            for (final e
                in ix?.forToolCall(a.call.id) ??
                    const <StarSphereInteraction>[])
              if (e.view.document case final CardsDocument d) d.items.length,
          ];
          if (lists.isNotEmpty) count = (count ?? 0) + lists.last;
        }

        String text;
        if (failed) {
          final c = failedAct.call;
          final title = starSphereToolTitle(l10n, c.tool);
          text = c.status == NexaToolCallStatus.failed
              ? l10n.ixActivityFailed(title)
              : '$title · ${switch (c.status) {
                  NexaToolCallStatus.denied => l10n.tcDenied,
                  NexaToolCallStatus.expired => l10n.tcExpired,
                  _ => l10n.tcCancelled,
                }}';
        } else if (running.isNotEmpty) {
          // The latest live phrase of the turn, else the last one kept.
          final live = [
            for (final a in running) ?ix?.progressMessages[a.call.id],
          ];
          live.sort((a, b) {
            final x = a.acknowledgedAt, y = b.acknowledgedAt;
            if (x == null || y == null) return 0;
            return x.compareTo(y);
          });
          final phrase =
              live.lastOrNull?.message ??
              running.reversed
                  .map((a) => ix?.lastProgressPhrase(a.call.id))
                  .nonNulls
                  .firstOrNull;
          text =
              phrase?.pick(loc) ??
              '${l10n.panelWorking} '
                  '${starSphereToolTitle(l10n, running.last.call.tool)}';
        } else {
          final last = acts.last.call;
          text =
              ix?.lastProgressPhrase(last.id)?.pick(loc) ??
              starSphereToolTitle(l10n, last.tool);
        }
        final done = running.isEmpty && !failed;
        final skin = StarSphereSkin.of(context);
        // Design "While a tool runs": a spinner in the accent's line colour,
        // then ✓ (ok) or ⚠ (error) with the words.
        final Widget glyph = running.isNotEmpty && !failed
            ? SizedBox.square(
                dimension: 14,
                child: CircularProgressIndicator(
                  strokeWidth: 1.8,
                  color: skin.accentLine,
                ),
              )
            : Icon(
                failed ? Icons.warning_amber_rounded : Icons.check_rounded,
                size: 16,
                color: failed ? skin.error : skin.ok,
              );
        final meta = done && count != null
            ? (count == 0 ? l10n.ixActivityNoResults : l10n.ixRefCount(count))
            : null;
        return Semantics(
          liveRegion: running.isNotEmpty,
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
                    key: Key('labeeb_activity_text_$toolCallId'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 18 / 13,
                      color: failed ? skin.error : skin.ink,
                      fontWeight: failed ? FontWeight.w600 : FontWeight.w500,
                    ),
                  ),
                ),
                if (meta != null)
                  Text(
                    ' · $meta',
                    key: Key('labeeb_activity_meta_$toolCallId'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontSize: 13,
                      height: 18 / 13,
                      color: skin.muted,
                    ),
                  ),
                // Retry only for a failure (design "Tool error"), never for
                // a call the user denied or cancelled, or one that expired.
                if (failedAct?.call.status == NexaToolCallStatus.failed &&
                    onRetry != null) ...[
                  const SizedBox(width: 8),
                  // Design "Tool error": an accent-soft retry pill.
                  ActionChip(
                    key: Key('labeeb_activity_retry_$toolCallId'),
                    avatar: Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: skin.accentInk,
                    ),
                    label: Text(
                      l10n.ixActivityRetry,
                      style: TextStyle(
                        color: skin.accentInk,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    backgroundColor: skin.accentSoft,
                    side: BorderSide.none,
                    shape: const StadiumBorder(),
                    visualDensity: VisualDensity.compact,
                    onPressed: onRetry,
                  ),
                ],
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
    this.gestures,
    this.dragHeight,
    this.fromCall = false,
    this.onEditForm,
    super.key,
  });

  final StarSphereActiveInteractionController active;

  /// The host's drag-to-resize and animated minimise / collapse (chat).
  /// Null: the chrome acts on [active] directly.
  final StarSphereSurfaceGestures? gestures;

  /// While a list is dragged between Peek and Sheet: the exact height the
  /// surface takes (laid out as the Sheet).
  final double? dragHeight;

  /// The call's interaction shown over the chat (design "Compact call over
  /// chat"): chat detents, the header says "from the call", lists are view
  /// only (their `select` is one disabled "View" carrying that reason;
  /// the platform would refuse it with 409), and a review's hint says when
  /// voice confirmation is off. A review can still be tapped (a tap is
  /// final) and its form edited here.
  final bool fromCall;

  /// Voice: a review's form is read-only with "Edit on the screen"; this
  /// opens it where it can be edited (the chat). Null shows only the note.
  final VoidCallback? onEditForm;

  /// Drawn by the host over the conversation (Sheet / Focus) rather than
  /// docked: no size animation there, so a surface moved back to the dock
  /// does not animate down from the overlay's height.
  final bool overlay;

  /// The height the surface may take (the conversation area plus itself).
  final double availableHeight;

  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// Voice call: the panel takes what its content needs, up to the space
  /// the call screen has above its controls (a list opens at 42 % of the
  /// screen and expands on demand); rows numbered, cards read-only (the
  /// platform answers `select` with 409 in a call).
  final bool voice;

  static const _peekRows = 2;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([active, active.interactions]),
      builder: (context, _) {
        final e = active.active;
        final reduce = StarSphereMotion.reduce(context);
        final duration = reduce
            ? StarSphereMotion.reduced
            : active.minimised
            ? StarSphereMotion.minimise
            : StarSphereMotion.open;
        final ix = active.interactions;
        Widget host(double bound) => _SurfaceHost(
          animate: !overlay,
          duration: duration,
          child: StarSphereSurfaceSwitcher(
            id: e?.id,
            hold: overlay,
            exitFor: (o, n) => starSphereSurfaceExitFor(ix, o, n),
            onShown: (id) => starSphereNoteListShown(active, id),
            // Chat: a choice / success flies into its chip.
            flight: voice ? null : starSphereFoldFlightFor(context, active),
            child: e == null
                ? const SizedBox(width: double.infinity)
                : _surface(context, e, duration, bound),
          ),
        );
        // Voice: the call screen bounds the panel above its controls (less
        // while the orb shrinks); the panel never asks for more than that
        // and scrolls inside instead.
        return _SurfaceVisibility(
          active: active,
          surface: voice ? 'call' : 'chat',
          child: voice
              ? LayoutBuilder(builder: (context, c) => host(c.maxHeight))
              : host(double.infinity),
        );
      },
    );
  }

  Widget _surface(
    BuildContext context,
    StarSphereInteraction e,
    Duration duration,
    double bound,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final dragging = dragHeight != null && !voice;
    final detent = dragging
        ? StarSphereSurfaceDetent.sheet
        : active.detent ?? StarSphereSurfaceDetent.peek;
    final minimised = active.minimised;
    final v = e.view;
    final cards = v.document is CardsDocument
        ? v.document! as CardsDocument
        : null;
    // A review keeps its confirmation footer pinned (design "sticky
    // Confirm"); its own content scrolls above it.
    final review = v.document is ProposalDocument;
    // Draft 9: a detail (over the list it came from) or a standalone form.
    final detail = v.document is DetailDocument;
    final page = detail || v.document is FormDocument;
    // The live list under a detail: ✕ becomes "back to the list".
    final back = detail && active.beneathId != null;
    final focus = detent == StarSphereSurfaceDetent.focus && !voice;
    // Voice: a list opens partial (42 % of the screen) and expands on the
    // user's tap; a review, a detail or a form opens as tall as its
    // content. All of them at most the space above the call controls.
    final expandedVoice =
        voice && cards != null && active.expanded && !active.fullViewport;
    final partialVoice =
        voice && cards != null && !expandedVoice && !active.fullViewport;
    // Full-viewport layout: an open layer fills the space it is given (the
    // conversation viewport, or the call screen above its controls) instead
    // of taking what its content needs; status strips stay compact.
    final fill =
        active.fullViewport &&
        !minimised &&
        (voice ||
            detent == StarSphereSurfaceDetent.sheet ||
            detent == StarSphereSurfaceDetent.focus);
    final fraction = voice
        ? (partialVoice ? starSphereCallListShare : 1.0)
        : switch (detent) {
            StarSphereSurfaceDetent.peek => style.peekMaxHeight,
            StarSphereSurfaceDetent.sheet => style.sheetMaxHeight,
            StarSphereSurfaceDetent.focus => 1.0,
          };
    final peek = !voice && detent == StarSphereSurfaceDetent.peek;
    final pill = _pill(context, e, active: true, minimised: false);
    // Presented while still `pending` (nothing answerable yet, maybe no
    // document): a skeleton shaped like the declared layout until the
    // view is read.
    final loading =
        !e.closedLocally &&
        (v.state == InteractionState.pending || v.document == null);
    // Design "Presentation decision": a carousel, or a list of ≤ 3 items,
    // shows in Peek as horizontal tiles (all of them), not cut to 2 rows.
    final peekTiles =
        peek &&
        cards != null &&
        !loading &&
        (cards.layout == InteractionCardsLayout.carousel ||
            cards.items.length <= starSphereTilesInPeekMaxItems);
    // A long list (chat) builds its rows as they scroll into view; decided
    // by size only, so Peek and Sheet share one scrollable (the card keeps
    // its state when the detent changes).
    final lazy =
        !voice &&
        cards != null &&
        !loading &&
        cards.layout == InteractionCardsLayout.list &&
        cards.items.length >= starSphereLazyListMinItems;
    final more =
        cards != null &&
            !loading &&
            peek &&
            !peekTiles &&
            cards.items.length > _peekRows
        ? cards.items.length
        : null;
    // A running review: a compact strip above the composer (the full
    // review stays mounted, offstage, for its outcome).
    final strip = !voice && !loading && active.executingStrip;
    final restoredPeek = !voice && !loading && !strip && active.restoredPeek;
    // A review's header meta is its revision from the second one on
    // (design "Surface header": "مراجعة ٢"); the summary is the body's
    // first line, so it is not repeated here.
    final reviewMeta = review && v.revision > 1
        ? l10n.ixRefRevision(v.revision)
        : '';
    final baseMeta = loading
        ? l10n.ixSurfaceLoading
        : fromCall
        ? (cards != null
              ? l10n.ixFromCallViewOnly
              : [
                  l10n.ixFromCall,
                  if (reviewMeta.isNotEmpty) reviewMeta,
                ].join(' · '))
        : voice && page
        // Display only in a call: the user says what they want.
        ? [
            if (_meta(context, e, live: false).isNotEmpty)
              _meta(context, e, live: false),
            l10n.ixVoiceViewOnly,
          ].join(' · ')
        : voice && cards != null
        ? '${_meta(context, e, live: false)} · ${l10n.ixVoiceViewOnly}'
        : review
        ? reviewMeta
        : _meta(context, e, live: false);
    // Came back through a restore: the header says so until opened.
    final meta = !e.restored || voice || fromCall || loading
        ? baseMeta
        : review
        ? '${l10n.ixRefRevision(v.revision)} · ${l10n.ixSurfaceRestored}'
        : '$baseMeta · ${l10n.ixSurfaceRestored}';
    final titleText = _title(v, loc).isEmpty && loading
        ? l10n.ixSurfaceLoading
        : _title(v, loc);
    // A real action runs: nothing in the chrome can hide it.
    final locked = active.locked;
    final ix = active.interactions;
    final open = !v.isTerminal && !e.closedLocally;
    // One text until answers are back (connected and re-read), so a
    // flapping connection does not alternate two banners.
    final banner = open && !ix.answersAvailable ? l10n.ixOffline : null;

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

    // Full-viewport layout: a list is already the whole viewport (no
    // Peek ↔ Sheet, no 42 % call share).
    final canExpand =
        !active.fullViewport && cards != null && (!loading || voice);
    final g = voice ? null : gestures;
    // A detail over a live list goes back to it; anything else to its
    // pill ([StarSphereActiveInteractionController.dismiss]).
    final doMinimise = g?.minimise ?? active.dismiss;
    final doCollapse = g?.collapse ?? active.collapse;
    // Chat lists: the header resizes Peek ↔ Sheet under the finger (design
    // "Expand / collapse"); the host springs it to a detent on release.
    final resizable =
        g != null &&
        cards != null &&
        !loading &&
        !locked &&
        !focus &&
        !active.fullViewport;
    final header = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onVerticalDragStart: resizable ? (_) => g.dragStart() : null,
      onVerticalDragUpdate: resizable ? (d) => g.dragUpdate(d.delta.dy) : null,
      onVerticalDragEnd: resizable
          ? (d) => g.dragEnd(d.primaryVelocity ?? 0)
          : (detent == StarSphereSurfaceDetent.focus && !voice) || locked
          ? null
          : (d) {
              final vy = d.primaryVelocity ?? 0;
              if (vy < -300 && canExpand) {
                active.expand();
              } else if (vy > 300) {
                if (detent == StarSphereSurfaceDetent.sheet && cards != null) {
                  doCollapse();
                } else {
                  doMinimise();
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
                if (focus && !locked) ...[
                  iconButton(
                    'ix_surface_close',
                    Icons.keyboard_arrow_down_rounded,
                    v.state == InteractionState.outcomeUnknown
                        ? l10n.ixUnknownAcknowledge
                        : l10n.duiMinimize,
                    doMinimise,
                  ),
                  const SizedBox(width: 10),
                ] else if (!focus) ...[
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
                ],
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
                      if ((cards != null ||
                              review ||
                              page ||
                              loading ||
                              e.restored ||
                              fromCall) &&
                          meta.isNotEmpty)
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
                if (pill != null) ...[
                  _Pill(pill, key: const Key('ix_surface_state')),
                  const SizedBox(width: 6),
                ],
                if (canExpand && (peek || partialVoice)) ...[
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
                    doCollapse,
                  ),
                  const SizedBox(width: 6),
                ],
                // Focus has its "⌄" leading (its own app bar).
                if (!locked && !focus && back)
                  // A detail over its list: back to the list (client-only;
                  // the detail's chip opens it again).
                  IconButton(
                    key: const Key('ix_surface_back'),
                    tooltip: l10n.ixBackToList,
                    style: IconButton.styleFrom(
                      backgroundColor: scheme.surfaceContainerHigh,
                      minimumSize: const Size(40, 40),
                    ),
                    onPressed: doMinimise,
                    icon: const BackButtonIcon(),
                  )
                else if (!locked && !focus)
                  iconButton(
                    'ix_surface_close',
                    // Voice "⌄" (to the pill), chat Peek / Sheet "✕"; all
                    // only minimise.
                    voice
                        ? Icons.keyboard_arrow_down_rounded
                        : Icons.close_rounded,
                    v.state == InteractionState.outcomeUnknown
                        ? l10n.ixUnknownAcknowledge
                        : l10n.duiMinimize,
                    doMinimise,
                  ),
              ],
            ),
          ),
        ],
      ),
    );

    Widget bodyFor(bool Function(InteractionCardItem)? filter) => loading
        ? StarSphereInteractionSkeleton(
            key: ValueKey('ix_surface_skeleton_${v.interactionId}'),
            document: v.document,
            kind: v.kind,
          )
        : restoredPeek
        // Scrolls when the space is short (e.g. with the offline banner).
        ? SingleChildScrollView(
            child: _RestoredReviewPeek(active: active, entry: e),
          )
        : StarSphereInteractionCard(
            key: ValueKey('ix_surface_body_${v.interactionId}'),
            controller: active.interactions,
            interactionId: v.interactionId,
            onOpenUrl: onOpenUrl,
            frameless: true,
            showCardsTitle: false,
            cardsMaxItems: peek && !peekTiles ? _peekRows : null,
            cardsHorizontalTiles: peekTiles,
            cardsLazy: lazy,
            cardsLazyShrinkWrap: lazy && peek,
            cardsFilter: filter,
            ordinals: voice,
            cardsDense: peek,
            cardsReadOnly: voice,
            cardsViewOnly: fromCall && !voice,
            stickyActions: review,
            collapseReviewLines: !focus,
            // Read: to its chip at once; the host plays the close.
            onDone: active.minimise,
            // The call screen: this only closes the panel.
            doneLabel: voice ? l10n.duiDismiss : null,
            inCall: voice || fromCall,
            formReadOnly: voice,
            onEditForm: voice ? onEditForm : null,
          );

    // Design "Local filter": a Sheet of a long list narrows the loaded
    // items locally; nothing is sent.
    final filterable =
        cards != null &&
        !loading &&
        !voice &&
        detent == StarSphereSurfaceDetent.sheet &&
        cards.items.length >= starSphereLocalFilterMinItems;

    // Peek is sized like the design (≈ 40 % of the screen, two rows), not
    // 40 % of the space left above the composer.
    final basis = peek
        ? MediaQuery.sizeOf(
            context,
          ).height.clamp(0.0, availableHeight / fraction)
        : availableHeight;
    // Peek's two rows grow with the system text size, so its bound grows
    // with it (never past the Sheet's share): at 200 % the second row is
    // whole above "Show all", not cut by it. At 100 % nothing changes.
    final textGrowth = peek
        ? (MediaQuery.textScalerOf(context).scale(100) / 100).clamp(1.0, 2.0)
        : 1.0;
    var maxHeight = (basis * fraction * textGrowth).clamp(
      160.0,
      availableHeight,
    );
    // With the keyboard up the space above the composer is small: Peek
    // takes at most 60 % of it so the conversation stays readable.
    if (peek) {
      final share = math.min(
        0.6 * textGrowth,
        math.min(style.sheetMaxHeight, _peekShareMax),
      );
      maxHeight = math.min(maxHeight, math.max(160, availableHeight * share));
    }
    // Voice: within the space the call screen gives (its 10 + 2 px inset
    // and the minimised pill's row included).
    if (voice && bound.isFinite) {
      maxHeight = math.max(0, math.min(maxHeight, bound - 12));
    }
    final fixed = dragging ? dragHeight : null;
    // Chat: docked to the composer, rounded at the top only. Voice: a
    // floating card inset 10 px above the call controls (design "Results
    // during a call"), rounded all round.
    final panel = Material(
      key: const Key('ix_surface'),
      color: starSphereSurfaceColor(context),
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
        // Light: a hairline under the soft shadow. Dark: separated by tone
        // (design: tone, not borders).
        side: starSphereSurfaceSide(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        label: l10n.ixSurfaceRegion,
        child: ConstrainedBox(
          constraints: fixed != null
              ? BoxConstraints.tightFor(height: fixed)
              : BoxConstraints(
                  maxHeight: maxHeight,
                  minHeight:
                      (detent == StarSphereSurfaceDetent.focus && !voice) ||
                          fill
                      ? maxHeight
                      : 0,
                ),
          // While dragged below its content the panel clips instead of
          // overflowing (same structure in every state: nothing remounts).
          child: ClipRect(
            clipBehavior: fixed != null ? Clip.hardEdge : Clip.none,
            child: OverflowBox(
              fit: OverflowBoxFit.deferToChild,
              alignment: Alignment.topCenter,
              minHeight: fixed != null ? 0 : null,
              maxHeight: fixed != null ? math.max(fixed, 240) : null,
              child: StarSphereLocalFilterHost(
                key: ValueKey('ix_filter_host_${v.interactionId}'),
                enabled: filterable,
                builder: (context, query, filterText, filterFocus) {
                  bool matches(InteractionCardItem i) =>
                      starSphereCardItemMatches(i, query);
                  final filtered = query.isEmpty || cards == null
                      ? null
                      : cards.items.where(matches).toList();
                  final body = bodyFor(filtered == null ? null : matches);
                  return Column(
                    // A full-viewport layer: the body takes the rest of the
                    // layer (a review's footer at its lower edge).
                    mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      header,
                      if (banner != null)
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                          child: _OfflineBanner(text: banner),
                        ),
                      if (cards != null && !voice)
                        StarSphereReplacedNotice(
                          owner: active,
                          interactionId: v.interactionId,
                        ),
                      if (filterable)
                        StarSphereLocalFilterField(
                          controller: filterText,
                          focusNode: filterFocus,
                          matches: [
                            for (final i
                                in filtered ?? const <InteractionCardItem>[])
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
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      Flexible(
                        fit: fill ? FlexFit.tight : FlexFit.loose,
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 200),
                          layoutBuilder: fill
                              ? (current, previous) => Stack(
                                  fit: StackFit.expand,
                                  children: [...previous, ?current],
                                )
                              : AnimatedSwitcher.defaultLayoutBuilder,
                          child: lazy
                              // Scrolls itself (rows built lazily).
                              ? Padding(
                                  key: ValueKey(
                                    'ix_surface_lazy_${v.interactionId}',
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
                                  child: body,
                                )
                              : review && !loading
                              ? Padding(
                                  key: ValueKey(
                                    'ix_surface_review_${v.interactionId}',
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    8,
                                  ),
                                  child: body,
                                )
                              : SingleChildScrollView(
                                  key: ValueKey(
                                    'ix_surface_scroll_${v.interactionId}',
                                  ),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    0,
                                    16,
                                    12,
                                  ),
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
                            icon: const Icon(
                              Icons.expand_less_rounded,
                              size: 18,
                            ),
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
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.5,
                                ),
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
                  );
                },
              ),
            ),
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

    // The panel stays mounted while minimised or running (form drafts,
    // sending state, the outcome it opens to).
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (minimised) minimisedPill,
        if (strip && !minimised)
          _ExecutingStrip(
            entry: e,
            title: titleText,
            // The strip has its own progress mark beside the text.
            pill: pill == null
                ? null
                : (label: pill.label, fg: pill.fg, bg: pill.bg, icon: null),
            kindIcon: _kindIcon(v),
          ),
        // Never taller than the space it is given now (a surface that is
        // leaving was built for the space of a moment ago): the panel
        // shrinks and scrolls inside.
        Flexible(
          child: Offstage(
            offstage: minimised || strip,
            child: voice
                ? Padding(
                    padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                    child: panel,
                  )
                : panel,
          ),
        ),
      ],
    );
  }
}

/// Records what the surface has on screen (ids only), after the frame
/// that shows it: `interaction.surface_shown` when an interaction comes on
/// screen or changes its detent, `interaction.surface_hidden` with the
/// reason when it leaves (see
/// [StarSphereInteractionController.noteSurfaceShown]). A minimised
/// interaction (its pill) counts as hidden. So does a surface the user
/// cannot see: mounted under an opaque route (the chat under the call
/// page) or in a hidden tab; it is `hidden {reason: navigation}` then and
/// shown again when it is uncovered. Nothing here answers anything.
class _SurfaceVisibility extends StatefulWidget {
  const _SurfaceVisibility({
    required this.active,
    required this.surface,
    required this.child,
  });

  final StarSphereActiveInteractionController active;

  /// `chat` or `call`.
  final String surface;
  final Widget child;

  @override
  State<_SurfaceVisibility> createState() => _SurfaceVisibilityState();
}

class _SurfaceVisibilityState extends State<_SurfaceVisibility> {
  ({String id, String detent})? _reported;

  /// The controller that was told [_reported] is on screen.
  StarSphereInteractionController? _told;
  bool _scheduled = false;

  /// The surface can be seen (the same test as the call overlay's): false
  /// for a route under an opaque route and for a hidden `IndexedStack` /
  /// `Visibility` child.
  bool _visible = true;

  ({String id, String detent})? _now() {
    final a = widget.active;
    final e = a.active;
    if (e == null || a.minimised || !_visible) return null;
    return (id: e.id, detent: (a.detent ?? StarSphereSurfaceDetent.peek).name);
  }

  void _report() {
    _scheduled = false;
    if (!mounted) return;
    final now = _now();
    final was = _reported;
    final a = widget.active;
    final ix = a.interactions;
    if (identical(_told, ix) && now == was) return;
    if (was != null && (was.id != now?.id || !identical(_told, ix))) {
      (_told ?? ix).noteSurfaceHidden(
        was.id,
        reason: !identical(_told, ix) || !_visible
            ? 'navigation'
            : now != null
            ? 'replaced'
            : a.isOpen(was.id)
            ? 'minimised'
            : 'ended',
      );
    }
    if (now != null) {
      ix.noteSurfaceShown(now.id, detent: now.detent, surface: widget.surface);
    }
    _reported = now;
    _told = ix;
  }

  @override
  void dispose() {
    // The view went away while something was on screen.
    final was = _reported;
    if (was != null) _told?.noteSurfaceHidden(was.id, reason: 'navigation');
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _visible = TickerMode.valuesOf(context).enabled && Visibility.of(context);
    if (!_scheduled) {
      _scheduled = true;
      WidgetsBinding.instance.addPostFrameCallback((_) => _report());
    }
    return widget.child;
  }
}

/// A review whose approved action runs (design "Executing": the user can
/// keep chatting): one compact docked row above the composer with the
/// review's title, "Working on it…" with progress (static under reduced
/// motion) and its state pill. Nothing in it hides or answers anything: no
/// ✕, no swipe; it opens again by itself for the outcome.
class _ExecutingStrip extends StatelessWidget {
  const _ExecutingStrip({
    required this.entry,
    required this.title,
    required this.pill,
    required this.kindIcon,
  });

  final StarSphereInteraction entry;
  final String title;
  final ({String label, Color fg, Color bg, IconData? icon})? pill;
  final IconData kindIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final style = StarSphereInteractionTheme.of(context);
    final l10n = NexaLocalizations.of(context);
    final reduce = StarSphereMotion.reduce(context);
    final running = l10n.ixExecuting;
    return Material(
      key: Key('ix_executing_strip_${entry.id}'),
      color: starSphereSurfaceColor(context),
      elevation: 8,
      shadowColor: Colors.black.withValues(alpha: 0.25),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(style.surfaceRadius),
        ),
        side: starSphereSurfaceSide(context),
      ),
      clipBehavior: Clip.antiAlias,
      child: Semantics(
        container: true,
        liveRegion: true,
        label: '$title · $running',
        excludeSemantics: true,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 64),
          child: Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 12, 12),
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
                    kindIcon,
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
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          if (reduce)
                            Icon(
                              Icons.hourglass_top_rounded,
                              size: 14,
                              color: scheme.primary,
                            )
                          else
                            const SizedBox.square(
                              dimension: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                              ),
                            ),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(
                              running,
                              key: Key('ix_executing_text_${entry.id}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: scheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                if (pill != null) ...[const SizedBox(width: 8), _Pill(pill!)],
              ],
            ),
          ),
        ),
      ),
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
      curve: Easing.emphasizedDecelerate,
      alignment: Alignment.bottomCenter,
      child: content,
    );
  }
}

/// "Offline — actions come back when you're connected" inside the surface
/// while answers are unavailable (offline, or re-reading after the
/// connection came back): every answer is disabled and nothing is queued.
class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = NexaColors.of(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('ix_surface_offline'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: colors.warningContainer,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Icon(Icons.cloud_off_rounded, size: 16, color: colors.warning),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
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
    final style = StarSphereInteractionTheme.of(context);
    final base = StarSphereSkin.of(context).skeleton;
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

/// Peek of a review that came back through a restore (design "Session
/// recovery & end"): the notice, the review's summary, "Cancel" (when the
/// review accepts a reject or cancel) and "Open review", which opens it in
/// its own detent with Confirm held again. Confirm is never offered here.
class _RestoredReviewPeek extends StatelessWidget {
  const _RestoredReviewPeek({required this.active, required this.entry});

  final StarSphereActiveInteractionController active;
  final StarSphereInteraction entry;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final loc = starSphereInteractionLocale(context);
    final v = entry.view;
    final summary = v.proposal?.summary.pick(loc) ?? '';
    final ix = active.interactions;
    final InteractionAction? cancelAction =
        entry.canAnswer(InteractionAction.reject)
        ? InteractionAction.reject
        : entry.canAnswer(InteractionAction.cancel)
        ? InteractionAction.cancel
        : null;
    return Column(
      key: Key('ix_restored_peek_${v.interactionId}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Container(
            key: const Key('ix_restored_notice'),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: colors.infoContainer,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Row(
              children: [
                Icon(Icons.history_rounded, size: 16, color: colors.info),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    l10n.ixRestoredNotice,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: colors.info,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (summary.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: StarSphereBidiText(
              summary,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        Padding(
          padding: const EdgeInsets.only(top: 12, bottom: 4),
          child: Row(
            children: [
              if (cancelAction != null) ...[
                FilledButton.tonal(
                  key: Key('ix_restored_cancel_${v.interactionId}'),
                  style: FilledButton.styleFrom(
                    backgroundColor: scheme.surfaceContainerHigh,
                    foregroundColor: scheme.onSurface,
                    minimumSize: const Size(64, 48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: entry.answering != null
                      ? null
                      : () => ix.answer(v.interactionId, cancelAction),
                  child: Text(l10n.cancel),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: FilledButton.icon(
                  key: Key('ix_restored_open_${v.interactionId}'),
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: active.expand,
                  icon: const Icon(Icons.open_in_full_rounded, size: 18),
                  label: Text(l10n.ixOpenReview),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
