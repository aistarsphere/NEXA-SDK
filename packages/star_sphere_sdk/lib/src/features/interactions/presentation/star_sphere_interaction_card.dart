import 'dart:async';

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_cards_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_detail_body.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_form.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_proposal_body.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_question_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_receipt_body.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_typed_value.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Opens an `open_url` card action (https only).
typedef StarSphereInteractionUrlOpener = FutureOr<void> Function(Uri url);

/// The user-facing state of an interaction: label, colour and icon, or
/// null while it waits for the user. The one table for the review's state
/// line and for the chip / header pill; [compact] picks the short wording
/// a pill has room for where the two differ.
(String, Color, IconData)? starSphereInteractionStateLabel(
  BuildContext context,
  InteractionView view, {
  bool expiredLocally = false,
  bool compact = false,
}) {
  final l10n = NexaLocalizations.of(context);
  final skin = StarSphereSkin.of(context);
  final muted = skin.muted;
  return switch (view.state) {
    InteractionState.pending ||
    InteractionState.presented ||
    InteractionState.unknown =>
      expiredLocally && view.kind == InteractionKind.proposal
          ? (l10n.ixStateExpired, muted, Icons.timer_off_outlined)
          : null,
    // A spoken approval is the same confirmed state as a tap.
    InteractionState.approved => (
      view.approvedVia == 'voice'
          ? l10n.ixStateApprovedVoice
          : l10n.ixStateApproved,
      skin.ok,
      Icons.check_circle_outline_rounded,
    ),
    InteractionState.executing => (
      l10n.ixStateInProgress,
      skin.info,
      Icons.hourglass_top_rounded,
    ),
    InteractionState.succeeded => (
      l10n.ixStateSucceeded,
      skin.ok,
      Icons.check_circle_rounded,
    ),
    InteractionState.failed => (
      l10n.ixStateFailed,
      skin.error,
      Icons.error_outline_rounded,
    ),
    InteractionState.outcomeUnknown => (
      l10n.ixStateOutcomeUnknown,
      skin.warn,
      Icons.help_outline_rounded,
    ),
    InteractionState.rejected => (
      l10n.ixStateRejected,
      muted,
      Icons.block_rounded,
    ),
    InteractionState.expired => (
      l10n.ixStateExpired,
      muted,
      Icons.timer_off_outlined,
    ),
    InteractionState.cancelled => (
      l10n.ixStateCancelled,
      muted,
      Icons.cancel_outlined,
    ),
    InteractionState.superseded => (
      compact ? l10n.ixRefReplaced : l10n.ixStateSuperseded,
      muted,
      Icons.update_rounded,
    ),
  };
}

/// The soft fill behind a state of [color] (one of the skin's status or
/// muted colours): its own soft token, else a neutral surface2.
Color starSphereStateFill(BuildContext context, Color color) {
  final skin = StarSphereSkin.of(context);
  final soft = color == skin.ok
      ? skin.okSoft
      : color == skin.warn
      ? skin.warnSoft
      : color == skin.error
      ? skin.errorSoft
      : color == skin.info
      ? skin.infoSoft
      : skin.surface2;
  return Color.alphaBlend(soft, Color.alphaBlend(skin.surface, skin.bg));
}

/// The prominent "This review was updated" notice of a revision that
/// replaced one the user had already answered (a stale revision, or an
/// approval that came back superseded). Shared by the voice call UI.
class StarSphereReviewUpdatedNotice extends StatelessWidget {
  const StarSphereReviewUpdatedNotice({super.key});

  // Design "Updated": an info strip with its icon and words.
  @override
  Widget build(BuildContext context) => StarSphereIxNotice(
    text: NexaLocalizations.of(context).ixReviewUpdated,
    tone: InteractionTone.info,
    icon: Icons.refresh_rounded,
  );
}

/// The subtle "review updated · check the new values" line of a revision
/// whose values (summary, lines, totals, form values) changed from the one
/// shown before it, the user's own edit included
/// ([StarSphereInteraction.valuesChanged]). Raised once per revision; the
/// changed values flash once on the soft accent.
class StarSphereValuesChangedNotice extends StatelessWidget {
  const StarSphereValuesChangedNotice({super.key});

  @override
  Widget build(BuildContext context) => StarSphereIxNotice(
    text: NexaLocalizations.of(context).ixValuesChanged,
    tone: InteractionTone.info,
  );
}

/// The soft fill of a state's [color] (one of the skin's status or muted
/// colours): its own soft token, else `--sf2`.
Color _stateSoft(StarSphereSkin skin, Color color) => color == skin.ok
    ? skin.okSoft
    : color == skin.warn
    ? skin.warnSoft
    : color == skin.error
    ? skin.errorSoft
    : color == skin.info
    ? skin.infoSoft
    : skin.surface2;

/// A state chip (approved, in progress, succeeded, failed, …) with the
/// provider's outcome message, if any (design "Status pill": the state's
/// icon and words in its tone on its soft fill).
class StarSphereInteractionStateChip extends StatelessWidget {
  const StarSphereInteractionStateChip({
    required this.view,
    this.expiredLocally = false,
    super.key,
  });

  final InteractionView view;
  final bool expiredLocally;

  @override
  Widget build(BuildContext context) {
    final s = starSphereInteractionStateLabel(
      context,
      view,
      expiredLocally: expiredLocally,
    );
    if (s == null) return const SizedBox.shrink();
    final (label, color, icon) = s;
    final skin = StarSphereSkin.of(context);
    final message = view.outcome?.message(starSphereInteractionLocale(context));
    return Column(
      key: Key('ix_state_${view.interactionId}'),
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          liveRegion: true,
          child: Container(
            constraints: const BoxConstraints(minHeight: 22),
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
            decoration: BoxDecoration(
              color: _stateSoft(skin, color),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 5),
                Flexible(
                  child: Text(
                    label,
                    key: Key('ix_state_label_${view.interactionId}'),
                    style: starSphereIxText(
                      context,
                      12,
                      FontWeight.w700,
                      color,
                      height: 18,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        if (message != null && message.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: StarSphereBidiText(
              message,
              key: Key('ix_outcome_${view.interactionId}'),
              style: starSphereIxText(
                context,
                13.5,
                FontWeight.w500,
                skin.ink,
                height: 20,
              ),
            ),
          ),
      ],
    );
  }
}

/// The voice/tap indicator of a review (handoff §9): "You can also say
/// yes" only when `confirmation.voice` is true and no tap is required;
/// otherwise "Tap Confirm to continue".
///
/// In a call ([inCall]) the line says plainly when a spoken yes does not
/// count (design "Tap-required review"): a lock and "this needs a tap —
/// voice confirmation is off" whenever `confirmation.voice` is false, a tap
/// is required, the review is a later [revision] or [highRisk]. Display
/// only: what may be answered is still the platform's `answerable`.
class StarSphereConfirmHint extends StatelessWidget {
  const StarSphereConfirmHint({
    required this.voiceAllowed,
    required this.requiresTap,
    this.inCall = false,
    this.revision = 1,
    this.highRisk = false,
    super.key,
  });

  final bool voiceAllowed;
  final bool requiresTap;

  /// A live call: say when voice confirmation is off (lock line), and the
  /// call's own "say confirm or no, or tap" otherwise.
  final bool inCall;

  /// The review's revision: a later one always needs a tap.
  final int revision;

  /// `risk: high` always needs a tap.
  final bool highRisk;

  /// Whether a spoken yes may count for this review (never more than the
  /// platform's `confirmation.voice`).
  static bool voiceEligible({
    required bool voiceAllowed,
    required bool requiresTap,
    int revision = 1,
    bool highRisk = false,
  }) => voiceAllowed && !requiresTap && revision <= 1 && !highRisk;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final voice = voiceEligible(
      voiceAllowed: voiceAllowed,
      requiresTap: requiresTap,
      revision: revision,
      highRisk: highRisk,
    );
    final off = inCall && !voice;
    final skin = StarSphereSkin.of(context);
    final color = off ? skin.ink : skin.muted;
    return Row(
      key: Key(
        off
            ? 'ix_hint_voice_off'
            : voice
            ? 'ix_hint_voice'
            : 'ix_hint_tap',
      ),
      children: [
        Icon(
          off
              ? Icons.lock_outline_rounded
              : voice
              ? (inCall
                    ? Icons.mic_none_rounded
                    : Icons.record_voice_over_outlined)
              : Icons.touch_app_outlined,
          size: 16,
          color: color,
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            off
                ? (revision > 1 ? l10n.ixVoiceOffUpdate : l10n.ixVoiceOffTap)
                : voice
                ? (inCall ? l10n.ixSayYesInCall : l10n.ixSayYes)
                : l10n.ixTapToConfirm,
            style: starSphereIxText(
              context,
              12.5,
              off ? FontWeight.w600 : FontWeight.w400,
              color,
              height: 18,
            ),
          ),
        ),
      ],
    );
  }
}

/// One interaction (review, form or cards) of [controller], answered
/// through it. Buttons are disabled while an answer is in flight, after a
/// decision, at expiry and whenever the platform does not accept the
/// action; a stale revision re-renders and is never resubmitted.
class StarSphereInteractionCard extends StatefulWidget {
  const StarSphereInteractionCard({
    required this.controller,
    required this.interactionId,
    this.onOpenUrl,
    this.frameless = false,
    this.cardsMaxItems,
    this.cardsFilter,
    this.showCardsTitle = true,
    this.ordinals = false,
    this.cardsDense = false,
    this.cardsReadOnly = false,
    this.cardsHideActions = false,
    this.cardsViewOnly = false,
    this.cardsLazy = false,
    this.cardsLazyShrinkWrap = false,
    this.cardsHorizontalTiles = false,
    this.stickyActions = false,
    this.collapseReviewLines = false,
    this.onDone,
    this.doneLabel,
    this.inCall = false,
    this.formReadOnly = false,
    this.onEditForm,
    this.cardsFooter,
    super.key,
  });

  /// Cards: a control at the foot of the card, inside its frame (the
  /// inline card's "Show all (n)").
  final Widget? cardsFooter;

  final StarSphereInteractionController controller;
  final String interactionId;
  final StarSphereInteractionUrlOpener? onOpenUrl;

  /// Drawn inside the Active Interaction Surface: no border or fill of its
  /// own (the surface is the container). A high-risk review keeps a
  /// danger band.
  final bool frameless;

  /// Cards: show only the first items (Peek).
  final int? cardsMaxItems;

  /// Cards: show only the items it accepts (the surface's local filter).
  final bool Function(InteractionCardItem item)? cardsFilter;

  /// Cards: show the document title (off when the surface header has it).
  final bool showCardsTitle;

  /// Cards: number the rows (voice: "the second one").
  final bool ordinals;

  /// Cards: Peek rows (no descriptions).
  final bool cardsDense;

  /// Cards: view only, no actions (a voice call).
  final bool cardsReadOnly;

  /// Cards: full rows and tiles without any action button (a read-only
  /// snapshot of a closed or stored interaction).
  final bool cardsHideActions;

  /// Cards: a call's list shown in the chat ("from the call · view only"):
  /// full rows whose actions are one disabled "View" button carrying that
  /// reason, instead of a `select` the platform would refuse with 409.
  final bool cardsViewOnly;

  /// Cards: rows built lazily ([StarSphereCardsView.lazy]); the parent
  /// gives a bounded height. [cardsLazyShrinkWrap]: sized to its rows.
  final bool cardsLazy;
  final bool cardsLazyShrinkWrap;

  /// Cards: every item as a horizontal tile (Peek of a carousel or ≤ 3).
  final bool cardsHorizontalTiles;

  /// Reviews: shown during a live call (the call screen, or the call's
  /// surface over the chat): the confirm hint says when voice confirmation
  /// is off (lock line). Display only.
  final bool inCall;

  /// Reviews: the form is shown read-only with "Edit on the screen" (a
  /// form is never edited by voice; design "Review in a call"). Approve
  /// rules are unchanged.
  final bool formReadOnly;

  /// With [formReadOnly]: opens the review where it can be edited (the
  /// chat's Focus). Null shows only the note.
  final VoidCallback? onEditForm;

  /// Reviews: the content scrolls and the confirmation footer (hint,
  /// expiry, Reject / Confirm) stays pinned at the bottom (design: Sheet /
  /// Focus "sticky Confirm"). Needs a bounded height from the parent.
  final bool stickyActions;

  /// Reviews: lines collapse after 4 with "+ n items" (design "Review
  /// block"; outside Focus). A line changed in this revision always shows.
  final bool collapseReviewLines;

  /// A review that failed or whose outcome is unknown: the user read it
  /// ("Back to conversation" / "Got it"). The surface passes its minimise;
  /// without it (inline, snapshot) no such button shows. Client-only.
  final VoidCallback? onDone;

  /// The label of a failed review's [onDone] button when "Back to
  /// conversation" would be wrong where the card is shown (a call screen:
  /// the button only closes the panel). Null: "Back to conversation".
  final String? doneLabel;

  @override
  State<StarSphereInteractionCard> createState() =>
      _StarSphereInteractionCardState();
}

final Expando<Map<String, Set<String>>> _picks = Expando('star_sphere_picks');

enum _Notice {
  stale,
  notAnswerable,
  failed,
  busy,
  fixFields,
  // Draft 9 (`invoke` / `more`).
  rateLimited,
  notInvokable,
  voiceSession,
  // An accepted `invoke` / `more` whose call succeeded and presented
  // nothing.
  nothingToShow,
}

class _StarSphereInteractionCardState extends State<StarSphereInteractionCard> {
  Timer? _tick;
  _Notice? _notice;
  ({String item, String action})? _retry;

  /// The tool call of an accepted `invoke` / `more` that presented nothing
  /// (the notice on screen says so): when an interaction of that call is
  /// presented after all, the notice goes.
  String? _invokedCall;

  bool _presentedFor(String toolCallId) =>
      _c.interactions.any((i) => i.view.toolCallId == toolCallId);

  /// The review's form has changes not sent yet: Confirm would approve the
  /// old values, so it is unavailable until they are sent (design "Cart").
  bool _formUnsent = false;

  StarSphereInteractionController get _c => widget.controller;

  @override
  void initState() {
    super.initState();
    _c.addListener(_sync);
    _sync();
  }

  @override
  void didUpdateWidget(StarSphereInteractionCard old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_sync);
      widget.controller.addListener(_sync);
    }
    _sync();
  }

  @override
  void dispose() {
    _c.removeListener(_sync);
    _tick?.cancel();
    super.dispose();
  }

  /// Runs the one-second countdown only while an open review has an
  /// expiry.
  void _sync() {
    // No setState: the card is rebuilt by the same notification (or is
    // being built now).
    final invoked = _invokedCall;
    if (invoked != null && _presentedFor(invoked)) {
      _invokedCall = null;
      _notice = null;
    }
    final e = _c.interaction(widget.interactionId);
    final ticking =
        e != null &&
        // Only a review shows a countdown; a list, detail or form rebuilds
        // once at its expiry (the controller notifies).
        e.view.kind == InteractionKind.proposal &&
        e.remaining() != null &&
        !e.view.isTerminal &&
        InteractionLifecycle.rank(e.view.state) <= 1 &&
        !e.isExpired();
    if (ticking && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (!mounted) return;
        setState(() {});
        final now = _c.interaction(widget.interactionId);
        if (now == null || now.isExpired() || now.view.isTerminal) {
          _tick?.cancel();
          _tick = null;
        }
      });
    } else if (!ticking && _tick != null) {
      _tick!.cancel();
      _tick = null;
    }
  }

  void _show(StarSphereAnswerResult r) {
    if (!mounted) return;
    setState(() {
      _invokedCall = null;
      _notice = switch (r.status) {
        StarSphereAnswerStatus.staleRevision => _Notice.stale,
        StarSphereAnswerStatus.notAnswerable => _Notice.notAnswerable,
        StarSphereAnswerStatus.failed => _Notice.failed,
        StarSphereAnswerStatus.assistantBusy => _Notice.busy,
        StarSphereAnswerStatus.invalidValues => _Notice.fixFields,
        StarSphereAnswerStatus.rateLimited => _Notice.rateLimited,
        StarSphereAnswerStatus.notInvokable => _Notice.notInvokable,
        StarSphereAnswerStatus.voiceSession => _Notice.voiceSession,
        _ => null,
      };
    });
  }

  Future<void> _answer(InteractionAction action) async {
    setState(() => _notice = null);
    final r = await _c.answer(widget.interactionId, action);
    _show(r);
  }

  Future<void> _edit(Map<String, Object?> values) async {
    setState(() => _notice = null);
    _show(await _c.edit(widget.interactionId, values));
  }

  Future<void> _select(String item, String action) async {
    setState(() {
      _notice = null;
      _retry = null;
      _sending = item;
      _selectedItem = item;
    });
    final r = await _c.select(
      widget.interactionId,
      itemId: item,
      actionId: action,
    );
    if (r.status == StarSphereAnswerStatus.assistantBusy && mounted) {
      setState(() => _retry = (item: item, action: action));
    }
    _show(r);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) {
        final e = _c.interaction(widget.interactionId);
        if (e == null) return const SizedBox.shrink();
        final view = e.view;
        final body = switch (view.document) {
          final ProposalDocument p => _proposal(context, e, p),
          final CardsDocument d => _cards(context, e, d),
          // Draft 9: drawn only when its token was granted for the session
          // (a stored entry was already filtered for the one that showed
          // it).
          final DetailDocument d
              when _grants(e, InteractionCapabilities.detail) =>
            _detail(context, e, d),
          final FormDocument f when _grants(e, InteractionCapabilities.form2) =>
            _form(context, e, f),
          final ReceiptDocument r
              when _grants(e, InteractionCapabilities.receipt) =>
            _receipt(context, e, r),
          // Draft 10 (`interactions.question/1`); a simulated dev fixture
          // is drawn whatever the session negotiated.
          QuestionDocument()
              when _grants(e, InteractionCapabilities.question) ||
                  _c.isSimulated(e.id) =>
            StarSphereQuestionCard(
              controller: _c,
              interactionId: e.id,
              frameless: widget.frameless,
              inCall: widget.inCall,
            ),
          _ => const SizedBox.shrink(),
        };
        // `interactions.values/1`: typed facts, status chips and original
        // prices are drawn only for a session that negotiated them.
        return StarSphereTypedValuesScope(
          enabled: _grants(e, InteractionCapabilities.values),
          child: body,
        );
      },
    );
  }

  /// Whether [token]'s members are drawn for [e]: granted for this
  /// session, or a stored entry (an earlier session or a call, already
  /// filtered by the platform for the session that showed it).
  bool _grants(StarSphereInteraction e, String token) =>
      e.stored || _c.grants(token);

  /// Runs a Draft 9 answer and shows its refusal inline (never blocking).
  Future<void> _run(
    Future<StarSphereAnswerResult> Function() send, {
    String? item,
  }) async {
    setState(() {
      _notice = null;
      _retry = null;
      _selectedItem = item;
    });
    final r = await send();
    if (!mounted) return;
    _show(r);
    if (r.status == StarSphereAnswerStatus.notAllowed) {
      setState(() => _notice = _Notice.notAnswerable);
    }
    // Accepted, and the call it started is over with nothing presented:
    // say so (the list or detail just stays otherwise). Only the two exact
    // statuses: the set is open, and any other one (or none) may still be
    // followed by the result as an event. Never sent again by itself.
    final invoked = r.ok ? r.invoked : null;
    if (invoked == null ||
        invoked.interactionId != null ||
        _presentedFor(invoked.toolCallId)) {
      return;
    }
    final notice = switch (invoked.status) {
      'succeeded' => _Notice.nothingToShow,
      'failed' => _Notice.failed,
      _ => null,
    };
    if (notice == null) return;
    setState(() {
      _notice = notice;
      _invokedCall = invoked.toolCallId;
    });
  }

  /// The picked items of a multi-selection. Client-only: nothing is sent
  /// until the one submit control. Kept per controller and interaction
  /// rather than in this widget's state, because the surface mounts the
  /// card again when it moves between Peek (docked) and Sheet (overlay).
  Set<String> get _picked =>
      (_picks[_c] ??= {}).putIfAbsent(widget.interactionId, () => {});

  void _openUrl(Uri uri) {
    final opener = widget.onOpenUrl;
    if (opener == null || uri.scheme != 'https') return;
    final r = opener(uri);
    if (r is Future<void>) unawaited(r);
  }

  /// "Expired": the quiet note of a list, detail or form past its time
  /// (design "Expired": a clock and the words in `--mut`).
  Widget _expiredNote(BuildContext context, String id, {bool list = false}) {
    final l10n = NexaLocalizations.of(context);
    return Padding(
      key: Key('ix_expired_$id'),
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: StarSphereIxQuietNote(
        text: list ? l10n.ixListExpired : l10n.ixStateExpired,
      ),
    );
  }

  /// "Offline": actions stay, disabled; a quiet note with the wifi icon
  /// says why (the surface has its own; this is the card in the chat).
  Widget? _offlineNote(BuildContext context, StarSphereInteraction e) {
    if (widget.frameless ||
        _c.answersAvailable ||
        e.view.isTerminal ||
        e.closedLocally ||
        e.stored) {
      return null;
    }
    return Padding(
      key: Key('ix_offline_${e.id}'),
      padding: const EdgeInsets.only(top: 10),
      child: StarSphereIxQuietNote(
        icon: Icons.wifi_off_rounded,
        text: NexaLocalizations.of(context).ixOffline,
      ),
    );
  }

  /// A list, detail or form that is closed for answers: superseded,
  /// cancelled, expired (the platform's state, or the device clock ahead
  /// of its event), or ended with its session.
  static bool _closed(StarSphereInteraction e) =>
      e.view.isTerminal || e.closedLocally || _expired(e);

  /// Expired by the platform, or past its time on the device clock while
  /// still unanswered (an answered one is a record: it does not expire).
  static bool _expired(StarSphereInteraction e) =>
      e.view.state == InteractionState.expired ||
      (!e.view.isTerminal &&
          !(e.view.outcome?.isRecorded ?? false) &&
          e.isExpired());

  Widget _frame(
    BuildContext context, {
    required InteractionView view,
    required List<Widget> children,
    bool greyed = false,
    bool fill = false,
  }) {
    final style = StarSphereInteractionTheme.of(context);
    if (widget.frameless) {
      final body = Column(
        key: Key('ix_card_${view.interactionId}'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        children: children,
      );
      return Semantics(
        container: true,
        child: greyed
            ? Opacity(
                key: Key('ix_greyed_${view.interactionId}'),
                opacity: 0.5,
                child: body,
              )
            : body,
      );
    }
    // Design "Card": the skin's surface (Glass: the gradient pane, rim and
    // blur), radius 20, padding 16. High risk is said by its strip and the
    // amount on Confirm, never by an outline alone.
    final radius = BorderRadius.circular(style.borderRadius);
    final card = StarSphereSkinSurface(
      key: Key('ix_card_${view.interactionId}'),
      radius: radius,
      color: style.cardColor,
      border: style.borderColor == null,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: radius,
          border: style.borderColor == null
              ? null
              : Border.all(color: style.borderColor!),
        ),
        child: Material(
          type: MaterialType.transparency,
          child: Padding(
            padding: style.padding,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: children,
            ),
          ),
        ),
      ),
    );
    if (!greyed) return Semantics(container: true, child: card);
    return Semantics(
      container: true,
      child: Opacity(
        key: Key('ix_greyed_${view.interactionId}'),
        opacity: 0.5,
        child: card,
      ),
    );
  }

  Widget? _noticeLine(BuildContext context, StarSphereInteraction e) {
    final l10n = NexaLocalizations.of(context);
    final text = e.awaitingOutcome
        ? l10n.ixChecking
        : switch (_notice) {
            // The updated-review notice already says it.
            _Notice.stale =>
              e.reviewUpdated || e.valuesChanged ? null : l10n.ixStale,
            _Notice.notAnswerable => l10n.ixNotAnswerable,
            _Notice.failed => l10n.ixSendFailed,
            _Notice.busy => l10n.ixBusyRetry,
            _Notice.fixFields => l10n.ixFixFields,
            _Notice.rateLimited => l10n.ixRateLimited,
            _Notice.notInvokable => l10n.duiDisabled,
            _Notice.voiceSession => l10n.audioBusyInCall,
            _Notice.nothingToShow => l10n.ixInvokeNothing,
            null => null,
          };
    if (text == null) return null;
    final retry = _retry;
    final skin = StarSphereSkin.of(context);
    final textKey = Key('ix_notice_${e.id}');
    // A quiet note (busy, nothing to show) stays a plain `--mut` line.
    if (!e.awaitingOutcome &&
        (_notice == _Notice.busy || _notice == _Notice.nothingToShow)) {
      return Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Row(
          children: [
            Icon(Icons.info_outline_rounded, size: 16, color: skin.muted),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                key: textKey,
                style: starSphereIxText(
                  context,
                  13,
                  FontWeight.w400,
                  skin.muted,
                  height: 19,
                ),
              ),
            ),
            if (_notice == _Notice.busy && retry != null)
              TextButton(
                key: Key('ix_retry_${e.id}'),
                style: starSphereIxTextActionStyle(context),
                onPressed: e.answering == null && _c.answersAvailable
                    ? () => _select(retry.item, retry.action)
                    : null,
                child: Text(l10n.ixRetry),
              ),
          ],
        ),
      );
    }
    // Design "Failed": an error strip; "Rate limited" and "Checking…"
    // (the outcome is being checked) a warning strip with a clock.
    final warn = e.awaitingOutcome || _notice == _Notice.rateLimited;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: _Strip(
        tone: warn ? InteractionTone.warning : InteractionTone.negative,
        icon: warn ? Icons.schedule_rounded : Icons.warning_amber_rounded,
        text: text,
        textKey: textKey,
      ),
    );
  }

  Widget _proposal(
    BuildContext context,
    StarSphereInteraction e,
    ProposalDocument p,
  ) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final style = StarSphereInteractionTheme.of(context);
    final loc = starSphereInteractionLocale(context);
    final view = e.view;
    final open =
        InteractionLifecycle.rank(view.state) <= 1 &&
        !view.isTerminal &&
        !e.closedLocally;
    final expired = e.isExpired();
    final high = p.risk == InteractionRisk.high;
    final requiresTap = view.requiresTap || p.requiresTap;
    final left = e.remaining();
    final form = p.form;
    final notice = _noticeLine(context, e);
    final online = _c.answersAvailable;
    final canApprove =
        online &&
        e.canAnswer(InteractionAction.approve) &&
        !(_formUnsent && form != null && !widget.formReadOnly);
    final canReject = online && e.canAnswer(InteractionAction.reject);
    // The Confirm hold, made visible (design "Arming": `--ac` at 50 %
    // growing across the disabled Confirm); enabling stays with canAnswer
    // and the controller's timer.
    final armedAt = e.confirmArmedAt;
    final arming =
        armedAt != null &&
        open &&
        !expired &&
        e.answering == null &&
        e.isArming() &&
        view.accepts(InteractionAction.approve);
    Widget armingFill(Widget button) => arming
        ? StarSphereArmingFill(
            key: Key('ix_arming_${view.interactionId}'),
            armedAt: armedAt,
            from: e.confirmArmStartedAt,
            color: skin.accent.withValues(alpha: 0.5),
            track: skin.surface2,
            child: button,
          )
        : button;
    // Approved / executing: a real action runs; the buttons give way to a
    // progress row.
    final rejectText = p.rejectLabel?.pick(loc) ?? l10n.ixReject;
    final baseConfirm = p.confirmLabel?.pick(loc) ?? l10n.ixConfirm;
    // High risk: the amount is on the button ("Confirm · 186,000 IQD").
    final pinnedIndex = StarSphereProposalBody.pinnedTotalIndex(p);
    final confirmText = high && pinnedIndex != null
        ? '$baseConfirm · \u2066${starSphereMoneyLabel(p.totals[pinnedIndex].amount, arabicIndicDigits: style.arabicIndicDigits)}\u2069'
        : baseConfirm;
    final running =
        !e.closedLocally &&
        (view.state == InteractionState.approved ||
            view.state == InteractionState.executing);
    final failed = view.state == InteractionState.failed;
    final unknown = view.state == InteractionState.outcomeUnknown;
    final outcomeText = view.outcome?.message(loc);
    final hasOutcomeText = outcomeText != null && outcomeText.isNotEmpty;
    // The state line (label + the provider's message) of a closed review.
    final stateLine =
        (!open || expired) && !(running && widget.frameless) && !unknown;
    final live = open && !expired;
    // In a sheet the total is pinned with the footer (design "Full
    // review"); in the chat it closes the totals block.
    final pinTotal = widget.stickyActions && live && pinnedIndex != null;
    final body = <Widget>[
      if (stateLine)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: StarSphereInteractionStateChip(
            view: view,
            expiredLocally: expired,
          ),
        ),
      // Only when the state line did not already say it failed.
      if (failed && !hasOutcomeText && !stateLine)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _Strip(
            tone: InteractionTone.negative,
            icon: Icons.warning_amber_rounded,
            text: l10n.ixFailedGeneric,
            textKey: Key('ix_failed_generic_${view.interactionId}'),
          ),
        ),
      if (unknown)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: _unknownCard(context, view, outcomeText),
        ),
      if (e.reviewUpdated && live)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: StarSphereReviewUpdatedNotice(
            key: Key('ix_review_updated_${view.interactionId}'),
          ),
        )
      else if (e.valuesChanged && live)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: StarSphereValuesChangedNotice(
            key: Key('ix_values_changed_${view.interactionId}'),
          ),
        ),
      StarSphereProposalBody(
        document: p,
        showTitle: !widget.frameless,
        // Design "Review" header: the revision only from the second one.
        headerTrailing: view.revision > 1
            ? StarSpherePill(
                label: starSphereDigits(
                  context,
                  l10n.ixRefRevision(view.revision),
                ),
                fill: skin.surface2,
                ink: skin.muted,
              )
            : null,
        changed: e.valuesChanged && live ? e.changedValues : const {},
        flashToken: '${view.interactionId}:${view.revision}',
        // Design: a long order shows 2 lines in the chat, 4 in a sheet.
        collapseLinesAfter: widget.collapseReviewLines
            ? (widget.frameless
                  ? StarSphereProposalBody.linesBeforeCollapse
                  : StarSphereProposalBody.linesBeforeCollapseInline)
            : null,
        pinTotal: pinTotal,
      ),
      if (form != null && live && widget.formReadOnly) ...[
        const SizedBox(height: 12),
        // Design "Forms · in a call": the values as label / value rows,
        // never edited here; nothing can be sent from them.
        IgnorePointer(
          child: StarSphereInteractionForm(
            key: ValueKey('ix_form_ro_${view.interactionId}'),
            form: form,
            initialValues: e.lastValues,
            enabled: false,
            readOnlySummary: true,
            revisionKey: '${view.revision}:${view.payloadVersion}',
          ),
        ),
        const SizedBox(height: 10),
        _FormEditOnScreen(
          key: Key('ix_form_edit_on_screen_${view.interactionId}'),
          interactionId: view.interactionId,
          onEdit: widget.onEditForm,
        ),
      ] else if (form != null && live) ...[
        const SizedBox(height: 12),
        StarSphereInteractionForm(
          key: ValueKey('ix_form_${view.interactionId}'),
          form: form,
          initialValues: e.lastValues,
          issues: e.issues,
          fieldErrors: p.fieldErrors,
          enabled: online && e.canAnswer(InteractionAction.edit),
          busy: e.answering == InteractionAction.edit,
          onSubmit: view.answerable.contains(InteractionAction.edit)
              ? _edit
              : null,
          revisionKey: '${view.revision}:${view.payloadVersion}',
          onUnsentChanged: (v) {
            if (mounted) setState(() => _formUnsent = v);
          },
        ),
      ],
      ?notice,
      if (open) ?_offlineNote(context, e),
    ];
    final muted = starSphereIxText(
      context,
      12.5,
      FontWeight.w400,
      skin.muted,
      height: 18,
    );
    final footer = <Widget>[
      if (pinTotal)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: StarSpherePinnedTotal(
            document: p,
            changed:
                e.valuesChanged &&
                e.changedValues.contains('total:$pinnedIndex'),
            flashToken: '${view.interactionId}:${view.revision}',
          ),
        ),
      if (live && _formUnsent && form != null && !widget.formReadOnly)
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Text(
            l10n.ixSendChangesFirst,
            key: Key('ix_unsent_${view.interactionId}'),
            style: muted.copyWith(color: skin.warn),
          ),
        ),
      if (live) ...[
        const SizedBox(height: 10),
        StarSphereConfirmHint(
          voiceAllowed: view.confirmation?.voice ?? false,
          requiresTap: requiresTap,
          inCall: widget.inCall,
          revision: view.revision,
          highRisk: high,
        ),
        if (left != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Semantics(
              label: l10n.ixExpiresIn(_mmss(left)),
              excludeSemantics: true,
              child: LayoutBuilder(
                builder: (context, box) {
                  // Under a minute: warning tone (design "Expiring").
                  final soon = left < const Duration(minutes: 1);
                  final tone = soon ? skin.warn : skin.muted;
                  final style = muted.copyWith(
                    color: tone,
                    fontWeight: soon ? FontWeight.w600 : null,
                  );
                  // "Expires in 14:56" when the row has the room; the time
                  // alone otherwise (it is never cut). The time stays an
                  // LTR isolate in the host's digits.
                  final words = l10n.ixExpiresIn(
                    '\u2066${starSphereDigits(context, _mmss(left))}\u2069',
                  );
                  final painter = TextPainter(
                    text: TextSpan(text: words, style: style),
                    textDirection: Directionality.of(context),
                    textScaler: MediaQuery.textScalerOf(context),
                    maxLines: 1,
                  )..layout();
                  final fits = painter.width + 16 + 6 <= box.maxWidth;
                  painter.dispose();
                  return Row(
                    key: Key('ix_countdown_${view.interactionId}'),
                    children: [
                      Icon(
                        Icons.timer_outlined,
                        key: soon
                            ? Key('ix_countdown_soon_${view.interactionId}')
                            : null,
                        size: 16,
                        color: tone,
                      ),
                      const SizedBox(width: 6),
                      if (fits)
                        Flexible(
                          child: Text(
                            words,
                            key: Key(
                              'ix_countdown_words_${view.interactionId}',
                            ),
                            style: style,
                            maxLines: 1,
                            softWrap: false,
                          ),
                        )
                      else
                        StarSphereNumberText(_mmss(left), style: style),
                    ],
                  );
                },
              ),
            ),
          ),
      ],
      if (running) ...[const SizedBox(height: 12), _runningRow(context, view)],
      if ((failed || unknown) && widget.onDone != null) ...[
        const SizedBox(height: 12),
        if (failed)
          FilledButton(
            key: Key('ix_back_${view.interactionId}'),
            style: starSphereIxSecondaryStyle(context).copyWith(
              minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
            ),
            onPressed: widget.onDone,
            child: Text(widget.doneLabel ?? l10n.ixBackToChat),
          )
        else
          // Design "Outcome unknown": "Got it" in the warning tone.
          FilledButton(
            key: Key('ix_ack_${view.interactionId}'),
            style: starSphereIxSecondaryStyle(context).copyWith(
              minimumSize: const WidgetStatePropertyAll(Size.fromHeight(52)),
              backgroundColor: WidgetStatePropertyAll(skin.warnSoft),
              foregroundColor: WidgetStatePropertyAll(skin.warn),
            ),
            onPressed: widget.onDone,
            child: Text(l10n.ixUnknownAcknowledge),
          ),
      ],
      if (open) ...[
        // Design: "the button turns on in a moment" while a high-risk
        // Confirm arms.
        if (arming && high)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              l10n.ixConfirmArmingNote,
              key: Key('ix_arming_note_${view.interactionId}'),
              textAlign: TextAlign.center,
              style: muted,
            ),
          ),
        const SizedBox(height: 10),
        // Design "Review" footer, in the chat and in a sheet: a wide
        // primary Confirm first, then the secondary Reject. While it arms,
        // Confirm is `--sf2` with the accent growing across it; then one
        // tap. Answering: a spinner in the tapped button, the other one
        // waits.
        _confirmRow(
          context,
          rejectText: rejectText,
          children: [
            Expanded(
              child: armingFill(
                FilledButton(
                  key: Key('ix_confirm_${view.interactionId}'),
                  // While it arms, the track and its fill are drawn under
                  // the label (the button itself stays clear).
                  style: arming
                      ? starSphereIxPrimaryStyle(context).merge(
                          const ButtonStyle(
                            backgroundColor: WidgetStatePropertyAll(
                              Color(0x00000000),
                            ),
                          ),
                        )
                      : starSphereIxPrimaryStyle(context),
                  onPressed: canApprove
                      ? () => _answer(InteractionAction.approve)
                      : null,
                  child: _busyLabel(
                    e.answering == InteractionAction.approve,
                    StarSphereBidiText(
                      confirmText,
                      maxLines: 2,
                      textAlign: TextAlign.center,
                    ),
                    confirmText,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            FilledButton(
              key: Key('ix_reject_${view.interactionId}'),
              style: starSphereIxSecondaryStyle(context),
              onPressed: canReject
                  ? () => _answer(InteractionAction.reject)
                  : null,
              child: _busyLabel(
                e.answering == InteractionAction.reject,
                StarSphereBidiText(rejectText),
                rejectText,
              ),
            ),
          ],
        ),
      ],
    ];
    // In the surface the review scrolls inside its bound also when it has
    // no actions left (ended, held for its outcome, leaving): a long one
    // is clipped by its own scroll, never laid out past the surface.
    if (!widget.stickyActions) {
      return _frame(context, view: view, children: [...body, ...footer]);
    }
    // The footer keeps its own height below the scrolling content. Where
    // even the footer does not fit (very large text in a short space, e.g.
    // above the call controls), it scrolls too: its buttons are reached,
    // never cut.
    // Given a fixed height (the full-viewport layer), the content takes all
    // of it above the footer: the footer sits at the lower edge.
    return LayoutBuilder(
      builder: (context, box) => _frame(
        context,
        view: view,
        fill: box.maxHeight.isFinite && box.minHeight >= box.maxHeight,
        children: [
          Flexible(
            fit: box.maxHeight.isFinite && box.minHeight >= box.maxHeight
                ? FlexFit.tight
                : FlexFit.loose,
            child: SingleChildScrollView(
              key: Key('ix_review_scroll_${view.interactionId}'),
              padding: const EdgeInsets.only(bottom: 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: body,
              ),
            ),
          ),
          if (footer.isNotEmpty)
            // Design "Sticky footer": a `--ln` divider, then the pinned
            // total, the note and the buttons.
            DecoratedBox(
              key: Key('ix_sticky_footer_${view.interactionId}'),
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: skin.line)),
              ),
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxHeight: box.maxHeight.isFinite
                      ? box.maxHeight
                      : double.infinity,
                ),
                child: SingleChildScrollView(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    mainAxisSize: MainAxisSize.min,
                    children: footer,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _cards(
    BuildContext context,
    StarSphereInteraction e,
    CardsDocument d,
  ) {
    final view = e.view;
    final l10n = NexaLocalizations.of(context);
    // Draft 9 (`interactions.cards/2`): selection, pages, `invoke`, expiry.
    final cards2 = _grants(e, InteractionCapabilities.cards2);
    final expired = cards2 && _expired(e);
    final greyed =
        view.state == InteractionState.superseded ||
        view.state == InteractionState.cancelled ||
        expired ||
        e.closedLocally;
    final notice = _noticeLine(context, e);
    final opener = widget.onOpenUrl;
    final recorded = view.outcome?.selected;
    // Controls exist only where they can be used: not on a closed list,
    // not in a read-only place (a call, a snapshot), and each only when
    // its action is in `answerable`.
    final controls =
        cards2 &&
        !greyed &&
        !view.isTerminal &&
        recorded == null &&
        !widget.cardsReadOnly &&
        !widget.cardsHideActions &&
        !widget.cardsViewOnly;
    bool may(InteractionAction a) => view.answerable.contains(a);
    final online = _c.answersAvailable;
    final selection = d.selection;
    final multi = controls && d.isMultiSelect && may(InteractionAction.select);
    final ids = {for (final i in d.items) i.id};
    _picked.removeWhere((id) => !ids.contains(id));
    final max = selection?.maxSelected;
    final limited = e.isRateLimited();
    final busy = e.busy;
    final page = cards2 ? d.page : null;
    // A failed choice is said under its own row (design "Select failed");
    // "Checking…" is about the list.
    final rowItem = _selectedItem;
    final rowNotice = notice != null && rowItem != null && !e.awaitingOutcome
        ? (itemId: rowItem, notice: notice)
        : null;
    // A list (built as it scrolls) or a grid (scrolling inside): the
    // selection bar stays pinned under them.
    final lazy =
        widget.cardsLazy && d.layout != InteractionCardsLayout.carousel;
    final pager = page != null && !widget.cardsHideActions
        ? _pager(
            context,
            e,
            d,
            page,
            more: controls && page.hasNext && may(InteractionAction.more),
          )
        : null;
    // Held after a 429: the reason stays until the controls come back.
    final held = controls && limited && _notice != _Notice.rateLimited
        // Design "Rate limited": a warning strip with a clock.
        ? Padding(
            padding: const EdgeInsets.only(top: 10),
            child: _Strip(
              tone: InteractionTone.warning,
              icon: Icons.schedule_rounded,
              text: l10n.ixRateLimited,
              textKey: Key('ix_rate_limited_${e.id}'),
            ),
          )
        : null;
    final tail = pager == null && held == null
        ? null
        : Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [?pager, ?held],
          );
    final cardsView = StarSphereCardsView(
      document: d,
      trailing: tail,
      maxItems: widget.cardsMaxItems,
      itemFilter: widget.cardsFilter,
      showTitle: widget.showCardsTitle,
      ordinals: widget.ordinals,
      dense: widget.cardsDense,
      readOnly: widget.cardsReadOnly,
      hideActions: widget.cardsHideActions,
      lazy: lazy,
      lazyShrinkWrap: widget.cardsLazyShrinkWrap,
      horizontalTiles: widget.cardsHorizontalTiles,
      itemNotice: rowNotice,
      viewOnlyLabel: widget.cardsViewOnly
          ? NexaLocalizations.of(context).ixViewOnlyAction
          : null,
      viewOnlyReason: widget.cardsViewOnly
          ? NexaLocalizations.of(context).ixFromCallViewOnly
          : null,
      selected: recorded,
      selectEnabled:
          !greyed &&
          _c.answersAvailable &&
          e.canAnswer(InteractionAction.select),
      sendingItemId: e.answering == InteractionAction.select ? _sending : null,
      onSelect: (item, action) => unawaited(_select(item.id, action.id)),
      onOpenUrl: greyed || opener == null
          ? null
          : (uri) {
              if (uri.scheme != 'https') return;
              final r = opener(uri);
              if (r is Future<void>) unawaited(r);
            },
      // A multi-selection is never reduced to a single choice (contract
      // §15.2); with `cards/2` a `select` that is not answerable has no
      // button. Without it the Draft 8 buttons are unchanged.
      // (A stored list keeps the Draft 8 look: its snapshot has no
      // `answerable` to decide by.)
      showSelect: d.isMultiSelect
          ? false
          : e.stored || !cards2 || (may(InteractionAction.select) && !greyed),
      onInvoke: controls && may(InteractionAction.invoke)
          ? (item, action) => unawaited(
              _run(
                () => _c.invoke(
                  widget.interactionId,
                  itemId: item.id,
                  actionId: action.id,
                ),
                item: item.id,
              ),
            )
          : null,
      invokeEnabled: online && e.canAnswer(InteractionAction.invoke),
      invokeBusy:
          busy != null &&
              busy.action == InteractionAction.invoke &&
              busy.itemId != null &&
              busy.actionId != null
          ? (itemId: busy.itemId!, actionId: busy.actionId!)
          : null,
      invokeDisabledReason: limited ? l10n.ixRateLimited : null,
      picked: multi ? _picked : null,
      onTogglePick: (item) => setState(() {
        if (!_picked.remove(item.id)) _picked.add(item.id);
      }),
      pickEnabled: online && e.canAnswer(InteractionAction.select),
      canPickMore: max == null || _picked.length < max,
    );
    // The selection bar stays with the list's frame (pinned under a long
    // list's scrolling rows); the pager is the list's last entry.
    final bar = multi && selection != null
        ? _selectionBar(context, e, d, selection)
        : null;
    final peekScroll =
        lazy && widget.cardsLazyShrinkWrap && (bar != null || tail != null);
    return _frame(
      context,
      view: view,
      greyed: greyed,
      children: [
        if (view.state == InteractionState.superseded)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StarSphereInteractionStateChip(view: view),
          ),
        if (lazy && !widget.cardsLazyShrinkWrap) ...[
          Flexible(child: cardsView),
          // Never taller than a share of the screen: at a large text size
          // it scrolls inside instead of pushing the rows out.
          if (bar != null)
            ConstrainedBox(
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * 0.3,
              ),
              child: SingleChildScrollView(child: bar),
            ),
        ]
        // Peek of a long list (bounded, its rows not scrolling): with the
        // selection bar or the pager under them, rows and controls scroll
        // together in the space there is, as a short list's do.
        else if (peekScroll)
          Flexible(
            child: SingleChildScrollView(
              key: Key('ix_peek_scroll_${e.id}'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [cardsView, ?bar],
              ),
            ),
          )
        else ...[
          cardsView,
          ?bar,
        ],
        // Design "Expired": the content dims, loses its actions, and a
        // quiet note says why.
        if (expired) _expiredNote(context, e.id, list: true),
        if (rowNotice == null) ?notice,
        if (controls) ?_offlineNote(context, e),
        if (widget.cardsFooter != null) ...[
          const SizedBox(height: 8),
          widget.cardsFooter!,
        ],
      ],
    );
  }

  /// A multi-selection's count and its one submit control. Nothing is sent
  /// before the tap, and the tap sends one `select` with every picked id.
  Widget _selectionBar(
    BuildContext context,
    StarSphereInteraction e,
    CardsDocument d,
    InteractionCardsSelection selection,
  ) {
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final picked = [
      for (final i in d.items)
        if (_picked.contains(i.id)) i,
    ];
    final n = picked.length;
    final min = selection.minSelected ?? 1;
    final max = selection.maxSelected;
    String digits(int v) => starSphereDigits(context, '$v');
    final count = max == null
        ? l10n.ixSelectedCount(digits(n))
        : l10n.ixSelectedCountOf(digits(n), digits(max));
    final sending =
        e.answering == InteractionAction.select && e.busy?.itemIds != null;
    final name = selection.submitLabel?.pick(loc) ?? l10n.ixSubmitSelection;
    // Every item of a multi-selection carries the same select action.
    final actionId = picked
        .expand((i) => i.actions)
        .where((a) => a.kind == InteractionCardActionKind.select)
        .firstOrNull
        ?.id;
    final ready =
        actionId != null &&
        selection.allows(n) &&
        _c.answersAvailable &&
        e.canAnswer(InteractionAction.select);
    // Design "Selection bar": the count at the start, the one submit
    // control ("Send selection (n)") at the end, on the footer's divider.
    // No running total: the SDK never adds prices up.
    return Padding(
      key: Key('ix_selection_${e.id}'),
      padding: const EdgeInsets.only(top: 10),
      child: StarSphereIxSelectionBar(
        padding: const EdgeInsetsDirectional.only(top: 12),
        count: count,
        countKey: Key('ix_selection_count_${e.id}'),
        hint: n < min ? l10n.ixSelectAtLeast(digits(min)) : null,
        hintKey: Key('ix_selection_min_${e.id}'),
        submit: FilledButton(
          key: Key('ix_selection_submit_${e.id}'),
          style: starSphereIxPrimaryStyle(context),
          onPressed: ready
              ? () => unawaited(
                  _run(
                    () => _c.selectMany(
                      widget.interactionId,
                      itemIds: [for (final i in picked) i.id],
                      actionId: actionId,
                    ),
                  ),
                )
              : null,
          child: _busyLabel(
            sending,
            StarSphereBidiText(
              n == 0 ? name : l10n.ixSubmitWithCount(name, digits(n)),
            ),
            name,
          ),
        ),
      ),
    );
  }

  /// A paged list's total and its "more" control (`page`): the platform
  /// runs the provider's next read; nothing but the action is sent.
  Widget _pager(
    BuildContext context,
    StarSphereInteraction e,
    CardsDocument d,
    InteractionCardsPage page, {
    required bool more,
  }) {
    final l10n = NexaLocalizations.of(context);
    final loc = starSphereInteractionLocale(context);
    final total = page.total;
    final name = page.label?.pick(loc) ?? l10n.ixShowMore;
    final busy = e.isBusy(InteractionAction.more);
    final on = _c.answersAvailable && e.canAnswer(InteractionAction.more);
    final button = FilledButton.tonal(
      key: Key('ix_page_more_${e.id}'),
      style: starSphereSecondaryPillStyle(
        context,
      ).copyWith(minimumSize: const WidgetStatePropertyAll(Size(64, 44))),
      onPressed: on
          ? () => unawaited(_run(() => _c.more(widget.interactionId)))
          : null,
      child: _busyLabel(busy, StarSphereBidiText(name), name),
    );
    final reason = e.isRateLimited() ? l10n.ixRateLimited : null;
    if (total == null && !more) return const SizedBox.shrink();
    return Padding(
      key: Key('ix_page_${e.id}'),
      padding: const EdgeInsets.only(top: 10),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          if (total != null)
            Text(
              l10n.ixShownOfTotal(
                starSphereDigits(context, '${d.items.length}'),
                starSphereDigits(context, '$total'),
              ),
              key: Key('ix_page_total_${e.id}'),
              style: starSphereIxText(
                context,
                12.5,
                FontWeight.w400,
                StarSphereSkin.of(context).muted,
              ),
            ),
          if (more)
            reason == null || on || busy
                ? button
                : Tooltip(
                    message: reason,
                    child: Semantics(hint: reason, child: button),
                  ),
        ],
      ),
    );
  }

  // --------------------------------------------------------- Draft 9 kinds

  /// A `detail` (`interactions.detail/1`): display, plus its actions while
  /// it is open and each is in `answerable`.
  Widget _detail(
    BuildContext context,
    StarSphereInteraction e,
    DetailDocument d,
  ) {
    final view = e.view;
    final l10n = NexaLocalizations.of(context);
    final expired = _expired(e);
    final greyed = _closed(e);
    final recorded = view.outcome?.selected;
    final controls =
        !greyed &&
        recorded == null &&
        !widget.cardsReadOnly &&
        !widget.cardsHideActions &&
        !widget.cardsViewOnly;
    bool may(InteractionAction a) => controls && view.answerable.contains(a);
    final online = _c.answersAvailable;
    final busy = e.busy;
    final notice = _noticeLine(context, e);
    return _frame(
      context,
      view: view,
      greyed: greyed,
      children: [
        if (expired)
          _expiredNote(context, e.id)
        else if (view.isTerminal)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StarSphereInteractionStateChip(view: view),
          ),
        _pinned(
          StarSphereDetailBody(
            pinFooter: widget.stickyActions,
            document: d,
            showTitle: widget.showCardsTitle,
            chosenActionId: recorded?.actionId,
            onSelect: may(InteractionAction.select)
                ? (a) => unawaited(
                    _run(
                      () =>
                          _c.selectAction(widget.interactionId, actionId: a.id),
                    ),
                  )
                : null,
            selectEnabled: online && e.canAnswer(InteractionAction.select),
            busyActionId: busy != null && busy.itemId == null
                ? busy.actionId
                : null,
            // `invoke` belongs to `interactions.cards/2`.
            onInvoke:
                may(InteractionAction.invoke) &&
                    _grants(e, InteractionCapabilities.cards2)
                ? (a) => unawaited(
                    _run(() => _c.invoke(widget.interactionId, actionId: a.id)),
                  )
                : null,
            invokeEnabled: online && e.canAnswer(InteractionAction.invoke),
            invokeDisabledReason: e.isRateLimited() ? l10n.ixRateLimited : null,
            onOpenUrl: greyed || widget.onOpenUrl == null ? null : _openUrl,
          ),
        ),
        ?notice,
      ],
    );
  }

  /// A standalone `form` (`interactions.form/2`): submit and cancel. It is
  /// never a review: nothing arms, nothing is approved. Once submitted it
  /// shows what was sent, without controls.
  Widget _form(BuildContext context, StarSphereInteraction e, FormDocument f) {
    final view = e.view;
    final l10n = NexaLocalizations.of(context);
    final expired = _expired(e);
    final greyed = _closed(e);
    final submitted = view.outcome?.submitted;
    final controls =
        !greyed &&
        submitted == null &&
        !widget.cardsReadOnly &&
        !widget.cardsHideActions &&
        !widget.cardsViewOnly;
    final canSubmit =
        controls && view.answerable.contains(InteractionAction.submit);
    final canCancel =
        controls && view.answerable.contains(InteractionAction.cancel);
    final online = _c.answersAvailable;
    final sent = submitted?.values;
    final notice = _noticeLine(context, e);
    final form = StarSphereInteractionForm(
      // Remounted when the submission is recorded: it then shows what
      // was sent.
      key: ValueKey('ix_form2_${view.interactionId}_${submitted != null}'),
      form: f,
      initialValues: sent != null && sent.isNotEmpty ? sent : e.lastValues,
      issues: e.issues,
      enabled: canSubmit && online && e.canAnswer(InteractionAction.submit),
      busy: e.answering == InteractionAction.submit,
      onSubmit: canSubmit
          ? (values) => unawaited(
              _run(() => _c.submitForm(widget.interactionId, values)),
            )
          : null,
      submitFallbackLabel: l10n.send,
      submitIcon: Icons.send_rounded,
      submitPrimary: true,
      pinFooter: widget.stickyActions,
      secondary: canCancel
          ? TextButton(
              key: Key('ix_form_cancel_${e.id}'),
              // Design "Sticky footer": the secondary pill.
              style: starSphereIxSecondaryStyle(context),
              onPressed: online && e.canAnswer(InteractionAction.cancel)
                  ? () => unawaited(_run(() => _c.cancel(widget.interactionId)))
                  : null,
              child: Text(l10n.cancel),
            )
          : null,
    );
    return _frame(
      context,
      view: view,
      greyed: greyed,
      children: [
        if (expired)
          _expiredNote(context, e.id)
        else if (view.isTerminal)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: StarSphereInteractionStateChip(view: view),
          ),
        if (submitted != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Semantics(
              liveRegion: true,
              child: Row(
                key: Key('ix_form_sent_${e.id}'),
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.check_rounded,
                    size: 18,
                    color: StarSphereSkin.of(context).ok,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      l10n.ixSent,
                      style: starSphereIxText(
                        context,
                        14,
                        FontWeight.w700,
                        StarSphereSkin.of(context).ok,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        // Display only (a call, a recorded or closed form): no field takes
        // input.
        if (canSubmit || canCancel)
          _pinned(form)
        else
          _pinned(IgnorePointer(child: form)),
        ?notice,
      ],
    );
  }

  /// A `receipt` (`interactions.receipt/1`): history. No answer control,
  /// never greyed, never closed by a session end or a newer interaction.
  Widget _receipt(
    BuildContext context,
    StarSphereInteraction e,
    ReceiptDocument r,
  ) => _frame(
    context,
    view: e.view,
    children: [
      StarSphereReceiptBody(
        document: r,
        onOpenUrl: widget.onOpenUrl == null ? null : _openUrl,
        // Design: in the chat a long receipt shows 2 lines and "+ n".
        collapseLinesAfter: widget.frameless
            ? null
            : StarSphereProposalBody.linesBeforeCollapseInline,
      ),
    ],
  );

  String? _sending;

  /// A detail's or form's body whose footer is pinned ([stickyActions]):
  /// it takes the bounded space left in the frame, its content scrolling.
  Widget _pinned(Widget body) =>
      widget.stickyActions ? Flexible(child: body) : body;

  /// The item of the last `select` (its failure is shown under its row).
  String? _selectedItem;

  /// "Working on it…" in place of the buttons while the approved action
  /// runs. Static under reduced motion.
  Widget _runningRow(BuildContext context, InteractionView view) {
    final skin = StarSphereSkin.of(context);
    final reduce = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    // Design "Approved and executing": the footer becomes one `--sf2`
    // progress row (a `--acL` spinner and the words); it cannot be
    // answered twice.
    return Semantics(
      liveRegion: true,
      child: Container(
        key: Key('ix_running_${view.interactionId}'),
        constraints: const BoxConstraints(minHeight: 52),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          color: skin.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          children: [
            if (reduce)
              Icon(
                Icons.hourglass_top_rounded,
                size: 18,
                color: skin.accentLine,
              )
            else
              SizedBox.square(
                dimension: 18,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: skin.accentLine,
                  backgroundColor: skin.line,
                ),
              ),
            const SizedBox(width: 10),
            Flexible(
              child: Text(
                NexaLocalizations.of(context).ixExecuting,
                style: starSphereIxText(
                  context,
                  14.5,
                  FontWeight.w600,
                  skin.ink,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The warning card of an unknown outcome (design "Outcome unknown"):
  /// the state, the provider's message (or a generic one). Never closes on
  /// its own; "Got it" is in the footer.
  Widget _unknownCard(BuildContext context, InteractionView view, String? m) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final style = starSphereIxText(
      context,
      13.5,
      FontWeight.w500,
      skin.warn,
      height: 19,
    );
    // Design "Outcome unknown": a warning strip with a clock, the state
    // and what it means.
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        key: Key('ix_unknown_${view.interactionId}'),
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: skin.warnSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.schedule_rounded, size: 18, color: skin.warn),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    l10n.ixStateOutcomeUnknown,
                    key: Key('ix_state_label_${view.interactionId}'),
                    style: style.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  StarSphereBidiText(
                    m != null && m.isNotEmpty ? m : l10n.ixUnknownBody,
                    key: Key('ix_outcome_${view.interactionId}'),
                    style: style,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Confirm and Reject side by side (design footer: a wide Confirm, then
  /// Reject); where Reject's words leave Confirm too little room (a narrow
  /// card at a large text size) they stack, Confirm first, never cut.
  /// [children] holds the Confirm as its one [Expanded], a gap and Reject.
  static Widget _confirmRow(
    BuildContext context, {
    required String rejectText,
    required List<Widget> children,
  }) => LayoutBuilder(
    builder: (context, box) {
      final painter = TextPainter(
        text: TextSpan(
          text: rejectText,
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
        ),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final reject = painter.width + 2 * 20;
      painter.dispose();
      final minConfirm = MediaQuery.textScalerOf(context).scale(96);
      if (!box.maxWidth.isFinite || reject + 8 + minConfirm <= box.maxWidth) {
        return Row(children: children);
      }
      // Stacked: Confirm (the Expanded one) first, then the rest.
      final confirm = children.whereType<Expanded>().first;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          confirm.child,
          for (final c in children)
            if (c is! Expanded && c is! SizedBox) ...[
              const SizedBox(height: 8),
              c,
            ],
        ],
      );
    },
  );

  /// [label], or while the answer is on its way a spinner that keeps the
  /// button's accessible [name].
  static Widget _busyLabel(bool busy, Widget label, String name) => busy
      ? Builder(
          builder: (context) => SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              // The button's own text colour (design "Answering").
              color: DefaultTextStyle.of(context).style.color,
              semanticsLabel: name,
            ),
          ),
        )
      : label;

  static String _mmss(Duration d) {
    final s = d.inSeconds;
    final h = s ~/ 3600;
    final m = (s % 3600) ~/ 60;
    final sec = s % 60;
    String two(int n) => n.toString().padLeft(2, '0');
    return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
  }
}

/// "Edit on the screen": a review's form is never edited in a call; the
/// optional button opens the review where it can be (the chat's Focus).
class _FormEditOnScreen extends StatelessWidget {
  const _FormEditOnScreen({
    required this.interactionId,
    this.onEdit,
    super.key,
  });

  final String interactionId;
  final VoidCallback? onEdit;

  // Design "Forms · in a call": a lock and why it cannot be typed here,
  // then "Edit in chat" as a wide pill.
  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        StarSphereIxQuietNote(
          icon: Icons.lock_outline_rounded,
          text: l10n.ixFormEditOnScreen,
        ),
        if (onEdit != null) ...[
          const SizedBox(height: 10),
          FilledButton(
            key: Key('ix_form_open_in_chat_$interactionId'),
            style: starSphereIxSecondaryStyle(context, footer: false),
            onPressed: onEdit,
            child: Text(l10n.ixFormOpenInChat),
          ),
        ],
      ],
    );
  }
}

/// A keyed notice strip (design "Warning / notice strip"): padding 10 12,
/// radius 14, the tone's 18 px icon and words (13.5 / 500) on its soft
/// fill. The words keep [textKey] (a plain [Text]).
class _Strip extends StatelessWidget {
  const _Strip({
    required this.tone,
    required this.icon,
    required this.text,
    required this.textKey,
  });

  final InteractionTone tone;
  final IconData icon;
  final String text;
  final Key textKey;

  @override
  Widget build(BuildContext context) {
    final c = starSphereIxTone(context, tone);
    return Semantics(
      liveRegion: true,
      container: true,
      child: Container(
        padding: const EdgeInsetsDirectional.fromSTEB(12, 10, 12, 10),
        decoration: BoxDecoration(
          color: c.fill,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          children: [
            Icon(icon, size: 18, color: c.ink),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                text,
                key: textKey,
                style: starSphereIxText(
                  context,
                  13.5,
                  FontWeight.w500,
                  c.ink,
                  height: 19,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
