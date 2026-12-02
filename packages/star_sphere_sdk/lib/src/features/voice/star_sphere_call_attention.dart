import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_surfaces.dart';

/// Requests of the live call that wait for the user and that no surface on
/// screen shows: a device tool's approval (e.g. the location consent), an
/// approved location request that waits for the user to act on the device
/// (location services off, permission blocked, no fix: "turn on location")
/// or a review, received or left while the call view is closed.
///
/// Requests belong to the conversation, not to the call view: they stay
/// with the client's tool-call and interaction controllers whatever is
/// mounted, and nothing is answered, approved or dropped here. This only
/// tells the call control to show "a request is waiting" ([value]) and
/// records, ids only, whether a request was shown or waited unseen:
///
/// * `voice.request_unseen {kind, id}`: it arrived (or was still waiting)
///   while no surface that draws it was on screen;
/// * `voice.request_shown {kind, id, was_unseen}`: a surface that draws it
///   is on screen.
///
/// `kind` is `tool_approval`, `location_action` or `review`. Each is
/// recorded once per request and kind. A request of a call that ended is
/// never counted (it is closed for display). Obtain through `NexaVoiceController.attention`.
final class StarSphereCallAttention extends ChangeNotifier
    implements ValueListenable<bool> {
  StarSphereCallAttention({
    required StarSphereToolCallController tools,
    required StarSphereInteractionController interactions,
    required StarSphereCallSurfaces surfaces,
    required ValueListenable<Object?> call,
    required bool Function() callActive,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
  }) : _tools = tools,
       _interactions = interactions,
       _surfaces = surfaces,
       _call = call,
       _callActive = callActive,
       _diagnostics = diagnostics {
    _tools.addListener(_refresh);
    _interactions.addListener(_refresh);
    _surfaces.addListener(_refresh);
    _call.addListener(_refresh);
    _refresh();
  }

  static const toolApproval = 'tool_approval';
  static const review = 'review';

  /// An approved location request waits for the user (location services
  /// off, permission blocked, no fix in time).
  static const locationAction = 'location_action';

  final StarSphereToolCallController _tools;
  final StarSphereInteractionController _interactions;
  final StarSphereCallSurfaces _surfaces;
  final ValueListenable<Object?> _call;
  final bool Function() _callActive;
  final NexaDiagnostics _diagnostics;

  final Set<String> _unseen = {};
  final Set<String> _shown = {};
  bool _value = false;
  int _waiting = 0;
  bool _disposed = false;

  /// A request of the call waits and nothing on screen shows it.
  @override
  bool get value => _value;

  /// How many requests wait unseen.
  int get waiting => _waiting;

  bool _showsNow(String kind) => switch (kind) {
    toolApproval || locationAction => _surfaces.requestCardsVisible,
    // The call view draws the call's reviews; so does the chat, whose
    // call pill is the compact control.
    _ => _surfaces.callViewVisible || _surfaces.controlVisible,
  };

  Iterable<(String, String)> _pending() sync* {
    if (!_callActive()) return;
    for (final a in _tools.activities) {
      if (a.surface != NexaItemSurface.voice ||
          a.phase == StarSphereLocalPhase.failed) {
        continue;
      }
      if (a.call.status == NexaToolCallStatus.awaitingApproval) {
        yield (toolApproval, a.call.id);
      } else if (a.location?.waitsForUser ?? false) {
        // Approved, and now the user has to act on the device.
        yield (locationAction, a.call.id);
      }
    }
    for (final i in _interactions.interactions) {
      if (i.view.kind == InteractionKind.proposal &&
          !i.stored &&
          !i.closedLocally &&
          (i.view.state == InteractionState.pending ||
              i.view.state == InteractionState.presented) &&
          i.view.accepts(InteractionAction.approve)) {
        yield (review, i.id);
      }
    }
  }

  void _refresh() {
    if (_disposed) return;
    final live = <String>{};
    var waiting = 0;
    for (final (kind, id) in _pending()) {
      final key = '$kind:$id';
      live.add(key);
      if (_showsNow(kind)) {
        if (_shown.add(key)) {
          _diagnostics.record('voice.request_shown', {
            'kind': kind,
            'id': id,
            'was_unseen': _unseen.contains(key),
          });
        }
      } else {
        waiting++;
        // Shown before and then left behind (the user closed the call
        // view without answering) is not reported again.
        if (!_shown.contains(key) && _unseen.add(key)) {
          _diagnostics.record('voice.request_unseen', {'kind': kind, 'id': id});
        }
      }
    }
    _unseen.retainAll(live);
    _shown.retainAll(live);
    if (waiting == _waiting && (waiting > 0) == _value) return;
    _waiting = waiting;
    _value = waiting > 0;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _tools.removeListener(_refresh);
    _interactions.removeListener(_refresh);
    _surfaces.removeListener(_refresh);
    _call.removeListener(_refresh);
    super.dispose();
  }
}
