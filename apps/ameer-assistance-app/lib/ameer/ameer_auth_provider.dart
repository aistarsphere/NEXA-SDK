import 'package:flutter/foundation.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_session.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The app's [StarSphereAuthProvider] in AMEER mode: AMEER Backend mints the
/// short-lived, user-scoped Star Sphere token
/// (`POST /v1/me/star-sphere/session-token`). The app never holds a Star
/// Sphere client key.
///
/// * [prefetch] once before `StarSphere.initialize`: the response also says
///   which application and gateway the SDK uses; its credential is handed
///   to the SDK first.
/// * `401` → refresh once → retry ([AmeerAuthSession]); a refresh answering
///   `401`/`403`, or any `403` here (`account_disabled`, `subject_blocked`),
///   throws [StarSphereSignedOutException].
/// * Everything else (`429`, `5xx`, `503 star_sphere_unavailable`, no
///   network) is thrown as an [AmeerApiException]: transient, the SDK
///   retries.
final class AmeerAuthProvider implements StarSphereAuthProvider {
  AmeerAuthProvider(
    this.session, {
    String? Function()? locale,
    this.onIdentityChanged,
  }) : _locale = locale ?? (() => null);

  final AmeerAuthSession session;
  final String? Function() _locale;

  /// Called when a renewed grant names another application or gateway than
  /// the one the SDK client was created for ([bind]). The client must be
  /// re-created: its `X-Nexa-App-Id` would no longer match the token
  /// (`403 application_mismatch`).
  final void Function(AmeerStarSphereGrant grant)? onIdentityChanged;

  AmeerStarSphereGrant? _first;
  String? _boundApplicationId;
  Uri? _boundBaseUrl;

  /// Records the application and gateway the SDK client was created with.
  void bind(AmeerStarSphereGrant grant) {
    _boundApplicationId = grant.applicationId;
    _boundBaseUrl = grant.baseUrl;
  }

  /// The reason of the last signed-out answer (diagnostics and the
  /// "account disabled" message).
  String? signedOutReason;

  /// Mints the first token; the app reads `applicationId` and `baseUrl`.
  Future<AmeerStarSphereGrant> prefetch() async => _first = await _mint();

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    final first = _first;
    _first = null;
    final grant =
        first != null &&
            first.expiresAt.isAfter(
              DateTime.now().toUtc().add(const Duration(minutes: 1)),
            )
        ? first
        : await _mint();
    final app = _boundApplicationId;
    if (app != null &&
        (grant.applicationId != app || grant.baseUrl != _boundBaseUrl)) {
      // Never hand the SDK a token for another application: it would send
      // it with the old application id. Transient for the SDK; the app
      // re-creates the client with the new identity.
      onIdentityChanged?.call(grant);
      throw const AmeerIdentityChangedException();
    }
    debugPrint(
      '[ameer] credential to SDK fp=${credentialFingerprint(grant.token)} '
      'source=${identical(grant, first) ? 'prefetched' : 'minted'}',
    );
    return SessionCredential(
      token: grant.token,
      expiresAt: grant.expiresAt,
      scopes: grant.scopes,
    );
  }

  Future<AmeerStarSphereGrant> _mint() async {
    try {
      final grant = await session.authorized(
        (access) =>
            session.api.starSphereSessionToken(access, locale: _locale()),
      );
      // Which token AMEER handed out (fingerprint only, never the token).
      debugPrint(
        '[ameer] star-sphere grant fp=${credentialFingerprint(grant.token)} '
        'expires_in=${grant.expiresAt.difference(DateTime.now().toUtc()).inSeconds}s',
      );
      return grant;
    } on AmeerSignedOutException catch (e) {
      throw _signedOut(e.code);
    } on AmeerApiException catch (e) {
      if (e.status == 403) throw _signedOut(e.code);
      rethrow;
    }
  }

  StarSphereSignedOutException _signedOut(String code) {
    signedOutReason = code;
    return StarSphereSignedOutException(code);
  }

  @override
  String toString() => 'AmeerAuthProvider()';
}

/// A renewed grant is for another application or gateway than the running
/// SDK client (transient: the client is being re-created).
final class AmeerIdentityChangedException implements Exception {
  const AmeerIdentityChangedException();

  @override
  String toString() => 'AmeerIdentityChangedException()';
}
