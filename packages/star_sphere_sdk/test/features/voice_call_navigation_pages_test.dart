// The SDK's own pages during a live call: an action that would move the
// call to another conversation, or delete what the call owns, tells the
// user why it does nothing (en + ar, RTL, large text).
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/call_host.dart';

const _texts = {
  'en': (
    open: 'End the call to open another conversation.',
    startNew: 'End the call to start a new conversation.',
    deleteOne: 'End the call to delete this conversation.',
    delete: 'End the call to delete this data.',
  ),
  'ar': (
    open: 'أنهِ المكالمة لفتح محادثة أخرى.',
    startNew: 'أنهِ المكالمة لبدء محادثة جديدة.',
    deleteOne: 'أنهِ المكالمة لحذف هذه المحادثة.',
    delete: 'أنهِ المكالمة لحذف هذه البيانات.',
  ),
};

final class _Server implements NexaConversationsApi {
  final ids = ['conv_a', 'conv_b'];
  final calls = <String>[];

  @override
  bool get canList => true;
  @override
  bool supportsDeletion(NexaDeletionScope scope) => true;
  @override
  bool get canResume => true;
  @override
  Future<List<NexaHistoryMessage>> open(String conversationId) async =>
      const [];

  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) async =>
      NexaHistoryPage([
        for (final (i, id) in ids.indexed)
          NexaHistoryEntry(
            id: id,
            kind: NexaHistoryKind.chat,
            sessionId: id,
            startedAt: DateTime.utc(2026, 1, 1, i),
            updatedAt: DateTime.utc(2026, 1, 1, i),
            title: 'Talk $id',
            messageCount: 2,
          ),
      ]);

  @override
  Future<NexaDeletionReceipt> delete(
    NexaDeletionScope scope, {
    String? conversationId,
  }) async {
    calls.add('${scope.name}:${conversationId ?? '-'}');
    ids.remove(conversationId);
    return const NexaDeletionReceipt(state: NexaDeletionState.completed);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => false;
}

Future<void> _live(WidgetTester tester, [int frames = 12]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
  }
}

void main() {
  final host = CallHost();
  late _Server server;
  final opened = <String>[];
  var started = 0;

  NexaAssistantView assistant({NexaLaunchMode mode = NexaLaunchMode.chat}) =>
      host.client.assistantView(
        brand: const NexaBrand(name: 'B'),
        launchMode: mode,
      );

  Widget app(
    Widget home, {
    String lang = 'en',
    double textScale = 1,
    bool overlay = true,
  }) => MaterialApp(
    locale: Locale(lang),
    supportedLocales: NexaLocale.supported,
    localizationsDelegates: NexaLocale.delegates,
    builder: (context, child) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(textScale)),
      child: overlay
          ? StarSphereCallOverlay(client: host.client, child: child!)
          : child!,
    ),
    home: home,
  );

  Widget list() => assistant().listPage(
    onNew: (_) => started++,
    onOpen: (_, e) => opened.add(e.conversationId),
  );

  Future<void> init(WidgetTester tester, {String lang = 'en'}) async {
    opened.clear();
    started = 0;
    await phone(tester);
    server = _Server();
    await host.init(
      tester,
      history: NexaHistoryOptions(
        cache: InMemoryHistoryStore(),
        server: server,
      ),
    );
    host.client.setLanguage(lang);
    await tester.runAsync(() => host.client.resumeConversation('conv_a'));
  }

  Future<void> startCall(WidgetTester tester) async {
    unawaited(host.voice.start());
    await _live(tester, 20);
    expect(host.voice.state.value.isActive, isTrue);
  }

  /// Nothing drawn overflows; [what] is on screen and the call control
  /// (the floating one, or the chat's own) does not cover it.
  void expectClear(WidgetTester tester, Finder what, {bool bounds = true}) {
    expect(tester.takeException(), isNull);
    final rect = tester.getRect(what);
    final pill = find.byKey(const Key('star_sphere_call_pill'));
    for (final e in pill.evaluate()) {
      final control = tester.getRect(find.byWidget(e.widget));
      expect(
        rect.overlaps(control),
        isFalse,
        reason: 'the call control does not cover it ($rect / $control)',
      );
    }
    if (!bounds) return;
    final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
    expect(rect.left, greaterThanOrEqualTo(0));
    expect(rect.right, lessThanOrEqualTo(screen.width));
    expect(rect.top, greaterThanOrEqualTo(0));
    expect(rect.bottom, lessThanOrEqualTo(screen.height));
  }

  void expectReadable(WidgetTester tester, String text) =>
      expectClear(tester, find.text(text));

  void clearSnackBars(WidgetTester tester) => ScaffoldMessenger.of(
    tester.element(find.byType(Scaffold).last),
  ).removeCurrentSnackBar();

  for (final lang in ['en', 'ar']) {
    for (final scale in [1.0, 2.0]) {
      final t = _texts[lang]!;
      final label = '$lang, text scale $scale';

      testWidgets('list page ($label): opening another conversation and '
          '"new conversation" explain; the call\'s own opens', (tester) async {
        await init(tester, lang: lang);
        await tester.pumpWidget(app(list(), lang: lang, textScale: scale));
        await _live(tester);
        await startCall(tester);
        expect(
          Directionality.of(tester.element(find.byKey(const Key('nexa_list')))),
          lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );

        await tester.tap(find.byKey(const Key('nexa_list_conv_b')));
        await _live(tester);
        expect(opened, isEmpty, reason: 'the host is not asked to navigate');
        expect(find.text(t.open), findsOneWidget);
        expectReadable(tester, t.open);
        clearSnackBars(tester);
        await _live(tester);

        // The button is reachable above the call control. (Its width at
        // text scale 2.0 is not this test's subject.)
        expectClear(
          tester,
          find.byKey(const Key('nexa_list_new')),
          bounds: false,
        );
        await tester.tap(find.byKey(const Key('nexa_list_new')));
        await _live(tester);
        expect(started, 0);
        expect(find.text(t.startNew), findsOneWidget);
        expectReadable(tester, t.startNew);
        clearSnackBars(tester);
        await _live(tester);

        await tester.tap(find.byKey(const Key('nexa_list_conv_a')));
        await _live(tester);
        expect(opened, ['conv_a']);
        expect(host.client.conversationId, 'conv_a');
        expect(host.provisioner.createAttempts, 1);
        await host.finish(tester);
      });

      testWidgets('list page ($label): deleting the call\'s conversation '
          'explains and deletes nothing; another one is deleted', (
        tester,
      ) async {
        await init(tester, lang: lang);
        await tester.pumpWidget(app(list(), lang: lang, textScale: scale));
        await _live(tester);
        await startCall(tester);

        await tester.longPress(find.byKey(const Key('nexa_list_conv_a')));
        await _live(tester);
        expect(find.byKey(const Key('nexa_deletion_blocked')), findsOneWidget);
        expect(find.text(t.deleteOne), findsOneWidget);
        expect(find.byKey(const Key('nexa_deletion_confirm')), findsNothing);
        expectReadable(tester, t.deleteOne);
        expectClear(
          tester,
          find.byKey(const Key('nexa_deletion_blocked_close')),
        );
        await tester.tap(find.byKey(const Key('nexa_deletion_blocked_close')));
        await _live(tester);
        expect(server.calls, isEmpty);
        expect(find.byKey(const Key('nexa_list_conv_a')), findsOneWidget);
        expect(host.client.conversationId, 'conv_a');
        expect(host.voice.state.value.isActive, isTrue);

        await tester.longPress(find.byKey(const Key('nexa_list_conv_b')));
        await _live(tester);
        expect(find.byKey(const Key('nexa_deletion_blocked')), findsNothing);
        // The sheet's buttons are reachable above the call control.
        expectClear(tester, find.byKey(const Key('nexa_deletion_confirm')));
        await tester.tap(find.byKey(const Key('nexa_deletion_confirm')));
        await _live(tester);
        // Undo is offered above the call control; the deletion runs when
        // it is not used.
        expectClear(tester, find.byKey(const Key('nexa_list_undo')));
        expect(server.calls, isEmpty);
        await tester.pump(const Duration(seconds: 5));
        await _live(tester);
        expect(server.calls, ['conversation:conv_b']);
        expect(host.client.conversationId, 'conv_a');
        expect(host.voice.state.value.isActive, isTrue);
        expect(host.provisioner.createAttempts, 1);
        await host.finish(tester);
      });

      testWidgets('chat page ($label): "new conversation" explains; the '
          'history opens, another conversation explains, "delete all" '
          'explains', (tester) async {
        await init(tester, lang: lang);
        await tester.pumpWidget(app(assistant(), lang: lang, textScale: scale));
        await _live(tester);
        await startCall(tester);

        await tester.tap(find.byKey(const Key('assistant_new_conversation')));
        await _live(tester);
        expect(find.text(t.startNew), findsOneWidget);
        expectReadable(tester, t.startNew);
        expect(host.client.conversationId, 'conv_a');

        // Looking at the history is ordinary navigation: allowed.
        await tester.tap(find.byKey(const Key('assistant_history')));
        await _live(tester, 20);
        expect(find.byType(NexaHistoryView), findsOneWidget);
        expect(host.voice.state.value.isActive, isTrue);

        // Another conversation: the explanation, nothing is resumed.
        await tester.tap(find.text('Talk conv_b'));
        await _live(tester, 20);
        await tester.tap(find.byKey(const Key('nexa_history_resume')));
        await _live(tester);
        expect(find.text(t.open), findsOneWidget);
        expectReadable(tester, t.open);
        expect(host.client.conversationId, 'conv_a');
        expect(host.voice.state.value.isActive, isTrue);
        clearSnackBars(tester);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await _live(tester, 20);

        final history = host.client.history!;
        final context = tester.element(find.byType(NexaHistoryView).first);
        unawaited(
          showNexaDeletionFlow(
            context,
            history,
            NexaDeletionScope.allConversations,
            deleteLocalMedia: () async => 0,
          ),
        );
        await _live(tester);
        expect(find.text(t.delete), findsOneWidget);
        expect(find.byKey(const Key('nexa_deletion_confirm')), findsNothing);
        expectReadable(tester, t.delete);
        expectClear(
          tester,
          find.byKey(const Key('nexa_deletion_blocked_close')),
        );
        await tester.tap(find.byKey(const Key('nexa_deletion_blocked_close')));
        await _live(tester);
        expect(server.calls, isEmpty);
        expect(host.client.conversationId, 'conv_a');

        // The call's own conversation opens from the history as always.
        await tester.tap(find.text('Talk conv_a'));
        await _live(tester, 20);
        await tester.tap(find.byKey(const Key('nexa_history_resume')));
        await _live(tester, 20);
        expect(find.byType(NexaHistoryView), findsNothing);
        expect(find.text(t.open), findsNothing);
        expect(host.client.conversationId, 'conv_a');
        expect(host.voice.state.value.isActive, isTrue);
        expect(host.provisioner.createAttempts, 1);
        await host.finish(tester);
      });
    }
  }

  testWidgets('no call: the same pages act as before', (tester) async {
    await init(tester);
    await tester.pumpWidget(app(list()));
    await _live(tester);
    await tester.tap(find.byKey(const Key('nexa_list_conv_b')));
    await tester.tap(find.byKey(const Key('nexa_list_new')));
    await _live(tester);
    expect(opened, ['conv_b']);
    expect(started, 1);
    await tester.longPress(find.byKey(const Key('nexa_list_conv_a')));
    await _live(tester);
    expect(find.byKey(const Key('nexa_deletion_blocked')), findsNothing);
    expect(find.byKey(const Key('nexa_deletion_confirm')), findsOneWidget);
    await host.finish(tester);
  });
}
