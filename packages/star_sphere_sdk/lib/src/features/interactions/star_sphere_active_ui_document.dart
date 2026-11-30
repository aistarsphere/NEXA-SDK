import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';

/// The detent a `nexa.ui/1` document opens in (design "Flutter mapping":
/// the nexa.ui/1 renderer maps presentation → detent): `inline_card`,
/// `expandable` (and `companion` outside a call) → Peek, expandable to
/// Sheet; `bottom_sheet` → Sheet; `modal`, `fullscreen` → Focus.
StarSphereSurfaceDetent starSphereDetentForUi(NexaUiPresentation p) =>
    switch (p) {
      NexaUiPresentation.inlineCard ||
      NexaUiPresentation.expandable ||
      NexaUiPresentation.companion => StarSphereSurfaceDetent.peek,
      NexaUiPresentation.bottomSheet => StarSphereSurfaceDetent.sheet,
      NexaUiPresentation.modal ||
      NexaUiPresentation.fullscreen => StarSphereSurfaceDetent.focus,
    };

/// Adapter that puts `nexa.ui/1` documents (labeeb.sdk/1 `ui_presented`)
/// through the Active Interaction Surface without touching their wire
/// format, renderer (`NexaUiView`) or events: it only decides which
/// document is shown, in which detent, and whether it is expanded.
///
/// These documents have no lifecycle state: a fresh one becomes active
/// once ([present]); ✕ ([close]) puts it back to its history chip, and the
/// chip re-opens it ([open]). Client-only: nothing here sends anything.
/// The host gives interaction/v1 precedence: a document shows only while
/// no interaction is active.
final class StarSphereActiveUiDocumentController extends ChangeNotifier {
  StarSphereActiveUiDocumentController(this.toolCalls) {
    _waiting = _awaitingApproval();
    toolCalls.addListener(_onToolCalls);
  }

  /// Holds the documents ([StarSphereToolCallController.document]).
  final StarSphereToolCallController toolCalls;

  String? _active;
  final Set<String> _expanded = {};
  late Set<String> _waiting;
  bool _disposed = false;

  /// The active document's id, or null.
  String? get activeId {
    final id = _active;
    return id != null && toolCalls.document(id) != null ? id : null;
  }

  /// The active document, or null.
  NexaUiDocument? get document {
    final id = activeId;
    return id == null ? null : toolCalls.document(id);
  }

  /// Whether [uiId] is the one in the surface (its chip shows the ring).
  bool isActive(String uiId) => activeId == uiId;

  /// The detent the active document shows in now.
  StarSphereSurfaceDetent? get detent {
    final d = document;
    if (d == null) return null;
    final base = starSphereDetentForUi(d.presentation);
    if (base == StarSphereSurfaceDetent.peek && _expanded.contains(d.id)) {
      return StarSphereSurfaceDetent.sheet;
    }
    return base;
  }

  /// Whether the active document may go Peek ↔ Sheet.
  bool get canExpand {
    final d = document;
    return d != null &&
        starSphereDetentForUi(d.presentation) == StarSphereSurfaceDetent.peek;
  }

  /// Whether the user expanded the active document (Peek → Sheet).
  bool get expanded => _active != null && _expanded.contains(_active);

  /// A fresh document arrived: it becomes the active one (the newest wins).
  void present(String uiId) {
    if (toolCalls.document(uiId) == null) return;
    _active = uiId;
    _notify();
  }

  /// Its history chip was tapped: show it in the surface.
  void open(String uiId) => present(uiId);

  /// ✕, back, scrim, or the document's own dismiss: back to its chip.
  void close() {
    if (_active == null) return;
    _expanded.remove(_active);
    _active = null;
    _notify();
  }

  /// Peek → Sheet.
  void expand() {
    final id = activeId;
    if (id == null || !canExpand || !_expanded.add(id)) return;
    _notify();
  }

  /// Sheet → Peek.
  void collapse() {
    final id = activeId;
    if (id == null || !_expanded.remove(id)) return;
    _notify();
  }

  /// The user started typing or sent a message: an expanded document goes
  /// back to Peek (as a list does). Never closes it.
  void noteUserTyping() => collapse();

  /// Forgets everything (new conversation).
  void reset() {
    _active = null;
    _expanded.clear();
    _notify();
  }

  Set<String> _awaitingApproval() => {
    for (final a in toolCalls.activities)
      if (a.call.isClient &&
          a.call.status == NexaToolCallStatus.awaitingApproval)
        a.call.id,
  };

  /// A device tool call started waiting for the user's approval: its card
  /// is in the conversation and the window is short, so the document steps
  /// aside to its chip (as the overlay it replaces did).
  void _onToolCalls() {
    final now = _awaitingApproval();
    final fresh = now.difference(_waiting).isNotEmpty;
    _waiting = now;
    if (_active != null && toolCalls.document(_active!) == null) {
      _active = null; // reset / sign-out
      _notify();
      return;
    }
    if (fresh && _active != null) {
      close();
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    toolCalls.removeListener(_onToolCalls);
    super.dispose();
  }
}
