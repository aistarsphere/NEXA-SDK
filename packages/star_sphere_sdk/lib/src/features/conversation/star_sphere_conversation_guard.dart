import 'package:flutter/foundation.dart';

/// Why the client refuses to change or delete a conversation now.
///
/// Ask before navigating: `StarSphereClient.conversationSwitchBlock`,
/// `StarSphereClient.conversationDeletionBlock` and
/// `StarSphereClient.canSwitchConversation`.
enum StarSphereConversationBlock {
  /// A voice call is live. It belongs to its conversation: its spoken
  /// turns, its tool calls and its waiting requests (a consent, a review,
  /// a location request) are recorded and answered there. Another
  /// conversation cannot be opened or started, and the call's conversation
  /// cannot be deleted, until the call has ended.
  liveCall,
}

/// What was asked for when a [StarSphereConversationBlockedException] was
/// thrown.
enum StarSphereConversationAction {
  /// `resumeConversation(anotherId)`.
  open,

  /// `newConversation()`.
  startNew,

  /// A deletion that includes the call's conversation.
  delete,
}

/// `StarSphereClient.resumeConversation` (another conversation) or
/// `StarSphereClient.newConversation` was called while it is refused
/// ([block]). Nothing was changed: no session was ended, no conversation
/// opened, no request reset. Ask first with
/// `StarSphereClient.conversationSwitchBlock`.
@immutable
final class StarSphereConversationBlockedException implements Exception {
  const StarSphereConversationBlockedException(this.block, this.action);

  final StarSphereConversationBlock block;
  final StarSphereConversationAction action;

  @override
  String toString() =>
      'StarSphereConversationBlockedException(${action.name}: ${block.name})';
}
