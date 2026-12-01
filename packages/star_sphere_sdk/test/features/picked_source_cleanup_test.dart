// FX-12 (AUTH-07): device tools and attach actions do not leave the copy a
// system picker or the camera made behind. A file outside the app's
// temporary directories (possibly the user's original) is never deleted.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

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
    if (base.existsSync()) await base.delete(recursive: true);
  });

  File make(Directory dir, String name) =>
      File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3]);

  StarSphereToolRunContext ctx() => StarSphereToolRunContext(
    upload: (bytes, mime, name) async {
      final failure = uploadFailure;
      if (failure != null) throw failure;
      uploads.add(name ?? '');
      return 'ast_1';
    },
    download: (_) async => Uint8List(0),
  );

  group('device.photo.pick', () {
    test('the picker copy is deleted after the upload', () async {
      final copy = make(temp, 'photo.jpg');
      final answer = await StarSpherePhotoPickTool(
        _Images(copy.path),
      ).run(ctx(), _call(StarSphereTools.photoPick));
      expect(answer.toJson()['result'], {'asset_id': 'ast_1'});
      expect(uploads, ['photo.jpg']);
      expect(copy.existsSync(), isFalse);
    });

    test('the picker copy is deleted when the upload fails', () async {
      final copy = make(temp, 'photo.jpg');
      uploadFailure = StateError('offline');
      await expectLater(
        StarSpherePhotoPickTool(
          _Images(copy.path),
        ).run(ctx(), _call(StarSphereTools.photoPick)),
        throwsStateError,
      );
      expect(copy.existsSync(), isFalse);
    });

    test('a file outside the temporary directories is kept', () async {
      final original = make(elsewhere, 'photo.jpg');
      await StarSpherePhotoPickTool(
        _Images(original.path),
      ).run(ctx(), _call(StarSphereTools.photoPick));
      expect(uploads, ['photo.jpg']);
      expect(original.existsSync(), isTrue);
    });
  });

  group('device.file.pick', () {
    Future<NexaToolCallAnswer> pick(File f, String name) =>
        StarSphereFilePickTool(
          _Files((path: f.path, name: name, size: 3)),
        ).run(ctx(), _call(StarSphereTools.filePick));

    test('the picker copy is deleted after the upload', () async {
      final copy = make(temp, 'bill.pdf');
      await pick(copy, 'bill.pdf');
      expect(uploads, ['bill.pdf']);
      expect(copy.existsSync(), isFalse);
    });

    test(
      'a refused type: the picker copy is deleted, nothing uploaded',
      () async {
        final copy = make(temp, 'x.exe');
        final answer = await pick(copy, 'x.exe');
        expect(
          answer.toJson()['error'],
          containsPair('code', 'unsupported_media_type'),
        );
        expect(uploads, isEmpty);
        expect(copy.existsSync(), isFalse);
      },
    );

    test('a file outside the temporary directories is kept', () async {
      final original = make(elsewhere, 'bill.pdf');
      await pick(original, 'bill.pdf');
      expect(original.existsSync(), isTrue);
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

    test('a refused file: the picker copy is deleted', () async {
      final copy = make(temp, 'x.exe');
      final a = actions(file: (path: copy.path, name: 'x.exe', size: 3));
      expect(await a.chooseFile(), 'unsupported_type');
      expect(copy.existsSync(), isFalse);
    });

    test('an accepted file: stored, the picker copy is deleted', () async {
      final copy = make(temp, 'bill.pdf');
      final a = actions(file: (path: copy.path, name: 'bill.pdf', size: 3));
      expect(await a.chooseFile(), isNull);
      expect(a.media.attachments, hasLength(1));
      expect(copy.existsSync(), isFalse);
    });

    testWidgets('an image cancelled at the preview: the picker copy is '
        'deleted, an original is kept', (tester) async {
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
      for (final (dir, kept) in [(temp, false), (elsewhere, true)]) {
        final source = make(dir, 'p.jpg');
        var done = false;
        NexaAttachment? result;
        unawaited(
          actions(image: source.path).chooseImage(context).then((a) {
            result = a;
            done = true;
          }),
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.tap(find.byKey(const Key('nexa_image_preview_cancel')));
        // The file is deleted in real time; its continuation runs on a pump.
        for (var i = 0; i < 50 && !done; i++) {
          await tester.runAsync(
            () => Future<void>.delayed(const Duration(milliseconds: 10)),
          );
          await tester.pump(const Duration(milliseconds: 100));
        }
        expect(done, isTrue);
        expect(result, isNull);
        expect(source.existsSync(), kept, reason: dir.path);
      }
    });
  });
}
