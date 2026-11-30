import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_provider.dart';
import 'package:nexa_example/ameer/ameer_auth_session.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Where the app is in the AMEER session.
enum AmeerPhase {
  /// Reading the stored session / connecting at startup.
  starting,

  /// No session: the sign-in screen.
  signedOut,

  /// Google account picker or `POST /v1/auth/google` in progress.
  signingIn,

  /// Signed in, but AMEER or the assistant could not be reached: a retry
  /// screen. The session is kept.
  unavailable,

  /// Signed in with a live SDK client: the app.
  ready,
}

/// What the sign-in / retry screens explain.
enum AmeerIssue {
  cancelled,
  signInFailed,
  temporarilyUnavailable,
  accountDisabled,
  assistantUnavailable,
}

/// Creates the SDK client for a signed-in user (`StarSphere.initialize`
/// with the application and gateway from [grant]).
typedef AmeerClientFactory =
    Future<StarSphereClient> Function(
      AmeerAuthProvider auth,
      AmeerStarSphereGrant grant,
    );

/// The AMEER session of the app: bootstrap, Google sign-in, the SDK client
/// for the signed-in user, sign-out everywhere and account switch.
///
/// * Startup: a stored refresh token signs in without Google; no session
///   shows the sign-in screen; a transient failure shows a retry screen and
///   keeps the session.
/// * Sign-out (user, or the SDK's `authState` turning `signedOut`): SDK
///   `signOut()` first, then `POST /v1/auth/logout`, then Google sign-out,
///   then the app's secure storage; then the client is disposed.
/// * Account switch: sign out, sign in again; a new provider and a new
///   client are created (handoff Option B).
final class AmeerSessionController extends ChangeNotifier {
  AmeerSessionController({
    required this.api,
    required this.store,
    required this.google,
    required this.createClient,
    required this.wipeLocalData,
    Future<void> Function()? beforeDispose,
    this.onSigningOut,
    this.locale,
    this.logoutTimeout = const Duration(seconds: 10),
    this.retryDelays = const [
      Duration(seconds: 10),
      Duration(seconds: 30),
      Duration(minutes: 1),
      Duration(minutes: 2),
      Duration(minutes: 5),
    ],
  }) : _beforeDispose = beforeDispose ?? _endOfFrame;

  final AmeerApi api;
  final AmeerSessionStore store;
  final GoogleIdTokens google;
  final AmeerClientFactory createClient;

  /// Clears the SDK's on-device conversation data of every application
  /// (after the client's own `signOut()`, without a client from the
  /// retry screen, and at a start without a stored session).
  final Future<void> Function() wipeLocalData;

  /// Runs at every sign-out after the SDK's, before AMEER logout, with the
  /// last access token (null without a session): the app's own per-account
  /// cleanup (e.g. unregistering the push token). Failures are ignored.
  final Future<void> Function(String? accessToken)? onSigningOut;

  /// The language sent with the token request (`ar`/`en`).
  final String? Function()? locale;
  final Duration logoutTimeout;

  /// Automatic reconnect while signed in but unavailable (e.g. `503
  /// not_configured`): back-off steps, the last one repeats. Empty: manual
  /// retry only.
  final List<Duration> retryDelays;
  Timer? _retryTimer;
  int _retryAttempt = 0;
  bool _disposed = false;

  /// Lets the app unmount the signed-in tree before the client is disposed.
  final Future<void> Function() _beforeDispose;

  static Future<void> _endOfFrame() => SchedulerBinding.instance.endOfFrame;

  AmeerPhase _phase = AmeerPhase.starting;
  AmeerIssue? _issue;
  AmeerAuthSession? _session;
  AmeerAuthProvider? _auth;
  StarSphereClient? _client;
  AmeerUser? _user;
  Future<void>? _signingOut;
  Future<void>? _connecting;

  AmeerPhase get phase => _phase;
  AmeerIssue? get issue => _issue;

  /// The SDK client while [phase] is [AmeerPhase.ready].
  StarSphereClient? get client => _client;
  AmeerAuthProvider? get auth => _auth;
  AmeerUser? get user => _user;
  bool get hasSession => _session != null;

  /// A sign-out is running (the phase is still [AmeerPhase.ready] until it
  /// ends): nothing may bind to the outgoing account meanwhile.
  bool get signingOut => _signingOut != null;

  /// Runs [call] with a valid AMEER access token (one refresh on 401). An
  /// ended session throws [AmeerSignedOutException].
  Future<T> authorized<T>(Future<T> Function(String accessToken) call) {
    final session = _session;
    if (session == null) {
      return Future.error(const AmeerSignedOutException('signed_out'));
    }
    return session.authorized(call);
  }

  void _set(AmeerPhase phase, [AmeerIssue? issue, bool autoRetry = true]) {
    if (_disposed) return;
    _phase = phase;
    _issue = issue;
    _retryTimer?.cancel();
    _retryTimer = null;
    if (phase == AmeerPhase.unavailable) {
      if (autoRetry) _scheduleRetry();
    } else if (phase != AmeerPhase.starting) {
      _retryAttempt = 0;
    }
    notifyListeners();
  }

  /// Signed in, not connected: try again later (back-off), never sign out.
  void _scheduleRetry() {
    if (retryDelays.isEmpty) return;
    final delay =
        retryDelays[_retryAttempt < retryDelays.length
            ? _retryAttempt
            : retryDelays.length - 1];
    _retryAttempt++;
    _retryTimer = Timer(delay, () {
      _retryTimer = null;
      if (_phase == AmeerPhase.unavailable) unawaited(retry());
    });
  }

  @override
  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    super.dispose();
  }

  /// Startup. Never calls Google when a session is stored.
  Future<void> start() async {
    _set(AmeerPhase.starting);
    // Configure Google once, in the background; failures surface at
    // sign-in.
    unawaited(google.initialize().catchError((Object _) {}));
    final AmeerTokens? stored;
    try {
      stored = await store.read();
    } on Object catch (e) {
      debugPrint('[ameer] reading the session failed: ${e.runtimeType}');
      _set(AmeerPhase.unavailable, AmeerIssue.temporarilyUnavailable);
      return;
    }
    debugPrint(
      '[ameer] startup: stored session ${stored == null ? 'none' : 'found'}',
    );
    if (stored == null) {
      // Leftovers of an earlier account (a sign-out wipe that failed or
      // never ran) are gone before anyone can sign in.
      await _quietly('local data', wipeLocalData);
      _set(AmeerPhase.signedOut);
      return;
    }
    _session = AmeerAuthSession(api: api, store: store, tokens: stored);
    _user = stored.user;
    await _connect();
    if (_session != null) unawaited(_refreshProfile());
  }

  /// Retry screen (or the back-off timer): reconnect with the stored
  /// session.
  Future<void> retry() => _session == null ? start() : _connect();

  /// DEBUG/QA ONLY (dev-tools builds): replaces the access token with an
  /// invalid one, so the next Bearer call gets `401` → one refresh → retry,
  /// then reconnects (proves renewal and that the rotated pair persists).
  /// DEBUG/QA ONLY (dev-tools builds): invalidates the stored refresh
  /// session too, so AMEER answers the refresh with 401: proves the
  /// automatic sign-out (everything wiped, back to the sign-in screen).
  Future<void> debugInvalidateSession() async {
    final session = _session;
    if (session == null) return;
    await session.debugInvalidateSession();
    debugPrint('[ameer] debug: refresh session invalidated');
    await _refreshProfile();
  }

  Future<void> debugDiscardAccessToken() async {
    final session = _session;
    if (session == null) return;
    await session.debugDiscardAccessToken();
    debugPrint('[ameer] debug: access token discarded');
    await _refreshProfile();
    if (_phase == AmeerPhase.unavailable) await retry();
  }

  /// "Sign in with Google".
  Future<void> signIn() async {
    if (_phase == AmeerPhase.signingIn || _phase == AmeerPhase.ready) return;
    _set(AmeerPhase.signingIn);
    debugPrint('[ameer] google sign-in started');
    final String idToken;
    try {
      idToken = await google.signIn();
    } on GoogleSignInFailed catch (e) {
      debugPrint('[ameer] google sign-in: ${e.kind.name} ${e.code ?? ''}');
      _set(AmeerPhase.signedOut, switch (e.kind) {
        GoogleSignInFailure.cancelled => AmeerIssue.cancelled,
        GoogleSignInFailure.unavailable => AmeerIssue.temporarilyUnavailable,
        GoogleSignInFailure.configuration ||
        GoogleSignInFailure.failed => AmeerIssue.signInFailed,
      });
      return;
    }
    final AmeerTokens tokens;
    try {
      tokens = await api.signInWithGoogle(idToken);
    } on AmeerApiException catch (e) {
      debugPrint('[ameer] sign-in: $e');
      final issue = switch (e) {
        AmeerApiException(status: 403, code: 'account_disabled') =>
          AmeerIssue.accountDisabled,
        AmeerApiException(isNetwork: true) ||
        AmeerApiException(status: 429) ||
        AmeerApiException(status: 503) => AmeerIssue.temporarilyUnavailable,
        AmeerApiException(:final status?) when status >= 500 =>
          AmeerIssue.temporarilyUnavailable,
        _ => AmeerIssue.signInFailed,
      };
      // Let the user pick an account again next time.
      if (issue != AmeerIssue.temporarilyUnavailable) {
        await _quietly('google sign-out', google.signOut);
      }
      _set(AmeerPhase.signedOut, issue);
      return;
    }
    try {
      await store.write(tokens);
    } on Object catch (e) {
      debugPrint('[ameer] storing the session failed: ${e.runtimeType}');
    }
    _session = AmeerAuthSession(api: api, store: store, tokens: tokens);
    _user = tokens.user;
    debugPrint('[ameer] signed in; session stored');
    await _connect();
    if (_session != null) unawaited(_refreshProfile());
  }

  Future<void> _connect() =>
      _connecting ??= _doConnect().whenComplete(() => _connecting = null);

  Future<void> _doConnect() async {
    final session = _session;
    if (session == null) return;
    if (_phase != AmeerPhase.signingIn) _set(AmeerPhase.starting);
    final auth = AmeerAuthProvider(
      session,
      locale: locale,
      onIdentityChanged: _onIdentityChanged,
    );
    final AmeerStarSphereGrant grant;
    try {
      grant = await auth.prefetch();
    } on StarSphereSignedOutException catch (e) {
      // Only the current session's end signs out: a session that was
      // already replaced must not take the new account down with it.
      if (_session != session) return _handOver(session);
      await signOut(
        issue: _blocked(e.reason) ? AmeerIssue.accountDisabled : null,
      );
      return;
    } on Object catch (e) {
      debugPrint('[ameer] connect: $e');
      if (_stale(session)) return _handOver(session);
      _set(
        AmeerPhase.unavailable,
        e is AmeerApiException && e.assistantUnavailable
            ? AmeerIssue.assistantUnavailable
            : AmeerIssue.temporarilyUnavailable,
        !_wontImprove(e),
      );
      return;
    }
    // Signed out while the mint was on the wire: the grant is dropped.
    if (_stale(session)) return _handOver(session);
    debugPrint(
      '[ameer] grant: application_id=${grant.applicationId} '
      'base_url=${grant.baseUrl} scopes=${(grant.scopes.toList()..sort()).join(',')} '
      'expires_in=${grant.expiresAt.difference(DateTime.now().toUtc()).inSeconds}s',
    );
    final StarSphereClient client;
    try {
      client = await createClient(auth, grant);
    } on Object catch (e) {
      // e.g. ConfigurationException (an http gateway in production).
      debugPrint('[ameer] SDK initialisation failed: $e');
      if (_stale(session)) return _handOver(session);
      _set(AmeerPhase.unavailable, AmeerIssue.assistantUnavailable);
      return;
    }
    if (_stale(session)) {
      // Signed out while the SDK was starting: this client is never shown.
      debugPrint('[ameer] connect dropped: signed out meanwhile');
      await _quietly('sdk dispose', client.dispose);
      return _handOver(session);
    }
    auth.bind(grant);
    _auth = auth;
    _client = client;
    client.authState.addListener(_onAuthState);
    _set(AmeerPhase.ready);
    debugPrint('[ameer] SDK initialised');
  }

  /// A connect outlived its session: the user signed out (or another
  /// account signed in) while a request was in flight.
  bool _stale(AmeerAuthSession session) =>
      session.signedOut || _session != session;

  /// After a dropped connect: an account that signed in meanwhile shares
  /// this run (see [_connect]) and is connected now.
  Future<void> _handOver(AmeerAuthSession dropped) async {
    final next = _session;
    if (next == null || next == dropped || next.signedOut || _disposed) return;
    await _doConnect();
  }

  /// AMEER moved this user to another application or gateway: the SDK
  /// client is re-created with the new identity. The user stays signed in
  /// (nothing is signed out or wiped; the caches are per application).
  void _onIdentityChanged(AmeerStarSphereGrant grant) {
    final client = _client;
    if (client == null || _signingOut != null || _reconnecting != null) return;
    debugPrint(
      '[ameer] application changed to ${grant.applicationId}: '
      're-creating the SDK client',
    );
    _reconnecting = _recreateClient(
      client,
    ).whenComplete(() => _reconnecting = null);
  }

  Future<void>? _reconnecting;

  Future<void> _recreateClient(StarSphereClient client) async {
    client.authState.removeListener(_onAuthState);
    _client = null;
    _auth = null;
    _set(AmeerPhase.starting);
    await _quietly('unmount', _beforeDispose);
    await _quietly('sdk dispose', client.dispose);
    if (_session == null || _disposed) return;
    await _connect();
  }

  /// An answer that repeating the request cannot change (an app bug or a
  /// deployment mistake): the session is kept and the retry screen stays,
  /// with "Try again" and "Sign out", but no automatic retry runs.
  static bool _wontImprove(Object e) =>
      e is AmeerApiException &&
      !e.retryable &&
      (e.status == 400 || e.status == 404 || e.status == 422);

  static bool _blocked(String? code) =>
      code == 'account_disabled' || code == 'subject_blocked';

  void _onAuthState() {
    final client = _client;
    if (client == null) return;
    if (client.authState.value != StarSphereAuthState.signedOut) return;
    unawaited(
      signOut(
        issue: _blocked(_auth?.signedOutReason)
            ? AmeerIssue.accountDisabled
            : null,
      ),
    );
  }

  /// Name, email and picture from `GET /v1/me` (best effort).
  Future<void> _refreshProfile() async {
    final session = _session;
    if (session == null) return;
    try {
      final me = await session.authorized(api.me);
      if (_session != session || session.signedOut || _disposed) return;
      await session.updateUser(me);
      _user = me;
      notifyListeners();
    } on AmeerSignedOutException catch (e) {
      await signOut(issue: e.blocked ? AmeerIssue.accountDisabled : null);
    } on Object catch (e) {
      debugPrint('[ameer] profile: ${e.runtimeType}');
    }
  }

  /// Signs out everywhere, in this order: SDK `signOut()` (closes chat and
  /// voice while its token still works, clears the cached conversations),
  /// AMEER logout, Google, the app's secure storage. Every step runs even if
  /// an earlier one fails. Concurrent calls share one run.
  Future<void> signOut({AmeerIssue? issue}) => _signingOut ??=
      _signOutEverywhere(issue).whenComplete(() => _signingOut = null);

  Future<void> _signOutEverywhere(AmeerIssue? issue) async {
    final client = _client;
    final session = _session;
    // First: no pending AMEER refresh or Star Sphere mint may bring this
    // session back while the rest is being torn down.
    session?.close();
    client?.authState.removeListener(_onAuthState);
    if (client != null) await _quietly('sdk sign-out', client.signOut);
    // Also with a client: caches of other applications (and older builds)
    // are not the client's to clear.
    await _quietly('local data', wipeLocalData);
    if (onSigningOut case final hook?) {
      await _quietly('app sign-out', () => hook(session?.tokens.accessToken));
    }
    if (session != null) {
      await _quietly(
        'ameer logout',
        () => api.logout(session.tokens.accessToken).timeout(logoutTimeout),
      );
    }
    await _quietly('google sign-out', google.signOut);
    await _quietly('secure storage', store.clear);
    _session = null;
    _auth = null;
    _client = null;
    _user = null;
    _set(AmeerPhase.signedOut, issue);
    debugPrint(
      '[ameer] signed out everywhere (sdk: ${client != null}, '
      'logout, google, storage)',
    );
    if (client != null) {
      // The signed-in tree is unmounted first: it listens to the client.
      await _quietly('unmount', _beforeDispose);
      await _quietly('sdk dispose', client.dispose);
    }
  }

  Future<void> _quietly(String step, Future<void> Function() run) async {
    try {
      await run();
    } on Object catch (e) {
      debugPrint('[ameer] $step failed: ${e.runtimeType}');
    }
  }
}
