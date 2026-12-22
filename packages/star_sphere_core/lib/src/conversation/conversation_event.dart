import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:star_sphere_core/src/ids/ids.dart';
import 'package:star_sphere_core/src/tools/tool_call.dart';
import 'package:star_sphere_core/src/tools/tool_result.dart';
import 'package:star_sphere_core/src/tools/tool_result_validator.dart';

part 'conversation_event.freezed.dart';
part 'conversation_event.g.dart';

/// Why an assistant message stopped.
@JsonEnum(fieldRename: FieldRename.snake)
enum FinishReason { stop, length, cancelled, error, toolCalls }

/// Why a session ended.
@JsonEnum(fieldRename: FieldRename.snake)
enum SessionEndReason { userEnded, expired, serverEnded, quotaExceeded, error }

/// Platform permissions the backend may ask the host to obtain.
@JsonEnum(fieldRename: FieldRename.snake)
/// `bluetooth`: Android 12+ `BLUETOOTH_CONNECT`, asked only when a
/// Bluetooth headset is present during a call (hosts may answer `true` on
/// platforms that need no permission).
enum NexaPermission { microphone, location, camera, notifications, bluetooth }

/// Error attached to an event.
@freezed
abstract class EventError with _$EventError {
  const factory EventError({
    required String code,
    required String message,
    @Default(false) bool retryable,
  }) = _EventError;

  factory EventError.fromJson(Map<String, Object?> json) =>
      _$EventErrorFromJson(json);
}

/// Quota information carried by quota events.
@freezed
abstract class QuotaInfo with _$QuotaInfo {
  const factory QuotaInfo({
    required String kind,
    int? remaining,
    int? limit,
    DateTime? resetsAt,
  }) = _QuotaInfo;

  factory QuotaInfo.fromJson(Map<String, Object?> json) =>
      _$QuotaInfoFromJson(json);
}

/// JSON converter that validates tool results on the way in. A malformed
/// payload becomes `ToolResult.error` instead of crashing deserialisation.
final class _ValidatedToolResultConverter
    implements JsonConverter<ToolResult, Object?> {
  const _ValidatedToolResultConverter();

  static const _validator = ToolResultValidator();

  @override
  ToolResult fromJson(Object? json) =>
      _validator.toRenderable(_validator.parse(json));

  @override
  Object? toJson(ToolResult object) => object.toJson();
}

/// Typed, ordered event emitted by a conversation session.
///
/// ## Identity and ordering
/// * [eventId] is globally unique and is the de-duplication key.
/// * [sequence] is assigned by the gateway, strictly increasing per session,
///   starting at 1. The SDK applies events in sequence order and buffers
///   out-of-order arrivals (see `EventSequencer`).
/// * Text deltas additionally carry a per-message `deltaIndex` starting at 0.
///
/// ## Wire format
/// `{"type": "snake_case_variant", "event_id": ..., "session_id": ...,
///   "sequence": ..., "occurred_at": ..., ...fields}`
const _contractToolPhases = {
  'tool_call_requested',
  'tool_call_updated',
  'tool_call_completed',
  'tool_call_failed',
};

bool _isString(Object? v) => v is String;

/// `tool_call_progress` members that are optional and typed loosely.
final Map<String, bool Function(Object?)> _progressOptional = {
  'message': (v) => v is Map && v.keys.every((k) => k is String),
  't_ack': _isString,
  't_tool_start': _isString,
  't_tool_end': _isString,
  'waited_s': (v) => v is int,
};

/// Optional voice-message members, typed loosely (dropped when malformed).
final Map<String, bool Function(Object?)> _voiceOptional = {
  'voice_message': (v) => v is Map && v.keys.every((k) => k is String),
  'text': _isString,
  'client_message_id': _isString,
};

@Freezed(unionKey: 'type', unionValueCase: FreezedUnionCase.snake)
sealed class ConversationEvent with _$ConversationEvent {
  const ConversationEvent._();

  /// Gateway accepted the session.
  const factory ConversationEvent.sessionStarted({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required DateTime expiresAt,
  }) = SessionStartedEvent;

  /// Session is over; no further events will follow.
  const factory ConversationEvent.sessionEnded({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    // A reason this SDK does not know yet (e.g. `voice_ended` for a call's
    // tool session) still ends the session instead of dropping the event.
    @JsonKey(unknownEnumValue: SessionEndReason.serverEnded)
    required SessionEndReason reason,
  }) = SessionEndedEvent;

  /// Gateway accepted a user message and assigned its server id.
  const factory ConversationEvent.userMessageAccepted({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    @ClientMessageIdConverter() required ClientMessageId clientMessageId,

    /// `chat.voice_messages`: the recording of a voice message
    /// (`{"type": "voice_message", "asset_id", ..., "status": "pending"}`;
    /// parse with `VoiceMessagePart.tryParse`). Absent for typed messages
    /// and from gateways without the feature.
    Map<String, Object?>? voiceMessage,
  }) = UserMessageAcceptedEvent;

  /// `chat.voice_messages`: the platform transcribed a voice message;
  /// [text] is the transcript (the message's text from now on) and
  /// [voiceMessage] the updated part (`status: transcribed`).
  const factory ConversationEvent.userMessageTranscribed({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    @ClientMessageIdConverter() ClientMessageId? clientMessageId,
    @Default('') String text,
    Map<String, Object?>? voiceMessage,
  }) = UserMessageTranscribedEvent;

  /// Gateway rejected a user message (policy, quota, validation).
  const factory ConversationEvent.userMessageRejected({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @ClientMessageIdConverter() required ClientMessageId clientMessageId,
    required EventError error,
  }) = UserMessageRejectedEvent;

  /// Assistant began a reply.
  const factory ConversationEvent.assistantMessageStarted({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    @MessageIdConverter() MessageId? inReplyTo,
  }) = AssistantMessageStartedEvent;

  /// Streaming text chunk. [deltaIndex] starts at 0 per message.
  const factory ConversationEvent.assistantTextDelta({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    required int deltaIndex,
    required String text,
  }) = AssistantTextDeltaEvent;

  /// Assistant reply finished. When [fullText] is present it is authoritative
  /// and replaces the accumulated deltas (protects against lost deltas).
  const factory ConversationEvent.assistantMessageCompleted({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    required FinishReason finishReason,
    String? fullText,

    /// conversation-delivery/v1: a message of its own that arrived later
    /// (finished background work, or the app's backend): `{delivery_id,
    /// kind, operation_id, tool_call_id?}`. It has no started event and
    /// never ends another reply that is streaming.
    Map<String, Object?>? delivery,
  }) = AssistantMessageCompletedEvent;

  /// conversation-delivery/v1: something was added to **another**
  /// conversation of the user (`reason`: `message_delivered`, open set).
  const factory ConversationEvent.conversationUpdated({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String conversationId,
    String? messageId,
    @Default(0) int unreadCount,
    String? reason,
  }) = ConversationUpdatedEvent;

  /// A message (user or assistant) failed terminally.
  const factory ConversationEvent.messageFailed({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    required EventError error,
  }) = MessageFailedEvent;

  /// Gateway confirmed cancellation of an in-progress message.
  const factory ConversationEvent.messageCancelled({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
  }) = MessageCancelledEvent;

  /// Assistant requested a backend tool call.
  const factory ConversationEvent.toolCallRequested({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @MessageIdConverter() required MessageId messageId,
    required ToolCallRequest toolCall,
  }) = ToolCallRequestedEvent;

  /// Backend progress on a tool call.
  const factory ConversationEvent.toolExecutionProgress({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @ToolCallIdConverter() required ToolCallId toolCallId,
    required ToolExecutionStatus status,

    /// 0..1 when known.
    double? progress,
    String? message,
  }) = ToolExecutionProgressEvent;

  /// Backend delivered a tool result (already validated on deserialisation).
  const factory ConversationEvent.toolResultReceived({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @ToolCallIdConverter() required ToolCallId toolCallId,
    @MessageIdConverter() required MessageId messageId,
    @_ValidatedToolResultConverter() required ToolResult result,
  }) = ToolResultReceivedEvent;

  /// Backend needs explicit user confirmation before running a tool.
  const factory ConversationEvent.userConfirmationRequested({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @ToolCallIdConverter() required ToolCallId toolCallId,
    required ConfirmationSpec confirmation,
  }) = UserConfirmationRequestedEvent;

  /// Backend asks the host app to obtain a platform permission.
  const factory ConversationEvent.permissionRequested({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String requestId,
    required NexaPermission permission,
    String? reason,
  }) = PermissionRequestedEvent;

  /// Quota is running low or exhausted.
  const factory ConversationEvent.quotaUpdated({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required QuotaInfo quota,
    @Default(false) bool exceeded,
  }) = QuotaUpdatedEvent;

  /// The assistant asks the device to run a client tool (contract
  /// `nexa.client_tool.v1`); [call] is the raw request, validated by the
  /// client tool registry before anything runs.
  const factory ConversationEvent.clientToolCall({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required Map<String, Object?> call,
  }) = ClientToolCallEvent;

  /// Result of a backend (server) tool for display, e.g. nearby places
  /// (`nexa.places.v1`); [result] is parsed by the matching renderer.
  const factory ConversationEvent.serverToolResult({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required Map<String, Object?> result,
  }) = ServerToolResultEvent;

  /// `labeeb.sdk/1` tool lifecycle: [phase] is the wire type
  /// (`tool_call_requested|updated|completed|failed`), [call] the payload
  /// (see `NexaToolCall.fromJson`). Built by [tryParse].
  const factory ConversationEvent.contractToolCall({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String phase,
    required Map<String, Object?> call,
  }) = ContractToolCallEvent;

  /// `labeeb.sdk/1` `tool_call_progress` of a long job (`state` is open).
  const factory ConversationEvent.toolCallProgress({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String toolCallId,
    @Default('') String tool,
    @Default('') String state,
    int? waitedS,

    /// interaction/v1 §11: the tool's declared progress phrase (an LText
    /// map) with `state: acknowledged`. Never model text; never success.
    Map<String, Object?>? message,

    /// Timing marks (ISO instants): `t_ack` with `acknowledged`,
    /// `t_tool_start`/`t_tool_end` with `finished`.
    String? tAck,
    String? tToolStart,
    String? tToolEnd,
  }) = ToolCallProgressEvent;

  /// interaction/v1 `interaction_presented` (capability `interactions`):
  /// [payload] is the whole event, an interaction view with its `document`
  /// (parse it with `InteractionView.tryParse`). Built by [tryParse].
  const factory ConversationEvent.interactionPresented({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String interactionId,
    @Default(0) int revision,
    @Default(<String, Object?>{}) Map<String, Object?> payload,
  }) = InteractionPresentedEvent;

  /// interaction/v1 `interaction_updated`: state, reason, outcome,
  /// `superseded_by`, `approved_via` of an interaction; [payload] is the
  /// whole event. Built by [tryParse].
  const factory ConversationEvent.interactionUpdated({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required String interactionId,
    @Default(0) int revision,
    @Default(<String, Object?>{}) Map<String, Object?> payload,
  }) = InteractionUpdatedEvent;

  /// `labeeb.sdk/1` `asset_created`: an image/file produced by a tool.
  const factory ConversationEvent.assetCreated({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required Map<String, Object?> asset,
    String? toolCallId,
    String? messageId,
  }) = AssetCreatedEvent;

  /// `labeeb.sdk/1` `ui_presented`: a `nexa.ui/1` document.
  const factory ConversationEvent.uiPresented({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    required Map<String, Object?> ui,
    String? toolCallId,
  }) = UiPresentedEvent;

  /// An event the SDK could not interpret (unknown `type` from a newer
  /// gateway, or a payload that failed validation). Carries only the common
  /// envelope so the sequence cursor still advances; the reducer ignores it.
  /// Built by transports, never sent by the gateway under this name.
  const factory ConversationEvent.unsupported({
    @EventIdConverter() required EventId eventId,
    @SessionIdConverter() required SessionId sessionId,
    required int sequence,
    required DateTime occurredAt,
    @Default('') String originalType,
    String? reason,
  }) = UnsupportedEvent;

  /// Deserialises from the wire format.
  factory ConversationEvent.fromJson(Map<String, Object?> json) =>
      _$ConversationEventFromJson(json);

  /// Parses [json]; when the payload is not a known, valid event but carries
  /// the common envelope, returns [UnsupportedEvent] so ordering is kept.
  /// Returns null when even the envelope is unusable.
  static ConversationEvent? tryParse(Map<String, Object?> json) {
    try {
      // labeeb.sdk/1 tool lifecycle: `tool_call_requested` shares its name
      // with the earlier proposed event, told apart by `tool_call_id`.
      final type = json['type'];
      if (type is String &&
          _contractToolPhases.contains(type) &&
          json['tool_call_id'] is String &&
          json['tool'] is String) {
        return ConversationEvent.contractToolCall(
          eventId: EventId(json['event_id']! as String),
          sessionId: SessionId(json['session_id']! as String),
          sequence: json['sequence']! as int,
          occurredAt: DateTime.parse(json['occurred_at']! as String),
          phase: type,
          call: json,
        );
      }
      if ((type == 'interaction_presented' || type == 'interaction_updated') &&
          json['interaction_id'] is String) {
        final revision = json['revision'];
        final env = (
          eventId: EventId(json['event_id']! as String),
          sessionId: SessionId(json['session_id']! as String),
          sequence: json['sequence']! as int,
          occurredAt: DateTime.parse(json['occurred_at']! as String),
        );
        return type == 'interaction_presented'
            ? ConversationEvent.interactionPresented(
                eventId: env.eventId,
                sessionId: env.sessionId,
                sequence: env.sequence,
                occurredAt: env.occurredAt,
                interactionId: json['interaction_id']! as String,
                revision: revision is int ? revision : 0,
                payload: json,
              )
            : ConversationEvent.interactionUpdated(
                eventId: env.eventId,
                sessionId: env.sessionId,
                sequence: env.sequence,
                occurredAt: env.occurredAt,
                interactionId: json['interaction_id']! as String,
                revision: revision is int ? revision : 0,
                payload: json,
              );
      }
      if (type == 'user_message_accepted' ||
          type == 'user_message_transcribed') {
        // Voice members of a newer gateway: a malformed one is dropped
        // instead of losing the acceptance (the bubble would stay pending).
        return ConversationEvent.fromJson({
          for (final MapEntry(:key, :value) in json.entries)
            if (!_voiceOptional.containsKey(key) || _voiceOptional[key]!(value))
              key: value,
        });
      }
      if (type == 'assistant_message_completed' &&
          json['delivery'] != null &&
          json['delivery'] is! Map) {
        // The text matters more than a malformed optional member.
        return ConversationEvent.fromJson({...json}..remove('delivery'));
      }
      if (type == 'tool_call_progress') {
        // Optional members of a newer contract: a malformed one is
        // dropped instead of losing the whole event.
        return ConversationEvent.fromJson({
          for (final MapEntry(:key, :value) in json.entries)
            if (!_progressOptional.containsKey(key) ||
                _progressOptional[key]!(value))
              key: value,
        });
      }
      return ConversationEvent.fromJson(json);
    } on Object catch (e) {
      final eventId = json['event_id'];
      final sessionId = json['session_id'];
      final sequence = json['sequence'];
      final occurredAt = json['occurred_at'];
      if (eventId is! String ||
          sessionId is! String ||
          sequence is! int ||
          occurredAt is! String) {
        return null;
      }
      final at = DateTime.tryParse(occurredAt);
      if (at == null) return null;
      return ConversationEvent.unsupported(
        eventId: EventId(eventId),
        sessionId: SessionId(sessionId),
        sequence: sequence,
        occurredAt: at,
        originalType: json['type']?.toString() ?? '',
        reason: e.toString(),
      );
    }
  }
}
