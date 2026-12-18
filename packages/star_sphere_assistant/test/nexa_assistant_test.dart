import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('nexa_assistant/methods');
  const events = EventChannel('nexa_assistant/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Map<String, Object?> replies;

  setUp(() {
    calls = [];
    replies = {};
    messenger.setMockMethodCallHandler(methods, (call) async {
      calls.add(call);
      return replies[call.method];
    });
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(methods, null);
    messenger.setMockStreamHandler(events, null);
  });

  NexaAssistant android() => NexaAssistant(supported: true);

  test('other platforms call nothing and deliver no events', () async {
    final a = NexaAssistant(supported: false);
    await a.callEnded();
    expect(await a.events.toList(), isEmpty);
    expect(await a.callServiceFailures.toList(), isEmpty);
    expect(calls, isEmpty);
  });

  test('events of the removed assistant features are ignored', () {
    for (final type in ['activation', 'surface', 'listener', 'decision']) {
      expect(NexaAssistantEvent.fromMap({'type': type}), isNull);
    }
  });

  test('call events arrive typed on their streams', () async {
    late void Function(Object?) push;
    messenger.setMockStreamHandler(
      events,
      MockStreamHandler.inline(onListen: (_, sink) => push = sink.success),
    );
    final a = android();
    final ended = <NexaAssistantEvent>[];
    final failed = <NexaCallServiceStartFailed>[];
    final s1 = a.events.listen(ended.add);
    final s2 = a.callServiceFailures.listen(failed.add);
    await Future<void>.delayed(Duration.zero);
    push({'type': 'call', 'event': 'end_requested', 'reason': 'task_removed'});
    push({'type': 'call', 'event': 'start_failed', 'reason': 'start_failed'});
    await Future<void>.delayed(Duration.zero);
    expect(ended.single, isA<NexaCallEndRequested>());
    expect((ended.single as NexaCallEndRequested).reason, 'task_removed');
    expect(failed.single.reason, 'start_failed');
    await s1.cancel();
    await s2.cancel();
  });

  group('call foreground service', () {
    test(
      'callStarted forwards the notification text and reports the result',
      () async {
        replies['callStarted'] = {'ok': false, 'reason': 'not_foreground'};
        final r = await android().callStarted(
          title: 'LABEEB call',
          endLabel: 'End call',
          conversationId: 'conv_1',
        );
        expect(r.ok, isFalse);
        expect(r.reason, 'not_foreground');
        final call = calls.singleWhere((c) => c.method == 'callStarted');
        expect(call.arguments, {
          'title': 'LABEEB call',
          'endLabel': 'End call',
          'conversationId': 'conv_1',
        });
      },
    );

    test('callEnded reaches the platform', () async {
      await android().callEnded();
      expect(calls.map((c) => c.method), contains('callEnded'));
    });

    test('other platforms report the service as unavailable', () async {
      final r = await NexaAssistant(
        supported: false,
      ).callStarted(title: 't', endLabel: 'e');
      expect(r.ok, isFalse);
      expect(r.reason, 'unsupported');
      expect(calls, isEmpty);
    });

    test('the End call action arrives as an event', () {
      final e = NexaAssistantEvent.fromMap({
        'type': 'call',
        'event': 'end_requested',
        'reason': 'notification',
      });
      expect(e, isA<NexaCallEndRequested>());
      expect((e! as NexaCallEndRequested).reason, 'notification');
    });

    test('VOICE-02: a failed service start is parsed, and is not an '
        'assistant event (no new sealed subtype)', () {
      const m = {'type': 'call', 'event': 'start_failed', 'reason': 'boom'};
      expect(NexaCallServiceStartFailed.tryParse(m)?.reason, 'boom');
      expect(NexaAssistantEvent.fromMap(m), isNull);
      expect(
        NexaCallServiceStartFailed.tryParse(const {
          'type': 'call',
          'event': 'end_requested',
        }),
        isNull,
      );
    });
  });

  group('incoming calls', () {
    test('changes arrive typed; other events are not calls', () async {
      late void Function(Object?) push;
      messenger.setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (_, sink) => push = sink.success),
      );
      final a = android();
      final got = <NexaIncomingCall>[];
      final ended = <NexaAssistantEvent>[];
      final s1 = a.incomingCalls.listen(got.add);
      final s2 = a.events.listen(ended.add);
      await Future<void>.delayed(Duration.zero);
      push({
        'type': 'incoming_call',
        'event': 'answered',
        'call_id': 'c1',
        'conversation_id': 'conv',
      });
      push({'type': 'incoming_call', 'event': 'missed', 'call_id': 'c2'});
      push({'type': 'incoming_call', 'event': 'bogus', 'call_id': 'c3'});
      push({'type': 'call', 'event': 'end_requested', 'reason': 'x'});
      await Future<void>.delayed(Duration.zero);
      expect(got, const [
        NexaIncomingCall(
          callId: 'c1',
          state: NexaIncomingCallState.answered,
          conversationId: 'conv',
        ),
        NexaIncomingCall(callId: 'c2', state: NexaIncomingCallState.missed),
      ]);
      expect(ended, hasLength(1), reason: 'calls are not assistant events');
      await s1.cancel();
      await s2.cancel();
    });

    test('a cold-start answer is taken once; the end is reported', () async {
      final a = android();
      replies['incomingCalls.takeAnswered'] = {
        'type': 'incoming_call',
        'event': 'answered',
        'call_id': 'c1',
        'conversation_id': null,
      };
      expect(
        await a.takeAnsweredIncomingCall(),
        const NexaIncomingCall(
          callId: 'c1',
          state: NexaIncomingCallState.answered,
        ),
      );
      replies.remove('incomingCalls.takeAnswered');
      expect(await a.takeAnsweredIncomingCall(), isNull);
      await a.incomingCallEnded('c1');
      expect(calls.last.method, 'incomingCalls.ended');
      expect(calls.last.arguments, {'callId': 'c1'});
    });

    test('iOS: incoming calls without the call service; token and pushes '
        'go to the platform', () async {
      final a = NexaAssistant(supported: false, incomingCallsSupported: true);
      replies['incomingCalls.voipToken'] = 'abc';
      replies['incomingCalls.handlePush'] = true;
      expect(await a.incomingCallsVoipToken(), 'abc');
      expect(
        await a.handleIncomingCallPush({'ss_kind': 'call.cancel'}),
        isTrue,
      );
      expect(calls.last.arguments, {
        'data': {'ss_kind': 'call.cancel'},
      });
      await a.callEnded();
      expect(calls.map((c) => c.method), isNot(contains('callEnded')));
      expect(
        NexaIncomingCall.tryParse(const {
          'type': 'incoming_call',
          'event': 'ended',
          'call_id': 'c1',
        })?.state,
        NexaIncomingCallState.ended,
      );
    });

    test('other platforms call nothing', () async {
      final a = NexaAssistant(supported: false);
      expect(await a.incomingCallsVoipToken(), isNull);
      expect(await a.handleIncomingCallPush(const {}), isFalse);
      expect(await a.takeAnsweredIncomingCall(), isNull);
      await a.incomingCallEnded('c1');
      expect(await a.incomingCalls.toList(), isEmpty);
      expect(calls, isEmpty);
    });
  });
}
