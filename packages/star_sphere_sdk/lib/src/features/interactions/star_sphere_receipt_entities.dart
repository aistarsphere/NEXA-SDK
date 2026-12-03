import 'package:flutter/foundation.dart';

/// The real-world entity a receipt documents (an order, a booking…), as the
/// host reads it from the **authoritative tool result** of the receipt's
/// tool call: never from a model's text, never from a receipt's display
/// fields (`reference.value` is a localized label, not an id).
///
/// Receipts of the same [key] in one conversation are one entity seen at
/// different moments: the conversation shows the latest as its card and the
/// earlier ones as its status history (design "Conversation-bound result
/// cards").
@immutable
final class StarSphereEntityRef {
  const StarSphereEntityRef({required this.key, this.terminal = false});

  /// Stable machine identity, namespaced by the host (e.g.
  /// `order:3f2a…`). Two refs with the same key are the same entity.
  final String key;

  /// The authoritative status is final (completed, cancelled, failed,
  /// expired…): the entity is history, not an active one.
  final bool terminal;

  Map<String, Object?> toJson() => {'key': key, if (terminal) 'terminal': true};

  static StarSphereEntityRef? fromJson(Object? json) {
    if (json is! Map) return null;
    final key = json['key'];
    if (key is! String || key.isEmpty || key.length > 200) return null;
    return StarSphereEntityRef(key: key, terminal: json['terminal'] == true);
  }

  @override
  bool operator ==(Object other) =>
      other is StarSphereEntityRef &&
      other.key == key &&
      other.terminal == terminal;

  @override
  int get hashCode => Object.hash(key, terminal);

  @override
  String toString() => 'StarSphereEntityRef($key, terminal: $terminal)';
}

/// Maps one successful tool result to the entity it describes, or null when
/// it describes none (most tools). [tool] is the tool's name and [result]
/// its stored result, exactly as the platform returned it.
typedef StarSphereEntityResolver =
    StarSphereEntityRef? Function(String tool, Map<String, Object?> result);

/// Which entity each tool call's receipt documents, for one client (both
/// the chat's and the call's interactions read it). Filled from successful
/// tool results through [resolver] (live events and restored history) and
/// from the receipts' local snapshots (a result that only arrived live, e.g.
/// an approved write whose history part does not keep it). Empty and inert
/// without a [resolver]: receipts are then shown one by one, as before.
final class StarSphereReceiptEntities extends ChangeNotifier {
  StarSphereReceiptEntities({this.resolver});

  /// The host's mapping (null: none; nothing is grouped).
  StarSphereEntityResolver? resolver;

  final Map<String, StarSphereEntityRef> _byCall = {};

  /// The entity of [toolCallId]'s result, when known.
  StarSphereEntityRef? ofCall(String? toolCallId) =>
      toolCallId == null ? null : _byCall[toolCallId];

  /// A tool call [toolCallId] of [tool] succeeded with [result].
  void noteResult(
    String toolCallId,
    String tool,
    Map<String, Object?>? result,
  ) {
    final r = resolver;
    if (r == null || result == null) return;
    final StarSphereEntityRef? ref;
    try {
      ref = r(tool, result);
    } on Object {
      return; // a host mapping error never breaks the conversation
    }
    if (ref != null) remember(toolCallId, ref);
  }

  /// [toolCallId] documents [ref] (a stored snapshot says so, or a result).
  void remember(String toolCallId, StarSphereEntityRef ref) {
    if (_byCall[toolCallId] == ref) return;
    _byCall[toolCallId] = ref;
    notifyListeners();
  }

  /// Sign-out / account switch: nothing of the previous account is kept.
  void clear() {
    if (_byCall.isEmpty) return;
    _byCall.clear();
    notifyListeners();
  }
}
