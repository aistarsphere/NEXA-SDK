// Deprecated names of the Star Sphere SDK rename (0.2.0). They keep existing
// host code compiling; see MIGRATION.md. Removal: not before 1.0.
import 'package:star_sphere_core/src/auth/session_credential.dart';
import 'package:star_sphere_core/src/config/nexa_config.dart';
import 'package:star_sphere_core/src/labeeb/contract_tool_call.dart';

/// Renamed to [StarSphereAuthProvider].
@Deprecated('Use StarSphereAuthProvider (Star Sphere SDK 0.2.0)')
typedef NexaAuthProvider = StarSphereAuthProvider;

/// Renamed to [StarSphereConfig].
@Deprecated('Use StarSphereConfig (Star Sphere SDK 0.2.0)')
typedef NexaConfig = StarSphereConfig;

/// Renamed to [StarSphereTools] (client-neutral name; tool names on the
/// wire are unchanged).
@Deprecated('Use StarSphereTools (client-neutral name)')
typedef LabeebTools = StarSphereTools;
