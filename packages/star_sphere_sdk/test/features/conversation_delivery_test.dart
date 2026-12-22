// conversation-delivery/v1 and the question of a delivered message, driven
// by the published event and history shapes on the SYNTHETIC platform. A
// result that arrives later is one message, ends its progress, is read once
// on every device, and never depends on the session that started it.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';
import 'support/synthetic_platform.dart';

final _tc = delayedJob['tool_call_id']! as String;
final _finalId = delayedJob['final_message_id']! as String;
final _finalText = delayedJob['final_answer']! as String;

Map<String, Object?> _question() =>
    ((jsonDecode(
                  File(
                    'test/fixtures/interaction_question/alone_single.json',
                  ).readAsStringSync(),
                )
                as Map)['view']!
            as Map)
        .cast<String, Object?>();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SyntheticPlatform platform;

  setUp(() async {
    HttpOverrides.global = null;
    platform = SyntheticPlatform()..delivery = true;
    await platform.start();
    platform
      ..addConversation('cnv_a')
      ..addConversation('cnv_b')
      ..store('cnv_b', 'msg_b0', 'user', 'other chat');
  });
  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    await platform.stop();
  });

  List<ChatMessage> finals(StarSphereChat chat) => [
    for (final m in chat.state.conversation.messages)
      if (m.id.value == _finalId || m.text == _finalText) m,
  ];

  Future<StarSphereChat> openChat(StarSphereClient client, String id) async {
    await client.resumeConversation(id);
    final chat = client.createChat();
    await waitFor(
      () => chat.state.conversation.phase == ConversationPhase.active,
      reason: 'chat $id open: ${chat.state.error}',
    );
    return chat;
  }

  NexaToolCall? call(StarSphereClient c) => c.toolCalls.activity(_tc)?.call;

  Future<StarSphereChat> deferred(StarSphereClient client) async {
    final chat = await openChat(client, 'cnv_a');
    chat.send(delayedJob['question']! as String);
    await waitFor(
      () => platform.matching('/messages').any((r) => r.startsWith('POST')),
    );
    platform.deferJob(client.currentSession!.sessionId.value);
    await waitFor(
      () => call(client)?.pending != null && chat.state.canSend,
      reason: 'pending, and the composer usable',
    );
    return chat;
  }

  int unread(StarSphereClient c, String id) =>
      c.history!.entries
          .firstWhere((e) => e.conversationId == id)
          .unreadCount ??
      0;

  test('open chat: progress in order, then one message that ends it; the '
      'history adds nothing and the message is reported read', () async {
    final client = await syntheticClient(platform);
    final chat = await deferred(client);
    final session = client.currentSession!.sessionId.value;
    expect(call(client)!.pending!.message, 'Reading the file.');
    platform
      ..progress(session, 2, 'Second')
      ..progress(session, 1, 'First');
    await waitFor(() => call(client)!.pending!.seq == 2);
    await settle();
    expect(call(client)!.pending!.message, 'Second', reason: 'stale dropped');

    platform.deliver('cnv_a');
    await waitFor(() => finals(chat).isNotEmpty);
    expect(finals(chat).single.delivered, isTrue);
    expect(call(client)!.status, NexaToolCallStatus.succeeded);
    platform.progress(session, 3, 'late');
    await client.syncConversation('cnv_a');
    await settle();
    expect(finals(chat).single.text, _finalText);
    expect(call(client)!.status.terminal, isTrue);
    expect(chat.state.canSend, isTrue);
    await waitFor(() => platform.unread['cnv_a'] == 0, reason: 'read');
    await chat.close();
  });

  test('the chat stays open while the app is in the background and no event '
      'arrives: back in the app the result is there once, nothing pending, '
      'and it is reported read only then', () async {
    final client = await syntheticClient(platform);
    final chat = await deferred(client);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(s);
    }
    platform.deliver('cnv_a', events: false);
    await settle();
    expect(platform.unread['cnv_a'], 1);
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(s);
    }
    await waitFor(() => finals(chat).isNotEmpty);
    await waitFor(() => call(client)!.status.terminal);
    await waitFor(() => platform.unread['cnv_a'] == 0, reason: 'read');
    await settle(80);
    expect(finals(chat), hasLength(1));
    await chat.close();
  });

  test('a delivered message while another reply is written does not end '
      'that reply', () async {
    final client = await syntheticClient(platform);
    final chat = await deferred(client);
    final session = client.currentSession!.sessionId.value;
    platform.emit(session, 'assistant_message_started', {'message_id': 'm2'});
    await waitFor(
      () => chat.state.conversation.messages.any((m) => m.id.value == 'm2'),
    );
    platform.deliver('cnv_a');
    await waitFor(() => finals(chat).isNotEmpty);
    expect(
      chat.state.conversation.messages
          .firstWhere((m) => m.id.value == 'm2')
          .status,
      MessageStatus.streaming,
    );
    platform.emit(session, 'assistant_message_completed', {
      'message_id': 'm2',
      'finish_reason': 'stop',
      'full_text': 'second reply',
    });
    await waitFor(() => chat.state.canSend);
    await chat.close();
  });

  test('another chat: one unread from the platform, focus stays; the chat '
      'opened again shows it once with its question', () async {
    final client = await syntheticClient(platform);
    final first = await deferred(client);
    await first.close();
    final other = await openChat(client, 'cnv_b');
    await client.history!.refresh();
    platform.deliver('cnv_a', question: _question());
    await waitFor(() => unread(client, 'cnv_a') == 1);
    expect(client.conversationId, 'cnv_b');
    expect(finals(other), isEmpty);
    await other.close();

    final again = await openChat(client, 'cnv_a');
    await waitFor(() => finals(again).isNotEmpty);
    await waitFor(() => client.interactions.openQuestions.length == 1);
    await settle(80);
    expect(finals(again), hasLength(1));
    expect(call(client)!.status.terminal, isTrue);
    await again.close();
  });

  test('the session ends and the app restarts while pending: still pending, '
      'delivered once, the question answered once', () async {
    final sessions = InMemorySessionStore();
    var client = await syntheticClient(platform, sessionStore: sessions);
    final first = await deferred(client);
    platform.endSession(client.currentSession!.sessionId.value);
    await first.close();
    await client.dispose();

    client = await syntheticClient(platform, sessionStore: sessions);
    var chat = await openChat(client, 'cnv_a');
    await waitFor(() => call(client)?.pending != null, reason: 'still owed');
    platform.deliver('cnv_a', question: _question());
    await waitFor(() => client.interactions.openQuestions.length == 1);
    final before = client.interactions.openQuestions.single.id;

    // Reopened before the answer, in a new session: presented again.
    platform.endSession(client.currentSession!.sessionId.value);
    await chat.close();
    chat = await openChat(client, 'cnv_a');
    await waitFor(
      () =>
          client.interactions.openQuestions.length == 1 &&
          client.interactions.openQuestions.single.id != before,
      reason: 'the waiting question is back',
    );
    await settle(80);
    expect(
      [
        for (final e in client.interactions.interactions)
          if (e.view.kind == InteractionKind.question) e.id,
      ],
      hasLength(1),
      reason: 'the closed copy is not a second card',
    );
    final q = client.interactions.openQuestions.single;
    platform.answersAreBusy = true;
    final busy = await client.interactions.submitQuestion(q.id, {
      'q_people': 'p2',
    });
    expect(busy.ok, isFalse);
    expect(client.interactions.interaction(q.id)!.lastValues, {
      'q_people': 'p2',
    });
    platform.answersAreBusy = false;
    final r = await client.interactions.submitQuestion(q.id, {
      'q_people': 'p2',
    });
    expect(r.ok, isTrue);
    await client.syncConversation('cnv_a');
    await settle(80);
    expect(platform.answers, hasLength(1));
    expect(client.interactions.openQuestions, isEmpty);
    expect(finals(chat), hasLength(1));
    await chat.close();
  });

  test('many open chats: a running call is never ended to make room; one '
      'the platform owns by now is', () async {
    final client = await syntheticClient(platform);
    final first = await openChat(client, 'cnv_a');
    final session = client.currentSession!.sessionId.value;
    first.send('x');
    await waitFor(
      () => platform.matching('/messages').any((r) => r.startsWith('POST')),
    );
    platform.acceptJob(session); // runs in the session
    await waitFor(() => call(client) != null);
    await first.close();
    for (var i = 0; i < 6; i++) {
      platform
        ..addConversation('cnv_m$i')
        ..notStoredYet = null;
      final chat = await openChat(client, 'cnv_m$i');
      platform.ask(client.currentSession!.sessionId.value, {
        ..._question(),
        'interaction_id': 'itx_m$i',
        'tool_call_id': 'tc_m$i',
      });
      await waitFor(() => client.interactions.openQuestions.isNotEmpty);
      await chat.close();
    }
    await settle(80);
    expect(platform.openSessions, contains(session));
    expect(platform.calls[_tc]!['status'], 'running');
    expect(platform.openSessions.length, lessThanOrEqualTo(5));
  });

  testWidgets('the chat shows the answer, then its question card, and no '
      'progress line', (tester) async {
    tester.view
      ..physicalSize = const Size(1200, 6000)
      ..devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      final client = await syntheticClient(platform);
      final chat = await deferred(client);
      platform.deliver('cnv_a', question: _question());
      await waitFor(() => client.interactions.openQuestions.length == 1);
      await chat.close();
      await client.resumeConversation('cnv_a');
      await tester.pumpWidget(
        MaterialApp(
          localizationsDelegates: NexaLocale.delegates,
          supportedLocales: NexaLocale.supported,
          home: Scaffold(body: client.chatView()),
        ),
      );
      final card = find.byType(StarSphereQuestionCard);
      final place = find.byKey(Key('nexa_questions_$_finalId'));
      for (var i = 0; i < 150 && place.evaluate().isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pump(const Duration(seconds: 1));
      expect(card, findsOneWidget);
      expect(place, findsOneWidget);
      final text = find.textContaining('0.05', findRichText: true);
      expect(text, findsWidgets);
      expect(
        tester.getTopLeft(card).dy,
        greaterThan(tester.getTopLeft(text.first).dy),
      );
      expect(find.byType(CircularProgressIndicator), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  });

  test(
    'not offered (404): unread is counted on the device as before',
    () async {
      platform
        ..delivery = false
        ..store('cnv_a', 'msg_a0', 'assistant', 'earlier');
      final client = await syntheticClient(platform);
      final chat = await openChat(client, 'cnv_a');
      await chat.close();
      final other = await openChat(client, 'cnv_b');
      await client.history!.refresh();
      platform.store('cnv_a', 'msg_x', 'assistant', 'later');
      await client.syncConversation('cnv_a');
      await client.history!.sync();
      await waitFor(() => unread(client, 'cnv_a') == 1);
      expect(platform.matching('/read'), isEmpty);
      await other.close();
    },
  );
}
