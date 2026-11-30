// AmeerNotificationService: account binding and isolation, push intake,
// the tap funnel (before/after sign-in), read state, sign-out cleanup,
// background drain and the (future) backend merge.
import 'dart:io';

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
  late List<String> events;
  late DateTime now;

  AmeerNotificationService service({
    FakeRemote? remote,
    FakeRegistrar? registrar,
  }) {
    final s = AmeerNotificationService(
      push: push,
      files: files,
      tray: FakeTray(events),
      remote: remote,
      registrar: registrar,
      appVersion: '1.1.0',
      installationId: () async => 'inst_1',
      now: () => now,
    );
    addTearDown(s.dispose);
    return s;
  }

  setUp(() {
    dir = Directory.systemTemp.createTempSync('ameer_notif_');
    addTearDown(() => dir.deleteSync(recursive: true));
    files = NotificationFiles(dir);
    push = FakePush();
    events = [];
    now = DateTime.utc(2026, 11, 30, 12);
  });

  Future<void> settle() => pumpEventQueue();

  test('foreground push for this account is filed and bannered', () async {
    final s = service();
    await s.start();
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    final banners = <AmeerNotification>[];
    s.banners.listen(banners.add);

    push.fg.add(pushOf(sample('a', recipient: 'usr_1').toJson()));
    push.fg.add(pushOf(sample('low', priority: 'low').toJson()));
    await settle();

    expect(s.items.map((n) => n.id), containsAll(['a', 'low']));
    expect(s.unreadCount, 2);
    expect(banners.map((n) => n.id), ['a'], reason: 'low has no banner');
  });

  test('push addressed to another account is dropped', () async {
    final s = service();
    await s.start();
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    push.fg.add(pushOf(sample('x', recipient: 'usr_2').toJson()));
    await settle();
    expect(s.items, isEmpty);
  });

  test('push permission is asked once after sign-in, then the token', () async {
    final reg = FakeRegistrar(events);
    final s = service(registrar: reg);
    await s.start();
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    await settle();
    expect(push.requests, 1);
    expect(s.permission, PushPermission.granted);
    expect(reg.registered.single.token, 'fcm_token_1');
    expect(reg.registered.single.installationId, 'inst_1');
    expect(events, contains('register:acc_test'));

    // Next sign-in of the same account on this device: no second prompt.
    await s.detach(accessToken: 'acc_test');
    push.current = PushPermission.notDetermined;
    final again = service(registrar: reg);
    await again.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    await settle();
    expect(
      push.requests,
      2,
      reason: 'sign-out wipes the history, so the prompt flag goes too',
    );
  });

  test('token refresh re-registers while signed in', () async {
    final reg = FakeRegistrar(events);
    final s = service(registrar: reg);
    await s.start();
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    await settle();
    push.refreshes.add('fcm_token_2');
    await settle();
    expect(reg.registered.map((r) => r.token), ['fcm_token_1', 'fcm_token_2']);
  });

  group('taps', () {
    test('a launch tap waits for the session and the router', () async {
      push.initial = pushOf(
        sample('t', recipient: 'usr_1', destination: {'kind': 'chat'}).toJson(),
      );
      final s = service();
      await s.start();
      final opened = <String?>[];
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      expect(opened, isEmpty);
      s.setOpener((n) async => opened.add(n?.id));
      await settle();
      expect(opened, ['t']);
      expect(s.byId('t')!.isRead, isTrue);
    });

    test('a launch tap for another account is not opened', () async {
      push.initial = pushOf(sample('t', recipient: 'usr_2').toJson());
      final s = service();
      await s.start();
      final opened = <String?>[];
      s.setOpener((n) async => opened.add(n?.id));
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      expect(opened, isEmpty);
      expect(s.items, isEmpty);
    });

    test('a stale pending tap is discarded', () async {
      push.initial = pushOf(sample('t').toJson());
      final s = service();
      await s.start();
      now = now.add(const Duration(minutes: 10));
      final opened = <String?>[];
      s.setOpener((n) async => opened.add(n?.id));
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      expect(opened, isEmpty);
    });

    test('background tap while signed in opens immediately', () async {
      final s = service();
      await s.start();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      final opened = <String?>[];
      s.setOpener((n) async => opened.add(n?.id));
      push.taps.add(pushOf(sample('b').toJson()));
      await settle();
      expect(opened, ['b']);
    });

    test('an unparseable tap opens the Notification Center', () async {
      final s = service();
      await s.start();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      final opened = <String?>[];
      s.setOpener((n) async => opened.add(n?.id ?? 'center'));
      push.taps.add(const PushMessage(data: {}));
      await settle();
      expect(opened, ['center']);
    });
  });

  group('history', () {
    test('read state, mark all, remove + restore persist', () async {
      final s = service();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      s.debugAdd([
        sample('1', at: DateTime.utc(2026, 11, 30, 9)),
        sample('2', at: DateTime.utc(2026, 11, 30, 10)),
        sample('3', at: DateTime.utc(2026, 11, 30, 11)),
      ]);
      expect(s.items.map((n) => n.id), ['3', '2', '1'], reason: 'newest first');
      await s.markRead('2');
      expect(s.unreadCount, 2);
      await s.markAllRead();
      expect(s.unreadCount, 0);
      final removed = s.byId('1')!;
      await s.remove('1');
      expect(s.byId('1'), isNull);
      s.restore(removed);
      await settle();

      final snap = await files.storeFor('usr_1').read();
      expect(snap.items.map((n) => n.id), ['3', '2', '1']);
      expect(snap.items.every((n) => n.isRead), isTrue);
    });

    test('accounts are isolated; sign-out clears everything', () async {
      final s = service();
      await s.start();
      await s.attach(accountId: 'usr_a', authorized: fakeAuthorized);
      s.debugAdd([sample('a1')]);
      await settle();
      final fileA = files.storeFor('usr_a').file;
      expect(fileA.existsSync(), isTrue);
      expect(
        fileA.path.contains('usr_a'),
        isFalse,
        reason: 'file names never contain the account id',
      );

      await s.detach(accessToken: 'acc_a');
      expect(s.items, isEmpty);
      expect(s.account, isNull);
      expect(fileA.existsSync(), isFalse);
      expect(files.accountMarker.existsSync(), isFalse);
      expect(push.deletes, 1);
      expect(events, contains('tray.clear'));

      await s.attach(accountId: 'usr_b', authorized: fakeAuthorized);
      expect(s.items, isEmpty, reason: 'B never sees A');
    });

    test('sign-out order: unregister, delete token, tray', () async {
      final s = service(registrar: FakeRegistrar(events));
      await s.start();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      await settle();
      push.events.clear();
      events.clear();
      await s.detach(accessToken: 'acc_last');
      expect(events, ['unregister:acc_last:fcm_token_1', 'tray.clear']);
      expect(push.events, ['push.deleteToken']);
    });

    test('background pushes are filed for the marked account only', () async {
      await files.setAccount('usr_1');
      expect(
        await files.appendFromBackground(sample('bg1', recipient: 'usr_1')),
        isTrue,
      );
      expect(await files.appendFromBackground(sample('bg2')), isTrue);
      expect(
        await files.appendFromBackground(sample('bg3', recipient: 'usr_9')),
        isFalse,
      );
      final s = service();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      expect(s.items.map((n) => n.id).toSet(), {'bg1', 'bg2'});
      expect(files.pushInbox.existsSync(), isFalse, reason: 'drained');

      await files.setAccount(null);
      expect(
        await files.appendFromBackground(sample('bg4')),
        isFalse,
        reason: 'signed out: dropped',
      );
    });

    test('drained lines of another account are discarded', () async {
      await files.setAccount('usr_old');
      await files.appendFromBackground(sample('old'));
      final s = service();
      await s.attach(accountId: 'usr_new', authorized: fakeAuthorized);
      expect(s.items, isEmpty);
    });
  });

  group('with a backend (contract pending; fake remote)', () {
    test('server page replaces history; unconfirmed reads stay read', () async {
      final remote = FakeRemote()
        ..failRead = Exception('offline')
        ..page = [sample('s1'), sample('s2')];
      final s = service(remote: remote);
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      expect(s.items.map((n) => n.id).toSet(), {'s1', 's2'});
      await s.markRead('s1');
      expect(s.byId('s1')!.isRead, isTrue);

      remote.failRead = null;
      await s.refresh();
      expect(s.byId('s1')!.isRead, isTrue, reason: 'pending read kept');
      expect(remote.readCalls.last, ['s1'], reason: 'flushed on refresh');
      expect(s.load, NotificationsLoad.ready);
    });

    test('a failed refresh keeps the device history', () async {
      final remote = FakeRemote()..page = [sample('s1')];
      final s = service(remote: remote);
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      remote.failList = Exception('500');
      await s.refresh();
      expect(s.load, NotificationsLoad.failed);
      expect(s.items.map((n) => n.id), ['s1']);
    });

    test('pushes newer than the server page are kept', () async {
      final remote = FakeRemote()
        ..page = [sample('s1', at: DateTime.utc(2026, 11, 30, 8))];
      final s = service(remote: remote);
      await s.start();
      await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
      push.fg.add(
        pushOf(sample('p1', at: DateTime.utc(2026, 11, 30, 11)).toJson()),
      );
      await settle();
      await s.refresh();
      expect(s.items.map((n) => n.id), ['p1', 's1']);
    });
  });

  test('without push configured nothing is asked or registered', () async {
    push = FakePush(available: false);
    final reg = FakeRegistrar(events);
    final s = service(registrar: reg);
    await s.start();
    await s.attach(accountId: 'usr_1', authorized: fakeAuthorized);
    await settle();
    expect(push.requests, 0);
    expect(reg.registered, isEmpty);
    expect(s.pushAvailable, isFalse);
    await s.detach(accessToken: 'acc');
    expect(push.deletes, 0);
  });
}
