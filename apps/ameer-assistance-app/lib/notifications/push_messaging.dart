import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// A received push, independent of the Firebase types (tests, fakes).
final class PushMessage {
  const PushMessage({
    required this.data,
    this.messageId,
    this.title,
    this.body,
    this.sentAt,
  });

  final String? messageId;
  final Map<String, Object?> data;

  /// The system notification's text (FCM `notification` block), if any.
  final String? title;
  final String? body;
  final DateTime? sentAt;
}

/// Whether the OS lets this app show notifications.
enum PushPermission {
  /// Not asked yet (Android 13+ / iOS).
  notDetermined,
  granted,

  /// iOS provisional (quiet) delivery.
  provisional,
  denied;

  bool get allowed => this == granted || this == provisional;
}

/// The device's push channel (Firebase Cloud Messaging in production).
///
/// Tap paths, funnelled by the notification service into one handler:
/// * app open: [foreground] (no system notification; the app shows an
///   in-app banner);
/// * app in the background: [opened];
/// * app launched by the tap: [initialMessage] (once).
abstract interface class PushMessaging {
  /// False when push is not configured in this build (no Firebase options)
  /// or not supported on this platform; everything else is then inert.
  bool get available;

  Future<PushPermission> permission();
  Future<PushPermission> requestPermission();

  /// The registration token, or null (unavailable, or no network yet).
  Future<String?> token();
  Stream<String> get tokenRefresh;

  /// Invalidates the token (sign-out): pushes to it stop arriving.
  Future<void> deleteToken();

  Stream<PushMessage> get foreground;
  Stream<PushMessage> get opened;
  Future<PushMessage?> initialMessage();
}

/// Push is not configured: the Notification Center still works with what
/// is already on the device; nothing is registered.
final class DisabledPushMessaging implements PushMessaging {
  const DisabledPushMessaging();

  @override
  bool get available => false;
  @override
  Future<PushPermission> permission() async => PushPermission.denied;
  @override
  Future<PushPermission> requestPermission() async => PushPermission.denied;
  @override
  Future<String?> token() async => null;
  @override
  Stream<String> get tokenRefresh => const Stream.empty();
  @override
  Future<void> deleteToken() async {}
  @override
  Stream<PushMessage> get foreground => const Stream.empty();
  @override
  Stream<PushMessage> get opened => const Stream.empty();
  @override
  Future<PushMessage?> initialMessage() async => null;
}

/// Android notification channels and the app's own entries in the tray
/// (`MainActivity`, channel `ameer/notifications`). No-ops elsewhere.
class PushTray {
  const PushTray();

  static const _channel = MethodChannel('ameer/notifications');

  /// Channel ids the backend may name in `android.notification.channel_id`.
  static const updatesChannel = 'ameer_updates';
  static const importantChannel = 'ameer_important';

  /// Creates [updatesChannel] and [importantChannel] with localised names.
  Future<void> ensureChannels({required bool arabic}) =>
      _call('ensureChannels', {
        'updates': arabic ? 'التحديثات' : 'Updates',
        'updatesDescription': arabic
            ? 'حالة طلباتك وحجوزاتك ورسائل المساعد'
            : 'Status of your requests and messages from the assistant',
        'important': arabic ? 'تنبيهات مهمة' : 'Important alerts',
        'importantDescription': arabic
            ? 'تنبيهات عاجلة تحتاج إلى انتباهك'
            : 'Urgent alerts that need your attention',
      });

  /// Removes the app's push notifications from the tray (sign-out). The
  /// SDK's call and wake-listener notifications are left alone.
  Future<void> clearPushNotifications() => _call('clearPushNotifications');

  Future<void> _call(String method, [Object? args]) async {
    if (defaultTargetPlatform != TargetPlatform.android || kIsWeb) return;
    try {
      await _channel.invokeMethod<void>(method, args);
    } on PlatformException catch (e) {
      debugPrint('[notifications] $method: ${e.code}');
    } on MissingPluginException {
      // Tests, or an embedding without the channel.
    }
  }
}
