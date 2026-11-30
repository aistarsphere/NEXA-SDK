import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/desktop/desktop_shell.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER on the desktop: tells the native window when a voice call runs
/// and, when the app quits during one, ends the call first so its server
/// session and room are closed.
class DesktopAssistant {
  DesktopAssistant({required this.client, DesktopShell? shell})
    : shell = shell ?? MethodChannelDesktopShell();

  final StarSphereClient client;
  final DesktopShell shell;

  /// The longest a quit waits for the call's teardown.
  static const quitTimeout = Duration(seconds: 4);

  bool get supported => shell.supported;

  bool _callActive = false;

  Future<void> start() async {
    if (!supported) return;
    client.voice.state.addListener(_syncVoice);
    _syncVoice();
    shell.setQuitHandler(prepareQuit);
  }

  void _syncVoice() {
    final active = client.voice.state.value.isActive;
    if (active == _callActive) return;
    _callActive = active;
    unawaited(shell.voiceSession(active: active));
  }

  /// Before quitting with a call: end it and wait for its server session
  /// and room to close (bounded: quitting is never blocked for long).
  Future<void> prepareQuit() async {
    try {
      await () async {
        if (client.voice.state.value.isActive) await client.voice.end();
        await client.voice.whenIdle();
      }().timeout(quitTimeout);
    } on Object catch (e) {
      debugPrint('[desktop] quit teardown: ${e.runtimeType}');
    }
  }

  void dispose() {
    shell.setQuitHandler(null);
    client.voice.state.removeListener(_syncVoice);
  }
}
