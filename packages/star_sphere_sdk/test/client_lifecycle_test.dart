// ARCH-10 / AUTH-09: the static client reference stays consistent when
// `initialize` calls overlap and when a dispose step throws.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'helpers.dart';

final class _GatedStore implements NexaInstallationIdStore {
  final gate = Completer<void>();
  int reads = 0;

  @override
  Future<String?> read() async {
    reads++;
    await gate.future;
    return null;
  }

  @override
  Future<void> write(String id) async {}
}

final class _FailingStore implements NexaInstallationIdStore {
  @override
  Future<String?> read() async => throw StateError('store unreadable');

  @override
  Future<void> write(String id) async {}
}

final class _ThrowingDisposeTransport implements ChatTransport {
  @override
  Future<void> dispose() async => throw StateError('teardown failed');

  @override
  Object? noSuchMethod(Invocation invocation) => throw UnimplementedError();
}

final class _RecordingLogger implements NexaLogger {
  final lines = <String>[];

  @override
  void log(
    NexaLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) => lines.add('$message${error == null ? '' : ' $error'}');
}

Future<StarSphereClient> _init({
  NexaInstallationIdStore? store,
  ChatTransport? transport,
  NexaLogger? logger,
}) => StarSphere.initialize(
  config: testConfig(),
  auth: MockAuthProvider(),
  overrides: NexaOverrides(
    chatTransport: transport ?? fastMock(),
    logger: logger,
  ),
  installationStore: store,
);

void main() {
  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
  });

  group('ARCH-10 concurrent initialize', () {
    test('a second call while the first is pending is refused', () async {
      final store = _GatedStore();
      final first = _init(store: store);
      // The first call is now waiting on the installation store.
      await expectLater(_init(), throwsA(isA<ConfigurationException>()));
      store.gate.complete();
      final client = await first;
      expect(store.reads, 1);
      expect(identical(StarSphere.instance, client), isTrue);
    });

    test('a failed initialize does not block the next one', () async {
      await expectLater(
        _init(store: _FailingStore()),
        throwsA(isA<StateError>()),
      );
      expect(StarSphere.isInitialized, isFalse);
      final client = await _init();
      expect(identical(StarSphere.instance, client), isTrue);
    });

    test('an invalid config does not block the next one', () async {
      await expectLater(
        StarSphere.initialize(
          config: StarSphereConfig(
            applicationId: '',
            gatewayBaseUri: Uri.parse('https://x'),
          ),
          auth: MockAuthProvider(),
        ),
        throwsA(isA<ConfigurationException>()),
      );
      await _init();
      expect(StarSphere.isInitialized, isTrue);
    });
  });

  group('AUTH-09 dispose always releases the static client', () {
    test('a throwing step is reported, the rest runs, re-init works', () async {
      final logger = _RecordingLogger();
      final client = await _init(
        transport: _ThrowingDisposeTransport(),
        logger: logger,
      );
      await expectLater(client.dispose(), throwsA(isA<StateError>()));
      expect(StarSphere.isInitialized, isFalse);
      // The container was still released (a later step than the transport).
      expect(client.injector.isRegistered<ChatTransport>(), isFalse);
      // Step name and error type only; never the error text.
      expect(logger.lines.join('\n'), contains('transport'));
      expect(logger.lines.join('\n'), isNot(contains('teardown failed')));
      final next = await _init();
      expect(identical(StarSphere.instance, next), isTrue);
    });
  });
}
