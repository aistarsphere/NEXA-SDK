import 'dart:io';

import 'package:meta/meta.dart';

/// Temporary files the SDK writes for the OS (share sheet, audio player).
///
/// Names come from the server or the model (asset ids, file names), so they
/// are reduced to one safe path component and kept in one directory under
/// the system temp folder: nothing can be written outside it, and
/// `StarSphereClient.signOut()` deletes the directory.
abstract final class SdkTempFiles {
  /// Directory name under [Directory.systemTemp].
  static const dirName = 'nexa_tmp';

  /// Overrides the parent directory (tests).
  @visibleForTesting
  static Directory? root;

  static Directory get directory =>
      Directory('${(root ?? Directory.systemTemp).path}/$dirName');

  /// [name] reduced to a safe file name: the last path component only,
  /// characters outside `[A-Za-z0-9._ -]` replaced, no leading dot, at most
  /// 96 characters. [fallback] when nothing usable is left.
  static String safeName(String name, {String fallback = 'file'}) {
    final last = name.split(RegExp(r'[/\\]')).last;
    var out = last
        .replaceAll(RegExp(r'[^A-Za-z0-9._ \-]'), '_')
        .replaceFirst(RegExp(r'^[. ]+'), '');
    if (out.length > 96) out = out.substring(out.length - 96);
    return out.isEmpty ? fallback : out;
  }

  /// A file named [name] (made safe) in [directory], which is created.
  static Future<File> file(String name, {String fallback = 'file'}) async {
    final dir = directory;
    await dir.create(recursive: true);
    return File('${dir.path}/${safeName(name, fallback: fallback)}');
  }

  /// Deletes every SDK temporary file (sign-out): [directory] only, never
  /// anything else in the system temp folder.
  static Future<void> deleteAll() async {
    final dir = directory;
    if (dir.existsSync()) await dir.delete(recursive: true);
  }
}
