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
}
