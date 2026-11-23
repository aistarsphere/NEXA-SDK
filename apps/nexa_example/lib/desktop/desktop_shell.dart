import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:nexa_example/desktop/island/island_model.dart';

/// A wake (or a click on the standby pill) delivered by the native side.
class DesktopWake {
  const DesktopWake({required this.source, this.display});

  /// `wake` (the phrase) or `click` (the standby pill).
  final String source;

  /// The display the helper's pill was on (island opens there).
  final int? display;

  static DesktopWake? fromMap(Object? raw) {
    if (raw is! Map) return null;
    return DesktopWake(
      source: raw['source'] is String ? raw['source'] as String : 'wake',
      display: switch (raw['display']) {
        final int d => d,
        final String d => int.tryParse(d),
        _ => null,
      },
    );
  }
}

/// The desktop window side of the island: wake delivery, the non-activating
/// island window, the main window and the microphone hand-off with the
/// wake helper. macOS implements it over the `ameer/desktop` channel; a
/// Windows shell can implement the same interface later.
abstract interface class DesktopShell {
  bool get supported;

  /// Wakes while the app runs.
  Stream<DesktopWake> get wakes;

  /// The island moved to a display with a different notch (or none).
  Stream<IslandNotch?> get notchChanges;

  /// The helper's menu asked to end the conversation.
  Stream<void> get endRequests;

  /// The wake that launched the app, if any (asked once at start).
  Future<DesktopWake?> takePendingWake();

  /// Shows the island window at [size] on [display] (else the active
  /// display); returns the notch it hangs from (null: none).
  Future<IslandNotch?> showIsland(Size size, {int? display});

  Future<void> resizeIsland(Size size);

  /// Hides the island. An app launched only for the island quits (the
  /// helper alone stays in standby).
  Future<void> hideIsland();

  /// Brings back the normal window (and the app to the front).
  Future<void> openMainWindow();

  /// Tells the wake helper to release / take back the microphone.
  Future<void> voiceSession({required bool active});

  Future<bool> microphoneGranted({bool request = false});

  Future<void> openPrivacySettings();

  /// Runs before the app quits while a call is active (Cmd-Q, the helper's
  /// Quit): the call's server session must be closed first, or the next
  /// call is refused with `voice_session_active`.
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

  late final StreamController<DesktopWake> _wakes =
      StreamController<DesktopWake>.broadcast(onListen: _listen);
  late final StreamController<IslandNotch?> _notches =
      StreamController<IslandNotch?>.broadcast(onListen: _listen);

  late final StreamController<void> _ends = StreamController<void>.broadcast(
    onListen: _listen,
  );

  void _listen() => _channel.setMethodCallHandler(_onCall);

  Future<void> Function()? _quit;

  @override
  void setQuitHandler(Future<void> Function()? handler) {
    _quit = handler;
    if (handler != null) _listen();
  }

  Future<Object?> _onCall(MethodCall call) async {
    if (call.method == 'prepareQuit') {
      await _quit?.call();
      return null;
    }
    if (call.method == 'wake') {
      final w = DesktopWake.fromMap(call.arguments);
      if (w != null) _wakes.add(w);
    } else if (call.method == 'endSession') {
      _ends.add(null);
    } else if (call.method == 'notch') {
      _notches.add(_notchOf(call.arguments));
    }
    return null;
  }

  @override
  Stream<DesktopWake> get wakes => _wakes.stream;

  @override
  Stream<IslandNotch?> get notchChanges => _notches.stream;

  @override
  Stream<void> get endRequests => _ends.stream;

  static IslandNotch? _notchOf(Object? r) {
    if (r is! Map) return null;
    final w = r['notchWidth'];
    final h = r['notchHeight'];
    if (w is num && h is num && w > 0 && h > 0) {
      return IslandNotch(w.toDouble(), h.toDouble());
    }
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
  Future<DesktopWake?> takePendingWake() async =>
      DesktopWake.fromMap(await _invoke<Object?>('takePendingWake'));

  @override
  Future<IslandNotch?> showIsland(Size size, {int? display}) async {
    final r = await _invoke<Map<Object?, Object?>>('showIsland', {
      'width': size.width,
      'height': size.height,
      'display': ?display,
    });
    return _notchOf(r);
  }

  @override
  Future<void> resizeIsland(Size size) => _invoke<void>('resizeIsland', {
    'width': size.width,
    'height': size.height,
  });

  @override
  Future<void> hideIsland() => _invoke<void>('hideIsland');

  @override
  Future<void> openMainWindow() => _invoke<void>('openMainWindow');

  @override
  Future<void> voiceSession({required bool active}) =>
      _invoke<void>('voiceSession', {'active': active});

  @override
  Future<bool> microphoneGranted({bool request = false}) async =>
      await _invoke<bool>('microphone', {'request': request}) ?? false;

  @override
  Future<void> openPrivacySettings() => _invoke<void>('openPrivacySettings');
}
