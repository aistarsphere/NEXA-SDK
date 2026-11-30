import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';

/// Why Google sign-in produced no ID token.
enum GoogleSignInFailure {
  /// The user closed the account picker.
  cancelled,

  /// Console or app configuration (package/SHA-1, bundle id, client ids).
  configuration,

  /// No UI / interrupted / no Google Play services: try again later.
  unavailable,

  /// Anything else.
  failed,
}

final class GoogleSignInFailed implements Exception {
  const GoogleSignInFailed(this.kind, [this.code]);
  final GoogleSignInFailure kind;

  /// The plugin's `GoogleSignInExceptionCode` name, when there was one.
  final String? code;

  @override
  String toString() => 'GoogleSignInFailed(${kind.name}, ${code ?? '-'})';
}

/// Google is used only at sign-in, to obtain the ID token that is sent to
/// `POST /v1/auth/google`; afterwards the AMEER refresh token is the
/// session.
abstract interface class GoogleIdTokens {
  /// Once at startup.
  Future<void> initialize();

  /// Shows the account picker; returns the Google **ID token**. Throws
  /// [GoogleSignInFailed].
  Future<String> signIn();

  /// Forgets the Google account on this device (so the picker shows again).
  Future<void> signOut();
}

/// google_sign_in 7.x. Android: Credential Manager with `serverClientId` =
/// the web client id (the token's `aud`). iOS: `GIDClientID` and
/// `GIDServerClientID` from Info.plist.
final class GoogleSignInIdTokens implements GoogleIdTokens {
  GoogleSignInIdTokens({required this.serverClientId});

  final String serverClientId;
  Future<void>? _init;

  @override
  Future<void> initialize() => _init ??= GoogleSignIn.instance
      .initialize(serverClientId: serverClientId)
      .catchError((Object e) {
        _init = null; // try again on the next sign-in
        throw e;
      });

  @override
  Future<String> signIn() async {
    try {
      await initialize();
      if (!GoogleSignIn.instance.supportsAuthenticate()) {
        throw const GoogleSignInFailed(GoogleSignInFailure.unavailable);
      }
      final account = await GoogleSignIn.instance.authenticate();
      final idToken = account.authentication.idToken;
      if (idToken == null || idToken.isEmpty) {
        throw const GoogleSignInFailed(
          GoogleSignInFailure.failed,
          'no_id_token',
        );
      }
      debugLogIdTokenClaims(idToken);
      return idToken;
    } on GoogleSignInException catch (e) {
      throw GoogleSignInFailed(switch (e.code) {
        GoogleSignInExceptionCode.canceled => GoogleSignInFailure.cancelled,
        GoogleSignInExceptionCode.clientConfigurationError ||
        GoogleSignInExceptionCode.providerConfigurationError =>
          GoogleSignInFailure.configuration,
        GoogleSignInExceptionCode.interrupted ||
        GoogleSignInExceptionCode.uiUnavailable =>
          GoogleSignInFailure.unavailable,
        _ => GoogleSignInFailure.failed,
      }, e.code.name);
    } on GoogleSignInFailed {
      rethrow;
    } on Object catch (e) {
      // Platform errors (e.g. no Google Play services).
      throw GoogleSignInFailed(
        GoogleSignInFailure.unavailable,
        e.runtimeType.toString(),
      );
    }
  }

  @override
  Future<void> signOut() async {
    await initialize();
    await GoogleSignIn.instance.signOut();
  }
}

/// Debug builds (and internal `NEXA_DEV_TOOLS` QA builds, never
/// distributed) only: prints the ID token's `aud`, `azp` and `iss` to check
/// the Google console setup. Never the token, never the user.
void debugLogIdTokenClaims(String idToken) {
  if (!kDebugMode && !const bool.fromEnvironment('NEXA_DEV_TOOLS')) return;
  final c = idTokenAudienceClaims(idToken);
  debugPrint(
    '[google] id token aud=${c['aud']} azp=${c['azp']} '
    'iss=${c['iss']}',
  );
}

/// `aud`, `azp` and `iss` of a JWT (nothing else is read).
Map<String, String?> idTokenAudienceClaims(String jwt) {
  try {
    final payload = jwt.split('.')[1];
    final json =
        jsonDecode(utf8.decode(base64Url.decode(base64Url.normalize(payload))))
            as Map<String, Object?>;
    String? s(String k) => switch (json[k]) {
      final String v => v,
      final List<Object?> v => v.join(','),
      _ => null,
    };
    return {'aud': s('aud'), 'azp': s('azp'), 'iss': s('iss')};
  } on Object {
    return const {'aud': null, 'azp': null, 'iss': null};
  }
}
