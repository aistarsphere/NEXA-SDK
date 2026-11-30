// The sign-out wipe outside the SDK directories (audit 2026-11-30,
// AUTH-07): the app's temporary files and the decoded image cache.
import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_local_files.dart';

final class _PendingImage extends ImageStreamCompleter {}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory temporary;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ameer_wipe');
    temporary = Directory('${root.path}/tmp')..createSync();
    addTearDown(() => root.deleteSync(recursive: true));
  });

  group('AUTH-07 files outside the SDK directories', () {
    test('camera / picked-file copies and an orphan voice sample are '
        'removed', () async {
      File('${temporary.path}/CAP_1.jpg').writeAsStringSync('photo');
      Directory('${temporary.path}/file_picker').createSync();
      File('${temporary.path}/file_picker/doc.pdf').writeAsStringSync('doc');
      File('${temporary.path}/nexa_sample_1.wav').writeAsStringSync('pcm');

      await wipeAmeerAppFiles(temporary: temporary);
      expect(temporary.existsSync(), isTrue);
      expect(temporary.listSync(recursive: true), isEmpty);
    });

    test('the decoded image cache is emptied', () async {
      final cache = PaintingBinding.instance.imageCache;
      cache.putIfAbsent('profile-picture', _PendingImage.new);
      expect(cache.containsKey('profile-picture'), isTrue);

      await wipeAmeerAppFiles(temporary: temporary);
      expect(cache.containsKey('profile-picture'), isFalse);
    });

    test('a missing temporary directory is not an error', () async {
      await wipeAmeerAppFiles(temporary: Directory('${root.path}/missing'));
    });
  });
}
