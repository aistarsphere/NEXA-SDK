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
  String? tokenValue = 'fcm_token_1';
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

  @override
  Future<void> register({
    required AmeerAuthorizedCall authorized,
    required PushDeviceRegistration registration,
  }) async {
    await authorized((token) async => events.add('register:$token'));
    registered.add(registration);
  }

  @override
  Future<void> unregister({
    required String accessToken,
    required String installationId,
    String? token,
  }) async => events.add('unregister:$accessToken:$token');
}

final class FakeRemote implements NotificationsRemote {
  List<AmeerNotification> page = [];
  String? next;
  Object? failList;
  Object? failRead;
  final readCalls = <List<String>>[];
  int allReadCalls = 0;
  final deleted = <String>[];

  @override
  Future<NotificationPage> list({
    required AmeerAuthorizedCall authorized,
    String? cursor,
    int limit = 30,
  }) async {
    if (failList case final e?) throw e;
    return NotificationPage(items: page, nextCursor: next);
  }

  @override
  Future<void> markRead({
    required AmeerAuthorizedCall authorized,
    required List<String> ids,
  }) async {
    if (failRead case final e?) throw e;
    readCalls.add(ids);
  }

  @override
  Future<void> markAllRead({required AmeerAuthorizedCall authorized}) async =>
      allReadCalls++;

  @override
  Future<void> delete({
    required AmeerAuthorizedCall authorized,
    required String id,
  }) async => deleted.add(id);
}

Future<T> fakeAuthorized<T>(Future<T> Function(String accessToken) call) =>
    call('acc_test');

PushMessage pushOf(Map<String, Object?> payload, {String? title}) =>
    PushMessage(data: payload, title: title);

AmeerNotification sample(
  String id, {
  DateTime? at,
  String priority = 'normal',
  bool read = false,
  String? recipient,
  Map<String, Object?>? destination,
  Map<String, Object?>? resource,
  DateTime? expiresAt,
}) => AmeerNotification.fromJson({
  'id': id,
  'title': 'Title $id',
  'body': 'Body $id',
  'priority': priority,
  'created_at': (at ?? DateTime.utc(2026, 11, 30, 10)).toIso8601String(),
  'read_at': read ? DateTime.utc(2026, 11, 30, 11).toIso8601String() : null,
  'recipient_id': recipient,
  'destination': destination,
  'resource': resource,
  'expires_at': expiresAt?.toIso8601String(),
})!;
