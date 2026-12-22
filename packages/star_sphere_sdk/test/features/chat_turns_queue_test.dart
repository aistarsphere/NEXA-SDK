// Design page 14: the assistant's turn opens with its head (mark, name,
// time); the user's bubbles share one time + delivery line; a failed
// message offers Resend and Delete; messages written offline wait (dimmed)
// and go out in order when the connection returns.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

ChatMessage msg(String id, MessageRole role, String text, int s) => ChatMessage(
  id: MessageId(id),
  role: role,
  status: role == MessageRole.user
      ? MessageStatus.sent
      : MessageStatus.completed,
  createdAt: DateTime.utc(2026, 1, 1, 0, 0, s),
  text: text,
);

void main() {
  testWidgets('one head per assistant turn; one meta line per user run', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final client = await initMockClient();
    addTearDown(client.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocale.delegates,
        supportedLocales: NexaLocale.supported,
        home: Scaffold(body: client.chatView()),
      ),
    );
    await tester.pumpAndSettle();
    client.conversations.publishPersisted([
      msg('u1', MessageRole.user, 'first', 1),
      msg('u2', MessageRole.user, 'second', 2),
      msg('a1', MessageRole.assistant, 'reply one', 3),
      msg('a2', MessageRole.assistant, 'reply two', 4),
      msg('u3', MessageRole.user, 'third', 5),
    ]);
    await tester.pumpAndSettle();
    // One head for the two assistant messages (one turn).
    expect(find.byKey(const Key('nexa_assistant_head')), findsOneWidget);
    // The user's two first bubbles share one meta line, under the second.
    expect(find.byKey(const Key('nexa_user_meta_u1')), findsNothing);
    expect(find.byKey(const Key('nexa_user_meta_u2')), findsOneWidget);
    expect(find.byKey(const Key('nexa_user_meta_u3')), findsOneWidget);
  });

  testWidgets('an empty user turn (an interaction answer) draws nothing', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final client = await initMockClient();
    addTearDown(client.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocale.delegates,
        supportedLocales: NexaLocale.supported,
        home: Scaffold(body: client.chatView()),
      ),
    );
    await tester.pumpAndSettle();
    client.conversations.publishPersisted([
      msg('a1', MessageRole.assistant, 'which range?', 1),
      msg('u1', MessageRole.user, '', 2),
      msg('a2', MessageRole.assistant, 'thanks', 3),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_user_meta_u1')), findsNothing);
    // One assistant turn: the empty user turn does not split it.
    expect(find.byKey(const Key('nexa_assistant_head')), findsOneWidget);
  });

  test('offline: messages queue and go out in order when back', () async {
    final transport = fastMock();
    final client = await initMockClient(transport: transport);
    addTearDown(client.dispose);
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () => bloc.state.connection == ChatConnection.connected,
      reason: 'connected',
    );
    // The stream drops: the chat reconnects.
    bloc.emit(bloc.state.copyWith(connection: ChatConnection.reconnecting));
    bloc
      ..add(const ChatMessageSent('one'))
      ..add(const ChatMessageSent('two'));
    await waitFor(() => bloc.state.queued.length == 2, reason: 'queued');
    expect(
      bloc.state.conversation.messages.map((m) => m.text),
      containsAllInOrder(['one', 'two']),
    );
    // Back: both go out, in order.
    bloc.emit(bloc.state.copyWith(connection: ChatConnection.connected));
    await waitFor(
      () =>
          bloc.state.queued.isEmpty &&
          bloc.state.conversation.messages
              .where((m) => m.role == MessageRole.user)
              .every((m) => m.status == MessageStatus.sent),
      reason: 'sent',
      timeout: const Duration(seconds: 20),
    );
    final users = [
      for (final m in bloc.state.conversation.messages)
        if (m.role == MessageRole.user) m.text,
    ];
    expect(users, ['one', 'two']);
    await bloc.close();
  });

  test('a failed message can be deleted', () async {
    final client = await initMockClient();
    addTearDown(client.dispose);
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () => bloc.state.connection == ChatConnection.connected,
      reason: 'connected',
    );
    const id = ClientMessageId('c1');
    bloc.emit(
      bloc.state.copyWith(
        conversation: bloc.state.conversation.copyWith(
          messages: [
            ChatMessage(
              id: const MessageId('local:c1'),
              role: MessageRole.user,
              status: MessageStatus.failed,
              createdAt: DateTime.utc(2026),
              text: 'lost',
              clientMessageId: id,
            ),
          ],
        ),
      ),
    );
    bloc.add(const ChatMessageDiscarded(id));
    await waitFor(
      () => bloc.state.conversation.messages.isEmpty,
      reason: 'deleted',
    );
    await bloc.close();
  });
}
