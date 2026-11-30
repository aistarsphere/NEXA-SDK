// ARCH-06: a shared asset without a server file name gets a neutral name
// (no brand name in a file the user sees in the share sheet).
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

final class _FakeShare implements NexaShareSheet {
  final shared = <String>[];

  @override
  Future<String> share({
    String? text,
    Uri? uri,
    List<String> filePaths = const [],
  }) async {
    shared.addAll(filePaths);
    return 'shared';
  }
}

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('asset_share_name');
    SdkTempFiles.root = root;
  });
  tearDown(() {
    SdkTempFiles.root = null;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  Future<String> sharedName(WidgetTester tester, NexaAssetRef asset) async {
    final share = _FakeShare();
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: StarSphereAssetView(
            asset: asset,
            bytes: (_) async => Uint8List.fromList([1, 2, 3]),
            share: share,
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(Key('labeeb_asset_menu_${asset.id}')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share'));
    // The menu closes (frames), then real file work runs (same pattern as
    // the audio tile test): alternate the two until the file was shared.
    for (var i = 0; i < 50 && share.shared.isEmpty; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
    }
    return share.shared.single.split('/').last;
  }

  testWidgets('no server file name: file_<id>.<ext>', (tester) async {
    final name = await sharedName(
      tester,
      const NexaAssetRef(id: 'ast_1', mime: 'application/pdf'),
    );
    expect(name, 'file_ast_1.pdf');
  });

  testWidgets('a server file name is kept', (tester) async {
    final name = await sharedName(
      tester,
      const NexaAssetRef(
        id: 'ast_2',
        mime: 'application/pdf',
        filename: 'report.pdf',
      ),
    );
    expect(name, 'report.pdf');
  });

  testWidgets('nothing usable in the name: neutral fallback', (tester) async {
    final name = await sharedName(
      tester,
      const NexaAssetRef(id: 'ast_3', mime: 'text/plain', filename: '..'),
    );
    expect(name, 'file.txt');
  });
}
