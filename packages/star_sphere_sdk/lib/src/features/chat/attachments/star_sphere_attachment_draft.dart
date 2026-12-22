import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart' show NexaDiagnostics;
import 'package:star_sphere_device/star_sphere_device.dart';

/// What one message may carry. The host sets the intersection of what the
/// platform's upload accepts and what its tools read; the defaults are the
/// platform's own (labeeb.sdk/1 assets: 10 MB each).
@immutable
final class StarSphereAttachmentLimits {
  const StarSphereAttachmentLimits({
    this.maxCount = 4,
    this.maxFileBytes = 10 * 1024 * 1024,
    this.maxTotalBytes = 25 * 1024 * 1024,
    this.mimeTypes = const {'application/pdf', 'image/png', 'image/jpeg'},
    this.convertHeic = true,
  }) : assert(maxCount > 0, 'maxCount');

  /// Files per message.
  final int maxCount;

  /// Bytes per file, after any conversion.
  final int maxFileBytes;

  /// Bytes of all the message's files together.
  final int maxTotalBytes;

  /// Media types accepted (sniffed from the file's first bytes, not only
  /// its name).
  final Set<String> mimeTypes;

  /// A HEIC/HEIF photo is converted to PNG (lossless, longest side at most
  /// 3072 px) when the phone can decode it and PNG is accepted; otherwise it
  /// is refused with [StarSphereAttachmentProblem.heic].
  final bool convertHeic;

  bool get acceptsDocuments => mimeTypes.contains('application/pdf');
  bool get acceptsPhotos =>
      mimeTypes.contains('image/png') || mimeTypes.contains('image/jpeg');

  /// File extensions the document picker offers.
  List<String> get documentExtensions => [
    if (mimeTypes.contains('application/pdf')) 'pdf',
    if (mimeTypes.contains('image/png')) 'png',
    if (mimeTypes.contains('image/jpeg')) ...['jpg', 'jpeg'],
  ];
}

/// Why a picked file was not added.
enum StarSphereAttachmentProblem {
  /// The message already holds [StarSphereAttachmentLimits.maxCount] files.
  tooMany,

  /// Larger than [StarSphereAttachmentLimits.maxFileBytes].
  tooLarge,

  /// All files together exceed [StarSphereAttachmentLimits.maxTotalBytes].
  totalTooLarge,

  /// Not one of [StarSphereAttachmentLimits.mimeTypes].
  unsupportedType,

  /// A HEIC/HEIF photo this phone could not convert.
  heic,

  /// Could not be read.
  unreadable,
}

/// Upload state of one file of the draft.
enum StarSphereDraftFileStatus { ready, uploading, uploaded, failed }

/// One file of the message being written.
@immutable
final class StarSphereDraftFile {
  const StarSphereDraftFile({
    required this.id,
    required this.path,
    required this.name,
    required this.mimeType,
    required this.size,
    this.status = StarSphereDraftFileStatus.ready,
    this.progress,
    this.assetId,
    this.conversationId,
    this.error,
  });

  /// Local id (stable while the file is in the draft).
  final String id;

  /// The SDK's own copy (deleted when the file leaves the draft).
  final String path;
  final String name;
  final String mimeType;
  final int size;
  final StarSphereDraftFileStatus status;

  /// 0..1 while uploading.
  final double? progress;

  /// The platform's asset id once uploaded, valid only in [conversationId].
  final String? assetId;
  final String? conversationId;

  /// Gateway error code of the last failed upload.
  final String? error;

  bool get isImage => mimeType.startsWith('image/');

  /// Already uploaded into [conversation].
  bool uploadedTo(String conversation) =>
      status == StarSphereDraftFileStatus.uploaded &&
      assetId != null &&
      conversationId == conversation;

  StarSphereDraftFile _with({
    required StarSphereDraftFileStatus status,
    double? progress,
    String? assetId,
    String? conversationId,
    String? error,
  }) => StarSphereDraftFile(
    id: id,
    path: path,
    name: name,
    mimeType: mimeType,
    size: size,
    status: status,
    progress: progress,
    assetId: assetId,
    conversationId: conversationId,
    error: error,
  );
}

/// Uploads one file into a conversation; returns the asset id.
typedef StarSphereAssetUploader =
    Future<String> Function(
      String conversationId,
      Uint8List bytes, {
      required String mime,
      required String filename,
      void Function(double sent)? onProgress,
      Future<void>? cancel,
    });

/// The files of the message being written, in the order the user added
/// them. Files are uploaded only when the message is sent ([uploadAll]),
/// into that message's conversation, one at a time; a file already
/// uploaded into the same conversation is not uploaded again (a retry
/// after a failure resumes). A file uploaded into another conversation is
/// uploaded again: an asset never follows the user into a new
/// conversation.
final class StarSphereAttachmentDraft extends ChangeNotifier {
  StarSphereAttachmentDraft({
    required this.limits,
    Directory? directory,
    this.diagnostics,
  }) : _directory = directory;

  /// Steps of the draft (counts, types and codes only: never names,
  /// paths or contents).
  final NexaDiagnostics? diagnostics;

  final StarSphereAttachmentLimits limits;
  final Directory? _directory;
  final List<StarSphereDraftFile> _files = [];
  final Map<String, Completer<void>> _cancels = {};
  int _seq = 0;
  bool _uploading = false;
  bool _disposed = false;

  List<StarSphereDraftFile> get files => List.unmodifiable(_files);
  bool get isEmpty => _files.isEmpty;
  bool get isNotEmpty => _files.isNotEmpty;
  bool get isFull => _files.length >= limits.maxCount;
  int get remaining => limits.maxCount - _files.length;

  /// An upload is running: the message cannot be sent again.
  bool get uploading => _uploading;
  int get totalBytes => _files.fold(0, (n, f) => n + f.size);

  /// Adds [picked] in order. Each accepted file is copied into the SDK's
  /// directory first (a picker's temporary copy is then removed). Returns
  /// the problem of each refused file, by file name.
  Future<Map<String, StarSphereAttachmentProblem>> add(
    List<PickedFile> picked,
  ) async {
    final refused = <String, StarSphereAttachmentProblem>{};
    for (final p in picked) {
      final problem = await _addOne(p);
      if (problem != null) refused[p.name] = problem;
      await NexaMediaStore.discardOwnedTemporary(p.path);
    }
    diagnostics?.record('chat.draft_add', {
      'picked': picked.length,
      'added': picked.length - refused.length,
      'refused': refused.values.map((p) => p.name).join(','),
      'files': _files.length,
      'types': _files.map((f) => f.mimeType).join(','),
    });
    _notify();
    return refused;
  }

  Future<StarSphereAttachmentProblem?> _addOne(PickedFile p) async {
    if (isFull) return StarSphereAttachmentProblem.tooMany;
    Uint8List bytes;
    try {
      bytes = await File(p.path).readAsBytes();
    } on Object {
      return StarSphereAttachmentProblem.unreadable;
    }
    var mime = sniffMime(bytes);
    var name = p.name;
    if (mime == 'image/heic') {
      if (!limits.convertHeic || !limits.mimeTypes.contains('image/png')) {
        return StarSphereAttachmentProblem.heic;
      }
      final png = await _heicToPng(bytes);
      if (png == null) return StarSphereAttachmentProblem.heic;
      bytes = png;
      mime = 'image/png';
      final dot = name.lastIndexOf('.');
      name = '${dot > 0 ? name.substring(0, dot) : name}.png';
    }
    if (mime == null || !limits.mimeTypes.contains(mime)) {
      return StarSphereAttachmentProblem.unsupportedType;
    }
    if (bytes.length > limits.maxFileBytes) {
      return StarSphereAttachmentProblem.tooLarge;
    }
    if (totalBytes + bytes.length > limits.maxTotalBytes) {
      return StarSphereAttachmentProblem.totalTooLarge;
    }
    final id = 'draft_${DateTime.now().microsecondsSinceEpoch}_${_seq++}';
    final dir = await _dir();
    final copy = File('${dir.path}/$id.${_extension(mime)}');
    await copy.writeAsBytes(bytes, flush: true);
    if (_disposed) {
      await _delete(copy.path);
      return null;
    }
    _files.add(
      StarSphereDraftFile(
        id: id,
        path: copy.path,
        name: _withExtension(name, mime),
        mimeType: mime,
        size: bytes.length,
      ),
    );
    return null;
  }

  /// Removes one file (an upload of it is cancelled).
  void remove(String id) {
    final i = _files.indexWhere((f) => f.id == id);
    if (i < 0) return;
    final f = _files.removeAt(i);
    _cancels.remove(id)?.complete();
    unawaited(_delete(f.path));
    _notify();
  }

  /// Empties the draft (after the message was sent, or the conversation
  /// or account changed). Running uploads are cancelled.
  void clear() {
    if (_files.isEmpty) return;
    for (final c in _cancels.values) {
      if (!c.isCompleted) c.complete();
    }
    _cancels.clear();
    for (final f in _files) {
      unawaited(_delete(f.path));
    }
    _files.clear();
    _notify();
  }

  /// Uploads every file not yet uploaded into [conversationId], in order,
  /// one at a time. Returns the asset ids in the files' order, or null
  /// when any upload failed or the draft changed meanwhile (nothing may be
  /// sent then; the files stay, a failed one shows Retry). Never runs
  /// twice at once (null for the second caller).
  Future<List<String>?> uploadAll(
    String conversationId,
    StarSphereAssetUploader upload, {
    String Function(Object error)? errorCode,
  }) async {
    if (_uploading) return null;
    _uploading = true;
    _notify();
    try {
      for (final f in List.of(_files)) {
        if (f.uploadedTo(conversationId)) continue;
        if (!_files.any((e) => e.id == f.id)) continue;
        final cancel = Completer<void>();
        _cancels[f.id] = cancel;
        _put(f._with(status: StarSphereDraftFileStatus.uploading, progress: 0));
        try {
          final bytes = await File(f.path).readAsBytes();
          final asset = await upload(
            conversationId,
            bytes,
            mime: f.mimeType,
            filename: f.name,
            onProgress: (sent) => _put(
              f._with(
                status: StarSphereDraftFileStatus.uploading,
                progress: sent,
              ),
            ),
            cancel: cancel.future,
          );
          if (cancel.isCompleted) {
            diagnostics?.record('chat.draft_upload', {'result': 'removed'});
            return null; // removed meanwhile
          }
          _put(
            f._with(
              status: StarSphereDraftFileStatus.uploaded,
              assetId: asset,
              conversationId: conversationId,
            ),
          );
        } on Object catch (e) {
          if (cancel.isCompleted) {
            diagnostics?.record('chat.draft_upload', {'result': 'removed'});
            return null;
          }
          final code = errorCode?.call(e) ?? 'upload_failed';
          diagnostics?.record('chat.draft_upload', {
            'result': 'failed',
            'error': code,
            'error_type': e.runtimeType.toString(),
          });
          _put(f._with(status: StarSphereDraftFileStatus.failed, error: code));
          return null;
        } finally {
          _cancels.remove(f.id);
        }
      }
      if (_files.any((f) => !f.uploadedTo(conversationId))) return null;
      diagnostics?.record('chat.draft_upload', {
        'result': 'ok',
        'files': _files.length,
      });
      return [for (final f in _files) f.assetId!];
    } finally {
      _uploading = false;
      _notify();
    }
  }

  /// Error code of the first failed file, if any.
  String? get failure => _files
      .where((f) => f.status == StarSphereDraftFileStatus.failed)
      .map((f) => f.error)
      .firstOrNull;

  void _put(StarSphereDraftFile f) {
    final i = _files.indexWhere((e) => e.id == f.id);
    if (i < 0) return;
    _files[i] = f;
    _notify();
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  Future<Directory> _dir() async {
    final dir =
        _directory ??
        Directory('${Directory.systemTemp.path}/star_sphere_draft');
    if (!dir.existsSync()) await dir.create(recursive: true);
    return dir;
  }

  static Future<void> _delete(String path) async {
    try {
      final f = File(path);
      if (f.existsSync()) await f.delete();
    } on Object {
      // The temporary directory is emptied by the OS.
    }
  }

  @override
  void dispose() {
    _disposed = true;
    for (final c in _cancels.values) {
      if (!c.isCompleted) c.complete();
    }
    for (final f in _files) {
      unawaited(_delete(f.path));
    }
    _files.clear();
    super.dispose();
  }

  /// The media type from the file's first bytes (null: not recognised).
  @visibleForTesting
  static String? sniffMime(Uint8List b) {
    bool at(int offset, List<int> sig) {
      if (b.length < offset + sig.length) return false;
      for (var i = 0; i < sig.length; i++) {
        if (b[offset + i] != sig[i]) return false;
      }
      return true;
    }

    if (at(0, const [0x25, 0x50, 0x44, 0x46, 0x2D])) return 'application/pdf';
    if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) {
      return 'image/png';
    }
    if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
    if (at(0, const [0x52, 0x49, 0x46, 0x46]) &&
        at(8, const [0x57, 0x45, 0x42, 0x50])) {
      return 'image/webp';
    }
    if (at(4, const [0x66, 0x74, 0x79, 0x70]) && b.length >= 12) {
      final brand = String.fromCharCodes(b.sublist(8, 12));
      if (const {
        'heic',
        'heix',
        'hevc',
        'heim',
        'heis',
        'mif1',
        'msf1',
      }.contains(brand)) {
        return 'image/heic';
      }
    }
    return null;
  }

  static String _extension(String mime) => switch (mime) {
    'application/pdf' => 'pdf',
    'image/png' => 'png',
    'image/jpeg' => 'jpg',
    'image/webp' => 'webp',
    _ => 'bin',
  };

  static String _withExtension(String name, String mime) {
    final ext = _extension(mime);
    final lower = name.toLowerCase();
    if (lower.endsWith('.$ext') || (ext == 'jpg' && lower.endsWith('.jpeg'))) {
      return name;
    }
    return '$name.$ext';
  }

  /// Decodes a HEIC photo with the phone's decoder and re-encodes it as a
  /// lossless PNG, longest side at most 3072 px. Null when not decodable.
  static Future<Uint8List?> _heicToPng(Uint8List bytes) async {
    try {
      final buffer = await ui.ImmutableBuffer.fromUint8List(bytes);
      final descriptor = await ui.ImageDescriptor.encoded(buffer);
      const maxSide = 3072;
      final w = descriptor.width;
      final h = descriptor.height;
      final scale = w > h
          ? (w > maxSide ? maxSide / w : 1.0)
          : (h > maxSide ? maxSide / h : 1.0);
      final codec = await descriptor.instantiateCodec(
        targetWidth: (w * scale).round(),
        targetHeight: (h * scale).round(),
      );
      final frame = await codec.getNextFrame();
      final data = await frame.image.toByteData(format: ui.ImageByteFormat.png);
      frame.image.dispose();
      codec.dispose();
      descriptor.dispose();
      buffer.dispose();
      return data?.buffer.asUint8List();
    } on Object {
      return null;
    }
  }
}
