// Notification Center: loading/empty/caught-up states, grouping, unread
// filter, mark all read, details for undeliverable destinations, the bell,
// the in-app banner, Arabic RTL and dark theme.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';
import 'package:nexa_example/notifications/ui/notification_center_page.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';

import 'fakes.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);

  late Directory dir;
  late FakePush push;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ameer_center_');
    push = FakePush()..current = PushPermission.granted;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  Future<AmeerNotificationService> signedIn(WidgetTester tester) async {
    final s = AmeerNotificationService(
      push: push,
      files: NotificationFiles(dir),
      tray: FakeTray([]),
      now: () => now,
    );
    addTearDown(s.dispose);
    await tester.runAsync(
      () => s.attach(accountId: 'usr_1', authorized: fakeAuthorized),
    );
    return s;
  }

  Future<GoRouter> pump(
    WidgetTester tester,
    AmeerNotificationService s, {
    String location = '/notifications',
    Locale locale = const Locale('en'),
    Brightness brightness = Brightness.light,
  }) async {
    final destinations = NotificationDestinations.standard(now: () => now);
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
    final s = await signedIn(tester);
    s.debugAdd([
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
    final s = await signedIn(tester);
    s.debugAdd([
      sample('c', destination: {'kind': 'conversation', 'id': 'conv_1'}),
    ]);
    await pump(tester, s);
    await tester.tap(find.text('Title c'));
    await tester.pumpAndSettle();
    expect(find.text('chat /c/conv_1'), findsOneWidget);
    expect(s.byId('c')!.isRead, isTrue);
  });

  testWidgets('no handler: details sheet; expired: note, no Open', (
    tester,
  ) async {
    final s = await signedIn(tester);
    s.debugAdd([
      sample('order', resource: {'type': 'order', 'id': '1'}),
      sample(
        'exp',
        destination: {'kind': 'chat'},
        expiresAt: now.subtract(const Duration(hours: 1)),
      ),
    ]);
    await pump(tester, s);
    await tester.tap(find.text('Title order'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_details')), findsOneWidget);
    expect(find.byKey(const Key('notification_open')), findsNothing);
    await tester.tap(find.text('Close'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Title exp'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_expired')), findsOneWidget);
    expect(find.byKey(const Key('notification_open')), findsNothing);
  });

  testWidgets('a tap whose destination is gone lands on its details', (
    tester,
  ) async {
    final s = await signedIn(tester);
    s.debugAdd([
      sample('bad', destination: {'kind': 'conversation', 'id': '../x'}),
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

    s.debugSimulateForeground(sample('fg', priority: 'high'));
    await tester.pumpAndSettle();
    expect(find.text('1'), findsOneWidget, reason: 'badge');
    expect(find.byKey(const Key('notification_banner')), findsOneWidget);

    await tester.tap(find.byKey(const Key('notification_banner')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_center')), findsOneWidget);
    expect(find.byKey(const Key('notification_details')), findsOneWidget);
    expect(s.unreadCount, 0);
  });

  testWidgets('banner hides by itself', (tester) async {
    final s = await signedIn(tester);
    await pump(tester, s, location: '/');
    s.debugSimulateForeground(sample('fg2'));
    await tester.pump();
    expect(find.byKey(const Key('notification_banner')), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('notification_banner')), findsNothing);
  });

  testWidgets('Arabic, RTL, dark theme', (tester) async {
    final s = await signedIn(tester);
    s.debugAdd([sample('ar', at: now.subtract(const Duration(minutes: 2)))]);
    await pump(
      tester,
      s,
      locale: const Locale('ar'),
      brightness: Brightness.dark,
    );
    expect(find.text('الإشعارات'), findsOneWidget);
    expect(find.text('اليوم'), findsOneWidget);
    expect(find.text('منذ 2 د'), findsOneWidget);
    final dir = Directionality.of(tester.element(find.text('Title ar')));
    expect(dir, TextDirection.rtl);
    expect(
      Theme.of(tester.element(find.text('Title ar'))).brightness,
      Brightness.dark,
    );
    expect(tester.takeException(), isNull);
  });
}
