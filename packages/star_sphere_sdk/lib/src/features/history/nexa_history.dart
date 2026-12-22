import 'dart:convert';
import 'dart:io';

import 'package:clock/clock.dart';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/conversation/star_sphere_conversation_guard.dart';

// =================================================================== models

enum NexaHistoryKind { chat, voice, mixed }

/// What a conversation was about, when the server says so (`topic`):
/// the list shows its icon and filters by it. Unknown values are ignored.
enum NexaHistoryTopic {
  order,
  booking,
  call,
  search;

  static NexaHistoryTopic? parse(Object? v) =>
      values.where((t) => t.name == v).firstOrNull;
}

/// The tone of a [NexaHistoryStatus] pill.
enum NexaHistoryStatusTone { neutral, ok, info, warn, error }

/// The live state of what a conversation is about (an order on its way, a
/// confirmed booking), when the server sends one: a label already in the
/// user's language and a tone.
@immutable
final class NexaHistoryStatus {
  const NexaHistoryStatus({
    required this.label,
    this.tone = NexaHistoryStatusTone.neutral,
  });

  static NexaHistoryStatus? fromJson(Object? j) {
    if (j is! Map) return null;
    final label = j['label'];
    if (label is! String || label.trim().isEmpty) return null;
    return NexaHistoryStatus(
      label: label,
      tone:
          NexaHistoryStatusTone.values
              .where((t) => t.name == j['tone'])
              .firstOrNull ??
          NexaHistoryStatusTone.neutral,
    );
  }

  final String label;
  final NexaHistoryStatusTone tone;

  Map<String, Object?> toJson() => {'label': label, 'tone': tone.name};
}

/// The last line of a conversation as the server reports it
/// (`last_message`): its text and who said it.
@immutable
final class NexaHistoryPreview {
  const NexaHistoryPreview({required this.fromUser, required this.text});

  /// Accepts `{"text", "user": bool}` and `{"text", "role": "user"}`.
  static NexaHistoryPreview? fromJson(Object? j) {
    if (j is! Map) return null;
    final text = j['text'];
    if (text is! String || text.trim().isEmpty) return null;
    return NexaHistoryPreview(
      fromUser: j['user'] == true || j['role'] == 'user',
      text: text,
    );
  }

  final bool fromUser;
  final String text;

  Map<String, Object?> toJson() => {'user': fromUser, 'text': text};
}

@immutable
final class NexaHistoryMessage {
  const NexaHistoryMessage({
    required this.fromUser,
    required this.text,
    required this.at,
  });

  factory NexaHistoryMessage.fromJson(Map<String, Object?> j) =>
      NexaHistoryMessage(
        fromUser: j['user'] == true,
        text: '${j['text']}',
        at: DateTime.parse('${j['at']}'),
      );

  final bool fromUser;
  final String text;
  final DateTime at;

  Map<String, Object?> toJson() => {
    'user': fromUser,
    'text': text,
    'at': at.toUtc().toIso8601String(),
  };
}

/// One conversation. From the server when it offers history; otherwise
/// from the **local UI cache** ([fromCache]), which is never the permanent
/// record.
@immutable
final class NexaHistoryEntry {
  const NexaHistoryEntry({
    required this.id,
    required this.kind,
    required this.sessionId,
    required this.startedAt,
    required this.updatedAt,
    this.title,
    this.messages = const [],
    this.messageCount,
    this.fromCache = true,
    this.topic,
    this.status,
    this.unreadCount,
    this.lastMessage,
  });

  factory NexaHistoryEntry.fromJson(Map<String, Object?> j) => NexaHistoryEntry(
    id: '${j['id']}',
    kind: NexaHistoryKind.values.firstWhere(
      (k) => k.name == j['kind'],
      orElse: () => NexaHistoryKind.chat,
    ),
    sessionId: '${j['session_id']}',
    startedAt: DateTime.parse('${j['started_at']}'),
    updatedAt: DateTime.parse('${j['updated_at']}'),
    title: j['title'] as String?,
    messageCount: j['message_count'] as int?,
    topic: NexaHistoryTopic.parse(j['topic']),
    status: NexaHistoryStatus.fromJson(j['status']),
    unreadCount: j['unread_count'] is int ? j['unread_count']! as int : null,
    lastMessage: NexaHistoryPreview.fromJson(j['last_message']),
    messages: [
      for (final m in (j['messages'] as List?) ?? const [])
        NexaHistoryMessage.fromJson((m as Map).cast<String, Object?>()),
    ],
  );

  final String id;
  final NexaHistoryKind kind;

  /// The server conversation (`conv_…`). Only a device-only history (no
  /// server) keys rows by chat session `ses_…` or voice session `vs_…`.
  final String sessionId;

  /// The conversation this row belongs to (the preferred name of
  /// [sessionId], which stays for compatibility).
  String get conversationId => sessionId;
  final DateTime startedAt;
  final DateTime updatedAt;
  final String? title;

  /// Cached messages for fast rendering (bounded; may be partial).
  final List<NexaHistoryMessage> messages;

  /// Server-reported count when known.
  final int? messageCount;
  final bool fromCache;

  /// What the conversation is about, when the server says so.
  final NexaHistoryTopic? topic;

  /// The live state of its order or booking, when the server sends one.
  final NexaHistoryStatus? status;

  /// Messages the user has not seen, when the server counts them.
  final int? unreadCount;

  /// The last line, when the server sends it.
  final NexaHistoryPreview? lastMessage;

  String? get displayTitle =>
      title ?? messages.where((m) => m.fromUser).firstOrNull?.text;

  int get count => messageCount ?? messages.length;

  NexaHistoryEntry copyWith({
    String? title,
    List<NexaHistoryMessage>? messages,
    DateTime? updatedAt,
    bool? fromCache,
    int? unreadCount,
  }) => NexaHistoryEntry(
    id: id,
    kind: kind,
    sessionId: sessionId,
    startedAt: startedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    title: title ?? this.title,
    messages: messages ?? this.messages,
    messageCount: messageCount,
    fromCache: fromCache ?? this.fromCache,
    topic: topic,
    status: status,
    unreadCount: unreadCount ?? this.unreadCount,
    lastMessage: lastMessage,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'kind': kind.name,
    'session_id': sessionId,
    'started_at': startedAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'title': ?title,
    'message_count': ?messageCount,
    'topic': ?topic?.name,
    'status': ?status?.toJson(),
    'unread_count': ?unreadCount,
    'last_message': ?lastMessage?.toJson(),
    'messages': [for (final m in messages) m.toJson()],
  };
}

// ================================================================ the cache

/// Bounded local UI cache store (host-provided, app-private).
abstract interface class NexaHistoryStore {
  Future<List<NexaHistoryEntry>> load();
  Future<void> save(List<NexaHistoryEntry> entries);
}

final class InMemoryHistoryStore implements NexaHistoryStore {
  List<NexaHistoryEntry> _entries = const [];

  @override
  Future<List<NexaHistoryEntry>> load() async => _entries;

  @override
  Future<void> save(List<NexaHistoryEntry> entries) async =>
      _entries = List.of(entries);
}

final class JsonFileHistoryStore implements NexaHistoryStore {
  JsonFileHistoryStore(this.file);

  /// One cache file per account inside [directory]:
  /// `history_<first 8 hex of sha256(accountKey)>.json`, so the account key
  /// (an id or e-mail) is not readable from the file name and two accounts
  /// on one device never share a cache.
  factory JsonFileHistoryStore.forAccount(
    Directory directory,
    String accountKey,
  ) {
    final h = sha256
        .convert(utf8.encode(accountKey))
        .toString()
        .substring(0, 8);
    return JsonFileHistoryStore(File('${directory.path}/history_$h.json'));
  }

  final File file;

  @override
  Future<List<NexaHistoryEntry>> load() async {
    if (!file.existsSync()) return const [];
    try {
      final list = jsonDecode(await file.readAsString()) as List;
      return [
        for (final e in list)
          NexaHistoryEntry.fromJson((e as Map).cast<String, Object?>()),
      ];
    } on Object {
      return const []; // unreadable cache: start empty
    }
  }

  @override
  Future<void> save(List<NexaHistoryEntry> entries) async {
    if (entries.isEmpty) {
      if (file.existsSync()) await file.delete();
      return;
    }
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode([for (final e in entries) e.toJson()]));
  }
}

// ============================================================ server adapter

/// Deletion scopes (design "Data & privacy").
enum NexaDeletionScope {
  conversation,

  /// Every conversation in the history, chat and voice.
  allConversations,
  allChats,
  allVoice,
  assets,
  localCache,
  everything,
}

/// Server state of a deletion. Only [completed] means the server confirmed.
enum NexaDeletionState { requested, running, completed, partial, failed }

@immutable
final class NexaDeletionReceipt {
  const NexaDeletionReceipt({
    required this.state,
    this.requestId,
    this.failedItems = 0,
    this.retryable = false,
  });

  final NexaDeletionState state;

  /// Server request id to track completion (e.g. `del_2043`).
  final String? requestId;
  final int failedItems;
  final bool retryable;
}

/// A page of server history.
@immutable
final class NexaHistoryPage {
  const NexaHistoryPage(this.items, {this.nextCursor});
  final List<NexaHistoryEntry> items;
  final String? nextCursor;
}

/// Thrown by [UnavailableConversationsApi]: the server has no such API.
final class NexaFeatureUnavailable implements Exception {
  const NexaFeatureUnavailable(this.feature);
  final String feature;
  @override
  String toString() => 'NexaFeatureUnavailable($feature)';
}

/// AWS conversation/history API (proposed contract:
/// `docs/contracts/nexa-client-tools.proposed.md` §6–7). Implemented by a
/// gateway adapter once the endpoints exist; [UnavailableConversationsApi]
/// until then.
abstract interface class NexaConversationsApi {
  bool get canList;
  bool get canOpen;
  bool get canResume;
  bool get canRename;
  bool supportsDeletion(NexaDeletionScope scope);

  /// Newest first; [cursor] from the previous page.
  Future<NexaHistoryPage> list({String? cursor, int limit = 20});
  Future<List<NexaHistoryMessage>> open(String conversationId);
  Future<void> rename(String conversationId, String title);

  /// [conversationId] only for [NexaDeletionScope.conversation].
  Future<NexaDeletionReceipt> delete(
    NexaDeletionScope scope, {
    String? conversationId,
  });
  Future<NexaDeletionReceipt> deletionStatus(String requestId);
}

/// Today's backend: no history or deletion API. Says so; never pretends.
final class UnavailableConversationsApi implements NexaConversationsApi {
  const UnavailableConversationsApi();
  @override
  bool get canList => false;
  @override
  bool get canOpen => false;
  @override
  bool get canResume => false;
  @override
  bool get canRename => false;
  @override
  bool supportsDeletion(NexaDeletionScope scope) => false;
  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) =>
      Future.error(const NexaFeatureUnavailable('history.list'));
  @override
  Future<List<NexaHistoryMessage>> open(String conversationId) =>
      Future.error(const NexaFeatureUnavailable('history.open'));
  @override
  Future<void> rename(String conversationId, String title) =>
      Future.error(const NexaFeatureUnavailable('history.rename'));
  @override
  Future<NexaDeletionReceipt> delete(
    NexaDeletionScope scope, {
    String? conversationId,
  }) => Future.error(const NexaFeatureUnavailable('deletion'));
  @override
  Future<NexaDeletionReceipt> deletionStatus(String requestId) =>
      Future.error(const NexaFeatureUnavailable('deletion.status'));
}

// ================================================================== options

@immutable
final class NexaHistoryOptions {
  const NexaHistoryOptions({
    required this.cache,
    this.server = const UnavailableConversationsApi(),
    this.maxCachedConversations = 50,
    this.maxCachedMessages = 100,
    this.pageSize = 20,
    this.retentionNotice,
    this.onClearHostData,
  });

  /// Bounded local UI cache (never the permanent history).
  final NexaHistoryStore cache;
  final NexaConversationsApi server;
  final int maxCachedConversations;
  final int maxCachedMessages;
  final int pageSize;

  /// Retention text from the app/operator (e.g. "kept for 30 days").
  final String? retentionNotice;

  /// Clears the host's own local data (e.g. diagnostics); returns how many
  /// items were removed.
  final Future<int> Function()? onClearHostData;
}

/// Outcome of one deletion scope: what happened on the device and what the
/// server acknowledged (no server part when the server has no API for it).
@immutable
final class NexaDeletionOutcome {
  const NexaDeletionOutcome({
    required this.scope,
    this.localRemoved = 0,
    this.server,
    this.serverError,
    this.serverAvailable = false,
    this.blocked,
  });

  /// Not null: the deletion was refused and **nothing was deleted**, on
  /// the device or on the server (a live call owns a conversation in the
  /// scope). See [NexaHistoryController.deletionBlock].
  final StarSphereConversationBlock? blocked;

  final NexaDeletionScope scope;
  final int localRemoved;
  final bool serverAvailable;
  final NexaDeletionReceipt? server;
  final Object? serverError;

  bool get serverConfirmed => server?.state == NexaDeletionState.completed;
}

// =============================================================== controller

/// History list (server pages when available, else the local UI cache),
/// conversation open, rename and the deletion scopes.
final class NexaHistoryController extends ChangeNotifier {
  NexaHistoryController(this.options);

  final NexaHistoryOptions options;
  NexaConversationsApi get server => options.server;

  final List<NexaHistoryEntry> _cache = [];
  final List<NexaHistoryEntry> _serverItems = [];
  String? _cursor;
  bool _cacheLoaded = false;
  bool _loading = false;
  bool _hasMore = false;
  Object? _error;

  /// The server list being shown: a new one starts with [refresh],
  /// [clearLocal] and [dispose]. A page asked for an older list is dropped.
  int _listGeneration = 0;

  /// The page request in flight (never fails).
  Future<void>? _pageLoad;

  /// The signed-in period: ends with [clearLocal] and [dispose]. Work that
  /// awaited across the end must not keep or write what it fetched.
  int _epoch = 0;
  bool _disposed = false;

  @override
  void dispose() {
    _disposed = true;
    _epoch++;
    _listGeneration++;
    super.dispose();
  }

  /// Called after the local part of a deletion (also a conversation the
  /// server no longer knows) with the scope and the conversations removed,
  /// so other on-device data of those conversations goes too (e.g. the
  /// interaction snapshots). Set by the client.
  Future<void> Function(NexaDeletionScope scope, Set<String> conversationIds)?
  onLocalDeletion;

  Future<void> _afterLocalDeletion(
    NexaDeletionScope scope,
    Set<String> ids,
  ) async {
    try {
      await onLocalDeletion?.call(scope, ids);
    } on Object {
      // Best effort: the history part already happened.
    }
  }

  /// Decides whether a deletion may run now (null: yes). Set by the
  /// client: while a voice call is live, its own conversation and every
  /// scope that includes it are refused. [conversationId] is given for
  /// [NexaDeletionScope.conversation] only.
  StarSphereConversationBlock? Function(
    NexaDeletionScope scope,
    String? conversationId,
  )?
  deletionGuard;

  /// Why [scope] (for [NexaDeletionScope.conversation]: of [conversation])
  /// cannot be deleted now, or null when it can. [delete] and
  /// [retryServer] refuse the same cases: they change nothing and return
  /// an outcome with [NexaDeletionOutcome.blocked]. Ask first to tell the
  /// user why instead of offering the deletion.
  StarSphereConversationBlock? deletionBlock(
    NexaDeletionScope scope, {
    NexaHistoryEntry? conversation,
  }) => deletionGuard?.call(
    scope,
    scope == NexaDeletionScope.conversation ? conversation?.sessionId : null,
  );

  bool get loading => _loading;
  bool get hasMore => _hasMore;
  Object? get error => _error;

  /// Whether the list shows server history (true) or the device cache.
  bool get serverBacked => server.canList;

  /// Newest first.
  List<NexaHistoryEntry> get entries {
    final source = serverBacked ? _serverItems : _cache;
    return List.unmodifiable(
      <NexaHistoryEntry>[for (final e in source) _withLocalUnread(e)]
        ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt)),
    );
  }

  /// Unread messages counted on this device, used for a row the server sends
  /// no `unread_count` for (set by `StarSphereClient`).
  int Function(String conversationId)? localUnread;

  /// The newest server rows arrived (set by `StarSphereClient`).
  void Function(List<NexaHistoryEntry> rows)? onServerRows;

  NexaHistoryEntry _withLocalUnread(NexaHistoryEntry e) {
    if (e.unreadCount != null) return e;
    final n = localUnread?.call(e.conversationId) ?? 0;
    return n > 0 ? e.copyWith(unreadCount: n) : e;
  }

  /// A row's last line or unread count changed on this device.
  void noteRowsChanged() {
    if (!_disposed) notifyListeners();
  }

  /// Brings a list that is already loaded up to date in place: the newest
  /// server rows replace the old ones and nothing on screen is cleared
  /// (the app came back, a push arrived). Fails quietly: the rows stay.
  Future<void> sync() async {
    if (!serverBacked || _serverItems.isEmpty) return;
    await _pageLoad;
    final generation = _listGeneration;
    final askedAt = clock.now();
    final NexaHistoryPage page;
    try {
      page = await server.list(limit: options.pageSize);
    } on Object {
      return;
    }
    if (generation != _listGeneration || _loading) return;
    final ids = {for (final e in page.items) e.conversationId};
    final oldest = page.items.isEmpty ? null : page.items.last.updatedAt;
    // Rows of later pages stay; a row the newest page should hold and does
    // not is gone on the server.
    final later = page.nextCursor == null || oldest == null
        ? const <NexaHistoryEntry>[]
        : [
            for (final e in _serverItems)
              if (!ids.contains(e.conversationId) &&
                  e.updatedAt.isBefore(oldest))
                e,
          ];
    _serverItems
      ..clear()
      ..addAll(page.items.map((e) => e.copyWith(fromCache: false)))
      ..addAll(later);
    if (later.isEmpty) {
      _cursor = page.nextCursor;
      _hasMore = page.nextCursor != null;
    }
    for (final e in page.items) {
      _upsertCache(e.copyWith(fromCache: true), keepMessages: true);
    }
    _pruneGoneFromServer(askedAt);
    notifyListeners();
    onServerRows?.call(page.items);
    try {
      await _persist();
    } on Object {
      // The cache is a convenience; the next write tries again.
    }
  }

  List<NexaHistoryEntry> get cachedEntries => List.unmodifiable(_cache);

  Future<void> _loadCache() async {
    if (_cacheLoaded) return;
    final epoch = _epoch;
    final loaded = await options.cache.load();
    // Signed out (or loaded by another caller) during the read.
    if (epoch != _epoch || _cacheLoaded) return;
    _cache
      ..clear()
      ..addAll(loaded);
    _cacheLoaded = true;
    // The server owns history: rows keyed by chat or voice sessions (old
    // client versions) can never match a server row. They are cache only.
    if (serverBacked) {
      final before = _cache.length;
      _cache.removeWhere(
        (e) => e.sessionId.startsWith('vs_') || e.sessionId.startsWith('ses_'),
      );
      if (_cache.length != before) await _persist();
    }
  }

  /// Sign-out: forgets every local trace of the history (the device cache
  /// in memory and in [NexaHistoryOptions.cache], and the server pages
  /// loaded). The server keeps the history. Returns the cached entries
  /// removed.
  Future<int> clearLocal() async {
    final removed = _cache.length;
    _epoch++;
    _listGeneration++;
    _cache.clear();
    _serverItems.clear();
    _cursor = null;
    _hasMore = false;
    _error = null;
    _cacheLoaded = true;
    notifyListeners();
    await _write(const []);
    return removed;
  }

  /// First page (server) or the cache.
  Future<void> refresh() async {
    final epoch = _epoch;
    await _loadCache();
    if (epoch != _epoch) return;
    _listGeneration++;
    _serverItems.clear();
    _cursor = null;
    _hasMore = serverBacked;
    notifyListeners();
    if (!serverBacked) return;
    // A page asked for before this refresh is dropped when it arrives; the
    // first page is asked for after it.
    await _pageLoad;
    if (epoch != _epoch) return;
    await loadMore();
  }

  /// Next server page.
  Future<void> loadMore() {
    if (!serverBacked || _loading || !_hasMore) return Future.value();
    return _pageLoad = _loadPage();
  }

  Future<void> _loadPage() async {
    final generation = _listGeneration;
    _loading = true;
    _error = null;
    notifyListeners();
    try {
      final askedAt = clock.now();
      final page = await server.list(cursor: _cursor, limit: options.pageSize);
      if (generation != _listGeneration) return;
      _serverItems.addAll(page.items.map((e) => e.copyWith(fromCache: false)));
      _cursor = page.nextCursor;
      _hasMore = page.nextCursor != null;
      // Keep summaries in the cache for fast/offline rendering.
      for (final e in page.items) {
        _upsertCache(e.copyWith(fromCache: true), keepMessages: true);
      }
      _pruneGoneFromServer(askedAt);
      onServerRows?.call(page.items);
      await _persist();
    } on Object catch (e) {
      if (generation == _listGeneration) _error = e;
    } finally {
      _loading = false;
      _pageLoad = null;
      if (!_disposed) notifyListeners();
    }
  }

  /// Messages of [entry]: from the server when available (refreshing the
  /// cache), else the cached copy.
  Future<List<NexaHistoryMessage>> open(NexaHistoryEntry entry) async {
    if (!server.canOpen) return entry.messages;
    final epoch = _epoch;
    final messages = await server.open(entry.sessionId);
    if (epoch != _epoch) return messages;
    _upsertCache(entry.copyWith(messages: messages, fromCache: true));
    await _persist();
    return messages;
  }

  /// Server rename (the cache follows after the server accepted it).
  Future<void> rename(NexaHistoryEntry entry, String title) async {
    final t = title.trim();
    if (!server.canRename || t.isEmpty) return;
    final epoch = _epoch;
    await server.rename(entry.sessionId, t);
    if (epoch != _epoch) return;
    _replaceEverywhere(entry.id, (e) => e.copyWith(title: t));
    await _persist();
  }

  // ------------------------------------------------- recording (cache only)

  /// Caches the visible chat conversation for fast rendering. The server
  /// already has it: only the new input was sent (`POST …/messages`).
  ///
  /// Rows are keyed by the server [conversationId]; the chat session id
  /// only keys a device-only history (no server conversation).
  Future<void> recordChat(
    ConversationState conversation, {
    String? conversationId,
  }) async {
    final sid = conversationId ?? conversation.sessionId?.value;
    if (sid == null) return;
    final messages = [
      for (final m in conversation.messages)
        if (m.text.trim().isNotEmpty &&
            (m.role == MessageRole.user || m.status == MessageStatus.completed))
          NexaHistoryMessage(
            fromUser: m.role == MessageRole.user,
            text: m.text,
            at: m.createdAt,
          ),
    ];
    if (messages.isEmpty) return;
    await _record(NexaHistoryKind.chat, sid, messages);
  }

  /// Caches a voice call (final transcript lines when kept). Nothing when
  /// the server owns history (it records the call in the conversation).
  /// Device-only: under [conversationId] when known, else the voice session.
  Future<void> recordVoice(
    String voiceSessionId,
    List<VoiceTranscriptEntry> transcript, {
    String? conversationId,
  }) async {
    if (serverBacked) return;
    final lines = [
      for (final t in transcript)
        if (t.isFinal && t.text.trim().isNotEmpty)
          NexaHistoryMessage(
            fromUser: t.speaker == VoiceSpeaker.user,
            text: t.text,
            at: t.at,
          ),
    ];
    final key = conversationId ?? voiceSessionId;
    final epoch = _epoch;
    await _loadCache();
    if (epoch != _epoch) return;
    final existing = _cache.where((e) => e.sessionId == key).firstOrNull;
    final merged = existing == null
        ? lines
        : [
            ...existing.messages,
            for (final l in lines)
              if (!existing.messages.any(
                (m) =>
                    m.fromUser == l.fromUser &&
                    m.text == l.text &&
                    m.at == l.at,
              ))
                l,
          ];
    await _record(NexaHistoryKind.voice, key, merged);
  }

  Future<void> _record(
    NexaHistoryKind kind,
    String sessionId,
    List<NexaHistoryMessage> messages,
  ) async {
    final epoch = _epoch;
    await _loadCache();
    if (epoch != _epoch) return;
    final now = DateTime.now().toUtc();
    final existing = _cache.where((e) => e.sessionId == sessionId).firstOrNull;
    // Nothing new to keep (e.g. a reply still being streamed): no write,
    // unless the last write failed (the store is behind the memory copy).
    if (!_unsaved &&
        existing != null &&
        _sameCached(existing.messages, messages)) {
      return;
    }
    _upsertCache(
      existing?.copyWith(messages: messages, updatedAt: now) ??
          NexaHistoryEntry(
            id: 'h_${now.microsecondsSinceEpoch}',
            kind: kind,
            sessionId: sessionId,
            startedAt: messages.firstOrNull?.at ?? now,
            updatedAt: now,
            messages: messages,
          ),
    );
    await _persist();
    if (epoch == _epoch) notifyListeners();
  }

  /// Drops cached rows the server no longer has (data reset, retention
  /// purge, deleted on another device), so the app never reopens them. With
  /// more pages to come only rows at least as new as the oldest row loaded
  /// are judged: older ones may simply be on a later page.
  void _pruneGoneFromServer(DateTime askedAt) {
    if (_serverItems.isEmpty && _hasMore) return;
    final onServer = {for (final e in _serverItems) e.conversationId};
    final oldest = _serverItems.isEmpty
        ? null
        : _serverItems
              .map((e) => e.updatedAt)
              .reduce((a, b) => a.isBefore(b) ? a : b);
    _cache.removeWhere(
      (e) =>
          !onServer.contains(e.conversationId) &&
          // Touched after the list was asked for: too new to judge.
          e.updatedAt.isBefore(askedAt) &&
          (!_hasMore || (oldest != null && !e.updatedAt.isBefore(oldest))),
    );
  }

  /// Forgets a conversation the server no longer knows (stale-id recovery):
  /// its cached row goes, nothing is sent to the server.
  Future<void> forgetConversation(String conversationId) async {
    final epoch = _epoch;
    await _loadCache();
    if (epoch != _epoch) return;
    final before = _cache.length + _serverItems.length;
    _cache.removeWhere((e) => e.conversationId == conversationId);
    _serverItems.removeWhere((e) => e.conversationId == conversationId);
    await _afterLocalDeletion(NexaDeletionScope.conversation, {conversationId});
    if (epoch != _epoch) return;
    if (_cache.length + _serverItems.length == before) return;
    await _persist();
    if (epoch == _epoch) notifyListeners();
  }

  void _upsertCache(NexaHistoryEntry e, {bool keepMessages = false}) {
    final i = _cache.indexWhere((c) => c.sessionId == e.sessionId);
    if (i < 0) {
      _cache.add(e);
    } else {
      _cache[i] = keepMessages && e.messages.isEmpty
          ? e.copyWith(messages: _cache[i].messages)
          : e;
    }
  }

  void _replaceEverywhere(
    String id,
    NexaHistoryEntry Function(NexaHistoryEntry) f,
  ) {
    for (final list in [_cache, _serverItems]) {
      final i = list.indexWhere((e) => e.id == id);
      if (i >= 0) list[i] = f(list[i]);
    }
    notifyListeners();
  }

  Future<void> _persist() async {
    // Bounded: newest conversations, newest messages.
    _cache.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (_cache.length > options.maxCachedConversations) {
      _cache.removeRange(options.maxCachedConversations, _cache.length);
    }
    for (var i = 0; i < _cache.length; i++) {
      final m = _cache[i].messages;
      if (m.length > options.maxCachedMessages) {
        _cache[i] = _cache[i].copyWith(
          messages: m.sublist(m.length - options.maxCachedMessages),
        );
      }
    }
    await _write(List.of(_cache));
  }

  /// Whether [recorded] would be cached as [cached] (the cache keeps the
  /// newest [NexaHistoryOptions.maxCachedMessages] of a conversation).
  bool _sameCached(
    List<NexaHistoryMessage> cached,
    List<NexaHistoryMessage> recorded,
  ) {
    List<NexaHistoryMessage> tail(List<NexaHistoryMessage> m) =>
        m.length > options.maxCachedMessages
        ? m.sublist(m.length - options.maxCachedMessages)
        : m;
    final a = tail(cached);
    final b = tail(recorded);
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i].fromUser != b[i].fromUser ||
          a[i].text != b[i].text ||
          !a[i].at.isAtSameMomentAs(b[i].at)) {
        return false;
      }
    }
    return true;
  }

  /// The last write to the store failed: the memory copy is ahead of the
  /// store, so "unchanged" is no reason to skip the next write.
  bool _unsaved = false;

  /// The last write asked for (never fails: a failure stays with its
  /// caller).
  Future<void> _writes = Future.value();

  /// Saves [entries] after every write asked for before it, so two never
  /// overlap on the store. Skipped when the user signed out while it
  /// waited (never the empty write of the sign-out itself).
  Future<void> _write(List<NexaHistoryEntry> entries) {
    final epoch = _epoch;
    final write = _writes.then((_) async {
      if (epoch != _epoch && entries.isNotEmpty) return;
      try {
        await options.cache.save(entries);
        _unsaved = false;
      } on Object {
        _unsaved = true;
        rethrow;
      }
    });
    _writes = write.then((_) {}, onError: (Object _) {});
    return write;
  }

  // ------------------------------------------------------------- deletion

  /// Runs one deletion scope: the local part first (always), then the
  /// server part when the server supports it. Never reports server deletion
  /// the server did not acknowledge.
  ///
  /// Refused while [deletionBlock] says so (a live call owns a
  /// conversation in the scope): nothing is deleted anywhere and the
  /// outcome carries [NexaDeletionOutcome.blocked].
  Future<NexaDeletionOutcome> delete(
    NexaDeletionScope scope, {
    NexaHistoryEntry? conversation,
    Future<int> Function()? deleteLocalMedia,
  }) async {
    if (deletionBlock(scope, conversation: conversation) case final block?) {
      return NexaDeletionOutcome(scope: scope, blocked: block);
    }
    await _loadCache();
    var local = 0;
    final removed = <String>{};
    void removeWhere(bool Function(NexaHistoryEntry) test) {
      final before = _cache.length;
      removed.addAll([
        for (final e in [..._cache, ..._serverItems])
          if (test(e)) e.conversationId,
      ]);
      _cache.removeWhere(test);
      _serverItems.removeWhere(test);
      local += before - _cache.length;
    }

    switch (scope) {
      case NexaDeletionScope.conversation:
        final id = conversation?.sessionId;
        if (id != null) removed.add(id);
        removeWhere((e) => e.sessionId == id);
      case NexaDeletionScope.allConversations:
        removeWhere((_) => true);
      case NexaDeletionScope.allChats:
        removeWhere((e) => e.kind != NexaHistoryKind.voice);
      case NexaDeletionScope.allVoice:
        removeWhere((e) => e.kind == NexaHistoryKind.voice);
      case NexaDeletionScope.assets:
        local += await deleteLocalMedia?.call() ?? 0;
      case NexaDeletionScope.localCache:
        local += _cache.length;
        _cache.clear();
        local += await deleteLocalMedia?.call() ?? 0;
        local += await options.onClearHostData?.call() ?? 0;
      case NexaDeletionScope.everything:
        removeWhere((_) => true);
        local += await deleteLocalMedia?.call() ?? 0;
        local += await options.onClearHostData?.call() ?? 0;
    }
    await _persist();
    if (scope != NexaDeletionScope.assets) {
      await _afterLocalDeletion(scope, removed);
    }
    notifyListeners();
    if (scope == NexaDeletionScope.localCache ||
        !server.supportsDeletion(scope)) {
      return NexaDeletionOutcome(scope: scope, localRemoved: local);
    }
    try {
      final receipt = await server.delete(
        scope,
        conversationId: conversation?.sessionId,
      );
      return NexaDeletionOutcome(
        scope: scope,
        localRemoved: local,
        serverAvailable: true,
        server: receipt,
      );
    } on Object catch (e) {
      return NexaDeletionOutcome(
        scope: scope,
        localRemoved: local,
        serverAvailable: true,
        serverError: e,
      );
    }
  }

  /// Retries the server part of [scope] (after a partial failure).
  Future<NexaDeletionOutcome> retryServer(
    NexaDeletionScope scope, {
    NexaHistoryEntry? conversation,
  }) async {
    if (deletionBlock(scope, conversation: conversation) case final block?) {
      return NexaDeletionOutcome(scope: scope, blocked: block);
    }
    try {
      final receipt = await server.delete(
        scope,
        conversationId: conversation?.sessionId,
      );
      return NexaDeletionOutcome(
        scope: scope,
        serverAvailable: true,
        server: receipt,
      );
    } on Object catch (e) {
      return NexaDeletionOutcome(
        scope: scope,
        serverAvailable: true,
        serverError: e,
      );
    }
  }
}
