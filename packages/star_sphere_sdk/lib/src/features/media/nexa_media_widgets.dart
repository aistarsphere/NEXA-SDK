import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_draft.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_strip.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_device_actions.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// "Add to conversation": camera, gallery, file, location (each only when
/// the host enabled it), on the skin's sheet (design: Attach board, step 1;
/// the in-sheet recent-photos row is not built: it would need a gallery
/// plugin, «كل الصور» is the gallery row).
Future<void> showNexaAttachSheet(
  BuildContext context,
  NexaDeviceActions actions, {
  NexaItemSurface surface = NexaItemSurface.chat,
  StarSphereAttachmentDraft? draft,
}) async {
  final l10n = NexaLocalizations.of(context);
  final limits = draft?.limits;
  Widget row(
    BuildContext sheetContext,
    String key,
    String value,
    IconData icon,
    String title,
    String subtitle, {
    required bool first,
  }) {
    final skin = StarSphereSkin.of(sheetContext);
    final rtl = Directionality.of(sheetContext) == TextDirection.rtl;
    return DecoratedBox(
      decoration: BoxDecoration(
        border: first ? null : Border(top: BorderSide(color: skin.line)),
      ),
      child: InkWell(
        key: Key(key),
        onTap: () => Navigator.pop(sheetContext, value),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: skin.accentSoft,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 21, color: skin.accentInk),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: skin.ink,
                        ),
                      ),
                      Text(
                        subtitle,
                        style: TextStyle(fontSize: 12.5, color: skin.muted),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Icon(
                  rtl
                      ? Icons.chevron_left_rounded
                      : Icons.chevron_right_rounded,
                  size: 18,
                  color: skin.muted,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  final choice = await showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    elevation: 0,
    builder: (sheetContext) => nexaScoped(
      context,
      Builder(
        builder: (sheetContext) {
          final skin = StarSphereSkin.of(sheetContext);
          final entries = [
            if (actions.canTakePhoto)
              (
                'nexa_attach_camera',
                'camera',
                Icons.photo_camera_outlined,
                l10n.attachTakePhoto,
                l10n.attachTakePhotoSub,
              ),
            if (actions.canChooseImage)
              (
                'nexa_attach_library',
                'library',
                Icons.photo_library_outlined,
                l10n.attachChooseImage,
                limits == null
                    ? l10n.attachChooseImageSub
                    : l10n.draftPhotosSub(draft!.remaining),
              ),
            if (actions.canChooseFile)
              (
                'nexa_attach_file',
                'file',
                Icons.description_outlined,
                l10n.attachChooseFile,
                limits == null
                    ? l10n.attachChooseFileSub
                    : l10n.draftDocumentsSub(limits.maxCount),
              ),
            if (actions.canShareLocation)
              (
                'nexa_attach_location',
                'location',
                Icons.location_on_outlined,
                l10n.attachShareLocation,
                l10n.attachShareLocationSub,
              ),
          ];
          return StarSphereSkinSurface(
            sheet: true,
            radius: const BorderRadius.vertical(
              top: Radius.circular(StarSphereSkin.sheetRadius),
            ),
            child: SafeArea(
              top: false,
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 18),
                child: Column(
                  key: const Key('nexa_attach_sheet'),
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Container(
                        width: 40,
                        height: 5,
                        margin: const EdgeInsets.only(bottom: 6),
                        decoration: BoxDecoration(
                          color: skin.line,
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    ),
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            l10n.attachButton,
                            style: TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: skin.ink,
                            ),
                          ),
                        ),
                        IconButton(
                          key: const Key('nexa_attach_close'),
                          tooltip: l10n.mediaClose,
                          onPressed: () => Navigator.pop(sheetContext),
                          style: IconButton.styleFrom(
                            backgroundColor: skin.surface2,
                            foregroundColor: skin.ink,
                            fixedSize: const Size.square(44),
                          ),
                          icon: const Icon(Icons.close_rounded, size: 18),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (final (i, e) in entries.indexed)
                      row(
                        sheetContext,
                        e.$1,
                        e.$2,
                        e.$3,
                        e.$4,
                        e.$5,
                        first: i == 0,
                      ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    ),
  );
  if (!context.mounted) return;
  if (draft != null && choice != null && choice != 'location') {
    await _addToDraft(context, actions, draft, choice);
    return;
  }
  switch (choice) {
    case 'camera':
      await actions.takePhoto(context, surface: surface);
    case 'library':
      await actions.chooseImage(context, surface: surface);
    case 'location':
      await actions.shareLocation(context, surface: surface);
    case 'file':
      final messenger = ScaffoldMessenger.maybeOf(context);
      final problem = await actions.chooseFile(surface: surface);
      if (problem != null) {
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              problem == 'too_large' ? l10n.fileTooLarge : l10n.fileUnsupported,
            ),
          ),
        );
      }
  }
}

/// Photos, documents or a camera photo for the message being written. A
/// refused file is shown in the tray (ringed, one sentence), not in a
/// snack bar.
Future<void> _addToDraft(
  BuildContext context,
  NexaDeviceActions actions,
  StarSphereAttachmentDraft draft,
  String choice,
) async {
  final l10n = NexaLocalizations.of(context);
  final messenger = ScaffoldMessenger.maybeOf(context);
  final limits = draft.limits;
  final refusals = StarSphereDraftRefusals.of(draft);
  if (draft.isFull) {
    messenger?.showSnackBar(
      SnackBar(content: Text(l10n.draftTooMany(limits.maxCount))),
    );
    return;
  }
  final picker =
      actions.options.multiFilePicker ?? const PluginMultiFilePicker();
  final List<PickedFile> picked;
  try {
    picked = switch (choice) {
      'camera' => [?await picker.takePhoto()],
      'library' => await picker.pickPhotos(limit: draft.remaining),
      _ => await picker.pickDocuments(extensions: limits.documentExtensions),
    };
  } on Object catch (e) {
    draft.diagnostics?.record('chat.draft_pick_failed', {
      'source': choice,
      'error_type': e.runtimeType.toString(),
    });
    messenger?.showSnackBar(
      SnackBar(
        key: const Key('star_sphere_draft_pick_failed'),
        content: Text(l10n.draftPickFailed),
      ),
    );
    return;
  }
  draft.diagnostics?.record('chat.draft_pick', {
    'source': choice,
    'picked': picked.length,
  });
  if (picked.isEmpty) return;
  // Only as many as still fit; the rest is refused as too many.
  refusals.set(await draft.add(picked));
}

/// Opens [a] full screen; "Ask about this image" sets the reference.
/// [photos] (the photos of the same message, [a] among them) adds a
/// thumbnail strip and a counter; [sender] (default: "You" for the user's
/// photos, the AI label for generated ones), [caption] and [sentAt]
/// (default: the attachment's time) are shown with it.
void openNexaImage(
  BuildContext context,
  NexaAttachment a,
  NexaDeviceActions? actions, {
  List<NexaAttachment>? photos,
  String? sender,
  String? caption,
  DateTime? sentAt,
}) {
  final list = photos == null || photos.isEmpty ? [a] : photos;
  final i = list.indexWhere((p) => p.id == a.id);
  unawaited(
    openNexaPhotos(
      context,
      [for (final p in list) NexaPhotoSource.attachment(p)],
      initialIndex: i < 0 ? 0 : i,
      sender: sender,
      caption: caption,
      sentAt: sentAt,
      onAskAbout: actions?.askAbout,
    ),
  );
}

/// Opens [photos] full screen on black at [initialIndex] (design: Media
/// board, Viewer): who sent it, [caption], a thumbnail strip and a counter
/// when there are several; ✕ returns.
Future<void> openNexaPhotos(
  BuildContext context,
  List<NexaPhotoSource> photos, {
  int initialIndex = 0,
  String? sender,
  String? caption,
  DateTime? sentAt,
  ValueChanged<NexaAttachment>? onAskAbout,
}) => Navigator.of(context).push(
  MaterialPageRoute<void>(
    fullscreenDialog: true,
    builder: (_) => nexaScoped(
      context,
      NexaPhotoViewer(
        photos: photos,
        initialIndex: initialIndex,
        sender: sender,
        caption: caption,
        sentAt: sentAt,
        onAskAbout: onAskAbout,
      ),
    ),
  ),
);

/// Where a photo's pixels come from: an attachment (a file on this device
/// or a URL) or a server asset (owner-only bytes, fetched on demand).
@immutable
final class NexaPhotoSource {
  const NexaPhotoSource.attachment(NexaAttachment this.attachment)
    : assetId = null,
      bytes = null,
      fromUser = null;

  const NexaPhotoSource.asset(
    String this.assetId,
    Future<Uint8List> Function(String assetId) this.bytes, {
    this.fromUser = true,
  }) : attachment = null;

  final NexaAttachment? attachment;
  final String? assetId;
  final Future<Uint8List> Function(String assetId)? bytes;

  /// An asset the user sent (an attachment says it by its origin).
  final bool? fromUser;

  bool get isUsers =>
      fromUser ??
      switch (attachment?.origin) {
        NexaAttachmentOrigin.generated || NexaAttachmentOrigin.edited => false,
        _ => true,
      };

  String get id => attachment?.id ?? assetId!;
}

/// The pixels of one [NexaPhotoSource], decoded at [cacheWidth] (logical
/// px × device pixel ratio) when given.
class _Photo extends StatefulWidget {
  const _Photo({
    required this.source,
    this.width,
    this.fit = BoxFit.cover,
    this.dark = false,
  });

  final NexaPhotoSource source;

  /// The width shown (decoded at width × dpr); null: full size.
  final double? width;
  final BoxFit fit;

  /// On the viewer's black (placeholders in white).
  final bool dark;

  @override
  State<_Photo> createState() => _PhotoState();
}

class _PhotoState extends State<_Photo> {
  Future<Uint8List>? _bytes;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(_Photo old) {
    super.didUpdateWidget(old);
    if (old.source.id != widget.source.id) _load();
  }

  void _load() {
    final s = widget.source;
    _bytes = s.assetId != null ? s.bytes!(s.assetId!) : null;
  }

  Widget _placeholder(IconData icon, {bool busy = false}) {
    final skin = StarSphereSkin.of(context);
    return ColoredBox(
      color: widget.dark ? Colors.transparent : skin.surface2,
      child: Center(
        child: busy
            ? SizedBox.square(
                dimension: 20,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: widget.dark ? Colors.white70 : skin.muted,
                ),
              )
            : Icon(icon, color: widget.dark ? Colors.white54 : skin.muted),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final w = widget.width;
    final cacheWidth = w == null
        ? null
        : (w * MediaQuery.devicePixelRatioOf(context)).round();
    final a = widget.source.attachment;
    if (a != null) {
      final Widget remote = a.remoteUrl != null
          ? Image.network(
              a.remoteUrl.toString(),
              fit: widget.fit,
              cacheWidth: cacheWidth,
              errorBuilder: (_, _, _) =>
                  _placeholder(Icons.image_not_supported_outlined),
            )
          : _placeholder(Icons.image_not_supported_outlined);
      final path = a.localPath;
      // A local file that is gone falls back when it fails to load (no
      // file-system call during build).
      return path != null
          ? Image.file(
              File(path),
              fit: widget.fit,
              cacheWidth: cacheWidth,
              errorBuilder: (_, _, _) => remote,
            )
          : remote;
    }
    return FutureBuilder<Uint8List>(
      future: _bytes,
      builder: (context, snap) => snap.hasData
          ? Image.memory(
              snap.data!,
              fit: widget.fit,
              cacheWidth: cacheWidth,
              errorBuilder: (_, _, _) =>
                  _placeholder(Icons.broken_image_outlined),
            )
          : snap.hasError
          ? _placeholder(Icons.broken_image_outlined)
          : _placeholder(Icons.image_outlined, busy: true),
    );
  }
}

/// The user's bubble fill (Glass: the accent gradient at 135°), as the
/// text bubble draws it.
BoxDecoration nexaUserBubbleDecoration(
  BuildContext context, {
  required BorderRadiusGeometry radius,
  bool fromUser = true,
  Color? ring,
}) {
  final skin = StarSphereSkin.of(context);
  final colors = Theme.of(context).extension<NexaColors>();
  final fill = fromUser
      ? (colors?.userBubble ?? skin.userBubble)
      : skin.surface2;
  return BoxDecoration(
    color: fill,
    gradient:
        fromUser &&
            skin.userBubbleGradient.length >= 2 &&
            (colors == null || colors.userBubble == skin.userBubble)
        ? LinearGradient(
            begin: AlignmentDirectional.topStart,
            end: AlignmentDirectional.bottomEnd,
            colors: skin.userBubbleGradient,
          )
        : null,
    borderRadius: radius,
    border: ring == null ? null : Border.all(color: ring, width: 1.5),
  );
}

/// Text on [nexaUserBubbleDecoration].
Color nexaOnUserBubble(BuildContext context, {bool fromUser = true}) {
  final skin = StarSphereSkin.of(context);
  if (!fromUser) return skin.ink;
  return Theme.of(context).extension<NexaColors>()?.onUserBubble ??
      skin.onUserBubble;
}

/// The width of one photo in the conversation (Media board: 230).
const double nexaPhotoWidth = 230;

/// The user's corners: a bubble's, the end-bottom corner tucked.
const BorderRadiusDirectional _userCorners = BorderRadiusDirectional.only(
  topStart: Radius.circular(22),
  topEnd: Radius.circular(22),
  bottomStart: Radius.circular(22),
  bottomEnd: Radius.circular(6),
);

/// One photo in the user's bubble position: 230 wide, a bubble's corners,
/// ringed in the error tone when [failed], [overlay] on top.
class NexaUserPhoto extends StatelessWidget {
  const NexaUserPhoto({
    required this.source,
    this.height,
    this.onOpen,
    this.failed = false,
    this.overlay = const [],
    this.semanticsLabel,
    super.key,
  });

  final NexaPhotoSource source;
  final double? height;
  final VoidCallback? onOpen;
  final bool failed;
  final List<Widget> overlay;
  final String? semanticsLabel;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    return Semantics(
      image: true,
      button: onOpen != null,
      label: semanticsLabel ?? l10n.mediaPhoto,
      child: GestureDetector(
        onTap: onOpen,
        child: ClipRRect(
          borderRadius: _userCorners,
          child: SizedBox(
            width: nexaPhotoWidth,
            height: height ?? nexaPhotoWidth * 0.75,
            child: Stack(
              fit: StackFit.expand,
              children: [
                _Photo(source: source, width: nexaPhotoWidth),
                ...overlay,
                if (failed)
                  IgnorePointer(
                    child: DecoratedBox(
                      decoration: BoxDecoration(
                        borderRadius: _userCorners,
                        border: Border.all(color: skin.error, width: 1.5),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The height of a 230-wide photo with the image's own proportions when
/// they are known.
double _photoHeight(NexaAttachment a) {
  final w = a.width;
  final h = a.height;
  if (w == null || h == null || w <= 0 || h <= 0) return nexaPhotoWidth * 0.75;
  return (nexaPhotoWidth * h / w).clamp(130.0, 300.0);
}

/// The state shown at the end of a [NexaFileCard].
enum NexaFileCardState { none, open, uploading, failed }

/// A file in the conversation (Media board): a type tile, the name (wraps,
/// keeps its own direction), type and size, and one state at the end. In
/// the user's position it is 78 % of the width on the user's bubble fill.
class NexaFileCard extends StatelessWidget {
  const NexaFileCard({
    required this.name,
    this.mime,
    this.sizeBytes,
    this.state = NexaFileCardState.none,
    this.progress,
    this.fromUser = true,
    this.onTap,
    this.trailing,
    this.statusText,
    super.key,
  });

  final String name;
  final String? mime;
  final int? sizeBytes;
  final NexaFileCardState state;

  /// 0..1 while uploading.
  final double? progress;
  final bool fromUser;
  final VoidCallback? onTap;

  /// Replaces the state icon at the end (a menu).
  final Widget? trailing;

  /// Replaces the type line (e.g. "Upload failed").
  final String? statusText;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final on = nexaOnUserBubble(context, fromUser: fromUser);
    final failed = state == NexaFileCardState.failed;
    final bytes = sizeBytes;
    final size = bytes == null
        ? null
        : bytes >= 1024 * 1024
        ? '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB'
        : '${(bytes / 1024).ceil()} KB';
    final type = starSphereFileType(mime, name);
    final percent = ((progress ?? 0) * 100).round();
    final meta = TextStyle(fontSize: 12, color: on.withValues(alpha: 0.75));
    final end =
        trailing ??
        switch (state) {
          NexaFileCardState.open => Icon(
            Icons.open_in_new_rounded,
            semanticLabel: l10n.mediaOpen,
            size: 20,
            color: on.withValues(alpha: 0.7),
          ),
          NexaFileCardState.uploading => SizedBox.square(
            dimension: 20,
            child: CircularProgressIndicator(
              key: const Key('nexa_attachment_progress'),
              value: progress,
              strokeWidth: 2,
              color: on.withValues(alpha: 0.8),
            ),
          ),
          NexaFileCardState.failed => Icon(
            Icons.error_outline_rounded,
            size: 20,
            color: skin.error,
          ),
          NexaFileCardState.none => null,
        };
    final radius = BorderRadiusDirectional.only(
      topStart: const Radius.circular(20),
      topEnd: const Radius.circular(20),
      bottomStart: Radius.circular(fromUser ? 20 : 6),
      bottomEnd: Radius.circular(fromUser ? 6 : 20),
    );
    return FractionallySizedBox(
      widthFactor: 0.78,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius.resolve(Directionality.of(context)),
          child: Ink(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: nexaUserBubbleDecoration(
              context,
              radius: radius,
              fromUser: fromUser,
              ring: failed ? skin.error : null,
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 52,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: skin.bg,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    type,
                    textDirection: TextDirection.ltr,
                    textScaler: TextScaler.noScaling,
                    maxLines: 1,
                    overflow: TextOverflow.clip,
                    style: TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 10.5,
                      fontWeight: FontWeight.w600,
                      color: skin.accentInk,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        name,
                        textDirection: nexaTextDirectionOf(name),
                        style: TextStyle(
                          fontSize: 14,
                          height: 1.4,
                          fontWeight: FontWeight.w700,
                          color: on,
                        ),
                      ),
                      Wrap(
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          if (statusText != null)
                            Text(statusText!, style: meta)
                          else if (state == NexaFileCardState.uploading)
                            Text(l10n.draftUploading(percent), style: meta)
                          else
                            Text(
                              type,
                              textDirection: TextDirection.ltr,
                              style: meta,
                            ),
                          if (size != null) ...[
                            Text(' · ', style: meta),
                            Text(
                              size,
                              textDirection: TextDirection.ltr,
                              style: meta,
                            ),
                          ],
                        ],
                      ),
                    ],
                  ),
                ),
                if (end != null) ...[const SizedBox(width: 8), end],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// An image or file in the conversation, with its delivery state: uploading
/// (percent + cancel), failed (ringed in the error tone, «Resend / Delete»
/// when [onRetry] / [onCancel] are given), cancelled, or on this device
/// only while the service cannot receive attachments. The user's items sit
/// at the end side (one photo 230 wide with a bubble's corners, a file as
/// a card at 78 % width); assistant images keep the start side and the AI
/// badge.
class NexaAttachmentBubble extends StatelessWidget {
  const NexaAttachmentBubble({
    required this.item,
    this.onOpen,
    this.onCancel,
    this.onRetry,
    super.key,
  });

  final NexaAttachmentItem item;
  final VoidCallback? onOpen;

  /// Cancels an upload; for a failed one, deletes it («حذف»).
  final VoidCallback? onCancel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final a = item.attachment;
    final isReference = item.caption != null;
    final fromUser = item.fromUser;
    final uploading = a.status == NexaAttachmentStatus.uploading;
    final failed = a.status == NexaAttachmentStatus.failed;
    final info = switch (a.status) {
      NexaAttachmentStatus.uploadUnavailable =>
        isReference ? l10n.referenceNotSent : l10n.attachmentNotSent,
      NexaAttachmentStatus.cancelled => l10n.attachmentCancelled,
      _ => null,
    };
    final ai =
        a.origin == NexaAttachmentOrigin.generated ||
        a.origin == NexaAttachmentOrigin.edited;
    final source = NexaPhotoSource.attachment(a);
    final percent = ((a.progress ?? 0) * 100).round();

    final Widget body;
    if (!a.isImage) {
      body = NexaFileCard(
        key: Key('nexa_file_${a.id}'),
        name: a.name ?? a.id,
        mime: a.mimeType,
        sizeBytes: a.byteLength,
        fromUser: fromUser,
        progress: a.progress,
        onTap: onOpen,
        state: uploading
            ? NexaFileCardState.uploading
            : failed
            ? NexaFileCardState.failed
            : onOpen != null
            ? NexaFileCardState.open
            : NexaFileCardState.none,
        statusText: failed ? l10n.attachmentFailed : null,
        trailing: uploading && onCancel != null
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(
                      key: const Key('nexa_attachment_progress'),
                      value: a.progress,
                      strokeWidth: 2,
                      color: nexaOnUserBubble(context, fromUser: fromUser),
                    ),
                  ),
                  _CancelButton(onCancel: onCancel!),
                ],
              )
            : null,
      );
    } else if (isReference) {
      // The image the message referred to: a small thumbnail and its text.
      body = Semantics(
        image: true,
        button: onOpen != null,
        label: l10n.imageReference,
        child: GestureDetector(
          onTap: onOpen,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox.square(
                  dimension: 56,
                  child: _Photo(source: source, width: 56),
                ),
              ),
              const SizedBox(width: 10),
              Flexible(
                child: Text(
                  '${l10n.imageReference}: ${item.caption}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: skin.muted),
                ),
              ),
            ],
          ),
        ),
      );
    } else {
      final overlay = <Widget>[
        if (uploading)
          ColoredBox(
            color: skin.scrim,
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 6,
                children: [
                  SizedBox.square(
                    dimension: 28,
                    child: CircularProgressIndicator(
                      key: const Key('nexa_attachment_progress'),
                      value: a.progress,
                      strokeWidth: 2.5,
                      // On the scrim over the photo, in every skin.
                      color: Colors.white,
                    ),
                  ),
                  Text(
                    '$percent%',
                    textDirection: TextDirection.ltr,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (uploading && onCancel != null)
          PositionedDirectional(
            top: 0,
            end: 0,
            child: _CancelButton(onCancel: onCancel!, onScrim: true),
          ),
        if (ai)
          PositionedDirectional(
            top: 8,
            start: 8,
            child: Container(
              key: const Key('nexa_ai_badge'),
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: skin.ink.withValues(alpha: 0.85),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                a.origin == NexaAttachmentOrigin.edited
                    ? l10n.imageEdited
                    : l10n.imageGenerated,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  color: skin.bg,
                ),
              ),
            ),
          ),
      ];
      body = fromUser
          ? NexaUserPhoto(
              source: source,
              height: _photoHeight(a),
              onOpen: onOpen,
              failed: failed,
              overlay: overlay,
              semanticsLabel: l10n.imageReference,
            )
          : Semantics(
              image: true,
              button: onOpen != null,
              label: l10n.imageReference,
              child: GestureDetector(
                onTap: onOpen,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: SizedBox(
                    width: nexaPhotoWidth,
                    height: _photoHeight(a),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _Photo(source: source, width: nexaPhotoWidth),
                        ...overlay,
                      ],
                    ),
                  ),
                ),
              ),
            );
    }

    return Align(
      alignment: fromUser
          ? AlignmentDirectional.centerEnd
          : AlignmentDirectional.centerStart,
      child: Column(
        key: Key('nexa_attachment_${a.id}'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: fromUser
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        children: [
          body,
          if (failed)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Wrap(
                alignment: fromUser ? WrapAlignment.end : WrapAlignment.start,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        size: 15,
                        color: skin.error,
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          l10n.attachmentFailed,
                          key: const Key('nexa_attachment_status'),
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: skin.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (onRetry != null)
                    TextButton.icon(
                      key: const Key('nexa_attachment_retry'),
                      onPressed: onRetry,
                      style: TextButton.styleFrom(
                        backgroundColor: skin.errorSoft,
                        foregroundColor: skin.error,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      icon: const Icon(Icons.refresh_rounded, size: 16),
                      label: Text(l10n.mediaResend),
                    ),
                  if (onCancel != null)
                    TextButton(
                      key: const Key('nexa_attachment_delete'),
                      onPressed: onCancel,
                      style: TextButton.styleFrom(
                        foregroundColor: skin.muted,
                        minimumSize: const Size(0, 44),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      child: Text(l10n.deleteAction),
                    ),
                ],
              ),
            ),
          if (info != null)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 280),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 14,
                      color: skin.muted,
                    ),
                    const SizedBox(width: 4),
                    Flexible(
                      child: Text(
                        info,
                        key: const Key('nexa_attachment_status'),
                        style: TextStyle(fontSize: 11.5, color: skin.muted),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _CancelButton extends StatelessWidget {
  const _CancelButton({required this.onCancel, this.onScrim = false});

  final VoidCallback onCancel;
  final bool onScrim;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return IconButton(
      key: const Key('nexa_attachment_cancel'),
      tooltip: NexaLocalizations.of(context).attachmentCancel,
      onPressed: onCancel,
      icon: const Icon(Icons.close_rounded, size: 18),
      color: onScrim ? Colors.white : skin.muted,
      constraints: const BoxConstraints.tightFor(width: 44, height: 44),
      padding: EdgeInsets.zero,
    );
  }
}

/// Several photos of one message (Media board): a 2 × 2 grid of 110 px
/// tiles with 3 px gaps, the outer corners a bubble's; more than four show
/// «+n» on the fourth tile. One photo is shown 230 wide.
///
/// [items] are the message's photos in order: [NexaAttachmentItem]s and
/// [NexaAssetItem]s (an asset needs [assetBytes]); other items and files
/// are skipped. Tapping a tile calls [onOpen] with its index in the photos
/// (the «+n» tile: index 3); without [onOpen] the viewer opens on all of
/// them, with [sender] and [caption].
class NexaPhotoGroup extends StatelessWidget {
  const NexaPhotoGroup({
    required this.items,
    this.assetBytes,
    this.onOpen,
    this.fromUser = true,
    this.sender,
    this.caption,
    super.key,
  });

  final List<NexaConversationItem> items;
  final Future<Uint8List> Function(String assetId)? assetBytes;
  final ValueChanged<int>? onOpen;

  /// At the end side with the user's corners (false: the assistant's).
  final bool fromUser;
  final String? sender;
  final String? caption;

  static const double tile = 110;
  static const double gap = 3;

  /// The photos of [items], in order.
  List<NexaPhotoSource> get photos => [
    for (final item in items)
      switch (item) {
        NexaAttachmentItem(:final attachment) when attachment.isImage =>
          NexaPhotoSource.attachment(attachment),
        NexaAssetItem(:final asset) when asset.isImage && assetBytes != null =>
          NexaPhotoSource.asset(
            asset.id,
            assetBytes!,
            fromUser: !asset.generated,
          ),
        _ => null,
      },
  ].nonNulls.toList();

  void _open(BuildContext context, List<NexaPhotoSource> all, int i) {
    if (onOpen case final open?) return open(i);
    unawaited(
      openNexaPhotos(
        context,
        all,
        initialIndex: i,
        sender: sender,
        caption: caption,
        sentAt: items.firstOrNull?.createdAt,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final all = photos;
    if (all.isEmpty) return const SizedBox.shrink();
    final align = fromUser
        ? AlignmentDirectional.centerEnd
        : AlignmentDirectional.centerStart;
    if (all.length == 1) {
      return Align(
        key: const Key('nexa_photo_group'),
        alignment: align,
        child: NexaUserPhoto(
          key: const Key('nexa_photo_group_tile_0'),
          source: all.single,
          onOpen: () => _open(context, all, 0),
        ),
      );
    }
    final shown = all.length > 4 ? 4 : all.length;
    final more = all.length > 4 ? all.length - 3 : 0;
    final rows = (shown + 1) ~/ 2;
    const big = Radius.circular(22);
    const small = Radius.circular(6);
    Widget tileAt(int i) {
      final r = i ~/ 2;
      final c = i % 2;
      final last = r == rows - 1;
      final radius = BorderRadiusDirectional.only(
        topStart: r == 0 && c == 0 ? big : small,
        topEnd: r == 0 && c == 1 ? big : small,
        bottomStart: last && c == 0 && fromUser ? big : small,
        bottomEnd: last && (c == 1 || i == shown - 1) && !fromUser
            ? big
            : small,
      );
      final isMore = more > 0 && i == 3;
      return Semantics(
        image: true,
        button: true,
        label: isMore ? l10n.mediaMorePhotos(more) : l10n.mediaPhoto,
        excludeSemantics: true,
        child: GestureDetector(
          key: Key(
            isMore ? 'nexa_photo_group_more' : 'nexa_photo_group_tile_$i',
          ),
          onTap: () => _open(context, all, i),
          child: ClipRRect(
            borderRadius: radius,
            child: SizedBox.square(
              dimension: tile,
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _Photo(source: all[i], width: tile),
                  if (isMore)
                    ColoredBox(
                      color: skin.scrim,
                      child: Center(
                        child: Text(
                          '+$more',
                          textDirection: TextDirection.ltr,
                          style: const TextStyle(
                            // On the scrim over the photo, in every skin.
                            color: Colors.white,
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Align(
      alignment: align,
      child: Semantics(
        container: true,
        label: l10n.mediaPhotos(all.length),
        child: Column(
          key: const Key('nexa_photo_group'),
          mainAxisSize: MainAxisSize.min,
          spacing: gap,
          children: [
            for (var r = 0; r < rows; r++)
              Row(
                mainAxisSize: MainAxisSize.min,
                spacing: gap,
                children: [
                  for (var i = r * 2; i < shown && i < r * 2 + 2; i++)
                    tileAt(i),
                  // An odd last photo keeps its column.
                  if (r * 2 + 1 >= shown) const SizedBox(width: tile),
                ],
              ),
          ],
        ),
      ),
    );
  }
}

/// Photos full screen on black (Media board, Viewer): ✕, who sent it and
/// when, the photo (pinch to zoom, swipe between photos), the caption, a
/// thumbnail strip and a counter when there are several. Share when the
/// photo is a file on this device; "Ask about this image" when
/// [onAskAbout] is given and the photo is an attachment.
class NexaPhotoViewer extends StatefulWidget {
  const NexaPhotoViewer({
    required this.photos,
    this.initialIndex = 0,
    this.sender,
    this.caption,
    this.sentAt,
    this.onAskAbout,
    super.key,
  });

  final List<NexaPhotoSource> photos;
  final int initialIndex;

  /// Who sent the photos (default: "You" for the user's, the AI label for
  /// generated ones).
  final String? sender;
  final String? caption;
  final DateTime? sentAt;
  final ValueChanged<NexaAttachment>? onAskAbout;

  @override
  State<NexaPhotoViewer> createState() => _NexaPhotoViewerState();
}

class _NexaPhotoViewerState extends State<NexaPhotoViewer> {
  late int _index = widget.initialIndex.clamp(0, widget.photos.length - 1);
  late final PageController _pages = PageController(initialPage: _index);

  @override
  void dispose() {
    _pages.dispose();
    super.dispose();
  }

  void _go(int i) {
    if (NexaMotion.reduced(context)) {
      _pages.jumpToPage(i);
    } else {
      unawaited(
        _pages.animateToPage(
          i,
          duration: NexaMotion.medium,
          curve: NexaMotion.standard,
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final photos = widget.photos;
    final current = photos[_index];
    final a = current.attachment;
    final sender =
        widget.sender ??
        (current.isUsers
            ? l10n.mediaYou
            : a?.origin == NexaAttachmentOrigin.edited
            ? l10n.imageEdited
            : l10n.imageGenerated);
    final at = widget.sentAt ?? a?.createdAt;
    final time = at == null
        ? null
        : MaterialLocalizations.of(
            context,
          ).formatTimeOfDay(TimeOfDay.fromDateTime(at.toLocal()));
    final path = a?.localPath;
    // The viewer is opened on a tap: one check for the share action.
    final exists = path != null && File(path).existsSync();
    final several = photos.length > 1;
    const white = Colors.white;
    final ask = widget.onAskAbout;
    return Scaffold(
      key: const Key('nexa_image_viewer'),
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 60),
              child: Row(
                children: [
                  const SizedBox(width: 8),
                  IconButton(
                    key: const Key('nexa_image_close'),
                    tooltip: l10n.mediaClose,
                    onPressed: () => Navigator.of(context).maybePop(),
                    style: IconButton.styleFrom(
                      backgroundColor: white.withValues(alpha: 0.14),
                      foregroundColor: white,
                      fixedSize: const Size.square(44),
                    ),
                    icon: const Icon(Icons.close_rounded, size: 20),
                  ),
                  Expanded(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          sender,
                          key: const Key('nexa_image_sender'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: white,
                            fontSize: 14.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        if (time != null)
                          Text(
                            time,
                            maxLines: 1,
                            style: TextStyle(
                              color: white.withValues(alpha: 0.7),
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (exists)
                    IconButton(
                      key: const Key('nexa_image_share'),
                      tooltip: l10n.imageShare,
                      color: white,
                      icon: const Icon(Icons.ios_share_rounded),
                      onPressed: () => unawaited(
                        const PluginShareSheet().share(filePaths: [path]),
                      ),
                    )
                  else
                    const SizedBox(width: 48),
                  const SizedBox(width: 8),
                ],
              ),
            ),
            Expanded(
              child: PageView.builder(
                key: const Key('nexa_image_pages'),
                controller: _pages,
                itemCount: photos.length,
                onPageChanged: (i) => setState(() => _index = i),
                itemBuilder: (context, i) => InteractiveViewer(
                  maxScale: 5,
                  child: Center(
                    child: _Photo(
                      source: photos[i],
                      fit: BoxFit.contain,
                      dark: true,
                    ),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  if (widget.caption case final caption?
                      when caption.trim().isNotEmpty)
                    Text(
                      caption,
                      key: const Key('nexa_image_caption'),
                      textAlign: TextAlign.center,
                      textDirection: nexaTextDirectionOf(caption),
                      maxLines: 4,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: white,
                        fontSize: 14.5,
                        height: 1.5,
                      ),
                    ),
                  if (several) ...[
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        spacing: 8,
                        children: [
                          for (final (i, p) in photos.indexed)
                            Semantics(
                              button: true,
                              selected: i == _index,
                              label: l10n.mediaCounter(i + 1, photos.length),
                              excludeSemantics: true,
                              child: GestureDetector(
                                key: Key('nexa_image_thumb_$i'),
                                onTap: () => _go(i),
                                child: AnimatedOpacity(
                                  opacity: i == _index ? 1 : 0.55,
                                  duration: NexaMotion.of(
                                    context,
                                    NexaMotion.short,
                                  ),
                                  child: Container(
                                    width: 48,
                                    height: 48,
                                    foregroundDecoration: BoxDecoration(
                                      borderRadius: BorderRadius.circular(12),
                                      border: i == _index
                                          ? Border.all(color: white, width: 2)
                                          : null,
                                    ),
                                    child: ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: _Photo(
                                        source: p,
                                        width: 48,
                                        dark: true,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    Semantics(
                      label: l10n.mediaCounter(_index + 1, photos.length),
                      excludeSemantics: true,
                      child: Text(
                        '${_index + 1} / ${photos.length}',
                        key: const Key('nexa_image_counter'),
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                          color: white.withValues(alpha: 0.7),
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                  if (ask != null && a != null)
                    FilledButton.tonalIcon(
                      key: const Key('nexa_image_ask'),
                      onPressed: () {
                        Navigator.of(context).pop();
                        ask(a);
                      },
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: Text(l10n.imageAskAbout),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A client tool run on the shared [NexaToolCard]: inline approval
/// ("Allow once" / "Not now"), running, structured result rows, denied /
/// error / cancelled / unavailable / setup with the matching actions, and
/// whether the result reached the assistant.
class NexaToolRunCard extends StatelessWidget {
  const NexaToolRunCard({required this.item, this.actions, super.key});

  final NexaToolRunItem item;
  final NexaDeviceActions? actions;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final a = actions;
    final tool = item.request.toolId;
    final result = item.result;
    final error = result?.error;
    final (icon, name, where) = switch (tool) {
      LocationTool.id => (
        Icons.my_location_rounded,
        l10n.toolLocationName,
        l10n.toolWhereDevice,
      ),
      CameraCaptureTool.id => (
        Icons.photo_camera_outlined,
        l10n.toolCameraName,
        l10n.toolWhereDevice,
      ),
      DirectionsTool.id => (
        Icons.navigation_outlined,
        l10n.toolDirectionsName,
        l10n.toolWhereOtherApp,
      ),
      NetworkStatusTool.id => (
        Icons.network_check_rounded,
        l10n.toolNetworkName,
        l10n.toolWhereDevice,
      ),
      WifiInfoTool.id => (
        Icons.wifi_rounded,
        l10n.toolWifiName,
        l10n.toolWhereDevice,
      ),
      BrowserOpenTool.id => (
        Icons.open_in_browser_rounded,
        l10n.toolBrowserName,
        l10n.toolWhereOtherApp,
      ),
      AppOpenTool.id => (
        Icons.launch_rounded,
        l10n.toolAppName,
        l10n.toolWhereOtherApp,
      ),
      AppsQueryTool.id => (
        Icons.apps_rounded,
        l10n.toolAppsName,
        l10n.toolWhereDevice,
      ),
      ShareTool.id => (
        Icons.ios_share_rounded,
        l10n.toolShareName,
        l10n.toolWhereOtherApp,
      ),
      FilesPickTool.id => (
        Icons.attach_file_rounded,
        l10n.toolFilesName,
        l10n.toolWhereDevice,
      ),
      SettingsOpenTool.id => (
        Icons.settings_outlined,
        l10n.toolSettingsName,
        l10n.toolWhereOtherApp,
      ),
      _ => (Icons.extension_outlined, item.title, l10n.toolWhereDevice),
    };
    final external = const {
      DirectionsTool.id,
      BrowserOpenTool.id,
      AppOpenTool.id,
      ShareTool.id,
      SettingsOpenTool.id,
    }.contains(tool);
    final waitingApproval =
        result == null &&
        (item.phase == ClientToolRunPhase.awaitingApproval ||
            item.phase == ClientToolRunPhase.requested);
    final state = switch ((result, error?.code)) {
      (null, _) when waitingApproval => NexaToolCardState.approval,
      (null, _) => NexaToolCardState.running,
      (final r?, _) when r.isSuccess => NexaToolCardState.success,
      (
        _,
        ClientToolErrorCode.permissionDenied ||
            ClientToolErrorCode.permissionBlocked ||
            ClientToolErrorCode.serviceDisabled,
      ) =>
        NexaToolCardState.denied,
      (_, ClientToolErrorCode.userDeclined || ClientToolErrorCode.cancelled) =>
        NexaToolCardState.cancelled,
      (_, ClientToolErrorCode.unsupported) => NexaToolCardState.unavailable,
      (
        _,
        ClientToolErrorCode.disabledByHost || ClientToolErrorCode.notGranted,
      ) =>
        NexaToolCardState.setup,
      _ => NexaToolCardState.error,
    };
    final message = switch (state) {
      NexaToolCardState.approval => switch (tool) {
        CameraCaptureTool.id => l10n.toolCameraApproval,
        LocationTool.id => l10n.toolLocationApproval,
        _ =>
          external
              ? l10n.toolApprovalExternal(name)
              : l10n.toolApprovalPersonal(name),
      },
      NexaToolCardState.running => switch (tool) {
        CameraCaptureTool.id => l10n.toolCameraRunning,
        LocationTool.id => l10n.locationWorking,
        _ => l10n.toolWorking,
      },
      NexaToolCardState.success => switch (tool) {
        CameraCaptureTool.id => l10n.toolCameraSuccess,
        DirectionsTool.id => l10n.toolDirectionsSuccess,
        LocationTool.id => l10n.locationResultTitle,
        _ => l10n.toolDoneGeneric,
      },
      NexaToolCardState.denied => switch (error?.code) {
        ClientToolErrorCode.serviceDisabled => l10n.locationServiceOff,
        _ => l10n.toolDenied,
      },
      NexaToolCardState.cancelled => l10n.toolCancelled,
      NexaToolCardState.unavailable =>
        tool == CameraCaptureTool.id
            ? l10n.cameraUnavailable
            : l10n.toolUnavailable,
      NexaToolCardState.setup => l10n.toolSetup,
      NexaToolCardState.error => switch (error?.code) {
        ClientToolErrorCode.timeout => l10n.locationTimeout,
        ClientToolErrorCode.fileTooLarge => l10n.toolFileTooLarge,
        ClientToolErrorCode.fileTypeUnsupported => l10n.toolFileUnsupported,
        _ => l10n.toolError,
      },
    };
    final rows = <(String, String)>[];
    final out = result?.output;
    if (state == NexaToolCardState.success && out != null) {
      switch (tool) {
        case LocationTool.id:
          rows
            ..add((
              l10n.toolRowCoordinates,
              '${(out['latitude']! as num).toStringAsFixed(5)}, '
                  '${(out['longitude']! as num).toStringAsFixed(5)}',
            ))
            ..add((
              l10n.toolRowAccuracy,
              l10n.toolAboutMeters((out['accuracy_m']! as num).round()),
            ))
            ..add((l10n.toolRowShared, l10n.toolRowSharedOnce));
        case CameraCaptureTool.id:
          final att = (out['attachment'] as Map?) ?? const {};
          final bytes = att['byte_length'] as int?;
          rows
            ..add((
              l10n.toolRowPhoto,
              bytes == null
                  ? '1'
                  : '1 · ${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB',
            ))
            ..add((l10n.toolRowSentAs, l10n.attachmentNotSent));
        case DirectionsTool.id:
          rows
            ..add((
              l10n.toolRowDestination,
              '${item.request.arguments['name'] ?? ''}',
            ))
            ..add((
              l10n.toolRowOpenedIn,
              out['opened_in'] == 'app'
                  ? l10n.toolOpenedApp
                  : l10n.toolOpenedBrowser,
            ));
        case NetworkStatusTool.id:
          final types = (out['types'] as List?)?.join(', ') ?? '';
          rows.add((l10n.toolRowNetwork, types.isEmpty ? '—' : types));
        case WifiInfoTool.id:
          rows.add((
            l10n.toolWifiName,
            out['ssid'] as String? ??
                (out['on_wifi'] == true ? l10n.toolRowSsidHidden : '—'),
          ));
        case BrowserOpenTool.id:
          rows.add((l10n.toolRowWebsite, '${out['url']}'));
        case AppOpenTool.id:
          rows
            ..add((l10n.toolRowApp, '${out['app_id']}'))
            ..add((
              l10n.toolRowOpenedIn,
              out['opened_in'] == 'app'
                  ? l10n.toolOpenedApp
                  : l10n.toolOpenedBrowser,
            ));
        case ShareTool.id:
          rows.add((l10n.toolRowStatus, '${out['status']}'));
        case FilesPickTool.id:
          final att = (out['attachment'] as Map?) ?? const {};
          rows.add((l10n.toolRowFile, '${att['name'] ?? ''}'));
        case AppsQueryTool.id:
          for (final a in (out['apps'] as List?) ?? const []) {
            if (a is Map) rows.add(('${a['name']}', '${a['installed']}'));
          }
      }
    }
    final List<NexaToolCardAction> buttons;
    switch (state) {
      case NexaToolCardState.approval:
        final pending = a?.isAwaitingApproval(item.id) ?? false;
        buttons = [
          NexaToolCardAction(
            l10n.toolNotNow,
            pending ? () => a!.answerApproval(item.id, allow: false) : null,
            key: const Key('nexa_tool_decline'),
          ),
          NexaToolCardAction(
            l10n.toolAllowOnce,
            pending ? () => a!.answerApproval(item.id, allow: true) : null,
            primary: true,
            key: const Key('nexa_tool_allow'),
          ),
        ];
      case NexaToolCardState.running:
        buttons = const [];
      case NexaToolCardState.denied:
        buttons = [
          if (error?.retryable ?? false)
            NexaToolCardAction(
              l10n.retry,
              a == null ? null : () => a.rerun(context, item),
              key: const Key('nexa_tool_retry'),
            ),
          if (a != null && a.canOpenSettingsFor(error))
            NexaToolCardAction(
              l10n.openSettings,
              () => unawaited(a.openSettingsFor(error)),
              primary: true,
              key: const Key('nexa_tool_settings'),
            ),
        ];
      case NexaToolCardState.error:
        buttons = [
          if (error?.retryable ?? true)
            NexaToolCardAction(
              l10n.retry,
              a == null ? null : () => a.rerun(context, item),
              primary: true,
              key: const Key('nexa_tool_retry'),
            ),
        ];
      case NexaToolCardState.cancelled:
        buttons = [
          NexaToolCardAction(
            l10n.toolRunAgain,
            a == null ? null : () => a.rerun(context, item),
            key: const Key('nexa_tool_retry'),
          ),
        ];
      case NexaToolCardState.success ||
          NexaToolCardState.unavailable ||
          NexaToolCardState.setup:
        buttons = const [];
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: Column(
          key: Key('nexa_tool_run_${item.id}'),
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            NexaToolCard(
              icon: icon,
              name: name,
              where: where,
              origin: NexaToolOrigin.device,
              state: state,
              message: message,
              rows: rows,
              actions: buttons,
            ),
            if (state == NexaToolCardState.success &&
                tool == LocationTool.id &&
                !item.delivered)
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 8, top: 4),
                child: Text(
                  l10n.toolNotDelivered,
                  key: const Key('nexa_tool_not_delivered'),
                  style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The image the next message will refer to, above the composer.
class NexaReferenceChip extends StatelessWidget {
  const NexaReferenceChip({
    required this.attachment,
    required this.onClear,
    super.key,
  });

  final NexaAttachment attachment;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final path = attachment.localPath;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(14, 6, 14, 0),
      child: Align(
        alignment: AlignmentDirectional.centerStart,
        child: InputChip(
          key: const Key('nexa_reference_chip'),
          avatar: path == null
              ? const Icon(Icons.image_outlined)
              : ClipRRect(
                  borderRadius: BorderRadius.circular(6),
                  child: Image.file(
                    File(path),
                    width: 24,
                    height: 24,
                    fit: BoxFit.cover,
                    cacheWidth: (24 * MediaQuery.devicePixelRatioOf(context))
                        .round(),
                  ),
                ),
          label: Text(l10n.imageReference),
          onDeleted: onClear,
          deleteButtonTooltipMessage: l10n.cancel,
        ),
      ),
    );
  }
}

/// Attachments of the conversation as a strip (live voice), so content
/// shown during a call is visible there too.
class NexaMediaTray extends StatelessWidget {
  const NexaMediaTray({required this.items, required this.onOpen, super.key});

  final List<NexaAttachmentItem> items;
  final ValueChanged<NexaAttachment> onOpen;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return SizedBox(
      height: 72,
      child: ListView.separated(
        key: const Key('nexa_media_tray'),
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final a = items[i].attachment;
          final path = a.localPath;
          return GestureDetector(
            onTap: () => onOpen(a),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(14),
              child: SizedBox.square(
                dimension: 64,
                child: path != null
                    ? Image.file(
                        File(path),
                        fit: BoxFit.cover,
                        cacheWidth:
                            (64 * MediaQuery.devicePixelRatioOf(context))
                                .round(),
                        errorBuilder: (_, _, _) =>
                            const Icon(Icons.image_outlined),
                      )
                    : const Icon(Icons.image_outlined),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Nearby places from the backend's `places.search_nearby`: numbered
/// cards (the number is what "the second one" refers to) with name,
/// category, rating, distance and address when the provider gave them,
/// and Directions. Loading / empty / location-denied / error states.
class NexaPlacesCard extends StatelessWidget {
  const NexaPlacesCard({
    required this.item,
    this.onDirections,
    this.onRetry,
    this.onOpenSettings,
    this.onSelect,
    this.selectedPlaceId,
    this.compact = false,
    super.key,
  });

  /// Tapping a place selects it as conversation context.
  final ValueChanged<NexaPlace>? onSelect;
  final String? selectedPlaceId;

  final NexaPlacesItem item;
  final ValueChanged<NexaPlace>? onDirections;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenSettings;

  /// Live voice: a horizontal strip instead of a list.
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final r = item.result;
    Widget message(String text, {List<Widget> actions = const []}) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(text, key: const Key('nexa_places_message')),
        if (actions.isNotEmpty) Wrap(spacing: 8, children: actions),
      ],
    );
    final Widget body = switch (r.status) {
      NexaPlacesStatus.loading => Row(
        key: const Key('nexa_places_loading'),
        children: [
          const SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 12),
          Flexible(child: Text(l10n.placesLoading)),
        ],
      ),
      NexaPlacesStatus.zeroResults => message(l10n.placesEmpty),
      NexaPlacesStatus.locationDenied => message(
        l10n.placesLocationDenied,
        actions: [
          if (onRetry != null)
            TextButton(
              key: const Key('nexa_places_retry'),
              onPressed: onRetry,
              child: Text(l10n.retry),
            ),
          if (onOpenSettings != null)
            TextButton(
              key: const Key('nexa_places_settings'),
              onPressed: onOpenSettings,
              child: Text(l10n.openSettings),
            ),
        ],
      ),
      NexaPlacesStatus.error => message(
        l10n.placesError,
        actions: [
          if (r.retryable && onRetry != null)
            TextButton(
              key: const Key('nexa_places_retry'),
              onPressed: onRetry,
              child: Text(l10n.retry),
            ),
        ],
      ),
      NexaPlacesStatus.ok =>
        compact
            ? SizedBox(
                height: 132,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: r.places.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (context, i) => SizedBox(
                    width: 240,
                    child: _PlaceTile(
                      ordinal: i + 1,
                      place: r.places[i],
                      onDirections: onDirections,
                      onSelect: onSelect,
                      selected: r.places[i].placeId == selectedPlaceId,
                    ),
                  ),
                ),
              )
            : Column(
                children: [
                  for (final (i, p) in r.places.indexed) ...[
                    if (i > 0) const Divider(height: 16),
                    _PlaceTile(
                      ordinal: i + 1,
                      place: p,
                      onDirections: onDirections,
                      onSelect: onSelect,
                      selected: p.placeId == selectedPlaceId,
                    ),
                  ],
                ],
              ),
    };
    return Container(
      key: Key('nexa_places_${r.resultId}'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: scheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.place_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  r.query ?? l10n.placesTitle,
                  style: theme.textTheme.labelLarge,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          body,
          if (r.attribution != null && r.status == NexaPlacesStatus.ok) ...[
            const SizedBox(height: 8),
            Text(
              r.attribution!,
              key: const Key('nexa_places_attribution'),
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _PlaceTile extends StatelessWidget {
  const _PlaceTile({
    required this.ordinal,
    required this.place,
    this.onDirections,
    this.onSelect,
    this.selected = false,
  });

  final int ordinal;
  final NexaPlace place;
  final ValueChanged<NexaPlace>? onDirections;
  final ValueChanged<NexaPlace>? onSelect;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final d = place.distanceMeters;
    final distance = d == null
        ? null
        : d < 1000
        ? l10n.placesDistanceM(d.round())
        : l10n.placesDistanceKm((d / 1000).toStringAsFixed(1));
    final meta = [
      ?place.category,
      ?distance,
      if (place.openNow != null)
        place.openNow! ? l10n.placesOpenNow : l10n.placesClosed,
    ].join(' · ');
    return InkWell(
      key: Key('nexa_place_${place.placeId}'),
      borderRadius: BorderRadius.circular(12),
      onTap: onSelect == null ? null : () => onSelect!(place),
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? scheme.primary : Colors.transparent,
            width: 2,
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CircleAvatar(
              radius: 13,
              backgroundColor: scheme.primaryContainer,
              child: Text(
                '$ordinal',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: scheme.onPrimaryContainer,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    place.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textDirection: nexaTextDirectionOf(place.name),
                    style: theme.textTheme.titleSmall,
                  ),
                  if (place.rating != null)
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.star_rounded,
                          size: 16,
                          color: colors.warning,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          place.rating!.toStringAsFixed(1) +
                              (place.ratingCount == null
                                  ? ''
                                  : ' (${place.ratingCount})'),
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  if (meta.isNotEmpty)
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  if (place.address != null)
                    Text(
                      place.address!,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textDirection: nexaTextDirectionOf(place.address!),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
            if (onDirections != null)
              IconButton(
                key: Key('nexa_place_directions_$ordinal'),
                tooltip: l10n.placesDirections,
                onPressed: () => onDirections!(place),
                icon: const Icon(Icons.directions_rounded),
              ),
          ],
        ),
      ),
    );
  }
}
