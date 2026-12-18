import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Explains why a platform permission is needed before the host app asks the
/// OS. Returns `true` if the user agreed to proceed.
Future<bool> showNexaPermissionRationale(
  BuildContext context, {
  required NexaPermission permission,
  String? reason,
}) async {
  final l10n = NexaLocalizations.of(context);
  final (title, body, icon) = switch (permission) {
    NexaPermission.microphone => (
      l10n.permissionMicrophoneTitle,
      reason ?? l10n.permissionMicrophoneBody,
      Icons.mic_none_outlined,
    ),
    NexaPermission.location => (
      l10n.permissionLocationTitle,
      reason ?? l10n.permissionLocationBody,
      Icons.place_outlined,
    ),
    NexaPermission.camera => (
      l10n.permissionCameraTitle,
      reason ?? l10n.permissionCameraBody,
      Icons.camera_alt_outlined,
    ),
    NexaPermission.notifications => (
      l10n.permissionNotificationsTitle,
      reason ?? l10n.permissionNotificationsBody,
      Icons.notifications_none_outlined,
    ),
    NexaPermission.bluetooth => (
      l10n.permissionBluetoothTitle,
      reason ?? l10n.permissionBluetoothBody,
      Icons.bluetooth_audio_outlined,
    ),
  };
  final result = await showModalBottomSheet<bool>(
    context: context,
    showDragHandle: true,
    builder: (context) {
      final skin = StarSphereSkin.of(context);
      return SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: skin.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 30, color: skin.accentInk),
                ),
              ),
              const SizedBox(height: 16),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontSize: 18,
                  fontWeight: FontWeight.w700,
                  color: skin.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                body,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14, height: 1.5, color: skin.muted),
              ),
              const SizedBox(height: 24),
              FilledButton(
                key: const Key('nexa_permission_allow'),
                onPressed: () => Navigator.of(context).pop(true),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(50),
                ),
                child: Text(l10n.permissionAllow),
              ),
              const SizedBox(height: 4),
              TextButton(
                key: const Key('nexa_permission_deny'),
                onPressed: () => Navigator.of(context).pop(false),
                child: Text(l10n.permissionDeny),
              ),
            ],
          ),
        ),
      );
    },
  );
  return result ?? false;
}
