import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/widgets.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_live_call_gate.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_recorder_port.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// One audio player (a seam for tests).
abstract interface class StarSphereAudioEngine {
  Future<void> setSource(String path);
  Future<void> resume();
  Future<void> pause();
  Future<void> stop();
  Future<void> seek(Duration position);
  Future<void> setRate(double rate);
  Stream<Duration> get position;
  Stream<Duration> get duration;
  Stream<void> get completed;

  /// The player stopped playing on its own (e.g. the OS took audio focus).
  Stream<void> get interrupted;
  Future<void> dispose();
}

/// [StarSphereAudioEngine] on `audioplayers` (already an SDK dependency).
/// The player keeps the plugin's default audio context: the SDK never sets
/// a global audio session (a live call's LiveKit session shares it).
final class PluginAudioEngine implements StarSphereAudioEngine {
  final AudioPlayer _p = AudioPlayer()..setReleaseMode(ReleaseMode.stop);
  bool _expectPause = false;

  @override
  Future<void> setSource(String path) => _p.setSource(DeviceFileSource(path));

  @override
  Future<void> resume() => _p.resume();

  @override
  Future<void> pause() {
    _expectPause = true;
    return _p.pause();
  }

  @override
  Future<void> stop() {
    _expectPause = true;
    return _p.stop();
  }

  @override
  Future<void> seek(Duration position) => _p.seek(position);

  @override
  Future<void> setRate(double rate) => _p.setPlaybackRate(rate);

  @override
  Stream<Duration> get position => _p.onPositionChanged;

  @override
  Stream<Duration> get duration => _p.onDurationChanged;

  @override
  Stream<void> get completed => _p.onPlayerComplete;

  @override
  Stream<void> get interrupted => _p.onPlayerStateChanged
      .where((s) {
        final external = s == PlayerState.paused && !_expectPause;
        if (s != PlayerState.playing) _expectPause = false;
        return external;
      })
      .map((_) {});

  @override
  Future<void> dispose() => _p.dispose();
}

/// The chat's single voice player (design `VoicePlaybackController`):
///
/// * one recording at a time: playing another pauses the first;
/// * a recording on this device plays from its file; one from history is
///   downloaded with the authorized client (`GET /assets/{id}/content`)
///   into a private temporary file, deleted on [dispose] (no URL, token or
///   audio is logged); its peaks are then computed for the waveform;
/// * `404` / deleted → [NexaVoicePlaybackState.unavailable];
/// * speed 1× / 1.5× / 2×, remembered per app;
/// * pauses when the app is hidden, when the OS interrupts the player, and
///   when the host calls [pause] (a live call starts, a recording starts);
/// * starts or resumes nothing while a live call is active (the player
///   would take the audio focus the call's microphone depends on), and
///   pauses by itself when a call becomes active.
class StarSphereVoicePlaybackController
    extends ValueNotifier<NexaVoicePlaybackState>
    implements NexaVoicePlayback {
  StarSphereVoicePlaybackController({
    this.content,
    StarSphereAudioEngine Function()? engine,
    this.observeLifecycle = true,
  }) : _makeEngine = engine ?? PluginAudioEngine.new,
       super(const NexaVoicePlaybackState()) {
    unawaited(_loadSpeed());
    if (observeLifecycle) {
      _lifecycle = AppLifecycleListener(onHide: () => unawaited(pause()));
    }
    StarSphereLiveCallGate.active.addListener(_onCallGate);
  }

  /// A call became active: what is playing pauses (never resumed here).
  void _onCallGate() {
    if (StarSphereLiveCallGate.active.value) unawaited(pause());
  }

  /// Downloads a recording (null: only local files play).
  final Future<Uint8List> Function(String assetId)? content;
  final bool observeLifecycle;
  final StarSphereAudioEngine Function() _makeEngine;
  StarSphereAudioEngine? _engine;
  AppLifecycleListener? _lifecycle;
  final List<StreamSubscription<Object?>> _subs = [];
  final Map<String, String> _downloads = {};
  final Map<String, List<double>> _peaks = {};
  NexaVoiceSource? _loaded;
  bool _disposed = false;

  StarSphereAudioEngine get _player {
    final existing = _engine;
    if (existing != null) return existing;
    final e = _engine = _makeEngine();
    _subs
      ..add(
        e.position.listen((p) {
          if (value.activeId != null) _set(value.copyWith(position: p));
        }),
      )
      ..add(
        e.duration.listen((d) {
          if (d > Duration.zero) _set(value.copyWith(duration: d));
        }),
      )
      ..add(
        e.completed.listen(
          (_) => _set(value.copyWith(playing: false, position: Duration.zero)),
        ),
      )
      ..add(e.interrupted.listen((_) => _set(value.copyWith(playing: false))));
    return e;
  }

  void _set(NexaVoicePlaybackState s) {
    if (!_disposed) value = s;
  }

  static File get _prefs =>
      File('${StarSphereVoiceFiles.directory.path}/prefs.json');

  Future<void> _loadSpeed() async {
    try {
      final f = _prefs;
      if (!f.existsSync()) return;
      final j = jsonDecode(await f.readAsString());
      final s = j is Map ? j['speed'] : null;
      if (s is num && nexaVoiceSpeeds.contains(s.toDouble())) {
        _set(value.copyWith(speed: s.toDouble()));
      }
    } on Object {
      // Default speed.
    }
  }

  Future<void> _saveSpeed() async {
    try {
      await StarSphereVoiceFiles.ensure();
      await _prefs.writeAsString(jsonEncode({'speed': value.speed}));
    } on Object {
      // Best effort.
    }
  }

  @override
  List<double>? peaksFor(String id) => _peaks[id];

  /// Loads [source] into the player (paused). False when it cannot play.
  Future<bool> _load(NexaVoiceSource source) async {
    if (_loaded == source && value.activeId == source.id) return true;
    if (value.activeId != null) await _player.stop();
    _set(
      value.copyWith(
        activeId: source.id,
        playing: false,
        loading: true,
        position: Duration.zero,
        duration: source.duration,
        failed: {...value.failed}..remove(source.id),
      ),
    );
    try {
      final path = await _pathOf(source);
      if (path == null) {
        _set(
          value.copyWith(
            clearActive: true,
            loading: false,
            unavailable: {...value.unavailable, source.id},
          ),
        );
        return false;
      }
      await _player.setSource(path);
      await _player.setRate(value.speed);
      _loaded = source;
      _set(value.copyWith(loading: false));
      return true;
    } on Object catch (e) {
      final gone =
          e is NexaException &&
          (gatewayErrorCode(e) == 'asset_not_found' ||
              (e is ServerException &&
                  (e.statusCode == 404 || e.statusCode == 410)));
      _loaded = null;
      _set(
        value.copyWith(
          clearActive: true,
          loading: false,
          unavailable: gone ? {...value.unavailable, source.id} : null,
          failed: gone ? null : {...value.failed, source.id},
        ),
      );
      return false;
    }
  }

  Future<String?> _pathOf(NexaVoiceSource source) async {
    final local = source.localPath;
    if (local != null && File(local).existsSync()) return local;
    final asset = source.assetId;
    if (asset == null) return null;
    final cached = _downloads[asset];
    if (cached != null && File(cached).existsSync()) return cached;
    final fetch = content;
    if (fetch == null) return null;
    final bytes = await fetch(asset);
    final f = await SdkTempFiles.file('voice_play_$asset.wav');
    await f.writeAsBytes(bytes, flush: true);
    _downloads[asset] = f.path;
    _peaks[source.id] = VoiceWav.peaks(bytes);
    return f.path;
  }

  @override
  Future<void> toggle(NexaVoiceSource source) async {
    if (_disposed) return;
    if (value.isActive(source.id) && _loaded == source) {
      if (value.playing) {
        await _player.pause();
        _set(value.copyWith(playing: false));
      } else {
        if (StarSphereLiveCallGate.active.value) return;
        await _player.resume();
        _set(value.copyWith(playing: true));
      }
      return;
    }
    if (StarSphereLiveCallGate.active.value) return;
    if (!await _load(source)) return;
    // A call started while it loaded: it stays loaded, paused.
    if (_disposed || StarSphereLiveCallGate.active.value) return;
    await _player.resume();
    _set(value.copyWith(playing: true));
  }

  @override
  Future<void> seek(NexaVoiceSource source, double fraction) async {
    if (_disposed) return;
    if (!value.isActive(source.id) || _loaded != source) {
      if (!await _load(source)) return;
    }
    final total = value.duration > Duration.zero
        ? value.duration
        : source.duration;
    final at = total * fraction.clamp(0.0, 1.0);
    await _player.seek(at);
    _set(value.copyWith(position: at));
  }

  @override
  Future<void> cycleSpeed() async {
    final i = nexaVoiceSpeeds.indexOf(value.speed);
    final next = nexaVoiceSpeeds[(i + 1) % nexaVoiceSpeeds.length];
    _set(value.copyWith(speed: next));
    if (_engine != null) await _player.setRate(next);
    await _saveSpeed();
  }

  @override
  Future<void> pause() async {
    if (!value.playing || _engine == null) return;
    await _player.pause();
    _set(value.copyWith(playing: false));
  }

  @override
  Future<void> release(String id) async {
    if (!value.isActive(id)) return;
    await _engine?.stop();
    _loaded = null;
    _set(
      value.copyWith(
        clearActive: true,
        playing: false,
        position: Duration.zero,
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    StarSphereLiveCallGate.active.removeListener(_onCallGate);
    _lifecycle?.dispose();
    for (final s in _subs) {
      unawaited(s.cancel());
    }
    unawaited(_engine?.dispose());
    for (final p in _downloads.values) {
      final f = File(p);
      if (f.existsSync()) f.deleteSync();
    }
    super.dispose();
  }
}
