// Dev-tools builds (audit 2026-11-30, AUTH-13): the QA evidence files do
// not survive sign-out.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_local_files.dart';
import 'package:nexa_example/dev/qa/qa_recorder.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;
  late Directory support;
  late Directory qaRoot;

  setUp(() {
    root = Directory.systemTemp.createTempSync('ameer_qa_wipe');
    support = Directory('${root.path}/support')..createSync();
    qaRoot = Directory('${root.path}/documents/nexa_qa');
    addTearDown(() => root.deleteSync(recursive: true));
  });

  test('ameer_qa.log, its rotated copy and nexa_qa/ are removed; other '
      'files stay', () async {
    File('${support.path}/ameer_qa.log').writeAsStringSync('line\n');
    File('${support.path}/ameer_qa.log.1').writeAsStringSync('older\n');
    File('${support.path}/labeeb_theme.json').writeAsStringSync('{}');
    final qa = await QaRecorder.open(root: qaRoot, appMeta: const {});
    qa.record('voice.start');
    expect(qa.index.value, hasLength(1));
    expect(File('${qaRoot.path}/index.jsonl').existsSync(), isTrue);
    expect(Directory('${qaRoot.path}/records').listSync(), hasLength(1));

    await wipeAmeerQaFiles(support: support, qa: qa);
    expect(File('${support.path}/ameer_qa.log').existsSync(), isFalse);
    expect(File('${support.path}/ameer_qa.log.1').existsSync(), isFalse);
    expect(qaRoot.existsSync(), isFalse);
    expect(qa.index.value, isEmpty, reason: 'nothing comes back from memory');
    expect(File('${support.path}/labeeb_theme.json').existsSync(), isTrue);

    // The recorder keeps working for the next account, from empty.
    qa.record('voice.start');
    expect(qa.index.value, hasLength(1));
    await qa.flush();
  });

  test('nothing to delete (and no recorder) is not an error', () async {
    await wipeAmeerQaFiles(support: support, qa: null);
    await wipeAmeerQaFiles(
      support: Directory('${root.path}/missing'),
      qa: null,
    );
  });
}
