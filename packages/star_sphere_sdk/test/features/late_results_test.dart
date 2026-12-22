// Late results: work that outlives the foreground turn, the open chat, the
// connection or the app reaches its own conversation, once. Driven by the
// SYNTHETIC delayed job (test/fixtures/delayed_job) on a local platform.
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';
import 'support/interaction_fixture.dart';
import 'support/synthetic_platform.dart';

final _tc = delayedJob['tool_call_id']! as String;
final _finalId = delayedJob['final_message_id']! as String;
final _finalText = delayedJob['final_answer']! as String;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late SyntheticPlatform platform;
  late MemoryNexaDiagnostics diagnostics;

  setUp(() async {
    HttpOverrides.global = null;
    diagnostics = MemoryNexaDiagnostics();
    platform = SyntheticPlatform();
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

  /// Opens cnv_a and sends the message that starts the job.
  Future<StarSphereChat> startJob(StarSphereClient client) async {
    final chat = await openChat(client, 'cnv_a');
    chat.send(delayedJob['question']! as String);
    await waitFor(
      () => platform.matching('/messages').any((r) => r.startsWith('POST')),
    );
    platform.acceptJob(client.currentSession!.sessionId.value);
    await waitFor(
      () => client.toolCalls.runningJobs.isNotEmpty && chat.state.canSend,
      reason: 'job pending and the composer usable',
    );
    return chat;
  }

  NexaToolCallStatus? status(StarSphereClient c) =>
      c.toolCalls.activity(_tc)?.call.status;

  void background() {
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(s);
    }
  }

  void foreground() {
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      WidgetsBinding.instance.handleAppLifecycleStateChanged(s);
    }
  }

  test('open chat: pending clears, one final answer, its text unchanged; '
      'the history merged again adds nothing', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    expect(platform.finishJob(), isTrue);
    await waitFor(() => finals(chat).isNotEmpty, reason: 'final answer');
    expect(client.toolCalls.runningJobs, isEmpty);
    expect(
      await client.syncConversation('cnv_a'),
      StarSphereConversationSync.synced,
    );
    await settle();
    // Arabic, operators, units and the citation, as sent.
    expect(finals(chat).single.text, _finalText);
    await chat.close();
  });

  test('another chat: leaving does not cancel the job, focus stays, and the '
      'original chat shows it unread and then once', () async {
    final client = await syntheticClient(platform);
    final first = await startJob(client);
    final session = client.currentSession!.sessionId.value;
    await first.close();
    final other = await openChat(client, 'cnv_b');
    expect(platform.count('DELETE /v1/sdk/sessions/$session'), 0);
    await client.history!.refresh();
    await settle();

    expect(platform.finishJob(), isTrue, reason: 'the job was not cancelled');
    expect(
      await client.syncConversation('cnv_a'),
      StarSphereConversationSync.synced,
    );
    await client.history!.sync();
    expect(client.conversationId, 'cnv_b');
    expect(finals(other), isEmpty);
    int? unread(String id) => client.history!.entries
        .firstWhere((e) => e.conversationId == id)
        .unreadCount;
    expect(unread('cnv_a'), 1);
    expect(unread('cnv_b') ?? 0, 0);
    expect(client.chatCache.lastMessage('cnv_a')!.text, _finalText);
    await other.close();

    final again = await openChat(client, 'cnv_a');
    // The session left running is continued, not replaced.
    expect(client.currentSession!.sessionId.value, session);
    await waitFor(() => finals(again).isNotEmpty);
    await settle(80);
    expect(finals(again), hasLength(1));
    await waitFor(() => status(client) == NexaToolCallStatus.succeeded);
    expect(unread('cnv_a') ?? 0, 0);
    await again.close();
  });

  for (final restart in [false, true]) {
    test('a slow answer dated by its start marks its row unread on resume'
        '${restart ? ', also after a restart' : ''}', () async {
      final dir = Directory.systemTemp.createTempSync('slow_unread');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<StarSphereClient> launch() => syntheticClient(
        platform,
        sessionStore: JsonFileSessionStore.forAccount(
          dir,
          applicationId: 'app_test',
          accountKey: 'user_1',
        ),
        chatCache: StarSphereChatCache.forAccount(dir, 'user_1'),
      );
      platform.conversations['cnv_b']!.clear();
      var client = await launch();
      final chat = await openChat(client, 'cnv_a');
      final session = client.currentSession!.sessionId.value;
      chat.send('slow');
      await waitFor(
        () => platform.count('POST /v1/sdk/sessions/$session/messages') == 1,
      );
      platform.startSlowTurn(session);
      await waitFor(() => chat.state.conversation.isAssistantResponding);
      await chat.close();
      if (restart) {
        await client.chatCache.flush();
        await client.dispose();
        client = await launch();
      } else {
        await (await openChat(client, 'cnv_b')).close();
      }
      await client.history!.refresh();
      await settle(60);
      expect(client.chatCache.unreadOf('cnv_a'), 0);

      background();
      platform.finishJob();
      foreground();
      await waitFor(
        () => client.chatCache.unreadOf('cnv_a') == 1,
        reason: 'unread',
      );
      expect(client.chatCache.lastMessage('cnv_a')!.text, _finalText);
      final again = await openChat(client, 'cnv_a');
      await waitFor(() => client.chatCache.unreadOf('cnv_a') == 0);
      await settle(60);
      expect(finals(again), hasLength(1));
      await again.close();
    });
  }

  test('an answer seen on screen is the last line of its row, also when the '
      'server stores it later', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    platform
      ..notStoredYet = _finalId
      ..finishJob();
    await waitFor(() => finals(chat).isNotEmpty);
    await chat.close();
    await client.resumeConversation('cnv_b');
    expect(client.chatCache.lastMessage('cnv_a')!.text, _finalText);
    await client.syncConversation('cnv_a');
    expect(client.chatCache.lastMessage('cnv_a')!.text, _finalText);
    expect(client.chatCache.unreadOf('cnv_a'), 0);
    platform.notStoredYet = null;
    await client.syncConversation('cnv_a');
    expect(
      client.chatCache.get('cnv_a')!.items.where((m) => m.id == _finalId),
      hasLength(1),
    );
  });

  test('an unseen answer the server stores late is still found and '
      'counted', () async {
    final client = await syntheticClient(platform);
    await (await startJob(client)).close();
    final other = await openChat(client, 'cnv_b');
    await client.history!.refresh();
    await settle();
    platform
      ..notStoredYet = _finalId
      ..finishJob();
    await client.history!.sync();
    await settle(60);
    expect(client.chatCache.unreadOf('cnv_a'), 0);
    platform.notStoredYet = null;
    await client.history!.sync();
    await waitFor(() => client.chatCache.unreadOf('cnv_a') == 1);
    expect(client.chatCache.lastMessage('cnv_a')!.text, _finalText);
    await other.close();
  });

  for (final restart in [false, true]) {
    test('a slow turn left open${restart ? ' and the app restarted' : ''}: '
        'the chat shows it in progress on return, twice, and then the answer '
        'once', () async {
      final dir = Directory.systemTemp.createTempSync('slow_turn');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<StarSphereClient> launch() => syntheticClient(
        platform,
        sessionStore: JsonFileSessionStore.forAccount(
          dir,
          applicationId: 'app_test',
          accountKey: 'user_1',
        ),
      );
      var client = await launch();
      var chat = await openChat(client, 'cnv_a');
      final session = client.currentSession!.sessionId.value;
      chat.send('slow');
      await waitFor(
        () => platform.count('POST /v1/sdk/sessions/$session/messages') == 1,
      );
      platform.startSlowTurn(session);
      await waitFor(
        () =>
            chat.state.conversation.isAssistantResponding &&
            status(client) == NexaToolCallStatus.running,
      );
      // Left and opened again twice: it is still pending each time.
      for (var i = 0; i < 2; i++) {
        await chat.close();
        if (restart) {
          await client.dispose();
          client = await launch();
        }
        await (await openChat(client, 'cnv_b')).close();
        chat = await openChat(client, 'cnv_a');
        expect(client.currentSession!.sessionId.value, session);
        await waitFor(
          () =>
              chat.state.conversation.isAssistantResponding &&
              status(client) == NexaToolCallStatus.running,
          reason: 'pending shown on return ${i + 1}',
        );
        expect(chat.state.conversation.messages, hasLength(2));
      }
      expect(platform.finishJob(), isTrue, reason: 'not cancelled');
      await waitFor(
        () => finals(chat).any((m) => m.status == MessageStatus.completed),
      );
      await settle(80);
      expect(finals(chat).single.text, _finalText);
      expect(chat.state.conversation.isAssistantResponding, isFalse);
      expect(status(client), NexaToolCallStatus.succeeded);
      await chat.close();
    });
  }

  test('a job without open work ends its session as before', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    platform.finishJob();
    await waitFor(() => finals(chat).isNotEmpty);
    final session = client.currentSession!.sessionId.value;
    await chat.close();
    await client.resumeConversation('cnv_b');
    expect(platform.count('DELETE /v1/sdk/sessions/$session'), 1);
  });

  for (final restart in [false, true]) {
    test('a question left open is answered once after another '
        'chat${restart ? ' and a restart' : ''}, on its own session', () async {
      final dir = Directory.systemTemp.createTempSync('question');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<StarSphereClient> launch() => syntheticClient(
        platform,
        sessionStore: JsonFileSessionStore.forAccount(
          dir,
          applicationId: 'app_test',
          accountKey: 'user_1',
        ),
      );
      var client = await launch();
      final chat = await openChat(client, 'cnv_a');
      final session = client.currentSession!.sessionId.value;
      platform.ask(session, fxViewJson('itx_Q0000001'));
      await waitFor(() => client.interactions.interactions.isNotEmpty);
      await chat.close();
      if (restart) {
        await client.dispose();
        client = await launch();
      }
      await (await openChat(client, 'cnv_b')).close();
      expect(client.interactions.interactions, isEmpty);

      final again = await openChat(client, 'cnv_a');
      await waitFor(() => client.interactions.interactions.isNotEmpty);
      final card = client.interactions.interactions.single;
      expect(card.view.state, InteractionState.presented);
      expect(card.closedLocally, isFalse);
      // After the short hold of a card that just appeared.
      await waitFor(
        () => client.interactions.interactions.single.canAnswer(
          InteractionAction.approve,
        ),
        reason: 'answerable',
      );
      final result = await client.interactions.approve('itx_Q0000001');
      expect(result.status, StarSphereAnswerStatus.accepted);
      expect(platform.answers, hasLength(1));
      expect(
        platform.matching('/answer').single,
        contains('/sessions/$session/'),
      );
      await again.close();
    });
  }

  for (final how in ['fails', 'expires with its session']) {
    test('a job that $how while the user is away: nothing stays pending and '
        'the composer works', () async {
      final client = await syntheticClient(platform);
      final chat = await openChat(client, 'cnv_a');
      final session = client.currentSession!.sessionId.value;
      chat.send('slow');
      await waitFor(
        () => platform.count('POST /v1/sdk/sessions/$session/messages') == 1,
      );
      platform.startSlowTurn(session);
      await waitFor(() => chat.state.conversation.isAssistantResponding);
      await chat.close();
      await (await openChat(client, 'cnv_b')).close();
      how == 'fails'
          ? platform.failSlowTurn(session)
          : platform.endSession(session);
      final again = await openChat(client, 'cnv_a');
      await waitFor(
        () => status(client)?.terminal ?? false,
        reason: 'the call ended',
      );
      await waitFor(
        () => !again.state.conversation.isAssistantResponding,
        reason: 'no reply in progress',
      );
      await waitFor(() => again.state.canSend, reason: 'composer');
      expect(status(client), isNot(NexaToolCallStatus.succeeded));
      await again.close();
    });
  }

  for (final (name, via) in [
    ('the same chat', 'cnv_a'),
    ('another chat first', 'cnv_b'),
  ]) {
    test('app closed while pending, reopened on $name: the job survives and '
        'its answer shows once', () async {
      final dir = Directory.systemTemp.createTempSync('late_results');
      addTearDown(() => dir.deleteSync(recursive: true));
      Future<StarSphereClient> launch() => syntheticClient(
        platform,
        sessionStore: JsonFileSessionStore.forAccount(
          dir,
          applicationId: 'app_test',
          accountKey: 'user_1',
        ),
        chatCache: StarSphereChatCache.forAccount(dir, 'user_1'),
        diagnostics: diagnostics,
      );
      var client = await launch();
      final chat = await startJob(client);
      final session = client.currentSession!.sessionId.value;
      await chat.close();
      await client.dispose();
      expect(platform.openSessions, [session]);

      client = await launch();
      if (via != 'cnv_a') await (await openChat(client, via)).close();
      expect(platform.finishJob(), isTrue, reason: 'not cancelled');
      final again = await openChat(client, 'cnv_a');
      expect(client.currentSession!.sessionId.value, session);
      await waitFor(() => finals(again).isNotEmpty);
      await settle(80);
      expect(finals(again), hasLength(1));
      expect(client.toolCalls.runningJobs, isEmpty);
      await again.close();
    });
  }

  test('no push, the result is in no event of the session: the app coming '
      'back brings it', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    background();
    platform.finishJob(events: false);
    await settle(60);
    expect(finals(chat), isEmpty);
    foreground();
    await waitFor(() => finals(chat).isNotEmpty, reason: 'synced on resume');
    expect(finals(chat), hasLength(1));
    // The stored call was read again: the row is not pending any more.
    await waitFor(() => client.toolCalls.runningJobs.isEmpty);
    await chat.close();
  });

  test('the session expires while the chat is open: a new one continues the '
      'conversation and the stored answer appears', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    final session = client.currentSession!.sessionId.value;
    platform.finishJob(events: false);
    platform.endSession(session);
    await waitFor(() => finals(chat).isNotEmpty, reason: 'after renewal');
    expect(finals(chat), hasLength(1));
    expect(client.currentSession!.sessionId.value, isNot(session));
    await chat.close();
  });

  test('an outage: what was added meanwhile appears after it', () async {
    final client = await syntheticClient(platform);
    final chat = await startJob(client);
    platform.offline = true;
    await waitFor(
      () => chat.state.connection == ChatConnection.reconnecting,
      reason: 'offline',
    );
    platform.finishJob(events: false);
    await waitFor(() => chat.state.reconnectAttempt > 1);
    platform.offline = false;
    await waitFor(() => finals(chat).isNotEmpty, reason: 'after the outage');
    expect(finals(chat), hasLength(1));
    await chat.close();
  });

  test('the end first, then older pending events, a duplicate and late '
      'progress: the end stays', () async {
    final client = await syntheticClient(platform);
    final chat = await openChat(client, 'cnv_a');
    final session = client.currentSession!.sessionId.value;
    Map<String, Object?> call(String status) => {
      'tool_call_id': _tc,
      'tool': delayedJob['tool'],
      'side': 'server',
      'arguments': <String, Object?>{},
      'status': status,
      'approval_required': false,
      'asynchronous': true,
    };
    platform
      ..emit(session, 'tool_call_completed', call('succeeded'))
      ..emit(session, 'tool_call_requested', call('running'))
      ..emit(session, 'tool_call_progress', {
        'tool_call_id': _tc,
        'tool': delayedJob['tool'],
        'state': 'running',
        'waited_s': 40,
      })
      ..emit(session, 'tool_call_completed', call('succeeded'));
    await waitFor(() => status(client) != null);
    await settle(80);
    expect(status(client), NexaToolCallStatus.succeeded);
    expect(client.toolCalls.activity(_tc)!.progress, isNull);
    expect(client.toolCalls.runningJobs, isEmpty);
    await chat.close();
  });

  test(
    'an older payload without asynchronous or progress still works',
    () async {
      final client = await syntheticClient(platform);
      final chat = await openChat(client, 'cnv_a');
      platform.emit(
        client.currentSession!.sessionId.value,
        'tool_call_requested',
        {
          'tool_call_id': 'tc_old',
          'tool': 'old.tool',
          'status': 'running',
          'some_new_field': {'x': 1},
        },
      );
      platform.emit(
        client.currentSession!.sessionId.value,
        'an_event_added_later',
        {'y': 2},
      );
      await waitFor(() => client.toolCalls.activity('tc_old') != null);
      expect(chat.state.canSend, isTrue);
      await chat.close();
    },
  );

  test('a ready text appended by a backend with no session and no user turn '
      'reaches the right conversation', () async {
    final client = await syntheticClient(platform);
    final chat = await openChat(client, 'cnv_b');
    await client.history!.refresh();
    await settle();
    platform.store('cnv_b', 'msg_ready', 'assistant', 'ready text');
    await client.syncConversation('cnv_b');
    await waitFor(
      () => chat.state.conversation.messages.any(
        (m) => m.id.value == 'msg_ready',
      ),
    );
    await client.syncConversation('cnv_b');
    await settle();
    expect(
      chat.state.conversation.messages.where((m) => m.text == 'ready text'),
      hasLength(1),
    );
    expect(chat.state.conversation.messages, hasLength(2));
    await chat.close();
  });

  test('a deleted chat, or one of another account, is reported gone, not '
      'recreated, and leaves nothing on the device', () async {
    final client = await syntheticClient(platform);
    final chat = await openChat(client, 'cnv_b');
    await client.syncConversation('cnv_a');
    platform.store('cnv_a', 'msg_x', 'assistant', 'x');
    await client.syncConversation('cnv_a');
    expect(client.chatCache.get('cnv_a'), isNotNull);
    platform.conversations.remove('cnv_a');
    expect(
      await client.syncConversation('cnv_a'),
      StarSphereConversationSync.gone,
    );
    await settle();
    expect(client.chatCache.get('cnv_a'), isNull);
    expect(client.conversationId, 'cnv_b');
    expect(platform.count('POST /v1/sdk/conversations'), 0);
    await chat.close();
  });

  test('sign-out ends the sessions left running and drops a sync in '
      'flight', () async {
    final client = await syntheticClient(platform);
    await (await startJob(client)).close();
    final session = client.currentSession!.sessionId.value;
    await (await openChat(client, 'cnv_b')).close();
    final sync = client.syncConversation('cnv_a');
    await client.signOut();
    expect(platform.count('DELETE /v1/sdk/sessions/$session'), 1);
    expect(platform.openSessions, isEmpty);
    await sync;
    expect(client.chatCache.get('cnv_a'), isNull);
    expect(client.chatCache.unreadOf('cnv_a'), 0);
    expect(
      await client.syncConversation('cnv_a'),
      StarSphereConversationSync.unavailable,
    );
  });

  test('many chats left with open work never lock the user out of the '
      'platform limit', () async {
    final client = await syntheticClient(platform);
    for (var i = 0; i < 8; i++) {
      platform.addConversation('cnv_m$i');
      final chat = await openChat(client, 'cnv_m$i');
      platform.ask(
        client.currentSession!.sessionId.value,
        fxViewJson('itx_M000000$i'),
      );
      await waitFor(() => client.interactions.interactions.isNotEmpty);
      await chat.close();
    }
    await settle();
    // A review waiting for the user ends only when the room is needed.
    expect(platform.openSessions.length, lessThanOrEqualTo(5));
  });

  group('unread marks', () {
    final t0 = DateTime.utc(2026, 12, 1, 9);
    StarSphereMessage m(String id, String role, int min, {String text = 'x'}) =>
        StarSphereMessage(
          id: id,
          role: role,
          text: text,
          createdAt: t0.add(Duration(minutes: min)),
        );

    test('a new device marks nothing unread; later answers count, up to the '
        "user's own last message", () {
      final c = StarSphereChatCache.memory();
      expect(c.needsCount('c', t0), isFalse);
      expect(c.unreadOf('c'), 0);
      c
        ..put(
          'c',
          StarSphereMessagePage([
            m('1', 'assistant', -5),
            m('2', 'assistant', 1),
            m('3', 'assistant', 2),
            m('4', 'assistant', 3, text: ''),
          ]),
        )
        ..count('c');
      expect(c.unreadOf('c'), 2);
      c
        ..put(
          'c',
          StarSphereMessagePage([
            m('3', 'assistant', 2),
            m('5', 'user', 4),
            m('6', 'assistant', 5),
          ]),
        )
        ..count('c');
      expect(c.unreadOf('c'), 1);
      expect(c.markSeen('c', '6', t0.add(const Duration(minutes: 4))), isTrue);
      // The stored time of the same message is later than its event's.
      final stored = t0.add(const Duration(minutes: 5, seconds: 1));
      c.count('c', activity: stored);
      expect(c.unreadOf('c'), 0);
      expect(c.needsCount('c', stored), isFalse);
    });

    test('kept in the account file and removed with it', () async {
      final dir = Directory.systemTemp.createTempSync('marks');
      addTearDown(() => dir.deleteSync(recursive: true));
      final c = StarSphereChatCache.forAccount(dir, 'u')
        ..needsCount('c', t0)
        ..put('c', StarSphereMessagePage([m('1', 'assistant', 1)]))
        ..count('c');
      await c.flush();
      final again = StarSphereChatCache.forAccount(dir, 'u');
      await again.load();
      expect(again.unreadOf('c'), 1);
      expect(again.get('_read'), isNull);
      await again.clear();
      expect(again.unreadOf('c'), 0);
      expect(dir.listSync(), isEmpty);
    });
  });
}
