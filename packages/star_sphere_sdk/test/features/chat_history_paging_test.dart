// Plan B-03: a resumed conversation shows its newest page and pages to
// older messages (before_seq) on demand, without duplicates.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

ChatMessage msg(int n) => ChatMessage(
  id: MessageId('m$n'),
  role: n.isOdd ? MessageRole.user : MessageRole.assistant,
  status: n.isOdd ? MessageStatus.sent : MessageStatus.completed,
  createdAt: DateTime.utc(2026, 1, 1, 0, n),
  text: 'text $n',
);

void main() {
  late StarSphereClient client;
  late List<int?> loads;
  late bool failNext;

  /// When set, the page before sequence 3 waits for it (QA-03).
  Completer<ChatHistoryPage>? heldPage;

  setUp(() {
    loads = [];
    failNext = false;
    heldPage = null;
  });

  tearDown(() => client.dispose());

  Future<ChatBloc> resumed({bool firstFails = false}) async {
    client = await initMockClient();
    failNext = firstFails;
    final sessions = client.injector<SessionManager>()
      ..historyLoader = (cid, {beforeSeq}) async {
        loads.add(beforeSeq);
        if (failNext) {
          failNext = false;
          throw const NetworkException(NexaErrorCode.networkUnreachable, 'x');
        }
        final held = heldPage;
        if (beforeSeq == 3 && held != null) return held.future;
        return switch (beforeSeq) {
          null => ChatHistoryPage([msg(3), msg(4)], nextBefore: 3),
          3 => ChatHistoryPage([msg(2), msg(3)], nextBefore: 2),
          2 => ChatHistoryPage([msg(1)]),
          _ => const ChatHistoryPage([]),
        };
      };
    sessions.coordinator!.open('conv_1');
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    if (firstFails) {
      await waitFor(
        () =>
            loads.length == 1 &&
            bloc.state.connection == ChatConnection.connected,
        reason: 'first page asked',
      );
      await settle();
      return bloc;
    }
    await waitFor(() => bloc.state.olderBefore != null, reason: 'resumed');
    return bloc;
  }

  List<String> ids(ChatBloc b) => [
    for (final m in b.state.conversation.messages) m.id.value,
  ];

  test('resume shows the newest page and remembers the cursor', () async {
    final bloc = await resumed();
    expect(ids(bloc), ['m3', 'm4']);
    expect(bloc.state.olderBefore, 3);
    expect(loads, [null]);
    await bloc.close();
  });

  test(
    'older pages are prepended once, in order, without duplicates',
    () async {
      final bloc = await resumed();
      bloc.add(const ChatOlderRequested());
      await waitFor(() => bloc.state.olderBefore == 2, reason: 'second page');
      expect(ids(bloc), ['m2', 'm3', 'm4']); // m3 was in both pages
      bloc.add(const ChatOlderRequested());
      await waitFor(() => bloc.state.olderBefore == null, reason: 'start');
      expect(ids(bloc), ['m1', 'm2', 'm3', 'm4']);
      expect(loads, [null, 3, 2]);
      expect(bloc.state.loadingOlder, isFalse);
      await bloc.close();
    },
  );

  test('at the start of the conversation nothing more is loaded', () async {
    final bloc = await resumed();
    bloc
      ..add(const ChatOlderRequested())
      ..add(const ChatOlderRequested())
      ..add(const ChatOlderRequested())
      ..add(const ChatOlderRequested());
    await waitFor(() => bloc.state.olderBefore == null);
    await Future<void>.delayed(const Duration(milliseconds: 50));
    expect(loads, [null, 3, 2]);
    await bloc.close();
  });

  test('a failed page keeps the cursor and can be retried', () async {
    final bloc = await resumed();
    failNext = true;
    bloc.add(const ChatOlderRequested());
    await waitFor(() => loads.length == 2, reason: 'attempt');
    await waitFor(() => !bloc.state.loadingOlder);
    expect(bloc.state.olderBefore, 3);
    expect(ids(bloc), ['m3', 'm4']);
    bloc.add(const ChatOlderRequested());
    await waitFor(() => bloc.state.olderBefore == 2, reason: 'retry');
    await bloc.close();
  });

  // QA-09: the first page of a resumed conversation failed.
  test('a failed first page can be retried with "load older"', () async {
    final bloc = await resumed(firstFails: true);
    expect(ids(bloc), isEmpty);
    expect(
      client.injector<SessionManager>().resumePending,
      isTrue,
      reason: 'the earlier messages were not shown yet',
    );
    expect(bloc.state.olderBefore, isNotNull, reason: 'retry is offered');
    expect(bloc.state.loadingOlder, isFalse);
    bloc.add(const ChatOlderRequested());
    await waitFor(() => bloc.state.olderBefore == 3, reason: 'first page');
    expect(loads, [null, null], reason: 'the first page again, no cursor');
    expect(ids(bloc), ['m3', 'm4']);
    expect(client.injector<SessionManager>().resumePending, isFalse);
    // Paging goes on from there.
    bloc.add(const ChatOlderRequested());
    await waitFor(() => bloc.state.olderBefore == 2, reason: 'second page');
    expect(loads, [null, null, 3]);
    await bloc.close();
  });

  test('a first page that fails twice keeps the retry', () async {
    final bloc = await resumed(firstFails: true);
    failNext = true;
    bloc.add(const ChatOlderRequested());
    await waitFor(() => loads.length == 2, reason: 'second attempt');
    await waitFor(() => !bloc.state.loadingOlder);
    expect(ids(bloc), isEmpty);
    expect(bloc.state.olderBefore, isNotNull);
    bloc.add(const ChatOlderRequested());
    await waitFor(() => bloc.state.olderBefore == 3, reason: 'third attempt');
    expect(loads, [null, null, null]);
    expect(ids(bloc), ['m3', 'm4']);
    await bloc.close();
  });

  test('a failed first page of a conversation the user left is not '
      'retried', () async {
    final bloc = await resumed(firstFails: true);
    client.injector<SessionManager>().coordinator!.startNew();
    bloc.add(const ChatOlderRequested());
    await settle();
    expect(loads, [null], reason: 'the retry cursor is never sent');
    expect(bloc.state.olderBefore, isNull);
    await bloc.close();
  });

  // QA-03: the older-page request does not hold the chat's event queue.
  group('an older page that does not answer', () {
    bool replied(ChatBloc b) => b.state.conversation.messages.any(
      (m) =>
          m.role == MessageRole.assistant &&
          m.status == MessageStatus.completed &&
          !const {'m1', 'm2', 'm3', 'm4'}.contains(m.id.value),
    );

    test('does not delay a message and its streamed reply', () async {
      final bloc = await resumed();
      heldPage = Completer();
      bloc.add(const ChatOlderRequested());
      await waitFor(() => bloc.state.loadingOlder, reason: 'page asked');
      bloc.add(const ChatMessageSent('hi'));
      await waitFor(() => replied(bloc), reason: 'reply while the page waits');
      expect(bloc.state.loadingOlder, isTrue);
      expect(loads, [null, 3]);
      // The page still lands in front, once.
      heldPage!.complete(ChatHistoryPage([msg(2), msg(3)], nextBefore: 2));
      await waitFor(() => bloc.state.olderBefore == 2, reason: 'page applied');
      expect(bloc.state.loadingOlder, isFalse);
      expect(ids(bloc).take(3), ['m2', 'm3', 'm4']);
      expect(ids(bloc).where((id) => id == 'm3'), hasLength(1));
      await bloc.close();
    });

    test('is asked for once while it waits; requests made meanwhile run '
        'after it, in order', () async {
      final bloc = await resumed();
      heldPage = Completer();
      bloc
        ..add(const ChatOlderRequested())
        ..add(const ChatOlderRequested())
        ..add(const ChatOlderRequested());
      await waitFor(() => bloc.state.loadingOlder);
      await settle();
      expect(loads, [null, 3]);
      heldPage!.complete(ChatHistoryPage([msg(2), msg(3)], nextBefore: 2));
      await waitFor(() => bloc.state.olderBefore == null, reason: 'start');
      expect(loads, [null, 3, 2]);
      expect(ids(bloc), ['m1', 'm2', 'm3', 'm4']);
      expect(bloc.state.loadingOlder, isFalse);
      await bloc.close();
    });

    test('is dropped when it answers after sign-out', () async {
      final bloc = await resumed();
      heldPage = Completer();
      bloc.add(const ChatOlderRequested());
      await waitFor(() => bloc.state.loadingOlder, reason: 'page asked');
      bloc.add(const ChatSignedOut());
      await waitFor(
        () => bloc.state.connection == ChatConnection.disconnected,
        reason: 'signed out while the page waits',
      );
      heldPage!.complete(ChatHistoryPage([msg(2), msg(3)], nextBefore: 2));
      await settle();
      expect(ids(bloc), isEmpty, reason: 'nothing of the old user');
      expect(bloc.state.olderBefore, isNull);
      expect(bloc.state.loadingOlder, isFalse);
      await bloc.close();
    });

    test('can be closed over', () async {
      final bloc = await resumed();
      heldPage = Completer();
      bloc.add(const ChatOlderRequested());
      await waitFor(() => bloc.state.loadingOlder, reason: 'page asked');
      await bloc.close();
      heldPage!.complete(const ChatHistoryPage([]));
      await settle();
    });
  });

  test('without a resumed conversation nothing is requested', () async {
    client = await initMockClient();
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () => bloc.state.connection == ChatConnection.connected,
      reason: 'connected',
    );
    bloc.add(const ChatOlderRequested());
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(loads, isEmpty);
    expect(bloc.state.olderBefore, isNull);
    await bloc.close();
  });
}
