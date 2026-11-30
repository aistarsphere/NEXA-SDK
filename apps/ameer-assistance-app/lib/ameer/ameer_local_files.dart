import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:nexa_example/assistant/assistant_settings_page.dart'
    show clearTemporaryFiles;
import 'package:nexa_example/dev/qa/qa_recorder.dart';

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

/// DEVELOPMENT/QA BUILDS ONLY (call it when `ExampleConfig.devTools` is
/// on): the QA evidence of the signed-out account, i.e. `ameer_qa.log`
/// with its rotated copy in [support], and the recorder's `nexa_qa/`
/// directory. The recorder stays usable; it starts again from empty.
///
/// Every step runs on its own; nothing here throws.
Future<void> wipeAmeerQaFiles({
  required Directory support,
  required QaRecorder? qa,
}) async {
  for (final name in const ['ameer_qa.log', 'ameer_qa.log.1']) {
    try {
      final file = File('${support.path}/$name');
      if (file.existsSync()) await file.delete();
    } on Object {
      // In use or already gone.
    }
  }
  if (qa == null) return;
  try {
    // Through the recorder first: its in-memory index would otherwise
    // write the old entries back.
    await qa.delete();
    if (qa.root.existsSync()) await qa.root.delete(recursive: true);
  } on Object {
    // Evidence only.
  }
}
