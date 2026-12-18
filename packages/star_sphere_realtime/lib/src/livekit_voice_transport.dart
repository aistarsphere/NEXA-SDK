// The audio-processing API (modes, AudioProcessingException) is experimental
// in livekit_client 2.13; it is the only way to choose the echo canceller.
// ignore_for_file: experimental_member_use

import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart' as rtc;
import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/src/audio_processing.dart';
import 'package:star_sphere_realtime/src/call_audio.dart';
import 'package:star_sphere_realtime/src/livekit_audio_setup.dart';
import 'package:star_sphere_realtime/src/livekit_stats_sampler.dart';
import 'package:star_sphere_realtime/src/local_capture_release.dart';
import 'package:star_sphere_realtime/src/playback_monitor.dart';

/// [RealtimeVoiceTransport] over the official LiveKit Flutter SDK, for
/// contract `nexa.voice.v1` (backend handoff 1.0.0).
///
/// * Joins with `livekit.url` + `livekit.token` and the fixed identity;
///   publishes the **microphone only**.
/// * Agent audio arrives as an ordinary remote audio track (played by the
///   engine).
/// * Agent events are sealed envelopes on `events.topic`; every packet goes
///   through [VoiceEventPipeline] (verify → seq → map). The packet sender is
///   never trusted.
/// * Handshake / gap repair: RPC `events.resume_rpc` to
///   `nexa-agent-<voice_session_id>` with `{"last_seq": n}`, retried every
///   ~0.3 s for up to ~25 s; [RealtimeAgentUnresponsive] when it never
///   succeeds.
/// * The client publishes **no data packets** of its own (contract §4) and
///   has no interrupt command: [interrupt] is local only.
/// * A server-side end deletes the room: the transport reports
///   [RealtimeDisconnected] and the controller asks the gateway (`GET`).
final class LiveKitVoiceTransport
    implements RealtimeVoiceTransport, RealtimeMicrophoneFlowSource {
  LiveKitVoiceTransport({
    required NexaLogger logger,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    lk.Room Function()? roomFactory,
    this.handshakeWindow = const Duration(seconds: 25),
    this.handshakeInterval = const Duration(milliseconds: 300),
    this.ignoreLoopbackNetworks = const bool.fromEnvironment(
      'NEXA_WEBRTC_IGNORE_LOOPBACK',
      defaultValue: true,
    ),
    this.audioProcessing = const NexaAudioProcessingPolicy(),
    NexaCallAudioPlatform devicePlatform =
        const MethodChannelCallAudioPlatform(),
    MicrophoneProcessingControl? processingControl,
    LocalCaptureRelease? captureRelease,
    this.statsInterval = const Duration(
      milliseconds: int.fromEnvironment(
        'NEXA_STATS_INTERVAL_MS',
        defaultValue: 1000,
      ),
    ),
  }) : _logger = logger,
       _diagnostics = diagnostics,
       _devicePlatform = devicePlatform,
       _processingControl = processingControl ?? LiveKitProcessingControl(),
       _captureRelease = captureRelease ?? const LocalCaptureRelease(),
       _roomFactory =
           roomFactory ??
           (() => lk.Room(roomOptions: LiveKitAudioSetup.roomOptions())) {
    NexaAudioProcessingPolicy.devOverride.addListener(_onDevOverride);
  }

  void _onDevOverride() {
    final mode = NexaAudioProcessingPolicy.devOverride.value;
    if (mode == null || _room == null || _disposed) return;
    if (mode == _processing.mode) return;
    unawaited(switchAudioProcessing(mode));
  }

  final NexaLogger _logger;
  final NexaDiagnostics _diagnostics;
  final lk.Room Function() _roomFactory;
  final NexaCallAudioPlatform _devicePlatform;
  final MicrophoneProcessingControl _processingControl;
  final LocalCaptureRelease _captureRelease;

  /// Bumped by every [disconnect] / [dispose]: a [connect] or microphone
  /// publish that was in flight when the call was torn down notices it
  /// after its next await and undoes itself instead of joining a room (or
  /// opening the microphone) after the call ended.
  int _epoch = 0;

  /// Which echo canceller / noise suppressor the microphone uses (see
  /// [NexaAudioProcessingPolicy]); resolved once per room join.
  final NexaAudioProcessingPolicy audioProcessing;

  /// WebRTC stats sampling interval (diagnostics only). Build flag
  /// `NEXA_STATS_INTERVAL_MS` (e.g. 250 for echo / barge-in test runs).
  final Duration statsInterval;

  NexaAudioProcessingDecision _processing = const NexaAudioProcessingDecision(
    NexaAudioProcessingMode.automatic,
    'default',
  );

  /// The call-audio plugin's platform / model (set per room join).
  bool _android = false;
  String? _model;

  /// The audio processing chosen for the current room (diagnostics, tests).
  NexaAudioProcessingDecision get audioProcessingDecision => _processing;

  /// The capture options last requested for the microphone (after the
  /// processing choice, its fallback and the software-AGC switch): what the
  /// `aec` client event reports as `requested`.
  lk.AudioCaptureOptions get requestedCapture => _requestedCapture;
  lk.AudioCaptureOptions _requestedCapture = LiveKitAudioSetup.capture;

  /// How long the `resume` handshake is retried (contract §8: ~25 s).
  final Duration handshakeWindow;

  /// Pause between failed `resume` attempts (contract §8: ~0.3 s).
  final Duration handshakeInterval;

  /// flutter_webrtc (Android) initialises WebRTC with an empty network
  /// ignore mask when nobody calls `WebRTC.initialize`, which overrides
  /// libwebrtc's own default of ignoring the loopback adapter. The phone
  /// then offers 127.0.0.1 / ::1 candidates, and the backend saw its TCP
  /// candidates as loopback only (TCP fallback to port 7881 unusable).
  /// True (default): initialise WebRTC once, before the first room, with
  /// the loopback adapter ignored and otherwise the same defaults as the
  /// lazy path. Build flag `NEXA_WEBRTC_IGNORE_LOOPBACK=false` turns it off.
  final bool ignoreLoopbackNetworks;

  static bool _webrtcInitTried = false;

  Future<void> _initWebRtc() async {
    if (_webrtcInitTried) return;
    _webrtcInitTried = true;
    final already = rtc.WebRTC.initialized;
    if (!already && ignoreLoopbackNetworks) {
      try {
        await rtc.WebRTC.initialize(
          options: {
            'logSeverity': 'none', // what the lazy path passes
            'networkIgnoreMask': ['adapterTypeLoopback'],
          },
        );
      } on Object catch (e) {
        _diagnostics.record('voice.webrtc_init_failed', {
          'error': e.runtimeType.toString(),
        });
      }
    }
    _diagnostics.record('voice.webrtc_init', {
      'ignore_loopback': ignoreLoopbackNetworks,
      // False when something initialised WebRTC first: the mask then did
      // not apply.
      'applied': ignoreLoopbackNetworks && !already,
    });
  }

  final StreamController<RealtimeVoiceEvent> _events =
      StreamController<RealtimeVoiceEvent>.broadcast();

  lk.Room? _room;
  lk.EventsListener<lk.RoomEvent>? _listener;
  VoiceGrant? _grant;
  VoiceEventPipeline? _pipeline;
  bool _disposed = false;
  bool _resuming = false;
  int _connection = 0;
  bool _mediaWeak = false;
  LiveKitStatsSampler? _sampler;
  PlaybackEnergyMonitor? _playback;

  @override
  Stream<RealtimeVoiceEvent> get events => _events.stream;

  @override
  bool get isMicrophoneEnabled =>
      _room?.localParticipant?.isMicrophoneEnabled() ?? false;

  /// Underlying room, for diagnostics and tests. Null when not connected.
  lk.Room? get room => _room;

  /// Highest applied event `seq` of the current voice session.
  int get lastAppliedSeq => _pipeline?.lastApplied ?? 0;

  @override
  Future<void> connect(VoiceGrant grant) async {
    _check();
    if (grant.isTokenExpired) {
      throw const SessionExpiredException('Voice join token expired.');
    }
    final epoch = _epoch;
    await _teardownRoom();
    await _initWebRtc();
    await _resolveProcessing();
    _checkEpoch(epoch);
    // A rejoin of the same session keeps the replay guard (resume cursor).
    if (_grant?.voiceSessionId != grant.voiceSessionId || _pipeline == null) {
      _pipeline = VoiceEventPipeline(
        grant: grant,
        emit: _emit,
        requestResume: () => unawaited(_resume()),
        logger: _logger,
        diagnostics: _diagnostics,
      );
    }
    _grant = grant;
    final room = _roomFactory();
    _room = room;
    _listener = room.createListener()..on<lk.RoomEvent>(_onRoomEvent);
    final connectWatch = Stopwatch()..start();
    _diagnostics.record('voice.room_connect_started', {
      'voice_session_id': grant.voiceSessionId,
    });
    try {
      await room.connect(
        grant.liveKitUrl.toString(),
        grant.participantToken,
        connectOptions: const lk.ConnectOptions(autoSubscribe: true),
      );
    } on Object catch (e) {
      _diagnostics.record('voice.room_connect_failed', {
        'ms': connectWatch.elapsedMilliseconds,
        'error': e.runtimeType.toString(),
      });
      await _teardownRoom();
      throw _mapConnectError(e);
    }
    if (epoch != _epoch) {
      // Disconnected while joining: leave the room we just joined.
      await _teardownRoom();
      _checkEpoch(epoch);
    }
    // After the join: LiveKit's iOS audio device module exists only once a
    // room is connected; the microphone is enabled later (StartCapture).
    await _beginAudioSession();
    _diagnostics.record('voice.room_connected', {
      'ms': connectWatch.elapsedMilliseconds,
      'remote_participants': room.remoteParticipants.length,
    });
    _sampler = LiveKitStatsSampler(room, _diagnostics, interval: statsInterval)
      ..start();
    for (final p in room.remoteParticipants.values) {
      _onParticipantJoined(p);
    }
    _pipeline!.beginConnection();
    unawaited(_handshake(++_connection));
  }

  bool _silenced = false;

  @override
  bool get isMicrophoneSilenced => _silenced;

  @override
  Future<void> setMicrophoneSilenced({required bool silenced}) async {
    _check();
    _silenced = silenced;
    _applySilence();
    _diagnostics.record('voice.microphone_silenced', {'silenced': silenced});
  }

  /// A disabled WebRTC audio track keeps sending, with silence in place of
  /// the captured audio; no LiveKit mute is signalled to the room.
  void _applySilence() {
    final track =
        _room?.localParticipant?.audioTrackPublications.firstOrNull?.track;
    if (track == null) return;
    track.mediaStreamTrack.enabled = !_silenced;
  }

  @override
  Future<void> setMicrophoneEnabled({required bool enabled}) async {
    _check();
    final local = _room?.localParticipant;
    if (local == null) {
      throw const TransportException('Not connected.', retryable: false);
    }
    final epoch = _epoch;
    try {
      await _publishMicrophone(local, enabled);
      if (epoch != _epoch || !identical(_room?.localParticipant, local)) {
        // The call was torn down while the track was being published: the
        // capture the engine started for it belongs to no call. Close it.
        _diagnostics.record('voice.microphone_late', {'enabled': enabled});
        if (enabled) await _captureRelease.release();
        return;
      }
      // A muted user stays silent when the track is republished.
      if (enabled) _applySilence();
      _diagnostics.record('voice.microphone', {'enabled': enabled});
      if (enabled) unawaited(_applyProcessingToTrack(local, _processing));
    } on Object catch (e) {
      _diagnostics.record('voice.microphone_failed', {
        'enabled': enabled,
        'error': e.runtimeType.toString(),
      });
      throw TransportException('Microphone toggle failed: $e', cause: e);
    }
  }

  @override
  Future<MicrophoneFlow?> microphoneFlow() async {
    final room = _room;
    if (_disposed || room == null) return null;
    // ignore: invalid_use_of_internal_member
    final pub = room.engine.publisher;
    if (pub == null) {
      return const MicrophoneFlow(publisherState: null, packetsSent: 0);
    }
    final state = pub.pc.connectionState
        ?.toString()
        .split('.')
        .last
        .replaceFirst('RTCPeerConnectionState', '')
        .toLowerCase();
    var packets = 0;
    int? bytes;
    try {
      final reports = await pub.pc.getStats().timeout(
        const Duration(seconds: 2),
      );
      for (final r in reports) {
        final v = r.values;
        if (r.type == 'outbound-rtp' && v['kind'] == 'audio') {
          packets += (v['packetsSent'] as num?)?.toInt() ?? 0;
          bytes = (bytes ?? 0) + ((v['bytesSent'] as num?)?.toInt() ?? 0);
        }
      }
    } on Object catch (e) {
      // Unknown, not zero: a stats timeout must not read as "nothing sent".
      _diagnostics.record('voice.mic_flow_unavailable', {
        'error': e.runtimeType.toString(),
      });
      return null;
    }
    return MicrophoneFlow(
      publisherState: state,
      packetsSent: packets,
      bytesSent: bytes,
    );
  }

  @override
  Future<void> interrupt() async {
    _check();
    // Local only: the agent detects barge-in from the microphone and
    // confirms with `interrupted` (contract has no interrupt command).
  }

  @override
  Future<RealtimeSignalResult> sendSignal(
    String method,
    Map<String, Object?> payload,
  ) async {
    _check();
    final grant = _grant;
    final local = _room?.localParticipant;
    if (grant == null || local == null) return RealtimeSignalResult.failed;
    try {
      await local.performRpc(
        lk.PerformRpcParams(
          destinationIdentity: grant.agentIdentity,
          method: method,
          payload: jsonEncode(payload),
          responseTimeoutMs: const Duration(seconds: 5),
        ),
      );
      return RealtimeSignalResult.sent;
    } on lk.RpcError catch (e) {
      _diagnostics.record('voice.signal_failed', {
        'method': method,
        'code': e.code,
      });
      return e.code == lk.RpcError.unsupportedMethod
          ? RealtimeSignalResult.unsupported
          : RealtimeSignalResult.failed;
    } on Object catch (e) {
      _diagnostics.record('voice.signal_failed', {
        'method': method,
        'error': e.runtimeType.toString(),
      });
      return RealtimeSignalResult.failed;
    }
  }

  @override
  Future<void> disconnect() async {
    _epoch++;
    if (_room == null) return;
    await _teardownRoom();
    _emit(const RealtimeDisconnected(willReconnect: false, reason: 'client'));
  }

  @override
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _epoch++;
    NexaAudioProcessingPolicy.devOverride.removeListener(_onDevOverride);
    await _teardownRoom();
    _pipeline = null;
    _grant = null;
    await _events.close();
  }

  // ------------------------------------------------------------ internals

  Future<void> _resolveProcessing() async {
    Map<String, Object?>? device;
    try {
      device = await _devicePlatform.state();
    } on Object {
      device = null;
    }
    _android = device?['platform'] == 'android';
    _model = device?['model'] as String?;
    _processing = audioProcessing.resolve(model: _model, android: _android);
    _diagnostics.record('voice.audio_processing_choice', {
      'mode': _processing.mode.wire,
      'reason': _processing.reason,
    });
  }

  /// Publishes / toggles the microphone with the chosen processing. When the
  /// engine rejects a forced mode, falls back to the engine's automatic
  /// choice once (the call must not lose its microphone over a preference).
  Future<void> _publishMicrophone(
    lk.LocalParticipant local,
    bool enabled,
  ) async {
    final out = await applyProcessingWithFallback(
      enabled ? _processing.mode : NexaAudioProcessingMode.automatic,
      (mode) {
        if (enabled) _requestedCapture = LiveKitAudioSetup.captureFor(mode);
        return local.setMicrophoneEnabled(
          enabled,
          audioCaptureOptions: enabled
              ? LiveKitAudioSetup.captureFor(mode)
              : LiveKitAudioSetup.capture,
        );
      },
      rethrowOther: true,
    );
    if (out.fallbackReason != null) _fallBack(out.fallbackReason!, 'publish');
  }

  void _fallBack(String why, String stage) {
    _diagnostics.record('voice.audio_processing_fallback', {
      'from': _processing.mode.wire,
      'to': NexaAudioProcessingMode.automatic.wire,
      'stage': stage,
      'reason': why,
    });
    _processing = const NexaAudioProcessingDecision(
      NexaAudioProcessingMode.automatic,
      'fallback',
    );
  }

  /// Applies [decision] to the published microphone track as well (the
  /// publish only hands the mode to the capture start; this makes the
  /// engine's resolver see it explicitly) and records the applied state.
  Future<void> _applyProcessingToTrack(
    lk.LocalParticipant local,
    NexaAudioProcessingDecision decision,
  ) async {
    final track = local.audioTrackPublications.firstOrNull?.track;
    var result = 'not_applied';
    if (track != null && decision.mode != NexaAudioProcessingMode.automatic) {
      final out = await applyProcessingWithFallback(decision.mode, (mode) {
        _requestedCapture = LiveKitAudioSetup.captureFor(mode);
        return _processingControl.apply(track, _requestedCapture);
      });
      result = out.result;
      if (out.fallbackReason != null) _fallBack(out.fallbackReason!, 'track');
    }
    Map<String, String> state = const {};
    try {
      state = await _processingControl.read();
    } on Object {
      // experimental API; absent on some platforms
    }
    if (track != null &&
        audioProcessing.mayDisableSoftwareAgc(
          model: _model,
          android: _android,
          mode: decision.mode,
        )) {
      final agc = await disableSoftwareAgcOnPlatformAec(
        decide: (s) => audioProcessing.disablesSoftwareAgc(
          model: _model,
          android: _android,
          mode: decision.mode,
          state: s,
        ),
        state: state,
        apply: () => _processingControl.apply(
          track,
          LiveKitAudioSetup.platformAecCapture,
        ),
        read: _processingControl.read,
      );
      if (agc.result == 'off' || agc.result == 'not_applied') {
        _requestedCapture = LiveKitAudioSetup.platformAecCapture;
      }
      if (agc.result != null) {
        state = agc.state;
        _diagnostics.record('voice.software_agc', {'result': agc.result!});
      }
    }
    _diagnostics.record('voice.audio_processing', {
      'mode': _processing.mode.wire,
      'reason': _processing.reason,
      'track_result': result,
      ...state,
    });
    // The engine accepted the request but applies something else (e.g. it
    // stored the options for the next capture start, or resolved back to
    // the platform path): say so, the A/B comparison depends on it.
    final want = switch (_processing.mode) {
      NexaAudioProcessingMode.software => 'software',
      NexaAudioProcessingMode.platform => 'platform',
      NexaAudioProcessingMode.off => 'disabled',
      NexaAudioProcessingMode.automatic => null,
    };
    final got = state['aec'];
    if (want != null && got != null && got != want) {
      _diagnostics.record('voice.audio_processing_mismatch', {
        'requested': _processing.mode.wire,
        'aec': got,
        'ns': state['ns'],
      });
    }
  }

  /// Development: switch the running call's microphone to [mode] (debug
  /// panel A/B tests). The capture is restarted so the platform effects
  /// are re-applied; the first ~2 s after a switch are not comparable.
  Future<void> switchAudioProcessing(NexaAudioProcessingMode mode) async {
    final local = _room?.localParticipant;
    _processing = NexaAudioProcessingDecision(mode, 'dev_override');
    _diagnostics.record('voice.audio_processing_switch', {'mode': mode.wire});
    if (local == null || !local.isMicrophoneEnabled()) return;
    final track = local.audioTrackPublications.firstOrNull?.track;
    if (track == null) return;
    _requestedCapture = LiveKitAudioSetup.captureFor(mode);
    try {
      await _processingControl.apply(track, LiveKitAudioSetup.captureFor(mode));
      await local.setMicrophoneEnabled(false);
      await local.setMicrophoneEnabled(
        true,
        audioCaptureOptions: LiveKitAudioSetup.captureFor(mode),
      );
    } on Object catch (e) {
      _diagnostics.record('voice.audio_processing_switch_failed', {
        'mode': mode.wire,
        'error': e.runtimeType.toString(),
      });
    }
    await _applyProcessingToTrack(local, _processing);
  }

  Future<void> _beginAudioSession() async {
    try {
      await LiveKitAudioSetup.beginCall();
      _diagnostics.record('voice.audio_session', {'mute_mode': 'inputMixer'});
    } on Object catch (e) {
      // Not fatal: the call works; only re-calls on iOS may be affected.
      _logger.log(NexaLogLevel.warning, 'audio setup failed: $e');
      _diagnostics.record('voice.audio_session', {
        'state': 'setup_failed',
        'error': e.runtimeType.toString(),
      });
    }
  }

  /// Contract §8 step 1: call `resume` until it answers, for ~25 s.
  Future<void> _handshake(int connection) async {
    final deadline = DateTime.now().add(handshakeWindow);
    while (connection == _connection && _room != null && !_disposed) {
      final pipeline = _pipeline;
      if (pipeline == null || pipeline.isConnected) return;
      if (await _resumeOnce(connection)) return;
      if (DateTime.now().isAfter(deadline)) {
        if (!(pipeline.isConnected)) {
          _emit(const RealtimeAgentUnresponsive());
        }
        return;
      }
      await Future<void>.delayed(handshakeInterval);
    }
  }

  /// Gap repair after a missing `seq` or an engine-level reconnect.
  Future<void> _resume() async {
    if (_resuming) return;
    _resuming = true;
    try {
      await _resumeOnce(_connection);
    } finally {
      _resuming = false;
    }
  }

  /// One `resume` exchange (following `has_more`). Returns true on success.
  Future<bool> _resumeOnce(int connection) async {
    final grant = _grant;
    final pipeline = _pipeline;
    final local = _room?.localParticipant;
    if (grant == null || pipeline == null || local == null) return false;
    try {
      var more = true;
      while (more && connection == _connection) {
        final response = await local.performRpc(
          lk.PerformRpcParams(
            destinationIdentity: grant.agentIdentity,
            method: grant.resumeRpc,
            payload: jsonEncode({'last_seq': pipeline.lastApplied}),
            responseTimeoutMs: const Duration(seconds: 8),
          ),
        );
        more = pipeline.onResumeResponse(response);
      }
      return true;
    } on Object catch (e) {
      // RpcError's toString hides the code; the code says why (1500 = the
      // agent has no such method, 1501 = it did not answer in time).
      final why = e is lk.RpcError ? 'RpcError ${e.code} ${e.message}' : '$e';
      _logger.log(NexaLogLevel.debug, 'resume RPC failed: $why');
      return false;
    }
  }

  Future<void> _teardownRoom() async {
    final room = _room;
    _room = null;
    _mediaWeak = false;
    _stopPlayback(report: false);
    final sampler = _sampler;
    _sampler = null;
    await sampler?.stop();
    _connection++;
    await _listener?.dispose();
    _listener = null;
    if (room != null) {
      try {
        await room.disconnect();
      } on Object catch (e) {
        _logger.log(NexaLogLevel.debug, 'room.disconnect: $e');
      }
      await room.dispose();
      // Android: LiveKit opens the microphone for each new track through
      // the engine's "prewarm" path, which only an explicit stop closes
      // when WebRTC itself never started (or already stopped) recording.
      // After leaving the room nothing may record.
      await _captureRelease.release();
    }
  }

  void _checkEpoch(int epoch) {
    if (epoch != _epoch || _disposed) {
      throw const CancelledException('Voice connect cancelled by disconnect.');
    }
  }

  void _emit(RealtimeVoiceEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _onRoomEvent(lk.RoomEvent event) {
    final grant = _grant;
    if (_diagnostics.enabled) _recordRoomEvent(event, grant);
    switch (event) {
      case lk.RoomReconnectingEvent():
        _emit(const RealtimeReconnecting());
      case lk.RoomReconnectedEvent():
        // Engine-level recovery of the same connection: re-handshake so a
        // fresh snapshot and any missed events are applied.
        _pipeline?.beginConnection();
        unawaited(_handshake(++_connection));
      case lk.RoomDisconnectedEvent(:final reason):
        if (_room == null) return; // our own teardown
        _emit(
          RealtimeDisconnected(
            willReconnect: false,
            reason: reason?.name ?? 'unknown',
          ),
        );
      case lk.ParticipantConnectionQualityUpdatedEvent(
        :final participant,
        :final connectionQuality,
      ):
        // Server-measured quality of OUR media. It arrives over signaling,
        // so it still reports when media has stopped (e.g. ICE lost) while
        // the WebSocket is up and the agent cannot tell us.
        if (participant is! lk.LocalParticipant) return;
        final weak = isWeakConnectionQuality(connectionQuality);
        if (weak == _mediaWeak) return;
        _mediaWeak = weak;
        _emit(RealtimeNetworkQuality(weak: weak));
      case lk.ParticipantConnectedEvent(:final participant):
        _onParticipantJoined(participant);
      case lk.ParticipantDisconnectedEvent(:final participant):
        if (participant.identity == grant?.agentIdentity) {
          _emit(RealtimeAgentLeft(participant.identity));
        }
      case lk.TrackSubscribedEvent(:final participant, :final track):
        if (track is lk.AudioTrack &&
            participant.identity == grant?.agentIdentity) {
          _emit(const RealtimeAgentAudioTrack(subscribed: true));
          if (track is lk.RemoteAudioTrack) _startPlayback(track);
        }
      case lk.TrackUnsubscribedEvent(:final participant, :final track):
        if (track is lk.AudioTrack &&
            participant.identity == grant?.agentIdentity) {
          _stopPlayback();
          _emit(const RealtimeAgentAudioTrack(subscribed: false));
        }
      case lk.ActiveSpeakersChangedEvent(:final speakers):
        // Always (not only with diagnostics): the controller uses the
        // agent's level to notice a reply that went silent.
        double level(bool Function(lk.Participant) who) =>
            speakers.where(who).firstOrNull?.audioLevel ?? 0;
        _emit(
          RealtimeAudioLevels(
            local: level((p) => p is lk.LocalParticipant),
            agent: level((p) => p.identity == grant?.agentIdentity),
          ),
        );
      case lk.DataReceivedEvent(:final data, :final topic):
        if (grant == null || topic != grant.eventsTopic) return;
        final String text;
        try {
          text = utf8.decode(data);
        } on FormatException {
          _emit(const RealtimeEventRejected('packet is not utf-8'));
          return;
        }
        _pipeline?.onPacket(text);
      default:
        break;
    }
  }

  /// Media-level facts for QA (identities only for the agent; no tokens).
  void _recordRoomEvent(lk.RoomEvent event, VoiceGrant? grant) {
    bool isAgent(lk.Participant p) => p.identity == grant?.agentIdentity;
    switch (event) {
      case lk.RoomReconnectingEvent():
        _diagnostics.record('voice.room_reconnecting');
      case lk.RoomReconnectedEvent():
        _diagnostics.record('voice.room_reconnected');
      case lk.RoomDisconnectedEvent(:final reason):
        _diagnostics.record('voice.room_disconnected', {
          'reason': reason?.name,
          'own_teardown': _room == null,
        });
      case lk.LocalTrackPublishedEvent(:final publication):
        _diagnostics.record('voice.local_track_published', {
          'kind': publication.kind.name,
          'source': publication.source.name,
        });
      case lk.LocalTrackUnpublishedEvent(:final publication):
        _diagnostics.record('voice.local_track_unpublished', {
          'kind': publication.kind.name,
        });
      case lk.ParticipantConnectedEvent(:final participant):
        _diagnostics.record('voice.participant_joined', {
          'agent': isAgent(participant),
        });
      case lk.ParticipantDisconnectedEvent(:final participant):
        _diagnostics.record('voice.participant_left', {
          'agent': isAgent(participant),
        });
      case lk.TrackSubscribedEvent(:final participant, :final track):
        _diagnostics.record('voice.remote_track_subscribed', {
          'agent': isAgent(participant),
          'kind': track.kind.name,
        });
      case lk.TrackUnsubscribedEvent(:final participant, :final track):
        _diagnostics.record('voice.remote_track_unsubscribed', {
          'agent': isAgent(participant),
          'kind': track.kind.name,
        });
      case lk.TrackSubscriptionExceptionEvent(:final reason):
        _diagnostics.record('voice.remote_track_failed', {
          'reason': reason.name,
        });
      case lk.ActiveSpeakersChangedEvent(:final speakers):
        _diagnostics.record('voice.active_speakers', {
          'agent': speakers.any(isAgent),
          'local': speakers.any((p) => p is lk.LocalParticipant),
        });
      case lk.ParticipantConnectionQualityUpdatedEvent(
        :final participant,
        :final connectionQuality,
      ):
        if (participant is lk.LocalParticipant || isAgent(participant)) {
          _diagnostics.record('voice.connection_quality', {
            'local': participant is lk.LocalParticipant,
            'quality': connectionQuality.name,
          });
        }
      case lk.AudioPlaybackStatusChanged(:final isPlaying):
        _diagnostics.record('voice.audio_playback', {'playing': isPlaying});
      default:
        break;
    }
  }

  /// Client-measured playback of the agent's audio (contract §3 `playback`):
  /// the decoded energy of its track as pulled for playout. A stopped
  /// monitor ignores reads still in flight.
  void _startPlayback(lk.RemoteAudioTrack track) {
    _stopPlayback(report: false);
    _playback = PlaybackEnergyMonitor(
      readEnergy: () async =>
          (await track.getReceiverStats())?.totalAudioEnergy?.toDouble(),
      onChange: (audible) => _emit(RealtimeAgentPlayback(playing: audible)),
    )..start();
  }

  void _stopPlayback({bool report = true}) {
    final monitor = _playback;
    _playback = null;
    monitor?.stop(report: report);
  }

  void _onParticipantJoined(lk.RemoteParticipant participant) {
    if (participant.identity == _grant?.agentIdentity) {
      _emit(RealtimeAgentJoined(participant.identity));
    }
  }

  NexaException _mapConnectError(Object e) {
    final text = e.toString();
    if (e is lk.ConnectException || text.contains('ConnectException')) {
      return NetworkException(
        NexaErrorCode.networkUnreachable,
        'Could not reach the voice server.',
        cause: e,
      );
    }
    if (text.contains('401') || text.toLowerCase().contains('token')) {
      return AuthenticationException('Voice credentials rejected.', cause: e);
    }
    return TransportException('Voice connection failed: $e', cause: e);
  }

  void _check() {
    if (_disposed) {
      throw const NotInitializedException('Voice transport disposed.');
    }
  }
}

/// Whether LiveKit's server-measured [quality] should show "weak network".
bool isWeakConnectionQuality(lk.ConnectionQuality quality) =>
    quality == lk.ConnectionQuality.poor ||
    quality == lk.ConnectionQuality.lost;

/// Applies / reads audio processing on a local microphone track (a seam
/// for tests; the real one is LiveKit's experimental API).
abstract interface class MicrophoneProcessingControl {
  /// Throws `AudioProcessingException` when rejected. LiveKit does not say
  /// whether the native layer applied the options now or stored them for
  /// the next capture start; the state read afterwards does.
  Future<void> apply(lk.LocalAudioTrack track, lk.AudioCaptureOptions options);

  /// The engine's processing as applied (see [readLiveKitAudioProcessing]).
  Future<Map<String, String>> read();
}

final class LiveKitProcessingControl implements MicrophoneProcessingControl {
  @override
  Future<void> apply(
    lk.LocalAudioTrack track,
    lk.AudioCaptureOptions options,
  ) => track.setAudioProcessingOptions(options.processing);

  @override
  Future<Map<String, String>> read() =>
      kIsWeb ? Future.value(const {}) : readLiveKitAudioProcessing();
}

/// Android + platform echo canceller on a listed device ([decide], see
/// `NexaAudioProcessingPolicy.disablesSoftwareAgc`): switches WebRTC's
/// software AGC off on the running microphone and re-reads the engine
/// state. Right after a publish the engine may not report its processing
/// yet (no `aec` / `agc`): the state is re-read up to [retries] times,
/// [retryDelay] apart, before deciding. `result` is null when nothing was
/// needed, else `off` (read back disabled), `not_applied` (the engine still
/// reports the AGC), `undecided` (no read-back) or `failed_<error type>`;
/// the microphone keeps working in every case.
@visibleForTesting
Future<({String? result, Map<String, String> state})>
disableSoftwareAgcOnPlatformAec({
  required bool Function(Map<String, String> state) decide,
  required Map<String, String> state,
  required Future<void> Function() apply,
  required Future<Map<String, String>> Function() read,
  bool keepSoftwareAgc = LiveKitAudioSetup.softwareAgcWithPlatformAec,
  int retries = 3,
  Duration retryDelay = const Duration(seconds: 1),
}) async {
  if (keepSoftwareAgc) return (result: null, state: state);
  var current = state;
  bool known(Map<String, String> s) => s['aec'] != null && s['agc'] != null;
  for (var i = 0; i < retries && !known(current); i++) {
    await Future<void>.delayed(retryDelay);
    try {
      current = await read();
    } on Object {
      // keep the last state
    }
  }
  if (!known(current)) return (result: 'undecided', state: current);
  if (!decide(current)) return (result: null, state: current);
  try {
    await apply();
  } on Object catch (e) {
    return (result: 'failed_${e.runtimeType}', state: current);
  }
  var after = current;
  try {
    after = await read();
  } on Object {
    // read-back unavailable: reported as not confirmed
  }
  return (
    result: after['agc'] == 'disabled' ? 'off' : 'not_applied',
    state: after,
  );
}

/// Result of [applyProcessingWithFallback]: `result` is `accepted`,
/// `fallback_accepted` or `failed_<error type>`; `fallbackReason` is the
/// engine's rejection reason when automatic was used instead.
typedef ProcessingApplyOutcome = ({String result, String? fallbackReason});

/// Applies [mode] with [apply]. When the engine rejects a forced mode
/// (`AudioProcessingException`), applies [NexaAudioProcessingMode.automatic]
/// once instead, so the microphone never fails over a preference. Other
/// errors are rethrown with [rethrowOther], else reported as `failed_…`.
@visibleForTesting
Future<ProcessingApplyOutcome> applyProcessingWithFallback(
  NexaAudioProcessingMode mode,
  Future<void> Function(NexaAudioProcessingMode mode) apply, {
  bool rethrowOther = false,
}) async {
  try {
    await apply(mode);
    return (result: 'accepted', fallbackReason: null);
  } on lk.AudioProcessingException catch (e) {
    if (mode == NexaAudioProcessingMode.automatic) rethrow;
    try {
      await apply(NexaAudioProcessingMode.automatic);
      return (result: 'fallback_accepted', fallbackReason: e.reason.name);
    } on Object catch (e2) {
      if (rethrowOther) rethrow;
      return (
        result: 'failed_${e2.runtimeType}',
        fallbackReason: e.reason.name,
      );
    }
  } on Object catch (e) {
    if (rethrowOther) rethrow;
    return (result: 'failed_${e.runtimeType}', fallbackReason: null);
  }
}
