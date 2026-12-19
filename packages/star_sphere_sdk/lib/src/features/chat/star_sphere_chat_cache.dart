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

  /// Remembers the newest page of [conversationId] (as fetched).
  void put(String conversationId, StarSphereMessagePage page) {
    final items = page.items.length > maxMessages
        ? page.items.sublist(page.items.length - maxMessages)
        : page.items;
    _pages
      ..remove(conversationId)
      ..[conversationId] = StarSphereMessagePage(
        items,
        nextBefore: items.length < page.items.length
            ? items.first.seq
            : page.nextBefore,
      );
    while (_pages.length > maxConversations) {
      _pages.remove(_pages.keys.first);
    }
    _schedule();
  }

  /// Forgets one conversation (deleted).
  void remove(String conversationId) {
    if (_pages.remove(conversationId) != null) _schedule();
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
