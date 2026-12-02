// Deprecated names of the Star Sphere SDK rename (0.2.0). They keep existing
// host code compiling (`Nexa.initialize(...)`, `NexaClient`); see
// MIGRATION.md. Removal: not before 1.0.
import 'package:star_sphere_sdk/src/nexa.dart';

/// Renamed to [StarSphere] (`StarSphere.initialize`, `StarSphere.instance`).
@Deprecated('Use StarSphere (Star Sphere SDK 0.2.0)')
typedef Nexa = StarSphere;

/// Renamed to [StarSphereClient].
@Deprecated('Use StarSphereClient (Star Sphere SDK 0.2.0)')
typedef NexaClient = StarSphereClient;
