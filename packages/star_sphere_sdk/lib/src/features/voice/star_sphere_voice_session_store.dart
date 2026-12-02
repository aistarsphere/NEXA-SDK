import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:meta/meta.dart';

/// A voice session this device opened and has not seen end: its id and the
/// time by which the platform has ended it on its own (the call's
/// `limits.max_seconds` after it was created, plus a margin). Nothing else.
@immutable
final class StarSphereOpenVoiceSession {
  const StarSphereOpenVoiceSession({
    required this.voiceSessionId,
    required this.endsBy,
  });

  final String voiceSessionId;

  /// After this time the session is over on the platform whatever the
  /// device did: the entry is dropped without asking.
  final DateTime endsBy;

  Map<String, Object?> toJson() => {
    'voice_session_id': voiceSessionId,
    'ends_by': endsBy.toUtc().toIso8601String(),
  };

  /// Parses a stored entry; null when it is unusable.
  static StarSphereOpenVoiceSession? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['voice_session_id'];
    final endsBy = DateTime.tryParse('${json['ends_by']}');
    if (id is! String ||
        id.isEmpty ||
        id.length > StarSphereVoiceSessionStore.maxIdLength ||
        endsBy == null) {
      return null;
    }
    return StarSphereOpenVoiceSession(voiceSessionId: id, endsBy: endsBy);
  }

  @override
  bool operator ==(Object other) =>
      other is StarSphereOpenVoiceSession &&
      other.voiceSessionId == voiceSessionId &&
      other.endsBy.isAtSameMomentAs(endsBy);

  @override
  int get hashCode => voiceSessionId.hashCode;

  @override
  String toString() => 'StarSphereOpenVoiceSession(endsBy: $endsBy)';
}

/// The voice sessions this device opened and has not seen end, for **one
/// account of one application**, kept so the next launch can end them.
///
/// A voice session nobody ends (the process was killed during a call)
/// stays open on the platform until it expires there, and the platform
/// refuses the next call meanwhile (`429 rate_limited`). The SDK writes the
/// session id when a call is created, removes it when the session was
/// ended, and before the next call ends whatever is still listed.
///
/// Holds voice session ids and a time only: never a token, a room, a
/// transcript or anything the user said.
///
/// Pass it to `StarSphere.initialize(voiceSessionStore: …)` (one per
/// signed-in account, like the chat `sessionStore`). Without one a call
/// that dies with the process is ended by the platform's own expiry.
abstract interface class StarSphereVoiceSessionStore {
  /// The sessions still listed (empty: none, or the store is unusable).
  Future<List<StarSphereOpenVoiceSession>> read();

  /// Replaces the list (empty clears it).
  Future<void> write(List<StarSphereOpenVoiceSession> sessions);

  /// Most sessions kept; the oldest are dropped first.
  static const maxIds = 8;

  /// Longest id accepted from a store.
  static const maxIdLength = 256;
}

/// Keeps the list for the life of the object (tests).
final class InMemoryVoiceSessionStore implements StarSphereVoiceSessionStore {
  InMemoryVoiceSessionStore([
    List<StarSphereOpenVoiceSession> initial = const [],
  ]) : _sessions = [...initial];

  List<StarSphereOpenVoiceSession> _sessions;

  @override
  Future<List<StarSphereOpenVoiceSession>> read() async => [..._sessions];

  @override
  Future<void> write(List<StarSphereOpenVoiceSession> sessions) async =>
      _sessions = [...sessions];
}

/// One small JSON file per account and application, beside the chat
/// session's file (`JsonFileSessionStore`), with the same rules: the file
/// names its application and account (as hashes) inside, a file that names
/// another one is not read, and an unreadable, foreign or oversized file
/// counts as "nothing listed" and is removed.
final class JsonFileVoiceSessionStore implements StarSphereVoiceSessionStore {
  JsonFileVoiceSessionStore._(this.file, this._app, this._account);

  /// The store of [accountKey] (a stable account id from the host's
  /// sign-in, never shown or logged) for [applicationId], in [directory]:
  /// `voice_open_<12 hex of sha256(applicationId)>_<12 hex of
  /// sha256(accountKey)>.json`.
  ///
  /// With an empty [accountKey] or [applicationId] the store keeps nothing
  /// ([file] is null).
  factory JsonFileVoiceSessionStore.forAccount(
    Directory directory, {
    required String applicationId,
    required String accountKey,
  }) {
    if (accountKey.trim().isEmpty || applicationId.trim().isEmpty) {
      return JsonFileVoiceSessionStore._(null, '', '');
    }
    final app = _hash(applicationId);
    final account = _hash(accountKey);
    return JsonFileVoiceSessionStore._(
      File(
        '${directory.path}/$filePrefix${app.substring(0, 12)}_'
        '${account.substring(0, 12)}.json',
      ),
      app,
      account,
    );
  }

  /// File names start with this ([deleteAll]).
  static const filePrefix = 'voice_open_';

  /// A larger file is not a list this store wrote.
  static const maxFileBytes = 8 * 1024;

  /// Deletes the files of every account and application in [directory] (a
  /// host's sign-out without a client). The sessions themselves are not
  /// ended: they expire on the platform.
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

  /// The list's file; null when this store keeps nothing (no account).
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
  Future<List<StarSphereOpenVoiceSession>> read() => _serial(() async {
    final f = file;
    if (f == null || !f.existsSync()) {
      return const <StarSphereOpenVoiceSession>[];
    }
    List<StarSphereOpenVoiceSession>? ids;
    try {
      if (await f.length() <= maxFileBytes) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map &&
            j['v'] == _version &&
            j['app'] == _app &&
            j['account'] == _account) {
          ids = _parse(j['voice_sessions']);
        }
      }
    } on Object {
      ids = null;
    }
    if (ids == null) {
      try {
        await _delete(f);
      } on FileSystemException {
        // Cannot be removed either: still "nothing listed" for the caller.
      }
    }
    return ids ?? const <StarSphereOpenVoiceSession>[];
  });

  static List<StarSphereOpenVoiceSession>? _parse(Object? raw) {
    if (raw is! List || raw.length > StarSphereVoiceSessionStore.maxIds) {
      return null;
    }
    final out = <StarSphereOpenVoiceSession>[];
    for (final v in raw) {
      final session = StarSphereOpenVoiceSession.tryParse(v);
      if (session == null) return null;
      out.add(session);
    }
    return out;
  }

  @override
  Future<void> write(List<StarSphereOpenVoiceSession> sessions) =>
      _serial(() async {
        final f = file;
        if (f == null) return;
        if (sessions.isEmpty) {
          await _delete(f);
          return;
        }
        await f.parent.create(recursive: true);
        // Written beside the file, then renamed: a crash never leaves half a
        // list.
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsString(
          jsonEncode({
            'v': _version,
            'app': _app,
            'account': _account,
            'voice_sessions': [for (final s in sessions) s.toJson()],
          }),
          flush: true,
        );
        await tmp.rename(f.path);
      });

  static Future<void> _delete(File f) async {
    if (f.existsSync()) await f.delete();
    final tmp = File('${f.path}.tmp');
    if (tmp.existsSync()) await tmp.delete();
  }
}
