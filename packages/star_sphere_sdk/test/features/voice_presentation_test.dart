// Voice presentation (design "04 · Voice": speaking + progress, read-only
// results, review & tap, compact call over chat, dark expanded): forms are
// never edited by voice, the tap-required lock line, ordinals in the host's
// digits, the provider phrase under the caption, the orb and the panel
// above the call controls, and the call's pill and interactions over the
// chat.
import 'dart:async';
import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/nexa_voice_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _NoApi implements StarSphereInteractionApi {
  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw const StarSphereInteractionException(code: 'interaction_not_found');

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String id,
    InteractionAnswer answer,
  ) => throw const StarSphereInteractionException(code: 'unavailable');
}

final class _Grant implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

const _sid = 'ses_call_tools';
const _granted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.cards/1',
};
int _seq = 0;

ConversationEvent _event(String type, Map<String, Object?> f) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_${++_seq}',
      'session_id': _sid,
      'sequence': _seq,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      ...f,
    })!;

ConversationEvent _cards(String id, {int items = 3, String tc = 'tc_c'}) =>
    _event('interaction_presented', {
      'interaction_id': id,
      'tool_call_id': tc,
      'revision': 1,
      'kind': 'cards',
      'state': 'presented',
      'answerable': const <String>[],
      'document': {
        'schema': 'interaction/v1',
        'kind': 'cards',
        'layout': 'list',
        'title': {'en': 'Nearby', 'ar': 'القريبة'},
        'items': [
          for (var i = 0; i < items; i++)
            {
              'id': 'p$i',
              'title': {'en': 'Place $i', 'ar': 'مكان $i'},
              'actions': [
                {
                  'id': 'choose',
                  'label': {'en': 'Choose', 'ar': 'اختيار'},
                  'kind': 'select',
                },
              ],
            },
        ],
      },
      'confirmation': {'ui': true, 'voice': false},
    });

ConversationEvent _review(
  String id, {
  int revision = 1,
  bool voice = false,
  bool form = false,
  bool requiresTap = false,
  String tc = 'tc_r',
}) => _event('interaction_presented', {
  'interaction_id': id,
  'tool_call_id': tc,
  'revision': revision,
  'kind': 'proposal',
  'state': 'presented',
  'requires_tap': requiresTap,
  'payload_version': 'pv_$revision',
  'answerable': ['approve', 'reject', 'cancel', if (form) 'edit'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'Booking'},
    'summary': {'en': 'A table for four on Friday.'},
    'risk': 'low',
    if (form)
      'form': {
        'schema': 'interaction/v1',
        'kind': 'form',
        'fields': [
          {
            'id': 'note',
            'type': 'text',
            'label': {'en': 'Note'},
          },
        ],
      },
  },
  'confirmation': {'ui': true, 'voice': voice},
});

Future<void> _settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// The tooltips of every node in the semantics tree.
Set<String> _semanticsTooltips(WidgetTester tester) {
  final out = <String>{};
  void visit(SemanticsNode n) {
    if (n.tooltip.isNotEmpty) out.add(n.tooltip);
    n.visitChildren((c) {
      visit(c);
      return true;
    });
  }

  visit(
    tester.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!,
  );
  return out;
}

Widget _app(Widget child, {StarSphereInteractionStyle? style}) => MaterialApp(
  supportedLocales: NexaLocale.supported,
  localizationsDelegates: NexaLocale.delegates,
  home: Scaffold(
    body: style == null
        ? child
        : StarSphereInteractionTheme(style: style, child: child),
  ),
);

void main() {
  // These tests describe the adaptive detents (Peek, drag-to-resize, the
  // call's 42 % list share); the full-viewport default has its own tests.
  setUp(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.adaptive,
  );
  tearDown(
    () => StarSphereActiveInteractionController.defaultLayout =
        StarSphereSurfaceLayout.fullViewport,
  );
  late StarSphereInteractionController ix;
  late StarSphereActiveInteractionController active;

  Future<void> attach(WidgetTester tester) async {
    _seq = 0;
    ix = StarSphereInteractionController(
      api: _NoApi(),
      presentArmingDelay: Duration.zero,
      reviewArmingDelay: Duration.zero,
      fromCall: true,
    );
    addTearDown(ix.dispose);
    await tester.runAsync(
      () => ix.attachSession(_sid, grantedTokens: _granted),
    );
    active = StarSphereActiveInteractionController(ix);
    addTearDown(active.dispose);
  }

  group('review in a call', () {
    testWidgets('a form is read-only with "Edit on the screen"; its button '
        'opens the chat; Confirm still works by tap', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_F1', form: true));
      var opened = 0;
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            voice: true,
            onEditForm: () => opened++,
          ),
        ),
      );
      await _settle(tester);
      expect(
        find.byKey(const Key('ix_form_edit_on_screen_itx_F1')),
        findsOneWidget,
      );
      expect(find.text('Edit on the screen'), findsOneWidget);
      // Shown, never editable here.
      expect(find.byKey(const ValueKey('ix_form_ro_itx_F1')), findsOneWidget);
      expect(find.byKey(const ValueKey('ix_form_itx_F1')), findsNothing);
      // Design "Forms · in a call": the values as label / value rows,
      // nothing to type into.
      expect(find.byKey(const Key('ix_field_note')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('ix_form_ro_itx_F1')),
          matching: find.byType(TextField),
        ),
        findsNothing,
      );
      await tester.ensureVisible(
        find.byKey(const Key('ix_form_open_in_chat_itx_F1')),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('ix_form_open_in_chat_itx_F1')));
      expect(opened, 1);
      // Approve rules are unchanged: Confirm is a tap.
      final confirm = tester.widget<FilledButton>(
        find.byKey(const Key('ix_confirm_itx_F1')),
      );
      expect(confirm.onPressed, isNotNull);
    });

    testWidgets('without a host callback only the note shows', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_F2', form: true));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            voice: true,
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('Edit on the screen'), findsOneWidget);
      expect(
        find.byKey(const Key('ix_form_open_in_chat_itx_F2')),
        findsNothing,
      );
    });

    testWidgets('in chat (not a call) the form stays editable', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_F3', form: true));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(active: active, availableHeight: 560),
        ),
      );
      await _settle(tester);
      expect(find.byKey(const ValueKey('ix_form_itx_F3')), findsOneWidget);
      expect(find.text('Edit on the screen'), findsNothing);
    });
  });

  group('tap-required in a call', () {
    Future<void> show(WidgetTester tester, {bool voice = true}) async {
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            voice: voice,
          ),
        ),
      );
      await _settle(tester);
    }

    testWidgets('a later revision: lock + "this update needs a tap" even '
        'when the provider allows voice', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_T2', revision: 2, voice: true));
      await show(tester);
      expect(find.byKey(const Key('ix_hint_voice_off')), findsOneWidget);
      expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
      expect(
        find.text('This update needs a tap — voice confirmation is off'),
        findsOneWidget,
      );
    });

    testWidgets('requires_tap and voice false: the lock line', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_T3', requiresTap: true, voice: true));
      await show(tester);
      expect(
        find.text('This needs a tap — voice confirmation is off'),
        findsOneWidget,
      );
    });

    testWidgets('revision 1 with voice allowed: "say confirm or no, or tap"', (
      tester,
    ) async {
      await attach(tester);
      ix.ingest(_review('itx_T1', voice: true));
      await show(tester);
      expect(find.byKey(const Key('ix_hint_voice')), findsOneWidget);
      expect(find.text('Say “confirm” or “no”, or tap'), findsOneWidget);
      expect(find.byKey(const Key('ix_hint_voice_off')), findsNothing);
    });

    testWidgets('outside a call the chat hint is unchanged', (tester) async {
      await attach(tester);
      ix.ingest(_review('itx_T4'));
      await show(tester, voice: false);
      expect(find.byKey(const Key('ix_hint_tap')), findsOneWidget);
      expect(find.byKey(const Key('ix_hint_voice_off')), findsNothing);
    });
  });

  group('ordinals', () {
    testWidgets('follow arabicIndicDigits', (tester) async {
      await attach(tester);
      ix.ingest(_cards('itx_O1'));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            voice: true,
          ),
          style: const StarSphereInteractionStyle(arabicIndicDigits: true),
        ),
      );
      await _settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_ordinal_2')),
          matching: find.text('٢'),
        ),
        findsOneWidget,
      );
    });

    testWidgets('Western digits by default', (tester) async {
      await attach(tester);
      ix.ingest(_cards('itx_O2'));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            voice: true,
          ),
        ),
      );
      await _settle(tester);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_ordinal_2')),
          matching: find.text('2'),
        ),
        findsOneWidget,
      );
    });
  });

  group('the call over the chat', () {
    testWidgets('a call list in the chat surface: "from the call · view '
        'only", its select is a disabled "View" with that reason', (
      tester,
    ) async {
      await attach(tester);
      ix.ingest(_cards('itx_C1'));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionSurface(
            active: active,
            availableHeight: 560,
            fromCall: true,
          ),
        ),
      );
      await _settle(tester);
      expect(find.text('From the call · view only'), findsOneWidget);
      expect(find.byKey(const Key('ix_select_p0_choose')), findsNothing);
      final view = tester.widget<FilledButton>(
        find.byKey(const Key('ix_view_only_p0')),
      );
      expect(view.onPressed, isNull);
      // Three items: Peek shows them all as horizontal tiles (design
      // "Presentation decision": ≤ 3 items), each with its "View".
      expect(
        find.byWidgetPredicate(
          (w) => w is Tooltip && w.message == 'From the call · view only',
        ),
        findsNWidgets(3),
      );
      // Chat detents, not the call's numbered rows.
      expect(find.byKey(const Key('ix_ordinal_1')), findsNothing);
    });

    testWidgets('the chip says "From the call"', (tester) async {
      await attach(tester);
      ix.ingest(_cards('itx_C2'));
      await tester.pumpWidget(
        _app(
          StarSphereInteractionReference(
            active: active,
            interactionId: 'itx_C2',
            fromCall: true,
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('From the call · 3 results'), findsOneWidget);
    });
  });

  group('call snapshots', () {
    test('a call snapshot keeps its origin in the device file only', () {
      final v = InteractionView.tryParse({
        'interaction_id': 'itx_S1',
        'tool_call_id': 'tc_s',
        'revision': 1,
        'kind': 'cards',
        'state': 'presented',
        'document': {
          'schema': 'interaction/v1',
          'kind': 'cards',
          'layout': 'list',
          'items': const <Object?>[],
        },
      })!;
      final s = InteractionSnapshot(
        view: v,
        seenAt: DateTime.utc(2026, 11, 30),
        fromCall: true,
      );
      expect(s.toJson()['origin'], 'call');
      expect(InteractionSnapshot.fromJson(s.toJson())!.fromCall, isTrue);
      final chat = InteractionSnapshot(
        view: v,
        seenAt: DateTime.utc(2026, 11, 30),
      );
      expect(chat.toJson().containsKey('origin'), isFalse);
      expect(InteractionSnapshot.fromJson(chat.toJson())!.fromCall, isFalse);
    });

    test('the origin survives the device file store', () async {
      final dir = Directory.systemTemp.createTempSync('ix_origin_');
      addTearDown(() => dir.deleteSync(recursive: true));
      JsonFileInteractionSnapshotStore store() =>
          JsonFileInteractionSnapshotStore.forAccount(
            dir,
            applicationId: 'app',
            accountKey: 'acc',
          );
      final v = InteractionView.tryParse({
        'interaction_id': 'itx_S3',
        'tool_call_id': 'tc_s',
        'revision': 1,
        'kind': 'cards',
        'state': 'presented',
        'document': {
          'schema': 'interaction/v1',
          'kind': 'cards',
          'layout': 'list',
          'items': const <Object?>[],
        },
      })!;
      await store().save('cnv_9', [
        InteractionSnapshot(
          view: v,
          seenAt: DateTime.utc(2026, 11, 30),
          fromCall: true,
        ),
      ]);
      // A new instance (as after a restart) reads it back marked.
      final loaded = await store().load('cnv_9');
      expect(loaded.single.fromCall, isTrue);
    });

    testWidgets('the call writes its snapshots marked; only the chat draws '
        'them (one chip per id), marked "from the call"', (tester) async {
      final store = InMemoryInteractionSnapshotStore();
      await attach(tester);
      ix
        ..snapshots = store
        ..conversation = (() => 'cnv_1');
      ix.ingest(_cards('itx_S2'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      final saved = await tester.runAsync(() => store.load('cnv_1'));
      expect(saved!.single.fromCall, isTrue);
      // The call never draws the conversation's stored chips itself.
      ix.reset();
      await tester.runAsync(() => ix.loadSnapshots('cnv_1'));
      expect(ix.interactions, isEmpty);
      final chat = StarSphereInteractionController(api: _NoApi())
        ..snapshots = store;
      addTearDown(chat.dispose);
      await tester.runAsync(() => chat.loadSnapshots('cnv_1'));
      final stored = chat.interaction('itx_S2')!;
      expect(stored.stored, isTrue);
      expect(stored.fromCall, isTrue);
      final chatActive = StarSphereActiveInteractionController(chat);
      addTearDown(chatActive.dispose);
      await tester.pumpWidget(
        _app(
          StarSphereInteractionReference(
            active: chatActive,
            interactionId: 'itx_S2',
          ),
        ),
      );
      await tester.pump();
      expect(find.textContaining('From the call'), findsOneWidget);
    });
  });

  group('with a live call', () {
    late StarSphereClient client;
    late MockRealtimeVoiceTransport transport;

    Future<void> init(WidgetTester tester) async {
      transport = MockRealtimeVoiceTransport();
      client = (await tester.runAsync(
        () => StarSphere.initialize(
          config: testConfig().copyWith(
            requestedCapabilities: const {
              NexaCapability.textChat,
              NexaCapability.liveVoice,
            },
          ),
          auth: MockAuthProvider(),
          overrides: NexaOverrides(
            chatTransport: MockChatTransport(
              tokenDelay: Duration.zero,
              thinkDelay: Duration.zero,
              grantedCapabilities: const {
                NexaCapability.textChat,
                NexaCapability.liveVoice,
              },
            ),
            voiceTransport: transport,
            voiceProvisioner: MockVoiceProvisioner(),
            permissionHandler: _Grant(),
          ),
        ),
      ))!;
    }

    Future<void> startCall(WidgetTester tester) async {
      unawaited(client.voice.start());
      await _settle(tester);
      expect(client.voice.state.value.isActive, isTrue);
    }

    Future<void> finish(WidgetTester tester) async {
      if (client.voice.state.value.isActive) {
        unawaited(client.voice.end());
        await _settle(tester);
      }
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(client.dispose);
    }

    Widget voiceView({VoidCallback? onOpenChat}) => NexaVoiceView(
      controller: client.voice,
      settings: client.uiSettings,
      tools: client.toolCalls,
      interactions: active,
      onOpenChat: onOpenChat,
    );

    testWidgets('the provider phrase sits under the caption; without one '
        'the generic label is back', (tester) async {
      await init(tester);
      await attach(tester);
      await tester.pumpWidget(_app(voiceView()));
      await startCall(tester);
      ix.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_p',
          'tool': 'provider.search',
          'state': 'acknowledged',
          'message': {'en': 'Looking for places nearby'},
          't_ack': '2026-11-30T10:00:00Z',
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('nexa_voice_progress')), findsOneWidget);
      expect(find.text('Looking for places nearby'), findsOneWidget);
      ix.ingest(
        _event('tool_call_progress', {
          'tool_call_id': 'tc_p',
          'tool': 'provider.search',
          'state': 'finished',
          't_ack': '2026-11-30T10:00:00Z',
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('nexa_voice_progress')), findsNothing);
      // No phrase: a running call tool shows the generic label again.
      transport.emit(
        const RealtimeToolEvent('tool_call_requested', {
          'tool_call_id': 'tc_g',
          'tool': StarSphereTools.webSearch,
          'side': 'server',
          'status': 'running',
        }),
      );
      await _settle(tester);
      expect(find.byKey(const Key('nexa_voice_progress')), findsNothing);
      expect(
        tester
            .widget<Text>(find.byKey(const Key('nexa_voice_state_label')))
            .data,
        startsWith('Working on it'),
      );
      await finish(tester);
    });

    testWidgets('avatar 190 px on the stage; while the panel is open it '
        'docks by the controls; back when it is minimised', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await init(tester);
      await attach(tester);
      await tester.pumpWidget(_app(voiceView()));
      await startCall(tester);
      final orb = find.byKey(const Key('nexa_voice_orb_slot'));
      final end = find.byKey(const Key('nexa_voice_end'));
      final mute = find.byKey(const Key('nexa_voice_mute'));
      expect(tester.getSize(orb).height, 190);
      final endRect = tester.getRect(end);
      final docked = find.byKey(const Key('nexa_voice_buddy_docked'));
      expect(docked, findsNothing);
      ix.ingest(_cards('itx_P1'));
      await tester.pump();
      await _settle(tester);
      expect(tester.getSize(orb).height, 0);
      expect(docked, findsOneWidget);
      // In the controls' row.
      expect(tester.getCenter(docked).dy, tester.getCenter(mute).dy);
      expect(tester.getCenter(end).dy, endRect.center.dy);
      await tester.tap(find.byKey(const Key('ix_surface_close')));
      await _settle(tester);
      expect(tester.getSize(orb).height, 190);
      expect(tester.getRect(end), endRect);
      expect(docked, findsNothing);
      expect(tester.takeException(), isNull);
      await finish(tester);
    });

    testWidgets('reduced motion: the orb changes size at once', (tester) async {
      await init(tester);
      await attach(tester);
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(390, 844),
            disableAnimations: true,
          ),
          child: _app(voiceView()),
        ),
      );
      await startCall(tester);
      ix.ingest(_cards('itx_P2'));
      await tester.pump();
      await tester.pump();
      expect(
        tester.getSize(find.byKey(const Key('nexa_voice_orb_slot'))).height,
        0,
      );
      await finish(tester);
    });

    testWidgets('panel: a list opens at 42 % and expands to the space above '
        'the controls on demand; controls on screen at 360 × 640', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await init(tester);
      await attach(tester);
      await tester.pumpWidget(_app(voiceView()));
      await startCall(tester);
      ix.ingest(_cards('itx_H1', items: 12));
      await _settle(tester);
      final panel = find.byKey(const Key('ix_surface'));
      final partial = tester.getSize(panel).height;
      expect(partial, lessThanOrEqualTo(640 * 0.42 + 1));
      await tester.tap(find.byKey(const Key('ix_surface_expand')));
      await _settle(tester);
      // No fixed share any more: what the call screen has above its
      // controls (checked below), and more than the partial height.
      expect(tester.getSize(panel).height, greaterThan(partial));
      for (final k in ['nexa_voice_end', 'nexa_voice_mute']) {
        final r = tester.getRect(find.byKey(Key(k)));
        expect(r.bottom, lessThanOrEqualTo(640));
        expect(r.top, greaterThanOrEqualTo(tester.getRect(panel).bottom));
      }
      expect(tester.takeException(), isNull);
      await finish(tester);
    });

    testWidgets('a form review on the call screen: "Open in chat" restores '
        'it and calls the host', (tester) async {
      await init(tester);
      await attach(tester);
      var chat = 0;
      await tester.pumpWidget(_app(voiceView(onOpenChat: () => chat++)));
      await startCall(tester);
      ix.ingest(_review('itx_V1', form: true));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_form_open_in_chat_itx_V1')));
      expect(chat, 1);
      expect(active.minimised, isFalse);
      await finish(tester);
    });

    testWidgets('call page: "Chat" leaves the call running; the pill '
        'brings the call page back; ✕ closes the page, the call goes on', (
      tester,
    ) async {
      await init(tester);
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: client.assistantView(brand: const NexaBrand(name: 'Brand')),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const Key('nexa_composer_voice')));
      await _settle(tester, 40);
      expect(client.voice.state.value.isActive, isTrue);
      await tester.tap(find.byKey(const Key('live_voice_to_chat')));
      await _settle(tester, 40);
      expect(find.byKey(const Key('live_voice_view')), findsNothing);
      expect(client.voice.state.value.isActive, isTrue);
      expect(find.byKey(const Key('star_sphere_call_pill')), findsOneWidget);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_state')));
      await _settle(tester, 40);
      expect(find.byKey(const Key('live_voice_view')), findsOneWidget);
      expect(client.voice.state.value.isActive, isTrue);
      // ✕ closes the page; the call belongs to the client and goes on
      // (voice_call_ownership_test.dart; `endCallOnPop` restores the end).
      await tester.tap(find.byKey(const Key('live_voice_close')));
      await _settle(tester, 40);
      expect(find.byKey(const Key('live_voice_view')), findsNothing);
      expect(client.voice.state.value.isActive, isTrue);
      await finish(tester);
    });

    Widget assistant() => MaterialApp(
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      home: client.assistantView(brand: const NexaBrand(name: 'Brand')),
    );

    testWidgets('a call handed to the chat goes on when that chat goes', (
      tester,
    ) async {
      await init(tester);
      await tester.pumpWidget(assistant());
      await _settle(tester);
      await tester.tap(find.byKey(const Key('nexa_composer_voice')));
      await _settle(tester, 40);
      await tester.tap(find.byKey(const Key('live_voice_to_chat')));
      await _settle(tester, 40);
      expect(client.voice.state.value.isActive, isTrue);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester);
      expect(client.voice.state.value.isActive, isTrue);
      await finish(tester);
    });

    testWidgets('endCallOnPop: a call handed to the chat ends when that '
        'chat goes', (tester) async {
      await init(tester);
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: client.assistantView(
            brand: const NexaBrand(name: 'Brand'),
            endCallOnPop: true,
          ),
        ),
      );
      await _settle(tester);
      await tester.tap(find.byKey(const Key('nexa_composer_voice')));
      await _settle(tester, 40);
      await tester.tap(find.byKey(const Key('live_voice_to_chat')));
      await _settle(tester, 40);
      expect(client.voice.state.value.isActive, isTrue);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester);
      expect(client.voice.state.value.isActive, isFalse);
      await finish(tester);
    });

    testWidgets('a call hosted elsewhere (compact panel, bare voiceView) '
        'survives a chat page going away', (tester) async {
      await init(tester);
      await tester.pumpWidget(assistant());
      await _settle(tester);
      await startCall(tester);
      await tester.pumpWidget(const SizedBox());
      await _settle(tester);
      expect(client.voice.state.value.isActive, isTrue);
      await finish(tester);
    });

    testWidgets('client wiring: the call controller writes marked snapshots '
        'to the host store; a new conversation clears its chips', (
      tester,
    ) async {
      final store = InMemoryInteractionSnapshotStore();
      transport = MockRealtimeVoiceTransport();
      client = (await tester.runAsync(
        () => StarSphere.initialize(
          config: testConfig().copyWith(
            requestedCapabilities: const {
              NexaCapability.textChat,
              NexaCapability.liveVoice,
            },
          ),
          auth: MockAuthProvider(),
          interactionSnapshots: store,
          overrides: NexaOverrides(
            chatTransport: MockChatTransport(
              tokenDelay: Duration.zero,
              thinkDelay: Duration.zero,
            ),
            voiceTransport: transport,
            voiceProvisioner: MockVoiceProvisioner(),
            permissionHandler: _Grant(),
          ),
        ),
      ))!;
      final call = client.callInteractions.controller;
      expect(call.fromCall, isTrue);
      expect(call.snapshots, same(store));
      call.conversation = () => 'cnv_w';
      await tester.runAsync(
        () => call.attachSession(_sid, grantedTokens: _granted),
      );
      _seq = 0;
      call.ingest(_cards('itx_W1'));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      final saved = await tester.runAsync(() => store.load('cnv_w'));
      expect(saved!.single.fromCall, isTrue);
      // Outside a call the next conversation starts without them.
      await tester.runAsync(client.newConversation);
      expect(call.interactions, isEmpty);
      await tester.runAsync(client.dispose);
    });

    testWidgets('a chat list and a call list docked together at 360 × 640 '
        'with the keyboard up: the chat list steps aside, no overflow', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await init(tester);
      await attach(tester);
      final chatIx = StarSphereInteractionController(api: _NoApi());
      addTearDown(chatIx.dispose);
      await tester.runAsync(
        () => chatIx.attachSession(_sid, grantedTokens: _granted),
      );
      final base = client.chatView() as NexaChatView;
      Widget build(double keyboard) => MediaQuery(
        data: MediaQueryData(
          size: const Size(360, 640),
          viewInsets: EdgeInsets.only(bottom: keyboard),
        ),
        child: MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: Scaffold(
            body: NexaChatView(
              createBloc: base.createBloc,
              settings: base.settings,
              media: base.media,
              toolCalls: base.toolCalls,
              interactions: chatIx,
              voice: client.voice,
              callInteractions: active,
            ),
          ),
        ),
      );
      await tester.pumpWidget(build(0));
      await _settle(tester);
      await startCall(tester);
      _seq = 0;
      chatIx.ingest(_cards('itx_D1', items: 6, tc: 'tc_d1'));
      ix.ingest(_cards('itx_D2', items: 6, tc: 'tc_d2'));
      await _settle(tester);
      // One docked surface at a time: the chat's list stepped aside to its
      // pill for the call's (client-only).
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.text('From the call · view only'), findsOneWidget);
      expect(find.byKey(const Key('ix_surface_pill')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(build(280));
      await _settle(tester);
      expect(tester.takeException(), isNull);
      expect(
        find.byKey(const Key('star_sphere_call_pill_end')),
        findsOneWidget,
      );
      await finish(tester);
    });

    Future<int Function()> chat(WidgetTester tester) async {
      var opened = 0;
      final base = client.chatView() as NexaChatView;
      await tester.pumpWidget(
        _app(
          NexaChatView(
            createBloc: base.createBloc,
            settings: base.settings,
            media: base.media,
            toolCalls: base.toolCalls,
            voice: client.voice,
            callInteractions: active,
            onOpenCall: () => opened++,
          ),
        ),
      );
      await _settle(tester);
      return () => opened;
    }

    testWidgets('chat: the call pill (state, time, mute, end) only while '
        'the call is live; tapping it returns to the call', (tester) async {
      await init(tester);
      await attach(tester);
      final opened = await chat(tester);
      expect(find.byKey(const Key('star_sphere_call_pill')), findsNothing);
      await startCall(tester);
      final pill = find.byKey(const Key('star_sphere_call_pill'));
      expect(pill, findsOneWidget);
      expect(tester.getSize(pill).height, StarSphereCallPill.height);
      expect(
        find.byKey(const Key('star_sphere_call_pill_time')),
        findsOneWidget,
      );
      expect(find.textContaining('Call · 00:0'), findsOneWidget);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_mute')));
      await _settle(tester);
      expect(client.voice.state.value.muted, isTrue);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_state')));
      expect(opened(), 1);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
      await _settle(tester);
      expect(client.voice.state.value.isActive, isFalse);
      expect(find.byKey(const Key('star_sphere_call_pill')), findsNothing);
      await finish(tester);
    });

    testWidgets('UI-14: the pill ends the call in the hang-up red, like '
        'the call screen', (tester) async {
      await init(tester);
      final theme = ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: Colors.teal,
          brightness: Brightness.dark,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: Scaffold(body: StarSphereCallPill(voice: client.voice)),
        ),
      );
      await _settle(tester);
      await startCall(tester);
      final end = tester.widget<IconButton>(
        find.byKey(const Key('star_sphere_call_pill_end')),
      );
      expect(
        end.style!.backgroundColor!.resolve(const {}),
        StarSphereCallColors.endCall,
      );
      expect(
        end.style!.foregroundColor!.resolve(const {}),
        StarSphereCallColors.onEndCall,
      );
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
      await _settle(tester);
      await finish(tester);
    });

    testWidgets('UI-05: the call pill at 200 % text keeps its height and '
        'does not overflow (en + ar)', (tester) async {
      await init(tester);
      for (final locale in const [Locale('en'), Locale('ar')]) {
        await tester.pumpWidget(
          MaterialApp(
            locale: locale,
            theme: NexaTheme.forBrightness(Brightness.light, locale),
            supportedLocales: NexaLocale.supported,
            localizationsDelegates: NexaLocale.delegates,
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
            home: Scaffold(
              body: Center(
                child: SizedBox(
                  width: 360,
                  child: StarSphereCallPill(voice: client.voice),
                ),
              ),
            ),
          ),
        );
        await _settle(tester);
        if (!client.voice.state.value.isActive) await startCall(tester);
        expect(tester.takeException(), isNull, reason: '$locale');
        final pill = find.byKey(const Key('star_sphere_call_pill'));
        expect(tester.getSize(pill).height, StarSphereCallPill.height);
        final box = tester.getRect(pill);
        for (final key in const [
          'star_sphere_call_pill_state',
          'star_sphere_call_pill_time',
        ]) {
          final r = tester.getRect(find.byKey(Key(key)));
          expect(r.top, greaterThanOrEqualTo(box.top), reason: key);
          expect(r.bottom, lessThanOrEqualTo(box.bottom), reason: key);
        }
      }
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
      await _settle(tester);
      await finish(tester);
    });

    testWidgets("chat: the call's list in the chat surface and a chip; at "
        'the end the surface closes and the chip stays', (tester) async {
      await init(tester);
      await attach(tester);
      await chat(tester);
      await startCall(tester);
      ix.ingest(_cards('itx_X1'));
      await _settle(tester);
      expect(find.byKey(const Key('ix_surface')), findsOneWidget);
      expect(find.text('From the call · view only'), findsOneWidget);
      expect(find.byKey(const Key('ix_view_only_p0')), findsOneWidget);
      expect(find.byKey(const Key('ix_ref_itx_X1')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const Key('ix_ref_itx_X1')),
          matching: find.textContaining('From the call'),
        ),
        findsOneWidget,
      );
      // The call ends: its tool session ends with it.
      unawaited(client.voice.end());
      ix.sessionEnded(_sid);
      await _settle(tester);
      expect(find.byKey(const Key('ix_surface')), findsNothing);
      expect(find.byKey(const Key('ix_ref_itx_X1')), findsOneWidget);
      await finish(tester);
    });

    testWidgets('chat: the pill sits just above the surface, the surface '
        'above the composer; the composer says the mic is busy', (
      tester,
    ) async {
      await init(tester);
      await attach(tester);
      await chat(tester);
      await startCall(tester);
      expect(find.text('Mic is in use by the call'), findsOneWidget);
      ix.ingest(_cards('itx_X5'));
      await _settle(tester);
      final pill = tester.getRect(
        find.byKey(const Key('star_sphere_call_pill')),
      );
      final surface = tester.getRect(find.byKey(const Key('ix_surface')));
      final composer = tester.getRect(
        find.byKey(const Key('nexa_composer_field')),
      );
      expect(pill.bottom, lessThanOrEqualTo(surface.top));
      expect(surface.top - pill.bottom, lessThan(16), reason: 'adjacent');
      expect(surface.bottom, lessThanOrEqualTo(composer.top));
      // Typing still works while the call holds the mic.
      await tester.enterText(
        find.byKey(const Key('nexa_composer_field')),
        'hi',
      );
      await tester.pump();
      expect(find.text('hi'), findsOneWidget);
      await finish(tester);
    });

    testWidgets('chat: over a call list in Sheet the pill stays above the '
        'scrim, clear of the sheet; mute and end work', (tester) async {
      await init(tester);
      await attach(tester);
      await chat(tester);
      await startCall(tester);
      final semantics = tester.ensureSemantics();
      ix.ingest(_cards('itx_X6', items: 6));
      await _settle(tester);
      await tester.tap(find.byKey(const Key('ix_surface_show_all')));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      // UI-02: the Sheet is modal for assistive technology, but the call
      // controls stay reachable.
      expect(
        _semanticsTooltips(tester),
        containsAll(['Mute microphone', 'End voice call']),
      );
      semantics.dispose();
      final pill = tester.getRect(
        find.byKey(const Key('star_sphere_call_pill')),
      );
      final surface = tester.getRect(find.byKey(const Key('ix_surface')));
      expect(pill.bottom, lessThanOrEqualTo(surface.top));
      // Hit-tests above the scrim.
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_mute')));
      await _settle(tester);
      expect(client.voice.state.value.muted, isTrue);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
      await _settle(tester);
      expect(client.voice.state.value.isActive, isFalse);
      await finish(tester);
    });

    testWidgets('chat: over Focus the pill is clear of the surface', (
      tester,
    ) async {
      await init(tester);
      await attach(tester);
      await chat(tester);
      await startCall(tester);
      ix.ingest(_review('itx_X7', form: true));
      await _settle(tester);
      final pill = tester.getRect(
        find.byKey(const Key('star_sphere_call_pill')),
      );
      final surface = tester.getRect(find.byKey(const Key('ix_surface')));
      expect(pill.bottom, lessThanOrEqualTo(surface.top));
      await finish(tester);
    });

    testWidgets('chat: mute and end stay one tap away over a call review in '
        'Focus', (tester) async {
      await init(tester);
      await attach(tester);
      await chat(tester);
      await startCall(tester);
      final semantics = tester.ensureSemantics();
      ix.ingest(_review('itx_X2', form: true));
      await _settle(tester);
      expect(find.byKey(const Key('ix_scrim')), findsOneWidget);
      // UI-02: Focus blocks what is under it, never the call controls.
      expect(
        _semanticsTooltips(tester),
        containsAll(['Mute microphone', 'End voice call']),
      );
      semantics.dispose();
      // In the chat the call's form is edited (not read-only).
      expect(find.byKey(const ValueKey('ix_form_itx_X2')), findsOneWidget);
      // The lock line: voice confirmation is off for this review.
      expect(find.byKey(const Key('ix_hint_voice_off')), findsOneWidget);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_mute')));
      await _settle(tester);
      expect(client.voice.state.value.muted, isTrue);
      await tester.tap(find.byKey(const Key('star_sphere_call_pill_end')));
      await _settle(tester);
      expect(client.voice.state.value.isActive, isFalse);
      await finish(tester);
    });
  });
}
