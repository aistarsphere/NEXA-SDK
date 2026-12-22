// Media and attachments to the design (chat redesign, Attach and Media
// boards): the tray above the composer, attachments in the conversation,
// restored assets, the photo group, the viewer and the attach sheet; in
// Arabic (RTL) and English, at 2x text, in Glass and Pastel.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_strip.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_media_widgets.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final _pdf = Uint8List.fromList([
  ...'%PDF-1.4\n'.codeUnits,
  ...List.filled(64, 32),
]);

const _width = 390.0;

Widget _app(
  Widget child, {
  String lang = 'ar',
  double text = 1,
  StarSphereSkin skin = StarSphereSkin.glassDark,
}) => MaterialApp(
  locale: Locale(lang),
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  theme: ThemeData(extensions: [skin]),
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(
        context,
      ).copyWith(textScaler: TextScaler.linear(text)),
      child: Scaffold(
        body: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: child,
        ),
      ),
    ),
  ),
);

void _phone(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(_width, 844);
  addTearDown(tester.view.reset);
}

NexaAttachment _att(
  String id, {
  NexaAttachmentKind kind = NexaAttachmentKind.image,
  NexaAttachmentOrigin origin = NexaAttachmentOrigin.uploaded,
  NexaAttachmentStatus status = NexaAttachmentStatus.uploaded,
  String? name,
  int? bytes,
  double? progress,
}) => NexaAttachment(
  id: id,
  kind: kind,
  origin: origin,
  mimeType: kind == NexaAttachmentKind.image
      ? 'image/png'
      : name != null && name.endsWith('.xlsx')
      ? 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'
      : 'application/pdf',
  createdAt: DateTime.utc(2026, 12, 19, 10, 42),
  name: name,
  byteLength: bytes,
  status: status,
  progress: progress,
);

NexaAttachmentItem _item(NexaAttachment a, {bool fromUser = true}) =>
    NexaAttachmentItem(
      id: 'i_${a.id}',
      createdAt: a.createdAt,
      attachment: a,
      fromUser: fromUser,
    );

/// The end edge of [rect] in [dir] (right in LTR, left in RTL).
double _endGap(Rect rect, TextDirection dir) =>
    dir == TextDirection.ltr ? _width - 16 - rect.right : rect.left - 16;

final _variants = [
  ('ar', TextDirection.rtl, StarSphereSkin.glassDark),
  ('en', TextDirection.ltr, StarSphereSkin.pastelLight),
];

void main() {
  group('tray', () {
    late Directory dir;
    late StarSphereAttachmentDraft draft;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('media_tray_');
      draft = StarSphereAttachmentDraft(
        limits: const StarSphereAttachmentLimits(),
        directory: Directory('${dir.path}/draft'),
      );
    });
    tearDown(() {
      draft.dispose();
      dir.deleteSync(recursive: true);
    });

    PickedFile file(String name, Uint8List bytes) {
      final f = File('${dir.path}/$name')..writeAsBytesSync(bytes);
      return (path: f.path, name: name, size: bytes.length);
    }

    Widget strip({bool needsText = false, VoidCallback? onRetry}) =>
        StarSphereAttachmentStrip(
          draft: draft,
          needsText: needsText,
          onRetry: onRetry ?? () {},
        );

    for (final (lang, _, skin) in _variants) {
      testWidgets('68 px thumbnails, ✕ with a 44 px target, percent on '
          'the thumbnail while uploading ($lang, 2x)', (tester) async {
        _phone(tester);
        await tester.runAsync(() => draft.add([file('LAB-01.pdf', _pdf)]));
        await tester.pumpWidget(_app(strip(), lang: lang, text: 2, skin: skin));
        final id = draft.files.single.id;
        expect(find.byKey(const Key('star_sphere_attachment_strip')), findsOne);
        expect(find.text('PDF'), findsOneWidget);
        final remove = find.byKey(Key('star_sphere_draft_remove_$id'));
        expect(tester.getSize(remove), const Size(44, 44));
        final thumb = find
            .ancestor(of: find.text('PDF'), matching: find.byType(ClipRRect))
            .first;
        expect(tester.getSize(thumb), const Size(68, 68));

        // Uploading: the percent sits on the thumbnail.
        final gate = Completer<void>();
        late Future<List<String>?> upload;
        await tester.runAsync(() async {
          upload = draft.uploadAll('c1', (
            conversation,
            bytes, {
            required mime,
            required filename,
            onProgress,
            cancel,
          }) async {
            onProgress?.call(0.64);
            await gate.future;
            return 'ast_1';
          });
          await Future<void>.delayed(const Duration(milliseconds: 50));
        });
        await tester.pump();
        final progress = find.byKey(Key('star_sphere_draft_progress_$id'));
        expect(progress, findsOneWidget);
        expect(find.text('64%'), findsOneWidget);
        expect(find.descendant(of: thumb, matching: progress), findsOneWidget);
        gate.complete();
        await tester.runAsync(() => upload);
        await tester.pump();
        expect(progress, findsNothing);
        expect(tester.takeException(), isNull);
      });
    }

    testWidgets('a failed upload is ringed, keeps Retry and says why', (
      tester,
    ) async {
      _phone(tester);
      var retried = 0;
      await tester.runAsync(() async {
        await draft.add([file('LAB-01.pdf', _pdf)]);
        await draft.uploadAll('c1', (
          conversation,
          bytes, {
          required mime,
          required filename,
          onProgress,
          cancel,
        }) async {
          throw const SocketException('down');
        });
      });
      await tester.pumpWidget(_app(strip(onRetry: () => retried++), text: 2));
      final id = draft.files.single.id;
      expect(find.byKey(const Key('star_sphere_draft_failed')), findsOneWidget);
      await tester.tap(find.byKey(Key('star_sphere_draft_retry_$id')));
      expect(retried, 1);
      final ring = tester
          .widgetList<DecoratedBox>(find.byType(DecoratedBox))
          .map((d) => d.decoration)
          .whereType<BoxDecoration>()
          .where((d) => d.border != null);
      expect(
        ring.any(
          (d) =>
              (d.border! as Border).top.color == StarSphereSkin.glassDark.error,
        ),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    });

    for (final (lang, _, skin) in _variants) {
      testWidgets('a refused file is ringed with one sentence under the '
          'tray until removed ($lang, 2x)', (tester) async {
        _phone(tester);
        final refusals = StarSphereDraftRefusals.of(draft);
        refusals.set({'scan.heic': StarSphereAttachmentProblem.heic});
        await tester.pumpWidget(
          _app(strip(needsText: true), lang: lang, text: 2, skin: skin),
        );
        // Shown though the draft holds no file.
        expect(find.byKey(const Key('star_sphere_attachment_strip')), findsOne);
        expect(find.text('HEIC'), findsOneWidget);
        final sentence = find.byKey(const Key('star_sphere_draft_refused'));
        expect(sentence, findsOneWidget);
        expect(
          find.descendant(of: sentence, matching: find.textContaining('scan')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.tap(
          find.byKey(const Key('star_sphere_draft_refused_remove_0')),
        );
        await tester.pumpAndSettle();
        expect(refusals.isEmpty, isTrue);
        expect(sentence, findsNothing);
      });
    }

    testWidgets('the attach sheet puts refused files in the tray', (
      tester,
    ) async {
      _phone(tester);
      final picked = file('notes.txt', Uint8List.fromList('hello'.codeUnits));
      final actions = NexaDeviceActions(
        options: NexaClientToolOptions(multiFilePicker: _Picker([picked])),
        media: NexaConversationMedia(),
      );
      await tester.pumpWidget(
        _app(
          Builder(
            builder: (context) => Column(
              children: [
                strip(),
                TextButton(
                  key: const Key('open'),
                  onPressed: () =>
                      showNexaAttachSheet(context, actions, draft: draft),
                  child: const Text('+'),
                ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nexa_attach_file')));
      // The sheet closes, then the draft reads the file (real I/O).
      final refusals = StarSphereDraftRefusals.of(draft);
      for (var i = 0; i < 100 && refusals.isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      await tester.pumpAndSettle();
      expect(draft.isEmpty, isTrue);
      expect(StarSphereDraftRefusals.of(draft).files.single.name, 'notes.txt');
      expect(find.byKey(const Key('star_sphere_draft_refused')), findsOne);
      expect(find.text('TXT'), findsOneWidget);
    });
  });

  group('in the conversation', () {
    for (final (lang, dir, skin) in _variants) {
      testWidgets('the user\'s photo: 230 wide at the end side, bubble '
          'corners ($lang)', (tester) async {
        _phone(tester);
        var opened = 0;
        await tester.pumpWidget(
          _app(
            NexaAttachmentBubble(
              item: _item(_att('p1')),
              onOpen: () => opened++,
            ),
            lang: lang,
            skin: skin,
          ),
        );
        final photo = find.byType(NexaUserPhoto);
        final rect = tester.getRect(photo);
        expect(rect.width, 230);
        expect(_endGap(rect, dir), 0);
        final clip = tester.widget<ClipRRect>(
          find.descendant(of: photo, matching: find.byType(ClipRRect)).first,
        );
        final r = clip.borderRadius.resolve(dir);
        final (bottomEnd, bottomStart) = dir == TextDirection.ltr
            ? (r.bottomRight, r.bottomLeft)
            : (r.bottomLeft, r.bottomRight);
        expect(bottomEnd, const Radius.circular(6));
        expect(bottomStart, const Radius.circular(22));
        await tester.tap(photo);
        expect(opened, 1);
      });

      testWidgets('a file: a 78 % card, the name wraps in its own '
          'direction, type and size ($lang, 2x)', (tester) async {
        _phone(tester);
        const name = 'قائمة الأسعار للفرع الرئيسي في كربلاء 2026.pdf';
        await tester.pumpWidget(
          _app(
            NexaAttachmentBubble(
              item: _item(
                _att(
                  'f1',
                  kind: NexaAttachmentKind.file,
                  name: name,
                  bytes: 245760,
                ),
              ),
              onOpen: () {},
            ),
            lang: lang,
            text: 2,
            skin: skin,
          ),
        );
        expect(tester.takeException(), isNull);
        final card = tester.getRect(find.byKey(const Key('nexa_file_f1')));
        expect(card.width, closeTo((_width - 32) * 0.78, 0.5));
        expect(_endGap(card, dir), closeTo(0, 0.5));
        final text = tester.widget<Text>(find.text(name));
        expect(text.textDirection, TextDirection.rtl);
        expect(text.maxLines, isNull);
        expect(find.text('240 KB'), findsOneWidget);
        expect(find.text('PDF'), findsNWidgets(2));
        expect(find.byIcon(Icons.open_in_new_rounded), findsOneWidget);
      });
    }

    testWidgets('a file uploading shows its percent and cancel', (
      tester,
    ) async {
      _phone(tester);
      var cancelled = 0;
      await tester.pumpWidget(
        _app(
          NexaAttachmentBubble(
            item: _item(
              _att(
                'f2',
                kind: NexaAttachmentKind.file,
                name: 'invoice-4821.pdf',
                bytes: 1258291,
                status: NexaAttachmentStatus.uploading,
                progress: 0.64,
              ),
            ),
            onCancel: () => cancelled++,
          ),
          lang: 'en',
        ),
      );
      expect(find.text('Uploading 64%'), findsOneWidget);
      expect(find.byKey(const Key('nexa_attachment_progress')), findsOne);
      await tester.tap(find.byKey(const Key('nexa_attachment_cancel')));
      expect(cancelled, 1);
    });

    for (final (lang, _, skin) in _variants) {
      testWidgets('a failed upload is ringed with Resend / Delete ($lang, '
          '2x)', (tester) async {
        _phone(tester);
        var retried = 0;
        var deleted = 0;
        await tester.pumpWidget(
          _app(
            NexaAttachmentBubble(
              item: _item(
                _att(
                  'f3',
                  kind: NexaAttachmentKind.file,
                  name: 'price-list.xlsx',
                  status: NexaAttachmentStatus.failed,
                ),
              ),
              onRetry: () => retried++,
              onCancel: () => deleted++,
            ),
            lang: lang,
            text: 2,
            skin: skin,
          ),
        );
        expect(tester.takeException(), isNull);
        expect(find.text('XLSX'), findsOneWidget);
        expect(find.byKey(const Key('nexa_attachment_status')), findsOne);
        final ink = tester.widget<Ink>(
          find.descendant(
            of: find.byKey(const Key('nexa_file_f3')),
            matching: find.byType(Ink),
          ),
        );
        final border = (ink.decoration! as BoxDecoration).border! as Border;
        expect(border.top.color, skin.error);
        await tester.tap(find.byKey(const Key('nexa_attachment_retry')));
        await tester.tap(find.byKey(const Key('nexa_attachment_delete')));
        expect((retried, deleted), (1, 1));
      });
    }

    testWidgets('a failed photo without callbacks: ringed, no actions', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(
          NexaAttachmentBubble(
            item: _item(_att('p2', status: NexaAttachmentStatus.failed)),
          ),
        ),
      );
      expect(find.byKey(const Key('nexa_attachment_status')), findsOne);
      expect(find.byKey(const Key('nexa_attachment_retry')), findsNothing);
      expect(find.byKey(const Key('nexa_attachment_delete')), findsNothing);
    });

    testWidgets('an assistant image keeps the start side and the AI badge', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(
          NexaAttachmentBubble(
            item: _item(
              _att('g1', origin: NexaAttachmentOrigin.generated),
              fromUser: false,
            ),
          ),
          lang: 'en',
        ),
      );
      expect(find.byKey(const Key('nexa_ai_badge')), findsOneWidget);
      expect(find.byType(NexaUserPhoto), findsNothing);
      final rect = tester.getRect(find.byKey(const Key('nexa_attachment_g1')));
      expect(rect.left, 16);
    });
  });

  group('restored from history', () {
    Future<Uint8List> bytes(String id) async => _pdf;

    for (final (lang, dir, skin) in _variants) {
      testWidgets('the user\'s photo is 230 wide at the end side ($lang)', (
        tester,
      ) async {
        _phone(tester);
        await tester.pumpWidget(
          _app(
            StarSphereAssetView(
              asset: const NexaAssetRef(
                id: 'ast_p',
                kind: 'image',
                mime: 'image/png',
                origin: 'user',
              ),
              bytes: bytes,
            ),
            lang: lang,
            skin: skin,
          ),
        );
        await tester.pump();
        final rect = tester.getRect(
          find.byKey(const Key('labeeb_asset_ast_p')),
        );
        expect(rect.width, 230);
        expect(_endGap(rect, dir), 0);
        expect(find.byKey(const Key('labeeb_asset_menu_ast_p')), findsOne);
      });

      testWidgets('the user\'s file is a 78 % card with its menu ($lang, '
          '2x)', (tester) async {
        _phone(tester);
        await tester.pumpWidget(
          _app(
            StarSphereAssetView(
              asset: const NexaAssetRef(
                id: 'ast_f',
                mime: 'application/pdf',
                sizeBytes: 245760,
                origin: 'user',
                filename: 'menu-2026.pdf',
              ),
              bytes: bytes,
            ),
            lang: lang,
            text: 2,
            skin: skin,
          ),
        );
        expect(tester.takeException(), isNull);
        final rect = tester.getRect(
          find.byKey(const Key('labeeb_asset_ast_f')),
        );
        expect(rect.width, closeTo((_width - 32) * 0.78, 0.5));
        expect(_endGap(rect, dir), closeTo(0, 0.5));
        expect(find.text('menu-2026.pdf'), findsOneWidget);
        expect(find.byKey(const Key('labeeb_asset_menu_ast_f')), findsOne);
      });
    }

    testWidgets('a generated image keeps the full width', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(
          StarSphereAssetView(
            asset: const NexaAssetRef(
              id: 'ast_g',
              kind: 'image',
              mime: 'image/png',
              origin: 'generated',
            ),
            bytes: bytes,
          ),
        ),
      );
      await tester.pump();
      expect(find.byType(NexaUserPhoto), findsNothing);
      expect(find.byKey(const Key('labeeb_asset_ast_g')), findsOneWidget);
      expect(
        tester.getRect(find.byKey(const Key('labeeb_asset_ast_g'))).left,
        16,
      );
    });
  });

  group('photo group', () {
    List<NexaConversationItem> photos(int n) => [
      for (var i = 0; i < n; i++) _item(_att('p$i')),
    ];

    for (final (lang, dir, skin) in _variants) {
      testWidgets('2 × 2 grid of 110 with 3 px gaps, «+n» on the fourth '
          '($lang, 2x)', (tester) async {
        _phone(tester);
        final opened = <int>[];
        await tester.pumpWidget(
          _app(
            NexaPhotoGroup(items: photos(5), onOpen: opened.add),
            lang: lang,
            text: 2,
            skin: skin,
          ),
        );
        expect(tester.takeException(), isNull);
        final t0 = tester.getRect(
          find.byKey(const Key('nexa_photo_group_tile_0')),
        );
        final t1 = tester.getRect(
          find.byKey(const Key('nexa_photo_group_tile_1')),
        );
        final t2 = tester.getRect(
          find.byKey(const Key('nexa_photo_group_tile_2')),
        );
        expect(t0.size, const Size(110, 110));
        expect(
          dir == TextDirection.ltr ? t1.left - t0.right : t0.left - t1.right,
          3,
        );
        expect(t2.top - t0.bottom, 3);
        expect(find.byKey(const Key('nexa_photo_group_tile_3')), findsNothing);
        expect(find.text('+2'), findsOneWidget);
        final group = tester.getRect(find.byKey(const Key('nexa_photo_group')));
        expect(_endGap(group, dir), 0);
        await tester.tap(find.byKey(const Key('nexa_photo_group_tile_1')));
        await tester.tap(find.byKey(const Key('nexa_photo_group_more')));
        expect(opened, [1, 3]);
      });
    }

    testWidgets('four photos: no «+n»; three: 2 + 1', (tester) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(NexaPhotoGroup(items: photos(4), onOpen: (_) {})),
      );
      expect(find.byKey(const Key('nexa_photo_group_tile_3')), findsOne);
      expect(find.textContaining('+'), findsNothing);
      await tester.pumpWidget(
        _app(NexaPhotoGroup(items: photos(3), onOpen: (_) {})),
      );
      expect(find.byKey(const Key('nexa_photo_group_tile_2')), findsOne);
      expect(find.byKey(const Key('nexa_photo_group_tile_3')), findsNothing);
    });

    testWidgets('assets are photos too; files are skipped', (tester) async {
      _phone(tester);
      final group = NexaPhotoGroup(
        items: [
          _item(_att('p0')),
          NexaAssetItem(
            id: 'a1',
            createdAt: DateTime.utc(2026),
            asset: const NexaAssetRef(id: 'ast_1', kind: 'image'),
          ),
          _item(_att('f', kind: NexaAttachmentKind.file, name: 'a.pdf')),
        ],
        assetBytes: (_) async => _pdf,
      );
      expect(group.photos.map((p) => p.id), ['p0', 'ast_1']);
    });

    testWidgets('without onOpen a tap opens the viewer on all of them', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(
        _app(NexaPhotoGroup(items: photos(5), caption: 'هذا الطلب')),
      );
      await tester.tap(find.byKey(const Key('nexa_photo_group_tile_1')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nexa_image_viewer')), findsOneWidget);
      expect(find.text('2 / 5'), findsOneWidget);
      expect(find.text('هذا الطلب'), findsOneWidget);
    });
  });

  group('viewer', () {
    Widget opener(void Function(BuildContext) open, {String lang = 'ar'}) =>
        _app(
          Builder(
            builder: (context) => TextButton(
              key: const Key('open'),
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
          lang: lang,
          text: 2,
        );

    testWidgets('the old call still works: one photo, no strip or counter', (
      tester,
    ) async {
      _phone(tester);
      await tester.pumpWidget(
        opener((context) => openNexaImage(context, _att('p0'), null)),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nexa_image_viewer')), findsOneWidget);
      expect(find.text('أنت'), findsOneWidget);
      expect(find.byKey(const Key('nexa_image_counter')), findsNothing);
      expect(find.byKey(const Key('nexa_image_ask')), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('nexa_image_close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nexa_image_viewer')), findsNothing);
    });

    testWidgets('several: sender, caption, strip and counter; a thumbnail '
        'moves to its photo', (tester) async {
      _phone(tester);
      final all = [_att('p0'), _att('p1'), _att('p2')];
      await tester.pumpWidget(
        opener(
          (context) => openNexaImage(
            context,
            all[1],
            null,
            photos: all,
            caption: 'هذا الطلب اللي أريده',
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.text('أنت'), findsOneWidget);
      expect(find.byKey(const Key('nexa_image_caption')), findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      expect(find.byKey(const Key('nexa_image_thumb_2')), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_image_thumb_0')));
      await tester.pumpAndSettle();
      expect(find.text('1 / 3'), findsOneWidget);
    });

    testWidgets('an assistant photo names the AI; ask about it', (
      tester,
    ) async {
      _phone(tester);
      NexaAttachment? asked;
      await tester.pumpWidget(
        opener(
          (context) => openNexaPhotos(context, [
            NexaPhotoSource.attachment(
              _att('g', origin: NexaAttachmentOrigin.generated),
            ),
          ], onAskAbout: (a) => asked = a),
          lang: 'en',
        ),
      );
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
      expect(find.text('AI-generated'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_image_ask')));
      await tester.pumpAndSettle();
      expect(asked?.id, 'g');
    });
  });

  group('attach sheet', () {
    for (final (lang, _, skin) in _variants) {
      testWidgets('rows keep their keys; ✕ closes ($lang, 2x)', (tester) async {
        _phone(tester);
        final actions = NexaDeviceActions(
          options: const NexaClientToolOptions(),
          media: NexaConversationMedia(),
        );
        await tester.pumpWidget(
          _app(
            Builder(
              builder: (context) => TextButton(
                key: const Key('open'),
                onPressed: () => showNexaAttachSheet(context, actions),
                child: const Text('+'),
              ),
            ),
            lang: lang,
            text: 2,
            skin: skin,
          ),
        );
        await tester.tap(find.byKey(const Key('open')));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
        for (final k in [
          'nexa_attach_sheet',
          'nexa_attach_camera',
          'nexa_attach_library',
          'nexa_attach_file',
          'nexa_attach_location',
        ]) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        }
        expect(
          tester.getSize(find.byKey(const Key('nexa_attach_file'))).height,
          greaterThanOrEqualTo(60),
        );
        await tester.tap(find.byKey(const Key('nexa_attach_close')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('nexa_attach_sheet')), findsNothing);
      });
    }
  });
}

final class _Picker implements NexaMultiFilePicker {
  _Picker(this.files);

  final List<PickedFile> files;

  @override
  Future<List<PickedFile>> pickDocuments({
    required List<String> extensions,
  }) async => files;

  @override
  Future<List<PickedFile>> pickPhotos({required int limit}) async => files;

  @override
  Future<PickedFile?> takePhoto() async => files.firstOrNull;
}
