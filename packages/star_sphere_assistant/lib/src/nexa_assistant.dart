import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_assistant/src/nexa_assistant_models.dart';

/// The Android in-call foreground service for a Star Sphere host app.
///
/// While a voice call runs, [callStarted] keeps the microphone alive when
/// the app goes to the background (an ongoing notification with an "End
/// call" action); [callEnded] releases it. The plugin never connects to a
/// backend and never records: the call itself runs in the SDK.
///
/// On other platforms nothing is called and [callStarted] reports
/// `unsupported`.
class NexaAssistant {
  NexaAssistant({
    MethodChannel? methods,
    EventChannel? events,
    bool? supported,
    bool? incomingCallsSupported,
  }) : _methods = methods ?? const MethodChannel('nexa_assistant/methods'),
       _eventChannel = events ?? const EventChannel('nexa_assistant/events'),
       supported =
           supported ??
           (!kIsWeb && defaultTargetPlatform == TargetPlatform.android),
       incomingCallsSupported =
           incomingCallsSupported ??
           supported ??
           (!kIsWeb &&
               (defaultTargetPlatform == TargetPlatform.android ||
                   defaultTargetPlatform == TargetPlatform.iOS));

  final MethodChannel _methods;
  final EventChannel _eventChannel;

  /// The in-call foreground service exists (Android).
  final bool supported;

  /// Native incoming calls exist (Android Telecom, iOS CallKit).
  final bool incomingCallsSupported;

  late final Stream<Map<Object?, Object?>> _raw = incomingCallsSupported
      ? _eventChannel
            .receiveBroadcastStream()
            .map((e) => e as Map<Object?, Object?>)
            .asBroadcastStream()
      : const Stream.empty();

  /// Events from the device (today: [NexaCallEndRequested]).
  late final Stream<NexaAssistantEvent> events = _raw
      .map(NexaAssistantEvent.fromMap)
      .where((e) => e != null)
      .cast<NexaAssistantEvent>()
      .asBroadcastStream();

  /// The in-call foreground service was accepted and then failed to start
  /// (see [NexaCallServiceStartFailed]). A stream of its own, not an
  /// [NexaAssistantEvent], so hosts that switch over every event keep
  /// compiling.
  late final Stream<NexaCallServiceStartFailed> callServiceFailures = _raw
      .map(NexaCallServiceStartFailed.tryParse)
      .where((e) => e != null)
      .cast<NexaCallServiceStartFailed>()
      .asBroadcastStream();

  /// Native incoming calls (Android): the host's push receiver hands each
  /// push to the SDK (`StarSphereIncomingCalls.handlePush` in Kotlin), which
  /// rings with the system's call UI. Changes of those calls arrive here; on
  /// [NexaIncomingCallState.answered] the host starts the voice call in
  /// [NexaIncomingCall.conversationId]. An answer given before the app ran
  /// (cold start) is read once with [takeAnsweredIncomingCall].
  late final Stream<NexaIncomingCall> incomingCalls = _raw
      .map(NexaIncomingCall.tryParse)
      .where((e) => e != null)
      .cast<NexaIncomingCall>()
      .asBroadcastStream();

  /// Lock changes (screen off or on, unlock) and the call shown over the
  /// lock screen starting or stopping (Android).
  late final Stream<NexaDeviceLock> deviceLock = _raw
      .map(NexaDeviceLock.tryParse)
      .where((e) => e != null)
      .cast<NexaDeviceLock>()
      .asBroadcastStream();

  /// The lock state now; null when unknown (iOS, tests).
  Future<NexaDeviceLock?> deviceLockState() async => NexaDeviceLock.tryParse(
    await _incoming<Map<Object?, Object?>>('callScreen.state'),
  );

  /// The call ringing now (an app screen that opens while it rings), or
  /// null.
  Future<NexaIncomingCall?> ringingIncomingCall() async =>
      NexaIncomingCall.tryParse(
        await _incoming<Map<Object?, Object?>>('incomingCalls.ringing'),
      );

  /// Answers the ringing call [callId] from the app's ringing screen. False
  /// when it no longer rings.
  Future<bool> answerIncomingCall(String callId) async =>
      await _incoming<bool>('incomingCalls.answer', {'callId': callId}) ??
      false;

  /// Declines the ringing call [callId] from the app's ringing screen.
  Future<void> declineIncomingCall(String callId) =>
      _incoming<void>('incomingCalls.decline', {'callId': callId});

  /// Asks the system to unlock (Android 8+: the PIN or fingerprint prompt
  /// over the call shown on the lock screen).
  Future<void> requestUnlock() => _incoming<void>('callScreen.requestUnlock');

  /// The call answered while no Dart listener was attached (the app was not
  /// running), once; null when there is none.
  Future<NexaIncomingCall?> takeAnsweredIncomingCall() async =>
      NexaIncomingCall.tryParse(
        await _incoming<Map<Object?, Object?>>('incomingCalls.takeAnswered'),
      );

  /// The voice call of an answered incoming call is over: the SDK ends the
  /// call it registered with the system.
  Future<void> incomingCallEnded(String callId) =>
      _incoming<void>('incomingCalls.ended', {'callId': callId});

  /// iOS: the PushKit VoIP token (hex) the host registers with its backend
  /// for call invitations; null before iOS issued it and on Android (which
  /// uses the app's FCM token).
  Future<String?> incomingCallsVoipToken() =>
      _incoming<String>('incomingCalls.voipToken');

  /// Whether the phone is locked now (Android: the keyguard is showing).
  /// Null when unknown (iOS, tests); the Engine then treats an answered
  /// invitation's call as locked. The host passes it to
  /// `NexaVoiceController.deviceLocked`.
  Future<bool?> deviceLocked() => _incoming<bool>('device.locked');

  /// A push received by the host's Dart push handler. iOS hosts pass every
  /// push here: a call cancel arrives as an ordinary push there (invites come
  /// over PushKit natively). True when it was a call message. Android hands
  /// pushes to the SDK natively, so this is rarely needed there.
  Future<bool> handleIncomingCallPush(Map<String, Object?> data) async =>
      await _incoming<bool>('incomingCalls.handlePush', {'data': data}) ??
      false;

  Future<T?> _incoming<T>(String method, [Map<String, Object?>? args]) async {
    if (!incomingCallsSupported) return null;
    return _methods.invokeMethod<T>(method, args);
  }

  Future<T?> _call<T>(String method, [Map<String, Object?>? args]) async {
    if (!supported) return null;
    return _methods.invokeMethod<T>(method, args);
  }

  /// Keeps the microphone alive while a call runs in the background (an
  /// Android foreground service with an ongoing notification and an "End
  /// call" action; its press arrives as [NexaCallEndRequested]). Android
  /// 14+ only allows the start while the app is on screen and the
  /// microphone permission is granted (`permission_denied`: ask again once
  /// it is); otherwise the result says why and the call continues without
  /// it. A service that was accepted and then failed to start reports on
  /// [callServiceFailures].
  Future<NexaCallServiceStart> callStarted({
    required String title,
    required String endLabel,
    String? conversationId,
  }) async {
    final m = await _call<Map<Object?, Object?>>('callStarted', {
      'title': title,
      'endLabel': endLabel,
      'conversationId': ?conversationId,
    });
    return m == null
        ? const NexaCallServiceStart(ok: false, reason: 'unsupported')
        : NexaCallServiceStart.fromMap(m);
  }

  /// Releases the call service (safe when none runs).
  Future<void> callEnded() => _call<void>('callEnded');
}
