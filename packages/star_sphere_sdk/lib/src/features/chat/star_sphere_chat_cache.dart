import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';

/// The newest page of each conversation's messages as the server last sent
/// it, so an opened chat shows its messages at once and the server's fresh
/// page is merged in when it arrives (no blank wait on every open).
///
/// Also remembers up to where the user has read each conversation, so the
/// chats list can count unread messages while the server sends no count
/// ([unreadOf]).
///
/// A UI cache only, never the record: bounded ([maxConversations], newest
/// [maxMessages] each), one file per signed-in account, and emptied by
/// sign-out (`StarSphereClient.signOut`).
final class StarSphereChatCache {
  /// Kept in memory only (lost when the app closes).
  StarSphereChatCache.memory() : _file = null;

  /// Also kept in [file], read once at start.
  StarSphereChatCache.file(File file) : _file = file;

  /// One file per account inside [directory]:
  /// `chat_<first 8 hex of sha256(accountKey)>.json`, so the account key is
  /// not readable from the name and two accounts never share a cache.
  factory StarSphereChatCache.forAccount(
    Directory directory,
    String accountKey,
  ) {
    final h = sha256
        .convert(utf8.encode(accountKey))
        .toString()
        .substring(0, 8);
    return StarSphereChatCache.file(File('${directory.path}/chat_$h.json'));
  }

  static const maxConversations = 30;
  static const maxMessages = 100;

  final File? _file;

  /// Conversation id → page, least recently used first.
  final Map<String, StarSphereMessagePage> _pages = {};
  Future<void>? _loading;
  bool _loaded = false;
  Timer? _write;

  /// Reads the file once (safe to call repeatedly).
  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    final f = _file;
    try {
      if (f != null && f.existsSync()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          for (final MapEntry(:key, :value) in j.entries) {
            if (value is! Map) continue;
            if (key == _readKey) {
              for (final MapEntry(key: id, value: mark) in value.entries) {
                if (_ReadMark.tryParse(mark) case final m?) {
                  _read.putIfAbsent('$id', () => m);
                }
              }
              continue;
            }
            final items = [
              for (final m in (value['items'] as List?) ?? const [])
                if (m is Map)
                  StarSphereMessage.fromJson(m.cast<String, Object?>()),
            ];
            // Entries written meanwhile are newer: keep them.
            _pages.putIfAbsent(
              '$key',
              () => StarSphereMessagePage(
                items,
                nextBefore: value['next_before'] as int?,
              ),
            );
          }
        }
      }
    } on Object {
      // Unreadable cache: start empty.
    }
    _loaded = true;
  }

  /// Whether [load] has finished.
  bool get loaded => _loaded;

  /// The cached newest page of [conversationId], or null.
  StarSphereMessagePage? get(String conversationId) => _pages[conversationId];

  /// Remembers the newest page of [conversationId] (as fetched). A reply
  /// this device already showed ([noteShown]) stays when the page was read
  /// before the server had stored it.
  void put(String conversationId, StarSphereMessagePage page) {
    final all = [...page.items, ?_notStoredYet(conversationId, page.items)];
    final items = all.length > maxMessages
        ? all.sublist(all.length - maxMessages)
        : all;
    _pages
      ..remove(conversationId)
      ..[conversationId] = StarSphereMessagePage(
        items,
        nextBefore: items.length < all.length
            ? items.first.seq
            : page.nextBefore,
      );
    while (_pages.length > maxConversations) {
      _pages.remove(_pages.keys.first);
    }
    _schedule();
  }

  StarSphereMessage? _notStoredYet(
    String conversationId,
    List<StarSphereMessage> fetched,
  ) {
    final last = _pages[conversationId]?.items.lastOrNull;
    final at = last?.createdAt;
    if (last == null || last.seq != null || at == null) return null;
    if (fetched.any((m) => m.id == last.id)) return null;
    final newest = fetched.lastOrNull?.createdAt;
    return newest == null || at.isAfter(newest) ? last : null;
  }

  /// The user has [message], a finished reply, on screen: it is the last
  /// line of its conversation until the server's page says otherwise.
  /// True when what the chats list shows changed.
  bool noteShown(String conversationId, StarSphereMessage message) {
    final at = message.createdAt;
    if (at == null) return false;
    final changed = markSeen(conversationId, message.id, at);
    final page = _pages[conversationId];
    final items = page?.items ?? const <StarSphereMessage>[];
    final newest = items.lastOrNull?.createdAt;
    if (message.text.trim().isEmpty ||
        items.any((m) => m.id == message.id) ||
        (newest != null && at.isBefore(newest))) {
      return changed;
    }
    put(
      conversationId,
      StarSphereMessagePage([...items, message], nextBefore: page?.nextBefore),
    );
    return true;
  }

  /// Forgets one conversation (deleted).
  void remove(String conversationId) {
    final page = _pages.remove(conversationId);
    final mark = _read.remove(conversationId);
    if (page != null || mark != null) _schedule();
  }

  // --------------------------------------------------------------- unread

  static const _readKey = '_read';
  static const _maxMarks = 200;

  /// A message's own time and the conversation's `last_message_at` may
  /// differ by this much.
  static const _storeLag = Duration(seconds: 2);
  final Map<String, _ReadMark> _read = {};

  /// Assistant messages of [conversationId] the user has not seen on this
  /// device, as last counted. Device-only: reading on another device does
  /// not change it.
  ///
  /// With [delivered] (the platform's own count of unread delivered
  /// messages, on all devices) those are taken from it, and only ordinary
  /// replies are counted here.
  int unreadOf(String conversationId, {int? delivered}) {
    final mark = _read[conversationId];
    if (delivered == null) return mark?.unread ?? 0;
    return (mark == null ? 0 : mark.unread - mark.delivered) + delivered;
  }

  /// The user has [messageId] (of time [at]) of [conversationId] on screen,
  /// and so everything before it. True when the count changed.
  bool markSeen(String conversationId, String messageId, DateTime at) {
    final mark = _read[conversationId];
    if (mark != null &&
        (mark.lastId == messageId && mark.unread == 0 ||
            at.isBefore(mark.at))) {
      return false;
    }
    _mark(
      conversationId,
      _ReadMark(at: at, lastId: messageId, activity: mark?.activity),
    );
    return (mark?.unread ?? 0) > 0;
  }

  /// The user waits for a reply in [conversationId]: what comes after their
  /// message is unread until seen, whatever its time says (the server dates
  /// a reply by its start, which may be minutes before it is stored).
  void markWaiting(String conversationId) {
    final mark = _read[conversationId];
    if (mark?.lastId != null) return; // counted after that message
    _mark(
      conversationId,
      _ReadMark(
        at: DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        activity: mark?.activity,
        unread: mark?.unread ?? 0,
        delivered: mark?.delivered ?? 0,
      ),
    );
  }

  /// Whether something was added to [conversationId] since it was last
  /// counted: its messages must be read to count again. A conversation
  /// seen for the first time counts as read up to [activity] (its server
  /// `last_message_at`), so a new device does not mark everything unread.
  bool needsCount(String conversationId, DateTime activity) {
    final mark = _read[conversationId];
    if (mark == null) {
      _mark(conversationId, _ReadMark(at: activity, activity: activity));
      return false;
    }
    return mark.activity == null || activity.isAfter(mark.activity!);
  }

  /// Counts [conversationId] from its cached page, read when the server's
  /// last activity was [activity] (default: its newest message). A page
  /// that does not hold that activity yet is read again next time.
  void count(String conversationId, {DateTime? activity}) {
    final items = _pages[conversationId]?.items;
    if (items == null || items.isEmpty) return;
    final last = items.last.createdAt;
    final newest =
        activity != null &&
            last != null &&
            activity.difference(last) > _storeLag
        ? last
        : activity ?? last;
    final mark = _read[conversationId];
    if (mark == null) {
      if (newest != null) {
        _mark(conversationId, _ReadMark(at: newest, activity: newest));
      }
      return;
    }
    // After the last message seen, by its place in the page (event and
    // history times of one message may differ), else by time. What comes
    // before the user's own last message was read when they wrote it.
    final seen = mark.lastId == null
        ? -1
        : items.lastIndexWhere((m) => m.id == mark.lastId);
    final own = items.lastIndexWhere((m) => m.fromUser);
    var unread = 0;
    var delivered = 0;
    for (final (i, m) in items.indexed) {
      if (i <= seen || i <= own || m.fromUser || m.text.trim().isEmpty) {
        continue;
      }
      if (seen < 0 && !(m.createdAt?.isAfter(mark.at) ?? false)) continue;
      unread++;
      if (m.delivery != null) delivered++;
    }
    _mark(
      conversationId,
      _ReadMark(
        at: mark.at,
        lastId: mark.lastId,
        activity: newest ?? mark.activity,
        unread: unread,
        delivered: delivered,
      ),
    );
  }

  void _mark(String conversationId, _ReadMark mark) {
    _read
      ..remove(conversationId)
      ..[conversationId] = mark;
    while (_read.length > _maxMarks) {
      _read.remove(_read.keys.first);
    }
    _schedule();
  }

  /// The last message with text of [conversationId] (the chats list's
  /// last line), or null.
  ({bool fromUser, String text, DateTime? at})? lastMessage(
    String conversationId,
  ) {
    final items = _pages[conversationId]?.items;
    if (items == null) return null;
    for (final m in items.reversed) {
      final text = m.text.trim();
      if (text.isNotEmpty) {
        return (fromUser: m.fromUser, text: text, at: m.createdAt);
      }
    }
    return null;
  }

  /// Sign-out: empties memory and deletes the file.
  Future<void> clear() async {
    _write?.cancel();
    _pages.clear();
    _read.clear();
    final f = _file;
    try {
      if (f != null && f.existsSync()) await f.delete();
    } on Object {
      // Best effort.
    }
  }

  void _schedule() {
    if (_file == null) return;
    _write?.cancel();
    _write = Timer(const Duration(milliseconds: 400), () => unawaited(flush()));
  }

  /// Writes the file now (tests; normally debounced).
  @visibleForTesting
  Future<void> flush() async {
    final f = _file;
    if (f == null) return;
    try {
      await f.parent.create(recursive: true);
      await f.writeAsString(
        jsonEncode({
          if (_read.isNotEmpty)
            _readKey: {
              for (final MapEntry(:key, :value) in _read.entries)
                key: value.toJson(),
            },
          for (final MapEntry(:key, :value) in _pages.entries)
            key: {
              'items': [for (final m in value.items) m.toJson()],
              'next_before': ?value.nextBefore,
            },
        }),
      );
    } on Object {
      // The cache is a convenience: a failed write changes nothing else.
    }
  }
}

/// Up to where one conversation was read on this device.
@immutable
final class _ReadMark {
  const _ReadMark({
    required this.at,
    this.lastId,
    this.activity,
    this.unread = 0,
    this.delivered = 0,
  });

  /// Time of the last message seen.
  final DateTime at;

  /// Its id (null: only the time is known).
  final String? lastId;

  /// The conversation's newest activity already counted.
  final DateTime? activity;
  final int unread;

  /// How many of [unread] are delivered messages.
  final int delivered;

  static _ReadMark? tryParse(Object? j) {
    if (j is! Map) return null;
    final at = DateTime.tryParse('${j['at']}');
    if (at == null) return null;
    return _ReadMark(
      at: at,
      lastId: j['id'] is String ? j['id']! as String : null,
      activity: DateTime.tryParse('${j['activity']}'),
      unread: j['unread'] is int ? j['unread']! as int : 0,
      delivered: j['delivered'] is int ? j['delivered']! as int : 0,
    );
  }

  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'id': ?lastId,
    'activity': ?activity?.toUtc().toIso8601String(),
    if (unread > 0) 'unread': unread,
    if (delivered > 0) 'delivered': delivered,
  };
}
