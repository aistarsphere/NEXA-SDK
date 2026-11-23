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
// The microphone audio is never stored on the phone.

// Diagnostics only: the peer connections are LiveKit internals.
// ignore_for_file: invalid_use_of_internal_member

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:nexa_core/nexa_core.dart';
import 'package:nexa_example/host_permission_handler.dart';
import 'package:nexa_realtime/nexa_realtime.dart';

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

  static bool get configured => url.isNotEmpty && token.isNotEmpty;
}

/// One lab session: the production call-audio and transport objects in the
/// same order the voice controller uses them.
final class AecLabSession {
  AecLabSession({NexaLogger? logger})
    : _diagnostics = MemoryNexaDiagnostics(),
      _logger = logger ?? const _QuietLogger() {
    _audio = NexaCallAudio(diagnostics: _diagnostics);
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
    if (AecLabConfig.raw) {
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
        _session.status.value = 'failed: ${e.runtimeType}';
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
