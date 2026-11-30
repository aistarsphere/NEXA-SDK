// DEVELOPMENT ONLY (QA). Echo-cancellation lab: joins a room on a LOCAL
// LiveKit dev server (tools/aec_lab) with the SAME voice transport, audio
// setup, call-audio platform and echo-canceller policy as a real call, and
// publishes the microphone exactly as a call does. A Mac-side script
// (tools/aec_lab/lab.py) plays deterministic reference speech as the
// "agent" track and records what the phone sends, then measures echo.
//
// Started only when the build has devTools (debug, or NEXA_DEV_TOOLS) AND
// both NEXA_AEC_LAB_URL and NEXA_AEC_LAB_TOKEN are set. Release builds have
// neither; the code is tree-shaken out (ExampleConfig.devTools is const).
//
// Control is by LiveKit RPC from the lab script (numbers / enums only):
//   lab.state                       → processing, route, capture, stats
//   lab.set_processing {"mode": m}  → automatic | platform | software | off
//   lab.speaker {"on": bool}        → loudspeaker / earpiece choice
//   lab.stop                        → ends the lab session (mode normal)
//   lab.set_capture {"aec","ns","agc","hpf": bool, "restart": bool}
//                                   → the capture processing switches of
//                                     the running microphone track (mic
//                                     distortion lab); the processing
//                                     mode stays as it is. restart: the
//                                     microphone is unpublished and
//                                     published again (new capture).
//                                     Read back after.
//   lab.tap {"on": bool, "label": s} → pre-APM tap (NEXA_AEC_LAB_TAP_PORT):
//                                     streams the AudioRecord PCM (after
//                                     the Android HAL / platform effects,
//                                     BEFORE WebRTC's audio processing) to
//                                     the Mac over a socket (adb reverse).
// The microphone audio is never stored on the phone.

// Diagnostics only: the peer connections are LiveKit internals.
// ignore_for_file: invalid_use_of_internal_member
// The capture-switch RPC uses LiveKit's experimental processing API, as the
// transport does.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:nexa_example/host_permission_handler.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';

abstract final class AecLabConfig {
  static const url = String.fromEnvironment('NEXA_AEC_LAB_URL');
  static const token = String.fromEnvironment('NEXA_AEC_LAB_TOKEN');

  /// The lab's room session id: the Mac "agent" joins as
  /// `nexa-agent-<sessionId>` so the transport treats it as the agent.
  static const sessionId = 'aeclab';

  /// Raw-echo control build only (`NEXA_AEC_LAB_RAW=true`): WebRTC is
  /// initialised with `bypassVoiceProcessing` (MIC source, no platform
  /// effects, so no HAL voice processing either). With the lab's `off`
  /// mode the capture is the unprocessed microphone: the denominator for
  /// echo attenuation. Never a production configuration.
  static const raw = bool.fromEnvironment('NEXA_AEC_LAB_RAW');

  /// Alternative-capture-source lab build only (`NEXA_AEC_LAB_SOURCE=
  /// voiceRecognition|unprocessed`): passed to `WebRTC.initialize` as
  /// `androidAudioSource`, with the platform AEC/NS effects off. Needs the
  /// lab-patched flutter_webrtc (tools/aec_lab/lab_source_build.sh); the
  /// released plugin ignores the key. Never a production configuration.
  static const source = String.fromEnvironment('NEXA_AEC_LAB_SOURCE');

  /// Mac address for the tap when there is no `adb reverse` (iPhone on the
  /// lab LAN): `NEXA_AEC_LAB_TAP_HOST`; empty = loopback.
  static const tapHost = String.fromEnvironment('NEXA_AEC_LAB_TAP_HOST');

  /// Mac port (through `adb reverse`) for the pre-APM tap; 0 = no tap.
  static const tapPort = int.fromEnvironment('NEXA_AEC_LAB_TAP_PORT');

  static bool get configured => url.isNotEmpty && token.isNotEmpty;
}

/// Pre-APM tap: the local track's audio renderer is fed from
/// `JavaAudioDeviceModule.SamplesReadyCallback` (flutter_webrtc
/// `LocalAudioTrack.onWebRtcAudioRecordSamplesReady`), i.e. the AudioRecord
/// buffer after the HAL / platform AEC-NS effects and before WebRTC's APM.
/// Frames go straight to a socket on the Mac; nothing is kept on the phone.
final class _PreApmTap {
  Socket? _socket;
  lk.CancelListenFunc? _cancel;
  final _clock = Stopwatch();
  int _frames = 0;
  int _bytes = 0;
  int _sampleRate = 0;
  int _channels = 0;
  int _maxGapMs = 0;
  int _lastMs = 0;

  Future<Map<String, Object?>> start(
    lk.LocalAudioTrack track,
    String label,
  ) async {
    await stop();
    // Closed in stop().
    // ignore: close_sinks
    final socket = await Socket.connect(
      AecLabConfig.tapHost.isEmpty
          ? InternetAddress.loopbackIPv4
          : InternetAddress(AecLabConfig.tapHost),
      AecLabConfig.tapPort,
      timeout: const Duration(seconds: 5),
    );
    socket.setOption(SocketOption.tcpNoDelay, true);
    socket.add(utf8.encode('${jsonEncode({'label': label})}\n'));
    _socket = socket;
    _frames = _bytes = _maxGapMs = _lastMs = 0;
    _clock
      ..reset()
      ..start();
    _cancel = track.addAudioRenderer(
      options: const lk.AudioRendererOptions(sampleRate: 48000),
      onFrame: (f) {
        final s = _socket;
        if (s == null) return;
        _sampleRate = f.sampleRate;
        _channels = f.channels;
        final now = _clock.elapsedMilliseconds;
        if (_frames > 0 && now - _lastMs > _maxGapMs) _maxGapMs = now - _lastMs;
        _lastMs = now;
        _frames++;
        _bytes += f.data.length;
        s.add(f.data);
      },
    );
    return {'tap': 'started'};
  }

  Future<Map<String, Object?>> stop() async {
    final cancel = _cancel;
    _cancel = null;
    if (cancel != null) await cancel();
    final s = _socket;
    _socket = null;
    if (s != null) {
      // The Mac side may be gone (lab script stopped): never hang here.
      try {
        await s.flush().timeout(const Duration(seconds: 3));
        await s.close().timeout(const Duration(seconds: 3));
      } on Object {
        s.destroy();
      }
    }
    _clock.stop();
    return {
      'frames': _frames,
      'bytes': _bytes,
      'sample_rate': _sampleRate,
      'channels': _channels,
      'elapsed_ms': _clock.elapsedMilliseconds,
      'max_gap_ms': _maxGapMs,
    };
  }
}

/// One lab session: the production call-audio and transport objects in the
/// same order the voice controller uses them.
final class AecLabSession {
  AecLabSession({NexaLogger? logger})
    : _diagnostics = MemoryNexaDiagnostics(),
      _logger = logger ?? const _QuietLogger() {
    _audio = NexaCallAudio(diagnostics: _diagnostics);
    // Status only (no audio, no tokens): visible in `flutter run` / logs
    // where the screen cannot be seen (iPhone lab).
    status.addListener(() => debugPrint('[aec-lab] ${status.value}'));
    _transport = LiveKitVoiceTransport(
      logger: _logger,
      diagnostics: _diagnostics,
      // Same policy object a call gets by default.
      audioProcessing: const NexaAudioProcessingPolicy(),
    );
  }

  final MemoryNexaDiagnostics _diagnostics;
  final NexaLogger _logger;
  late final NexaCallAudio _audio;
  late final LiveKitVoiceTransport _transport;
  final ValueNotifier<String> status = ValueNotifier('idle');
  final _tap = _PreApmTap();

  Future<void> start() async {
    status.value = 'permission';
    final ok = await const HostPermissionHandler().request(
      NexaPermission.microphone,
    );
    if (!ok) {
      status.value = 'no microphone permission';
      return;
    }
    status.value = 'connecting';
    if (AecLabConfig.source.isNotEmpty) {
      await rtc.WebRTC.initialize(
        options: {
          'logSeverity': 'none',
          'networkIgnoreMask': ['adapterTypeLoopback'],
          'androidUseHardwareAudioProcessing': false,
          'androidAudioSource': AecLabConfig.source,
        },
      );
    } else if (AecLabConfig.raw) {
      // Before the transport's own initialise (which then skips).
      await rtc.WebRTC.initialize(
        options: {'logSeverity': 'none', 'bypassVoiceProcessing': true},
      );
    }
    final grant = VoiceGrant(
      voiceSessionId: AecLabConfig.sessionId,
      liveKitUrl: Uri.parse(AecLabConfig.url),
      roomName: 'aec-lab',
      participantIdentity: 'phone',
      participantToken: AecLabConfig.token,
      tokenExpiresAt: DateTime.now().add(const Duration(days: 1)),
      eventAlgorithm: VoiceEventAlgorithm.ed25519,
      eventKey: Uint8List(32),
      maxSeconds: 24 * 3600,
    );
    // Order of NexaVoiceController: call audio first, then the room, then
    // the platform facts, then the microphone (early-mic path).
    await _audio.beginCall();
    _audio.connecting();
    await _transport.connect(grant);
    await _audio.afterConnect();
    await _transport.setMicrophoneEnabled(enabled: true);
    final room = _transport.room!;
    room.registerRpcMethod('lab.state', (_) async => jsonEncode(await state()));
    room.registerRpcMethod('lab.set_processing', (d) async {
      final mode = NexaAudioProcessingMode.parse(
        (jsonDecode(d.payload) as Map)['mode'] as String?,
      );
      if (mode == null) return jsonEncode({'error': 'unknown mode'});
      NexaAudioProcessingPolicy.devOverride.value = mode;
      // The transport restarts the capture with the new mode; let the
      // engine settle before reporting what it applied.
      await Future<void>.delayed(const Duration(seconds: 3));
      await _audio.refresh();
      return jsonEncode(await state());
    });
    room.registerRpcMethod('lab.set_capture', (d) async {
      final m = jsonDecode(d.payload) as Map;
      bool flag(String k) => m[k] != false;
      final track =
          room.localParticipant?.audioTrackPublications.firstOrNull?.track;
      if (track == null) return jsonEncode({'error': 'no microphone track'});
      // Same base options as a call (LiveKitAudioSetup.capture, i.e. the
      // automatic mode), with the requested switches. Applied to the running
      // track like the transport's own mode switch.
      final options = LiveKitAudioSetup.capture.copyWith(
        echoCancellation: flag('aec'),
        noiseSuppression: flag('ns'),
        autoGainControl: flag('agc'),
        highPassFilter: flag('hpf'),
      );
      String result;
      try {
        var target = track;
        if (m['restart'] == true) {
          // A new capture (the AudioRecord is opened again with these
          // options), as at the start of a call.
          final local = room.localParticipant!;
          final sid = local.audioTrackPublications.firstOrNull?.sid;
          if (sid != null) await local.removePublishedTrack(sid);
          await Future<void>.delayed(const Duration(seconds: 1));
          await local.setMicrophoneEnabled(true, audioCaptureOptions: options);
          target = local.audioTrackPublications.firstOrNull?.track ?? target;
        }
        await target.setAudioProcessingOptions(options.processing);
        result = m['restart'] == true ? 'restarted' : 'accepted';
      } on Object catch (e) {
        result = 'failed_${e.runtimeType}';
      }
      await Future<void>.delayed(const Duration(seconds: 2));
      return jsonEncode({'set_capture_result': result, ...await state()});
    });
    room.registerRpcMethod('lab.stop', (_) async {
      // Ends the lab session (communication mode released) after replying.
      unawaited(Future<void>.delayed(const Duration(milliseconds: 300), stop));
      return jsonEncode({'stopping': true});
    });
    room.registerRpcMethod('lab.tap', (d) async {
      if (AecLabConfig.tapPort == 0) {
        return jsonEncode({'error': 'no tap port'});
      }
      final m = jsonDecode(d.payload) as Map;
      if (m['on'] != true) return jsonEncode(await _tap.stop());
      final track =
          room.localParticipant?.audioTrackPublications.firstOrNull?.track;
      if (track == null) return jsonEncode({'error': 'no microphone track'});
      return jsonEncode(await _tap.start(track, '${m['label']}'));
    });
    room.registerRpcMethod('lab.speaker', (d) async {
      final on = (jsonDecode(d.payload) as Map)['on'] == true;
      await _audio.setSpeakerPreferred(on);
      await Future<void>.delayed(const Duration(seconds: 1));
      await _audio.refresh();
      return jsonEncode(await state());
    });
    status.value = 'in lab room';
  }

  /// Numbers / enums only.
  Future<Map<String, Object?>> state() async {
    await _audio.refresh();
    final a = _audio.state.value;
    final room = _transport.room;
    final stats = <String, Object?>{};
    if (room != null) {
      for (final (name, t) in [
        ('pub', room.engine.publisher),
        ('sub', room.engine.subscriber),
      ]) {
        if (t == null) continue;
        try {
          for (final r in await t.pc.getStats()) {
            final v = r.values;
            if (r.type == 'inbound-rtp' && v['kind'] == 'audio') {
              stats['in_packets'] = v['packetsReceived'];
              stats['in_lost'] = v['packetsLost'];
              stats['in_samples_s'] = v['totalSamplesDuration'];
              stats['in_concealed'] = v['concealedSamples'];
              stats['in_received_samples'] = v['totalSamplesReceived'];
              stats['in_energy'] = v['totalAudioEnergy'];
              stats['in_jitter_buffer_delay'] = v['jitterBufferDelay'];
              stats['in_jitter_buffer_emitted'] = v['jitterBufferEmittedCount'];
            } else if (r.type == 'outbound-rtp' && v['kind'] == 'audio') {
              stats['out_packets'] = v['packetsSent'];
            } else if (r.type == 'media-source' && v['kind'] == 'audio') {
              stats['mic_energy'] = v['totalAudioEnergy'];
              stats['mic_samples_s'] = v['totalSamplesDuration'];
              stats['erl'] = v['echoReturnLoss'];
              stats['erle'] = v['echoReturnLossEnhancement'];
            }
          }
        } on Object catch (e) {
          stats['${name}_stats_error'] = e.runtimeType.toString();
        }
      }
    }
    // Processing errors / fallbacks / mismatches the transport recorded.
    final problems = [
      for (final (event, _) in _diagnostics.records)
        if (event.endsWith('_failed') ||
            event.endsWith('_fallback') ||
            event.endsWith('_mismatch'))
          event,
    ];
    return {
      'raw_build': AecLabConfig.raw,
      'lab_source': AecLabConfig.source,
      'mode_choice': _transport.audioProcessingDecision.mode.wire,
      'mode_reason': _transport.audioProcessingDecision.reason,
      'route': a.route.name,
      'audio_mode': a.mode,
      'speaker_preferred': a.speakerPreferred,
      'model': a.model,
      'os': a.osVersion,
      'processing': a.processing,
      'capture': a.capture,
      'stats': stats,
      'problems': problems,
    };
  }

  Future<void> stop() async {
    await _tap.stop();
    await _transport.dispose();
    await _audio.endCall();
    status.value = 'stopped';
  }
}

/// Minimal screen while the lab runs (no content, numbers only).
class AecLabApp extends StatefulWidget {
  const AecLabApp({super.key});

  @override
  State<AecLabApp> createState() => _AecLabAppState();
}

class _AecLabAppState extends State<AecLabApp> {
  final _session = AecLabSession();

  @override
  void initState() {
    super.initState();
    unawaited(
      _session.start().catchError((Object e) {
        _session.status.value = 'failed: ${e.runtimeType}: $e';
      }),
    );
  }

  @override
  void dispose() {
    unawaited(_session.stop());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    home: Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: ValueListenableBuilder<String>(
          valueListenable: _session.status,
          builder: (_, s, _) => Text(
            'AEC lab: $s',
            key: const Key('aec_lab_status'),
            style: const TextStyle(color: Colors.white),
          ),
        ),
      ),
    ),
  );
}

final class _QuietLogger implements NexaLogger {
  const _QuietLogger();
  @override
  void log(
    NexaLogLevel level,
    String message, {
    Object? error,
    StackTrace? stackTrace,
  }) {}
}
