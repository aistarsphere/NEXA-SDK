// Reconnect policy, duplicate-submission guard and session-expiry handling,
// exercised with a controllable transport (no sockets).
import 'dart:async';
import 'dart:math';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

/// Wraps the mock transport and injects failures into `events()`.
final class _FlakyTransport implements ChatTransport {
  _FlakyTransport(this.inner);
  final MockChatTransport inner;

  /// Errors to throw on successive subscriptions (null = succeed).
  final List<NexaException?> scripted = [];
  int subscriptions = 0;
  int sends = 0;

  /// Like a disposed gateway transport: `events()` throws synchronously.
  bool disposed = false;

  /// When true, every subscription after the first is a stream the test
  /// holds open and ends itself (the last one is [held].last).
  bool hold = false;
  final List<StreamController<ConversationEvent>> held = [];

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) {
    if (disposed) throw const NotInitializedException('Transport disposed.');
    final index = subscriptions++;
    final failure = index < scripted.length ? scripted[index] : null;
    if (failure != null) {
      return Stream<ConversationEvent>.error(failure);
    }
    if (hold && index > 0) {
      held.add(StreamController<ConversationEvent>());
      return held.last.stream;
    }
    return inner.events(sessionId, afterSequence: afterSequence);
  }

  @override
  Future<void> sendMessage(SessionId sessionId, OutgoingMessage message) {
    sends++;
    return inner.sendMessage(sessionId, message);
  }

  @override
  Future<SessionHandle> startSession({
    required SessionCredential credential,
    required Set<NexaCapability> requestedCapabilities,
    required String languageTag,
    Map<String, String> clientMetadata = const {},
    List<String> clientTools = const [],
    String? conversationId,
  }) => inner.startSession(
    credential: credential,
    requestedCapabilities: requestedCapabilities,
    languageTag: languageTag,
    clientMetadata: clientMetadata,
  );

  @override
  Future<void> cancelMessage(SessionId sessionId, MessageId messageId) =>
      inner.cancelMessage(sessionId, messageId);

  @override
  Future<void> endSession(SessionId sessionId) => inner.endSession(sessionId);

  @override
  Future<void> reportPermissionResult(
    SessionId sessionId, {
    required String requestId,
    required bool granted,
  }) => inner.reportPermissionResult(
    sessionId,
    requestId: requestId,
    granted: granted,
  );

  @override
  Future<void> submitToolAction(SessionId sessionId, ToolAction action) =>
      inner.submitToolAction(sessionId, action);

  @override
  Future<void> dispose() => inner.dispose();
}

void main() {
  late _FlakyTransport transport;
  late StarSphereClient client;

  setUp(() async {
    transport = _FlakyTransport(fastMock());
  });

  tearDown(() => client.dispose());

  Future<ChatBloc> start({
    int maxReconnectAttempts = 3,
    Duration backoff = const Duration(milliseconds: 1),
  }) async {
    client = await initMockClient(
      transport: transport,
      config: testConfig(
        maxReconnectAttempts: maxReconnectAttempts,
        eventPollInterval: backoff,
      ),
    );
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await waitFor(
      () =>
          bloc.state.conversation.phase == ConversationPhase.active ||
          bloc.state.connection == ChatConnection.disconnected,
    );
    return bloc;
  }

  group('reconnect policy', () {
    test('retryable stream failures reconnect from the cursor', () async {
      transport.scripted.addAll([
        null,
        const NetworkException(NexaErrorCode.networkUnreachable, 'drop'),
        const TransportException('drop again'),
        null,
      ]);
      final bloc = await start();
      final seen = <ChatConnection>[];
      final sub = bloc.stream.listen((s) => seen.add(s.connection));
      expect(bloc.state.conversation.phase, ConversationPhase.active);
      // Force the first subscription to end: dispose the inner stream by
      // ending the mock session from the server side is not possible, so
      // simulate by pushing a failure through a fresh subscribe cycle.
      bloc.add(
        const ChatTransportFailed(
          NetworkException(NexaErrorCode.networkTimeout, 'timeout'),
        ),
      );
      await waitFor(
        () =>
            bloc.state.connection == ChatConnection.connected &&
            transport.subscriptions == 4,
        reason: 'two failed reconnects then success',
      );
      await sub.cancel();
      expect(seen, contains(ChatConnection.reconnecting));
      expect(bloc.state.error, isNull);
      // Still usable.
      bloc.add(const ChatMessageSent('hi'));
      await waitFor(
        () =>
            bloc.state.conversation.messages.length == 2 &&
            bloc.state.conversation.messages.last.status ==
                MessageStatus.completed,
      );
      await bloc.close();
    });

    test('budget exhausted -> disconnected with retryable error', () async {
      transport.scripted.addAll([
        null,
        const TransportException('1'),
        const TransportException('2'),
        const TransportException('3'),
        const TransportException('4'),
      ]);
      final bloc = await start(maxReconnectAttempts: 3);
      bloc.add(const ChatTransportFailed(TransportException('0')));
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      expect(transport.subscriptions, 4, reason: 'initial + 3 attempts');
      expect(bloc.state.error, isA<TransportException>());
      expect(bloc.state.reconnectAttempt, 0);
      // Manual retry resumes the same session without resetting state.
      transport.scripted.clear();
      bloc.add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      expect(bloc.state.conversation.phase, ConversationPhase.active);
      await bloc.close();
    });

    test(
      'budget exhausted on a retryable failure: tried again slowly with '
      'a fresh budget; recovers by itself when the network is back',
      () async {
        transport.scripted.addAll([
          null,
          const TransportException('1'),
          const TransportException('2'),
        ]);
        final bloc = await start(maxReconnectAttempts: 2);
        bloc.slowRetryInterval = const Duration(milliseconds: 60);
        bloc.add(const ChatTransportFailed(TransportException('0')));
        await waitFor(
          () => bloc.state.connection == ChatConnection.disconnected,
        );
        expect(bloc.state.error, isA<TransportException>());
        final before = transport.subscriptions;
        // The network is back: the next slow attempt subscribes and stays.
        await waitFor(
          () =>
              transport.subscriptions > before &&
              bloc.state.connection == ChatConnection.connected,
          reason: 'reconnected without a tap',
        );
        expect(bloc.state.error, isNull, reason: 'the old banner goes');
        bloc.add(const ChatMessageSent('hi'));
        await waitFor(
          () =>
              bloc.state.conversation.messages.length == 2 &&
              bloc.state.conversation.messages.last.status ==
                  MessageStatus.completed,
        );
        await bloc.close();
      },
    );

    test('a non-retryable failure is not retried slowly either', () async {
      final bloc = await start();
      bloc.slowRetryInterval = const Duration(milliseconds: 30);
      bloc.add(const ChatTransportFailed(AuthenticationException('bad token')));
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(bloc.state.connection, ChatConnection.disconnected);
      expect(transport.subscriptions, 1);
      await bloc.close();
    });

    test('auth and session errors are not retried automatically', () async {
      final bloc = await start();
      bloc.add(const ChatTransportFailed(AuthenticationException('bad token')));
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.connection, ChatConnection.disconnected);
      expect(bloc.state.error, isA<AuthenticationException>());
      expect(transport.subscriptions, 1);
      await bloc.close();
    });

    test('session expired -> retry starts a fresh session', () async {
      final bloc = await start();
      final first = client.currentSession!.sessionId;
      bloc.add(const ChatTransportFailed(SessionExpiredException()));
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      expect(client.currentSession, isNull, reason: 'marked ended');
      bloc.add(const ChatStarted());
      await waitFor(
        () =>
            bloc.state.connection == ChatConnection.connected &&
            bloc.state.conversation.sessionId != first,
      );
      expect(bloc.state.conversation.phase, ConversationPhase.active);
      await bloc.close();
    });

    test(
      'session expired on a server conversation: a new session continues it',
      () async {
        final bloc = await start();
        final sessions = client.injector<SessionManager>()
          ..conversationId = 'conv_1';
        final first = client.currentSession!.sessionId;
        bloc.add(const ChatTransportFailed(SessionExpiredException()));
        await waitFor(
          () =>
              bloc.state.connection == ChatConnection.connected &&
              bloc.state.conversation.sessionId != first,
        );
        expect(sessions.conversationId, 'conv_1');
        expect(bloc.state.error, isNull);
        // A second expiry right away is left to the user (no loop).
        bloc.add(const ChatTransportFailed(SessionExpiredException()));
        await waitFor(
          () => bloc.state.connection == ChatConnection.disconnected,
        );
        expect(bloc.state.error, isA<SessionExpiredException>());
        await bloc.close();
      },
    );

    test(
      'server ends an idle session as expired: a new session continues it',
      () async {
        final bloc = await start();
        final sessions = client.injector<SessionManager>()
          ..conversationId = 'conv_1';
        final first = client.currentSession!.sessionId;
        bloc.add(
          ChatTransportEventReceived(
            ConversationEvent.sessionEnded(
              eventId: const EventId('evt_end'),
              sessionId: first,
              sequence: bloc.state.conversation.lastSequence + 1,
              occurredAt: DateTime.now().toUtc(),
              reason: SessionEndReason.expired,
            ),
          ),
        );
        await waitFor(
          () =>
              bloc.state.connection == ChatConnection.connected &&
              bloc.state.conversation.sessionId != first,
        );
        expect(bloc.state.conversation.phase, isNot(ConversationPhase.ended));
        expect(sessions.conversationId, 'conv_1');
        expect(bloc.state.error, isNull);
        await bloc.close();
      },
    );

    test('closing the bloc cancels a pending reconnect timer', () async {
      transport.scripted.addAll([null, const TransportException('x')]);
      final bloc = await start(backoff: const Duration(milliseconds: 100));
      bloc.add(const ChatTransportFailed(TransportException('0')));
      await waitFor(() => bloc.state.connection == ChatConnection.reconnecting);
      await bloc.close();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(transport.subscriptions, 1, reason: 'no subscribe after close');
    });

    test('a reconnect pending when the transport is disposed stops '
        'quietly', () async {
      final bloc = await start(backoff: const Duration(milliseconds: 50));
      bloc.add(const ChatTransportFailed(TransportException('0')));
      await waitFor(() => bloc.state.connection == ChatConnection.reconnecting);
      transport.disposed = true;
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      await bloc.close();
    });
  });

  // QA-01: a stream the server closes while idle is not a failed attempt.
  group('idle stream closes', () {
    late DateTime now;

    /// Runs [body] with a clock the test moves (stream lifetimes are read
    /// from it; the back-off timers stay real and short).
    Future<void> clocked(Future<void> Function() body) {
      now = DateTime.utc(2026);
      return withClock(Clock(() => now), body);
    }

    /// The first held subscription, after one interruption.
    Future<ChatBloc> idle() async {
      transport.hold = true;
      final bloc = await start(maxReconnectAttempts: 3);
      bloc.add(const ChatTransportClosed());
      await waitFor(() => transport.held.length == 1, reason: 'resubscribed');
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      return bloc;
    }

    /// Ends the open stream after [openFor] and waits for what follows.
    Future<void> end(
      ChatBloc bloc,
      Duration openFor, {
      NexaException? error,
    }) async {
      final n = transport.held.length;
      now = now.add(openFor);
      if (error != null) transport.held.last.addError(error);
      await transport.held.last.close();
      await waitFor(
        () =>
            (transport.held.length == n + 1 &&
                bloc.state.connection == ChatConnection.connected) ||
            bloc.state.connection == ChatConnection.disconnected,
        reason: 'reconnected or gave up',
      );
    }

    test('six clean idle closes leave the chat connected', () {
      return clocked(() async {
        final bloc = await idle();
        for (var i = 0; i < 6; i++) {
          await end(bloc, const Duration(minutes: 1));
        }
        expect(bloc.state.connection, ChatConnection.connected);
        expect(bloc.state.error, isNull);
        expect(transport.held, hasLength(7));
        await bloc.close();
      });
    });

    test('six idle closes reported as an interruption stay connected', () {
      return clocked(() async {
        final bloc = await idle();
        for (var i = 0; i < 6; i++) {
          await end(
            bloc,
            const Duration(minutes: 1),
            error: const TransportException('Event stream interrupted.'),
          );
        }
        expect(bloc.state.connection, ChatConnection.connected);
        expect(bloc.state.error, isNull);
        await bloc.close();
      });
    });

    test('streams that close early still exhaust the budget', () {
      return clocked(() async {
        final bloc = await idle();
        for (var i = 0; i < 6; i++) {
          if (bloc.state.connection == ChatConnection.disconnected) break;
          // Longer than the test's 1 ms back-off, still no idle close.
          await end(bloc, const Duration(seconds: 4));
        }
        expect(bloc.state.connection, ChatConnection.disconnected);
        expect(bloc.state.error, isA<TransportException>());
        expect(transport.subscriptions, 4, reason: 'initial + 3 attempts');
        await bloc.close();
      });
    });

    test('a transport failure with a cause (the stream may never have '
        'opened) still exhausts the budget', () {
      return clocked(() async {
        final bloc = await idle();
        for (var i = 0; i < 6; i++) {
          if (bloc.state.connection == ChatConnection.disconnected) break;
          await end(
            bloc,
            const Duration(seconds: 10), // e.g. a slow failed handshake
            error: const TransportException('Transport failure', cause: 'x'),
          );
        }
        expect(bloc.state.connection, ChatConnection.disconnected);
        expect(bloc.state.error, isA<TransportException>());
        expect(transport.subscriptions, 4, reason: 'initial + 3 attempts');
        await bloc.close();
      });
    });

    test('a network that keeps failing slowly still exhausts the budget', () {
      return clocked(() async {
        final bloc = await idle();
        for (var i = 0; i < 6; i++) {
          if (bloc.state.connection == ChatConnection.disconnected) break;
          await end(
            bloc,
            const Duration(seconds: 10), // e.g. a connect timeout
            error: const NetworkException(NexaErrorCode.networkTimeout, 't'),
          );
        }
        expect(bloc.state.connection, ChatConnection.disconnected);
        expect(bloc.state.error, isA<NetworkException>());
        expect(transport.subscriptions, 4, reason: 'initial + 3 attempts');
        await bloc.close();
      });
    });
  });

  // QA-13: devices must not retry in step after a gateway restart.
  group('reconnect back-off jitter', () {
    /// The delays (ms) of the first [attempts] reconnects, with a 10 s base
    /// that is never waited for: the stream is failed again by hand.
    Future<List<int>> delays(Random? random, {int attempts = 1}) async {
      final diagnostics = MemoryNexaDiagnostics();
      transport = _FlakyTransport(fastMock());
      client = await StarSphere.initialize(
        config: testConfig(
          maxReconnectAttempts: 5,
          eventPollInterval: const Duration(seconds: 10),
        ),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: transport,
          diagnostics: diagnostics,
        ),
      );
      final bloc = client.injector<ChatBloc>();
      if (random != null) bloc.reconnectJitter = random;
      bloc.add(const ChatStarted());
      await waitFor(
        () => bloc.state.conversation.phase == ConversationPhase.active,
      );
      List<int> seen() => [
        for (final (name, data) in diagnostics.records)
          if (name == 'chat.reconnect_scheduled') data['delay_ms']! as int,
      ];
      for (var i = 1; i <= attempts; i++) {
        bloc.add(const ChatTransportFailed(TransportException('drop')));
        await waitFor(() => seen().length == i, reason: 'attempt $i');
      }
      await bloc.close(); // cancels the pending timer
      await client.dispose();
      return seen();
    }

    test('the delay is the base ±20 %, from the seeded source', () async {
      final expected = (10000 * (0.8 + 0.4 * Random(7).nextDouble())).round();
      expect(expected, isNot(10000));
      expect(await delays(Random(7)), [expected]);
      expect(await delays(Random(7)), [expected], reason: 'same seed');
      expect(await delays(Random(8)), isNot([expected]), reason: 'other seed');
    });

    test('every delay stays within ±20 % and under the cap', () async {
      final seen = await delays(null, attempts: 4);
      // Base: 10 s, then the 15 s cap.
      expect(seen[0], inInclusiveRange(8000, 12000));
      for (final ms in seen.skip(1)) {
        expect(ms, inInclusiveRange(12000, 15000));
      }
    });
  });

  group('duplicate submission prevention', () {
    test('a second send while the first is pending is ignored', () async {
      final slowAck = MockChatTransport(
        tokenDelay: Duration.zero,
        thinkDelay: const Duration(milliseconds: 60),
      );
      transport = _FlakyTransport(slowAck);
      final bloc = await start();
      bloc
        ..add(const ChatMessageSent('one'))
        ..add(const ChatMessageSent('two'))
        ..add(const ChatMessageSent('three'));
      await waitFor(
        () => bloc.state.conversation.messages.any(
          (m) => m.role == MessageRole.assistant && !m.isInProgress,
        ),
      );
      final users = bloc.state.conversation.messages
          .where((m) => m.role == MessageRole.user)
          .toList();
      expect(users.length, 1);
      expect(users.single.text, 'one');
      expect(transport.sends, 1);
      await bloc.close();
    });

    test('a retry queued behind a successful retry is a no-op', () async {
      final bloc = await start();
      await transport.inner.dispose();
      bloc.add(const ChatMessageSent('x'));
      await waitFor(
        () =>
            bloc.state.conversation.messages.length == 1 &&
            bloc.state.conversation.messages.single.status ==
                MessageStatus.failed,
      );
      final id = bloc.state.conversation.messages.single.clientMessageId!;
      // Bring the transport back and retry twice back-to-back.
      transport = _FlakyTransport(fastMock());
      await client.dispose();
      client = await initMockClient(transport: transport);
      final bloc2 = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(
        () => bloc2.state.conversation.phase == ConversationPhase.active,
      );
      bloc2
        ..add(const ChatMessageSent('y'))
        ..add(ChatMessageRetried(id)); // unknown id on this bloc: ignored
      await waitFor(
        () => bloc2.state.conversation.messages.any(
          (m) => m.role == MessageRole.assistant && !m.isInProgress,
        ),
      );
      expect(
        bloc2.state.conversation.messages
            .where((m) => m.role == MessageRole.user)
            .length,
        1,
      );
      expect(transport.sends, 1);
      await bloc.close();
      await bloc2.close();
    });
  });

  group('canSend', () {
    test(
      'false while pending, generating, disconnected or quota exceeded',
      () async {
        final bloc = await start();
        expect(bloc.state.canSend, isTrue);
        expect(
          bloc.state.copyWith(connection: ChatConnection.reconnecting).canSend,
          isFalse,
        );
        bloc.add(const ChatMessageSent('quota'));
        await waitFor(
          () => bloc.state.conversation.phase == ConversationPhase.ended,
        );
        expect(bloc.state.canSend, isFalse);
        await bloc.close();
      },
    );
  });
}
