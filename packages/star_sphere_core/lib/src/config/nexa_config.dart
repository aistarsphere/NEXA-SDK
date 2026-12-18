import 'package:freezed_annotation/freezed_annotation.dart';
import 'package:star_sphere_core/src/config/interactions_config.dart';
import 'package:star_sphere_core/src/config/nexa_capability.dart';
import 'package:star_sphere_core/src/config/nexa_environment.dart';
import 'package:star_sphere_core/src/config/nexa_event_delivery.dart';
import 'package:star_sphere_core/src/errors/nexa_exception.dart';

part 'nexa_config.freezed.dart';

/// Immutable configuration supplied by the host application at initialisation.
///
/// Security notes:
/// * [applicationId] is a **public** identifier of the SDK integration. It is
///   never treated as proof of authorisation. Authorisation comes exclusively
///   from the server-issued session credential (see `StarSphereAuthProvider`).
/// * There is deliberately no field for an API key, tenant secret or provider
///   credential. Those must stay on the host's backend.
@freezed
abstract class StarSphereConfig with _$StarSphereConfig {
  const StarSphereConfig._();

  /// Creates a configuration. Call [validate] (done automatically by the SDK
  /// on initialisation) to surface mistakes early.
  const factory StarSphereConfig({
    /// Public SDK application identifier (e.g. `app_8f3e...`).
    required String applicationId,

    /// Base URI of the NEXA gateway, e.g. `https://gw.staging.nexa.example`.
    required Uri gatewayBaseUri,

    /// Target environment. Defaults to production.
    @Default(NexaEnvironment.production) NexaEnvironment environment,

    /// BCP-47 language tag for the SDK UI. Supported: `en`, `ar`.
    @Default('en') String languageTag,

    /// Capabilities the host wants enabled. Grants are decided by the gateway.
    @Default({NexaCapability.textChat})
    Set<NexaCapability> requestedCapabilities,

    /// HTTP connect timeout.
    @Default(Duration(seconds: 10)) Duration connectTimeout,

    /// HTTP receive timeout for non-streaming calls.
    @Default(Duration(seconds: 30)) Duration receiveTimeout,

    /// Event delivery mechanism. Server-Sent Events by default; long-polling
    /// for networks that cannot keep a streaming response open.
    @Default(NexaEventDelivery.serverSentEvents)
    NexaEventDelivery eventDelivery,

    /// Base delay for reconnect back-off (doubles per attempt, capped) and
    /// the pause between long-poll requests.
    @Default(Duration(milliseconds: 750)) Duration eventPollInterval,

    /// How many automatic reconnects the chat attempts after a transient
    /// event-stream failure before asking the user to retry.
    @Default(5) int maxReconnectAttempts,

    /// Opaque metadata echoed to the gateway for support/diagnostics
    /// (e.g. host app version). Never put secrets here.
    @Default(<String, String>{}) Map<String, String> clientMetadata,

    /// Superseded by contract `labeeb.sdk/1` (tool calls, `client_tools`
    /// and `ui_event` are always spoken now). Kept for source
    /// compatibility; it has no effect.
    @Default(false) bool clientToolProtocol,

    /// interaction/v1 renderers to request (reviews, forms, cards). Off by
    /// default; the SDK renders interaction events only when the session
    /// was granted `interactions`.
    @Default(StarSphereInteractionsConfig.off)
    StarSphereInteractionsConfig interactions,
  }) = _StarSphereConfig;

  /// Hosts that plain-http development may use: `localhost`, `127.0.0.0/8`,
  /// `::1` and the Android emulator's alias of the host machine `10.0.2.2`.
  static bool isLocalDevelopmentHost(String host) {
    final h = host.toLowerCase();
    if (h == 'localhost' || h == '::1' || h == '[::1]' || h == '10.0.2.2') {
      return true;
    }
    final parts = h.split('.');
    if (parts.length != 4 || parts.first != '127') return false;
    for (final p in parts) {
      final n = int.tryParse(p);
      if (n == null || n < 0 || n > 255 || p.isEmpty || p.length > 3) {
        return false;
      }
    }
    return true;
  }

  /// Languages the SDK UI ships localisations for.
  static const supportedLanguageTags = {'en', 'ar'};

  /// Throws [ConfigurationException] if the configuration is unusable.
  void validate() {
    if (applicationId.trim().isEmpty) {
      throw const ConfigurationException('applicationId must not be empty.');
    }
    if (!gatewayBaseUri.hasScheme || gatewayBaseUri.host.isEmpty) {
      throw ConfigurationException(
        'gatewayBaseUri must be absolute, got "$gatewayBaseUri".',
      );
    }
    // The bearer token travels with every request: https everywhere, plain
    // http only to this device (loopback, the Android emulator's host alias)
    // in development.
    final scheme = gatewayBaseUri.scheme.toLowerCase();
    if (scheme != 'https') {
      final local =
          scheme == 'http' && isLocalDevelopmentHost(gatewayBaseUri.host);
      if (!local || environment != NexaEnvironment.development) {
        throw ConfigurationException(
          'gatewayBaseUri must use https (plain http only to localhost, '
          '127.0.0.0/8, ::1 or 10.0.2.2 with NexaEnvironment.development), '
          'got "${gatewayBaseUri.scheme}://${gatewayBaseUri.host}".',
        );
      }
    }
    if (!supportedLanguageTags.contains(languageTag)) {
      throw ConfigurationException(
        'Unsupported languageTag "$languageTag". '
        'Supported: ${supportedLanguageTags.join(', ')}.',
      );
    }
    for (final entry in clientMetadata.entries) {
      final lower = entry.key.toLowerCase();
      if (lower.contains('secret') ||
          lower.contains('token') ||
          lower.contains('key')) {
        throw ConfigurationException(
          'clientMetadata key "${entry.key}" looks like a credential. '
          'Secrets must never be placed in the SDK configuration.',
        );
      }
    }
  }
}
