import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// A turn without its final reply: the reply's message id once it started
/// (null: not yet) and when.
typedef StarSphereOpenTurn = ({String? replyId, DateTime? startedAt});

/// The open chat session of one account, kept on the device so the next
/// launch continues it instead of opening another one (the platform allows
/// a user only a few open sessions, and a session nobody ends stays open
/// until it expires).
///
/// Holds ids, the expiry, a sequence number, capability names and a hash:
/// never a token, a message or anything the user typed.
@immutable
final class StarSphereSessionRecord {
  const StarSphereSessionRecord({
    required this.sessionId,
    required this.expiresAt,
    required this.creationHash,
    this.conversationId,
    this.lastSequence = 0,
    this.grantedCapabilities = const {},
    this.grantedCapabilityTokens = const {},
    this.clientToolsRefused = false,
    this.openWork = false,
    this.openTurn,
    this.openCalls = const [],
    this.parked = const [],
  });

  final String sessionId;

  /// The server conversation the session joined (null: none).
  final String? conversationId;

  final DateTime expiresAt;

  /// The last event sequence the chat applied. May be behind the truth
  /// (it is written with a delay), never ahead of it.
  final int lastSequence;

  /// Granted capabilities, by `NexaCapability` name.
  final Set<String> grantedCapabilities;

  /// Every granted capability string as the platform sent it.
  final Set<String> grantedCapabilityTokens;

  /// Hash of what the session was created with (language, requested
  /// capabilities and interaction tokens, declared device tools). A
  /// session whose hash differs from the client's is not reused.
  final String creationHash;

  /// The platform refused the device-tool declaration and the session was
  /// opened without device tools.
  final bool clientToolsRefused;

  /// Work was still open in the session when this was written (a reply, a
  /// tool call, a question): ending the session would cancel it, so a
  /// client that opens another conversation leaves it running.
  final bool openWork;

  /// The reply that was not finished: a chat opened on this session again
  /// shows it in progress (its first events are not sent again).
  final StarSphereOpenTurn? openTurn;

  /// Platform tool calls that were open, by id: read again, never re-run.
  final List<String> openCalls;

  /// Sessions of other conversations left running with open work, oldest
  /// first (they carry no [parked] of their own).
  final List<StarSphereSessionRecord> parked;

  StarSphereSessionRecord withLastSequence(int sequence) =>
      _copy(lastSequence: sequence);

  /// This record as stored: with its [openWork] and the [parked] sessions.
  StarSphereSessionRecord withWork({
    required bool openWork,
    List<StarSphereSessionRecord> parked = const [],
  }) => _copy(openWork: openWork, parked: parked);

  /// This record with what is open in the session now.
  StarSphereSessionRecord withOpen({
    required StarSphereOpenTurn? turn,
    required List<String> calls,
  }) => _copy(open: (turn, calls.take(maxOpenCalls).toList()));

  StarSphereSessionRecord _copy({
    int? lastSequence,
    bool? openWork,
    (StarSphereOpenTurn?, List<String>)? open,
    List<StarSphereSessionRecord>? parked,
  }) => StarSphereSessionRecord(
    sessionId: sessionId,
    conversationId: conversationId,
    expiresAt: expiresAt,
    lastSequence: lastSequence ?? this.lastSequence,
    grantedCapabilities: grantedCapabilities,
    grantedCapabilityTokens: grantedCapabilityTokens,
    creationHash: creationHash,
    clientToolsRefused: clientToolsRefused,
    openWork: openWork ?? this.openWork,
    openTurn: open == null ? openTurn : open.$1,
    openCalls: open == null ? openCalls : open.$2,
    parked: parked ?? this.parked,
  );

  Map<String, Object?> toJson() => {
    'session_id': sessionId,
    'conversation_id': ?conversationId,
    'expires_at': expiresAt.toUtc().toIso8601String(),
    'last_sequence': lastSequence,
    'granted_capabilities': grantedCapabilities.toList()..sort(),
    'granted_capability_tokens': grantedCapabilityTokens.toList()..sort(),
    'creation_hash': creationHash,
    if (clientToolsRefused) 'client_tools_refused': true,
    if (openWork) 'open_work': true,
    if (openTurn case final t?)
      'open_turn': {
        'reply_id': ?t.replyId,
        'started_at': ?t.startedAt?.toUtc().toIso8601String(),
      },
    if (openCalls.isNotEmpty) 'open_calls': openCalls,
    if (parked.isNotEmpty) 'parked': [for (final p in parked) p.toJson()],
  };

  /// Parses a stored record; null when it is unusable.
  static StarSphereSessionRecord? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['session_id'];
    final conversation = json['conversation_id'];
    final expires = DateTime.tryParse('${json['expires_at']}');
    final sequence = json['last_sequence'];
    final hash = json['creation_hash'];
    if (id is! String ||
        id.isEmpty ||
        id.length > maxIdLength ||
        (conversation != null &&
            (conversation is! String ||
                conversation.isEmpty ||
                conversation.length > maxIdLength)) ||
        expires == null ||
        sequence is! int ||
        sequence < 0 ||
        hash is! String ||
        hash.isEmpty ||
        hash.length > maxIdLength) {
      return null;
    }
    final capabilities = _strings(json['granted_capabilities']);
    final tokens = _strings(json['granted_capability_tokens']);
    if (capabilities == null || tokens == null) return null;
    return StarSphereSessionRecord(
      sessionId: id,
      conversationId: conversation as String?,
      expiresAt: expires,
      lastSequence: sequence,
      grantedCapabilities: capabilities,
      grantedCapabilityTokens: tokens,
      creationHash: hash,
      clientToolsRefused: json['client_tools_refused'] == true,
      openWork: json['open_work'] == true,
      openTurn: switch (json['open_turn']) {
        final Map<Object?, Object?> t => (
          replyId: switch (t['reply_id']) {
            final String r when r.isNotEmpty && r.length <= maxIdLength => r,
            _ => null,
          },
          startedAt: DateTime.tryParse('${t['started_at']}'),
        ),
        _ => null,
      },
      openCalls: [
        if (json['open_calls'] case final List<Object?> calls)
          for (final c in calls.take(maxOpenCalls))
            if (c is String && c.isNotEmpty && c.length <= maxIdLength) c,
      ],
      parked: [
        if (json['parked'] case final List<Object?> list)
          for (final p in list.take(maxStoredParked))
            ?tryParse(p is Map ? ({...p}..remove('parked')) : null),
      ],
    );
  }

  static Set<String>? _strings(Object? raw) {
    if (raw == null) return const {};
    if (raw is! List || raw.length > maxCapabilities) return null;
    final out = <String>{};
    for (final v in raw) {
      if (v is! String || v.length > maxIdLength) return null;
      out.add(v);
    }
    return out;
  }

  /// Most open calls kept in a record.
  static const maxOpenCalls = 16;

  /// Longest id, hash or capability string accepted from a stored record.
  static const maxIdLength = 256;

  /// Most sessions left running beside the current one. The platform allows
  /// a user five open sessions, on all devices together.
  ///
  /// Over it, those whose work is over (or the platform's own by now) are
  /// ended. One that still works is never ended for it, so for a while there
  /// may be more.
  static const maxParked = 3;

  /// Most sessions left running read from a stored record.
  static const maxStoredParked = 8;

  /// Most capability strings accepted from a stored record.
  static const maxCapabilities = 128;

  @override
  String toString() =>
      'StarSphereSessionRecord(lastSequence: $lastSequence, '
      'expiresAt: $expiresAt)';
}

/// Where the open chat session is kept between runs, for **one account of
/// one application** (the host creates one per signed-in account; two
/// accounts or applications never share one). At most one record.
///
/// Pass it to `StarSphere.initialize(sessionStore: …)`. Without one the
/// SDK keeps the session in memory only, as before.
abstract interface class StarSphereSessionStore {
  /// The stored record, or null (none, or unusable).
  Future<StarSphereSessionRecord?> read();

  /// Replaces the stored record.
  Future<void> write(StarSphereSessionRecord record);

  /// Removes the stored record. Safe when there is none.
  Future<void> clear();
}

/// Keeps the record for the life of the object (tests).
final class InMemorySessionStore implements StarSphereSessionStore {
  StarSphereSessionRecord? _record;

  @override
  Future<StarSphereSessionRecord?> read() async => _record;

  @override
  Future<void> write(StarSphereSessionRecord record) async => _record = record;

  @override
  Future<void> clear() async => _record = null;
}

/// One small JSON file per account and application.
///
/// The file names its application and account (as hashes) inside, and a
/// file that names another one is not read. An unreadable, foreign or
/// oversized file counts as "no record" and is removed.
final class JsonFileSessionStore implements StarSphereSessionStore {
  JsonFileSessionStore._(this.file, this._app, this._account);

  /// The store of [accountKey] (a stable account id from the host's
  /// sign-in, never shown or logged) for [applicationId], in [directory]:
  /// `session_<12 hex of sha256(applicationId)>_<12 hex of
  /// sha256(accountKey)>.json`.
  ///
  /// With an empty [accountKey] or [applicationId] the store keeps
  /// nothing ([file] is null): a session is never written to a file that
  /// accounts could share.
  factory JsonFileSessionStore.forAccount(
    Directory directory, {
    required String applicationId,
    required String accountKey,
  }) {
    if (accountKey.trim().isEmpty || applicationId.trim().isEmpty) {
      return JsonFileSessionStore._(null, '', '');
    }
    final app = _hash(applicationId);
    final account = _hash(accountKey);
    return JsonFileSessionStore._(
      File(
        '${directory.path}/$filePrefix${app.substring(0, 12)}_'
        '${account.substring(0, 12)}.json',
      ),
      app,
      account,
    );
  }

  /// File names start with this ([deleteAll]).
  static const filePrefix = 'session_';

  /// A larger file is not a record this store wrote.
  static const maxFileBytes = 64 * 1024;

  /// Deletes the session files of every account and application in
  /// [directory] (a host's sign-out without a client). The sessions
  /// themselves are not ended: they expire on the platform.
  static Future<void> deleteAll(Directory directory) async {
    if (!directory.existsSync()) return;
    final own = RegExp(
      '^${RegExp.escape(filePrefix)}[0-9a-f]{12}_[0-9a-f]{12}'
      r'\.json(\.tmp)?$',
    );
    for (final f in directory.listSync().whereType<File>()) {
      if (own.hasMatch(f.uri.pathSegments.last)) await f.delete();
    }
  }

  static String _hash(String v) => sha256.convert(utf8.encode(v)).toString();

  /// The record's file; null when this store keeps nothing (no account).
  final File? file;
  final String _app;
  final String _account;

  static const _version = 1;

  // Reads and writes run one after the other.
  Future<void> _queue = Future.value();

  Future<T> _serial<T>(Future<T> Function() job) {
    final result = _queue.then((_) => job());
    _queue = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<StarSphereSessionRecord?> read() => _serial(() async {
    final f = file;
    if (f == null || !f.existsSync()) return null;
    StarSphereSessionRecord? record;
    try {
      if (await f.length() <= maxFileBytes) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map &&
            j['v'] == _version &&
            j['app'] == _app &&
            j['account'] == _account) {
          record = StarSphereSessionRecord.tryParse(j['session']);
        }
      }
    } on Object {
      record = null;
    }
    if (record == null) {
      try {
        await _delete(f);
      } on FileSystemException {
        // Cannot be removed either: still "no record" for the caller.
      }
    }
    return record;
  });

  @override
  Future<void> write(StarSphereSessionRecord record) => _serial(() async {
    final f = file;
    if (f == null) return;
    await f.parent.create(recursive: true);
    // Written beside the file, then renamed: a crash never leaves half a
    // record.
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(
      jsonEncode({
        'v': _version,
        'app': _app,
        'account': _account,
        'session': record.toJson(),
      }),
      flush: true,
    );
    await tmp.rename(f.path);
  });

  @override
  Future<void> clear() => _serial(() async {
    final f = file;
    if (f != null) await _delete(f);
  });

  static Future<void> _delete(File f) async {
    if (f.existsSync()) await f.delete();
    final tmp = File('${f.path}.tmp');
    if (tmp.existsSync()) await tmp.delete();
  }
}
