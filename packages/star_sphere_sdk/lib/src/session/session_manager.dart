import 'dart:async';

import 'package:clock/clock.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/conversation/conversation_coordinator.dart';

/// One page of a conversation's persisted messages (oldest first).
final class ChatHistoryPage {
  const ChatHistoryPage(this.messages, {this.nextBefore});

  final List<ChatMessage> messages;

  /// Pass as `beforeSeq` for the next older page; null at the start.
  final int? nextBefore;
}

/// Owns the single active session: starts it with a fresh credential, exposes
/// the handle, ends it, and publishes lifecycle events to the host.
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
      _diagnostics.record('session.dropped_stale', {
        'session_tail': idTail(current.sessionId.value),
      });
    }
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

      SessionHandle handle;
      try {
        handle = await openRecovering(tools);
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
        handle = await open(const []);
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

  /// Ends the active session. Safe to call when none is active.
  Future<void> end({String reason = 'host'}) async {
    final handle = _current;
    if (handle == null) return;
    _current = null;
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
    }
  }

  /// Marks the session as ended by the server (no network call).
  void markEnded(SessionId sessionId, String reason) {
    if (_current?.sessionId == sessionId) {
      _current = null;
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
    await end(reason: 'dispose');
    _credentials.clear();
    await _signOuts.close();
    await _lifecycle.close();
    await _interactionEvents.close();
  }
}
