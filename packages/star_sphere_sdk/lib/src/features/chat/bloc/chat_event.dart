import 'package:star_sphere_core/star_sphere_core.dart';

/// Inputs to [ChatBloc]. Public ones come from the UI; the underscored ones
/// are internal (transport feedback).
sealed class ChatEvent {
  const ChatEvent();
}

/// Open the session and start listening for events.
final class ChatStarted extends ChatEvent {
  const ChatStarted();
}

/// The user scrolled to the top of a resumed conversation: load the next
/// older page.
final class ChatOlderRequested extends ChatEvent {
  const ChatOlderRequested();
}

/// Messages persisted by the server (e.g. the turns of a call) to merge
/// into the conversation.
final class ChatHistoryMerged extends ChatEvent {
  const ChatHistoryMerged(this.messages);
  final List<ChatMessage> messages;
}

/// User submitted text.
final class ChatMessageSent extends ChatEvent {
  const ChatMessageSent(this.text, {this.attachments = const []});
  final String text;

  /// Uploaded asset ids (`ast_*`, up to 4) sent with the text.
  final List<String> attachments;
}

/// User asked to retry a failed message.
final class ChatMessageRetried extends ChatEvent {
  const ChatMessageRetried(this.clientMessageId);
  final ClientMessageId clientMessageId;
}

/// User tapped stop while the assistant was generating.
final class ChatGenerationCancelled extends ChatEvent {
  const ChatGenerationCancelled();
}

/// User acted on a rendered tool result.
final class ChatToolActionSubmitted extends ChatEvent {
  const ChatToolActionSubmitted(this.action);
  final ToolAction action;
}

/// User answered the in-app permission rationale.
final class ChatPermissionAnswered extends ChatEvent {
  const ChatPermissionAnswered({
    required this.requestId,
    required this.proceed,
  });
  final String requestId;

  /// True when the user agreed to be asked by the OS.
  final bool proceed;
}

/// Host or user ended the chat.
final class ChatEnded extends ChatEvent {
  const ChatEnded();
}

/// Transport delivered an event (internal).
final class ChatTransportEventReceived extends ChatEvent {
  const ChatTransportEventReceived(this.event);
  final ConversationEvent event;
}

/// Transport stream failed (internal).
final class ChatTransportFailed extends ChatEvent {
  const ChatTransportFailed(this.error);
  final NexaException error;
}

/// Transport stream closed without `sessionEnded` (internal).
final class ChatTransportClosed extends ChatEvent {
  const ChatTransportClosed();
}

/// Back-off elapsed; resubscribe to the event stream (internal).
final class ChatReconnectRequested extends ChatEvent {
  const ChatReconnectRequested();
}

/// The user was signed out: stop streaming and reconnecting, drop the
/// conversation shown.
final class ChatSignedOut extends ChatEvent {
  const ChatSignedOut();
}
