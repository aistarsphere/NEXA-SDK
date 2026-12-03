// interaction/v1 on the voice phone (Draft 4): the relayed confirmation card
// is shown at once and its tap approves through the tool-call approval
// route, echoing the revision the user saw; a stale revision re-reads the
// call and is never resubmitted. The chat fallback card is unchanged.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

typedef _Req = ({String method, String path, Object? body});

final class _FakeGateway implements HttpClientAdapter {
  final List<_Req> requests = [];
  final Map<String, (int, Object?) Function(_Req)> routes = {};

  /// Holds a route's answer until the future completes.
  final Map<String, Future<void>> gates = {};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body = options.data;
    if (requestStream != null) {
      final bytes = await requestStream.expand((c) => c).toList();
      body = jsonDecode(utf8.decode(bytes));
    }
    final req = (method: options.method, path: options.path, body: body);
    requests.add(req);
    final gate = gates['${options.method} ${options.path}'];
    if (gate != null) await gate;
    final handler = routes['${options.method} ${options.path}'];
    final (status, json) = handler == null
        ? (
            404,
            {
              'error': {'code': 'not_found', 'retryable': false},
            },
          )
        : handler(req);
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

const _tools = 'ses_tools';
const _base = '/v1/sdk/sessions/$_tools/tool-calls/tc_1';

Map<String, Object?> _marker({
  String id = 'itx_A0000001',
  int revision = 1,
  String pv = 'pv_1',
  bool voice = false,
  String? approvedVia,
}) => {
  'id': id,
  'revision': revision,
  'payload_version': pv,
  'confirmation': {'ui': true, 'voice': voice},
  'approved_via': ?approvedVia,
};

Map<String, Object?> _call(
  String status, {
  Map<String, Object?>? interaction,
  Object? result,
}) => {
  'tool_call_id': 'tc_1',
  'tool': 'shop.order.place',
  'side': 'server',
  'arguments': const <String, Object?>{},
  'status': status,
  'approval_required': true,
  'result':
      result ??
      (interaction == null
          ? null
          : {
              'proposal': {
                'title': 'Order',
                'question': 'Order 2 items for 25,000 IQD. Should I go ahead?',
                'lines': ['Total: 25000 IQD'],
                'risk': 'write',
              },
              'interaction': interaction,
            }),
};

Map<String, Object?> _card(String uiId) => {
  'schema': 'nexa.ui/1',
  'id': uiId,
  'category': 'choices_forms',
  'presentation': 'modal',
  'title': 'Confirm',
  'root': {
    'id': 'root',
    'type': 'column',
    'children': [
      {'id': 'title', 'type': 'text', 'text': 'Order', 'style': 'title'},
      {
        'id': 'cf_tc_1',
        'type': 'confirm',
        'message': 'Order 2 items for 25,000 IQD. Should I go ahead?',
        'confirm_label': 'Approve',
        'cancel_label': 'Reject',
        'on_confirm': {
          'type': 'send_ui_event',
          'event': 'confirm',
          'target': 'cf_tc_1',
        },
        'on_cancel': {
          'type': 'send_ui_event',
          'event': 'cancel',
          'target': 'cf_tc_1',
        },
      },
    ],
  },
};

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
  late _FakeGateway gw;
  late StarSphereToolCallController c;
  late NexaConversationMedia media;
  late List<NexaUiEvent> chatEvents;

  setUp(() {
    gw = _FakeGateway();
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.test/nexa/api'))
      ..httpClientAdapter = gw;
    media = NexaConversationMedia();
    chatEvents = [];
    c =
        StarSphereToolCallController(
            api: StarSphereSdkClient(dio),
            media: media,
            tools: const [],
          )
          ..chatSession = (() => 'ses_chat')
          ..conversation = (() => 'conv_1')
          ..uiEventSink = (e) async {
            chatEvents.add(e);
            return null;
          };
  });

  tearDown(() => c.dispose());

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  void voice(String type, Map<String, Object?> data) =>
      c.ingestVoice(type, data, toolsSessionId: _tools);

  void present({bool voiceAllowed = false}) {
    voice('tool_call_requested', _call('running'));
    voice(
      'tool_call_updated',
      _call('awaiting_approval', interaction: _marker(voice: voiceAllowed)),
    );
    voice('ui_presented', {'tool_call_id': 'tc_1', 'ui': _card('ui_1')});
  }

  Future<void> companion(WidgetTester tester) => tester.pumpWidget(
    MaterialApp(
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      home: Scaffold(
        body: StarSphereVoiceCompanion(media: media, controller: c),
      ),
    ),
  );

  List<_Req> approvals() =>
      gw.requests.where((r) => r.path.endsWith('/approval')).toList();

  testWidgets('the review shows at once; a tap approves through the '
      'approval route with the revision it showed', (tester) async {
    gw.routes['POST $_base/approval'] = (r) =>
        (200, _call('running', interaction: _marker()));
    present();
    final a = c.activity('tc_1')!;
    expect(a.isReview, isTrue);
    expect(a.phase, StarSphereLocalPhase.awaitingUser);
    await companion(tester);
    expect(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')), findsOneWidget);
    // The call's own buttons do not repeat the card's.
    expect(find.byKey(const Key('labeeb_tc_allow_tc_1')), findsNothing);

    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await tester.pump();
    await tester.tap(
      find.byKey(const Key('nexa_ui_confirm_cf_tc_1')),
      warnIfMissed: false,
    );
    await settle(tester);

    expect(approvals(), hasLength(1));
    expect(approvals().single.path, '$_base/approval');
    expect(approvals().single.body, {
      'granted': true,
      'interaction_id': 'itx_A0000001',
      'revision': 1,
      'payload_version': 'pv_1',
    });
    // Never sent as a chat ui_event.
    expect(chatEvents, isEmpty);
    expect(c.isUiExpired('ui_1'), isTrue);
  });

  testWidgets('cancel on the card rejects through the approval route', (
    tester,
  ) async {
    gw.routes['POST $_base/approval'] = (r) => (200, _call('denied'));
    present();
    await companion(tester);
    await tester.tap(find.byKey(const Key('nexa_ui_cancel_cf_tc_1')));
    await settle(tester);
    expect(approvals().single.body, {
      'granted': false,
      'interaction_id': 'itx_A0000001',
      'revision': 1,
      'payload_version': 'pv_1',
    });
  });

  testWidgets('voice hint only when confirmation.voice is true', (
    tester,
  ) async {
    present(voiceAllowed: true);
    await companion(tester);
    expect(find.byKey(const Key('ix_hint_voice')), findsOneWidget);
    expect(find.byKey(const Key('ix_hint_tap')), findsNothing);
  });

  testWidgets('in a call, the lock line otherwise (voice confirmation off)', (
    tester,
  ) async {
    present();
    await companion(tester);
    expect(find.byKey(const Key('ix_hint_voice_off')), findsOneWidget);
    expect(find.byIcon(Icons.lock_outline_rounded), findsOneWidget);
    expect(
      find.text('This needs a tap — voice confirmation is off'),
      findsOneWidget,
    );
    expect(find.byKey(const Key('ix_hint_voice')), findsNothing);
  });

  testWidgets('409 stale_revision re-reads the call; nothing is resubmitted', (
    tester,
  ) async {
    gw.routes['POST $_base/approval'] = (r) => (
      409,
      {
        'error': {'code': 'stale_revision', 'retryable': false},
      },
    );
    gw.routes['GET $_base'] = (r) => (
      200,
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    voice('tool_call_requested', _call('running'));
    voice(
      'tool_call_updated',
      _call('awaiting_approval', interaction: _marker()),
    );

    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);

    expect(approvals(), hasLength(1));
    final a = c.activity('tc_1')!;
    expect(a.interaction!.interactionId, 'itx_B0000002');
    expect(a.interaction!.revision, 2);
    expect(a.phase, StarSphereLocalPhase.awaitingUser);
    // Never silent: the newer revision is flagged and Confirm is held.
    expect(a.reviewUpdated, isTrue);
    expect(a.isArming(), isTrue);
    gw.routes['POST $_base/approval'] = (r) => (200, _call('running'));
    // A repeated tap while arming sends nothing.
    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);
    expect(approvals(), hasLength(1));
    // A new decision is the user's, and echoes the newer revision.
    await tester.pump(c.reviewArmingDelay);
    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);
    expect(approvals(), hasLength(2));
    expect((approvals().last.body! as Map)['revision'], 2);
    expect((approvals().last.body! as Map)['payload_version'], 'pv_2');
  });

  testWidgets('after a stale tap the call card shows the updated notice and '
      'holds Confirm, then enables it', (tester) async {
    gw.routes['POST $_base/approval'] = (r) => (
      409,
      {
        'error': {'code': 'stale_revision', 'retryable': false},
      },
    );
    gw.routes['GET $_base'] = (r) => (
      200,
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    present();
    await companion(tester);
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    expect(approvals(), hasLength(1));
    // The older card is closed; the call's own card shows the newer
    // revision with the notice, Confirm held.
    expect(c.isUiExpired('ui_1'), isTrue);
    expect(
      find.byKey(const Key('labeeb_tc_review_updated_tc_1')),
      findsOneWidget,
    );
    expect(
      find.text(
        'This review was updated. Please check it again before confirming.',
      ),
      findsOneWidget,
    );
    FilledButton allow() => tester.widget<FilledButton>(
      find.byKey(const Key('labeeb_tc_allow_tc_1')),
    );
    expect(allow().onPressed, isNull);
    await tester.pump(c.reviewArmingDelay);
    expect(allow().onPressed, isNotNull);
    expect(approvals(), hasLength(1), reason: 'never resubmitted');
  });

  testWidgets('a newly relayed card during arming: the notice shows and its '
      'Confirm sends nothing', (tester) async {
    gw.routes['POST $_base/approval'] = (r) => (
      409,
      {
        'error': {'code': 'stale_revision', 'retryable': false},
      },
    );
    gw.routes['GET $_base'] = (r) => (
      200,
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    present();
    await companion(tester);
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    // The platform relays the newer revision's card.
    voice('ui_presented', {'tool_call_id': 'tc_1', 'ui': _card('ui_2')});
    await tester.pump();
    expect(find.byKey(const Key('labeeb_review_updated_tc_1')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    expect(approvals(), hasLength(1));
    expect(find.byKey(const Key('nexa_ui_refused')), findsOneWidget);
    expect(find.byKey(const Key('nexa_ui_retry')), findsNothing);
    expect(
      find.text(
        'This review was updated. Please check it again before confirming.',
      ),
      findsWidgets,
    );
    // After arming, a new tap is the user's decision on revision 2.
    await tester.pump(c.reviewArmingDelay);
    gw.routes['POST $_base/approval'] = (r) => (200, _call('running'));
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    expect(approvals(), hasLength(2));
    expect((approvals().last.body! as Map)['interaction_id'], 'itx_B0000002');
  });

  testWidgets('interactions off (no result.interaction): the relayed voice '
      'card keeps the pre-Draft-4 path', (tester) async {
    // Today's production: the voice call relays a plain confirmation card
    // and the call carries no `result.interaction`.
    gw.routes['POST $_base/approval'] = (r) => (200, _call('running'));
    voice('tool_call_requested', _call('running'));
    voice('tool_call_updated', _call('awaiting_approval'));
    voice('ui_presented', {'tool_call_id': 'tc_1', 'ui': _card('ui_1')});
    final a = c.activity('tc_1')!;
    expect(a.isReview, isFalse);
    expect(a.interaction, isNull);
    expect(a.phase, StarSphereLocalPhase.idle);
    await companion(tester);
    expect(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')), findsOneWidget);
    // No review hint, no notice, no review buttons on the call card.
    expect(find.byKey(const Key('ix_hint_tap')), findsNothing);
    expect(find.byKey(const Key('ix_hint_voice')), findsNothing);
    expect(
      find.byKey(const Key('labeeb_tc_review_updated_tc_1')),
      findsNothing,
    );
    expect(find.byKey(const Key('labeeb_tc_allow_tc_1')), findsNothing);

    // The card's confirm is a ui_event, as before: no approval route.
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    expect(chatEvents, hasLength(1));
    expect(chatEvents.single.uiId, 'ui_1');
    expect(chatEvents.single.componentId, 'cf_tc_1');
    expect(chatEvents.single.event, 'confirm');
    expect(approvals(), isEmpty);
    expect(c.activity('tc_1')!.phase, StarSphereLocalPhase.idle);

    // A server call that is not a review is never approved from the
    // phone's call UI (phase idle): decide() sends nothing, as before.
    await c.decide('tc_1', allow: true);
    await settle(tester);
    expect(approvals(), isEmpty);
  });

  testWidgets('a newer revision by event while the tap is in flight: '
      'Confirm is held from the 409 on, before the re-read returns', (
    tester,
  ) async {
    final post = Completer<void>();
    final get = Completer<void>();
    gw
      ..gates['POST $_base/approval'] = post.future
      ..gates['GET $_base'] = get.future;
    gw.routes['POST $_base/approval'] = (r) => (
      409,
      {
        'error': {'code': 'stale_revision', 'retryable': false},
      },
    );
    gw.routes['GET $_base'] = (r) => (
      200,
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    present();
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: StarSphereToolCallCard(toolCallId: 'tc_1', controller: c),
        ),
      ),
    );
    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);
    // Revision 2 arrives by voice event while the tap on 1 is in flight.
    voice(
      'tool_call_updated',
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    post.complete();
    await settle(tester);
    // The re-read is still on its way: no second approval can go out.
    final a = c.activity('tc_1')!;
    expect(a.reviewUpdated, isTrue);
    expect(a.isArming(), isTrue);
    expect(
      tester
          .widget<FilledButton>(find.byKey(const Key('labeeb_tc_allow_tc_1')))
          .onPressed,
      isNull,
    );
    expect(
      find.byKey(const Key('labeeb_tc_review_updated_tc_1')),
      findsOneWidget,
    );
    expect(
      await c.decide('tc_1', allow: true).then((_) => approvals().length),
      1,
    );
    get.complete();
    await settle(tester);
    await tester.pump(c.reviewArmingDelay);
    expect(approvals(), hasLength(1), reason: 'never resubmitted');
  });

  testWidgets('re-read fails: the revision a later event brings is still '
      'flagged and held', (tester) async {
    gw.routes['POST $_base/approval'] = (r) => (
      409,
      {
        'error': {'code': 'stale_revision', 'retryable': false},
      },
    );
    gw.routes['GET $_base'] = (r) => (
      500,
      {
        'error': {'code': 'internal', 'retryable': true},
      },
    );
    present();
    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);
    expect(c.activity('tc_1')!.reviewUpdated, isFalse);
    await tester.pump(c.reviewArmingDelay);
    voice(
      'tool_call_updated',
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    final a = c.activity('tc_1')!;
    expect(a.interaction!.interactionId, 'itx_B0000002');
    expect(a.reviewUpdated, isTrue);
    expect(a.isArming(), isTrue);
    await c.decide('tc_1', allow: true);
    expect(approvals(), hasLength(1));
    await tester.pump(c.reviewArmingDelay);
  });

  testWidgets("an older revision's card sends nothing", (tester) async {
    present();
    // A newer revision arrives before the user taps the older card.
    voice(
      'tool_call_updated',
      _call(
        'awaiting_approval',
        interaction: _marker(id: 'itx_B0000002', revision: 2, pv: 'pv_2'),
      ),
    );
    final code = await c.sendUiEvent(
      const NexaUiEvent(uiId: 'ui_1', componentId: 'cf_tc_1', event: 'confirm'),
    );
    expect(code, 'stale_revision');
    expect(approvals(), isEmpty);
    expect(c.isUiExpired('ui_1'), isTrue);
  });

  testWidgets('a truncated voice result is read over HTTPS', (tester) async {
    gw.routes['GET $_base'] = (r) =>
        (200, _call('awaiting_approval', interaction: _marker()));
    voice(
      'tool_call_updated',
      _call('awaiting_approval', result: {'truncated': true}),
    );
    await settle(tester);
    expect(c.activity('tc_1')!.interaction?.interactionId, 'itx_A0000001');
    expect(c.activity('tc_1')!.phase, StarSphereLocalPhase.awaitingUser);
  });

  testWidgets('approved by voice renders the confirmed state', (tester) async {
    present(voiceAllowed: true);
    voice(
      'tool_call_updated',
      _call('running', interaction: _marker(voice: true, approvedVia: 'voice')),
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: StarSphereToolCallCard(toolCallId: 'tc_1', controller: c),
        ),
      ),
    );
    expect(find.byKey(const Key('labeeb_tc_confirmed_tc_1')), findsOneWidget);
    expect(find.text('Confirmed by voice'), findsOneWidget);
    expect(find.text('In progress…'), findsOneWidget);
    expect(find.byKey(const Key('labeeb_tc_allow_tc_1')), findsNothing);
  });

  testWidgets('the chat fallback card is unchanged: its confirm is a '
      'ui_event on the chat session', (tester) async {
    c
      ..ingest(
        ConversationEvent.tryParse({
          'type': 'tool_call_updated',
          'event_id': 'e1',
          'session_id': 'ses_chat',
          'sequence': 1,
          'occurred_at': '2026-11-29T10:00:00Z',
          ..._call('awaiting_approval', interaction: _marker()),
        })!,
      )
      ..ingest(
        ConversationEvent.tryParse({
          'type': 'ui_presented',
          'event_id': 'e2',
          'session_id': 'ses_chat',
          'sequence': 2,
          'occurred_at': '2026-11-29T10:00:01Z',
          'tool_call_id': 'tc_1',
          'ui': _card('ui_chat'),
        })!,
      );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: NexaUiView(uiId: 'ui_chat', controller: c),
        ),
      ),
    );
    expect(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')), findsOneWidget);
    expect(c.activity('tc_1')!.phase, StarSphereLocalPhase.idle);
    await tester.tap(find.byKey(const Key('nexa_ui_confirm_cf_tc_1')));
    await settle(tester);
    expect(chatEvents.single.componentId, 'cf_tc_1');
    expect(chatEvents.single.event, 'confirm');
    expect(approvals(), isEmpty);
  });

  testWidgets('with renderers granted for the call (§9.1) the review is '
      'answered on its interaction card only, on the tool session', (
    tester,
  ) async {
    const ixBase = '/v1/sdk/sessions/$_tools/interactions';
    Map<String, Object?> view(String state, List<String> answerable) => {
      'interaction_id': 'itx_A0000001',
      'tool_call_id': 'tc_1',
      'revision': 1,
      'kind': 'proposal',
      'state': state,
      'requires_tap': false,
      'payload_version': 'pv_1',
      'answerable': answerable,
      'document': {
        'schema': 'interaction/v1',
        'kind': 'proposal',
        'title': {'en': 'Order'},
        'summary': {'en': 'Order 2 items for 25,000 IQD.'},
        'risk': 'normal',
      },
      'confirmation': {'ui': true, 'voice': false},
    };
    gw.routes['GET $ixBase'] = (_) => (200, {'items': <Object?>[]});
    gw.routes['POST $ixBase/itx_A0000001/answer'] = (_) =>
        (200, view('approved', const []));
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.test/nexa/api'))
      ..httpClientAdapter = gw;
    final ix = StarSphereInteractionController(
      api: StarSphereSdkClient(dio),
      reviewArmingDelay: Duration.zero,
      presentArmingDelay: Duration.zero,
    );
    addTearDown(ix.dispose);
    final active = StarSphereActiveInteractionController(ix);
    addTearDown(active.dispose);
    await tester.runAsync(
      () => ix.attachSession(
        _tools,
        grantedTokens: const {
          'toolCalling',
          'interactions',
          'interactions.proposal/1',
        },
      ),
    );
    // The call: the tool call waits for approval (voice channel); its
    // review comes as an interaction on the tool session (no ui card).
    voice('tool_call_requested', _call('running'));
    voice(
      'tool_call_updated',
      _call('awaiting_approval', interaction: _marker()),
    );
    ix.ingest(
      ConversationEvent.tryParse({
        'type': 'interaction_presented',
        'event_id': 'evt_1',
        'session_id': _tools,
        'sequence': 1,
        'occurred_at': DateTime.now().toUtc().toIso8601String(),
        ...view('presented', const ['approve', 'reject', 'cancel']),
      })!,
    );
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: Column(
            children: [
              StarSphereVoiceCompanion(
                media: media,
                controller: c,
                interactions: ix,
              ),
              StarSphereInteractionSurface(
                active: active,
                availableHeight: 600,
                voice: true,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('ix_confirm_itx_A0000001')), findsOneWidget);
    expect(
      find.byKey(const Key('labeeb_tc_allow_tc_1')),
      findsNothing,
      reason: 'one Confirm only: the interaction card answers the call',
    );
    await tester.tap(find.byKey(const Key('ix_confirm_itx_A0000001')));
    await tester.runAsync(pumpEventQueue);
    await settle(tester);
    final answers = gw.requests
        .where((r) => r.path.endsWith('/answer'))
        .toList();
    expect(answers.single.path, '$ixBase/itx_A0000001/answer');
    expect(approvals(), isEmpty);
  });
}
