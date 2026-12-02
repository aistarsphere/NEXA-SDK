// QA-12: images in scrolling rows are decoded at the size they are shown
// (shown width × device pixel ratio), not at the size of the file.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// A valid 1×1 PNG.
final Uint8List _png = base64Decode(
  'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mP8z8BQDwAEhQGAhKmMIQAAAABJRU5ErkJggg==',
);

Widget _app(Widget child) => MaterialApp(
  supportedLocales: NexaLocale.supported,
  localizationsDelegates: NexaLocale.delegates,
  home: Scaffold(body: SingleChildScrollView(child: child)),
);

NexaAttachmentItem _item({String? path, Uri? url, String? caption}) =>
    NexaAttachmentItem(
      id: 'i1',
      createdAt: DateTime.utc(2026, 11, 30),
      caption: caption,
      attachment: NexaAttachment(
        id: 'att_1',
        kind: NexaAttachmentKind.image,
        origin: NexaAttachmentOrigin.uploaded,
        mimeType: 'image/png',
        createdAt: DateTime.utc(2026, 11, 30),
        localPath: path,
        remoteUrl: url,
      ),
    );

/// The decode width asked for by the only [Image] under [scope].
int? _decodeWidth(WidgetTester tester, Finder scope) {
  final image = tester.widget<Image>(
    find.descendant(of: scope, matching: find.byType(Image)),
  );
  final p = image.image;
  return p is ResizeImage ? p.width : null;
}

void main() {
  late Directory dir;
  late String file;

  setUp(() {
    dir = Directory.systemTemp.createTempSync('qa12_');
    file = (File('${dir.path}/photo.png')..writeAsBytesSync(_png)).path;
  });
  tearDown(() => dir.deleteSync(recursive: true));

  void phone(WidgetTester tester) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = const Size(1080, 2400);
    addTearDown(tester.view.reset);
  }

  testWidgets('attachment bubble: a local photo decodes at 220 × dpr', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      _app(NexaAttachmentBubble(item: _item(path: file))),
    );
    expect(_decodeWidth(tester, find.byType(NexaAttachmentBubble)), 660);
  });

  testWidgets('attachment bubble: a remote image and a 56 px reference', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      _app(
        NexaAttachmentBubble(
          item: _item(url: Uri.parse('https://example.com/a.png')),
        ),
      ),
    );
    expect(_decodeWidth(tester, find.byType(NexaAttachmentBubble)), 660);
    await tester.pumpWidget(
      _app(
        NexaAttachmentBubble(
          item: _item(path: file, caption: 'about'),
        ),
      ),
    );
    expect(_decodeWidth(tester, find.byType(NexaAttachmentBubble)), 168);
  });

  testWidgets('attachment bubble: a local file that is gone falls back '
      'without a synchronous file check', (tester) async {
    await tester.pumpWidget(
      _app(NexaAttachmentBubble(item: _item(path: '${dir.path}/gone.png'))),
    );
    await tester.runAsync(() async {
      for (var i = 0; i < 50; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
        await tester.pump();
        if (find
            .byIcon(Icons.image_not_supported_outlined)
            .evaluate()
            .isNotEmpty) {
          break;
        }
      }
    });
    expect(find.byIcon(Icons.image_not_supported_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('media tray: 64 px thumbnails decode at 64 × dpr', (
    tester,
  ) async {
    phone(tester);
    await tester.pumpWidget(
      _app(
        NexaMediaTray(
          items: [_item(path: file)],
          onOpen: (_) {},
        ),
      ),
    );
    expect(_decodeWidth(tester, find.byType(NexaMediaTray)), 192);
  });

  testWidgets('tool asset image: bounded by the screen width', (tester) async {
    phone(tester);
    await tester.pumpWidget(
      _app(
        StarSphereAssetView(
          asset: const NexaAssetRef(
            id: 'ast_i',
            kind: 'image',
            mime: 'image/png',
          ),
          bytes: (_) async => _png,
        ),
      ),
    );
    await tester.pump();
    expect(_decodeWidth(tester, find.byType(StarSphereAssetView)), 1080);
  });

  testWidgets('nexa surface: news thumbnail 56 × dpr, image grid 140 × dpr', (
    tester,
  ) async {
    phone(tester);
    final c = NexaSurfaceController(host: const NexaHostCapabilities())
      ..upsert(
        parseNexaSurface({
          'schema_version': '1.0',
          'surface_id': 'srf_1',
          'category': 'news',
          'title': 'T',
          'fallback_text': 'F',
          'status': {'state': 'ready'},
          'components': [
            {
              'type': 'news_list',
              'id': 'n',
              'items': [
                {
                  'id': 'a',
                  'headline': 'H',
                  'thumbnail_url': 'https://example.com/t.png',
                  'url': 'https://example.com/a',
                },
              ],
            },
            {
              'type': 'image_grid',
              'id': 'g',
              'items': [
                {'id': 'p', 'url': 'https://example.com/p.png'},
              ],
            },
          ],
          'actions': <Object?>[],
        })!,
      );
    await tester.pumpWidget(
      _app(NexaSurfaceCard(surfaceId: 'srf_1', controller: c)),
    );
    await tester.pump();
    final widths = tester
        .widgetList<Image>(find.byType(Image))
        .map(
          (i) => i.image is ResizeImage ? (i.image as ResizeImage).width : null,
        )
        .toList();
    expect(widths, [168, 420]);
  });
}
