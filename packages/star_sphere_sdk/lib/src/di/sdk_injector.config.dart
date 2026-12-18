// GENERATED CODE - DO NOT MODIFY BY HAND
// dart format width=80

// **************************************************************************
// InjectableConfigGenerator
// **************************************************************************

// ignore_for_file: type=lint
// coverage:ignore-file

// ignore_for_file: no_leading_underscores_for_library_prefixes

import 'package:dio/dio.dart' as _i361;
import 'package:get_it/get_it.dart' as _i174;
import 'package:injectable/injectable.dart' as _i526;
import 'package:star_sphere_core/star_sphere_core.dart' as _i991;
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart'
    as _i445;
import 'package:star_sphere_sdk/src/di/sdk_module.dart' as _i199;
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart' as _i885;
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart'
    as _i726;
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart'
    as _i986;
import 'package:star_sphere_sdk/src/nexa_overrides.dart' as _i475;
import 'package:star_sphere_sdk/src/permissions/nexa_permission_handler.dart'
    as _i393;
import 'package:star_sphere_sdk/src/session/session_manager.dart' as _i453;

extension GetItInjectableX on _i174.GetIt {
  // initializes the registration of main-scope dependencies inside of GetIt
  _i174.GetIt initSdkScope({
    String? environment,
    _i526.EnvironmentFilter? environmentFilter,
  }) {
    final gh = _i526.GetItHelper(this, environment, environmentFilter);
    final sdkModule = _$SdkModule();
    gh.lazySingleton<_i991.ConversationReducer>(() => sdkModule.reducer());
    gh.lazySingleton<_i991.CredentialManager>(
      () => sdkModule.credentialManager(
        gh<_i991.StarSphereAuthProvider>(),
        gh<_i475.NexaOverrides>(),
      ),
    );
    gh.lazySingleton<_i991.NexaLogger>(
      () => sdkModule.logger(gh<_i475.NexaOverrides>()),
    );
    gh.lazySingleton<_i991.NexaDiagnostics>(
      () => sdkModule.diagnostics(gh<_i475.NexaOverrides>()),
    );
    gh.lazySingleton<_i393.NexaPermissionHandler>(
      () => sdkModule.permissionHandler(gh<_i475.NexaOverrides>()),
    );
    gh.lazySingleton<_i991.RealtimeVoiceTransport>(
      () => sdkModule.voiceTransport(
        gh<_i475.NexaOverrides>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaLogger>(),
        gh<_i991.NexaDiagnostics>(),
        gh<_i986.NexaVoiceOptions>(),
      ),
    );
    gh.lazySingleton<_i361.Dio>(
      () => sdkModule.dio(
        gh<_i991.StarSphereConfig>(),
        gh<_i991.CredentialManager>(),
        gh<_i991.NexaLogger>(),
        gh<_i991.NexaDiagnostics>(),
      ),
    );
    gh.lazySingleton<_i991.VoiceProvisioner>(
      () => sdkModule.voiceProvisioner(
        gh<_i475.NexaOverrides>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaLogger>(),
        gh<_i361.Dio>(),
        gh<_i986.NexaVoiceOptions>(),
      ),
    );
    gh.lazySingleton<_i445.NexaGatewayApi>(
      () => sdkModule.gatewayApi(gh<_i361.Dio>()),
    );
    gh.lazySingleton<_i991.ChatTransport>(
      () => sdkModule.chatTransport(
        gh<_i475.NexaOverrides>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaLogger>(),
        gh<_i445.NexaGatewayApi>(),
        gh<_i361.Dio>(),
      ),
    );
    gh.lazySingleton<_i453.SessionManager>(
      () => sdkModule.sessionManager(
        gh<_i991.ChatTransport>(),
        gh<_i991.CredentialManager>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaLogger>(),
        gh<_i991.NexaDiagnostics>(),
      ),
    );
    gh.factory<_i885.ChatBloc>(
      () => _i885.ChatBloc(
        gh<_i453.SessionManager>(),
        gh<_i991.ConversationReducer>(),
        gh<_i393.NexaPermissionHandler>(),
        gh<_i991.NexaLogger>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaDiagnostics>(),
      ),
    );
    gh.lazySingleton<_i726.NexaVoiceController>(
      () => sdkModule.voiceController(
        gh<_i475.NexaOverrides>(),
        gh<_i453.SessionManager>(),
        gh<_i991.VoiceProvisioner>(),
        gh<_i991.RealtimeVoiceTransport>(),
        gh<_i393.NexaPermissionHandler>(),
        gh<_i991.NexaLogger>(),
        gh<_i986.NexaVoiceOptions>(),
        gh<_i991.StarSphereConfig>(),
        gh<_i991.NexaDiagnostics>(),
      ),
    );
    return this;
  }
}

class _$SdkModule extends _i199.SdkModule {}
