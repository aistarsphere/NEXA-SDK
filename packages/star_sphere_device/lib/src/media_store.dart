import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// Images the user captured or attached, kept in the app's private support
/// directory (`nexa_media/`) so "Clear all data" can remove them. Nothing
/// here is uploaded.
///
/// Ownership rule: an import copies its source and never deletes a file the
/// host owns, wherever that file lies (also inside the app's cache or
/// temporary directory). The only source the SDK deletes is a temporary
/// copy the SDK itself obtained: one its own picker or camera
/// ([PluginImagePicker], [PluginFilePicker], [PluginCameraSession])
/// returned and registered with [markOwnedTemporary].
final class NexaMediaStore {
  NexaMediaStore({Directory? root}) : _root = root;

  Directory? _root;

  Future<Directory> _dir() async {
    final dir = _root ??= Directory(
      '${(await getApplicationSupportDirectory()).path}/nexa_media',
    );
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return dir;
  }

  /// The app's temporary directories, where the system pickers and the
  /// camera write their copies (tests replace them).
  @visibleForTesting
  static List<Directory>? temporaryRoots;

  static Future<List<Directory>> _temporaryRoots() async {
    final fixed = temporaryRoots;
    if (fixed != null) return fixed;
    final roots = [Directory.systemTemp]; // iOS `tmp/`
    try {
      roots.add(await getTemporaryDirectory()); // Android cache directory
    } on Object {
      // No platform directory (tests): the system one is enough.
    }
    return roots;
  }

  /// Paths of the temporary copies the SDK itself obtained and has not
  /// discarded yet (in memory only: after a restart nothing is owned and
  /// nothing is deleted).
  static final Set<String> _owned = {};

  /// Records that the file at [path] is a temporary copy the SDK itself
  /// just obtained (from its own picker or camera call) and returns [path].
  /// Only such a path can later be deleted by [discardOwnedTemporary].
  ///
  /// Called by the SDK's own plugin adapters. A host must not register a
  /// file it still needs: registering hands the file to the SDK.
  static String markOwnedTemporary(String path) {
    _owned.add(path);
    return path;
  }

  /// Whether the picker plugins hand back a copy made for the app (Android
  /// and iOS). On desktop they return the user's own file, which is never
  /// registered. Tests may set it.
  @visibleForTesting
  static bool? pickerReturnsCopy;

  /// Registers a path returned by the SDK's own gallery or file picker
  /// call, on platforms where that path is the plugin's copy; elsewhere
  /// (desktop) the path is the user's original and is left unregistered.
  static String markPickerResult(String path) {
    final copy = pickerReturnsCopy ?? (Platform.isAndroid || Platform.isIOS);
    return copy ? markOwnedTemporary(path) : path;
  }

  /// Forgets every registered path (tests).
  @visibleForTesting
  static void forgetOwnedTemporaries() => _owned.clear();

  /// Deletes the file at [path] only when both hold: the SDK itself
  /// obtained it as a temporary copy ([markOwnedTemporary]), and it lies
  /// inside the app's temporary or cache directory. Any other file (a host
  /// file, whatever its location; a registered path outside those
  /// directories) is left alone. Returns whether a file was deleted. Best
  /// effort: never throws.
  ///
  /// Called after an import, and by SDK code that drops a picked file
  /// without importing it (cancelled preview, refused type or size, upload
  /// finished or failed).
  static Future<bool> discardOwnedTemporary(String path) async {
    if (!_owned.remove(path)) return false;
    try {
      final file = File(path);
      if (!file.existsSync()) return false;
      if (!await _isTemporary(file)) return false;
      await file.delete();
      return true;
    } on Object {
      // Stays until the OS or "Clear cache" removes it.
      return false;
    }
  }

  /// Whether [file] really lies inside a temporary directory.
  static Future<bool> _isTemporary(File file) async {
    for (final root in await _temporaryRoots()) {
      if (_isInside(file, root)) return true;
    }
    return false;
  }

  /// Whether [file] really lies inside [dir] (links and `..` resolved; a
  /// sibling whose name only starts the same is outside).
  static bool _isInside(File file, Directory dir) {
    if (!dir.existsSync() || !file.existsSync()) return false;
    final real = file.resolveSymbolicLinksSync();
    final root = dir.resolveSymbolicLinksSync();
    final prefix = root.endsWith(Platform.pathSeparator)
        ? root
        : '$root${Platform.pathSeparator}';
    return real.startsWith(prefix);
  }

  /// Copies [sourcePath] into the store and returns its attachment.
  ///
  /// The source is the caller's file and is not deleted, wherever it lies.
  /// The one exception is a temporary copy the SDK itself obtained
  /// ([markOwnedTemporary]): that copy is removed once it is stored
  /// ([discardOwnedTemporary]).
  Future<NexaAttachment> importImage(
    String sourcePath, {
    required NexaAttachmentOrigin origin,
    String? toolCallId,
    String? editOf,
  }) async {
    final src = File(sourcePath);
    final bytes = await src.readAsBytes();
    final ext = sourcePath.toLowerCase().endsWith('.png') ? 'png' : 'jpg';
    final id = 'att_${DateTime.now().microsecondsSinceEpoch}_${_hex()}';
    final file = File('${(await _dir()).path}/$id.$ext');
    await file.writeAsBytes(bytes, flush: true);
    await discardOwnedTemporary(sourcePath);
    int? width;
    int? height;
    try {
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      width = frame.image.width;
      height = frame.image.height;
      frame.image.dispose();
      codec.dispose();
    } on Object {
      // Unknown size is fine.
    }
    return NexaAttachment(
      id: id,
      kind: NexaAttachmentKind.image,
      origin: origin,
      mimeType: ext == 'png' ? 'image/png' : 'image/jpeg',
      createdAt: DateTime.now().toUtc(),
      byteLength: bytes.length,
      width: width,
      height: height,
      localPath: file.path,
      toolCallId: toolCallId,
      editOf: editOf,
    );
  }

  /// Largest file accepted (the proposed upload contract allows 10 MB).
  static const maxFileBytes = 10 * 1024 * 1024;

  /// File types accepted as attachments, by extension.
  static const fileTypes = {
    'pdf': 'application/pdf',
    'txt': 'text/plain',
    'csv': 'text/csv',
    'docx':
        'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
    'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
    'pptx':
        'application/vnd.openxmlformats-officedocument.presentationml.presentation',
  };

  /// Checks type and size before anything is copied. Returns an error code
  /// (`unsupported_type`, `too_large`) or null when acceptable.
  static String? checkFile(String name, int size) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    if (!fileTypes.containsKey(ext)) return 'unsupported_type';
    if (size > maxFileBytes) return 'too_large';
    return null;
  }

  /// Copies an accepted file into the store (call [checkFile] first).
  ///
  /// The source is the caller's file and is not deleted, wherever it lies.
  /// The one exception is a temporary copy the SDK itself obtained
  /// ([markOwnedTemporary]): that copy is removed once it is stored
  /// ([discardOwnedTemporary]).
  Future<NexaAttachment> importFile(String sourcePath, String name) async {
    final ext = name.split('.').last.toLowerCase();
    final id = 'att_${DateTime.now().microsecondsSinceEpoch}_${_hex()}';
    final file = File('${(await _dir()).path}/$id.$ext');
    await File(sourcePath).copy(file.path);
    await discardOwnedTemporary(sourcePath);
    return NexaAttachment(
      id: id,
      kind: NexaAttachmentKind.file,
      origin: NexaAttachmentOrigin.uploaded,
      mimeType: fileTypes[ext] ?? 'application/octet-stream',
      createdAt: DateTime.now().toUtc(),
      byteLength: file.lengthSync(),
      name: name,
      localPath: file.path,
    );
  }

  /// Deletes one stored file (ignores files outside the store).
  Future<void> delete(NexaAttachment a) async {
    final path = a.localPath;
    if (path == null) return;
    final f = File(path);
    if (!_isInside(f, await _dir())) return;
    await f.delete();
  }

  /// Deletes every file directly inside the store directory (which belongs
  /// to the SDK; do not point `root` at a directory that also holds host
  /// files); returns how many were removed.
  Future<int> deleteAll() async {
    final dir = await _dir();
    var n = 0;
    for (final f in dir.listSync().whereType<File>()) {
      await f.delete();
      n++;
    }
    return n;
  }

  /// Number of stored files.
  Future<int> count() async =>
      (await _dir()).listSync().whereType<File>().length;

  static String _hex() =>
      Random().nextInt(0xFFFF).toRadixString(16).padLeft(4, '0');
}
