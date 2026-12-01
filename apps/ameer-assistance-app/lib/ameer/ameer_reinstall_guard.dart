import 'dart:io';

import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';

/// Whether this platform keeps secure storage when the app is deleted.
/// iOS and macOS Keychain items survive an uninstall; Android deletes the
/// app's storage with the app (and excludes it from backup).
bool get keychainSurvivesUninstall => Platform.isIOS || Platform.isMacOS;

/// AUTH-03: a session left in the Keychain by an earlier install must not
/// sign the next person in. Before the first read of a launch, when
/// [marker] (a file in the app's support directory, deleted with the app)
/// is missing, the wrapped store is cleared and the marker is created.
///
/// [marker] is the SDK's installation id file, which installs that ever
/// reached the signed-in app already have: an upgrade keeps its session.
/// It is created empty here; the SDK writes the id into it later.
///
/// A clear that fails throws from [read]: the leftover session is never
/// returned, and the next read tries again.
final class ReinstallGuardedSessionStore implements AmeerSessionStore {
  ReinstallGuardedSessionStore(
    this._inner, {
    required this.marker,
    required this.keychainSurvivesUninstall,
  });

  final AmeerSessionStore _inner;
  final File marker;
  final bool keychainSurvivesUninstall;
  bool _checked = false;

  Future<void> _check() async {
    if (_checked) return;
    if (keychainSurvivesUninstall && !marker.existsSync()) {
      await _inner.clear();
      await marker.create(recursive: true);
    }
    _checked = true;
  }

  @override
  Future<AmeerTokens?> read() async {
    await _check();
    return _inner.read();
  }

  @override
  Future<void> write(AmeerTokens tokens) => _inner.write(tokens);

  @override
  Future<void> clear() => _inner.clear();
}
