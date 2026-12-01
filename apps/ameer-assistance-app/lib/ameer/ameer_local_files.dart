import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:nexa_example/assistant/assistant_settings_page.dart'
    show clearTemporaryFiles;
import 'package:nexa_example/dev/qa/qa_recorder.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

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

/// The SDK's conversation cache and unfinished tool calls of one AMEER
/// account in one Star Sphere application (AUTH-05): one pair of files per
/// account and application (`history_<hash>.json`, `pending_<hash>.json`;
/// neither id is readable from the name), so another account that signs
/// in on this device can never load them, even when a sign-out wipe failed
/// or never ran. [userId] is the stable AMEER user id, never the e-mail.
///
/// Without a known user id nothing is written to disk: the conversations
/// come from the server anyway.
({NexaHistoryStore history, StarSpherePendingStore pending})
ameerConversationStores(
  Directory support, {
  required String? userId,
  required String applicationId,
}) {
  if (userId == null || userId.isEmpty) {
    return (history: InMemoryHistoryStore(), pending: InMemoryPendingStore());
  }
  // A line break cannot be part of either id, so two different pairs never
  // give the same key.
  final key = 'ameer:$userId\napp:$applicationId';
  return (
    history: JsonFileHistoryStore.forAccount(support, key),
    pending: JsonFilePendingStore.forAccount(support, key),
  );
}

/// Files of builds that kept one cache per application for every account
/// (`star_sphere_history_<app>.json`, …) or one for the whole device.
final _legacyConversationFile = RegExp(
  r'^star_sphere_(history|pending)(_[A-Za-z0-9_-]+)?\.json$',
);

/// The per-account files of [ameerConversationStores].
final _accountConversationFile = RegExp(
  r'^(history|pending)_[0-9a-f]{8}\.json$',
);

Future<void> _deleteConversationFiles(
  Directory support,
  bool Function(String name) matches,
) async {
  if (!support.existsSync()) return;
  for (final f in support.listSync().whereType<File>()) {
    if (matches(f.uri.pathSegments.last)) await f.delete();
  }
}

/// Sign-out, account switch and a start without a session: the cached
/// conversations and pending calls of every account and application,
/// including the files of earlier builds.
Future<void> wipeAmeerConversationFiles(Directory support) =>
    _deleteConversationFiles(
      support,
      (name) =>
          _legacyConversationFile.hasMatch(name) ||
          _accountConversationFile.hasMatch(name),
    );

/// After an upgrade the application-keyed files of earlier builds are
/// read by nothing; they still hold message text, so they go when a
/// client is created rather than at the next sign-out.
Future<void> deleteLegacyAmeerConversationFiles(Directory support) =>
    _deleteConversationFiles(support, _legacyConversationFile.hasMatch);
