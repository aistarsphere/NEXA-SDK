/// **Mock adapters for tests and demos. Never wire these into a production
/// build.** Import as `package:star_sphere_sdk/testing.dart` so a host needs
/// no direct dependency on `star_sphere_core`.
///
/// Pass them through `NexaOverrides` (`chatTransport`, `voiceTransport`,
/// `voiceProvisioner`); the SDK logs a warning when an override is active
/// outside `NexaEnvironment.development`.
library;

export 'package:star_sphere_core/testing.dart';
