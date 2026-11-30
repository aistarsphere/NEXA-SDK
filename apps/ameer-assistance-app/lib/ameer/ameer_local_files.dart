import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:nexa_example/assistant/assistant_settings_page.dart'
    show clearTemporaryFiles;

/// The part of the sign-out wipe that is not the SDK's own data: files and
/// memory the app holds for the signed-in user outside the SDK directories.
///
/// * The app's temporary directory: camera captures and picked-file copies
///   (attachments are imported by copy), an unfinished voice sample.
/// * Flutter's decoded image cache (pictures of the previous account).
///
/// Every step runs on its own; nothing here throws.
Future<void> wipeAmeerAppFiles({Directory? temporary}) async {
  await clearTemporaryFiles(temporary);
  try {
    PaintingBinding.instance.imageCache
      ..clear()
      ..clearLiveImages();
  } on Object {
    // No painting binding (never in the running app).
  }
}
