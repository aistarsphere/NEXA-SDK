// FX-12 (AUTH-07): the copy a system picker or the camera made for the SDK
// is deleted once it was imported (or the import was cancelled). A file
// outside the app's temporary directories (it may be the user's original)
// is never deleted.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';

void main() {
  late Directory base;
  late Directory temp; // where pickers and the camera copy to
  late Directory elsewhere; // e.g. a host picker returning the original
  late NexaMediaStore store;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('media_store_test');
    temp = Directory('${base.path}/cache')..createSync();
    elsewhere = Directory('${base.path}/documents')..createSync();
    NexaMediaStore.temporaryRoots = [temp];
    store = NexaMediaStore(root: Directory('${base.path}/nexa_media'));
  });

  tearDown(() async {
    NexaMediaStore.temporaryRoots = null;
    if (base.existsSync()) await base.delete(recursive: true);
  });

  File make(Directory dir, String name) =>
      File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3, 4]);

  test('importImage deletes a picker copy after copying it', () async {
    final source = make(Directory('${temp.path}/uuid')..createSync(), 'a.jpg');
    final a = await store.importImage(
      source.path,
      origin: NexaAttachmentOrigin.uploaded,
    );
    expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
    expect(source.existsSync(), isFalse);
  });

  test(
    'importImage keeps a source outside the temporary directories',
    () async {
      final source = make(elsewhere, 'original.jpg');
      final a = await store.importImage(
        source.path,
        origin: NexaAttachmentOrigin.uploaded,
      );
      expect(File(a.localPath!).existsSync(), isTrue);
      expect(source.existsSync(), isTrue);
    },
  );

  test('importFile deletes a picker copy, keeps anything else', () async {
    final copy = make(temp, 'report.pdf');
    final original = make(elsewhere, 'report.pdf');
    final a = await store.importFile(copy.path, 'report.pdf');
    final b = await store.importFile(original.path, 'report.pdf');
    expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
    expect(File(b.localPath!).existsSync(), isTrue);
    expect(copy.existsSync(), isFalse);
    expect(original.existsSync(), isTrue);
  });

  test('a failed import leaves the source alone', () async {
    final source = make(temp, 'a.pdf');
    // The store directory cannot be created: a file is in its place.
    final blocked = NexaMediaStore(root: Directory(make(base, 'block').path));
    await expectLater(
      blocked.importFile(source.path, 'a.pdf'),
      throwsA(isA<FileSystemException>()),
    );
    expect(source.existsSync(), isTrue);
  });

  group('discardSource', () {
    test(
      'deletes a picker copy (cancelled or refused before import)',
      () async {
        final copy = make(temp, 'big.pdf');
        await NexaMediaStore.discardSource(copy.path);
        expect(copy.existsSync(), isFalse);
      },
    );

    test('never deletes a file outside the temporary directories', () async {
      final original = make(elsewhere, 'original.pdf');
      await NexaMediaStore.discardSource(original.path);
      expect(original.existsSync(), isTrue);
    });

    test('a path that only starts like the temporary directory is not '
        'inside it', () async {
      final sibling = Directory('${temp.path}_other')..createSync();
      final f = make(sibling, 'x.pdf');
      await NexaMediaStore.discardSource(f.path);
      expect(f.existsSync(), isTrue);
    });

    test('a path that leaves the temporary directory with ".." is not '
        'inside it', () async {
      final original = make(elsewhere, 'x.pdf');
      await NexaMediaStore.discardSource('${temp.path}/../documents/x.pdf');
      expect(original.existsSync(), isTrue);
    });

    test('the SDK\'s own camera capture is deleted wherever the camera '
        'wrote it', () async {
      // iOS writes captures under Documents/camera/pictures.
      final capture = make(elsewhere, 'capture.jpg');
      await NexaMediaStore.discardSource(capture.path, sdkCapture: true);
      expect(capture.existsSync(), isFalse);
    });

    test('a missing file is fine', () async {
      await NexaMediaStore.discardSource('${temp.path}/gone.jpg');
    });
  });
}
