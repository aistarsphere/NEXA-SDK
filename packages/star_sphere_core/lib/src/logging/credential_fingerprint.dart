import 'dart:convert';

import 'package:crypto/crypto.dart';

/// A safe fingerprint of a credential for diagnostics: the first 8 hex
/// digits of its SHA-256. It cannot be turned back into the credential and
/// lets logs show whether two stages hold the same token. Never log the
/// credential itself.
String credentialFingerprint(String token) =>
    sha256.convert(utf8.encode(token)).toString().substring(0, 8);
