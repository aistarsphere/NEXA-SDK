import 'package:star_sphere_core/src/conversation/chat_message.dart';
import 'package:star_sphere_core/src/conversation/conversation_event.dart';
import 'package:star_sphere_core/src/conversation/conversation_state.dart';
import 'package:star_sphere_core/src/conversation/voice_message.dart';
import 'package:star_sphere_core/src/ids/ids.dart';
import 'package:star_sphere_core/src/interaction/interaction_view.dart';
import 'package:star_sphere_core/src/tools/tool_call.dart';
import 'package:star_sphere_core/src/tools/tool_result.dart';

/// Pure function `(state, event) -> state`. No I/O, no clocks, no randomness,
/// so every ordering scenario is a plain unit test.
///
/// Semantics for messy inputs:
/// * **Duplicate delta** (`deltaIndex <= lastDeltaIndex`): ignored.
/// * **Late delta** (message already terminal): ignored.
/// * **Delta before `assistantMessageStarted`**: a placeholder streaming
///   message is created so text is never lost.
/// * **Completed with `fullText`**: replaces accumulated text (authoritative).
/// * **Failed after completed**: failure wins (errors are never hidden).
/// * **Cancelled after completed**: ignored.
/// * **Retry**: a user re-send reuses the same `clientMessageId`; the reducer
///   matches `userMessageAccepted` by that key, so retries never duplicate
///   the bubble.
final class ConversationReducer {
  const ConversationReducer();

  /// Merges messages persisted by the server (e.g. the turns of a call that
  /// were recorded in the conversation) into [state].
  ///
  /// Rules: persisted wins by id (except a message still streaming here);
  /// otherwise the same role and text within 2 s is the same message (the
  /// client-posted copy and the gateway's copy); the result is ordered by
  /// time, ties keeping the existing order. Pure: no I/O, idempotent.
  ConversationState mergePersisted(
    ConversationState state,
    List<ChatMessage> persisted,
  ) {
    if (persisted.isEmpty) return state;
    final out = [...state.messages];
    for (final f in persisted) {
      final i = out.indexWhere((x) => x.id == f.id);
      if (i >= 0) {
        if (out[i].status != MessageStatus.streaming) {
          final local = out[i].voice;
          final server = f.voice;
          out[i] = out[i].copyWith(
            text: f.text,
            status: f.status,
            createdAt: f.createdAt,
            origin: f.origin,
            delivered: f.delivered || out[i].delivered,
            voice: local == null || server == null
                ? local ?? server
                : local.mergeServer(server),
          );
        }
        continue;
      }
      final duplicate = out.any(
        (x) =>
            x.role == f.role &&
            x.text == f.text &&
            x.createdAt.difference(f.createdAt).abs() <=
                const Duration(seconds: 2),
      );
      if (!duplicate) out.add(f);
    }
    final order = [for (final (i, x) in out.indexed) (i, x)]
      ..sort((a, b) {
        final c = a.$2.createdAt.compareTo(b.$2.createdAt);
        return c != 0 ? c : a.$1.compareTo(b.$1);
      });
    final merged = [for (final e in order) e.$2];
    return state.copyWith(messages: merged);
  }

  /// Applies [event] to [state].
  ConversationState reduce(ConversationState state, ConversationEvent event) {
    final next = switch (event) {
      SessionStartedEvent() => state.copyWith(
        phase: ConversationPhase.active,
        sessionId: event.sessionId,
        sessionExpiresAt: event.expiresAt,
      ),
      SessionEndedEvent(:final reason) => _endSession(state, reason),
      UserMessageAcceptedEvent() => _userAccepted(state, event),
      UserMessageTranscribedEvent() => _userTranscribed(state, event),
      UserMessageRejectedEvent() => _userRejected(state, event),
      AssistantMessageStartedEvent() => _assistantStarted(state, event),
      AssistantTextDeltaEvent() => _delta(state, event),
      AssistantMessageCompletedEvent() => _completed(state, event),
      MessageFailedEvent() => _failed(state, event),
      MessageCancelledEvent(:final messageId) => _cancelled(state, messageId),
      ToolCallRequestedEvent() => _toolRequested(state, event),
      ToolExecutionProgressEvent() => _toolProgress(state, event),
      ToolResultReceivedEvent() => _toolResult(state, event),
      UserConfirmationRequestedEvent() => _confirmationRequested(state, event),
      PermissionRequestedEvent() => _permissionRequested(state, event),
      QuotaUpdatedEvent(:final quota, :final exceeded) => state.copyWith(
        quota: quota,
        quotaExceeded: exceeded,
      ),
      // Handled by the client tool layer / renderers, not the transcript.
      ClientToolCallEvent() || ServerToolResultEvent() => state,
      // labeeb.sdk/1 tool calls, jobs, assets and UI documents are kept by
      // the SDK's tool-call controller, not the text conversation.
      ContractToolCallEvent() ||
      ToolCallProgressEvent() ||
      AssetCreatedEvent() ||
      UiPresentedEvent() => state,
      // interaction/v1 reviews and cards: the SDK's interaction controller.
      InteractionPresentedEvent() || InteractionUpdatedEvent() => state,
      // Another conversation: the SDK's chats list.
      ConversationUpdatedEvent() => state,
      UnsupportedEvent() => state,
    };
    return next.copyWith(
      lastSequence: event.sequence > next.lastSequence
          ? event.sequence
          : next.lastSequence,
    );
  }

  /// Adds an optimistic user message before the gateway acknowledges it.
  /// Not an event because it is local-only; `userMessageAccepted` reconciles.
  ConversationState addPendingUserMessage(
    ConversationState state, {
    required ClientMessageId clientMessageId,
    required String text,
    required DateTime now,

    /// A voice message recorded on this device (its local part).
    VoiceMessagePart? voice,
  }) {
    final existingIndex = state.messages.indexWhere(
      (m) => m.clientMessageId == clientMessageId,
    );
    final message = ChatMessage(
      id: MessageId('local:${clientMessageId.value}'),
      role: MessageRole.user,
      status: MessageStatus.pending,
      createdAt: now,
      text: text,
      clientMessageId: clientMessageId,
      voice:
          voice ??
          (existingIndex < 0 ? null : state.messages[existingIndex].voice),
    );
    if (existingIndex >= 0) {
      // Retry: keep position, reset status.
      final messages = [...state.messages];
      messages[existingIndex] = message.copyWith(
        id: messages[existingIndex].id,
        createdAt: messages[existingIndex].createdAt,
      );
      return state.copyWith(messages: messages);
    }
    return state.copyWith(messages: [...state.messages, message]);
  }

  /// Marks a pending user message as failed locally (e.g. send threw).
  ConversationState markSendFailed(
    ConversationState state, {
    required ClientMessageId clientMessageId,
    required String errorCode,
    required String errorMessage,
    bool retryable = true,
  }) => _updateWhere(
    state,
    (m) => m.clientMessageId == clientMessageId,
    (m) => m.copyWith(
      status: MessageStatus.failed,
      errorCode: errorCode,
      errorMessage: errorMessage,
      retryable: retryable,
    ),
  );

  /// Marks a streaming assistant message as cancelled locally while the
  /// gateway confirmation is in flight.
  ConversationState markCancelling(ConversationState state, MessageId id) =>
      _cancelled(state, id);

  ConversationState _endSession(
    ConversationState state,
    SessionEndReason reason,
  ) {
    final messages = state.messages
        .map(
          (m) => m.isInProgress
              ? m.copyWith(status: MessageStatus.cancelled)
              : m.status == MessageStatus.pending
              ? m.copyWith(
                  status: MessageStatus.failed,
                  errorCode: 'session_ended',
                  errorMessage:
                      'Session ended before the message was accepted.',
                  // A recording is still on the device: it can be sent
                  // again in the next session.
                  retryable: m.voice?.localPath != null,
                )
              : (m.voice?.transcribing ?? false)
              ? m.copyWith(
                  voice: m.voice!.copyWith(
                    errorCode: VoiceMessageErrorCodes.notTranscribed,
                  ),
                )
              : m,
        )
        .toList(growable: false);
    return state.copyWith(
      phase: ConversationPhase.ended,
      endReason: reason,
      messages: messages,
      quotaExceeded:
          state.quotaExceeded || reason == SessionEndReason.quotaExceeded,
    );
  }

  ConversationState _userAccepted(
    ConversationState state,
    UserMessageAcceptedEvent event,
  ) {
    final index = state.messages.indexWhere(
      (m) => m.clientMessageId == event.clientMessageId,
    );
    if (index < 0) {
      // A cards selection (interaction/v1 §2.3): the card shows the choice;
      // the turn has no text to draw.
      if (InteractionSelectionTurn.isClientMessageId(
        event.clientMessageId.value,
      )) {
        return state;
      }
      // Already here under its server id (loaded from history, then the
      // event came again after a restart): nothing to add.
      if (state.messageById(event.messageId) != null) return state;
      // Accepted message we never saw locally (e.g. resumed session): create it.
      return state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            id: event.messageId,
            role: MessageRole.user,
            status: MessageStatus.sent,
            createdAt: event.occurredAt,
            clientMessageId: event.clientMessageId,
            voice: VoiceMessagePart.tryParse(event.voiceMessage),
          ),
        ],
      );
    }
    final messages = [...state.messages];
    final existing = messages[index];
    messages[index] = existing.copyWith(
      id: event.messageId,
      status: MessageStatus.sent,
      errorCode: null,
      errorMessage: null,
      retryable: false,
      voice: _voiceFrom(existing.voice, event.voiceMessage),
    );
    return state.copyWith(messages: messages);
  }

  /// [wire] applied over [local] (either may be absent).
  static VoiceMessagePart? _voiceFrom(
    VoiceMessagePart? local,
    Map<String, Object?>? wire,
  ) {
    final server = VoiceMessagePart.tryParse(wire);
    if (server == null) {
      // Accepted without the member (older gateway): the upload is over.
      return local?.copyWith(uploadPhase: VoiceUploadPhase.none);
    }
    return local == null ? server : local.mergeServer(server);
  }

  ConversationState _userTranscribed(
    ConversationState state,
    UserMessageTranscribedEvent event,
  ) {
    var index = state.messages.indexWhere((m) => m.id == event.messageId);
    final cid = event.clientMessageId;
    if (index < 0 && cid != null) {
      index = state.messages.indexWhere((m) => m.clientMessageId == cid);
    }
    final server = VoiceMessagePart.tryParse(event.voiceMessage);
    final transcript = event.text.isNotEmpty
        ? event.text
        : server?.transcript ?? '';
    VoiceMessagePart transcribed(VoiceMessagePart? v) =>
        (v == null || server == null ? v ?? server : v.mergeServer(server))
            ?.copyWith(
              status: VoiceTranscriptStatus.transcribed,
              transcript: transcript,
              errorCode: null,
              uploadPhase: VoiceUploadPhase.none,
            ) ??
        VoiceMessagePart(
          status: VoiceTranscriptStatus.transcribed,
          transcript: transcript,
        );
    if (index < 0) {
      // Transcribed message we never saw (e.g. resumed session).
      return state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            id: event.messageId,
            role: MessageRole.user,
            status: MessageStatus.sent,
            createdAt: event.occurredAt,
            clientMessageId: cid,
            text: transcript,
            voice: transcribed(null),
          ),
        ],
      );
    }
    final messages = [...state.messages];
    final existing = messages[index];
    messages[index] = existing.copyWith(
      id: event.messageId,
      status: existing.status == MessageStatus.pending
          ? MessageStatus.sent
          : existing.status,
      text: transcript.isEmpty ? existing.text : transcript,
      voice: transcribed(existing.voice),
    );
    return state.copyWith(messages: messages);
  }

  ConversationState _userRejected(
    ConversationState state,
    UserMessageRejectedEvent event,
  ) => _updateWhere(
    state,
    (m) => m.clientMessageId == event.clientMessageId,
    (m) => m.copyWith(
      status: MessageStatus.failed,
      errorCode: event.error.code,
      errorMessage: event.error.message,
      retryable: event.error.retryable,
    ),
  );

  ConversationState _assistantStarted(
    ConversationState state,
    AssistantMessageStartedEvent event,
  ) {
    if (state.messageById(event.messageId) != null) return state;
    return state.copyWith(
      messages: [
        ...state.messages,
        ChatMessage(
          id: event.messageId,
          role: MessageRole.assistant,
          status: MessageStatus.streaming,
          createdAt: event.occurredAt,
          inReplyTo: event.inReplyTo,
        ),
      ],
    );
  }

  ConversationState _delta(
    ConversationState state,
    AssistantTextDeltaEvent event,
  ) {
    final existing = state.messageById(event.messageId);
    if (existing == null) {
      // Placeholder: started event lost or reordered beyond the window.
      return state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            id: event.messageId,
            role: MessageRole.assistant,
            status: MessageStatus.streaming,
            createdAt: event.occurredAt,
            text: event.text,
            lastDeltaIndex: event.deltaIndex,
          ),
        ],
      );
    }
    if (existing.isTerminal) return state; // late
    if (event.deltaIndex <= existing.lastDeltaIndex) return state; // duplicate
    return _replace(
      state,
      existing.copyWith(
        text: existing.text + event.text,
        lastDeltaIndex: event.deltaIndex,
        status: MessageStatus.streaming,
      ),
    );
  }

  ConversationState _completed(
    ConversationState state,
    AssistantMessageCompletedEvent event,
  ) {
    final existing = state.messageById(event.messageId);
    final fullText = event.fullText;
    if (existing == null) {
      if (fullText == null) return state;
      return state.copyWith(
        messages: [
          ...state.messages,
          ChatMessage(
            id: event.messageId,
            role: MessageRole.assistant,
            status: MessageStatus.completed,
            createdAt: event.occurredAt,
            text: fullText,
            delivered: event.delivery != null,
          ),
        ],
      );
    }
    if (existing.status == MessageStatus.failed) return state; // failure wins
    final status = switch (event.finishReason) {
      FinishReason.cancelled => MessageStatus.cancelled,
      FinishReason.error => MessageStatus.failed,
      _ => MessageStatus.completed,
    };
    return _settleTranscript(
      _replace(
        state,
        existing.copyWith(status: status, text: fullText ?? existing.text),
      ),
      existing.inReplyTo,
    );
  }

  ConversationState _failed(ConversationState state, MessageFailedEvent event) {
    if (VoiceMessageErrorCodes.transcript.contains(event.error.code)) {
      final voiced = _transcriptFailed(state, event);
      if (voiced != null) return voiced;
    }
    final existing = state.messageById(event.messageId);
    if (existing == null) return state;
    return _settleTranscript(
      _replace(
        state,
        existing.copyWith(
          status: MessageStatus.failed,
          errorCode: event.error.code,
          errorMessage: event.error.message,
          retryable: event.error.retryable && existing.role == MessageRole.user,
        ),
      ),
      existing.inReplyTo,
    );
  }

  /// The reply to [userId] ended: a voice message still waiting for its
  /// transcript will not get one in this turn (no endless "transcribing").
  ConversationState _settleTranscript(
    ConversationState state,
    MessageId? userId,
  ) {
    if (userId == null) return state;
    final user = state.messageById(userId);
    final v = user?.voice;
    if (user == null || v == null || !v.transcribing) return state;
    return _replace(
      state,
      user.copyWith(
        voice: v.copyWith(errorCode: VoiceMessageErrorCodes.notTranscribed),
      ),
    );
  }

  /// A voice message's transcript failed (`message_failed` with
  /// `voice_transcription_failed` / `voice_transcript_empty`). The event's
  /// `message_id` may name the user message itself or the reply that
  /// failed (then its `in_reply_to`, else the newest voice message still
  /// waiting for its transcript). The audio stays delivered: the user
  /// message keeps `sent`; its part turns `failed`. A reply that never got
  /// any content is dropped (the voice bubble shows the failure). Null when
  /// no voice message matches (the generic failure applies).
  ConversationState? _transcriptFailed(
    ConversationState state,
    MessageFailedEvent event,
  ) {
    final named = state.messageById(event.messageId);
    ChatMessage? user;
    if (named != null && named.role == MessageRole.user && named.isVoice) {
      user = named;
    } else if (named?.inReplyTo case final id?) {
      final m = state.messageById(id);
      if (m != null && m.isVoice) user = m;
    }
    if (user == null) {
      for (final m in state.messages.reversed) {
        if (m.role == MessageRole.user &&
            m.voice?.status == VoiceTranscriptStatus.pending) {
          user = m;
          break;
        }
      }
    }
    final voice = user?.voice;
    if (user == null || voice == null) return null;
    final empty = event.error.code == VoiceMessageErrorCodes.transcriptEmpty;
    var messages = [
      for (final m in state.messages)
        if (m.id == user.id)
          m.copyWith(
            status: m.status == MessageStatus.pending
                ? MessageStatus.sent
                : m.status,
            voice: voice.copyWith(
              status: VoiceTranscriptStatus.failed,
              errorCode: event.error.code,
              // `voice_transcript_empty` is always retryable (guide §4).
              transcriptRetryable: empty || event.error.retryable,
              uploadPhase: VoiceUploadPhase.none,
            ),
          )
        else
          m,
    ];
    if (named != null &&
        named.role == MessageRole.assistant &&
        named.text.isEmpty &&
        named.toolCallIds.isEmpty) {
      messages = [
        for (final m in messages)
          if (m.id != named.id) m,
      ];
    } else if (named != null && named.role == MessageRole.assistant) {
      return _replace(
        state.copyWith(messages: messages),
        named.copyWith(
          status: MessageStatus.failed,
          errorCode: event.error.code,
          errorMessage: event.error.message,
          retryable: false,
        ),
      );
    }
    return state.copyWith(messages: messages);
  }

  /// Applies [update] to the message carrying the local recording
  /// [localId] (a voice message made on this device).
  ConversationState updateVoiceMessage(
    ConversationState state,
    String localId,
    ChatMessage Function(ChatMessage message, VoiceMessagePart voice) update,
  ) => _updateWhere(
    state,
    (m) => m.voice?.localId == localId,
    (m) => update(m, m.voice!),
  );

  /// Removes the not yet accepted voice message [localId] (the user
  /// cancelled its upload or deleted a failed one). Accepted messages stay.
  ConversationState removeLocalVoiceMessage(
    ConversationState state,
    String localId,
  ) => state.copyWith(
    messages: [
      for (final m in state.messages)
        if (!(m.voice?.localId == localId && m.id.value.startsWith('local:')))
          m,
    ],
  );

  /// A transcript retry: the same recording is sent again under the new
  /// idempotency key [clientMessageId] (Engine guide §4). The bubble keeps
  /// its place; the acceptance of the new key reconciles it.
  ConversationState rekeyVoiceMessage(
    ConversationState state,
    String localId,
    ClientMessageId clientMessageId,
  ) => updateVoiceMessage(
    state,
    localId,
    (m, v) => m.copyWith(
      clientMessageId: clientMessageId,
      status: MessageStatus.pending,
      errorCode: null,
      errorMessage: null,
      retryable: false,
      voice: v.copyWith(
        status: VoiceTranscriptStatus.pending,
        errorCode: null,
        uploadPhase: VoiceUploadPhase.none,
      ),
    ),
  );

  ConversationState _cancelled(ConversationState state, MessageId id) {
    final existing = state.messageById(id);
    if (existing == null || existing.isTerminal) return state;
    return _settleTranscript(
      _replace(state, existing.copyWith(status: MessageStatus.cancelled)),
      existing.inReplyTo,
    );
  }

  ConversationState _toolRequested(
    ConversationState state,
    ToolCallRequestedEvent event,
  ) {
    final id = event.toolCall.id;
    if (state.toolCalls.containsKey(id)) return state;
    var next = state.copyWith(
      toolCalls: {
        ...state.toolCalls,
        id: ToolCallState(
          request: event.toolCall,
          messageId: event.messageId,
          status: event.toolCall.requiresConfirmation
              ? ToolExecutionStatus.awaitingConfirmation
              : ToolExecutionStatus.requested,
        ),
      },
    );
    final message = next.messageById(event.messageId);
    if (message == null) {
      next = next.copyWith(
        messages: [
          ...next.messages,
          ChatMessage(
            id: event.messageId,
            role: MessageRole.assistant,
            status: MessageStatus.streaming,
            createdAt: event.occurredAt,
            toolCallIds: [id],
          ),
        ],
      );
    } else if (!message.toolCallIds.contains(id)) {
      next = _replace(
        next,
        message.copyWith(toolCallIds: [...message.toolCallIds, id]),
      );
    }
    return next;
  }

  ConversationState _toolProgress(
    ConversationState state,
    ToolExecutionProgressEvent event,
  ) {
    final existing = state.toolCalls[event.toolCallId];
    if (existing == null) return state;
    if (_isToolTerminal(existing.status) && !_isToolTerminal(event.status)) {
      return state; // late progress after terminal status
    }
    return state.copyWith(
      toolCalls: {
        ...state.toolCalls,
        event.toolCallId: existing.copyWith(
          status: event.status,
          progress: event.progress ?? existing.progress,
          statusMessage: event.message ?? existing.statusMessage,
          pendingConfirmation:
              event.status == ToolExecutionStatus.awaitingConfirmation
              ? existing.pendingConfirmation
              : null,
        ),
      },
    );
  }

  ConversationState _toolResult(
    ConversationState state,
    ToolResultReceivedEvent event,
  ) {
    final existing = state.toolCalls[event.toolCallId];
    final request =
        existing?.request ??
        ToolCallRequest(
          id: event.toolCallId,
          toolName: 'unknown',
          displayTitle: '',
        );
    final isError = event.result is ErrorToolResult;
    return state.copyWith(
      toolCalls: {
        ...state.toolCalls,
        event.toolCallId: ToolCallState(
          request: request,
          messageId: event.messageId,
          status: isError
              ? ToolExecutionStatus.failed
              : ToolExecutionStatus.succeeded,
          progress: isError ? existing?.progress : 1,
          result: event.result,
        ),
      },
    );
  }

  ConversationState _confirmationRequested(
    ConversationState state,
    UserConfirmationRequestedEvent event,
  ) {
    final existing = state.toolCalls[event.toolCallId];
    if (existing == null || _isToolTerminal(existing.status)) return state;
    return state.copyWith(
      toolCalls: {
        ...state.toolCalls,
        event.toolCallId: existing.copyWith(
          status: ToolExecutionStatus.awaitingConfirmation,
          pendingConfirmation: event.confirmation,
        ),
      },
    );
  }

  ConversationState _permissionRequested(
    ConversationState state,
    PermissionRequestedEvent event,
  ) {
    if (state.pendingPermissions.any((p) => p.requestId == event.requestId)) {
      return state;
    }
    return state.copyWith(
      pendingPermissions: [
        ...state.pendingPermissions,
        PendingPermission(
          requestId: event.requestId,
          permission: event.permission,
          reason: event.reason,
        ),
      ],
    );
  }

  /// Removes a resolved permission request.
  ConversationState resolvePermission(
    ConversationState state,
    String requestId,
  ) => state.copyWith(
    pendingPermissions: state.pendingPermissions
        .where((p) => p.requestId != requestId)
        .toList(),
  );

  static bool _isToolTerminal(ToolExecutionStatus s) =>
      s == ToolExecutionStatus.succeeded ||
      s == ToolExecutionStatus.failed ||
      s == ToolExecutionStatus.cancelled;

  ConversationState _replace(ConversationState state, ChatMessage message) =>
      _updateWhere(state, (m) => m.id == message.id, (_) => message);

  ConversationState _updateWhere(
    ConversationState state,
    bool Function(ChatMessage) test,
    ChatMessage Function(ChatMessage) update,
  ) {
    final index = state.messages.indexWhere(test);
    if (index < 0) return state;
    final messages = [...state.messages];
    messages[index] = update(messages[index]);
    return state.copyWith(messages: messages);
  }
}
