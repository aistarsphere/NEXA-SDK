import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

void main() {
  testWidgets('the agent heard speaks, whatever the phase says', (t) async {
    {
      final level = ValueNotifier<double>(0);
      final mood = AgentBuddyMood(level: level);
      var notified = 0;
      mood.addListener(() => notified++);
      mood.update(VoiceState.listening, inCall: true);
      expect(mood.value, AgentBuddyState.greet);

      // The greeting plays before the server's "speaking" phase.
      level.value = 0.4;
      expect(mood.value, AgentBuddyState.speak);
      expect(notified, 1);

      // A word gap is held; silence then listens (no return to greet).
      level.value = 0;
      await t.pump(const Duration(milliseconds: 200));
      expect(mood.value, AgentBuddyState.speak);
      await t.pump(const Duration(milliseconds: 300));
      expect(mood.value, AgentBuddyState.listen);

      // A reply still playing after the phase moved on keeps speaking.
      mood.update(VoiceState.thinking, inCall: true);
      level.value = 0.3;
      expect(mood.value, AgentBuddyState.speak);

      // The user interrupts: listen at once, even with audio still heard.
      mood.update(VoiceState.userSpeaking, inCall: true);
      expect(mood.value, AgentBuddyState.listen);

      mood.dispose();
      level.dispose();
    }
  });

  testWidgets('greets 2 s at the start of a call, then follows the phase', (
    t,
  ) async {
    {
      final mood = AgentBuddyMood();
      mood.update(VoiceState.connecting, inCall: false);
      expect(mood.value, AgentBuddyState.think);
      mood.update(VoiceState.listening, inCall: true);
      expect(mood.value, AgentBuddyState.greet);
      await t.pump(const Duration(seconds: 2));
      expect(mood.value, AgentBuddyState.listen);
      mood.update(VoiceState.thinking, inCall: true);
      expect(mood.value, AgentBuddyState.think);
      mood.dispose();
    }
  });

  test('no greeting when asked not to (the call pill)', () {
    final mood = AgentBuddyMood(greet: false)
      ..update(VoiceState.listening, inCall: true);
    expect(mood.value, AgentBuddyState.listen);
    mood.dispose();
  });
}
