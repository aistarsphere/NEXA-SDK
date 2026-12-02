// A live call survives navigation, so the client's conversation methods and
// the SDK's own pages are reachable during a call. What they may do then:
// the call keeps its conversation, its pending requests and its one owner;
// a destructive or unsafe action is refused, nothing is reset.
import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/call_host.dart';
import 'support/location_fixture.dart';

const _tools = 'ses_1';

ConversationEvent _review(String id, int seq) => ConversationEvent.tryParse({
  'type': 'interaction_presented',
  'event_id': 'evt_$id',
  'session_id': _tools,
  'sequence': seq,
  'occurred_at': clock.now().toUtc().toIso8601String(),
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'kind': 'proposal',
  'state': 'presented',
  'requires_tap': true,
  'payload_version': 'pv_1',
  'answerable': ['approve', 'reject', 'cancel'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'Booking'},
    'summary': {'en': 'A table for two'},
  },
  'confirmation': {'ui': true, 'voice': false},
})!;

/// A server history that really forgets what was deleted.
final class _Server implements NexaConversationsApi {
  final ids = ['conv_a', 'conv_b', 'conv_c'];
  final calls = <String>[];

  @override
  bool get canList => true;
  @override
  bool supportsDeletion(NexaDeletionScope scope) => true;

  @override
  Future<NexaHistoryPage> list({String? cursor, int limit = 20}) async =>
      NexaHistoryPage([for (final (i, id) in ids.indexed) entry(id, i)]);

  static NexaHistoryEntry entry(String id, [int i = 0]) => NexaHistoryEntry(
    id: id,
    kind: NexaHistoryKind.chat,
    sessionId: id,
    startedAt: DateTime.utc(2026, 1, 1, i),
    updatedAt: DateTime.utc(2026, 1, 1, i),
    title: 'Talk $id',
    messageCount: 2,
  );

  @override
  Future<NexaDeletionReceipt> delete(
    NexaDeletionScope scope, {
    String? conversationId,
  }) async {
    calls.add('${scope.name}:${conversationId ?? '-'}');
    if (scope == NexaDeletionScope.conversation) {
      ids.remove(conversationId);
    } else {
      ids.clear();
    }
    return const NexaDeletionReceipt(state: NexaDeletionState.completed);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => false;
}

void main() {
  final host = CallHost();
  late ToolStreamTransport chat;
  late LocGateway gw;
  late LocPhone phone;
  late _Server server;
  var seq = 0;

  StarSphereClient client() => host.client;
  StarSphereToolCallController tools() => host.client.toolCalls;
  StarSphereInteractionController callIx() =>
      host.client.callInteractions.controller;
  StarSphereCallAttention attention() => host.voice.attention!;

  void routesFor(String id) {
    final path = locPath(id);
    gw.routes['POST $path/approval'] = (r) => (
      200,
      (r.body! as Map)['granted'] == true
          ? locCall('awaiting_client', id: id)
          : locCall('denied', id: id),
    );
    gw.routes['GET $path'] = (r) => (200, locCall('awaiting_client', id: id));
    gw.routes['POST $path/result'] = (r) {
      final body = r.body! as Map;
      return (
        200,
        body['error'] != null
            ? locCall(
                'failed',
                id: id,
                error: body['error'] as Map<String, Object?>,
              )
            : locCall(
                'succeeded',
                id: id,
                result: body['result'] as Map<String, Object?>,
              ),
      );
    };
  }

  Iterable<LocReq> posts() => gw.requests.where((r) => r.method == 'POST');

  /// [run] to its end under the test clock; the error it threw, or null.
  Future<Object?> run_(WidgetTester tester, Future<void> Function() run) async {
    Object? error;
    var done = false;
    unawaited(
      Future.sync(run).then(
        (_) => done = true,
        onError: (Object e) {
          error = e;
          done = true;
        },
      ),
    );
    for (var i = 0; i < 60 && !done; i++) {
      await live(tester, 1);
    }
    expect(done, isTrue, reason: 'the call returned');
    return error;
  }

  Future<void> init(WidgetTester tester, {String? conversation}) async {
    seq = 0;
    await phone_(tester);
    chat = ToolStreamTransport({_tools, 'ses_2'});
    phone = LocPhone(state: LocationPermissionState.granted, services: false);
    server = _Server();
    await host.init(
      tester,
      chat: chat,
      clientTools: NexaClientToolOptions(locationPlatform: phone),
      history: NexaHistoryOptions(
        cache: InMemoryHistoryStore(),
        server: server,
      ),
      toolsGrant: const VoiceToolsGrant(
        enabled: true,
        sessionId: _tools,
        grantedCapabilities: ['interactions', 'interactions.proposal/1'],
      ),
    );
    gw = LocGateway();
    host.client.injector<Dio>().httpClientAdapter = gw;
    for (final id in ['tc_consent', 'tc_wait', 'tc_new']) {
      routesFor(id);
    }
    await tester.pumpWidget(const SizedBox());
    if (conversation != null) {
      await run_(tester, () => host.client.resumeConversation(conversation));
    }
    addTearDown(
      () => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
  }

  Future<void> startCall(WidgetTester tester) async {
    unawaited(host.voice.start());
    await live(tester);
    expect(host.voice.state.value.isActive, isTrue);
    expect(host.client.callInteractions.sessionId, isNotNull);
  }

  /// A consent that waits for the user's answer.
  void consent(String id) => tools().ingestVoice(
    'tool_call_requested',
    locCall('awaiting_approval', id: id),
    toolsSessionId: host.client.callInteractions.sessionId,
  );

  /// An approved location request that waits for the user to turn the
  /// location on.
  Future<void> waitingLocation(WidgetTester tester, String id) async {
    consent(id);
    await tester.pump();
    unawaited(tools().decide(id, allow: true));
    await live(tester, 6);
    expect(tools().activity(id)!.location, StarSphereLocationState.servicesOff);
  }

  void review(String id) => chat
      .streams[host.client.callInteractions.sessionId]!
      .add(_review(id, ++seq));

  /// A waiting consent, a location request waiting for the user and a
  /// presented review, all of the live call.
  Future<void> pendingRequests(WidgetTester tester) async {
    consent('tc_consent');
    await waitingLocation(tester, 'tc_wait');
    review('itx_1');
    await live(tester, 4);
    expectIntact();
  }

  group('1. deleting during a live call', () {
    testWidgets('the call\'s own conversation: refused, nothing changes', (
      tester,
    ) async {
      await init(tester, conversation: 'conv_a');
      await startCall(tester);
      await pendingRequests(tester);
      final history = client().history!;
      await run_(tester, history.refresh);
      expect(history.entries.map((e) => e.conversationId), contains('conv_a'));

      // The one rule a host asks before offering the deletion.
      expect(client().callConversationId, 'conv_a');
      expect(
        client().conversationDeletionBlock(
          NexaDeletionScope.conversation,
          conversationId: 'conv_a',
        ),
        StarSphereConversationBlock.liveCall,
      );
      expect(
        client().conversationDeletionBlock(
          NexaDeletionScope.conversation,
          conversationId: 'conv_b',
        ),
        isNull,
      );
      expect(
        history.deletionBlock(
          NexaDeletionScope.conversation,
          conversation: _Server.entry('conv_a'),
        ),
        StarSphereConversationBlock.liveCall,
      );
      late NexaDeletionOutcome outcome;
      await run_(
        tester,
        () async => outcome = await history.delete(
          NexaDeletionScope.conversation,
          conversation: _Server.entry('conv_a'),
        ),
      );
      expect(outcome.blocked, StarSphereConversationBlock.liveCall);
      expect(outcome.localRemoved, 0);
      expect(outcome.serverAvailable, isFalse);
      await run_(
        tester,
        () async => outcome = await history.retryServer(
          NexaDeletionScope.conversation,
          conversation: _Server.entry('conv_a'),
        ),
      );
      expect(outcome.blocked, StarSphereConversationBlock.liveCall);
      expect(server.calls, isEmpty, reason: 'nothing sent to the server');
      expect(history.entries.map((e) => e.conversationId), contains('conv_a'));
      expect(client().conversationId, 'conv_a');
      expectIntact();
      await host.finish(tester);
    });

    for (final scope in [
      NexaDeletionScope.allConversations,
      NexaDeletionScope.allChats,
      NexaDeletionScope.allVoice,
      NexaDeletionScope.everything,
      // These clear the media and request cards the call shows.
      NexaDeletionScope.assets,
      NexaDeletionScope.localCache,
    ]) {
      testWidgets('"${scope.name}": refused, nothing changes', (tester) async {
        await init(tester, conversation: 'conv_a');
        await startCall(tester);
        await pendingRequests(tester);
        final history = client().history!;
        await run_(tester, history.refresh);
        expect(
          client().conversationDeletionBlock(scope),
          StarSphereConversationBlock.liveCall,
        );
        late NexaDeletionOutcome outcome;
        await run_(
          tester,
          () async => outcome = await history.delete(
            scope,
            deleteLocalMedia: client().deviceActions.deleteLocalMedia,
          ),
        );
        expect(outcome.blocked, StarSphereConversationBlock.liveCall);
        expect(server.calls, isEmpty);
        expect(history.entries, hasLength(3));
        expect(client().conversationId, 'conv_a');
        expectIntact();
        await host.finish(tester);
      });
    }

    testWidgets('another conversation: deleted; the call, its conversation '
        'and its requests are untouched', (tester) async {
      await init(tester, conversation: 'conv_a');
      await startCall(tester);
      await pendingRequests(tester);
      final history = client().history!;
      await run_(tester, history.refresh);
      final listeners = host.voice.debugListenerCount;
      await run_(
        tester,
        () => history.delete(
          NexaDeletionScope.conversation,
          conversation: _Server.entry('conv_b'),
        ),
      );
      expect(server.calls, ['conversation:conv_b']);
      expect(
        history.entries.map((e) => e.conversationId),
        isNot(contains('conv_b')),
      );
      expect(client().conversationId, 'conv_a');
      expect(host.voice.debugListenerCount, listeners);
      expectIntact();
      await host.finish(tester);
    });

    testWidgets('no call: the same deletions run as before', (tester) async {
      await init(tester, conversation: 'conv_a');
      final history = client().history!;
      await run_(tester, history.refresh);
      expect(client().callConversationId, isNull);
      expect(
        client().conversationDeletionBlock(NexaDeletionScope.everything),
        isNull,
      );
      late NexaDeletionOutcome outcome;
      await run_(
        tester,
        () async => outcome = await history.delete(
          NexaDeletionScope.conversation,
          conversation: _Server.entry('conv_a'),
        ),
      );
      expect(outcome.blocked, isNull);
      await run_(tester, () => history.delete(NexaDeletionScope.everything));
      expect(server.calls, ['conversation:conv_a', 'everything:-']);
      await host.finish(tester);
    });
  });

  group('2. another conversation during a live call', () {
    testWidgets('newConversation() is refused: nothing is ended or reset', (
      tester,
    ) async {
      await init(tester, conversation: 'conv_a');
      await run_(tester, client().startSession);
      final session = client().currentSession!.sessionId;
      await startCall(tester);
      await pendingRequests(tester);

      expect(
        client().conversationSwitchBlock(),
        StarSphereConversationBlock.liveCall,
      );
      expect(client().canSwitchConversation.value, isFalse);
      final error = await run_(tester, client().newConversation);
      expect(
        error,
        isA<StarSphereConversationBlockedException>()
            .having(
              (e) => e.block,
              'block',
              StarSphereConversationBlock.liveCall,
            )
            .having(
              (e) => e.action,
              'action',
              StarSphereConversationAction.startNew,
            ),
      );
      expect(client().conversationId, 'conv_a');
      expect(client().currentSession?.sessionId, session);
      expect(chat.ended, isEmpty);
      expectIntact();
      await host.finish(tester);
    });

    testWidgets('resumeConversation(another) is refused: nothing is ended or '
        'reset', (tester) async {
      await init(tester, conversation: 'conv_a');
      await run_(tester, client().startSession);
      final session = client().currentSession!.sessionId;
      await startCall(tester);
      await pendingRequests(tester);

      expect(
        client().conversationSwitchBlock(to: 'conv_b'),
        StarSphereConversationBlock.liveCall,
      );
      // The call's own conversation can always be opened.
      expect(client().conversationSwitchBlock(to: 'conv_a'), isNull);
      final error = await run_(
        tester,
        () => client().resumeConversation('conv_b'),
      );
      expect(
        error,
        isA<StarSphereConversationBlockedException>().having(
          (e) => e.action,
          'action',
          StarSphereConversationAction.open,
        ),
      );
      expect(client().conversationId, 'conv_a');
      expect(client().currentSession?.sessionId, session);
      expect(chat.ended, isEmpty);
      expectIntact();
      await host.finish(tester);
    });

    testWidgets('the veto follows the call: open before it, closed while it '
        'is live, open again when it ended (every kind of end)', (
      tester,
    ) async {
      await init(tester, conversation: 'conv_a');
      final gate = client().canSwitchConversation;
      final seen = <bool>[];
      gate.addListener(() => seen.add(gate.value));
      expect(gate.value, isTrue);
      expect(client().conversationSwitchBlock(to: 'conv_b'), isNull);
      await startCall(tester);
      expect(gate.value, isFalse);
      await host.voice.end();
      await live(tester);
      expect(gate.value, isTrue);
      expect(seen, [false, true]);
      expect(identical(client().canSwitchConversation, gate), isTrue);
      // After the call the same actions work as before.
      expect(
        await run_(tester, () => client().resumeConversation('conv_b')),
        isNull,
      );
      expect(client().conversationId, 'conv_b');
      expect(await run_(tester, client().newConversation), isNull);
      await host.finish(tester);
    });

    testWidgets('endSession() during a call ends the chat session only: the '
        'call and its requests stay', (tester) async {
      await init(tester, conversation: 'conv_a');
      await run_(tester, client().startSession);
      final session = client().currentSession!.sessionId.value;
      await startCall(tester);
      await pendingRequests(tester);
      expect(await run_(tester, client().endSession), isNull);
      expect(chat.ended, [session]);
      expect(client().currentSession, isNull);
      expect(client().conversationId, 'conv_a');
      expectIntact();
      await host.finish(tester);
    });

    testWidgets('20 navigation attempts during a call: one call, one owner, '
        'the same requests, still answerable', (tester) async {
      await init(tester, conversation: 'conv_a');
      await run_(tester, client().startSession);
      await startCall(tester);
      await pendingRequests(tester);
      final history = client().history!;
      final listeners = host.voice.debugListenerCount;
      final sessions = chat.inner.startedConversationIds.length;
      final unseen = host.diagnostics.of('voice.request_unseen').length;

      for (var i = 0; i < 20; i++) {
        await run_(tester, client().newConversation);
        await run_(tester, () => client().resumeConversation('conv_b'));
        await run_(tester, () => client().resumeConversation('conv_a'));
        await run_(tester, history.refresh);
        await run_(
          tester,
          () => history.delete(
            NexaDeletionScope.conversation,
            conversation: _Server.entry('conv_a'),
          ),
        );
        expectIntact();
      }
      expect(host.voice.debugListenerCount, listeners);
      expect(host.provisioner.createAttempts, 1);
      expect(host.transport.grants, hasLength(1));
      expect(host.microphoneOn, 1);
      expect(chat.follows, [_tools], reason: 'one tool-session stream');
      expect(chat.inner.startedConversationIds, hasLength(sessions));
      expect(chat.ended, isEmpty);
      expect(server.calls, isEmpty);
      expect(
        host.diagnostics.of('voice.request_unseen'),
        hasLength(unseen),
        reason: 'no request was reported again',
      );
      expect(posts().where((r) => r.path.endsWith('/approval')), hasLength(1));

      // Still answerable, once, by the user.
      await run_(tester, () => tools().decide('tc_consent', allow: false));
      expect(
        posts().where((r) => r.path == '${locPath('tc_consent')}/approval'),
        hasLength(1),
      );
      expect(
        tools().activity('tc_consent')!.call.status,
        NexaToolCallStatus.denied,
      );
      tools().declineLocation('tc_wait');
      await live(tester, 6);
      final results = posts()
          .where((r) => r.path == '${locPath('tc_wait')}/result')
          .toList();
      expect(results, hasLength(1));
      expect(
        ((results.single.body! as Map)['error'] as Map)['code'],
        'cancelled',
      );
      await host.finish(tester);
    });
  });

  group('3. the call\'s own conversation is opened again', () {
    testWidgets('no chat session (voice-only start): the call\'s requests '
        'stay', (tester) async {
      await init(tester, conversation: 'conv_a');
      await startCall(tester);
      expect(client().currentSession, isNull);
      await pendingRequests(tester);

      final error = await run_(
        tester,
        () => client().resumeConversation('conv_a'),
      );
      expect(error, isNull);
      expect(client().conversationId, 'conv_a');
      expectIntact();
      // A chat session can be started for the chat view as before.
      await run_(tester, client().startSession);
      expect(client().currentSession, isNotNull);
      expectIntact();
      await host.finish(tester);
    });

    testWidgets('the chat session ended while the call is live: the call\'s '
        'requests stay', (tester) async {
      await init(tester, conversation: 'conv_a');
      await run_(tester, client().startSession);
      final old = client().currentSession!.sessionId;
      await startCall(tester);
      await pendingRequests(tester);
      // The platform ended the chat session (expiry): no client request.
      client().injector<SessionManager>().markEnded(old, 'expired');
      await live(tester, 4);
      expect(client().currentSession, isNull);
      expectIntact();

      final error = await run_(
        tester,
        () => client().resumeConversation('conv_a'),
      );
      expect(error, isNull);
      expectIntact();
      await host.finish(tester);
    });
  });

  group('4. a new call inherits nothing from an ended call', () {
    final ends = <String, Future<void> Function(WidgetTester)>{
      'hang-up': (tester) async {
        await host.voice.end();
      },
      'task removed': (tester) async {
        await host.voice.end(reason: 'task_removed');
      },
      'failure (agent lost)': (tester) async {
        host.provisioner.serverStatus = (id) => VoiceSessionStatus(
          voiceSessionId: id,
          status: 'ended',
          agentState: 'unavailable',
          endReason: 'agent_lost',
        );
        host.transport.simulateRoomDeleted();
      },
      'platform end': (tester) async {
        host.transport.emit(const RealtimeSessionEnding('idle_timeout'));
      },
    };
    for (final MapEntry(key: name, value: end) in ends.entries) {
      testWidgets('$name: the requests are closed for display, nothing is '
          'answered; the next call starts with none', (tester) async {
        await init(tester, conversation: 'conv_a');
        await startCall(tester);
        await pendingRequests(tester);
        final sent = posts().length;

        unawaited(end(tester));
        await live(tester, 40);
        expect(host.voice.state.value.isActive, isFalse);
        expect(attention().value, isFalse);
        expect(attention().waiting, 0);
        // Nothing was approved, refused or cancelled on the user's behalf.
        expect(posts(), hasLength(sent));
        // Kept as history, no longer answerable.
        final consentNow = tools().activity('tc_consent')!;
        expect(consentNow.phase, isNot(StarSphereLocalPhase.awaitingUser));
        expect(tools().activity('tc_wait')!.location, isNull);
        expect(
          tools().activity('tc_wait')!.phase,
          isNot(StarSphereLocalPhase.awaitingUser),
        );
        await run_(tester, () => tools().decide('tc_consent', allow: true));
        tools().declineLocation('tc_wait');
        await live(tester, 4);
        expect(
          posts(),
          hasLength(sent),
          reason: 'a stale card answers nothing',
        );
        final old = callIx().interactions.where((i) => i.id == 'itx_1');
        expect(old.every((i) => i.closedLocally || i.stored), isTrue);

        // The next call.
        host.provisioner.toolsGrant = const VoiceToolsGrant(
          enabled: true,
          sessionId: 'ses_2',
          grantedCapabilities: ['interactions', 'interactions.proposal/1'],
        );
        host.provisioner.serverStatus = null;
        final unseen = host.diagnostics.of('voice.request_unseen').length;
        unawaited(host.voice.start());
        await live(tester, 40);
        expect(host.voice.state.value.isActive, isTrue);
        expect(client().callInteractions.sessionId, 'ses_2');
        expect(attention().value, isFalse, reason: 'no stale attention mark');
        expect(attention().waiting, 0);
        expect(host.diagnostics.of('voice.request_unseen'), hasLength(unseen));
        expect(client().callInteractions.active.activeId, isNull);
        // The call panel of the new call draws no card of the earlier one.
        await tester.pumpWidget(
          MaterialApp(
            supportedLocales: NexaLocale.supported,
            localizationsDelegates: NexaLocale.delegates,
            home: Scaffold(
              body: SingleChildScrollView(
                child: StarSphereVoiceCompanion(
                  media: client().media,
                  controller: tools(),
                ),
              ),
            ),
          ),
        );
        await live(tester, 4);
        expect(find.byType(StarSphereToolCallCard), findsNothing);
        expect(
          find.byKey(const Key('labeeb_tc_allow_tc_consent')),
          findsNothing,
        );
        expect(
          tools().activities.where(
            (a) =>
                a.surface == NexaItemSurface.voice &&
                (a.phase == StarSphereLocalPhase.awaitingUser ||
                    a.location != null),
          ),
          isEmpty,
        );
        await run_(tester, () => tools().decide('tc_consent', allow: true));
        expect(posts(), hasLength(sent));

        // Its own request is live.
        gw.routes['POST /v1/sdk/sessions/ses_2/tool-calls/tc_new/approval'] =
            (r) => (200, locCall('denied', id: 'tc_new'));
        consent('tc_new');
        await live(tester, 4);
        expect(find.byKey(const Key('labeeb_tc_allow_tc_new')), findsOneWidget);
        expect(find.byType(StarSphereToolCallCard), findsOneWidget);
        await run_(tester, () => tools().decide('tc_new', allow: false));
        expect(posts(), hasLength(sent + 1));
        expect(attention().waiting, 0);
        await host.finish(tester);
      });
    }
  });

  testWidgets('a network drop that recovers is not the end of the call: the '
      'requests stay', (tester) async {
    await init(tester, conversation: 'conv_a');
    await startCall(tester);
    await pendingRequests(tester);
    final phases = <VoiceState>[];
    void note() => phases.add(host.voice.state.value.phase);
    host.voice.state.addListener(note);
    await host.transport.simulateDrop();
    await live(tester, 20);
    host.voice.state.removeListener(note);
    expect(phases, contains(VoiceState.reconnecting));
    expect(host.voice.state.value.isActive, isTrue);
    expectIntact();
    expect(host.diagnostics.of('tool.call_ended_closed'), isEmpty);
    await host.finish(tester);
  });

  group('5. a location request that waits for the user is a waiting '
      'request', () {
    testWidgets('services off after Allow: the control is marked; resumed: '
        'the mark goes', (tester) async {
      await init(tester, conversation: 'conv_a');
      await startCall(tester);
      expect(attention().value, isFalse);
      consent('tc_wait');
      await tester.pump();
      expect(attention().waiting, 1);
      unawaited(tools().decide('tc_wait', allow: true));
      await live(tester, 6);
      expect(
        tools().activity('tc_wait')!.location,
        StarSphereLocationState.servicesOff,
      );
      expect(attention().value, isTrue, reason: 'the user must act');
      expect(attention().waiting, 1);
      expect(host.diagnostics.of('voice.request_unseen').last, {
        'kind': 'location_action',
        'id': 'tc_wait',
      });

      // The user turned the location on: the request resumes and answers.
      phone.services = true;
      tools().recheckLocationRequests();
      await live(tester, 10);
      expect(
        posts().where((r) => r.path == '${locPath('tc_wait')}/result'),
        hasLength(1),
      );
      expect(attention().value, isFalse);
      expect(attention().waiting, 0);
      await host.finish(tester);
    });

    testWidgets('declined ("Not now"): the mark goes', (tester) async {
      await init(tester, conversation: 'conv_a');
      await startCall(tester);
      await waitingLocation(tester, 'tc_wait');
      expect(attention().value, isTrue);
      tools().declineLocation('tc_wait');
      await live(tester, 6);
      expect(attention().value, isFalse);
      await host.finish(tester);
    });
  });
}

/// The call's three requests are as the user left them: nothing answered,
/// closed or dropped.
void expectIntact() {
  final client = StarSphere.instance;
  final tools = client.toolCalls;
  final consent = tools.activity('tc_consent');
  expect(consent, isNotNull, reason: 'the consent is still there');
  expect(consent!.call.status, NexaToolCallStatus.awaitingApproval);
  expect(consent.phase, StarSphereLocalPhase.awaitingUser);
  final wait = tools.activity('tc_wait');
  expect(wait, isNotNull, reason: 'the location request is still there');
  expect(wait!.location, StarSphereLocationState.servicesOff);
  expect(wait.phase, StarSphereLocalPhase.awaitingUser);
  final review = client.callInteractions.controller.interactions.where(
    (i) => i.id == 'itx_1',
  );
  expect(review, hasLength(1), reason: 'the review is still there');
  expect(review.single.view.state, InteractionState.presented);
  expect(review.single.closedLocally, isFalse);
  expect(review.single.answering, isNull);
  expect(review.single.view.accepts(InteractionAction.approve), isTrue);
  expect(client.callInteractions.sessionId, isNotNull);
  expect(client.voice.state.value.isActive, isTrue);
  expect(client.voice.attention!.waiting, greaterThanOrEqualTo(2));
}

Future<void> phone_(WidgetTester tester) => phone(tester);

/// Frames of the test clock, each followed by a turn of the real event
/// loop: the client was created outside the test clock, so its stream
/// listeners deliver there.
Future<void> live(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 1)),
    );
  }
}
