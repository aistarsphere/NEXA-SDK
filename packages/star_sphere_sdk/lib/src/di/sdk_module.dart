import 'package:dio/dio.dart';
import 'package:injectable/injectable.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_chat_transport.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_voice_provisioner.dart';
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart';
import 'package:star_sphere_sdk/src/data/network/dio_factory.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart';
import 'package:star_sphere_sdk/src/nexa_overrides.dart';
import 'package:star_sphere_sdk/src/permissions/nexa_permission_handler.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';

/// Injectable module for the SDK's internal object graph.
///
/// `StarSphereConfig`, `StarSphereAuthProvider` and `NexaOverrides` are registered by
/// `SdkInjector` before `initSdkScope` runs, because they are runtime values
/// supplied by the host.
@module
abstract class SdkModule {
  @lazySingleton
  NexaLogger logger(NexaOverrides overrides) =>
      overrides.logger ?? const NoopNexaLogger();

  @lazySingleton
  NexaDiagnostics diagnostics(NexaOverrides overrides) =>
      overrides.diagnostics ?? const NoopNexaDiagnostics();

  @lazySingleton
  NexaPermissionHandler permissionHandler(NexaOverrides overrides) =>
      overrides.permissionHandler ?? const DenyAllPermissionHandler();

  @lazySingleton
  CredentialManager credentialManager(
    StarSphereAuthProvider provider,
    NexaOverrides overrides,
  ) => CredentialManager(
    provider,
    transientRetryDelays:
        overrides.authRetryDelays ??
        CredentialManager.defaultTransientRetryDelays,
  );

  @lazySingleton
  Dio dio(
    StarSphereConfig config,
    CredentialManager credentials,
    NexaLogger logger,
    NexaDiagnostics diagnostics,
  ) => DioFactory.create(
    config: config,
    credentials: credentials,
    logger: logger,
    diagnostics: diagnostics,
  );

  @lazySingleton
  NexaGatewayApi gatewayApi(Dio dio) => NexaGatewayApi(dio);

  /// The override wins; otherwise the (proposed) gateway transport.
  @lazySingleton
  ChatTransport chatTransport(
    NexaOverrides overrides,
    StarSphereConfig config,
    NexaLogger logger,
    NexaGatewayApi api,
    Dio dio,
  ) {
    final override = overrides.chatTransport;
    if (override != null) {
      if (config.environment != NexaEnvironment.development) {
        logger.log(
          NexaLogLevel.warning,
          'A ChatTransport override is active outside development. '
          'Mocks must never ship in production builds.',
        );
      }
      return override;
    }
    return GatewayChatTransport(
      api: api,
      dio: dio,
      config: config,
      logger: logger,
    );
  }

  @lazySingleton
  SessionManager sessionManager(
    ChatTransport transport,
    CredentialManager credentials,
    StarSphereConfig config,
    NexaLogger logger,
    NexaDiagnostics diagnostics,
  ) => SessionManager(
    transport: transport,
    credentials: credentials,
    config: config,
    logger: logger,
    diagnostics: diagnostics,
  );

  @lazySingleton
  ConversationReducer reducer() => const ConversationReducer();

  /// LiveKit transport unless a (mock) override is supplied.
  @lazySingleton
  RealtimeVoiceTransport voiceTransport(
    NexaOverrides overrides,
    StarSphereConfig config,
    NexaLogger logger,
    NexaDiagnostics diagnostics,
    NexaVoiceOptions options,
  ) {
    final override = overrides.voiceTransport;
    if (override != null) {
      _warnOverride(config, logger, 'RealtimeVoiceTransport');
      return override;
    }
    return LiveKitVoiceTransport(
      logger: logger,
      diagnostics: diagnostics,
      audioProcessing: options.audioProcessing,
    );
  }

  @lazySingleton
  VoiceProvisioner voiceProvisioner(
    NexaOverrides overrides,
    StarSphereConfig config,
    NexaLogger logger,
    Dio dio,
    NexaVoiceOptions options,
  ) {
    final override = overrides.voiceProvisioner;
    if (override != null) {
      _warnOverride(config, logger, 'VoiceProvisioner');
      return override;
    }
    return GatewayVoiceProvisioner(
      dio: dio,
      logger: logger,
      allowLegacyHmac: options.allowLegacyHmac,
      // Plain ws:// only for local development gateways.
      allowInsecureWebSocket: config.environment == NexaEnvironment.development,
    );
  }

  @lazySingleton
  NexaVoiceController voiceController(
    NexaOverrides overrides,
    SessionManager sessions,
    VoiceProvisioner provisioner,
    RealtimeVoiceTransport transport,
    NexaPermissionHandler permissions,
    NexaLogger logger,
    NexaVoiceOptions options,
    StarSphereConfig config,
    NexaDiagnostics diagnostics,
  ) => NexaVoiceController(
    sessions: sessions,
    provisioner: provisioner,
    transport: transport,
    permissions: permissions,
    logger: logger,
    diagnostics: diagnostics,
    options: options,
    languageTag: config.languageTag,
    // Platform call audio (route choice, phone calls) only with the real
    // LiveKit transport; mocks have no audio session.
    callAudio:
        overrides.callAudio ??
        (transport is LiveKitVoiceTransport
            ? NexaCallAudio(diagnostics: diagnostics)
            : null),
  );

  static void _warnOverride(
    StarSphereConfig config,
    NexaLogger logger,
    String what,
  ) {
    if (config.environment != NexaEnvironment.development) {
      logger.log(
        NexaLogLevel.warning,
        'A $what override is active outside development. '
        'Mocks must never ship in production builds.',
      );
    }
  }
}
