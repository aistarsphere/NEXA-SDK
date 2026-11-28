// ignore_for_file: deprecated_member_use, unnecessary_import

import 'package:flutter_test/flutter_test.dart';
import 'package:legacy_consumer/legacy_host.dart';
import 'package:nexa_core/nexa_core.dart';
import 'package:nexa_sdk/nexa_sdk.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart' as ss;

void main() {
  tearDown(() async {
    if (legacyInitialized) await legacyInstance.dispose();
  });

  test('old names are the new types', () {
    expect(NexaClient, ss.StarSphereClient);
    expect(NexaConfig, ss.StarSphereConfig);
    expect(NexaAuthProvider, ss.StarSphereAuthProvider);
    expect(legacyConfig(), isA<ss.StarSphereConfig>());
    expect(legacySymbols(), hasLength(7));
  });

  test('a pre-rename host initialises, chats and disposes', () async {
    final auth = LegacyAuthProvider();
    final client = await startLegacy(auth);
    expect(identical(legacyInstance, client), isTrue);
    expect(identical(ss.StarSphere.instance, client), isTrue);
    final handle = await client.startSession();
    expect(handle.sessionId.value, isNotEmpty);
    expect(auth.issued, 1);
    // New API is reachable from the old import as well.
    await client.signOut();
    expect(client.authState.value, StarSphereAuthState.signedOut);
    await client.dispose();
    expect(legacyInitialized, isFalse);
  });

  test('the old fonts package name resolves to the new one', () {
    expect(legacySymbols().last, 'star_sphere_ui');
  });
}
