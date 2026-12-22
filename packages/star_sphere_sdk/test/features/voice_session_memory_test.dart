// A call that dies with its process (force-stop, crash) leaves its voice
// session open on the platform, which then refuses the next call with
// `429 rate_limited` until the session expires there (reproduced on a
// device 2026-12-02). The client remembers the open voice session (ids
// only, per account) and ends it before the next call is created.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

/// The mock provisioner with a log of the calls in order and a DELETE that
/// can fail (network) or never answer.
final class _Provisioner implements VoiceProvisioner {
  final inner = MockVoiceProvisioner();
  final log = <String>[];

  /// Ids whose DELETE cannot be made (answers null, as on a network error).
  final unreachable = <String>{};

  /// The next create is refused: too many open sessions.
  bool refuseOnce = false;

  /// Ids whose DELETE never answers.
  final hanging = <String>{};

  @override
  Future<VoiceGrant> create({
    required String languageTag,
    SessionId? chatSessionId,
    String? conversationId,
    List<String> clientTools = const [],
    List<String> requestedCapabilities = const [],
    String? invitationId,
  }) {
    log.add('create');
    if (refuseOnce) {
      refuseOnce = false;
      return Future.error(const RateLimitedException());
    }
    return inner.create(
      languageTag: languageTag,
      chatSessionId: chatSessionId,
      conversationId: conversationId,
      clientTools: clientTools,
      requestedCapabilities: requestedCapabilities,
    );
  }

  @override
  Future<VoiceSessionStatus?> end(String voiceSessionId) {
    log.add('end:$voiceSessionId');
    if (hanging.contains(voiceSessionId)) return Completer<Never>().future;
    if (unreachable.contains(voiceSessionId)) return Future.value();
    return inner.end(voiceSessionId);
  }

  @override
  Future<VoiceGrant> refreshToken(VoiceGrant grant) =>
      inner.refreshToken(grant);

  @override
  Future<VoiceSessionStatus> status(String voiceSessionId) =>
      inner.status(voiceSessionId);

  @override
  Future<VoiceEffectiveConfig> effectiveConfig(String voiceSessionId) =>
      inner.effectiveConfig(voiceSessionId);
}

StarSphereOpenVoiceSession _open(
  String id, {
  Duration left = const Duration(minutes: 5),
}) => StarSphereOpenVoiceSession(
  voiceSessionId: id,
  endsBy: DateTime.now().add(left),
);

void main() {
  late _Provisioner provisioner;
  late MockRealtimeVoiceTransport transport;
  late InMemoryVoiceSessionStore store;

  Future<StarSphereClient> launch({
    NexaVoiceOptions options = const NexaVoiceOptions(),
    MockChatTransport? chat,
  }) async {
    transport = MockRealtimeVoiceTransport();
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      voiceOptions: options,
      voiceSessionStore: store,
      overrides: NexaOverrides(
        chatTransport: chat ?? fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(() async {
      if (StarSphere.isInitialized) await client.dispose();
    });
    return client;
  }

  Future<void> live(NexaVoiceController v) => waitFor(
    () => v.state.value.phase == VoiceState.listening,
    reason: 'listening',
  );

  Future<List<String>> remembered() async => [
    for (final s in await store.read()) s.voiceSessionId,
  ];

  setUp(() {
    provisioner = _Provisioner();
    store = InMemoryVoiceSessionStore();
  });

  test('a created call is remembered; a clean end forgets it', () async {
    final client = await launch();
    await client.voice.start();
    await live(client.voice);
    expect(await remembered(), ['vs_mock_1']);
    final entry = (await store.read()).single;
    // The platform ends the call by `limits.max_seconds` at the latest.
    expect(
      entry.endsBy.isAfter(DateTime.now().add(const Duration(seconds: 600))),
      isTrue,
    );

    await client.voice.end();
    await client.voice.whenIdle();
    await waitFor(() => provisioner.log.contains('end:vs_mock_1'));
    await settle();
    expect(await remembered(), isEmpty);
  });

  test('J: process death, then a new launch: the remembered voice session '
      'is DELETEd once, then one create', () async {
    // Launch 1: a call, then the process dies (nothing runs: no end, no
    // dispose). The store is all that is left.
    final first = await launch();
    await first.voice.start();
    await live(first.voice);
    expect(await remembered(), ['vs_mock_1']);
    final kept = await store.read();
    await first.dispose(); // frees the test's singleton...
    await store.write(kept); // ...but the dead process cleared nothing
    provisioner.log.clear();

    // Launch 2.
    final second = await launch();
    await second.voice.start();
    await live(second.voice);
    expect(provisioner.log, ['end:vs_mock_1', 'create']);
    expect(await remembered(), [second.voice.currentGrant!.voiceSessionId]);
    expect(transport.grants, hasLength(1));
  });

  test('J: the create still answers 429 rate_limited: the typed error with '
      'its retry-after, one create, no loop', () async {
    store = InMemoryVoiceSessionStore([_open('vs_dead')]);
    provisioner.inner.failCreateWith = const RateLimitedException(
      retryAfter: Duration(seconds: 30),
    );
    final client = await launch();
    final errors = <NexaVoiceErrorOccurred>[];
    final sub = client.voice.events
        .where((e) => e is NexaVoiceErrorOccurred)
        .cast<NexaVoiceErrorOccurred>()
        .listen(errors.add);
    addTearDown(sub.cancel);

    await client.voice.start();
    await waitFor(() => client.voice.state.value.error != null);
    await settle(100);
    final error = client.voice.state.value.error;
    expect(error, isA<RateLimitedException>());
    expect((error! as RateLimitedException).retryAfter?.inSeconds, 30);
    expect(client.voice.state.value.isActive, isFalse);
    expect(provisioner.log, ['end:vs_dead', 'create']);
    expect(errors, hasLength(1));
  });

  test('too many open sessions: a reply still being written in a chat the '
      'user left is not cut for a call; the call says so', () async {
    final mock = MockChatTransport(thinkDelay: const Duration(seconds: 30));
    final client = await launch(chat: mock);
    await client.resumeConversation('conv_a');
    final chat = client.createChat();
    await waitFor(
      () => chat.state.conversation.phase == ConversationPhase.active,
    );
    chat.send('hello'); // not answered yet when the user leaves
    await waitFor(() => mock.sentMessages.isNotEmpty);
    final left = mock.createdSessionIds.single;
    await client.resumeConversation('conv_b');
    expect(mock.endSessionRequests, isEmpty);
    provisioner.refuseOnce = true;
    await client.voice.start();
    await waitFor(() => client.voice.state.value.error != null);
    expect(provisioner.log, ['create']);
    expect(mock.endSessionRequests, isNot(contains(left)));
    await chat.close();
  });

  test('a remembered session whose DELETE cannot be made stays remembered; '
      'the call is created anyway', () async {
    store = InMemoryVoiceSessionStore([_open('vs_dead')]);
    provisioner.unreachable.add('vs_dead');
    final client = await launch();
    await client.voice.start();
    await live(client.voice);
    expect(provisioner.log, ['end:vs_dead', 'create']);
    expect(await remembered(), ['vs_dead', 'vs_mock_1']);
  });

  test('a DELETE that never answers holds the create for the bounded '
      'timeout only', () async {
    store = InMemoryVoiceSessionStore([_open('vs_dead')]);
    provisioner.hanging.add('vs_dead');
    final client = await launch(
      options: const NexaVoiceOptions(
        rememberedSessionEndTimeout: Duration(milliseconds: 150),
      ),
    );
    final watch = Stopwatch()..start();
    await client.voice.start();
    await live(client.voice);
    expect(watch.elapsedMilliseconds, greaterThanOrEqualTo(140));
    expect(provisioner.log, ['end:vs_dead', 'create']);
    expect(await remembered(), ['vs_dead', 'vs_mock_1']);
  });

  test('an entry past its ends-by time is dropped without a request', () async {
    store = InMemoryVoiceSessionStore([
      _open('vs_old', left: const Duration(minutes: -1)),
    ]);
    final client = await launch();
    await client.voice.start();
    await live(client.voice);
    expect(provisioner.log, ['create']);
    expect(await remembered(), ['vs_mock_1']);
  });

  test('an end whose DELETE cannot be made keeps the session remembered '
      'for the next call', () async {
    final client = await launch();
    await client.voice.start();
    await live(client.voice);
    provisioner.unreachable.add('vs_mock_1');
    await client.voice.end();
    await client.voice.whenIdle();
    await settle();
    expect(await remembered(), ['vs_mock_1']);

    // The network is back: the next call ends it first.
    provisioner.unreachable.clear();
    provisioner.log.clear();
    await client.voice.start();
    await live(client.voice);
    expect(provisioner.log, ['end:vs_mock_1', 'create']);
    expect(await remembered(), ['vs_mock_2']);
  });

  test('endRememberedSessions (a host that knows it is signed in, at '
      'launch): DELETEs once; the next call does not repeat it', () async {
    store = InMemoryVoiceSessionStore([_open('vs_dead')]);
    final client = await launch();
    await Future.wait([
      client.voice.endRememberedSessions(),
      client.voice.endRememberedSessions(),
    ]);
    expect(provisioner.log, ['end:vs_dead']);
    expect(await remembered(), isEmpty);
    await client.voice.start();
    await live(client.voice);
    expect(provisioner.log, ['end:vs_dead', 'create']);
  });

  test('without a store nothing is read or ended', () async {
    transport = MockRealtimeVoiceTransport();
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    await client.voice.endRememberedSessions();
    await client.voice.start();
    await live(client.voice);
    expect(provisioner.log, ['create']);
  });

  test('a store that throws never stops a call', () async {
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      voiceSessionStore: _Broken(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    await client.voice.start();
    await live(client.voice);
    await client.voice.end();
    await client.voice.whenIdle();
    expect(client.voice.state.value.error, isNull);
  });

  group('JsonFileVoiceSessionStore', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('voice_open'));
    tearDown(() => dir.deleteSync(recursive: true));

    JsonFileVoiceSessionStore of(String account, {String app = 'app_1'}) =>
        JsonFileVoiceSessionStore.forAccount(
          dir,
          applicationId: app,
          accountKey: account,
        );

    test('round trip; ids and a time only; an empty list removes the '
        'file', () async {
      final s = of('alice');
      final entry = _open('vs_1');
      await s.write([entry]);
      expect(await s.read(), [entry]);
      final json = jsonDecode(s.file!.readAsStringSync()) as Map;
      expect(json.keys.toSet(), {'v', 'app', 'account', 'voice_sessions'});
      expect((json['voice_sessions'] as List).single, {
        'voice_session_id': 'vs_1',
        'ends_by': entry.endsBy.toUtc().toIso8601String(),
      });
      expect(s.file!.readAsStringSync(), isNot(contains('alice')));
      await s.write(const []);
      expect(s.file!.existsSync(), isFalse);
      expect(await s.read(), isEmpty);
    });

    test('accounts and applications never share a file', () async {
      await of('alice').write([_open('vs_a')]);
      expect(await of('bob').read(), isEmpty);
      expect(await of('alice', app: 'app_2').read(), isEmpty);
      expect((await of('alice').read()).single.voiceSessionId, 'vs_a');
    });

    test('no account: nothing is kept', () async {
      final s = of(' ');
      expect(s.file, isNull);
      await s.write([_open('vs_a')]);
      expect(await s.read(), isEmpty);
      expect(dir.listSync(), isEmpty);
    });

    test('a foreign, corrupt or oversized file reads as empty and is '
        'removed', () async {
      final s = of('alice');
      await of('bob').write([_open('vs_b')]);
      File(of('bob').file!.path).copySync(s.file!.path);
      expect(await s.read(), isEmpty);
      expect(s.file!.existsSync(), isFalse);
      s.file!.writeAsStringSync('{not json');
      expect(await s.read(), isEmpty);
      s.file!.writeAsStringSync(
        'x' * (JsonFileVoiceSessionStore.maxFileBytes + 1),
      );
      expect(await s.read(), isEmpty);
      expect(s.file!.existsSync(), isFalse);
    });

    test('deleteAll removes only this store\'s files; the chat session '
        'store\'s deleteAll leaves them', () async {
      await of('alice').write([_open('vs_a')]);
      final chat = JsonFileSessionStore.forAccount(
        dir,
        applicationId: 'app_1',
        accountKey: 'alice',
      );
      await chat.write(
        StarSphereSessionRecord(
          sessionId: 'ses_1',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          creationHash: 'h',
        ),
      );
      File('${dir.path}/other.json').writeAsStringSync('{}');
      await JsonFileSessionStore.deleteAll(dir);
      expect(of('alice').file!.existsSync(), isTrue);
      await chat.write(
        StarSphereSessionRecord(
          sessionId: 'ses_1',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          creationHash: 'h',
        ),
      );
      await JsonFileVoiceSessionStore.deleteAll(dir);
      expect(of('alice').file!.existsSync(), isFalse);
      expect(chat.file!.existsSync(), isTrue);
      expect(File('${dir.path}/other.json').existsSync(), isTrue);
    });
  });
}

final class _Broken implements StarSphereVoiceSessionStore {
  @override
  Future<List<StarSphereOpenVoiceSession>> read() =>
      throw const FileSystemException('read');

  @override
  Future<void> write(List<StarSphereOpenVoiceSession> sessions) =>
      throw const FileSystemException('write');
}
