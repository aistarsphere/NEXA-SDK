import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:nexa_example/desktop/desktop_shell.dart';
import 'package:nexa_example/desktop/island/ameer_island.dart';
import 'package:nexa_example/desktop/island/island_model.dart';
import 'package:nexa_example/desktop/island/island_session.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER on the desktop: a wake from the native helper opens the island
/// (a non-activating window at the notch) and starts a call on the
/// client's existing voice controller. The island collapses when the call
/// ends; "Open in AMEER" continues the same conversation in the full
/// window. The helper is told whenever any call starts or ends so it never
/// listens while AMEER uses the microphone.
class DesktopAssistant extends ChangeNotifier {
  DesktopAssistant({
    required this.client,
    DesktopShell? shell,
    this.idleTimeout = const Duration(seconds: 60),
  }) : shell = shell ?? MethodChannelDesktopShell();

  final StarSphereClient client;
  final DesktopShell shell;
  final Duration? idleTimeout;

  /// The longest a quit waits for the call's teardown.
  static const quitTimeout = Duration(seconds: 4);

  bool get supported => shell.supported;

  /// Navigates the full window to a conversation (set by the app).
  void Function(String? conversationId)? openConversation;

  IslandSession? _session;
  IslandSession? get session => _session;
  bool get islandVisible => _session != null;

  StreamSubscription<DesktopWake>? _wakes;
  StreamSubscription<IslandNotch?>? _notches;
  StreamSubscription<void>? _ends;
  bool _callActive = false;
  Size _window = Size.zero;
  Size _target = Size.zero;
  Timer? _shrink;

  Future<void> start() async {
    if (!supported) return;
    client.voice.state.addListener(_syncVoice);
    _syncVoice();
    _wakes = shell.wakes.listen((w) => unawaited(_onWake(w)));
    _notches = shell.notchChanges.listen((n) => _session?.notch = n);
    _ends = shell.endRequests.listen((_) => unawaited(endConversation()));
    shell.setQuitHandler(prepareQuit);
    final pending = await shell.takePendingWake();
    if (pending != null) await _onWake(pending);
  }

  void _syncVoice() {
    final active = client.voice.state.value.isActive;
    if (active == _callActive) return;
    _callActive = active;
    unawaited(shell.voiceSession(active: active));
  }

  Future<void> _onWake(DesktopWake w) async {
    final existing = _session;
    if (existing != null) {
      existing.begin(woke: w.source == 'wake');
      return;
    }
    _ensureConversation();
    final s = IslandSession(
      voice: client.voice,
      tools: client.toolCalls,
      idleTimeout: idleTimeout,
      onFinished: (reason) {
        debugPrint('[desktop] island finished: ${reason.name}');
        unawaited(_closeIsland());
      },
    );
    _session = s;
    // Show at the notch first, then lay out for it.
    _window = s.size;
    _target = _window;
    s.notch = await shell.showIsland(_window, display: w.display);
    s.addListener(_syncSize);
    _syncSize();
    s.begin(woke: w.source == 'wake');
    notifyListeners();
  }

  /// Grow the window first, then let the pill animate, then shrink it to
  /// the pill so no transparent area blocks clicks.
  void _syncSize() {
    final s = _session;
    if (s == null) return;
    final t = s.size;
    if (t == _target) return;
    _target = t;
    final grow = Size(
      math.max(t.width, _window.width),
      math.max(t.height, _window.height),
    );
    if (grow != _window) {
      _window = grow;
      unawaited(shell.resizeIsland(grow));
    }
    _shrink?.cancel();
    _shrink = Timer(const Duration(milliseconds: 300), () {
      if (_session == null || _window == _target) return;
      _window = _target;
      unawaited(shell.resizeIsland(_target));
    });
  }

  void _ensureConversation() {
    final c = client.conversations;
    if (!c.canCreate ||
        c.conversationId != null ||
        client.voice.state.value.isActive) {
      return;
    }
    unawaited(
      c
          .ensureConversation(reason: 'assistant')
          .then<void>((_) {}, onError: (Object _) {}),
    );
  }

  Future<void> _closeIsland() async {
    final s = _session;
    if (s == null) return;
    _session = null;
    _shrink?.cancel();
    s.removeListener(_syncSize);
    notifyListeners();
    // The call's server session and room are closed before the window goes
    // (an app launched only for the island quits right after).
    await client.voice.whenIdle();
    // The helper may listen again (also when the call never started).
    if (!client.voice.state.value.isActive) {
      unawaited(shell.voiceSession(active: false));
    }
    await shell.hideIsland();
    s.dispose();
  }

  /// Ends the current conversation (helper menu): the island collapses.
  Future<void> endConversation() async {
    final s = _session;
    if (s != null) return s.end(IslandEndReason.userEnded);
    if (client.voice.state.value.isActive) await client.voice.end();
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

  /// "Open in AMEER": the full window on the same conversation; the call
  /// (if any) keeps running there.
  Future<void> openInApp() async {
    final s = _session;
    if (s == null) return;
    s.detach();
    _session = null;
    _shrink?.cancel();
    s.removeListener(_syncSize);
    notifyListeners();
    await shell.openMainWindow();
    openConversation?.call(client.conversations.conversationId);
    s.dispose();
  }

  @override
  void dispose() {
    shell.setQuitHandler(null);
    client.voice.state.removeListener(_syncVoice);
    unawaited(_wakes?.cancel());
    unawaited(_notches?.cancel());
    unawaited(_ends?.cancel());
    _shrink?.cancel();
    _session?.dispose();
    super.dispose();
  }
}

/// Shows the island instead of the app while it is up (single Flutter
/// view: the app stays built but off screen, so its state survives).
class DesktopIslandHost extends StatelessWidget {
  const DesktopIslandHost({
    required this.desktop,
    required this.islandTheme,
    required this.child,
    super.key,
  });

  final DesktopAssistant desktop;

  /// AMEER's dark theme (the island is always the dark pill).
  final ThemeData islandTheme;
  final Widget child;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: desktop,
    builder: (context, _) {
      final s = desktop.session;
      return Stack(
        fit: StackFit.expand,
        children: [
          Offstage(
            offstage: s != null,
            child: ExcludeSemantics(
              excluding: s != null,
              child: TickerMode(enabled: s == null, child: child),
            ),
          ),
          if (s != null)
            Theme(
              data: islandTheme,
              child: Overlay.wrap(
                child: AmeerIsland(
                  session: s,
                  onOpenInApp: () => unawaited(desktop.openInApp()),
                  onOpenSettings: () =>
                      unawaited(desktop.shell.openPrivacySettings()),
                ),
              ),
            ),
        ],
      );
    },
  );
}
