// The chat's single voice player: one at a time, download of history
// audio, 404 → unavailable, speed cycling, recorder finalisation.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

// ignore_for_file: close_sinks

final class _Engine implements StarSphereAudioEngine {
  final log = <String>[];
  final _pos = StreamController<Duration>.broadcast();
  final _dur = StreamController<Duration>.broadcast();
  final _done = StreamController<void>.broadcast();
  final _int = StreamController<void>.broadcast();

  @override
  Future<void> setSource(String path) async =>
      log.add('source ${path.split('/').last}');
  @override
  Future<void> resume() async => log.add('resume');
  @override
  Future<void> pause() async => log.add('pause');
  @override
  Future<void> stop() async => log.add('stop');
  @override
  Future<void> seek(Duration position) async =>
      log.add('seek ${position.inMilliseconds}');
  @override
  Future<void> setRate(double rate) async => log.add('rate $rate');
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

void main() {
  late Directory tmp;
  late File a;
  late File b;

  setUp(() async {
    tmp = await Directory.systemTemp.createTemp('vm_test');
    SdkTempFiles.root = tmp;
    a = File('${tmp.path}/a.wav')..writeAsBytesSync(VoiceWav.encodePcm16([1]));
    b = File('${tmp.path}/b.wav')..writeAsBytesSync(VoiceWav.encodePcm16([1]));
  });

  tearDown(() async {
    SdkTempFiles.root = null;
    if (tmp.existsSync()) await tmp.delete(recursive: true);
  });

  test('one player at a time; pause / resume; speed', () async {
    final engine = _Engine();
    final p = StarSphereVoicePlaybackController(
      engine: () => engine,
      observeLifecycle: false,
    );
    final sa = NexaVoiceSource(id: 'a', localPath: a.path);
    final sb = NexaVoiceSource(id: 'b', localPath: b.path);
    await p.toggle(sa);
    expect(p.value.activeId, 'a');
    expect(p.value.playing, isTrue);
    await p.toggle(sb);
    expect(p.value.activeId, 'b', reason: 'starting b stops a');
    expect(
      engine.log,
      containsAllInOrder(['source a.wav', 'stop', 'source b.wav']),
    );
    await p.toggle(sb);
    expect(p.value.playing, isFalse);
    await p.cycleSpeed();
    expect(p.value.speed, 1.5);
    expect(engine.log.last, 'rate 1.5');
    await p.cycleSpeed();
    await p.cycleSpeed();
    expect(p.value.speed, 1.0);
    p.dispose();
  });

  test('history audio downloads once; a 404 is "unavailable"', () async {
    var downloads = 0;
    final p = StarSphereVoicePlaybackController(
      engine: _Engine.new,
      observeLifecycle: false,
      content: (id) async {
        downloads++;
        if (id == 'ast_gone') {
          throw const ServerException(
            statusCode: 404,
            message: 'gone',
            serverCode: 'asset_not_found',
          );
        }
        return VoiceWav.encodePcm16([for (var i = 0; i < 1600; i++) i * 10]);
      },
    );
    const ok = NexaVoiceSource(id: 'ast_ok', assetId: 'ast_ok');
    await p.toggle(ok);
    await p.toggle(ok);
    await p.toggle(ok);
    expect(downloads, 1);
    expect(p.peaksFor('ast_ok'), hasLength(30));
    await p.toggle(const NexaVoiceSource(id: 'ast_gone', assetId: 'ast_gone'));
    expect(p.value.unavailable, contains('ast_gone'));
    expect(p.value.activeId, isNull);
    p.dispose();
  });

  test('seek loads the recording paused', () async {
    final engine = _Engine();
    final p = StarSphereVoicePlaybackController(
      engine: () => engine,
      observeLifecycle: false,
    );
    await p.seek(
      NexaVoiceSource(
        id: 'a',
        localPath: a.path,
        duration: const Duration(seconds: 10),
      ),
      0.5,
    );
    expect(p.value.activeId, 'a');
    expect(p.value.playing, isFalse);
    expect(engine.log.last, 'seek 5000');
    p.dispose();
  });

  test('recorder finalise trims to the limit and computes peaks', () async {
    final raw = File('${tmp.path}/raw.wav')
      ..writeAsBytesSync(
        VoiceWav.encodePcm16([for (var i = 0; i < 16000 * 3; i++) i % 3000]),
      );
    final rec = (await StarSphereVoiceRecorderPort.finalise(
      raw,
      max: const Duration(seconds: 2),
    ))!;
    expect(rec.duration, const Duration(seconds: 2));
    expect(rec.peaks, hasLength(30));
    expect(File(rec.path).lengthSync(), rec.sizeBytes);
    expect(raw.existsSync(), isFalse);
    expect(
      WavInfo.parse(
        Uint8List.fromList(File(rec.path).readAsBytesSync()),
      )!.duration,
      const Duration(seconds: 2),
    );
  });
}
