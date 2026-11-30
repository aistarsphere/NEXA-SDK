import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';

/// The AMEER session is over: refresh answered 401/403, or the account is
/// disabled. The app signs out everywhere.
final class AmeerSignedOutException implements Exception {
  const AmeerSignedOutException(this.code);
  final String code;

  bool get blocked => code == 'account_disabled' || code == 'subject_blocked';

  @override
  String toString() => 'AmeerSignedOutException($code)';
}

/// The token layer shared by every Bearer call (the Star Sphere token
/// provider, `/v1/me`): one access/refresh pair, renewed on 401.
///
/// * A Bearer `401` refreshes **once** and retries; a second `401` (or a
///   refresh answering `401`/`403`) means signed out.
/// * `403 account_disabled` anywhere means signed out, no retry.
/// * One refresh at a time; concurrent callers share it. A caller whose
///   `401` came from an access token that was already replaced just retries
///   with the current one (refreshing again with a rotated-away token would
///   count as reuse and revoke the session).
/// * The rotated pair is written to secure storage before it is used.
/// * Refresh without a response (network, timeout) is retried with the
///   **same** refresh token inside AMEER's 30 s replay window, then reported
///   as transient. `429`/`5xx` are transient (never a sign-out); after a
///   `429` further refreshes fail fast until `Retry-After` has passed.
final class AmeerAuthSession {
  AmeerAuthSession({
    required this.api,
    required this.store,
    required AmeerTokens tokens,
    DateTime Function()? now,
    Future<void> Function(Duration)? delay,
    this.networkRetryDelays = const [
      Duration(milliseconds: 500),
      Duration(seconds: 2),
    ],
  }) : _tokens = tokens,
       _now = now ?? DateTime.now,
       _delay = delay ?? Future<void>.delayed;

  final AmeerApi api;
  final AmeerSessionStore store;

  /// Waits before re-sending a refresh that got no response (same token).
  /// Their sum stays well inside the 30 s replay window.
  final List<Duration> networkRetryDelays;

  /// Re-sends stop before AMEER's 30 s replay grace ends (with margin).
  static const replayWindow = Duration(seconds: 25);

  final DateTime Function() _now;
  final Future<void> Function(Duration) _delay;

  AmeerTokens _tokens;
  Future<void>? _refreshing;
  DateTime? _rateLimitedUntil;
  AmeerSignedOutException? _signedOut;

  /// Refresh requests sent (tests and diagnostics).
  int refreshCount = 0;

  AmeerTokens get tokens => _tokens;
  bool get signedOut => _signedOut != null;

  bool _closed = false;

  /// Ends this session for good (sign-out). Every later [authorized] call
  /// throws [AmeerSignedOutException], and a refresh still in flight cannot
  /// write its rotated pair back: nothing restores the session after the
  /// app wiped it.
  void close() {
    _closed = true;
    _endWith('signed_out');
  }

  /// Runs [call] with the current access token; on `401` refreshes once
  /// (shared) and retries. Throws [AmeerSignedOutException] when the
  /// session is over, [AmeerApiException] for everything transient.
  Future<T> authorized<T>(Future<T> Function(String accessToken) call) async {
    if (_signedOut case final out?) throw out;
    final used = _tokens.accessToken;
    try {
      return await call(used);
    } on AmeerApiException catch (e) {
      if (_isDisabled(e)) throw _endWith(e.code);
      if (e.status != 401) rethrow;
    }
    await _refreshAfter(used);
    try {
      return await call(_tokens.accessToken);
    } on AmeerApiException catch (e) {
      if (e.status == 401 || _isDisabled(e)) throw _endWith(e.code);
      rethrow;
    }
  }

  /// DEBUG/QA ONLY: an invalid access token (memory and storage), so the
  /// next Bearer call exercises 401 → refresh → retry.
  /// DEBUG/QA ONLY: both tokens become invalid, as after a revoked or
  /// expired refresh session: the next call gets 401 → refresh 401.
  Future<void> debugInvalidateSession() async {
    _tokens = AmeerTokens(
      accessToken: 'invalid',
      refreshToken: 'invalid-refresh',
      user: _tokens.user,
    );
    await store.write(_tokens);
  }

  Future<void> debugDiscardAccessToken() async {
    _tokens = AmeerTokens(
      accessToken: 'invalid',
      refreshToken: _tokens.refreshToken,
      user: _tokens.user,
    );
    await store.write(_tokens);
  }

  /// Updates the stored user basics (from `/v1/me`). Nothing is kept or
  /// stored once the session is closed (a late answer after sign-out).
  Future<void> updateUser(AmeerUser user) async {
    if (_closed) return;
    _tokens = _tokens.withUser(user);
    await store.write(_tokens);
  }

  static bool _isDisabled(AmeerApiException e) =>
      e.status == 403 && e.code == 'account_disabled';

  AmeerSignedOutException _endWith(String code) =>
      _signedOut ??= AmeerSignedOutException(code);

  Future<void> _refreshAfter(String usedAccess) {
    if (_tokens.accessToken != usedAccess) return Future.value();
    return _refreshing ??= _refresh().whenComplete(() => _refreshing = null);
  }

  Future<void> _refresh() async {
    final until = _rateLimitedUntil;
    if (until != null && _now().isBefore(until)) {
      throw AmeerApiException(
        status: 429,
        code: 'rate_limited',
        retryable: true,
        retryAfter: until.difference(_now()),
      );
    }
    final refreshToken = _tokens.refreshToken;
    final started = _now();
    for (var attempt = 0; ; attempt++) {
      final AmeerTokens fresh;
      try {
        refreshCount++;
        fresh = await api.refresh(refreshToken);
      } on AmeerApiException catch (e) {
        debugPrint('[ameer] refresh failed: $e');
        if (e.status == 401 || e.status == 403) throw _endWith(e.code);
        if (e.status == 429) {
          _rateLimitedUntil = _now().add(
            e.retryAfter ?? const Duration(seconds: 30),
          );
          rethrow;
        }
        // Lost response: AMEER replays the same new pair for the same
        // refresh token within 30 s. This is the only re-send of a refresh
        // token, and only inside that window.
        if (e.isNetwork &&
            attempt < networkRetryDelays.length &&
            _now().add(networkRetryDelays[attempt]).difference(started) <
                replayWindow) {
          await _delay(networkRetryDelays[attempt]);
          continue;
        }
        rethrow;
      }
      if (_closed) {
        // Signed out while the refresh was on the wire: the new pair is
        // dropped (neither kept nor stored).
        throw _endWith('signed_out');
      }
      await _adopt(fresh.withUser(_tokens.user));
      debugPrint(
        '[ameer] refresh ok (attempt ${attempt + 1}); rotated pair '
        'persisted',
      );
      return;
    }
  }

  /// The spent refresh token is gone from memory and storage before any
  /// further call: the new pair replaces it in both. If storage cannot be
  /// written, the stored (spent) pair is deleted instead, so a restart signs
  /// in again rather than replaying it.
  Future<void> _adopt(AmeerTokens next) async {
    if (_closed) return;
    _tokens = next;
    try {
      await store.write(next);
    } on Object catch (e) {
      debugPrint(
        '[ameer] storing the rotated session failed: '
        '${e.runtimeType}; removing the spent one',
      );
      try {
        await store.clear();
      } on Object {
        // Nothing else can be done; memory holds the live pair.
      }
    }
  }
}
