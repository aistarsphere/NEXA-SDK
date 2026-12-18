// Client-measured playback (voice-stability contract §3): edges from the
// received track's cumulative decoded energy.
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_realtime/src/playback_monitor.dart';

void main() {
  test('edges only: audible when energy grows, silent when it stops; '
      'failed or missing reads are skipped', () async {
    var energy = 0.0;
    Object? fail;
    final edges = <bool>[];
    final m = PlaybackEnergyMonitor(
      readEnergy: () async {
        if (fail case final Object e) throw e;
        return energy;
      },
      onChange: edges.add,
      interval: const Duration(hours: 1), // driven by sample() here
    )..start();

    Future<void> tick(double add) async {
      await Future<void>.delayed(const Duration(milliseconds: 20));
      energy += add;
      await m.sample();
    }

    await tick(0); // first reading: baseline only
    await tick(0); // silence
    expect(edges, isEmpty);
    await tick(0.01); // speech
    await tick(0.01);
    expect(edges, [true]);
    fail = StateError('stats');
    await tick(0);
    expect(edges, [true], reason: 'a failed read changes nothing');
    fail = null;
    await tick(0); // silence again
    expect(edges, [true, false]);

    await tick(0.01);
    expect(edges, [true, false, true]);
    m.stop();
    expect(edges, [true, false, true, false], reason: 'stop reports silence');
    await m.sample();
    expect(edges, hasLength(4), reason: 'a stopped monitor stays quiet');
  });

  test('stop(report: false) is silent (teardown)', () async {
    var energy = 0.0;
    final edges = <bool>[];
    final m = PlaybackEnergyMonitor(
      readEnergy: () async => energy,
      onChange: edges.add,
      interval: const Duration(hours: 1),
    )..start();
    await m.sample();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    energy = 1;
    await m.sample();
    expect(edges, [true]);
    m.stop(report: false);
    expect(edges, [true]);
  });
}
