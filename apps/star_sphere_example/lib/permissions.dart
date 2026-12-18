import 'package:permission_handler/permission_handler.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The SDK never asks for OS permissions itself; the host decides how.
final class AppPermissionHandler implements NexaPermissionHandler {
  const AppPermissionHandler();

  @override
  Future<bool> request(NexaPermission permission) async {
    final p = switch (permission) {
      NexaPermission.microphone => Permission.microphone,
      NexaPermission.camera => Permission.camera,
      NexaPermission.location => Permission.locationWhenInUse,
      NexaPermission.notifications => Permission.notification,
      NexaPermission.bluetooth => Permission.bluetoothConnect,
    };
    return (await p.request()).isGranted;
  }
}
