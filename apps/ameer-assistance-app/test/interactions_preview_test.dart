// Developer-only Interactions preview: SAMPLE assets, the local fake
// platform's flows through the real SDK controller and widgets, and the
// developer gate of its Settings entry.
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/assistant/assistant_settings_page.dart';
import 'package:nexa_example/brand/labeeb_brand.dart';
import 'package:nexa_example/dev/interactions_preview/interactions_preview_page.dart';
import 'package:nexa_example/dev/interactions_preview/preview_platform.dart';
import 'package:nexa_example/dev/interactions_preview/preview_samples.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void main() {
  late List<PreviewSample> samples;

  setUpAll(() async {
    samples = await loadPreviewSamples();
  });

  PreviewSample sample(String id) => samples.firstWhere((s) => s.id == id);

  group('SAMPLE assets', () {
    test('every listed sample parses to its document type', () {
      expect(samples.map((s) => s.id), [
        'ameer_order',
        'ameer_cancel',
        'proposal_order',
        'proposal_editable',
        'proposal_booking',
        'proposal_permission',
        'cards_results',
        'form_standalone',
      ]);
      for (final s in samples) {
        final doc = parsePreviewDocument(s);
        switch (s.kind) {
          case 'proposal':
            expect(doc, isA<ProposalDocument>(), reason: s.id);
          case 'cards':
            expect(doc, isA<CardsDocument>(), reason: s.id);
          case 'form':
            expect(doc, isA<FormDocument>(), reason: s.id);
          default:
            fail('unexpected kind ${s.kind} of ${s.id}');
        }
        final revised = s.revised;
        if (revised != null) {
          expect(
            InteractionDocument.parse(revised),
            isA<ProposalDocument>(),
            reason: '${s.id} revised',
          );
        }
      }
    });

    test('the AMEER samples are labelled SAMPLE/sandbox, priced in IQD, '
        'and the cancellation is high risk with requires_tap', () {
      final order =
          parsePreviewDocument(sample('ameer_order')) as ProposalDocument;
      expect(order.title.pick('en'), startsWith('SAMPLE'));
      expect(order.title.pick('ar'), startsWith('عينة'));
      expect(
        order.warnings.map((w) => w.pick('en')).join(),
        contains('sandbox'),
      );
      expect(order.totals.map((t) => t.amount.currency).toSet(), {'IQD'});
      expect(order.form, isNotNull);
      final cancel =
          parsePreviewDocument(sample('ameer_cancel')) as ProposalDocument;
      expect(cancel.title.pick('en'), startsWith('SAMPLE'));
      expect(cancel.risk, InteractionRisk.high);
      expect(cancel.requiresTap, isTrue);
      expect(sample('ameer_cancel').requiresTap, isTrue);
    });

    test('no asset names an external host (no images, no links)', () {
      final dir = Directory('assets/interactions_preview');
      final files = dir.listSync().whereType<File>().toList();
      expect(files, isNotEmpty);
      for (final f in files) {
        final text = f.readAsStringSync();
        expect(text, isNot(contains('http')), reason: f.path);
        expect(text, isNot(contains('"image')), reason: f.path);
      }
    });
  });

  group('preview flows (local fake platform)', () {
    late PreviewInteractionPlatform platform;

    Future<void> open(
      WidgetTester tester, {
      Duration latency = Duration.zero,
    }) async {
      tester.view.physicalSize = const Size(1200, 15000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      platform = PreviewInteractionPlatform(
        latency: latency,
        step: Duration.zero,
      );
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: InteractionsPreviewPage(samples: samples, platform: platform),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> add(WidgetTester tester, String id) async {
      await tester.tap(find.byKey(Key('ix_preview_add_$id')));
      await tester.pumpAndSettle();
      // A newly shown review holds Confirm for 1.5 s (design: arming after
      // present / update / restore), as for a real user.
      await tester.pump(const Duration(milliseconds: 1600));
    }

    Finder card(String id) => find.byKey(Key('ix_card_$id'));

    testWidgets('approve: approved → executing → succeeded via events', (
      tester,
    ) async {
      await open(tester);
      await add(tester, 'ameer_order');
      expect(card('itx_PREVIEW0001'), findsOneWidget);
      await tester.tap(find.byKey(const Key('ix_confirm_itx_PREVIEW0001')));
      await tester.pumpAndSettle();
      expect(platform.answers.single.body['action'], 'approve');
      expect(platform.answers.single.body['payload_version'], 'pv_preview_1');
      expect(
        platform.viewOf('itx_PREVIEW0001')!.state,
        InteractionState.succeeded,
      );
      expect(find.byKey(const Key('ix_outcome_itx_PREVIEW0001')), findsWidgets);
      expect(tester.takeException(), isNull);
    });

    testWidgets('edit → a superseding revision with a new payload_version and '
        'the canned re-priced document replaces the card in place', (
      tester,
    ) async {
      await open(tester);
      await add(tester, 'ameer_order');
      await tester.tap(find.byKey(const Key('ix_qty_inc_qty_l1')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      // Not pumpAndSettle: it would run through the 1.5 s arming fill.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      final sent = platform.answers.single.body;
      expect(sent['action'], 'edit');
      expect(sent['revision'], 1);
      expect(sent['payload_version'], 'pv_preview_1');
      expect((sent['values']! as Map)['qty_l1'], 3);

      final next = platform.viewOf('itx_PREVIEW0002')!;
      expect(next.supersedes, 'itx_PREVIEW0001');
      expect(next.revision, 2);
      expect(next.payloadVersion, 'pv_preview_2');
      // Re-priced by the (fake) platform from the canned revision; the app
      // computes nothing.
      final total = next.proposal!.totals.last.amount;
      expect((total.amount, total.currency), ('34000', 'IQD'));
      expect(
        platform.viewOf('itx_PREVIEW0001')!.state,
        InteractionState.superseded,
      );
      expect(card('itx_PREVIEW0001'), findsNothing);
      expect(card('itx_PREVIEW0002'), findsOneWidget);
      // The user's own re-price: no "updated" notice; like every newly
      // shown revision, Confirm is held 1.5 s (design: arming after
      // present / update / restore), then enabled.
      expect(
        find.byKey(const Key('ix_review_updated_itx_PREVIEW0002')),
        findsNothing,
      );
      FilledButton confirm() => tester.widget<FilledButton>(
        find.byKey(const Key('ix_confirm_itx_PREVIEW0002')),
      );
      expect(confirm().onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 1600));
      expect(confirm().onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    });

    testWidgets('reject: rejected, no buttons left', (tester) async {
      await open(tester);
      await add(tester, 'proposal_order');
      await tester.tap(find.byKey(const Key('ix_reject_itx_PREVIEW0001')));
      await tester.pumpAndSettle();
      expect(platform.answers.single.body['action'], 'reject');
      expect(
        platform.viewOf('itx_PREVIEW0001')!.state,
        InteractionState.rejected,
      );
      expect(find.byKey(const Key('ix_confirm_itx_PREVIEW0001')), findsNothing);
    });

    testWidgets('a double tap sends one request', (tester) async {
      await open(tester, latency: const Duration(milliseconds: 300));
      await add(tester, 'ameer_cancel');
      expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);
      final confirm = find.byKey(const Key('ix_confirm_itx_PREVIEW0001'));
      await tester.tap(confirm);
      await tester.pump();
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tap(confirm, warnIfMissed: false);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(platform.answers, hasLength(1));
      expect(
        platform.viewOf('itx_PREVIEW0001')!.state,
        InteractionState.succeeded,
      );
    });

    testWidgets('stale_revision: the newer revision is shown, nothing is '
        'resubmitted', (tester) async {
      await open(tester);
      await add(tester, 'ameer_order');
      platform.fault.value = PreviewFault.staleRevision;
      await tester.tap(find.byKey(const Key('ix_confirm_itx_PREVIEW0001')));
      // Not pumpAndSettle: it would run through the 1.5 s arming fill.
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }

      expect(platform.answers, hasLength(1), reason: 'never resubmitted');
      expect(platform.fault.value, PreviewFault.none, reason: 'one shot');
      expect(card('itx_PREVIEW0001'), findsNothing);
      expect(card('itx_PREVIEW0002'), findsOneWidget);
      expect(
        platform.viewOf('itx_PREVIEW0002')!.state,
        InteractionState.presented,
        reason: 'the user decides again',
      );
      // Never silent: the replacing card says it was updated and holds
      // Confirm for a moment, so the tap that hit the older revision cannot
      // carry over.
      expect(
        find.byKey(const Key('ix_review_updated_itx_PREVIEW0002')),
        findsOneWidget,
      );
      FilledButton confirm() => tester.widget<FilledButton>(
        find.byKey(const Key('ix_confirm_itx_PREVIEW0002')),
      );
      expect(confirm().onPressed, isNull);
      await tester.pump(const Duration(milliseconds: 1500));
      expect(confirm().onPressed, isNotNull);
      expect(platform.answers, hasLength(1));
      expect(tester.takeException(), isNull);
    });

    testWidgets('invalid_values: the issue shows under the form\'s first '
        'field and the card stays answerable', (tester) async {
      await open(tester);
      await add(tester, 'ameer_order');
      platform.fault.value = PreviewFault.invalidValues;
      await tester.tap(find.byKey(const Key('ix_form_submit')));
      await tester.pumpAndSettle();
      expect(platform.answers, hasLength(1));
      expect(find.byKey(const Key('ix_issue_qty_l1')), findsOneWidget);
      expect(card('itx_PREVIEW0001'), findsOneWidget);
      expect(card('itx_PREVIEW0002'), findsNothing);
    });

    testWidgets('interaction_expired closes the card', (tester) async {
      await open(tester);
      await add(tester, 'proposal_order');
      platform.fault.value = PreviewFault.expired;
      await tester.tap(find.byKey(const Key('ix_confirm_itx_PREVIEW0001')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('ix_confirm_itx_PREVIEW0001')),
        findsNothing,
        reason: 'no buttons once expired',
      );
      expect(platform.answers, hasLength(1));
    });

    testWidgets('approve timeout: the outcome arrives as events', (
      tester,
    ) async {
      await open(tester);
      await add(tester, 'ameer_order');
      platform.fault.value = PreviewFault.approveTimeout;
      await tester.tap(find.byKey(const Key('ix_confirm_itx_PREVIEW0001')));
      await tester.pumpAndSettle();
      expect(platform.answers, hasLength(1));
      expect(
        platform.viewOf('itx_PREVIEW0001')!.state,
        InteractionState.succeeded,
      );
      expect(find.byKey(const Key('ix_outcome_itx_PREVIEW0001')), findsWidgets);
    });

    testWidgets('cards: assistant_busy, then a retry selects', (tester) async {
      await open(tester);
      await add(tester, 'cards_results');
      platform.fault.value = PreviewFault.assistantBusy;
      await tester.tap(find.byKey(const Key('ix_select_p1_choose')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('ix_retry_itx_PREVIEW0001')), findsOneWidget);
      await tester.tap(find.byKey(const Key('ix_retry_itx_PREVIEW0001')));
      await tester.pumpAndSettle();
      expect(platform.answers, hasLength(2));
      expect(find.byKey(const Key('ix_chosen_p1')), findsOneWidget);
    });

    testWidgets('en/ar switch flips the direction; no network image', (
      tester,
    ) async {
      await open(tester);
      for (final s in samples) {
        await add(tester, s.id);
      }
      expect(
        Directionality.of(tester.element(card('itx_PREVIEW0001'))),
        TextDirection.ltr,
      );
      await tester.tap(find.byKey(const Key('ix_preview_lang_ar')));
      await tester.pumpAndSettle();
      expect(
        Directionality.of(tester.element(card('itx_PREVIEW0001'))),
        TextDirection.rtl,
      );
      expect(find.text('عينة · تأكيد الطلب'), findsOneWidget);
      expect(find.byKey(const Key('ix_preview_form_0')), findsOneWidget);
      expect(
        find.byWidgetPredicate((w) => w is Image && w.image is NetworkImage),
        findsNothing,
      );
      expect(find.byKey(const Key('ix_preview_banner')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('developer gate', () {
    Future<StarSphereClient> client() async {
      final c = await StarSphere.initialize(
        config: StarSphereConfig(
          applicationId: 'app_test',
          gatewayBaseUri: Uri.parse('http://localhost'),
          environment: NexaEnvironment.development,
          requestedCapabilities: const {NexaCapability.textChat},
        ),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(chatTransport: MockChatTransport()),
      );
      addTearDown(c.dispose);
      return c;
    }

    Future<void> pumpSettings(
      WidgetTester tester,
      StarSphereClient c, {
      required bool developerSection,
    }) async {
      tester.view.physicalSize = const Size(1080, 9000);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          theme: LabeebTheme.light(const Locale('en')),
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: AssistantSettingsPage(
            client: c,
            auth: MockAuthProvider(),
            developerSection: developerSection,
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    const entry = Key('settings_interactions_preview');

    testWidgets('hidden when the developer gate is off', (tester) async {
      final c = await client();
      await pumpSettings(tester, c, developerSection: false);
      expect(find.byKey(entry), findsNothing);
      expect(find.byKey(const Key('settings_playground')), findsNothing);
    });

    testWidgets('shown in the developer section; opens the preview', (
      tester,
    ) async {
      final c = await client();
      await pumpSettings(tester, c, developerSection: true);
      expect(find.byKey(entry), findsOneWidget);
      await tester.tap(find.byKey(entry));
      // The samples load from the assets meanwhile (a progress bar
      // animates): pump past the route transition instead of settling.
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
      expect(find.byType(InteractionsPreviewPage), findsOneWidget);
      expect(find.byKey(const Key('ix_preview_banner')), findsOneWidget);
      // The default page loads its samples from the app assets and runs
      // the real flow on its own local platform.
      final chip = find.byKey(const Key('ix_preview_add_ameer_cancel'));
      for (var i = 0; i < 50 && chip.evaluate().isEmpty; i++) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pump();
      expect(find.byKey(const Key('ix_card_itx_PREVIEW0001')), findsOneWidget);
      expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);
      // Leave the page: its timers and controller are disposed.
      await tester.pageBack();
      await tester.pump(const Duration(seconds: 1));
    });
  });
}
