import 'dart:convert';
import 'dart:io';

import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// The production pattern: **your** backend mints the Star Sphere session
/// token; the app never holds a Star Sphere secret.
///
/// 1. The user signs in to your app with whatever you use (password, Google,
///    SSO, ...). That is your session, not the SDK's.
/// 2. Your backend authenticates that session, then calls the Star Sphere
///    Agent's token endpoint with your **server-side** integration secret
///    and returns a short-lived, user-scoped token to the app.
/// 3. The SDK calls [fetchSessionCredential] whenever it needs a token (first
///    request, shortly before expiry, once after a gateway 401).
///
/// Contract with the SDK:
/// * return a [SessionCredential] on success;
/// * throw [StarSphereSignedOutException] when your backend says the user is
///   signed out (401 after refreshing your own session, 403 for a disabled
///   account): the SDK stops renewing and closes chat and voice;
/// * throw anything else for a transient failure (offline, 5xx): the SDK
///   retries with back-off.
final class CompanyBackendAuthProvider implements StarSphereAuthProvider {
  CompanyBackendAuthProvider({
    required this.tokenEndpoint,
    required this.companySession,
  });

  /// Your backend's endpoint, e.g. `https://api.example.com/star-sphere/token`.
  final Uri tokenEndpoint;

  /// Returns your app's own session token for the signed-in user (from your
  /// auth layer / secure storage), or null when nobody is signed in.
  final Future<String?> Function() companySession;

  @override
  Future<SessionCredential> fetchSessionCredential() async {
    final session = await companySession();
    if (session == null) {
      throw const StarSphereSignedOutException('no_company_session');
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 10);
    try {
      final request = await client.postUrl(tokenEndpoint);
      request.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $session')
        ..contentType = ContentType.json;
      request.write('{}');
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      if (response.statusCode == HttpStatus.unauthorized ||
          response.statusCode == HttpStatus.forbidden) {
        throw StarSphereSignedOutException('http_${response.statusCode}');
      }
      if (response.statusCode != HttpStatus.ok) {
        throw HttpException('token endpoint answered ${response.statusCode}');
      }
      // Example response shape (yours may differ):
      // {"token": "...", "expires_at": "2026-01-01T00:00:00Z",
      //  "scopes": ["chat:session", "voice:session"]}
      final json = jsonDecode(body) as Map<String, Object?>;
      return SessionCredential(
        token: json['token']! as String,
        expiresAt: DateTime.parse(json['expires_at']! as String),
        scopes: {
          for (final s in (json['scopes'] as List<Object?>?) ?? const [])
            if (s is String) s,
        },
      );
    } finally {
      client.close();
    }
  }
}
