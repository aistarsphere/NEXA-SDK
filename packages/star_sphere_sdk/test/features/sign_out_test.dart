// The host auth seam of the AMEER client contract: signed-out vs transient
// provider failures, signOut() (close sessions, clear credentials and every
// cached conversation datum on the device), resumeAuthentication().
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

/// Scriptable host provider: `signedOut` / `failures` / a gate.
final class _HostProvider implements StarSphereAuthProvider {
  bool signedOut = false;
  int transientFailures = 0;
  Completer<void>? gate;
  int calls = 0;
  int issued = 0;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    calls++;
    final g = gate;
    if (g != null) await g.future;
    if (signedOut) {
      throw const StarSphereSignedOutException('session_expired');
    }
    if (transientFailures > 0) {
      transientFailures--;
      throw const SocketException('star_sphere_unavailable');
    }
    issued++;
    return SessionCredential(
      token: 'tok_$issued',
      expiresAt: clock.now().add(const Duration(minutes: 15)),
    );
  }
}

/// Answers every request 401 and calls [onRequest] first.
final class _Always401 implements HttpClientAdapter {
  _Always401(this.onRequest);
  final void Function() onRequest;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    onRequest();
    return ResponseBody.fromString(
      jsonEncode({
        'error': {'code': 'invalid_token', 'message': 'revoked'},
      }),
      401,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

Matcher _signedOutError() => isA<AuthenticationException>()
    .having((e) => e.signedOut, 'signedOut', isTrue)
    .having((e) => e.retryable, 'retryable', isFalse);

void main() {
  late Directory dir;
  late _HostProvider host;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('nexa_signout');
    host = _HostProvider();
  });
  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<StarSphereClient> init({
    NexaHistoryOptions? history,
    StarSpherePendingStore? pending,
    NexaMediaStore? media,
    ChatTransport? transport,
  }) => StarSphere.initialize(
    config: testConfig(),
    auth: host,
    overrides: NexaOverrides(
      chatTransport: transport ?? fastMock(),
      authRetryDelays: const [Duration.zero, Duration.zero],
    ),
    history: history,
    pendingStore: pending,
    clientTools: NexaClientToolOptions(
      mediaStore: media ?? NexaMediaStore(root: Directory('${dir.path}/m')),
    ),
  );

  group('signed-out vs transient', () {
    test('signed-out: no retry, stop renewing, signedOut state', () async {
      final client = await init();
      expect(client.authState.value, StarSphereAuthState.unknown);
      host.signedOut = true;
      await expectLater(client.startSession(), throwsA(_signedOutError()));
      expect(host.calls, 1);
      expect(client.authState.value, StarSphereAuthState.signedOut);
      // Latched: nothing asks the provider again.
      await expectLater(client.startSession(), throwsA(_signedOutError()));
      await expectLater(
        client.api.conversations(),
        throwsA(_signedOutError()),
        reason: 'REST through Dio keeps the type (not a TransportException)',
      );
      expect(host.calls, 1);
      // The host signed the user in again.
      host.signedOut = false;
      client.resumeAuthentication();
      expect(client.authState.value, StarSphereAuthState.unknown);
      await client.startSession();
      expect(client.authState.value, StarSphereAuthState.authenticated);
      expect(host.calls, 2);
    });

    test('transient: retried with back-off, the session starts', () async {
      final client = await init();
      host.transientFailures = 2;
      final handle = await client.startSession();
      expect(handle.sessionId.value, isNotEmpty);
      expect(host.calls, 3);
      expect(client.authState.value, StarSphereAuthState.authenticated);
    });

    test(
      'transient: exhausted retries are retryable, not signed out',
      () async {
        final client = await init();
        host.transientFailures = 10;
        await expectLater(
          client.startSession(),
          throwsA(
            isA<AuthenticationException>()
                .having((e) => e.retryable, 'retryable', isTrue)
                .having((e) => e.signedOut, 'signedOut', isFalse),
          ),
        );
        expect(host.calls, 3);
        expect(client.authState.value, isNot(StarSphereAuthState.signedOut));
      },
    );

    test('provider-reported sign-out closes the open chat', () async {
      final client = await init();
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      expect(client.currentSession, isNotNull);
      // The cached credential expires; the renewal reports signed out.
      host.signedOut = true;
      await expectLater(
        client.injector<CredentialManager>().forceRefresh(),
        throwsA(_signedOutError()),
      );
      await waitFor(() => client.currentSession == null);
      await waitFor(
        () => bloc.state.error is AuthenticationException,
        reason: 'the chat shows the signed-out state',
      );
      expect(bloc.state.connection, ChatConnection.disconnected);
      await bloc.close();
    });
  });

  group('signOut()', () {
    test('closes the session and clears every on-device trace', () async {
      final historyFile = File('${dir.path}/history_acct.json');
      final cache = JsonFileHistoryStore(historyFile);
      await cache.save([
        NexaHistoryEntry(
          id: 'h_1',
          kind: NexaHistoryKind.chat,
          sessionId: 'cnv_A',
          startedAt: DateTime.utc(2026),
          updatedAt: DateTime.utc(2026),
          messages: [
            NexaHistoryMessage(
              fromUser: true,
              text: 'user A secret',
              at: DateTime.utc(2026),
            ),
          ],
        ),
      ]);
      final pending = JsonFilePendingStore.forAccount(dir, 'acct');
      await pending.save(
        'cnv_A',
        StarSpherePendingState(
          calls: {
            'tc_1': StarSpherePendingCall(
              sessionId: 'ses_A',
              status: 'awaiting_approval',
              seenAt: DateTime.now().toUtc(),
            ),
          },
        ),
      );
      final media = NexaMediaStore(root: Directory('${dir.path}/media'));
      final photo = File('${dir.path}/photo.jpg')..writeAsBytesSync([1, 2, 3]);
      await media.importImage(
        photo.path,
        origin: NexaAttachmentOrigin.captured,
      );
      expect(await media.count(), 1);
      // A shared / played asset left in the SDK temp directory.
      SdkTempFiles.root = dir;
      final shared = await SdkTempFiles.file('nexa_share_ast_1');
      shared.writeAsBytesSync([1]);
      addTearDown(() => SdkTempFiles.root = null);

      final client = await init(
        history: NexaHistoryOptions(cache: cache),
        pending: pending,
        media: media,
      );
      await client.history!.refresh();
      expect(client.history!.entries, hasLength(1));
      await client.startSession();
      client.conversations.open('cnv_A');
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      final callsBefore = host.calls;

      await client.signOut();

      expect(client.currentSession, isNull);
      expect(client.conversationId, isNull);
      expect(client.authState.value, StarSphereAuthState.signedOut);
      expect(client.injector<CredentialManager>().current, isNull);
      expect(client.history!.entries, isEmpty);
      expect(historyFile.existsSync(), isFalse, reason: 'history cache');
      expect(pending.file.existsSync(), isFalse, reason: 'pending store');
      expect(await media.count(), 0, reason: 'captured media');
      expect(shared.existsSync(), isFalse, reason: 'SDK temp files');
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      expect(bloc.state.conversation.messages, isEmpty);
      // Stopped renewing.
      await expectLater(client.startSession(), throwsA(_signedOutError()));
      expect(host.calls, callsBefore);
      await bloc.close();
    });

    test('account switch: B gets a fresh credential and session', () async {
      final client = await init();
      final a = await client.startSession();
      await client.signOut();
      client.resumeAuthentication();
      final b = await client.startSession();
      expect(b.sessionId, isNot(a.sessionId));
      expect(client.authState.value, StarSphereAuthState.authenticated);
      expect(host.issued, 2, reason: 'a fresh credential for user B');
      // Conversation ids: conversation_restore_integration_test.
    });

    test('a session start in flight during signOut is discarded', () async {
      final client = await init();
      host.gate = Completer<void>();
      final starting = client.startSession();
      final out = client.signOut();
      host.gate!.complete();
      await out;
      await expectLater(starting, throwsA(isA<NexaException>()));
      expect(client.currentSession, isNull);
      expect(client.injector<CredentialManager>().current, isNull);
    });

    test('concurrent calls share one run; safe to repeat', () async {
      final client = await init();
      await client.startSession();
      await Future.wait([client.signOut(), client.signOut()]);
      await client.signOut();
      expect(client.authState.value, StarSphereAuthState.signedOut);
    });
  });

  group('changed auth paths', () {
    test('gateway 401 → forced refresh → host says signed out', () async {
      final client = await init();
      final adapter = _Always401(() => host.signedOut = true);
      client.injector<Dio>().httpClientAdapter = adapter;
      await expectLater(client.api.conversations(), throwsA(_signedOutError()));
      expect(adapter.requests, 1, reason: 'no retry without a credential');
      expect(host.calls, 2, reason: 'first token, then the forced refresh');
      expect(client.authState.value, StarSphereAuthState.signedOut);
    });

    test(
      'chat reconnects after a transient auth failure, not after signed-out',
      () async {
        final client = await init();
        final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
        await waitFor(() => bloc.state.connection == ChatConnection.connected);
        bloc.add(
          const ChatTransportFailed(
            AuthenticationException('provider 503', retryable: true),
          ),
        );
        await waitFor(
          () =>
              bloc.state.connection == ChatConnection.reconnecting ||
              bloc.state.reconnectAttempt > 0,
          reason: 'transient: automatic reconnect',
        );
        await waitFor(() => bloc.state.connection == ChatConnection.connected);
        bloc.add(
          const ChatTransportFailed(
            AuthenticationException('signed out', signedOut: true),
          ),
        );
        await waitFor(
          () => bloc.state.connection == ChatConnection.disconnected,
          reason: 'signed out: no automatic reconnect',
        );
        expect(bloc.state.reconnectAttempt, 0);
        await bloc.close();
      },
    );
  });

  test('signOut ends a live voice call and forgets its transcript', () async {
    final transport = MockRealtimeVoiceTransport();
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: host,
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: _Allow(),
      ),
      clientTools: NexaClientToolOptions(
        mediaStore: NexaMediaStore(root: Directory('${dir.path}/m')),
      ),
    );
    final voice = client.voice;
    await voice.start();
    await waitFor(
      () => voice.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    await transport.scriptedTurn(userText: 'private words');
    await waitFor(() => voice.state.value.transcript.isNotEmpty);
    await client.signOut();
    expect(voice.state.value.isActive, isFalse);
    expect(voice.state.value.endReason, 'signed_out');
    expect(voice.state.value.transcript, isEmpty);
    expect(client.authState.value, StarSphereAuthState.signedOut);
  });

  group('server_ended re-checks the credential once', () {
    Future<(StarSphereClient, MockChatTransport, ChatBloc)> connected() async {
      final mock = fastMock();
      final client = await init(transport: mock);
      final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
      await waitFor(() => bloc.state.connection == ChatConnection.connected);
      expect(host.calls, 1);
      return (client, mock, bloc);
    }

    Future<void> serverEnds(
      StarSphereClient client,
      MockChatTransport mock,
      SessionEndReason reason,
    ) async {
      final ended = client.lifecycle.firstWhere(
        (e) => e is NexaSessionEnded && e.reason == reason.name,
      );
      mock.endFromServer(client.currentSession!.sessionId, reason);
      await ended;
    }

    test('provider says signed out: signedOut within one tick', () async {
      final (client, mock, bloc) = await connected();
      host.signedOut = true; // the platform revoked the subject
      await serverEnds(client, mock, SessionEndReason.serverEnded);
      await Future<void>.delayed(Duration.zero);
      expect(client.authState.value, StarSphereAuthState.signedOut);
      expect(host.calls, 2, reason: 'exactly one re-check');
      await waitFor(
        () => bloc.state.error is AuthenticationException,
        reason: 'the chat shows the signed-out state',
      );
      expect(client.currentSession, isNull);
      await bloc.close();
    });

    test('provider OK: nothing changes beyond today', () async {
      final (client, mock, bloc) = await connected();
      await serverEnds(client, mock, SessionEndReason.serverEnded);
      await Future<void>.delayed(Duration.zero);
      await waitFor(() => host.calls == 2, reason: 'one re-check');
      expect(client.authState.value, StarSphereAuthState.authenticated);
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      expect(bloc.state.conversation.phase, ConversationPhase.ended);
      expect(bloc.state.conversation.endReason, SessionEndReason.serverEnded);
      expect(bloc.state.error, isNull);
      await bloc.close();
    });

    for (final reason in [
      SessionEndReason.userEnded,
      SessionEndReason.expired,
      SessionEndReason.quotaExceeded,
    ]) {
      test('no re-check for ${reason.name}', () async {
        final (client, mock, bloc) = await connected();
        host.signedOut = true; // would be noticed if the provider were asked
        await serverEnds(client, mock, reason);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        expect(host.calls, 1);
        expect(client.authState.value, StarSphereAuthState.authenticated);
        await bloc.close();
      });
    }
  });
}
