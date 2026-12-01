import 'dart:async';

import 'package:nexa_example/notifications/notification_backend.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/push_messaging.dart';

// ignore_for_file: close_sinks

final class FakePush implements PushMessaging {
  FakePush({this.available = true, this.initial});

  @override
  final bool available;
  PushMessage? initial;
  PushPermission current = PushPermission.notDetermined;
  PushPermission onRequest = PushPermission.granted;
  String? tokenValue = 'fcm_token_1_abcdefghijklmnop';
  int requests = 0;
  int deletes = 0;
  final events = <String>[];

  final fg = StreamController<PushMessage>.broadcast();
  final taps = StreamController<PushMessage>.broadcast();
  final refreshes = StreamController<String>.broadcast();

  @override
  Future<PushPermission> permission() async => current;

  @override
  Future<PushPermission> requestPermission() async {
    requests++;
    return current = onRequest;
  }

  @override
  Future<String?> token() async => tokenValue;

  @override
  Stream<String> get tokenRefresh => refreshes.stream;

  @override
  Future<void> deleteToken() async {
    deletes++;
    events.add('push.deleteToken');
  }

  @override
  Stream<PushMessage> get foreground => fg.stream;

  @override
  Stream<PushMessage> get opened => taps.stream;

  @override
  Future<PushMessage?> initialMessage() async => initial;
}

final class FakeTray extends PushTray {
  FakeTray(this.events);
  final List<String> events;

  @override
  Future<void> clearPushNotifications() async => events.add('tray.clear');

  @override
  Future<void> ensureChannels({required bool arabic}) async {}
}

final class FakeRegistrar implements PushDeviceRegistrar {
  FakeRegistrar(this.events);
  final List<String> events;
  final registered = <PushDeviceRegistration>[];
  Object? fail;

  @override
  Future<void> register({
    required AmeerAuthorizedCall authorized,
    required PushDeviceRegistration registration,
  }) async {
    await authorized((token) async => events.add('register:$token'));
    if (fail case final e?) throw e;
    registered.add(registration);
  }

  @override
  Future<void> unregister({required String accessToken}) async =>
      events.add('unregister:$accessToken');
}

/// An in-memory AMEER notification store with the server's rules: a
/// change bumps the item's cursor; history is newest first by creation;
/// sync returns changes after a cursor, oldest first.
final class FakeRemote implements NotificationsRemote {
  final _items = <String, Map<String, Object?>>{};
  final _order = <String>[];
  int _cursor = 0;
  Object? failList;
  Object? failRead;
  final calls = <String>[];
  final readCalls = <List<String>>[];
  int allReadCalls = 0;
  NotificationPreferences prefs = const NotificationPreferences({
    'orders': true,
    'reservations': true,
    'assistant': true,
    'account': true,
  });
  Object? failPrefs;
  int syncLimit = 50;

  /// While set, sync waits for it (a slow network).
  Completer<void>? gate;

  /// Adds (or changes) an item, as an event or a read on another device.
  void put(AmeerNotification n) {
    final j = n.toJson()..['cursor'] = ++_cursor;
    if (!_items.containsKey(n.id)) _order.add(n.id);
    _items[n.id] = j;
  }

  void readElsewhere(String id) =>
      put(AmeerNotification.fromJson(_items[id]!)!.copyWith(read: true));

  int get unread => _items.values
      .where((j) => j['read'] != true && j['stale'] != true)
      .length;

  @override
  Future<NotificationHistoryPage> history({
    required AmeerAuthorizedCall authorized,
    int? before,
    int limit = 50,
  }) async {
    calls.add('history:${before ?? '-'}');
    if (failList case final e?) throw e;
    final ids = _order.reversed.toList();
    final start = before == null ? 0 : ids.length - before + 1;
    final page = ids.skip(start).take(limit).toList();
    final end = start + page.length;
    return NotificationHistoryPage(
      items: [for (final id in page) AmeerNotification.fromJson(_items[id]!)!],
      cursor: _cursor,
      // Creation-order key of the next older item (1-based).
      nextBefore: end < ids.length ? ids.length - end + 1 : null,
      unreadCount: unread,
    );
  }

  @override
  Future<NotificationSyncPage> sync({
    required AmeerAuthorizedCall authorized,
    required int after,
    int limit = 50,
  }) async {
    calls.add('sync:$after');
    if (gate case final g?) await g.future;
    if (failList case final e?) throw e;
    final changed =
        _items.values.where((j) => (j['cursor']! as int) > after).toList()
          ..sort(
            (a, b) => (a['cursor']! as int).compareTo(b['cursor']! as int),
          );
    final page = changed.take(syncLimit).toList();
    return NotificationSyncPage(
      items: [for (final j in page) AmeerNotification.fromJson(j)!],
      cursor: page.isEmpty ? after : page.last['cursor']! as int,
      hasMore: changed.length > page.length,
      unreadCount: unread,
    );
  }

  @override
  Future<int> markRead({
    required AmeerAuthorizedCall authorized,
    List<String> ids = const [],
    bool all = false,
  }) async {
    if (failRead case final e?) throw e;
    if (all) {
      allReadCalls++;
      for (final id in [..._items.keys]) {
        if (_items[id]!['read'] != true) readElsewhere(id);
      }
    } else {
      readCalls.add(ids);
      for (final id in ids) {
        if (_items[id] case final j? when j['read'] != true) {
          readElsewhere(id);
        }
      }
    }
    return unread;
  }

  @override
  Future<NotificationPreferences> preferences({
    required AmeerAuthorizedCall authorized,
  }) async {
    if (failPrefs case final e?) throw e;
    return prefs;
  }

  @override
  Future<NotificationPreferences> setPreferences({
    required AmeerAuthorizedCall authorized,
    required Map<String, bool> push,
  }) async {
    if (failPrefs case final e?) throw e;
    return prefs = NotificationPreferences({...prefs.push, ...push});
  }
}

Future<T> fakeAuthorized<T>(Future<T> Function(String accessToken) call) =>
    call('acc_test');

/// What AMEER Backend puts in an FCM message's `data` (all strings). The
/// values are neutral: nothing here assumes a provider or a domain.
PushMessage pushFor(
  String id, {
  String kind = 'none',
  String destinationId = '',
  String conversationId = '',
  String? title,
}) => PushMessage(
  data: {
    'schema': ameerNotificationSchema,
    'notification_id': id,
    'type': 'test.updated',
    'category': 'updates',
    'cursor': '7',
    'destination_kind': kind,
    'destination_id': destinationId,
    'conversation_id': conversationId,
  },
  title: title,
  body: title == null ? null : 'Body of $title',
);

/// A server item (`ameer.notification/1`) from a neutral test provider.
AmeerNotification sample(
  String id, {
  DateTime? at,
  bool read = false,
  bool stale = false,
  String kind = 'none',
  String? destinationId,
  String? conversationId,
  String? number,
  String type = 'test.updated',
  String category = 'updates',
  String source = 'test',
}) => AmeerNotification.fromJson({
  'schema': ameerNotificationSchema,
  'id': id,
  'type': type,
  'category': category,
  'source': source,
  'title': {'en': 'Title $id', 'ar': 'عنوان $id'},
  'body': {'en': 'Body $id', 'ar': 'نص $id'},
  'resource': number == null
      ? null
      : {'type': 'item', 'id': 'item_1', 'version': 2, 'number': number},
  'destination': {
    'kind': kind,
    'id': ?destinationId,
    'conversation_id': ?conversationId,
  },
  'data': <String, Object?>{},
  'occurred_at': (at ?? DateTime.utc(2026, 11, 30, 10)).toIso8601String(),
  'created_at': (at ?? DateTime.utc(2026, 11, 30, 10)).toIso8601String(),
  'read': read,
  'stale': stale,
})!;

/// The tap target a push gives (no text: the tray already showed it).
AmeerNotification pushOf(String id, {String conversationId = ''}) =>
    AmeerNotification.fromPush(
      data: pushFor(id, conversationId: conversationId).data,
    )!;
