import 'dart:async';

import 'package:clock/clock.dart';

import 'package:star_sphere_core/src/auth/auth_state.dart';
import 'package:star_sphere_core/src/auth/session_credential.dart';
import 'package:star_sphere_core/src/errors/nexa_exception.dart';
import 'package:star_sphere_core/src/logging/credential_fingerprint.dart';

/// Caches the current [SessionCredential], refreshes it ahead of expiry and
/// collapses concurrent refreshes into one in-flight request.
///
/// Failure policy for the host's auth provider:
/// * `StarSphereSignedOutException`: signed out. No retry, and the manager
///   **latches**: no further provider call until [resume]. Callers get
///   `AuthenticationException(signedOut: true)`.
/// * A `NexaException`: passed through unchanged.
/// * Anything else: **transient**. Retried after each of
///   [transientRetryDelays], then surfaced as
///   `AuthenticationException(retryable: true)`.
///
/// Pure Dart, no I/O of its own; fully unit-testable with `package:clock`.
final class CredentialManager {
  CredentialManager(
    this._provider, {
    this.refreshSkew = const Duration(seconds: 30),
    this.transientRetryDelays = defaultTransientRetryDelays,
  });

  /// Back-off between attempts after a transient provider failure.
  static const defaultTransientRetryDelays = [
    Duration(seconds: 1),
    Duration(seconds: 3),
  ];

  final StarSphereAuthProvider _provider;

  /// Credentials expiring within this window are refreshed proactively. For
  /// short-lived credentials the effective window shrinks to a quarter of
  /// the credential's lifetime so a 60 s token is not refreshed on every
  /// call.
  final Duration refreshSkew;

  /// Delays before each retry of a transiently failing provider (empty: no
  /// retry).
  final List<Duration> transientRetryDelays;

  Duration _skewFor(SessionCredential c) {
    final lifetime = c.expiresAt.difference(_issuedAt ?? c.expiresAt);
    final quarter = lifetime ~/ 4;
    return quarter < refreshSkew ? quarter : refreshSkew;
  }

  DateTime? _issuedAt;

  SessionCredential? _current;
  Future<SessionCredential>? _inFlight;

  /// Bumped by [signOut] and [resume]: a fetch started under an older
  /// generation never repopulates the cache.
  int _generation = 0;

  StarSphereAuthState _state = StarSphereAuthState.unknown;
  // Synchronous: listeners see a transition before the call that caused it
  // returns (the client tells its own sign-out from the provider's).
  final StreamController<StarSphereAuthState> _states =
      StreamController<StarSphereAuthState>.broadcast(sync: true);

  /// Currently cached credential, possibly expired. Diagnostics only.
  SessionCredential? get current => _current;

  /// What the SDK knows about the user's authentication.
  StarSphereAuthState get state => _state;

  /// Changes of [state].
  Stream<StarSphereAuthState> get states => _states.stream;

  /// True after the host reported the user signed out (or [signOut]) and
  /// before [resume].
  bool get isSignedOut => _state == StarSphereAuthState.signedOut;

  /// Returns a credential valid for at least [refreshSkew], refreshing if
  /// needed. Concurrent callers share one refresh.
  Future<SessionCredential> getValid() {
    if (isSignedOut) return Future.error(_signedOutError());
    final cached = _current;
    if (cached != null && !cached.expiresWithin(_skewFor(cached))) {
      return Future.value(cached);
    }
    return _refresh();
  }

  /// Forces a refresh, e.g. after the gateway answered 401.
  ///
  /// [rejectedToken] is the token the gateway refused. It is remembered (by
  /// fingerprint) and never handed out again. When another caller already
  /// replaced it, the current credential is returned without asking the
  /// provider (concurrent 401s of one token cost one renewal), and a
  /// renewal already in flight is joined.
  Future<SessionCredential> forceRefresh({String? rejectedToken}) {
    if (isSignedOut) return Future.error(_signedOutError());
    if (rejectedToken != null) {
      _reject(rejectedToken);
      final cached = _current;
      if (cached != null &&
          cached.token != rejectedToken &&
          !cached.expiresWithin(_skewFor(cached))) {
        return Future.value(cached);
      }
      final running = _inFlight;
      if (running != null) return running;
    }
    _current = null;
    return _refresh();
  }

  /// Fingerprints of tokens the gateway rejected (bounded).
  final List<String> _rejected = [];

  void _reject(String token) {
    final fp = credentialFingerprint(token);
    if (_rejected.contains(fp)) return;
    _rejected.add(fp);
    if (_rejected.length > 32) _rejected.removeAt(0);
  }

  /// Whether [token] was already refused by the gateway.
  bool wasRejected(String token) =>
      _rejected.contains(credentialFingerprint(token));

  /// Drops the cached credential.
  void clear() {
    _current = null;
  }

  /// Latches the signed-out state: drops the credential, abandons any fetch
  /// in flight, and makes no provider call until [resume].
  void signOut() {
    _generation++;
    _current = null;
    _issuedAt = null;
    _inFlight = null;
    _setState(StarSphereAuthState.signedOut);
  }

  /// Leaves the signed-out state (the host signed a user in again): the next
  /// request asks the provider. No-op unless signed out.
  void resume() {
    if (!isSignedOut) return;
    _generation++;
    _inFlight = null;
    _setState(StarSphereAuthState.unknown);
  }

  /// Closes [states].
  Future<void> dispose() => _states.close();

  void _setState(StarSphereAuthState next) {
    if (_state == next) return;
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }

  static AuthenticationException _signedOutError([Object? cause]) =>
      AuthenticationException(
        'Signed out: the host reported no signed-in user.',
        cause: cause,
        signedOut: true,
      );

  Future<SessionCredential> _refresh() {
    final existing = _inFlight;
    if (existing != null) return existing;
    final future = _fetch(_generation);
    _inFlight = future;
    return future.whenComplete(() {
      if (identical(_inFlight, future)) _inFlight = null;
    });
  }

  /// The fetch was overtaken by [signOut] / [resume].
  NexaException _superseded() => isSignedOut
      ? _signedOutError()
      : const CancelledException('Credential request superseded.');

  Future<SessionCredential> _fetch(int generation) async {
    var attempt = 0;
    while (true) {
      final SessionCredential credential;
      try {
        credential = await _provider.fetchSessionCredential();
      } on StarSphereSignedOutException catch (e) {
        if (generation == _generation) signOut();
        throw _signedOutError(e);
      } on NexaException {
        rethrow;
      } on Object catch (error) {
        if (generation != _generation) throw _superseded();
        if (attempt < transientRetryDelays.length) {
          await Future<void>.delayed(transientRetryDelays[attempt++]);
          if (generation != _generation) throw _superseded();
          continue;
        }
        throw AuthenticationException(
          'Host auth provider failed to issue a session credential.',
          cause: error,
          retryable: true,
        );
      }
      if (generation != _generation) throw _superseded();
      if (credential.isExpired) {
        throw const AuthenticationException(
          'Host auth provider returned an already-expired credential.',
        );
      }
      if (wasRejected(credential.token)) {
        // Renewal handed back the token the platform just refused: sending
        // it again can only fail. Not cached, not retried here; the caller
        // reports an authentication failure.
        throw const AuthenticationException(
          'Host auth provider returned a credential the platform already '
          'rejected.',
        );
      }
      _current = credential;
      _issuedAt = clock.now();
      _setState(StarSphereAuthState.authenticated);
      return credential;
    }
  }
}
