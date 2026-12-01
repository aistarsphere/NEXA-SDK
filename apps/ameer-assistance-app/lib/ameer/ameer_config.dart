import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kDebugMode;
import 'package:star_sphere_sdk/star_sphere_sdk.dart' show NexaEnvironment;

/// AMEER Backend mode (build-time configuration, not a feature flag).
///
/// * `--dart-define=AMEER_BASE_URL=https://<ameer host>` turns AMEER mode on:
///   the app requires Google sign-in, AMEER Backend issues the session and
///   mints the Star Sphere token; `StarSphereConfig.applicationId` and the
///   gateway URL come from that token response.
/// * `--dart-define=GOOGLE_WEB_CLIENT_ID=<web client id>` is the ID-token
///   audience AMEER verifies (Android `serverClientId`; iOS reads
///   `GIDServerClientID` from Info.plist, see `ios/Flutter/Google.xcconfig`).
///
/// Without `AMEER_BASE_URL` the app keeps the development path (dev SDK
/// token or the local reference gateway). A production build must set it;
/// [problem] refuses the combinations that must never ship.
abstract final class AmeerConfig {
  static const String baseUrl = String.fromEnvironment('AMEER_BASE_URL');

  static const String googleWebClientId = String.fromEnvironment(
    'GOOGLE_WEB_CLIENT_ID',
  );

  /// Whether this build uses AMEER Backend authentication.
  static const bool enabled = baseUrl != '';

  /// Whether a development SDK token was passed at build time. Only the
  /// fact is compiled in (a const bool), never the token.
  static const bool devTokenDefined =
      String.fromEnvironment('NEXA_DEV_SDK_TOKEN') != '';

  /// Dynamic Interactions (interaction/v1 reviews, forms, cards). On by
  /// default in AMEER builds: the platform grants the capability only to
  /// tenants it has enabled, and otherwise keeps sending today's
  /// confirmation card. `--dart-define=STAR_SPHERE_INTERACTIONS=false`
  /// turns the request off.
  static const bool interactions =
      enabled &&
      bool.fromEnvironment('STAR_SPHERE_INTERACTIONS', defaultValue: true);

  /// AMEER notifications (Notification Center, sync, push). On in every
  /// Android build (store, internal QA, debug) and in iOS debug and
  /// developer-tools builds. An iOS store build stays off until the APNs
  /// key and the Push Notifications capability exist (docs/NOTIFICATIONS.md).
  /// `--dart-define=AMEER_NOTIFICATIONS=true|false` overrides the default
  /// on any platform (false is the kill switch).
  static bool get notifications =>
      enabled &&
      (_notificationsDefined
          ? _notificationsDefine
          : kDebugMode ||
                const bool.fromEnvironment('NEXA_DEV_TOOLS') ||
                defaultTargetPlatform == TargetPlatform.android);

  static const _notificationsDefined = bool.hasEnvironment(
    'AMEER_NOTIFICATIONS',
  );
  static const _notificationsDefine = bool.fromEnvironment(
    'AMEER_NOTIFICATIONS',
  );

  static Uri get baseUri => Uri.parse(baseUrl);

  /// Sent with the push registration (informational). QA builds add a
  /// suffix on Android that this constant does not know about.
  static const appId = 'com.starsphere.ameer';

  /// https → production policies; http (debug/profile only, enforced by
  /// [problem]) → development, which allows http/ws.
  static NexaEnvironment environmentFor(Uri ameerBase) =>
      ameerBase.scheme == 'https'
      ? NexaEnvironment.production
      : NexaEnvironment.development;

  /// Why this AMEER configuration must not start, or null. Pure, so the
  /// release rules are unit-tested.
  static String? problem({
    required String baseUrl,
    required String webClientId,
    required bool releaseBuild,
    required bool devToolsBuild,
    required bool devTokenDefined,
    required bool useMock,
    required bool realBackend,
  }) {
    if (baseUrl.isEmpty) {
      // Development path. A store build (release without NEXA_DEV_TOOLS)
      // has no sign-in without AMEER.
      return releaseBuild && !devToolsBuild
          ? 'A production build needs AMEER_BASE_URL (AMEER Backend sign-in).'
          : null;
    }
    final uri = Uri.tryParse(baseUrl);
    if (uri == null ||
        !(uri.scheme == 'https' || uri.scheme == 'http') ||
        uri.host.isEmpty) {
      return 'AMEER_BASE_URL must be an absolute http(s) URL.';
    }
    if (useMock || realBackend) {
      return 'AMEER_BASE_URL cannot be combined with NEXA_USE_MOCK or '
          'NEXA_REAL_BACKEND.';
    }
    if (webClientId.isEmpty) {
      return 'AMEER mode needs GOOGLE_WEB_CLIENT_ID.';
    }
    if (releaseBuild && devTokenDefined) {
      return 'A release AMEER build must not contain NEXA_DEV_SDK_TOKEN. '
          'Build without the development secrets file.';
    }
    if (releaseBuild && uri.scheme != 'https') {
      return 'A release AMEER build needs an https AMEER_BASE_URL.';
    }
    return null;
  }
}
