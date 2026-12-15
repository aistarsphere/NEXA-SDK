// Client→agent signals (listening control, client info): sent only when
// agent_ready advertises them, coalesced, never with content.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_signals.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Permissions implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

final class _AudioPlatform implements NexaCallAudioPlatform {
  final facts = <String, Object?>{
    'platform': 'android',
    'mode': 'in_communication',
    'route': 'speaker',
    'phoneCall': false,
  };
  @override
  Future<bool> acquireFocus() async => true;
  @override
  Future<void> releaseFocus() async {}
  @override
  Future<Map<String, Object?>?> state() async => Map.of(facts);
  @override
  Future<String?> reassertCommunicationMode() async => 'in_communication';
}

void main() {
  late MockRealtimeVoiceTransport transport;
  late StarSphereClient client;

  setUp(() => transport = MockRealtimeVoiceTransport());
  tearDown(() => client.dispose());

  Future<NexaVoiceController> inCall() async {
    client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: transport,
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: _Permissions(),
      ),
    );
    final v = client.voice;
    await v.start();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    return v;
  }

  Iterable<Map<String, Object?>> sent(String method) =>
      transport.signals.where((s) => s.$1 == method).map((s) => s.$2);

  test(
    'an agent that does not advertise client_signals gets nothing',
    () async {
      final v = await inCall();
      transport.emit(const RealtimeAgentReady(capabilities: {'stt': {}}));
      await v.toggleMute();
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(transport.signals, isEmpty);
    },
  );

  test('mute and unmute send no listening signal (owner 2026-11-26); '
      'client info has no content', () async {
    final v = await inCall();
    transport.emit(
      const RealtimeAgentReady(
        capabilities: {
          'client_signals': {
            'listening_control': 'srv.listening',
            'client_info': true,
          },
        },
      ),
    );
    await waitFor(
      () => sent(NexaVoiceSignals.defaultClientInfoMethod).isNotEmpty,
      reason: 'client info on agent_ready',
    );
    final info = sent(NexaVoiceSignals.defaultClientInfoMethod).first;
    expect(info['source'], 'app');
    expect(info['muted'], isFalse);
    expect(
      info.keys,
      everyElement(isNot(anyOf('text', 'transcript', 'audio'))),
    );
    expect(v.stats.value.listeningSignal, 'srv.listening');

    await v.toggleMute();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    await v.toggleMute();
    await Future<void>.delayed(const Duration(milliseconds: 100));
    expect(sent('srv.listening'), isEmpty);
  });

  test(
    'a muted call sends nothing at agent_ready or from a snapshot',
    () async {
      final v = await inCall();
      await v.toggleMute();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      transport
        ..emit(
          const RealtimeAgentReady(
            capabilities: {
              'client_signals': {'listening_control': true},
            },
          ),
        )
        ..emit(
          const RealtimeSessionSnapshot(
            state: 'listening',
            capabilities: {
              'client_signals': {
                'listening_control': 'nexa.voice.listening',
                'client_info': 'nexa.voice.client_info',
              },
            },
          ),
        );
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(sent(NexaVoiceSignals.defaultListeningMethod), isEmpty);
      expect(v.stats.value.snapshotCaps, 'present');
    },
  );

  test('client_info carries app_foreground, and device_locked once the host '
      'knows it (voice-calls/v1 draft.2)', () async {
    final v = await inCall();
    transport.emit(
      const RealtimeAgentReady(
        capabilities: {
          'client_signals': {'client_info': 'srv.info'},
        },
      ),
    );
    await waitFor(() => sent('srv.info').isNotEmpty, reason: 'first info');
    expect(sent('srv.info').last['app_foreground'], isTrue);
    expect(sent('srv.info').last.containsKey('device_locked'), isFalse);

    v
      ..deviceLocked = true
      ..notePaused();
    await waitFor(
      () => sent('srv.info').last['app_foreground'] == false,
      reason: 'background info',
      timeout: const Duration(seconds: 3),
    );
    expect(sent('srv.info').last['device_locked'], isTrue);

    v
      ..deviceLocked = false
      ..noteResumed();
    await waitFor(
      () =>
          sent('srv.info').last['device_locked'] == false &&
          sent('srv.info').last['app_foreground'] == true,
      reason: 'unlocked, in front',
      timeout: const Duration(seconds: 3),
    );
  });

  group('NexaVoiceSignals', () {
    test('update keeps a running signal; a new method replaces it', () async {
      final calls = <String>[];
      final s = NexaVoiceSignals(
        send: (m, p) async {
          calls.add(m);
          return m == 'a'
              ? RealtimeSignalResult.unsupported
              : RealtimeSignalResult.sent;
        },
        minInterval: Duration.zero,
      );
      expect(
        s.update({
          'client_signals': {'listening_control': 'a'},
        }),
        isTrue,
      );
      s.listening(listening: false, reason: 'mute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      // Same method again: still stopped after `unsupported`.
      expect(
        s.update({
          'client_signals': {'listening_control': 'a'},
        }),
        isFalse,
      );
      s.listening(listening: true, reason: 'unmute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, ['a']);
      // A different method name: a fresh signal.
      s
        ..update({
          'client_signals': {'listening_control': 'b'},
        })
        ..listening(listening: false, reason: 'mute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, ['a', 'b']);
      // client_signals gone: nothing more is sent.
      s
        ..update(const {})
        ..listening(listening: true, reason: 'unmute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, ['a', 'b']);
      expect(s.listeningEnabled, isFalse);
    });

    test('rapid changes collapse to the newest value', () async {
      final calls = <Map<String, Object?>>[];
      final s =
          NexaVoiceSignals(
            send: (m, p) async {
              calls.add(p);
              await Future<void>.delayed(const Duration(milliseconds: 20));
              return RealtimeSignalResult.sent;
            },
            minInterval: const Duration(milliseconds: 30),
          )..configure({
            'client_signals': {'listening_control': true},
          });
      for (var i = 0; i < 10; i++) {
        s.listening(listening: i.isEven, reason: 'r$i');
      }
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(calls.length, lessThanOrEqualTo(2));
      expect(calls.last['reason'], 'r9');
    });

    test('unsupported stops that signal; failed is retried once', () async {
      final calls = <String>[];
      var result = RealtimeSignalResult.unsupported;
      final s =
          NexaVoiceSignals(
            send: (m, p) async {
              calls.add(m);
              return result;
            },
            minInterval: Duration.zero,
          )..configure({
            'client_signals': {'listening_control': true, 'client_info': true},
          });
      s.listening(listening: false, reason: 'mute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      s.listening(listening: true, reason: 'unmute');
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, [NexaVoiceSignals.defaultListeningMethod]);

      result = RealtimeSignalResult.failed;
      s.clientInfo({'source': 'app'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(
        calls.where((c) => c == NexaVoiceSignals.defaultClientInfoMethod),
        hasLength(2),
      );
    });

    test('client_event: per-type coalescing, dedupe against the last value '
        'sent, unsupported stops, best effort is not retried', () async {
      final calls = <Map<String, Object?>>[];
      var result = RealtimeSignalResult.sent;
      final s =
          NexaVoiceSignals(
            send: (m, p) async {
              expect(m, 'srv.event');
              calls.add(p);
              await Future<void>.delayed(const Duration(milliseconds: 5));
              return result;
            },
            minInterval: const Duration(milliseconds: 40),
          )..configure({
            'client_signals': {'client_event': 'srv.event'},
          });
      expect(s.clientEventEnabled, isTrue);
      s
        ..clientEvent('route', {'route': 'speaker', 'at_ms': 1})
        ..clientEvent('playback', {'state': 'started', 'at_ms': 2})
        ..clientEvent('playback', {'state': 'stopped', 'at_ms': 3})
        ..clientEvent('playback', {'state': 'started', 'at_ms': 4});
      await Future<void>.delayed(const Duration(milliseconds: 200));
      // The route was not overwritten by the later playback values; the
      // playback burst collapsed to its newest value.
      expect(calls.map((c) => '${c['type']}:${c['route'] ?? c['state']}'), [
        'route:speaker',
        'playback:started',
      ]);
      expect(calls.first['v'], 1);
      expect(calls.last['at_ms'], 4);

      // Same state again (only the timestamp differs): nothing is sent.
      s.clientEvent('playback', {'state': 'started', 'at_ms': 9});
      s.clientEvent('route', {'route': 'speaker', 'at_ms': 9});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls, hasLength(2));

      // A change and back while waiting for the send window: dropped.
      s
        ..clientEvent('aec', {'aec': 'platform'}) // sent now, opens a window
        ..clientEvent('route', {'route': 'earpiece', 'at_ms': 10})
        ..clientEvent('route', {'route': 'speaker', 'at_ms': 11});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls.map((c) => c['type']), ['route', 'playback', 'aec']);

      // Playback goes ahead of other pending types.
      s
        ..clientEvent('aec', {'aec': 'software'}) // sent now
        ..clientEvent('route', {'route': 'earpiece'})
        ..clientEvent('playback', {'state': 'stopped'});
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls.skip(3).map((c) => c['type']), ['aec', 'playback', 'route']);
      calls.removeRange(3, calls.length);

      // Best effort: a failed send is not retried.
      result = RealtimeSignalResult.failed;
      s.clientEvent('net', {'state': 'reconnected'}, bestEffort: true);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(calls.where((c) => c['type'] == 'net'), hasLength(1));
      calls.removeWhere((c) => c['type'] == 'net');

      // Unsupported: stop for the session.
      result = RealtimeSignalResult.unsupported;
      s.clientEvent('route', {'route': 'bluetooth'});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      s.clientEvent('route', {'route': 'headset'});
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(calls.where((c) => c['type'] == 'route').map((c) => c['route']), [
        'speaker',
        'bluetooth',
      ]);
    });

    test('client_event is not sent unless advertised', () async {
      final calls = <String>[];
      final s =
          NexaVoiceSignals(
            send: (m, p) async {
              calls.add(m);
              return RealtimeSignalResult.sent;
            },
            minInterval: Duration.zero,
          )..configure({
            'client_signals': {'client_info': true},
          });
      expect(s.clientEventEnabled, isFalse);
      s.clientEvent('playback', {'state': 'started'});
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(calls, isEmpty);
    });
  });

  group('client_event from the controller (voice-stability contract §3)', () {
    late _AudioPlatform platform;

    Future<NexaVoiceController> call({
      bool advertise = true,
      Map<String, String> processing = const {
        'aec': 'platform',
        'ns': 'platform',
        'agc': 'software',
      },
    }) async {
      platform = _AudioPlatform();
      client = await StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: fastMock(),
          voiceTransport: transport,
          voiceProvisioner: MockVoiceProvisioner(),
          permissionHandler: _Permissions(),
          callAudio: NexaCallAudio(
            platform: platform,
            setSpeaker: (_) async {},
            readProcessing: () async => processing,
            pollInterval: const Duration(hours: 1),
          ),
        ),
        voiceOptions: const NexaVoiceOptions(
          playbackStopHangover: Duration(milliseconds: 300),
        ),
      );
      final v = client.voice;
      await v.start();
      await waitFor(
        () => v.state.value.phase == VoiceState.listening,
        reason: 'listening',
      );
      transport
        ..emit(const RealtimeAgentAudioTrack(subscribed: true))
        ..emit(
          RealtimeAgentReady(
            capabilities: {
              'client_signals': {
                'client_info': true,
                if (advertise) 'client_event': true,
              },
            },
          ),
        );
      return v;
    }

    List<Map<String, Object?>> events([String? type]) => [
      for (final p in sent(NexaVoiceSignals.defaultClientEventMethod))
        if (type == null || p['type'] == type) p,
    ];

    // Raw playout edges from the transport (energy of the agent's track).
    void level(double agent) =>
        transport.emit(RealtimeAgentPlayback(playing: agent > 0));

    test('not advertised: no client_event at all', () async {
      await call(advertise: false);
      level(0.5);
      await transport.simulateDrop(after: const Duration(milliseconds: 20));
      await Future<void>.delayed(const Duration(milliseconds: 700));
      expect(events(), isEmpty);
      expect(sent(NexaVoiceSignals.defaultClientInfoMethod), isNotEmpty);
    });

    test('baseline: net connected, route speaker, aec requested/effective; '
        'never content', () async {
      await call();
      await waitFor(
        () => events('aec').isNotEmpty,
        reason: 'aec event',
        timeout: const Duration(seconds: 5),
      );
      expect(events('net').first['state'], 'connected');
      expect(events('route').single['route'], 'speaker');
      // The shape the worker accepts: {requested: bool, effective: bool|null}.
      expect(events('aec').single['aec'], {
        'requested': true,
        'effective': true,
      });
      expect(events('aec').single['agc'], {
        'requested': true,
        'effective': true,
      });
      expect(events('aec').single['impl'], {
        'aec': 'platform',
        'ns': 'platform',
        'agc': 'software',
        'aec_mode': 'auto', // release default: automatic
      });
      for (final e in events()) {
        expect(e['v'], 1);
        expect(e['at_ms'], isA<int>());
        expect(e.keys, everyElement(isNot(anyOf('text', 'transcript'))));
      }
    });

    test('aec effective is never guessed: disabled → false, unknown or '
        'missing → null', () async {
      await call(processing: const {'aec': 'disabled', 'ns': 'unknown'});
      await waitFor(
        () => events('aec').isNotEmpty,
        reason: 'aec event',
        timeout: const Duration(seconds: 5),
      );
      final e = events('aec').single;
      expect(e['aec'], {'requested': true, 'effective': false});
      expect(e['ns'], {'requested': true, 'effective': null});
      expect(e['agc'], {'requested': true, 'effective': null});
    });

    test('playback: started once, word gaps do not flap it, stopped after '
        'the hangover; state changes only', () async {
      await call();
      await waitFor(
        () => events('aec').isNotEmpty,
        reason: 'baseline sent',
        timeout: const Duration(seconds: 5),
      );
      level(0.4);
      await waitFor(
        () => events('playback').isNotEmpty,
        reason: 'started',
        timeout: const Duration(seconds: 5),
      );
      level(0.6);
      level(0.0); // a pause between words, shorter than the hangover
      await Future<void>.delayed(const Duration(milliseconds: 100));
      level(0.5);
      await Future<void>.delayed(const Duration(milliseconds: 100));
      level(0.0);
      await waitFor(
        () => events('playback').length == 2,
        reason: 'started, then stopped',
        timeout: const Duration(seconds: 5),
      );
      expect(events('playback').map((e) => e['state']), ['started', 'stopped']);
      // Silence stays silence: nothing more.
      level(0.0);
      await Future<void>.delayed(const Duration(milliseconds: 900));
      expect(events('playback'), hasLength(2));
    });

    group('reply identity (capabilities.response_ids, handoff §4 rule 8)', () {
      test('playback carries the playing reply; interrupted(R) sends stopped '
          'with R at once; its leftover energy is no new started; the '
          'replacement reply is a new started', () async {
        await call();
        await waitFor(
          () => events('aec').isNotEmpty,
          reason: 'baseline sent',
          timeout: const Duration(seconds: 5),
        );
        transport.emit(
          const RealtimeAssistantSpeakingStarted(responseId: 'speech_r1'),
        );
        level(0.5);
        await waitFor(
          () => events('playback').isNotEmpty,
          reason: 'started',
          timeout: const Duration(seconds: 5),
        );
        expect(events('playback').single['response_id'], 'speech_r1');

        transport.emit(
          const RealtimeInterrupted(responseId: 'speech_r1', turnId: 'turn_7'),
        );
        await waitFor(
          () => events('playback').length == 2,
          reason: 'stopped at once (no hangover wait)',
          timeout: const Duration(seconds: 5),
        );
        expect(events('playback').last['state'], 'stopped');
        expect(events('playback').last['response_id'], 'speech_r1');

        // The replacement's thinking changes nothing; R1's tail does not
        // announce R1 again.
        transport.emit(
          const RealtimeAssistantThinking(responseId: 'speech_r2'),
        );
        level(0.0);
        level(0.3);
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(events('playback'), hasLength(2));

        transport.emit(
          const RealtimeAssistantSpeakingStarted(responseId: 'speech_r2'),
        );
        await waitFor(
          () => events('playback').length == 3,
          reason: 'R2 started',
          timeout: const Duration(seconds: 5),
        );
        expect(events('playback').last['state'], 'started');
        expect(events('playback').last['response_id'], 'speech_r2');
      });

      test('v1 (no response ids): playback payload unchanged and interrupted '
          'sends nothing by itself', () async {
        await call();
        transport.emit(const RealtimeAssistantSpeakingStarted());
        level(0.5);
        await waitFor(
          () => events('playback').isNotEmpty,
          reason: 'started',
          timeout: const Duration(seconds: 5),
        );
        expect(events('playback').single.keys.toSet(), {
          'v',
          'type',
          'state',
          'at_ms',
        });
        transport.emit(const RealtimeInterrupted());
        await Future<void>.delayed(const Duration(milliseconds: 900));
        expect(events('playback'), hasLength(1));
      });
    });

    test('the agent track going away stops playback at once', () async {
      await call();
      level(0.5);
      await waitFor(
        () => events('playback').isNotEmpty,
        reason: 'started',
        timeout: const Duration(seconds: 5),
      );
      transport.emit(const RealtimeAgentAudioTrack(subscribed: false));
      await waitFor(
        () => events('playback').length == 2,
        reason: 'stopped',
        timeout: const Duration(seconds: 5),
      );
      expect(events('playback').last['state'], 'stopped');
    });

    test('route change is sent mapped to the contract values; a reconnect '
        'is reported once it is over', () async {
      final v = await call();
      await waitFor(
        () => events('aec').isNotEmpty,
        reason: 'baseline sent',
        timeout: const Duration(seconds: 5),
      );
      platform.facts['route'] = 'wired';
      await v.callAudio!.refresh();
      await waitFor(
        () => events('route').length == 2,
        reason: 'route change',
        timeout: const Duration(seconds: 5),
      );
      expect(events('route').last['route'], 'headset');

      await transport.simulateDrop(after: const Duration(milliseconds: 50));
      // Nothing could be sent while down; after the reconnect the last down
      // transition (with its own time) comes first, then `reconnected`.
      await waitFor(
        () => events('net').length == 3,
        reason: 'down transition + reconnected',
        timeout: const Duration(seconds: 5),
      );
      expect(events('net').map((e) => e['state']), [
        'connected',
        'reconnecting',
        'reconnected',
      ]);
      final down = events('net')[1];
      final up = events('net')[2];
      expect(up['down_ms'], isA<int>());
      expect(up['at_ms']! as int, greaterThanOrEqualTo(down['at_ms']! as int));
      expect(
        (up['at_ms']! as int) - (up['down_ms']! as int),
        down['at_ms'],
        reason: 'one transition: the outage started at the reconnecting',
      );
    });
  });
}
