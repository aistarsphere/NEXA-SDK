import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// The on-device notification history of one account: what arrived by push
/// (and, once AMEER Backend has history, the last synced page), plus reads
/// not yet confirmed by the backend.
final class NotificationInboxSnapshot {
  const NotificationInboxSnapshot({
    this.items = const [],
    this.pendingReads = const {},
    this.permissionAsked = false,
  });

  final List<AmeerNotification> items;
  final Set<String> pendingReads;

  /// The one automatic permission prompt after sign-in was shown.
  final bool permissionAsked;
}

abstract interface class NotificationInboxStore {
  Future<NotificationInboxSnapshot> read();
  Future<void> write(NotificationInboxSnapshot snapshot);

  /// Waits for queued writes; later writes are ignored (sign-out: nothing
  /// may recreate the file after it is wiped).
  Future<void> close();
}

/// File layout in the app support directory (app-private):
///
/// * `ameer_notifications_<fnv64(user id)>.json`: one account's history.
/// * `ameer_push_account`: the signed-in account a push may be filed under
///   (written at sign-in, deleted at sign-out).
/// * `ameer_push_inbox.jsonl`: pushes received while the app was in the
///   background or closed (written by the background isolate), moved into
///   the account's history when the app is next active.
///
/// [wipe] deletes all three kinds (sign-out, account switch).
final class NotificationFiles {
  NotificationFiles(this.directory);

  final Directory directory;

  /// History kept per account (newest first).
  static const maxItems = 200;

  File get accountMarker => File('${directory.path}/ameer_push_account');
  File get pushInbox => File('${directory.path}/ameer_push_inbox.jsonl');

  JsonFileNotificationInboxStore storeFor(
    String accountId,
  ) => JsonFileNotificationInboxStore(
    File(
      '${directory.path}/ameer_notifications_${accountHash(accountId)}.json',
    ),
  );

  /// FNV-1a 64-bit of the account id: file names never contain the id.
  @visibleForTesting
  static String accountHash(String accountId) {
    var h = 0xcbf29ce484222325; // VM ints wrap at 64 bits (no web target)
    for (final b in utf8.encode(accountId)) {
      h = (h ^ b) * 0x100000001b3;
    }
    return h.toUnsigned(64).toRadixString(16).padLeft(16, '0');
  }

  Future<void> setAccount(String? accountId) async {
    try {
      if (accountId == null) {
        if (accountMarker.existsSync()) await accountMarker.delete();
      } else {
        await accountMarker.writeAsString(accountId, flush: true);
      }
    } on FileSystemException catch (e) {
      debugPrint('[notifications] account marker: ${e.runtimeType}');
    }
  }

  /// Background isolate: files [n] for the signed-in account, or drops it
  /// (signed out, or addressed to another account). Returns whether kept.
  Future<bool> appendFromBackground(AmeerNotification n) async {
    final String account;
    try {
      if (!accountMarker.existsSync()) return false;
      account = (await accountMarker.readAsString()).trim();
    } on FileSystemException {
      return false;
    }
    if (account.isEmpty) return false;
    if (n.recipientId != null && n.recipientId != account) return false;
    try {
      await pushInbox.writeAsString(
        '${jsonEncode({'account': account, 'n': n.toJson()})}\n',
        mode: FileMode.append,
        flush: true,
      );
      return true;
    } on FileSystemException {
      return false;
    }
  }

  /// Main isolate: takes the background pushes for [accountId] and empties
  /// the file. Lines of any other account are discarded.
  Future<List<AmeerNotification>> drainBackground(String accountId) async {
    final f = pushInbox;
    final List<String> lines;
    try {
      if (!f.existsSync()) return const [];
      lines = await f.readAsLines();
      await f.delete();
    } on FileSystemException {
      return const [];
    }
    final out = <AmeerNotification>[];
    for (final line in lines) {
      try {
        final j = jsonDecode(line) as Map<String, Object?>;
        if (j['account'] != accountId) continue;
        final n = AmeerNotification.fromJson(j['n']! as Map<String, Object?>);
        if (n != null) out.add(n);
      } on Object {
        // A torn or foreign line: skip.
      }
    }
    return out;
  }

  /// Sign-out / account switch: every account's history and the push files.
  Future<void> wipe() async {
    try {
      for (final f in directory.listSync().whereType<File>()) {
        final name = f.uri.pathSegments.last;
        if (name.startsWith('ameer_notifications_') ||
            name == 'ameer_push_account' ||
            name == 'ameer_push_inbox.jsonl') {
          await f.delete();
        }
      }
    } on FileSystemException catch (e) {
      debugPrint('[notifications] wipe: ${e.runtimeType}');
    }
  }
}

final class JsonFileNotificationInboxStore implements NotificationInboxStore {
  JsonFileNotificationInboxStore(this.file);

  final File file;

  @override
  Future<NotificationInboxSnapshot> read() async {
    try {
      if (!file.existsSync()) return const NotificationInboxSnapshot();
      final j = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      return NotificationInboxSnapshot(
        items: [
          for (final e in (j['items'] as List?) ?? const [])
            if (e is Map<String, Object?>) ?AmeerNotification.fromJson(e),
        ],
        pendingReads: {
          for (final e in (j['pending_reads'] as List?) ?? const [])
            if (e is String) e,
        },
        permissionAsked: j['permission_asked'] == true,
      );
    } on Object catch (e) {
      // A corrupt cache is rebuilt from pushes / the backend.
      debugPrint('[notifications] inbox read: ${e.runtimeType}');
      return const NotificationInboxSnapshot();
    }
  }

  Future<void> _writing = Future.value();
  bool _closed = false;

  /// Writes are serialised (they share the temporary file).
  @override
  Future<void> write(NotificationInboxSnapshot s) =>
      _writing = _writing.then((_) => _write(s));

  @override
  Future<void> close() {
    _closed = true;
    return _writing;
  }

  Future<void> _write(NotificationInboxSnapshot s) async {
    if (_closed) return;
    final items = s.items.length > NotificationFiles.maxItems
        ? s.items.sublist(0, NotificationFiles.maxItems)
        : s.items;
    final tmp = File('${file.path}.tmp');
    try {
      await tmp.writeAsString(
        jsonEncode({
          'version': 1,
          'items': [for (final n in items) n.toJson()],
          'pending_reads': s.pendingReads.toList(),
          'permission_asked': s.permissionAsked,
        }),
        flush: true,
      );
      await tmp.rename(file.path);
    } on FileSystemException catch (e) {
      debugPrint('[notifications] inbox write: ${e.runtimeType}');
    }
  }
}
