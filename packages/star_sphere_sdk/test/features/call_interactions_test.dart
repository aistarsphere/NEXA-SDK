// interaction/v1 §9.1 on the phone: a voice call's reviews and cards arrive
// on the call's tool session event stream (not the voice channel). The SDK
// follows that stream for the length of the call, with a controller of its
// own (the chat's interactions are untouched), and shows call cards
// display-only in the voice companion.
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _tools = 'ses_tools';
const _granted = {
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

final class _Transport implements ChatTransport {
  final List<({String session, int after})> follows = [];
  final List<StreamController<ConversationEvent>> streams = [];

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) {
    follows.add((session: sessionId.value, after: afterSequence));
    final c = StreamController<ConversationEvent>();
    streams.add(c);
    return c.stream;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _Api implements StarSphereInteractionApi {
  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw UnimplementedError();

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) => throw UnimplementedError();
}

Map<String, Object?> _cards(int n) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': 'list',
  'title': {'en': 'Restaurants'},
  'items': [
    for (var i = 0; i < n; i++)
      {
        'id': 'r$i',
        'title': {'en': 'Restaurant $i'},
        'subtitle': {'en': 'Baghdad'},
        'actions': [
          {
            'id': 'choose',
            'label': {'en': 'Choose'},
            'kind': 'select',
          },
        ],
      },
  ],
};

ConversationEvent _presented(
  String id, {
  required int seq,
  String session = _tools,
  int items = 2,
}) => ConversationEvent.tryParse({
  'type': 'interaction_presented',
  'event_id': 'evt_$seq',
  'session_id': session,
  'sequence': seq,
  'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'kind': 'cards',
  'state': 'presented',
  'requires_tap': false,
  // A call's cards are display-only (§9.1).
  'answerable': <String>[],
  'document': _cards(items),
  'confirmation': {'ui': true, 'voice': false},
})!;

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
  late _Transport transport;
  late StarSphereCallInteractions call;

  setUp(() {
    transport = _Transport();
    call = StarSphereCallInteractions(
      transport: transport,
      controller: StarSphereInteractionController(api: _Api()),
      retryDelay: const Duration(milliseconds: 2),
      maxRetryDelay: const Duration(milliseconds: 4),
      maxRetries: 3,
    );
  });

  tearDown(() => call.dispose());

  test('follows the tool session when interactions are granted', () async {
    await call.begin(_tools, _granted);
    expect(transport.follows, [(session: _tools, after: 0)]);
    transport.streams.single.add(_presented('itx_1', seq: 3));
    await pumpEventQueue();
    expect(call.controller.interactions.map((i) => i.id), ['itx_1']);
    expect(
      call.controller.interactions.single.canAnswer(InteractionAction.select),
      isFalse,
      reason: 'cards in a call are display-only',
    );
  });

  test('without the interactions grant nothing is followed', () async {
    await call.begin(_tools, {'toolCalling'});
    expect(transport.follows, isEmpty);
    expect(call.sessionId, isNull);
  });

  test('a closed stream is followed again after the last sequence', () async {
    await call.begin(_tools, _granted);
    transport.streams.single.add(_presented('itx_1', seq: 4));
    await pumpEventQueue();
    await transport.streams.single.close();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(transport.follows.last, (session: _tools, after: 4));
    // A replayed event is not applied twice.
    transport.streams.last.add(_presented('itx_1', seq: 4));
    transport.streams.last.add(_presented('itx_2', seq: 5));
    await pumpEventQueue();
    expect(call.controller.interactions.map((i) => i.id), ['itx_1', 'itx_2']);
  });

  test('a quiet call keeps following through idle closes', () async {
    await call.begin(_tools, _granted);
    for (var i = 0; i < 8; i++) {
      // The server closed the idle stream (transient, no event between).
      transport.streams.last.addError(
        const TransportException('Event stream interrupted.', retryable: true),
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(transport.follows, hasLength(9));
    expect(call.sessionId, _tools);
  });

  test('online: a network failure is offline until followed again; an '
      'idle interruption is not', () async {
    await call.begin(_tools, _granted);
    final seen = <bool>[];
    call.online.addListener(() => seen.add(call.online.value));
    transport.streams.last.addError(
      const TransportException('Event stream interrupted.', retryable: true),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(seen, isEmpty, reason: 'idle close: still online');
    transport.streams.last.addError(
      const NetworkException(NexaErrorCode.networkTimeout, 'slow'),
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));
    expect(seen, isEmpty, reason: 'a timeout is not offline');
    expect(call.controller.offline, isFalse);
    transport.streams.last.addError(
      const NetworkException(NexaErrorCode.networkOffline, 'down'),
    );
    await pumpEventQueue();
    expect(seen, [false]);
    expect(call.controller.offline, isTrue);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(seen, [false, true]);
    await pumpEventQueue();
    expect(call.controller.answersAvailable, isTrue);
  });

  test('non-retryable failures in a row stop following', () async {
    await call.begin(_tools, _granted);
    for (var i = 0; i < 6; i++) {
      if (transport.streams.last.hasListener) {
        transport.streams.last.addError(
          const AuthenticationException('Token refused.'),
        );
      }
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(transport.follows, hasLength(4), reason: '1 + maxRetries (3)');
  });

  test('the tool session ending stops following', () async {
    await call.begin(_tools, _granted);
    transport.streams.single.add(
      ConversationEvent.tryParse({
        'type': 'session_ended',
        'event_id': 'evt_end',
        'session_id': _tools,
        'sequence': 2,
        'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
        'reason': 'server_ended',
      })!,
    );
    await pumpEventQueue();
    await transport.streams.single.close();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(transport.follows, hasLength(1));
  });

  test('the call end stops following and closes its interactions', () async {
    await call.begin(_tools, _granted);
    transport.streams.single.add(_presented('itx_1', seq: 1));
    await pumpEventQueue();
    await call.end();
    expect(call.sessionId, isNull);
    expect(transport.streams.single.hasListener, isFalse);
    expect(
      call.controller.interactions.single.view.state,
      InteractionState.cancelled,
    );
    // No resubscription after the end.
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(transport.follows, hasLength(1));
  });

  testWidgets('the voice companion shows a long call card list bounded, '
      'without Select', (tester) async {
    await tester.runAsync(() => call.begin(_tools, _granted));
    transport.streams.single.add(_presented('itx_1', seq: 1, items: 20));
    await tester.runAsync(pumpEventQueue);
    final media = NexaConversationMedia();
    final tools = StarSphereToolCallController(
      api: StarSphereSdkClient(Dio()),
      media: media,
      tools: const [],
    );
    addTearDown(media.dispose);
    addTearDown(tools.dispose);
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: Column(
            children: [
              StarSphereVoiceCompanion(
                media: media,
                controller: tools,
                interactions: call.controller,
              ),
              StarSphereInteractionSurface(
                active: call.active,
                availableHeight: 600,
                voice: true,
              ),
              const Expanded(child: Placeholder(key: Key('call_controls'))),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('ix_surface')), findsOneWidget);
    expect(find.text('Restaurant 0'), findsOneWidget);
    // The call controls keep their room: the list scrolls inside.
    expect(
      tester.getSize(find.byKey(const Key('call_controls'))).height,
      greaterThan(200),
    );
    expect(tester.takeException(), isNull);
    // Read-only in a call (design "Results during a call"): no Select
    // buttons at all, numbered rows instead.
    expect(find.byKey(const Key('ix_select_r0_choose')), findsNothing);
    expect(find.byKey(const Key('ix_ordinal_1')), findsOneWidget);
  });
}
