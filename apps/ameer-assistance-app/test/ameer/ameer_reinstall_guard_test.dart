// AUTH-03: on iOS and macOS the Keychain keeps the AMEER session when the
// app is deleted. A fresh install (no installation marker in the app's
// support directory) must not start signed in as the earlier user.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_reinstall_guard.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _leftover = AmeerTokens(
  accessToken: 'acc_old',
  refreshToken: 'amr_old',
  user: AmeerUser(id: 'usr_old'),
);

final class _FailingClear extends InMemoryAmeerSessionStore {
  _FailingClear(super.tokens);
  bool fail = true;

  @override
  Future<void> clear() async {
    if (fail) throw StateError('keychain');
    await super.clear();
  }
}

void main() {
  late Directory support;
  late File marker;

  setUp(() {
    support = Directory.systemTemp.createTempSync('ameer_reinstall');
    marker = File('${support.path}/star_sphere_installation_id');
  });
  tearDown(() => support.deleteSync(recursive: true));

  ReinstallGuardedSessionStore guarded(
    AmeerSessionStore inner, {
    bool keychainSurvivesUninstall = true,
  }) => ReinstallGuardedSessionStore(
    inner,
    marker: marker,
    keychainSurvivesUninstall: keychainSurvivesUninstall,
  );

  test('fresh install with a session left in the Keychain: cleared before '
      'the first read', () async {
    final inner = InMemoryAmeerSessionStore(_leftover);

    expect(await guarded(inner).read(), isNull);
    expect(inner.tokens, isNull);
    expect(marker.existsSync(), isTrue);
  });

  test('upgrade (the marker of an existing install is there): the session '
      'is kept', () async {
    marker.writeAsStringSync('ins_AAAAAAAAAAAAAAAAAAAAAA');
    final inner = InMemoryAmeerSessionStore(_leftover);

    expect(await guarded(inner).read(), same(_leftover));
    expect(marker.readAsStringSync(), 'ins_AAAAAAAAAAAAAAAAAAAAAA');
  });

  test('Android (storage is deleted with the app): untouched, and no '
      'marker is created', () async {
    final inner = InMemoryAmeerSessionStore(_leftover);

    final store = guarded(inner, keychainSurvivesUninstall: false);
    expect(await store.read(), same(_leftover));
    expect(marker.existsSync(), isFalse);
  });

  test('a sign-in after the fresh-install check survives the next launch, '
      'also when no SDK client was ever created', () async {
    final inner = InMemoryAmeerSessionStore(_leftover);
    final first = guarded(inner);
    expect(await first.read(), isNull);
    const fresh = AmeerTokens(accessToken: 'acc_new', refreshToken: 'amr_new');
    await first.write(fresh);

    // Next launch: a new guard over the same Keychain and directory.
    expect(await guarded(inner).read(), same(fresh));
  });

  test('the leftover is checked once per launch, not on every read', () async {
    final inner = InMemoryAmeerSessionStore();
    final store = guarded(inner);
    expect(await store.read(), isNull);
    marker.deleteSync();
    await store.write(_leftover);

    expect(await store.read(), same(_leftover));
  });

  test('a clear that fails never hands out the leftover session; the next '
      'read tries again', () async {
    final inner = _FailingClear(_leftover);
    final store = guarded(inner);

    await expectLater(store.read(), throwsStateError);
    expect(marker.existsSync(), isFalse);

    inner.fail = false;
    expect(await store.read(), isNull);
    expect(marker.existsSync(), isTrue);
  });

  test('the empty marker does not break the installation id: the SDK '
      'writes a real one into it', () async {
    await guarded(InMemoryAmeerSessionStore(_leftover)).read();
    expect(marker.readAsStringSync(), isEmpty);

    final installation = await NexaInstallation.load(
      FileInstallationIdStore(marker),
    );

    expect(NexaInstallation.isValid(installation.id), isTrue);
    expect(marker.readAsStringSync(), installation.id);
  });

  test('write and clear go to the wrapped store', () async {
    marker.writeAsStringSync('ins_AAAAAAAAAAAAAAAAAAAAAA');
    final inner = InMemoryAmeerSessionStore();
    final store = guarded(inner);

    await store.write(_leftover);
    expect(inner.tokens, same(_leftover));
    await store.clear();
    expect(inner.tokens, isNull);
  });
}
