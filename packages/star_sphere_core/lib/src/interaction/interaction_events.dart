import 'package:star_sphere_core/src/conversation/conversation_event.dart';
import 'package:star_sphere_core/src/interaction/interaction_view.dart';
import 'package:star_sphere_core/src/interaction/ltext.dart';

/// Typed access to an `interaction_presented` event.
extension InteractionPresentedView on InteractionPresentedEvent {
  /// The presented interaction (null if the payload is unusable).
  InteractionView? get view => InteractionView.tryParse(payload);
}

/// Typed access to an `interaction_updated` event.
extension InteractionUpdatedFields on InteractionUpdatedEvent {
  InteractionState get state => InteractionState.fromWire(payload['state']);
}

/// Typed access to the interaction/v1 members of `tool_call_progress`.
extension ToolCallProgressInteraction on ToolCallProgressEvent {
  /// The declared progress phrase (`acknowledged`), already capped.
  LText? get messageText =>
      LText.tryParse(message, maxLength: LTextLimit.short);

  /// `acknowledged`: the platform started a tool that declares progress.
  bool get isAcknowledged => state == 'acknowledged';

  /// `finished`: the tool returned (not necessarily with success).
  bool get isFinished => state == 'finished';

  DateTime? get ackAt => tAck == null ? null : DateTime.tryParse(tAck!);
  DateTime? get toolStartAt =>
      tToolStart == null ? null : DateTime.tryParse(tToolStart!);
  DateTime? get toolEndAt =>
      tToolEnd == null ? null : DateTime.tryParse(tToolEnd!);
}
