import 'dart:async';
import 'dart:convert';
import 'dart:io' show HttpDate, IOException;

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// An AMEER Backend error (`{"error": {"code", "message", "retryable"}}`),
/// or a request that got no response ([status] null: network, timeout).
///
/// Never carries a token; [toString] has the status and code only.
final class AmeerApiException implements Exception {
  const AmeerApiException({
    required this.status,
    required this.code,
    this.retryable = false,
    this.retryAfter,
  });

  /// No response (connection failed or timed out).
  const AmeerApiException.network()
    : status = null,
      code = 'network',
      retryable = true,
      retryAfter = null;

  final int? status;
  final String code;
  final bool retryable;

  /// From `Retry-After` (seconds or an HTTP date), when present.
  final Duration? retryAfter;

  bool get isNetwork => status == null;

  /// `503 star_sphere_unavailable` / `503 not_configured` on the token
  /// route: AMEER works, the assistant does not (yet).
  bool get assistantUnavailable =>
      status == 503 &&
      (code == 'star_sphere_unavailable' || code == 'not_configured');

  @override
  String toString() => 'AmeerApiException(${status ?? 'no response'} $code)';
}

/// AMEER user basics (`user` of the auth responses, or `GET /v1/me`).
final class AmeerUser {
  const AmeerUser({
    required this.id,
    this.displayName,
    this.email,
    this.picture,
  });

  factory AmeerUser.fromJson(Map<String, Object?> j) => AmeerUser(
    id: j['id']! as String,
    displayName: j['display_name'] as String?,
    email: j['email'] as String?,
    picture: j['picture'] as String?,
  );

  final String id;
  final String? displayName;
  final String? email;
  final String? picture;

  Map<String, Object?> toJson() => {
    'id': id,
    'display_name': displayName,
    'email': email,
    'picture': picture,
  };
}

/// One AMEER device session: the access token (15 min) and the rotated
/// refresh token (30 days). Persisted in secure storage only.
final class AmeerTokens {
  const AmeerTokens({
    required this.accessToken,
    required this.refreshToken,
    this.user,
  });

  factory AmeerTokens.fromJson(Map<String, Object?> j) => AmeerTokens(
    accessToken: j['access_token']! as String,
    refreshToken: j['refresh_token']! as String,
    user: switch (j['user']) {
      final Map<String, Object?> u => AmeerUser.fromJson(u),
      _ => null,
    },
  );

  final String accessToken;
  final String refreshToken;
  final AmeerUser? user;

  AmeerTokens withUser(AmeerUser? u) => AmeerTokens(
    accessToken: accessToken,
    refreshToken: refreshToken,
    user: u ?? user,
  );

  Map<String, Object?> toJson() => {
    'access_token': accessToken,
    'refresh_token': refreshToken,
    'user': user?.toJson(),
  };

  @override
  String toString() => 'AmeerTokens(user: ${user?.id != null})';
}

/// `POST /v1/me/star-sphere/session-token`: the SDK credential plus the
/// application and gateway the SDK uses.
final class AmeerStarSphereGrant {
  const AmeerStarSphereGrant({
    required this.token,
    required this.expiresAt,
    required this.scopes,
    required this.applicationId,
    required this.baseUrl,
  });

  factory AmeerStarSphereGrant.fromJson(Map<String, Object?> j) =>
      AmeerStarSphereGrant(
        token: j['token']! as String,
        expiresAt: DateTime.parse(j['expires_at']! as String),
        scopes: Set<String>.from(j['scopes']! as List),
        applicationId: j['application_id']! as String,
        baseUrl: Uri.parse(j['base_url']! as String),
      );

  final String token;
  final DateTime expiresAt;
  final Set<String> scopes;
  final String applicationId;
  final Uri baseUrl;

  @override
  String toString() => 'AmeerStarSphereGrant($applicationId, $expiresAt)';
}

/// Dev-tools builds (profile/release with NEXA_DEV_TOOLS) log the method,
/// path and status of each call too (never headers, bodies or tokens).
const bool _qaLog = bool.fromEnvironment('NEXA_DEV_TOOLS');

/// HTTP client for AMEER Backend API v1. Stateless: token handling and
/// renewal live in `AmeerAuthSession`. Never logs requests or tokens.
final class AmeerApi {
  AmeerApi({
    required this.baseUri,
    http.Client? client,
    this.timeout = const Duration(seconds: 15),
    DateTime Function()? now,
  }) : _http = client ?? http.Client(),
       _now = now ?? DateTime.now;

  final Uri baseUri;
  final Duration timeout;
  final http.Client _http;
  final DateTime Function() _now;

  /// `POST /v1/auth/google`: the Google ID token is sent here and nowhere
  /// else.
  Future<AmeerTokens> signInWithGoogle(String idToken) async => _tokens(
    await _send('POST', '/v1/auth/google', body: {'id_token': idToken}),
  );

  /// `POST /v1/auth/refresh`: a rotated pair; replace both.
  Future<AmeerTokens> refresh(String refreshToken) async => _tokens(
    await _send(
      'POST',
      '/v1/auth/refresh',
      body: {'refresh_token': refreshToken},
    ),
  );

  /// `POST /v1/auth/logout` (204, idempotent, accepts an expired access
  /// token).
  Future<void> logout(String accessToken) async {
    await _send('POST', '/v1/auth/logout', bearer: accessToken, body: const {});
  }

  /// `GET /v1/me`.
  Future<AmeerUser> me(String accessToken) async {
    final body = await _send('GET', '/v1/me', bearer: accessToken);
    return _decode(() => AmeerUser.fromJson(body!));
  }

  /// `POST /v1/me/star-sphere/session-token`.
  Future<AmeerStarSphereGrant> starSphereSessionToken(
    String accessToken, {
    String? locale,
    String? tz,
  }) async {
    final body = await _send(
      'POST',
      '/v1/me/star-sphere/session-token',
      bearer: accessToken,
      body: {'locale': ?locale, 'tz': ?tz},
    );
    return _decode(() => AmeerStarSphereGrant.fromJson(body!));
  }

  /// Any other AMEER route (notifications, push devices): the JSON object
  /// of a 2xx answer (null when empty), else [AmeerApiException].
  Future<Map<String, Object?>?> send(
    String method,
    String path, {
    String? bearer,
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) => _send(method, path, bearer: bearer, body: body, query: query);

  void close() => _http.close();

  AmeerTokens _tokens(Map<String, Object?>? body) =>
      _decode(() => AmeerTokens.fromJson(body!));

  /// A 2xx body without the documented shape: transient.
  T _decode<T>(T Function() read) {
    try {
      return read();
    } on Object {
      throw const AmeerApiException(
        status: 200,
        code: 'invalid_response',
        retryable: true,
      );
    }
  }

  Uri _uri(String path, [Map<String, String>? query]) {
    final base = baseUri.path.endsWith('/')
        ? baseUri.path.substring(0, baseUri.path.length - 1)
        : baseUri.path;
    return baseUri.replace(
      path: '$base$path',
      queryParameters: query == null || query.isEmpty ? null : query,
    );
  }

  Future<Map<String, Object?>?> _send(
    String method,
    String path, {
    String? bearer,
    Map<String, Object?>? body,
    Map<String, String>? query,
  }) async {
    final request = http.Request(method, _uri(path, query))
      ..headers['Accept'] = 'application/json';
    if (bearer != null) request.headers['Authorization'] = 'Bearer $bearer';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await http.Response.fromStream(
        await _http.send(request).timeout(timeout),
      ).timeout(timeout);
    } on TimeoutException {
      if (kDebugMode || _qaLog) debugPrint('[ameer] $method $path -> timeout');
      throw const AmeerApiException.network();
    } on IOException catch (e) {
      // Socket, TLS handshake, HTTP protocol errors.
      if (kDebugMode || _qaLog) {
        debugPrint('[ameer] $method $path -> ${e.runtimeType}');
      }
      throw const AmeerApiException.network();
    } on http.ClientException catch (e) {
      if (kDebugMode || _qaLog) {
        debugPrint('[ameer] $method $path -> ${e.runtimeType}');
      }
      throw const AmeerApiException.network();
    }
    final status = response.statusCode;
    if (kDebugMode || _qaLog) debugPrint('[ameer] $method $path -> $status');
    if (status >= 200 && status < 300) {
      if (response.body.isEmpty) return null;
      try {
        return jsonDecode(response.body) as Map<String, Object?>;
      } on Object {
        throw AmeerApiException(
          status: status,
          code: 'invalid_response',
          retryable: true,
        );
      }
    }
    throw _error(response);
  }

  AmeerApiException _error(http.Response r) {
    var code = 'http_${r.statusCode}';
    bool? retryable;
    try {
      final e = (jsonDecode(r.body) as Map<String, Object?>)['error'];
      if (e is Map<String, Object?>) {
        code = (e['code'] as String?) ?? code;
        retryable = e['retryable'] as bool?;
      }
    } on Object {
      // Not the documented error shape (proxy page, empty body).
    }
    return AmeerApiException(
      status: r.statusCode,
      code: code,
      retryable: retryable ?? (r.statusCode == 429 || r.statusCode >= 500),
      retryAfter: _retryAfter(r.headers['retry-after']),
    );
  }

  Duration? _retryAfter(String? value) {
    if (value == null) return null;
    final seconds = int.tryParse(value.trim());
    if (seconds != null) return Duration(seconds: seconds < 0 ? 0 : seconds);
    try {
      final at = HttpDate.parse(value);
      final d = at.difference(_now().toUtc());
      return d.isNegative ? Duration.zero : d;
    } on Object {
      return null;
    }
  }
}
