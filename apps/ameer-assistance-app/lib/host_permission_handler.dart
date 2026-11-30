import 'package:flutter/foundation.dart';
import 'package:nexa_example/desktop/desktop_shell.dart';
import 'package:permission_handler/permission_handler.dart' as ph;
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// How a host obtains OS permissions for the SDK.
///
/// The SDK never calls platform permission APIs itself: it shows its own
/// rationale sheet and then asks the host through this interface, so the
/// host keeps control over timing and can reuse its own permission flow.
/// This example uses `permission_handler`; any mechanism works as long as
/// `true` is returned only when the permission is actually granted.
final class HostPermissionHandler implements NexaPermissionHandler {
  const HostPermissionHandler();

  @override
  Future<bool> request(NexaPermission permission) async {
    // macOS: permission_handler has no implementation there; the runner
    // asks AVFoundation for the microphone. Other permissions are not used
    // by desktop calls.
    if (defaultTargetPlatform == TargetPlatform.macOS) {
      return switch (permission) {
        NexaPermission.microphone =>
          MethodChannelDesktopShell().microphoneGranted(request: true),
        NexaPermission.bluetooth => Future.value(true),
        _ => Future.value(false),
      };
    }
    // Only Android 12+ has a runtime Bluetooth permission for audio; on iOS
    // permission_handler would ask for Core Bluetooth, which calls do not use.
    if (permission == NexaPermission.bluetooth &&
        defaultTargetPlatform != TargetPlatform.android) {
      return true;
    }
    final target = switch (permission) {
      NexaPermission.microphone => ph.Permission.microphone,
      NexaPermission.camera => ph.Permission.camera,
      NexaPermission.location => ph.Permission.locationWhenInUse,
      NexaPermission.notifications => ph.Permission.notification,
      NexaPermission.bluetooth => ph.Permission.bluetoothConnect,
    };
    // Already granted: answer without a prompt. Also needed when the call
    // starts in the assistant panel with no activity on screen, where a
    // prompt cannot be shown at all.
    final current = await target.status;
    if (current.isGranted || current.isLimited) return true;
    final status = await target.request();
    return status.isGranted || status.isLimited;
  }

  /// Opens the OS settings page so the user can re-enable a denied
  /// permission (wired to the capsule's "Open settings" action).
  static Future<void> openSettings() =>
      defaultTargetPlatform == TargetPlatform.macOS
      ? MethodChannelDesktopShell().openPrivacySettings()
      : ph.openAppSettings();
}
