// History controller under races: a refresh during a page load (QA-20),
// sign-out while a request or a cache read is in flight (AUTH-08), and the
// cache writes of a streamed reply (QA-02). Every step is driven by
// completers; nothing waits in real time.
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

  /// When set, each save waits for the test to complete its gate.
  bool holdSaves = false;
  final List<Completer<void>> saveGates = [];
  int _active = 0;

  /// The most saves that ran at the same time.
  int maxActive = 0;

  /// Saves to fail (by position, from 0).
  final Set<int> failing = {};

  @override
  Future<void> save(List<NexaHistoryEntry> entries) async {
    final index = saves.length;
    saves.add([for (final e in entries) e.sessionId]);
    final snapshot = List.of(entries);
    _active++;
    if (_active > maxActive) maxActive = _active;
    try {
      if (holdSaves) {
        saveGates.add(Completer());
        await saveGates.last.future;
      }
      if (failing.contains(index)) throw StateError('disk');
      stored = snapshot;
    } finally {
      _active--;
    }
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

  group('QA-02 cache writes', () {
    const sent = MessageStatus.sent;
    const done = MessageStatus.completed;
    const streaming = MessageStatus.streaming;

    NexaHistoryController local({int maxCachedMessages = 100}) {
      store = _RecordingStore();
      history = NexaHistoryController(
        NexaHistoryOptions(cache: store, maxCachedMessages: maxCachedMessages),
      );
      addTearDown(history.dispose);
      return history;
    }

    Future<void> record(List<(String, MessageStatus)> lines, {String? id}) =>
        history.recordChat(chat(lines), conversationId: id ?? 'conv_1');

    test('a streamed reply is written when it completes, not on each '
        'delta', () async {
      local();
      var notified = 0;
      history.addListener(() => notified++);
      await record([('hi', MessageStatus.pending)]);
      await record([('hi', sent)]);
      await record([('hi', sent), ('He', streaming)]);
      await record([('hi', sent), ('Hello', streaming)]);
      await record([('hi', sent), ('Hello there', streaming)]);
      expect(store.saves, hasLength(1), reason: 'the user message, once');
      expect(notified, 1);
      await record([('hi', sent), ('Hello there', done)]);
      expect(store.saves, hasLength(2));
      expect(notified, 2);
      expect(history.cachedEntries.single.messages.map((m) => m.text), [
        'hi',
        'Hello there',
      ]);
      // The same conversation again (e.g. a rebuild): nothing to write.
      await record([('hi', sent), ('Hello there', done)]);
      expect(store.saves, hasLength(2));
    });

    test('a conversation longer than the cache bound still compares as '
        'unchanged', () async {
      local(maxCachedMessages: 2);
      final lines = [('1', sent), ('2', done), ('3', sent), ('4', done)];
      await record(lines);
      await record(lines);
      expect(store.saves, hasLength(1));
      expect(history.cachedEntries.single.messages.map((m) => m.text), [
        '3',
        '4',
      ]);
      await record([...lines, ('5', sent)]);
      expect(store.saves, hasLength(2));
    });

    test('writes run one at a time, in the order asked', () async {
      local();
      store.holdSaves = true;
      final a = record([('a', sent)], id: 'conv_a');
      final b = record([('b', sent)], id: 'conv_b');
      await pump();
      expect(store.saves, hasLength(1), reason: 'the second one waits');
      store.saveGates[0].complete();
      await a;
      await pump();
      expect(store.saves, hasLength(2));
      store.saveGates[1].complete();
      await b;
      expect(store.maxActive, 1);
      expect(store.stored.map((e) => e.sessionId).toSet(), {
        'conv_a',
        'conv_b',
      });
    });

    test('clearLocal waits for the write in flight and drops the ones '
        'queued behind it', () async {
      local();
      store.holdSaves = true;
      final a = record([('a', sent)], id: 'conv_a');
      final b = record([('b', sent)], id: 'conv_b');
      await pump();
      final clear = history.clearLocal();
      await pump();
      store.saveGates[0].complete();
      await a;
      await pump();
      store.saveGates[1].complete(); // the clear's own save
      await Future.wait([b, clear]);
      expect(store.saves, [
        ['conv_a'],
        <String>[],
      ], reason: 'the queued write of the signed-out user never ran');
      expect(store.stored, isEmpty);
      expect(store.maxActive, 1);
    });

    test('clearLocal then dispose still empties the store', () async {
      store = _RecordingStore();
      history = NexaHistoryController(NexaHistoryOptions(cache: store));
      store.holdSaves = true;
      final a = record([('a', sent)], id: 'conv_a');
      await pump();
      final clear = history.clearLocal();
      history.dispose();
      store.saveGates[0].complete();
      await a;
      await pump();
      store.saveGates[1].complete(); // the clear's own save
      await clear;
      expect(store.saves.last, isEmpty);
      expect(store.stored, isEmpty);
    });

    test('a failed write goes to its caller and does not stop the next '
        'one', () async {
      local();
      store.failing.add(0);
      await expectLater(record([('a', sent)]), throwsStateError);
      await record([('a', sent), ('b', done)]);
      expect(store.saves, hasLength(2));
      expect(store.stored.single.messages, hasLength(2));
    });

    test('FX-06: after a failed write the same conversation recorded again '
        'is written, not skipped as unchanged', () async {
      local();
      store.failing.add(0);
      await expectLater(record([('a', sent)]), throwsStateError);
      expect(store.stored, isEmpty, reason: 'nothing reached the store');
      // The same content again: the store still lacks it, so it is saved.
      await record([('a', sent)]);
      expect(store.saves, hasLength(2));
      expect(store.stored.single.messages.single.text, 'a');
      // Now it is stored: recording it once more writes nothing.
      await record([('a', sent)]);
      expect(store.saves, hasLength(2));
    });
  });
}
