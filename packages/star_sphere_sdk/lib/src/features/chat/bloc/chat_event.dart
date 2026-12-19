import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';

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

/// The older page asked for by [ChatOlderRequested] arrived ([page]) or
/// failed ([error]) (internal). The request runs outside the event queue,
/// so a slow page does not hold back the live conversation.
final class ChatOlderLoaded extends ChatEvent {
  const ChatOlderLoaded({
    required this.request,
    required this.conversationId,
    required this.before,
    required this.first,
    this.page,
    this.error,
  });

  /// Number of the request (only the newest one counts).
  final int request;
  final String conversationId;

  /// The cursor shown in the state when the page was asked for.
  final int before;

  /// The first page of a resumed conversation, asked again after a failure.
  final bool first;
  final ChatHistoryPage? page;
  final Object? error;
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

/// The user deleted a message that was not sent (failed): it leaves this
/// device's conversation; nothing was stored on the server.
final class ChatMessageDiscarded extends ChatEvent {
  const ChatMessageDiscarded(this.clientMessageId);
  final ClientMessageId clientMessageId;
}

/// The connection is back: messages written offline go out in order.
final class ChatQueueFlushRequested extends ChatEvent {
  const ChatQueueFlushRequested();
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
  const ChatTransportFailed(this.error, {this.openFor});
  final NexaException error;

  /// How long the subscription lived before it failed (null: not measured).
  final Duration? openFor;
}

/// Transport stream closed without `sessionEnded` (internal).
final class ChatTransportClosed extends ChatEvent {
  const ChatTransportClosed({this.openFor});

  /// How long the subscription lived before it closed (null: not measured).
  final Duration? openFor;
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

/// The user sent a voice message (`chat.voice_messages`): the recording is
/// uploaded to the conversation, then sent as the message. Nothing leaves
/// the device before this.
final class ChatVoiceMessageSent extends ChatEvent {
  const ChatVoiceMessageSent(this.recording);
  final VoiceRecording recording;
}

/// The user asked to retry a voice message ([localId] of its recording):
/// re-upload after a failed upload, resend the same request after a
/// failed send, or send the same recording under a new key after a failed
/// transcript.
final class ChatVoiceMessageRetried extends ChatEvent {
  const ChatVoiceMessageRetried(this.localId);
  final String localId;
}

/// The user cancelled the upload of (or deleted the unsent) voice message
/// [localId]: the bubble goes; the recording file is the host's to keep.
final class ChatVoiceMessageDiscarded extends ChatEvent {
  const ChatVoiceMessageDiscarded(this.localId);
  final String localId;
}

/// Upload progress of a voice message (internal).
final class ChatVoiceUploadProgressed extends ChatEvent {
  const ChatVoiceUploadProgressed(this.localId, this.sent);
  final String localId;
  final double sent;
}

/// A voice message's upload finished (internal): [assetId] or [error].
final class ChatVoiceUploadFinished extends ChatEvent {
  const ChatVoiceUploadFinished(this.localId, {this.assetId, this.error});
  final String localId;
  final String? assetId;
  final Object? error;
}

/// Back-off elapsed for an upload waiting for the network (internal).
final class ChatVoiceUploadResumed extends ChatEvent {
  const ChatVoiceUploadResumed(this.localId);
  final String localId;
}
