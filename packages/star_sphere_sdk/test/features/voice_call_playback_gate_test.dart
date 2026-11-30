// VOICE-05: while a live call is active the SDK starts no other playback
// (voice-message bubbles, the composer's draft preview, a tool's audio
// preview): `audioplayers` would take the audio focus the call needs.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_live_call_gate.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

// ignore_for_file: close_sinks

final class _Engine implements StarSphereAudioEngine {
  final log = <String>[];
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  final _int = StreamController<void>.broadcast();

  @override
  Future<void> setSource(String path) async => log.add('source');
  @override
  Future<void> resume() async => log.add('resume');
  @override
  Future<void> pause() async => log.add('pause');
  @override
  Future<void> stop() async => log.add('stop');
  @override
  Future<void> seek(Duration position) async => log.add('seek');
  @override
  Future<void> setRate(double rate) async => log.add('rate');
  @override
  Stream<Duration> get position => _pos.stream;
  @override
  Stream<Duration> get duration => _dur.stream;
  @override
  Stream<void> get completed => _done.stream;
  @override
  Stream<void> get interrupted => _int.stream;
  @override
  Future<void> dispose() async {}
}

final class _Playback implements NexaAudioPlayback {
  final calls = <String>[];
  final _done = StreamController<void>.broadcast();

  @override
  Future<void> play(String path) async => calls.add('play');
  @override
  Future<void> pause() async => calls.add('pause');
  @override
  Future<void> resume() async => calls.add('resume');
  @override
  Stream<void> get completed => _done.stream;
  @override
  Future<void> dispose() async {}
}

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

void main() {
  late Directory tmp;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('vm_gate_test');
    SdkTempFiles.root = tmp;
  });

  tearDown(() async {
    SdkTempFiles.root = null;
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('a voice message does not start or resume during a call; pausing '
      'still works; it plays again after the call', () async {
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    final file = File('${tmp.path}/a.wav')
      ..writeAsBytesSync(VoiceWav.encodePcm16([1]));
    final engine = _Engine();
    final p = StarSphereVoicePlaybackController(
      engine: () => engine,
      observeLifecycle: false,
    );
    addTearDown(p.dispose);
    final source = NexaVoiceSource(id: 'a', localPath: file.path);

    // Playing before the call; the call starts.
    await p.toggle(source);
    expect(p.value.playing, isTrue);
    final v = client.voice;
    await v.start();
    await waitFor(
      () => v.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(StarSphereLiveCallGate.active.value, isTrue);

    // Pause is always allowed.
    await p.toggle(source);
    expect(p.value.playing, isFalse);
    expect(engine.log.last, 'pause');

    // Resume and a fresh start are ignored while the call is active.
    engine.log.clear();
    await p.toggle(source);
    await p.toggle(const NexaVoiceSource(id: 'b', localPath: '/nowhere.wav'));
    expect(p.value.playing, isFalse);
    expect(p.value.activeId, 'a', reason: 'nothing was loaded either');
    expect(engine.log, isEmpty);

    await v.end();
    expect(StarSphereLiveCallGate.active.value, isFalse);
    await p.toggle(source);
    expect(p.value.playing, isTrue);
    expect(engine.log, ['resume']);
  });

  test('a disposed client releases the gate', () async {
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: fastMock(),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
        permissionHandler: _Allow(),
      ),
    );
    await client.voice.start();
    await waitFor(
      () => client.voice.state.value.phase == VoiceState.listening,
      reason: 'listening',
    );
    expect(StarSphereLiveCallGate.active.value, isTrue);
    await client.dispose();
    expect(StarSphereLiveCallGate.active.value, isFalse);
  });

  testWidgets('a tool audio preview does not start during a call', (
    tester,
  ) async {
    final call = Object();
    addTearDown(() => StarSphereLiveCallGate.mark(call, active: false));
    final player = _Playback();
    await tester.pumpWidget(
      MaterialApp(
        supportedLocales: NexaLocale.supported,
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: StarSphereAudioAssetTile(
            asset: const NexaAssetRef(
              id: 'ast_a',
              kind: 'file',
              mime: 'audio/wav',
            ),
            bytes: (_) async => Uint8List.fromList([1, 2, 3]),
            playback: () => player,
          ),
        ),
      ),
    );
    final toggle = find.byKey(const Key('labeeb_audio_toggle_ast_a'));
    IconButton button() => tester.widget<IconButton>(toggle);
    expect(button().onPressed, isNotNull);

    StarSphereLiveCallGate.mark(call, active: true);
    await tester.pump();
    expect(button().onPressed, isNull, reason: 'disabled during the call');
    await tester.tap(toggle, warnIfMissed: false);
    await tester.pump();
    expect(player.calls, isEmpty);

    StarSphereLiveCallGate.mark(call, active: false);
    await tester.pump();
    expect(button().onPressed, isNotNull);
    await tester.runAsync(() async {
      await tester.tap(toggle);
      for (var i = 0; i < 20 && player.calls.isEmpty; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    expect(player.calls, ['play']);
  });
}
