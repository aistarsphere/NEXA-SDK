import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';

/// How the Active Interaction Surface shows its interaction (design:
/// "Presentation decision"). The SDK decides from the kind and the review's
/// own fields; tool names never take part.
enum StarSphereSurfaceDetent {
  /// A short, glanceable part docked above the composer (cards).
  peek,

  /// Most of the screen with the history still visible (long lists, light
  /// reviews).
  sheet,

  /// The whole screen with a sticky Confirm (high-risk, tap-only, form or
  /// long reviews). Never dragged closed by accident.
  focus,
}

/// How the conversation presents an interaction (design "Full-screen
/// interaction layer").
enum StarSphereSurfaceLayout {
  /// Every interaction that is not a status strip takes the whole
  /// conversation viewport: lists, details, reviews and forms fade in over
  /// the conversation (the floating call control stays above them) and
  /// fade out when they are completed, dismissed or replaced. No half-height
  /// Peek, no drag-to-resize. The default.
  fullViewport,

  /// The earlier adaptive detents: a list opens in Peek above the composer
  /// and is expanded to a Sheet on demand; a Sheet takes what its content
  /// needs ([starSphereDetentFor]).
  adaptive,
}

/// The detent an interaction opens in.
///
/// * cards → [StarSphereSurfaceDetent.peek] (expand to sheet on demand);
/// * proposal, `risk: high`, `requires_tap`, a form or more than 4 lines →
///   [StarSphereSurfaceDetent.focus];
/// * other proposals → [StarSphereSurfaceDetent.sheet];
/// * Draft 9: a detail → [StarSphereSurfaceDetent.sheet] (one entity in
///   full, over the list it came from); a standalone form →
///   [StarSphereSurfaceDetent.focus] (like a review with a form: the
///   fields and the keyboard need the room).
StarSphereSurfaceDetent starSphereDetentFor(InteractionView view) {
  final doc = view.document;
  if (doc is ProposalDocument) {
    final heavy =
        doc.risk == InteractionRisk.high ||
        view.requiresTap ||
        doc.requiresTap ||
        doc.form != null ||
        doc.lines.length > 4;
    return heavy
        ? StarSphereSurfaceDetent.focus
        : StarSphereSurfaceDetent.sheet;
  }
  if (doc is DetailDocument) return StarSphereSurfaceDetent.sheet;
  if (doc is FormDocument) return StarSphereSurfaceDetent.focus;
  // PROPOSED: a question opens as tall as its card.
  if (doc is QuestionDocument) return StarSphereSurfaceDetent.sheet;
  return StarSphereSurfaceDetent.peek;
}

/// What the user did to a conversation's surface (never an answer): see
/// [StarSphereActiveInteractionController.keepViewState].
final class _ViewState {
  /// The session these ids belong to.
  String? session;
  String? pinned;
  final Set<String> minimised = {};
  final Set<String> expanded = {};
  final Set<String> acknowledged = {};
  final Set<String> knownReviews = {};
  final Set<String> knownSurfaces = {};
  final Set<String> dismissed = {};

  void clear() {
    pinned = null;
    minimised.clear();
    expanded.clear();
    acknowledged.clear();
    knownReviews.clear();
    knownSurfaces.clear();
    dismissed.clear();
  }
}

/// The view state kept with a conversation's interaction controller.
final Expando<_ViewState> _keptViewState = Expando('star_sphere_view_state');

/// One conversation surface's (the chat's, or one call's) single active
/// interaction, derived from a [StarSphereInteractionController] without any
/// network call of its own (design: `ActiveInteractionController`).
///
/// Selection rule: an open proposal (newest of its chain), else the newest
/// presented cards document that has no choice yet, else nothing. A review
/// whose outcome is unknown stays until the user acknowledges it.
///
/// Draft 9 (contract §15.3) extends "one active interaction" to "one
/// active, and at most one beneath it":
///
/// * After a review, the candidates are the open standalone forms, details
///   and lists together; the newest one is [active]. A receipt is history
///   and never takes the surface (it stays in the conversation).
/// * A detail does not close the list it was opened from: while a detail is
///   [active], [beneath] is the live list under it (navigation). The
///   platform keeps at most one list live, so no origin is tracked.
///   [closeDetail] (client-only, nothing is sent) puts the detail away and
///   the list becomes [active] again if it is still live; when the platform
///   closes the detail (a new list, a form, a review) the same happens by
///   itself.
/// * A list, detail or form that expired or was superseded is no longer a
///   candidate; it stays in `interactions` for the history, greyed.
///
/// Transitions it holds on purpose: a cards choice stays visible
/// [selectHold] before the surface closes; a review that succeeded stays
/// [outcomeHold]; a review that reached its expiry on the device clock
/// shows "expired" for [expiryHold]. A review that failed stays until the
/// user returns to the conversation ([minimise]), like an unknown outcome;
/// if it was minimised to its pill when it failed, it opens again.
/// While a review is approved / executing it cannot be minimised
/// ([locked]). Minimising is client-only: nothing is sent and the
/// interaction stays open on the platform.
///
/// [online] (true = connected) is the conversation's connection: the
/// chat's event stream, or a call's tool-session stream. It is bound to
/// [interactions] ([StarSphereInteractionController.bindOnline]): offline,
/// nothing can be answered; on reconnect the open interactions are re-read
/// before answers are enabled again.
final class StarSphereActiveInteractionController extends ChangeNotifier {
  StarSphereActiveInteractionController(
    this.interactions, {
    this.selectHold = const Duration(milliseconds: 600),
    this.outcomeHold = const Duration(milliseconds: 1200),
    this.expiryHold = const Duration(milliseconds: 1200),
    ValueListenable<bool>? online,
    this.keepViewState = false,
    StarSphereSurfaceLayout? layout,
  }) : layout = layout ?? defaultLayout,
       _online = online,
       _view = keepViewState
           ? (_keptViewState[interactions] ??= _ViewState())
           : _ViewState() {
    interactions.addListener(_recompute);
    if (online != null) interactions.bindOnline(online);
    _recompute();
  }

  /// The source of truth (events, restore, answers).
  final StarSphereInteractionController interactions;

  /// How interactions are presented ([StarSphereSurfaceLayout]); null in
  /// the constructor takes [defaultLayout].
  final StarSphereSurfaceLayout layout;

  /// The layout of every controller created without one: the chat's and
  /// the call's surfaces. Set it once at startup to keep the earlier
  /// adaptive detents ([StarSphereSurfaceLayout.adaptive]).
  static StarSphereSurfaceLayout defaultLayout =
      StarSphereSurfaceLayout.fullViewport;

  /// Interactions take the whole conversation viewport (no Peek).
  bool get fullViewport => layout == StarSphereSurfaceLayout.fullViewport;

  /// How long a chosen card stays before the surface closes.
  final Duration selectHold;

  /// How long a review that succeeded stays.
  final Duration outcomeHold;

  /// How long a review that expired on the device clock stays (showing
  /// "expired", nothing answerable) before it closes to its chip. The
  /// platform's `expired` event remains authoritative.
  final Duration expiryHold;

  final ValueListenable<bool>? _online;

  /// Keeps what the user did to this conversation's surface with
  /// [interactions] (the conversation) instead of with this object: what
  /// is minimised to its pill, the list they expanded, the chip they
  /// opened, the details they closed, the unknown outcomes they
  /// acknowledged. A view that is disposed and built again for the same
  /// conversation (the user left the chat and came back) then creates a
  /// new controller that shows the same thing, once. Nothing of it is an
  /// answer and nothing is stored on the device: it lives as long as
  /// [interactions] and starts empty for another session.
  ///
  /// False (the default) keeps it in this object, as before. One
  /// controller at a time should keep the view state of an [interactions].
  final bool keepViewState;

  final _ViewState _view;

  String? _active;
  String? get _pinned => _view.pinned;
  set _pinned(String? id) => _view.pinned = id;
  Set<String> get _minimised => _view.minimised;
  Set<String> get _expanded => _view.expanded;
  Set<String> get _acknowledged => _view.acknowledged;
  final Map<String, Timer> _holds = {};
  final Set<String> _held = {};
  final Map<String, ({InteractionState state, bool chosen, bool expired})>
  _seen = {};

  /// Failed reviews the user is looking at: they stay until read.
  final Set<String> _failedShown = {};
  Set<String> get _knownReviews => _view.knownReviews;

  /// Details and standalone forms already seen open (Draft 9).
  Set<String> get _knownSurfaces => _view.knownSurfaces;

  /// Details the user closed ([closeDetail]): still open on the platform,
  /// no longer on the surface.
  Set<String> get _dismissed => _view.dismissed;
  bool _disposed = false;

  /// The active interaction's id, or null (the surface is hidden).
  String? get activeId => _active;

  /// The active interaction, or null.
  StarSphereInteraction? get active =>
      _active == null ? null : interactions.interaction(_active!);

  /// Draft 9: the live list under the active detail (the list it was
  /// opened from stays open as navigation), or null: [active] is not a
  /// detail, or no list is live any more.
  String? get beneathId {
    final a = active;
    if (a == null || a.view.kind != InteractionKind.detail) return null;
    for (final e in interactions.interactions.reversed) {
      if (e.id != a.id &&
          e.view.kind == InteractionKind.cards &&
          _eligible(e)) {
        return e.id;
      }
    }
    return null;
  }

  /// The interaction under the active detail ([beneathId]), or null.
  StarSphereInteraction? get beneath {
    final id = beneathId;
    return id == null ? null : interactions.interaction(id);
  }

  /// Draft 9: the user closed the active detail (back, ✕). Client-only:
  /// nothing is sent and the detail stays open on the platform (its chip
  /// can [open] it again). The surface returns to the list beneath it when
  /// that list is still live, else it hides. Returns false when [active]
  /// is not a detail.
  bool closeDetail() {
    final a = active;
    if (a == null || a.view.kind != InteractionKind.detail) return false;
    _edit(() {
      _dismissed.add(a.id);
      _expanded.remove(a.id);
      _minimised.remove(a.id);
      if (_pinned == a.id) _pinned = null;
    });
    return true;
  }

  /// Whether the user expanded the active interaction (Peek → Sheet, or
  /// a list on the call screen from its partial height to the whole space
  /// above the call controls).
  bool get expanded => _active != null && _expanded.contains(_active);

  /// Whether the user minimised the active interaction to its pill.
  bool get minimised => _active != null && _minimised.contains(_active);

  /// The active review is approved or executing (or its approval is on
  /// its way): a real action is running, so ✕, swipe, the scrim and back
  /// cannot hide it.
  bool get locked {
    final e = active;
    if (e == null ||
        e.closedLocally ||
        e.view.kind != InteractionKind.proposal) {
      return false;
    }
    return e.view.state == InteractionState.approved ||
        e.view.state == InteractionState.executing ||
        e.answering == InteractionAction.approve;
  }

  /// The active review is approved or executing (its outcome is on its
  /// way): it shows as a compact, non-dismissable strip docked above the
  /// composer, so the user can keep chatting (design "Executing: the user
  /// can keep chatting"). When the outcome arrives it opens in its own
  /// detent again (success, failure, unknown). Not while the approval
  /// itself is still being sent: a refused or stale approve lands back on
  /// the full review.
  bool get executingStrip {
    final e = active;
    if (e == null ||
        e.closedLocally ||
        e.view.kind != InteractionKind.proposal) {
      return false;
    }
    return e.view.state == InteractionState.approved ||
        e.view.state == InteractionState.executing;
  }

  /// The detent the active interaction shows in now. A review that came
  /// back through a restore waits in Peek ("Open review") until the user
  /// opens it (design "Session recovery & end"); a running review is a
  /// strip in Peek ([executingStrip]).
  StarSphereSurfaceDetent? get detent {
    final a = active;
    if (a == null) return null;
    if (executingStrip) return StarSphereSurfaceDetent.peek;
    if (restoredPeek) return StarSphereSurfaceDetent.peek;
    final base = starSphereDetentFor(a.view);
    if (base == StarSphereSurfaceDetent.peek &&
        (fullViewport || _expanded.contains(a.id))) {
      return StarSphereSurfaceDetent.sheet;
    }
    return base;
  }

  /// Whether [id] is the active interaction (its chip shows the live ring).
  bool isActive(String id) => _active == id;

  /// Whether [id] is still open on the platform (answerable or in flight).
  bool isOpen(String id) {
    final e = interactions.interaction(id);
    return e != null && _eligible(e);
  }

  /// The active interaction is a review that came back through a restore
  /// and was not opened yet: Peek shows its summary, the notice and "Open
  /// review" (never Confirm).
  bool get restoredPeek {
    final a = active;
    return a != null &&
        a.restored &&
        a.view.kind == InteractionKind.proposal &&
        !a.closedLocally;
  }

  /// Peek → Sheet (a restored review: to its own detent; the notice goes
  /// and Confirm is held again).
  void expand() => _edit(() {
    final id = _active;
    if (id == null) return;
    _expanded.add(id);
    interactions.acknowledgeRestored(id);
  });

  /// Sheet → Peek. In [StarSphereSurfaceLayout.fullViewport] there is no
  /// Peek: the layer is dismissed to its pill instead ([dismiss]).
  void collapse() {
    if (fullViewport) {
      dismiss();
      return;
    }
    _edit(() {
      final id = _active;
      if (id != null) _expanded.remove(id);
    });
  }

  /// ✕ / swipe down: shrink to the pill. Client-only: never an answer.
  /// Does nothing while [locked]. A failed review or an unknown outcome
  /// was read by the user ("Return to conversation" / "Got it"): it goes to
  /// its chip.
  void minimise() {
    if (locked) return;
    _edit(() {
      final id = _active;
      if (id == null) return;
      final state = interactions.interaction(id)?.view.state;
      if (state == InteractionState.outcomeUnknown) {
        _acknowledged.add(id);
        return;
      }
      if (state == InteractionState.failed && _failedShown.remove(id)) {
        _held.remove(id);
        _expanded.remove(id);
        return;
      }
      _minimised.add(id);
    });
  }

  /// Something else now needs the user's answer (an approval or a
  /// permission prompt of another tool call): an open list steps aside to
  /// its pill. Client-only and visual: nothing is sent, the list stays open
  /// on the platform and its chip keeps saying "open". A review (proposal)
  /// never yields: it stays where the user must answer it.
  ///
  /// Draft 9: a detail and a standalone form step aside the same way (see
  /// [activeYields]); what the user typed in the form is kept.
  void yieldToPrompt() => _edit(() {
    final e = active;
    if (e == null || !_surfaceKinds.contains(e.view.kind)) return;
    _minimised.add(e.id);
    _expanded.remove(e.id);
  });

  /// Whether the active interaction steps aside for a prompt
  /// ([yieldToPrompt]): a list, a detail or a standalone form. A review
  /// never does.
  bool get activeYields {
    final e = active;
    return e != null && _surfaceKinds.contains(e.view.kind);
  }

  /// ✕ / ⌄ / swipe down / the scrim: a detail over a live list closes back
  /// to that list ([closeDetail]); anything else shrinks to its pill
  /// ([minimise]). Client-only: never an answer.
  void dismiss() {
    final a = active;
    if (a != null &&
        a.view.kind == InteractionKind.detail &&
        beneathId != null &&
        !minimised) {
      closeDetail();
      return;
    }
    minimise();
  }

  /// The user sent a message: an expanded list goes back to Peek (design:
  /// "sending a message never cancels an open review"; the list stays).
  ///
  /// Draft 9: a detail (a Sheet over the conversation) shrinks to its pill
  /// so the message and its reply are visible; a standalone form keeps its
  /// place. Neither is cancelled, and a pin of the user is released.
  void noteUserMessage() => _edit(() {
    final e = active;
    if (e == null || !_surfaceKinds.contains(e.view.kind)) return;
    _expanded.remove(e.id);
    if (_pinned == e.id) _pinned = null;
    if (e.view.kind == InteractionKind.detail) _minimised.add(e.id);
  });

  /// The user started typing (the composer gained focus, or its text became
  /// non-empty): an expanded list goes back to Peek (design "Typing
  /// collapses the surface to Peek"). Client-only and visual: nothing is
  /// sent or cancelled, a minimised list stays minimised and a chip the user
  /// opened stays the active one. A review is never collapsed (it keeps the
  /// detent its risk asks for).
  void noteUserTyping() {
    final e = active;
    if (e == null ||
        e.view.kind != InteractionKind.cards ||
        !_expanded.contains(e.id)) {
      return;
    }
    _edit(() => _expanded.remove(e.id));
  }

  /// The pill was tapped: show the active interaction again.
  void restore() => _edit(() {
    final id = _active;
    if (id != null) _minimised.remove(id);
  });

  /// A history chip was tapped. An open interaction becomes the active one
  /// (expanded when it is a list); returns false for a closed one (the
  /// caller shows a read-only snapshot).
  bool open(String id) {
    final e = interactions.interaction(id);
    if (e == null || !_eligible(e)) return false;
    _edit(() {
      _pinned = id;
      _minimised.remove(id);
      _dismissed.remove(id);
      if (e.view.kind == InteractionKind.cards) _expanded.add(id);
      interactions.acknowledgeRestored(id);
    });
    return true;
  }

  void _edit(void Function() f) {
    f();
    _recompute();
    _notify();
  }

  /// Open on the platform and worth the surface.
  bool _eligible(StarSphereInteraction e) {
    if (e.closedLocally) return false;
    final v = e.view;
    switch (v.kind) {
      case InteractionKind.proposal:
        return switch (v.state) {
          // Expired on the device clock: nothing can be answered any more
          // (the platform's event follows).
          InteractionState.pending ||
          InteractionState.presented => !e.isExpired(),
          InteractionState.approved || InteractionState.executing => true,
          InteractionState.outcomeUnknown => !_acknowledged.contains(
            v.interactionId,
          ),
          _ => false,
        };
      case InteractionKind.cards:
        // An empty list is not a surface (design "Result & list states ·
        // Empty"): the activity line says "No results".
        if (v.document case final CardsDocument d when d.items.isEmpty) {
          return false;
        }
        return (v.state == InteractionState.presented ||
                v.state == InteractionState.pending) &&
            v.outcome?.selected == null;
      case InteractionKind.detail ||
          InteractionKind.form ||
          InteractionKind.question:
        // Open and not answered yet (a detail's choice, a form's
        // submission, a question's answers). Display-only ones (a voice
        // call) are shown too.
        return (v.state == InteractionState.presented ||
                v.state == InteractionState.pending) &&
            !(v.outcome?.isRecorded ?? false);
      case InteractionKind.receipt || InteractionKind.unknown:
        // A receipt is history: it stays in the conversation.
        return false;
    }
  }

  /// A review the user must keep seeing: its action runs (or its approval
  /// is on its way), it failed and was not read yet, or its outcome is
  /// unknown and was not acknowledged.
  bool _mustStayVisible(StarSphereInteraction e) {
    final v = e.view;
    if (e.closedLocally || v.kind != InteractionKind.proposal) return false;
    return v.state == InteractionState.approved ||
        v.state == InteractionState.executing ||
        e.answering == InteractionAction.approve ||
        (v.state == InteractionState.outcomeUnknown && _eligible(e)) ||
        (v.state == InteractionState.failed && _failedShown.contains(e.id));
  }

  void _recompute() {
    if (_disposed) return;
    // Kept view state belongs to one session: another one starts empty.
    final session = interactions.sessionId;
    if (session != null && _view.session != session) {
      if (_view.session != null) _view.clear();
      _view.session = session;
    }
    _trackTransitions();
    final all = interactions.interactions;
    // A review that just arrived wins over a list the user pinned.
    for (final e in all) {
      if (e.view.kind == InteractionKind.proposal &&
          _eligible(e) &&
          _knownReviews.add(e.id) &&
          _pinned != e.id) {
        _pinned = null;
      }
    }
    // A detail or a standalone form that just arrived wins over a list
    // (or an older detail) the user pinned from its chip: an `invoke` from
    // a pinned list must show what it opened.
    for (final e in all) {
      final k = e.view.kind;
      if ((k == InteractionKind.detail ||
              k == InteractionKind.form ||
              k == InteractionKind.question) &&
          _eligible(e) &&
          _knownSurfaces.add(e.id) &&
          _pinned != e.id) {
        _pinned = null;
      }
    }
    // A review that runs, failed (unread) or has an unknown outcome stays
    // visible: it wins over a list, detail or form the user opened from
    // its chip.
    final pin = _pinned;
    if (pin != null &&
        _surfaceKinds.contains(interactions.interaction(pin)?.view.kind) &&
        all.any((e) => e.id != pin && _mustStayVisible(e))) {
      _pinned = null;
      _expanded.remove(pin);
    }
    String? next;
    final pinned = _pinned;
    if (pinned != null) {
      final e = interactions.interaction(pinned);
      if (e != null && (_eligible(e) || _held.contains(pinned))) {
        next = pinned;
      } else {
        _pinned = null;
      }
    }
    if (next == null) {
      // A review wins over a list; the newest of each kind.
      for (final e in all.reversed) {
        if (e.view.kind == InteractionKind.proposal &&
            (_eligible(e) || _held.contains(e.id))) {
          next = e.id;
          break;
        }
      }
    }
    if (next == null) {
      // The newest open list, detail or standalone form.
      for (final e in all.reversed) {
        if (_surfaceKinds.contains(e.view.kind) &&
            !_dismissed.contains(e.id) &&
            (_eligible(e) || _held.contains(e.id))) {
          next = e.id;
          break;
        }
      }
    }
    if (next != _active) {
      _active = next;
      _notify();
    }
  }

  static const Set<InteractionKind> _surfaceKinds = {
    InteractionKind.cards,
    InteractionKind.detail,
    InteractionKind.form,
    InteractionKind.question,
  };

  /// Starts the visible holds: a choice just recorded, a review that just
  /// finished.
  void _trackTransitions() {
    for (final e in interactions.interactions) {
      final v = e.view;
      final chosen = v.outcome?.isRecorded ?? false;
      final expired =
          v.kind == InteractionKind.proposal &&
          InteractionLifecycle.rank(v.state) <= 1 &&
          e.isExpired();
      final before = _seen[e.id];
      _seen[e.id] = (state: v.state, chosen: chosen, expired: expired);
      if (before == null) continue;
      if (_surfaceKinds.contains(v.kind) && chosen && !before.chosen) {
        _hold(e.id, selectHold);
      }
      if (v.kind != InteractionKind.proposal) continue;
      if (expired && !before.expired) _hold(e.id, expiryHold);
      if (before.state == v.state) continue;
      if (v.state == InteractionState.succeeded) _hold(e.id, outcomeHold);
      if (v.state == InteractionState.failed && _active == e.id) {
        // Never auto-closes: the reason stays until the user goes back.
        // A review that was minimised to its pill before it was approved
        // (e.g. by voice) opens again: a failure must be seen.
        _holds.remove(e.id)?.cancel();
        _held.add(e.id);
        _failedShown.add(e.id);
        _minimised.remove(e.id);
      }
    }
  }

  void _hold(String id, Duration d) {
    // Only what the user is looking at lingers.
    if (_active != id) return;
    _held.add(id);
    _holds.remove(id)?.cancel();
    _holds[id] = Timer(d, () {
      _holds.remove(id);
      _held.remove(id);
      _expanded.remove(id);
      _recompute();
      _notify();
    });
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    interactions.removeListener(_recompute);
    final online = _online;
    if (online != null) interactions.unbindOnline(online);
    for (final t in _holds.values) {
      t.cancel();
    }
    _holds.clear();
    super.dispose();
  }
}
