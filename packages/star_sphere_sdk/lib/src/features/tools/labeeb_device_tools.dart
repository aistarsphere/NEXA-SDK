import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_host_capabilities.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_conversation_media.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_record_sample.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// What a device tool may use while it runs (all scoped to the current
/// conversation; nothing is uploaded except the user's chosen file).
final class StarSphereToolRunContext {
  const StarSphereToolRunContext({
    this.context,
    required this.upload,
    required this.download,
    this.theme,
    this.saveThemePreference,
    this.requestMicrophone,
  });

  /// The view presenting device UI; null when none is on screen (only
  /// tools with [StarSphereDeviceTool.needsUi] require it).
  final BuildContext? context;

  /// `POST /conversations/{id}/assets`; returns the `ast_*` id.
  final Future<String> Function(Uint8List bytes, String mime, String? name)
  upload;

  /// `GET /assets/{id}/content`.
  final Future<Uint8List> Function(String assetId) download;
  final NexaHostThemeController? theme;

  /// Persists the applied theme with `PUT /me/preferences`.
  final Future<void> Function(String paletteId, NexaAppearance mode)?
  saveThemePreference;

  /// Asks the host for the microphone permission (true: granted): the
  /// host's `NexaPermissionHandler`, the SDK rule. Null when the host
  /// supplied none; a tool that records then lets its recorder ask.
  final Future<bool> Function()? requestMicrophone;
}

/// A `labeeb.sdk/1` client tool, implemented exactly as the contract
/// declares it (arguments in, `result` schema out). Errors use the
/// contract's open code set.
abstract interface class StarSphereDeviceTool {
  String get name;

  /// Whether it shows system UI (camera, pickers, share sheet) and so
  /// needs a view on screen.
  bool get needsUi;

  /// Whether this device can run it now (declared in `client_tools`).
  Future<bool> supported();

  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  );
}

NexaToolCallAnswer _fail(
  String code, [
  String? message,
  bool retryable = false,
]) => NexaToolCallAnswer.failure(
  NexaToolCallError(code, message: message, retryable: retryable),
);

const _uploadMime = {
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'markdown': 'text/markdown',
  'csv': 'text/csv',
  'json': 'application/json',
};

/// The contract's upload media types by file extension (null: refused).
String? uploadMimeFor(String filename) {
  final dot = filename.lastIndexOf('.');
  return dot < 0
      ? null
      : _uploadMime[filename.substring(dot + 1).toLowerCase()];
}

/// 10 MB (contract `chat.attachments`).
const starSphereMaxUploadBytes = 10 * 1024 * 1024;

/// Uploads the file a picker or the camera produced for this tool call.
/// Whatever the result, the picker's temporary copy (or, with
/// [sdkCapture], the photo the SDK's camera screen just took) is deleted
/// afterwards; a file outside the app's temporary directories is never
/// deleted (`NexaMediaStore.discardSource`).
Future<NexaToolCallAnswer> _uploadFile(
  StarSphereToolRunContext ctx,
  String path,
  String name, {
  bool sdkCapture = false,
}) async {
  try {
    final mime = uploadMimeFor(name);
    if (mime == null) return _fail('unsupported_media_type', name);
    final file = File(path);
    if (!file.existsSync()) return _fail(NexaDeviceErrorCodes.deviceError);
    if (file.lengthSync() > starSphereMaxUploadBytes) {
      return _fail('asset_too_large');
    }
    final id = await ctx.upload(await file.readAsBytes(), mime, name);
    return NexaToolCallAnswer.success({'asset_id': id});
  } finally {
    await NexaMediaStore.discardSource(path, sdkCapture: sdkCapture);
  }
}

/// What the user can do on this device so that a failed device tool works
/// next time (shown with the failed call; never retried automatically).
enum StarSphereRecovery {
  /// Turn on the device's location services (system location page).
  locationServices,

  /// Allow a permission that was refused for good ("don't ask again").
  appSettings,
}

/// The `error.message` of device failures that the user can fix on the
/// device. Sent to the gateway as is, so the assistant can explain it and
/// offer an alternative (for example a city typed by the user).
abstract final class StarSphereDeviceReasons {
  static const locationServicesOff = 'location_services_off';
  static const permissionBlocked = 'permission_blocked';
  static const permissionDenied = 'permission_denied_by_user';
  static const noActivity = 'permission_prompt_unavailable';
}

/// The recovery a failed [answer] calls for, if any.
StarSphereRecovery? starSphereRecoveryOf(NexaToolCallAnswer answer) {
  final e = answer.error;
  if (answer.ok || e == null) return null;
  return switch ((e.code, e.message)) {
    (
      NexaDeviceErrorCodes.unavailable,
      StarSphereDeviceReasons.locationServicesOff,
    ) =>
      StarSphereRecovery.locationServices,
    (
      NexaDeviceErrorCodes.permissionDenied,
      StarSphereDeviceReasons.permissionBlocked,
    ) =>
      StarSphereRecovery.appSettings,
    _ => null,
  };
}

/// A device tool whose failures the user can fix from the tool card.
abstract interface class StarSphereRecoverableTool {
  /// Opens the system page for [recovery]; false when it could not open.
  Future<bool> recover(StarSphereRecovery recovery);
}

/// `device.location.get_current` → `{latitude, longitude, accuracy_m,
/// timestamp}` (nothing else: no address, no history).
///
/// Runs only after the user allowed the call in the tool card, so the
/// Android runtime dialog appears right after that tap:
/// 1. permission: already granted → no prompt; not yet asked or denied
///    once → the OS dialog; refused for good → `permission_denied`
///    ([StarSphereDeviceReasons.permissionBlocked], card offers Settings).
/// 2. location services off → `unavailable`
///    ([StarSphereDeviceReasons.locationServicesOff], card offers the location
///    page). Checked after the permission so a first request always shows
///    the OS dialog.
/// 3. one fix, bounded by the call's `deadline_at`. Coordinates are never
///    invented, cached or logged.
final class StarSphereLocationTool
    implements StarSphereDeviceTool, StarSphereRecoverableTool {
  StarSphereLocationTool(
    this.platform, {
    this.onOpenSettings,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;
  final LocationPlatform platform;

  /// The host's app-settings opener (falls back to the platform's).
  final Future<bool> Function()? onOpenSettings;
  final DateTime Function() _now;

  /// Longest wait for a fix.
  static const maxFixWait = Duration(seconds: 20);

  /// Shortest wait for a fix (a coarse fix usually comes quickly).
  static const minFixWait = Duration(seconds: 3);

  /// Kept free before `deadline_at` to send the result.
  static const answerMargin = Duration(seconds: 3);

  @override
  String get name => StarSphereTools.location;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<bool> recover(StarSphereRecovery recovery) => switch (recovery) {
    StarSphereRecovery.locationServices => platform.openLocationSettings(),
    StarSphereRecovery.appSettings =>
      onOpenSettings?.call() ?? platform.openAppSettings(),
  };

  /// How long to wait for a fix so the result still beats the deadline.
  Duration fixWait(NexaToolCall call) {
    final deadline = call.deadlineAt;
    if (deadline == null) return maxFixWait;
    final left = deadline.difference(_now()) - answerMargin;
    if (left > maxFixWait) return maxFixWait;
    if (left < minFixWait) return minFixWait;
    return left;
  }

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    LocationPermissionState perm;
    try {
      perm = await platform.permission();
      if (perm == LocationPermissionState.denied ||
          perm == LocationPermissionState.notDetermined) {
        perm = await platform.requestPermission();
      }
    } on Object {
      // No activity to show the OS dialog on (e.g. the assistant panel).
      return _fail(
        NexaDeviceErrorCodes.permissionDenied,
        StarSphereDeviceReasons.noActivity,
        true,
      );
    }
    switch (perm) {
      case LocationPermissionState.blocked:
        return _fail(
          NexaDeviceErrorCodes.permissionDenied,
          StarSphereDeviceReasons.permissionBlocked,
        );
      case LocationPermissionState.denied ||
          LocationPermissionState.notDetermined:
        return _fail(
          NexaDeviceErrorCodes.permissionDenied,
          StarSphereDeviceReasons.permissionDenied,
        );
      case LocationPermissionState.granted:
        break;
    }
    if (!await platform.serviceEnabled()) {
      return _fail(
        NexaDeviceErrorCodes.unavailable,
        StarSphereDeviceReasons.locationServicesOff,
        true,
      );
    }
    try {
      final fix = await platform.currentFix(
        // GPS only when asked for: a balanced (network) fix arrives in
        // time for the deadline and is enough for "nearby".
        highAccuracy: call.arguments['accuracy'] == 'fine',
        timeout: fixWait(call),
      );
      return NexaToolCallAnswer.success({
        'latitude': fix.latitude,
        'longitude': fix.longitude,
        'accuracy_m': fix.accuracyMeters,
        'timestamp': fix.timestamp.toUtc().toIso8601String(),
      });
    } on LocationFixException catch (e) {
      return switch (e.code) {
        // Turned off between the check and the fix.
        ClientToolErrorCode.serviceDisabled => _fail(
          NexaDeviceErrorCodes.unavailable,
          StarSphereDeviceReasons.locationServicesOff,
          true,
        ),
        ClientToolErrorCode.permissionDenied ||
        ClientToolErrorCode.permissionBlocked => _fail(
          NexaDeviceErrorCodes.permissionDenied,
          StarSphereDeviceReasons.permissionDenied,
        ),
        _ => _fail(NexaDeviceErrorCodes.unavailable, e.code.name, true),
      };
    }
  }
}

/// `device.camera.capture` → upload → `{asset_id}`.
final class StarSphereCameraTool implements StarSphereDeviceTool {
  StarSphereCameraTool({this.sessionFactory, this.onOpenSettings});
  final NexaCameraSessionFactory? sessionFactory;
  final VoidCallback? onOpenSettings;

  @override
  String get name => StarSphereTools.camera;

  @override
  bool get needsUi => true;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final context = ctx.context;
    if (context == null || !context.mounted) {
      return _fail(NexaDeviceErrorCodes.cancelled);
    }
    final outcome = await Navigator.of(context).push<CameraCaptureOutcome>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => nexaScoped(
          context,
          NexaCameraCaptureScreen(
            sessionFactory: sessionFactory ?? PluginCameraSession.new,
            onOpenSettings: onOpenSettings,
          ),
        ),
      ),
    );
    return switch (outcome) {
      CameraCaptured(:final path) => _uploadFile(
        ctx,
        path,
        'photo-${DateTime.now().millisecondsSinceEpoch}.jpg',
        sdkCapture: true,
      ),
      CameraCaptureFailed(:final code) => _fail(
        code == ClientToolErrorCode.permissionDenied ||
                code == ClientToolErrorCode.permissionBlocked
            ? NexaDeviceErrorCodes.permissionDenied
            : NexaDeviceErrorCodes.unavailable,
      ),
      _ => _fail(NexaDeviceErrorCodes.cancelled),
    };
  }
}

/// `device.photo.pick` → upload → `{asset_id}`.
final class StarSpherePhotoPickTool implements StarSphereDeviceTool {
  StarSpherePhotoPickTool(this.picker);
  final NexaImagePicker picker;

  @override
  String get name => StarSphereTools.photoPick;

  @override
  bool get needsUi => true;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final path = await picker.pickFromLibrary();
    if (path == null) return _fail(NexaDeviceErrorCodes.cancelled);
    final name = path.split(Platform.pathSeparator).last;
    return _uploadFile(
      ctx,
      path,
      uploadMimeFor(name) == null ? '$name.jpg' : name,
    );
  }
}

/// `device.file.pick` → upload → `{asset_id}`.
final class StarSphereFilePickTool implements StarSphereDeviceTool {
  StarSphereFilePickTool(this.picker);
  final NexaFilePicker picker;

  @override
  String get name => StarSphereTools.filePick;

  @override
  bool get needsUi => true;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final f = await picker.pickFile();
    if (f == null) return _fail(NexaDeviceErrorCodes.cancelled);
    return _uploadFile(ctx, f.path, f.name);
  }
}

/// `maps.open_directions` → `{opened}`. The gateway resolves
/// `destination.place_id` to that exact place's coordinates.
final class StarSphereDirectionsTool implements StarSphereDeviceTool {
  StarSphereDirectionsTool(this.opener);
  final UrlOpener opener;

  @override
  String get name => StarSphereTools.directions;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final d = call.arguments['destination'];
    if (d is! Map) return _fail(NexaDeviceErrorCodes.invalidArguments);
    Uri? build({required bool withPlaceId}) => googleMapsDirectionsUrl(
      latitude: (d['latitude'] as num?)?.toDouble(),
      longitude: (d['longitude'] as num?)?.toDouble(),
      placeId: withPlaceId ? d['place_id'] as String? : null,
      name: d['name'] as String?,
      travelMode: call.arguments['mode'] as String?,
    );
    // A gateway-internal place id is not a Google Place ID: fall back to
    // the resolved coordinates (and name).
    final url = build(withPlaceId: true) ?? build(withPlaceId: false);
    if (url == null) return _fail(NexaDeviceErrorCodes.invalidArguments);
    final opened =
        await opener.openInApp(url) || await opener.openInBrowser(url);
    return NexaToolCallAnswer.success({'opened': opened});
  }
}

/// `browser.open_url` → `{opened}`. Opens only the gateway-validated
/// `arguments.url` (https), after the user's approval; never a URL the
/// model wrote into text.
final class StarSphereOpenUrlTool implements StarSphereDeviceTool {
  StarSphereOpenUrlTool(this.opener);
  final UrlOpener opener;

  @override
  String get name => StarSphereTools.openUrl;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final raw = call.arguments['url'];
    if (raw is! String || !isHttpsUrl(raw)) {
      return _fail(NexaDeviceErrorCodes.invalidArguments, 'no validated url');
    }
    final opened = await opener.openInBrowser(Uri.parse(raw));
    return NexaToolCallAnswer.success({'opened': opened});
  }
}

/// `device.network.get_status` → `{online, type}` (never network names).
final class StarSphereNetworkTool implements StarSphereDeviceTool {
  StarSphereNetworkTool(this.network);
  final NexaNetworkPlatform network;

  @override
  String get name => StarSphereTools.network;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final types = await network.connectionTypes();
    final type = types.contains('wifi')
        ? 'wifi'
        : types.contains('mobile') || types.contains('cellular')
        ? 'cellular'
        : types.contains('ethernet')
        ? 'ethernet'
        : types.isEmpty || types.every((t) => t == 'none')
        ? 'none'
        : 'unknown';
    return NexaToolCallAnswer.success({'online': type != 'none', 'type': type});
  }
}

/// `device.share.content` → `{shared}` (the user picks the target).
final class StarSphereShareTool implements StarSphereDeviceTool {
  StarSphereShareTool(this.sheet);
  final NexaShareSheet sheet;

  @override
  String get name => StarSphereTools.share;

  @override
  bool get needsUi => true;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final a = call.arguments;
    final text = [
      if (a['title'] is String) a['title']! as String,
      if (a['text'] is String) a['text']! as String,
    ].join('\n');
    final files = <String>[];
    if (a['asset_id'] case final String assetId) {
      final bytes = await ctx.download(assetId);
      final f = await SdkTempFiles.file('nexa_share_$assetId');
      await f.writeAsBytes(bytes, flush: true);
      files.add(f.path);
    }
    if (text.isEmpty && files.isEmpty) {
      return _fail(NexaDeviceErrorCodes.invalidArguments);
    }
    try {
      final status = await sheet.share(
        text: text.isEmpty ? null : text,
        filePaths: files,
      );
      return NexaToolCallAnswer.success({'shared': status == 'success'});
    } finally {
      for (final p in files) {
        final f = File(p);
        if (f.existsSync()) await f.delete();
      }
    }
  }
}

/// `device.app.open_settings` → `{opened}`.
final class StarSphereSettingsTool implements StarSphereDeviceTool {
  StarSphereSettingsTool(this.location, {this.onOpenSettings});
  final LocationPlatform location;
  final Future<bool> Function()? onOpenSettings;

  @override
  String get name => StarSphereTools.openSettings;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final section = call.arguments['section'] as String? ?? 'app';
    final opened = section == 'location' && !Platform.isIOS
        ? await location.openLocationSettings()
        : await (onOpenSettings?.call() ?? location.openAppSettings());
    return NexaToolCallAnswer.success({'opened': opened});
  }
}

/// Converts `#RRGGBB` (contract palette colors) to a [Color].
Color? colorFromHex(Object? v) {
  if (v is! String || !RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(v)) return null;
  return Color(int.parse('FF${v.substring(1)}', radix: 16));
}

/// The theme a server-resolved `app.theme.apply` call asks for.
NexaThemeSpec? themeSpecOf(NexaToolCall call) {
  final id = call.arguments['palette_id'];
  if (id is! String) return null;
  final colors = <String, Color>{};
  if (call.arguments['colors'] case final Map<Object?, Object?> c) {
    for (final MapEntry(:key, :value) in c.entries) {
      final color = colorFromHex(value);
      if (key is String && color != null) colors[key] = color;
    }
  }
  return NexaThemeSpec(
    paletteId: id,
    colors: colors,
    appearance:
        appearanceFromWire(call.arguments['mode']) ?? NexaAppearance.system,
  );
}

/// `app.theme.apply` → `{status: applied|cancelled, palette_id?, mode?}`.
/// Registered only when the host provides a theme controller. The host
/// previews; nothing is applied without the user's confirmation, which is
/// the approval step (see the tool-call controller).
final class StarSphereThemeApplyTool implements StarSphereDeviceTool {
  const StarSphereThemeApplyTool();

  @override
  String get name => StarSphereTools.themeApply;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final theme = ctx.theme;
    final spec = themeSpecOf(call);
    if (theme == null) return _fail(NexaDeviceErrorCodes.unsupported);
    if (spec == null) return _fail(NexaDeviceErrorCodes.invalidArguments);
    if (!await theme.applySpec(spec)) {
      await theme.cancelPreview();
      return const NexaToolCallAnswer.success({'status': 'cancelled'});
    }
    await ctx.saveThemePreference?.call(spec.paletteId, spec.appearance);
    return NexaToolCallAnswer.success({
      'status': 'applied',
      'palette_id': spec.paletteId,
      'mode': spec.appearance.name,
    });
  }
}

/// `app.theme.reset` → `{status: reset|cancelled}`.
final class StarSphereThemeResetTool implements StarSphereDeviceTool {
  const StarSphereThemeResetTool();

  @override
  String get name => StarSphereTools.themeReset;

  @override
  bool get needsUi => false;

  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    final theme = ctx.theme;
    if (theme == null) return _fail(NexaDeviceErrorCodes.unsupported);
    final ok = await theme.reset();
    if (ok) {
      await ctx.saveThemePreference?.call(
        theme.appliedPaletteId,
        theme.appliedAppearance,
      );
    }
    return NexaToolCallAnswer.success({'status': ok ? 'reset' : 'cancelled'});
  }
}

/// The device tools this client offers, from the host's options.
List<StarSphereDeviceTool> starSphereDeviceTools(
  NexaClientToolOptions o, {
  NexaHostThemeController? theme,
}) {
  final loc = o.locationPlatform ?? const GeolocatorLocationPlatform();
  final opener = o.urlOpener ?? const PluginUrlOpener();
  return [
    if (o.location)
      StarSphereLocationTool(
        loc,
        onOpenSettings: o.onOpenSettings == null
            ? null
            : () async {
                o.onOpenSettings!();
                return true;
              },
      ),
    if (o.camera)
      StarSphereCameraTool(
        sessionFactory: o.cameraSessionFactory,
        onOpenSettings: o.onOpenSettings,
      ),
    if (o.photoLibrary)
      StarSpherePhotoPickTool(o.imagePicker ?? const PluginImagePicker()),
    if (o.files)
      StarSphereFilePickTool(o.filePicker ?? const PluginFilePicker()),
    if (o.directions) StarSphereDirectionsTool(opener),
    if (o.browser) StarSphereOpenUrlTool(opener),
    if (o.network)
      StarSphereNetworkTool(o.networkPlatform ?? const PluginNetworkPlatform()),
    if (o.share) StarSphereShareTool(o.shareSheet ?? const PluginShareSheet()),
    if (o.settings)
      StarSphereSettingsTool(
        loc,
        onOpenSettings: o.onOpenSettings == null
            ? null
            : () async {
                o.onOpenSettings!();
                return true;
              },
      ),
    if (o.microphoneSample)
      StarSphereRecordSampleTool(
        recorder: o.microphoneRecorder,
        onOpenSettings: o.onOpenSettings,
      ),
    // Theme tools only with a host theme callback (contract `theme`).
    if (theme != null) ...const [
      StarSphereThemeApplyTool(),
      StarSphereThemeResetTool(),
    ],
  ];
}
