import 'package:get_it/get_it.dart';
import 'package:injectable/injectable.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/di/sdk_injector.config.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart';
import 'package:star_sphere_sdk/src/nexa_overrides.dart';

/// Builds an **isolated** `GetIt` container for one `StarSphereClient`.
///
/// The SDK never touches `GetIt.instance`, so a host app that also uses
/// get_it cannot collide with SDK registrations and the SDK can be disposed
/// and re-initialised cleanly.
@InjectableInit(
  initializerName: 'initSdkScope',
  preferRelativeImports: false,
  asExtension: true,
)
GetIt buildSdkInjector({
  required StarSphereConfig config,
  required StarSphereAuthProvider authProvider,
  required NexaOverrides overrides,
  NexaVoiceOptions voiceOptions = const NexaVoiceOptions(),
}) {
  final getIt = GetIt.asNewInstance()
    ..registerSingleton<StarSphereConfig>(config)
    ..registerSingleton<StarSphereAuthProvider>(authProvider)
    ..registerSingleton<NexaOverrides>(overrides)
    ..registerSingleton<NexaVoiceOptions>(voiceOptions);
  return getIt.initSdkScope();
}
