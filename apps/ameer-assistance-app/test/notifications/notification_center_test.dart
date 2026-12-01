// Notification Center: loading/empty/caught-up states, grouping, unread
// filter, mark all read, details for destinations without a screen, stale
// items, the bell, the in-app banner, preferences, Arabic RTL and dark
// theme.
import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';
import 'package:nexa_example/notifications/ui/notification_center_page.dart';
import 'package:nexa_example/notifications/ui/notification_preferences_page.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';

import 'fakes.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);

  late Directory dir;
  late FakePush push;
  late FakeRemote remote;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ameer_center_');
    push = FakePush()..current = PushPermission.granted;
    remote = FakeRemote();
  });
  tearDown(() => dir.deleteSync(recursive: true));

  /// Signed in with [seed] already on the (fake) server: the Center shows
  /// only what sync brings.
  Future<AmeerNotificationService> signedIn(
    WidgetTester tester, [
    List<AmeerNotification> seed = const [],
  ]) async {
    for (final n in seed) {
      remote.put(n);
    }
    final s = AmeerNotificationService(
      push: push,
      files: NotificationFiles(dir),
      tray: FakeTray([]),
      remote: remote,
      registrar: FakeRegistrar([]),
      now: () => now,
    );
    addTearDown(s.dispose);
    await tester.runAsync(() async {
      await s.start();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    });
    return s;
  }

  Future<GoRouter> pump(
    WidgetTester tester,
    AmeerNotificationService s, {
    String location = '/notifications',
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
  }) async {
    final destinations = NotificationDestinations.standard();
    final router = GoRouter(
      initialLocation: location,
      routes: [
        GoRoute(
          path: '/',
          builder: (context, _) =>
              const Scaffold(body: Center(child: NotificationBell())),
          routes: [
            GoRoute(
              path: 'notifications',
              builder: (_, state) => NotificationCenterPage(
                openId: state.uri.queryParameters['open'],
                gone: state.uri.queryParameters['gone'] == '1',
                now: () => now,
              ),
              routes: [
                GoRoute(
                  path: 'settings',
                  builder: (_, _) => const NotificationPreferencesPage(),
                ),
              ],
            ),
            GoRoute(
              path: 'settings',
              builder: (_, _) => const Text('settings page'),
            ),
          ],
        ),
        GoRoute(path: '/c/:id', builder: (_, s) => Text('chat ${s.uri}')),
      ],
    );
    await tester.pumpWidget(
      MaterialApp.router(
        locale: locale,
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        theme: brightness == Brightness.light
            ? LabeebTheme.light(locale)
            : LabeebTheme.dark(locale),
        routerConfig: router,
        builder: (context, child) => NotificationsScope(
          service: s,
          destinations: destinations,
          child: NotificationOpenerHost(
            service: s,
            destinations: destinations,
            router: router,
            child: NotificationBannerHost(service: s, child: child!),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return router;
  }

  testWidgets('empty state', (tester) async {
    final s = await signedIn(tester);
    await pump(tester, s);
    expect(find.byKey(const Key('notifications_empty')), findsOneWidget);
    expect(find.text('No notifications yet'), findsOneWidget);
    expect(
      find.byKey(const Key('notifications_permission_card')),
      findsNothing,
    );
  });

  testWidgets('permission off: the card offers to turn them on', (
    tester,
  ) async {
    push.current = PushPermission.notDetermined;
    push.onRequest = PushPermission.denied;
    final s = await signedIn(tester);
    await tester.runAsync(pumpEventQueue);
    // The one automatic prompt after sign-in was declined.
    expect(push.requests, 1);
    await pump(tester, s);
    expect(find.byKey(const Key('notifications_permission_card')), findsOne);
    expect(find.text('Open settings'), findsOneWidget);
  });

  testWidgets('grouped list, unread filter, mark all read', (tester) async {
    final s = await signedIn(tester, [
      sample('today', at: now.subtract(const Duration(minutes: 5))),
      sample(
        'yesterday',
        at: now.subtract(const Duration(days: 1)),
        read: true,
      ),
      sample('old', at: now.subtract(const Duration(days: 20)), read: true),
    ]);
    await pump(tester, s);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Yesterday'), findsOneWidget);
    expect(find.text('Earlier'), findsOneWidget);
    expect(find.text('5 min'), findsOneWidget);
    expect(find.byKey(const Key('notification_unread_dot')), findsOneWidget);

    await tester.tap(find.text('Unread (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Title today'), findsOneWidget);
    expect(find.text('Title old'), findsNothing);

    await tester.tap(find.byKey(const Key('notifications_mark_all')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notifications_caught_up')), findsOneWidget);
    expect(s.unreadCount, 0);
  });

  testWidgets('tap opens the destination with the app router', (tester) async {
    final s = await signedIn(tester, [
      sample('c', kind: 'conversation', conversationId: 'conv_1'),
    ]);
    await pump(tester, s);
    await tester.tap(find.text('Title c'));
    await tester.pumpAndSettle();
    expect(find.text('chat /c/conv_1'), findsOneWidget);
    expect(s.byId('c')!.isRead, isTrue);
  });

  testWidgets('no screen: details sheet; stale: dimmed note, no dot', (
    tester,
  ) async {
    final s = await signedIn(tester, [
      sample('order', number: 'R-000260'),
      sample('old', stale: true, kind: 'conversation', conversationId: 'cnv_1'),
    ]);
    await pump(tester, s);
    expect(find.text('R-000260'), findsOneWidget, reason: 'number chip');
    expect(find.text('Earlier update'), findsOneWidget);
    expect(
      find.byKey(const Key('notification_unread_dot')),
      findsOneWidget,
      reason: 'the stale item has none',
    );
    await tester.tap(find.text('Title order'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_details')), findsOneWidget);
    expect(find.byKey(const Key('notification_open')), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.runAsync(() => s.openNotification(s.byId('old')));
    await tester.pumpAndSettle();
    expect(find.text('chat /c/cnv_1'), findsOneWidget);
  });

  testWidgets('a tap whose destination is gone lands on its details', (
    tester,
  ) async {
    final s = await signedIn(tester, [
      sample('bad', kind: 'conversation', conversationId: '../x'),
    ]);
    await pump(tester, s, location: '/');
    await tester.runAsync(() => s.openNotification(s.byId('bad')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_center')), findsOneWidget);
    expect(find.byKey(const Key('notification_gone')), findsOneWidget);
  });

  testWidgets('bell shows the unread count; banner on foreground push', (
    tester,
  ) async {
    final s = await signedIn(tester);
    await pump(tester, s, location: '/');
    expect(find.byKey(const Key('notifications_bell')), findsOneWidget);
    expect(find.text('1'), findsNothing);

    remote.put(sample('fg'));
    push.fg.add(pushFor('fg', title: 'Order accepted'));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget, reason: 'badge after sync');
    expect(find.byKey(const Key('notification_banner')), findsOneWidget);
    expect(find.text('Order accepted'), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification_banner')));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    // Nothing to open: its details in the Center.
    expect(find.byKey(const Key('notification_center')), findsOneWidget);
    expect(find.byKey(const Key('notification_details')), findsOneWidget);
    expect(s.unreadCount, 0);
  });

  testWidgets('a tap before its item is synced shows it once it arrives', (
    tester,
  ) async {
    final s = await signedIn(tester);
    await pump(tester, s, location: '/');
    remote.gate = Completer<void>();
    remote.put(sample('slow'));
    await tester.runAsync(() => s.openNotification(pushOf('slow')));
    // A spinner while the first sync is pending: no settle.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byKey(const Key('notification_center')), findsOneWidget);
    expect(find.byKey(const Key('notification_details')), findsNothing);
    remote.gate!.complete();
    remote.gate = null;
    // The sync runs real I/O: let it and the frames alternate.
    final details = find.byKey(const Key('notification_details'));
    for (var i = 0; i < 40 && details.evaluate().isEmpty; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_details')), findsOneWidget);
    expect(find.text('Title slow'), findsWidgets);
  });

  testWidgets('banner hides by itself', (tester) async {
    final s = await signedIn(tester);
    await pump(tester, s, location: '/');
    push.fg.add(pushFor('fg2', title: 'Hello'));
    await tester.runAsync(pumpEventQueue);
    await tester.pump();
    expect(find.byKey(const Key('notification_banner')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_banner')), findsNothing);
  });

  testWidgets('preferences: one switch per known category', (tester) async {
    final s = await signedIn(tester);
    final r = await pump(tester, s);
    await tester.tap(find.byKey(const Key('notifications_preferences')));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/notifications/settings');
    for (final c in ['orders', 'reservations', 'assistant', 'account']) {
      expect(find.byKey(Key('notification_pref_$c')), findsOneWidget);
    }
    await tester.tap(find.byKey(const Key('notification_pref_orders')));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(remote.prefs.push['orders'], isFalse);
    expect(
      tester
          .widget<SwitchListTile>(
            find.byKey(const Key('notification_pref_orders')),
          )
          .value,
      isFalse,
    );
  });

  testWidgets('Arabic, RTL, dark theme', (tester) async {
    final s = await signedIn(tester, [
      sample('ar', at: now.subtract(const Duration(minutes: 2))),
    ]);
    await pump(
      tester,
      s,
      locale: const Locale('ar'),
      brightness: Brightness.dark,
    );
    expect(find.text('الإشعارات'), findsOneWidget);
    expect(find.text('عنوان ar'), findsOneWidget, reason: 'Arabic text');
    expect(find.text('اليوم'), findsOneWidget);
    expect(find.text('منذ 2 د'), findsOneWidget);
    final dir = Directionality.of(tester.element(find.text('عنوان ar')));
    expect(dir, TextDirection.rtl);
    expect(
      Theme.of(tester.element(find.text('عنوان ar'))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });
}
