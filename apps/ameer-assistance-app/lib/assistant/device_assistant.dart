import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/assistant/app_strings.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The Android in-call foreground service for AMEER's voice calls: while a
/// call is active the service holds the microphone so the call survives the
/// app going to the background, and the "End call" action of its
/// notification ends the call. No-op on other platforms.
class DeviceAssistant {
  DeviceAssistant({required this.client, NexaAssistant? plugin})
    : plugin = plugin ?? NexaAssistant();

  final StarSphereClient client;
  final NexaAssistant plugin;

  bool get supported => plugin.supported;

  /// The in-call foreground service is running (the call survives the app
  /// going to the background). False when Android refused it or no call.
  final ValueNotifier<bool> callServiceHeld = ValueNotifier(false);
  bool _callActive = false;

  /// The service was refused because the microphone permission is not
  /// granted yet (a first call asks for it after the call started).
  bool _serviceAwaitsMic = false;
  bool _serviceStarting = false;
  StreamSubscription<NexaAssistantEvent>? _events;
  StreamSubscription<NexaCallServiceStartFailed>? _serviceFailures;

  Future<void> start() async {
    if (!supported) return;
    client.voice.state.addListener(_syncVoice);
    // A backgrounded call survives only with the call service; otherwise
    // the SDK ends it deliberately (A-04).
    client.voice.keepAliveInBackground = () => callServiceHeld.value;
    _syncVoice();
    _serviceFailures = plugin.callServiceFailures.listen((e) {
      // Accepted, then refused by Android: nothing holds the call.
      callServiceHeld.value = false;
      debugPrint('[assistant] call service stopped: ${e.reason}');
    });
    _events = plugin.events.listen((e) {
      switch (e) {
        case NexaCallEndRequested():
          if (client.voice.state.value.isActive) {
            unawaited(client.voice.end());
          }
      }
    });
  }

  void _syncVoice() {
    final active = client.voice.state.value.isActive;
    if (active != _callActive) {
      _callActive = active;
      unawaited(active ? _startCallService() : _stopCallService());
    } else if (active && _serviceAwaitsMic && !_serviceStarting) {
      // The permission may be granted by now: ask again.
      unawaited(_startCallService());
    }
  }

  Future<void> _startCallService() async {
    final strings = AppStrings.ofCode(
      client.uiSettings.value.languageTag.split('-').first,
    );
    _serviceStarting = true;
    final NexaCallServiceStart r;
    try {
      r = await plugin.callStarted(
        title: strings.callNotificationTitle,
        endLabel: strings.callNotificationEnd,
        conversationId: client.conversationId,
      );
    } finally {
      _serviceStarting = false;
    }
    // The call may have ended while Android answered.
    if (!_callActive) {
      if (r.ok) unawaited(plugin.callEnded());
      return;
    }
    callServiceHeld.value = r.ok;
    _serviceAwaitsMic = !r.ok && r.reason == 'permission_denied';
    if (!r.ok) debugPrint('[assistant] call service not held: ${r.reason}');
  }

  Future<void> _stopCallService() async {
    callServiceHeld.value = false;
    _serviceAwaitsMic = false;
    await plugin.callEnded();
  }

  void dispose() {
    client.voice.state.removeListener(_syncVoice);
    client.voice.keepAliveInBackground = null;
    unawaited(_events?.cancel());
    unawaited(_serviceFailures?.cancel());
    callServiceHeld.dispose();
  }
}
