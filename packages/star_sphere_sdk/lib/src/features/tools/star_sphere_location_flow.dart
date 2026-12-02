import 'dart:async';

import 'package:clock/clock.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';

/// Where one approved `device.location.get_current` request stands on the
/// device. The call itself stays `awaiting_client` on the platform until
/// the request answers once.
enum StarSphereLocationState {
  /// Reading the permission and the location switch.
  checking,

  /// The system permission dialog is on screen (at most once per request).
  requestingPermission,

  /// The permission is refused for good: only the app's settings page can
  /// allow it. The request waits.
  permissionBlocked,

  /// The permission is granted, the device's location services are off.
  /// The request waits for the user to turn them on.
  servicesOff,

  /// Reading one fix.
  gettingFix,

  /// No fix arrived in time. The request waits for "Try again".
  fixFailed;

  /// The request waits for the user (a prompt with a way out is shown).
  bool get waitsForUser =>
      this == permissionBlocked || this == servicesOff || this == fixFailed;
}

/// Why a request stopped waiting without resuming.
abstract final class StarSphereLocationWaitEnd {
  /// The user chose "Not now" (or dismissed the prompt).
  static const declined = 'declined';

  /// The wait bound was reached: answered with the state's code.
  static const waitBound = 'wait_bound';

  /// `deadline_at` already passed (the platform expired the call): nothing
  /// is sent.
  static const deadlinePassed = 'deadline_passed';

  /// The platform closed the call (cancelled, expired, failed…).
  static const cancelled = 'cancelled';

  /// The call was read again before resuming and is no longer open.
  static const closed = 'closed';

  /// The chat session or the voice call that owns the call ended.
  static const sessionEnded = 'session_ended';

  /// The conversation changed or the client was disposed.
  static const reset = 'reset';
}

/// Whether a waiting call may still be answered ([StarSphereLocationRequest]
/// asks before it reads a fix after a wait).
enum StarSphereCallOpen {
  open,
  closed,

  /// Could not be read (no network): keep waiting, ask again later.
  unknown,
}

/// One approved location request as a small state machine (no widgets):
///
/// ```text
/// checking ─ permission not asked / denied once ─▶ requestingPermission
///   │            (system dialog, at most once)        │
///   │   denied in the dialog ─▶ answer permission_denied
///   │   refused for good ─▶ permissionBlocked (waits, app settings)
///   ▼
/// permission granted ─ services off ─▶ servicesOff (waits, location page)
///   │                                     │ turned on (resume / poll / stream)
///   ▼                                     ▼
/// gettingFix ◀───────────────────────── resume (same request, no new consent)
///   │ fix ─▶ answer the result (once)
///   │ timeout ─▶ fixFailed (waits, "Try again" [maxFixRetries]) ─▶ gettingFix
/// ```
///
/// A wait ends with exactly one of: a resume, "Not now" (`cancelled`), the
/// wait bound (the state's own code), or [cancel] (nothing is sent). A fix
/// is read only for a call that is still open, and is never cached or
/// reused.
final class StarSphereLocationRequest {
  StarSphereLocationRequest({
    required this.tool,
    required this.call,
    this.waits = true,
    this.onState,
    this.onResumed,
    this.onWaitEnded,
    this.stillOpen,
    this.inForeground,
  });

  final StarSphereLocationTool tool;

  /// The latest known state of the tool call (its `deadline_at` bounds the
  /// wait).
  final NexaToolCall Function() call;

  /// False: the first state that would wait answers at once instead (the
  /// tool run outside the tool-call controller).
  final bool waits;
  final void Function(StarSphereLocationState state)? onState;
  final void Function()? onResumed;
  final void Function(String reason)? onWaitEnded;

  /// Reads the call again before a fix is read after a wait. Null: open.
  final Future<StarSphereCallOpen> Function()? stillOpen;

  /// Whether the app is in front. A wait resumes only then: a fix is read
  /// with the user looking at the app, never from the background (the poll
  /// and the switch events also arrive while the user is in the system
  /// settings during a call). Null: always.
  final bool Function()? inForeground;

  /// How often a waiting request looks at the permission and the location
  /// switch while the app stays in front (the quick-settings tile sends no
  /// lifecycle event).
  static const pollInterval = Duration(seconds: 2);

  /// The longest wait for the user when the call carries no `deadline_at`
  /// (the contract always sends one; this is the conservative fallback).
  static const maxUserWait = Duration(seconds: 90);

  /// Manual "Try again" after a fix that did not arrive in time.
  static const maxFixRetries = 1;

  LocationPlatform get _platform => tool.platform;

  final Completer<NexaToolCallAnswer?> _done = Completer();
  final DateTime _startedAt = clock.now();
  StarSphereLocationState? _state;
  Timer? _poll;
  Timer? _boundTimer;
  StreamSubscription<bool>? _services;
  bool _busy = false;
  bool _prompted = false;
  int _retries = 0;

  /// The answer to send, once; null when nothing may be sent (the call was
  /// closed meanwhile).
  Future<NexaToolCallAnswer?> get done => _done.future;

  StarSphereLocationState? get state => _state;
  bool get finished => _done.isCompleted;

  /// System permission dialogs this request showed (never more than one).
  bool get prompted => _prompted;

  /// "Try again" is still offered after a failed fix.
  bool get canRetry => _state == StarSphereLocationState.fixFailed && !finished;

  void start() => unawaited(_evaluate(mayPrompt: true));

  /// The app came back to the front, a poll tick, or the location switch
  /// changed: look again and resume when the obstacle is gone. Never shows
  /// a system dialog.
  Future<void> recheck() async {
    final s = _state;
    if (finished || _busy || s == null) return;
    if (s != StarSphereLocationState.permissionBlocked &&
        s != StarSphereLocationState.servicesOff) {
      return;
    }
    if (_checkBound()) return;
    if (!(inForeground?.call() ?? true)) return;
    await _evaluate(mayPrompt: false);
  }

  /// Opens the system page that fixes the current state (location page or
  /// the app's settings). The request keeps waiting.
  Future<bool> openSettings() async {
    if (finished) return false;
    try {
      return switch (_state) {
        StarSphereLocationState.servicesOff => await tool.recover(
          StarSphereRecovery.locationServices,
        ),
        StarSphereLocationState.permissionBlocked => await tool.recover(
          StarSphereRecovery.appSettings,
        ),
        _ => false,
      };
    } on Object {
      return false;
    }
  }

  /// "Try again" after [StarSphereLocationState.fixFailed].
  Future<void> retry() async {
    if (!canRetry || _busy) return;
    if (_checkBound()) return;
    _retries++;
    await _evaluate(mayPrompt: false);
  }

  /// "Not now" (or the prompt was dismissed): answered once as cancelled
  /// by the user, with the reason of the state it was in.
  void decline() {
    if (finished) return;
    _finish(
      NexaToolCallAnswer.failure(
        NexaToolCallError(NexaDeviceErrorCodes.cancelled, message: _reason()),
      ),
      StarSphereLocationWaitEnd.declined,
    );
  }

  /// Stops at once and sends nothing (the platform closed the call, the
  /// session or the call ended).
  void cancel(String reason) {
    if (!finished) _finish(null, reason);
  }

  // ------------------------------------------------------------ internals

  DateTime get _bound {
    final deadline = call().deadlineAt;
    return deadline != null
        ? deadline.subtract(StarSphereLocationTool.answerMargin)
        : _startedAt.add(maxUserWait);
  }

  /// Ends the wait when its bound is reached; true when it ended.
  bool _checkBound() {
    if (finished) return true;
    final now = clock.now();
    final deadline = call().deadlineAt;
    if (deadline != null && !now.isBefore(deadline)) {
      // Too late to answer: the platform has expired the call.
      _finish(null, StarSphereLocationWaitEnd.deadlinePassed);
      return true;
    }
    if (!now.isBefore(_bound)) {
      _finish(_stateFailure(), StarSphereLocationWaitEnd.waitBound);
      return true;
    }
    return false;
  }

  String? _reason() => switch (_state) {
    StarSphereLocationState.servicesOff =>
      StarSphereDeviceReasons.locationServicesOff,
    StarSphereLocationState.permissionBlocked =>
      StarSphereDeviceReasons.permissionBlocked,
    StarSphereLocationState.fixFailed => StarSphereDeviceReasons.fixTimeout,
    _ => null,
  };

  /// What a wait that ran out answers: the code of the state it was in.
  NexaToolCallAnswer _stateFailure() => switch (_state) {
    StarSphereLocationState.permissionBlocked => _blocked,
    StarSphereLocationState.fixFailed => _timeout,
    _ => _servicesOff,
  };

  static NexaToolCallAnswer _fail(
    String code,
    String? message, [
    bool retryable = false,
  ]) => NexaToolCallAnswer.failure(
    NexaToolCallError(code, message: message, retryable: retryable),
  );

  static final _servicesOff = _fail(
    NexaDeviceErrorCodes.unavailable,
    StarSphereDeviceReasons.locationServicesOff,
    true,
  );
  static final _blocked = _fail(
    NexaDeviceErrorCodes.permissionDenied,
    StarSphereDeviceReasons.permissionBlocked,
  );
  static final _denied = _fail(
    NexaDeviceErrorCodes.permissionDenied,
    StarSphereDeviceReasons.permissionDenied,
  );
  static final _timeout = _fail(
    NexaDeviceErrorCodes.unavailable,
    StarSphereDeviceReasons.fixTimeout,
    true,
  );

  void _set(StarSphereLocationState s) {
    if (finished) return;
    final changed = _state != s;
    _state = s;
    if (s.waitsForUser) {
      _armBound();
      if (s == StarSphereLocationState.fixFailed) {
        _stopWatching();
      } else {
        _watch();
      }
    } else {
      _stopWatching();
      _boundTimer?.cancel();
      _boundTimer = null;
    }
    if (changed) onState?.call(s);
  }

  void _armBound() {
    _boundTimer?.cancel();
    final left = _bound.difference(clock.now());
    _boundTimer = Timer(left.isNegative ? Duration.zero : left, () {
      _boundTimer = null;
      // A later `deadline_at` moved the bound: wait for the new one.
      if (!_checkBound() && (_state?.waitsForUser ?? false)) _armBound();
    });
  }

  void _watch() {
    _poll ??= Timer.periodic(pollInterval, (_) => unawaited(recheck()));
    if (_services == null && _platform is LocationServiceEvents) {
      try {
        _services = (_platform as LocationServiceEvents)
            .serviceChanges()
            .listen((_) => unawaited(recheck()), onError: (Object _) {});
      } on Object {
        // No status stream on this platform: the poll covers it.
      }
    }
  }

  void _stopWatching() {
    _poll?.cancel();
    _poll = null;
    unawaited(_services?.cancel());
    _services = null;
  }

  void _finish(NexaToolCallAnswer? answer, String? waitEnd) {
    if (finished) return;
    final waited = _state?.waitsForUser ?? false;
    _stopWatching();
    _boundTimer?.cancel();
    _boundTimer = null;
    _done.complete(answer);
    if (waited && waitEnd != null) onWaitEnded?.call(waitEnd);
  }

  /// One pass over permission → location switch → fix. In a wait
  /// ([mayPrompt] false) it only reads; the system dialog belongs to the
  /// first pass, once.
  Future<void> _evaluate({required bool mayPrompt}) async {
    if (_busy || finished) return;
    _busy = true;
    final waitingIn = (_state?.waitsForUser ?? false) ? _state : null;
    try {
      if (waitingIn == null) _set(StarSphereLocationState.checking);
      LocationPermissionState perm;
      try {
        perm = await _platform.permission();
        if (finished) return;
        if (mayPrompt &&
            !_prompted &&
            (perm == LocationPermissionState.denied ||
                perm == LocationPermissionState.notDetermined)) {
          _prompted = true;
          _set(StarSphereLocationState.requestingPermission);
          perm = await _platform.requestPermission();
        }
      } on Object {
        if (waitingIn != null) return; // could not read: keep waiting
        // No activity to show the OS dialog on (e.g. the assistant panel).
        _finish(
          _fail(
            NexaDeviceErrorCodes.permissionDenied,
            StarSphereDeviceReasons.noActivity,
            true,
          ),
          null,
        );
        return;
      }
      if (finished) return;
      if (perm != LocationPermissionState.granted) {
        if (waitingIn != null) {
          // Still not allowed (or withdrawn meanwhile): keep the prompt.
          _set(StarSphereLocationState.permissionBlocked);
        } else if (perm == LocationPermissionState.blocked) {
          waits
              ? _set(StarSphereLocationState.permissionBlocked)
              : _finish(_blocked, null);
        } else {
          _finish(_denied, null);
        }
        return;
      }
      bool on;
      try {
        on = await _platform.serviceEnabled();
      } on Object {
        if (waitingIn != null) return;
        rethrow;
      }
      if (finished) return;
      if (!on) {
        waits
            ? _set(StarSphereLocationState.servicesOff)
            : _finish(_servicesOff, null);
        return;
      }
      if (waitingIn != null) {
        // The obstacle is gone. The user already consented to this request;
        // read a fix only if the call can still be answered.
        switch (await stillOpen?.call() ?? StarSphereCallOpen.open) {
          case StarSphereCallOpen.closed:
            _finish(null, StarSphereLocationWaitEnd.closed);
            return;
          case StarSphereCallOpen.unknown:
            return; // stay on the prompt; the next signal asks again
          case StarSphereCallOpen.open:
            break;
        }
        if (finished || _checkBound()) return;
        if (waitingIn != StarSphereLocationState.fixFailed) onResumed?.call();
      }
      await _fix();
    } on Object {
      _finish(_fail(NexaDeviceErrorCodes.deviceError, null, true), null);
    } finally {
      _busy = false;
    }
  }

  Future<void> _fix() async {
    _set(StarSphereLocationState.gettingFix);
    final current = call();
    try {
      final fix = await _platform.currentFix(
        // GPS only when asked for: a balanced (network) fix arrives in
        // time for the deadline and is enough for "nearby".
        highAccuracy: current.arguments['accuracy'] == 'fine',
        timeout: tool.fixWait(current),
      );
      // Closed while the fix was read: it is dropped, never sent or kept.
      if (finished) return;
      _finish(
        NexaToolCallAnswer.success({
          'latitude': fix.latitude,
          'longitude': fix.longitude,
          'accuracy_m': fix.accuracyMeters,
          'timestamp': fix.timestamp.toUtc().toIso8601String(),
        }),
        null,
      );
    } on LocationFixException catch (e) {
      if (finished) return;
      switch (e.code) {
        // Turned off between the check and the fix.
        case ClientToolErrorCode.serviceDisabled:
          waits
              ? _set(StarSphereLocationState.servicesOff)
              : _finish(_servicesOff, null);
        case ClientToolErrorCode.permissionDenied ||
            ClientToolErrorCode.permissionBlocked:
          _finish(_denied, null);
        default:
          final failure = _fail(
            NexaDeviceErrorCodes.unavailable,
            e.code.name,
            true,
          );
          // A manual retry only while one more fix still fits the bound.
          final left = _bound.difference(clock.now());
          if (waits &&
              _retries < maxFixRetries &&
              left >= StarSphereLocationTool.minFixWait) {
            _set(StarSphereLocationState.fixFailed);
          } else {
            _finish(failure, null);
          }
      }
    }
  }
}
