// Streaming cost per assistant delta (reducer + the equality check a Bloc
// runs before emitting). Prints measured numbers; the assertions are loose
// regression guards, not targets. Run:
//   dart test test/perf/streaming_benchmark_test.dart -r expanded
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

import '../helpers.dart';

({double usPerDelta, int emits}) _run({
  required int history,
  required int deltas,
}) {
  const reducer = ConversationReducer();
  var s = applyAll([started(1)]);
  var seq = 2;
  for (var i = 0; i < history; i++) {
    final id = 'h$i';
    s = reducer.reduce(s, assistantStarted(seq++, id));
    s = reducer.reduce(s, delta(seq++, id, 0, 'earlier message $i ' * 8));
    s = reducer.reduce(s, completed(seq++, id));
  }
  s = reducer.reduce(s, assistantStarted(seq++, 'live'));
  final events = [
    for (var i = 0; i < deltas; i++) delta(seq++, 'live', i, 'tok$i '),
  ];
  var emits = 0;
  final watch = Stopwatch()..start();
  for (final e in events) {
    final next = reducer.reduce(s, e);
    if (next != s) emits++; // what Bloc.emit does before notifying
    s = next;
  }
  watch.stop();
  return (usPerDelta: watch.elapsedMicroseconds / deltas, emits: emits);
}

void main() {
  test('per-delta cost: reducer + state equality', () {
    _run(history: 50, deltas: 500); // warm-up (JIT)
    for (final (history, deltas) in [(0, 2000), (100, 2000), (400, 2000)]) {
      final r = _run(history: history, deltas: deltas);
      // ignore: avoid_print
      print(
        'history=$history deltas=$deltas: '
        '${r.usPerDelta.toStringAsFixed(1)} us/delta, emits=${r.emits}',
      );
      expect(r.emits, deltas, reason: 'one state per delta');
      expect(r.usPerDelta, lessThan(5000));
    }
  });
}
