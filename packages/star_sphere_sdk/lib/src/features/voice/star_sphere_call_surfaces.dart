import 'package:flutter/foundation.dart';

/// What a widget that shows a live call offers the user.
enum StarSphereCallSurfaceKind {
  /// The full call view (`StarSphereClient.voiceView`, the call page, the
  /// compact panel): state, mute, hang-up and the call's reviews.
  callView,

  /// A screen that draws the call's tool cards (approvals such as the
  /// location consent): the call page and the compact panel.
  requestCards,

  /// A compact call control inside a screen (the chat's call pill): state,
  /// mute, hang-up and "back to the call".
  control,
}

/// Which call surfaces are on screen now, for the client's one call.
///
/// The call belongs to the voice controller, not to a widget; widgets only
/// say when they are visible. `StarSphereCallOverlay` reads this to show
/// its control exactly when no other call control is on screen, and
/// `StarSphereCallAttention` to tell a request that is shown from one that
/// waits unseen. Obtain through `NexaVoiceController.callSurfaces`.
final class StarSphereCallSurfaces extends ChangeNotifier {
  final Map<Object, StarSphereCallSurfaceKind> _visible = Map.identity();
  int _overlays = 0;

  /// Whether a surface of [kind] is on screen.
  bool isVisible(StarSphereCallSurfaceKind kind) =>
      _visible.containsValue(kind);

  /// A full call view is on screen.
  bool get callViewVisible => isVisible(StarSphereCallSurfaceKind.callView);

  /// The call's tool cards are on screen.
  bool get requestCardsVisible =>
      isVisible(StarSphereCallSurfaceKind.requestCards);

  /// A compact control inside a screen is on screen.
  bool get controlVisible => isVisible(StarSphereCallSurfaceKind.control);

  /// A `StarSphereCallOverlay` is mounted for this client.
  bool get overlayMounted => _overlays > 0;

  /// The user can reach the call (state, hang-up) from the current screen.
  bool get hasControl => callViewVisible || controlVisible || overlayMounted;

  /// [owner] (any object, one per widget) is on screen as [kind].
  void show(Object owner, StarSphereCallSurfaceKind kind) {
    if (_visible[owner] == kind) return;
    _visible[owner] = kind;
    notifyListeners();
  }

  /// [owner] left the screen (covered, hidden or disposed).
  void hide(Object owner) {
    if (_visible.remove(owner) != null) notifyListeners();
  }

  /// A `StarSphereCallOverlay` was mounted / unmounted.
  void overlay({required bool mounted}) {
    _overlays += mounted ? 1 : -1;
    if (_overlays < 0) _overlays = 0;
    notifyListeners();
  }
}
