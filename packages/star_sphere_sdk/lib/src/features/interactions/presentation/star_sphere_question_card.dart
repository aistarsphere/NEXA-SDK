import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_style.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_surface_motion.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

// PROPOSED: the question interaction (`interactions.question/1`, design
// page 15 "Question interaction"). The Engine has not published this kind;
// see docs/contracts/interaction-question.proposed.md.

/// The assistant's name for "Question from `name`" (the host's brand).
/// Without it a question of the assistant says "A question for you".
class StarSphereQuestionAsker extends InheritedWidget {
  const StarSphereQuestionAsker({
    required this.name,
    required super.child,
    super.key,
  });

  /// The assistant's name in the current language, or null.
  final String? name;

  static String? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<StarSphereQuestionAsker>()
      ?.name;

  @override
  bool updateShouldNotify(StarSphereQuestionAsker old) => old.name != name;
}

/// The cards on screen, per controller and interaction: the waiting strip
/// scrolls to one ([StarSphereQuestionCard.reveal]).
final Expando<Map<String, BuildContext>> _shown = Expando(
  'star_sphere_question_cards',
);

/// The text of [q]'s answer [value] for a chip: the text, the chosen
/// options' labels, or the escape's label. Null when nothing is known.
String? starSphereQuestionAnswerText(
  BuildContext context,
  InteractionQuestion q,
  Object? value,
) {
  final loc = starSphereInteractionLocale(context);
  if (value is Map) {
    final e = q.escape;
    return e != null && value['escape'] == e.id ? e.label.pick(loc) : null;
  }
  if (value is String) {
    if (q.type == InteractionQuestionType.text) return value;
    return q.option(value)?.label.pick(loc);
  }
  if (value is List) {
    final labels = [
      for (final id in value.whereType<String>())
        ?q.option(id)?.label.pick(loc),
    ];
    if (labels.isEmpty) return null;
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return labels.join(rtl ? '، ' : ', ');
  }
  return null;
}

/// A question (PROPOSED `kind: question`) of [controller]: one question or
/// a group in one card, answered with one submit (design "Question · in
/// the chat"). Every state of the design's "Question states" board:
/// presented, partly answered (the draft is kept on the controller),
/// sending (locked), accepted (a chip with the answer), invalid (the field
/// marked, the rest kept), a choice no longer offered, updated, skipped,
/// expired, cancelled. A resolved question is never drawn open again.
///
/// In a call ([inCall]) the choices are numbered for voice and the card
/// changes only with the platform's events.
class StarSphereQuestionCard extends StatefulWidget {
  const StarSphereQuestionCard({
    required this.controller,
    required this.interactionId,
    this.frameless = false,
    this.inCall = false,
    super.key,
  });

  final StarSphereInteractionController controller;
  final String interactionId;

  /// Inside the Active Interaction Surface (no frame of its own).
  final bool frameless;

  /// Shown during a live call: numbered choices, no "type in the chat".
  final bool inCall;

  /// Scrolls the card of [interactionId] into view when it is built (the
  /// waiting strip's tap). False when it is not on screen.
  static bool reveal(
    StarSphereInteractionController controller,
    String interactionId,
  ) {
    final context = _shown[controller]?[interactionId];
    if (context == null || !context.mounted) return false;
    unawaited(
      Scrollable.ensureVisible(
        context,
        alignment: 0.2,
        duration: StarSphereMotion.reduce(context)
            ? Duration.zero
            : StarSphereMotion.open,
        curve: StarSphereMotion.enter,
      ),
    );
    return true;
  }

  @override
  State<StarSphereQuestionCard> createState() => _StarSphereQuestionCardState();
}

enum _Notice { failed, stale, notAnswerable, offline }

class _StarSphereQuestionCardState extends State<StarSphereQuestionCard> {
  Map<String, Object?> _values = {};
  Map<String, Object?>? _seen;
  final Map<String, TextEditingController> _text = {};
  _Notice? _notice;

  StarSphereInteractionController get _c => widget.controller;
  String get _id => widget.interactionId;

  @override
  void initState() {
    super.initState();
    _adopt(_c.interaction(_id));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    (_shown[_c] ??= {})[_id] = context;
  }

  @override
  void didUpdateWidget(StarSphereQuestionCard old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller ||
        old.interactionId != widget.interactionId) {
      _forget(old.controller, old.interactionId);
      (_shown[_c] ??= {})[_id] = context;
      _seen = null;
      _adopt(_c.interaction(_id));
    }
  }

  @override
  void dispose() {
    _forget(_c, _id);
    for (final t in _text.values) {
      t.dispose();
    }
    super.dispose();
  }

  void _forget(StarSphereInteractionController c, String id) {
    final m = _shown[c];
    if (m != null && identical(m[id], context)) m.remove(id);
  }

  /// Takes the controller's draft when it changed there (a refused answer,
  /// a withdrawn choice, a newer revision, an answer typed in the
  /// composer).
  void _adopt(StarSphereInteraction? e) {
    final draft = e?.lastValues;
    if (identical(draft, _seen)) return;
    _seen = draft;
    if (draft == null) return;
    _values = Map.of(draft);
    for (final MapEntry(:key, :value) in _text.entries) {
      final v = _values[key];
      final s = v is String ? v : '';
      if (value.text != s) {
        value.value = TextEditingValue(
          text: s,
          selection: TextSelection.collapsed(offset: s.length),
        );
      }
    }
  }

  void _set(String qid, Object? value) {
    setState(() {
      _notice = null;
      if (value == null) {
        _values.remove(qid);
      } else {
        _values[qid] = value;
      }
    });
    _c.keepDraft(_id, _values);
    _seen = _c.interaction(_id)?.lastValues;
  }

  TextEditingController _field(InteractionQuestion q) =>
      _text.putIfAbsent(q.id, () {
        final v = _values[q.id];
        return TextEditingController(text: v is String ? v : '');
      });

  Future<void> _submit() async {
    setState(() => _notice = null);
    final r = await _c.submitQuestion(_id, _values);
    if (!mounted) return;
    setState(() => _notice = _noticeFor(r));
  }

  Future<void> _skip() async {
    setState(() => _notice = null);
    final r = await _c.skipQuestion(_id);
    if (!mounted) return;
    setState(() => _notice = _noticeFor(r));
  }

  _Notice? _noticeFor(StarSphereAnswerResult r) => switch (r.status) {
    StarSphereAnswerStatus.failed ||
    StarSphereAnswerStatus.assistantBusy => _Notice.failed,
    StarSphereAnswerStatus.staleRevision => _Notice.stale,
    StarSphereAnswerStatus.notAnswerable => _Notice.notAnswerable,
    StarSphereAnswerStatus.notAllowed when r.code == 'offline' =>
      _Notice.offline,
    _ => null,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: _c,
    builder: (context, _) {
      final e = _c.interaction(_id);
      final doc = e?.view.question;
      if (e == null || doc == null) return const SizedBox.shrink();
      _adopt(e);
      final resolved = _resolved(context, e, doc);
      if (resolved != null) return resolved;
      return _card(context, e, doc);
    },
  );

  // ------------------------------------------------------------ resolved

  /// The folded states: accepted, skipped, expired, cancelled, replaced,
  /// ended with the session. Null while the question is open.
  Widget? _resolved(
    BuildContext context,
    StarSphereInteraction e,
    QuestionDocument doc,
  ) {
    final l10n = NexaLocalizations.of(context);
    final v = e.view;
    final loc = starSphereInteractionLocale(context);
    final title = _chipTitle(context, doc);
    final submitted = v.outcome?.submitted;
    if (submitted != null) {
      // Accepted: one chip with the answer, on every device (design
      // "Accepted"). By voice when the view says so.
      final answers = [
        for (final q in doc.questions)
          ?starSphereQuestionAnswerText(context, q, submitted.values[q.id]),
      ];
      final voice = v.approvedVia == 'voice';
      return _chipFrame(
        context,
        e,
        StarSphereIxSummaryChip(
          key: Key('question_answered_$_id'),
          icon: Icons.check_circle_outline_rounded,
          title: title,
          sub: answers.isEmpty ? null : answers.join(' · '),
          outcome: voice ? l10n.questionByVoice : l10n.questionAnswered,
          outcomeIcon: voice ? Icons.mic_none_rounded : Icons.check_rounded,
        ),
      );
    }
    final expired =
        v.state == InteractionState.expired ||
        (!v.isTerminal && !e.closedLocally && e.isExpired());
    final (String label, InteractionTone tone, IconData icon)? end =
        switch (v.state) {
          _ when expired => (
            l10n.questionExpired,
            InteractionTone.warning,
            Icons.timer_off_outlined,
          ),
          InteractionState.cancelled
              when v.reason == InteractionReason.userCancelled =>
            (l10n.questionSkipped, InteractionTone.neutral, Icons.redo_rounded),
          InteractionState.superseded => (
            l10n.questionReplaced,
            InteractionTone.neutral,
            Icons.update_rounded,
          ),
          _ when v.isTerminal || e.closedLocally => (
            l10n.questionCancelled,
            InteractionTone.neutral,
            Icons.cancel_outlined,
          ),
          _ => null,
        };
    if (end == null) return null;
    return _chipFrame(
      context,
      e,
      StarSphereIxSummaryChip(
        key: Key('question_closed_$_id'),
        icon: Icons.help_outline_rounded,
        title: title,
        sub: doc.isGroup ? null : doc.questions.first.label?.pick(loc),
        outcome: end.$1,
        outcomeTone: end.$2,
        outcomeIcon: end.$3,
      ),
    );
  }

  String _chipTitle(BuildContext context, QuestionDocument doc) {
    final loc = starSphereInteractionLocale(context);
    if (!doc.isGroup) {
      final q = doc.questions.first;
      return (q.label ?? q.prompt).pick(loc);
    }
    return doc.title?.pick(loc) ??
        starSphereDigits(
          context,
          NexaLocalizations.of(context).questionCount(doc.questions.length),
        );
  }

  /// A chip of a call's snapshot says it is for viewing only (design "View
  /// only").
  Widget _chipFrame(BuildContext context, StarSphereInteraction e, Widget c) {
    final semantics = Semantics(container: true, child: c);
    if (!(e.stored && e.fromCall)) return semantics;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        StarSphereIxStatusPill(
          label: NexaLocalizations.of(context).questionViewOnly,
          icon: Icons.lock_outline_rounded,
        ),
        const SizedBox(height: 8),
        semantics,
      ],
    );
  }

  // ---------------------------------------------------------------- card

  Widget _card(
    BuildContext context,
    StarSphereInteraction e,
    QuestionDocument doc,
  ) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final busy = e.answering != null || e.awaitingOutcome;
    final canSubmit =
        e.canAnswer(InteractionAction.submit) && _c.answersAvailable;
    final complete = doc.isComplete(_values);
    final answered = doc.answeredCount(_values);
    final total = doc.questions.length;
    final withdrawn = _c.withdrawnChoices(_id);
    final hasText = doc.questions.any(
      (q) => q.type == InteractionQuestionType.text,
    );
    final first = doc.questions.first;
    final title =
        doc.title?.pick(loc) ??
        (doc.isGroup
            ? starSphereDigits(context, l10n.questionCount(total))
            : null);
    final sub = doc.isGroup
        ? starSphereDigits(
            context,
            l10n.questionProgress('$answered', '$total'),
          )
        : first.label?.pick(loc);
    final children = <Widget>[
      _askerPill(context, doc),
      if (title != null || sub != null) _header(context, title, sub, doc),
      if (e.view.supersedes != null)
        StarSphereIxNotice(
          key: Key('question_updated_$_id'),
          text: l10n.questionUpdated,
          tone: InteractionTone.info,
          icon: Icons.sync_rounded,
        ),
      if (widget.inCall && _anyChoice(doc))
        Text(
          l10n.questionSayChoice,
          style: starSphereIxText(context, 13, FontWeight.w500, skin.muted),
        ),
      for (final (i, q) in doc.questions.indexed)
        _question(
          context,
          e,
          q,
          index: doc.isGroup ? i + 1 : null,
          locked: busy || !canSubmit,
          withdrawn: [
            for (final w in withdrawn)
              if (w.questionId == q.id) w,
          ],
        ),
      if (e.view.answerable.contains(InteractionAction.submit))
        _actions(context, e, doc, complete: complete, busy: busy),
      if (doc.isGroup && answered > 0 && !complete && !busy)
        _quiet(
          context,
          Icons.bookmark_border_rounded,
          l10n.questionDraftKept,
          key: Key('question_draft_kept_$_id'),
        ),
      if (hasText && !widget.inCall && canSubmit && !busy) _typeHint(context),
      ?_noticeLine(context, e),
    ];
    final body = Column(
      key: Key('question_card_$_id'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, c) in children.indexed) ...[
          if (i > 0) const SizedBox(height: 10),
          c,
        ],
      ],
    );
    if (widget.frameless) return Semantics(container: true, child: body);
    final style = StarSphereInteractionTheme.of(context);
    return Semantics(
      container: true,
      child: StarSphereSkinSurface(
        radius: BorderRadius.circular(style.borderRadius),
        padding: style.padding,
        child: Material(type: MaterialType.transparency, child: body),
      ),
    );
  }

  static bool _anyChoice(QuestionDocument doc) =>
      doc.questions.any((q) => q.type != InteractionQuestionType.text);

  Widget _askerPill(BuildContext context, QuestionDocument doc) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final String label;
    final IconData icon;
    if (doc.asker == InteractionQuestionAsker.tool) {
      final name = doc.askerName?.pick(loc);
      label = name == null || name.isEmpty
          ? l10n.questionFromService
          : l10n.questionFrom(name);
      icon = Icons.description_outlined;
    } else {
      final name = StarSphereQuestionAsker.of(context);
      label = name == null || name.isEmpty
          ? l10n.questionFromAssistant
          : l10n.questionFrom(name);
      icon = Icons.graphic_eq_rounded;
    }
    return Align(
      alignment: AlignmentDirectional.centerStart,
      child: Container(
        key: Key('question_asker_$_id'),
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(
          color: skin.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 13, color: skin.muted),
            const SizedBox(width: 5),
            Flexible(
              child: StarSphereBidiText(
                label,
                style: starSphereIxText(
                  context,
                  12,
                  FontWeight.w600,
                  skin.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(
    BuildContext context,
    String? title,
    String? sub,
    QuestionDocument doc,
  ) {
    final skin = StarSphereSkin.of(context);
    final answered = doc.answeredCount(_values);
    return Row(
      children: [
        const StarSphereIxIconTile(Icons.help_outline_rounded),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (title != null)
                StarSphereBidiText(
                  title,
                  style: starSphereIxText(
                    context,
                    16,
                    FontWeight.w700,
                    skin.ink,
                    height: 22,
                  ),
                ),
              if (sub != null)
                StarSphereBidiText(
                  sub,
                  key: Key('question_sub_$_id'),
                  style: starSphereIxText(
                    context,
                    12.5,
                    FontWeight.w400,
                    skin.muted,
                    height: 18,
                  ),
                ),
            ],
          ),
        ),
        if (doc.isGroup) ...[
          const SizedBox(width: 8),
          ExcludeSemantics(
            child: StarSphereIxCountChip(
              starSphereDigits(context, '$answered / ${doc.questions.length}'),
            ),
          ),
        ],
      ],
    );
  }

  Widget _question(
    BuildContext context,
    StarSphereInteraction e,
    InteractionQuestion q, {
    required int? index,
    required bool locked,
    required List<StarSphereWithdrawnChoice> withdrawn,
  }) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final issue = [
      for (final i in e.issues)
        if (i.field == q.id) i,
    ].firstOrNull;
    final gone = {for (final w in withdrawn) w.optionId};
    final ctx = q.context?.pick(loc);
    final head = Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (index != null) ...[
          Text(
            starSphereDigits(context, '$index'),
            style: starSphereIxText(
              context,
              12.5,
              FontWeight.w800,
              skin.accentInk,
            ),
          ),
          const SizedBox(width: 6),
        ],
        Expanded(
          child: StarSphereBidiText(
            q.prompt.pick(loc),
            style: starSphereIxText(
              context,
              15,
              FontWeight.w700,
              skin.ink,
              height: 22,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(
          q.required ? l10n.questionRequired : l10n.questionOptional,
          style: starSphereIxText(
            context,
            12,
            q.required ? FontWeight.w700 : FontWeight.w400,
            q.required ? skin.error : skin.muted,
          ),
        ),
      ],
    );
    final block = Column(
      key: Key('question_q_${_id}_${q.id}'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        head,
        if (ctx != null) ...[
          const SizedBox(height: 3),
          StarSphereBidiText(
            ctx,
            style: starSphereIxText(
              context,
              12.5,
              FontWeight.w400,
              skin.muted,
              height: 18,
            ),
          ),
        ],
        for (final w in withdrawn) ...[
          const SizedBox(height: 8),
          StarSphereIxNotice(
            key: Key('question_gone_${_id}_${w.optionId}'),
            text: l10n.questionChoiceGone(w.label.pick(loc)),
          ),
        ],
        const SizedBox(height: 8),
        switch (q.type) {
          InteractionQuestionType.text => _textField(
            context,
            q,
            locked: locked,
            error: issue != null,
          ),
          InteractionQuestionType.single => _single(
            context,
            q,
            locked: locked,
            gone: gone,
            group: index != null,
          ),
          InteractionQuestionType.multiple => _multiple(
            context,
            q,
            locked: locked,
            gone: gone,
          ),
        },
        if (issue != null) ...[
          const SizedBox(height: 5),
          Text(
            starSphereIssueText(l10n, issue.code),
            key: Key('question_issue_${_id}_${q.id}'),
            style: starSphereIxText(
              context,
              12,
              FontWeight.w600,
              skin.error,
              height: 17,
            ),
          ),
        ],
        if (q.escape case final esc?) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: _escape(context, q, esc, locked: locked),
          ),
        ],
      ],
    );
    if (index == null || index == 1) return block;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: Border(top: BorderSide(color: skin.line)),
      ),
      child: Padding(padding: const EdgeInsets.only(top: 12), child: block),
    );
  }

  Widget _textField(
    BuildContext context,
    InteractionQuestion q, {
    required bool locked,
    required bool error,
  }) {
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(22),
      borderSide: BorderSide(
        color: error ? skin.error : skin.line,
        width: error ? 2 : 1,
      ),
    );
    final c = _field(q);
    return TextField(
      key: Key('question_text_${_id}_${q.id}'),
      controller: c,
      enabled: !locked,
      minLines: 1,
      maxLines: 4,
      textInputAction: TextInputAction.done,
      inputFormatters: [LengthLimitingTextInputFormatter(q.textLimit)],
      style: starSphereIxText(context, 14.5, FontWeight.w400, skin.ink),
      onChanged: (s) => _set(q.id, s.isEmpty ? null : s),
      decoration: InputDecoration(
        isDense: true,
        filled: true,
        fillColor: skin.surface2,
        hintText: q.placeholder?.pick(loc),
        hintStyle: starSphereIxText(context, 14.5, FontWeight.w400, skin.muted),
        constraints: const BoxConstraints(minHeight: 48),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 13,
        ),
        border: border,
        enabledBorder: border,
        disabledBorder: border,
        focusedBorder: border.copyWith(
          borderSide: BorderSide(
            color: error ? skin.error : skin.accent,
            width: 2,
          ),
        ),
      ),
    );
  }

  /// Short labels in a group, no hints, at most three: a segmented row;
  /// otherwise radio rows (design "Kinds"). In a call: numbered rows.
  Widget _single(
    BuildContext context,
    InteractionQuestion q, {
    required bool locked,
    required Set<String> gone,
    required bool group,
  }) {
    final loc = starSphereInteractionLocale(context);
    final options = [
      for (final o in q.options)
        if (!gone.contains(o.id)) o,
    ];
    final picked = _values[q.id];
    void pick(String id) => _set(q.id, picked == id ? null : id);
    if (widget.inCall) {
      return _numbered(
        context,
        q,
        options,
        selected: {if (picked is String) picked},
        locked: locked,
        onTap: pick,
      );
    }
    final segmented =
        group &&
        options.length <= 3 &&
        options.every(
          (o) => o.hint == null && o.label.pick(loc).runes.length <= 14,
        );
    if (segmented) return _segmented(context, q, options, picked, locked, pick);
    final skin = StarSphereSkin.of(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, o) in options.indexed)
          DecoratedBox(
            decoration: BoxDecoration(
              border: i == 0 ? null : Border(top: BorderSide(color: skin.line)),
            ),
            child: _radioRow(
              context,
              q,
              o,
              selected: picked == o.id,
              locked: locked,
              onTap: () => pick(o.id),
            ),
          ),
      ],
    );
  }

  Widget _radioRow(
    BuildContext context,
    InteractionQuestion q,
    InteractionQuestionOption o, {
    required bool selected,
    required bool locked,
    required VoidCallback onTap,
  }) {
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    final hint = o.hint?.pick(loc);
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      button: true,
      enabled: !locked,
      child: InkWell(
        key: Key('question_option_${_id}_${q.id}_${o.id}'),
        onTap: locked ? null : onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(
              children: [
                ExcludeSemantics(
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: selected ? skin.accent : null,
                      border: Border.all(
                        color: selected ? skin.accent : skin.muted,
                        width: 2,
                      ),
                    ),
                    child: selected
                        ? Icon(
                            Icons.check_rounded,
                            size: 14,
                            color: skin.onAccent,
                          )
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      StarSphereBidiText(
                        o.label.pick(loc),
                        style: starSphereIxText(
                          context,
                          14.5,
                          FontWeight.w600,
                          skin.ink,
                          height: 21,
                        ),
                      ),
                      if (hint != null)
                        StarSphereBidiText(
                          hint,
                          style: starSphereIxText(
                            context,
                            12.5,
                            FontWeight.w400,
                            skin.muted,
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _segmented(
    BuildContext context,
    InteractionQuestion q,
    List<InteractionQuestionOption> options,
    Object? picked,
    bool locked,
    void Function(String id) pick,
  ) {
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: skin.surface2,
        borderRadius: BorderRadius.circular(24),
      ),
      child: Row(
        children: [
          for (final o in options)
            Expanded(
              child: Semantics(
                inMutuallyExclusiveGroup: true,
                checked: picked == o.id,
                button: true,
                enabled: !locked,
                child: Material(
                  color: picked == o.id ? skin.surface : Colors.transparent,
                  shape: StadiumBorder(
                    side: picked == o.id
                        ? BorderSide(color: skin.line)
                        : BorderSide.none,
                  ),
                  child: InkWell(
                    key: Key('question_option_${_id}_${q.id}_${o.id}'),
                    customBorder: const StadiumBorder(),
                    onTap: locked ? null : () => pick(o.id),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(minHeight: 44),
                      child: Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 4,
                          ),
                          child: StarSphereBidiText(
                            o.label.pick(loc),
                            textAlign: TextAlign.center,
                            style: starSphereIxText(
                              context,
                              13.5,
                              picked == o.id
                                  ? FontWeight.w700
                                  : FontWeight.w500,
                              skin.ink,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _multiple(
    BuildContext context,
    InteractionQuestion q, {
    required bool locked,
    required Set<String> gone,
  }) {
    final options = [
      for (final o in q.options)
        if (!gone.contains(o.id)) o,
    ];
    final v = _values[q.id];
    final picked = v is List ? v.whereType<String>().toList() : <String>[];
    void toggle(String id) {
      final next = picked.contains(id)
          ? [
              for (final p in picked)
                if (p != id) p,
            ]
          : [...picked, id];
      _set(q.id, next.isEmpty ? null : next);
    }

    if (widget.inCall) {
      return _numbered(
        context,
        q,
        options,
        selected: picked.toSet(),
        locked: locked,
        onTap: toggle,
        multiple: true,
      );
    }
    final loc = starSphereInteractionLocale(context);
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final o in options)
          _chip(
            context,
            key: Key('question_option_${_id}_${q.id}_${o.id}'),
            label: o.label.pick(loc),
            selected: picked.contains(o.id),
            locked: locked,
            onTap: () => toggle(o.id),
            checkbox: true,
          ),
      ],
    );
  }

  Widget _chip(
    BuildContext context, {
    required Key key,
    required String label,
    required bool selected,
    required bool locked,
    required VoidCallback onTap,
    bool checkbox = false,
  }) {
    final skin = StarSphereSkin.of(context);
    final fg = selected ? skin.accentInk : skin.ink;
    return Semantics(
      checked: selected,
      inMutuallyExclusiveGroup: !checkbox,
      button: true,
      enabled: !locked,
      child: Material(
        color: selected ? skin.accentSoft : skin.surface2,
        shape: StadiumBorder(
          side: selected ? BorderSide(color: skin.accentLine) : BorderSide.none,
        ),
        child: InkWell(
          key: key,
          customBorder: const StadiumBorder(),
          onTap: locked ? null : onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44, minWidth: 44),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (selected) ...[
                    Icon(Icons.check_rounded, size: 16, color: fg),
                    const SizedBox(width: 6),
                  ],
                  Flexible(
                    child: StarSphereBidiText(
                      label,
                      style: starSphereIxText(
                        context,
                        13.5,
                        FontWeight.w700,
                        fg,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// Choices numbered for voice (design "Single choice · numbered for
  /// voice"): rows 52 tall on `--sf2`, the number in a 28 circle.
  Widget _numbered(
    BuildContext context,
    InteractionQuestion q,
    List<InteractionQuestionOption> options, {
    required Set<String> selected,
    required bool locked,
    required void Function(String id) onTap,
    bool multiple = false,
  }) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final loc = starSphereInteractionLocale(context);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, o) in options.indexed) ...[
          if (i > 0) const SizedBox(height: 6),
          Semantics(
            checked: selected.contains(o.id),
            inMutuallyExclusiveGroup: !multiple,
            button: true,
            enabled: !locked,
            label: l10n.questionChoiceNumber(
              starSphereDigits(context, '${i + 1}'),
            ),
            child: Material(
              color: selected.contains(o.id) ? skin.accentSoft : skin.surface2,
              borderRadius: BorderRadius.circular(16),
              child: InkWell(
                key: Key('question_option_${_id}_${q.id}_${o.id}'),
                borderRadius: BorderRadius.circular(16),
                onTap: locked ? null : () => onTap(o.id),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 52),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        ExcludeSemantics(
                          child: Container(
                            width: 28,
                            height: 28,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: selected.contains(o.id)
                                  ? skin.accent
                                  : skin.surface,
                              shape: BoxShape.circle,
                            ),
                            child: Text(
                              starSphereDigits(context, '${i + 1}'),
                              style: starSphereIxText(
                                context,
                                13.5,
                                FontWeight.w800,
                                selected.contains(o.id)
                                    ? skin.onAccent
                                    : skin.ink,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              StarSphereBidiText(
                                o.label.pick(loc),
                                style: starSphereIxText(
                                  context,
                                  15,
                                  FontWeight.w700,
                                  skin.ink,
                                ),
                              ),
                              if (o.hint?.pick(loc) case final h?)
                                StarSphereBidiText(
                                  h,
                                  style: starSphereIxText(
                                    context,
                                    12.5,
                                    FontWeight.w400,
                                    skin.muted,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _escape(
    BuildContext context,
    InteractionQuestion q,
    InteractionQuestionEscape esc, {
    required bool locked,
  }) {
    final v = _values[q.id];
    final selected = v is Map && v['escape'] == esc.id;
    return _chip(
      context,
      key: Key('question_escape_${_id}_${q.id}'),
      label: esc.label.pick(starSphereInteractionLocale(context)),
      selected: selected,
      locked: locked,
      onTap: () {
        if (!selected) _text[q.id]?.clear();
        _set(q.id, selected ? null : {'escape': esc.id});
      },
    );
  }

  Widget _actions(
    BuildContext context,
    StarSphereInteraction e,
    QuestionDocument doc, {
    required bool complete,
    required bool busy,
  }) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final canSubmit =
        e.canAnswer(InteractionAction.submit) && _c.answersAvailable;
    final sending = e.answering == InteractionAction.submit;
    final skip =
        doc.skippable && e.view.answerable.contains(InteractionAction.cancel);
    return Row(
      children: [
        Expanded(
          child: FilledButton(
            key: Key('question_submit_$_id'),
            style: starSphereIxPrimaryStyle(context),
            onPressed: canSubmit && complete && !busy ? _submit : null,
            child: sending
                ? Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: skin.accent,
                          backgroundColor: skin.line,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(child: Text(l10n.questionSending)),
                    ],
                  )
                : Text(
                    doc.isGroup ? l10n.questionSendAll : l10n.questionSend,
                    textAlign: TextAlign.center,
                  ),
          ),
        ),
        if (skip) ...[
          const SizedBox(width: 8),
          FilledButton(
            key: Key('question_skip_$_id'),
            style: starSphereIxSecondaryStyle(context),
            onPressed:
                e.canAnswer(InteractionAction.cancel) &&
                    _c.answersAvailable &&
                    !busy
                ? _skip
                : null,
            child: Text(l10n.questionSkip),
          ),
        ],
      ],
    );
  }

  Widget _quiet(BuildContext context, IconData icon, String text, {Key? key}) {
    final skin = StarSphereSkin.of(context);
    return Row(
      key: key,
      children: [
        Icon(icon, size: 16, color: skin.muted),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: starSphereIxText(
              context,
              13,
              FontWeight.w400,
              skin.muted,
              height: 19,
            ),
          ),
        ),
      ],
    );
  }

  /// "Or type your answer in the chat": ties the composer to this
  /// question (design "Answer by typing").
  Widget _typeHint(BuildContext context) => InkWell(
    key: Key('question_type_hint_$_id'),
    borderRadius: BorderRadius.circular(12),
    onTap: () {
      if (_c.tieComposer(_id)) {
        _focusComposer?.call();
      }
    },
    child: ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 44),
      child: Semantics(
        button: true,
        child: _quiet(
          context,
          Icons.edit_outlined,
          NexaLocalizations.of(context).questionTypeHint,
        ),
      ),
    ),
  );

  VoidCallback? get _focusComposer =>
      StarSphereQuestionComposerFocus.of(context);

  Widget? _noticeLine(BuildContext context, StarSphereInteraction e) {
    final l10n = NexaLocalizations.of(context);
    if (e.awaitingOutcome) {
      return StarSphereIxNotice(
        text: l10n.ixChecking,
        icon: Icons.schedule_rounded,
      );
    }
    if (!_c.answersAvailable || _notice == _Notice.offline) {
      return StarSphereIxQuietNote(
        key: Key('question_offline_$_id'),
        icon: Icons.wifi_off_rounded,
        text: l10n.ixOffline,
      );
    }
    // The card's own answer, else the last refusal the controller kept
    // (an answer typed in the composer is refused there too).
    final notice =
        _notice ??
        (e.answering != null
            ? null
            : switch (e.lastError) {
                null || 'invalid_values' || 'interaction_expired' => null,
                'stale_revision' => _Notice.stale,
                'interaction_not_answerable' => _Notice.notAnswerable,
                _ => _Notice.failed,
              });
    return switch (notice) {
      _Notice.failed => StarSphereIxNotice(
        key: Key('question_failed_$_id'),
        text: l10n.ixSendFailed,
        tone: InteractionTone.negative,
        actionLabel: l10n.ixRetry,
        actionKey: Key('question_retry_$_id'),
        onAction: e.answering == null ? _submit : null,
      ),
      _Notice.stale => StarSphereIxNotice(
        key: Key('question_stale_$_id'),
        text: l10n.questionUpdated,
        tone: InteractionTone.info,
        icon: Icons.sync_rounded,
      ),
      _Notice.notAnswerable => StarSphereIxNotice(
        key: Key('question_not_answerable_$_id'),
        text: l10n.ixNotAnswerable,
        tone: InteractionTone.neutral,
      ),
      _ => null,
    };
  }
}

/// Puts the focus in the chat's composer (the chat view provides it):
/// the card's "type in the chat" hint ties the composer and focuses it.
class StarSphereQuestionComposerFocus extends InheritedWidget {
  const StarSphereQuestionComposerFocus({
    required this.focus,
    required super.child,
    super.key,
  });

  final VoidCallback focus;

  static VoidCallback? of(BuildContext context) => context
      .getInheritedWidgetOfExactType<StarSphereQuestionComposerFocus>()
      ?.focus;

  @override
  bool updateShouldNotify(StarSphereQuestionComposerFocus old) => false;
}

/// Above the chat's composer (design "Question · pending, answer,
/// resume"): while the composer is tied to a question, the reply-style
/// bar ("Answer to a question", its prompt, ✕); otherwise, while a
/// question the user wrote past is still open, the waiting strip ("A
/// question is waiting for your answer · `label`") whose tap scrolls to
/// the card ([onReveal]) and ties the composer to it.
class StarSphereQuestionComposerBar extends StatelessWidget {
  const StarSphereQuestionComposerBar({
    required this.controller,
    required this.onReveal,
    super.key,
  });

  final StarSphereInteractionController controller;

  /// Scrolls the conversation to question [interactionId]'s card.
  final void Function(String interactionId) onReveal;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([controller, controller.composerTie]),
    builder: (context, _) {
      final skin = StarSphereSkin.of(context);
      final l10n = NexaLocalizations.of(context);
      final loc = starSphereInteractionLocale(context);
      final tied = controller.composerTie.value;
      final tiedEntry = tied == null ? null : controller.interaction(tied);
      if (tiedEntry != null) {
        final q = controller.textQuestionOf(tied!);
        final what = (q?.label ?? q?.prompt)?.pick(loc) ?? '';
        return Padding(
          padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
          child: Container(
            key: const Key('question_reply_bar'),
            constraints: const BoxConstraints(minHeight: 44),
            padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 4),
            decoration: BoxDecoration(
              color: skin.surface2,
              borderRadius: BorderRadius.circular(18),
              border: BorderDirectional(
                start: BorderSide(color: skin.accentLine, width: 3),
              ),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        l10n.questionReplyTo,
                        style: starSphereIxText(
                          context,
                          12,
                          FontWeight.w700,
                          skin.accentInk,
                        ),
                      ),
                      StarSphereBidiText(
                        what,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: starSphereIxText(
                          context,
                          13,
                          FontWeight.w400,
                          skin.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  key: const Key('question_untie'),
                  tooltip: l10n.questionUntie,
                  style: IconButton.styleFrom(
                    foregroundColor: skin.ink,
                    minimumSize: const Size(44, 44),
                  ),
                  onPressed: controller.untieComposer,
                  icon: const Icon(Icons.close_rounded, size: 20),
                ),
              ],
            ),
          ),
        );
      }
      final waiting = controller.waitingQuestion;
      final doc = waiting?.view.question;
      if (waiting == null || doc == null) return const SizedBox.shrink();
      final first = doc.questions.first;
      final label =
          (doc.isGroup ? doc.title : first.label)?.pick(loc) ??
          first.prompt.pick(loc);
      return Padding(
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 8),
        child: Semantics(
          button: true,
          hint: l10n.questionGoTo,
          child: Material(
            color: skin.accentSoft,
            borderRadius: BorderRadius.circular(22),
            child: InkWell(
              key: const Key('question_waiting_strip'),
              borderRadius: BorderRadius.circular(22),
              onTap: () {
                controller.tieComposer(waiting.id);
                onReveal(waiting.id);
              },
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Padding(
                  padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 6, 6),
                  child: Row(
                    children: [
                      Icon(
                        Icons.help_outline_rounded,
                        size: 18,
                        color: skin.accentInk,
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          l10n.questionWaiting,
                          style: starSphereIxText(
                            context,
                            13,
                            FontWeight.w700,
                            skin.accentInk,
                          ),
                        ),
                      ),
                      Text(
                        ' · ',
                        style: starSphereIxText(
                          context,
                          13,
                          FontWeight.w700,
                          skin.accentInk,
                        ),
                      ),
                      Expanded(
                        child: StarSphereBidiText(
                          label,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: starSphereIxText(
                            context,
                            13,
                            FontWeight.w700,
                            skin.accentInk,
                          ),
                        ),
                      ),
                      Icon(
                        Directionality.of(context) == TextDirection.rtl
                            ? Icons.chevron_left_rounded
                            : Icons.chevron_right_rounded,
                        size: 16,
                        color: skin.accentInk,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
