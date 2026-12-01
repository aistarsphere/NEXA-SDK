// FX-12 (AUTH-07) with the owner decision of 2026-12-01: device tools and
// attach actions do not leave behind the temporary copy the SDK's own
// picker or camera made. A file a host picker or camera session returned
// is the host's and is never deleted, also inside the app's cache or
// temporary directory.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// A picker as a host would supply one: its files are the host's.
final class _Images implements NexaImagePicker {
  _Images(this.path);
  final String? path;
  @override
  Future<String?> pickFromLibrary() async => path;
}

final class _Files implements NexaFilePicker {
  _Files(this.file);
  final PickedFile? file;
  @override
  Future<PickedFile?> pickFile() async => file;
}

/// What the SDK's own `PluginImagePicker` / `PluginFilePicker` /
/// `PluginCameraSession` do with the copy the plugin made: register it.
String _sdkCopy(File f) => NexaMediaStore.markOwnedTemporary(f.path);

/// A camera session that "captures" [path]. [sdk]: as the SDK's own
/// session does (the capture is registered); otherwise a host session.
final class _Camera implements NexaCameraSession {
  _Camera(this.path, {required this.sdk});
  final String path;
  final bool sdk;
  @override
  Future<void> open() async {}
  @override
  Widget buildPreview(BuildContext context) => const SizedBox.expand();
  @override
  Future<String> takePicture() async =>
      sdk ? NexaMediaStore.markOwnedTemporary(path) : path;
  @override
  Future<void> close() async {}
}

/// A 1x1 PNG (the camera review decodes the capture).
const _png = <int>[
  137,
  80,
  78,
  71,
  13,
  10,
  26,
  10,
  0,
  0,
  0,
  13,
  73,
  72,
  68,
  82,
  0,
  0,
  0,
  1,
  0,
  0,
  0,
  1,
  8,
  6,
  0,
  0,
  0,
  31,
  21,
  196,
  137,
  0,
  0,
  0,
  13,
  73,
  68,
  65,
  84,
  120,
  218,
  99,
  100,
  96,
  248,
  95,
  15,
  0,
  2,
  135,
  1,
  128,
  235,
  71,
  186,
  146,
  0,
  0,
  0,
  0,
  73,
  69,
  78,
  68,
  174,
  66,
  96,
  130,
];

NexaToolCall _call(String tool) => NexaToolCall.fromJson({
  'tool_call_id': 'tc_1',
  'tool': tool,
  'side': 'client',
  'arguments': const <String, Object?>{},
  'status': 'awaiting_client',
  'approval_required': true,
  'asynchronous': false,
})!;

void main() {
  late Directory base;
  late Directory temp;
  late Directory elsewhere;
  late List<String> uploads;
  Object? uploadFailure;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('picked_source_test');
    temp = Directory('${base.path}/cache')..createSync();
    elsewhere = Directory('${base.path}/documents')..createSync();
    NexaMediaStore.temporaryRoots = [temp];
    uploads = [];
    uploadFailure = null;
  });

  tearDown(() async {
    NexaMediaStore.temporaryRoots = null;
    NexaMediaStore.forgetOwnedTemporaries();
    if (base.existsSync()) await base.delete(recursive: true);
  });

  File make(Directory dir, String name) =>
      File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3]);

  StarSphereToolRunContext ctx([BuildContext? context]) =>
      StarSphereToolRunContext(
        context: context,
        upload: (bytes, mime, name) async {
          final failure = uploadFailure;
          if (failure != null) throw failure;
          uploads.add(name ?? '');
          return 'ast_1';
        },
        download: (_) async => Uint8List(0),
      );

  Future<BuildContext> pumpHost(WidgetTester tester) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: Builder(
            builder: (c) {
              context = c;
              return const SizedBox.expand();
            },
          ),
        ),
      ),
    );
    return context;
  }

  /// Pumps until [done] (file work runs in real time).
  Future<void> settle(WidgetTester tester, bool Function() done) async {
    for (var i = 0; i < 50 && !done(); i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 10)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(done(), isTrue);
  }

  group('device.photo.pick', () {
    test('the SDK picker copy is deleted after the upload', () async {
      final copy = make(temp, 'photo.jpg');
      final answer = await StarSpherePhotoPickTool(
        _Images(_sdkCopy(copy)),
      ).run(ctx(), _call(StarSphereTools.photoPick));
      expect(answer.toJson()['result'], {'asset_id': 'ast_1'});
      expect(uploads, ['photo.jpg']);
      expect(copy.existsSync(), isFalse);
    });

    test('the SDK picker copy is deleted when the upload fails', () async {
      final copy = make(temp, 'photo.jpg');
      uploadFailure = StateError('offline');
      await expectLater(
        StarSpherePhotoPickTool(
          _Images(_sdkCopy(copy)),
        ).run(ctx(), _call(StarSphereTools.photoPick)),
        throwsStateError,
      );
      expect(copy.existsSync(), isFalse);
    });

    test('a host picker\'s file in the cache directory is kept, after an '
        'upload and after a failed one', () async {
      final hostFile = make(temp, 'photo.jpg');
      final tool = StarSpherePhotoPickTool(_Images(hostFile.path));
      await tool.run(ctx(), _call(StarSphereTools.photoPick));
      expect(uploads, ['photo.jpg']);
      expect(hostFile.existsSync(), isTrue);
      uploadFailure = StateError('offline');
      await expectLater(
        tool.run(ctx(), _call(StarSphereTools.photoPick)),
        throwsStateError,
      );
      expect(hostFile.existsSync(), isTrue);
    });

    test('a file outside the temporary directories is kept, even when '
        'marked as an SDK copy', () async {
      final original = make(elsewhere, 'photo.jpg');
      await StarSpherePhotoPickTool(
        _Images(_sdkCopy(original)),
      ).run(ctx(), _call(StarSphereTools.photoPick));
      expect(uploads, ['photo.jpg']);
      expect(original.existsSync(), isTrue);
    });
  });

  group('device.file.pick', () {
    Future<NexaToolCallAnswer> pick(String path, String name) =>
        StarSphereFilePickTool(
          _Files((path: path, name: name, size: 3)),
        ).run(ctx(), _call(StarSphereTools.filePick));

    test('the SDK picker copy is deleted after the upload', () async {
      final copy = make(temp, 'bill.pdf');
      await pick(_sdkCopy(copy), 'bill.pdf');
      expect(uploads, ['bill.pdf']);
      expect(copy.existsSync(), isFalse);
    });

    test(
      'a refused type: the SDK picker copy is deleted, nothing uploaded',
      () async {
        final copy = make(temp, 'x.exe');
        final answer = await pick(_sdkCopy(copy), 'x.exe');
        expect(
          answer.toJson()['error'],
          containsPair('code', 'unsupported_media_type'),
        );
        expect(uploads, isEmpty);
        expect(copy.existsSync(), isFalse);
      },
    );

    test('a host picker\'s file in the cache directory is kept (uploaded '
        'or refused)', () async {
      final hostFile = make(temp, 'bill.pdf');
      final refused = make(temp, 'x.exe');
      await pick(hostFile.path, 'bill.pdf');
      await pick(refused.path, 'x.exe');
      expect(uploads, ['bill.pdf']);
      expect(hostFile.existsSync(), isTrue);
      expect(refused.existsSync(), isTrue);
    });

    test('a file outside the temporary directories is kept', () async {
      final original = make(elsewhere, 'bill.pdf');
      await pick(original.path, 'bill.pdf');
      expect(original.existsSync(), isTrue);
    });
  });

  group('device.camera.capture', () {
    Future<void> capture(
      WidgetTester tester,
      File photo, {
      required bool sdk,
    }) async {
      final context = await pumpHost(tester);
      var done = false;
      unawaited(
        StarSphereCameraTool(
          sessionFactory: () => _Camera(photo.path, sdk: sdk),
        ).run(ctx(context), _call(StarSphereTools.camera)).then((_) {
          done = true;
        }),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nexa_camera_shutter')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nexa_camera_use')));
      await settle(tester, () => done);
      expect(uploads, hasLength(1));
    }

    testWidgets('the SDK camera capture is deleted after the upload', (
      tester,
    ) async {
      final photo = make(temp, 'CAP_1.jpg')..writeAsBytesSync(_png);
      await capture(tester, photo, sdk: true);
      expect(photo.existsSync(), isFalse);
    });

    testWidgets('a host camera session\'s file is kept', (tester) async {
      final photo = make(temp, 'host_capture.jpg')..writeAsBytesSync(_png);
      await capture(tester, photo, sdk: false);
      expect(photo.existsSync(), isTrue);
    });
  });

  group('attach from the composer', () {
    NexaDeviceActions actions({String? image, PickedFile? file}) =>
        NexaDeviceActions(
          options: NexaClientToolOptions(
            imagePicker: _Images(image),
            filePicker: _Files(file),
            mediaStore: NexaMediaStore(root: Directory('${base.path}/store')),
          ),
          media: NexaConversationMedia(),
        );

    test('a refused file: the SDK picker copy is deleted', () async {
      final copy = make(temp, 'x.exe');
      final a = actions(file: (path: _sdkCopy(copy), name: 'x.exe', size: 3));
      expect(await a.chooseFile(), 'unsupported_type');
      expect(copy.existsSync(), isFalse);
    });

    test('an accepted file: stored, the SDK picker copy is deleted', () async {
      final copy = make(temp, 'bill.pdf');
      final a = actions(
        file: (path: _sdkCopy(copy), name: 'bill.pdf', size: 3),
      );
      expect(await a.chooseFile(), isNull);
      expect(a.media.attachments, hasLength(1));
      expect(copy.existsSync(), isFalse);
    });

    test('a host picker\'s file in the cache directory is kept (refused '
        'or stored)', () async {
      final refused = make(temp, 'x.exe');
      final accepted = make(temp, 'bill.pdf');
      expect(
        await actions(
          file: (path: refused.path, name: 'x.exe', size: 3),
        ).chooseFile(),
        'unsupported_type',
      );
      final a = actions(file: (path: accepted.path, name: 'bill.pdf', size: 3));
      expect(await a.chooseFile(), isNull);
      expect(a.media.attachments, hasLength(1));
      expect(refused.existsSync(), isTrue);
      expect(accepted.existsSync(), isTrue);
    });

    testWidgets('an image cancelled at the preview: the SDK picker copy is '
        'deleted; a host picker\'s file and an original are kept', (
      tester,
    ) async {
      final context = await pumpHost(tester);
      for (final (dir, sdk, kept) in [
        (temp, true, false), // the SDK picker's copy
        (temp, false, true), // a host picker's file in the cache directory
        (elsewhere, true, true), // never outside the temporary directories
      ]) {
        final source = make(dir, 'p.jpg');
        var done = false;
        NexaAttachment? result;
        unawaited(
          actions(
            image: sdk ? _sdkCopy(source) : source.path,
          ).chooseImage(context).then((a) {
            result = a;
            done = true;
          }),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const Key('nexa_image_preview_cancel')));
        await settle(tester, () => done);
        expect(result, isNull);
        expect(source.existsSync(), kept, reason: '${dir.path} sdk=$sdk');
        if (source.existsSync()) source.deleteSync();
        NexaMediaStore.forgetOwnedTemporaries();
      }
    });
  });
}
