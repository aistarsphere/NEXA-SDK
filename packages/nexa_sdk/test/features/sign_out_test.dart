// The host auth seam of the AMEER client contract: signed-out vs transient
// provider failures, signOut() (close sessions, clear credentials and every
// cached conversation datum on the device), resumeAuthentication().
import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_sdk/nexa_sdk.dart';
import 'package:nexa_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:nexa_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:nexa_sdk/src/features/chat/bloc/chat_state.dart';

import '../helpers.dart';

/// Scriptable host provider: `signedOut` / `failures` / a gate.
final class _HostProvider implements NexaAuthProvider {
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
    if (Nexa.isInitialized) await Nexa.instance.dispose();
    dir.deleteSync(recursive: true);
  });

  Future<NexaClient> init({
    NexaHistoryOptions? history,
    LabeebPendingStore? pending,
    NexaMediaStore? media,
    ChatTransport? transport,
  }) => Nexa.initialize(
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
        LabeebPendingState(
          calls: {
            'tc_1': LabeebPendingCall(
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
      await waitFor(() => bloc.state.connection == ChatConnection.disconnected);
      expect(bloc.state.conversation.messages, isEmpty);
      // Stopped renewing.
      await expectLater(client.startSession(), throwsA(_signedOutError()));
      expect(host.calls, callsBefore);
      await bloc.close();
    });

    test(
      'account switch: A signs out, B signs in on the same client',
      () async {
        final client = await init();
        await client.startSession();
        final a = client.conversationId;
        await client.signOut();
        client.resumeAuthentication();
        final b = await client.startSession();
        expect(b.sessionId.value, isNotEmpty);
        expect(client.authState.value, StarSphereAuthState.authenticated);
        expect(host.issued, 2, reason: 'a fresh credential for user B');
        if (a != null) expect(client.conversationId, isNot(a));
      },
    );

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
}
