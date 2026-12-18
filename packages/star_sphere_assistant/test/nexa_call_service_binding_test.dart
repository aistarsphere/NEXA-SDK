// The call ↔ call-service wiring a host needs, in one place: the service
// runs while a call is live, and an end asked for outside the app (the
// notification, the task swiped away) ends the call before the service is
// released.
import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_assistant/star_sphere_assistant.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const methods = MethodChannel('nexa_assistant/methods');
  const events = EventChannel('nexa_assistant/events');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<String> log;
  late Map<String, Object?> startReply;
  late void Function(Object?) push;
  late ValueNotifier<bool> active;
  late Completer<void>? endGate;
  late List<String> ended;

  setUp(() {
    log = [];
    ended = [];
    endGate = null;
    startReply = {'ok': true};
    active = ValueNotifier(false);
    messenger
      ..setMockMethodCallHandler(methods, (call) async {
        log.add(call.method);
        return call.method == 'callStarted' ? startReply : null;
      })
      ..setMockStreamHandler(
        events,
        MockStreamHandler.inline(onListen: (_, sink) => push = sink.success),
      );
  });

  tearDown(() {
    active.dispose();
    messenger
      ..setMockMethodCallHandler(methods, null)
      ..setMockStreamHandler(events, null);
  });

  Future<void> turn() => Future<void>.delayed(Duration.zero);

  NexaCallServiceBinding bind({
    Duration endTimeout = const Duration(seconds: 3),
  }) {
    final b = NexaCallServiceBinding(
      assistant: NexaAssistant(supported: true),
      call: active,
      isCallActive: () => active.value,
      endCall: (reason) async {
        ended.add(reason);
        log.add('end:$reason');
        await endGate?.future;
        active.value = false;
      },
      title: () => 'Call',
      endLabel: () => 'End',
      endTimeout: endTimeout,
    );
    addTearDown(b.dispose);
    return b;
  }

  test('the service starts when a call becomes live and is released when '
      'it ends', () async {
    final b = bind();
    await turn();
    expect(log, isEmpty);
    expect(b.holding, isFalse);

    active.value = true;
    await turn();
    expect(log, ['callStarted']);
    expect(b.holding, isTrue);

    active.value = false;
    await turn();
    expect(log, ['callStarted', 'callEnded']);
    expect(b.holding, isFalse);
  });

  test('I: the task is removed: the call is ended first, then the service '
      'is released (the confirmation the service waits for)', () async {
    final b = bind();
    active.value = true;
    await turn();
    endGate = Completer<void>();
    log.clear();

    push({'type': 'call', 'event': 'end_requested', 'reason': 'task_removed'});
    await turn();
    expect(ended, ['task_removed']);
    expect(log, ['end:task_removed'], reason: 'not released before the end');

    endGate!.complete();
    await turn();
    await turn();
    expect(log, ['end:task_removed', 'callEnded']);
    expect(log.where((m) => m == 'callEnded'), hasLength(1));
    expect(b.holding, isFalse);
  });

  test('the notification\'s "End call" ends the call the same way', () async {
    bind();
    active.value = true;
    await turn();
    push({'type': 'call', 'event': 'end_requested', 'reason': 'notification'});
    await turn();
    await turn();
    expect(ended, ['notification']);
    expect(log.last, 'callEnded');
  });

  test(
    'an end that does not finish in time still releases the service',
    () async {
      bind(endTimeout: const Duration(milliseconds: 40));
      active.value = true;
      await turn();
      endGate = Completer<void>();
      push({
        'type': 'call',
        'event': 'end_requested',
        'reason': 'task_removed',
      });
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(log.last, 'callEnded');
    },
  );

  test('a refused start is asked again while the call lasts, and a service '
      'that failed after it was accepted no longer holds', () async {
    startReply = {'ok': false, 'reason': 'permission_denied'};
    final b = bind();
    active.value = true;
    await turn();
    expect(b.holding, isFalse);
    expect(b.lastStart?.reason, 'permission_denied');

    // The permission was granted meanwhile; the host asks again.
    startReply = {'ok': true};
    await b.sync();
    expect(b.holding, isTrue);
    expect(log, ['callStarted', 'callStarted']);

    push({'type': 'call', 'event': 'start_failed', 'reason': 'start_failed'});
    await turn();
    expect(b.holding, isFalse);
  });

  test('disposed: nothing more is called', () async {
    final b = bind();
    active.value = true;
    await turn();
    b.dispose();
    log.clear();
    active.value = false;
    await turn();
    push({'type': 'call', 'event': 'end_requested', 'reason': 'task_removed'});
    await turn();
    expect(log, isEmpty);
  });
}
