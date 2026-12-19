// An opened conversation shows the messages last loaded on this device at
// once, before its session starts; the server's page then merges into them
// (new messages in time order, edits win, nothing doubled).
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

ChatMessage msg(int n, [String? text]) => ChatMessage(
  id: MessageId('m$n'),
  role: n.isOdd ? MessageRole.user : MessageRole.assistant,
  status: n.isOdd ? MessageStatus.sent : MessageStatus.completed,
  createdAt: DateTime.utc(2026, 1, 1, 0, n),
  text: text ?? 'text $n',
);

void main() {
  late StarSphereClient client;
  tearDown(() => client.dispose());

  test('cached page first, fresh page merged', () async {
    client = await initMockClient();
    final fresh = Completer<ChatHistoryPage>();
    final sessions = client.injector<SessionManager>()
      ..cachedHistory = ((cid) => cid == 'conv_1'
          ? ChatHistoryPage([msg(1), msg(2, 'old reply')], nextBefore: 1)
          : null)
      ..historyLoader = (cid, {beforeSeq}) => fresh.future;
    sessions.coordinator!.open('conv_1');
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () => bloc.state.conversation.messages.isNotEmpty,
      reason: 'cached shown',
    );
    expect(
      [for (final m in bloc.state.conversation.messages) m.text],
      ['text 1', 'old reply'],
    );
    fresh.complete(
      ChatHistoryPage([msg(1), msg(2, 'edited reply'), msg(3), msg(4)]),
    );
    await waitFor(
      () => bloc.state.conversation.messages.length == 4,
      reason: 'merged',
    );
    expect(
      [for (final m in bloc.state.conversation.messages) m.text],
      ['text 1', 'edited reply', 'text 3', 'text 4'],
    );
    await bloc.close();
  });

  test('no cache: the fresh page alone, as before', () async {
    client = await initMockClient();
    final sessions = client.injector<SessionManager>()
      ..cachedHistory = ((_) => null)
      ..historyLoader = (cid, {beforeSeq}) async =>
          ChatHistoryPage([msg(1), msg(2)]);
    sessions.coordinator!.open('conv_1');
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () => bloc.state.conversation.messages.length == 2,
      reason: 'loaded',
    );
    await bloc.close();
  });
}
