// Temporary-file ownership (FX-12 / AUTH-07, owner decision 2026-12-01):
// the SDK deletes a source file only when it is a temporary copy the SDK
// itself obtained (its own picker or camera registered it) AND it lies in
// the app's temporary directories. A host's file is never deleted, also
// when it lies inside the cache or temporary directory.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';

void main() {
  late Directory base;
  late Directory cache; // Android cache directory / iOS tmp
  late Directory temp; // a second temporary root
  late Directory elsewhere; // Documents, external storage, ...
  late NexaMediaStore store;

  setUp(() async {
    base = await Directory.systemTemp.createTemp('media_store_test');
    cache = Directory('${base.path}/cache')..createSync();
    temp = Directory('${base.path}/tmp')..createSync();
    elsewhere = Directory('${base.path}/documents')..createSync();
    NexaMediaStore.temporaryRoots = [cache, temp];
    store = NexaMediaStore(root: Directory('${base.path}/nexa_media'));
  });

  tearDown(() async {
    NexaMediaStore.temporaryRoots = null;
    NexaMediaStore.forgetOwnedTemporaries();
    if (base.existsSync()) await base.delete(recursive: true);
  });

  File make(Directory dir, String name) =>
      File('${dir.path}/$name')..writeAsBytesSync([1, 2, 3, 4]);

  /// A copy the SDK's own picker or camera made (it registers the path).
  File sdkCopy(Directory dir, String name) =>
      File(NexaMediaStore.markOwnedTemporary(make(dir, name).path));

  group('a host file is never deleted', () {
    test('importImage keeps a host image inside the cache directory', () async {
      final source = make(cache, 'host_cached.jpg');
      final a = await store.importImage(
        source.path,
        origin: NexaAttachmentOrigin.uploaded,
      );
      expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
      expect(source.existsSync(), isTrue);
    });

    test(
      'importImage keeps a host image inside the temporary directory',
      () async {
        final source = make(temp, 'host_generated.png');
        await store.importImage(
          source.path,
          origin: NexaAttachmentOrigin.uploaded,
        );
        expect(source.existsSync(), isTrue);
      },
    );

    test('importFile keeps a host file inside the cache directory and '
        'inside the temporary directory', () async {
      final cached = make(cache, 'downloaded.pdf');
      final generated = make(temp, 'generated.pdf');
      final a = await store.importFile(cached.path, 'downloaded.pdf');
      await store.importFile(generated.path, 'generated.pdf');
      expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
      expect(cached.existsSync(), isTrue);
      expect(generated.existsSync(), isTrue);
    });

    test('importImage / importFile keep a host file elsewhere', () async {
      final image = make(elsewhere, 'original.jpg');
      final file = make(elsewhere, 'report.pdf');
      await store.importImage(
        image.path,
        origin: NexaAttachmentOrigin.uploaded,
      );
      await store.importFile(file.path, 'report.pdf');
      expect(image.existsSync(), isTrue);
      expect(file.existsSync(), isTrue);
    });

    test('discardOwnedTemporary leaves an unregistered file alone', () async {
      final host = make(cache, 'host.pdf');
      expect(await NexaMediaStore.discardOwnedTemporary(host.path), isFalse);
      expect(host.existsSync(), isTrue);
    });

    test('a camera result from a host presenter is imported and '
        'kept', () async {
      final photo = make(cache, 'host_photo.jpg');
      final tool = CameraCaptureTool(media: store)
        ..presenter = (_) async => CameraCaptured(photo.path);
      final result = await tool.execute(
        const ClientToolRequest(
          callId: 'c1',
          toolId: CameraCaptureTool.id,
          version: 1,
        ),
        onPhase: (_) {},
      );
      expect(result.status, ClientToolResultStatus.succeeded);
      expect(photo.existsSync(), isTrue);
    });
  });

  group('a temporary copy the SDK obtained', () {
    test('importImage deletes it after copying it', () async {
      final source = sdkCopy(
        Directory('${cache.path}/uuid')..createSync(),
        'a.jpg',
      );
      final a = await store.importImage(
        source.path,
        origin: NexaAttachmentOrigin.uploaded,
      );
      expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
      expect(source.existsSync(), isFalse);
    });

    test('importFile deletes it after copying it', () async {
      final copy = sdkCopy(temp, 'report.pdf');
      final a = await store.importFile(copy.path, 'report.pdf');
      expect(File(a.localPath!).readAsBytesSync(), [1, 2, 3, 4]);
      expect(copy.existsSync(), isFalse);
    });

    test('the SDK camera capture is deleted once it is stored', () async {
      // camera_avfoundation / camera_android_camerax write captures into
      // the app's temporary / cache directory.
      final capture = sdkCopy(
        Directory('${temp.path}/camera/pictures')..createSync(recursive: true),
        'CAP_1.jpg',
      );
      final tool = CameraCaptureTool(media: store)
        ..presenter = (_) async => CameraCaptured(capture.path);
      final result = await tool.execute(
        const ClientToolRequest(
          callId: 'c1',
          toolId: CameraCaptureTool.id,
          version: 1,
        ),
        onPhase: (_) {},
      );
      expect(result.status, ClientToolResultStatus.succeeded);
      expect(capture.existsSync(), isFalse);
      expect(await store.count(), 1);
    });

    test('a failed import leaves it alone', () async {
      final source = sdkCopy(cache, 'a.pdf');
      // The store directory cannot be created: a file is in its place.
      final blocked = NexaMediaStore(root: Directory(make(base, 'block').path));
      await expectLater(
        blocked.importFile(source.path, 'a.pdf'),
        throwsA(isA<FileSystemException>()),
      );
      expect(source.existsSync(), isTrue);
    });

    test('discardOwnedTemporary deletes it (cancelled or refused before '
        'import)', () async {
      final copy = sdkCopy(cache, 'big.pdf');
      expect(await NexaMediaStore.discardOwnedTemporary(copy.path), isTrue);
      expect(copy.existsSync(), isFalse);
    });

    test('is owned once: a later file at the same path is not '
        'deleted', () async {
      final copy = sdkCopy(cache, 'reused.pdf');
      await NexaMediaStore.discardOwnedTemporary(copy.path);
      final later = make(cache, 'reused.pdf'); // a host file, same path
      expect(await NexaMediaStore.discardOwnedTemporary(later.path), isFalse);
      expect(later.existsSync(), isTrue);
    });

    test('a missing file is fine', () async {
      final path = NexaMediaStore.markOwnedTemporary('${cache.path}/gone.jpg');
      expect(await NexaMediaStore.discardOwnedTemporary(path), isFalse);
    });
  });

  // The link from the place that makes the copy to the place that deletes
  // it: the SDK's own image picker registers what the plugin returned.
  test('PluginImagePicker registers the plugin\'s copy as SDK-owned', () async {
    NexaMediaStore.pickerReturnsCopy = true; // as on Android / iOS
    addTearDown(() => NexaMediaStore.pickerReturnsCopy = null);
    TestWidgetsFlutterBinding.ensureInitialized();
    final copy = make(cache, 'image_picker_1.jpg');
    const channel = MethodChannel('plugins.flutter.io/image_picker');
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (_) async => copy.path);
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final path = await const PluginImagePicker().pickFromLibrary();
    expect(path, copy.path);
    await store.importImage(path!, origin: NexaAttachmentOrigin.uploaded);
    expect(copy.existsSync(), isFalse);
  });

  test(
    'desktop: PluginImagePicker returns the user\'s own file, which is never registered or deleted',
    () async {
      NexaMediaStore.pickerReturnsCopy = false; // as on macOS
      addTearDown(() => NexaMediaStore.pickerReturnsCopy = null);
      TestWidgetsFlutterBinding.ensureInitialized();
      final copy = make(cache, 'image_picker_1.jpg');
      const channel = MethodChannel('plugins.flutter.io/image_picker');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (_) async => copy.path);
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      final path = await const PluginImagePicker().pickFromLibrary();
      expect(path, copy.path);
      await store.importImage(path!, origin: NexaAttachmentOrigin.uploaded);
      expect(copy.existsSync(), isTrue);
    },
  );

  group('second condition: the location (a wrong "owned" mark can never '
      'delete a file outside the temporary directories)', () {
    test('an owned mark on a file elsewhere does not delete it', () async {
      final original = sdkCopy(elsewhere, 'original.pdf');
      expect(
        await NexaMediaStore.discardOwnedTemporary(original.path),
        isFalse,
      );
      expect(original.existsSync(), isTrue);
    });

    test(
      'importImage / importFile with an owned mark elsewhere keep it',
      () async {
        final image = sdkCopy(elsewhere, 'capture.jpg');
        final file = sdkCopy(elsewhere, 'doc.pdf');
        await store.importImage(
          image.path,
          origin: NexaAttachmentOrigin.captured,
        );
        await store.importFile(file.path, 'doc.pdf');
        expect(image.existsSync(), isTrue);
        expect(file.existsSync(), isTrue);
      },
    );

    test('a path that only starts like the temporary directory is not '
        'inside it', () async {
      final sibling = Directory('${cache.path}_other')..createSync();
      final f = sdkCopy(sibling, 'x.pdf');
      await NexaMediaStore.discardOwnedTemporary(f.path);
      expect(f.existsSync(), isTrue);
    });

    test('a path that leaves the temporary directory with ".." is not '
        'inside it', () async {
      final original = make(elsewhere, 'x.pdf');
      final path = NexaMediaStore.markOwnedTemporary(
        '${cache.path}/../documents/x.pdf',
      );
      await NexaMediaStore.discardOwnedTemporary(path);
      expect(original.existsSync(), isTrue);
    });

    test('a link in the temporary directory to a file elsewhere is not '
        'inside it', () async {
      final original = make(elsewhere, 'linked.pdf');
      final link = Link('${cache.path}/link.pdf')..createSync(original.path);
      NexaMediaStore.markOwnedTemporary(link.path);
      await NexaMediaStore.discardOwnedTemporary(link.path);
      expect(original.existsSync(), isTrue);
    });
  });

  group('the store deletes only its own files', () {
    NexaAttachment at(String path) => NexaAttachment(
      id: 'x',
      kind: NexaAttachmentKind.image,
      origin: NexaAttachmentOrigin.uploaded,
      mimeType: 'image/jpeg',
      createdAt: DateTime.utc(2026),
      byteLength: 4,
      localPath: path,
    );

    test('delete removes a stored file', () async {
      final a = await store.importImage(
        make(elsewhere, 'a.jpg').path,
        origin: NexaAttachmentOrigin.uploaded,
      );
      await store.delete(a);
      expect(File(a.localPath!).existsSync(), isFalse);
    });

    test('delete ignores a file outside the store, also in a directory '
        'whose name starts like the store\'s', () async {
      await store.count(); // the store directory exists
      final sibling = Directory('${base.path}/nexa_media_x')..createSync();
      final near = make(sibling, 'a.jpg');
      final far = make(cache, 'b.jpg');
      await store.delete(at(near.path));
      await store.delete(at(far.path));
      await store.delete(at('${base.path}/nexa_media/../documents/none.jpg'));
      expect(near.existsSync(), isTrue);
      expect(far.existsSync(), isTrue);
    });

    test('deleteAll removes the stored files and nothing else', () async {
      final host = make(cache, 'host.jpg');
      await store.importImage(host.path, origin: NexaAttachmentOrigin.uploaded);
      expect(await store.deleteAll(), 1);
      expect(host.existsSync(), isTrue);
    });
  });
}
