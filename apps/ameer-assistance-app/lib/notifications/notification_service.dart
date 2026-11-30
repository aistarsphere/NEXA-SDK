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
/// voice: push intake (open / background / closed), the on-device history,
/// read state, device registration and sign-out cleanup.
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
    this.appVersion = '',
    this.locale,
    this.installationId,
    DateTime Function()? now,
    this.pendingTapLifetime = const Duration(minutes: 5),
    this.unregisterTimeout = const Duration(seconds: 5),
  }) : _now = now ?? DateTime.now;

  final PushMessaging push;
  final NotificationFiles files;
  final PushTray tray;

  /// BACKEND-DEPENDENT: null until AMEER Backend has notification routes.
  final NotificationsRemote? remote;
  final PushDeviceRegistrar? registrar;

  final String appVersion;
  final String? Function()? locale;
  final Future<String?> Function()? installationId;
  final Duration pendingTapLifetime;
  final Duration unregisterTimeout;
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
  bool _permissionAsked = false;
  PushPermission _permission = PushPermission.notDetermined;
  NotificationsLoad _load = NotificationsLoad.idle;
  String? _cursor;
  String? _token;
  int _generation = 0;

  NotificationOpener? _opener;
  ({AmeerNotification? n, DateTime at})? _pendingTap;

  /// The signed-in account this history belongs to (null signed out).
  String? get account => _account;

  /// Newest first.
  List<AmeerNotification> get items => _items;
  int get unreadCount => _items.where((n) => !n.isRead).length;
  NotificationsLoad get load => _load;
  PushPermission get permission => _permission;
  bool get pushAvailable => push.available;
  bool get syncsWithBackend => remote != null;

  /// Older history exists on the backend ([loadMore]).
  bool get hasMore => remote != null && _cursor != null;

  /// Pushes received while the app is open, for the in-app banner (low
  /// priority excluded).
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
      ..add(push.opened.listen(_onTap))
      ..add(push.tokenRefresh.listen(_onTokenRefresh));
    final initial = await push.initialMessage();
    if (initial != null) _onTap(initial);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _account != null) {
      unawaited(_drainBackground());
      unawaited(refreshPermission());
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
    notifyListeners();
    await files.setAccount(accountId);
    final snap = await _store!.read();
    if (gen != _generation) return;
    _items = _sorted(snap.items);
    _pendingReads = {...snap.pendingReads};
    _permissionAsked = snap.permissionAsked;
    await _drainBackground();
    if (gen != _generation) return;
    await refresh();
    _consumePendingTap();
    // Completes after the permission prompt and token registration (the
    // app does not wait for it; tests do).
    await _setUpPush(gen);
  }

  /// Sign-out (and account switch), before AMEER logout: the device is
  /// unregistered with the last access token, the push token is deleted,
  /// the app's notifications leave the tray and every account's history is
  /// removed from the device. Each step runs even if an earlier one fails.
  Future<void> detach({String? accessToken}) async {
    final token = _token;
    final hadAccount = _account != null;
    _generation++;
    _account = null;
    _authorized = null;
    if (registrar case final r? when accessToken != null && hadAccount) {
      await _quietly('unregister', () async {
        await r
            .unregister(
              accessToken: accessToken,
              installationId: await installationId?.call() ?? '',
              token: token,
            )
            .timeout(unregisterTimeout);
      });
    }
    if (push.available) await _quietly('delete token', push.deleteToken);
    await _quietly('tray', tray.clearPushNotifications);
    await files.setAccount(null);
    // No queued write may recreate the history after the wipe.
    await _store?.close();
    await files.wipe();
    await _clearState();
    _pendingTap = null;
    debugPrint('[notifications] signed out: token, tray and history cleared');
  }

  Future<void> _clearState() async {
    _store = null;
    _items = const [];
    _pendingReads = {};
    _permissionAsked = false;
    _cursor = null;
    _token = null;
    _registeredToken = null;
    _load = NotificationsLoad.idle;
    if (!_disposed) notifyListeners();
  }

  // ---- push --------------------------------------------------------------

  Future<void> _setUpPush(int gen) async {
    if (!push.available) {
      _permission = PushPermission.denied;
      if (!_disposed) notifyListeners();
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
    final token = await push.token();
    if (gen != _generation || token == null) return;
    _token = token;
    await _register(token);
  }

  Future<void> refreshPermission() async {
    if (!push.available) return;
    final p = await push.permission();
    if (p != _permission) {
      _permission = p;
      if (!_disposed) notifyListeners();
    }
  }

  Future<PushPermission> requestPermission() async {
    if (!push.available) return PushPermission.denied;
    _permission = await push.requestPermission();
    if (!_disposed) notifyListeners();
    return _permission;
  }

  void _onTokenRefresh(String token) {
    if (_account == null) return;
    _token = token;
    unawaited(_register(token));
  }

  String? _registeredToken;

  Future<void> _register(String token) async {
    // onTokenRefresh also reports the first token: register it once.
    if (token == _registeredToken) return;
    _registeredToken = token;
    final r = registrar;
    final authorized = _authorized;
    if (r == null || authorized == null) {
      debugPrint(
        '[notifications] push token ready; not registered (no AMEER '
        'device route yet)',
      );
      return;
    }
    await _quietly('register', () async {
      await r.register(
        authorized: authorized,
        registration: PushDeviceRegistration(
          token: token,
          platform: Platform.isIOS ? 'ios' : 'android',
          installationId: await installationId?.call() ?? '',
          appVersion: appVersion,
          locale: locale?.call(),
          timeZone: _now().timeZoneName,
        ),
      );
      debugPrint('[notifications] device registered');
    });
  }

  bool _forThisAccount(AmeerNotification n) =>
      n.recipientId == null || n.recipientId == _account;

  void _onForeground(PushMessage m) {
    final n = m.toNotification();
    if (n == null || _account == null) return;
    if (!_forThisAccount(n)) {
      debugPrint('[notifications] push for another account dropped');
      return;
    }
    _upsert([n]);
    if (n.priority.showsBanner && !_banners.isClosed) _banners.add(n);
  }

  /// Every tap path ends here (background, closed, in-app banner).
  void _onTap(PushMessage m) {
    final n = m.toNotification();
    if (_account == null) {
      // Startup: the session is not ready yet. Held briefly; [attach]
      // opens it only for the account it was sent to.
      _pendingTap = (n: n, at: _now());
      return;
    }
    if (n != null && !_forThisAccount(n)) {
      debugPrint('[notifications] tap for another account ignored');
      return;
    }
    unawaited(openNotification(n));
  }

  void _consumePendingTap() {
    final p = _pendingTap;
    _pendingTap = null;
    if (p == null) return;
    if (_now().difference(p.at) > pendingTapLifetime) return;
    final n = p.n;
    if (n != null && !_forThisAccount(n)) return;
    unawaited(openNotification(n));
  }

  /// Opens [n] (null: the Notification Center) once the signed-in app has
  /// registered its opener; marks it read.
  Future<void> openNotification(AmeerNotification? n) async {
    if (n != null) {
      _upsert([n]);
      // Navigation never waits for the disk or the backend.
      unawaited(markRead(n.id));
    }
    final opener = _opener;
    if (opener == null) {
      _pendingTap = (n: n, at: _now());
      return;
    }
    await opener(n);
  }

  /// The signed-in app's router is mounted. A waiting tap is opened now.
  void setOpener(NotificationOpener opener) {
    _opener = opener;
    if (_account != null) _consumePendingTap();
  }

  void clearOpener(NotificationOpener opener) {
    if (identical(_opener, opener)) _opener = null;
  }

  // ---- history ------------------------------------------------------------

  Future<void> _drainBackground() async {
    final account = _account;
    if (account == null) return;
    final got = await files.drainBackground(account);
    if (got.isNotEmpty && _account == account) _upsert(got);
  }

  /// Pull-to-refresh / first load. Without a backend this re-reads what
  /// arrived by push.
  Future<void> refresh() async {
    final account = _account;
    if (account == null) return;
    final r = remote;
    final authorized = _authorized;
    await _drainBackground();
    if (r == null || authorized == null) {
      _load = NotificationsLoad.ready;
      if (!_disposed) notifyListeners();
      return;
    }
    _load = NotificationsLoad.loading;
    notifyListeners();
    try {
      await _flushReads();
      final page = await r.list(authorized: authorized);
      if (_account != account) return;
      _cursor = page.nextCursor;
      _items = _mergeServer(page.items, replace: true);
      _load = NotificationsLoad.ready;
      await _persist();
    } on Object catch (e) {
      debugPrint('[notifications] refresh: ${e.runtimeType}');
      if (_account != account) return;
      _load = NotificationsLoad.failed;
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> loadMore() async {
    final r = remote;
    final authorized = _authorized;
    final cursor = _cursor;
    final account = _account;
    if (r == null || authorized == null || cursor == null) return;
    try {
      final page = await r.list(authorized: authorized, cursor: cursor);
      if (_account != account) return;
      _cursor = page.nextCursor;
      _items = _mergeServer(page.items, replace: false);
      await _persist();
      notifyListeners();
    } on Object catch (e) {
      debugPrint('[notifications] load more: ${e.runtimeType}');
    }
  }

  /// The server's page is the truth for what it covers; reads not yet
  /// confirmed stay read; pushes newer than the page are kept.
  List<AmeerNotification> _mergeServer(
    List<AmeerNotification> server, {
    required bool replace,
  }) {
    final byId = <String, AmeerNotification>{};
    final newestServer = server.isEmpty
        ? null
        : server.map((n) => n.createdAt).reduce((a, b) => a.isAfter(b) ? a : b);
    for (final n in _items) {
      final keep =
          !replace || newestServer == null || n.createdAt.isAfter(newestServer);
      if (keep) byId[n.id] = n;
    }
    for (final s in server) {
      final local = byId[s.id] ?? _items.where((n) => n.id == s.id).firstOrNull;
      final read = _pendingReads.contains(s.id) || (local?.isRead ?? false);
      byId[s.id] = read && !s.isRead
          ? s.copyWith(readAt: local?.readAt ?? _now().toUtc())
          : s;
    }
    return _sorted(byId.values);
  }

  void _upsert(Iterable<AmeerNotification> incoming) {
    final byId = {for (final n in _items) n.id: n};
    for (final n in incoming) {
      final old = byId[n.id];
      byId[n.id] = old != null && old.isRead && !n.isRead
          ? n.copyWith(readAt: old.readAt)
          : n;
    }
    _items = _sorted(byId.values);
    unawaited(_persist());
    if (!_disposed) notifyListeners();
  }

  Future<void> markRead(String id) async {
    final i = _items.indexWhere((n) => n.id == id);
    if (i < 0 || _items[i].isRead) return;
    _items = [..._items]..[i] = _items[i].copyWith(readAt: _now().toUtc());
    if (remote != null) _pendingReads.add(id);
    notifyListeners();
    await _persist();
    await _flushReads();
  }

  Future<void> markAllRead() async {
    final now = _now().toUtc();
    final unread = [
      for (final n in _items)
        if (!n.isRead) n.id,
    ];
    if (unread.isEmpty) return;
    _items = [for (final n in _items) n.isRead ? n : n.copyWith(readAt: now)];
    notifyListeners();
    await _persist();
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null) return;
    try {
      await r.markAllRead(authorized: authorized);
    } on Object {
      _pendingReads.addAll(unread);
      await _persist();
    }
  }

  /// Removes [id] from the history (and on the backend, when it has one).
  Future<void> remove(String id) async {
    _items = [
      for (final n in _items)
        if (n.id != id) n,
    ];
    _pendingReads.remove(id);
    notifyListeners();
    await _persist();
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null) return;
    await _quietly('delete', () => r.delete(authorized: authorized, id: id));
  }

  /// Restores an item removed by mistake (Undo).
  void restore(AmeerNotification n) => _upsert([n]);

  AmeerNotification? byId(String id) =>
      _items.where((n) => n.id == id).firstOrNull;

  Future<void> _flushReads() async {
    final r = remote;
    final authorized = _authorized;
    if (r == null || authorized == null || _pendingReads.isEmpty) return;
    final ids = _pendingReads.toList();
    try {
      await r.markRead(authorized: authorized, ids: ids);
      _pendingReads.removeAll(ids);
      await _persist();
    } on Object catch (e) {
      debugPrint('[notifications] read sync: ${e.runtimeType}');
    }
  }

  Future<void> _persist() async {
    final store = _store;
    if (store == null) return;
    await store.write(
      NotificationInboxSnapshot(
        items: _items,
        pendingReads: _pendingReads,
        permissionAsked: _permissionAsked,
      ),
    );
  }

  /// DEVELOPMENT BUILDS ONLY (the caller checks): files sample
  /// notifications as if they had arrived by push.
  void debugAdd(List<AmeerNotification> samples) {
    if (_account == null) return;
    _upsert(samples);
  }

  /// DEVELOPMENT BUILDS ONLY: prints this device's push token so a test
  /// push can be sent from the Firebase console.
  Future<void> debugLogPushToken() async {
    final t = await push.token();
    debugPrint('[notifications] DEV push token: ${t ?? 'none'}');
  }

  /// DEVELOPMENT BUILDS ONLY: shows [n] as if it had arrived by push while
  /// the app is open.
  void debugSimulateForeground(AmeerNotification n) {
    if (_account == null) return;
    _upsert([n]);
    if (n.priority.showsBanner) _banners.add(n);
  }

  static List<AmeerNotification> _sorted(Iterable<AmeerNotification> it) =>
      it.toList()..sort((a, b) => b.createdAt.compareTo(a.createdAt));

  Future<void> _quietly(String step, Future<void> Function() run) async {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('[notifications] $step failed: ${e.runtimeType}');
    }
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
