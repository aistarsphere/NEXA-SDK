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
  AmeerAuthProvider(this.session, {String? Function()? locale})
    : _locale = locale ?? (() => null);

  final AmeerAuthSession session;
  final String? Function() _locale;

  AmeerStarSphereGrant? _first;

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
    return SessionCredential(
      token: grant.token,
      expiresAt: grant.expiresAt,
      scopes: grant.scopes,
    );
  }

  Future<AmeerStarSphereGrant> _mint() async {
    try {
      return await session.authorized(
        (access) =>
            session.api.starSphereSessionToken(access, locale: _locale()),
      );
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
