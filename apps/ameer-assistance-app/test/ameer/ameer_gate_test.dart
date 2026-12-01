// Widget tests: the sign-in screen states and the session gate in front of
// the app's routes (sign in → routes; sign out → sign-in screen).
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_gate.dart';
import 'package:nexa_example/ameer/ameer_session_controller.dart';
import 'package:nexa_example/ameer/ameer_sign_in_page.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';
import 'package:nexa_example/main.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'fakes.dart';

const _mint = '/v1/me/star-sphere/session-token';

void main() {
  late List<String> events;
  late FakeAmeer ameer;
  late FakeGoogle google;
  late RecordingStore store;
  late FakeClientFactory factory;

  setUp(() {
    events = [];
    ameer = FakeAmeer(events: events)
      ..on(_mint, (_) => json(200, grantBody()))
      ..on('/v1/me', (_) => err(503, 'unavailable'))
      ..on('/v1/auth/logout', (_) => json(204, {}));
    google = FakeGoogle(events: events);
    store = RecordingStore(events: events);
    factory = FakeClientFactory(events: events);
  });

  tearDown(() async {
    if (StarSphere.isInitialized) await StarSphere.instance.dispose();
  });

  Future<void> phone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
  }

  AmeerSessionController controller() => AmeerSessionController(
    api: ameer.api(),
    store: store,
    google: google,
    createClient: factory.call,
    wipeLocalData: () async {},
  );

  Widget gate(AmeerSessionController c, {String lang = 'en'}) => AmeerGate(
    controller: c,
    languageTag: lang,
    signedIn: (client, auth) =>
        ExampleApp(client: client, auth: auth, account: c),
  );

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  group('sign-in screen', () {
    testWidgets('signed out: logo, title and the Google button', (
      tester,
    ) async {
      await phone(tester);
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(gate(c));
      await tester.pump();
      expect(find.byKey(const Key('ameer_sign_in')), findsOneWidget);
      expect(find.byKey(const Key('ameer_sign_in_logo')), findsOneWidget);
      expect(find.text('Sign in with Google'), findsOneWidget);
      expect(find.byKey(const Key('nexa_list')), findsNothing);
      expect(find.byKey(const Key('assistant_voice')), findsNothing);
    });

    testWidgets('a developer-tools build is marked DEV, a store build is not', (
      tester,
    ) async {
      await phone(tester);
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(
        MaterialApp(home: AmeerSignInPage(controller: c, devTools: true)),
      );
      expect(find.byKey(const Key('ameer_sign_in')), findsOneWidget);
      expect(find.byKey(const Key('ameer_sign_in_dev_badge')), findsOneWidget);
      expect(find.text('DEV'), findsOneWidget);

      await tester.pumpWidget(
        MaterialApp(home: AmeerSignInPage(controller: c, devTools: false)),
      );
      expect(find.byKey(const Key('ameer_sign_in')), findsOneWidget);
      expect(find.byKey(const Key('ameer_sign_in_dev_badge')), findsNothing);
      expect(find.text('DEV'), findsNothing);
    });

    testWidgets('Arabic', (tester) async {
      await phone(tester);
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(gate(c, lang: 'ar'));
      await tester.pump();
      expect(find.text('تسجيل الدخول باستخدام Google'), findsOneWidget);
    });

    testWidgets('signing in: the button is disabled with progress', (
      tester,
    ) async {
      await phone(tester);
      final pending = Completer<String>();
      google.next = () => pending.future;
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(gate(c));
      await tester.tap(find.byKey(const Key('ameer_sign_in_google')));
      await tester.pump();
      expect(c.phase, AmeerPhase.signingIn);
      final button = tester.widget<ButtonStyleButton>(
        find.byKey(const Key('ameer_sign_in_google')),
      );
      expect(button.onPressed, isNull);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      pending.complete('google-id-token');
      ameer.on('/v1/auth/google', (_) => err(401, 'invalid_id_token'));
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump();
    });

    final cases = <(String, void Function(), String, String)>[
      (
        'cancelled',
        () =>
            google.next = () =>
                throw const GoogleSignInFailed(GoogleSignInFailure.cancelled),
        'ameer_issue_cancelled',
        'Sign-in was cancelled.',
      ),
      (
        'failed',
        () => ameer.on('/v1/auth/google', (_) => err(401, 'invalid_id_token')),
        'ameer_issue_signInFailed',
        "Couldn't sign you in. Try again.",
      ),
      (
        'temporarily unavailable',
        () =>
            ameer.on('/v1/auth/google', (_) => err(503, 'google_unavailable')),
        'ameer_issue_temporarilyUnavailable',
        'Sign-in is temporarily unavailable. Try again in a moment.',
      ),
      (
        'account disabled',
        () => ameer.on('/v1/auth/google', (_) => err(403, 'account_disabled')),
        'ameer_issue_accountDisabled',
        'This account is disabled. Contact your administrator.',
      ),
    ];
    for (final (name, arrange, key, text) in cases) {
      testWidgets(name, (tester) async {
        await phone(tester);
        arrange();
        final c = controller();
        await tester.runAsync(c.start);
        await tester.pumpWidget(gate(c));
        await tester.runAsync(c.signIn);
        await tester.pump();
        expect(find.byKey(Key(key)), findsOneWidget);
        expect(find.text(text), findsOneWidget);
        expect(find.byKey(const Key('ameer_sign_in_google')), findsOneWidget);
      });
    }

    testWidgets('assistant unavailable: retry and sign out, still signed in', (
      tester,
    ) async {
      await phone(tester);
      ameer = FakeAmeer(events: events)
        ..on('/v1/auth/google', (_) => json(200, tokensBody('acc', 'amr')))
        ..on(_mint, (_) => err(503, 'star_sphere_unavailable'));
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(gate(c));
      await tester.runAsync(c.signIn);
      await tester.pump();
      expect(
        find.byKey(const Key('ameer_assistant_unavailable')),
        findsOneWidget,
      );
      expect(find.text('Assistant unavailable'), findsOneWidget);
      expect(find.byKey(const Key('ameer_retry')), findsOneWidget);
      expect(find.byKey(const Key('ameer_retry_sign_out')), findsOneWidget);
      expect(store.tokens, isNotNull);
    });

    testWidgets('startup without network: retry state, not the sign-in', (
      tester,
    ) async {
      await phone(tester);
      ameer = FakeAmeer(events: events)
        ..on(_mint, (_) => throw const SocketException('offline'));
      store.tokens = const AmeerTokens(accessToken: 'a', refreshToken: 'r');
      final c = controller();
      await tester.runAsync(c.start);
      await tester.pumpWidget(gate(c));
      await tester.pump();
      expect(find.byKey(const Key('ameer_connection_problem')), findsOneWidget);
      expect(find.byKey(const Key('ameer_sign_in_google')), findsNothing);
    });
  });

  testWidgets('gate: signed in shows the routes; Settings → Sign out returns '
      'to the sign-in screen', (tester) async {
    await phone(tester);
    store.tokens = const AmeerTokens(
      accessToken: 'acc_0',
      refreshToken: 'amr_0',
      user: AmeerUser(
        id: 'usr_1',
        displayName: 'Test User',
        email: 'test@example.com',
      ),
    );
    final c = controller();
    await tester.pumpWidget(gate(c));
    expect(find.byKey(const Key('ameer_starting')), findsOneWidget);
    await tester.runAsync(c.start);
    await settle(tester);
    expect(c.phase, AmeerPhase.ready);
    expect(find.byKey(const Key('ameer_sign_in')), findsNothing);
    expect(find.byType(ExampleApp), findsOneWidget);

    final app = tester.widget<ExampleApp>(find.byType(ExampleApp));
    unawaited(app.router.push<void>('/settings'));
    await settle(tester);
    expect(find.byKey(const Key('settings_account')), findsOneWidget);
    expect(find.text('Test User'), findsOneWidget);
    expect(find.text('test@example.com'), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings_sign_out')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('settings_sign_out_confirm')));
    for (var i = 0; i < 20 && c.phase != AmeerPhase.signedOut; i++) {
      await tester.runAsync(() => pumpEventQueue());
      await tester.pump(const Duration(milliseconds: 50));
    }
    await settle(tester);
    await tester.runAsync(() => pumpEventQueue());
    await settle(tester);
    expect(c.phase, AmeerPhase.signedOut);
    expect(find.byType(ExampleApp), findsNothing);
    expect(find.byKey(const Key('ameer_sign_in')), findsOneWidget);
    expect(events, [
      'sdk.signOut',
      'ameer.logout',
      'google.signOut',
      'storage.clear',
    ]);
    expect(StarSphere.isInitialized, isFalse);
    expect(tester.takeException(), isNull);
  });
}
