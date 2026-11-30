import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// Runs [call] with a valid AMEER access token (renewed on
/// `401 session_expired` by `AmeerAuthSession.authorized`).
typedef AmeerAuthorizedCall =
    Future<T> Function<T>(Future<T> Function(String accessToken) call);

/// `GET /v1/notifications` (history, newest first).
final class NotificationHistoryPage {
  const NotificationHistoryPage({
    required this.items,
    required this.cursor,
    required this.nextBefore,
    required this.unreadCount,
  });

  final List<AmeerNotification> items;

  /// Where to start syncing from.
  final int cursor;

  /// Pass back as `before`; null: no older page.
  final int? nextBefore;
  final int unreadCount;
}

/// `GET /v1/notifications?after=<cursor>` (changes, oldest first).
final class NotificationSyncPage {
  const NotificationSyncPage({
    required this.items,
    required this.cursor,
    required this.hasMore,
    required this.unreadCount,
  });

  final List<AmeerNotification> items;
  final int cursor;
  final bool hasMore;
  final int unreadCount;
}

/// AMEER Backend's notifications for the signed-in account
/// (`ameer.notification/1`).
abstract interface class NotificationsRemote {
  Future<NotificationHistoryPage> history({
    required AmeerAuthorizedCall authorized,
    int? before,
    int limit = 50,
  });

  Future<NotificationSyncPage> sync({
    required AmeerAuthorizedCall authorized,
    required int after,
    int limit = 50,
  });

  /// `POST /v1/notifications/read`. Returns the account's unread count.
  /// Its `cursor` is deliberately not exposed: it must never become the
  /// sync cursor.
  Future<int> markRead({
    required AmeerAuthorizedCall authorized,
    List<String> ids = const [],
    bool all = false,
  });

  Future<NotificationPreferences> preferences({
    required AmeerAuthorizedCall authorized,
  });

  /// Only the categories in [push] change; returns the full map.
  Future<NotificationPreferences> setPreferences({
    required AmeerAuthorizedCall authorized,
    required Map<String, bool> push,
  });
}

/// The body of `POST /v1/push/devices`. Request bodies are strict on the
/// server: only these fields are sent.
final class PushDeviceRegistration {
  const PushDeviceRegistration({
    required this.platform,
    required this.token,
    this.locale,
    this.appId,
  });

  /// `android` / `ios`.
  final String platform;

  /// The FCM registration token (on iOS too).
  final String token;

  /// The app language (BCP 47); chooses the push text.
  final String? locale;

  /// Package / bundle id (informational).
  final String? appId;

  Map<String, Object?> toJson() => {
    'platform': platform,
    'token': token,
    'locale': ?locale,
    'app_id': ?appId,
  };
}

/// Registers this device's push token for the signed-in account and this
/// device session.
abstract interface class PushDeviceRegistrar {
  /// Idempotent upsert by token.
  Future<void> register({
    required AmeerAuthorizedCall authorized,
    required PushDeviceRegistration registration,
  });

  /// `DELETE /v1/push/devices/current` at sign-out, with the last access
  /// token (the session no longer renews). A failure is ignored: the
  /// `POST /v1/auth/logout` that follows stops pushes too.
  Future<void> unregister({required String accessToken});
}

/// Both interfaces over [AmeerApi] (AMEER Backend `5e6f409`).
final class AmeerNotificationsApi
    implements NotificationsRemote, PushDeviceRegistrar {
  const AmeerNotificationsApi(this.api);

  final AmeerApi api;

  static List<AmeerNotification> _items(Object? v) => [
    if (v is List)
      for (final e in v)
        if (e is Map<Object?, Object?>) ?AmeerNotification.fromJson(e),
  ];

  static int _int(Map<String, Object?> j, String key) => switch (j[key]) {
    final int n => n,
    _ => throw const AmeerApiException(
      status: 200,
      code: 'invalid_response',
      retryable: true,
    ),
  };

  @override
  Future<NotificationHistoryPage> history({
    required AmeerAuthorizedCall authorized,
    int? before,
    int limit = 50,
  }) => authorized((t) async {
    final j = await api.send(
      'GET',
      '/v1/notifications',
      bearer: t,
      query: {'limit': '$limit', 'before': ?before?.toString()},
    );
    return NotificationHistoryPage(
      items: _items(j?['items']),
      cursor: _int(j ?? const {}, 'cursor'),
      nextBefore: j?['next_before'] as int?,
      unreadCount: _int(j!, 'unread_count'),
    );
  });

  @override
  Future<NotificationSyncPage> sync({
    required AmeerAuthorizedCall authorized,
    required int after,
    int limit = 50,
  }) => authorized((t) async {
    final j = await api.send(
      'GET',
      '/v1/notifications',
      bearer: t,
      query: {'after': '$after', 'limit': '$limit'},
    );
    return NotificationSyncPage(
      items: _items(j?['items']),
      cursor: _int(j ?? const {}, 'cursor'),
      hasMore: j!['has_more'] == true,
      unreadCount: _int(j, 'unread_count'),
    );
  });

  @override
  Future<int> markRead({
    required AmeerAuthorizedCall authorized,
    List<String> ids = const [],
    bool all = false,
  }) => authorized((t) async {
    final j = await api.send(
      'POST',
      '/v1/notifications/read',
      bearer: t,
      body: all ? {'all': true} : {'ids': ids},
    );
    return _int(j ?? const {}, 'unread_count');
  });

  @override
  Future<NotificationPreferences> preferences({
    required AmeerAuthorizedCall authorized,
  }) => authorized((t) async {
    final j = await api.send('GET', '/v1/notifications/preferences', bearer: t);
    return NotificationPreferences.fromJson(j ?? const {});
  });

  @override
  Future<NotificationPreferences> setPreferences({
    required AmeerAuthorizedCall authorized,
    required Map<String, bool> push,
  }) => authorized((t) async {
    final j = await api.send(
      'PUT',
      '/v1/notifications/preferences',
      bearer: t,
      body: {
        // `push` is always sent: an empty object would mean "on".
        'categories': {
          for (final e in push.entries) e.key: {'push': e.value},
        },
      },
    );
    return NotificationPreferences.fromJson(j ?? const {});
  });

  @override
  Future<void> register({
    required AmeerAuthorizedCall authorized,
    required PushDeviceRegistration registration,
  }) => authorized((t) async {
    await api.send(
      'POST',
      '/v1/push/devices',
      bearer: t,
      body: registration.toJson(),
    );
  });

  @override
  Future<void> unregister({required String accessToken}) async {
    await api.send('DELETE', '/v1/push/devices/current', bearer: accessToken);
  }
}
