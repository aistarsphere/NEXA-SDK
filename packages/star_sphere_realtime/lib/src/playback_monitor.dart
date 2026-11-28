import 'dart:async';

/// Whether received audio is audible on the playout path, from a
/// cumulative audio-energy counter (WebRTC `inbound-rtp.totalAudioEnergy`,
/// which grows as decoded audio is pulled for playout).
///
/// Polls [readEnergy] every [interval] and calls [onChange] on each edge
/// (raw: no hysteresis; the consumer decides how long silence must last).
/// A read that fails or returns null is skipped.
final class PlaybackEnergyMonitor {
  PlaybackEnergyMonitor({
    required Future<double?> Function() readEnergy,
    required void Function(bool audible) onChange,
    this.interval = const Duration(milliseconds: 200),
    this.audibleEnergyPerSecond = 1e-4,
  }) : _read = readEnergy,
       _onChange = onChange;

  final Future<double?> Function() _read;
  final void Function(bool audible) _onChange;
  final Duration interval;

  /// Energy increase per second above which audio counts as audible
  /// (silence and DTX comfort noise stay well below; speech is ~1e-3 and
  /// up). Same threshold as the diagnostics sampler.
  final double audibleEnergyPerSecond;

  final Stopwatch _clock = Stopwatch();
  Timer? _timer;
  bool _reading = false;
  double? _lastEnergy;
  int? _lastAtMs;
  bool _audible = false;

  bool get audible => _audible;

  void start() {
    if (_timer != null) return;
    _clock
      ..reset()
      ..start();
    _timer = Timer.periodic(interval, (_) => unawaited(sample()));
  }

  /// Stops polling; reports `false` first when audio was audible and
  /// [report] is true.
  void stop({bool report = true}) {
    _timer?.cancel();
    _timer = null;
    if (_audible) {
      _audible = false;
      if (report) _onChange(false);
    }
    _lastEnergy = null;
    _lastAtMs = null;
  }

  /// One poll (public for tests).
  Future<void> sample() async {
    if (_reading) return;
    _reading = true;
    try {
      final double? energy;
      try {
        energy = await _read();
      } on Object {
        return;
      }
      if (energy == null || _timer == null) return;
      final now = _clock.elapsedMilliseconds;
      final last = _lastEnergy;
      final lastAt = _lastAtMs;
      _lastEnergy = energy;
      _lastAtMs = now;
      if (last == null || lastAt == null || now <= lastAt) return;
      final perSecond = (energy - last) * 1000 / (now - lastAt);
      final audible = perSecond > audibleEnergyPerSecond;
      if (audible == _audible) return;
      _audible = audible;
      _onChange(audible);
    } finally {
      _reading = false;
    }
  }
}
