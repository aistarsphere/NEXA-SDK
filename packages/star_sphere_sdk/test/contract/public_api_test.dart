// The public surface an unrelated host app sees through
// `package:star_sphere_sdk/star_sphere_sdk.dart` alone: client-neutral names,
// the deprecated `Labeeb*` aliases still resolving to the same types, and no
// client-branded declaration left in the SDK sources.
// ignore_for_file: deprecated_member_use, deprecated_member_use_from_same_package
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

Directory _packages() {
  var dir = Directory.current.absolute;
  while (!Directory('${dir.path}/packages/star_sphere_sdk').existsSync()) {
    dir = dir.parent;
  }
  return Directory('${dir.path}/packages');
}

void main() {
  test('one import gives init, auth, chat, voice, history and errors', () {
    // Compile-time check: every type below comes from the single barrel.
    final types = <Type>[
      StarSphere,
      StarSphereClient,
      StarSphereConfig,
      StarSphereAuthProvider,
      SessionCredential,
      StarSphereSignedOutException,
      StarSphereAuthState,
      StarSphereChat,
      ChatState,
      ChatConnection,
      NexaVoiceController,
      NexaVoiceState,
      NexaVoiceOptions,
      NexaHistoryOptions,
      StarSphereConversationPage,
      StarSphereMessagePage,
      StarSphereSdkClient,
      StarSphereToolCallController,
      StarSphereTools,
      NexaException,
      AuthenticationException,
      NexaLifecycleEvent,
      NexaOverrides,
      NexaPermissionHandler,
    ];
    expect(types, hasLength(24));
  });

  test('deprecated Labeeb* aliases are the same types', () {
    expect(LabeebToolCallController, StarSphereToolCallController);
    expect(LabeebTools, StarSphereTools);
    expect(LabeebSdkClient, StarSphereSdkClient);
    expect(LabeebConversationPage, StarSphereConversationPage);
    expect(LabeebPendingStore, StarSpherePendingStore);
    expect(LabeebToolCallCard, StarSphereToolCallCard);
    expect(LabeebLocalPhase.values, StarSphereLocalPhase.values);
    expect(labeebMaxUploadBytes, starSphereMaxUploadBytes);
    expect(identical(labeebDeviceTools, starSphereDeviceTools), isTrue);
    // Wire values did not move with the names.
    expect(StarSphereTools.location, 'device.location.get_current');
    expect(labeebContractId, 'labeeb.sdk/1');
  });

  test('no client-branded declaration outside the deprecated aliases', () {
    final declaration = RegExp(
      r'^\s*(?:abstract |final |base |sealed |interface |mixin )*'
      r'(?:class|enum|typedef|mixin|extension(?: type)?)\s+(Labeeb|Ameer)\w*',
      multiLine: true,
    );
    final offenders = <String>[];
    for (final pkg in _packages().listSync().whereType<Directory>()) {
      if (!pkg.path.split(Platform.pathSeparator).last.startsWith('star_')) {
        continue;
      }
      final lib = Directory('${pkg.path}/lib');
      if (!lib.existsSync()) continue;
      for (final f in lib.listSync(recursive: true).whereType<File>()) {
        if (!f.path.endsWith('.dart')) continue;
        if (f.path.contains('${Platform.pathSeparator}compat')) continue;
        final text = f.readAsStringSync();
        for (final m in declaration.allMatches(text)) {
          offenders.add('${f.path}: ${m.group(0)!.trim()}');
        }
      }
    }
    expect(offenders, isEmpty);
  });
}
