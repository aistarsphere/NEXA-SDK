// A `session_ended` whose reason this SDK does not know (seen live:
// `voice_ended` on a call's tool session) still ends the session instead of
// being dropped as an unsupported event.
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

Map<String, Object?> _ended(String reason) => {
  'type': 'session_ended',
  'event_id': 'evt_1',
  'session_id': 'ses_1',
  'sequence': 2,
  'occurred_at': '2026-11-30T14:50:15Z',
  'reason': reason,
};

void main() {
  test('known reasons keep their meaning', () {
    final e = ConversationEvent.tryParse(_ended('user_ended'));
    expect(e, isA<SessionEndedEvent>());
    expect((e! as SessionEndedEvent).reason, SessionEndReason.userEnded);
  });

  test('an unknown reason (voice_ended) ends the session as server-ended', () {
    final e = ConversationEvent.tryParse(_ended('voice_ended'));
    expect(e, isA<SessionEndedEvent>());
    expect((e! as SessionEndedEvent).reason, SessionEndReason.serverEnded);
  });
}
