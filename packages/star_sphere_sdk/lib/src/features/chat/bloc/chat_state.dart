import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// Connection status of the event stream.
enum ChatConnection { idle, connecting, connected, reconnecting, disconnected }

/// Presentation state for the chat screen: the reduced conversation plus
/// UI-only bookkeeping.
@immutable
final class ChatState {
  const ChatState({
    this.conversation = ConversationState.initial,
    this.connection = ChatConnection.idle,
    this.resolvedToolCalls = const {},
    this.reconnectAttempt = 0,
    this.error,
    this.olderBefore,
    this.loadingOlder = false,
    this.queued = const {},
  });

  /// Reduced conversation (messages, tool calls, quota...).
  final ConversationState conversation;

  final ChatConnection connection;

  /// Tool calls the user already acted on (controls disabled).
  final Set<ToolCallId> resolvedToolCalls;

  /// Current automatic reconnect attempt (0 when connected).
  final int reconnectAttempt;

  /// Last session-level error to surface, if any.
  final NexaException? error;

  /// `before_seq` for the next older page of a resumed conversation; null
  /// when there is nothing older (or no resumed conversation).
  /// Also non-null (a placeholder, never sent) while the first page of a
  /// resumed conversation failed to load: "load older" asks for it again.
  final int? olderBefore;

  /// [olderBefore] while the first page of a resumed conversation is still
  /// to load (its request failed). Never sent as `before_seq`.
  static const int firstPageRetry = 0;

  /// The first history page of a resumed conversation failed to load and
  /// its retry placeholder is still set. Whether it belongs to the
  /// conversation on screen is `ChatBloc.canRetryFirstHistoryPage` (what
  /// the view shows its error with Retry for).
  bool get historyFirstPageFailed => olderBefore == firstPageRetry;

  /// An older page is being loaded.
  final bool loadingOlder;

  /// A user message was sent but the gateway has not acknowledged it yet.
  /// Blocks a second send so one tap cannot produce two messages.
  bool get hasPendingUserMessage =>
      conversation.messages.any((m) => m.status == MessageStatus.pending);

  /// True while the user can type and send.
  bool get canSend =>
      connection == ChatConnection.connected &&
      conversation.canSend &&
      !hasPendingUserMessage;

  /// Streaming assistant message, if any.
  ChatMessage? get generating => conversation.streamingMessage;

  /// User messages written while offline, sent in order when the
  /// connection returns (design "queued while offline").
  final Set<ClientMessageId> queued;

  /// Whether a message written now waits for the connection instead of
  /// being refused (the composer stays usable offline).
  bool get canQueue =>
      connection != ChatConnection.connected &&
      connection != ChatConnection.idle &&
      conversation.phase != ConversationPhase.ended &&
      !conversation.quotaExceeded;

  ChatState copyWith({
    ConversationState? conversation,
    ChatConnection? connection,
    Set<ToolCallId>? resolvedToolCalls,
    int? reconnectAttempt,
    NexaException? error,
    bool clearError = false,
    int? olderBefore,
    bool clearOlderBefore = false,
    bool? loadingOlder,
    Set<ClientMessageId>? queued,
  }) => ChatState(
    conversation: conversation ?? this.conversation,
    connection: connection ?? this.connection,
    resolvedToolCalls: resolvedToolCalls ?? this.resolvedToolCalls,
    reconnectAttempt: reconnectAttempt ?? this.reconnectAttempt,
    error: clearError ? null : (error ?? this.error),
    olderBefore: clearOlderBefore ? null : (olderBefore ?? this.olderBefore),
    loadingOlder: loadingOlder ?? this.loadingOlder,
    queued: queued ?? this.queued,
  );
}
