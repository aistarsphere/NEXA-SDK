// Asset ids and file names from the server or the model never escape the
// SDK temp directory (security review: path traversal in share/audio).
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('sdk_tmp_test');
    SdkTempFiles.root = root;
  });
  tearDown(() {
    SdkTempFiles.root = null;
    if (root.existsSync()) root.deleteSync(recursive: true);
  });

  for (final (name, want) in [
    ('report.pdf', 'report.pdf'),
    (
      '../../shared_prefs/FlutterSharedPreferences.xml',
      'FlutterSharedPreferences.xml',
    ),
    (r'..\..\evil.txt', 'evil.txt'),
    ('..', 'file'),
    ('.hidden', 'hidden'),
    ('', 'file'),
    ('nexa_share_ast/../x', 'x'),
    ('a\u0000b:c?.png', 'a_b_c_.png'),
  ]) {
    test('"$name" -> "$want"', () {
      expect(SdkTempFiles.safeName(name), want);
    });
  }

  test('every file lands directly in the SDK temp directory', () async {
    for (final name in ['../../x', '/etc/passwd', 'ok.wav', '....//y']) {
      final f = await SdkTempFiles.file(name);
      expect(f.parent.path, SdkTempFiles.directory.path, reason: name);
    }
  });

  test('deleteAll removes the directory', () async {
    (await SdkTempFiles.file('a')).writeAsStringSync('x');
    await SdkTempFiles.deleteAll();
    expect(SdkTempFiles.directory.existsSync(), isFalse);
    await SdkTempFiles.deleteAll(); // no directory: no error
  });
}
