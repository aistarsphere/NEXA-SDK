import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';

import 'package:clock/clock.dart';
import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_receipt_entities.dart';

/// The last known view of one interaction, kept on the device so its
/// history chip and a read-only snapshot can be drawn after the session
/// ended or the app restarted (design "Session recovery & end": local
/// snapshots only, per account and application).
///
/// Holds only what draws the chip and the snapshot: ids, kind, state,
/// reason, revision, chain links, the interaction document and its outcome.
/// Never `answerable`, `payload_version`, the expiry, the user's form values
/// or anything from the session: a snapshot can never be answered.
@immutable
final class InteractionSnapshot {
  const InteractionSnapshot({
    required this.view,
    required this.seenAt,
    this.fromCall = false,
    this.entity,
  });

  /// The entity a receipt documents, as its authoritative tool result said
  /// when it was seen (local marker, `entity` in the device file; not a
  /// contract field). Kept so receipts of one order are still grouped after
  /// a restart when the history no longer carries that result.
  final StarSphereEntityRef? entity;

  /// Shown during a voice call (local marker, `origin: "call"` in the
  /// device file; not a contract field).
  final bool fromCall;

  /// The view as last seen (never answerable once restored from here).
  final InteractionView view;

  /// When the interaction was first shown on this device (orders chips
  /// whose tool call is not on a loaded history page).
  final DateTime seenAt;

  String get interactionId => view.interactionId;

  Map<String, Object?> toJson() => {
    'interaction_id': view.interactionId,
    'tool_call_id': view.toolCallId,
    'revision': view.revision,
    'kind': view.kind.name,
    'state': view.state.wire,
    'reason': ?view.reason,
    'supersedes': ?view.supersedes,
    'superseded_by': ?view.supersededBy,
    'approved_via': ?view.approvedVia,
    if (view.document case final d?) 'document': d.raw,
    if (view.outcome case final o?) 'outcome': o.raw,
    'seen_at': seenAt.toUtc().toIso8601String(),
    'message_id': ?view.messageId,
    'origin': ?(fromCall ? 'call' : view.origin),
    if (entity case final e?) 'entity': e.toJson(),
  };

  /// Parses a stored snapshot; null when it is unusable.
  static InteractionSnapshot? fromJson(Object? json) {
    if (json is! Map) return null;
    final view = InteractionView.tryParse(json);
    if (view == null || view.kind == InteractionKind.unknown) return null;
    final seen = DateTime.tryParse('${json['seen_at']}');
    return InteractionSnapshot(
      view: view,
      seenAt: seen ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      fromCall: json['origin'] == 'call',
      entity: StarSphereEntityRef.fromJson(json['entity']),
    );
  }
}

/// Where interaction snapshots are kept between runs, for **one account of
/// one application** (the host creates one per signed-in account; two
/// accounts or applications never share one).
abstract interface class InteractionSnapshotStore {
  /// The snapshots of [conversationId], oldest first.
  Future<List<InteractionSnapshot>> load(String conversationId);

  /// Adds or replaces [snapshots] of [conversationId] by interaction id and
  /// removes the ids in [drop] (proposals replaced by a newer revision).
  /// Snapshots of the conversation not named are kept.
  Future<void> save(
    String conversationId,
    List<InteractionSnapshot> snapshots, {
    Set<String> drop = const {},
  });

  /// Forgets one conversation (it was deleted).
  Future<void> remove(String conversationId);

  /// Forgets everything (sign-out, "delete my data").
  Future<void> clear();
}

/// Bounds shared by the stores.
abstract final class InteractionSnapshotLimits {
  /// Conversations kept (most recently written first).
  static const maxConversations = 50;

  /// Interactions kept over all conversations: receipts first (they record
  /// real operations), then the newest of the rest.
  static const maxInteractions = 200;
}

/// Keeps snapshots for the life of the process (tests; a host that wants
/// chips across session ends but not across restarts).
final class InMemoryInteractionSnapshotStore
    implements InteractionSnapshotStore {
  final Map<String, Map<String, InteractionSnapshot>> _byConversation = {};
  final Map<String, DateTime> _touched = {};

  @override
  Future<List<InteractionSnapshot>> load(String conversationId) async {
    final all = _byConversation[conversationId]?.values.toList() ?? [];
    return all..sort((a, b) => a.seenAt.compareTo(b.seenAt));
  }

  @override
  Future<void> save(
    String conversationId,
    List<InteractionSnapshot> snapshots, {
    Set<String> drop = const {},
  }) async {
    final c = _byConversation.putIfAbsent(conversationId, () => {});
    for (final s in snapshots) {
      c[s.interactionId] = s;
    }
    drop.forEach(c.remove);
    _touched[conversationId] = clock.now();
    if (c.isEmpty) {
      _byConversation.remove(conversationId);
      _touched.remove(conversationId);
    }
    _bound();
  }

  void _bound() {
    final order = _byConversation.keys.toList()
      ..sort((a, b) => _touched[b]!.compareTo(_touched[a]!));
    for (final id in order.skip(InteractionSnapshotLimits.maxConversations)) {
      _byConversation.remove(id);
      _touched.remove(id);
    }
    // Receipts (records of real operations) are evicted last.
    final all =
        [
          for (final MapEntry(:key, :value) in _byConversation.entries)
            for (final s in value.values) (key, s),
        ]..sort((a, b) {
          final ra = a.$2.view.kind == InteractionKind.receipt ? 0 : 1;
          final rb = b.$2.view.kind == InteractionKind.receipt ? 0 : 1;
          return ra != rb ? ra - rb : b.$2.seenAt.compareTo(a.$2.seenAt);
        });
    for (final (cid, s) in all.skip(
      InteractionSnapshotLimits.maxInteractions,
    )) {
      _byConversation[cid]?.remove(s.interactionId);
      if (_byConversation[cid]?.isEmpty ?? false) {
        _byConversation.remove(cid);
        _touched.remove(cid);
      }
    }
  }

  @override
  Future<void> remove(String conversationId) async {
    _byConversation.remove(conversationId);
    _touched.remove(conversationId);
  }

  @override
  Future<void> clear() async {
    _byConversation.clear();
    _touched.clear();
  }
}

/// One JSON file per account and application, in an app-private directory
/// (the host passes the same directory as its history cache):
/// `interaction_snapshots_<sha256(applicationId)[:12]>_<sha256(accountKey)[:12]>.json`.
/// Neither id is readable from the name or the file; the file also records
/// both hashes and is ignored when they do not match.
///
/// Bounded ([InteractionSnapshotLimits]); an unreadable file is treated as
/// empty and replaced on the next write. Reads, encoding and writes run on
/// a background isolate, one after the other; a write goes to a temporary
/// file first and replaces the old one in one rename.
final class JsonFileInteractionSnapshotStore
    implements InteractionSnapshotStore {
  JsonFileInteractionSnapshotStore._(this.file, this._app, this._account);

  /// The store of [accountKey] (a stable account id from the host's
  /// sign-in, never shown or logged) for [applicationId], in [directory].
  factory JsonFileInteractionSnapshotStore.forAccount(
    Directory directory, {
    required String applicationId,
    required String accountKey,
  }) {
    final app = _hash(applicationId);
    final account = _hash(accountKey);
    return JsonFileInteractionSnapshotStore._(
      File(
        '${directory.path}/$filePrefix${app.substring(0, 12)}_'
        '${account.substring(0, 12)}.json',
      ),
      app,
      account,
    );
  }

  /// File names start with this ([deleteAll]).
  static const filePrefix = 'interaction_snapshots_';

  /// Deletes the snapshot files of every account and application in
  /// [directory] (a host's full sign-out or "delete my data").
  static Future<void> deleteAll(Directory directory) async {
    if (!directory.existsSync()) return;
    for (final f in directory.listSync().whereType<File>()) {
      final name = f.uri.pathSegments.last;
      if (name.startsWith(filePrefix)) await f.delete();
    }
  }

  static String _hash(String v) => sha256.convert(utf8.encode(v)).toString();

  final File file;
  final String _app;
  final String _account;

  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<List<InteractionSnapshot>> load(String conversationId) => _serial(
    () async {
      final raw = await _isolateRead(file.path, _app, _account, conversationId);
      return [for (final j in raw) ?InteractionSnapshot.fromJson(j)]
        ..sort((a, b) => a.seenAt.compareTo(b.seenAt));
    },
  );

  @override
  Future<void> save(
    String conversationId,
    List<InteractionSnapshot> snapshots, {
    Set<String> drop = const {},
  }) => _serial(
    () => _isolateMerge(
      file.path,
      _app,
      _account,
      conversationId,
      [for (final s in snapshots) s.toJson()],
      drop.toList(),
      clock.now().toUtc().toIso8601String(),
    ),
  );

  @override
  Future<void> remove(String conversationId) =>
      _serial(() => _isolateDrop(file.path, _app, _account, conversationId));

  @override
  Future<void> clear() => _serial(() async {
    if (file.existsSync()) await file.delete();
    final tmp = File('${file.path}.tmp');
    if (tmp.existsSync()) await tmp.delete();
  });
}

// ------------------------------------------------- isolate-side file work

// Top-level so the isolate closures capture only their arguments.
Future<List<Object?>> _isolateRead(
  String path,
  String app,
  String account,
  String conversationId,
) => Isolate.run(() => _readConversation(path, app, account, conversationId));

Future<void> _isolateMerge(
  String path,
  String app,
  String account,
  String conversationId,
  List<Map<String, Object?>> items,
  List<String> drop,
  String now,
) => Isolate.run(
  () => _merge(path, app, account, conversationId, items, drop, now),
);

Future<void> _isolateDrop(
  String path,
  String app,
  String account,
  String conversationId,
) => Isolate.run(() => _drop(path, app, account, conversationId));

const _version = 1;

/// The file's conversations, or empty when missing, unreadable or not this
/// account's / application's.
Map<String, Object?> _readAll(String path, String app, String account) {
  final f = File(path);
  if (!f.existsSync()) return {};
  try {
    final j = jsonDecode(f.readAsStringSync());
    if (j is! Map ||
        j['v'] != _version ||
        j['app'] != app ||
        j['account'] != account) {
      return {};
    }
    final c = j['conversations'];
    return c is Map ? c.cast<String, Object?>() : {};
  } on Object {
    return {}; // corrupt: start empty (a cache, never the record)
  }
}

List<Object?> _readConversation(
  String path,
  String app,
  String account,
  String conversationId,
) {
  final c = _readAll(path, app, account)[conversationId];
  if (c is! Map) return const [];
  final items = c['items'];
  return items is List ? items : const [];
}

void _write(
  String path,
  String app,
  String account,
  Map<String, Object?> conversations,
) {
  final f = File(path);
  if (conversations.isEmpty) {
    if (f.existsSync()) f.deleteSync();
    return;
  }
  f.parent.createSync(recursive: true);
  final tmp = File('$path.tmp');
  tmp.writeAsStringSync(
    jsonEncode({
      'v': _version,
      'app': app,
      'account': account,
      'conversations': conversations,
    }),
    flush: true,
  );
  tmp.renameSync(path);
}

void _merge(
  String path,
  String app,
  String account,
  String conversationId,
  List<Map<String, Object?>> items,
  List<String> drop,
  String now,
) {
  final all = _readAll(path, app, account);
  final byId = <String, Object?>{};
  final existing = all[conversationId];
  if (existing is Map && existing['items'] is List) {
    for (final i in existing['items'] as List) {
      if (i is Map && i['interaction_id'] is String) {
        byId[i['interaction_id'] as String] = i;
      }
    }
  }
  for (final i in items) {
    byId['${i['interaction_id']}'] = i;
  }
  drop.forEach(byId.remove);
  if (byId.isEmpty) {
    all.remove(conversationId);
  } else {
    all[conversationId] = {'updated_at': now, 'items': byId.values.toList()};
  }
  _write(path, app, account, _bounded(all));
}

void _drop(String path, String app, String account, String conversationId) {
  final all = _readAll(path, app, account);
  if (all.remove(conversationId) == null) return;
  _write(path, app, account, all);
}

/// Newest conversations, then newest interactions over all of them.
Map<String, Object?> _bounded(Map<String, Object?> all) {
  String updated(Object? c) => c is Map ? '${c['updated_at']}' : '';
  final order = all.entries.toList()
    ..sort((a, b) => updated(b.value).compareTo(updated(a.value)));
  final kept = Map<String, Object?>.fromEntries(
    order.take(InteractionSnapshotLimits.maxConversations),
  );
  final every =
      <(String, Map<Object?, Object?>)>[
        for (final MapEntry(:key, :value) in kept.entries)
          if (value is Map && value['items'] is List)
            for (final i in value['items'] as List)
              if (i is Map) (key, i),
      ]..sort((a, b) {
        // Receipts (records of real operations) are evicted last.
        final ra = a.$2['kind'] == 'receipt' ? 0 : 1;
        final rb = b.$2['kind'] == 'receipt' ? 0 : 1;
        return ra != rb
            ? ra - rb
            : '${b.$2['seen_at']}'.compareTo('${a.$2['seen_at']}');
      });
  if (every.length <= InteractionSnapshotLimits.maxInteractions) return kept;
  final survivors = <String, List<Object?>>{};
  for (final (cid, i) in every.take(
    InteractionSnapshotLimits.maxInteractions,
  )) {
    survivors.putIfAbsent(cid, () => []).add(i);
  }
  return {
    for (final MapEntry(:key, :value) in survivors.entries)
      key: {'updated_at': updated(kept[key]), 'items': value},
  };
}
