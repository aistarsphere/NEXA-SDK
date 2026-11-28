// Desktop island: phase mapping from real voice phases, bounded sizes, and
// the wake -> island -> call -> end flow over a fake window shell.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/desktop/desktop_assistant.dart';
import 'package:nexa_example/desktop/desktop_shell.dart';
import 'package:nexa_example/desktop/island/island_model.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _AllowAll implements NexaPermissionHandler {
  const _AllowAll();
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

final class FakeShell implements DesktopShell {
  FakeShell({this.notch});
  final IslandNotch? notch;
  final calls = <String>[];
  final sizes = <Size>[];
  final sessions = <bool>[];
  final wakeCtl = StreamController<DesktopWake>.broadcast();
  final endCtl = StreamController<void>.broadcast();
  final notchCtl = StreamController<IslandNotch?>.broadcast();
  DesktopWake? pending;
  Future<void> Function()? quit;
  @override
  void setQuitHandler(Future<void> Function()? handler) => quit = handler;

  @override
  bool get supported => true;
  @override
  Stream<DesktopWake> get wakes => wakeCtl.stream;
  @override
  Stream<void> get endRequests => endCtl.stream;
  @override
  Stream<IslandNotch?> get notchChanges => notchCtl.stream;
  @override
  Future<DesktopWake?> takePendingWake() async => pending;
  @override
  Future<IslandNotch?> showIsland(Size size, {int? display}) async {
    calls.add('show');
    sizes.add(size);
    return notch;
  }

  @override
  Future<void> resizeIsland(Size size) async => sizes.add(size);
  @override
  Future<void> hideIsland() async => calls.add('hide');
  @override
  Future<void> openMainWindow() async => calls.add('main');
  @override
  Future<void> voiceSession({required bool active}) async =>
      sessions.add(active);
  @override
  Future<bool> microphoneGranted({bool request = false}) async => true;
  @override
  Future<void> openPrivacySettings() async => calls.add('privacy');

  Future<void> close() async {
    await wakeCtl.close();
    await endCtl.close();
    await notchCtl.close();
  }
}

void main() {
  group('island model', () {
    test('every voice phase maps to an island phase', () {
      expect(
        islandPhaseFor(VoiceState.connecting, woke: true),
        IslandPhase.waking,
      );
      expect(islandPhaseFor(VoiceState.connecting), IslandPhase.connecting);
      expect(islandPhaseFor(VoiceState.listening), IslandPhase.listening);
      expect(islandPhaseFor(VoiceState.userSpeaking), IslandPhase.listening);
      expect(islandPhaseFor(VoiceState.bargeIn), IslandPhase.listening);
      expect(islandPhaseFor(VoiceState.transcribing), IslandPhase.thinking);
      expect(islandPhaseFor(VoiceState.thinking), IslandPhase.thinking);
      expect(islandPhaseFor(VoiceState.aiSpeaking), IslandPhase.speaking);
      expect(islandPhaseFor(VoiceState.ended), IslandPhase.ended);
      expect(islandPhaseFor(VoiceState.microphoneDenied), IslandPhase.error);
      expect(
        islandPhaseFor(VoiceState.listening, failed: true),
        IslandPhase.error,
      );
      for (final p in VoiceState.values) {
        expect(() => islandPhaseFor(p), returnsNormally);
      }
    });

    test('detail: collapsed by click, preview over caption', () {
      expect(
        islandDetailFor(phase: IslandPhase.listening, expanded: false),
        IslandDetail.compact,
      );
      expect(
        islandDetailFor(phase: IslandPhase.listening, expanded: true),
        IslandDetail.medium,
      );
      expect(
        islandDetailFor(
          phase: IslandPhase.speaking,
          expanded: true,
          hasCaption: true,
        ),
        IslandDetail.wide,
      );
      expect(
        islandDetailFor(
          phase: IslandPhase.speaking,
          expanded: true,
          hasCaption: true,
          hasPreview: true,
        ),
        IslandDetail.card,
      );
    });

    test('sizes are bounded and the notch strip spans the notch', () {
      const notch = IslandNotch(185, 32);
      for (final d in IslandDetail.values) {
        for (final n in [null, notch]) {
          final s = islandSizeFor(d, notch: n);
          expect(s.width, lessThanOrEqualTo(islandMaxSize.width));
          expect(s.height, lessThanOrEqualTo(islandMaxSize.height));
        }
      }
      final strip = islandSizeFor(IslandDetail.compact, notch: notch);
      expect(strip.height, 32);
      expect(strip.width, greaterThan(185));
      // Medium content sits below the notch.
      expect(
        islandSizeFor(IslandDetail.medium, notch: notch).height,
        greaterThan(islandSizeFor(IslandDetail.medium).height),
      );
    });
  });

  group('desktop island flow', () {
    late StarSphereClient client;
    late FakeShell shell;
    late DesktopAssistant desktop;
    late MockRealtimeVoiceTransport transport;
    late MockVoiceProvisioner provisioner;

    Future<void> init({IslandNotch? notch}) async {
      client = await StarSphere.initialize(
        config: StarSphereConfig(
          applicationId: 'app_test',
          gatewayBaseUri: Uri.parse('http://localhost'),
          environment: NexaEnvironment.development,
        ),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: MockChatTransport(
            tokenDelay: Duration.zero,
            thinkDelay: Duration.zero,
          ),
          voiceTransport: transport = MockRealtimeVoiceTransport(),
          voiceProvisioner: provisioner = MockVoiceProvisioner(),
          permissionHandler: const _AllowAll(),
        ),
      );
      addTearDown(client.dispose);
      shell = FakeShell(notch: notch);
      addTearDown(shell.close);
      desktop = DesktopAssistant(client: client, shell: shell);
    }

    Widget host() => MaterialApp(
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      home: DesktopIslandHost(
        desktop: desktop,
        islandTheme: LabeebTheme.dark(const Locale('en')),
        child: const Text('full app', key: Key('full_app')),
      ),
    );

    Future<void> frames(WidgetTester tester, [int n = 10]) async {
      for (var i = 0; i < n; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
    }

    Future<void> finish(WidgetTester tester) async {
      await tester.pumpWidget(const SizedBox());
      await client.voice.end();
      await tester.pump(const Duration(seconds: 1));
      desktop.dispose();
    }

    testWidgets('wake opens the island, starts the call, end collapses it', (
      tester,
    ) async {
      await init();
      await tester.pumpWidget(host());
      await desktop.start();
      expect(find.byKey(const Key('full_app')), findsOneWidget);

      shell.wakeCtl.add(const DesktopWake(source: 'wake'));
      await frames(tester);
      expect(shell.calls, contains('show'));
      expect(find.byKey(const Key('ameer_island')), findsOneWidget);
      // The full app stays built but off screen.
      expect(find.byKey(const Key('full_app')), findsNothing);
      expect(client.voice.state.value.isActive, isTrue);
      expect(shell.sessions, [true]); // helper released the mic

      // Real phase from the (mock) transport, not a timer.
      await frames(tester, 20);
      expect(find.text('Listening'), findsOneWidget);

      // A second wake during the session joins it (no duplicate).
      shell.wakeCtl.add(const DesktopWake(source: 'wake'));
      await frames(tester);
      expect(shell.calls.where((c) => c == 'show'), hasLength(1));

      // Mute through the island.
      await tester.tap(find.byKey(const Key('ameer_island_mute')));
      await frames(tester);
      expect(client.voice.state.value.muted, isTrue);

      // Click on the pill: compact strip, then back.
      await tester.tap(find.byKey(const Key('ameer_island_status')));
      await frames(tester);
      expect(find.byKey(const Key('ameer_island_compact')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ameer_island_compact')));
      await frames(tester);
      expect(find.byKey(const Key('ameer_island_status')), findsOneWidget);

      await tester.tap(find.byKey(const Key('ameer_island_end')));
      await frames(tester);
      expect(client.voice.state.value.isActive, isFalse);
      expect(shell.calls.last, 'hide');
      expect(shell.sessions.last, isFalse); // helper may listen again
      expect(find.byKey(const Key('ameer_island')), findsNothing);
      expect(find.byKey(const Key('full_app')), findsOneWidget);
      await finish(tester);
    });

    testWidgets('a wake while the island shows a failed call starts a new '
        'call', (tester) async {
      await init();
      await tester.pumpWidget(host());
      await desktop.start();
      shell.wakeCtl.add(const DesktopWake(source: 'wake'));
      await frames(tester, 20);
      expect(client.voice.state.value.isActive, isTrue);

      // The call fails for good (a reply error alone no longer ends a
      // call): the island stays, showing the error.
      transport.emit(const RealtimeFailed(TransportException('ice failed')));
      await frames(tester, 20);
      expect(client.voice.state.value.isActive, isFalse);
      expect(find.byKey(const Key('ameer_island')), findsOneWidget);
      expect(shell.sessions.last, isFalse); // the helper listens again

      // «أمير» again: the same island, a new call.
      shell.wakeCtl.add(const DesktopWake(source: 'wake'));
      await frames(tester, 20);
      expect(client.voice.state.value.isActive, isTrue);
      expect(shell.calls.where((c) => c == 'show'), hasLength(1));
      expect(shell.sessions.last, isTrue);
      await finish(tester);
    });

    testWidgets('quitting during a call closes the server session first', (
      tester,
    ) async {
      await init();
      await tester.pumpWidget(host());
      await desktop.start();
      shell.wakeCtl.add(const DesktopWake(source: 'wake'));
      await frames(tester, 20);
      expect(client.voice.state.value.isActive, isTrue);
      expect(shell.quit, isNotNull);

      var done = false;
      unawaited(shell.quit!().then((_) => done = true));
      await frames(tester, 20);
      expect(done, isTrue);
      expect(client.voice.state.value.isActive, isFalse);
      expect(provisioner.ended, hasLength(1)); // DELETE before the quit
      await finish(tester);
    });

    testWidgets('a pending launch wake, notch layout, helper end request', (
      tester,
    ) async {
      await init(notch: const IslandNotch(185, 32));
      shell.pending = const DesktopWake(source: 'wake', display: 1);
      await tester.pumpWidget(host());
      await desktop.start();
      await frames(tester, 20);
      expect(find.byKey(const Key('ameer_island')), findsOneWidget);
      // Window sizes follow the island (always within the bound).
      for (final s in shell.sizes) {
        expect(s.width, lessThanOrEqualTo(islandMaxSize.width));
        expect(s.height, lessThanOrEqualTo(islandMaxSize.height));
      }
      shell.endCtl.add(null);
      await frames(tester);
      expect(shell.calls.last, 'hide');
      expect(client.voice.state.value.isActive, isFalse);
      await finish(tester);
    });

    testWidgets('Open in AMEER keeps the call and the conversation', (
      tester,
    ) async {
      await init();
      String? opened = 'unset';
      desktop.openConversation = (id) => opened = id;
      await tester.pumpWidget(host());
      await desktop.start();
      shell.wakeCtl.add(const DesktopWake(source: 'click'));
      await frames(tester, 20);
      await desktop.openInApp();
      await frames(tester);
      expect(shell.calls, contains('main'));
      expect(shell.calls, isNot(contains('hide')));
      expect(opened, client.conversations.conversationId);
      expect(client.voice.state.value.isActive, isTrue); // call continues
      expect(find.byKey(const Key('full_app')), findsOneWidget);
      await finish(tester);
    });
  });
}
