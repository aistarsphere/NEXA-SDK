import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/dev/qa/qa_analysis.dart';

/// Shapes seen in the first real iPhone record (LiveKit reports track kinds
/// as `AUDIO`; barge-in is the `bargeIn` phase; ICE closes on teardown).
void main() {
  QaLine l(int t, String ev, [Map<String, Object?> d = const {}]) =>
      QaLine(t, '', ev, d);

  test('real-device voice shapes are read correctly', () {
    final a = QaAnalysis.of([
      l(0, 'qa.record_started', {'type': 'voice'}),
      l(1, 'voice.start'),
      l(10, 'voice.ice', {'pc': 'sub', 'state': 'Connected'}),
      l(20, 'voice.local_track_published', {'kind': 'AUDIO'}),
      l(30, 'voice.remote_track_subscribed', {'agent': true, 'kind': 'AUDIO'}),
      l(40, 'voice.phase', {'from': 'aiSpeaking', 'to': 'bargeIn'}),
      l(50, 'voice.agent_event', {'type': 'interrupted', 'turn_id': 't1'}),
      l(60, 'voice.ended', {'reason': 'user'}),
      l(70, 'voice.ice', {'pc': 'sub', 'state': 'Disconnected'}),
      l(80, 'voice.teardown_done'),
    ]);
    expect(a.metrics['mic_published'], isTrue);
    expect(a.metrics['agent_audio_subscribed'], isTrue);
    expect(a.metrics['barge_in_attempts'], 1);
    expect(a.metrics['interruptions_confirmed'], 1);
    expect(a.warnings.where((w) => w.contains('ICE')), isEmpty);
    expect(a.errors.where((e) => e.contains('track')), isEmpty);
  });

  test('CER uses the tester phrase as reference', () {
    expect(characterErrorRate('مرحبا كيف حالك', 'مرحبا كيف حالك'), 0);
    expect(characterErrorRate('مرحبا', 'مرحبأ'), 0); // alef variants
    expect(characterErrorRate('abcd', 'abxd'), 0.25);
  });

  group('barge-in evidence (E-04)', () {
    QaAnalysis record(List<QaLine> body) => QaAnalysis.of([
      l(0, 'qa.record_started', {'type': 'voice'}),
      ...body,
    ]);

    test('a confirmed interruption carries the agent ids and timings', () {
      final a = record([
        l(100, 'voice.agent_event', {
          'type': 'assistant_audio_started',
          'turn_id': 't1',
        }),
        l(900, 'voice.phase', {'from': 'aiSpeaking', 'to': 'bargeIn'}),
        l(1250, 'voice.agent_event', {
          'type': 'interrupted',
          'turn_id': 't1',
          'cancel_id': 'c1',
          'by_turn_id': 't2',
          'audio_started': true,
        }),
      ]);
      expect(a.bargeIns, hasLength(1));
      final b = a.bargeIns.single;
      expect(b['confirmed'], isTrue);
      expect(b['cancel_id'], 'c1');
      expect(b['by_turn_id'], 't2');
      expect(b['audio_started'], isTrue);
      expect(
        b['into_reply_ms'],
        800,
        reason: 'user speech at 900, reply at 100',
      );
      expect(b['confirm_delay_ms'], 350);
      expect(a.metrics['barge_ins_confirmed'], 1);
      expect(a.metrics['barge_ins_unconfirmed'], 0);
    });

    test('an attempt the agent never confirmed is reported as such', () {
      final a = record([
        l(100, 'voice.agent_event', {
          'type': 'assistant_audio_started',
          'turn_id': 't1',
        }),
        l(900, 'voice.phase', {'from': 'aiSpeaking', 'to': 'bargeIn'}),
        l(1250, 'voice.agent_event', {
          'type': 'interrupted',
          'cancel_id': 'c1',
          'by_turn_id': 't2',
          'audio_started': true,
        }),
        l(5000, 'voice.phase', {'from': 'aiSpeaking', 'to': 'bargeIn'}),
        l(6000, 'voice.phase', {'from': 'bargeIn', 'to': 'listening'}),
      ]);
      expect(a.bargeIns, hasLength(2));
      expect(a.bargeIns.last['confirmed'], isFalse);
      expect(a.bargeIns.last['cancel_id'], isNull);
      expect(a.metrics['barge_ins_unconfirmed'], 1);
      expect(
        a.hypotheses.any((h) => h.contains('without an `interrupted`')),
        isTrue,
        reason: 'looks like speech the agent decided was not an interruption',
      );
    });

    test('says plainly what the record cannot show', () {
      final a = record([
        l(900, 'voice.phase', {'from': 'aiSpeaking', 'to': 'bargeIn'}),
      ]);
      expect(a.missing.any((m) => m.contains('microphone level')), isTrue);
    });

    test('a call without interruptions reports none', () {
      final a = record([l(10, 'voice.start')]);
      expect(a.bargeIns, isEmpty);
      expect(a.metrics['barge_ins_confirmed'], 0);
    });
  });

  group('echo metrics', () {
    QaAnalysis record(List<QaLine> body) => QaAnalysis.of([
      l(0, 'qa.record_started', {'type': 'voice'}),
      l(1, 'voice.start'),
      ...body,
    ]);
    Map<String, Object?> stats(double? mic, double? agent, [double? erle]) => {
      'mic_dbfs': mic,
      'agent_dbfs': agent,
      'erle': ?erle,
    };

    test('separates configurations, skips settling, counts '
        'self-interruptions', () {
      final a = record([
        l(10, 'voice.audio_state', {'apm_aec': 'platform', 'cap_vol': '5'}),
        l(20, 'voice.microphone', {'enabled': true}),
        l(1000, 'voice.audio_stats', stats(-20, -25)), // settling: skipped
        l(3000, 'voice.audio_stats', stats(-60, -25)),
        l(4000, 'voice.audio_stats', stats(-50, -25)),
        l(5000, 'voice.audio_stats', stats(-70, -90)), // agent silent
        l(5500, 'voice.active_speakers', {'agent': true, 'local': true}),
        l(5600, 'voice.agent_event', {'type': 'user_speech_started'}),
        l(5700, 'voice.agent_event', {'type': 'interrupted'}),
        l(6000, 'voice.active_speakers', {'agent': false, 'local': false}),
        l(7000, 'voice.audio_processing_switch', {'mode': 'software'}),
        l(7100, 'voice.audio_processing', {
          'mode': 'software',
          'aec': 'software',
        }),
        l(8000, 'voice.audio_stats', stats(-30, -25)), // settling: skipped
        l(10000, 'voice.audio_stats', stats(-75, -25, 30)),
        l(11000, 'voice.audio_stats', stats(-72, -95)),
        // The user speaks while the agent is silent: not counted.
        l(12000, 'voice.agent_event', {'type': 'user_speech_started'}),
      ]);
      final segs = a.metrics['echo_segments']! as Map<String, Object?>;
      final hw = segs['automatic/aec=platform/vol=5']! as Map<String, Object?>;
      expect(hw['agent_n'], 2);
      expect(hw['mic_db_p50'], -60.0);
      expect(hw['coupling_db_p50'], -35.0);
      expect(hw['floor_db_p50'], -70.0);
      expect(hw['above_floor_db'], 10.0);
      expect(hw['erle_db_p50'], 'unavailable');
      expect(hw['speech_starts_during_agent'], 1);
      expect(hw['interrupted_during_agent'], 1);
      expect(hw['local_active_during_agent'], 1);
      final sw = segs['software/aec=software/vol=5']! as Map<String, Object?>;
      expect(sw['agent_n'], 1);
      expect(sw['mic_db_p50'], -75.0);
      expect(sw['erle_db_p50'], 30.0);
      expect(sw['speech_starts_during_agent'], 0);
      expect(a.metrics['speech_starts_during_agent'], 1);
      expect(a.metrics['interrupted_during_agent'], 1);
    });

    test('a muted microphone is not measured', () {
      final a = record([
        l(10, 'voice.microphone', {'enabled': false}),
        l(5000, 'voice.audio_stats', stats(-120, -25)),
      ]);
      final segs = a.metrics['echo_segments']! as Map<String, Object?>;
      expect(segs, isEmpty);
    });

    test('old records say the metric is missing instead of zero', () {
      final a = record([
        l(5000, 'voice.audio_stats', {'mic_level': 0.01}),
      ]);
      expect(a.missing.any((m) => m.contains('mic_dbfs')), isTrue);
      expect(a.metrics['echo_segments'], isEmpty);
    });
  });
}
