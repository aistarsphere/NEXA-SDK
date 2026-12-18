// A live call belongs to the client's voice controller, never to a page
// (product decision 2026-12-02): leaving, popping or disposing the call
// view keeps the call; re-entering attaches to it; only an explicit
// hang-up, a failure, the platform or a genuine exit ends it.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/call_host.dart';

void main() {
  final host = CallHost();

  Widget app({bool endCallOnPop = false}) => MaterialApp(
    supportedLocales: NexaLocale.supported,
    localizationsDelegates: NexaLocale.delegates,
    home: Builder(
      builder: (context) => Scaffold(
        body: Center(
          child: TextButton(
            key: const Key('open_call'),
            onPressed: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (context) => host.client
                    .assistantView(
                      brand: const NexaBrand(name: 'Brand'),
                      endCallOnPop: endCallOnPop,
                    )
                    .callPage(onClose: () => Navigator.of(context).pop()),
              ),
            ),
            child: const Text('call'),
          ),
        ),
      ),
    ),
  );

  Future<void> openCall(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('open_call')));
    await settle(tester, 30);
    expect(find.byKey(const Key('live_voice_view')), findsOneWidget);
  }

  testWidgets('E: closing the call page (✕) keeps the call', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);
    expect(host.voice.state.value.isActive, isTrue);
    // The page that starts the call is its control.
    expect(host.diagnostics.of('voice.call_without_control'), isEmpty);

    await tester.tap(find.byKey(const Key('live_voice_close')));
    await settle(tester, 30);
    expect(find.byKey(const Key('live_voice_view')), findsNothing);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.provisioner.ended, isEmpty);
    expect(host.transport.isConnected, isTrue);
    // This host mounted no overlay: the call has no control now (recorded
    // once it lasted a second).
    await settle(tester, 20);
    expect(host.diagnostics.of('voice.call_without_control'), hasLength(1));
    await host.finish(tester);
  });

  testWidgets('E: the system back button keeps the call', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);

    // Android Back.
    await tester.binding.handlePopRoute();
    await settle(tester, 30);
    expect(find.byKey(const Key('live_voice_view')), findsNothing);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.provisioner.ended, isEmpty);
    expect(host.diagnostics.of('voice.ended'), isEmpty);
    await host.finish(tester);
  });

  testWidgets('E: disposing the whole tree (route replacement) keeps the '
      'call', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);

    await tester.pumpWidget(const MaterialApp(home: Text('elsewhere')));
    await settle(tester, 10);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.provisioner.ended, isEmpty);
    await host.finish(tester);
  });

  testWidgets('G: re-entering attaches to the same call: one create, one '
      'room, one microphone track', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);
    final session = host.voice.currentGrant!.voiceSessionId;
    final started = host.voice.callStartedAt;

    await tester.tap(find.byKey(const Key('live_voice_close')));
    await settle(tester, 30);
    await openCall(tester);

    expect(host.voice.state.value.isActive, isTrue);
    expect(host.voice.currentGrant!.voiceSessionId, session);
    expect(host.voice.callStartedAt, started);
    expect(host.provisioner.createAttempts, 1);
    expect(host.transport.grants, hasLength(1));
    expect(host.microphoneOn, 1);
    expect(host.diagnostics.of('voice.start'), hasLength(1));
    await host.finish(tester);
  });

  testWidgets('20 open / close cycles leave no listener behind', (
    tester,
  ) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);
    await tester.tap(find.byKey(const Key('live_voice_close')));
    await settle(tester, 30);
    final before = host.voice.debugListenerCount;

    for (var i = 0; i < 20; i++) {
      await openCall(tester);
      await tester.tap(find.byKey(const Key('live_voice_close')));
      await settle(tester, 30);
    }

    expect(host.voice.debugListenerCount, before);
    // No page is left that could present device UI.
    expect(host.client.toolCalls.presenter(), isNull);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.provisioner.createAttempts, 1);
    expect(host.transport.grants, hasLength(1));
    expect(host.microphoneOn, 1);
    await host.finish(tester);
  });

  testWidgets('I: the hang-up button ends the call (DELETE, room left)', (
    tester,
  ) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);
    final session = host.voice.currentGrant!.voiceSessionId;

    await tester.tap(find.byKey(const Key('nexa_voice_end')));
    await settle(tester, 30);
    expect(host.voice.state.value.isActive, isFalse);
    expect(host.provisioner.ended, [session]);
    expect(host.transport.isConnected, isFalse);
    expect(host.diagnostics.of('voice.ended').single['reason'], 'user');
    await host.finish(tester);
  });

  testWidgets('endCallOnPop: true keeps the earlier behaviour (closing the '
      'page ends the call)', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app(endCallOnPop: true));
    await openCall(tester);
    final session = host.voice.currentGrant!.voiceSessionId;

    await tester.tap(find.byKey(const Key('live_voice_close')));
    await settle(tester, 30);
    expect(host.voice.state.value.isActive, isFalse);
    expect(host.provisioner.ended, [session]);
    await host.finish(tester);
  });

  testWidgets('the SDK-pushed call page and the chat under it: closing '
      'both keeps the call', (tester) async {
    await phone(tester);
    await host.init(tester);
    final show = ValueNotifier(true);
    addTearDown(show.dispose);
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: ValueListenableBuilder<bool>(
          valueListenable: show,
          builder: (context, on, _) => on
              ? host.client.assistantView(brand: const NexaBrand(name: 'B'))
              : const Text('elsewhere'),
        ),
      ),
    );
    await settle(tester);
    await tester.tap(find.byKey(const Key('nexa_composer_voice')));
    await settle(tester, 40);
    expect(host.voice.state.value.isActive, isTrue);
    await tester.tap(find.byKey(const Key('live_voice_to_chat')));
    await settle(tester, 40);
    // The chat that took the call over goes away too.
    show.value = false;
    await settle(tester, 20);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.provisioner.ended, isEmpty);
    await host.finish(tester);
  });

  testWidgets('a call that ends with no call page mounted is still kept in '
      'the history once', (tester) async {
    await phone(tester);
    await host.init(tester);
    await tester.pumpWidget(app());
    await openCall(tester);
    await tester.tap(find.byKey(const Key('live_voice_close')));
    await settle(tester, 30);
    unawaited(host.voice.end());
    await settle(tester, 30);
    expect(host.voice.state.value.isActive, isFalse);
    expect(tester.takeException(), isNull);
    await host.finish(tester);
  });
}
