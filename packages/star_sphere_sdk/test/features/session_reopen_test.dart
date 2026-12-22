// Opening the conversation the live chat session already belongs to
// (`resumeConversation(sameId)`: a host that leaves its chat page for a
// conversation list and comes back) keeps that session: no `DELETE`, no
// `POST /sessions`, and what is open in it (a review, a list, a device
// tool) stays answerable. Every other case ends and creates as before.
//
// The mock transport plays the platform (at most 5 open sessions per
// subject, a session lives one hour); a local HTTP server plays the
// interaction and tool-call routes.
import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';
import 'support/interaction_fixture.dart';

const _granted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.cards/1',
};

/// The interaction and tool-call routes of the platform.
final class _Gateway {
  late final HttpServer _server;
  final List<(String, Object?)> requests = [];

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');

  List<Object?> bodies(String method, String pathEnd) => [
    for (final (r, body) in requests)
      if (r.startsWith('$method ') && r.endsWith(pathEnd)) body,
  ];

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) async {
      final text = await utf8.decodeStream(request);
      final body = text.isEmpty ? null : jsonDecode(text);
      final path = request.uri.path;
      requests.add(('${request.method} $path', body));
      final segments = request.uri.pathSegments;
      Object? answer;
      var status = 200;
      if (request.method == 'GET' && path.endsWith('/interactions')) {
        answer = {'interactions': <Object?>[]};
      } else if (request.method == 'POST' && path.endsWith('/answer')) {
        final id = segments[segments.length - 2];
        final action = (body! as Map)['action'];
        answer = {
          ...fxViewJson(
            id,
            kind: action == 'select' ? 'cards' : 'proposal',
            state: action == 'select' ? 'succeeded' : 'approved',
          ),
          'answerable': <String>[],
        };
      } else if (request.method == 'POST' && path.endsWith('/result')) {
        answer = {
          'tool_call_id': segments[segments.length - 2],
          'tool': 'device.unknown.thing',
          'side': 'client',
          'status': 'failed',
        };
      } else {
        status = 404;
        answer = {
          'error': {'code': 'not_found', 'retryable': false},
        };
      }
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json
        ..write(jsonEncode(answer));
      await request.response.close();
    });
  }

  Future<void> stop() => _server.close(force: true);
}

List<ChatMessage> _messages(StarSphereChat chat) =>
    chat.state.conversation.messages;

int _replies(StarSphereChat chat) => _messages(chat)
    .where(
      (m) =>
          m.role == MessageRole.assistant &&
          m.status == MessageStatus.completed,
    )
    .length;

Future<void> _exchange(StarSphereChat chat, String text) async {
  final before = _replies(chat);
  await waitFor(() => chat.state.canSend, reason: 'chat cannot send');
  chat.send(text);
  await waitFor(() => _replies(chat) == before + 1, reason: 'no reply: $text');
}

void main() {
  late MemoryNexaDiagnostics diagnostics;
  late _Gateway gateway;
  late Directory dir;

  setUp(() async {
    dir = Directory.systemTemp.createTempSync('session_reopen');
    HttpOverrides.global = null;
    diagnostics = MemoryNexaDiagnostics();
    gateway = _Gateway();
    await gateway.start();
  });

  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    await gateway.stop();
    dir.deleteSync(recursive: true);
  });

  Future<StarSphereClient> init(
    MockChatTransport mock, {
    StarSphereSessionStore? store,
  }) => StarSphere.initialize(
    config: testConfig(
      gateway: gateway.base,
    ).copyWith(interactions: StarSphereInteractionsConfig.all),
    auth: MockAuthProvider(),
    overrides: NexaOverrides(chatTransport: mock, diagnostics: diagnostics),
    clientTools: NexaClientToolOptions(
      mediaStore: NexaMediaStore(root: Directory('${dir.path}/m')),
    ),
    sessionStore: store,
  );

  List<Map<String, Object?>> records(String name) => [
    for (final r in diagnostics.records)
      if (r.$1 == name) r.$2,
  ];

  test('twenty times: leave the chat page, open the same conversation '
      'again, send: one session, no end request, every message '
      'once', () async {
    final mock = fastMock();
    final store = InMemorySessionStore();
    final client = await init(mock, store: store);
    await client.resumeConversation('conv_a');
    var chat = client.createChat();
    await _exchange(chat, 'message 0');
    final session = client.currentSession!.sessionId;
    await chat.close(); // the page is disposed

    for (var i = 1; i <= 20; i++) {
      await client.resumeConversation('conv_a');
      chat = client.createChat();
      await waitFor(() => chat.state.canSend, reason: 'cycle $i: cannot send');
      expect(mock.createdSessionIds, hasLength(1), reason: 'cycle $i');
      expect(mock.endSessionRequests, isEmpty, reason: 'cycle $i');
      await waitFor(
        () => _messages(chat).length == 2 * i,
        reason: 'cycle $i shows ${_messages(chat).length} messages',
      );
      await _exchange(chat, 'message $i');
      final shown = _messages(chat);
      expect(shown, hasLength(2 * (i + 1)), reason: 'cycle $i');
      expect({for (final m in shown) m.id}, hasLength(shown.length));
      // (The text of an earlier user message comes from the
      // conversation's history, which a mock transport does not have:
      // see "the same conversation opened again" in
      // session_persistence_test.dart.)
      expect(
        [for (final m in shown) m.role],
        [
          for (var n = 0; n <= i; n++) ...[
            MessageRole.user,
            MessageRole.assistant,
          ],
        ],
        reason: 'cycle $i',
      );
      expect(
        shown.where((m) => m.role == MessageRole.assistant),
        everyElement(
          isA<ChatMessage>()
              .having((m) => m.status, 'status', MessageStatus.completed)
              .having((m) => m.text, 'text', isNotEmpty),
        ),
      );
      await chat.close();
    }

    expect(mock.createdSessionIds, [session]);
    expect(mock.endSessionRequests, isEmpty);
    expect(mock.openSessionIds(), [session]);
    expect(mock.sentMessages, hasLength(21));
    expect(client.currentSession!.sessionId, session);
    expect(client.conversationId, 'conv_a');
    // Ids only, so a device run can prove the path.
    final kept = records('session.kept');
    expect(kept, hasLength(20));
    expect(kept.first, {
      'session_id': session.value,
      'reason': 'same_conversation',
    });
    // The stored record still names the kept session.
    expect((await store.read())!.sessionId, session.value);
    expect((await store.read())!.conversationId, 'conv_a');
  });

  test('a review and a list that are open survive opening the same '
      'conversation again and are answered once, with the revision and '
      'payload version that were shown', () async {
    final mock = fastMock()..grantedCapabilityTokens = _granted;
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    var chat = client.createChat();
    await waitFor(() => chat.state.canSend);
    final session = client.currentSession!.sessionId;
    await waitFor(() => client.interactions.sessionId == session.value);
    await settle(100); // the restore of the new session is done

    mock
      ..emitWire(
        session,
        'interaction_presented',
        fxViewJson('itx_R0000001', revision: 2),
      )
      ..emitWire(
        session,
        'interaction_presented',
        fxViewJson('itx_L0000001', kind: 'cards'),
      )
      // A device tool this client did not declare: refused once.
      ..emitWire(session, 'tool_call_requested', {
        'tool_call_id': 'tc_u',
        'tool': 'device.unknown.thing',
        'side': 'client',
        'arguments': <String, Object?>{},
        'status': 'awaiting_client',
      });
    await waitFor(
      () => client.interactions.interactions.length == 2,
      reason: 'the review and the list were not presented',
    );
    await waitFor(
      () => gateway.bodies('POST', '/tool-calls/tc_u/result').length == 1,
      reason: 'the undeclared device tool was not refused',
    );
    final review = client.interactions.interaction('itx_R0000001')!;
    expect(review.view.state, InteractionState.presented);
    final armedAt = review.confirmArmedAt;
    expect(armedAt, isNotNull, reason: 'Confirm is held after presenting');
    final restores = gateway.bodies('GET', '/interactions').length;
    await chat.close(); // the page is disposed

    await client.resumeConversation('conv_a');
    chat = client.createChat();
    await waitFor(() => chat.state.canSend);
    await settle(100); // the session's events were replayed to the new chat

    final after = client.interactions.interaction('itx_R0000001');
    expect(after, isNotNull, reason: 'the review was lost');
    expect(after!.view.state, InteractionState.presented);
    expect(after.view.revision, 2);
    expect(after.view.payloadVersion, 'pv_2');
    expect(after.view.answerable, contains(InteractionAction.approve));
    expect(after.restored, isFalse);
    expect(after.confirmArmedAt, armedAt, reason: 'the hold was restarted');
    final list = client.interactions.interaction('itx_L0000001');
    expect(list, isNotNull, reason: 'the list was lost');
    expect(list!.view.state, InteractionState.presented);
    expect(client.interactions.interactions, hasLength(2));
    expect(client.interactions.sessionId, session.value);
    expect(mock.createdSessionIds, [session]);
    expect(mock.endSessionRequests, isEmpty);
    // Nothing was read again, answered or refused again by the reopen.
    expect(gateway.bodies('GET', '/interactions'), hasLength(restores));
    expect(gateway.bodies('POST', '/answer'), isEmpty);
    expect(gateway.bodies('POST', '/tool-calls/tc_u/result'), hasLength(1));

    // Still held until its own time, then one approve.
    await waitFor(
      () => client.interactions
          .interaction('itx_R0000001')!
          .canAnswer(InteractionAction.approve),
      reason: 'Confirm never became available',
    );
    final approved = await client.interactions.approve('itx_R0000001');
    expect(approved.ok, isTrue, reason: '${approved.code}');
    final chosen = await client.interactions.select(
      'itx_L0000001',
      itemId: 'i1',
      actionId: 'choose',
    );
    expect(chosen.ok, isTrue, reason: '${chosen.code}');
    expect(gateway.bodies('POST', '/answer'), [
      {'action': 'approve', 'revision': 2, 'payload_version': 'pv_2'},
      {
        'action': 'select',
        'revision': 1,
        'item_id': 'i1',
        'action_id': 'choose',
      },
    ]);
    expect(
      gateway.requests.map((r) => r.$1).where((r) => r.endsWith('/answer')),
      everyElement(contains('/sessions/${session.value}/')),
    );
    await chat.close();
  });

  test('the view of the surface is the conversation\'s: what the user '
      'minimised, expanded or closed is the same after leaving the chat '
      'and opening the same conversation again; nothing is answered', () async {
    final mock = fastMock()..grantedCapabilityTokens = _granted;
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    var chat = client.createChat();
    await waitFor(() => chat.state.canSend);
    final session = client.currentSession!.sessionId;
    await waitFor(() => client.interactions.sessionId == session.value);
    await settle(100);
    mock.emitWire(
      session,
      'interaction_presented',
      fxViewJson('itx_L0000001', kind: 'cards'),
    );
    await waitFor(() => client.interactions.interactions.length == 1);
    // What the chat view creates for its surface.
    StarSphereActiveInteractionController view() =>
        StarSphereActiveInteractionController(
          client.interactions,
          keepViewState: true,
        );
    var active = view()..expand();
    expect(active.detent, StarSphereSurfaceDetent.sheet);

    Future<void> leaveAndReturn() async {
      active.dispose();
      await chat.close();
      await client.resumeConversation('conv_a');
      chat = client.createChat();
      await waitFor(() => chat.state.canSend);
      await settle(100);
      active = view();
    }

    await leaveAndReturn();
    expect(client.interactions.sessionId, session.value);
    expect(client.interactions.interactions, hasLength(1));
    expect(active.activeId, 'itx_L0000001');
    expect(active.detent, StarSphereSurfaceDetent.sheet);
    expect(active.minimised, isFalse);

    mock.emitWire(session, 'interaction_presented', fxViewJson('itx_R0000001'));
    await waitFor(() => active.activeId == 'itx_R0000001');
    active.minimise();
    await leaveAndReturn();
    expect(client.interactions.interactions, hasLength(2));
    expect(active.activeId, 'itx_R0000001');
    expect(active.minimised, isTrue);
    final review = client.interactions.interaction('itx_R0000001')!;
    expect(review.view.state, InteractionState.presented);
    expect(review.view.revision, 1);
    expect(gateway.bodies('POST', '/answer'), isEmpty);
    active.dispose();
    await chat.close();
  });

  test(
    'another conversation, with no work open (a list is not work): the '
    'session is ended and one is created; so does newConversation()',
    () async {
      final mock = fastMock()..grantedCapabilityTokens = _granted;
      final client = await init(mock);
      await client.resumeConversation('conv_a');
      var chat = client.createChat();
      await _exchange(chat, 'in a');
      final first = client.currentSession!.sessionId;
      mock.emitWire(
        first,
        'interaction_presented',
        fxViewJson('itx_R0000001', kind: 'cards'),
      );
      await waitFor(() => client.interactions.interactions.isNotEmpty);
      await chat.close();

      await client.resumeConversation('conv_b');
      expect(mock.endSessionRequests, [first]);
      expect(client.currentSession, isNull);
      expect(client.interactions.interactions, isEmpty);
      expect(client.interactions.sessionId, isNull);
      chat = client.createChat();
      await waitFor(() => chat.state.canSend);
      final second = client.currentSession!.sessionId;
      expect(mock.createdSessionIds, [first, second]);
      expect(mock.startedConversationIds, ['conv_a', 'conv_b']);
      expect(_messages(chat), isEmpty);
      await chat.close();

      await client.newConversation();
      expect(mock.endSessionRequests, [first, second]);
      expect(client.currentSession, isNull);
      expect(client.conversationId, isNull);

      // And back to the first one: it has no live session any more.
      await client.resumeConversation('conv_a');
      chat = client.createChat();
      await waitFor(() => chat.state.canSend);
      expect(mock.createdSessionIds, hasLength(3));
      expect(mock.startedConversationIds.last, 'conv_a');
      expect(mock.openSessionIds(), [client.currentSession!.sessionId]);
      expect(records('session.kept'), isEmpty);
      await chat.close();
    },
  );

  test('an expired session is not kept: ended and replaced, as '
      'before', () async {
    var now = DateTime.utc(2026, 12, 1, 9);
    await withClock(Clock(() => now), () async {
      final mock = fastMock();
      final client = await init(mock);
      await client.resumeConversation('conv_a');
      var chat = client.createChat();
      await waitFor(() => chat.state.canSend);
      final first = client.currentSession!.sessionId;
      await chat.close();

      now = now.add(const Duration(minutes: 59));
      await client.resumeConversation('conv_a');
      expect(records('session.kept'), hasLength(1), reason: 'still live');

      now = now.add(const Duration(minutes: 2));
      await client.resumeConversation('conv_a');
      expect(records('session.kept'), hasLength(1));
      expect(client.currentSession, isNull);
      expect(mock.endSessionRequests, [first]);
      chat = client.createChat();
      await waitFor(() => chat.state.canSend);
      expect(mock.createdSessionIds, hasLength(2));
      expect(mock.openSessionIds(), [client.currentSession!.sessionId]);
      await chat.close();
    });
  });

  test('an ended session and a signed-out client are not kept', () async {
    final mock = fastMock();
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    final first = await client.startSession();
    await client.endSession();
    await client.resumeConversation('conv_a');
    expect(records('session.kept'), isEmpty);
    expect(mock.endSessionRequests, [first.sessionId]);
    final second = await client.startSession();
    expect(second.sessionId, isNot(first.sessionId));

    // Signing out (in progress, then done): never kept.
    final signingOut = client.signOut();
    await client.resumeConversation('conv_a');
    await signingOut;
    await client.resumeConversation('conv_a');
    expect(records('session.kept'), isEmpty);
    expect(client.currentSession, isNull);
    expect(mock.endSessionRequests, [first.sessionId, second.sessionId]);
    expect(mock.openSessionIds(), isEmpty);
  });

  test('a conversation found gone still returns early', () async {
    final mock = fastMock();
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    final handle = await client.startSession();
    client.conversations.dropStale('conv_gone');
    await client.resumeConversation('conv_gone');
    expect(client.conversationId, 'conv_a');
    expect(client.currentSession, handle);
    expect(mock.endSessionRequests, isEmpty);
    expect(records('session.kept'), isEmpty);
  });

  test('a session the platform ended while no chat was open: the chat '
      'opened again carries on in a new session', () async {
    final mock = fastMock();
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    var chat = client.createChat();
    await _exchange(chat, 'before');
    final first = client.currentSession!.sessionId;
    await chat.close();
    mock.endFromServer(first, SessionEndReason.error);

    // Nothing told this client: the session still looks live and is kept.
    await client.resumeConversation('conv_a');
    expect(records('session.kept'), hasLength(1));
    chat = client.createChat();
    await waitFor(
      () =>
          client.currentSession != null &&
          client.currentSession!.sessionId != first &&
          chat.state.canSend,
      reason: 'the chat did not carry on in a new session',
    );
    expect(mock.createdSessionIds, hasLength(2));
    expect(mock.startedConversationIds.last, 'conv_a');
    chat.send('after');
    await waitFor(
      () => mock.sentMessages.length == 2,
      reason: 'nothing was sent in the new session',
    );
    expect(mock.openSessionIds(), [client.currentSession!.sessionId]);
    await chat.close();
  });

  test('opened again while the reply is streaming: the reply completes '
      'and is shown once', () async {
    final mock = MockChatTransport(
      tokenDelay: const Duration(milliseconds: 15),
      thinkDelay: Duration.zero,
    );
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    var chat = client.createChat();
    await _exchange(chat, 'tell me something');
    final whole = _messages(chat).last.text;
    expect(whole.split(' ').length, greaterThan(3));

    chat.send('tell me something');
    await waitFor(
      () =>
          _messages(chat).length == 4 &&
          _messages(chat).last.role == MessageRole.assistant &&
          _messages(chat).last.text.isNotEmpty &&
          _messages(chat).last.status != MessageStatus.completed,
      reason: 'the reply never streamed',
    );
    await chat.close(); // mid-reply
    await client.resumeConversation('conv_a');
    chat = client.createChat();
    await waitFor(() => _replies(chat) == 2, reason: 'reply not completed');
    await settle(100);
    final shown = _messages(chat);
    expect(shown, hasLength(4));
    expect({for (final m in shown) m.id}, hasLength(4));
    expect(shown.last.text, whole, reason: 'tokens missing or doubled');
    expect(shown[1].text, whole);
    expect(mock.createdSessionIds, hasLength(1));
    expect(mock.endSessionRequests, isEmpty);
    expect(mock.sentMessages, hasLength(2));
    await chat.close();
  });

  test('opened again while a session start is in flight: one session, '
      'nothing ended', () async {
    final mock = fastMock();
    final client = await init(mock);
    await client.resumeConversation('conv_a');
    final starting = client.startSession();
    await client.resumeConversation('conv_a');
    final chat = client.createChat();
    final handle = await starting;
    await _exchange(chat, 'hello');
    expect(client.currentSession, handle);
    expect(mock.createdSessionIds, [handle.sessionId]);
    expect(mock.startedConversationIds, ['conv_a']);
    expect(mock.endSessionRequests, isEmpty);
    expect(_messages(chat), hasLength(2));
    await chat.close();
  });
}
