// Headless chat and conversation restoration against the local reference
// gateway over real sockets: list the user's conversations, load history,
// attach a new session to an existing conversation (`conversation_id` on
// session create), also from a fresh client (an app restart).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_reference_gateway/nexa_reference_gateway.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';
import 'reference_auth_provider.dart';

void main() {
  late ReferenceGateway gw;

  setUpAll(() => HttpOverrides.global = null);

  setUp(() async {
    gw = await ReferenceGateway.start(
      port: 0,
      options: const GatewayOptions(
        deltaDelay: Duration(milliseconds: 2),
        thinkDelay: Duration(milliseconds: 10),
        keepAliveInterval: Duration(milliseconds: 500),
      ),
    );
  });

  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    await gw.close();
  });

  Future<StarSphereClient> init() => StarSphere.initialize(
    config: testConfig(gateway: gw.uri),
    auth: ReferenceAuthProvider(gw.uri),
  );

  Future<void> replied(StarSphereChat chat, int messages) => waitFor(() {
    final m = chat.state.conversation.messages;
    return m.length >= messages && !m.last.isInProgress;
  }, reason: 'reply');

  test('headless chat: send, stream the reply, close', () async {
    final client = await init();
    final chat = client.createChat();
    await waitFor(() => chat.state.canSend, reason: 'connected');
    expect(chat.state.connection, ChatConnection.connected);
    chat.send('hello headless');
    await replied(chat, 2);
    final m = chat.state.conversation.messages;
    expect(m.first.text, 'hello headless');
    expect(m.last.role, MessageRole.assistant);
    expect(m.last.text, isNotEmpty);
    expect(chat.conversationId, isNotNull);
    await chat.close();
    expect(chat.isClosed, isTrue);
  });

  test('list, history, resume: a new session attaches to the conversation, '
      'also after a restart', () async {
    var client = await init();
    var chat = client.createChat();
    await waitFor(() => chat.state.canSend, reason: 'connected');
    chat.send('remember the blue door');
    await replied(chat, 2);
    final cid = chat.conversationId!;
    await chat.close();
    await client.newConversation();
    expect(client.conversationId, isNull);

    final page = await client.listConversations();
    expect(page.items.map((c) => c.id), contains(cid));
    final history = await client.conversationMessages(cid);
    expect(history.items.first.text, 'remember the blue door');
    expect(history.items.first.fromUser, isTrue);
    expect(history.items.last.fromUser, isFalse);

    // App restart: a fresh client restores the conversation.
    await client.dispose();
    client = await init();
    await client.resumeConversation(cid);
    chat = client.createChat();
    await waitFor(
      () => chat.state.conversation.messages.length >= 2,
      reason: 'earlier messages shown',
    );
    expect(
      chat.state.conversation.messages.first.text,
      'remember the blue door',
    );
    await waitFor(() => chat.state.canSend, reason: 'connected');
    expect(client.currentSession?.conversationId, cid);
    expect(chat.conversationId, cid);
    chat.send('and the red one');
    await replied(chat, 4);
    final after = await client.conversationMessages(cid);
    expect(after.items.where((m) => m.fromUser).map((m) => m.text), [
      'remember the blue door',
      'and the red one',
    ]);
    await chat.close();
  });
}
