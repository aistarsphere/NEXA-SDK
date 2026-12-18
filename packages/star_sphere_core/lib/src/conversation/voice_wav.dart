import 'dart:math' as math;
import 'dart:typed_data';

import 'package:meta/meta.dart';

/// Format of a RIFF/WAVE recording, read from its chunks (not from a
/// fixed 44-byte header: iOS writes extra chunks before `data`).
@immutable
final class WavInfo {
  const WavInfo({
    required this.audioFormat,
    required this.channels,
    required this.sampleRate,
    required this.bitsPerSample,
    required this.dataOffset,
    required this.dataLength,
  });

  /// 1 = PCM.
  final int audioFormat;
  final int channels;
  final int sampleRate;
  final int bitsPerSample;

  /// Byte offset of the first sample.
  final int dataOffset;

  /// Bytes of sample data (clamped to the bytes actually present).
  final int dataLength;

  int get bytesPerFrame => channels * (bitsPerSample ~/ 8);

  int get frames => bytesPerFrame == 0 ? 0 : dataLength ~/ bytesPerFrame;

  Duration get duration => sampleRate <= 0
      ? Duration.zero
      : Duration(microseconds: frames * 1000000 ~/ sampleRate);

  /// 16-bit PCM, mono or stereo, 8-48 kHz: what the platform accepts as
  /// a voice message (Engine guide "Recording format and limits").
  bool get acceptedAsVoice =>
      audioFormat == 1 &&
      bitsPerSample == 16 &&
      (channels == 1 || channels == 2) &&
      sampleRate >= 8000 &&
      sampleRate <= 48000;

  /// Parses [bytes]; null when they are not a usable RIFF/WAVE file.
  static WavInfo? parse(Uint8List bytes) {
    if (bytes.length < 12) return null;
    final view = ByteData.sublistView(bytes);
    if (_tag(bytes, 0) != 'RIFF' || _tag(bytes, 8) != 'WAVE') return null;
    var offset = 12;
    int? format;
    int? channels;
    int? rate;
    int? bits;
    while (offset + 8 <= bytes.length) {
      final id = _tag(bytes, offset);
      final size = view.getUint32(offset + 4, Endian.little);
      final body = offset + 8;
      if (id == 'fmt ' && body + 16 <= bytes.length) {
        format = view.getUint16(body, Endian.little);
        channels = view.getUint16(body + 2, Endian.little);
        rate = view.getUint32(body + 4, Endian.little);
        bits = view.getUint16(body + 14, Endian.little);
        // WAVE_FORMAT_EXTENSIBLE: the sub-format GUID starts with the code.
        if (format == 0xFFFE && size >= 26 && body + 26 <= bytes.length) {
          format = view.getUint16(body + 24, Endian.little);
        }
      } else if (id == 'data') {
        if (format == null || channels == null || rate == null) return null;
        // A recorder that was not finalised may leave 0 or 0xFFFFFFFF.
        final available = bytes.length - body;
        final length = size == 0 || size > available ? available : size;
        return WavInfo(
          audioFormat: format,
          channels: channels,
          sampleRate: rate,
          bitsPerSample: bits ?? 0,
          dataOffset: body,
          dataLength: length,
        );
      }
      // Chunks are word aligned.
      offset = body + size + (size.isOdd ? 1 : 0);
    }
    return null;
  }

  static String _tag(Uint8List b, int at) =>
      String.fromCharCodes(b.sublist(at, at + 4));
}

/// Client-side limits of a voice message. The defaults are the platform's
/// (`NEXA_CHAT_VOICE_MAX_SECONDS` = 60, `NEXA_CHAT_VOICE_MAX_BYTES` =
/// 10 MB); the server enforces its own configuration either way.
@immutable
final class VoiceRecordingLimits {
  const VoiceRecordingLimits({
    this.maxDuration = const Duration(seconds: 60),
    this.maxBytes = 10 * 1024 * 1024,
    this.minDuration = const Duration(seconds: 1),
  });

  final Duration maxDuration;
  final int maxBytes;

  /// Shorter recordings are not sent ("too short").
  final Duration minDuration;
}

/// Why a recording cannot be sent as a voice message.
enum VoiceRecordingProblem {
  notWav,
  unsupportedFormat,
  tooShort,
  tooLong,
  tooLarge,
}

/// WAV helpers for voice messages: validation, trimming to the limit and
/// waveform peaks. Pure functions over bytes.
abstract final class VoiceWav {
  /// The first problem of [bytes] under [limits], or null when they can be
  /// sent.
  static VoiceRecordingProblem? validate(
    Uint8List bytes, {
    VoiceRecordingLimits limits = const VoiceRecordingLimits(),
  }) {
    final info = WavInfo.parse(bytes);
    if (info == null) return VoiceRecordingProblem.notWav;
    if (!info.acceptedAsVoice) return VoiceRecordingProblem.unsupportedFormat;
    if (info.duration < limits.minDuration) {
      return VoiceRecordingProblem.tooShort;
    }
    if (info.duration > limits.maxDuration) {
      return VoiceRecordingProblem.tooLong;
    }
    if (bytes.length > limits.maxBytes) return VoiceRecordingProblem.tooLarge;
    return null;
  }

  /// [bytes] with the sample data cut to at most [max] (and to whole
  /// frames), the RIFF and `data` sizes rewritten. A recorder stopped by a
  /// timer at the limit always overshoots a little; the server would refuse
  /// it (`413 voice_message_too_long`). Returns [bytes] unchanged when they
  /// are within [max] or not a WAV.
  static Uint8List truncate(Uint8List bytes, Duration max) {
    final info = WavInfo.parse(bytes);
    if (info == null || info.bytesPerFrame == 0) return bytes;
    final maxFrames = max.inMicroseconds * info.sampleRate ~/ 1000000;
    final keep = maxFrames * info.bytesPerFrame;
    if (keep >= info.dataLength && info.dataLength % info.bytesPerFrame == 0) {
      return _withSizes(
        Uint8List.fromList(bytes),
        info.dataOffset,
        info.dataLength,
      );
    }
    final length = math.min(keep, info.frames * info.bytesPerFrame);
    // Chunks after `data` (rare) are dropped: they carry no audio.
    final out = Uint8List(info.dataOffset + length)
      ..setRange(0, info.dataOffset + length, bytes);
    return _withSizes(out, info.dataOffset, length);
  }

  static Uint8List _withSizes(Uint8List out, int dataOffset, int dataLength) {
    final view = ByteData.sublistView(out)
      ..setUint32(dataOffset - 4, dataLength, Endian.little)
      ..setUint32(4, out.length - 8, Endian.little);
    assert(view.lengthInBytes == out.length, 'sizes written');
    return out;
  }

  /// [bars] peak values, 0..1, of the first channel: each the loudest
  /// sample of its slice, scaled to the loudest slice so speech fills the
  /// bubble. A silent or unreadable file gives a flat low line.
  static List<double> peaks(Uint8List bytes, {int bars = 30}) {
    final info = WavInfo.parse(bytes);
    final flat = List<double>.filled(bars, 0.08);
    if (info == null || info.bitsPerSample != 16 || info.frames == 0) {
      return flat;
    }
    final view = ByteData.sublistView(bytes);
    final frames = info.frames;
    final raw = List<double>.filled(bars, 0);
    for (var b = 0; b < bars; b++) {
      final from = b * frames ~/ bars;
      final to = math.max(from + 1, (b + 1) * frames ~/ bars);
      var peak = 0;
      // Every sample of short slices; a stride bounds the cost of long ones.
      final step = math.max(1, (to - from) ~/ 2000);
      for (var f = from; f < to && f < frames; f += step) {
        final at = info.dataOffset + f * info.bytesPerFrame;
        final v = view.getInt16(at, Endian.little).abs();
        if (v > peak) peak = v;
      }
      raw[b] = peak / 32768;
    }
    final loudest = raw.reduce(math.max);
    if (loudest < 0.01) return flat;
    return [for (final v in raw) (v / loudest).clamp(0.08, 1.0)];
  }

  /// [peaks] resampled to [bars] values (e.g. 30 → 16 at large text).
  static List<double> resample(List<double> peaks, int bars) {
    if (peaks.isEmpty) return List<double>.filled(bars, 0.08);
    if (peaks.length == bars) return peaks;
    return [
      for (var i = 0; i < bars; i++)
        () {
          final from = i * peaks.length ~/ bars;
          final to = math.max(from + 1, (i + 1) * peaks.length ~/ bars);
          var m = 0.0;
          for (var j = from; j < to && j < peaks.length; j++) {
            m = math.max(m, peaks[j]);
          }
          return m;
        }(),
    ];
  }

  /// A minimal 16-bit PCM WAV of [samples] (tests, development previews).
  static Uint8List encodePcm16(
    List<int> samples, {
    int sampleRate = 16000,
    int channels = 1,
  }) {
    final data = samples.length * 2;
    final out = Uint8List(44 + data);
    final v = ByteData.sublistView(out);
    void tag(int at, String s) {
      for (var i = 0; i < 4; i++) {
        out[at + i] = s.codeUnitAt(i);
      }
    }

    tag(0, 'RIFF');
    v.setUint32(4, 36 + data, Endian.little);
    tag(8, 'WAVE');
    tag(12, 'fmt ');
    v
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, channels, Endian.little)
      ..setUint32(24, sampleRate, Endian.little)
      ..setUint32(28, sampleRate * channels * 2, Endian.little)
      ..setUint16(32, channels * 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    tag(36, 'data');
    v.setUint32(40, data, Endian.little);
    for (var i = 0; i < samples.length; i++) {
      v.setInt16(44 + i * 2, samples[i].clamp(-32768, 32767), Endian.little);
    }
    return out;
  }
}

/// A finished recording on this device, ready to preview or send.
@immutable
final class VoiceRecording {
  const VoiceRecording({
    required this.path,
    required this.duration,
    required this.sizeBytes,
    this.peaks = const [],
  });

  /// The WAV file (private temporary directory).
  final String path;
  final Duration duration;
  final int sizeBytes;

  /// Waveform peaks 0..1 from the recording.
  final List<double> peaks;

  Map<String, Object?> toJson() => {
    'path': path,
    'duration_ms': duration.inMilliseconds,
    'size_bytes': sizeBytes,
    'peaks': peaks,
  };

  static VoiceRecording? fromJson(Object? j) {
    if (j is! Map) return null;
    final path = j['path'];
    final ms = j['duration_ms'];
    final size = j['size_bytes'];
    if (path is! String || ms is! int || size is! int) return null;
    return VoiceRecording(
      path: path,
      duration: Duration(milliseconds: ms),
      sizeBytes: size,
      peaks: [
        for (final p in (j['peaks'] as List?) ?? const [])
          if (p is num) p.toDouble(),
      ],
    );
  }
}
