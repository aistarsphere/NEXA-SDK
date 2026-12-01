// Recovery when the server no longer knows a stored conversation or session
// (data reset, retention purge, deleted on another device): drop the id,
// make a new one, retry once, never loop.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Logs implements NexaLogger {
  final lines = <(NexaLogLevel, String)>[];
  @override
  void log(
    NexaLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => lines.add((level, message));
}

final class _Permissions implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

/// A server history listing exactly [ids] (one page).
final class _Listing implements NexaConversationsApi {
  _Listing(this.ids, {this.more = false});
  final List<String> ids;
  final bool more;

  @override
  bool get canList => true;
  @override
  bool get canOpen => true;
  @override
  bool get canResume => true;
  @override
  bool get canRename => false;
  @override
  bool supportsDeletion(NexaDeletionScope scope) => false;
  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) async =>
      NexaHistoryPage([
        for (final id in ids) row(id, at: DateTime.utc(2026, 1, 10)),
      ], nextCursor: more ? 'next' : null);
  @override
  Future<List<NexaHistoryMessage>> open(String conversationId) async => [];
  @override
  Future<void> rename(String conversationId, String title) async {}
  @override
  Future<NexaDeletionReceipt> delete(
    NexaDeletionScope scope, {
    String? conversationId,
  }) => throw UnimplementedError();
  @override
  Future<NexaDeletionReceipt> deletionStatus(String requestId) =>
      throw UnimplementedError();
}

NexaHistoryEntry row(String id, {DateTime? at}) => NexaHistoryEntry(
  id: 'h_$id',
  kind: NexaHistoryKind.chat,
  sessionId: id,
  startedAt: at ?? DateTime.utc(2026, 1, 10),
  updatedAt: at ?? DateTime.utc(2026, 1, 10),
);

void main() {
  group('session start (POST /v1/sdk/sessions)', () {
    late MockChatTransport transport;
    late _Logs logs;
    late ConversationCoordinator conversations;
    late SessionManager sessions;
    var created = 0;
    final unknownNew = <String>{};

    setUp(() {
      created = 0;
      unknownNew.clear();
      transport = fastMock();
      logs = _Logs();
      conversations = ConversationCoordinator(
        installationId: 'inst',
        create: ({required clientRef}) async {
          final id = 'conv_new${++created}';
          if (unknownNew.contains(id)) transport.unknownConversations.add(id);
          return id;
        },
      );
      sessions = SessionManager(
        transport: transport,
        credentials: CredentialManager(MockAuthProvider()),
        config: testConfig(),
        logger: logs,
      )..coordinator = conversations;
    });

    test('conversation_not_found: drop it, create one, retry once', () async {
      conversations.open('conv_old_abcdef');
      transport.unknownConversations.add('conv_old_abcdef');
      final handle = await sessions.start();
      expect(handle.sessionId, isNotNull);
      expect(transport.startedConversationIds, [
        'conv_old_abcdef',
        'conv_new1',
      ]);
      expect(sessions.conversationId, 'conv_new1');
      final recovered = logs.lines
          .where((l) => l.$2.startsWith('stale_conversation_recovered'))
          .toList();
      expect(recovered, hasLength(1));
      // Only the last 6 characters of the old id.
      expect(recovered.single.$2, contains('abcdef'));
      expect(recovered.single.$2, isNot(contains('conv_old')));
    });

    test('the retry fails too: the normal error, no loop', () async {
      conversations.open('conv_old');
      transport.unknownConversations.add('conv_old');
      unknownNew.add('conv_new1');
      await expectLater(sessions.start(), throwsA(isA<ServerException>()));
      expect(transport.startedConversationIds, hasLength(2));
    });

    test('404 on DELETE of an old session is success, quietly', () async {
      await sessions.start();
      transport.endSessionError = const ServerException(
        statusCode: 404,
        message: 'gone',
        serverCode: 'session_not_found',
      );
      final ended = sessions.lifecycle.firstWhere((e) => e is NexaSessionEnded);
      await sessions.end(reason: 'test');
      await ended;
      expect(sessions.current, isNull);
      expect(logs.lines.where((l) => l.$1 == NexaLogLevel.warning), isEmpty);
    });
  });

  group('coordinator', () {
    test('dropStale forgets only the current id and tells the host', () {
      final gone = <String>[];
      final c = ConversationCoordinator(installationId: 'inst')
        ..onStaleConversation = gone.add
        ..open('conv_a');
      c.dropStale('conv_other');
      expect(c.conversationId, 'conv_a');
      c.dropStale('conv_a');
      expect(c.conversationId, isNull);
      expect(c.resumePending, isFalse);
      expect(gone, ['conv_other', 'conv_a']);
      expect(c.isGone('conv_a'), isTrue);
    });

    test('a route still holding a gone id does not reopen it', () async {
      final client = await initMockClient();
      addTearDown(client.dispose);
      client.conversations
        ..open('conv_gone')
        ..dropStale('conv_gone')
        ..adopt('conv_new');
      await client.resumeConversation('conv_gone');
      expect(client.conversationId, 'conv_new');
    });
  });

  group('history cache', () {
    late InMemoryHistoryStore cache;
    setUp(() => cache = InMemoryHistoryStore());

    test('on start, rows the server no longer lists are dropped', () async {
      await cache.save([row('conv_kept'), row('conv_gone')]);
      final h = NexaHistoryController(
        NexaHistoryOptions(cache: cache, server: _Listing(['conv_kept'])),
      );
      await h.refresh();
      expect(h.cachedEntries.map((e) => e.conversationId), ['conv_kept']);
      expect((await cache.load()).map((e) => e.conversationId), ['conv_kept']);
    });

    test('with more pages, older rows are not judged yet', () async {
      await cache.save([
        row('conv_old', at: DateTime.utc(2025)),
        row('conv_gone', at: DateTime.utc(2026, 1, 20)),
      ]);
      final h = NexaHistoryController(
        NexaHistoryOptions(
          cache: cache,
          server: _Listing(['conv_x'], more: true),
        ),
      );
      await h.refresh();
      expect(h.cachedEntries.map((e) => e.conversationId).toSet(), {
        'conv_x',
        'conv_old',
      });
    });

    test('forgetConversation drops the row without a server call', () async {
      await cache.save([row('conv_a'), row('conv_b')]);
      final h = NexaHistoryController(
        NexaHistoryOptions(
          cache: cache,
          server: _Listing(['conv_a', 'conv_b']),
        ),
      );
      await h.refresh();
      await h.forgetConversation('conv_a');
      expect(h.entries.map((e) => e.conversationId), ['conv_b']);
      expect((await cache.load()).map((e) => e.conversationId), ['conv_b']);
    });
  });

  group('voice call (POST /v1/sdk/voice/sessions)', () {
    late MockRealtimeVoiceTransport voiceTransport;
    late MockVoiceProvisioner provisioner;
    late NexaClient client;

    tearDown(() => client.dispose());

    Future<NexaVoiceController> voice(List<String> newConversations) async {
      voiceTransport = MockRealtimeVoiceTransport();
      provisioner = MockVoiceProvisioner();
      client = await Nexa.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: fastMock(),
          voiceTransport: voiceTransport,
          voiceProvisioner: provisioner,
          permissionHandler: _Permissions(),
        ),
      );
      var i = 0;
      client.injector<SessionManager>()
        // ignore: deprecated_member_use_from_same_package
        ..conversationId = 'conv_stale'
        ..conversationProvider = () async => newConversations[i++];
      return client.voice;
    }

    test('one tap: the stale id is replaced and the call connects', () async {
      final v = await voice(['conv_fresh']);
      provisioner.unknownConversations.add('conv_stale');
      await v.start();
      await waitFor(
        () => v.state.value.phase == VoiceState.listening,
        reason: 'listening (now ${v.state.value.phase.name})',
      );
      expect(provisioner.createAttempts, 2);
      expect(provisioner.conversationIds.single, 'conv_fresh');
      expect(client.conversationId, 'conv_fresh');
    });

    test('the retry fails too: the normal error, one retry only', () async {
      final v = await voice(['conv_also_gone']);
      provisioner.unknownConversations.addAll({'conv_stale', 'conv_also_gone'});
      await v.start();
      await waitFor(() => v.state.value.error != null, reason: 'error');
      expect(provisioner.createAttempts, 2);
      expect(v.state.value.phase, isNot(VoiceState.listening));
    });
  });

  group('chat send (deleted on another device)', () {
    late MockChatTransport transport;
    late NexaClient client;

    tearDown(() => client.dispose());

    test('the message is sent after recovery, once', () async {
      transport = fastMock();
      client = await initMockClient(transport: transport);
      final ids = ['conv_1', 'conv_2', 'conv_3'];
      var i = 0;
      client.injector<SessionManager>()
        // ignore: deprecated_member_use_from_same_package
        ..conversationId = null
        ..conversationProvider = () async => ids[i++];
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(
        () => bloc.state.connection == ChatConnection.connected,
        reason: 'connected',
      );
      expect(transport.startedConversationIds.last, 'conv_1');
      // Deleted elsewhere.
      transport.unknownConversations.add('conv_1');
      bloc.add(const ChatMessageSent('hello'));
      await waitFor(
        () => transport.sentMessages.any((m) => m.text == 'hello'),
        reason: 'sent after recovery',
      );
      expect(transport.startedConversationIds.last, 'conv_2');
      expect(
        transport.sentMessages.where((m) => m.text == 'hello'),
        hasLength(1),
      );
      await waitFor(
        () => bloc.state.conversation.messages.any(
          (m) => m.text == 'hello' && m.status != MessageStatus.failed,
        ),
      );
    });
  });

  group('chat event stream reports a stale id', () {
    late MockChatTransport transport;
    late NexaClient client;

    tearDown(() => client.dispose());

    test('restarts once on a new conversation; sending works', () async {
      transport = fastMock();
      client = await initMockClient(transport: transport);
      final ids = ['conv_1', 'conv_2', 'conv_3'];
      var i = 0;
      client.injector<SessionManager>()
        // ignore: deprecated_member_use_from_same_package
        ..conversationId = null
        ..conversationProvider = () async => ids[i++];
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      transport.unknownConversations.add('conv_1');
      const gone = ServerException(
        statusCode: 404,
        message: 'gone',
        serverCode: 'conversation_not_found',
      );
      bloc.add(const ChatTransportFailed(gone));
      await waitFor(
        () => transport.startedConversationIds.last == 'conv_2',
        reason: 'restarted on a new conversation',
      );
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      bloc.add(const ChatMessageSent('after'));
      await waitFor(
        () => transport.sentMessages.any((m) => m.text == 'after'),
        reason: 'sent on the new session',
      );
      // A second stale report within a minute does not restart again.
      final starts = transport.startedConversationIds.length;
      bloc.add(const ChatTransportFailed(gone));
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(transport.startedConversationIds.length, starts);
    });
  });

  group('voice: stale chat session and gone voice session', () {
    late MockRealtimeVoiceTransport voiceTransport;
    late MockVoiceProvisioner provisioner;
    late MockChatTransport chat;
    late NexaClient client;

    tearDown(() => client.dispose());

    Future<NexaVoiceController> voice() async {
      voiceTransport = MockRealtimeVoiceTransport();
      provisioner = MockVoiceProvisioner();
      chat = fastMock();
      client = await Nexa.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: chat,
          voiceTransport: voiceTransport,
          voiceProvisioner: provisioner,
          permissionHandler: _Permissions(),
        ),
      );
      return client.voice;
    }

    test('session_not_found: a new chat session, same conversation, one '
        'tap', () async {
      final v = await voice();
      final sessions = client.injector<SessionManager>()
        // ignore: deprecated_member_use_from_same_package
        ..conversationId = 'conv_keep';
      final old = (await sessions.start()).sessionId;
      provisioner.unknownChatSessions.add(old);
      await v.start();
      await waitFor(
        () => v.state.value.phase == VoiceState.listening,
        reason: 'listening (now ${v.state.value.phase.name})',
      );
      expect(provisioner.createAttempts, 2);
      expect(provisioner.chatSessionIds.single, isNot(old));
      expect(provisioner.conversationIds.single, 'conv_keep');
    });

    for (final code in ['session_ended', 'session_expired']) {
      test('$code on voice create (a chat session continued after a '
          'restart that is over on the platform): a new chat session, same '
          'conversation, one tap', () async {
        final v = await voice();
        final sessions = client.injector<SessionManager>()
          // ignore: deprecated_member_use_from_same_package
          ..conversationId = 'conv_keep';
        final old = (await sessions.start()).sessionId;
        provisioner.overChatSessions[old] = code;
        await v.start();
        await waitFor(
          () => v.state.value.phase == VoiceState.listening,
          reason: 'listening (now ${v.state.value.phase.name})',
        );
        expect(provisioner.createAttempts, 2);
        expect(provisioner.chatSessionIds.single, isNot(old));
        expect(provisioner.conversationIds.single, 'conv_keep');
      });
    }

    test('voice_session_not_found after a drop: the call ended, not a '
        'network error', () async {
      final v = await voice();
      await v.start();
      await waitFor(() => v.state.value.phase == VoiceState.listening);
      provisioner.failStatusWith = const ServerException(
        statusCode: 404,
        message: 'gone',
        serverCode: 'voice_session_not_found',
      );
      voiceTransport.simulateRoomDeleted();
      await waitFor(
        () => !v.state.value.isActive,
        reason: 'over (now ${v.state.value.phase.name})',
      );
      expect(v.state.value.error, isNot(isA<NetworkException>()));
      expect(v.state.value.phase, VoiceState.ended);
    });
  });

  group('gateway stream for a deleted conversation just closes', () {
    late MockChatTransport transport;
    late NexaClient client;

    tearDown(() => client.dispose());

    test('repeated interruptions: probe, then recover once', () async {
      transport = fastMock();
      client = await initMockClient(
        transport: transport,
        config: testConfig(eventPollInterval: const Duration(seconds: 5)),
      );
      final ids = ['conv_1', 'conv_2'];
      var i = 0;
      final probed = <String>[];
      client.injector<SessionManager>()
        // ignore: deprecated_member_use_from_same_package
        ..conversationId = null
        ..conversationProvider = (() async => ids[i++])
        ..conversationGone = (String id) async {
          probed.add(id);
          return id == 'conv_1';
        };
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      const drop = TransportException(
        'Event stream interrupted.',
        retryable: true,
      );
      bloc.add(const ChatTransportFailed(drop)); // first: no probe yet
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(probed, isEmpty);
      bloc.add(const ChatTransportFailed(drop)); // repeated: probe
      await waitFor(
        () => transport.startedConversationIds.last == 'conv_2',
        reason: 'recovered on a new conversation',
      );
      expect(probed, ['conv_1']);
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
    });
  });
}
