import 'dart:async';

import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_state.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';

/// Headless chat: the same engine as the SDK's chat views (session start,
/// SSE or long-poll streaming with automatic reconnect, send, retry, stop,
/// older history of a resumed conversation), without any widget.
///
/// Create it with `StarSphereClient.createChat()`; it starts at once and
/// joins the client's current conversation (`resumeConversation` /
/// `newConversation` choose which). Observe [states]; call [close] when
/// done. Several chats may be open; they share the client's session.
final class StarSphereChat {
  /// Internal: use `StarSphereClient.createChat()`.
  @internal
  StarSphereChat.attach(this._bloc, {StarSphereToolCallController? toolCalls}) {
    if (toolCalls != null) {
      // Tool calls are answered in this chat's session. No presenter: device
      // tools that need UI report that no screen is available.
      toolCalls
        ..chatSession = (() => _bloc.sessionId?.value)
        ..conversation = (() => _bloc.conversationId)
        ..uiEventSink = _bloc.sendUiEvent;
      _toolCalls = toolCalls;
      _toolSub = _bloc.toolEvents.listen(toolCalls.ingest);
    }
    _bloc.add(const ChatStarted());
  }

  final ChatBloc _bloc;
  StarSphereToolCallController? _toolCalls;
  StreamSubscription<ConversationEvent>? _toolSub;

  /// Current state: messages (`state.conversation.messages`), connection,
  /// last session-level error.
  ChatState get state => _bloc.state;

  /// Every state change.
  Stream<ChatState> get states => _bloc.stream;

  /// The server conversation this chat writes to (null before it exists).
  String? get conversationId => _bloc.conversationId;

  /// True after [close].
  bool get isClosed => _bloc.isClosed;

  /// Sends a user message. [attachments] are asset ids uploaded to the
  /// conversation. Ignored while [ChatState.canSend] is false.
  void send(String text, {List<String> attachments = const []}) =>
      _add(ChatMessageSent(text, attachments: attachments));

  /// Re-sends a failed message (same idempotency key).
  void retry(ClientMessageId clientMessageId) =>
      _add(ChatMessageRetried(clientMessageId));

  /// Stops the assistant reply being generated.
  void stop() => _add(const ChatGenerationCancelled());

  /// Loads the next older page of a resumed conversation.
  void loadOlder() => _add(const ChatOlderRequested());

  /// Starts again after a failure the automatic reconnect gave up on (for
  /// example after `resumeAuthentication()`).
  void reconnect() => _add(const ChatStarted());

  /// Answers a tool action (approve/deny/result) of the legacy protocol.
  void submitToolAction(ToolAction action) =>
      _add(ChatToolActionSubmitted(action));

  /// Answers a permission request of the assistant.
  void answerPermission({required String requestId, required bool proceed}) =>
      _add(ChatPermissionAnswered(requestId: requestId, proceed: proceed));

  /// Ends the server session (the conversation stays and can be resumed).
  void end() => _add(const ChatEnded());

  /// Releases this chat (the session stays for other chats and calls).
  Future<void> close() async {
    final tc = _toolCalls;
    if (tc != null && tc.uiEventSink == _bloc.sendUiEvent) {
      tc.uiEventSink = null;
    }
    await _toolSub?.cancel();
    await _bloc.close();
  }

  void _add(ChatEvent event) {
    if (!_bloc.isClosed) _bloc.add(event);
  }
}
