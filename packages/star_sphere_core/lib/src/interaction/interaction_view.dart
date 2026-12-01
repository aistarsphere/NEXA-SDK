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
  unknown;

  static InteractionKind fromWire(Object? v) => switch (v) {
    'proposal' => proposal,
    'cards' => cards,
    _ => unknown,
  };
}

/// Answer actions (contract §2, `answerable`).
enum InteractionAction {
  approve,
  reject,
  edit,
  select,
  cancel;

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

/// The cards choice recorded in `outcome.selected`.
@immutable
final class InteractionSelection {
  const InteractionSelection({
    required this.itemId,
    required this.actionId,
    this.at,
  });

  final String itemId;
  final String actionId;
  final String? at;
}

/// `outcome` (open object): `{status: pending}` while executing,
/// `{status: succeeded|failed|outcome_unknown, message?, code?}` at the end,
/// `{selected: {item_id, action_id, at}}` for cards.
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
    return InteractionOutcome({
      if (short(raw['status'])) 'status': raw['status'],
      if (short(raw['code'])) 'code': raw['code'],
      if (selected is Map &&
          short(selected['item_id']) &&
          short(selected['action_id']))
        'selected': {
          'item_id': selected['item_id'],
          'action_id': selected['action_id'],
          if (short(selected['at'])) 'at': selected['at'],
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
    if (item is! String || action is! String) return null;
    return InteractionSelection(
      itemId: item,
      actionId: action,
      at: s['at'] is String ? s['at'] as String : null,
    );
  }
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

  /// Parses a view (or an `interaction_presented` payload). Null without an
  /// `interaction_id`.
  static InteractionView? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['interaction_id'];
    if (id is! String || id.isEmpty) return null;
    final revision = json['revision'];
    final doc = json['document'];
    final outcome = json['outcome'];
    return InteractionView(
      interactionId: id,
      toolCallId: _s(json['tool_call_id']) ?? '',
      revision: revision is int ? revision : 0,
      kind: InteractionKind.fromWire(json['kind']),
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
      document: doc is Map ? InteractionDocument.parse(doc) : null,
      outcome: outcome is Map ? InteractionOutcome.bounded(outcome) : null,
      confirmation: InteractionConfirmation.tryParse(json['confirmation']),
      approvedVia: _s(json['approved_via']),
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
      clearOutcome: update.containsKey('outcome') && outcome is! Map,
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
                outcome is Map && outcome['selected'] is Map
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
  );

  bool get isTerminal => state.isTerminal;

  /// Whether the answer route accepts [action] now (ignores expiry; the
  /// controller also checks the countdown).
  bool accepts(InteractionAction action) =>
      !state.isTerminal && answerable.contains(action);

  ProposalDocument? get proposal => switch (document) {
    final ProposalDocument p => p,
    _ => null,
  };

  CardsDocument? get cards => switch (document) {
    final CardsDocument c => c,
    _ => null,
  };
}

/// The body of `POST …/interactions/{id}/answer` (handoff §4, schema
/// `answer`). Proposal answers always carry the rendered [revision] and
/// [payloadVersion]; `select` carries [revision], [itemId], [actionId].
@immutable
final class InteractionAnswer {
  const InteractionAnswer._({
    required this.action,
    required this.revision,
    this.payloadVersion,
    this.values,
    this.itemId,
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

  final InteractionAction action;
  final int revision;
  final String? payloadVersion;
  final Map<String, Object?>? values;
  final String? itemId;
  final String? actionId;

  Map<String, Object?> toJson() => {
    'action': action.name,
    'revision': revision,
    if (action != InteractionAction.select && payloadVersion != null)
      'payload_version': payloadVersion,
    if (action == InteractionAction.edit) 'values': values ?? const {},
    if (action == InteractionAction.select) ...{
      'item_id': itemId,
      'action_id': actionId,
    },
  };
}
