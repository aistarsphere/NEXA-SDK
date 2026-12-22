// The chats list of the History board: rows grouped by time, an icon tile
// on every row, the last line with who said it, unread and status when
// the server sends them, search highlight, kind chips, both skins.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// A server list of [rows]; messages are never part of a list row.
final class _Api implements NexaConversationsApi {
  _Api(this.rows);
  final List<NexaHistoryEntry> rows;

  @override
  bool get canList => true;
  @override
  bool get canRename => true;
  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) async =>
      NexaHistoryPage(rows);
  @override
  dynamic noSuchMethod(Invocation invocation) => false;
}

NexaHistoryEntry _row(
  String id,
  DateTime at, {
  String? title,
  NexaHistoryKind kind = NexaHistoryKind.chat,
  NexaHistoryTopic? topic,
  NexaHistoryStatus? status,
  int? unread,
  NexaHistoryPreview? last,
  List<NexaHistoryMessage> messages = const [],
}) => NexaHistoryEntry(
  id: id,
  kind: kind,
  sessionId: id,
  startedAt: at,
  updatedAt: at,
  title: title ?? 'Talk $id',
  messageCount: 3,
  topic: topic,
  status: status,
  unreadCount: unread,
  lastMessage: last,
  messages: messages,
);

void main() {
  final now = DateTime.now();

  group('entry JSON', () {
    test('the new fields round-trip; old JSON still reads', () {
      final e = _row(
        'conv_1',
        DateTime.utc(2026, 12, 1),
        topic: NexaHistoryTopic.booking,
        status: const NexaHistoryStatus(
          label: 'Confirmed',
          tone: NexaHistoryStatusTone.ok,
        ),
        unread: 4,
        last: const NexaHistoryPreview(fromUser: true, text: 'See you'),
      );
      final back = NexaHistoryEntry.fromJson(e.toJson());
      expect(back.topic, NexaHistoryTopic.booking);
      expect(back.status!.label, 'Confirmed');
      expect(back.status!.tone, NexaHistoryStatusTone.ok);
      expect(back.unreadCount, 4);
      expect(back.lastMessage!.text, 'See you');
      expect(back.lastMessage!.fromUser, isTrue);
      expect(back.copyWith(fromCache: false).unreadCount, 4);

      final old = _row('conv_2', DateTime.utc(2026, 12, 1)).toJson();
      expect(
        old.keys,
        isNot(
          anyOf(
            contains('topic'),
            contains('status'),
            contains('unread_count'),
            contains('last_message'),
          ),
        ),
      );
      final read = NexaHistoryEntry.fromJson(old);
      expect(read.topic, isNull);
      expect(read.status, isNull);
      expect(read.unreadCount, isNull);
      expect(read.lastMessage, isNull);
    });

    test('unknown or malformed server values are ignored', () {
      final j = _row('conv_1', DateTime.utc(2026)).toJson()
        ..['topic'] = 'pizza'
        ..['status'] = {'label': '  '}
        ..['unread_count'] = '3'
        ..['last_message'] = {'role': 'user', 'text': 'Hi'};
      final e = NexaHistoryEntry.fromJson(j);
      expect(e.topic, isNull);
      expect(e.status, isNull);
      expect(e.unreadCount, isNull);
      expect(e.lastMessage!.fromUser, isTrue);
    });
  });

  Future<NexaHistoryController> pump(
    WidgetTester tester,
    List<NexaHistoryEntry> rows, {
    List<NexaHistoryEntry> cached = const [],
    NexaHistoryMessage? Function(String id)? lastMessageOf,
    Locale? locale,
    double scale = 1,
    StarSphereSkin? skin,
  }) async {
    final store = InMemoryHistoryStore();
    await store.save(cached);
    final history = NexaHistoryController(
      NexaHistoryOptions(cache: store, server: _Api(rows)),
    );
    addTearDown(history.dispose);
    await tester.pumpWidget(
      MaterialApp(
        locale: locale,
        theme: ThemeData(extensions: [?skin]),
        localizationsDelegates: NexaLocale.delegates,
        supportedLocales: NexaLocale.supported,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(scale)),
          child: child!,
        ),
        home: NexaConversationListPage(
          history: history,
          onNew: () {},
          onOpen: (_) {},
          lastMessageOf: lastMessageOf,
          // The host's assistant name (the SDK's own label is generic).
          assistantName: locale?.languageCode == 'ar' ? 'أمير' : 'AMEER',
        ),
      ),
    );
    await tester.pumpAndSettle();
    return history;
  }

  Text textOf(WidgetTester tester, Key key) => tester.widget<Text>(
    find.descendant(of: find.byKey(key), matching: find.byType(Text)).first,
  );

  testWidgets('rows are grouped Today, Yesterday, This week, Earlier', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1080, 4000);
    tester.view.devicePixelRatio = 2;
    addTearDown(tester.view.reset);
    await pump(tester, [
      _row('conv_a', now),
      _row('conv_b', now.subtract(const Duration(days: 1))),
      _row('conv_c', now.subtract(const Duration(days: 3))),
      _row('conv_d', now.subtract(const Duration(days: 30))),
    ]);
    for (final (g, label) in [
      ('today', 'Today'),
      ('yesterday', 'Yesterday'),
      ('thisWeek', 'This week'),
      ('earlier', 'Earlier'),
    ]) {
      expect(textOf(tester, Key('nexa_list_group_$g')).data, label);
    }
    // In order, top to bottom.
    final ys = [
      for (final id in ['conv_a', 'conv_b', 'conv_c', 'conv_d'])
        tester.getTopLeft(find.byKey(Key('nexa_list_$id'))).dy,
    ];
    expect(ys, orderedEquals([...ys]..sort()));
    expect(
      tester.getSize(find.byKey(const Key('nexa_list_conv_a'))).height,
      greaterThanOrEqualTo(76),
    );
  });

  testWidgets('every row has an icon tile: the kind, or a plain chat icon', (
    tester,
  ) async {
    await pump(tester, [
      _row('conv_1', now, topic: NexaHistoryTopic.order),
      _row('conv_2', now, kind: NexaHistoryKind.voice),
      _row('conv_3', now),
    ]);
    IconData iconOf(String id) => tester
        .widget<Icon>(
          find.descendant(
            of: find.byKey(Key('nexa_list_tile_$id')),
            matching: find.byType(Icon),
          ),
        )
        .icon!;
    expect(iconOf('conv_1'), Icons.shopping_bag_outlined);
    expect(iconOf('conv_2'), Icons.call_outlined);
    expect(iconOf('conv_3'), Icons.chat_bubble_outline_rounded);
  });

  testWidgets('the last line says who said it: the server, the host lookup, '
      'the device cache; else the message count', (tester) async {
    await pump(
      tester,
      [
        _row(
          'conv_1',
          now,
          last: const NexaHistoryPreview(fromUser: false, text: 'On its way'),
        ),
        _row('conv_2', now),
        _row('conv_3', now),
        _row('conv_4', now),
      ],
      // Server rows carry no messages: the device keeps them.
      cached: [
        _row(
          'conv_3',
          now,
          messages: [
            NexaHistoryMessage(fromUser: true, text: 'Thanks\nmore', at: now),
          ],
        ),
      ],
      lastMessageOf: (id) => id == 'conv_2'
          ? NexaHistoryMessage(fromUser: true, text: 'Table for 4', at: now)
          : null,
    );
    String preview(String id) => tester
        .widget<RichText>(
          find.descendant(
            of: find.byKey(Key('nexa_list_preview_$id')),
            matching: find.byType(RichText),
          ),
        )
        .text
        .toPlainText()
        .replaceAll(RegExp('[\u2068\u2069]'), '');
    expect(preview('conv_1'), 'AMEER: On its way');
    expect(preview('conv_2'), 'You: Table for 4');
    expect(preview('conv_3'), 'You: Thanks');
    expect(preview('conv_4'), 'Messages: 3');
  });

  testWidgets('Arabic speaker labels', (tester) async {
    await pump(tester, [
      _row(
        'conv_1',
        now,
        last: const NexaHistoryPreview(fromUser: false, text: 'طلبك بالطريق'),
      ),
    ], locale: const Locale('ar'));
    expect(find.textContaining('أمير: ', findRichText: true), findsOneWidget);
  });

  testWidgets('unread: a count badge, bolder title, time in the accent; '
      'a status pill only when known', (tester) async {
    await pump(tester, [
      _row(
        'conv_1',
        now,
        unread: 2,
        status: const NexaHistoryStatus(
          label: 'On the way',
          tone: NexaHistoryStatusTone.info,
        ),
      ),
      _row('conv_2', now.subtract(const Duration(minutes: 1))),
    ]);
    final skin = StarSphereSkin.of(
      tester.element(find.byKey(const Key('nexa_list'))),
    );
    expect(find.byKey(const Key('nexa_list_unread_conv_1')), findsOneWidget);
    expect(find.byKey(const Key('nexa_list_unread_conv_2')), findsNothing);
    expect(find.byKey(const Key('nexa_list_status_conv_1')), findsOneWidget);
    expect(find.byKey(const Key('nexa_list_status_conv_2')), findsNothing);
    expect(find.text('On the way'), findsOneWidget);
    final handle = tester.ensureSemantics();
    expect(find.bySemanticsLabel(RegExp('2 unread messages')), findsOneWidget);
    handle.dispose();

    Text title(String id) =>
        tester.widget<Text>(find.byKey(Key('nexa_list_title_$id')));
    Text time(String id) =>
        tester.widget<Text>(find.byKey(Key('nexa_list_time_$id')));
    expect(title('conv_1').style!.fontWeight, FontWeight.w800);
    expect(title('conv_2').style!.fontWeight, FontWeight.w700);
    expect(time('conv_1').style!.color, skin.accentInk);
    expect(time('conv_2').style!.color, skin.muted);
  });

  testWidgets('search filters, shows the count and marks the match', (
    tester,
  ) async {
    await pump(tester, [
      _row('conv_1', now, title: 'Order from Baghdad Grill'),
      _row(
        'conv_2',
        now,
        title: 'Table booking',
        last: const NexaHistoryPreview(fromUser: false, text: 'On its way'),
      ),
    ]);
    await tester.enterText(find.byKey(const Key('nexa_list_search')), 'order');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_conv_2')), findsNothing);
    expect(find.text('1 result'), findsOneWidget);
    expect(find.byKey(const Key('nexa_list_group_today')), findsNothing);

    final skin = StarSphereSkin.of(
      tester.element(find.byKey(const Key('nexa_list'))),
    );
    final spans = <TextSpan>[];
    tester
        .widget<Text>(find.byKey(const Key('nexa_list_title_conv_1')))
        .textSpan!
        .visitChildren((s) {
          if (s is TextSpan && s.text != null) spans.add(s);
          return true;
        });
    final marked = spans.where((s) => s.style?.backgroundColor != null);
    expect(marked.map((s) => s.text), ['Order']);
    expect(marked.single.style!.backgroundColor, skin.accentSoft);

    // The preview is searched and marked too.
    await tester.enterText(find.byKey(const Key('nexa_list_search')), 'way');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_conv_1')), findsNothing);
    final previewSpans = <TextSpan>[];
    tester
        .widget<Text>(find.byKey(const Key('nexa_list_preview_conv_2')))
        .textSpan!
        .visitChildren((s) {
          if (s is TextSpan && s.text != null) previewSpans.add(s);
          return true;
        });
    expect(
      previewSpans
          .where((s) => s.style?.backgroundColor == skin.accentSoft)
          .map((s) => s.text),
      ['way'],
    );

    await tester.tap(find.byKey(const Key('nexa_list_search_clear')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_conv_2')), findsOneWidget);
  });

  testWidgets('no kinds: no filter chips', (tester) async {
    await pump(tester, [_row('conv_1', now), _row('conv_2', now)]);
    expect(find.byKey(const Key('nexa_list_filter_all')), findsNothing);
  });

  testWidgets('kinds: chips narrow the list by kind', (tester) async {
    await pump(tester, [
      _row('conv_1', now, topic: NexaHistoryTopic.order),
      _row('conv_2', now, topic: NexaHistoryTopic.booking),
      _row('conv_3', now, kind: NexaHistoryKind.voice),
    ]);
    expect(find.byKey(const Key('nexa_list_filter_all')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_list_filter_orders')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_conv_1')), findsOneWidget);
    expect(find.byKey(const Key('nexa_list_conv_2')), findsNothing);
    expect(find.byKey(const Key('nexa_list_conv_3')), findsNothing);

    await tester.tap(find.byKey(const Key('nexa_list_filter_calls')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_conv_3')), findsOneWidget);
    expect(find.byKey(const Key('nexa_list_conv_1')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('nexa_list_filter_calls'))).height,
      greaterThanOrEqualTo(44),
    );
  });

  testWidgets('rename: a dialog with the name, Cancel and Save', (
    tester,
  ) async {
    final history = await pump(tester, [_row('conv_1', now, title: 'Old')]);
    await tester.tap(find.byKey(const Key('nexa_list_menu_conv_1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('nexa_list_rename_conv_1')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_rename_dialog')), findsOneWidget);
    expect(find.text('Rename conversation'), findsOneWidget);
    expect(find.text('Cancel'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nexa_list_rename_dialog')), findsNothing);
    expect(history.entries.single.title, 'Old');
  });

  for (final (name, skin) in [
    ('Glass', StarSphereSkin.glassDark),
    ('Pastel', StarSphereSkin.pastelLight),
  ]) {
    testWidgets('$name, Arabic, 2x text: right-to-left, no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await pump(
        tester,
        [
          _row(
            'conv_1',
            now,
            title: 'طلب مشويات باب بغداد مع سلطة وخبز ومشروبات',
            topic: NexaHistoryTopic.order,
            unread: 12,
            status: const NexaHistoryStatus(
              label: 'في الطريق',
              tone: NexaHistoryStatusTone.info,
            ),
            last: const NexaHistoryPreview(
              fromUser: false,
              text: 'طلبك في الطريق، بقيت عشر دقائق تقريبًا',
            ),
          ),
          _row('conv_2', now.subtract(const Duration(days: 1))),
        ],
        locale: const Locale('ar'),
        scale: 2,
        skin: skin,
      );
      expect(
        Directionality.of(tester.element(find.byKey(const Key('nexa_list')))),
        TextDirection.rtl,
      );
      // The tile is on the start side: the right in Arabic.
      final row = tester.getRect(find.byKey(const Key('nexa_list_conv_1')));
      final tile = tester.getRect(
        find.byKey(const Key('nexa_list_tile_conv_1')),
      );
      expect(tile.right, greaterThan(row.center.dx));
      expect(tester.takeException(), isNull);
    });
  }
}
