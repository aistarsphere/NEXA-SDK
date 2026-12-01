// A provider the app has never heard of: its notifications arrive through
// the same `ameer.notification/1` contract with new types, categories,
// destination kinds, resource fields and data keys. Nothing in the mobile
// notification code may need to change for it.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';
import 'package:nexa_example/notifications/ui/notification_preferences_page.dart';
import 'package:nexa_example/notifications/ui/notification_widgets.dart';

import 'fakes.dart';

/// As the backend would map a new provider's event (illustrative only).
Map<String, Object?> _newProvider(String id, {Map<String, Object?>? dest}) => {
  'schema': ameerNotificationSchema,
  'id': id,
  'cursor': 1,
  'type': 'prescription.ready_for_pickup',
  'category': 'health',
  'source': 'acme_pharmacy',
  'title': {'en': 'Prescription ready', 'ar': 'الوصفة جاهزة'},
  'body': {'en': 'Pick it up today.', 'ar': 'استلمها اليوم.'},
  'resource': {
    'type': 'prescription',
    'id': 'rx_1',
    'version': 3,
    'number': 'RX-77',
    'status': 'READY',
    'pharmacy_id': 'ph_9',
    'branch': {'city': 'Baghdad'},
  },
  'destination': dest ?? {'kind': 'prescription', 'id': 'rx_1'},
  'data': {'pickup_window': '18:00-21:00', 'counter': 4},
  'occurred_at': '2026-11-30T09:00:00.250Z',
  'created_at': '2026-11-30T09:00:01Z',
  'read': false,
  'stale': false,
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parsed as is; unknown fields kept through the device cache', () {
    final n = AmeerNotification.fromJson(_newProvider('n1'))!;
    expect(n.type, 'prescription.ready_for_pickup');
    expect(n.category, 'health');
    expect(n.source, 'acme_pharmacy');
    expect(n.destination.kind, 'prescription');
    expect(n.resource!.number, 'RX-77');
    expect(n.resource!.attributes['pharmacy_id'], 'ph_9');
    expect(n.data['pickup_window'], '18:00-21:00');
    final back = AmeerNotification.fromJson(n.toJson())!;
    expect(back.resource!.attributes['branch'], {'city': 'Baghdad'});
    expect(back.toJson(), n.toJson());
  });

  test('synced, counted unread, read like any other', () async {
    final dir = Directory.systemTemp.createTempSync('ameer_agnostic_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final remote = FakeRemote()
      ..put(AmeerNotification.fromJson(_newProvider('n1'))!)
      ..put(sample('n2'));
    final s = AmeerNotificationService(
      push: FakePush()..current = PushPermission.granted,
      files: NotificationFiles(dir),
      tray: FakeTray([]),
      remote: remote,
      registrar: FakeRegistrar([]),
      now: () => DateTime.utc(2026, 11, 30, 12),
    );
    addTearDown(s.dispose);
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    expect(s.items.map((n) => n.id), ['n2', 'n1']);
    expect(s.unreadCount, 2);
    await s.markRead('n1');
    expect(remote.readCalls.single, ['n1']);
    expect(s.unreadCount, 1);
  });

  testWidgets('an unknown kind opens the Center, even with a conversation', (
    tester,
  ) async {
    final r = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/c/:id', builder: (_, _) => const Text('chat')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    final d = NotificationDestinations.standard();
    for (final dest in [
      {'kind': 'prescription', 'id': 'rx_1'},
      // Contract: an unknown kind is treated as `none`.
      {'kind': 'prescription', 'id': 'rx_1', 'conversation_id': 'cnv_1'},
    ]) {
      final n = AmeerNotification.fromJson(_newProvider('n', dest: dest))!;
      expect(d.canOpen(n), isFalse);
      expect(await d.open(r, n), NotificationOpenResult.details);
    }
    expect(r.state.uri.toString(), '/');
  });

  testWidgets('a known kind from a new provider opens by its metadata', (
    tester,
  ) async {
    final r = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('home')),
        GoRoute(path: '/c/:id', builder: (_, _) => const Text('chat')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    final n = AmeerNotification.fromJson(
      _newProvider(
        'n',
        dest: {'kind': 'conversation', 'conversation_id': 'cnv_5'},
      ),
    )!;
    expect(
      await NotificationDestinations.standard().open(r, n),
      NotificationOpenResult.opened,
    );
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/c/cnv_5');
  });

  testWidgets('a new category gets an icon and a preference switch', (
    tester,
  ) async {
    final n = AmeerNotification.fromJson(_newProvider('n1'))!;
    expect(NotificationVisuals.icon(n), Icons.notifications_none_rounded);

    final dir = Directory.systemTemp.createTempSync('ameer_agnostic_ui_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final remote = FakeRemote()
      ..prefs = const NotificationPreferences({
        'orders': true,
        'health': true,
        'assistant': true,
      });
    final s = AmeerNotificationService(
      push: FakePush()..current = PushPermission.granted,
      files: NotificationFiles(dir),
      tray: FakeTray([]),
      remote: remote,
      registrar: FakeRegistrar([]),
    );
    addTearDown(s.dispose);
    await tester.runAsync(
      () => s.attach(accountId: 'usr_1', authorized: fakeAuthorized),
    );
    await tester.pumpWidget(
      MaterialApp(
        locale: const Locale('en'),
        supportedLocales: const [Locale('en'), Locale('ar')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        home: NotificationsScope(
          service: s,
          destinations: NotificationDestinations.standard(),
          child: const NotificationPreferencesPage(),
        ),
      ),
    );
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(find.text('Health'), findsOneWidget);
    expect(NotificationPreferencesPage.categoriesOf(remote.prefs.push.keys), [
      'orders',
      'assistant',
      'health',
    ]);
    await tester.tap(find.byKey(const Key('notification_pref_health')));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(remote.prefs.push['health'], isFalse);
  });
}
