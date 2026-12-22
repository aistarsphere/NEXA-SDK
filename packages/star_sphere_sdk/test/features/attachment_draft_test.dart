// A message's files: ordered, limited, uploaded once per conversation,
// nothing sent after a failure, and the preview strip above the composer.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final _pdf = Uint8List.fromList([
  ...'%PDF-1.4\n'.codeUnits,
  ...List.filled(64, 32),
]);
final _png = Uint8List.fromList([
  0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
  ...List.filled(64, 0),
]);
final _jpg = Uint8List.fromList([
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  ...List.filled(64, 0),
]);
final _heic = Uint8List.fromList([
  0, 0, 0, 0x18, 0x66, 0x74, 0x79, 0x70, 0x68, 0x65, 0x69, 0x63, //
  ...List.filled(64, 0),
]);

final class _Diag implements NexaDiagnostics {
  final events = <(String, Map<String, Object?>)>[];
  @override
  bool get enabled => true;
  @override
  bool get captureContent => false;
  @override
  void record(String event, [Map<String, Object?> data = const {}]) =>
      events.add((event, data));
}

typedef _Call = ({String conversation, String mime, String name, int bytes});

final class _Uploads {
  final calls = <_Call>[];
  final failNames = <String>{};
  Completer<void>? gate;
  int _n = 0;

  Future<String> call(
    String conversation,
    Uint8List bytes, {
    required String mime,
    required String filename,
    void Function(double sent)? onProgress,
    Future<void>? cancel,
  }) async {
    calls.add((
      conversation: conversation,
      mime: mime,
      name: filename,
      bytes: bytes.length,
    ));
    onProgress?.call(0.5);
    await gate?.future;
    if (failNames.remove(filename)) throw const SocketException('down');
    return 'ast_${++_n}';
  }
}

void main() {
  late Directory tmp;
  late StarSphereAttachmentDraft draft;

  setUp(() {
    tmp = Directory.systemTemp.createTempSync('draft_test');
    draft = StarSphereAttachmentDraft(
      limits: const StarSphereAttachmentLimits(
        maxCount: 4,
        maxFileBytes: 1000,
        maxTotalBytes: 2500,
      ),
      directory: Directory('${tmp.path}/draft'),
    );
  });
  tearDown(() {
    draft.dispose();
    if (tmp.existsSync()) tmp.deleteSync(recursive: true);
  });

  PickedFile file(String name, Uint8List bytes) {
    final f = File('${tmp.path}/$name')..writeAsBytesSync(bytes);
    return (path: f.path, name: name, size: bytes.length);
  }

  test('types are read from the bytes, not the name', () {
    expect(StarSphereAttachmentDraft.sniffMime(_pdf), 'application/pdf');
    expect(StarSphereAttachmentDraft.sniffMime(_png), 'image/png');
    expect(StarSphereAttachmentDraft.sniffMime(_jpg), 'image/jpeg');
    expect(StarSphereAttachmentDraft.sniffMime(_heic), 'image/heic');
    expect(StarSphereAttachmentDraft.sniffMime(Uint8List(8)), isNull);
  });

  test(
    'a PDF and an image are kept in order with name, type and size',
    () async {
      final refused = await draft.add([
        file('LAB-01.pdf', _pdf),
        file('LAB-02.png', _png),
      ]);
      expect(refused, isEmpty);
      expect(draft.files.map((f) => f.name), ['LAB-01.pdf', 'LAB-02.png']);
      expect(draft.files.map((f) => f.mimeType), [
        'application/pdf',
        'image/png',
      ]);
      expect(draft.files.first.size, _pdf.length);
      expect(draft.files.every((f) => File(f.path).existsSync()), isTrue);
    },
  );

  test(
    'refuses wrong types, large files, a fifth file and the total',
    () async {
      final big = Uint8List.fromList([..._pdf, ...List.filled(1000, 1)]);
      final r1 = await draft.add([
        file('notes.txt', Uint8List.fromList('hello'.codeUnits)),
        file('big.pdf', big),
        file('photo.heic', _heic),
      ]);
      expect(r1, {
        'notes.txt': StarSphereAttachmentProblem.unsupportedType,
        'big.pdf': StarSphereAttachmentProblem.tooLarge,
        // Not a decodable picture: refused with the HEIC explanation.
        'photo.heic': StarSphereAttachmentProblem.heic,
      });
      final near = Uint8List.fromList([..._pdf, ...List.filled(800, 1)]);
      final r2 = await draft.add([
        file('a.pdf', near),
        file('b.pdf', near),
        file('c.pdf', near),
      ]);
      expect(r2, {'c.pdf': StarSphereAttachmentProblem.totalTooLarge});
      await draft.add([file('d.png', _png), file('e.jpg', _jpg)]);
      final r3 = await draft.add([file('f.png', _png)]);
      expect(draft.files, hasLength(4));
      expect(r3, {'f.png': StarSphereAttachmentProblem.tooMany});
    },
  );

  test('uploads in order once, and returns the ids in order', () async {
    await draft.add([file('LAB-01.pdf', _pdf), file('LAB-02.png', _png)]);
    final up = _Uploads();
    final ids = await draft.uploadAll('conv_1', up.call);
    expect(ids, ['ast_1', 'ast_2']);
    expect(up.calls.map((c) => (c.name, c.mime)), [
      ('LAB-01.pdf', 'application/pdf'),
      ('LAB-02.png', 'image/png'),
    ]);
    // Same conversation again: nothing is uploaded twice.
    expect(await draft.uploadAll('conv_1', up.call), ['ast_1', 'ast_2']);
    expect(up.calls, hasLength(2));
  });

  test('a failure sends nothing; the retry uploads only what failed', () async {
    await draft.add([file('LAB-01.pdf', _pdf), file('LAB-02.png', _png)]);
    final up = _Uploads()..failNames.add('LAB-02.png');
    expect(
      await draft.uploadAll('conv_1', up.call, errorCode: (_) => 'network'),
      isNull,
    );
    expect(draft.files.last.status, StarSphereDraftFileStatus.failed);
    expect(draft.failure, 'network');
    expect(draft.files, hasLength(2), reason: 'the files stay');
    expect(await draft.uploadAll('conv_1', up.call), ['ast_1', 'ast_2']);
    expect(up.calls.map((c) => c.name), [
      'LAB-01.pdf',
      'LAB-02.png',
      'LAB-02.png',
    ]);
  });

  test('another conversation uploads again (assets never follow)', () async {
    await draft.add([file('LAB-01.pdf', _pdf)]);
    final up = _Uploads();
    expect(await draft.uploadAll('conv_1', up.call), ['ast_1']);
    expect(await draft.uploadAll('conv_2', up.call), ['ast_2']);
    expect(up.calls.map((c) => c.conversation), ['conv_1', 'conv_2']);
  });

  test('a second send while uploading is refused (no double submit)', () async {
    await draft.add([file('LAB-01.pdf', _pdf)]);
    final up = _Uploads()..gate = Completer<void>();
    final first = draft.uploadAll('conv_1', up.call);
    while (up.calls.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    expect(draft.uploading, isTrue);
    expect(draft.files.single.progress, 0.5);
    expect(await draft.uploadAll('conv_1', up.call), isNull);
    up.gate!.complete();
    expect(await first, ['ast_1']);
    expect(up.calls, hasLength(1));
  });

  test('removing a file during its upload sends nothing', () async {
    await draft.add([file('LAB-01.pdf', _pdf), file('LAB-02.png', _png)]);
    final up = _Uploads()..gate = Completer<void>();
    final run = draft.uploadAll('conv_1', up.call);
    while (up.calls.isEmpty) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }
    draft.remove(draft.files.first.id);
    up.gate!.complete();
    expect(await run, isNull);
    expect(draft.files.map((f) => f.name), ['LAB-02.png']);
  });

  test('diagnostics carry counts, types and codes, never names', () async {
    final diag = _Diag();
    final d = StarSphereAttachmentDraft(
      limits: const StarSphereAttachmentLimits(),
      directory: Directory('${tmp.path}/diag'),
      diagnostics: diag,
    );
    addTearDown(d.dispose);
    await d.add([
      file('LAB-01.pdf', _pdf),
      file('notes.txt', Uint8List.fromList('x'.codeUnits)),
    ]);
    final up = _Uploads()..failNames.add('LAB-01.pdf');
    await d.uploadAll('conv_1', up.call, errorCode: (_) => 'network');
    await d.uploadAll('conv_1', up.call);
    expect(diag.events.map((e) => e.$1), [
      'chat.draft_add',
      'chat.draft_upload',
      'chat.draft_upload',
    ]);
    expect(diag.events.first.$2, containsPair('refused', 'unsupportedType'));
    expect(diag.events[1].$2, containsPair('error', 'network'));
    expect(diag.events.last.$2, containsPair('result', 'ok'));
    expect('${diag.events}', isNot(contains('LAB-01')));
    expect('${diag.events}', isNot(contains('notes')));
  });

  test('clear deletes the copies', () async {
    await draft.add([file('LAB-01.pdf', _pdf)]);
    final path = draft.files.single.path;
    draft.clear();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(draft.isEmpty, isTrue);
    expect(File(path).existsSync(), isFalse);
  });

  for (final (lang, dir) in [
    ('ar', TextDirection.rtl),
    ('en', TextDirection.ltr),
  ]) {
    testWidgets('strip: name, type, size, state and remove ($lang, 2x text)', (
      tester,
    ) async {
      await tester.runAsync(
        () => draft.add([file('LAB-01.pdf', _pdf), file('LAB-02.png', _png)]),
      );
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(lang),
          localizationsDelegates: NexaLocale.delegates,
          supportedLocales: NexaLocale.supported,
          theme: ThemeData(extensions: [StarSphereSkin.glassDark]),
          home: MediaQuery(
            data: const MediaQueryData(
              size: Size(360, 640),
              textScaler: TextScaler.linear(2),
            ),
            child: Scaffold(
              body: Align(
                alignment: Alignment.bottomCenter,
                child: StarSphereAttachmentStrip(
                  draft: draft,
                  needsText: true,
                  onRetry: () {},
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      expect(Directionality.of(tester.element(find.byType(ListView))), dir);
      // The tray shows thumbnails (a type tile for the PDF); the name,
      // type and size are read out.
      expect(find.text('PDF'), findsOneWidget);
      expect(find.bySemanticsLabel(RegExp(r'^LAB-01\.pdf, PDF · ')), findsOne);
      expect(find.bySemanticsLabel(RegExp(r'^LAB-02\.png, PNG · ')), findsOne);
      expect(
        find.byKey(const Key('star_sphere_draft_needs_text')),
        findsOneWidget,
      );
      final id = draft.files.first.id;
      await tester.tap(find.byKey(Key('star_sphere_draft_remove_$id')));
      await tester.pump();
      expect(find.text('PDF'), findsNothing);
      expect(draft.files.single.name, 'LAB-02.png');
    });
  }
}
