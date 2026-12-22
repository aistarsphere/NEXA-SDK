import 'dart:async';
import 'dart:convert';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/conversation/conversation_coordinator.dart';
import 'package:star_sphere_sdk/src/session/session_store.dart';

/// One page of a conversation's persisted messages (oldest first).
final class ChatHistoryPage {
  const ChatHistoryPage(this.messages, {this.nextBefore});

  final List<ChatMessage> messages;

  /// Pass as `beforeSeq` for the next older page; null at the start.
  final int? nextBefore;
}

/// What ending a session left running would cut.
enum StarSphereParkedWork {
  /// Nothing: its work is over, or finishes without a session.
  none,

  /// A question or a review that waits for the user.
  waiting,

  /// A reply or a tool call that runs.
  running,
}

/// Owns the single active session: starts it with a fresh credential, exposes
/// the handle, ends it, and publishes lifecycle events to the host.
///
/// With a [sessionStore] the open session survives the process: its record
/// is written when it is created, and the first [start] of the next process
/// continues it instead of opening another one (the platform counts every
/// open session of a user, and one nobody ends stays open until it
/// expires). Without a store the session lives in memory only.
final class SessionManager {
  SessionManager({
    required ChatTransport transport,
    required CredentialManager credentials,
    required StarSphereConfig config,
    required NexaLogger logger,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
  }) : _transport = transport,
       _credentials = credentials,
       _config = config,
       _logger = logger,
       _diagnostics = diagnostics;

  final ChatTransport _transport;
  final CredentialManager _credentials;
  final StarSphereConfig _config;
  final NexaLogger _logger;
  final NexaDiagnostics _diagnostics;
  final StreamController<NexaLifecycleEvent> _lifecycle =
      StreamController<NexaLifecycleEvent>.broadcast();

  SessionHandle? _current;

  /// Where the open session is kept between runs (set by `StarSphereClient`
  /// from the host's store, which is keyed per application and account).
  /// Null: nothing is persisted.
  StarSphereSessionStore? sessionStore;

  /// A stored session that expires within this time is not continued (in
  /// one process a session is still reused until its expiry, as before).
  static const adoptionExpiryMargin = Duration(seconds: 60);

  /// Longest wait for the `DELETE` of a stored session that is not
  /// continued.
  static const storedEndTimeout = Duration(seconds: 5);

  /// How long after an applied event its sequence is written to the store
  /// (one write for all the events in between).
  static const sequenceWriteDelay = Duration(seconds: 2);

  /// The stored record was read and decided on (first start of the
  /// process).
  bool _storeRead = false;

  /// The record of [_current] as stored.
  StarSphereSessionRecord? _record;

  /// A stored session this process did not continue and could not confirm
  /// ended (it looked expired, or its `DELETE` failed). Ended when a
  /// create is refused for too many open sessions.
  StarSphereSessionRecord? _orphan;

  /// Sessions of other conversations the user left while work was open in
  /// them, oldest first. `DELETE` cancels a session's open tool calls and
  /// closes its questions, and leaving a chat never means cancel: they stay
  /// open on the platform and are continued when their conversation is
  /// opened again. Ended by sign-out, or (oldest first) to make room, but
  /// only when that cancels nothing ([parkedWork]).
  final List<StarSphereSessionRecord> _parked = [];

  /// Sessions whose last turn was not answered when a chat last saw them.
  final Map<SessionId, StarSphereOpenTurn> _openTurns = {};

  /// Platform tool calls open in a session (set by `StarSphereClient`).
  List<String> Function(SessionId sessionId)? openCallsOf;

  /// A session with open calls is continued: read their state again (set by
  /// `StarSphereClient`).
  void Function(SessionId sessionId, List<String> calls)? onCallsContinued;

  /// Other work open in a session: tool calls, questions (set by
  /// `StarSphereClient`).
  bool Function(SessionId sessionId)? hasOpenWork;

  /// Asks for the conversation's newest messages after an outage or a
  /// renewed session: what arrived outside the session's events (set by
  /// `StarSphereClient`).
  void Function(String conversationId)? onHistoryMayHaveChanged;

  /// What ending a session left running would cut, as the platform says now
  /// (set by `StarSphereClient`; without it what the record says).
  Future<StarSphereParkedWork> Function(StarSphereSessionRecord record)?
  parkedWork;

  /// Something was added to another conversation of the user (set by
  /// `StarSphereClient`).
  void Function(String conversationId, int unread)? onConversationUpdated;

  /// The user started waiting for a reply in [conversationId] (set by
  /// `StarSphereClient`).
  void Function(String conversationId)? onWaiting;

  /// Conversations that are owed a result: a session with open work was
  /// left in them, by this process or the previous one.
  Future<Set<String>> conversationsWithOpenWork() async {
    final stored = _storeRead ? null : await _readStored();
    return {
      for (final p in _parked) ?p.conversationId,
      if (_record case final r? when _working(SessionId(r.sessionId)))
        ?r.conversationId,
      if (stored != null) ...{
        if (stored.openWork) ?stored.conversationId,
        for (final p in stored.parked) ?p.conversationId,
      },
    };
  }

  /// The user has [message], the newest reply of [conversationId], on screen
  /// (set by `StarSphereClient`).
  void Function(String conversationId, ChatMessage message)? onSeen;

  /// The chat on [sessionId] waits for a reply ([turn]) or not (null).
  void noteTurn(SessionId sessionId, StarSphereOpenTurn? turn) {
    if (turn == null) {
      _openTurns.remove(sessionId);
    } else {
      if (!_openTurns.containsKey(sessionId) &&
          _current?.sessionId == sessionId) {
        if (_currentConversation case final cid?) onWaiting?.call(cid);
      }
      _openTurns[sessionId] = turn;
    }
  }

  /// The reply [sessionId] still owes, as last seen.
  StarSphereOpenTurn? openTurn(SessionId sessionId) => _openTurns[sessionId];

  bool _working(SessionId id) =>
      _openTurns.containsKey(id) || (hasOpenWork?.call(id) ?? false);

  /// Whether the active session has work that ending it would cancel.
  bool get currentHasOpenWork => switch (_current) {
    final h? => _working(h.sessionId),
    null => false,
  };

  /// [currentHasOpenWork], and keeps what is open with the session, before
  /// the caller resets its state to [leave].
  bool noteOpenWork() {
    if (_record case final record?) _record = _withOpen(record);
    return currentHasOpenWork;
  }

  StarSphereSessionRecord _withOpen(StarSphereSessionRecord record) {
    final id = SessionId(record.sessionId);
    return record.withOpen(
      turn: _openTurns[id],
      calls: openCallsOf?.call(id) ?? const [],
    );
  }

  /// Conversations with a session left running (diagnostics and tests).
  @visibleForTesting
  List<String> get parkedConversations => [
    for (final p in _parked) ?p.conversationId,
  ];

  /// [_current] came from the store.
  bool _adopted = false;

  /// Until then a create is not sent again (the platform's `Retry-After`).
  DateTime? _rateLimitedUntil;

  Timer? _sequenceTimer;
  Future<void> _storeQueue = Future.value();

  /// The conversation [_current] was started in or continued for (the
  /// handle of a transport may not name it).
  String? _currentConversation;

  /// [_current] was kept by [keepFor] (its conversation was opened again).
  bool _kept = false;

  /// Whether [sessionId] is the active session and was continued from the
  /// store (not created by this process).
  bool isAdopted(SessionId sessionId) =>
      _adopted && _current?.sessionId == sessionId;

  /// Whether [sessionId] is the active session and was kept when its
  /// conversation was opened again ([keepFor]). Like a session continued
  /// from the store, it may turn out to be over on the platform (ended
  /// while no chat was following it): the chat then carries on in a new
  /// one.
  bool isKept(SessionId sessionId) => _kept && _current?.sessionId == sessionId;

  /// The conversation [conversationId] is opened again (history resume):
  /// returns the active session when it already belongs to that
  /// conversation and has not expired (the test [start] uses), so the
  /// caller leaves it as it is. No request is sent and the stored record
  /// keeps naming it. Null in every other case: no session, one that is
  /// ending or ended (it is no longer the active one), an expired one,
  /// another conversation's, or one whose conversation is not known.
  SessionHandle? keepFor(String conversationId) {
    final handle = _current;
    if (handle == null ||
        _currentConversation != conversationId ||
        !handle.expiresAt.isAfter(clock.now())) {
      return null;
    }
    _kept = true;
    _diagnostics.record('session.kept', {
      'session_id': handle.sessionId.value,
      'reason': 'same_conversation',
    });
    return handle;
  }

  /// Supplies the device tool names to declare in `client_tools`
  /// (labeeb.sdk/1; set by `StarSphereClient`).
  Future<List<String>> Function()? clientToolsProvider;

  /// Owner of the conversation id (set by `StarSphereClient`). When it can create
  /// conversations (real gateway) it does so with a stable `client_ref` and
  /// takes precedence over [conversationProvider].
  ConversationCoordinator? coordinator;

  /// Legacy hook for hosts and tests without a coordinator: returns the
  /// server conversation the next session joins, creating one when needed
  /// (null: the backend keeps no conversations).
  Future<String?> Function()? conversationProvider;

  /// Whether a call or chat can ask for a conversation to be created.
  bool get canCreateConversation =>
      (coordinator?.canCreate ?? false) || conversationProvider != null;

  String? _localConversationId;
  bool _localResumePending = false;

  /// The server conversation of the active (or next) session.
  String? get conversationId =>
      coordinator?.conversationId ?? _localConversationId;

  @Deprecated('Use ConversationCoordinator (StarSphereClient.conversations).')
  set conversationId(String? id) => _setConversation(id, force: true);

  void _setConversation(String? id, {bool force = false}) {
    final c = coordinator;
    if (c == null) {
      _localConversationId = id;
    } else if (id != null) {
      c.adopt(id);
    } else if (force) {
      c.startNew();
    }
  }

  Future<String?> _ensureConversation() async {
    final c = coordinator;
    if (c == null || !c.canCreate) {
      final provider = conversationProvider;
      return provider == null ? null : await provider();
    }
    try {
      return await c.ensureConversation(reason: 'session');
    } on NexaException catch (e) {
      // Sessions still work without one; tools and uploads will say so.
      _logger.log(
        NexaLogLevel.warning,
        'conversation not created: ${e.code.name}',
      );
      return null;
    }
  }

  /// The server no longer knows [conversationId] (and so the chat session
  /// joined to it): forget both locally. Only what is still current is
  /// dropped, so a newer conversation or session another flow already made
  /// survives. No `DELETE`: the server has nothing to delete.
  void forgetStale({String? conversationId, SessionId? sessionId}) {
    if (conversationId != null) {
      forgetParked({conversationId});
      final c = coordinator;
      if (c != null) {
        c.dropStale(conversationId);
      } else if (_localConversationId == conversationId) {
        _localConversationId = null;
        _localResumePending = false;
      }
    }
    final current = _current;
    if (current != null &&
        (sessionId == null || current.sessionId == sessionId) &&
        (conversationId == null ||
            current.conversationId == null ||
            current.conversationId == conversationId)) {
      _current = null;
      _currentConversation = null;
      _adopted = false;
      _kept = false;
      _diagnostics.record('session.dropped_stale', {
        'session_tail': idTail(current.sessionId.value),
      });
      unawaited(_clearRecord(current.sessionId, reason: 'stale'));
    }
  }

  /// Forgets the sessions left running of [conversationIds] (deleted: the
  /// platform ended them with the conversation). Null: of all of them.
  void forgetParked([Set<String>? conversationIds]) {
    final before = _parked.length;
    _parked.removeWhere(
      (p) =>
          conversationIds == null || conversationIds.contains(p.conversationId),
    );
    if (_parked.length != before) unawaited(_storeState());
  }

  /// Asks the server whether [conversationId] is gone (`GET
  /// /conversations/{id}` → `conversation_not_found`). Set by `StarSphereClient`
  /// for a real gateway: its event stream for a deleted conversation just
  /// closes, without saying why.
  Future<bool> Function(String conversationId)? conversationGone;

  /// One log line per recovery; only the last 6 characters of the old id.
  void noteStaleRecovered(String? oldConversationId, {required String via}) {
    _logger.log(
      NexaLogLevel.info,
      'stale_conversation_recovered old=…${idTail(oldConversationId)} '
      'via=$via',
    );
    _diagnostics.record('stale_conversation_recovered', {
      'old_tail': idTail(oldConversationId),
      'via': via,
    });
  }

  /// Loads earlier messages of a resumed conversation (set by StarSphereClient).
  Future<ChatHistoryPage> Function(String conversationId, {int? beforeSeq})?
  historyLoader;

  /// The newest page of a conversation as last loaded on this device, shown
  /// at once while [historyLoader] fetches the fresh one (null: none).
  ChatHistoryPage? Function(String conversationId)? cachedHistory;

  /// True after a resume until the chat showed the earlier messages.
  bool get resumePending => coordinator?.resumePending ?? _localResumePending;
  set resumePending(bool value) {
    final c = coordinator;
    if (c == null) {
      _localResumePending = value;
    } else {
      c.resumePending = value;
    }
  }

  /// The gateway refused the device-tool declaration of the last session.
  bool declaredToolsRefused = false;
  Future<SessionHandle>? _starting;

  /// Active session, if any.
  SessionHandle? get current => _current;

  /// Lifecycle events for the host.
  Stream<NexaLifecycleEvent> get lifecycle => _lifecycle.stream;

  final StreamController<ConversationEvent> _interactionEvents =
      StreamController<ConversationEvent>.broadcast();

  /// Session events the interaction controller follows (interaction/v1
  /// events, tool progress and lifecycle, assistant replies, session end),
  /// in sequence order, published by the open chats.
  Stream<ConversationEvent> get interactionEvents => _interactionEvents.stream;

  /// Publishes an applied session event to [interactionEvents].
  void publishInteractionEvent(ConversationEvent event) {
    if (!_interactionEvents.isClosed) _interactionEvents.add(event);
  }

  /// Bumped by [beginSignOut]: a start that completes under an older
  /// generation belongs to the previous user and is discarded.
  int _generation = 0;
  final StreamController<void> _signOuts = StreamController<void>.broadcast();

  /// Fires when the user was signed out (host `signOut()` or the host's auth
  /// provider). Open chats stop reconnecting and drop their state.
  Stream<void> get signOuts => _signOuts.stream;

  /// Starts a sign-out: abandons any session start in flight and tells open
  /// chats. Call [end] afterwards to close the active session.
  void beginSignOut() {
    _generation++;
    _starting = null;
    _rateLimitedUntil = null;
    if (!_signOuts.isClosed) _signOuts.add(null);
  }

  /// Transport in use (for the chat bloc).
  ChatTransport get transport => _transport;

  /// Starts a session or returns the active one. Concurrent calls share one
  /// start.
  Future<SessionHandle> start() {
    final existing = _current;
    if (existing != null && existing.expiresAt.isAfter(clock.now())) {
      return Future.value(existing);
    }
    final inFlight = _starting;
    if (inFlight != null) return inFlight;
    // The platform said when a create may be tried again: until then no
    // request is sent, whoever asks (chat, voice, a retry button).
    final until = _rateLimitedUntil;
    if (until != null) {
      final wait = until.difference(clock.now());
      if (wait > Duration.zero) {
        _diagnostics.record('session.create_deferred', {
          'retry_after_s': wait.inSeconds,
        });
        return Future.error(RateLimitedException(retryAfter: wait));
      }
      _rateLimitedUntil = null;
    }
    final future = _start();
    _starting = future;
    return future.whenComplete(() {
      if (identical(_starting, future)) _starting = null;
    });
  }

  Future<SessionHandle> _start() async {
    final generation = _generation;
    final watch = Stopwatch()..start();
    _diagnostics.record('session.start_requested', {
      'language': _config.languageTag,
    });
    try {
      final credential = await _credentials.getValid();
      emit(NexaCredentialRefreshed(clock.now(), credential.expiresAt));
      _diagnostics.record('session.credential', {
        'ms': watch.elapsedMilliseconds,
        'expires_in_s': credential.expiresAt.difference(clock.now()).inSeconds,
      });
      final tools = clientToolsProvider == null
          ? const <String>[]
          : await clientToolsProvider!();
      final creationHash = _creationHash(tools);
      // First start of the process: continue the stored session, if any,
      // before a conversation or a session is created.
      // (No store: not even an asynchronous gap, exactly as before.)
      if (sessionStore != null && !_storeRead) {
        final adopted = await _adoptStored(creationHash, generation);
        if (adopted != null) return adopted;
      }
      if (_adoptParked() case final parked?) return parked;
      var conversation = conversationId ?? await _ensureConversation();
      if (generation != _generation) {
        throw const CancelledException('Signed out while starting a session.');
      }
      // Keep it even if opening the session fails below (e.g. 429): a
      // retry or a voice call then joins it instead of creating another.
      _setConversation(conversation);
      Future<SessionHandle> open(List<String> declared) =>
          _transport.startSession(
            credential: credential,
            requestedCapabilities: _config.requestedCapabilities,
            languageTag: _config.languageTag,
            clientMetadata: _config.clientMetadata,
            clientTools: declared,
            conversationId: conversation,
          );
      // The stored conversation is gone on the server (reset, purge,
      // deleted elsewhere): drop it, make a new one (or start without one
      // when this client cannot create) and retry once. Never loops.
      Future<SessionHandle> openRecovering(List<String> declared) async {
        try {
          return await open(declared);
        } on NexaException catch (e) {
          final stale = conversation;
          if (stale == null || !isConversationNotFound(e)) rethrow;
          forgetStale(conversationId: stale);
          conversation = await _ensureConversation();
          _setConversation(conversation);
          final handle = await open(declared);
          noteStaleRecovered(stale, via: 'session');
          return handle;
        }
      }

      Future<SessionHandle> create() async {
        try {
          return await openRecovering(tools);
        } on ContractViolationException catch (e) {
          // A refused device-tool declaration must not cost the user the
          // chat: start without device tools and say so.
          if (tools.isEmpty || !e.message.contains('client_tools')) {
            rethrow;
          }
          _logger.log(
            NexaLogLevel.warning,
            'client_tools refused by the gateway; continuing without device '
            'tools (${tools.length} declared)',
          );
          _diagnostics.record('session.client_tools_refused', {
            'declared': tools.length,
          });
          declaredToolsRefused = true;
          return open(const []);
        }
      }

      SessionHandle handle;
      try {
        handle = await create();
      } on RateLimitedException catch (e) {
        // Too many open sessions (the typed error, never its message). A
        // stored session this process did not continue may be one of
        // them: end it and try once more. Otherwise the caller gets the
        // error, and no create is sent before its `Retry-After`.
        final orphan = _orphan ?? await _takeParked(waitingToo: true);
        _diagnostics.record('session.create_rate_limited', {
          'retry_after_s': e.retryAfter?.inSeconds,
          'had_orphan': orphan != null,
        });
        if (orphan == null) {
          _noteRateLimited(e);
          rethrow;
        }
        _orphan = null;
        final ended = await _endStored(orphan, reason: 'rate_limited');
        await _storeState();
        if (!ended || generation != _generation) {
          _noteRateLimited(e);
          rethrow;
        }
        try {
          handle = await create();
        } on RateLimitedException catch (again) {
          _noteRateLimited(again);
          rethrow;
        }
      }
      if (generation != _generation) {
        // Signed out while starting: never adopt the previous user's
        // session or conversation.
        unawaited(
          _transport.endSession(handle.sessionId).catchError((Object _) {}),
        );
        throw const CancelledException('Signed out while starting a session.');
      }
      _setConversation(handle.conversationId ?? conversation);
      _current = handle;
      _currentConversation = handle.conversationId ?? conversation;
      _adopted = false;
      _kept = false;
      _orphan = null;
      // Part of the start: from here the next process knows this session.
      // A process that dies between the platform's create and this write
      // leaves one session nobody remembers; it expires on the platform.
      final written = _writeRecord(
        handle,
        creationHash: creationHash,
        conversationId: handle.conversationId ?? conversation,
      );
      if (sessionStore != null) {
        await written;
        if (generation != _generation) {
          // Signed out during the write: the sign-out ended this session
          // and removed its record.
          throw const CancelledException(
            'Signed out while starting a session.',
          );
        }
      }
      emit(NexaSessionStarted(clock.now(), handle.sessionId));
      final missing = _config.requestedCapabilities.difference(
        handle.grantedCapabilities,
      );
      _diagnostics.record('session.started', {
        'session_id': handle.sessionId.value,
        'ms': watch.elapsedMilliseconds,
        'granted': handle.grantedCapabilities.map((c) => c.name).join(','),
        'not_granted': missing.map((c) => c.name).join(','),
        'interactions': handle.grants(InteractionCapabilities.base),
        // Capability strings only (no user data): what this client asked
        // for beyond the enum set, and what the platform granted.
        'requested_tokens': _config.interactions.requestedTokens.join(','),
        'granted_tokens': (handle.grantedCapabilityTokens.toList()..sort())
            .join(','),
        'last_sequence': handle.lastSequence,
      });
      if (missing.isNotEmpty) {
        _logger.log(
          NexaLogLevel.info,
          'Capabilities not granted: ${missing.map((c) => c.name).join(', ')}',
        );
      }
      return handle;
    } on NexaException catch (e) {
      _recordStartFailed(watch, e);
      emit(NexaErrorOccurred(clock.now(), e));
      rethrow;
    } on Object catch (e) {
      final wrapped = UnknownNexaException('Failed to start session', cause: e);
      _recordStartFailed(watch, wrapped);
      emit(NexaErrorOccurred(clock.now(), wrapped));
      throw wrapped;
    }
  }

  void _recordStartFailed(Stopwatch watch, NexaException e) =>
      _diagnostics.record('session.start_failed', {
        'ms': watch.elapsedMilliseconds,
        ...nexaErrorFields(e),
      });

  String _creationHash(List<String> declaredTools) => sha256
      .convert(
        utf8.encode(
          jsonEncode({
            'v': 1,
            'language': _config.languageTag,
            'capabilities':
                _config.requestedCapabilities.map((c) => c.name).toList()
                  ..sort(),
            'tokens': _config.interactions.requestedTokens.toSet().toList()
              ..sort(),
            'client_tools': declaredTools.toSet().toList()..sort(),
          }),
        ),
      )
      .toString();

  void _noteRateLimited(RateLimitedException e) {
    final wait = e.retryAfter;
    _rateLimitedUntil = wait == null ? null : clock.now().add(wait);
  }

  /// Runs [run] on the store after the operations before it. Never throws:
  /// the store is a convenience, a session works without it.
  Future<void> _storeOp(
    String op,
    Future<void> Function(StarSphereSessionStore store) run,
  ) {
    final store = sessionStore;
    if (store == null) return Future.value();
    return _storeQueue = _storeQueue.then((_) => run(store)).catchError((
      Object e,
    ) {
      _diagnostics.record('session.store_failed', {
        'op': op,
        'error': e.runtimeType.toString(),
      });
    });
  }

  Future<StarSphereSessionRecord?> _readStored() async {
    StarSphereSessionRecord? record;
    await _storeOp('read', (store) async => record = await store.read());
    if (record case final r?) {
      final now = clock.now();
      for (final p in r.parked) {
        if (p.expiresAt.isAfter(now) &&
            !_parked.any((x) => x.sessionId == p.sessionId)) {
          _parked.add(p);
        }
      }
    }
    return record;
  }

  Future<void> _writeRecord(
    SessionHandle handle, {
    required String creationHash,
    required String? conversationId,
  }) {
    final record = StarSphereSessionRecord(
      sessionId: handle.sessionId.value,
      conversationId: conversationId,
      expiresAt: handle.expiresAt,
      lastSequence: handle.lastSequence,
      grantedCapabilities: {for (final c in handle.grantedCapabilities) c.name},
      grantedCapabilityTokens: handle.grantedCapabilityTokens,
      creationHash: creationHash,
      clientToolsRefused: declaredToolsRefused,
    );
    _record = record;
    return _storeOp('write', (store) async {
      await store.write(_asStored(record));
      _diagnostics.record('session.record_written', {
        'session_id': record.sessionId,
        'last_sequence': record.lastSequence,
      });
    });
  }

  /// [record] with what else the next process needs: whether work is open
  /// in it, and the sessions left running.
  StarSphereSessionRecord _asStored(StarSphereSessionRecord record) =>
      _withOpen(record).withWork(
        openWork: _working(SessionId(record.sessionId)),
        parked: [
          for (final p in _parked)
            if (p.sessionId != record.sessionId) p,
        ],
      );

  /// Stores what is left now: the current session, else the newest one left
  /// running, else nothing.
  Future<void> _storeState() => _storeOp('state', (store) async {
    final now = clock.now();
    _parked.removeWhere((p) => !p.expiresAt.isAfter(now));
    if (_record case final record?) {
      await store.write(_asStored(record));
    } else if (_parked.isEmpty) {
      await store.clear();
    } else {
      final last = _parked.last;
      await store.write(
        last.withWork(
          openWork: true,
          parked: _parked.sublist(0, _parked.length - 1),
        ),
      );
    }
  });

  void _park(StarSphereSessionRecord record, {required String reason}) {
    final now = clock.now();
    _parked
      ..removeWhere(
        (p) => p.sessionId == record.sessionId || !p.expiresAt.isAfter(now),
      )
      ..add(record.withWork(openWork: true));
    _diagnostics.record('session.parked', {
      'session_id': record.sessionId,
      'reason': reason,
      'parked': _parked.length,
    });
    if (_parked.length > StarSphereSessionRecord.maxParked) {
      unawaited(_trimParked());
    }
  }

  bool _trimming = false;

  Future<void> _trimParked() async {
    if (_trimming) return;
    _trimming = true;
    try {
      while (_parked.length > StarSphereSessionRecord.maxParked) {
        final over = await _takeParked(waitingToo: false);
        if (over == null) break; // all of them still work: they stay
        await _endStored(over, reason: 'parked_limit');
        await _storeState();
      }
    } finally {
      _trimming = false;
    }
  }

  /// Takes the oldest session left running that can be ended without
  /// cancelling work: one whose work is over, else (with [waitingToo]) one
  /// that only waits for the user's answer. Null when every one works.
  Future<StarSphereSessionRecord?> _takeParked({
    required bool waitingToo,
  }) async {
    StarSphereSessionRecord? waiting;
    for (final p in List.of(_parked)) {
      final work =
          await parkedWork?.call(p) ??
          (p.openTurn != null || p.openCalls.isNotEmpty
              ? StarSphereParkedWork.running
              : StarSphereParkedWork.waiting);
      if (work == StarSphereParkedWork.none && _parked.remove(p)) return p;
      if (work == StarSphereParkedWork.waiting) waiting ??= p;
    }
    if (!waitingToo || waiting == null || !_parked.remove(waiting)) return null;
    return waiting;
  }

  /// Continues the session left running in the conversation to open, when
  /// it is still usable. Null: create one. What it was created with may
  /// differ by now (the declared device tools do, once the catalogue is
  /// loaded): its open work can only be finished in it, so that is no
  /// reason to leave it.
  SessionHandle? _adoptParked() {
    final wanted = conversationId;
    if (wanted == null) return null;
    final usable = clock.now().add(adoptionExpiryMargin);
    for (final record in _parked.reversed) {
      if (record.conversationId == wanted && record.expiresAt.isAfter(usable)) {
        _parked.remove(record);
        final handle = _adopt(record);
        unawaited(_storeState());
        return handle;
      }
    }
    return null;
  }

  /// Removes the stored record when it is [sessionId]'s.
  Future<void> _clearRecord(SessionId sessionId, {required String reason}) {
    if (_record?.sessionId != sessionId.value) return Future.value();
    _record = null;
    _sequenceTimer?.cancel();
    _sequenceTimer = null;
    if (_parked.isNotEmpty) return _storeState();
    return _storeOp('clear', (store) async {
      await store.clear();
      _diagnostics.record('session.record_cleared', {
        'session_id': sessionId.value,
        'reason': reason,
      });
    });
  }

  /// The chat applied events of [sessionId] up to [sequence]: the next
  /// process subscribes after it. Written with a delay, so a restart may
  /// see an older value and get some events again (the chat ignores what
  /// it already has); never a newer one, so no event is skipped.
  void noteSequence(SessionId sessionId, int sequence) {
    final record = _record;
    if (record == null ||
        record.sessionId != sessionId.value ||
        sequence <= record.lastSequence) {
      return;
    }
    _record = record.withLastSequence(sequence);
    if (sessionStore == null) return;
    _sequenceTimer ??= Timer(
      sequenceWriteDelay,
      () => unawaited(flushSequence()),
    );
  }

  /// Writes the last noted sequence now.
  @visibleForTesting
  Future<void> flushSequence() {
    _sequenceTimer?.cancel();
    _sequenceTimer = null;
    final sessionId = _record?.sessionId;
    if (sessionId == null) return Future.value();
    return _storeOp('sequence', (store) async {
      final record = _record;
      // Ended or replaced while this was waiting: nothing to write.
      if (record == null || record.sessionId != sessionId) return;
      await store.write(_asStored(record));
    });
  }

  /// First start of the process: continues the stored session when it is
  /// still usable for what this client is about to do. Null: create one.
  Future<SessionHandle?> _adoptStored(
    String creationHash,
    int generation,
  ) async {
    final record = await _readStored();
    if (generation != _generation) {
      throw const CancelledException('Signed out while starting a session.');
    }
    _storeRead = true;
    if (record == null) return null;
    final wanted = conversationId;
    final now = clock.now();
    final String? refusal;
    if (!record.expiresAt.isAfter(now)) {
      refusal = 'expired';
    } else if (!record.expiresAt.isAfter(now.add(adoptionExpiryMargin))) {
      // Too close to its end to continue, but still counted as open.
      refusal = 'expiring';
    } else if (record.creationHash != creationHash && !record.openWork) {
      refusal = 'creation_changed';
    } else if (wanted != null && wanted != record.conversationId) {
      refusal = 'other_conversation';
    } else if (record.conversationId == null && canCreateConversation) {
      // Opened when no conversation could be created: tools and uploads
      // need one, so do not keep that state for another run.
      refusal = 'no_conversation';
    } else {
      refusal = null;
    }
    if (refusal != null) {
      _diagnostics.record('session.adopt_failed', {
        'session_id': record.sessionId,
        'reason': refusal,
      });
      if (refusal == 'expired') {
        // The platform stopped counting it (unless this device's clock is
        // ahead): no request. The record stays until a create replaces
        // it, so a refused create can still end this session.
        _orphan = record;
        return null;
      }
      if (record.openWork && refusal != 'expiring') {
        // Work is open in it: ending it would cancel that work.
        _park(record, reason: refusal);
      } else if (record.openWork) {
        _orphan = record; // over by itself in a moment
      } else {
        // Still open on the platform: end it before another one is created.
        final ended = await _endStored(record, reason: refusal);
        if (!ended) _orphan = record;
      }
      await _storeState();
      if (generation != _generation) {
        throw const CancelledException('Signed out while starting a session.');
      }
      return null;
    }
    return _adopt(record);
  }

  /// Makes the session of [record] the active one, continued after the last
  /// event this device applied.
  SessionHandle _adopt(StarSphereSessionRecord record) {
    final wanted = conversationId;
    final now = clock.now();
    final conversation = record.conversationId;
    // The chat of this process is empty: each chat that opens on this
    // session loads the conversation's earlier messages (see ChatBloc).
    if (conversation != null && wanted == null) _setConversation(conversation);
    final known = {for (final c in NexaCapability.values) c.name: c};
    final handle = SessionHandle(
      sessionId: SessionId(record.sessionId),
      expiresAt: record.expiresAt,
      grantedCapabilities: {
        for (final name in record.grantedCapabilities) ?known[name],
      },
      lastSequence: record.lastSequence,
      conversationId: conversation,
      grantedCapabilityTokens: record.grantedCapabilityTokens,
    );
    _current = handle;
    _currentConversation = conversation;
    _record = record.withWork(openWork: record.openWork);
    _adopted = true;
    _kept = false;
    if (record.openTurn case final turn?) _openTurns[handle.sessionId] = turn;
    if (record.openCalls.isNotEmpty) {
      onCallsContinued?.call(handle.sessionId, record.openCalls);
    }
    declaredToolsRefused = record.clientToolsRefused;
    _diagnostics.record('session.adopted', {
      'session_id': record.sessionId,
      'last_sequence': record.lastSequence,
      'expires_in_s': record.expiresAt.difference(now).inSeconds,
      'granted_tokens': (record.grantedCapabilityTokens.toList()..sort()).join(
        ',',
      ),
    });
    emit(NexaSessionStarted(now, handle.sessionId));
    return handle;
  }

  /// `DELETE` of a stored session this process does not continue, bounded
  /// by [storedEndTimeout]. True when the platform ended it or no longer
  /// knows it.
  Future<bool> _endStored(
    StarSphereSessionRecord record, {
    required String reason,
  }) async {
    var alreadyGone = false;
    try {
      await _transport
          .endSession(SessionId(record.sessionId))
          .timeout(storedEndTimeout);
    } on NexaException catch (e) {
      alreadyGone =
          isStaleStateError(e) ||
          e is SessionExpiredException ||
          (e is ServerException && e.statusCode == 404);
      if (!alreadyGone) {
        _diagnostics.record('session.orphan_end_failed', {
          'session_id': record.sessionId,
          'code': e.code.name,
        });
        return false;
      }
    } on Object catch (e) {
      _diagnostics.record('session.orphan_end_failed', {
        'session_id': record.sessionId,
        'code': e is TimeoutException ? 'timeout' : 'unknown',
      });
      return false;
    }
    _diagnostics.record('session.orphan_ended', {
      'session_id': record.sessionId,
      'reason': reason,
      'already_gone': alreadyGone,
    });
    return true;
  }

  /// No session is active in this process, but the store may still hold
  /// one from the previous run (or one this run could not end): end it
  /// and forget it, unless it belongs to [keepFor].
  ///
  /// With [leaving] (the user went to another conversation) a session with
  /// open work is left running instead.
  Future<void> _discardStored({
    required String reason,
    String? keepFor,
    bool leaving = false,
  }) async {
    var record = _orphan;
    _orphan = null;
    if (record == null) {
      // A start in flight is reading the same record: it decides.
      if (_storeRead || _starting != null) return;
      record = await _readStored();
      if (record == null) return;
      if (keepFor != null && record.conversationId == keepFor) return;
      _storeRead = true;
      if (leaving && record.openWork && record.expiresAt.isAfter(clock.now())) {
        _park(record, reason: reason);
        await _storeState();
        return;
      }
    }
    await _endStored(record, reason: reason);
    await _storeState();
  }

  /// Ends the active session. Safe to call when none is active.
  ///
  /// With a [sessionStore] and no active session, the session stored by
  /// the previous run (not continued yet) is ended too, so the next start
  /// cannot continue what the caller just left. [keepStoredFor] spares a
  /// stored session of that conversation (a history resume of the same
  /// conversation continues it).
  Future<void> end({String reason = 'host', String? keepStoredFor}) =>
      _end(reason: reason, keepStoredFor: keepStoredFor, discardStored: true);

  /// The user leaves the conversation of the active session for another one
  /// (or a new one). Unlike [end] this never cancels work: with [openWork]
  /// ([noteOpenWork], called before the caller resets its state) the
  /// session stays open on the platform and is continued when its
  /// conversation is opened again. Without open work it is ended.
  Future<void> leave({
    required String reason,
    required bool openWork,
    String? keepStoredFor,
  }) async {
    final handle = _current;
    final record = _record;
    if (handle == null ||
        !openWork ||
        record == null ||
        record.sessionId != handle.sessionId.value ||
        record.conversationId == null ||
        !handle.expiresAt.isAfter(clock.now())) {
      return _end(
        reason: reason,
        keepStoredFor: keepStoredFor,
        discardStored: true,
        leaving: true,
      );
    }
    _current = null;
    _currentConversation = null;
    _adopted = false;
    _kept = false;
    _record = null;
    _sequenceTimer?.cancel();
    _sequenceTimer = null;
    _park(record, reason: reason);
    await _storeState();
  }

  /// The platform refused another session (too many open): ends the oldest
  /// one left running that does not work any more, or only waits for the
  /// user. False when there is none.
  Future<bool> makeRoom() async {
    final taken = await _takeParked(waitingToo: true);
    if (taken == null) return false;
    final ended = await _endStored(taken, reason: 'rate_limited');
    await _storeState();
    return ended;
  }

  /// Sign-out: ends every session left running, those of the previous run
  /// too (after [end], which reads the store).
  Future<void> endParked() async {
    final all = List.of(_parked);
    _parked.clear();
    _openTurns.clear();
    await Future.wait([
      for (final p in all) _endStored(p, reason: 'signed_out'),
    ]);
  }

  Future<void> _end({
    required String reason,
    required bool discardStored,
    String? keepStoredFor,
    bool leaving = false,
  }) async {
    final handle = _current;
    if (handle == null) {
      if (discardStored && sessionStore != null) {
        await _discardStored(
          reason: reason,
          keepFor: keepStoredFor,
          leaving: leaving,
        );
      }
      return;
    }
    _current = null;
    _currentConversation = null;
    _adopted = false;
    _kept = false;
    try {
      await _transport.endSession(handle.sessionId);
    } on NexaException catch (e) {
      if (isStaleStateError(e) ||
          (e is ServerException && e.statusCode == 404)) {
        // Already gone on the server: that is the outcome we wanted.
        _diagnostics.record('session.end_already_gone', {
          'session_tail': idTail(handle.sessionId.value),
        });
      } else {
        // The code only: the message can be server-supplied text.
        _logger.log(NexaLogLevel.warning, 'endSession failed: ${e.code.name}');
      }
    } finally {
      _diagnostics.record('session.ended', {
        'session_id': handle.sessionId.value,
        'reason': reason,
      });
      emit(NexaSessionEnded(clock.now(), handle.sessionId, reason: reason));
      if (sessionStore != null) {
        await _clearRecord(handle.sessionId, reason: reason);
      }
    }
  }

  /// Removes the stored record, whatever it holds, and stops persisting
  /// (sign-out: the store belongs to the account that just left).
  Future<void> forgetStore() async {
    final store = sessionStore;
    if (store == null) return;
    _sequenceTimer?.cancel();
    _sequenceTimer = null;
    _record = null;
    _orphan = null;
    _parked.clear();
    // After the operations already queued, so nothing lands after it.
    Object? failure;
    await (_storeQueue = _storeQueue.then((_) async {
      try {
        await store.clear();
      } on Object catch (e) {
        failure = e;
      }
    }));
    sessionStore = null;
    _diagnostics.record('session.record_cleared', {
      'reason': 'signed_out',
      'ok': failure == null,
    });
    if (failure case final Object e) throw e;
  }

  /// Marks the session as ended by the server (no network call).
  void markEnded(SessionId sessionId, String reason) {
    if (_current?.sessionId == sessionId) {
      _current = null;
      _currentConversation = null;
      _adopted = false;
      _kept = false;
      unawaited(_clearRecord(sessionId, reason: reason));
      _diagnostics.record('session.ended', {
        'session_id': sessionId.value,
        'reason': reason,
        'by': 'server',
      });
      emit(NexaSessionEnded(clock.now(), sessionId, reason: reason));
      // The platform ends sessions with `server_ended` on a subject revoke
      // or account disable: ask the host provider once right away (shared
      // with any refresh in flight). A StarSphereSignedOutException latches
      // the signed-out state (the client then closes chat and voice); any
      // other outcome keeps today's behaviour.
      if (reason == SessionEndReason.serverEnded.name) {
        unawaited(_recheckCredential());
      }
    }
  }

  Future<void> _recheckCredential() async {
    _diagnostics.record('auth.recheck', {'trigger': 'server_ended'});
    try {
      await _credentials.forceRefresh();
    } on Object {
      // Signed out: latched by CredentialManager. Transient: the next
      // request renews as usual.
    }
  }

  /// Publishes a lifecycle event.
  void emit(NexaLifecycleEvent event) {
    if (!_lifecycle.isClosed) _lifecycle.add(event);
  }

  /// Releases resources.
  Future<void> dispose() async {
    // A stored session this process never used is left for the next run, and
    // so is one with open work (the app closing cancels nothing).
    if (sessionStore != null && noteOpenWork()) {
      await leave(reason: 'dispose', openWork: true);
    } else {
      await _end(reason: 'dispose', discardStored: false);
    }
    _sequenceTimer?.cancel();
    _sequenceTimer = null;
    _credentials.clear();
    await _signOuts.close();
    await _lifecycle.close();
    await _interactionEvents.close();
  }
}
