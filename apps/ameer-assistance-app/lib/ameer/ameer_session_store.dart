import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:nexa_example/ameer/ameer_api.dart';

/// Where the AMEER device session (access + refresh token, user basics)
/// is kept between launches.
abstract interface class AmeerSessionStore {
  /// The stored session, or null when there is none (or it is unreadable).
  Future<AmeerTokens?> read();

  /// Replaces the stored session (after sign-in and after every refresh).
  Future<void> write(AmeerTokens tokens);

  /// Deletes everything this app keeps in secure storage.
  Future<void> clear();
}

/// Keychain (iOS, this device only, after first unlock) / Android Keystore
/// backed storage. The Android shared-preferences files are excluded from
/// cloud backup (`res/xml/*backup*`): their keys never leave the device.
final class SecureAmeerSessionStore implements AmeerSessionStore {
  SecureAmeerSessionStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            iOptions: IOSOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
            mOptions: MacOsOptions(
              accessibility: KeychainAccessibility.first_unlock_this_device,
            ),
          );

  static const _key = 'ameer.session.v1';
  final FlutterSecureStorage _storage;

  @override
  Future<AmeerTokens?> read() async {
    final raw = await _storage.read(key: _key);
    if (raw == null) return null;
    try {
      return AmeerTokens.fromJson(jsonDecode(raw) as Map<String, Object?>);
    } on Object {
      // Unreadable (older format, corruption): no session, sign in again.
      await _storage.delete(key: _key);
      return null;
    }
  }

  @override
  Future<void> write(AmeerTokens tokens) =>
      _storage.write(key: _key, value: jsonEncode(tokens.toJson()));

  @override
  Future<void> clear() => _storage.deleteAll();
}

/// Tests and previews.
base class InMemoryAmeerSessionStore implements AmeerSessionStore {
  InMemoryAmeerSessionStore([this.tokens]);

  AmeerTokens? tokens;
  int writes = 0;

  @override
  Future<AmeerTokens?> read() async => tokens;

  @override
  Future<void> write(AmeerTokens t) async {
    writes++;
    tokens = t;
  }

  @override
  Future<void> clear() async => tokens = null;
}
