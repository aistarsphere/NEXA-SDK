import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:bloc/bloc.dart';
import 'package:clock/clock.dart';
import 'package:injectable/injectable.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_state.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_message_api.dart';
import 'package:star_sphere_sdk/src/permissions/nexa_permission_handler.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/src/session/session_store.dart'
    show StarSphereOpenTurn;
import 'package:uuid/uuid.dart';

/// Orchestrates one chat screen: session start, event subscription with
/// ordering/de-duplication, automatic reconnection, sending/retrying/
/// cancelling messages, tool actions and permission round-trips.
///
/// All conversation mutations go through [ConversationReducer]; the bloc
/// never edits messages directly.
///
/// ## Reconnect policy
/// The transport makes one attempt per subscription. When it fails with a
/// retryable error (or closes before `session_ended`) the bloc enters
/// [ChatConnection.reconnecting] and resubscribes from the sequencer's last
/// applied sequence after an exponential back-off
/// (`eventPollInterval × 2^attempt` ±20 % jitter, capped at 15 s), up to
/// [StarSphereConfig.maxReconnectAttempts]. A transient failure of the host's auth
/// provider (a retryable `AuthenticationException`) is retried the same way.
/// Signed-out, rejected-credential, session-expiry and quota errors are never
/// retried automatically: they end in
/// [ChatConnection.disconnected] with an error the UI surfaces, and a user
/// retry starts a fresh session when the old one is gone.
@injectable
final class ChatBloc extends Bloc<ChatEvent, ChatState> {
  ChatBloc(
    this._sessions,
    this._reducer,
    this._permissions,
    this._logger,
    StarSphereConfig config,
    this._diagnostics,
  ) : _config = config,
      _languageTag = config.languageTag,
      super(const ChatState()) {
    // Sequential processing: transport events, sends and connection changes
    // must not interleave (bloc's default is concurrent). The permission
    // round-trip is the exception because it awaits a host dialog.
    on<ChatStarted>(_onStarted, transformer: _sequential());
    on<ChatMessageSent>(_onSent, transformer: _sequential());
    on<ChatOlderRequested>(_onOlder, transformer: _sequential());
    on<ChatOlderLoaded>(_onOlderLoaded, transformer: _sequential());
    on<ChatHistoryMerged>(_onHistoryMerged, transformer: _sequential());
    on<ChatMessageRetried>(_onRetried, transformer: _sequential());
    on<ChatMessageDiscarded>(_onDiscarded, transformer: _sequential());
    on<ChatQueueFlushRequested>(_onFlushQueue, transformer: _sequential());
    on<ChatGenerationCancelled>(_onCancelled, transformer: _sequential());
    on<ChatToolActionSubmitted>(_onToolAction, transformer: _sequential());
    on<ChatPermissionAnswered>(_onPermissionAnswered);
    on<ChatEnded>(_onEnded, transformer: _sequential());
    on<ChatTransportEventReceived>(
      _onTransportEvent,
      transformer: _sequential(),
    );
    on<ChatTransportFailed>(_onTransportFailed, transformer: _sequential());
    on<ChatTransportClosed>(_onTransportClosed, transformer: _sequential());
    on<ChatReconnectRequested>(
      _onReconnectRequested,
      transformer: _sequential(),
    );
    on<ChatSignedOut>(_onSignedOut, transformer: _sequential());
    on<ChatVoiceMessageSent>(_onVoiceSent, transformer: _sequential());
    on<ChatVoiceMessageRetried>(_onVoiceRetried, transformer: _sequential());
    on<ChatVoiceMessageDiscarded>(
      _onVoiceDiscarded,
      transformer: _sequential(),
    );
    on<ChatVoiceUploadProgressed>(_onVoiceProgress, transformer: _sequential());
    on<ChatVoiceUploadFinished>(_onVoiceUploaded, transformer: _sequential());
    on<ChatVoiceUploadResumed>(_onVoiceResumed, transformer: _sequential());
    _signOutSub = _sessions.signOuts.listen((_) {
      if (!isClosed) add(const ChatSignedOut());
    });
  }

  StreamSubscription<void>? _signOutSub;

  void _onSignedOut(ChatSignedOut event, Emitter<ChatState> emit) {
    _cancelReconnect();
    _cancelVoiceUploads();
    _subscriptionGeneration++;
    unawaited(_subscription?.cancel());
    _subscription = null;
    _sessionId = null;
    _olderWaiting = 0;
    _deltas.clear();
    _attachments.clear();
    _diagnostics.record('chat.signed_out');
    emit(
      const ChatState(
        connection: ChatConnection.disconnected,
        error: AuthenticationException('Signed out.', signedOut: true),
      ),
    );
  }

  /// One shared FIFO across the handlers that use it (bloc applies a
  /// transformer per event type, so the queue is shared via [_queue]).
  EventTransformer<E> _sequential<E extends ChatEvent>() =>
      (events, mapper) => _queue.enqueue(events, mapper);

  final _SequentialQueue<ChatEvent> _queue = _SequentialQueue();

  static const Duration maxReconnectBackoff = Duration(seconds: 15);

  final SessionManager _sessions;
  final ConversationReducer _reducer;
  final NexaPermissionHandler _permissions;
  final NexaLogger _logger;
  final NexaDiagnostics _diagnostics;

  /// The client's diagnostics (the chat view records its draft's steps).
  NexaDiagnostics get diagnostics => _diagnostics;
  final StarSphereConfig _config;
  final EventSequencer _sequencer = EventSequencer();
  static const _uuid = Uuid();

  String _languageTag;
  StreamSubscription<ConversationEvent>? _subscription;
  int _subscriptionGeneration = 0;
  SessionId? _sessionId;
  Timer? _reconnectTimer;
  int _reconnectAttempts = 0;

  /// Armed when the reconnect budget ran out on a retryable failure (the
  /// network was gone longer than the back-off): the stream is tried again
  /// every [slowRetryInterval] with a fresh budget while the chat is open,
  /// so it comes back by itself when the network does (open reviews are
  /// re-read and can be answered again). The banner's Retry stays.
  bool _slowRetry = false;

  /// How often a stream whose reconnect budget ran out is tried again (a
  /// seam for tests).
  Duration slowRetryInterval = const Duration(seconds: 20);
  DateTime? _expiryRestartAt;

  /// The conversation the current session joined (for stale recovery).
  String? _sessionConversation;

  /// Messages already re-sent once after a stale-id recovery (no loops).
  final Set<ClientMessageId> _staleRetried = {};

  /// Last restart after the event stream reported a stale id (at most
  /// once a minute, so a server that keeps refusing cannot loop).
  DateTime? _staleRestartAt;

  bool _probingGone = false;

  /// Old conversation to log once the restarted session is up.
  String? _staleToLog;
  bool _staleLogPending = false;

  /// Text deltas applied per assistant message (diagnostics: first token
  /// and delta count).
  final Map<MessageId, int> _deltas = {};

  /// Attachments per message, so a retry resends them.
  final Map<ClientMessageId, List<String>> _attachments = {};

  final StreamController<ConversationEvent> _toolEvents =
      StreamController<ConversationEvent>.broadcast();

  /// labeeb.sdk/1 tool, job, asset and UI events, in sequence order, for
  /// the tool-call controller.
  Stream<ConversationEvent> get toolEvents => _toolEvents.stream;

  /// Capabilities the backend granted for this session.
  Set<NexaCapability> get grantedCapabilities =>
      _sessions.current?.grantedCapabilities ?? const {};

  /// The active session (tool-call answers are scoped to it).
  SessionId? get sessionId => _sessionId;

  /// The server conversation of this chat (null without server history).
  String? get conversationId => _sessions.conversationId;

  /// Sends a `nexa.ui/1` touch event as `ui_event` on `POST /messages`.
  /// Returns the gateway error code when it was refused (e.g. a stale
  /// document answers `unknown_ui_component`), null when accepted.
  Future<String?> sendUiEvent(NexaUiEvent event) async {
    final id = _sessionId;
    if (id == null) return 'session_not_found';
    final clientId = ClientMessageId(_uuid.v4());
    try {
      await _sessions.transport.sendMessage(
        id,
        OutgoingMessage(
          clientMessageId: clientId,
          languageTag: _languageTag,
          uiEvent: event.toJson(),
        ),
      );
      _diagnostics.record('chat.ui_event', {
        'ui_id': event.uiId,
        'component_id': event.componentId,
        'event': event.event,
      });
      return null;
    } on NexaException catch (e) {
      final code = gatewayErrorCode(e) ?? e.code.name;
      _diagnostics.record('chat.ui_event_failed', {
        ...nexaErrorFields(e),
        'gateway_code': code,
      });
      return code;
    }
  }

  /// Updates the language hint sent with messages.
  set languageTag(String tag) => _languageTag = tag;

  Future<void> _onStarted(ChatStarted event, Emitter<ChatState> emit) async {
    if (state.connection == ChatConnection.connected ||
        state.connection == ChatConnection.connecting ||
        state.connection == ChatConnection.reconnecting) {
      return;
    }
    _cancelReconnect();
    // Turns of a call recorded by the gateway (see the coordinator).
    _persistedSub ??= _sessions.coordinator?.persistedMessages.listen((m) {
      // They are of the current conversation: a chat still mounted under
      // another one keeps its own messages.
      final mine = _sessionConversation;
      if (!isClosed && (mine == null || mine == _sessions.conversationId)) {
        add(ChatHistoryMerged(m));
      }
    });
    emit(
      state.copyWith(connection: ChatConnection.connecting, clearError: true),
    );
    _showCachedHistory(emit);
    try {
      final handle = await _sessions.start();
      final resuming = handle.sessionId == _sessionId;
      _sessionId = handle.sessionId;
      _sessionConversation = _sessions.conversationId;
      if (_staleLogPending) {
        _staleLogPending = false;
        _sessions.noteStaleRecovered(_staleToLog, via: 'chat_stream');
      }
      if (!resuming) {
        _sequencer.reset(handle.sessionId, lastApplied: handle.lastSequence);
      }
      final after = resuming ? _sequencer.lastApplied : handle.lastSequence;
      // Its reply may still be on the way (read before the state below is
      // noted as this chat's).
      final owed = resuming ? null : _sessions.openTurn(handle.sessionId);
      _owed = owed;
      // A session continued from the previous run is subscribed after its
      // `session_started`, which would otherwise make it active.
      final adopted = _sessions.isAdopted(handle.sessionId);
      // Its events before the stored sequence are not replayed, so every
      // chat that opens on it (the first, and one opened again after
      // leaving the screen) shows the earlier messages from the
      // conversation's history, as after a history resume.
      if (adopted &&
          !resuming &&
          _sessions.conversationId != null &&
          _sessions.historyLoader != null) {
        _sessions.resumePending = true;
      }
      emit(
        state.copyWith(
          conversation: state.conversation.copyWith(
            phase: resuming
                ? state.conversation.phase
                : adopted
                ? ConversationPhase.active
                : ConversationPhase.starting,
            sessionId: handle.sessionId,
            sessionExpiresAt: handle.expiresAt,
            lastSequence: after,
            endReason: null,
          ),
          connection: ChatConnection.connected,
          reconnectAttempt: 0,
        ),
      );
      _subscribe(handle.sessionId, after);
      await _loadResumedHistory(emit);
      // Only when subscribed after its start: a session of this process is
      // followed from its first event, which starts the reply again.
      if (adopted) _showOwedReply(owed, handle.sessionId, emit);
      if (_renewed) {
        // What was added to the conversation after the old session ended is
        // in no event of the new one.
        _renewed = false;
        _askForNewest();
      }
    } on NexaException catch (e) {
      emit(state.copyWith(connection: ChatConnection.disconnected, error: e));
    }
  }

  /// The reply the continued session still owed when this chat opened on it.
  StarSphereOpenTurn? _owed;

  /// A reply that started before this chat opened shows as in progress: its
  /// first events are not sent again, its completion fills it by id.
  void _showOwedReply(
    StarSphereOpenTurn? owed,
    SessionId sessionId,
    Emitter<ChatState> emit,
  ) {
    final reply = owed?.replyId;
    if (reply == null ||
        _sessionId != sessionId ||
        !_owes(state.conversation)) {
      return;
    }
    final id = MessageId(reply);
    if (state.conversation.messageById(id) != null) return;
    emit(
      state.copyWith(
        conversation: state.conversation.copyWith(
          messages: [
            ...state.conversation.messages,
            ChatMessage(
              id: id,
              role: MessageRole.assistant,
              status: MessageStatus.streaming,
              createdAt: owed?.startedAt ?? DateTime.now().toUtc(),
            ),
          ],
        ),
      ),
    );
  }

  /// Whether the reply in [_owed] is still missing: nothing of the
  /// assistant came after the user's last message.
  bool _owes(ConversationState c) =>
      _owed != null &&
      c.phase != ConversationPhase.ended &&
      _lastOfTurn(c)?.role != MessageRole.assistant;

  /// The newest message that is part of a turn: one that was delivered by
  /// itself answers no message of the user.
  static ChatMessage? _lastOfTurn(ConversationState c) =>
      c.messages.where((m) => !m.delivered).lastOrNull;

  /// What the conversation waits for, for a chat opened on it later.
  StarSphereOpenTurn? _openTurnOf(ConversationState c) {
    if (_turnOpen(c)) {
      final reply = c.messages
          .where(
            (m) =>
                m.role == MessageRole.assistant &&
                m.status == MessageStatus.streaming,
          )
          .lastOrNull;
      return (replyId: reply?.id.value, startedAt: reply?.createdAt);
    }
    return _owes(c) ? _owed : null;
  }

  /// The session on screen ended by itself and is being replaced.
  bool _renewed = false;

  void _askForNewest() {
    final cid = _sessionConversation;
    if (cid != null) _sessions.onHistoryMayHaveChanged?.call(cid);
  }

  /// A message of the user in this session that has no reply yet, or a
  /// reply still being written.
  static bool _turnOpen(ConversationState c) {
    if (c.phase == ConversationPhase.ended) return false;
    if (c.isAssistantResponding) return true;
    final last = _lastOfTurn(c);
    return last != null &&
        last.role == MessageRole.user &&
        last.clientMessageId != null &&
        (last.status == MessageStatus.pending ||
            last.status == MessageStatus.sent);
  }

  MessageId? _seen;

  /// Tells the session owner whether a turn is open, and which message the
  /// user has on screen.
  void _noteConversation(ConversationState c) {
    if (_sessionId case final id?) _sessions.noteTurn(id, _openTurnOf(c));
    final cid = _sessionConversation;
    if (cid == null) return;
    for (final m in c.messages.reversed) {
      if (m.role != MessageRole.assistant ||
          m.status != MessageStatus.completed) {
        continue;
      }
      if (m.id != _seen) {
        _seen = m.id;
        _sessions.onSeen?.call(cid, m);
      }
      return;
    }
  }

  /// The conversation whose cached messages are on screen, waiting for the
  /// fresh page to merge into them.
  String? _cachedShownFor;

  /// An opened conversation shows the messages last loaded on this device
  /// at once (before the session starts and the fresh page arrives).
  void _showCachedHistory(Emitter<ChatState> emit) {
    final cid = _sessions.conversationId;
    final cached = _sessions.cachedHistory;
    if (cid == null || cached == null) return;
    if (state.conversation.messages.isNotEmpty) return;
    final page = cached(cid);
    if (page == null || page.messages.isEmpty) return;
    _cachedShownFor = cid;
    emit(
      state.copyWith(
        conversation: _withOlder(state.conversation, page.messages),
        olderBefore: page.nextBefore,
        clearOlderBefore: page.nextBefore == null,
      ),
    );
    _diagnostics.record('chat.history_cached', {
      'messages': page.messages.length,
    });
  }

  /// A resumed server conversation shows its earlier messages first.
  Future<void> _loadResumedHistory(Emitter<ChatState> emit) async {
    final cid = _sessions.conversationId;
    final load = _sessions.historyLoader;
    if (!_sessions.resumePending || cid == null || load == null) return;
    _sessions.resumePending = false;
    try {
      final page = await load(cid);
      // Over the cached copy: the server's page wins (edits, new messages,
      // order by time); otherwise it goes in front of what is on screen.
      final merge = _cachedShownFor == cid;
      _cachedShownFor = null;
      emit(
        state.copyWith(
          conversation: merge
              ? _reducer.mergePersisted(state.conversation, page.messages)
              : _withOlder(state.conversation, page.messages),
          olderBefore: page.nextBefore,
          clearOlderBefore: page.nextBefore == null,
        ),
      );
    } on Object catch (e) {
      _diagnostics.record('chat.history_load_failed', {
        'error': e.runtimeType.toString(),
      });
      // Still to show: "load older" (and the next start) asks again.
      if (_sessions.conversationId == cid) {
        _sessions.resumePending = true;
        emit(state.copyWith(olderBefore: _firstPageRetry));
      }
    }
  }

  /// [ChatState.olderBefore] while the first page of a resumed conversation
  /// is still to load (its request failed). Never sent as `before_seq`.
  static const int _firstPageRetry = ChatState.firstPageRetry;

  /// The first history page of the conversation on screen failed to load
  /// and `ChatOlderRequested` asks for it again. False once the user left
  /// that conversation (the placeholder in [ChatState.olderBefore] is only
  /// dropped by the next request).
  bool get canRetryFirstHistoryPage =>
      state.historyFirstPageFailed &&
      _sessions.conversationId != null &&
      _sessions.resumePending;

  StreamSubscription<List<ChatMessage>>? _persistedSub;

  void _onHistoryMerged(ChatHistoryMerged event, Emitter<ChatState> emit) {
    final merged = _reducer.mergePersisted(state.conversation, event.messages);
    if (merged != state.conversation) {
      emit(state.copyWith(conversation: merged));
    }
  }

  /// [older] messages in front of the conversation, without duplicates.
  ConversationState _withOlder(
    ConversationState conversation,
    List<ChatMessage> older,
  ) {
    final known = {for (final m in conversation.messages) m.id};
    return conversation.copyWith(
      messages: [
        for (final m in older)
          if (!known.contains(m.id)) m,
        ...conversation.messages,
      ],
    );
  }

  /// Next older page of a resumed conversation (cursor kept on failure).
  /// The request itself runs outside the event queue and comes back as
  /// [ChatOlderLoaded], so a slow page never holds back stream events,
  /// Stop or a send.
  void _onOlder(ChatOlderRequested event, Emitter<ChatState> emit) {
    final cid = _sessions.conversationId;
    final load = _sessions.historyLoader;
    final before = state.olderBefore;
    // The first page failed earlier: ask for it again (no cursor).
    final first = cid != null && _sessions.resumePending;
    if (before == _firstPageRetry && !first) {
      // The user left that conversation: nothing to retry.
      emit(state.copyWith(clearOlderBefore: true));
      return;
    }
    if (cid == null || load == null || before == null) return;
    if (state.loadingOlder) {
      // As when requests queued behind the one in flight: run after it.
      _olderWaiting++;
      return;
    }
    if (first) _sessions.resumePending = false;
    emit(state.copyWith(loadingOlder: true));
    final request = ++_olderRequest;
    unawaited(() async {
      ChatHistoryPage? page;
      Object? error;
      try {
        page = await load(cid, beforeSeq: first ? null : before);
      } on Object catch (e) {
        error = e;
      }
      if (isClosed) return;
      add(
        ChatOlderLoaded(
          request: request,
          conversationId: cid,
          before: before,
          first: first,
          page: page,
          error: error,
        ),
      );
    }());
  }

  int _olderRequest = 0;

  /// Requests made while a page was loading.
  int _olderWaiting = 0;

  void _onOlderLoaded(ChatOlderLoaded event, Emitter<ChatState> emit) {
    final sameConversation = _sessions.conversationId == event.conversationId;
    final page = event.page;
    if (page == null) {
      _diagnostics.record('chat.history_older_failed', {
        'error': event.error.runtimeType.toString(),
      });
      if (event.first && sameConversation) _sessions.resumePending = true;
    }
    // A request the chat no longer waits for (signed out meanwhile, or a
    // newer request is out): its page is dropped.
    if (event.request != _olderRequest || !state.loadingOlder) return;
    if (_olderWaiting > 0) {
      _olderWaiting--;
      add(const ChatOlderRequested());
    }
    if (page == null ||
        !sameConversation ||
        state.olderBefore != event.before) {
      emit(state.copyWith(loadingOlder: false));
      return;
    }
    emit(
      state.copyWith(
        conversation: _withOlder(state.conversation, page.messages),
        olderBefore: page.nextBefore,
        clearOlderBefore: page.nextBefore == null,
        loadingOlder: false,
      ),
    );
  }

  void _subscribe(SessionId sessionId, int after) {
    unawaited(_subscription?.cancel());
    // Generation guard: callbacks from a superseded subscription (e.g. the
    // onDone that follows an onError) must not feed the bloc.
    final generation = ++_subscriptionGeneration;
    bool live() => generation == _subscriptionGeneration && !isClosed;
    final since = clock.now();
    _diagnostics.record('chat.stream_subscribe', {
      'session_id': sessionId.value,
      'after': after,
    });
    _subscription = _sessions.transport
        .events(sessionId, afterSequence: after)
        .listen(
          (e) {
            if (live()) add(ChatTransportEventReceived(e));
          },
          onError: (Object e) {
            if (!live()) return;
            _subscriptionGeneration++; // ignore the trailing onDone
            final error = e is NexaException
                ? e
                : UnknownNexaException(e.toString(), cause: e);
            _diagnostics.record('chat.stream_failed', nexaErrorFields(error));
            add(
              ChatTransportFailed(
                error,
                openFor: clock.now().difference(since),
              ),
            );
          },
          onDone: () {
            if (!live()) return;
            _diagnostics.record('chat.stream_closed');
            add(ChatTransportClosed(openFor: clock.now().difference(since)));
          },
        );
  }

  void _onTransportEvent(
    ChatTransportEventReceived event,
    Emitter<ChatState> emit,
  ) {
    final result = _sequencer.accept(event.event);
    if (_reconnectAttempts != 0 || state.reconnectAttempt != 0) {
      // Any accepted event proves the new subscription works.
      _reconnectAttempts = 0;
      emit(
        state.copyWith(
          reconnectAttempt: 0,
          connection: ChatConnection.connected,
        ),
      );
    }
    switch (result.verdict) {
      case SequencerVerdict.duplicate:
      case SequencerVerdict.buffered:
        return;
      case SequencerVerdict.gapSkipped:
        _diagnostics.record('chat.event_gap', {
          'last_applied': _sequencer.lastApplied,
        });
        _logger.log(
          NexaLogLevel.warning,
          'Event gap skipped; resyncing from ${_sequencer.lastApplied}',
        );
        _applyAll(result.ready, emit);
        final id = _sessionId;
        if (id != null) _subscribe(id, _sequencer.lastApplied);
      case SequencerVerdict.apply:
        _applyAll(result.ready, emit);
    }
  }

  void _applyAll(List<ConversationEvent> events, Emitter<ChatState> emit) {
    var conversation = state.conversation;
    var connection = state.connection;
    var expired = false;
    for (final e in events) {
      conversation = _reducer.reduce(conversation, e);
      if (e is ContractToolCallEvent ||
          e is ToolCallProgressEvent ||
          e is AssetCreatedEvent ||
          e is UiPresentedEvent ||
          (e is AssistantMessageCompletedEvent && e.delivery != null)) {
        if (!_toolEvents.isClosed) _toolEvents.add(e);
      }
      // interaction/v1: reviews, cards, progress messages and the session
      // end, for the client's interaction controller.
      if (e is InteractionPresentedEvent ||
          e is InteractionUpdatedEvent ||
          e is ToolCallProgressEvent ||
          e is ContractToolCallEvent ||
          e is AssistantTextDeltaEvent ||
          e is AssistantMessageCompletedEvent ||
          e is SessionEndedEvent) {
        _sessions.publishInteractionEvent(e);
      }
      if (_diagnostics.enabled) _recordEvent(e, conversation);
      switch (e) {
        case ConversationUpdatedEvent(
          :final conversationId,
          :final unreadCount,
        ):
          _sessions.onConversationUpdated?.call(conversationId, unreadCount);
        case SessionEndedEvent(:final reason, :final sessionId):
          connection = ChatConnection.disconnected;
          // A session continued from the previous run, or kept when its
          // conversation was opened again, that was already over on the
          // platform: carry on in a new one, as after an expiry. Not when
          // the platform ended it for the account (revoke, disable) or
          // its quota.
          final continuedAndOver =
              (_sessions.isAdopted(sessionId) || _sessions.isKept(sessionId)) &&
              reason != SessionEndReason.serverEnded &&
              reason != SessionEndReason.quotaExceeded;
          _sessions.markEnded(sessionId, reason.name);
          expired = reason == SessionEndReason.expired || continuedAndOver;
        case QuotaUpdatedEvent(exceeded: true):
          _logger.log(NexaLogLevel.info, 'Quota exceeded for session');
        default:
          break;
      }
    }
    emit(state.copyWith(conversation: conversation, connection: connection));
    final applied = _sessionId;
    if (applied != null) {
      _sessions.noteSequence(applied, _sequencer.lastApplied);
    }
    // An idle session timed out on the server: continue the same
    // conversation in a new session instead of stopping the chat.
    if (expired) _restartAfterExpiry(emit);
  }

  void _recordEvent(ConversationEvent e, ConversationState conversation) {
    switch (e) {
      case UserMessageAcceptedEvent(:final clientMessageId, :final messageId):
        _diagnostics.record('chat.user_accepted', {
          'client_message_id': clientMessageId.value,
          'message_id': messageId.value,
          'seq': e.sequence,
        });
      case UserMessageRejectedEvent(:final clientMessageId, :final error):
        _diagnostics.record('chat.user_rejected', {
          'client_message_id': clientMessageId.value,
          'error_code': error.code,
          'seq': e.sequence,
        });
      case AssistantMessageStartedEvent(:final messageId):
        _deltas[messageId] = 0;
        _diagnostics.record('chat.assistant_started', {
          'message_id': messageId.value,
          'seq': e.sequence,
        });
      case AssistantTextDeltaEvent(:final messageId, :final text):
        final n = (_deltas[messageId] ?? 0) + 1;
        _deltas[messageId] = n;
        if (n == 1) {
          _diagnostics.record('chat.assistant_first_delta', {
            'message_id': messageId.value,
            'seq': e.sequence,
            'text_len': text.length,
          });
        }
      case AssistantMessageCompletedEvent(
        :final messageId,
        :final finishReason,
      ):
        String? text;
        for (final m in conversation.messages) {
          if (m.id == messageId) text = m.text;
        }
        _diagnostics.record('chat.assistant_completed', {
          'message_id': messageId.value,
          'seq': e.sequence,
          'finish_reason': finishReason.name,
          'deltas': _deltas.remove(messageId) ?? 0,
          'text_len': text?.length,
          if (_diagnostics.captureContent) 'text': text,
        });
      case MessageFailedEvent(:final messageId, :final error):
        _deltas.remove(messageId);
        _diagnostics.record('chat.assistant_failed', {
          'message_id': messageId.value,
          'error_code': error.code,
          'retryable': error.retryable,
          'seq': e.sequence,
        });
      case MessageCancelledEvent(:final messageId):
        _deltas.remove(messageId);
        _diagnostics.record('chat.assistant_cancelled', {
          'message_id': messageId.value,
          'seq': e.sequence,
        });
      case SessionEndedEvent(:final reason):
        _diagnostics.record('chat.session_ended_event', {
          'reason': reason.name,
          'seq': e.sequence,
        });
      default:
        break;
    }
  }

  Future<void> _onSent(ChatMessageSent event, Emitter<ChatState> emit) async {
    final text = event.text.trim();
    // Offline (or messages already waiting): it waits, dimmed, and goes out
    // in order when the connection returns. Files are uploaded first, so a
    // message with files is never queued.
    if (text.isNotEmpty &&
        event.attachments.isEmpty &&
        (state.canQueue ||
            (state.queued.isNotEmpty &&
                state.conversation.phase != ConversationPhase.ended))) {
      final clientId = ClientMessageId(_uuid.v4());
      emit(
        state.copyWith(
          conversation: _reducer.addPendingUserMessage(
            state.conversation,
            clientMessageId: clientId,
            text: text,
            now: clock.now(),
          ),
          queued: {...state.queued, clientId},
        ),
      );
      _diagnostics.record('chat.queued', {'queued': state.queued.length});
      return;
    }
    final sessionId = _sessionId;
    // canSend already covers pending sends, streaming replies, quota and
    // connection state; this is the single gate against double submission.
    if (text.isEmpty || sessionId == null || !state.canSend) return;
    final clientId = ClientMessageId(_uuid.v4());
    if (event.attachments.isNotEmpty) {
      _attachments[clientId] = event.attachments;
    }
    await _send(sessionId, clientId, text, emit);
  }

  /// A failed (or still queued) message of this device is removed.
  void _onDiscarded(ChatMessageDiscarded event, Emitter<ChatState> emit) {
    final id = event.clientMessageId;
    final m = state.conversation.messages
        .where((m) => m.clientMessageId == id)
        .firstOrNull;
    if (m == null ||
        (m.status != MessageStatus.failed && !state.queued.contains(id))) {
      return;
    }
    _attachments.remove(id);
    emit(
      state.copyWith(
        conversation: state.conversation.copyWith(
          messages: [
            for (final x in state.conversation.messages)
              if (x.clientMessageId != id) x,
          ],
        ),
        queued: {...state.queued}..remove(id),
      ),
    );
    _diagnostics.record('chat.message_discarded');
  }

  /// The queued message being sent now (the next one waits for its reply).
  ClientMessageId? _flushing;

  /// Sends the next message written offline. Events run one at a time in
  /// this bloc, so the next one is started from [onChange] once this one
  /// is accepted and answered (never awaited here).
  Future<void> _onFlushQueue(
    ChatQueueFlushRequested event,
    Emitter<ChatState> emit,
  ) async {
    if (_flushing != null ||
        state.queued.isEmpty ||
        state.connection != ChatConnection.connected) {
      return;
    }
    final sessionId = _sessionId;
    if (sessionId == null) return;
    final next = state.conversation.messages
        .where((m) => m.clientMessageId != null)
        .where((m) => state.queued.contains(m.clientMessageId))
        .firstOrNull;
    if (next == null) {
      emit(state.copyWith(queued: const {}));
      return;
    }
    final id = next.clientMessageId!;
    _flushing = id;
    emit(state.copyWith(queued: {...state.queued}..remove(id)));
    await _send(sessionId, id, next.text, emit);
    final failed = state.conversation.messages
        .where((m) => m.clientMessageId == id)
        .any((m) => m.status == MessageStatus.failed);
    // Failed: it shows Resend / Delete; the rest wait for the next return
    // of the connection.
    if (failed) _flushing = null;
  }

  @override
  void onChange(Change<ChatState> change) {
    super.onChange(change);
    final next = change.nextState;
    if (!identical(next.conversation, change.currentState.conversation)) {
      _noteConversation(next.conversation);
    }
    final was = change.currentState.connection;
    if (was != ChatConnection.connected &&
        next.connection == ChatConnection.connected &&
        next.queued.isNotEmpty) {
      _flushing = null;
      add(const ChatQueueFlushRequested());
      return;
    }
    final f = _flushing;
    if (f != null &&
        !next.conversation.isAssistantResponding &&
        next.conversation.messages
            .where((m) => m.clientMessageId == f)
            .every((m) => m.status != MessageStatus.pending)) {
      _flushing = null;
      if (next.queued.isNotEmpty) add(const ChatQueueFlushRequested());
    }
  }

  Future<void> _onRetried(
    ChatMessageRetried event,
    Emitter<ChatState> emit,
  ) async {
    final sessionId = _sessionId;
    if (sessionId == null || state.hasPendingUserMessage) return;
    ChatMessage? existing;
    for (final m in state.conversation.messages) {
      if (m.clientMessageId == event.clientMessageId) existing = m;
    }
    if (existing == null || !existing.retryable) return;
    await _send(sessionId, event.clientMessageId, existing.text, emit);
  }

  Future<void> _send(
    SessionId sessionId,
    ClientMessageId clientId,
    String text,
    Emitter<ChatState> emit,
  ) async {
    emit(
      state.copyWith(
        conversation: _reducer.addPendingUserMessage(
          state.conversation,
          clientMessageId: clientId,
          text: text,
          now: clock.now(),
        ),
        clearError: true,
      ),
    );
    final watch = Stopwatch()..start();
    _diagnostics.record('chat.send', {
      'session_id': sessionId.value,
      'client_message_id': clientId.value,
      'language': _languageTag,
      'text_len': text.length,
      if (_diagnostics.captureContent) 'text': text,
    });
    try {
      await _sessions.transport.sendMessage(
        sessionId,
        OutgoingMessage(
          clientMessageId: clientId,
          text: text,
          languageTag: _languageTag,
          // Retries resend the same attachments under the same key.
          attachments: _attachments[clientId] ?? const [],
        ),
      );
      _diagnostics.record('chat.send_accepted', {
        'client_message_id': clientId.value,
        'ms': watch.elapsedMilliseconds,
      });
    } on NexaException catch (e) {
      _diagnostics.record('chat.send_failed', {
        'client_message_id': clientId.value,
        'ms': watch.elapsedMilliseconds,
        ...nexaErrorFields(e),
      });
      // The server no longer knows this session or its conversation:
      // recover once and send the same message again.
      if (isStaleStateError(e) && _staleRetried.add(clientId)) {
        final fresh = await _recoverStale(
          emit,
          conversationGone: isConversationNotFound(e),
        );
        if (fresh != null) {
          await _send(fresh, clientId, text, emit);
          return;
        }
      }
      final sessionLevel =
          e is QuotaExceededException ||
          e is SessionExpiredException ||
          e is AuthenticationException;
      if (e is SessionExpiredException) {
        _sessions.markEnded(sessionId, 'expired');
      }
      emit(
        state.copyWith(
          conversation: _reducer.markSendFailed(
            state.conversation,
            clientMessageId: clientId,
            errorCode: e.code.name,
            errorMessage: e.message,
            retryable: e is! QuotaExceededException,
          ),
          connection: e is SessionExpiredException
              ? ChatConnection.disconnected
              : null,
          error: sessionLevel ? e : null,
        ),
      );
      if (e is SessionExpiredException) _restartAfterExpiry(emit);
    }
  }

  Future<void> _probeConversationGone() async {
    final cid = _sessionConversation;
    final check = _sessions.conversationGone;
    if (cid == null || check == null || _probingGone) return;
    _probingGone = true;
    try {
      final gone = await check(cid);
      if (gone && !isClosed && cid == _sessionConversation) {
        add(
          const ChatTransportFailed(
            ServerException(
              statusCode: 404,
              message: 'Conversation no longer exists.',
              serverCode: 'conversation_not_found',
            ),
          ),
        );
      }
    } finally {
      _probingGone = false;
    }
  }

  /// The event stream says the server no longer knows this session (or its
  /// conversation): forget them and start afresh, at most once a minute.
  bool _restartAfterStale(NexaException error, Emitter<ChatState> emit) {
    final now = clock.now();
    final last = _staleRestartAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return false;
    }
    _staleRestartAt = now;
    final gone = isConversationNotFound(error);
    _staleToLog = _sessionConversation;
    _staleLogPending = true;
    _sessions.forgetStale(
      conversationId: gone ? _sessionConversation : null,
      sessionId: _sessionId,
    );
    _cancelReconnect();
    unawaited(_subscription?.cancel());
    _subscription = null;
    emit(state.copyWith(connection: ChatConnection.disconnected));
    add(const ChatStarted());
    return true;
  }

  /// Drops the stale session (and, when [conversationGone], its
  /// conversation), starts a new one and subscribes to it. Null when that
  /// fails: the caller shows the normal error.
  Future<SessionId?> _recoverStale(
    Emitter<ChatState> emit, {
    required bool conversationGone,
  }) async {
    final staleConversation = _sessionConversation;
    _sessions.forgetStale(
      conversationId: conversationGone ? staleConversation : null,
      sessionId: _sessionId,
    );
    unawaited(_subscription?.cancel());
    _subscription = null;
    try {
      final handle = await _sessions.start();
      _sessionId = handle.sessionId;
      _sessionConversation = _sessions.conversationId;
      _sequencer.reset(handle.sessionId, lastApplied: handle.lastSequence);
      emit(
        state.copyWith(
          conversation: state.conversation.copyWith(
            sessionId: handle.sessionId,
            sessionExpiresAt: handle.expiresAt,
            lastSequence: handle.lastSequence,
            endReason: null,
          ),
          connection: ChatConnection.connected,
        ),
      );
      _subscribe(handle.sessionId, handle.lastSequence);
      _sessions.noteStaleRecovered(
        staleConversation,
        via: conversationGone ? 'chat' : 'chat_session',
      );
      return handle.sessionId;
    } on NexaException {
      return null;
    }
  }

  /// labeeb.sdk/1: a server-owned conversation outlives its session
  /// (`410 session_ended|session_expired` → "create a new session on the same
  /// conversation"). At most once a minute, so a refusal cannot loop.
  bool _restartAfterExpiry(Emitter<ChatState> emit) {
    if (_sessions.conversationId == null) return false;
    final now = clock.now();
    final last = _expiryRestartAt;
    if (last != null && now.difference(last) < const Duration(minutes: 1)) {
      return false;
    }
    _expiryRestartAt = now;
    _cancelReconnect();
    _diagnostics.record('chat.session_renewed', const {});
    _renewed = true;
    // Nothing more arrives for a reply cut by the end of its session; its
    // stored copy, if there is one, replaces it.
    emit(
      state.copyWith(
        connection: ChatConnection.disconnected,
        conversation: state.conversation.copyWith(
          messages: [
            for (final m in state.conversation.messages)
              m.isInProgress ? m.copyWith(status: MessageStatus.cancelled) : m,
          ],
        ),
      ),
    );
    add(const ChatStarted());
    return true;
  }

  Future<void> _onCancelled(
    ChatGenerationCancelled event,
    Emitter<ChatState> emit,
  ) async {
    final sessionId = _sessionId;
    final streaming = state.generating;
    if (sessionId == null || streaming == null) return;
    emit(
      state.copyWith(
        conversation: _reducer.markCancelling(state.conversation, streaming.id),
      ),
    );
    try {
      await _sessions.transport.cancelMessage(sessionId, streaming.id);
    } on NexaException catch (e) {
      // 409 "already finished": the completion event is on its way and wins.
      _logger.log(NexaLogLevel.info, 'cancel not applied: ${e.code.name}');
    }
  }

  Future<void> _onToolAction(
    ChatToolActionSubmitted event,
    Emitter<ChatState> emit,
  ) async {
    final sessionId = _sessionId;
    if (sessionId == null) return;
    if (state.resolvedToolCalls.contains(event.action.toolCallId)) return;
    emit(
      state.copyWith(
        resolvedToolCalls: {
          ...state.resolvedToolCalls,
          event.action.toolCallId,
        },
      ),
    );
    try {
      await _sessions.transport.submitToolAction(sessionId, event.action);
    } on NexaException catch (e) {
      emit(
        state.copyWith(
          resolvedToolCalls: {...state.resolvedToolCalls}
            ..remove(event.action.toolCallId),
          error: e,
        ),
      );
    }
  }

  Future<void> _onPermissionAnswered(
    ChatPermissionAnswered event,
    Emitter<ChatState> emit,
  ) async {
    final sessionId = _sessionId;
    PendingPermission? pending;
    for (final p in state.conversation.pendingPermissions) {
      if (p.requestId == event.requestId) pending = p;
    }
    if (sessionId == null || pending == null) return;
    emit(
      state.copyWith(
        conversation: _reducer.resolvePermission(
          state.conversation,
          event.requestId,
        ),
      ),
    );
    var granted = false;
    if (event.proceed) {
      try {
        granted = await _permissions.request(pending.permission);
      } on Object catch (e) {
        _logger.log(
          NexaLogLevel.warning,
          'permission handler threw: ${e.runtimeType}',
        );
      }
    }
    try {
      await _sessions.transport.reportPermissionResult(
        sessionId,
        requestId: event.requestId,
        granted: granted,
      );
    } on NexaException catch (e) {
      _logger.log(
        NexaLogLevel.warning,
        'reportPermissionResult failed: ${e.code.name}',
      );
    }
  }

  Future<void> _onEnded(ChatEnded event, Emitter<ChatState> emit) async {
    _cancelReconnect();
    // Fire-and-forget: nothing downstream depends on the cancel completing,
    // and awaiting it stalls under Flutter's fake-async test zone.
    unawaited(_subscription?.cancel());
    _subscription = null;
    await _sessions.end(reason: 'user');
    emit(
      state.copyWith(
        connection: ChatConnection.disconnected,
        conversation: state.conversation.copyWith(
          phase: ConversationPhase.ended,
          endReason: state.conversation.endReason ?? SessionEndReason.userEnded,
        ),
      ),
    );
  }

  void _onTransportFailed(ChatTransportFailed event, Emitter<ChatState> emit) {
    final error = event.error;
    if (state.conversation.phase == ConversationPhase.ended) {
      emit(state.copyWith(connection: ChatConnection.disconnected));
      return;
    }
    if (error is SessionExpiredException) {
      final id = _sessionId;
      if (id != null) _sessions.markEnded(id, 'expired');
      if (_restartAfterExpiry(emit)) return;
    }
    if (isStaleStateError(error) && _restartAfterStale(error, emit)) return;
    // Only the interruption the transport itself reports for a stream that
    // had opened (it has no cause): a network or handshake failure can take
    // long without ever connecting.
    if (error is TransportException && error.retryable && error.cause == null) {
      _forgiveIdleClose(event.openFor);
    }
    // The gateway's stream for a deleted conversation closes at once with
    // no reason. On a repeated interruption, ask whether it is gone.
    if (error is TransportException &&
        error.retryable &&
        _reconnectAttempts >= 1) {
      unawaited(_probeConversationGone());
    }
    // A retryable AuthenticationException is a transient failure of the
    // host's auth provider: reconnect with back-off like a network error.
    // Signed-out and rejected credentials are not retryable.
    final automatic =
        error.retryable &&
        error is! SessionExpiredException &&
        error is! QuotaExceededException;
    if (automatic && _scheduleReconnect(emit)) return;
    emit(
      state.copyWith(
        connection: ChatConnection.disconnected,
        reconnectAttempt: 0,
        error: error,
      ),
    );
    if (automatic) _armSlowRetry();
  }

  void _onTransportClosed(ChatTransportClosed event, Emitter<ChatState> emit) {
    if (state.conversation.phase == ConversationPhase.ended ||
        state.connection == ChatConnection.disconnected ||
        state.connection == ChatConnection.reconnecting) {
      return;
    }
    // Closed without session_ended (e.g. long-poll `done` after an end the
    // reducer already saw is handled above): reconnect from the cursor.
    _forgiveIdleClose(event.openFor);
    if (!_scheduleReconnect(emit)) {
      emit(
        state.copyWith(
          connection: ChatConnection.disconnected,
          error: const TransportException(
            'Lost connection to the conversation.',
          ),
        ),
      );
      _armSlowRetry();
    }
  }

  /// A stream that stayed open longer than the back-off before it (and at
  /// least [minIdleStream]): the server closing an idle stream, not a
  /// failed attempt. Streams that end sooner keep counting towards the
  /// budget.
  void _forgiveIdleClose(Duration? openFor) {
    if (openFor == null || _reconnectAttempts == 0) return;
    if (openFor > minIdleStream && openFor > _backoff(_reconnectAttempts)) {
      _reconnectAttempts = 0;
    }
  }

  /// A stream that ends sooner than this is never taken for an idle close
  /// (the transport's own window for an early stream failure).
  static const Duration minIdleStream = Duration(seconds: 5);

  /// Returns false when the attempt budget is exhausted.
  bool _scheduleReconnect(Emitter<ChatState> emit) {
    if (_sessionId == null) return false;
    if (_reconnectAttempts >= _config.maxReconnectAttempts) return false;
    _reconnectAttempts++;
    final delay = _jittered(_backoff(_reconnectAttempts));
    _diagnostics.record('chat.reconnect_scheduled', {
      'attempt': _reconnectAttempts,
      'delay_ms': delay.inMilliseconds,
    });
    _logger.log(
      NexaLogLevel.info,
      'Event stream interrupted; reconnect $_reconnectAttempts/'
      '${_config.maxReconnectAttempts} in $delay',
    );
    emit(
      state.copyWith(
        connection: ChatConnection.reconnecting,
        reconnectAttempt: _reconnectAttempts,
        clearError: true,
      ),
    );
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(delay, () {
      if (!isClosed) add(const ChatReconnectRequested());
    });
    return true;
  }

  void _onReconnectRequested(
    ChatReconnectRequested event,
    Emitter<ChatState> emit,
  ) {
    final id = _sessionId;
    final slow = _slowRetry && state.connection == ChatConnection.disconnected;
    // One attempt is an idle stream the server closed; more is an outage.
    final outage = slow || _reconnectAttempts > 1;
    if (id == null ||
        (state.connection != ChatConnection.reconnecting && !slow) ||
        state.conversation.phase == ConversationPhase.ended) {
      return;
    }
    if (slow) {
      // A fresh budget for this round; the error stays until an event
      // arrives (ChatState.error is cleared by a working stream).
      _slowRetry = false;
      _reconnectAttempts = 0;
    }
    try {
      _subscribe(id, _sequencer.lastApplied);
    } on NotInitializedException {
      // The client was disposed while the retry was pending: stop quietly.
      _reconnectTimer?.cancel();
      emit(state.copyWith(connection: ChatConnection.disconnected));
      return;
    }
    // Optimistically connected; a failure comes straight back as
    // ChatTransportFailed and the attempt counter keeps climbing until an
    // event is actually received. A slow retry also drops the banner of the
    // connection it replaces (a new failure brings its own).
    emit(
      state.copyWith(connection: ChatConnection.connected, clearError: slow),
    );
    if (outage) _askForNewest();
  }

  /// Source of the reconnect jitter (a seam for tests: seed it).
  Random reconnectJitter = Random();

  /// [base] ±20 %, so devices do not all retry in step after an outage.
  Duration _jittered(Duration base) {
    final ms =
        (base.inMilliseconds * (0.8 + 0.4 * reconnectJitter.nextDouble()))
            .round();
    return Duration(
      milliseconds: ms.clamp(0, maxReconnectBackoff.inMilliseconds),
    );
  }

  Duration _backoff(int attempt) {
    final ms =
        _config.eventPollInterval.inMilliseconds *
        (1 << (attempt - 1).clamp(0, 6));
    return Duration(
      milliseconds: ms.clamp(0, maxReconnectBackoff.inMilliseconds),
    );
  }

  void _cancelReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _reconnectAttempts = 0;
    _slowRetry = false;
  }

  /// The reconnect budget ran out on a retryable failure: try again later
  /// (see [_slowRetry]).
  void _armSlowRetry() {
    if (_sessionId == null || isClosed) return;
    _slowRetry = true;
    _diagnostics.record('chat.reconnect_slow', {
      'delay_ms': slowRetryInterval.inMilliseconds,
    });
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(slowRetryInterval, () {
      if (!isClosed) add(const ChatReconnectRequested());
    });
  }

  // ------------------------------------------------------ voice messages

  /// Uploads recordings and reads their content (`chat.voice_messages`).
  /// Set by the chat view; null: voice messages cannot be sent.
  StarSphereVoiceMessageApi? voiceApi;

  /// Reads a recording from the device (a seam for tests).
  Future<Uint8List> Function(String path) readVoiceFile = _readFile;

  static Future<Uint8List> _readFile(String path) => File(path).readAsBytes();

  /// Client-side limits, checked before anything is uploaded.
  VoiceRecordingLimits voiceLimits = const VoiceRecordingLimits();

  /// Automatic upload attempts while the network is unreachable, before
  /// the bubble shows "not sent" with a retry.
  static const maxVoiceNetworkAttempts = 5;

  /// Whether the session was granted `voiceMessages` (the microphone is
  /// shown only then).
  bool get voiceMessagesGranted =>
      grantedCapabilities.contains(NexaCapability.voiceMessages);

  final Map<String, Completer<void>> _voiceCancels = {};
  final Map<String, Timer> _voiceTimers = {};
  final Map<String, int> _voiceNetworkAttempts = {};
  final Map<String, double> _voiceReported = {};

  ChatMessage? _voiceMessage(String localId) {
    for (final m in state.conversation.messages) {
      if (m.voice?.localId == localId) return m;
    }
    return null;
  }

  void _voiceUpdate(
    Emitter<ChatState> emit,
    String localId,
    ChatMessage Function(ChatMessage m, VoiceMessagePart v) update,
  ) {
    emit(
      state.copyWith(
        conversation: _reducer.updateVoiceMessage(
          state.conversation,
          localId,
          update,
        ),
      ),
    );
  }

  void _voiceFailed(
    Emitter<ChatState> emit,
    String localId,
    String code, {
    required bool retryable,
    bool upload = false,
    bool clearAsset = false,
  }) {
    _diagnostics.record('chat.voice_failed', {
      'local_id': idTail(localId),
      'error_code': code,
      'retryable': retryable,
      'upload': upload,
    });
    _voiceUpdate(
      emit,
      localId,
      (m, v) => m.copyWith(
        status: MessageStatus.failed,
        errorCode: code,
        errorMessage: code,
        retryable: retryable,
        voice: v.copyWith(
          assetId: clearAsset ? null : v.assetId,
          uploadPhase: upload ? VoiceUploadPhase.failed : v.uploadPhase,
        ),
      ),
    );
  }

  Future<void> _onVoiceSent(
    ChatVoiceMessageSent event,
    Emitter<ChatState> emit,
  ) async {
    final sessionId = _sessionId;
    final r = event.recording;
    if (sessionId == null || !state.canSend || voiceApi == null) return;
    final localId = _uuid.v4();
    final clientId = ClientMessageId(_uuid.v4());
    emit(
      state.copyWith(
        conversation: _reducer.addPendingUserMessage(
          state.conversation,
          clientMessageId: clientId,
          text: '',
          now: clock.now(),
          voice: VoiceMessagePart(
            localId: localId,
            localPath: r.path,
            durationMs: r.duration.inMilliseconds,
            sizeBytes: r.sizeBytes,
            peaks: r.peaks,
            uploadPhase: VoiceUploadPhase.uploading,
          ),
        ),
        clearError: true,
      ),
    );
    _diagnostics.record('chat.voice_send', {
      'session_id': sessionId.value,
      'client_message_id': clientId.value,
      'duration_ms': r.duration.inMilliseconds,
      'size_bytes': r.sizeBytes,
    });
    await _startVoiceUpload(emit, localId);
  }

  Future<void> _startVoiceUpload(
    Emitter<ChatState> emit,
    String localId,
  ) async {
    final m = _voiceMessage(localId);
    final v = m?.voice;
    if (m == null || v == null) return;
    final api = voiceApi;
    final conversation = conversationId;
    if (api == null || conversation == null) {
      _voiceFailed(emit, localId, 'conversation_required', retryable: false);
      return;
    }
    final path = v.localPath;
    Uint8List bytes;
    try {
      if (path == null) throw const FileSystemException('no recording');
      bytes = await readVoiceFile(path);
    } on Object {
      _voiceFailed(
        emit,
        localId,
        'voice_audio_missing',
        retryable: false,
        upload: true,
      );
      return;
    }
    final problem = VoiceWav.validate(bytes, limits: voiceLimits);
    if (problem != null) {
      _voiceFailed(
        emit,
        localId,
        switch (problem) {
          VoiceRecordingProblem.tooLong => VoiceMessageErrorCodes.tooLong,
          VoiceRecordingProblem.tooLarge => VoiceMessageErrorCodes.tooLarge,
          VoiceRecordingProblem.tooShort => 'voice_message_too_short',
          VoiceRecordingProblem.notWav ||
          VoiceRecordingProblem.unsupportedFormat =>
            VoiceMessageErrorCodes.formatUnsupported,
        },
        retryable: false,
        upload: true,
      );
      return;
    }
    final cancel = Completer<void>();
    _voiceCancels[localId]?.complete();
    _voiceCancels[localId] = cancel;
    _voiceReported[localId] = 0;
    _voiceUpdate(
      emit,
      localId,
      (m, v) => m.copyWith(
        status: MessageStatus.pending,
        errorCode: null,
        errorMessage: null,
        retryable: false,
        voice: v.copyWith(
          uploadPhase: VoiceUploadPhase.uploading,
          uploadProgress: 0,
        ),
      ),
    );
    unawaited(
      api
          .uploadVoice(
            conversation,
            bytes,
            cancel: cancel.future,
            onProgress: (sent) {
              // Every 5 % is enough for the ring.
              final last = _voiceReported[localId] ?? 0;
              if (isClosed || (sent - last < 0.05 && sent < 1)) return;
              _voiceReported[localId] = sent;
              add(ChatVoiceUploadProgressed(localId, sent));
            },
          )
          .then(
            (id) {
              if (!isClosed && !cancel.isCompleted) {
                add(ChatVoiceUploadFinished(localId, assetId: id));
              }
            },
            onError: (Object e) {
              if (!isClosed && !cancel.isCompleted) {
                add(ChatVoiceUploadFinished(localId, error: e));
              }
            },
          ),
    );
  }

  void _onVoiceProgress(
    ChatVoiceUploadProgressed event,
    Emitter<ChatState> emit,
  ) {
    final v = _voiceMessage(event.localId)?.voice;
    if (v == null || v.uploadPhase != VoiceUploadPhase.uploading) return;
    _voiceUpdate(
      emit,
      event.localId,
      (m, v) => m.copyWith(voice: v.copyWith(uploadProgress: event.sent)),
    );
  }

  Future<void> _onVoiceUploaded(
    ChatVoiceUploadFinished event,
    Emitter<ChatState> emit,
  ) async {
    final localId = event.localId;
    _voiceCancels.remove(localId);
    final m = _voiceMessage(localId);
    if (m == null) return; // discarded meanwhile
    final error = event.error;
    if (error != null) {
      final e = error is NexaException
          ? error
          : UnknownNexaException(error.toString(), cause: error);
      if (e is CancelledException) return;
      final code = gatewayErrorCode(e) ?? e.code.name;
      final attempts = _voiceNetworkAttempts[localId] ?? 0;
      if ((e is NetworkException || e is TransportException) &&
          attempts < maxVoiceNetworkAttempts) {
        // The user's own pending send: resumed when the network is back.
        _voiceNetworkAttempts[localId] = attempts + 1;
        _diagnostics.record('chat.voice_waiting_network', {
          'local_id': idTail(localId),
          'attempt': attempts + 1,
        });
        _voiceUpdate(
          emit,
          localId,
          (m, v) => m.copyWith(
            voice: v.copyWith(uploadPhase: VoiceUploadPhase.waitingNetwork),
          ),
        );
        _voiceTimers[localId]?.cancel();
        _voiceTimers[localId] = Timer(_backoff(attempts + 2), () {
          if (!isClosed) add(ChatVoiceUploadResumed(localId));
        });
        return;
      }
      _voiceNetworkAttempts.remove(localId);
      _voiceFailed(
        emit,
        localId,
        code,
        retryable: !(const {
          'unsupported_media_type',
          'asset_too_large',
          'forbidden',
        }.contains(code)),
        upload: true,
      );
      return;
    }
    _voiceNetworkAttempts.remove(localId);
    _voiceUpdate(
      emit,
      localId,
      (m, v) => m.copyWith(
        voice: v.copyWith(
          assetId: event.assetId,
          uploadPhase: VoiceUploadPhase.none,
          uploadProgress: 1,
        ),
      ),
    );
    await _sendVoice(emit, localId);
  }

  Future<void> _onVoiceResumed(
    ChatVoiceUploadResumed event,
    Emitter<ChatState> emit,
  ) async {
    _voiceTimers.remove(event.localId);
    final v = _voiceMessage(event.localId)?.voice;
    if (v?.uploadPhase != VoiceUploadPhase.waitingNetwork) return;
    await _startVoiceUpload(emit, event.localId);
  }

  /// `POST /messages` with `text: ""` and `voice_asset_id` under the
  /// message's idempotency key.
  Future<void> _sendVoice(Emitter<ChatState> emit, String localId) async {
    final m = _voiceMessage(localId);
    final assetId = m?.voice?.assetId;
    final clientId = m?.clientMessageId;
    final sessionId = _sessionId;
    if (m == null || clientId == null) return;
    if (sessionId == null || assetId == null) {
      _voiceFailed(emit, localId, 'session_not_found', retryable: true);
      return;
    }
    final watch = Stopwatch()..start();
    try {
      await _sessions.transport.sendMessage(
        sessionId,
        OutgoingMessage(
          clientMessageId: clientId,
          text: '',
          languageTag: _languageTag,
          voiceAssetId: assetId,
        ),
      );
      _diagnostics.record('chat.send_accepted', {
        'client_message_id': clientId.value,
        'ms': watch.elapsedMilliseconds,
        'voice': true,
      });
    } on NexaException catch (e) {
      final code = gatewayErrorCode(e) ?? e.code.name;
      _diagnostics.record('chat.send_failed', {
        'client_message_id': clientId.value,
        'ms': watch.elapsedMilliseconds,
        'voice': true,
        ...nexaErrorFields(e),
      });
      if (isStaleStateError(e) && _staleRetried.add(clientId)) {
        final gone = isConversationNotFound(e);
        final fresh = await _recoverStale(emit, conversationGone: gone);
        if (fresh != null) {
          if (gone) {
            // The recording belonged to the old conversation: upload the
            // local file again into the new one.
            _voiceUpdate(
              emit,
              localId,
              (m, v) => m.copyWith(voice: v.copyWith(assetId: null)),
            );
            await _startVoiceUpload(emit, localId);
          } else {
            await _sendVoice(emit, localId);
          }
          return;
        }
      }
      if (e is SessionExpiredException) {
        _sessions.markEnded(sessionId, 'expired');
      }
      _voiceFailed(
        emit,
        localId,
        code,
        // 404: unknown or already answered recording; a retry uploads the
        // local file again.
        clearAsset: code == 'asset_not_found',
        retryable:
            e is! QuotaExceededException &&
            !VoiceMessageErrorCodes.permanent.contains(code),
      );
      if (e is SessionExpiredException) _restartAfterExpiry(emit);
    }
  }

  Future<void> _onVoiceRetried(
    ChatVoiceMessageRetried event,
    Emitter<ChatState> emit,
  ) async {
    final localId = event.localId;
    final m = _voiceMessage(localId);
    final v = m?.voice;
    if (_sessionId == null ||
        m == null ||
        v == null ||
        state.hasPendingUserMessage) {
      return;
    }
    _voiceNetworkAttempts.remove(localId);
    if (m.status == MessageStatus.failed) {
      if (!m.retryable) return;
      if (v.assetId == null || v.uploadPhase == VoiceUploadPhase.failed) {
        await _startVoiceUpload(emit, localId);
        return;
      }
      // The request's outcome is unknown: the same key is a safe replay.
      _voiceUpdate(
        emit,
        localId,
        (m, v) => m.copyWith(
          status: MessageStatus.pending,
          errorCode: null,
          errorMessage: null,
          retryable: false,
        ),
      );
      await _sendVoice(emit, localId);
      return;
    }
    if (v.status == VoiceTranscriptStatus.failed &&
        v.transcriptRetryable &&
        v.assetId != null) {
      // Engine guide §4: the same recording under a NEW idempotency key.
      final clientId = ClientMessageId(_uuid.v4());
      _diagnostics.record('chat.voice_transcript_retry', {
        'client_message_id': clientId.value,
        'previous': m.clientMessageId?.value,
      });
      emit(
        state.copyWith(
          conversation: _reducer.rekeyVoiceMessage(
            state.conversation,
            localId,
            clientId,
          ),
        ),
      );
      await _sendVoice(emit, localId);
    }
  }

  void _onVoiceDiscarded(
    ChatVoiceMessageDiscarded event,
    Emitter<ChatState> emit,
  ) {
    final localId = event.localId;
    _voiceCancels.remove(localId)?.complete();
    _voiceTimers.remove(localId)?.cancel();
    _voiceNetworkAttempts.remove(localId);
    _diagnostics.record('chat.voice_discarded', {'local_id': idTail(localId)});
    emit(
      state.copyWith(
        conversation: _reducer.removeLocalVoiceMessage(
          state.conversation,
          localId,
        ),
      ),
    );
  }

  void _cancelVoiceUploads() {
    for (final c in _voiceCancels.values) {
      if (!c.isCompleted) c.complete();
    }
    _voiceCancels.clear();
    for (final t in _voiceTimers.values) {
      t.cancel();
    }
    _voiceTimers.clear();
  }

  @override
  Future<void> close() {
    _cancelReconnect();
    _cancelVoiceUploads();
    _subscriptionGeneration++;
    // Not awaited: cancelling a live socket subscription can take a round
    // trip, and `isClosed` must flip immediately so widgets can dispose.
    unawaited(_subscription?.cancel());
    _subscription = null;
    unawaited(_persistedSub?.cancel());
    unawaited(_signOutSub?.cancel());
    unawaited(_toolEvents.close());
    return super.close();
  }
}

/// FIFO shared by several `on<E>` handlers: each registration gets its own
/// transformer, but all of them funnel through one chain so handlers never
/// overlap.
final class _SequentialQueue<T> {
  Future<void> _tail = Future<void>.value();

  Stream<E> enqueue<E extends T>(
    Stream<E> events,
    Stream<E> Function(E) mapper,
  ) {
    late final StreamController<E> out;
    StreamSubscription<E>? sub;
    out = StreamController<E>(
      onListen: () {
        sub = events.listen(
          (event) {
            final previous = _tail;
            final completer = Completer<void>();
            _tail = completer.future;
            unawaited(
              previous.then((_) async {
                try {
                  await for (final e in mapper(event)) {
                    if (!out.isClosed) out.add(e);
                  }
                } on Object catch (error, stack) {
                  if (!out.isClosed) out.addError(error, stack);
                } finally {
                  completer.complete();
                }
              }),
            );
          },
          onError: out.addError,
          onDone: () => _tail.whenComplete(out.close),
        );
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }
}
