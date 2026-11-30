// AUTH-05 (a): a start without a stored session wipes local leftovers.

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'fakes.dart';

const _mint = '/v1/me/star-sphere/session-token';
const _stored = AmeerTokens(
  accessToken: 'acc_0',
  refreshToken: 'amr_0',
  user: AmeerUser(id: 'usr_1', displayName: 'Stored User'),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late List<String> events;
  late FakeAmeer ameer;
  late FakeGoogle google;
  late RecordingStore store;
  late FakeClientFactory factory;

  AmeerSessionController controller({
    AmeerTokens? stored,
    List<Duration> retryDelays = const [],
    AmeerClientFactory? createClient,
  }) {
    store.tokens = stored;
    final c = AmeerSessionController(
      retryDelays: retryDelays,
      api: ameer.api(),
      store: store,
      google: google,
      createClient: createClient ?? factory.call,
      wipeLocalData: () async => events.add('local.wipe'),
      beforeDispose: () async {},
    );
    addTearDown(() async {
      if (StarSphere.isInitialized) await StarSphere.instance.dispose();
    });
    return c;
  }

  setUp(() {
    events = [];
    ameer = FakeAmeer(events: events)
      ..on('/v1/auth/logout', (_) => json(204, {}));
    google = FakeGoogle(events: events);
    store = RecordingStore(events: events);
    factory = FakeClientFactory(events: events);
  });

  group('AUTH-05 start without a stored session', () {
    test('leftovers of an earlier account are wiped before the sign-in '
        'screen', () async {
      final c = controller();
      final phases = <AmeerPhase>[];
      c.addListener(() {
        phases.add(c.phase);
        if (c.phase == AmeerPhase.signedOut) {
          expect(events, ['local.wipe'], reason: 'wiped first');
        }
      });
      await c.start();
      expect(c.phase, AmeerPhase.signedOut);
      expect(phases.last, AmeerPhase.signedOut);
      expect(events, ['local.wipe']);
      expect(ameer.requests, isEmpty);
      expect(google.signOutCalls, 0);
    });

    test('a failing wipe still shows the sign-in screen', () async {
      store.tokens = null;
      final c = AmeerSessionController(
        retryDelays: const [],
        api: ameer.api(),
        store: store,
        google: google,
        createClient: factory.call,
        wipeLocalData: () async => throw StateError('disk'),
        beforeDispose: () async {},
      );
      await c.start();
      expect(c.phase, AmeerPhase.signedOut);
    });

    test('unreadable storage: nothing is wiped', () async {
      final c = controller(stored: _stored);
      store.readError = StateError('keychain locked');
      await c.start();
      expect(c.phase, AmeerPhase.unavailable);
      expect(events, isEmpty);
    });

    test('a stored session: nothing is wiped at startup', () async {
      ameer.on(_mint, (_) => json(200, grantBody()));
      final c = controller(stored: _stored);
      await c.start();
      expect(c.phase, AmeerPhase.ready);
      expect(events, isNot(contains('local.wipe')));
    });
  });
}
