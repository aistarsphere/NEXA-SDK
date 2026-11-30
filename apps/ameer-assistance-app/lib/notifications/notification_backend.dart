import 'package:nexa_example/notifications/notification_models.dart';

/// Runs [call] with a valid AMEER access token (renewed on 401 by
/// `AmeerAuthSession.authorized`).
typedef AmeerAuthorizedCall =
    Future<T> Function<T>(Future<T> Function(String accessToken) call);

/// One page of notification history, newest first.
final class NotificationPage {
  const NotificationPage({
    required this.items,
    this.nextCursor,
    this.unreadCount,
  });

  final List<AmeerNotification> items;

  /// Null on the last page.
  final String? nextCursor;

  /// The account's unread total, when the backend reports it.
  final int? unreadCount;
}

/// AMEER Backend's notification history for the signed-in account.
///
/// BACKEND-DEPENDENT: AMEER Backend 0.2.0 (`/openapi.json`, 2026-11-30) has
/// no notification routes. The app ships no implementation until the
/// contract is confirmed (the proposal is `docs/NOTIFICATIONS_CONTRACT.md`);
/// without one the Notification Center shows what this device received by
/// push, and read state stays on the device.
abstract interface class NotificationsRemote {
  Future<NotificationPage> list({
    required AmeerAuthorizedCall authorized,
    String? cursor,
    int limit = 30,
  });

  Future<void> markRead({
    required AmeerAuthorizedCall authorized,
    required List<String> ids,
  });

  Future<void> markAllRead({required AmeerAuthorizedCall authorized});

  Future<void> delete({
    required AmeerAuthorizedCall authorized,
    required String id,
  });
}

/// What a device registration tells AMEER Backend.
final class PushDeviceRegistration {
  const PushDeviceRegistration({
    required this.token,
    required this.platform,
    required this.installationId,
    required this.appVersion,
    this.locale,
    this.timeZone,
  });

  /// The FCM registration token.
  final String token;

  /// `android` / `ios`.
  final String platform;

  /// Stable per app install (survives token rotation), so the backend can
  /// replace the previous token of this device instead of accumulating.
  final String installationId;
  final String appVersion;
  final String? locale;
  final String? timeZone;

  Map<String, Object?> toJson() => {
    'provider': 'fcm',
    'token': token,
    'platform': platform,
    'installation_id': installationId,
    'app_version': appVersion,
    'locale': ?locale,
    'tz': ?timeZone,
  };
}

/// Registers this device's push token with AMEER Backend for the signed-in
/// account, and removes it at sign-out.
///
/// BACKEND-DEPENDENT (see [NotificationsRemote]). Without an implementation
/// the token is obtained and kept on the device only, so no push can be
/// addressed to this account yet.
abstract interface class PushDeviceRegistrar {
  Future<void> register({
    required AmeerAuthorizedCall authorized,
    required PushDeviceRegistration registration,
  });

  /// At sign-out, before `POST /v1/auth/logout`. The session is already
  /// closed for renewal, so this gets the last access token directly; a
  /// failure is ignored (the backend must also drop tokens of revoked
  /// sessions).
  Future<void> unregister({
    required String accessToken,
    required String installationId,
    String? token,
  });
}
