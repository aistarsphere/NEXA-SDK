// The persistent call control: `StarSphereCallOverlay` above the host's
// navigator shows the call pill on every route while a call is live, hides
// it while a call view (or an inline pill) is on screen, reports the space
// it takes, and signals a request that waits with no surface to show it.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/call_host.dart';

const _pill = Key('star_sphere_call_pill');
const _state = Key('star_sphere_call_pill_state');
const _end = Key('star_sphere_call_pill_end');
const _mute = Key('star_sphere_call_pill_mute');
const _attention = Key('star_sphere_call_pill_attention');

ConversationEvent _review(String id, {String session = 'ses_tools'}) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_$id',
      'session_id': session,
      'sequence': 1,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      'interaction_id': id,
      'tool_call_id': 'tc_$id',
      'revision': 1,
      'kind': 'proposal',
      'state': 'presented',
      'requires_tap': true,
      'payload_version': 'pv_1',
      'answerable': ['approve', 'reject', 'cancel'],
      'document': {
        'schema': 'interaction/v1',
        'kind': 'proposal',
        'title': {'en': 'Booking'},
        'summary': {'en': 'A table for two'},
      },
      'confirmation': {'ui': true, 'voice': false},
    })!;

Map<String, Object?> _approval(String id) => {
  'tool_call_id': id,
  'tool': 'device.location.get',
  'status': 'awaiting_approval',
  'side': 'client',
  'approval_required': true,
  'arguments': const <String, Object?>{},
};

void main() {
  final host = CallHost();
  final navigator = GlobalKey<NavigatorState>();
  var opened = 0;

  /// The host: the overlay once above the navigator; route `/` is any
  /// screen, `/call` the call view, `/other` another screen.
  Widget app({
    Locale locale = const Locale('en'),
    double textScale = 1,
    double keyboard = 0,
    double bottomOffset = 0,
    ThemeData? theme,
    Widget? home,
  }) => MaterialApp(
    navigatorKey: navigator,
    locale: locale,
    theme: theme,
    supportedLocales: NexaLocale.supported,
    localizationsDelegates: NexaLocale.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(context).copyWith(
        textScaler: TextScaler.linear(textScale),
        viewInsets: EdgeInsets.only(bottom: keyboard),
        padding: keyboard > 0
            ? EdgeInsets.zero
            : const EdgeInsets.only(bottom: 34),
      ),
      child: StarSphereCallOverlay(
        client: host.client,
        bottomOffset: bottomOffset,
        onOpenCall: () {
          opened++;
          unawaited(navigator.currentState!.pushNamed('/call'));
        },
        child: child!,
      ),
    ),
    routes: {
      '/': (_) =>
          home ??
          const Scaffold(
            body: Center(child: Text('home', key: Key('home'))),
          ),
      '/call': (_) =>
          Scaffold(body: host.client.voiceView(key: const Key('call_view'))),
      '/other': (_) => const Scaffold(body: Text('other')),
    },
  );

  Future<void> start(WidgetTester tester) async {
    unawaited(host.voice.start());
    await settle(tester);
    expect(host.voice.state.value.isActive, isTrue);
  }

  Future<void> init(WidgetTester tester) async {
    opened = 0;
    await phone(tester);
    await host.init(tester);
    host.client.setLanguage('en');
  }

  testWidgets('hidden with no call; shown on every route while a call is '
      'live; gone when it ends', (tester) async {
    await init(tester);
    await tester.pumpWidget(app());
    await settle(tester, 4);
    expect(find.byKey(_pill), findsNothing);

    await start(tester);
    expect(find.byKey(_pill), findsOneWidget);
    unawaited(navigator.currentState!.pushNamed('/other'));
    await settle(tester);
    expect(find.text('other'), findsOneWidget);
    expect(find.byKey(_pill), findsOneWidget);
    // Bottom-anchored, above the safe area.
    final rect = tester.getRect(find.byKey(_pill));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.bottom, lessThanOrEqualTo(screen.height - 34));
    expect(rect.bottom, greaterThan(screen.height - 34 - 20));

    await tester.tap(find.byKey(_end));
    await settle(tester);
    expect(host.voice.state.value.isActive, isFalse);
    expect(find.byKey(_pill), findsNothing);
    expect(host.provisioner.ended, hasLength(1));
    await host.finish(tester);
  });

  testWidgets('tapping the body opens the call view through the host; the '
      'control hides under the call view and returns when it is popped', (
    tester,
  ) async {
    await init(tester);
    await tester.pumpWidget(app());
    await start(tester);

    await tester.tap(find.byKey(_state));
    await settle(tester);
    expect(opened, 1);
    expect(find.byKey(const Key('call_view')), findsOneWidget);
    expect(find.byKey(_pill), findsNothing, reason: 'no duplicate control');

    // A sheet over the call view: still the call view's own controls.
    unawaited(
      showModalBottomSheet<void>(
        context: navigator.currentContext!,
        builder: (_) => const SizedBox(height: 200, child: Text('sheet')),
      ),
    );
    await settle(tester);
    expect(find.text('sheet'), findsOneWidget);
    expect(find.byKey(_pill), findsNothing);
    navigator.currentState!.pop();
    await settle(tester);

    // An opaque route over the call view: the control is back.
    unawaited(navigator.currentState!.pushNamed('/other'));
    await settle(tester);
    expect(find.byKey(_pill), findsOneWidget);
    navigator.currentState!.pop();
    await settle(tester);
    expect(find.byKey(_pill), findsNothing);

    navigator.currentState!.pop();
    await settle(tester);
    expect(find.byKey(const Key('call_view')), findsNothing);
    expect(host.voice.state.value.isActive, isTrue);
    expect(find.byKey(_pill), findsOneWidget);
    expect(host.provisioner.createAttempts, 1);
    await host.finish(tester);
  });

  testWidgets('a call view kept mounted but hidden (IndexedStack tab) does '
      'not hide the control', (tester) async {
    await init(tester);
    final tab = ValueNotifier(0);
    addTearDown(tab.dispose);
    await tester.pumpWidget(
      app(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: tab,
            builder: (_, i, _) => IndexedStack(
              index: i,
              children: [
                const Text('first'),
                host.client.voiceView(key: const Key('tab_call')),
              ],
            ),
          ),
        ),
      ),
    );
    await start(tester);
    expect(find.byKey(_pill), findsOneWidget);
    tab.value = 1;
    await settle(tester);
    expect(find.byKey(_pill), findsNothing);
    tab.value = 0;
    await settle(tester);
    expect(find.byKey(_pill), findsOneWidget);
    await host.finish(tester);
  });

  testWidgets('the chat\'s own pill is the control on the chat: the overlay '
      'adds no second one', (tester) async {
    await init(tester);
    await tester.pumpWidget(app(home: Scaffold(body: host.client.chatView())));
    await settle(tester);
    await start(tester);
    expect(find.byKey(_pill), findsOneWidget);
    unawaited(navigator.currentState!.pushNamed('/other'));
    await settle(tester);
    expect(find.byKey(_pill), findsOneWidget);
    await host.finish(tester);
  });

  testWidgets('states: connecting, live with the elapsed time, muted, '
      'reconnecting', (tester) async {
    await init(tester);
    await tester.pumpWidget(app());
    host.provisioner.createDelay = const Duration(milliseconds: 400);
    unawaited(host.voice.start());
    await settle(tester, 4);
    expect(host.voice.state.value.phase, VoiceState.connecting);
    expect(tester.widget<Text>(find.byKey(_state)).data, 'Connecting…');
    // Mute waits for the call; hang-up is there from the first moment.
    expect(tester.widget<IconButton>(find.byKey(_mute)).onPressed, isNull);
    expect(tester.widget<IconButton>(find.byKey(_end)).onPressed, isNotNull);

    await settle(tester, 20);
    expect(host.voice.state.value.phase, VoiceState.listening);
    expect(tester.widget<Text>(find.byKey(_state)).data, 'Listening');
    expect(
      tester
          .widget<Text>(find.byKey(const Key('star_sphere_call_pill_time')))
          .data,
      startsWith('Call · 00:0'),
    );

    await tester.tap(find.byKey(_mute));
    await settle(tester, 4);
    expect(host.voice.state.value.muted, isTrue);
    expect(tester.widget<Text>(find.byKey(_state)).data, 'Muted');
    expect(tester.widget<IconButton>(find.byKey(_mute)).isSelected, isTrue);
    await tester.tap(find.byKey(_mute));
    await settle(tester, 4);
    expect(host.voice.state.value.muted, isFalse);

    host.transport.emit(const RealtimeReconnecting());
    await tester.pump();
    await tester.pump();
    expect(host.voice.state.value.phase, VoiceState.reconnecting);
    expect(tester.widget<Text>(find.byKey(_state)).data, 'Reconnecting…');
    expect(tester.widget<IconButton>(find.byKey(_end)).onPressed, isNotNull);
    await settle(tester, 30);
    expect(tester.takeException(), isNull);
    await host.finish(tester);
  });

  testWidgets('a call that fails: the control stays with the error, '
      '"Call again" and "Dismiss"', (tester) async {
    await init(tester);
    await tester.pumpWidget(app());
    await start(tester);
    host.provisioner.serverStatus = (id) => VoiceSessionStatus(
      voiceSessionId: id,
      status: 'ended',
      agentState: 'unavailable',
      endReason: 'agent_lost',
    );
    host.transport.simulateRoomDeleted();
    await settle(tester, 40);
    expect(host.voice.state.value.isActive, isFalse);
    expect(host.voice.state.value.error, isNotNull);
    expect(find.byKey(_pill), findsOneWidget);
    expect(find.byKey(_mute), findsNothing);
    expect(find.byKey(_end), findsNothing);
    final retry = find.byKey(const Key('star_sphere_call_pill_retry'));
    final dismiss = find.byKey(const Key('star_sphere_call_pill_dismiss'));
    expect(retry, findsOneWidget);
    expect(dismiss, findsOneWidget);

    // Retry is a new call the user asked for.
    host.provisioner.serverStatus = null;
    await tester.tap(retry);
    await settle(tester, 4);
    expect(find.byKey(_end), findsOneWidget, reason: 'connecting');
    // (A second call in one test: the cancel of the first call's stream
    // subscription completes on the real event loop, outside the test's
    // fake clock.)
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 2)),
      );
      await settle(tester, 4);
    }
    expect(host.voice.state.value.phase, VoiceState.listening);
    expect(host.provisioner.createAttempts, 2);
    expect(find.byKey(_end), findsOneWidget);

    host.provisioner.serverStatus = (id) => VoiceSessionStatus(
      voiceSessionId: id,
      status: 'ended',
      agentState: 'unavailable',
      endReason: 'agent_lost',
    );
    host.transport.simulateRoomDeleted();
    await settle(tester, 40);
    await tester.tap(find.byKey(const Key('star_sphere_call_pill_dismiss')));
    await settle(tester);
    expect(find.byKey(_pill), findsNothing);
    expect(host.provisioner.createAttempts, 2, reason: 'dismiss starts none');
    await host.finish(tester);
  });

  testWidgets('a hang-up by the user leaves no error control behind', (
    tester,
  ) async {
    await init(tester);
    await tester.pumpWidget(app());
    await start(tester);
    await host.voice.end();
    await settle(tester);
    expect(find.byKey(_pill), findsNothing);
    await host.finish(tester);
  });

  testWidgets('insets: zero without a call; the occupied height while the '
      'control shows; zero under the call view', (tester) async {
    await init(tester);
    StarSphereCallControlInsets? seen;
    ValueListenable<StarSphereCallControlInsets>? listenable;
    await tester.pumpWidget(
      app(
        home: Builder(
          builder: (context) {
            seen = StarSphereCallControlInsets.of(context);
            listenable = StarSphereCallControlInsets.listenableOf(context);
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    await settle(tester, 4);
    expect(seen, StarSphereCallControlInsets.zero);

    await start(tester);
    final rect = tester.getRect(find.byKey(_pill));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(seen!.visible, isTrue);
    expect(seen!.height, greaterThanOrEqualTo(StarSphereCallPill.height));
    // Everything below `bottom` from the lower edge belongs to the control.
    expect(screen.height - seen!.bottom, lessThanOrEqualTo(rect.top));
    expect(seen!.bottom, seen!.height + 34);
    expect(listenable!.value, seen);

    unawaited(navigator.currentState!.pushNamed('/call'));
    await settle(tester);
    expect(listenable!.value, StarSphereCallControlInsets.zero);
    await host.finish(tester);
  });

  testWidgets('no overlay above: the insets are zero', (tester) async {
    await init(tester);
    late StarSphereCallControlInsets seen;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            seen = StarSphereCallControlInsets.of(context);
            expect(
              StarSphereCallControlInsets.listenableOf(context).value,
              seen,
            );
            return const SizedBox();
          },
        ),
      ),
    );
    expect(seen, StarSphereCallControlInsets.zero);
    await host.finish(tester);
  });

  testWidgets('keyboard: the control sits above it', (tester) async {
    await init(tester);
    StarSphereCallControlInsets? seen;
    await tester.pumpWidget(
      app(
        keyboard: 300,
        home: Builder(
          builder: (context) {
            seen = StarSphereCallControlInsets.of(context);
            return const Scaffold(body: Text('home'));
          },
        ),
      ),
    );
    await start(tester);
    final rect = tester.getRect(find.byKey(_pill));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.bottom, lessThanOrEqualTo(screen.height - 300));
    expect(rect.bottom, greaterThan(screen.height - 300 - 20));
    expect(seen!.bottom, seen!.height + 300);
    await host.finish(tester);
  });

  testWidgets('bottomOffset lifts the control over the host\'s own bottom '
      'bar', (tester) async {
    await init(tester);
    await tester.pumpWidget(app(bottomOffset: 80));
    await start(tester);
    final rect = tester.getRect(find.byKey(_pill));
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.bottom, lessThanOrEqualTo(screen.height - 34 - 80));
    await host.finish(tester);
  });

  for (final locale in const [Locale('en'), Locale('ar')]) {
    testWidgets('text scale 2.0 (${locale.languageCode}): no overflow, '
        'tap targets of 48, the pill keeps its height', (tester) async {
      await init(tester);
      tester.view.physicalSize = const Size(320 * 3, 640 * 3);
      host.client.setLanguage(locale.languageCode);
      await tester.pumpWidget(app(locale: locale, textScale: 2));
      await start(tester);
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byKey(_pill)).height,
        StarSphereCallPill.height,
      );
      for (final key in [_mute, _end]) {
        final size = tester.getSize(find.byKey(key));
        expect(size.width, greaterThanOrEqualTo(48));
        expect(size.height, greaterThanOrEqualTo(48));
      }
      // RTL: hang-up at the start side's opposite edge.
      final end = tester.getCenter(find.byKey(_end)).dx;
      final label = tester.getCenter(find.byKey(_state)).dx;
      if (locale.languageCode == 'ar') {
        expect(end, lessThan(label));
      } else {
        expect(end, greaterThan(label));
      }
      await host.finish(tester);
    });
  }

  testWidgets('the call top bar: name, the call time, "Chat" opens the '
      'conversation and the call goes on', (tester) async {
    await init(tester);
    var chats = 0;
    await tester.pumpWidget(
      app(
        home: Scaffold(
          appBar: StarSphereCallTopBar(
            voice: host.voice,
            title: 'AMEER',
            onOpenChat: () => chats++,
          ),
          body: const SizedBox.expand(),
        ),
      ),
    );
    await start(tester);
    expect(find.text('AMEER'), findsOneWidget);
    expect(
      tester
          .widget<Text>(find.byKey(const Key('star_sphere_call_top_bar_time')))
          .data,
      startsWith('Call · 00:0'),
    );
    expect(
      find.byKey(const Key('star_sphere_call_top_bar_locked')),
      findsNothing,
    );
    await tester.tap(find.byKey(const Key('star_sphere_call_top_bar_chat')));
    expect(chats, 1);
    expect(host.voice.state.value.isActive, isTrue);
    expect(tester.takeException(), isNull);
    await host.finish(tester);
  });

  testWidgets('dark theme: the control takes the accent and the hang-up '
      'red', (tester) async {
    await init(tester);
    final theme = ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: Colors.teal,
        brightness: Brightness.dark,
      ),
    );
    await tester.pumpWidget(app(theme: theme));
    await start(tester);
    final context = tester.element(find.byKey(_pill));
    expect(Theme.of(context).colorScheme.brightness, Brightness.dark);
    expect(
      tester.widget<Material>(find.byKey(_pill)).color,
      StarSphereSkin.of(context).accent,
    );
    final end = tester.widget<IconButton>(find.byKey(_end));
    expect(
      end.style!.backgroundColor!.resolve({}),
      StarSphereCallColors.endCall,
    );
    await host.finish(tester);
  });

  testWidgets('semantics: labelled buttons, the state announced once per '
      'change (a live region), the timer never announced', (tester) async {
    await init(tester);
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(app());
    await start(tester);

    expect(find.bySemanticsLabel('End voice call'), findsOneWidget);
    expect(find.bySemanticsLabel('Mute microphone'), findsOneWidget);
    expect(find.bySemanticsLabel(RegExp('Back to the call')), findsOneWidget);
    SemanticsNode live() => tester.getSemantics(
      find.byKey(const Key('star_sphere_call_pill_announcer')),
    );
    expect(live().flagsCollection.isLiveRegion, isTrue);
    expect(live().label, 'Call in progress');
    final before = live().label;
    // The second ticking, or the assistant thinking and speaking, changes
    // nothing that is announced.
    await tester.pump(const Duration(seconds: 3));
    expect(live().label, before);
    final time = tester.getSemantics(
      find.byKey(const Key('star_sphere_call_pill_time')),
    );
    expect(time.flagsCollection.isLiveRegion, isFalse);

    await tester.tap(find.byKey(_mute));
    await settle(tester, 4);
    expect(live().label, 'Muted');
    expect(find.bySemanticsLabel('Unmute microphone'), findsOneWidget);
    handle.dispose();
    await host.finish(tester);
  });

  group('requests while no surface shows them', () {
    testWidgets('a tool approval that arrives with the call view closed: '
        'the control signals it, nothing is answered, opening the call '
        'shows it', (tester) async {
      await init(tester);
      await tester.pumpWidget(app());
      await start(tester);
      expect(find.byKey(_attention), findsNothing);

      host.client.toolCalls.ingestVoice(
        'tool_call_requested',
        _approval('tc_loc'),
        toolsSessionId: 'ses_tools',
      );
      await settle(tester, 4);
      expect(find.byKey(_attention), findsOneWidget);
      expect(find.text('A request is waiting for you'), findsOneWidget);
      expect(host.diagnostics.of('voice.request_unseen').toList(), [
        {'kind': 'tool_approval', 'id': 'tc_loc'},
      ]);
      expect(host.diagnostics.of('voice.request_shown'), isEmpty);
      // Still waiting: nothing was approved, refused or dropped.
      final activity = host.client.toolCalls.activity('tc_loc')!;
      expect(activity.call.status, NexaToolCallStatus.awaitingApproval);
      expect(host.diagnostics.of('tool.approval'), isEmpty);

      // The call page (it draws the call's tool cards) shows it.
      unawaited(
        navigator.currentState!.push(
          MaterialPageRoute<void>(
            builder: (_) => host.client
                .assistantView(brand: const NexaBrand(name: 'B'))
                .callPage(),
          ),
        ),
      );
      await settle(tester, 30);
      expect(host.diagnostics.of('voice.request_shown').toList(), [
        {'kind': 'tool_approval', 'id': 'tc_loc', 'was_unseen': true},
      ]);
      expect(
        host.client.toolCalls.activity('tc_loc')!.call.status,
        NexaToolCallStatus.awaitingApproval,
      );
      expect(host.provisioner.createAttempts, 1);
      await host.finish(tester);
    });

    testWidgets('a review that arrives with the call view closed: the '
        'control signals it; with the call view open it is "shown"', (
      tester,
    ) async {
      await init(tester);
      await tester.pumpWidget(app());
      await start(tester);
      await tester.runAsync(
        () => host.client.callInteractions.controller.attachSession(
          'ses_tools',
          grantedTokens: const {'interactions', 'interactions.proposal/1'},
        ),
      );
      host.client.callInteractions.controller.ingest(_review('itx_1'));
      await settle(tester, 4);
      expect(find.byKey(_attention), findsOneWidget);
      expect(host.diagnostics.of('voice.request_unseen').toList(), [
        {'kind': 'review', 'id': 'itx_1'},
      ]);

      await tester.tap(find.byKey(_state));
      await settle(tester, 30);
      expect(opened, 1);
      expect(find.byKey(const Key('call_view')), findsOneWidget);
      expect(host.diagnostics.of('voice.request_shown').toList(), [
        {'kind': 'review', 'id': 'itx_1', 'was_unseen': true},
      ]);
      // Showing it answered nothing.
      final review = host.client.callInteractions.controller.interactions
          .singleWhere((i) => i.id == 'itx_1');
      expect(review.view.state, InteractionState.presented);
      expect(review.answering, isNull);

      // A second review while the call view is open: shown, never unseen.
      host.client.callInteractions.controller.ingest(_review('itx_2'));
      await settle(tester, 4);
      expect(host.diagnostics.of('voice.request_unseen'), hasLength(1));
      expect(host.diagnostics.of('voice.request_shown').last, {
        'kind': 'review',
        'id': 'itx_2',
        'was_unseen': false,
      });
      await host.finish(tester);
    });

    testWidgets('a call panel hides the floating control but does not '
        'count as showing a review (it draws tool cards only)', (tester) async {
      await init(tester);
      await tester.pumpWidget(app());
      await start(tester);
      final panel = Object();
      final cards = Object();
      host.voice.callSurfaces
        ..show(panel, StarSphereCallSurfaceKind.callPanel)
        ..show(cards, StarSphereCallSurfaceKind.requestCards);
      await settle(tester, 12); // the control's exit motion
      expect(find.byKey(_pill), findsNothing);

      await tester.runAsync(
        () => host.client.callInteractions.controller.attachSession(
          'ses_tools',
          grantedTokens: const {'interactions', 'interactions.proposal/1'},
        ),
      );
      host.client.callInteractions.controller.ingest(_review('itx_p'));
      host.client.toolCalls.ingestVoice(
        'tool_call_requested',
        _approval('tc_p'),
        toolsSessionId: 'ses_tools',
      );
      await settle(tester, 4);
      expect(host.diagnostics.of('voice.request_unseen').toList(), [
        {'kind': 'review', 'id': 'itx_p'},
      ]);
      expect(host.diagnostics.of('voice.request_shown').toList(), [
        {'kind': 'tool_approval', 'id': 'tc_p', 'was_unseen': false},
      ]);
      expect(host.voice.attention!.waiting, 1);
      host.voice.callSurfaces
        ..hide(panel)
        ..hide(cards);
      await settle(tester, 12);
      expect(find.byKey(_pill), findsOneWidget);
      await host.finish(tester);
    });

    testWidgets('each request is reported once, whatever is rebuilt', (
      tester,
    ) async {
      await init(tester);
      await tester.pumpWidget(app());
      await start(tester);
      host.client.toolCalls.ingestVoice(
        'tool_call_requested',
        _approval('tc_a'),
        toolsSessionId: 'ses_tools',
      );
      for (var i = 0; i < 5; i++) {
        host.client.toolCalls.ingestVoice(
          'tool_call_updated',
          _approval('tc_a'),
          toolsSessionId: 'ses_tools',
        );
        await settle(tester, 2);
      }
      expect(host.diagnostics.of('voice.request_unseen'), hasLength(1));
      // The call ends: nothing waits any more.
      await host.voice.end();
      await settle(tester);
      expect(host.voice.attention!.value, isFalse);
      await host.finish(tester);
    });
  });

  testWidgets('20 open / close cycles of the call view under the overlay: '
      'one call, no listener left behind', (tester) async {
    await init(tester);
    await tester.pumpWidget(app());
    await start(tester);
    final before = host.voice.debugListenerCount;
    for (var i = 0; i < 20; i++) {
      await tester.tap(find.byKey(_state));
      await settle(tester, 12);
      expect(find.byKey(const Key('call_view')), findsOneWidget);
      navigator.currentState!.pop();
      await settle(tester, 12);
      expect(find.byKey(_pill), findsOneWidget);
    }
    expect(host.voice.debugListenerCount, before);
    expect(host.provisioner.createAttempts, 1);
    expect(host.transport.grants, hasLength(1));
    expect(host.microphoneOn, 1);
    expect(host.voice.callSurfaces.callViewVisible, isFalse);
    // Opening and closing the call view under the overlay never left the
    // call without a control.
    expect(host.diagnostics.of('voice.call_without_control'), isEmpty);
    await host.finish(tester);
  });

  testWidgets('with a voice session store the call is listed while it '
      'lasts and forgotten at the hang-up', (tester) async {
    opened = 0;
    await phone(tester);
    final store = InMemoryVoiceSessionStore();
    await host.init(tester, voiceSessionStore: store);
    await tester.pumpWidget(app());
    await start(tester);
    expect(host.voice.state.value.phase, VoiceState.listening);
    expect((await store.read()).single.voiceSessionId, 'vs_mock_1');
    await tester.tap(find.byKey(_end));
    await settle(tester);
    expect(await store.read(), isEmpty);
    await host.finish(tester);
  });

  testWidgets('a call with no control anywhere is reported (ids only)', (
    tester,
  ) async {
    await init(tester);
    // No overlay, no call view: a host that mounted nothing.
    await tester.pumpWidget(const MaterialApp(home: Text('bare')));
    await start(tester);
    await settle(tester, 30);
    expect(host.diagnostics.of('voice.call_without_control'), hasLength(1));
    await settle(tester, 30);
    expect(host.diagnostics.of('voice.call_without_control'), hasLength(1));
    await host.finish(tester);
  });
}
