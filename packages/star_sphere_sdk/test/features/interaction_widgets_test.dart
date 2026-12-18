// interaction/v1 renderers (Phase 2): every valid contract fixture in
// English and Arabic, each form field type, button rules, stale revisions,
// field issues, cards selection and the confirmation hints.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_1';
const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};
const _fixtures =
    '../star_sphere_core/test/fixtures/interaction_v1/fixtures/valid';

Map<String, Object?> _fixture(String name) =>
    (jsonDecode(File('$_fixtures/$name.json').readAsStringSync()) as Map)
        .cast<String, Object?>();

Map<String, Object?> _viewJson(
  String id,
  Map<String, Object?> document, {
  String toolCallId = 'tc_1',
  int revision = 1,
  String state = 'presented',
  String? payloadVersion = 'q1',
  String? supersedes,
  String? expiresAt,
  List<String>? answerable,
  Map<String, Object?>? outcome,
  bool? voice = false,
  bool requiresTap = false,
  String? approvedVia,
}) {
  final cards = document['kind'] == 'cards';
  return {
    'interaction_id': id,
    'tool_call_id': toolCallId,
    'revision': revision,
    'kind': document['kind'],
    'state': state,
    'expires_at': expiresAt,
    'supersedes': supersedes,
    'requires_tap': requiresTap,
    'payload_version': cards ? null : payloadVersion,
    'answerable':
        answerable ??
        (state != 'presented'
            ? <String>[]
            : cards
            ? ['select']
            : [
                'approve',
                'reject',
                if (document['form'] != null) 'edit',
                'cancel',
              ]),
    'document': document,
    'outcome': outcome,
    'confirmation': voice == null ? null : {'ui': true, 'voice': voice},
    'approved_via': approvedVia,
  };
}

int _seq = 0;

ConversationEvent _event(String type, Map<String, Object?> fields) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...fields,
    })!;

typedef _Answer = ({String id, Map<String, Object?> body});

final class _FakeApi implements StarSphereInteractionApi {
  final List<_Answer> answers = [];
  final Map<String, InteractionView> views = {};
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(
    String sessionId,
    String interactionId,
  ) async {
    final v = views[interactionId];
    if (v == null) {
      throw const StarSphereInteractionException(
        code: 'interaction_not_found',
        status: 404,
      );
    }
    return v;
  }

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) {
    answers.add((id: interactionId, body: answer.toJson()));
    return onAnswer!(interactionId, answer);
  }
}

/// No network in tests: images render as a keyed box.
Widget _stubImage(
  BuildContext context,
  InteractionImage image, {
  required double? width,
  required double? height,
}) => SizedBox(key: ValueKey('img:${image.url}'), width: width, height: height);

Widget _host(Widget child, {String lang = 'en', bool stubImages = true}) =>
    MaterialApp(
      locale: Locale(lang),
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      home: Scaffold(
        body: StarSphereInteractionTheme(
          style: StarSphereInteractionStyle(
            imageBuilder: stubImages ? _stubImage : null,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ),
      ),
    );

void main() {
  late _FakeApi api;
  late StarSphereInteractionController c;

  setUp(() {
    _seq = 0;
    api = _FakeApi();
    c = StarSphereInteractionController(
      api: api,
      presentArmingDelay: Duration.zero,
    );
  });

  tearDown(() => c.dispose());

  Future<void> present(WidgetTester tester, Map<String, Object?> view) async {
    await tester.runAsync(() => c.attachSession(_sid, grantedTokens: _granted));
    c.ingest(_event('interaction_presented', view));
  }

  Future<void> pumpCard(
    WidgetTester tester,
    String id, {
    String lang = 'en',
    StarSphereInteractionUrlOpener? onOpenUrl,
  }) async {
    await tester.pumpWidget(
      _host(
        StarSphereInteractionCard(
          controller: c,
          interactionId: id,
          onOpenUrl: onOpenUrl,
        ),
        lang: lang,
      ),
    );
    await tester.pump();
  }

  group('fixtures render in en and ar', () {
    for (final lang in ['en', 'ar']) {
      for (final name in [
        'proposal-order',
        'proposal-editable',
        'proposal-booking',
        'proposal-permission',
        'cards-results',
      ]) {
        testWidgets('$name ($lang)', (tester) async {
          final doc = _fixture(name);
          await present(tester, _viewJson('itx_F0000001', doc));
          await pumpCard(tester, 'itx_F0000001', lang: lang);
          expect(tester.takeException(), isNull);
          final card = find.byKey(const Key('ix_card_itx_F0000001'));
          expect(card, findsOneWidget);
          expect(
            Directionality.of(tester.element(card)),
            lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
          );
          final title = (doc['title']! as Map)[lang] as String;
          expect(find.text(title), findsWidgets);
        });
      }
      testWidgets('form-standalone ($lang)', (tester) async {
        final form = InteractionDocument.parse(_fixture('form-standalone'));
        await tester.pumpWidget(
          _host(
            StarSphereInteractionForm(form: form as FormDocument),
            lang: lang,
          ),
        );
        expect(tester.takeException(), isNull);
        final f = find.byKey(const Key('ix_form'));
        expect(
          Directionality.of(tester.element(f)),
          lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
        );
        for (final id in [
          'quantity',
          'size',
          'extras',
          'address',
          'new_address',
          'tip',
          'rating',
          'day',
          'slot',
          'deliver_at',
          'contactless',
          'notes',
        ]) {
          expect(find.byKey(Key('ix_field_$id')), findsOneWidget, reason: id);
        }
      });
    }
  });

  group('bidi and money', () {
    testWidgets('each string isolates by its first strong character; '
        'amounts are LTR isolates, never computed', (tester) async {
      await present(
        tester,
        _viewJson('itx_B0000001', _fixture('proposal-order')),
      );
      await pumpCard(tester, 'itx_B0000001', lang: 'ar');
      final title = tester.widget<Text>(
        find.descendant(
          of: find.byKey(const Key('ix_title')),
          matching: find.byType(Text),
        ),
      );
      expect(title.textDirection, TextDirection.rtl);
      final money = tester
          .widgetList<StarSphereMoneyText>(find.byType(StarSphereMoneyText))
          .first;
      final text = tester.widget<Text>(
        find.descendant(of: find.byWidget(money), matching: find.byType(Text)),
      );
      expect(text.textDirection, TextDirection.ltr);
      expect(text.data, endsWith(money.money.currency));
      expect(
        starSphereMoneyLabel(
          const InteractionMoney(amount: '25000.5', currency: 'IQD'),
        ),
        '25,000.5 IQD',
      );
      expect(starSphereFirstStrongDirection('123 Main'), TextDirection.ltr);
      expect(starSphereFirstStrongDirection('١٢ شارع'), TextDirection.rtl);
      expect(starSphereFirstStrongDirection('42'), isNull);
    });

    testWidgets('RTL card: a Latin-leading fact value keeps its LTR run but '
        'is aligned to the same edge as the Arabic values', (tester) async {
      const latin = 'S-1042 (عينة)';
      const arabic = 'متجر المثال';
      final doc = _fixture('proposal-order')
        ..['facts'] = [
          {
            'label': {'ar': 'المتجر', 'en': 'Store'},
            'value': {'ar': arabic, 'en': 'Example Store'},
          },
          {
            'label': {'ar': 'رقم الطلب', 'en': 'Order'},
            'value': {'ar': latin, 'en': latin},
          },
        ];
      await present(tester, _viewJson('itx_L0000001', doc));
      await pumpCard(tester, 'itx_L0000001', lang: 'ar');

      RenderParagraph paragraph(String text) => tester.renderObject(
        find.descendant(
          of: find.byKey(Key(text == latin ? 'ix_fact_1' : 'ix_fact_0')),
          matching: find.text(text),
        ),
      );
      final l = paragraph(latin);
      final a = paragraph(arabic);
      expect(l.textDirection, TextDirection.ltr, reason: 'its own run');
      expect(a.textDirection, TextDirection.rtl);
      // Design "Fact row": the values sit at the end edge (left in RTL);
      // the Latin run and the Arabic one end at the same edge.
      double leftEdge(RenderParagraph p, String text) {
        final boxes = p.getBoxesForSelection(
          TextSelection(baseOffset: 0, extentOffset: text.length),
        );
        final left = boxes.map((b) => b.left).reduce((x, y) => x < y ? x : y);
        return p.localToGlobal(Offset(left, 0)).dx;
      }

      expect(leftEdge(l, latin), closeTo(leftEdge(a, arabic), 1));

      // LTR (en): the value at the end edge (right).
      await pumpCard(tester, 'itx_L0000001');
      final en = tester.renderObject<RenderParagraph>(
        find.descendant(
          of: find.byKey(const Key('ix_fact_1')),
          matching: find.text(latin),
        ),
      );
      final card = tester.getRect(
        find.byKey(const Key('ix_card_itx_L0000001')),
      );
      final enBoxes = en.getBoxesForSelection(
        const TextSelection(baseOffset: 0, extentOffset: latin.length),
      );
      final enRight = en
          .localToGlobal(
            Offset(
              enBoxes.map((b) => b.right).reduce((x, y) => x > y ? x : y),
              0,
            ),
          )
          .dx;
      expect(enRight, greaterThan(card.center.dx));
    });

    testWidgets('default images: plain network image, capped, no headers', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          const StarSphereInteractionImage(
            InteractionImage(
              url: 'https://media.example.com/a.jpg',
              alt: LText({'en': 'Item A'}),
              width: 4000,
            ),
            height: 80,
          ),
          stubImages: false,
        ),
      );
      final image = tester.widget<Image>(find.byType(Image));
      final provider = image.image as ResizeImage;
      final net = provider.imageProvider as NetworkImage;
      expect(net.url, 'https://media.example.com/a.jpg');
      expect(net.headers, isNull);
      expect(provider.width, 1024);
      expect(find.bySemanticsLabel('Item A'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      tester.takeException();
    });
  });

  group('form fields', () {
    Future<Map<String, Object?>?> fill(WidgetTester tester) async {
      Map<String, Object?>? sent;
      final form =
          InteractionDocument.parse(_fixture('form-standalone'))
              as FormDocument;
      await tester.pumpWidget(
        _host(StarSphereInteractionForm(form: form, onSubmit: (v) => sent = v)),
      );
      Future<void> tap(String key) async {
        await tester.ensureVisible(find.byKey(Key(key)));
        await tester.tap(find.byKey(Key(key)));
        await tester.pumpAndSettle();
      }

      // quantity: stepper from the default 2.
      await tap('ix_qty_inc_quantity');
      await tap('ix_qty_inc_quantity');
      // choice chips: the disabled option cannot be chosen.
      await tap('ix_opt_size_xl');
      await tap('ix_opt_size_small');
      // multi choice, max 2: the third cannot be added.
      await tap('ix_opt_extras_e1');
      await tap('ix_opt_extras_e2');
      await tap('ix_opt_extras_e3');
      // choice cards.
      await tap('ix_opt_address_addr_2');
      // composite (address).
      await tester.enterText(
        find.byKey(const Key('ix_input_new_address.city')),
        'Erbil',
      );
      // money and number as strings (Arabic-Indic digits normalised).
      await tester.enterText(find.byKey(const Key('ix_input_tip')), '١٠٠٠');
      await tester.enterText(find.byKey(const Key('ix_input_rating')), '4.5');
      // date: the picker's initial day within [min, max].
      await tap('ix_pick_day');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      // toggle, multiline text.
      await tap('ix_toggle_contactless');
      await tester.enterText(
        find.byKey(const Key('ix_input_notes')),
        'Ring\ntwice',
      );
      await tester.pump();
      await tap('ix_form_submit');
      return sent;
    }

    testWidgets('every type sends its contract value', (tester) async {
      final v = await fill(tester);
      expect(v, isNotNull);
      expect(v!['quantity'], 4);
      expect(v['size'], 'small');
      expect(v['extras'], ['e1', 'e2']);
      expect(v['address'], 'addr_2');
      expect(v['new_address'], {'city': 'Erbil'});
      expect(v['tip'], {'amount': '1000', 'currency': 'IQD'});
      expect(v['rating'], '4.5');
      expect(v['day'], matches(RegExp(r'^2026-1[12]-\d\d$')));
      expect(v['contactless'], isTrue);
      expect(v['notes'], 'Ring\ntwice');
      expect(v.containsKey('slot'), isFalse);
    });

    testWidgets('time snaps to step_minutes; datetime is sent in UTC', (
      tester,
    ) async {
      Map<String, Object?>? sent;
      final form =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'form',
                'fields': [
                  {
                    'id': 'slot',
                    'type': 'time',
                    'label': {'en': 'Slot'},
                    'step_minutes': 30,
                  },
                  {
                    'id': 'at',
                    'type': 'datetime',
                    'label': {'en': 'At'},
                  },
                ],
              })
              as FormDocument;
      await tester.pumpWidget(
        _host(StarSphereInteractionForm(form: form, onSubmit: (v) => sent = v)),
      );
      await tester.tap(find.byKey(const Key('ix_pick_slot')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ix_pick_at')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pump();
      final slot = sent!['slot']! as String;
      expect(int.parse(slot.substring(3)) % 30, 0);
      expect(sent!['at'], matches(RegExp(r'^\d{4}-\d\d-\d\dT\d\d:\d\d:00Z$')));
    });

    testWidgets('read-only fields show their default and are never sent; '
        'local validation blocks a bad submit', (tester) async {
      Map<String, Object?>? sent;
      final form =
          InteractionDocument.parse({
                'schema': 'interaction/v1',
                'kind': 'form',
                'fields': [
                  {
                    'id': 'city',
                    'type': 'text',
                    'label': {'en': 'City'},
                    'read_only': true,
                    'default': 'Baghdad',
                  },
                  {
                    'id': 'name',
                    'type': 'text',
                    'label': {'en': 'Name'},
                    'required': true,
                    'input': 'plain',
                  },
                ],
              })
              as FormDocument;
      await tester.pumpWidget(
        _host(StarSphereInteractionForm(form: form, onSubmit: (v) => sent = v)),
      );
      expect(find.text('Baghdad'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pump();
      expect(sent, isNull);
      expect(find.byKey(const Key('ix_issue_name')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('ix_input_name')), 'Sara');
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pump();
      expect(sent, {'name': 'Sara'});
    });
  });

  group('proposal buttons', () {
    testWidgets('disabled while answering; a double tap sends one request', (
      tester,
    ) async {
      final gate = Completer<InteractionView>();
      api.onAnswer = (_, _) => gate.future;
      await present(
        tester,
        _viewJson('itx_P0000001', _fixture('proposal-order')),
      );
      await pumpCard(tester, 'itx_P0000001');
      final confirm = find.byKey(const Key('ix_confirm_itx_P0000001'));
      // The card is taller than the test view: Confirm is scrolled to.
      await tester.ensureVisible(confirm);
      await tester.pump();
      await tester.tap(confirm);
      await tester.pump();
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pump();
      expect(api.answers, hasLength(1));
      expect(api.answers.single.body, {
        'action': 'approve',
        'revision': 1,
        'payload_version': 'q1',
      });
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('ix_reject_itx_P0000001')),
            )
            .onPressed,
        isNull,
      );
      gate.complete(
        InteractionView.tryParse(
          _viewJson(
            'itx_P0000001',
            _fixture('proposal-order'),
            state: 'executing',
            outcome: {'status': 'pending'},
          ),
        ),
      );
      await tester.pump();
      await tester.pump();
      // After the tap: decided, the buttons are gone, the state shows.
      expect(confirm, findsNothing);
      expect(find.text('In progress…'), findsOneWidget);
    });

    testWidgets('expiry: countdown, then the buttons are disabled', (
      tester,
    ) async {
      final at = DateTime.now().toUtc().add(const Duration(seconds: 3));
      await present(
        tester,
        _viewJson(
          'itx_E0000001',
          _fixture('proposal-order'),
          expiresAt: at.toIso8601String(),
        ),
      );
      await pumpCard(tester, 'itx_E0000001');
      expect(
        find.byKey(const Key('ix_countdown_itx_E0000001')),
        findsOneWidget,
      );
      final confirm = find.byKey(const Key('ix_confirm_itx_E0000001'));
      expect(tester.widget<FilledButton>(confirm).onPressed, isNotNull);
      await tester.pump(const Duration(seconds: 4));
      await tester.pump();
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      expect(find.text('Expired'), findsOneWidget);
      await tester.tap(confirm, warnIfMissed: false);
      expect(api.answers, isEmpty);
    });

    testWidgets('stale_revision: the newer revision renders, nothing is '
        'resubmitted', (tester) async {
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'stale_revision',
        status: 409,
      );
      api.views['itx_S0000001'] = InteractionView.tryParse(
        _viewJson(
            'itx_S0000001',
            _fixture('proposal-order'),
            state: 'superseded',
          )
          ..['superseded_by'] = 'itx_S0000002'
          ..['reason'] = 'stale',
      )!;
      final newer = _fixture('proposal-order')
        ..['title'] = {'en': 'Updated order'};
      api.views['itx_S0000002'] = InteractionView.tryParse(
        _viewJson(
          'itx_S0000002',
          newer,
          revision: 2,
          payloadVersion: 'q2',
          supersedes: 'itx_S0000001',
        ),
      )!;
      await present(
        tester,
        _viewJson('itx_S0000001', _fixture('proposal-order')),
      );
      await tester.pumpWidget(_host(StarSphereInteractionList(controller: c)));
      await tester.ensureVisible(
        find.byKey(const Key('ix_confirm_itx_S0000001')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('ix_confirm_itx_S0000001')));
      // Not pumpAndSettle: it would run through the 1.5 s arming fill.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(api.answers, hasLength(1));
      expect(find.text('Updated order'), findsOneWidget);
      expect(find.byKey(const Key('ix_card_itx_S0000001')), findsNothing);
      // Never silent: the replacing card says it changed...
      expect(
        find.byKey(const Key('ix_review_updated_itx_S0000002')),
        findsOneWidget,
      );
      expect(
        find.text(
          'This review was updated. Please check it again before confirming.',
        ),
        findsOneWidget,
      );
      // ...and Confirm is held for a moment (Reject is not).
      FilledButton confirm() => tester.widget<FilledButton>(
        find.byKey(const Key('ix_confirm_itx_S0000002')),
      );
      expect(confirm().onPressed, isNull);
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('ix_reject_itx_S0000002')),
            )
            .onPressed,
        isNotNull,
      );
      // A repeated tap during arming sends nothing.
      await tester.tap(
        find.byKey(const Key('ix_confirm_itx_S0000002')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(api.answers, hasLength(1));
      await tester.pump(c.reviewArmingDelay);
      expect(confirm().onPressed, isNotNull);
      // The notice stays until the user decides; nothing was resubmitted.
      expect(
        find.byKey(const Key('ix_review_updated_itx_S0000002')),
        findsOneWidget,
      );
      expect(api.answers, hasLength(1));
    });

    testWidgets('Arabic: the updated-review notice', (tester) async {
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'stale_revision',
        status: 409,
      );
      api.views['itx_S0000001'] = InteractionView.tryParse(
        _viewJson(
            'itx_S0000001',
            _fixture('proposal-order'),
            state: 'superseded',
          )
          ..['superseded_by'] = 'itx_S0000002'
          ..['reason'] = 'stale',
      )!;
      api.views['itx_S0000002'] = InteractionView.tryParse(
        _viewJson(
          'itx_S0000002',
          _fixture('proposal-order'),
          revision: 2,
          payloadVersion: 'q2',
          supersedes: 'itx_S0000001',
        ),
      )!;
      await present(
        tester,
        _viewJson('itx_S0000001', _fixture('proposal-order')),
      );
      await tester.pumpWidget(
        _host(StarSphereInteractionList(controller: c), lang: 'ar'),
      );
      await tester.ensureVisible(
        find.byKey(const Key('ix_confirm_itx_S0000001')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('ix_confirm_itx_S0000001')));
      await tester.pumpAndSettle();
      expect(
        find.text('تم تحديث هذه المراجعة. يرجى مراجعتها مرة أخرى قبل التأكيد.'),
        findsOneWidget,
      );
      await tester.pump(c.reviewArmingDelay);
    });

    testWidgets('invalid_values: issues under their fields, values kept', (
      tester,
    ) async {
      api.onAnswer = (_, _) async => throw const StarSphereInteractionException(
        code: 'invalid_values',
        status: 422,
        issues: [InteractionIssue(field: 'rating', code: 'out_of_range')],
      );
      final doc = _fixture('proposal-editable')..remove('field_errors');
      await present(tester, _viewJson('itx_V0000001', doc));
      await pumpCard(tester, 'itx_V0000001');
      await tester.ensureVisible(
        find.byKey(const Key('ix_opt_address_addr_1')),
      );
      await tester.tap(find.byKey(const Key('ix_opt_address_addr_1')));
      await tester.ensureVisible(find.byKey(const Key('ix_input_rating')));
      await tester.enterText(find.byKey(const Key('ix_input_rating')), '4.5');
      await tester.ensureVisible(find.byKey(const Key('ix_form_submit')));
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pumpAndSettle();
      expect(api.answers.single.body['action'], 'edit');
      expect(find.byKey(const Key('ix_issue_rating')), findsOneWidget);
      expect(find.text('Out of the allowed range'), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('ix_input_rating')))
            .controller!
            .text,
        '4.5',
      );
    });

    testWidgets("provider field_errors show the provider's message", (
      tester,
    ) async {
      await present(
        tester,
        _viewJson('itx_V0000002', _fixture('proposal-editable')),
      );
      await pumpCard(tester, 'itx_V0000002');
      expect(
        find.byKey(const Key('ix_issue_new_address.city')),
        findsOneWidget,
      );
      expect(find.text('We do not deliver to this city.'), findsOneWidget);
    });

    testWidgets('edit replaces the proposal in place', (tester) async {
      final v2 = InteractionView.tryParse(
        _viewJson(
          'itx_R0000002',
          _fixture('proposal-editable')..['title'] = {'en': 'Re-priced'},
          revision: 2,
          payloadVersion: 'q2',
          supersedes: 'itx_R0000001',
        ),
      )!;
      api.onAnswer = (_, _) async => v2;
      await present(
        tester,
        _viewJson('itx_R0000001', _fixture('proposal-editable')),
      );
      await tester.pumpWidget(_host(StarSphereInteractionList(controller: c)));
      await tester.ensureVisible(
        find.byKey(const Key('ix_opt_address_addr_1')),
      );
      await tester.tap(find.byKey(const Key('ix_opt_address_addr_1')));
      await tester.ensureVisible(find.byKey(const Key('ix_form_submit')));
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pumpAndSettle();
      final body = api.answers.single.body;
      expect(body['action'], 'edit');
      expect(body['revision'], 1);
      expect(body['payload_version'], 'q1');
      expect((body['values']! as Map)['address'], 'addr_1');
      expect(find.text('Re-priced'), findsOneWidget);
      expect(find.byKey(const Key('ix_card_itx_R0000001')), findsNothing);
      // The user's own re-price: no "updated" notice, Confirm at once.
      expect(
        find.byKey(const Key('ix_review_updated_itx_R0000002')),
        findsNothing,
      );
      expect(
        tester
            .widget<FilledButton>(
              find.byKey(const Key('ix_confirm_itx_R0000002')),
            )
            .onPressed,
        isNotNull,
      );
    });
  });

  group('hints and states', () {
    testWidgets('voice hint only when confirmation.voice is true', (
      tester,
    ) async {
      await present(
        tester,
        _viewJson('itx_H0000001', _fixture('proposal-order'), voice: true),
      );
      await pumpCard(tester, 'itx_H0000001');
      expect(find.byKey(const Key('ix_hint_voice')), findsOneWidget);
      expect(find.byKey(const Key('ix_hint_tap')), findsNothing);
    });

    for (final (label, voice, tap) in [
      ('voice false', false, false),
      ('no confirmation', null, false),
      ('requires_tap', true, true),
    ]) {
      testWidgets('tap hint: $label', (tester) async {
        await present(
          tester,
          _viewJson(
            'itx_H0000002',
            _fixture('proposal-order'),
            voice: voice,
            requiresTap: tap,
          ),
        );
        await pumpCard(tester, 'itx_H0000002');
        expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);
        expect(find.byKey(const Key('ix_hint_voice')), findsNothing);
      });
    }

    testWidgets('high risk gets the stronger treatment', (tester) async {
      await present(
        tester,
        _viewJson(
          'itx_K0000001',
          _fixture('proposal-permission'),
          requiresTap: true,
        ),
      );
      await pumpCard(tester, 'itx_K0000001');
      expect(find.byKey(const Key('ix_high_risk')), findsOneWidget);
      expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);
    });

    testWidgets('approved by voice renders the confirmed state', (
      tester,
    ) async {
      await present(
        tester,
        _viewJson('itx_A0000001', _fixture('proposal-order'), voice: true),
      );
      await pumpCard(tester, 'itx_A0000001');
      c.ingest(
        _event('interaction_updated', {
          'interaction_id': 'itx_A0000001',
          'tool_call_id': 'tc_1',
          'revision': 1,
          'state': 'approved',
          'approved_via': 'voice',
        }),
      );
      await tester.pump();
      expect(find.text('Confirmed by voice'), findsOneWidget);
      expect(find.byKey(const Key('ix_confirm_itx_A0000001')), findsNothing);
      c.ingest(
        _event('interaction_updated', {
          'interaction_id': 'itx_A0000001',
          'tool_call_id': 'tc_1',
          'revision': 1,
          'state': 'succeeded',
          'outcome': {
            'status': 'succeeded',
            'message': {'en': 'Order placed.'},
          },
        }),
      );
      await tester.pump();
      expect(find.text('Done'), findsOneWidget);
      expect(find.text('Order placed.'), findsOneWidget);
    });

    testWidgets('progress line is transient, never a success', (tester) async {
      await tester.runAsync(
        () => c.attachSession(_sid, grantedTokens: _granted),
      );
      await tester.pumpWidget(_host(StarSphereInteractionList(controller: c)));
      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_9',
          'tool': 'shop.order',
          'state': 'acknowledged',
          'message': {'en': 'Preparing your order…'},
        }),
      );
      await tester.pump();
      expect(find.text('Preparing your order…'), findsOneWidget);
      expect(find.text('Done'), findsNothing);
      c.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_9',
          'tool': 'shop.order',
          'state': 'finished',
        }),
      );
      await tester.pump();
      expect(find.text('Preparing your order…'), findsNothing);
    });
  });

  group('cards', () {
    Map<String, Object?> listCards() => {
      ..._fixture('cards-results'),
      'layout': 'list',
      'items': [
        for (final id in ['p1', 'p2'])
          {
            'id': id,
            'title': {'en': 'Item $id'},
            'actions': [
              {
                'id': 'choose',
                'label': {'en': 'Choose $id'},
                'kind': 'select',
              },
            ],
          },
      ],
    };

    testWidgets('one choice: chosen marked, others disabled', (tester) async {
      api.onAnswer = (id, a) async => InteractionView.tryParse(
        _viewJson(
          id,
          listCards(),
          answerable: const [],
          outcome: {
            'selected': {'item_id': a.itemId, 'action_id': a.actionId},
          },
        ),
      )!;
      await present(tester, _viewJson('itx_C0000001', listCards()));
      await pumpCard(tester, 'itx_C0000001');
      await tester.tap(find.byKey(const Key('ix_select_p1_choose')));
      await tester.pumpAndSettle();
      expect(api.answers.single.body, {
        'action': 'select',
        'revision': 1,
        'item_id': 'p1',
        'action_id': 'choose',
      });
      // The chosen row's action becomes "✓ Chosen"; the others lock.
      expect(find.byKey(const Key('ix_chosen_p1')), findsOneWidget);
      expect(find.byKey(const Key('ix_select_p1_choose')), findsNothing);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('ix_select_p2_choose')))
            .onPressed,
        isNull,
      );
    });

    testWidgets('assistant_busy: transient notice and a retry', (tester) async {
      var busy = true;
      api.onAnswer = (id, a) async {
        if (busy) {
          throw const StarSphereInteractionException(
            code: 'assistant_busy',
            status: 409,
            retryable: true,
          );
        }
        return InteractionView.tryParse(
          _viewJson(
            id,
            listCards(),
            answerable: const [],
            outcome: {
              'selected': {'item_id': a.itemId, 'action_id': a.actionId},
            },
          ),
        )!;
      };
      await present(tester, _viewJson('itx_C0000002', listCards()));
      await pumpCard(tester, 'itx_C0000002');
      await tester.tap(find.byKey(const Key('ix_select_p2_choose')));
      await tester.pumpAndSettle();
      expect(find.text('Try again when the reply finishes.'), findsOneWidget);
      busy = false;
      await tester.tap(find.byKey(const Key('ix_retry_itx_C0000002')));
      await tester.pumpAndSettle();
      expect(api.answers, hasLength(2));
      expect(api.answers.last.body['item_id'], 'p2');
      expect(find.byKey(const Key('ix_chosen_p2')), findsOneWidget);
      expect(find.text('Try again when the reply finishes.'), findsNothing);
    });

    testWidgets('superseded cards are greyed out', (tester) async {
      await present(tester, _viewJson('itx_C0000003', listCards()));
      c.ingest(
        _event('interaction_presented', {
          ..._viewJson('itx_C0000004', listCards()),
          'tool_call_id': 'tc_2',
        }),
      );
      c.ingest(
        _event('interaction_updated', {
          'interaction_id': 'itx_C0000003',
          'tool_call_id': 'tc_1',
          'revision': 1,
          'state': 'superseded',
          'reason': 'new_cards',
        }),
      );
      await tester.pumpWidget(_host(StarSphereInteractionList(controller: c)));
      expect(find.byKey(const Key('ix_greyed_itx_C0000003')), findsOneWidget);
      expect(find.byKey(const Key('ix_greyed_itx_C0000004')), findsNothing);
    });

    testWidgets('grid uses two columns on a phone; open_url opens https', (
      tester,
    ) async {
      tester.view
        ..physicalSize = const Size(400, 900)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final opened = <Uri>[];
      final grid = {..._fixture('cards-results'), 'layout': 'grid'};
      await present(tester, _viewJson('itx_C0000005', grid));
      await pumpCard(tester, 'itx_C0000005', onOpenUrl: opened.add);
      expect(find.byKey(const Key('ix_grid_2')), findsOneWidget);
      // The select is the tile's round add button; the link is a quiet
      // text action under it (design "Grid tile").
      await tester.ensureVisible(find.byKey(const Key('ix_open_p1_more')));
      await tester.tap(find.byKey(const Key('ix_open_p1_more')));
      await tester.pumpAndSettle();
      expect(opened.single.scheme, 'https');
    });
  });

  testWidgets('capability fallback: the list renders nothing', (tester) async {
    await tester.runAsync(
      () => c.attachSession(
        _sid,
        grantedTokens: const {'textChat', 'toolCalling'},
      ),
    );
    c.ingest(
      _event(
        'interaction_presented',
        _viewJson('itx_N0000001', _fixture('proposal-order')),
      ),
    );
    await tester.pumpWidget(_host(StarSphereInteractionList(controller: c)));
    expect(find.byKey(const Key('ix_card_itx_N0000001')), findsNothing);
  });
}
