import 'dart:convert';

import 'package:meta/meta.dart';
import 'package:star_sphere_core/src/interaction/interaction_document.dart';
import 'package:star_sphere_core/src/interaction/ltext.dart';

/// Capability tokens of interaction/v1 (contract §9, labeeb.sdk/1).
abstract final class InteractionCapabilities {
  /// The base capability: interaction events are rendered only when the
  /// session was granted it.
  static const String base = 'interactions';
  static const String proposal = 'interactions.proposal/1';
  static const String form = 'interactions.form/1';
  static const String cards = 'interactions.cards/1';

  /// Draft 9 (contract §15): typed facts, `status` chips and
  /// `original_price`, on any document.
  static const String values = 'interactions.values/1';

  /// Draft 9: multi-selection, pages (`more`), list expiry, and `invoke`
  /// actions in cards and details. Requested together with [cards].
  static const String cards2 = 'interactions.cards/2';

  /// Draft 9: a standalone form (`submit` / `cancel`).
  static const String form2 = 'interactions.form/2';

  /// Draft 9: `detail` documents.
  static const String detail = 'interactions.detail/1';

  /// Draft 9: `receipt` documents.
  static const String receipt = 'interactions.receipt/1';

  /// Draft 10 (contract §16): questions, a standalone form with
  /// `intent: "question"`. Granted only together with [form2]; without it
  /// the platform sends a plain form, or asks in its reply.
  static const String question = 'interactions.question/1';

  /// The token a session must have been granted to be sent a document of
  /// [kind] as an interaction of its own; null for an unknown kind.
  static String? forKind(InteractionKind kind) => switch (kind) {
    InteractionKind.proposal => proposal,
    InteractionKind.cards => cards,
    InteractionKind.form => form2,
    InteractionKind.detail => detail,
    InteractionKind.receipt => receipt,
    InteractionKind.question => question,
    InteractionKind.unknown => null,
  };
}

/// `reason` values the contract names (handoff §3.2, contract §15.3). An
/// **open set**: `InteractionView.reason` keeps whatever string the
/// platform sent, known or not.
abstract final class InteractionReason {
  static const String userRejected = 'user_rejected';
  static const String userCancelled = 'user_cancelled';
  static const String sessionEnded = 'session_ended';
  static const String expired = 'expired';
  static const String edited = 'edited';
  static const String stale = 'stale';
  static const String newProposal = 'new_proposal';
  static const String newCards = 'new_cards';
  static const String toolCancelled = 'tool_cancelled';
  static const String replyCancelled = 'reply_cancelled';
  static const String interrupted = 'interrupted';

  /// Draft 9: a newer detail replaced this one.
  static const String newDetail = 'new_detail';

  /// Draft 9: a newer form replaced this one.
  static const String newForm = 'new_form';

  /// Draft 9: the next page (`more`) replaced this list.
  static const String nextPage = 'next_page';
}

/// The user turn a cards `select` becomes (contract §2.3, D2): the platform
/// posts the choice as the user's next message, with this
/// `client_message_id` prefix and, in history, this text prefix. The card
/// itself shows the choice ("selected"), so a client does not draw the turn
/// as a chat bubble (live it carries no text; in history its text names
/// internal ids).
abstract final class InteractionSelectionTurn {
  static const String clientMessageIdPrefix = 'select-itx_';
  static const String textPrefix = '[interaction] ';

  /// Whether a user message with this `client_message_id` is a selection.
  static bool isClientMessageId(String? id) =>
      id != null && id.startsWith(clientMessageIdPrefix);

  /// Whether a stored user message with this text is a selection.
  static bool isText(String text) => text.startsWith(textPrefix);
}

/// States of an interaction (contract §6; closed set). [unknown] stands for
/// a value this SDK does not know: neither open nor answerable.
enum InteractionState {
  pending,
  presented,
  approved,
  executing,
  rejected,
  expired,
  cancelled,
  superseded,
  succeeded,
  failed,
  outcomeUnknown,
  unknown;

  /// The wire name (`outcome_unknown`).
  String get wire => this == outcomeUnknown ? 'outcome_unknown' : name;

  static InteractionState fromWire(Object? v) {
    if (v == 'outcome_unknown') return outcomeUnknown;
    for (final s in values) {
      if (s != unknown && s != outcomeUnknown && s.name == v) return s;
    }
    return unknown;
  }

  /// `pending`, `presented`, `approved`, `executing` (what
  /// `GET …/interactions?open=true` lists).
  bool get isOpen => InteractionLifecycle.open.contains(this);

  /// No further transition (contract §6).
  bool get isTerminal => InteractionLifecycle.terminal.contains(this);
}

/// The contract's state machine (contract §6, `vectors/lifecycle.json`).
abstract final class InteractionLifecycle {
  static const Set<InteractionState> open = {
    InteractionState.pending,
    InteractionState.presented,
    InteractionState.approved,
    InteractionState.executing,
  };

  static const Set<InteractionState> terminal = {
    InteractionState.rejected,
    InteractionState.expired,
    InteractionState.cancelled,
    InteractionState.superseded,
    InteractionState.succeeded,
    InteractionState.failed,
    InteractionState.outcomeUnknown,
  };

  static const Map<InteractionState, Set<InteractionState>> transitions = {
    InteractionState.pending: {
      InteractionState.presented,
      InteractionState.cancelled,
      InteractionState.expired,
      InteractionState.superseded,
    },
    InteractionState.presented: {
      InteractionState.approved,
      InteractionState.rejected,
      InteractionState.cancelled,
      InteractionState.expired,
      InteractionState.superseded,
    },
    InteractionState.approved: {
      InteractionState.executing,
      InteractionState.cancelled,
      InteractionState.outcomeUnknown,
    },
    InteractionState.executing: {
      InteractionState.succeeded,
      InteractionState.failed,
      InteractionState.outcomeUnknown,
      InteractionState.superseded,
    },
  };

  /// Whether the platform may move an interaction from [from] to [to].
  static bool canTransition(InteractionState from, InteractionState to) =>
      transitions[from]?.contains(to) ?? false;

  /// Progress rank for merging out-of-order copies of one interaction
  /// (an HTTP answer racing the event stream): a copy of lower rank is
  /// stale. Terminal states share the top rank.
  static int rank(InteractionState s) => switch (s) {
    InteractionState.pending => 0,
    InteractionState.presented => 1,
    InteractionState.approved => 2,
    InteractionState.executing => 3,
    InteractionState.unknown => -1,
    _ => 4,
  };
}

/// What an interaction is (closed set; [unknown] is never rendered).
enum InteractionKind {
  proposal,
  cards,

  /// Draft 9 (`interactions.form/2`): a standalone form.
  form,

  /// Draft 9 (`interactions.detail/1`): one entity in full.
  detail,

  /// Draft 9 (`interactions.receipt/1`): a structured outcome; history.
  receipt,

  /// Draft 10 (`interactions.question/1`): a question to the user, on the
  /// wire a `form` with `intent: "question"`.
  question,
  unknown;

  static InteractionKind fromWire(Object? v) => switch (v) {
    'proposal' => proposal,
    'cards' => cards,
    'form' => form,
    'detail' => detail,
    'receipt' => receipt,
    'question' => question,
    _ => unknown,
  };

  /// History by nature (contract §15.2): never answerable, never
  /// superseded, never ended with its session, never listed as open.
  bool get isHistory => this == receipt;
}

/// Answer actions (contract §2 and §15, `answerable`). The wire name is
/// the enum name.
enum InteractionAction {
  approve,
  reject,
  edit,
  select,
  cancel,

  /// Draft 9: sends a standalone form's values (never an approval).
  submit,

  /// Draft 9: asks the platform to run the read behind an `invoke` action.
  invoke,

  /// Draft 9: asks for a list's next page.
  more;

  static InteractionAction? fromWire(Object? v) {
    for (final a in values) {
      if (a.name == v) return a;
    }
    return null;
  }
}

/// How a revision may be approved (`confirmation`, Draft 4): a tap always;
/// a relayed spoken/typed "yes" only when [voice].
@immutable
final class InteractionConfirmation {
  const InteractionConfirmation({required this.voice});

  /// Show "you can also say yes" only when true; otherwise "Tap Confirm".
  final bool voice;

  static InteractionConfirmation? tryParse(Object? json) =>
      json is Map && json['voice'] is bool
      ? InteractionConfirmation(voice: json['voice'] as bool)
      : null;
}

/// The choice recorded in `outcome.selected`: one item of a list, several
/// items of a multi-selection list (Draft 9), or only an action of a
/// detail (Draft 9).
@immutable
final class InteractionSelection {
  const InteractionSelection({
    required this.itemId,
    required this.actionId,
    this.at,
    List<String>? itemIds,
  }) : _itemIds = itemIds;

  /// The chosen item; the first one of a multi-selection; empty for a
  /// detail's choice (which names no item).
  final String itemId;
  final String actionId;
  final String? at;
  final List<String>? _itemIds;

  /// Every chosen item (one for a single choice, none for a detail's).
  List<String> get itemIds =>
      _itemIds ?? (itemId.isEmpty ? const [] : [itemId]);
}

/// The values recorded in `outcome.submitted` of a standalone form
/// (Draft 9). Recorded once; never an approval. Never log [values].
@immutable
final class InteractionSubmission {
  const InteractionSubmission({required this.values, this.at, this.via});

  /// `{fieldId: value}` as the platform recorded them (empty when the
  /// outcome was too large to keep in full).
  final Map<String, Object?> values;
  final String? at;

  /// How a question was answered: `ui`, `text` or `voice` (Draft 10).
  final String? via;
}

/// `invoked {tool_call_id, status, interaction_id}`: what an `invoke` or
/// `more` answer started (contract §15.4). The resulting document arrives
/// as its own `interaction_presented`.
@immutable
final class InteractionInvoked {
  const InteractionInvoked({
    required this.toolCallId,
    this.status,
    this.interactionId,
  });

  /// The new tool call (it appears on the event stream like any call).
  final String toolCallId;

  /// The call's status as sent (open set; the contract does not list its
  /// values).
  final String? status;

  /// The interaction the result was presented as, when there is one.
  final String? interactionId;

  static InteractionInvoked? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['tool_call_id'];
    if (id is! String) return null;
    return InteractionInvoked(
      toolCallId: id,
      status: _s(json['status']),
      interactionId: _s(json['interaction_id']),
    );
  }
}

/// `outcome` (open object): `{status: pending}` while executing,
/// `{status: succeeded|failed|outcome_unknown, message?, code?}` at the end,
/// `{selected: {item_id, action_id, at}}` for cards and details,
/// `{submitted: {values, at}}` for a standalone form (Draft 9).
@immutable
final class InteractionOutcome {
  const InteractionOutcome(this.raw);

  /// The outcome of a received view or update. One above
  /// [InteractionCaps.maxBytes] (UTF-8 bytes of its JSON, the bound of a
  /// document) is not kept in full: only `status`, `code` and the ids of
  /// `selected` stay, each only when it is a short string. So nothing large
  /// is held in memory or reaches the snapshot file, and a recorded choice
  /// is still a choice.
  factory InteractionOutcome.bounded(Map<Object?, Object?> json) {
    final raw = json.cast<String, Object?>();
    try {
      if (utf8.encode(jsonEncode(raw)).length <= InteractionCaps.maxBytes) {
        return InteractionOutcome(raw);
      }
    } on Object {
      // Not encodable: treated like one that is too large.
    }
    bool short(Object? v) => v is String && v.length <= _keptStringLength;
    final selected = raw['selected'];
    final submitted = raw['submitted'];
    final answered = raw['answered'];
    final ids = selected is Map ? selected['item_ids'] : null;
    return InteractionOutcome({
      if (short(raw['status'])) 'status': raw['status'],
      if (short(raw['code'])) 'code': raw['code'],
      if (selected is Map && short(selected['action_id']))
        'selected': {
          if (short(selected['item_id'])) 'item_id': selected['item_id'],
          if (ids is List)
            'item_ids': [...ids.where(short).take(InteractionCaps.cardItems)],
          'action_id': selected['action_id'],
          if (short(selected['at'])) 'at': selected['at'],
        },
      // The values are what made it large: only the fact stays.
      if (submitted is Map)
        'submitted': {if (short(submitted['at'])) 'at': submitted['at']},
      if (answered is Map)
        'answered': {
          if (short(answered['at'])) 'at': answered['at'],
          if (short(answered['via'])) 'via': answered['via'],
        },
    });
  }

  /// Longest string kept from an outcome that was too large.
  static const int _keptStringLength = 128;

  final Map<String, Object?> raw;

  String? get status =>
      raw['status'] is String ? raw['status']! as String : null;

  /// The provider is finishing later (show "in progress").
  bool get isPending => status == 'pending';

  String? get code => raw['code'] is String ? raw['code']! as String : null;

  /// The provider's user-facing message: an LText, or a plain string.
  String? message(String? locale) {
    final m = raw['message'];
    if (m is String) return m;
    return LText.tryParse(m)?.pick(locale);
  }

  InteractionSelection? get selected {
    final s = raw['selected'];
    if (s is! Map) return null;
    final item = s['item_id'];
    final action = s['action_id'];
    final many = s['item_ids'];
    if (action is! String) return null;
    final ids = many is List ? [...many.whereType<String>()] : null;
    return InteractionSelection(
      itemId: item is String
          ? item
          : ids != null && ids.isNotEmpty
          ? ids.first
          : '',
      actionId: action,
      at: s['at'] is String ? s['at'] as String : null,
      itemIds: ids != null && ids.isNotEmpty ? List.unmodifiable(ids) : null,
    );
  }

  /// A standalone form's recorded submission (Draft 9) or a question's
  /// recorded answer (`answered`, Draft 10), or null.
  InteractionSubmission? get submitted {
    final s = raw['answered'] ?? raw['submitted'];
    if (s is! Map) return null;
    final values = s['values'];
    return InteractionSubmission(
      values: values is Map ? values.cast<String, Object?>() : const {},
      at: s['at'] is String ? s['at'] as String : null,
      via: s['via'] is String ? s['via'] as String : null,
    );
  }

  /// The user's one answer was recorded (`selected`, `submitted` or
  /// `answered`): the interaction is a reference from now on.
  bool get isRecorded =>
      raw['selected'] is Map ||
      raw['submitted'] is Map ||
      raw['answered'] is Map;
}

DateTime? _instant(Object? v) => v is String ? DateTime.tryParse(v) : null;
String? _s(Object? v) => v is String ? v : null;

/// The SDK's view of one interaction: the members of
/// `interaction_presented`, of `GET …/interactions/{id}` and of the answer
/// route's 200 (contract §10, handoff §3–4). Parsed tolerantly.
@immutable
final class InteractionView {
  const InteractionView({
    required this.interactionId,
    required this.toolCallId,
    required this.revision,
    required this.kind,
    required this.state,
    this.reason,
    this.expiresAt,
    this.supersedes,
    this.supersededBy,
    this.requiresTap = false,
    this.payloadVersion,
    this.answerable = const {},
    this.document,
    this.outcome,
    this.confirmation,
    this.approvedVia,
    this.invoked,
    this.origin,
    this.messageId,
  });

  /// `itx_…`. A new revision is a new interaction id.
  final String interactionId;
  final String toolCallId;
  final int revision;
  final InteractionKind kind;
  final InteractionState state;

  /// Why it ended (open set: `user_rejected`, `edited`, `stale`,
  /// `new_cards`, `session_ended`, …).
  final String? reason;

  /// Server time; correct with the event clock skew before counting down.
  final DateTime? expiresAt;
  final String? supersedes;
  final String? supersededBy;

  /// A spoken or typed approval is refused: show the tap hint.
  final bool requiresTap;

  /// The provider's version of what is shown (null for cards). Every
  /// answer echoes it with [revision].
  final String? payloadVersion;

  /// What the answer route accepts now.
  final Set<InteractionAction> answerable;

  /// Null when an update carried no document (events keep the last one).
  final InteractionDocument? document;
  final InteractionOutcome? outcome;
  final InteractionConfirmation? confirmation;

  /// `ui`, `voice`, `text`, or null before an approval.
  final String? approvedVia;

  /// Only on the answer route's response to `invoke` / `more` (Draft 9):
  /// what the answer started. Never part of an event or of a stored view.
  final InteractionInvoked? invoked;

  /// Draft 10: who asks a question: `tool` (a service) or `engine` (the
  /// assistant).
  final String? origin;

  /// Draft 10: the assistant message a question belongs to; its card comes
  /// right after that message's text.
  final String? messageId;

  /// Parses a view (or an `interaction_presented` payload). Null without an
  /// `interaction_id`.
  static InteractionView? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['interaction_id'];
    if (id is! String || id.isEmpty) return null;
    final revision = json['revision'];
    final doc = json['document'];
    final document = doc is Map ? InteractionDocument.parse(doc) : null;
    final outcome = json['outcome'];
    return InteractionView(
      interactionId: id,
      toolCallId: _s(json['tool_call_id']) ?? '',
      revision: revision is int ? revision : 0,
      // On the wire a question is a form (§16.1).
      kind: document is QuestionDocument
          ? InteractionKind.question
          : InteractionKind.fromWire(json['kind']),
      state: InteractionState.fromWire(json['state']),
      reason: _s(json['reason']),
      expiresAt: _instant(json['expires_at']),
      supersedes: _s(json['supersedes']),
      supersededBy: _s(json['superseded_by']),
      requiresTap: json['requires_tap'] == true,
      payloadVersion: _s(json['payload_version']),
      answerable: {
        if (json['answerable'] is List)
          for (final a in json['answerable'] as List)
            ?InteractionAction.fromWire(a),
      },
      document: document,
      outcome: outcome is Map ? InteractionOutcome.bounded(outcome) : null,
      confirmation: InteractionConfirmation.tryParse(json['confirmation']),
      approvedVia: _s(json['approved_via']),
      invoked: InteractionInvoked.tryParse(json['invoked']),
      origin: _s(json['origin']),
      messageId: _s(json['message_id']),
    );
  }

  /// Applies an `interaction_updated` payload (state, reason, outcome,
  /// superseded_by, approved_via; `answerable` when present, otherwise
  /// cleared once terminal).
  InteractionView applyUpdate(Map<String, Object?> update) {
    final next = InteractionState.fromWire(update['state']);
    final outcome = update['outcome'];
    final answerable = update['answerable'];
    return copyWith(
      state: next == InteractionState.unknown ? state : next,
      reason: update.containsKey('reason') ? _s(update['reason']) : reason,
      supersededBy: update.containsKey('superseded_by')
          ? _s(update['superseded_by'])
          : supersededBy,
      outcome: outcome is Map ? InteractionOutcome.bounded(outcome) : null,
      // A recorded answer (a choice, a submission) is recorded once
      // (contract §2.3, §15.2): a later update without an outcome (e.g.
      // `superseded`) does not remove the record. Other outcomes (a
      // review's `{status: pending}`) are cleared as before.
      clearOutcome:
          update.containsKey('outcome') &&
          outcome is! Map &&
          !(this.outcome?.isRecorded ?? false),
      approvedVia: update.containsKey('approved_via')
          ? _s(update['approved_via'])
          : approvedVia,
      clearApprovedVia:
          update.containsKey('approved_via') && update['approved_via'] == null,
      // `interaction_updated` carries no `answerable`: nothing is
      // answerable once approved (or later), nor after a cards choice.
      answerable: answerable is List
          ? {for (final a in answerable) ?InteractionAction.fromWire(a)}
          : InteractionLifecycle.rank(next) > 1 ||
                outcome is Map &&
                    InteractionOutcome(
                      outcome.cast<String, Object?>(),
                    ).isRecorded
          ? const {}
          : null,
    );
  }

  InteractionView copyWith({
    InteractionState? state,
    String? reason,
    String? supersededBy,
    Set<InteractionAction>? answerable,
    InteractionDocument? document,
    InteractionOutcome? outcome,
    bool clearOutcome = false,
    String? approvedVia,
    bool clearApprovedVia = false,
  }) => InteractionView(
    interactionId: interactionId,
    toolCallId: toolCallId,
    revision: revision,
    kind: kind,
    state: state ?? this.state,
    reason: reason ?? this.reason,
    expiresAt: expiresAt,
    supersedes: supersedes,
    supersededBy: supersededBy ?? this.supersededBy,
    requiresTap: requiresTap,
    payloadVersion: payloadVersion,
    answerable: answerable ?? this.answerable,
    document: document ?? this.document,
    outcome: clearOutcome ? null : outcome ?? this.outcome,
    confirmation: confirmation,
    approvedVia: clearApprovedVia ? null : approvedVia ?? this.approvedVia,
    origin: origin,
    messageId: messageId,
  );

  bool get isTerminal => state.isTerminal;

  /// Whether the answer route accepts [action] now (ignores expiry; the
  /// controller also checks the countdown). Never for a receipt.
  bool accepts(InteractionAction action) =>
      !kind.isHistory && !state.isTerminal && answerable.contains(action);

  ProposalDocument? get proposal => switch (document) {
    final ProposalDocument p => p,
    _ => null,
  };

  CardsDocument? get cards => switch (document) {
    final CardsDocument c => c,
    _ => null,
  };

  /// The standalone form (Draft 9), or null. A proposal's form is
  /// `proposal?.form`.
  FormDocument? get form => switch (document) {
    final FormDocument f => f,
    _ => null,
  };

  DetailDocument? get detail => switch (document) {
    final DetailDocument d => d,
    _ => null,
  };

  ReceiptDocument? get receipt => switch (document) {
    final ReceiptDocument r => r,
    _ => null,
  };

  /// The question (Draft 10), or null.
  QuestionDocument? get question => switch (document) {
    final QuestionDocument q => q,
    _ => null,
  };
}

/// The body of `POST …/interactions/{id}/answer` (handoff §4 and its
/// Draft 9 "Answers" table, schema `answer`). Proposal answers always carry
/// the rendered [revision] and [payloadVersion]; every other answer carries
/// [revision] and only the members its row of the table names. An answer
/// never carries a tool name or arguments.
@immutable
final class InteractionAnswer {
  const InteractionAnswer._({
    required this.action,
    required this.revision,
    this.payloadVersion,
    this.values,
    this.itemId,
    this.itemIds,
    this.actionId,
  });

  /// Approves exactly the revision the user saw.
  factory InteractionAnswer.approve(InteractionView view) =>
      InteractionAnswer._(
        action: InteractionAction.approve,
        revision: view.revision,
        payloadVersion: view.payloadVersion,
      );

  factory InteractionAnswer.reject(InteractionView view) => InteractionAnswer._(
    action: InteractionAction.reject,
    revision: view.revision,
    payloadVersion: view.payloadVersion,
  );

  /// Closes a proposal (with its `payload_version`) or a standalone form
  /// (`{action, revision}`) unanswered.
  factory InteractionAnswer.cancel(InteractionView view) => InteractionAnswer._(
    action: InteractionAction.cancel,
    revision: view.revision,
    payloadVersion: view.payloadVersion,
  );

  /// Sends the form's [values] (`{fieldId: value}`) for re-pricing.
  factory InteractionAnswer.edit(
    InteractionView view,
    Map<String, Object?> values,
  ) => InteractionAnswer._(
    action: InteractionAction.edit,
    revision: view.revision,
    payloadVersion: view.payloadVersion,
    values: Map.unmodifiable(values),
  );

  /// Chooses [actionId] of card [itemId] (cards only; never an approval).
  factory InteractionAnswer.select(
    InteractionView view, {
    required String itemId,
    required String actionId,
  }) => InteractionAnswer._(
    action: InteractionAction.select,
    revision: view.revision,
    itemId: itemId,
    actionId: actionId,
  );

  /// Draft 9: the one answer of a multi-selection list:
  /// `{revision, item_ids, action_id}`.
  factory InteractionAnswer.selectMany(
    InteractionView view, {
    required List<String> itemIds,
    required String actionId,
  }) => InteractionAnswer._(
    action: InteractionAction.select,
    revision: view.revision,
    itemIds: List.unmodifiable(itemIds),
    actionId: actionId,
  );

  /// Draft 9: a detail's choice: `{revision, action_id}` (no item).
  factory InteractionAnswer.selectAction(
    InteractionView view, {
    required String actionId,
  }) => InteractionAnswer._(
    action: InteractionAction.select,
    revision: view.revision,
    actionId: actionId,
  );

  /// Draft 9: `{revision, item_id?, action_id}`: names the `invoke` action
  /// (and its item, on a list). What runs stays on the platform.
  factory InteractionAnswer.invoke(
    InteractionView view, {
    required String actionId,
    String? itemId,
  }) => InteractionAnswer._(
    action: InteractionAction.invoke,
    revision: view.revision,
    itemId: itemId,
    actionId: actionId,
  );

  /// Draft 9: `{revision}`: the list's next page.
  factory InteractionAnswer.more(InteractionView view) => InteractionAnswer._(
    action: InteractionAction.more,
    revision: view.revision,
  );

  /// Draft 9: `{revision, values}`: a standalone form's values, or
  /// a question's answers. Never an approval.
  factory InteractionAnswer.submit(
    InteractionView view,
    Map<String, Object?> values,
  ) => InteractionAnswer._(
    action: InteractionAction.submit,
    revision: view.revision,
    values: Map.unmodifiable(values),
  );

  final InteractionAction action;
  final int revision;
  final String? payloadVersion;
  final Map<String, Object?>? values;
  final String? itemId;
  final List<String>? itemIds;
  final String? actionId;

  Map<String, Object?> toJson() => {
    'action': action.name,
    'revision': revision,
    'payload_version': ?payloadVersion,
    if (action == InteractionAction.edit || action == InteractionAction.submit)
      'values': values ?? const {},
    'item_id': ?itemId,
    'item_ids': ?itemIds,
    'action_id': ?actionId,
  };
}
