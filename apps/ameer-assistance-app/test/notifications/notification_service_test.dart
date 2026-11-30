// AmeerNotificationService against the AMEER contract (fake server with
// its rules): history, sync cursor, read state, unread badge, preferences,
// device registration, push intake, the tap funnel, account isolation and
// sign-out cleanup.
import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart' show AppLifecycleState;
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_service.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';

import 'fakes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory dir;
  late NotificationFiles files;
  late FakePush push;
  late FakeRemote remote;
  late FakeRegistrar registrar;
  late List<String> events;
  late DateTime now;

  AmeerNotificationService service({bool backend = true}) {
    final s = AmeerNotificationService(
      push: push,
      files: files,
      tray: FakeTray(events),
      remote: backend ? remote : null,
      registrar: backend ? registrar : null,
      appId: 'com.starsphere.ameer',
      language: 'ar',
      now: () => now,
    );
    addTearDown(s.dispose);
    return s;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ameer_notif_');
    addTearDown(() => dir.deleteSync(recursive: true));
    files = NotificationFiles(dir);
    push = FakePush()..current = PushPermission.granted;
    events = [];
    remote = FakeRemote();
    registrar = FakeRegistrar(events);
    now = DateTime.utc(2026, 11, 30, 12);
  });

  Future<void> settle() => pumpEventQueue();

  /// Reads are sent after a disk write: wait for them (bounded).
  Future<void> until(bool Function() done) async {
    for (var i = 0; i < 100 && !done(); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
  }

  bool readSent(String id) => remote.readCalls.expand((e) => e).contains(id);

  Future<AmeerNotificationService> signedIn({String account = 'usr_1'}) async {
    final s = service();
    await s.start();
    await s.attach(accountId: account, authorized: fakeAuthorized);
    await settle();
    return s;
  }

  group('history and sync', () {
    test('first load is history; later loads sync from the cursor', () async {
      remote
        ..put(sample('a', at: DateTime.utc(2026, 11, 30, 9)))
        ..put(sample('b', at: DateTime.utc(2026, 11, 30, 10)));
      final s = await signedIn();
      expect(remote.calls, ['history:-']);
      expect(s.items.map((n) => n.id), ['b', 'a']);
      expect(s.unreadCount, 2);

      remote.put(sample('c', at: DateTime.utc(2026, 11, 30, 11)));
      remote.readElsewhere('a');
      await s.refresh();
      expect(remote.calls.last, 'sync:2');
      expect(s.items.map((n) => n.id), ['c', 'b', 'a']);
      expect(s.byId('a')!.read, isTrue, reason: 'read on another device');
      expect(s.unreadCount, 2);
    });

    test('sync follows has_more and stores the cursor per account', () async {
      remote.syncLimit = 1;
      final s = await signedIn();
      for (final id in ['x', 'y', 'z']) {
        remote.put(sample(id));
      }
      await s.refresh();
      expect(remote.calls, ['history:-', 'sync:0', 'sync:1', 'sync:2']);
      expect(s.items, hasLength(3));

      // A new process for the same account resumes from the stored cursor.
      await settle();
      remote.calls.clear();
      final again = service();
      await again.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      expect(remote.calls, ['sync:3']);
      expect(again.items, hasLength(3));
    });

    test('sorted by occurred_at as an instant, ties by id', () async {
      remote
        ..put(
          AmeerNotification.fromJson({
            ...sample('frac').toJson(),
            'occurred_at': '2026-11-30T10:00:00.500Z',
          })!,
        )
        ..put(
          AmeerNotification.fromJson({
            ...sample('whole').toJson(),
            'occurred_at': '2026-11-30T10:00:00Z',
          })!,
        )
        ..put(sample('tie_a', at: DateTime.utc(2026, 11, 30, 8)))
        ..put(sample('tie_b', at: DateTime.utc(2026, 11, 30, 8)));
      final s = await signedIn();
      expect(s.items.map((n) => n.id), ['frac', 'whole', 'tie_b', 'tie_a']);
    });

    test('older pages with before=next_before', () async {
      for (var i = 0; i < 60; i++) {
        remote.put(
          sample('n$i', at: DateTime.utc(2026, 11, 1).add(Duration(hours: i))),
        );
      }
      final s = await signedIn();
      expect(s.items, hasLength(50));
      expect(s.hasMore, isTrue);
      await s.loadMore();
      expect(s.items, hasLength(60));
      expect(s.hasMore, isFalse);
      expect(remote.calls, ['history:-', 'history:11']);
    });

    test('stale items: not unread, kept as history', () async {
      remote
        ..put(sample('new'))
        ..put(sample('old', stale: true));
      final s = await signedIn();
      expect(s.items, hasLength(2));
      expect(s.unreadCount, 1);
      expect(s.byId('old')!.isUnread, isFalse);
    });

    test('items of another schema are skipped', () async {
      remote.put(sample('ok'));
      final s = await signedIn();
      final v2 = AmeerNotification.fromJson({
        ...sample('v2').toJson(),
        'schema': 'ameer.notification/2',
      });
      expect(v2, isNull);
      expect(s.items.map((n) => n.id), ['ok']);
    });

    test('items past the 180-day retention are dropped', () async {
      remote
        ..put(sample('recent'))
        ..put(sample('ancient', at: now.subtract(const Duration(days: 200))));
      final s = await signedIn();
      expect(s.items.map((n) => n.id), ['recent']);
    });

    test('a sync asked for during a sync runs once more after it', () async {
      final s = await signedIn();
      remote.gate = Completer<void>();
      final first = s.refresh();
      await settle();
      remote.put(sample('late'));
      final second = s.refresh();
      final third = s.refresh();
      remote.gate!.complete();
      remote.gate = null;
      await Future.wait([first, second, third]);
      expect(remote.calls.where((c) => c.startsWith('sync:')), hasLength(2));
      expect(s.byId('late'), isNotNull);
    });

    test('a failed sync keeps the device copy and reports it', () async {
      remote.put(sample('a'));
      final s = await signedIn();
      remote.failList = const SocketException('offline');
      await s.refresh();
      expect(s.load, NotificationsLoad.failed);
      expect(s.items.map((n) => n.id), ['a']);
    });
  });

  group('read state', () {
    test('open marks read on the server, then syncs', () async {
      remote
        ..put(sample('a'))
        ..put(sample('b'));
      final s = await signedIn();
      await s.markRead('a');
      await settle();
      expect(remote.readCalls, [
        ['a'],
      ]);
      expect(s.byId('a')!.read, isTrue);
      expect(s.unreadCount, 1);
    });

    test('a read that could not be sent is retried and stays read', () async {
      remote.put(sample('a'));
      final s = await signedIn();
      remote.failRead = const SocketException('offline');
      await s.markRead('a');
      await settle();
      expect(s.byId('a')!.read, isTrue);
      // Sync from the server still says unread: the local read wins.
      await s.refresh();
      expect(s.byId('a')!.read, isTrue);
      remote.failRead = null;
      await s.refresh();
      expect(remote.readCalls.single, ['a']);
    });

    test('mark all read sends all=true', () async {
      remote
        ..put(sample('a'))
        ..put(sample('b'));
      final s = await signedIn();
      await s.markAllRead();
      await settle();
      expect(remote.allReadCalls, 1);
      expect(s.unreadCount, 0);
      expect(s.items.every((n) => n.read), isTrue);
    });

    test('the badge follows the server count', () async {
      remote.put(sample('a'));
      final s = await signedIn();
      expect(s.unreadCount, 1);
      remote.put(sample('only_on_server_page_2'));
      await s.refresh();
      expect(s.unreadCount, remote.unread);
    });

    test('remove hides on this device and marks read; undo restores', () async {
      remote
        ..put(sample('a'))
        ..put(sample('b'));
      final s = await signedIn();
      final a = s.byId('a')!;
      await s.remove('a');
      await settle();
      expect(s.items.map((n) => n.id), ['b']);
      expect(remote.readCalls.single, ['a']);
      await s.refresh();
      expect(s.byId('a'), isNull, reason: 'sync does not bring it back');
      s.restore(a);
      expect(s.byId('a')!.read, isTrue, reason: 'removing marked it read');
    });
  });

  group('registration', () {
    test('permission once after sign-in, then POST /v1/push/devices', () async {
      push.current = PushPermission.notDetermined;
      await signedIn();
      expect(push.requests, 1);
      final r = registrar.registered.single;
      expect(r.toJson(), {
        'platform': Platform.isIOS ? 'ios' : 'android',
        'token': 'fcm_token_1_abcdefghijklmnop',
        'locale': 'ar',
        'app_id': 'com.starsphere.ameer',
      });
      expect(events, contains('register:acc_test'));
    });

    test('again on token refresh and on a language change', () async {
      final s = await signedIn();
      push.refreshes.add('fcm_token_2_abcdefghijklmnop');
      await settle();
      s.setLanguage('en');
      await settle();
      s.setLanguage('en');
      await settle();
      expect(
        [
          for (final r in registrar.registered)
            '${r.token.substring(0, 11)}:${r.locale}',
        ],
        ['fcm_token_1:ar', 'fcm_token_2:ar', 'fcm_token_2:en'],
      );
    });

    test('again on every cold start (a new process)', () async {
      await signedIn();
      final next = service();
      await next.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      expect(registrar.registered, hasLength(2));
    });

    test('a failed registration is retried on resume', () async {
      registrar.fail = const SocketException('offline');
      final s = await signedIn();
      expect(registrar.registered, isEmpty);
      registrar.fail = null;
      s.didChangeAppLifecycleState(AppLifecycleState.resumed);
      await settle();
      expect(registrar.registered, hasLength(1));
    });

    test('without push configured nothing is asked or registered', () async {
      push = FakePush(available: false);
      final s = await signedIn();
      expect(push.requests, 0);
      expect(registrar.registered, isEmpty);
      expect(s.permission, PushPermission.denied);
    });
  });

  group('push', () {
    test('foreground: banner from the push text, then sync', () async {
      final s = await signedIn();
      final banners = <AmeerNotification>[];
      s.banners.listen(banners.add);
      remote.put(sample('p1'));
      push.fg.add(pushFor('p1', title: 'Order accepted'));
      await settle();
      expect(banners.single.titleIn('ar'), 'Order accepted');
      expect(s.byId('p1')!.titleIn('ar'), 'عنوان p1', reason: 'synced item');
      expect(remote.calls.last, startsWith('sync:'));
    });

    test('a push is never stored by itself (sync brings the item)', () async {
      final s = await signedIn();
      push.fg.add(pushFor('not_synced', title: 'x'));
      await settle();
      expect(s.byId('not_synced'), isNull);
    });
  });

  group('taps', () {
    Future<List<AmeerNotification?>> opener(AmeerNotificationService s) async {
      final opened = <AmeerNotification?>[];
      s.setOpener((n) async => opened.add(n));
      return opened;
    }

    test('launch tap: opened after sync, with the synced item', () async {
      remote.put(sample('t', conversationId: 'cnv_1'));
      push.initial = pushFor('t', conversationId: 'cnv_1');
      final s = service();
      await s.start();
      final opened = await opener(s);
      expect(opened, isEmpty, reason: 'no session yet');
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      expect(opened.single!.id, 't');
      expect(opened.single!.titleIn('en'), 'Title t');
      await until(() => readSent('t'));
      expect(readSent('t'), isTrue);
    });

    test(
      'launch tap not in this account: the Center, not its target',
      () async {
        push.initial = pushFor('someone_elses');
        final s = service();
        await s.start();
        final opened = await opener(s);
        await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
        await settle();
        expect(opened, [null]);
      },
    );

    test('a launch tap older than 5 minutes is dropped', () async {
      remote.put(sample('t'));
      push.initial = pushFor('t');
      final s = service();
      await s.start();
      final opened = await opener(s);
      now = now.add(const Duration(minutes: 6));
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      expect(opened, isEmpty);
    });

    test(
      'background tap while signed in opens at once and marks read',
      () async {
        final s = await signedIn();
        final opened = await opener(s);
        push.taps.add(pushFor('bg', conversationId: 'cnv_9'));
        await settle();
        expect(opened.single!.destination.conversationId, 'cnv_9');
        await until(() => readSent('bg'));
        expect(readSent('bg'), isTrue);
      },
    );

    test('a tap that waits for the router is opened when it mounts', () async {
      final s = await signedIn();
      await s.openNotification(sample('w'));
      final opened = await opener(s);
      await settle();
      expect(opened.single!.id, 'w');
    });
  });

  group('preferences', () {
    test('load and change one category', () async {
      final s = await signedIn();
      await s.loadPreferences();
      expect(s.preferences!.push['orders'], isTrue);
      await s.setCategoryPush('orders', false);
      expect(s.preferences!.push['orders'], isFalse);
      expect(remote.prefs.push['orders'], isFalse);
      expect(remote.prefs.push['reservations'], isTrue);
    });

    test('a refused change is rolled back', () async {
      final s = await signedIn();
      await s.loadPreferences();
      remote.failPrefs = const SocketException('offline');
      await expectLater(s.setCategoryPush('orders', false), throwsA(anything));
      expect(s.preferences!.push['orders'], isTrue);
    });
  });

  group('accounts and sign-out', () {
    test('accounts are isolated; sign-out clears everything', () async {
      remote.put(sample('a'));
      final s = await signedIn();
      expect(s.items, hasLength(1));
      await s.detach(accessToken: 'acc_last');
      expect(s.items, isEmpty);
      expect(s.account, isNull);
      expect(
        dir.listSync().where((f) => f.path.contains('ameer_notifications_')),
        isEmpty,
      );

      // B on the same phone: A's list and cursor are never shown or used.
      final b = FakeRemote();
      remote = b;
      final s2 = await signedIn(account: 'usr_2');
      expect(s2.items, isEmpty);
      expect(b.calls, ['history:-']);
    });

    test('order: unregister (last token), delete token, tray', () async {
      final s = await signedIn();
      events.clear();
      push.events.clear();
      await s.detach(accessToken: 'acc_last');
      expect(events, ['unregister:acc_last', 'tray.clear']);
      expect(push.deletes, 1);
    });

    test('an account switch never uses the previous list or cursor', () async {
      remote.put(sample('a'));
      final s = await signedIn();
      remote.calls.clear();
      await s.attach(accountId: 'usr_2', authorized: fakeAuthorized);
      expect(remote.calls, ['history:-'], reason: "A's cursor is not used");
    });

    test('earlier builds\' files are ignored and wiped', () async {
      File('${dir.path}/ameer_push_inbox.jsonl').writeAsStringSync('x');
      files
          .storeFor('usr_1')
          .file
          .writeAsStringSync(
            '{"version":1,"items":[{"id":"old","title":"t"}]}',
          );
      final s = await signedIn();
      expect(s.byId('old'), isNull);
      await s.detach(accessToken: 'acc');
      expect(File('${dir.path}/ameer_push_inbox.jsonl').existsSync(), isFalse);
    });
  });
}
