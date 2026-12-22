import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_api.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_snapshots.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_receipt_entities.dart';

/// One control of an interaction: the answer [action] and what it names
/// (a card's [itemId] and [actionId], a multi-selection's [itemIds]). The
/// control whose answer is in flight is [StarSphereInteraction.busy].
@immutable
final class StarSphereInteractionControl {
  const StarSphereInteractionControl(
    this.action, {
    this.itemId,
    this.actionId,
    this.itemIds,
  });

  final InteractionAction action;
  final String? itemId;
  final String? actionId;
  final List<String>? itemIds;

  /// Whether this is the control for [action] (and [itemId] / [actionId]
  /// when given).
  bool matches(InteractionAction action, {String? itemId, String? actionId}) =>
      this.action == action &&
      (itemId == null || this.itemId == itemId) &&
      (actionId == null || this.actionId == actionId);

  @override
  bool operator ==(Object other) =>
      other is StarSphereInteractionControl &&
      other.action == action &&
      other.itemId == itemId &&
      other.actionId == actionId &&
      listEquals(other.itemIds, itemIds);

  @override
  int get hashCode => Object.hash(
    action,
    itemId,
    actionId,
    itemIds == null ? null : Object.hashAll(itemIds!),
  );

  @override
  String toString() => 'StarSphereInteractionControl(${action.name})';
}

/// The local state of one interaction (interaction/v1) for a renderer.
@immutable
final class StarSphereInteraction {
  const StarSphereInteraction({
    required this.view,
    this.answering,
    this.awaitingOutcome = false,
    this.issues = const [],
    this.lastValues,
    this.lastError,
    this.closedLocally = false,
    this.localExpiresAt,
    this.reviewUpdated = false,
    this.confirmArmedAt,
    this.valuesChangedRevision,
    this.changedValues = const {},
    this.confirmArmStartedAt,
    this.firstSeenAt,
    this.stored = false,
    this.restored = false,
    this.fromCall = false,
    this.busy,
    this.retryAt,
  });

  /// Draft 9: the control the user tapped whose answer is on its way: show
  /// a spinner on it. Set with [answering]; cleared when the response
  /// arrives, or earlier when this interaction ends (e.g. a list replaced
  /// by its next page before the `more` response came back).
  final StarSphereInteractionControl? busy;

  /// Draft 9: after a 429 `rate_limited`, the device time before which
  /// `invoke` and `more` are not accepted ([canAnswer] is false for them;
  /// every other action is unaffected). The controller rebuilds once when
  /// it passes: the control is enabled again, and nothing is ever resent
  /// by the SDK. Null when not rate limited.
  final DateTime? retryAt;

  /// `invoke` / `more` are held after a 429 ([retryAt] not reached).
  bool isRateLimited([DateTime? now]) {
    final at = retryAt;
    return at != null && (now ?? clock.now()).isBefore(at);
  }

  /// Time left of the 429 hold (zero when none).
  Duration retryIn([DateTime? now]) {
    final at = retryAt;
    if (at == null) return Duration.zero;
    final left = at.difference(now ?? clock.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Whether the control for [action] (of [itemId] / [actionId] when
  /// given) is the one in flight.
  bool isBusy(InteractionAction action, {String? itemId, String? actionId}) =>
      busy?.matches(action, itemId: itemId, actionId: actionId) ?? false;

  /// Shown during a voice call (the call's tool session): the chat marks
  /// its chip "from the call". Also kept on a stored snapshot.
  final bool fromCall;

  /// The latest view (events, restore and answers merged).
  final InteractionView view;

  /// The answer in flight, if any: disable every button of this
  /// interaction while it is set (a second tap sends nothing).
  final InteractionAction? answering;

  /// An answer timed out: the buttons stay disabled while the SDK asks the
  /// platform where it stands (one `GET`).
  final bool awaitingOutcome;

  /// Field issues of the last `edit` (local check or 422 `invalid_values`),
  /// to show under their fields. `field` is `fieldId` or `fieldId.subId`.
  final List<InteractionIssue> issues;

  /// The values of the last `edit` the user submitted, kept after a refusal
  /// so the form can show them again. Never log them.
  final Map<String, Object?>? lastValues;

  /// The gateway or local code of the last refused answer.
  final String? lastError;

  /// The session ended: nothing can be answered any more. Never set for a
  /// receipt (history: it does not end with its session).
  final bool closedLocally;

  /// `expires_at` on the device clock (corrected by the server skew).
  final DateTime? localExpiresAt;

  /// This revision replaced one the user had already answered (a 409
  /// `stale_revision`, an `approve` that came back superseded, or a
  /// superseding presentation while the answer was on its way). Show the
  /// "review was updated" notice: what the user tapped is not what is
  /// shown now. Never set for a re-price the user asked for (`edit`).
  final bool reviewUpdated;

  /// With [reviewUpdated]: `approve` is not accepted before this device
  /// time, so a double tap that hit the older revision cannot carry over
  /// into this one.
  final DateTime? confirmArmedAt;

  /// The revision whose values (summary, lines, totals, form values)
  /// differ from the revision shown before it, for any reason (the user's
  /// own edit included). The subtle "review updated" notice shows while
  /// this equals `view.revision`, so it is raised once per revision and a
  /// later revision that changes nothing does not repeat it.
  final int? valuesChangedRevision;

  /// With [valuesChanged]: which values changed (`summary`, `line:<id>`,
  /// `total:<index>`), so they can flash once (design "Proposal revision").
  final Set<String> changedValues;

  /// When the current Confirm hold ([confirmArmedAt]) started (device
  /// clock), to draw its progress. Display only: [canAnswer] decides.
  final DateTime? confirmArmStartedAt;

  /// The values of the revision on screen changed from the previous one.
  bool get valuesChanged =>
      valuesChangedRevision != null && valuesChangedRevision == view.revision;

  /// When this device first showed it (UTC).
  final DateTime? firstSeenAt;

  /// Drawn from the local snapshot store (an earlier session of this
  /// conversation): a read-only chip, never answerable ([closedLocally] is
  /// always set, except for a receipt, which is never answerable anyway).
  /// A live view of the same id replaces it.
  final bool stored;

  /// Came back open through `GET …/interactions?open=true` after the app
  /// restarted or the conversation was reopened: the surface shows it in
  /// Peek with the "restored" notice until the user opens it or answers.
  final bool restored;

  /// Confirm is still held after a replacement ([confirmArmedAt]).
  bool isArming([DateTime? now]) {
    final at = confirmArmedAt;
    return at != null && (now ?? clock.now()).isBefore(at);
  }

  String get id => view.interactionId;

  /// Time left before expiry (zero once passed); null without an expiry.
  Duration? remaining([DateTime? now]) {
    final at = localExpiresAt;
    if (at == null) return null;
    final left = at.difference(now ?? clock.now());
    return left.isNegative ? Duration.zero : left;
  }

  /// Expired on the device clock (the platform confirms with an event).
  bool isExpired([DateTime? now]) {
    final left = remaining(now);
    return left != null && left == Duration.zero;
  }

  /// Whether a control for [action] should be enabled now: the platform
  /// lists it in `answerable` (never on a voice call's lists, details and
  /// forms; never for a receipt), nothing is in flight, it has not expired
  /// on the device clock, Confirm is not held, and `invoke` / `more` are
  /// not held after a 429. Show a control only when its action is in
  /// `view.answerable`; enable it only when this is true.
  bool canAnswer(InteractionAction action, [DateTime? now]) =>
      answering == null &&
      !awaitingOutcome &&
      !closedLocally &&
      view.accepts(action) &&
      !isExpired(now) &&
      !(action == InteractionAction.approve && isArming(now)) &&
      !((action == InteractionAction.invoke ||
              action == InteractionAction.more) &&
          isRateLimited(now));

  StarSphereInteraction copyWith({
    InteractionView? view,
    InteractionAction? answering,
    bool clearAnswering = false,
    bool? awaitingOutcome,
    List<InteractionIssue>? issues,
    Map<String, Object?>? lastValues,
    bool clearLastValues = false,
    String? lastError,
    bool clearLastError = false,
    bool? closedLocally,
    DateTime? localExpiresAt,
    bool? reviewUpdated,
    DateTime? confirmArmedAt,
    int? valuesChangedRevision,
    Set<String>? changedValues,
    DateTime? confirmArmStartedAt,
    bool? restored,
    StarSphereInteractionControl? busy,
    bool clearBusy = false,
    DateTime? retryAt,
    bool clearRetryAt = false,
  }) => StarSphereInteraction(
    view: view ?? this.view,
    answering: clearAnswering ? null : answering ?? this.answering,
    awaitingOutcome: awaitingOutcome ?? this.awaitingOutcome,
    issues: issues ?? this.issues,
    lastValues: clearLastValues ? null : lastValues ?? this.lastValues,
    lastError: clearLastError ? null : lastError ?? this.lastError,
    closedLocally: closedLocally ?? this.closedLocally,
    localExpiresAt: localExpiresAt ?? this.localExpiresAt,
    reviewUpdated: reviewUpdated ?? this.reviewUpdated,
    confirmArmedAt: confirmArmedAt ?? this.confirmArmedAt,
    valuesChangedRevision: valuesChangedRevision ?? this.valuesChangedRevision,
    changedValues: changedValues ?? this.changedValues,
    confirmArmStartedAt: confirmArmStartedAt ?? this.confirmArmStartedAt,
    firstSeenAt: firstSeenAt,
    stored: stored,
    restored: restored ?? this.restored,
    fromCall: fromCall,
    busy: clearBusy || clearAnswering ? null : busy ?? this.busy,
    retryAt: clearRetryAt ? null : retryAt ?? this.retryAt,
  );
}

/// The transient "Preparing your order…" status of a tool call
/// (`tool_call_progress` `acknowledged`, interaction/v1 §11). It never
/// means success.
@immutable
final class StarSphereToolProgressMessage {
  const StarSphereToolProgressMessage({
    required this.toolCallId,
    required this.tool,
    required this.message,
    this.acknowledgedAt,
  });

  final String toolCallId;
  final String tool;
  final LText message;
  final DateTime? acknowledgedAt;
}

/// Outcome of [StarSphereInteractionController.answer].
enum StarSphereAnswerStatus {
  /// 200: the view was updated (for `edit`: replaced by the new proposal).
  accepted,

  /// The request timed out; the outcome arrives as events. Not a failure.
  pending,

  /// Ignored: an answer for this interaction is already in flight.
  inFlight,

  /// Not sent: not answerable now (state, expiry, session, capability).
  notAllowed,

  /// Field issues (local check or 422); the user's values are kept.
  invalidValues,

  /// 409 `stale_revision`: the view was refreshed; re-render and let the
  /// user decide again. Never resubmitted automatically.
  staleRevision,

  /// 409 `interaction_not_answerable`: the view was refreshed.
  notAnswerable,

  /// 410 `interaction_expired`.
  expired,

  /// 410 `session_ended` / `session_expired`: every interaction closed.
  sessionEnded,

  /// 404: the interaction was dropped.
  notFound,

  /// 403 `capability_not_granted`: use the fallback confirmation card.
  capabilityNotGranted,

  /// 409 `assistant_busy` (`select` during a reply): retry when it ends.
  assistantBusy,

  /// Draft 9, 409 `not_invokable`: the platform will not run what is
  /// behind this `invoke` / `more` (nothing was sent to the provider).
  notInvokable,

  /// Draft 9, 429 `rate_limited` (`invoke` / `more`): the control is
  /// enabled again after [StarSphereAnswerResult.retryAfter]
  /// ([StarSphereInteraction.retryAt]). Never resent by the SDK.
  rateLimited,

  /// Draft 9, 409 `voice_session`: during a voice call lists, details and
  /// forms are display-only; the user says what they want.
  voiceSession,

  /// Any other refusal or failure ([StarSphereAnswerResult.code]).
  failed,
}

/// Result of an answer.
@immutable
final class StarSphereAnswerResult {
  const StarSphereAnswerResult(
    this.status, {
    this.code,
    this.retryable = false,
    this.issues = const [],
    this.view,
    this.retryAfter,
  });

  final StarSphereAnswerStatus status;

  /// The gateway's `error.code`, or a local code (`not_answerable`,
  /// `expired`, `not_editable`, `unknown_item`, `not_granted`,
  /// `no_session`, `in_flight`, `no_payload_version`, `offline`; Draft 9:
  /// `selection_bounds`, `no_form`, `rate_limited`).
  final String? code;

  /// With [StarSphereAnswerStatus.rateLimited]: how long `invoke` / `more`
  /// stay disabled (null when the gateway gave no `retry_after_seconds`:
  /// then there is no hold).
  final Duration? retryAfter;

  /// After an accepted `invoke` / `more`: what the platform started
  /// (`invoked {tool_call_id, status, interaction_id}`). The resulting
  /// document arrives as its own `interaction_presented`.
  InteractionInvoked? get invoked => view?.invoked;
  final bool retryable;
  final List<InteractionIssue> issues;

  /// The view after the answer (for `edit`: the new interaction; for
  /// `invoke` / `more`: the source interaction, with [invoked]).
  final InteractionView? view;

  bool get ok => status == StarSphereAnswerStatus.accepted;
}

/// A choice of a question that is no longer offered: the
/// platform refused it, or a newer revision dropped it. The card hides it
/// and names it ("«Family» is no longer available").
@immutable
final class StarSphereWithdrawnChoice {
  const StarSphereWithdrawnChoice({
    required this.questionId,
    required this.optionId,
    required this.label,
  });

  final String questionId;
  final String optionId;
  final LText label;
}

/// Keeps the session's interaction/v1 interactions (reviews, forms,
/// cards) and answers them through the platform (handoff §3–§7).
///
/// * Fed with session events by the SDK ([ingest]); bound to the session
///   with [attachSession] and [sessionEnded]. Interaction events are kept
///   only when the session was granted `interactions` ([enabled]).
/// * Keyed by `interaction_id`, in presentation order. A proposal that
///   supersedes another takes its place (the older one is hidden); older
///   cards stay, greyed by their `superseded` state.
/// * Copies of one interaction from events, `GET` and answers are merged by
///   sequence and state progress: a stale copy never moves it back.
/// * Every answer echoes the rendered `revision` (+ `payload_version`); at
///   most one answer per interaction is in flight. A `stale_revision`
///   refreshes the view and is never resubmitted.
///
/// * With a [snapshots] store, the last known view of each interaction is
///   kept per conversation on the device; reopening the conversation draws
///   the interactions of its earlier sessions as read-only chips
///   ([StarSphereInteraction.stored]). Nothing from the store is ever
///   answered: answers go only to live views from the platform.
///
/// **Draft 9** (contract §15, docs/sdk/DYNAMIC_INTERACTIONS.md):
///
/// * Standalone forms, details and receipts are kept only when the session
///   was granted their token ([grants]); otherwise they are dropped as any
///   unknown kind was before Draft 9.
/// * Who closes whom is the platform's decision (contract §15.3): it sends
///   `interaction_updated superseded` with a reason, and this controller
///   applies it. Nothing is closed locally because something else arrived,
///   so a detail leaves the list it was opened from open, a list leaves
///   reviews and forms open, and a receipt closes nothing.
/// * A receipt is history: it is never answerable, an update that would
///   end it is ignored, [sessionEnded] and a new session leave it as it
///   is, it is not expected in `?open=true`, and its snapshot is drawn
///   again unchanged.
/// * [selectMany], [selectAction], [invoke], [more], [submitForm] and
///   [cancel] refuse locally (no request) when the action is not in the
///   view's `answerable`, which is always the case for lists, details and
///   forms on a voice call's tool session. None of them can approve or arm
///   a review: they only ever send their own action.
///
/// Logs only ids, states, codes and counts: never documents, values or
/// text.
final class StarSphereInteractionController extends ChangeNotifier {
  StarSphereInteractionController({
    required this.api,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    this.reviewArmingDelay = const Duration(milliseconds: 1500),
    this.presentArmingDelay = const Duration(milliseconds: 1500),
    this.fromCall = false,
  }) : _diagnostics = diagnostics;

  final StarSphereInteractionApi api;

  /// The interactions of a voice call (`StarSphereCallInteractions`): its
  /// snapshots are written marked "from the call", and it never draws the
  /// conversation's stored snapshots itself (the chat's controller does,
  /// so each stored interaction has one chip).
  final bool fromCall;

  /// How long Confirm stays disabled after a revision replaced one the user
  /// had already answered ([StarSphereInteraction.reviewUpdated]).
  final Duration reviewArmingDelay;

  /// How long Confirm stays disabled after a review is first shown (an
  /// event or a restore), so a tap meant for something else cannot approve
  /// it (design "Confirm button": arming after present / update / restore).
  /// Zero turns it off.
  final Duration presentArmingDelay;
  final NexaDiagnostics _diagnostics;

  final Map<String, StarSphereInteraction> _entries = {};
  final Map<String, int> _sequence = {};
  final List<String> _order = [];
  final Set<String> _hidden = {};
  final Map<String, Timer> _timers = {};
  final Map<String, Timer> _armTimers = {};

  /// Interactions the user answered (`approve`, `reject`, `cancel`, `select`)
  /// at least once: a revision that replaces one of them for any reason
  /// other than the user's own `edit` is flagged
  /// [StarSphereInteraction.reviewUpdated].
  final Set<String> _answered = {};
  final Map<String, StarSphereToolProgressMessage> _progress = {};

  /// The last provider phrase per tool call, kept after the call finished
  /// (the history's activity line says what was done). Cleared on [reset].
  final Map<String, LText> _phrases = {};
  final Map<String, LText> _finishedPhrases = {};

  /// Local snapshots of interactions (per account and application; see
  /// [InteractionSnapshotStore]). Null keeps nothing on the device.
  InteractionSnapshotStore? snapshots;

  /// Which entity each receipt documents (shared by the chat's and the
  /// call's controllers; see [StarSphereReceiptEntities]). Written into the
  /// receipts' snapshots and read back from them.
  StarSphereReceiptEntities? get entities => _entities;
  StarSphereReceiptEntities? _entities;
  set entities(StarSphereReceiptEntities? value) {
    if (identical(value, _entities)) return;
    _entities?.removeListener(_onEntities);
    _entities = value;
    value?.addListener(_onEntities);
  }

  /// A receipt's entity became known (its result arrived after it): store
  /// it with the receipt and redraw.
  void _onEntities() {
    if (_disposed) return;
    _schedulePersist();
    _notify();
  }

  /// The conversation the current interactions belong to (snapshots are
  /// kept per conversation). Set by the client.
  String? Function()? conversation;

  /// Read-only views of earlier sessions, from [snapshots].
  final Map<String, StarSphereInteraction> _stored = {};
  final List<String> _storedOrder = [];
  String? _storedFor;

  /// Interactions that already showed the "restored" notice.
  final Set<String> _restoredNoticed = {};
  bool _persistQueued = false;
  String? _persistedSignature;

  /// Conversations whose data the user deleted: never written again.
  final Set<String> _forgotten = {};

  String? _sessionId;
  bool _granted = false;
  bool _fallback = false;
  bool _disposed = false;
  Set<String> _grantedTokens = const {};

  /// The 429 hold of `invoke` / `more` for this session (the platform's
  /// limit is per session).
  DateTime? _rateLimitedUntil;
  Timer? _rateTimer;

  /// Every `granted_capabilities` token of the session these interactions
  /// belong to (the chat session, or a voice call's tool session: they
  /// negotiate separately). Empty before a session.
  ///
  /// The platform never sends a member the session did not negotiate;
  /// renderers that want to be defensive draw a Draft 9 member only when
  /// its token is here (e.g. `fact.typed` with
  /// [InteractionCapabilities.values]).
  Set<String> get grantedTokens => _grantedTokens;

  /// Whether the session was granted [token] (an
  /// [InteractionCapabilities] constant).
  bool grants(String token) => _grantedTokens.contains(token);

  /// Draft 9: `invoke` / `more` are held for this session until then after
  /// a 429 `rate_limited` (device clock); null when not held.
  DateTime? get rateLimitedUntil {
    final at = _rateLimitedUntil;
    return at != null && clock.now().isBefore(at) ? at : null;
  }

  /// Server clock minus device clock, the largest seen this session (the
  /// freshest event; replays are older). Zero before any event.
  Duration? _skew;

  /// The session interactions belong to (null when none).
  String? get sessionId => _sessionId;

  /// The session was granted `interactions` and no route refused it since:
  /// render interaction events. Otherwise the confirmation card
  /// (`ui_presented`) is the path.
  bool get enabled => _granted && !_fallback;

  /// The platform refused the capability (403 `capability_not_granted`):
  /// fall back to the confirmation card.
  bool get capabilityFallback => _fallback;

  /// Server time minus device time (for countdowns).
  Duration get serverSkew => _skew ?? Duration.zero;

  // ------------------------------------------------------- connection

  bool _online = true;
  bool _resyncing = false;
  int _onlineGen = 0;
  int _resyncAttempts = 0;
  Timer? _resyncRetry;
  ValueListenable<bool>? _onlineSource;

  /// Sources bound before the current one (a second chat view on the same
  /// controller): when the newest goes away the previous one is followed
  /// again.
  final List<ValueListenable<bool>> _onlineStack = [];

  /// The conversation's connection is down: nothing can be answered (no
  /// answer is queued or sent later). Show the offline banner.
  bool get offline => !_online;

  /// The connection is back and the open interactions are being re-read
  /// (`GET …?open=true`): answers stay unavailable until that finished.
  bool get resyncing => _online && _resyncing;

  /// Answers may be sent now: connected, and re-read after a reconnect.
  bool get answersAvailable => _online && !_resyncing;

  /// Follows [source] (true = connected) for [offline] / [resyncing]; null
  /// unbinds every source and behaves as connected. Bound by the surface's
  /// [StarSphereActiveInteractionController]: the chat binds its stream's
  /// connection, a call its tool session's stream.
  void bindOnline(ValueListenable<bool>? source) {
    if (source == null) _onlineStack.clear();
    _follow(source);
  }

  /// Unbinds [source]; the source bound before it (if any) is followed
  /// again.
  void unbindOnline(ValueListenable<bool> source) {
    if (identical(source, _onlineSource)) {
      _follow(_onlineStack.isEmpty ? null : _onlineStack.removeLast());
    } else {
      _onlineStack.removeWhere((s) => identical(s, source));
    }
  }

  void _follow(ValueListenable<bool>? source) {
    if (identical(source, _onlineSource)) return;
    final previous = _onlineSource;
    previous?.removeListener(_onOnlineSource);
    if (source != null && previous != null) {
      _onlineStack
        ..removeWhere((s) => identical(s, source) || identical(s, previous))
        ..add(previous);
    }
    _onlineSource = source;
    // Bound and unbound while widgets build or unmount: never notify
    // synchronously from here.
    if (source == null) {
      _onlineGen++;
      _resyncRetry?.cancel();
      _resyncRetry = null;
      final changed = !_online || _resyncing;
      _online = true;
      _resyncing = false;
      if (changed) scheduleMicrotask(_notify);
      return;
    }
    source.addListener(_onOnlineSource);
    if (!source.value && _online) {
      // Offline from the start: nothing to re-read yet.
      _onlineGen++;
      _online = false;
      _resyncing = false;
    } else if (source.value != _online) {
      scheduleMicrotask(_onOnlineSource);
    }
  }

  void _onOnlineSource() {
    final s = _onlineSource;
    if (s != null) unawaited(setOnline(s.value));
  }

  /// The connection went down ([online] false) or came back. Going down
  /// disables every answer at once. Coming back re-reads the open
  /// interactions first (a review may have changed, closed or expired
  /// meanwhile), then enables answers with the Confirm arming hold, so
  /// nothing is ever answered on data from before the gap.
  Future<void> setOnline(bool online) async {
    if (_disposed) return;
    if (!online) {
      if (!_online) return;
      _onlineGen++;
      _resyncRetry?.cancel();
      _resyncRetry = null;
      _online = false;
      _resyncing = false;
      _diagnostics.record('chat.interactions_offline', {
        'open': _openIds().length,
      });
      _notify();
      return;
    }
    if (_online) return;
    _online = true;
    _resyncing = true;
    _resyncAttempts = 0;
    _notify();
    await _resync(++_onlineGen);
  }

  Future<void> _resync(int gen) async {
    final ok = await _reread();
    if (gen != _onlineGen || _disposed) return;
    if (!ok) {
      // Still connected but the re-read failed: try again; answers stay
      // off meanwhile (the platform's state is not known).
      _resyncAttempts++;
      final wait = Duration(seconds: 2 * _resyncAttempts);
      _resyncRetry = Timer(
        wait > const Duration(seconds: 15) ? const Duration(seconds: 15) : wait,
        () {
          _resyncRetry = null;
          if (gen == _onlineGen && _online) unawaited(_resync(gen));
        },
      );
      return;
    }
    _resyncing = false;
    var armed = 0;
    for (final id in _openIds()) {
      final e = _entries[id];
      if (e != null &&
          e.view.kind == InteractionKind.proposal &&
          e.view.answerable.contains(InteractionAction.approve)) {
        _arm(id, presentArmingDelay);
        armed++;
      }
    }
    _diagnostics.record('chat.interactions_online', {
      'open': _openIds().length,
      'rearmed': armed,
    });
    _notify();
  }

  /// Visible interactions still open locally. Never a receipt: it is
  /// history, and the platform does not list it as open.
  List<String> _openIds() => [
    for (final id in _order)
      if (!_hidden.contains(id))
        if (_entries[id] case final e?)
          if (!e.view.isTerminal && !e.closedLocally && !e.view.kind.isHistory)
            id,
  ];

  /// `GET …?open=true`, then `GET …/{id}` for every interaction open here
  /// that the platform no longer lists (it closed while offline). False
  /// when a read failed.
  Future<bool> _reread() async {
    final sid = _sessionId;
    // Nothing open here: what was presented meanwhile is replayed by the
    // stream from its cursor; no read needed.
    if (sid == null || !enabled || _openIds().isEmpty) return true;
    final List<InteractionView> views;
    try {
      views = await api.openInteractions(sid);
    } on StarSphereInteractionException catch (e) {
      _onRouteError(e, op: 'resync');
      return e.code == 'capability_not_granted' ||
          e.code == 'session_ended' ||
          e.code == 'session_expired';
    } on NexaException catch (e) {
      _diagnostics.record('chat.interactions_resync_failed', {
        ...nexaErrorFields(e),
      });
      return false;
    } on Object catch (e) {
      // Anything else: a failed read (retried), never answers left off.
      _diagnostics.record('chat.interactions_resync_failed', {
        'type': e.runtimeType.toString(),
      });
      return false;
    }
    if (_sessionId != sid || _disposed) return false;
    final listed = {for (final v in views) v.interactionId};
    for (final v in views) {
      _upsert(v);
    }
    var ok = true;
    for (final id in _openIds()) {
      if (listed.contains(id)) continue;
      final v = await refresh(id);
      if (v == null && _entries.containsKey(id)) ok = false;
    }
    return ok;
  }

  /// The visible interactions, oldest first (superseded proposals left
  /// out; superseded cards kept, to be greyed). Stored snapshots of earlier
  /// sessions come first; a live view of the same id replaces its snapshot.
  List<StarSphereInteraction> get interactions {
    final replaced = {
      for (final e in [..._entries.values, ..._stored.values])
        if (e.view.kind == InteractionKind.proposal) ?e.view.supersedes,
    };
    return [
      for (final id in _storedOrder)
        if (!_entries.containsKey(id) && !replaced.contains(id)) ?_stored[id],
      for (final id in _order)
        if (!_hidden.contains(id)) ?_entries[id],
    ];
  }

  /// One interaction by id (also a hidden one or a stored snapshot), or
  /// null.
  StarSphereInteraction? interaction(String interactionId) =>
      _entries[interactionId] ?? _stored[interactionId];

  /// Whether ending [sessionId] would close something the user can still
  /// answer, or cut an approved operation: a question, a form or a review.
  /// A list to pick from is not work.
  ///
  /// A question of a delivered message ([delivered], by tool call) waits on
  /// the platform and is presented again: it needs no session either.
  bool hasOpenWork(
    String sessionId, {
    bool Function(String toolCallId)? delivered,
  }) =>
      _sessionId == sessionId &&
      _entries.values.any(
        (e) =>
            !e.closedLocally &&
            !(e.view.outcome?.isRecorded ?? false) &&
            !(e.view.kind == InteractionKind.question &&
                (delivered?.call(e.view.toolCallId) ?? false)) &&
            e.view.kind != InteractionKind.cards &&
            !e.view.kind.isHistory &&
            switch (e.view.state) {
              InteractionState.pending ||
              InteractionState.presented ||
              InteractionState.approved ||
              InteractionState.executing => true,
              _ => false,
            },
      );

  /// The interactions of a tool call, oldest first.
  List<StarSphereInteraction> forToolCall(String toolCallId) => [
    for (final e in interactions)
      if (e.view.toolCallId == toolCallId) e,
  ];

  /// Transient progress messages, by tool call.
  Map<String, StarSphereToolProgressMessage> get progressMessages =>
      Map.unmodifiable(_progress);

  /// The last provider phrase of [toolCallId] (`tool_call_progress`: the
  /// `finished` phrase when it carried one, else the `acknowledged` one),
  /// kept after the call finished; null when the provider sent none.
  LText? lastProgressPhrase(String toolCallId) => _phrases[toolCallId];

  /// What the provider said when [toolCallId] finished; null when it said
  /// nothing then (what it said while working is over).
  LText? finishedPhrase(String toolCallId) => _finishedPhrases[toolCallId];

  // ------------------------------------------------------------ session

  /// A session started (or was joined): bind to it. [grantedTokens] are its
  /// `granted_capabilities`. With `interactions` granted, the open
  /// interactions are restored (`GET …/interactions?open=true`).
  Future<void> attachSession(
    String sessionId, {
    required Set<String> grantedTokens,
  }) async {
    if (_sessionId != sessionId) {
      // A renewed session does not inherit the old one's interactions
      // (contract §10): they stay on screen, closed. Sequences restart.
      _closeAll(reason: 'session_ended');
      _sequence.clear();
      _progress.clear();
      _skew = null;
      _clearRateLimit();
    }
    // What was on screen before this session: a view the restore brings
    // back that is not among these was restored (notice).
    final known = _entries.keys.toSet();
    _sessionId = sessionId;
    _granted = grantedTokens.contains(InteractionCapabilities.base);
    _grantedTokens = Set.unmodifiable(grantedTokens);
    _fallback = false;
    _diagnostics.record('chat.interactions_session', {
      'granted': _granted,
      'renderers': grantedTokens
          .where((t) => t.startsWith('${InteractionCapabilities.base}.'))
          .length,
    });
    _notify();
    await loadSnapshots();
    if (_sessionId != sessionId) return;
    if (_granted) await restore(knownBefore: known);
  }

  /// Draws the stored snapshots of [conversationId] (default: the current
  /// conversation) as read-only chips. Once per conversation; a no-op
  /// without a [snapshots] store.
  Future<void> loadSnapshots([String? conversationId]) async {
    final store = snapshots;
    final cid = conversationId ?? conversation?.call();
    if (fromCall || store == null || cid == null || cid == _storedFor) return;
    _storedFor = cid;
    final List<InteractionSnapshot> list;
    try {
      list = await store.load(cid);
    } on Object catch (e) {
      if (_storedFor == cid) _storedFor = null; // try again next time
      _diagnostics.record('chat.interaction_snapshots_failed', {
        'op': 'load',
        'error': e.runtimeType.toString(),
      });
      return;
    }
    if (_disposed || _storedFor != cid) return;
    _stored.clear();
    _storedOrder.clear();
    for (final s in list) {
      final id = s.interactionId;
      if (_entries.containsKey(id) || _stored.containsKey(id)) continue;
      // Still waiting when the app last saw it: it ended with its session
      // (as the in-process end shows it).
      // A receipt is history: it did not end with its session, so it is
      // drawn again exactly as it was.
      final history = s.view.kind.isHistory;
      // A form or question the user already sent stays sent: the platform
      // keeps it `presented` until its tool resumes, and the session's end
      // must not relabel the answer as cancelled.
      final waiting =
          !history &&
          s.view.outcome?.submitted == null &&
          (s.view.state == InteractionState.pending ||
              s.view.state == InteractionState.presented);
      _stored[id] = StarSphereInteraction(
        view: s.view.copyWith(
          answerable: const {},
          state: waiting ? InteractionState.cancelled : null,
          reason: waiting ? 'session_ended' : null,
        ),
        closedLocally: !history,
        firstSeenAt: s.seenAt,
        stored: true,
        fromCall: s.fromCall,
      );
      if (s.entity case final ref?) {
        _entities?.remember(s.view.toolCallId, ref);
      }
      _storedOrder.add(id);
    }
    _diagnostics.record('chat.interaction_snapshots_loaded', {
      'count': _stored.length,
    });
    if (_stored.isNotEmpty) _notify();
  }

  /// The user deleted the local data of [conversationIds] (null: all of
  /// it): what is on screen for them is never written to [snapshots]
  /// again, and their stored chips go.
  void forgetSnapshots([Set<String>? conversationIds]) {
    final current = conversation?.call();
    final ids = conversationIds ?? {?current};
    _forgotten.addAll(ids);
    if (_storedFor != null && ids.contains(_storedFor)) {
      _stored.clear();
      _storedOrder.clear();
      _notify();
    }
  }

  /// The user opened a restored interaction (or answered it): the notice
  /// goes, and a review's Confirm is held again before it can approve.
  void acknowledgeRestored(String interactionId) {
    final e = _entries[interactionId];
    if (e == null || !e.restored) return;
    _entries[interactionId] = e.copyWith(restored: false);
    if (e.view.kind == InteractionKind.proposal &&
        e.view.answerable.contains(InteractionAction.approve)) {
      _arm(interactionId, presentArmingDelay);
    }
    _notify();
  }

  /// The session ended (event, host end, expiry): interactions end with it
  /// (contract §10). `pending`/`presented` become `cancelled`
  /// (`session_ended`); an approval already `approved`/`executing` keeps its
  /// state (its outcome is on the provider's side) but nothing can be
  /// answered any more. Receipts are left as they are (history: contract
  /// §15.2).
  void sessionEnded([String? sessionId]) {
    if (sessionId != null && _sessionId != null && sessionId != _sessionId) {
      return;
    }
    _closeAll(reason: 'session_ended');
    _progress.clear();
    _notify();
  }

  /// Forgets everything (new conversation, sign-out). The current
  /// conversation's snapshots are written first.
  void reset() {
    _persistSnapshots();
    _stored.clear();
    _storedOrder.clear();
    _storedFor = null;
    _restoredNoticed.clear();
    _persistedSignature = null;
    _clearAll();
    _sessionId = null;
    _granted = false;
    _grantedTokens = const {};
    _fallback = false;
    _skew = null;
    _clearRateLimit();
    _notify();
  }

  void _clearRateLimit() {
    _rateTimer?.cancel();
    _rateTimer = null;
    _rateLimitedUntil = null;
  }

  void _clearAll() {
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final t in _armTimers.values) {
      t.cancel();
    }
    _armTimers.clear();
    _answered.clear();
    _simulators.clear();
    _withdrawn.clear();
    _bypassed.clear();
    _tie.value = null;
    _entries.clear();
    _sequence.clear();
    _order.clear();
    _hidden.clear();
    _progress.clear();
    _phrases.clear();
    _finishedPhrases.clear();
  }

  void _closeAll({required String reason}) {
    var n = 0;
    for (final MapEntry(:key, :value) in _entries.entries.toList()) {
      if (value.view.isTerminal || value.closedLocally) continue;
      // A receipt never ends with its session.
      if (value.view.kind.isHistory) continue;
      // A simulated dev fixture belongs to no session.
      if (_simulators.containsKey(key)) continue;
      final s = value.view.state;
      final cancel =
          value.view.outcome?.submitted == null &&
          (s == InteractionState.pending || s == InteractionState.presented);
      _entries[key] = value.copyWith(
        view: value.view.copyWith(
          state: cancel ? InteractionState.cancelled : null,
          reason: cancel ? reason : null,
          answerable: const {},
        ),
        closedLocally: true,
        clearAnswering: true,
        awaitingOutcome: false,
      );
      _timers.remove(key)?.cancel();
      n++;
    }
    if (n > 0) {
      _diagnostics.record('chat.interactions_closed', {
        'count': n,
        'reason': reason,
      });
    }
  }

  // ------------------------------------------------------------- events

  /// Feeds a session event. Interaction events are applied only when
  /// [enabled]; progress, reply and session events maintain the progress
  /// messages and the session end.
  void ingest(ConversationEvent e) {
    if (_sessionId != null && e.sessionId.value != _sessionId) return;
    _noteSkew(e.occurredAt);
    switch (e) {
      case InteractionPresentedEvent():
        if (!enabled) return;
        final view = e.view;
        if (view == null) {
          // Ids only: an event that could not be read is never silent.
          _diagnostics.record('chat.interaction_dropped', {
            'interaction_id': e.interactionId,
            'reason': 'unreadable',
            'seq': e.sequence,
          });
          return;
        }
        if (_upsert(view, sequence: e.sequence)) {
          _diagnostics.record('chat.interaction_presented', {
            'interaction_id': view.interactionId,
            'kind': view.kind.name,
            'revision': view.revision,
            'state': view.state.wire,
            'seq': e.sequence,
          });
          _notify();
          _readMissingDocument(view.interactionId);
        }
      case InteractionUpdatedEvent(:final interactionId, :final payload):
        if (!enabled) return;
        final entry = _entries[interactionId];
        if (entry == null) {
          // Not seen (e.g. before a restore): fetch it when still open.
          if (e.state.isOpen) unawaited(_fetchUnknown(interactionId));
          return;
        }
        // A receipt is never superseded, cancelled or expired (contract
        // §15.2): an update that would end it is not applied.
        if (entry.view.kind.isHistory && e.state.isTerminal) return;
        final was = entry.view.state;
        if (_upsert(entry.view.applyUpdate(payload), sequence: e.sequence)) {
          _diagnostics.record('chat.interaction_updated', {
            'interaction_id': interactionId,
            'state': e.state.wire,
            'reason': payload['reason'] is String ? payload['reason'] : null,
            'seq': e.sequence,
          });
          _notify();
          // Presented while still `pending` (answerable: []), now
          // `presented`: the update names no answerable set, so read the
          // view once to learn what the user may answer.
          if (was == InteractionState.pending &&
              e.state == InteractionState.presented &&
              payload['answerable'] is! List) {
            unawaited(refresh(interactionId));
          } else {
            _readMissingDocument(interactionId);
          }
        }
      case ToolCallProgressEvent(:final toolCallId, :final tool):
        final text = e.messageText;
        if (text != null && (e.isAcknowledged || e.isFinished)) {
          _phrases[toolCallId] = text;
          if (e.isFinished) _finishedPhrases[toolCallId] = text;
        }
        if (e.isAcknowledged && text != null) {
          _progress[toolCallId] = StarSphereToolProgressMessage(
            toolCallId: toolCallId,
            tool: tool,
            message: text,
            acknowledgedAt: e.ackAt,
          );
          _notify();
        } else if (e.isFinished &&
            (_progress.remove(toolCallId) != null || text != null)) {
          _notify();
        }
      case ContractToolCallEvent(:final phase, :final call):
        final id = call['tool_call_id'];
        if ((phase == 'tool_call_completed' || phase == 'tool_call_failed') &&
            id is String &&
            _progress.remove(id) != null) {
          _notify();
        }
      case AssistantTextDeltaEvent() || AssistantMessageCompletedEvent():
        // The assistant reply arrived: the status has done its job.
        if (_progress.isNotEmpty) {
          _progress.clear();
          _notify();
        }
      case SessionEndedEvent(:final sessionId):
        sessionEnded(sessionId.value);
      default:
        break;
    }
  }

  void _noteSkew(DateTime occurredAt) {
    final offset = occurredAt.difference(clock.now());
    final current = _skew;
    if (current != null && offset <= current) return;
    _skew = offset;
    // Countdowns computed with an older estimate (or none, after a
    // restore) follow the better one.
    for (final MapEntry(:key, :value) in _entries.entries.toList()) {
      if (value.localExpiresAt == null || value.view.isTerminal) continue;
      _entries[key] = value.copyWith(localExpiresAt: _localExpiry(value.view));
      _schedule(key);
    }
  }

  /// Fetches an interaction this controller has not seen (an update before
  /// its presentation, or the successor a view points to). Failures are
  /// ignored: its own events still come.
  Future<void> _fetchUnknown(String interactionId) async {
    final sid = _sessionId;
    if (sid == null || !enabled || _fetching.contains(interactionId)) return;
    _fetching.add(interactionId);
    try {
      final view = await api.interaction(sid, interactionId);
      if (_sessionId != sid || _disposed) return;
      if (_upsert(view)) _notify();
    } on Object {
      // StarSphereInteractionException or NexaException: wait for events.
    } finally {
      _fetching.remove(interactionId);
    }
  }

  final Set<String> _fetching = {};

  /// Kinds kept only when the session negotiated their token (Draft 9,
  /// and Draft 10's `question`).
  static const Set<InteractionKind> _draft9Kinds = {
    InteractionKind.form,
    InteractionKind.detail,
    InteractionKind.receipt,
    InteractionKind.question,
  };

  /// Interactions whose missing document was already asked for.
  final Set<String> _documentRead = {};

  /// Presented (no longer pending) but still without a document: read the
  /// view once, so the loading skeleton does not stay.
  void _readMissingDocument(String id) {
    final e = _entries[id];
    if (e == null ||
        e.view.document != null ||
        e.view.state != InteractionState.presented ||
        !_documentRead.add(id)) {
      return;
    }
    unawaited(refresh(id));
  }

  /// Merges [view] into its entry. Returns false when it was stale.
  bool _upsert(InteractionView view, {int? sequence}) {
    if (view.kind == InteractionKind.unknown) {
      _diagnostics.record('chat.interaction_dropped', {
        'interaction_id': view.interactionId,
        'reason': 'unknown_kind',
      });
      return false;
    }
    // Draft 9 document kinds only for a session that negotiated them (the
    // platform sends no other; before Draft 9 these kinds were unknown).
    if (_draft9Kinds.contains(view.kind) &&
        !grants(InteractionCapabilities.forKind(view.kind)!) &&
        !_simulators.containsKey(view.interactionId)) {
      _diagnostics.record('chat.interaction_dropped', {
        'interaction_id': view.interactionId,
        'reason': 'kind_not_granted',
        'kind': view.kind.name,
      });
      return false;
    }
    final id = view.interactionId;
    final existing = _entries[id];
    if (existing != null) {
      final lastSeq = _sequence[id];
      if (sequence != null && lastSeq != null && sequence <= lastSeq) {
        return false; // replayed or out of order
      }
      final old = existing.view;
      if (view.revision < old.revision) return false;
      final oldRank = InteractionLifecycle.rank(old.state);
      final newRank = InteractionLifecycle.rank(view.state);
      if (newRank < oldRank) return false;
      if (old.isTerminal && view.state != old.state) return false;
      var merged = view.document == null && old.document != null
          ? view.copyWith(document: old.document)
          : view;
      // A recorded answer is recorded once (contract §2.3, §15.2): a later
      // full view of the same revision without it (a re-delivered
      // presentation) never reopens what the user answered.
      if ((old.outcome?.isRecorded ?? false) &&
          !(merged.outcome?.isRecorded ?? false) &&
          merged.revision == old.revision) {
        merged = merged.copyWith(outcome: old.outcome, answerable: const {});
      }
      final revised =
          view.revision > old.revision &&
          _answered.contains(id) &&
          existing.answering != InteractionAction.edit;
      final changed =
          merged.kind == InteractionKind.proposal &&
          view.revision > old.revision &&
          starSphereValuesDiffer(old.document, merged.document);
      _entries[id] = existing.copyWith(
        view: existing.closedLocally
            ? merged.copyWith(answerable: const {})
            : merged,
        awaitingOutcome: existing.awaitingOutcome && merged.state == old.state,
        // It ended while an answer was on its way (a list replaced by its
        // next page): the spinner has nothing left to wait for.
        clearBusy: merged.isTerminal,
        localExpiresAt: _localExpiry(merged),
        valuesChangedRevision: changed ? merged.revision : null,
        changedValues: changed
            ? starSphereChangedValues(old.document, merged.document)
            : null,
      );
      if (revised) {
        _markReviewUpdated(id, replaced: id);
      } else if (merged.kind == InteractionKind.proposal &&
          !old.answerable.contains(InteractionAction.approve) &&
          merged.answerable.contains(InteractionAction.approve)) {
        // First answerable now (shown while pending): the same hold.
        _arm(id, presentArmingDelay);
      } else if (merged.kind == InteractionKind.proposal &&
          view.revision > old.revision) {
        // A newer revision of a review the user has not answered: what
        // Confirm would approve changed under them, so it is held again.
        _arm(id, presentArmingDelay);
      }
    } else {
      final older = _predecessorOf(view);
      final before = older == null ? null : _entries[older]?.view;
      final changed =
          view.kind == InteractionKind.proposal &&
          before != null &&
          before.kind == InteractionKind.proposal &&
          starSphereValuesDiffer(before.document, view.document);
      _entries[id] = StarSphereInteraction(
        view: view,
        localExpiresAt: _localExpiry(view),
        valuesChangedRevision: changed ? view.revision : null,
        changedValues: changed
            ? starSphereChangedValues(before.document, view.document)
            : const {},
        firstSeenAt: _stored[id]?.firstSeenAt ?? clock.now().toUtc(),
        fromCall: fromCall,
        retryAt: rateLimitedUntil,
      );
      _place(view);
      _replaceWaitingQuestion(view);
      if (older != null && view.kind == InteractionKind.question) {
        _carryQuestionDraft(older, id);
      }
      if (older != null && _replacesAnswered(older)) {
        _markReviewUpdated(id, replaced: older);
      } else if (view.kind == InteractionKind.proposal &&
          view.answerable.contains(InteractionAction.approve)) {
        _arm(id, presentArmingDelay);
      }
    }
    if (sequence != null) _sequence[id] = sequence;
    _hideSuperseded(view);
    _schedule(id);
    // Superseded by a revision not seen yet (a stale answer, an approve
    // that came back re-priced): fetch it so the user sees what to answer.
    final newer = view.supersededBy;
    if (newer != null && !_entries.containsKey(newer)) {
      unawaited(_fetchUnknown(newer));
    }
    return true;
  }

  /// A question of a delivered message that was not answered waits, and is
  /// presented again in the next session under a new id: the earlier copy
  /// (closed with its session) goes, so it is on screen once.
  void _replaceWaitingQuestion(InteractionView view) {
    final message = view.messageId;
    if (view.kind != InteractionKind.question || message == null) return;
    bool same(StarSphereInteraction e) =>
        e.id != view.interactionId &&
        e.view.kind == InteractionKind.question &&
        e.view.messageId == message &&
        e.view.toolCallId == view.toolCallId &&
        !(e.view.outcome?.isRecorded ?? false);
    for (final e in List.of(_entries.values)) {
      if (same(e)) _hidden.add(e.id);
    }
    final gone = {
      for (final e in _stored.values)
        if (same(e)) e.id,
    };
    gone.forEach(_stored.remove);
  }

  /// The interaction [view] replaces: its `supersedes`, else an entry whose
  /// `superseded_by` names it.
  String? _predecessorOf(InteractionView view) {
    final s = view.supersedes;
    if (s != null) return s;
    for (final MapEntry(:key, :value) in _entries.entries) {
      if (value.view.supersededBy == view.interactionId) return key;
    }
    return null;
  }

  /// Whether a revision replacing [older] replaces something the user had
  /// answered, and not by their own `edit` (an expected re-price).
  bool _replacesAnswered(String older) {
    if (!_answered.contains(older)) return false;
    final o = _entries[older];
    if (o == null) return true;
    // Only a review revision can be "updated": a review that closes a list,
    // detail or form the user answered (§15.3) is a new review.
    if (o.view.kind != InteractionKind.proposal) return false;
    if (o.answering == InteractionAction.edit) return false;
    return o.view.reason != 'edited';
  }

  /// Holds `approve` of [id] for [delay] (no notice).
  void _arm(String id, Duration delay) {
    if (delay <= Duration.zero) return;
    final e = _entries[id];
    if (e == null) return;
    final now = clock.now();
    _entries[id] = e.copyWith(
      confirmArmedAt: now.add(delay),
      confirmArmStartedAt: now,
    );
    _armTimers.remove(id)?.cancel();
    _armTimers[id] = Timer(delay, () {
      _armTimers.remove(id);
      _notify();
    });
  }

  /// Flags [id] as replacing an answered revision: the notice shows and
  /// `approve` waits [reviewArmingDelay] (never resubmitted).
  void _markReviewUpdated(String id, {required String replaced}) {
    final e = _entries[id];
    if (e == null || e.view.kind != InteractionKind.proposal) return;
    final now = clock.now();
    _entries[id] = e.copyWith(
      reviewUpdated: true,
      confirmArmedAt: now.add(reviewArmingDelay),
      confirmArmStartedAt: now,
    );
    _armTimers.remove(id)?.cancel();
    _armTimers[id] = Timer(reviewArmingDelay, () {
      _armTimers.remove(id);
      _notify();
    });
    _diagnostics.record('chat.interaction_review_updated', {
      'interaction_id': id,
      'replaced': replaced,
      'revision': e.view.revision,
    });
  }

  /// A new interaction goes last, unless it supersedes a visible proposal:
  /// then it takes that one's place (the user keeps their position).
  void _place(InteractionView view) {
    final id = view.interactionId;
    final older = view.supersedes;
    final at = older == null || !_inPlace(view.kind)
        ? -1
        : _order.indexOf(older);
    if (at >= 0 && _entries[older]?.view.kind == view.kind) {
      _order.insert(at, id);
    } else {
      _order.add(id);
    }
  }

  void _hideSuperseded(InteractionView view) {
    final id = view.interactionId;
    final older = view.supersedes;
    // Only a review replaces a review in place. Nothing else is ever
    // closed locally because something arrived (contract §15.3): the
    // platform's `interaction_updated superseded` says who closes whom.
    if (older != null && _inPlace(view.kind)) {
      final o = _entries[older];
      if (o != null && o.view.kind == view.kind) {
        _hidden.add(older);
        if (!o.view.isTerminal) {
          _entries[older] = o.copyWith(
            view: o.view.copyWith(
              state: InteractionState.superseded,
              supersededBy: id,
              answerable: const {},
            ),
          );
        }
        _timers.remove(older)?.cancel();
      }
    }
    final newer = view.supersededBy;
    if (newer != null &&
        _inPlace(view.kind) &&
        _entries[newer]?.view.kind == view.kind) {
      _hidden.add(id);
    }
  }

  /// A newer revision takes the older one's place (and hides it): a
  /// review, and a question ("the old card is replaced", never
  /// two copies).
  static bool _inPlace(InteractionKind kind) =>
      kind == InteractionKind.proposal || kind == InteractionKind.question;

  /// The view's `expires_at`; for a list or a detail without one, its
  /// document's own `expires_at` (Draft 9: the platform expires it then).
  DateTime? _localExpiry(InteractionView v) {
    final at =
        v.expiresAt ??
        switch (v.document) {
          final CardsDocument d => d.expiresAt,
          final DetailDocument d => d.expiresAt,
          _ => null,
        };
    return at?.subtract(serverSkew);
  }

  /// Rebuilds once when an open interaction's countdown reaches zero (the
  /// buttons disable; the platform's `expired` event follows).
  void _schedule(String id) {
    _timers.remove(id)?.cancel();
    final e = _entries[id];
    final left = e?.remaining();
    if (e == null ||
        left == null ||
        e.view.isTerminal ||
        e.closedLocally ||
        e.view.kind.isHistory) {
      return;
    }
    _timers[id] = Timer(left, () {
      _timers.remove(id);
      _notify();
    });
  }

  // ------------------------------------------------- surface diagnostics

  /// The SDK's surface put [interactionId] on screen (or changed its
  /// detent): `interaction.surface_shown {interaction_id, kind, detent,
  /// surface}`. With `chat.interaction_presented` a log tells "received
  /// but not on screen" from "shown". [detent] is `peek`, `sheet` or
  /// `focus`; [surface] is `chat` or `call`. Ids and names only.
  void noteSurfaceShown(
    String interactionId, {
    required String detent,
    required String surface,
  }) {
    _diagnostics.record('interaction.surface_shown', {
      'interaction_id': interactionId,
      'kind':
          (_entries[interactionId]?.view.kind ?? InteractionKind.unknown).name,
      'detent': detent,
      'surface': surface,
    });
  }

  /// The SDK's surface no longer shows [interactionId]:
  /// `interaction.surface_hidden {interaction_id, reason}`. [reason] is
  /// `minimised` (the user put it away; it is still open), `replaced`
  /// (another interaction took the surface), `ended` (it is no longer
  /// open) or `navigation` (the view went away). Never an answer.
  void noteSurfaceHidden(String interactionId, {required String reason}) {
    _diagnostics.record('interaction.surface_hidden', {
      'interaction_id': interactionId,
      'reason': reason,
    });
  }

  // ------------------------------------------------------------ restore

  /// `GET …/interactions?open=true` for the current session: renders each
  /// open interaction from its view (after an app restart, a resumed
  /// session or a reconnect). Returns how many were restored.
  ///
  /// An open view whose id is not in [knownBefore] (default: what is on
  /// screen now) was not on screen before: it is flagged
  /// [StarSphereInteraction.restored] (once per interaction), so the
  /// surface says so and a review comes back in Peek. Its Confirm is held
  /// as after any presentation; nothing is ever pre-armed.
  Future<int> restore({Set<String>? knownBefore}) async {
    final sid = _sessionId;
    if (sid == null || !enabled) return 0;
    final known = knownBefore ?? _entries.keys.toSet();
    try {
      final views = await api.openInteractions(sid);
      if (_sessionId != sid || _disposed) return 0;
      var n = 0;
      var notices = 0;
      for (final v in views) {
        if (!_upsert(v)) continue;
        n++;
        final id = v.interactionId;
        final e = _entries[id];
        if (e != null &&
            !known.contains(id) &&
            v.state.isOpen &&
            !v.kind.isHistory &&
            !e.closedLocally &&
            _restoredNoticed.add(id)) {
          _entries[id] = e.copyWith(restored: true);
          notices++;
        }
      }
      _diagnostics.record('chat.interactions_restored', {
        'count': n,
        'notices': notices,
      });
      _notify();
      return n;
    } on StarSphereInteractionException catch (e) {
      _onRouteError(e, op: 'restore');
      return 0;
    } on NexaException catch (e) {
      _diagnostics.record('chat.interactions_restore_failed', {
        ...nexaErrorFields(e),
      });
      return 0;
    }
  }

  /// `GET …/interactions/{id}`: replaces the view with the platform's.
  Future<InteractionView?> refresh(String interactionId) async {
    // A simulated interaction (dev fixtures) is not on the platform.
    if (_simulators.containsKey(interactionId)) {
      return _entries[interactionId]?.view;
    }
    final sid = _sessionId;
    if (sid == null || !enabled) return null;
    try {
      final view = await api.interaction(sid, interactionId);
      if (_sessionId != sid || _disposed) return null;
      _upsert(view);
      _notify();
      return view;
    } on StarSphereInteractionException catch (e) {
      _onRouteError(e, op: 'refresh', interactionId: interactionId);
      return null;
    } on NexaException catch (e) {
      _diagnostics.record('chat.interaction_refresh_failed', {
        'interaction_id': interactionId,
        ...nexaErrorFields(e),
      });
      return null;
    }
  }

  void _onRouteError(
    StarSphereInteractionException e, {
    required String op,
    String? interactionId,
  }) {
    _diagnostics.record('chat.interaction_route_refused', {
      'op': op,
      'interaction_id': ?interactionId,
      'status': e.status,
      'code': e.code,
    });
    switch (e.code) {
      case 'capability_not_granted':
        _fallback = true;
      case 'session_ended' || 'session_expired':
        _closeAll(reason: 'session_ended');
      case 'interaction_not_found':
        if (interactionId != null) _drop(interactionId);
    }
    _notify();
  }

  void _drop(String id) {
    _simulators.remove(id);
    _withdrawn.remove(id);
    _entries.remove(id);
    _sequence.remove(id);
    _order.remove(id);
    _hidden.remove(id);
    _timers.remove(id)?.cancel();
    _armTimers.remove(id)?.cancel();
    _answered.remove(id);
  }

  // ----------------------------------------------- questions (§16)

  /// Answers of simulated interactions (dev fixtures), by id: answered
  /// locally, never sent, never stored.
  final Map<String, Future<InteractionView> Function(InteractionAnswer)>
  _simulators = {};

  /// Choices the platform refused or a newer revision no longer offers, by
  /// question interaction.
  final Map<String, List<StarSphereWithdrawnChoice>> _withdrawn = {};

  /// Open questions the user wrote something else after (the waiting
  /// strip shows for them).
  final Set<String> _bypassed = {};

  final ValueNotifier<String?> _tie = ValueNotifier(null);

  /// DEV ONLY / SIMULATED: shows [view] as if the platform had presented
  /// it, whatever the session negotiated, and answers it with [answer]
  /// instead of the answer route (no network). It is never written to the
  /// snapshot store and never re-read from the platform. Used by
  /// `StarSphereQuestionFixtures`; never call it with real data.
  void presentSimulated(
    InteractionView view, {
    required Future<InteractionView> Function(InteractionAnswer answer) answer,
  }) {
    if (_disposed) return;
    _simulators[view.interactionId] = answer;
    if (_upsert(view)) {
      _diagnostics.record('chat.interaction_simulated', {
        'interaction_id': view.interactionId,
        'kind': view.kind.name,
      });
      _notify();
    }
  }

  /// DEV ONLY / SIMULATED: applies an `interaction_updated` payload to a
  /// simulated interaction (a fixture's expiry, supersession, …).
  void updateSimulated(String interactionId, Map<String, Object?> update) {
    final e = _entries[interactionId];
    if (e == null || !_simulators.containsKey(interactionId)) return;
    if (_upsert(e.view.applyUpdate(update))) _notify();
  }

  /// Whether [interactionId] is a simulated (dev fixture) interaction.
  bool isSimulated(String interactionId) =>
      _simulators.containsKey(interactionId);

  /// Whether [interactionId] is a question the user can still answer
  /// (presented, not answered, not ended, not expired on this device).
  bool _questionOpen(String interactionId) {
    final e = _entries[interactionId];
    return e != null &&
        !_hidden.contains(interactionId) &&
        e.view.kind == InteractionKind.question &&
        e.view.document is QuestionDocument &&
        !e.view.isTerminal &&
        !e.closedLocally &&
        !(e.view.outcome?.isRecorded ?? false) &&
        !e.isExpired();
  }

  /// The open questions of this conversation, oldest first.
  List<StarSphereInteraction> get openQuestions => [
    for (final id in _order)
      if (_questionOpen(id)) _entries[id]!,
  ];

  /// The open question the waiting strip names: the newest one the user
  /// wrote something else after ([noteUserMessage]), or one that came back
  /// open with a reopened conversation ([StarSphereInteraction.restored]);
  /// null when none.
  StarSphereInteraction? get waitingQuestion {
    for (final e in openQuestions.reversed) {
      if (_bypassed.contains(e.id) || e.restored) return e;
    }
    return null;
  }

  /// The user sent an ordinary message (not an answer): the questions open
  /// now are still waiting, and the strip above the composer says so. The
  /// message never answers them.
  void noteUserMessage() {
    var changed = false;
    for (final e in openQuestions) {
      changed = _bypassed.add(e.id) || changed;
    }
    if (changed) _notify();
  }

  /// The question the composer answers (the user tapped the card's hint or
  /// the waiting strip), or null: then a typed message is an ordinary
  /// message. Untied by itself when that question is no longer open.
  ValueListenable<String?> get composerTie => _tie;

  /// Ties the composer to question [interactionId] (only one with a text
  /// question open). Returns whether it is tied.
  bool tieComposer(String interactionId) {
    if (!_questionOpen(interactionId) ||
        textQuestionOf(interactionId) == null) {
      return false;
    }
    _tie.value = interactionId;
    return true;
  }

  /// The ✕ of the composer's question bar: what is typed is an ordinary
  /// message again.
  void untieComposer() => _tie.value = null;

  /// The text question a typed answer goes to: the first text question of
  /// [interactionId] without an answer in its draft, else its first text
  /// question; null when it has none (choices are answered on the card).
  InteractionQuestion? textQuestionOf(String interactionId) {
    final e = _entries[interactionId];
    final q = e?.view.question;
    if (q == null) return null;
    final draft = e!.lastValues ?? const <String, Object?>{};
    InteractionQuestion? first;
    for (final x in q.questions) {
      if (x.type != InteractionQuestionType.text) continue;
      first ??= x;
      if (!x.isAnswered(draft[x.id])) return x;
    }
    return first;
  }

  /// The user's unsent answers of question [interactionId] ("your answers
  /// are kept"): kept on the controller, so they survive the card being
  /// scrolled away, the surface remounting and a refused answer. Nothing
  /// is sent and nothing is notified. Never log them.
  void keepDraft(String interactionId, Map<String, Object?> values) {
    final e = _entries[interactionId];
    if (e == null || e.answering != null) return;
    _entries[interactionId] = e.copyWith(lastValues: Map.of(values));
  }

  /// The choices of [interactionId] that are no longer offered (refused by
  /// the platform, or gone from the newer revision): hidden on the card
  /// with "no longer available".
  List<StarSphereWithdrawnChoice> withdrawnChoices(String interactionId) =>
      _withdrawn[interactionId] ?? const [];

  /// Sends question [interactionId]'s answers: `submit {revision, values}`
  /// (contract §16.4). Checked locally first; issues and a network failure keep
  /// the values ([StarSphereInteraction.lastValues]); a retry sends the
  /// same values for the same revision. Never an approval.
  Future<StarSphereAnswerResult> submitQuestion(
    String interactionId,
    Map<String, Object?> values,
  ) => answer(interactionId, InteractionAction.submit, values: values);

  /// Skips question [interactionId] (when the platform accepts `cancel`):
  /// `cancel {revision}`.
  Future<StarSphereAnswerResult> skipQuestion(String interactionId) {
    final v = _entries[interactionId]?.view;
    if (v?.question == null ||
        !v!.answerable.contains(InteractionAction.cancel)) {
      return Future.value(_refuse('not_answerable'));
    }
    return cancel(interactionId);
  }

  /// The composer is tied to question [interactionId]: [text] answers its
  /// text question ([textQuestionOf]) through the answer route, together
  /// with whatever the card already holds. Never a chat message. The
  /// composer stays tied when the answer is refused.
  Future<StarSphereAnswerResult> answerQuestionWithText(
    String interactionId,
    String text,
  ) async {
    final target = textQuestionOf(interactionId);
    final e = _entries[interactionId];
    if (target == null || e == null) return _refuse('no_text_question');
    final values = {...?e.lastValues, target.id: text};
    keepDraft(interactionId, values);
    final r = await submitQuestion(interactionId, values);
    if (r.ok && _tie.value == interactionId) _tie.value = null;
    return r;
  }

  /// A newer revision of a question keeps the user's draft for the
  /// questions and choices it still has; a choice it no longer offers is
  /// withdrawn (the card says so).
  void _carryQuestionDraft(String older, String id) {
    final draft = _entries[older]?.lastValues;
    final oldDoc = _entries[older]?.view.question;
    final e = _entries[id];
    final q = e?.view.question;
    if (e == null || q == null) return;
    if (_bypassed.contains(older)) _bypassed.add(id);
    if (_tie.value == older) _tie.value = id;
    if (draft == null || oldDoc == null) return;
    final kept = <String, Object?>{};
    final gone = <StarSphereWithdrawnChoice>[];
    for (final MapEntry(key: qid, :value) in draft.entries) {
      final now = q.question(qid);
      final was = oldDoc.question(qid);
      if (now == null || was == null || now.type != was.type) continue;
      if (now.type == InteractionQuestionType.text ||
          now.type == InteractionQuestionType.toggle) {
        kept[qid] = value;
        continue;
      }
      final picked = value is List
          ? value.whereType<String>()
          : [if (value is String) value];
      final still = <String>[];
      for (final o in picked) {
        if (now.option(o) != null) {
          still.add(o);
        } else if (was.option(o) case final opt?) {
          gone.add(
            StarSphereWithdrawnChoice(
              questionId: qid,
              optionId: o,
              label: opt.label,
            ),
          );
        }
      }
      if (now.type == InteractionQuestionType.multiple) {
        if (still.isNotEmpty) kept[qid] = still;
      } else if (still.isNotEmpty) {
        kept[qid] = still.first;
      }
    }
    _entries[id] = e.copyWith(lastValues: kept);
    if (gone.isNotEmpty) _withdrawn[id] = gone;
  }

  /// A 422 refused chosen options (`not_an_option`, `option_disabled`,
  /// `option_unavailable`): they are withdrawn from the card and from the
  /// draft; every other answer is kept.
  void _withdrawRefused(
    String id,
    Map<String, Object?> sent,
    List<InteractionIssue> issues,
  ) {
    final e = _entries[id];
    final q = e?.view.question;
    if (e == null || q == null) return;
    const codes = {'not_an_option', 'option_disabled', 'option_unavailable'};
    final draft = {...?e.lastValues};
    final gone = [...withdrawnChoices(id)];
    for (final issue in issues) {
      if (!codes.contains(issue.code)) continue;
      final question = q.question(issue.field);
      if (question == null || question.options.isEmpty) {
        continue;
      }
      final v = sent[question.id];
      final picked = v is List ? v.whereType<String>() : [if (v is String) v];
      for (final o in picked) {
        final opt = question.option(o);
        if (opt == null ||
            gone.any((g) => g.questionId == question.id && g.optionId == o)) {
          continue;
        }
        gone.add(
          StarSphereWithdrawnChoice(
            questionId: question.id,
            optionId: o,
            label: opt.label,
          ),
        );
      }
      draft.remove(question.id);
    }
    _withdrawn[id] = gone;
    // The withdrawn choice says it itself: no second line under it.
    _entries[id] = e.copyWith(
      lastValues: draft,
      issues: [
        for (final i in e.issues)
          if (!(codes.contains(i.code) &&
              gone.any((g) => g.questionId == i.field)))
            i,
      ],
    );
  }

  // ------------------------------------------------------------- answers

  /// Approves the revision on screen (a tap is final).
  Future<StarSphereAnswerResult> approve(String interactionId) =>
      answer(interactionId, InteractionAction.approve);

  Future<StarSphereAnswerResult> reject(String interactionId) =>
      answer(interactionId, InteractionAction.reject);

  /// Closes a review, or (Draft 9) a standalone form, unanswered:
  /// `cancel {revision}` (+ `payload_version` for a review).
  Future<StarSphereAnswerResult> cancel(String interactionId) =>
      answer(interactionId, InteractionAction.cancel);

  /// Sends the form [values] (`{fieldId: value}`); on success the new
  /// proposal replaces this one in place.
  Future<StarSphereAnswerResult> edit(
    String interactionId,
    Map<String, Object?> values,
  ) => answer(interactionId, InteractionAction.edit, values: values);

  /// Chooses an item of a cards interaction (one choice per cards). On a
  /// multi-selection list this is a selection of one item ([selectMany]).
  Future<StarSphereAnswerResult> select(
    String interactionId, {
    required String itemId,
    required String actionId,
  }) => answer(
    interactionId,
    InteractionAction.select,
    itemId: itemId,
    actionId: actionId,
  );

  /// Draft 9 (`interactions.cards/2`): the ONE answer of a multi-selection
  /// list: `select {revision, item_ids, action_id}`. [actionId] is the
  /// `select` action every chosen item carries. Refused locally
  /// (`selection_bounds`) when the count is outside the list's
  /// `min_selected..max_selected`, and (`unknown_item`) when an item was
  /// not shown or lacks that action. Never an approval.
  Future<StarSphereAnswerResult> selectMany(
    String interactionId, {
    required List<String> itemIds,
    required String actionId,
  }) => answer(
    interactionId,
    InteractionAction.select,
    itemIds: itemIds,
    actionId: actionId,
  );

  /// Draft 9 (`interactions.detail/1`): a detail's choice:
  /// `select {revision, action_id}` (a detail names no item).
  Future<StarSphereAnswerResult> selectAction(
    String interactionId, {
    required String actionId,
  }) => answer(interactionId, InteractionAction.select, actionId: actionId);

  /// Draft 9 (`interactions.cards/2`): the user tapped an `invoke` action
  /// of card [itemId] (a list) or of the detail itself ([itemId] null):
  /// `invoke {revision, item_id?, action_id}`. The platform runs the
  /// provider's read; the SDK never sends a tool name or arguments.
  ///
  /// While it is on its way [StarSphereInteraction.busy] names the
  /// control (spinner). The result
  /// ([StarSphereAnswerResult.invoked]) names the new tool call; its
  /// document arrives as `interaction_presented`. Refusals:
  /// [StarSphereAnswerStatus.notInvokable],
  /// [StarSphereAnswerStatus.rateLimited] (held, never resent),
  /// [StarSphereAnswerStatus.voiceSession].
  Future<StarSphereAnswerResult> invoke(
    String interactionId, {
    required String actionId,
    String? itemId,
  }) => answer(
    interactionId,
    InteractionAction.invoke,
    itemId: itemId,
    actionId: actionId,
  );

  /// Draft 9 (`interactions.cards/2`): asks for the list's next page:
  /// `more {revision}`. The new page arrives as `interaction_presented`
  /// and the platform closes this list (`superseded`, `next_page`).
  /// Refusals as [invoke].
  Future<StarSphereAnswerResult> more(String interactionId) =>
      answer(interactionId, InteractionAction.more);

  /// Draft 9 (`interactions.form/2`): sends a standalone form's [values]:
  /// `submit {revision, values}`. Checked locally first (contract §4.3):
  /// issues come back as [StarSphereAnswerStatus.invalidValues] without a
  /// request, as do the platform's 422 `issues`; the user's values are
  /// kept ([StarSphereInteraction.lastValues]). A submission is the user's
  /// next turn: it never approves or arms a review. To close the form
  /// unanswered use [cancel].
  Future<StarSphereAnswerResult> submitForm(
    String interactionId,
    Map<String, Object?> values,
  ) => answer(interactionId, InteractionAction.submit, values: values);

  /// The kinds each answer action exists for (handoff "Answers" table).
  /// An action is never sent to another kind, whatever `answerable` says.
  static const Map<InteractionAction, Set<InteractionKind>> _kindsOf = {
    InteractionAction.approve: {InteractionKind.proposal},
    InteractionAction.reject: {InteractionKind.proposal},
    InteractionAction.edit: {InteractionKind.proposal},
    InteractionAction.cancel: {
      InteractionKind.proposal,
      InteractionKind.form,
      InteractionKind.question,
    },
    InteractionAction.select: {InteractionKind.cards, InteractionKind.detail},
    InteractionAction.invoke: {InteractionKind.cards, InteractionKind.detail},
    InteractionAction.more: {InteractionKind.cards},
    InteractionAction.submit: {InteractionKind.form, InteractionKind.question},
  };

  /// Answers [interactionId] with [action] for the revision currently
  /// shown. See [StarSphereAnswerStatus] for every outcome.
  ///
  /// Refused locally, without a request, when [action] is not in the
  /// view's `answerable`, does not belong to the interaction's kind, names
  /// something that was not shown, or (for `invoke` / `more`) is held after
  /// a 429.
  Future<StarSphereAnswerResult> answer(
    String interactionId,
    InteractionAction action, {
    Map<String, Object?>? values,
    String? itemId,
    String? actionId,
    List<String>? itemIds,
  }) async {
    final entry = _entries[interactionId];
    if (entry == null) {
      return const StarSphereAnswerResult(
        StarSphereAnswerStatus.notFound,
        code: 'interaction_not_found',
      );
    }
    if (entry.answering != null) {
      return const StarSphereAnswerResult(
        StarSphereAnswerStatus.inFlight,
        code: 'in_flight',
      );
    }
    final simulate = _simulators[interactionId];
    final sid = _sessionId;
    if (sid == null && simulate == null) return _refuse('no_session');
    if (!enabled && simulate == null) return _refuse('not_granted');
    // Never queued for later: the user answers again once connected.
    if (!answersAvailable) return _refuse('offline');
    final view = entry.view;
    if (!(_kindsOf[action]?.contains(view.kind) ?? false)) {
      return _refuse('not_answerable');
    }
    if (entry.isExpired()) return _refuse('expired');
    final invoking =
        action == InteractionAction.invoke || action == InteractionAction.more;
    if (invoking && view.accepts(action) && entry.isRateLimited()) {
      // Still held after a 429: nothing is sent before the hold ends.
      return StarSphereAnswerResult(
        StarSphereAnswerStatus.rateLimited,
        code: 'rate_limited',
        retryAfter: entry.retryIn(),
        view: view,
      );
    }
    if (!entry.canAnswer(action)) return _refuse('not_answerable');
    if (action == InteractionAction.approve &&
        view.document is UnknownInteractionDocument) {
      // The document could not be shown (unknown, or too large and
      // dropped): there is nothing the user saw to approve.
      return _refuse('unsupported_document');
    }
    if (view.kind == InteractionKind.proposal && view.payloadVersion == null) {
      // Without it the platform could not check what the user saw.
      return _refuse('no_payload_version');
    }
    final InteractionAnswer body;
    switch (action) {
      case InteractionAction.submit when view.kind == InteractionKind.question:
        final q = view.question;
        if (q == null) return _refuse('no_form');
        final v = values ?? const <String, Object?>{};
        final issues = q.validate(v);
        if (issues.isNotEmpty) {
          _entries[interactionId] = entry.copyWith(
            issues: issues,
            lastValues: Map.of(v),
            lastError: 'invalid_values',
          );
          _diagnostics.record('chat.interaction_values_refused', {
            'interaction_id': interactionId,
            'issues': issues.length,
            'local': true,
          });
          _notify();
          return StarSphereAnswerResult(
            StarSphereAnswerStatus.invalidValues,
            code: 'invalid_values',
            issues: issues,
          );
        }
        body = InteractionAnswer.submit(view, q.normalize(v));
      case InteractionAction.edit || InteractionAction.submit:
        final submit = action == InteractionAction.submit;
        final form = submit ? view.form : view.proposal?.form;
        if (form == null) return _refuse(submit ? 'no_form' : 'not_editable');
        final v = values ?? const <String, Object?>{};
        final issues = form.validate(v);
        if (issues.isNotEmpty) {
          _entries[interactionId] = entry.copyWith(
            issues: issues,
            lastValues: Map.of(v),
            lastError: 'invalid_values',
          );
          _diagnostics.record('chat.interaction_values_refused', {
            'interaction_id': interactionId,
            'issues': issues.length,
            'local': true,
          });
          _notify();
          return StarSphereAnswerResult(
            StarSphereAnswerStatus.invalidValues,
            code: 'invalid_values',
            issues: issues,
          );
        }
        body = submit
            ? InteractionAnswer.submit(view, v)
            : InteractionAnswer.edit(view, v);
      case InteractionAction.select:
        final built = _selectBody(view, itemId, itemIds, actionId);
        if (built.answer == null) return _refuse(built.code!);
        body = built.answer!;
      case InteractionAction.invoke:
        final shown = switch (view.document) {
          final CardsDocument d => d.item(itemId ?? '')?.action(actionId ?? ''),
          final DetailDocument d =>
            itemId == null ? d.action(actionId ?? '') : null,
          _ => null,
        };
        if (shown?.kind != InteractionCardActionKind.invoke) {
          return _refuse('unknown_item');
        }
        body = InteractionAnswer.invoke(
          view,
          itemId: itemId,
          actionId: actionId!,
        );
      case InteractionAction.more:
        body = InteractionAnswer.more(view);
      case InteractionAction.approve:
        body = InteractionAnswer.approve(view);
      case InteractionAction.reject:
        body = InteractionAnswer.reject(view);
      case InteractionAction.cancel:
        body = InteractionAnswer.cancel(view);
    }

    // What makes a later revision "replaced what the user answered": a
    // decision, not a re-price (`edit`) or a read (`invoke`, `more`).
    if (action != InteractionAction.edit && !invoking) {
      _answered.add(interactionId);
    }
    _entries[interactionId] = entry.copyWith(
      answering: action,
      busy: StarSphereInteractionControl(
        action,
        itemId: body.itemId,
        actionId: body.actionId,
        itemIds: body.itemIds,
      ),
      restored: false,
      lastValues: body.values == null ? null : Map.of(body.values!),
      clearLastError: true,
    );
    _notify();
    _diagnostics.record('chat.interaction_answer', {
      'interaction_id': interactionId,
      'action': action.name,
      'revision': view.revision,
    });
    try {
      final result = simulate != null
          ? await simulate(body)
          : await api.answerInteraction(sid!, interactionId, body);
      if (!_disposed) {
        // Merged while the answer is still marked in flight, so an `edit`'s
        // new revision is known to be the user's own re-price. `invoked`
        // belongs to this response only: it is not kept on the entry.
        _upsert(result.invoked == null ? result : result.copyWith());
        _release(interactionId, clearIssues: true);
        _withdrawn.remove(interactionId);
      }
      return _accepted(interactionId, action, result);
    } on StarSphereInteractionException catch (e) {
      final r = await _onAnswerError(interactionId, action, e);
      if (view.kind == InteractionKind.question &&
          r.status == StarSphereAnswerStatus.invalidValues) {
        _withdrawRefused(interactionId, body.values ?? const {}, r.issues);
      }
      return r;
    } on NexaException catch (e) {
      return _onAnswerFailure(interactionId, action, e);
    } finally {
      _notify();
    }
  }

  /// The `select` body for what the user chose, or the local refusal code.
  ({InteractionAnswer? answer, String? code}) _selectBody(
    InteractionView view,
    String? itemId,
    List<String>? itemIds,
    String? actionId,
  ) {
    const unknown = (answer: null, code: 'unknown_item');
    if (actionId == null) return unknown;
    switch (view.document) {
      case final DetailDocument d:
        // A detail's choice names only the action.
        if (itemId != null || itemIds != null) return unknown;
        if (d.action(actionId)?.kind != InteractionCardActionKind.select) {
          return unknown;
        }
        return (
          answer: InteractionAnswer.selectAction(view, actionId: actionId),
          code: null,
        );
      case final CardsDocument d:
        final ids = itemIds ?? [?itemId];
        if (ids.isEmpty || ids.toSet().length != ids.length) return unknown;
        for (final id in ids) {
          if (d.item(id)?.action(actionId)?.kind !=
              InteractionCardActionKind.select) {
            return unknown;
          }
        }
        if (!d.isMultiSelect) {
          // One choice: several items are never reduced to one.
          if (ids.length != 1) return (answer: null, code: 'selection_bounds');
          return (
            answer: InteractionAnswer.select(
              view,
              itemId: ids.single,
              actionId: actionId,
            ),
            code: null,
          );
        }
        if (!d.selection!.allows(ids.length)) {
          return (answer: null, code: 'selection_bounds');
        }
        return (
          answer: InteractionAnswer.selectMany(
            view,
            itemIds: ids,
            actionId: actionId,
          ),
          code: null,
        );
      default:
        return unknown;
    }
  }

  StarSphereAnswerResult _accepted(
    String interactionId,
    InteractionAction action,
    InteractionView result,
  ) {
    _diagnostics.record('chat.interaction_answered', {
      'interaction_id': interactionId,
      'action': action.name,
      'result_id': result.interactionId,
      'state': result.state.wire,
      // invoke / more: what the platform started (ids and status only).
      if (result.invoked case final i?) ...{
        'invoked_status': i.status,
        'invoked_interaction_id': i.interactionId,
      },
    });
    return StarSphereAnswerResult(
      StarSphereAnswerStatus.accepted,
      view: result,
    );
  }

  StarSphereAnswerResult _onAnswerFailure(
    String interactionId,
    InteractionAction action,
    NexaException e,
  ) {
    final code = gatewayErrorCode(e) ?? e.code.name;
    _release(interactionId, error: code);
    _diagnostics.record('chat.interaction_answer_failed', {
      'interaction_id': interactionId,
      'action': action.name,
      ...nexaErrorFields(e),
    });
    return StarSphereAnswerResult(
      StarSphereAnswerStatus.failed,
      code: code,
      retryable: e.retryable,
    );
  }

  StarSphereAnswerResult _refuse(String code) =>
      StarSphereAnswerResult(StarSphereAnswerStatus.notAllowed, code: code);

  void _release(
    String id, {
    bool clearIssues = false,
    String? error,
    bool awaiting = false,
    List<InteractionIssue>? issues,
  }) {
    final e = _entries[id];
    if (e == null) return;
    _entries[id] = e.copyWith(
      clearAnswering: true,
      awaitingOutcome: awaiting,
      issues: clearIssues ? const [] : issues,
      clearLastValues: clearIssues,
      lastError: error,
    );
  }

  Future<StarSphereAnswerResult> _onAnswerError(
    String id,
    InteractionAction action,
    StarSphereInteractionException e,
  ) async {
    _diagnostics.record('chat.interaction_answer_refused', {
      'interaction_id': id,
      'action': action.name,
      'status': e.status,
      'code': e.code,
      'issues': e.issues.length,
    });
    StarSphereAnswerResult result(StarSphereAnswerStatus s) =>
        StarSphereAnswerResult(
          s,
          code: e.code,
          retryable: e.retryable,
          issues: e.issues,
          view: _entries[id]?.view,
        );
    if (e.timedOut) {
      // Not a failure: the state comes from the events. One GET shows where
      // it stands; if it is still answerable the user may tap again (a
      // repeated answer is harmless: never a second execution).
      _release(id, awaiting: true);
      _notify();
      await refresh(id);
      final entry = _entries[id];
      if (entry != null && entry.awaitingOutcome) {
        _entries[id] = entry.copyWith(awaitingOutcome: false);
      }
      return result(StarSphereAnswerStatus.pending);
    }
    switch (e.code) {
      case 'stale_revision':
        _release(id, error: e.code);
        await refresh(id);
        return result(StarSphereAnswerStatus.staleRevision);
      case 'interaction_not_answerable':
        _release(id, error: e.code);
        await refresh(id);
        return result(StarSphereAnswerStatus.notAnswerable);
      case 'interaction_expired':
        final entry = _entries[id];
        if (entry != null) {
          _entries[id] = entry.copyWith(
            view: entry.view.isTerminal
                ? entry.view
                : entry.view.copyWith(
                    state: InteractionState.expired,
                    reason: 'expired',
                    answerable: const {},
                  ),
            clearAnswering: true,
            lastError: e.code,
          );
          _timers.remove(id)?.cancel();
        }
        return result(StarSphereAnswerStatus.expired);
      case 'session_ended' || 'session_expired':
        _release(id, error: e.code);
        _closeAll(reason: 'session_ended');
        return result(StarSphereAnswerStatus.sessionEnded);
      case 'invalid_values':
        // Keep the user's values; show the issues under the fields.
        _release(id, error: e.code, issues: e.issues);
        return result(StarSphereAnswerStatus.invalidValues);
      case 'interaction_not_found':
        _drop(id);
        return result(StarSphereAnswerStatus.notFound);
      case 'capability_not_granted':
        _release(id, error: e.code);
        _fallback = true;
        return result(StarSphereAnswerStatus.capabilityNotGranted);
      case 'not_invokable':
        _release(id, error: e.code);
        return result(StarSphereAnswerStatus.notInvokable);
      case 'voice_session':
        _release(id, error: e.code);
        return result(StarSphereAnswerStatus.voiceSession);
      case 'rate_limited':
        _release(id, error: e.code);
        final wait = e.retryAfter;
        if (wait != null && wait > Duration.zero) _holdInvokes(wait);
        return StarSphereAnswerResult(
          StarSphereAnswerStatus.rateLimited,
          code: e.code,
          retryable: true,
          retryAfter: wait,
          view: _entries[id]?.view,
        );
      case 'assistant_busy':
        _release(id, error: e.code);
        return StarSphereAnswerResult(
          StarSphereAnswerStatus.assistantBusy,
          code: e.code,
          retryable: true,
          view: _entries[id]?.view,
        );
      default:
        _release(id, error: e.code);
        return result(StarSphereAnswerStatus.failed);
    }
  }

  /// 429 `rate_limited`: `invoke` / `more` of this session are held for
  /// [wait] (the limit is per session). Listeners are notified once when
  /// the hold ends, so the controls enable again; nothing is resent.
  void _holdInvokes(Duration wait) {
    final until = clock.now().add(wait);
    _rateLimitedUntil = until;
    for (final MapEntry(:key, :value) in _entries.entries.toList()) {
      if (value.view.isTerminal || value.view.kind.isHistory) continue;
      _entries[key] = value.copyWith(retryAt: until);
    }
    _rateTimer?.cancel();
    _rateTimer = Timer(wait, () {
      _rateTimer = null;
      if (_rateLimitedUntil != until) return;
      _rateLimitedUntil = null;
      for (final MapEntry(:key, :value) in _entries.entries.toList()) {
        if (value.retryAt != null) {
          _entries[key] = value.copyWith(clearRetryAt: true);
        }
      }
      _notify();
    });
  }

  void _notify() {
    if (_disposed) return;
    final tied = _tie.value;
    if (tied != null && !_questionOpen(tied)) _tie.value = null;
    notifyListeners();
    _schedulePersist();
  }

  // ----------------------------------------------------------- snapshots

  /// Writes the snapshots after the current event (several changes become
  /// one write).
  void _schedulePersist() {
    if (snapshots == null || _persistQueued) return;
    _persistQueued = true;
    scheduleMicrotask(() {
      _persistQueued = false;
      if (!_disposed) _persistSnapshots();
    });
  }

  /// Saves the last known view of every live interaction of the current
  /// conversation (never answerable data: see [InteractionSnapshot]).
  /// Proposals replaced by a newer revision are dropped from the store.
  void _persistSnapshots() {
    final store = snapshots;
    final cid = conversation?.call();
    if (store == null ||
        cid == null ||
        _entries.isEmpty ||
        _forgotten.contains(cid)) {
      return;
    }
    final items = <InteractionSnapshot>[];
    final drop = <String>{};
    final sig = StringBuffer(cid);
    for (final id in _order) {
      final e = _entries[id];
      // Simulated (dev fixtures): never written into the real history.
      if (e == null || _simulators.containsKey(id)) continue;
      if (_hidden.contains(id)) {
        drop.add(id);
        sig.write('|$id:x');
        continue;
      }
      final v = e.view;
      final entity = v.kind == InteractionKind.receipt
          ? _entities?.ofCall(v.toolCallId)
          : null;
      items.add(
        InteractionSnapshot(
          view: v,
          seenAt: e.firstSeenAt ?? clock.now().toUtc(),
          fromCall: fromCall,
          entity: entity,
        ),
      );
      if (entity != null) sig.write('|e:${entity.key}:${entity.terminal}');
      sig.write(
        '|$id:${v.revision}:${v.state.wire}:${v.reason}:'
        '${v.outcome?.selected?.itemIds.join(',')}:'
        '${v.outcome?.submitted == null ? 0 : 1}:${v.supersededBy}:'
        '${v.document == null ? 0 : 1}',
      );
    }
    final signature = sig.toString();
    if (signature == _persistedSignature) return;
    _persistedSignature = signature;
    unawaited(
      store.save(cid, items, drop: drop).catchError((Object e) {
        _persistedSignature = null;
        _diagnostics.record('chat.interaction_snapshots_failed', {
          'op': 'save',
          'error': e.runtimeType.toString(),
        });
      }),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    _tie.dispose();
    _onlineSource?.removeListener(_onOnlineSource);
    _onlineSource = null;
    _entities?.removeListener(_onEntities);
    _resyncRetry?.cancel();
    _rateTimer?.cancel();
    for (final t in _timers.values) {
      t.cancel();
    }
    _timers.clear();
    for (final t in _armTimers.values) {
      t.cancel();
    }
    _armTimers.clear();
    super.dispose();
  }
}

/// Whether two revisions of a review differ in what the user agrees to:
/// the summary, the lines, the totals or the form's presented values.
/// Titles, labels of buttons, warnings and images do not count. A missing
/// document on either side is not a change (nothing to compare).
@visibleForTesting
bool starSphereValuesDiffer(InteractionDocument? a, InteractionDocument? b) {
  // A review next to a revision that could not be shown (unknown, or too
  // large and dropped): what that revision said is not known, so the
  // values count as changed rather than as "nothing to compare".
  if ((a is ProposalDocument && b is UnknownInteractionDocument) ||
      (a is UnknownInteractionDocument && b is ProposalDocument)) {
    return true;
  }
  if (a is! ProposalDocument || b is! ProposalDocument) return false;
  return !_deepEquals(_material(a), _material(b));
}

/// Which values of a review changed between two revisions: `summary`,
/// `line:<id>` (or `line:#<index>` without an id) and `total:<index>`.
/// Empty when nothing comparable changed.
Set<String> starSphereChangedValues(
  InteractionDocument? a,
  InteractionDocument? b,
) {
  if (a is! ProposalDocument || b is! ProposalDocument) return const {};
  final out = <String>{};
  if (!_deepEquals(a.raw['summary'], b.raw['summary'])) out.add('summary');
  String lineKey(Object? l, int i) {
    final id = l is Map ? l['id'] : null;
    return id is String ? 'line:$id' : 'line:#$i';
  }

  final oldLines = a.raw['lines'];
  final newLines = b.raw['lines'];
  final before = <String, Object?>{
    if (oldLines is List)
      for (final (i, l) in oldLines.indexed) lineKey(l, i): l,
  };
  if (newLines is List) {
    for (final (i, l) in newLines.indexed) {
      final k = lineKey(l, i);
      if (!before.containsKey(k) || !_deepEquals(before[k], l)) out.add(k);
    }
  }
  final oldTotals = a.raw['totals'];
  final newTotals = b.raw['totals'];
  if (newTotals is List) {
    for (final (i, t) in newTotals.indexed) {
      final o = oldTotals is List && i < oldTotals.length ? oldTotals[i] : null;
      if (!_deepEquals(o, t)) out.add('total:$i');
    }
  }
  return out;
}

Map<String, Object?> _material(ProposalDocument d) {
  final form = d.raw['form'];
  final fields = form is Map ? form['fields'] : null;
  return {
    'summary': d.raw['summary'],
    'lines': d.raw['lines'],
    'totals': d.raw['totals'],
    'form': [
      if (fields is List)
        for (final f in fields)
          if (f is Map) {'id': f['id'], 'default': f['default']},
    ],
  };
}

bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final k in a.keys) {
      if (!b.containsKey(k) || !_deepEquals(a[k], b[k])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_deepEquals(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}
