import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:star_sphere_assistant/src/nexa_assistant.dart';
import 'package:star_sphere_assistant/src/nexa_assistant_models.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Incoming AI calls (Star Sphere voice-calls/v1) for a signed-in client,
/// as one SDK feature: the app turns it on and shows the call screen.
///
/// The platform rings the phone when the app's backend asks Star Sphere to
/// call the user. This feature:
/// * registers this installation's push tokens with Star Sphere after
///   sign-in and whenever a token changes, and removes them at sign-out;
/// * answers: starts the call at once, as a phone call does (the start
///   accepts the invitation; the AI speaks first, in the invitation's
///   conversation), even while the app stays behind the system call screen
///   or the lock screen; the app's call screen joins it once the app is in
///   front ([openCall]);
/// * reports a Decline;
/// * tells the call whether the phone is locked and the app in front (no
///   spoken approval while locked);
/// * ends an answered call whose voice call never started.
///
/// Ringing itself is native (this plugin). On Android the app forwards its
/// Firebase messages to `StarSphereIncomingCalls.handlePush` (the SDK holds
/// no Firebase code); iOS rings through PushKit.
///
/// ```dart
/// final calls = StarSphereIncomingCallsFeature(
///   client: client,
///   pushToken: () => FirebaseMessaging.instance.getToken(),
///   pushTokenChanges: FirebaseMessaging.instance.onTokenRefresh,
/// )..openCall = (conversationId) => router.push('/c/$conversationId/call');
/// await calls.start();
/// ```
///
/// Never logs tokens or call contents (ids only).
final class StarSphereIncomingCallsFeature {
  StarSphereIncomingCallsFeature({
    required this.client,
    NexaAssistant? assistant,
    this.pushToken,
    this.pushTokenChanges,
    this.answerStartTimeout = const Duration(seconds: 45),
  }) : assistant = assistant ?? NexaAssistant();

  final StarSphereClient client;
  final NexaAssistant assistant;

  /// The app's push token: Android, its Firebase (FCM) token; iOS, its
  /// regular APNs token (optional: it receives the background cancel). The
  /// iOS VoIP token comes from this plugin.
  final Future<String?> Function()? pushToken;

  /// The app's push token changes (re-registered each time).
  final Stream<String>? pushTokenChanges;

  /// An answered call whose voice call did not start in this time is
  /// reported over, so the system does not keep a call that never began.
  final Duration answerStartTimeout;

  bool get supported => assistant.incomingCallsSupported;

  /// True while the phone is locked and an answered call is shown over the
  /// lock screen (Android): the app shows only the call's controls
  /// ([StarSphereLockedCallGate]); the rest waits for the unlock.
  ValueListenable<bool> get lockedCallOnly => _lockedCallOnly;
  final ValueNotifier<bool> _lockedCallOnly = ValueNotifier(false);

  /// The call ringing now: the app shows its ringing screen
  /// ([StarSphereLockedCallGate]), over the lock screen when locked.
  ValueListenable<NexaIncomingCall?> get ringing => _ringing;
  final ValueNotifier<NexaIncomingCall?> _ringing = ValueNotifier(null);

  /// Answers the ringing call: the same screen becomes the call.
  Future<void> answer() async {
    final call = _ringing.value;
    if (call == null) return;
    _ringing.value = null;
    try {
      if (!await assistant.answerIncomingCall(call.callId)) {
        debugPrint('[incoming] answer refused ${call.callId}');
      }
    } on Object {
      // No plugin.
    }
  }

  /// Declines the ringing call.
  Future<void> decline() async {
    final call = _ringing.value;
    if (call == null) return;
    _ringing.value = null;
    await _quietly(() => assistant.declineIncomingCall(call.callId));
  }

  /// Asks the system to unlock (the PIN or fingerprint prompt).
  Future<void> requestUnlock() => _quietly(assistant.requestUnlock);

  /// Shows the call screen of [conversationId] (the app owns navigation).
  /// The call starts when that screen starts it, and that start answers
  /// the invitation. An answer that arrives before this is set (cold
  /// start) waits for it.
  set openCall(void Function(String? conversationId)? open) {
    _open = open;
    _openIfReady();
  }

  void Function(String? conversationId)? _open;
  NexaIncomingCall? _waiting;
  String? _answeredCallId;
  bool _answeredWentLive = false;
  bool _callActive = false;
  Timer? _neverLive;
  StreamSubscription<NexaIncomingCall>? _incoming;
  StreamSubscription<String>? _tokenChanges;
  StreamSubscription<NexaDeviceLock>? _lock;
  AppLifecycleListener? _lifecycle;
  VoidCallback? _removeSignOutTask;
  bool _started = false;
  bool _disposed = false;

  Future<void> start() async {
    if (_started || _disposed || !supported) return;
    _started = true;
    client.voice.state.addListener(_onVoice);
    _incoming = assistant.incomingCalls.listen(
      _onIncoming,
      onError: (Object _) {},
    );
    _lifecycle = AppLifecycleListener(
      onResume: () {
        _openIfReady();
        unawaited(_takeAnswered());
        unawaited(_syncLock());
        unawaited(_syncRinging());
      },
      onPause: () => unawaited(_syncLock()),
    );
    _removeSignOutTask = client.addSignOutTask(_unregister);
    _lock = assistant.deviceLock.listen(_applyLock, onError: (Object _) {});
    _tokenChanges = pushTokenChanges?.listen(
      (token) => unawaited(_register(token)),
      onError: (Object _) {},
    );
    await _takeAnswered();
    unawaited(_syncLock());
    unawaited(_syncRinging());
    unawaited(_register());
  }

  /// A call that rang before this side listened (the app opened for it).
  Future<void> _syncRinging() async {
    try {
      final call = await assistant.ringingIncomingCall();
      if (!_disposed) _ringing.value = call;
    } on Object {
      // No plugin.
    }
  }

  void _applyLock(NexaDeviceLock lock) {
    if (_disposed) return;
    _lockedCallOnly.value = lock.overLock && lock.locked;
    client.voice.deviceLocked = lock.locked;
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_started) client.voice.state.removeListener(_onVoice);
    unawaited(_incoming?.cancel());
    unawaited(_tokenChanges?.cancel());
    unawaited(_lock?.cancel());
    _lockedCallOnly.dispose();
    _ringing.dispose();
    _lifecycle?.dispose();
    _removeSignOutTask?.call();
    _finishAnswered();
  }

  // ---- answer / decline / end ------------------------------------------

  void _onIncoming(NexaIncomingCall call) {
    debugPrint('[incoming] ${call.state.name} ${call.callId}');
    if (_disposed) return;
    if (call.state == NexaIncomingCallState.ringing) {
      _ringing.value = call;
      return;
    }
    // Any other change of the ringing call ends its ringing screen.
    if (_ringing.value?.callId == call.callId) _ringing.value = null;
    switch (call.state) {
      case NexaIncomingCallState.declined:
        // Best effort: a Decline while no Dart side ran expires as missed.
        unawaited(client.api.declineIncomingCall(call.callId));
      case NexaIncomingCallState.ended when call.callId == _answeredCallId:
        // Hung up on the system's call screen (CallKit, a headset, a car).
        _answeredCallId = null;
        _neverLive?.cancel();
        if (client.voice.state.value.isActive) {
          unawaited(client.voice.end(reason: 'system'));
        }
      case NexaIncomingCallState.answered:
        if (call.overLock) {
          // Shown over the lock screen: only the call's controls, at once.
          _lockedCallOnly.value = true;
          client.voice.deviceLocked = true;
        }
        _finishAnswered(); // an earlier answered call that is still tracked
        _answeredCallId = call.callId;
        _answeredWentLive = client.voice.state.value.isActive;
        _neverLive = Timer(answerStartTimeout, () {
          if (!_answeredWentLive) _finishAnswered();
        });
        // The call starts now, as a phone call does: the user may stay on
        // the system call screen or the lock screen and never open the app
        // (iOS CallKit). The app's call screen, when shown, joins it.
        _startAnswered(call);
        _waiting = call;
        _openIfReady();
      default:
        break;
    }
  }

  void _startAnswered(NexaIncomingCall call) {
    if (client.voice.state.value.isActive) return; // in a call already
    client.voice.incomingInvitation = call.callId;
    unawaited(
      client.voice.start().catchError((Object e) {
        debugPrint('[incoming] start failed ${call.callId}: ${e.runtimeType}');
      }),
    );
  }

  /// Opens the waiting answer once the app is in front, after the current
  /// frame, and only while that answer is still the current one: an answer
  /// given on the lock screen waits for the unlock, and one the guard ended
  /// meanwhile opens nothing.
  void _openIfReady() {
    final call = _waiting;
    final open = _open;
    if (call == null || open == null || _disposed) return;
    final state = WidgetsBinding.instance.lifecycleState;
    if (state != null && state != AppLifecycleState.resumed) return;
    _waiting = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_disposed || _answeredCallId != call.callId) return;
      // The call was started at the answer; the screen joins it. (Not
      // running: it failed or already ended; the screen shows that.)
      open(call.conversationId);
    });
    WidgetsBinding.instance.ensureVisualUpdate();
  }

  Future<void> _takeAnswered() async {
    try {
      final answered = await assistant.takeAnsweredIncomingCall();
      if (answered != null) _onIncoming(answered);
    } on Object {
      // No plugin (tests, unsupported build).
    }
  }

  void _finishAnswered() {
    _waiting = null;
    _neverLive?.cancel();
    _neverLive = null;
    final id = _answeredCallId;
    _answeredCallId = null;
    _answeredWentLive = false;
    if (id != null) unawaited(_quietly(() => assistant.incomingCallEnded(id)));
  }

  void _onVoice() {
    final active = client.voice.state.value.isActive;
    if (active && !_callActive) unawaited(_syncLock());
    _callActive = active;
    if (_answeredCallId == null) return;
    if (active) {
      _answeredWentLive = true;
    } else if (_answeredWentLive) {
      _finishAnswered(); // the answered call's voice call is over
    }
  }

  // ---- lock state -------------------------------------------------------

  /// Unknown (iOS for now) is not reported, which the platform counts as
  /// locked on an answered call: approvals then wait for the app.
  Future<void> _syncLock() async {
    NexaDeviceLock? lock;
    try {
      lock = await assistant.deviceLockState();
    } on Object {
      lock = null;
    }
    if (_disposed) return;
    if (lock != null) {
      _applyLock(lock);
    } else {
      client.voice.deviceLocked = null;
    }
  }

  // ---- push tokens ------------------------------------------------------

  bool get _ios => defaultTargetPlatform == TargetPlatform.iOS;

  /// Best effort: a token without `push:register` (the app's backend has
  /// calls off) or a gateway without the route changes nothing.
  Future<void> _register([String? changed]) async {
    final tokens = <String, String>{};
    try {
      if (_ios) {
        final voip = await assistant.incomingCallsVoipToken();
        if (voip == null) return; // iOS rings only with a VoIP token
        tokens['apns_voip'] = voip;
        final apns = changed ?? await pushToken?.call();
        if (apns != null) tokens['apns'] = apns;
      } else {
        final fcm = changed ?? await pushToken?.call();
        if (fcm != null) tokens['fcm'] = fcm;
      }
    } on Object {
      return;
    }
    if (tokens.isEmpty || _disposed) return;
    final ok = await client.api.registerPushTokens(
      installationId: client.installation.id,
      platform: _ios ? 'ios' : 'android',
      tokens: tokens,
    );
    debugPrint('[incoming] push tokens registered: $ok');
  }

  Future<void> _unregister() async {
    await client.api.unregisterPushTokens(client.installation.id);
  }

  static Future<void> _quietly(Future<void> Function() f) async {
    try {
      await f();
    } on Object {
      // No plugin.
    }
  }
}
