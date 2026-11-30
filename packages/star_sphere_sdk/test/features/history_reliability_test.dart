// History controller under races: a refresh during a page load (QA-20),
// sign-out while a request or a cache read is in flight (AUTH-08). Every
// step is driven by completers; nothing waits in real time.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

NexaHistoryEntry row(String id, {int hour = 0}) => NexaHistoryEntry(
  id: 'srv_$id',
  kind: NexaHistoryKind.chat,
  sessionId: id,
  startedAt: DateTime.utc(2026, 1, 1, hour),
  updatedAt: DateTime.utc(2026, 1, 1, hour),
  title: 'Talk $id',
  messageCount: 2,
);

/// Answers each request when the test says so.
final class _HeldApi implements NexaConversationsApi {
  final List<String?> cursors = [];
  final List<Completer<NexaHistoryPage>> lists = [];
  final List<Completer<List<NexaHistoryMessage>>> opens = [];
  final List<Completer<void>> renames = [];

  @override
  bool get canList => true;
  @override
  bool get canOpen => true;
  @override
  bool get canRename => true;

  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) {
    cursors.add(cursor);
    lists.add(Completer());
    return lists.last.future;
  }

  @override
  Future<List<NexaHistoryMessage>> open(String conversationId) {
    opens.add(Completer());
    return opens.last.future;
  }

  @override
  Future<void> rename(String conversationId, String title) {
    renames.add(Completer());
    return renames.last.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => false;
}

/// Records every save; [loadGate] holds the first read back.
final class _RecordingStore implements NexaHistoryStore {
  _RecordingStore({this.stored = const [], this.loadGate});
  List<NexaHistoryEntry> stored;
  final Completer<void>? loadGate;
  final List<List<String>> saves = [];

  @override
  Future<List<NexaHistoryEntry>> load() async {
    final entries = stored;
    await loadGate?.future;
    return entries;
  }

  @override
  Future<void> save(List<NexaHistoryEntry> entries) async {
    saves.add([for (final e in entries) e.sessionId]);
    stored = List.of(entries);
  }
}

/// Lets every pending microtask and zero timer run.
Future<void> pump() => Future<void>.delayed(Duration.zero);

ConversationState chat(List<(String, MessageStatus)> lines) =>
    ConversationState.initial.copyWith(
      messages: [
        for (final (i, (text, status)) in lines.indexed)
          ChatMessage(
            id: MessageId('m$i'),
            role: i.isEven ? MessageRole.user : MessageRole.assistant,
            status: status,
            createdAt: DateTime.utc(2026, 1, 1, 0, i),
            text: text,
          ),
      ],
    );

void main() {
  late _HeldApi api;
  late _RecordingStore store;
  late NexaHistoryController history;

  NexaHistoryController controller({
    _RecordingStore? cache,
    NexaConversationsApi? server,
  }) {
    api = _HeldApi();
    store = cache ?? _RecordingStore();
    return history = NexaHistoryController(
      NexaHistoryOptions(cache: store, server: server ?? api),
    );
  }

  List<String> shown() => [for (final e in history.entries) e.sessionId];

  /// The first page (`a`, more to come under cursor `c1`) is on screen.
  Future<void> firstPage() async {
    final refresh = history.refresh();
    await pump();
    api.lists.single.complete(NexaHistoryPage([row('a')], nextCursor: 'c1'));
    await refresh;
    expect(shown(), ['a']);
  }

  group('QA-20 refresh during a page load', () {
    test('the page asked for before the refresh is dropped and the first '
        'page is loaded after it', () async {
      controller();
      addTearDown(history.dispose);
      await firstPage();
      final more = history.loadMore(); // asks with cursor c1
      await pump();
      expect(api.cursors, [null, 'c1']);
      final refresh = history.refresh();
      await pump();
      expect(shown(), isEmpty);
      expect(history.loading, isTrue, reason: 'the list is being reloaded');
      // The old page arrives after the refresh cleared the list.
      api.lists[1].complete(
        NexaHistoryPage([row('old', hour: 1)], nextCursor: 'c2'),
      );
      await more;
      await pump();
      expect(shown(), isEmpty, reason: 'a page of the old list');
      expect(api.cursors, [null, 'c1', null], reason: 'first page again');
      api.lists[2].complete(NexaHistoryPage([row('b', hour: 2)]));
      await refresh;
      expect(shown(), ['b']);
      expect(history.hasMore, isFalse);
      expect(history.loading, isFalse);
      expect(history.error, isNull);
      expect(
        history.cachedEntries.map((e) => e.sessionId),
        isNot(contains('old')),
      );
    });

    test('a failure of the page asked for before the refresh is not shown '
        'as the error of the new list', () async {
      controller();
      addTearDown(history.dispose);
      await firstPage();
      final more = history.loadMore();
      await pump();
      final refresh = history.refresh();
      await pump();
      api.lists[1].completeError(StateError('old page'));
      await more;
      await pump();
      api.lists[2].complete(NexaHistoryPage([row('b')]));
      await refresh;
      expect(history.error, isNull);
      expect(shown(), ['b']);
    });
  });

  group('AUTH-08 sign-out while history work is in flight', () {
    test(
      'a page that arrives after clearLocal is not kept or written',
      () async {
        controller();
        addTearDown(history.dispose);
        await firstPage();
        final more = history.loadMore();
        await pump();
        await history.clearLocal();
        final writes = store.saves.length;
        api.lists[1].complete(NexaHistoryPage([row('secret')]));
        await more;
        expect(shown(), isEmpty);
        expect(history.cachedEntries, isEmpty);
        expect(store.saves.length, writes, reason: 'no write after sign-out');
        expect(store.stored, isEmpty);
        expect(history.loading, isFalse);
      },
    );

    test('messages opened before clearLocal are not cached after it', () async {
      controller();
      addTearDown(history.dispose);
      await firstPage();
      final open = history.open(history.entries.single);
      await pump();
      await history.clearLocal();
      final writes = store.saves.length;
      api.opens.single.complete([
        NexaHistoryMessage(fromUser: true, text: 'x', at: DateTime.utc(2026)),
      ]);
      expect(await open, hasLength(1));
      expect(history.cachedEntries, isEmpty);
      expect(store.saves.length, writes);
      expect(store.stored, isEmpty);
    });

    test('a rename accepted after clearLocal is not written', () async {
      controller();
      addTearDown(history.dispose);
      await firstPage();
      final rename = history.rename(history.entries.single, 'New');
      await pump();
      await history.clearLocal();
      final writes = store.saves.length;
      api.renames.single.complete();
      await rename;
      expect(store.saves.length, writes);
      expect(history.cachedEntries, isEmpty);
    });

    test('a cache read that ends after clearLocal does not bring the rows '
        'back', () async {
      final gate = Completer<void>();
      controller(
        cache: _RecordingStore(stored: [row('old_user')], loadGate: gate),
        server: const UnavailableConversationsApi(),
      );
      addTearDown(history.dispose);
      final record = history.recordChat(
        chat([('hi', MessageStatus.sent), ('hello', MessageStatus.completed)]),
        conversationId: 'conv_1',
      );
      await pump();
      await history.clearLocal();
      gate.complete();
      await record;
      expect(history.cachedEntries, isEmpty);
      expect(shown(), isEmpty);
      expect(store.stored, isEmpty);
    });

    test('a page that arrives after dispose is dropped quietly', () async {
      controller();
      await firstPage();
      final more = history.loadMore();
      await pump();
      final writes = store.saves.length;
      history.dispose();
      api.lists[1].complete(NexaHistoryPage([row('late')]));
      await more; // must not throw (no notify on a disposed controller)
      expect(store.saves.length, writes);
    });
  });
}
