import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Where voice-message files live: the SDK's private temporary directory
/// (deleted on sign-out with every other SDK temporary file).
abstract final class StarSphereVoiceFiles {
  static Directory get directory =>
      Directory('${SdkTempFiles.directory.path}/voice');

  static Future<Directory> ensure() async {
    final d = directory;
    await d.create(recursive: true);
    return d;
  }
}

/// [NexaVoiceRecorderPort] on the `record` plugin
/// ([PluginMicrophoneRecorder]: WAV, 16-bit PCM, 16 kHz, mono). A finished
/// take is trimmed to the limit (the header's sizes rewritten), its
/// duration read from the file and 30 waveform peaks computed. Drafts are
/// kept per conversation in a small JSON index next to the files. Nothing
/// is uploaded and no audio is logged.
///
/// The microphone permission is asked through [requestMicrophone] when one
/// is given (the host's `NexaPermissionHandler`, the SDK rule); without it
/// the recorder plugin asks the OS itself.
final class StarSphereVoiceRecorderPort implements NexaVoiceRecorderPort {
  StarSphereVoiceRecorderPort({
    NexaMicrophoneRecorder Function()? recorder,
    this.requestMicrophone,
  }) : _make = recorder ?? PluginMicrophoneRecorder.new;

  /// Asks the host for the microphone permission (true: granted).
  final Future<bool> Function()? requestMicrophone;

  final NexaMicrophoneRecorder Function() _make;
  NexaMicrophoneRecorder? _recorder;

  NexaMicrophoneRecorder get _mic => _recorder ??= _make();

  @override
  Future<bool> requestPermission() =>
      (requestMicrophone ?? _mic.requestPermission)();

  @override
  Future<void> start() => _mic.start();

  @override
  Stream<double> get level => _mic.level;

  @override
  Future<VoiceRecording?> stop({required Duration max}) async {
    final file = await _mic.stop();
    if (file == null) return null;
    try {
      return await finalise(file, max: max);
    } on Object {
      if (file.existsSync()) await file.delete();
      rethrow;
    }
  }

  /// Trims [file] to [max], moves it into [StarSphereVoiceFiles] and reads
  /// its duration and peaks. Null when it is not a usable WAV.
  @visibleForTesting
  static Future<VoiceRecording?> finalise(
    File file, {
    required Duration max,
  }) async {
    final raw = await file.readAsBytes();
    final bytes = VoiceWav.truncate(raw, max);
    final info = WavInfo.parse(bytes);
    if (info == null) {
      await file.delete();
      return null;
    }
    final dir = await StarSphereVoiceFiles.ensure();
    final out = File(
      '${dir.path}/rec_${DateTime.now().microsecondsSinceEpoch}.wav',
    );
    await out.writeAsBytes(bytes, flush: true);
    if (file.path != out.path && file.existsSync()) await file.delete();
    return VoiceRecording(
      path: out.path,
      duration: info.duration,
      sizeBytes: bytes.length,
      peaks: VoiceWav.peaks(bytes),
    );
  }

  @override
  Future<void> cancel() async {
    final r = _recorder;
    if (r != null) await r.cancel();
  }

  static File get _draftIndex =>
      File('${StarSphereVoiceFiles.directory.path}/drafts.json');

  static Future<Map<String, Object?>> _drafts() async {
    try {
      final f = _draftIndex;
      if (!f.existsSync()) return {};
      final j = jsonDecode(await f.readAsString());
      return j is Map ? j.cast<String, Object?>() : {};
    } on Object {
      return {};
    }
  }

  @override
  Future<VoiceRecording?> loadDraft(String key) async {
    final d = VoiceRecording.fromJson((await _drafts())[key]);
    if (d == null || !File(d.path).existsSync()) return null;
    return d;
  }

  @override
  Future<void> saveDraft(String key, VoiceRecording? draft) async {
    final all = await _drafts();
    if (draft == null) {
      all.remove(key);
    } else {
      all[key] = draft.toJson();
    }
    await StarSphereVoiceFiles.ensure();
    await _draftIndex.writeAsString(jsonEncode(all), flush: true);
  }

  @override
  Future<void> delete(VoiceRecording recording) async {
    final f = File(recording.path);
    if (f.existsSync()) await f.delete();
  }

  @override
  Future<void> dispose() async {
    final r = _recorder;
    _recorder = null;
    if (r != null) await r.dispose();
  }
}

/// What this device knows about voice messages it sent (by server message
/// id): duration, peaks and the local file. History uses it to draw real
/// waveforms, play without downloading, and to tell a deleted recording
/// (`deleted_asset`, which carries no kind) from a deleted attachment.
final class StarSphereVoiceNotes {
  StarSphereVoiceNotes();

  final Map<String, VoiceMessagePart> _byMessage = {};
  bool _loaded = false;
  Future<void>? _loading;

  static File get _file =>
      File('${StarSphereVoiceFiles.directory.path}/notes.json');

  Future<void> load() => _loading ??= _load();

  Future<void> _load() async {
    try {
      final f = _file;
      if (f.existsSync()) {
        final j = jsonDecode(await f.readAsString());
        if (j is Map) {
          for (final MapEntry(:key, :value) in j.entries) {
            if (key is! String || value is! Map) continue;
            _byMessage[key] = VoiceMessagePart(
              assetId: value['asset_id'] as String?,
              durationMs: value['duration_ms'] as int? ?? 0,
              peaks: [
                for (final p in (value['peaks'] as List?) ?? const [])
                  if (p is num) p.toDouble(),
              ],
              localPath:
                  value['path'] is String &&
                      File(value['path']! as String).existsSync()
                  ? value['path']! as String
                  : null,
            );
          }
        }
      }
    } on Object {
      // A broken index only loses waveforms.
    }
    _loaded = true;
  }

  /// The note of server message [messageId] (sync; after [load]).
  VoiceMessagePart? lookup(String messageId) => _byMessage[messageId];

  /// Records [m] once the server knows it (a real id). Returns whether
  /// anything changed.
  Future<bool> remember(ChatMessage m) async {
    final v = m.voice;
    if (v == null || m.id.value.startsWith('local:') || v.peaks.isEmpty) {
      return false;
    }
    await load();
    final known = _byMessage[m.id.value];
    if (known != null && known.assetId == v.assetId) return false;
    _byMessage[m.id.value] = VoiceMessagePart(
      assetId: v.assetId,
      durationMs: v.durationMs,
      peaks: v.peaks,
      localPath: v.localPath,
    );
    await _save();
    return true;
  }

  Future<void> _save() async {
    try {
      await StarSphereVoiceFiles.ensure();
      await _file.writeAsString(
        jsonEncode({
          for (final MapEntry(:key, :value) in _byMessage.entries)
            key: {
              'asset_id': ?value.assetId,
              'duration_ms': value.durationMs,
              'peaks': [for (final p in value.peaks) (p * 1000).round() / 1000],
              'path': ?value.localPath,
            },
        }),
        flush: true,
      );
    } on Object {
      // Best effort.
    }
  }

  bool get loaded => _loaded;

  /// Forgets everything in memory (sign-out; the files go with the SDK's
  /// temporary directory).
  void clear() {
    _byMessage.clear();
    _loading = null;
    _loaded = false;
  }
}
