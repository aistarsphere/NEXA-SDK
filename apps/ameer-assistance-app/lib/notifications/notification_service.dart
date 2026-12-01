import 'dart:async';
import 'dart:io' show Platform;

import 'package:flutter/widgets.dart';
import 'package:nexa_example/notifications/firebase_push_messaging.dart'
    show PushMessageNotification;
import 'package:nexa_example/notifications/notification_backend.dart';
import 'package:nexa_example/notifications/notification_models.dart';
import 'package:nexa_example/notifications/notification_store.dart';
import 'package:nexa_example/notifications/push_messaging.dart';

/// Opens a notification in the signed-in app (router, details). Registered
/// by the signed-in tree; taps that arrive before it exists wait.
typedef NotificationOpener = Future<void> Function(AmeerNotification? n);

enum NotificationsLoad { idle, loading, ready, failed }

/// AMEER notifications for the signed-in account, independent of chat and
/// voice: history and sync with AMEER Backend (`ameer.notification/1`),
/// read state, push preferences, push intake and taps (open, background,
/// closed), device registration and sign-out cleanup.
///
/// Lives for the whole app (above the sign-in gate): [attach] binds it to
/// an account when the AMEER session is ready, [detach] runs at sign-out
/// before AMEER logout.
final class AmeerNotificationService extends ChangeNotifier
    with WidgetsBindingObserver {
  AmeerNotificationService({
    required this.push,
    required this.files,
    this.tray = const PushTray(),
    this.remote,
    this.registrar,
    this.appId,
    String? language,
    DateTime Function()? now,
    this.pendingTapLifetime = const Duration(minutes: 5),
    this.unregisterTimeout = const Duration(seconds: 5),
    this.retention = const Duration(days: 180),
  }) : _language = language,
       _now = now ?? DateTime.now;

  final PushMessaging push;
  final NotificationFiles files;
  final PushTray tray;

  /// AMEER Backend. Null: the Center shows what is on the device only.
  final NotificationsRemote? remote;
  final PushDeviceRegistrar? registrar;

  /// Package / bundle id sent with the registration (informational).
  final String? appId;
  final Duration pendingTapLifetime;
  final Duration unregisterTimeout;

  /// The server deletes items older than this without a tombstone.
  final Duration retention;
  final DateTime Function() _now;

  final _subs = <StreamSubscription<Object?>>[];
  final _banners = StreamController<AmeerNotification>.broadcast();
  bool _started = false;
  bool _disposed = false;

  String? _account;
  AmeerAuthorizedCall? _authorized;
  NotificationInboxStore? _store;
  List<AmeerNotification> _items = const [];
  Set<String> _pendingReads = {};
  Set<String> _hidden = {};
  int? _cursor;
  int? _nextBefore;
  int? _serverUnread;
  bool _permissionAsked = false;
  PushPermission _permission = PushPermission.notDetermined;
  NotificationsLoad _load = NotificationsLoad.idle;
  NotificationPreferences? _preferences;
  String? _language;
  String? _token;
  String? _registered;
  int _generation = 0;
  Future<void>? _syncing;

  NotificationOpener? _opener;

  /// A tap waiting for the session or the router. [verify]: a launch tap,
  /// opened only if its item is in the signed-in account's notifications.
  ({AmeerNotification? n, DateTime at, bool verify})? _pendingTap;

  /// The signed-in account this history belongs to (null signed out).
  String? get account => _account;

  /// Newest first (by `occurred_at`), without the ones the user removed.
  List<AmeerNotification> get items => _items;

  /// The server's count when known (pushes carry no badge), else the
  /// unread non-stale items on the device.
  int get unreadCount =>
      _serverUnread ?? _items.where((n) => n.isUnread).length;
  NotificationsLoad get load => _load;
  PushPermission get permission => _permission;
  bool get pushAvailable => push.available;
  bool get syncsWithBackend => remote != null;
  NotificationPreferences? get preferences => _preferences;

  /// Older history exists on the backend ([loadMore]).
  bool get hasMore => remote != null && _nextBefore != null;

  /// Pushes received while the app is open, for the in-app banner.
  Stream<AmeerNotification> get banners => _banners.stream;

  /// Once, at app start (before sign-in): the push streams and the tap
  /// that launched the app.
  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    if (!push.available) return;
    _subs
      ..add(push.foreground.listen(_onForeground))
      ..add(push.opened.listen((m) => _onTap(m, launched: false)))
      ..add(push.tokenRefresh.listen(_onTokenRefresh));
    final initial = await push.initialMessage();
    if (initial != null) _onTap(initial, launched: true);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _account != null) {
      unawaited(refresh());
      unawaited(refreshPermission());
      // Recovers a registration that failed or that the server dropped.
      unawaited(_registerCurrent());
    }
  }

  // ---- account ----------------------------------------------------------

  /// The AMEER session is ready for [accountId] (the AMEER user id).
  Future<void> attach({
    required String accountId,
    required AmeerAuthorizedCall authorized,
  }) async {
    if (_account == accountId) {
      _authorized = authorized;
      return;
    }
    if (_account != null) {
      await _store?.close();
      await _clearState();
    }
    final gen = ++_generation;
    _account = accountId;
    _authorized = authorized;
    _store = files.storeFor(accountId);
    _load = NotificationsLoad.loading;
    _notify();
    final snap = await _store!.read();
    if (gen != _generation) return;
    _hidden = {...snap.hidden};
    _items = _visible(snap.items);
    _pendingReads = {...snap.pendingReads};
    _cursor = snap.cursor;
    _nextBefore = snap.nextBefore;
    _serverUnread = snap.unreadCount;
    _permissionAsked = snap.permissionAsked;
    await refresh();
    if (gen != _generation) return;
    _consumePendingTap();
    // Completes after the permission prompt and the registration (the app
    // does not wait for it; tests do).
    await _setUpPush(gen);
  }

  /// Sign-out (and account switch), before AMEER logout: pushes to this
  /// device stop on the server (with the last access token), the push
  /// token is deleted, the app's notifications leave the tray and every
  /// account's notifications are removed from the device. Each step runs
  /// even if an earlier one fails.
  Future<void> detach({String? accessToken}) async {
    final hadAccount = _account != null;
    _generation++;
    _account = null;
    _authorized = null;
    if (registrar case final r? when accessToken != null && hadAccount) {
      await _quietly(
        'unregister',
        () => r.unregister(accessToken: accessToken).timeout(unregisterTimeout),
      );
    }
    if (push.available) await _quietly('delete token', push.deleteToken);
    await _quietly('tray', tray.clearPushNotifications);
    // No queued write may recreate the history after the wipe.
    await _store?.close();
    await files.wipe();
    await _clearState();
    _pendingTap = null;
    debugPrint('[notifications] signed out: device, tray and history cleared');
  }

  Future<void> _clearState() async {
    _store = null;
    _items = const [];
    _pendingReads = {};
    _hidden = {};
    _cursor = null;
    _nextBefore = null;
    _serverUnread = null;
    _permissionAsked = false;
    _preferences = null;
    _token = null;
    _registered = null;
    _syncing = null;
    _syncAgain = false;
    _load = NotificationsLoad.idle;
    _notify();
  }

  // ---- push --------------------------------------------------------------

  Future<void> _setUpPush(int gen) async {
    if (!push.available) {
      _permission = PushPermission.denied;
      _notify();
      return;
    }
    await refreshPermission();
    if (gen != _generation) return;
    if (_permission == PushPermission.notDetermined && !_permissionAsked) {
      // One automatic prompt after sign-in; afterwards only from the
      // Notification Center ("Turn on").
      _permissionAsked = true;
      await _persist();
      await requestPermission();
    }
    if (gen != _generation) return;
    await _registerCurrent();
  }

  Future<void> refreshPermission() async {
    if (!push.available) return;
    final p = await push.permission();
    if (p != _permission) {
      _permission = p;
      _notify();
    }
  }

  Future<PushPermission> requestPermission() async {
    if (!push.available) return PushPermission.denied;
    _permission = await push.requestPermission();
    _notify();
    return _permission;
  }

  /// The app language changed: the push text follows it.
  void setLanguage(String languageTag) {
    if (languageTag == _language) return;
    _language = languageTag;
    if (_account != null) unawaited(_registerCurrent());
  }

  void _onTokenRefresh(String token) {
    if (_account == null) return;
    _token = token;
    unawaited(_register(token));
  }

  Future<void> _registerCurrent() async {
    if (!push.available || _account == null) return;
    final token = _token ?? await push.token();
    if (token == null || _account == null) return;
    _token = token;
    await _register(token);
  }

  /// `POST /v1/push/devices` once per token and language in this process
  /// (so on every cold start), again after a failure.
  Future<void> _register(String token) async {
    final r = registrar;
    final authorized = _authorized;
    final account = _account;
    if (r == null || authorized == null || account == null) return;
    final locale = _language;
    final key = '$account|$token|$locale';
    if (key == _registered) return;
    _registered = key;
    try {
      await r.register(
        authorized: authorized,
        registration: PushDeviceRegistration(
          platform: Platform.isIOS ? 'ios' : 'android',
          token: token,
          locale: locale,
          appId: appId,
        ),
      );
      debugPrint('[notifications] device registered');
    } on Object catch (e) {
      if (_registered == key) _registered = null;
      debugPrint('[notifications] register failed: ${e.runtimeType}');
    }
  }

  /// App open: the OS shows nothing. Banner from the push's own text, then
  /// sync (the push is never stored: the full item comes from sync).
  void _onForeground(PushMessage m) {
    if (_account == null) return;
    final n = m.toNotification();
    if (n != null && !_banners.isClosed && !_hidden.contains(n.id)) {
      _banners.add(n);
    }
    unawaited(refresh());
  }

  /// Taps from the tray. [launched]: the tap started the app.
  void _onTap(PushMessage m, {required bool launched}) {
    final n = m.toNotification();
    if (_account == null || launched) {
      // Startup: opened after [attach] has synced, and only when the item
      // is in that account's notifications (pushes carry no recipient).
      _pendingTap = (n: n, at: _now(), verify: true);
      if (_account != null &&
          _opener != null &&
          _load != NotificationsLoad.loading) {
        _consumePendingTap();
      }
      return;
    }
    unawaited(openNotification(n));
  }

  void _consumePendingTap() {
    final p = _pendingTap;
    if (p == null || _opener == null || _account == null) return;
    _pendingTap = null;
    if (_now().difference(p.at) > pendingTapLifetime) return;
    final n = p.n;
    if (n == null || !p.verify) {
      unawaited(openNotification(n));
      return;
    }
    // Not (or no longer) this account's: the Center, never its target.
    unawaited(openNotification(byId(n.id)));
  }

  /// Opens [n] (null: the Notification Center) once the signed-in app has
  /// registered its opener, marks it read and syncs.
  Future<void> openNotification(AmeerNotification? n) async {
    // Navigation never waits for the disk or the backend.
    if (n != null) unawaited(markRead(n.id));
    final opener = _opener;
    if (opener == null) {
      _pendingTap = (n: n, at: _now(), verify: false);
      return;
    }
    await opener(byId(n?.id ?? '') ?? n);
  }

  /// The signed-in app's router is mounted. A waiting tap is opened now.
  void setOpener(NotificationOpener opener) {
    _opener = opener;
    if (_account != null && _load != NotificationsLoad.loading) {
      _consumePendingTap();
    }
  }

  void clearOpener(NotificationOpener opener) {
    if (identical(_opener, opener)) _opener = null;
  }

  // ---- history and sync ---------------------------------------------------

  /// Sync (first load, resume, a push, the Center opening, pull to
  /// refresh). Concurrent calls share one run.
  Future<void> refresh() {
    if (_syncing case final running?) {
      // A push or a read during a sync: run once more after it.
      _syncAgain = true;
      return running;
    }
    return _syncing = _syncLoop().whenComplete(() => _syncing = null);
  }

  bool _syncAgain = false;

  Future<void> _syncLoop() async {
    do {
      _syncAgain = false;
      await _refresh();
    } while (_syncAgain && _account != null);
  }

  Future<void> _refresh() async {
    final account = _account;
    final r = remote;
    final authorized = _authorized;
    if (account == null) return;
    if (r == null || authorized == null) {
      _load = NotificationsLoad.ready;
      _notify();
      return;
    }
    if (_items.isEmpty) {
      _load = NotificationsLoad.loading;
      _notify();
    }
    try {
      await _flushReads();
      if (_account != account) return;
      final cursor = _cursor;
      if (cursor == null) {
        final page = await r.history(authorized: authorized);
        if (_account != account) return;
        _cursor = page.cursor;
        _nextBefore = page.nextBefore;
        _serverUnread = page.unreadCount;
        _merge(page.items);
      } else {
        var after = cursor;
        // Bounded: a stuck `has_more` cannot spin.
        for (var i = 0; i < 50; i++) {
          final page = await r.sync(authorized: authorized, after: after);
          if (_account != account) return;
          _merge(page.items);
          _cursor = after = page.cursor;
          _serverUnread = page.unreadCount;
          if (!page.hasMore) break;
        }
      }
      _load = NotificationsLoad.ready;
      await _persist();
    } on Object catch (e) {
      debugPrint('[notifications] sync: ${e.runtimeType}');
      if (_account != account) return;
      _load = NotificationsLoad.failed;
    }
    _notify();
    if (_pendingTap != null) _consumePendingTap();
  }

  Future<void> loadMore() async {
    final r = remote;
    final authorized = _authorized;
    final before = _nextBefore;
    final account = _account;
    if (r == null || authorized == null || before == null) return;
    try {
      final page = await r.history(authorized: authorized, before: before);
      if (_account != account) return;
      _nextBefore = page.nextBefore;
      _merge(page.items);
      await _persist();
      _notify();
    } on Object catch (e) {
      debugPrint('[notifications] load more: ${e.runtimeType}');
    }
  }

  /// Upsert by id: the server's copy wins, except that a read not yet sent
  /// stays read.
  void _merge(List<AmeerNotification> incoming) {
    final byId = {for (final n in _items) n.id: n};
    for (final n in incoming) {
      byId[n.id] = _pendingReads.contains(n.id) && !n.read
          ? n.copyWith(read: true)
          : n;
    }
    _items = _visible(byId.values);
  }

  List<AmeerNotification> _visible(Iterable<AmeerNotification> it) {
    final oldest = _now().toUtc().subtract(retention);
    return it
        .where((n) => !_hidden.contains(n.id) && n.createdAt.isAfter(oldest))
        .toList()
      ..sort(AmeerNotification.newestFirst);
  }

  Future<void> markRead(String id) async {
    final i = _items.indexWhere((n) => n.id == id);
    if (i >= 0) {
      final n = _items[i];
      if (n.read) return;
      _items = [..._items]..[i] = n.copyWith(read: true);
      final u = _serverUnread;
      if (n.isUnread && u != null && u > 0) _serverUnread = u - 1;
    }
    // Also an item not synced yet (a tap from the tray): the server
    // ignores ids it does not know.
    if (remote != null) _pendingReads.add(id);
    _notify();
    await _persist();
    await _flushReads();
    unawaited(refresh());
  }

  Future<void> markAllRead() async {
    if (unreadCount == 0) return;
    _items = [for (final n in _items) n.read ? n : n.copyWith(read: true)];
    _serverUnread = 0;
    _notify();
    await _persist();
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null) return;
    try {
      _serverUnread = await r.markRead(authorized: authorized, all: true);
      _pendingReads.clear();
    } on Object catch (e) {
      debugPrint('[notifications] read all: ${e.runtimeType}');
      _pendingReads.addAll(_items.map((n) => n.id));
    }
    await _persist();
    _notify();
    unawaited(refresh());
  }

  /// Hides [id] on this device (the backend keeps history; it has no
  /// delete). An unread item is marked read so the badge agrees.
  Future<void> remove(String id) async {
    final n = byId(id);
    _hidden.add(id);
    _items = _visible(_items);
    if (n != null && n.isUnread) {
      await markRead(id);
    } else {
      _notify();
      await _persist();
    }
  }

  /// Restores an item removed by mistake (Undo). Removing marked it read.
  void restore(AmeerNotification n) {
    _hidden.remove(n.id);
    final byId = {
      for (final m in _items) m.id: m,
      n.id: n.copyWith(read: true),
    };
    _items = _visible(byId.values);
    unawaited(_persist());
    _notify();
  }

  AmeerNotification? byId(String id) =>
      _items.where((n) => n.id == id).firstOrNull;

  Future<void> _flushReads() async {
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null || _pendingReads.isEmpty) return;
    final ids = _pendingReads.take(500).toList();
    try {
      _serverUnread = await r.markRead(authorized: authorized, ids: ids);
      _pendingReads.removeAll(ids);
      await _persist();
    } on Object catch (e) {
      debugPrint('[notifications] read sync: ${e.runtimeType}');
    }
  }

  // ---- preferences --------------------------------------------------------

  Future<NotificationPreferences?> loadPreferences() async {
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null) return null;
    final account = _account;
    final p = await r.preferences(authorized: authorized);
    if (_account != account) return null;
    _preferences = p;
    _notify();
    return p;
  }

  /// Optimistic; restored (and rethrown) when the server refuses.
  Future<void> setCategoryPush(String category, bool on) async {
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null) return;
    final before = _preferences;
    final account = _account;
    _preferences = (before ?? const NotificationPreferences({})).withPush(
      category,
      on,
    );
    _notify();
    try {
      final p = await r.setPreferences(
        authorized: authorized,
        push: {category: on},
      );
      if (_account == account) _preferences = p;
    } on Object {
      if (_account == account) _preferences = before;
      rethrow;
    } finally {
      _notify();
    }
  }

  Future<void> _persist() async {
    final store = _store;
    if (store == null) return;
    await store.write(
      NotificationInboxSnapshot(
        items: _items,
        cursor: _cursor,
        nextBefore: _nextBefore,
        unreadCount: _serverUnread,
        pendingReads: _pendingReads,
        hidden: _hidden,
        permissionAsked: _permissionAsked,
      ),
    );
  }

  /// DEVELOPMENT BUILDS ONLY (the caller checks): files sample
  /// notifications on this device.
  void debugAdd(List<AmeerNotification> samples) {
    if (_account == null) return;
    _merge(samples);
    unawaited(_persist());
    _notify();
  }

  /// DEVELOPMENT BUILDS ONLY: prints this device's push token so a test
  /// push can be sent from the Firebase console.
  Future<void> debugLogPushToken() async {
    final t = await push.token();
    debugPrint('[notifications] DEV push token: ${t ?? 'none'}');
  }

  /// DEVELOPMENT BUILDS ONLY: a push that arrives while the app is open.
  void debugSimulateForeground(PushMessage m) => _onForeground(m);

  Future<void> _quietly(String step, Future<void> Function() run) async {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('[notifications] $step failed: ${e.runtimeType}');
    }
  }

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    if (_started) WidgetsBinding.instance.removeObserver(this);
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_banners.close());
    super.dispose();
  }
}
