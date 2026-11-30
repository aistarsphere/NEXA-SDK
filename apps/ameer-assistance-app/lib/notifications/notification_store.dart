import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/notifications/notification_models.dart';

/// One account's notifications on this device: the synced items, the sync
/// state, and what the user did that the server does not know yet.
final class NotificationInboxSnapshot {
  const NotificationInboxSnapshot({
    this.items = const [],
    this.cursor,
    this.nextBefore,
    this.unreadCount,
    this.pendingReads = const {},
    this.hidden = const {},
    this.permissionAsked = false,
  });

  final List<AmeerNotification> items;

  /// The sync cursor (from history and sync responses only).
  final int? cursor;

  /// The next older history page (`before`); null: none, or not loaded.
  final int? nextBefore;

  /// The server's unread count from the last response.
  final int? unreadCount;

  /// Opened while the read could not be sent.
  final Set<String> pendingReads;

  /// Removed by the user. The backend has no delete: hidden on this device.
  final Set<String> hidden;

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

/// File layout in the app support directory (app-private): one
/// `ameer_notifications_<fnv64(user id)>.json` per account. [wipe] deletes
/// every account's file (sign-out, account switch).
final class NotificationFiles {
  NotificationFiles(this.directory);

  final Directory directory;

  /// Items kept per account (newest first).
  static const maxItems = 200;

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

  /// Every account's notifications (and the push files of earlier builds).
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

  /// Files of another version (earlier builds' sample data) are ignored and
  /// rebuilt from the backend.
  static const version = 2;

  final File file;

  @override
  Future<NotificationInboxSnapshot> read() async {
    try {
      if (!file.existsSync()) return const NotificationInboxSnapshot();
      final j = jsonDecode(await file.readAsString()) as Map<String, Object?>;
      if (j['version'] != version) return const NotificationInboxSnapshot();
      Set<String> ids(Object? v) => {
        if (v is List)
          for (final e in v)
            if (e is String) e,
      };
      return NotificationInboxSnapshot(
        items: [
          for (final e in (j['items'] as List?) ?? const [])
            if (e is Map<String, Object?>) ?AmeerNotification.fromJson(e),
        ],
        cursor: j['cursor'] as int?,
        nextBefore: j['next_before'] as int?,
        unreadCount: j['unread_count'] as int?,
        pendingReads: ids(j['pending_reads']),
        hidden: ids(j['hidden']),
        permissionAsked: j['permission_asked'] == true,
      );
    } on Object catch (e) {
      // A corrupt cache is rebuilt from the backend.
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
          'version': version,
          'items': [for (final n in items) n.toJson()],
          'cursor': s.cursor,
          'next_before': s.nextBefore,
          'unread_count': s.unreadCount,
          'pending_reads': s.pendingReads.toList(),
          'hidden': s.hidden.toList(),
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
