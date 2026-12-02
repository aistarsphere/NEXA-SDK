// The chat session across process restarts: its record is kept in the host's
// session store (per application and account), the next launch continues it
// instead of opening another one, and a refused create (too many open
// sessions) is recovered from once and never hammered.
//
// The mock transport plays the platform: at most 5 open sessions per
// subject, a session nobody ends stays open for one hour, `429` with
// `Retry-After: 30` beyond the limit. A "process restart" is a NEW
// SessionManager (and chat) over the SAME store and the same mock; the old
// one is abandoned without `dispose()`, as after a kill.
import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

/// Credentials of one user: `<subject>-tok-<n>`.
final class _Auth implements StarSphereAuthProvider {
  _Auth(this.subject);
  final String subject;
  int _n = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async => SessionCredential(
    token: '$subject-tok-${++_n}',
    expiresAt: clock.now().add(const Duration(minutes: 15)),
  );
}

String _subjectOf(SessionCredential c) => c.token.split('-tok-').first;

/// Counts what the manager does with the store; can hold a write back.
final class _SpyStore implements StarSphereSessionStore {
  _SpyStore([StarSphereSessionStore? inner])
    : inner = inner ?? InMemorySessionStore();
  final StarSphereSessionStore inner;
  int reads = 0;
  int writes = 0;
  int clears = 0;

  /// While set, [write] never completes (the process dies in it).
  bool hangWrites = false;

  @override
  Future<StarSphereSessionRecord?> read() {
    reads++;
    return inner.read();
  }

  @override
  Future<void> write(StarSphereSessionRecord record) {
    if (hangWrites) return Completer<void>().future;
    writes++;
    return inner.write(record);
  }

  @override
  Future<void> clear() {
    clears++;
    return inner.clear();
  }
}

/// The "platform": the mock, plus the conversations it has created.
final class _Platform {
  _Platform() {
    mock.subjectOf = _subjectOf;
  }
  final MockChatTransport mock = fastMock();
  int conversations = 0;

  int get creates => mock.createdSessionIds.length;
  int get open => mock.openSessionIds().length;
}

/// One run of the app for one user.
final class _Process {
  _Process(
    this.platform, {
    StarSphereSessionStore? store,
    String subject = 'userA',
    StarSphereConfig? config,
    List<String> tools = const [],
    bool serverConversations = true,
  }) : config = config ?? testConfig() {
    if (serverConversations) {
      conversations = ConversationCoordinator(
        installationId: 'inst',
        create: ({required clientRef}) async =>
            'conv_${++platform.conversations}',
      );
    }
    sessions =
        SessionManager(
            transport: platform.mock,
            credentials: CredentialManager(_Auth(subject)),
            config: this.config,
            logger: const NoopNexaLogger(),
            diagnostics: diagnostics,
          )
          ..coordinator = conversations
          ..clientToolsProvider = (() async => tools)
          ..sessionStore = store;
  }

  final _Platform platform;
  final StarSphereConfig config;
  final MemoryNexaDiagnostics diagnostics = MemoryNexaDiagnostics();
  ConversationCoordinator? conversations;
  late final SessionManager sessions;
  final List<ChatBloc> _chats = [];

  ChatBloc openChat() {
    final chat = ChatBloc(
      sessions,
      const ConversationReducer(),
      _Allow(),
      const NoopNexaLogger(),
      config,
      diagnostics,
    )..add(const ChatStarted());
    _chats.add(chat);
    return chat;
  }

  /// The process dies: no `dispose()`, no `DELETE`, and nothing of it runs
  /// again (so it cannot touch the store the next process uses).
  Future<void> kill() async {
    for (final chat in _chats) {
      await chat.close();
    }
    sessions.sessionStore = null;
  }

  List<Map<String, Object?>> records(String name) => [
    for (final r in diagnostics.records)
      if (r.$1 == name) r.$2,
  ];
}

Future<void> _connected(ChatBloc chat) => waitFor(
  () => chat.state.connection == ChatConnection.connected,
  reason: 'chat did not connect: ${chat.state.error}',
);

int _completedReplies(ChatBloc chat) => chat.state.conversation.messages
    .where(
      (m) =>
          m.role == MessageRole.assistant &&
          m.status == MessageStatus.completed,
    )
    .length;

Future<void> _exchange(ChatBloc chat, String text) async {
  final before = _completedReplies(chat);
  await waitFor(
    () => chat.state.conversation.canSend,
    reason: 'chat cannot send (phase ${chat.state.conversation.phase})',
  );
  chat.add(ChatMessageSent(text));
  await waitFor(
    () => _completedReplies(chat) == before + 1,
    reason: 'no reply to "$text"',
  );
}

void main() {
  late DateTime now;
  late _Platform platform;

  /// Runs [body] with the fake clock of the test.
  Future<void> timed(Future<void> Function() body) =>
      withClock(Clock(() => now), body);

  setUp(() {
    now = DateTime.utc(2026, 12, 1, 9);
    platform = _Platform();
  });

  group('one process', () {
    test('twenty navigations away from and back to the chat screen create '
        'exactly one session', () async {
      await timed(() async {
        final app = _Process(platform, store: InMemorySessionStore());
        for (var i = 0; i < 20; i++) {
          final chat = app.openChat();
          await _connected(chat);
          await chat.close(); // leaving the screen keeps the session
          now = now.add(const Duration(seconds: 20));
        }
        expect(platform.creates, 1);
        expect(platform.open, 1);
        expect(platform.mock.endSessionRequests, isEmpty);
      });
    });

    test('send, background, resume, send over two hours: a session is '
        'created only when the last one expired, never 2 open', () async {
      await timed(() async {
        final app = _Process(platform, store: InMemorySessionStore());
        final createdAt = <Duration>[];
        final start = now;
        var known = 0;
        for (var minute = 0; minute <= 120; minute += 10) {
          now = start.add(Duration(minutes: minute));
          final chat = app.openChat(); // resume
          await _connected(chat);
          await _exchange(chat, 'hello at $minute');
          await chat.close(); // background
          if (platform.creates != known) {
            known = platform.creates;
            createdAt.add(Duration(minutes: minute));
          }
          expect(platform.open, 1, reason: 'minute $minute');
        }
        expect(createdAt, const [
          Duration.zero,
          Duration(minutes: 60),
          Duration(minutes: 120),
        ]);
        expect(platform.mock.rateLimitedCreates, 0);
      });
    });

    test('without a store nothing is persisted and a restart opens a new '
        'session, as before', () async {
      await timed(() async {
        final first = _Process(platform);
        await first.sessions.start();
        await first.kill();
        final second = _Process(platform);
        await second.sessions.start();
        expect(platform.creates, 2);
        expect(second.records('session.adopted'), isEmpty);
        expect(second.records('session.record_written'), isEmpty);
      });
    });
  });

  group('process restart (a new SessionManager over the same store)', () {
    test('ten restarts with a valid record: no new session, the stored one '
        'is continued', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final original = await first.sessions.start();
        await first.kill();
        for (var i = 1; i <= 10; i++) {
          now = now.add(const Duration(minutes: 2));
          final app = _Process(platform, store: store);
          final handle = await app.sessions.start();
          expect(handle.sessionId, original.sessionId, reason: 'restart $i');
          expect(app.sessions.isAdopted(handle.sessionId), isTrue);
          expect(app.records('session.adopted'), hasLength(1));
          expect(platform.open, 1, reason: 'restart $i');
          await app.kill();
        }
        expect(platform.creates, 1);
        expect(platform.mock.rateLimitedCreates, 0);
        expect(platform.mock.endSessionRequests, isEmpty);
      });
    });

    test('ten restarts, the chat used each time: one session, and the chat '
        'can send in the continued session', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        for (var i = 0; i <= 10; i++) {
          now = now.add(const Duration(minutes: 3));
          final app = _Process(platform, store: store);
          final chat = app.openChat();
          await _connected(chat);
          await _exchange(chat, 'message $i');
          expect(platform.open, 1, reason: 'run $i');
          await app.kill();
        }
        expect(platform.creates, 1);
        expect(platform.conversations, 1);
        // Every message reached the one session.
        expect(platform.mock.sentMessages, hasLength(11));
      });
    });

    test('ten restarts with the record expired: one create each, never '
        'more than one session open', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        await first.sessions.start();
        await first.kill();
        for (var i = 1; i <= 10; i++) {
          now = now.add(const Duration(minutes: 61));
          final app = _Process(platform, store: store);
          await app.sessions.start();
          expect(platform.creates, 1 + i, reason: 'restart $i');
          expect(platform.open, 1, reason: 'restart $i');
          expect(
            app.records('session.adopt_failed').single['reason'],
            'expired',
          );
          await app.kill();
        }
        expect(platform.mock.rateLimitedCreates, 0);
        // Expired on the platform: nothing to end.
        expect(platform.mock.endSessionRequests, isEmpty);
      });
    });

    test('ten restarts with the session over on the platform (ended, '
        'expired there, or unknown): one create each in the same '
        'conversation, never more than one open', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final firstChat = first.openChat();
        await _connected(firstChat);
        await first.sessions.flushSequence();
        await first.kill();
        for (var i = 1; i <= 10; i++) {
          now = now.add(const Duration(minutes: 2));
          final stored = platform.mock.createdSessionIds.last;
          switch (i % 3) {
            case 0:
              platform.mock.endFromServer(stored, SessionEndReason.userEnded);
            case 1:
              platform.mock.forgetSession(stored); // 404 session_not_found
            default:
              platform.mock.endFromServer(stored, SessionEndReason.expired);
          }
          expect(platform.open, 0);
          final app = _Process(platform, store: store);
          final chat = app.openChat();
          await waitFor(
            () =>
                chat.sessionId != null &&
                chat.sessionId != stored &&
                chat.state.connection == ChatConnection.connected,
            reason: 'restart $i: the chat did not move to a new session',
          );
          await _exchange(chat, 'after restart $i');
          expect(app.records('session.adopted'), hasLength(1));
          expect(platform.creates, 1 + i, reason: 'restart $i');
          expect(platform.open, 1, reason: 'restart $i');
          expect(chat.conversationId, 'conv_1');
          // The store now holds the new session.
          expect((await store.read())!.sessionId, chat.sessionId!.value);
          // (The mock numbers messages per session; with the sequence
          // written, the next run replays only what follows it.)
          await app.sessions.flushSequence();
          await app.kill();
        }
        expect(platform.conversations, 1);
        expect(platform.mock.rateLimitedCreates, 0);
      });
    });

    test('a record that expires within the margin is not continued: it is '
        'ended, then one session is created', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start();
        await first.kill();
        now = old.expiresAt.subtract(
          SessionManager.adoptionExpiryMargin - const Duration(seconds: 1),
        );
        final app = _Process(platform, store: store);
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNot(old.sessionId));
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(platform.open, 1);
        expect(
          app.records('session.adopt_failed').single['reason'],
          'expiring',
        );
      });
    });

    test(
      'changed creation inputs (device tools, language, capabilities, '
      'interaction tokens): DELETE of the old session, then one create',
      () async {
        await timed(() async {
          final store = InMemorySessionStore();
          var app = _Process(
            platform,
            store: store,
            tools: ['a.tool', 'b.tool'],
          );
          var current = await app.sessions.start();
          await app.kill();

          Future<void> restartExpectingReplace(
            _Process next,
            String what,
          ) async {
            final creates = platform.creates;
            final ends = platform.mock.endSessionRequests.length;
            final handle = await next.sessions.start();
            expect(handle.sessionId, isNot(current.sessionId), reason: what);
            expect(platform.creates, creates + 1, reason: what);
            expect(platform.mock.endSessionRequests.skip(ends), [
              current.sessionId,
            ], reason: what);
            expect(platform.open, 1, reason: what);
            expect(
              next.records('session.adopt_failed').single['reason'],
              'creation_changed',
            );
            expect(next.records('session.orphan_ended'), hasLength(1));
            current = handle;
            await next.kill();
          }

          // The same tools in another order are the same declaration.
          app = _Process(platform, store: store, tools: ['b.tool', 'a.tool']);
          expect((await app.sessions.start()).sessionId, current.sessionId);
          await app.kill();

          await restartExpectingReplace(
            _Process(platform, store: store, tools: ['a.tool']),
            'tools',
          );
          await restartExpectingReplace(
            _Process(
              platform,
              store: store,
              tools: ['a.tool'],
              config: testConfig(lang: 'ar'),
            ),
            'language',
          );
          StarSphereConfig custom({
            Set<NexaCapability> capabilities = const {NexaCapability.textChat},
            StarSphereInteractionsConfig interactions =
                const StarSphereInteractionsConfig(),
          }) => StarSphereConfig(
            applicationId: 'app_test',
            gatewayBaseUri: Uri.parse('http://localhost:1'),
            environment: NexaEnvironment.development,
            languageTag: 'ar',
            requestedCapabilities: capabilities,
            interactions: interactions,
          );
          await restartExpectingReplace(
            _Process(
              platform,
              store: store,
              tools: ['a.tool'],
              config: custom(),
            ),
            'capabilities',
          );
          await restartExpectingReplace(
            _Process(
              platform,
              store: store,
              tools: ['a.tool'],
              config: custom(
                interactions: const StarSphereInteractionsConfig(cards: true),
              ),
            ),
            'interaction tokens',
          );
          expect(platform.mock.rateLimitedCreates, 0);
        });
      },
    );

    test('continuing restores the grants, the conversation and the '
        'sequence, and announces the session', () async {
      await timed(() async {
        platform.mock.grantedCapabilityTokens = {
          'text_chat',
          'interactions',
          'interactions.cards/1',
        };
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final chat = first.openChat();
        await _connected(chat);
        await _exchange(chat, 'hello');
        final created = first.sessions.current!;
        final applied = chat.state.conversation.lastSequence;
        await first.sessions.flushSequence();
        await first.kill();

        final app = _Process(platform, store: store);
        final started = <SessionId>[];
        app.sessions.lifecycle.listen((e) {
          if (e is NexaSessionStarted) started.add(e.sessionId);
        });
        final handle = await app.sessions.start();
        await settle();
        expect(handle.sessionId, created.sessionId);
        expect(handle.expiresAt, created.expiresAt);
        expect(handle.grantedCapabilities, created.grantedCapabilities);
        expect(handle.grantedCapabilities, isNotEmpty);
        expect(handle.grantedCapabilityTokens, created.grantedCapabilityTokens);
        expect(handle.grants('interactions.cards/1'), isTrue);
        expect(handle.conversationId, 'conv_1');
        expect(app.sessions.conversationId, 'conv_1');
        expect(applied, greaterThan(1));
        expect(handle.lastSequence, applied);
        expect(started, [created.sessionId]);
        expect(platform.conversations, 1, reason: 'no second conversation');
        expect(app.sessions.current, handle);
      });
    });

    test('a session of another conversation is not continued: resuming '
        'another conversation ends it, then creates', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start();
        await first.kill();

        final app = _Process(platform, store: store);
        // As StarSphereClient.resumeConversation does.
        await app.sessions.end(reason: 'resume', keepStoredFor: 'conv_other');
        app.conversations!.open('conv_other');
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(await store.read(), isNull);
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNot(old.sessionId));
        expect(platform.mock.startedConversationIds.last, 'conv_other');
        expect(platform.open, 1);
      });
    });

    test('a conversation chosen without ending first is still not mixed '
        'up: the stored session of another conversation is ended', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start();
        await first.kill();

        final app = _Process(platform, store: store);
        app.conversations!.open('conv_other');
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNot(old.sessionId));
        expect(
          app.records('session.adopt_failed').single['reason'],
          'other_conversation',
        );
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(platform.mock.startedConversationIds.last, 'conv_other');
        expect(platform.open, 1);
      });
    });

    test(
      'resuming the stored session\'s own conversation continues it',
      () async {
        await timed(() async {
          final store = InMemorySessionStore();
          final first = _Process(platform, store: store);
          final old = await first.sessions.start();
          await first.kill();

          final app = _Process(platform, store: store);
          await app.sessions.end(reason: 'resume', keepStoredFor: 'conv_1');
          app.conversations!.open('conv_1');
          final handle = await app.sessions.start();
          expect(handle.sessionId, old.sessionId);
          expect(platform.mock.endSessionRequests, isEmpty);
          expect(platform.creates, 1);
        });
      },
    );

    test('a new conversation after a restart ends the stored session '
        'before anything is created', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start();
        await first.kill();

        final app = _Process(platform, store: store);
        // As StarSphereClient.newConversation does.
        await app.sessions.end(reason: 'new_conversation');
        app.conversations!.startNew();
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(platform.open, 0);
        expect(await store.read(), isNull);
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNot(old.sessionId));
        expect(app.sessions.conversationId, 'conv_2');
        expect(platform.open, 1);
      });
    });

    test('killed during the start (create answered, record not written): '
        'one orphan at most, and the next start creates normally', () async {
      await timed(() async {
        final store = _SpyStore()..hangWrites = true;
        final first = _Process(platform, store: store);
        // Never completes: the process dies inside the store write.
        unawaited(first.sessions.start().then((_) {}, onError: (_) {}));
        await waitFor(() => platform.creates == 1);
        await settle();
        expect(await store.inner.read(), isNull);
        await first.kill();
        store.hangWrites = false;

        final second = _Process(platform, store: store);
        final handle = await second.sessions.start();
        expect(platform.creates, 2);
        expect(platform.open, 2, reason: 'the one orphan plus the new one');
        expect((await store.inner.read())!.sessionId, handle.sessionId.value);
        await second.kill();

        // From here on the session is known again: no further orphan.
        for (var i = 0; i < 5; i++) {
          final app = _Process(platform, store: store);
          expect((await app.sessions.start()).sessionId, handle.sessionId);
          await app.kill();
        }
        expect(platform.creates, 2);
        expect(platform.open, 2);
        // The orphan goes when the platform's TTL is over.
        now = now.add(const Duration(minutes: 61));
        expect(platform.open, 0);
      });
    });
  });

  group('the same conversation opened again (in one process)', () {
    /// As StarSphereClient.resumeConversation does.
    Future<bool> resume(_Process app, String conversationId) async {
      final kept = app.sessions.keepFor(conversationId) != null;
      if (!kept) {
        await app.sessions.end(reason: 'resume', keepStoredFor: conversationId);
      }
      app.conversations!.open(conversationId);
      return kept;
    }

    test('twenty times, with the conversation\'s history next to the '
        'session\'s replayed events: one session, every message once and '
        'whole', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final app = _Process(platform, store: store);
        // What the platform has persisted: two turns of an earlier
        // session, then every turn of this one.
        final earlier = [
          ChatMessage(
            id: const MessageId('old-user'),
            role: MessageRole.user,
            status: MessageStatus.sent,
            createdAt: now,
            text: 'from an earlier session',
          ),
          ChatMessage(
            id: const MessageId('old-assistant'),
            role: MessageRole.assistant,
            status: MessageStatus.completed,
            createdAt: now,
            text: 'an earlier reply',
          ),
        ];
        final history = <ChatMessage>[...earlier];
        var historyLoads = 0;
        app.sessions.historyLoader = (cid, {beforeSeq}) async {
          historyLoads++;
          expect(cid, 'conv_1');
          return ChatHistoryPage([...history]);
        };

        var chat = app.openChat();
        await _connected(chat);
        await _exchange(chat, 'message 0');
        final session = app.sessions.current!;
        history.addAll(chat.state.conversation.messages);
        await chat.close();

        for (var i = 1; i <= 20; i++) {
          now = now.add(const Duration(seconds: 30));
          expect(await resume(app, 'conv_1'), isTrue, reason: 'cycle $i');
          chat = app.openChat();
          await _connected(chat);
          await waitFor(
            () =>
                chat.state.conversation.messages.length == history.length &&
                chat.state.conversation.lastSequence >=
                    session.lastSequence + 1,
            reason:
                'cycle $i shows '
                '${chat.state.conversation.messages.length} messages',
          );
          await settle();
          expect(
            [for (final m in chat.state.conversation.messages) (m.id, m.text)],
            [for (final m in history) (m.id, m.text)],
            reason: 'cycle $i',
          );
          await _exchange(chat, 'message $i');
          final shown = chat.state.conversation.messages;
          expect(shown, hasLength(history.length + 2), reason: 'cycle $i');
          expect(shown[shown.length - 2].text, 'message $i');
          history.addAll(shown.skip(history.length));
          await chat.close();
        }

        expect(historyLoads, 20, reason: 'once per chat opened again');
        expect(platform.creates, 1);
        expect(platform.open, 1);
        expect(platform.mock.endSessionRequests, isEmpty);
        expect(platform.mock.sentMessages, hasLength(21));
        expect(app.sessions.current, session);
        expect(app.records('session.kept'), hasLength(20));
        // Every chat followed the session from its start (nothing was
        // skipped), and the stored record still names it.
        expect(
          app.records('chat.stream_subscribe').map((r) => r['after']),
          everyElement(session.lastSequence),
        );
        await app.sessions.flushSequence();
        final record = (await store.read())!;
        expect(record.sessionId, session.sessionId.value);
        expect(record.conversationId, 'conv_1');
        await app.kill();

        // The next process continues that very session.
        final next = _Process(platform, store: store);
        final handle = await next.sessions.start();
        expect(handle.sessionId, session.sessionId);
        expect(next.sessions.isAdopted(handle.sessionId), isTrue);
        expect(platform.creates, 1);
        expect(platform.mock.endSessionRequests, isEmpty);
      });
    });

    test('a session continued from the previous run is kept the same '
        'way', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start();
        await first.kill();

        final app = _Process(platform, store: store);
        expect(await resume(app, 'conv_1'), isFalse, reason: 'not read yet');
        expect((await app.sessions.start()).sessionId, old.sessionId);
        for (var i = 0; i < 5; i++) {
          expect(await resume(app, 'conv_1'), isTrue);
          expect((await app.sessions.start()).sessionId, old.sessionId);
        }
        expect(app.sessions.isAdopted(old.sessionId), isTrue);
        expect(platform.creates, 1);
        expect(platform.mock.endSessionRequests, isEmpty);
        expect((await store.read())!.sessionId, old.sessionId.value);
      });
    });

    test('not kept: another conversation, an expired session, an ended '
        'one, none at all', () async {
      await timed(() async {
        final app = _Process(platform, store: InMemorySessionStore());
        expect(app.sessions.keepFor('conv_1'), isNull, reason: 'no session');
        final handle = await app.sessions.start();
        expect(app.sessions.keepFor('conv_other'), isNull);
        expect(app.sessions.isKept(handle.sessionId), isFalse);
        expect(app.sessions.keepFor('conv_1'), handle);
        expect(app.sessions.isKept(handle.sessionId), isTrue);

        // The same test as start(): kept until the moment it expires.
        now = handle.expiresAt.subtract(const Duration(seconds: 1));
        expect(app.sessions.keepFor('conv_1'), handle);
        now = handle.expiresAt;
        expect(app.sessions.keepFor('conv_1'), isNull);

        now = handle.expiresAt.subtract(const Duration(minutes: 5));
        app.sessions.markEnded(handle.sessionId, 'server_ended');
        expect(app.sessions.keepFor('conv_1'), isNull);
        final next = await app.sessions.start();
        expect(app.sessions.isKept(next.sessionId), isFalse);
        final ending = app.sessions.end();
        expect(app.sessions.keepFor('conv_1'), isNull, reason: 'while ending');
        await ending;
        expect(app.records('session.kept'), hasLength(2));
      });
    });
  });

  group('sequence continuity', () {
    test('events replayed after a restart (stale stored sequence) are not '
        'drawn twice next to the loaded history', () async {
      await timed(() async {
        final store = _SpyStore();
        final first = _Process(platform, store: store);
        final chat = first.openChat();
        await _connected(chat);
        await _exchange(chat, 'hello');
        final persisted = chat.state.conversation.messages;
        expect(persisted, hasLength(2));
        // Killed before the delayed sequence write: the record still says 0.
        expect((await store.inner.read())!.lastSequence, 0);
        expect(store.writes, 1, reason: 'one write per session, not per event');
        await first.kill();

        final app = _Process(platform, store: store);
        var historyLoads = 0;
        app.sessions.historyLoader = (cid, {beforeSeq}) async {
          historyLoads++;
          expect(cid, 'conv_1');
          return ChatHistoryPage(persisted);
        };
        final again = app.openChat();
        await _connected(again);
        await waitFor(
          () => again.state.conversation.lastSequence >= 4,
          reason: 'the replay was not applied',
        );
        await settle();
        expect(historyLoads, 1, reason: 'earlier messages are shown');
        final ids = [for (final m in again.state.conversation.messages) m.id];
        expect(ids, [for (final m in persisted) m.id]);
        expect(ids.toSet(), hasLength(ids.length), reason: 'no duplicate');
        expect(
          again.state.conversation.messages.last.text,
          persisted.last.text,
        );

        // And the conversation goes on in the same session.
        await _exchange(again, 'and again');
        expect(again.state.conversation.messages, hasLength(4));
        expect(platform.creates, 1);
      });
    });

    test('with the sequence written, the next process subscribes after it '
        'and misses nothing that follows', () async {
      await timed(() async {
        final store = _SpyStore();
        final first = _Process(platform, store: store);
        final chat = first.openChat();
        await _connected(chat);
        await _exchange(chat, 'hello');
        final applied = chat.state.conversation.lastSequence;
        await first.sessions.flushSequence();
        expect((await store.inner.read())!.lastSequence, applied);
        expect(store.writes, 2);
        await first.kill();

        final app = _Process(platform, store: store);
        final again = app.openChat();
        await _connected(again);
        await settle();
        final subscribe = app.records('chat.stream_subscribe').single;
        expect(subscribe['after'], applied);
        expect(again.state.conversation.messages, isEmpty, reason: 'no replay');
        expect(again.state.conversation.canSend, isTrue);
        await _exchange(again, 'next');
        expect(again.state.conversation.messages, hasLength(2));
        expect(again.state.conversation.lastSequence, greaterThan(applied));
        expect(platform.creates, 1);
      });
    });

    test('leaving the chat and coming back in the run that continued the '
        'session shows the same messages again', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final chat = first.openChat();
        await _connected(chat);
        await _exchange(chat, 'before the restart');
        final persisted = [...chat.state.conversation.messages];
        await first.sessions.flushSequence();
        expect((await store.read())!.lastSequence, greaterThan(1));
        await first.kill();

        final app = _Process(platform, store: store);
        final history = <ChatMessage>[...persisted];
        app.sessions.historyLoader = (cid, {beforeSeq}) async =>
            ChatHistoryPage([...history]);
        List<MessageId> shown(ChatBloc c) => [
          for (final m in c.state.conversation.messages) m.id,
        ];

        final one = app.openChat();
        await _connected(one);
        await waitFor(() => shown(one).length == 2, reason: 'history');
        await _exchange(one, 'after the restart');
        expect(shown(one), hasLength(4));
        // The platform has persisted the new turn as well.
        history
          ..clear()
          ..addAll(one.state.conversation.messages);
        final all = shown(one);
        await one.close();

        for (var visit = 0; visit < 3; visit++) {
          final back = app.openChat();
          await _connected(back);
          await waitFor(
            () => shown(back).length >= 4,
            reason: 'visit $visit shows ${shown(back).length} messages',
          );
          await settle();
          expect(shown(back), all, reason: 'visit $visit');
          expect(back.state.conversation.canSend, isTrue);
          await back.close();
        }
        expect(platform.creates, 1);
      });
    });

    test('the sequence is written once after a pause, not per event, and '
        'never after the session ended', () {
      fakeAsync((async) {
        final store = _SpyStore();
        final app = _Process(
          platform,
          store: store,
          serverConversations: false,
        );
        late SessionHandle handle;
        unawaited(app.sessions.start().then((h) => handle = h));
        async.flushMicrotasks();
        expect(store.writes, 1);
        for (var seq = 1; seq <= 50; seq++) {
          app.sessions.noteSequence(handle.sessionId, seq);
          async.elapse(const Duration(milliseconds: 10));
        }
        expect(store.writes, 1);
        async.elapse(SessionManager.sequenceWriteDelay);
        expect(store.writes, 2);
        StarSphereSessionRecord? stored;
        unawaited(store.inner.read().then((r) => stored = r));
        async.flushMicrotasks();
        expect(stored!.lastSequence, greaterThanOrEqualTo(50));
        // A lower value (a re-opened chat replaying) never moves it back.
        app.sessions.noteSequence(handle.sessionId, 3);
        async.elapse(SessionManager.sequenceWriteDelay * 2);
        expect(store.writes, 2);

        app.sessions.noteSequence(handle.sessionId, 60);
        unawaited(app.sessions.end());
        async.flushMicrotasks();
        async.elapse(SessionManager.sequenceWriteDelay * 2);
        expect(store.writes, 2, reason: 'nothing is written after the end');
        unawaited(store.inner.read().then((r) => stored = r));
        async.flushMicrotasks();
        expect(stored, isNull);
      });
    });
  });

  group('429 on session create', () {
    /// Opens [count] sessions of userA that this device knows nothing of.
    Future<void> openUnknown(int count) async {
      for (var i = 0; i < count; i++) {
        await platform.mock.startSession(
          credential: await _Auth('userA').fetchSessionCredential(),
          requestedCapabilities: const {NexaCapability.textChat},
          languageTag: 'en',
        );
      }
    }

    test('with a stored session that was not continued: one DELETE of it '
        'and one retry', () async {
      await timed(() async {
        await openUnknown(4);
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start(); // the fifth
        await first.kill();
        // The record says it is over (this device's clock or the stored
        // expiry is off); the platform still counts the session.
        final record = (await store.read())!;
        await store.write(
          StarSphereSessionRecord(
            sessionId: record.sessionId,
            conversationId: record.conversationId,
            expiresAt: now.subtract(const Duration(minutes: 1)),
            creationHash: record.creationHash,
          ),
        );
        expect(platform.open, 5);

        final app = _Process(platform, store: store);
        final attempts = platform.mock.startedConversationIds.length;
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNot(old.sessionId));
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(platform.mock.rateLimitedCreates, 1);
        expect(
          platform.mock.startedConversationIds.length - attempts,
          2,
          reason: 'the refused create and exactly one retry',
        );
        expect(platform.open, 5);
        expect(app.records('session.create_rate_limited').single, {
          'retry_after_s': 30,
          'had_orphan': true,
        });
        expect((await store.read())!.sessionId, handle.sessionId.value);
      });
    });

    test('with a stored session whose retry is refused too: one DELETE, '
        'one retry, then the typed error (no loop)', () async {
      await timed(() async {
        platform.mock.maxSessionsPerSubject = 6;
        await openUnknown(5);
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final old = await first.sessions.start(); // the sixth
        await first.kill();
        final record = (await store.read())!;
        await store.write(
          StarSphereSessionRecord(
            sessionId: record.sessionId,
            conversationId: record.conversationId,
            expiresAt: now.subtract(const Duration(minutes: 1)),
            creationHash: record.creationHash,
          ),
        );
        platform.mock.maxSessionsPerSubject = 5;

        final app = _Process(platform, store: store);
        final attempts = platform.mock.startedConversationIds.length;
        await expectLater(
          app.sessions.start(),
          throwsA(
            isA<RateLimitedException>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 30),
            ),
          ),
        );
        expect(platform.mock.endSessionRequests, [old.sessionId]);
        expect(platform.mock.startedConversationIds.length - attempts, 2);
        expect(await store.read(), isNull);
        // And nothing more until the platform's time is over.
        await expectLater(
          app.sessions.start(),
          throwsA(isA<RateLimitedException>()),
        );
        expect(platform.mock.startedConversationIds.length - attempts, 2);
        expect(platform.mock.endSessionRequests, hasLength(1));
      });
    });

    test('without one: the typed error with retry_after, and no request '
        'before it is over', () async {
      await timed(() async {
        await openUnknown(5);
        final app = _Process(platform, store: InMemorySessionStore());
        final attempts = platform.mock.startedConversationIds.length;
        int sent() => platform.mock.startedConversationIds.length - attempts;

        await expectLater(
          app.sessions.start(),
          throwsA(
            isA<RateLimitedException>().having(
              (e) => e.retryAfter,
              'retryAfter',
              const Duration(seconds: 30),
            ),
          ),
        );
        expect(sent(), 1);
        expect(platform.mock.endSessionRequests, isEmpty);
        expect(app.records('session.create_rate_limited').single, {
          'retry_after_s': 30,
          'had_orphan': false,
        });

        // Whoever asks again (chat, voice, a retry button) gets the same
        // typed error with the time left, and nothing is sent.
        var after = 0;
        for (final step in const [0, 10, 19]) {
          now = now.add(Duration(seconds: step));
          after += step;
          await expectLater(
            app.sessions.start(),
            throwsA(
              isA<RateLimitedException>().having(
                (e) =>
                    e.retryAfter! <= const Duration(seconds: 30) &&
                    e.retryAfter! > Duration.zero,
                'time left',
                isTrue,
              ),
            ),
          );
          expect(sent(), 1, reason: '$after s after the refusal');
        }
        expect(app.records('session.create_deferred'), hasLength(3));

        // When it is over, one request goes out (still refused here).
        now = now.add(const Duration(seconds: 2));
        await expectLater(
          app.sessions.start(),
          throwsA(isA<RateLimitedException>()),
        );
        expect(sent(), 2);
        await expectLater(
          app.sessions.start(),
          throwsA(isA<RateLimitedException>()),
        );
        expect(sent(), 2);

        // A session ended elsewhere and the time over: the start succeeds.
        await platform.mock.endSession(platform.mock.createdSessionIds.first);
        now = now.add(const Duration(seconds: 31));
        await app.sessions.start();
        expect(sent(), 3);
        expect(platform.open, 5);
      });
    });

    test(
      'the chat shows the typed error and does not retry by itself',
      () async {
        await timed(() async {
          await openUnknown(5);
          final app = _Process(platform, store: InMemorySessionStore());
          final attempts = platform.mock.startedConversationIds.length;
          final chat = app.openChat();
          await waitFor(() => chat.state.error != null);
          expect(chat.state.error, isA<RateLimitedException>());
          expect(chat.state.connection, ChatConnection.disconnected);
          now = now.add(const Duration(seconds: 5));
          await settle(200);
          expect(platform.mock.startedConversationIds.length - attempts, 1);
          // A manual retry inside the window sends nothing either.
          chat.add(const ChatStarted());
          await settle(100);
          expect(chat.state.error, isA<RateLimitedException>());
          expect(platform.mock.startedConversationIds.length - attempts, 1);
          // One conversation only, kept for the retry.
          expect(platform.conversations, 1);
          await chat.close();
        });
      },
    );

    test('eight launches within the hour do not exhaust the limit', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        for (var i = 0; i < 8; i++) {
          now = now.add(const Duration(minutes: 5));
          final app = _Process(platform, store: store);
          final chat = app.openChat();
          await waitFor(
            () =>
                chat.state.connection == ChatConnection.connected ||
                chat.state.error != null,
          );
          // Without the fix the sixth launch is refused here.
          expect(chat.state.error, isNull, reason: 'launch ${i + 1}');
          await app.kill();
        }
        expect(platform.mock.rateLimitedCreates, 0);
        expect(platform.open, 1);
      });
    });
  });

  group('clearing the record', () {
    test('end(), an end reported by the platform and a stale session each '
        'clear it', () async {
      await timed(() async {
        final store = _SpyStore();
        final app = _Process(platform, store: store);

        var handle = await app.sessions.start();
        expect((await store.inner.read())!.sessionId, handle.sessionId.value);
        await app.sessions.end(reason: 'user');
        expect(await store.inner.read(), isNull);
        expect(platform.open, 0);

        handle = await app.sessions.start();
        expect(await store.inner.read(), isNotNull);
        app.sessions.markEnded(handle.sessionId, 'expired');
        await settle();
        expect(await store.inner.read(), isNull);

        handle = await app.sessions.start();
        expect(await store.inner.read(), isNotNull);
        app.sessions.forgetStale(sessionId: handle.sessionId);
        await settle();
        expect(await store.inner.read(), isNull);

        expect(app.records('session.record_written'), hasLength(3));
        expect(
          [for (final r in app.records('session.record_cleared')) r['reason']],
          ['user', 'expired', 'stale'],
        );
      });
    });

    test('an end for another session leaves the record alone', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final app = _Process(platform, store: store);
        final handle = await app.sessions.start();
        app.sessions
          ..markEnded(const SessionId('someone-else'), 'expired')
          ..forgetStale(sessionId: const SessionId('someone-else'));
        await settle();
        expect((await store.read())!.sessionId, handle.sessionId.value);
      });
    });

    test('dispose ends the session and clears the record; a stored '
        'session this process never used is left for the next run', () async {
      await timed(() async {
        final store = InMemorySessionStore();
        final first = _Process(platform, store: store);
        final handle = await first.sessions.start();
        await first.sessions.dispose();
        expect(platform.mock.endSessionRequests, [handle.sessionId]);
        expect(await store.read(), isNull);

        final second = _Process(platform, store: store);
        final kept = await second.sessions.start();
        await second.kill();
        final third = _Process(platform, store: store);
        await third.sessions.dispose(); // never started
        expect((await store.read())!.sessionId, kept.sessionId.value);
        expect(platform.mock.endSessionRequests, [handle.sessionId]);
      });
    });

    test('a store that fails never costs the user the session', () async {
      await timed(() async {
        final app = _Process(platform, store: _BrokenStore());
        final handle = await app.sessions.start();
        expect(handle.sessionId, isNotNull);
        await app.sessions.end();
        expect(platform.open, 0);
        expect(
          {for (final r in app.records('session.store_failed')) r['op']},
          {'read', 'write', 'clear'},
        );
      });
    });
  });

  group('accounts', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('session_client'));
    tearDown(() async {
      if (StarSphere.isInitialized) await StarSphere.instance.dispose();
      dir.deleteSync(recursive: true);
    });

    Future<StarSphereClient> initClient(
      ChatTransport transport,
      StarSphereSessionStore? store,
    ) => StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(chatTransport: transport),
      clientTools: NexaClientToolOptions(
        mediaStore: NexaMediaStore(root: Directory('${dir.path}/m')),
      ),
      sessionStore: store,
    );

    /// The previous run of the app, killed with its session open: the
    /// same configuration and device tools as [initClient]'s client.
    Future<SessionHandle> previousRun(
      MockChatTransport mock,
      StarSphereSessionStore store,
    ) async {
      final throwaway = await initClient(fastMock(), null);
      final tools = await throwaway.toolCalls.declaredTools();
      await throwaway.dispose();
      final previous =
          SessionManager(
              transport: mock,
              credentials: CredentialManager(MockAuthProvider()),
              config: testConfig(),
              logger: const NoopNexaLogger(),
            )
            ..clientToolsProvider = (() async => tools)
            ..sessionStore = store;
      final handle = await previous.start();
      previous.sessionStore = null; // killed
      return handle;
    }

    test(
      'account B never reads, continues or ends account A\'s session',
      () async {
        await timed(() async {
          final storeA = _SpyStore();
          final storeB = _SpyStore();
          final a = _Process(platform, store: storeA);
          final sessionA = await a.sessions.start();
          await a.kill();
          final readsOfA = storeA.reads;

          final b = _Process(platform, store: storeB, subject: 'userB');
          final sessionB = await b.sessions.start();
          expect(sessionB.sessionId, isNot(sessionA.sessionId));
          expect(b.records('session.adopted'), isEmpty);
          expect(storeA.reads, readsOfA, reason: 'B never opened A\'s store');
          expect(storeA.clears, 0);
          expect(platform.mock.endSessionRequests, isEmpty);
          expect(
            (await storeA.inner.read())!.sessionId,
            sessionA.sessionId.value,
          );
          expect(
            (await storeB.inner.read())!.sessionId,
            sessionB.sessionId.value,
          );
          expect(platform.mock.openSessionIds(subject: 'userA'), [
            sessionA.sessionId,
          ]);
          await b.kill();

          // A comes back: its own session, untouched.
          final back = _Process(platform, store: storeA);
          expect((await back.sessions.start()).sessionId, sessionA.sessionId);
        });
      },
    );

    test('signOut() ends the session, clears the record and stops '
        'persisting for that client', () async {
      final mock = fastMock();
      final store = _SpyStore();
      final client = await initClient(mock, store);
      final handle = await client.startSession();
      expect((await store.inner.read())!.sessionId, handle.sessionId.value);

      await client.signOut();
      expect(mock.endSessionRequests, [handle.sessionId]);
      expect(mock.openSessionIds(), isEmpty);
      expect(await store.inner.read(), isNull);

      // The next user of this client object is not written to the
      // previous account's store.
      client.resumeAuthentication();
      final next = await client.startSession();
      expect(next.sessionId, isNot(handle.sessionId));
      expect(await store.inner.read(), isNull);
      final writes = store.writes;
      await client.endSession();
      expect(store.writes, writes);
    });

    test('signOut() right after a restart ends the stored session it '
        'never continued', () async {
      final mock = fastMock();
      final store = InMemorySessionStore();
      // The previous run of the app (no device tools, as the client below).
      final old = await previousRun(mock, store);

      final client = await initClient(mock, store);
      await client.signOut();
      expect(mock.endSessionRequests, [old.sessionId]);
      expect(mock.openSessionIds(), isEmpty);
      expect(await store.read(), isNull);
    });

    test('a client continues the stored session: the same grants reach '
        'the chat session and the interaction controller', () async {
      final mock = fastMock()
        ..grantedCapabilityTokens = {'interactions', 'interactions.cards/1'};
      final store = InMemorySessionStore();
      final old = await previousRun(mock, store);

      final client = await initClient(mock, store);
      final handle = await client.startSession();
      await settle();
      expect(handle.sessionId, old.sessionId);
      expect(mock.createdSessionIds, hasLength(1));
      expect(
        client.currentSession!.grantedCapabilities,
        old.grantedCapabilities,
      );
      expect(client.currentSession!.grants('interactions'), isTrue);
      expect(client.interactions.grants('interactions.cards/1'), isTrue);

      // newConversation in this run ends it like any session of the run.
      await client.newConversation();
      expect(mock.endSessionRequests, [old.sessionId]);
      expect(await store.read(), isNull);
    });

    test(
      'a selection sent with no chat open (voice-only) on a continued '
      'session that is over on the platform goes out in one new session',
      () async {
        for (final unknown in [false, true]) {
          final mock = fastMock();
          final store = InMemorySessionStore();
          final old = await previousRun(mock, store);
          if (unknown) {
            mock.forgetSession(old.sessionId); // 404 session_not_found
          } else {
            mock.endFromServer(
              old.sessionId,
              SessionEndReason.userEnded,
            ); // 410
          }
          final client = await initClient(mock, store);
          final code = await client.toolCalls.sendUiEvent(
            const NexaUiEvent(
              uiId: 'ui_1',
              componentId: 'list',
              event: 'select',
              optionIds: ['pl_2'],
            ),
          );
          expect(code, isNull, reason: 'unknown: $unknown');
          expect(mock.createdSessionIds, hasLength(2));
          expect(mock.sentMessages, hasLength(1));
          expect(mock.openSessionIds(), [client.currentSession!.sessionId]);
          expect(
            (await store.read())!.sessionId,
            client.currentSession!.sessionId.value,
          );
          await client.dispose();
        }
      },
    );

    test('newConversation() right after a restart ends the stored '
        'session; the next start creates one', () async {
      final mock = fastMock();
      final store = InMemorySessionStore();
      final old = await previousRun(mock, store);

      final client = await initClient(mock, store);
      await client.newConversation();
      expect(mock.endSessionRequests, [old.sessionId]);
      final handle = await client.startSession();
      expect(handle.sessionId, isNot(old.sessionId));
      expect(mock.openSessionIds(), [handle.sessionId]);
    });
  });
}

final class _BrokenStore implements StarSphereSessionStore {
  @override
  Future<StarSphereSessionRecord?> read() async =>
      throw const FormatException('unreadable');
  @override
  Future<void> write(StarSphereSessionRecord record) async =>
      throw StateError('disk full');
  @override
  Future<void> clear() async => throw StateError('locked');
}
