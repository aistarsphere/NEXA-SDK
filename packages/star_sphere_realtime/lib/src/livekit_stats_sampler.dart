// Diagnostics only: the peer connections are LiveKit internals.
// ignore_for_file: invalid_use_of_internal_member
import 'dart:async';

import 'package:livekit_client/livekit_client.dart' as lk;
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/src/audio_processing.dart';
import 'package:star_sphere_realtime/src/ice_report.dart';

/// Development diagnostics for one LiveKit room: samples WebRTC stats of
/// the publisher and subscriber peer connections every [interval] and
/// records them on [NexaDiagnostics] (`voice.ice`, `voice.audio_stats`,
/// `voice.inbound_audio`).
///
/// Per peer connection (`pub` = microphone path, `sub` = agent audio):
/// * `voice.pc_state` on every change of connection / ICE / gathering /
///   signaling state (polled every [statePollInterval]) and of DTLS;
/// * `voice.ice_candidates` when the gathered candidates change;
/// * `voice.ice_pairs` when a pair changes state, and every 5 s while the
///   connection is not connected (counters: checks sent / answered), with a
///   `diagnosis` such as `no_remote_candidates` or `no_stun_responses`;
/// * `voice.pc_stuck` once when a connection stays unconnected for
///   [stuckAfter] after it started checking.
///
/// Addresses: server (remote) candidates carry `address:port`. The phone's
/// host addresses are never recorded. Its public address (srflx) is recorded
/// only when the sink implements [NexaNetworkAddressDiagnostics] and allows
/// it (the example app: debug builds only).
///
/// Echo measurement (numbers only, no audio): every `voice.audio_stats`
/// carries `mic_dbfs` (mean power of the microphone audio the engine sends,
/// after its echo canceller / noise suppressor, over the interval) and
/// `agent_dbfs` (mean power of the agent audio received and decoded over
/// the same interval: the echo reference before the device volume). Null
/// when the stats do not say (never 0). `erl` / `erle` are WebRTC's echo
/// return loss / enhancement in dB, present only while the software echo
/// canceller runs.
///
/// `voice.inbound_audio` marks the sample in which received audio energy
/// went from silent to audible (or back): it is the client-measured start
/// of audible assistant output, with [interval] resolution.
final class LiveKitStatsSampler {
  LiveKitStatsSampler(
    this._room,
    this._diagnostics, {
    this.interval = const Duration(seconds: 1),
    this.statePollInterval = const Duration(milliseconds: 250),
    this.stuckAfter = const Duration(seconds: 5),
  });

  final lk.Room _room;
  final NexaDiagnostics _diagnostics;
  final Duration interval;
  final Duration statePollInterval;
  final Duration stuckAfter;

  bool get _addresses => switch (_diagnostics as Object) {
    NexaNetworkAddressDiagnostics(:final recordNetworkAddresses) =>
      recordNetworkAddresses,
    _ => false,
  };

  Timer? _stateTimer;
  final Map<String, String> _pcState = {};
  final Map<String, String?> _dtls = {};
  final Map<String, String> _candidateKey = {};
  final Map<String, String> _pairKey = {};
  final Map<String, int> _unconnectedSamples = {};
  final Map<String, int> _checkingSinceMs = {};
  final Set<String> _stuckReported = {};

  /// Received-energy increase per second above which audio counts as
  /// audible (silence and DTX stay well below; speech is ~1e-3 and up).
  static const audibleEnergyPerSecond = 1e-4;

  Timer? _timer;
  bool _sampling = false;
  final Map<String, String?> _ice = {};
  String? _pair;
  double? _lastEnergy;
  int? _lastEnergyAtMs;
  bool _audible = false;
  final _micEnergy = _EnergyCounter();
  final _agentEnergy = _EnergyCounter();
  final Stopwatch _clock = Stopwatch();

  void start() {
    if (!_diagnostics.enabled || _timer != null) return;
    _clock.start();
    _timer = Timer.periodic(interval, (_) => unawaited(_sample()));
    _stateTimer = Timer.periodic(statePollInterval, (_) => _pollStates());
  }

  Future<void> stop() async {
    _timer?.cancel();
    _timer = null;
    _stateTimer?.cancel();
    _stateTimer = null;
    if (_diagnostics.enabled) await _sample(); // final counters
  }

  static String? _name(Object? e, String prefix) =>
      e?.toString().split('.').last.replaceFirst(prefix, '');

  /// Connection / ICE / gathering / signaling state of both connections,
  /// recorded on change (the 1 s stats poll is too coarse for transitions).
  void _pollStates() {
    final engine = _room.engine;
    for (final (name, t) in [
      ('pub', engine.publisher),
      ('sub', engine.subscriber),
    ]) {
      if (t == null) continue;
      final pc = t.pc;
      final ice = _name(pc.iceConnectionState, 'RTCIceConnectionState');
      final data = <String, Object?>{
        'pc': name,
        'connection': _name(pc.connectionState, 'RTCPeerConnectionState'),
        'ice': ice,
        'gathering': _name(pc.iceGatheringState, 'RTCIceGatheringState'),
        'signaling': _name(pc.signalingState, 'RTCSignalingState'),
      };
      final key = data.values.join('|');
      if (_pcState[name] != key) {
        _pcState[name] = key;
        _diagnostics.record('voice.pc_state', data);
      }
      if (_ice[name] != ice) {
        _ice[name] = ice;
        _diagnostics.record('voice.ice', {'pc': name, 'state': ice});
      }
      final connected = data['connection'] == 'Connected';
      if (connected || ice == 'New' || ice == null) {
        _checkingSinceMs.remove(name);
        if (connected) _stuckReported.remove(name);
      } else {
        _checkingSinceMs.putIfAbsent(name, () => _clock.elapsedMilliseconds);
      }
    }
  }

  Future<void> _sample() async {
    if (_sampling) return;
    _sampling = true;
    try {
      final engine = _room.engine;
      final out = <String, Object?>{};
      for (final (name, t) in [
        ('pub', engine.publisher),
        ('sub', engine.subscriber),
      ]) {
        if (t == null) continue;
        final List<_Report> reports;
        try {
          final raw = await t.pc.getStats().timeout(const Duration(seconds: 2));
          reports = [
            for (final r in raw) (id: r.id, type: r.type, values: r.values),
          ];
        } on Object {
          out['${name}_stats'] = 'timeout';
          continue;
        }
        _read(name, reports, out);
        _readIce(name, t.pc.connectionState, reports);
      }
      _diagnostics.record('voice.audio_stats', out);
    } on Object catch (e) {
      _diagnostics.record('voice.audio_stats', {
        'error': e.runtimeType.toString(),
      });
    } finally {
      _sampling = false;
    }
  }

  void _read(String pc, List<_Report> reports, Map<String, Object?> out) {
    final byId = {for (final r in reports) r.id: r.values};
    for (final r in reports) {
      final v = r.values;
      switch (r.type) {
        case 'transport':
          final pair = byId[v['selectedCandidatePairId']];
          if (pair != null) _recordPair(pc, pair, byId);
          out['${pc}_rx_bytes'] = v['bytesReceived'];
          out['${pc}_tx_bytes'] = v['bytesSent'];
          out['${pc}_tx_packets'] = v['packetsSent'];
          out['${pc}_rx_packets'] = v['packetsReceived'];
          final dtls = v['dtlsState']?.toString();
          if (_dtls[pc] != dtls) {
            _dtls[pc] = dtls;
            _diagnostics.record('voice.pc_state', {'pc': pc, 'dtls': dtls});
          }
        case 'inbound-rtp' when v['kind'] == 'audio':
          out['in_packets'] = v['packetsReceived'];
          out['in_lost'] = v['packetsLost'];
          out['in_jitter'] = v['jitter'];
          out['in_concealed'] = v['concealedSamples'];
          out['in_bytes'] = v['bytesReceived'];
          final energy = _num(v['totalAudioEnergy']);
          out['in_energy'] = energy;
          if (energy != null) _trackAudible(energy);
          out['agent_dbfs'] = _round(
            _agentEnergy.next(energy, _num(v['totalSamplesDuration'])),
          );
        case 'outbound-rtp' when v['kind'] == 'audio':
          out['out_packets'] = v['packetsSent'];
          out['out_bytes'] = v['bytesSent'];
        case 'media-source' when v['kind'] == 'audio':
          out['mic_level'] = v['audioLevel'];
          out['mic_dbfs'] = _round(
            _micEnergy.next(
              _num(v['totalAudioEnergy']),
              _num(v['totalSamplesDuration']),
            ),
          );
          final erl = _num(v['echoReturnLoss']);
          final erle = _num(v['echoReturnLossEnhancement']);
          if (erl != null) out['erl'] = _round(erl);
          if (erle != null) out['erle'] = _round(erle);
      }
    }
  }

  /// Candidates and pairs of one connection; a diagnosis while it is not
  /// connected.
  void _readIce(String pc, Object? connection, List<_Report> reports) {
    final report = IceReport.from(reports, recordAddresses: _addresses);
    if (_candidateKey[pc] != report.candidateKey) {
      _candidateKey[pc] = report.candidateKey;
      _diagnostics.record('voice.ice_candidates', report.candidatesRecord(pc));
    }
    final connected =
        _name(connection, 'RTCPeerConnectionState') == 'Connected';
    final unconnected = connected ? 0 : (_unconnectedSamples[pc] ?? 0) + 1;
    _unconnectedSamples[pc] = unconnected;
    if (_pairKey[pc] != report.pairKey ||
        (unconnected > 0 && unconnected % 5 == 0)) {
      _pairKey[pc] = report.pairKey;
      _diagnostics.record('voice.ice_pairs', report.pairsRecord(pc));
    }
    final since = _checkingSinceMs[pc];
    if (!connected &&
        since != null &&
        !_stuckReported.contains(pc) &&
        _clock.elapsedMilliseconds - since >= stuckAfter.inMilliseconds) {
      _stuckReported.add(pc);
      _diagnostics.record('voice.pc_stuck', {
        'after_ms': _clock.elapsedMilliseconds - since,
        ...report.pairsRecord(pc),
      });
    }
  }

  void _recordPair(
    String pc,
    Map<dynamic, dynamic> pair,
    Map<String, Map<dynamic, dynamic>> byId,
  ) {
    final local = byId[pair['localCandidateId']] ?? const {};
    final remote = byId[pair['remoteCandidateId']] ?? const {};
    final data = <String, Object?>{
      'pc': pc,
      'local_type': local['candidateType'],
      'local_protocol': local['protocol'],
      'local_relay_protocol': local['relayProtocol'],
      'local_network': local['networkType'],
      'local_cgnat': _isCgnat(local['address'] ?? local['ip']),
      'remote_type': remote['candidateType'],
      'remote_protocol': remote['protocol'],
      'remote_cgnat': _isCgnat(remote['address'] ?? remote['ip']),
    };
    final key = data.values.join('|');
    final rtt = _num(pair['currentRoundTripTime']);
    if (key != _pair) {
      _pair = key;
      _diagnostics.record('voice.ice_pair', {
        ...data,
        if (rtt != null) 'rtt_ms': (rtt * 1000).round(),
      });
    }
  }

  void _trackAudible(double energy) {
    final now = _clock.elapsedMilliseconds;
    final last = _lastEnergy;
    final lastAt = _lastEnergyAtMs;
    _lastEnergy = energy;
    _lastEnergyAtMs = now;
    if (last == null || lastAt == null || now <= lastAt) return;
    final perSecond = (energy - last) * 1000 / (now - lastAt);
    final audible = perSecond > audibleEnergyPerSecond;
    if (audible == _audible) return;
    _audible = audible;
    _diagnostics.record('voice.inbound_audio', {
      'audible': audible,
      'energy_per_s': perSecond,
      'resolution_ms': interval.inMilliseconds,
    });
  }

  static double? _num(Object? v) => v is num ? v.toDouble() : null;

  static double? _round(double? v) =>
      v == null || !v.isFinite ? null : (v * 10).roundToDouble() / 10;

  /// 100.64.0.0/10 (RFC 6598), used by NetBird/Tailscale overlays.
  static bool? _isCgnat(Object? address) {
    if (address is! String) return null;
    final parts = address.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    return a == 100 && b != null && b >= 64 && b <= 127;
  }
}

typedef _Report = StatsReport;

/// Interval power from cumulative WebRTC energy counters.
final class _EnergyCounter {
  double? _energy;
  double? _duration;

  double? next(double? energy, double? duration) {
    final db = energyDeltaDbfs(
      energyBefore: _energy,
      energy: energy,
      durationBefore: _duration,
      duration: duration,
    );
    _energy = energy;
    _duration = duration;
    return db;
  }
}
