import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// The desktop window side of a voice call: the microphone permission, the
/// OS privacy settings and closing a call before the app quits. macOS
/// implements it over the `ameer/desktop` channel; a Windows shell can
/// implement the same interface later.
abstract interface class DesktopShell {
  bool get supported;

  /// Tells the window that a call started or ended (a quit during a call
  /// goes through the quit handler first).
  Future<void> voiceSession({required bool active});

  Future<bool> microphoneGranted({bool request = false});

  Future<void> openPrivacySettings();

  /// Runs before the app quits while a call is active (Cmd-Q): the call's
  /// server session must be closed first, or the next call is refused with
  /// `voice_session_active`.
  void setQuitHandler(Future<void> Function()? handler);
}

final class MethodChannelDesktopShell implements DesktopShell {
  MethodChannelDesktopShell({MethodChannel? channel, bool? supported})
    : _channel = channel ?? const MethodChannel('ameer/desktop'),
      supported =
          supported ??
          (!kIsWeb && defaultTargetPlatform == TargetPlatform.macOS);

  final MethodChannel _channel;
  @override
  final bool supported;

  Future<void> Function()? _quit;

  @override
  void setQuitHandler(Future<void> Function()? handler) {
    _quit = handler;
    if (handler != null) _channel.setMethodCallHandler(_onCall);
  }

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'prepareQuit') await _quit?.call();
    return null;
  }

  Future<T?> _invoke<T>(String method, [Object? args]) async {
    if (!supported) return null;
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on MissingPluginException {
      return null;
    } on PlatformException catch (e) {
      debugPrint('[desktop] $method failed: ${e.code}');
      return null;
    }
  }

  @override
  Future<void> voiceSession({required bool active}) =>
      _invoke<void>('voiceSession', {'active': active});

  @override
  Future<bool> microphoneGranted({bool request = false}) async =>
      await _invoke<bool>('microphone', {'request': request}) ?? false;

  @override
  Future<void> openPrivacySettings() => _invoke<void>('openPrivacySettings');
}
