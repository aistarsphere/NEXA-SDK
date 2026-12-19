import 'dart:io';

import 'package:file_picker/file_picker.dart' as fp;
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/src/media_store.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Picks one image from the photo library (the system picker handles its
/// own permission). Returns the picked file path or null when cancelled.
///
/// A file your own implementation returns stays yours: the SDK copies or
/// uploads it and never deletes it. Only [PluginImagePicker]'s temporary
/// copy is deleted after use.
abstract interface class NexaImagePicker {
  Future<String?> pickFromLibrary();
}

final class PluginImagePicker implements NexaImagePicker {
  const PluginImagePicker();

  @override
  Future<String?> pickFromLibrary() async {
    final path = (await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 2560,
      maxHeight: 2560,
      imageQuality: 90,
    ))?.path;
    // Android / iOS: the plugin's copy in the app's temporary directory, made
    // for the SDK. Desktop: the user's own file, never registered.
    return path == null ? null : NexaMediaStore.markPickerResult(path);
  }
}

/// A file the user picked (not yet imported).
typedef PickedFile = ({String path, String name, int size});

/// Picks one document/file with the system picker. Null when cancelled.
///
/// A file your own implementation returns stays yours: the SDK copies or
/// uploads it and never deletes it. Only [PluginFilePicker]'s temporary
/// copy is deleted after use.
abstract interface class NexaFilePicker {
  Future<PickedFile?> pickFile();
}

final class PluginFilePicker implements NexaFilePicker {
  const PluginFilePicker();

  @override
  Future<PickedFile?> pickFile() async {
    final f = await fp.FilePicker.pickFile();
    final path = f?.path;
    if (f == null || path == null) return null;
    // Android / iOS: the plugin's copy in the app's temporary directory, made
    // for the SDK. Desktop: the user's own file, never registered.
    NexaMediaStore.markPickerResult(path);
    return (path: path, name: f.name, size: File(path).lengthSync());
  }
}

/// Picks several files at once for a message's attachments: documents
/// from the system file picker, photos from the gallery. Empty when
/// cancelled. Files are returned as the user chose them (no resizing or
/// re-encoding), so small print in a scanned report stays legible.
///
/// A file your own implementation returns stays yours (see
/// [NexaFilePicker]).
abstract interface class NexaMultiFilePicker {
  /// Documents of these [extensions] (lower case, without the dot).
  Future<List<PickedFile>> pickDocuments({required List<String> extensions});

  /// Up to [limit] photos from the gallery.
  Future<List<PickedFile>> pickPhotos({required int limit});

  /// One photo from the camera (null when cancelled).
  Future<PickedFile?> takePhoto();
}

final class PluginMultiFilePicker implements NexaMultiFilePicker {
  const PluginMultiFilePicker();

  @override
  Future<List<PickedFile>> pickDocuments({
    required List<String> extensions,
  }) async {
    final files = await fp.FilePicker.pickFiles(
      type: fp.FileType.custom,
      allowedExtensions: extensions,
    );
    return [
      for (final f in files)
        if (f.path case final path?) _owned(path, f.name),
    ];
  }

  @override
  Future<List<PickedFile>> pickPhotos({required int limit}) async {
    final picker = ImagePicker();
    // No size or quality: the plugin then hands back the original file.
    final files = limit <= 1
        ? [?await picker.pickImage(source: ImageSource.gallery)]
        : await picker.pickMultiImage(limit: limit);
    return [for (final f in files) _owned(f.path, f.name)];
  }

  @override
  Future<PickedFile?> takePhoto() async {
    final f = await ImagePicker().pickImage(source: ImageSource.camera);
    return f == null ? null : _owned(f.path, f.name);
  }

  static PickedFile _owned(String path, String name) {
    // Android / iOS: the plugin's copy in the app's temporary directory.
    NexaMediaStore.markPickerResult(path);
    return (path: path, name: name, size: File(path).lengthSync());
  }
}

/// Asks the user to approve a client tool run (explains what happens).
Future<bool> showClientToolApproval(
  BuildContext context,
  ClientToolDescriptor descriptor,
) async {
  final l10n = NexaLocalizations.of(context);
  final (title, body, icon) = switch (descriptor.id) {
    'device.location.get_current' => (
      l10n.locationApproveTitle,
      l10n.locationApproveBody,
      Icons.my_location_rounded,
    ),
    _ => (l10n.cameraApproveTitle, l10n.cameraApproveBody, Icons.photo_camera),
  };
  final ok = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => nexaScoped(
      context,
      AlertDialog(
        key: const Key('nexa_tool_approval'),
        icon: Icon(icon),
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
            key: const Key('nexa_tool_decline'),
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(l10n.toolNotNow),
          ),
          FilledButton(
            key: const Key('nexa_tool_allow'),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(l10n.toolAllow),
          ),
        ],
      ),
    ),
  );
  return ok ?? false;
}

/// Full-screen image viewer: pinch-zoom, share (only when the asset exists
/// on the device) and "Ask about this image".
class NexaImageViewer extends StatelessWidget {
  const NexaImageViewer({required this.attachment, this.onAskAbout, super.key});

  final NexaAttachment attachment;
  final VoidCallback? onAskAbout;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final path = attachment.localPath;
    final exists = path != null && File(path).existsSync();
    return Scaffold(
      key: const Key('nexa_image_viewer'),
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        actions: [
          if (exists)
            IconButton(
              key: const Key('nexa_image_share'),
              tooltip: l10n.imageShare,
              icon: const Icon(Icons.ios_share_rounded),
              onPressed: () => SharePlus.instance.share(
                ShareParams(
                  files: [XFile(path, mimeType: attachment.mimeType)],
                ),
              ),
            ),
        ],
      ),
      body: Center(
        child: exists
            ? InteractiveViewer(maxScale: 5, child: Image.file(File(path)))
            : attachment.remoteUrl != null
            ? InteractiveViewer(
                maxScale: 5,
                child: Image.network(attachment.remoteUrl.toString()),
              )
            : const Icon(Icons.broken_image_outlined, color: Colors.white54),
      ),
      bottomNavigationBar: onAskAbout == null
          ? null
          : SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: FilledButton.tonalIcon(
                  key: const Key('nexa_image_ask'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    onAskAbout!();
                  },
                  icon: const Icon(Icons.chat_bubble_outline_rounded),
                  label: Text(l10n.imageAskAbout),
                ),
              ),
            ),
    );
  }
}
