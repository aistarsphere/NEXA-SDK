// AUTH-11: the "voice failed" log command names the error code or type,
// never the exception text (it can hold server-supplied text).
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

void main() {
  const text = 'SERVER-SUPPLIED-TEXT-4471';

  String logged(Object error) => const VoiceSessionMachine()
      .transition(VoiceState.listening, VoiceFailed(error))
      .commands
      .whereType<LogVoiceEvent>()
      .single
      .message;

  test('a NexaException is logged by its code', () {
    final message = logged(
      const ServerException(statusCode: 500, message: text),
    );
    expect(message, 'voice failed: server');
  });

  test('any other error is logged by its type', () {
    final message = logged(StateError(text));
    expect(message, 'voice failed: StateError');
    expect(message, isNot(contains(text)));
  });
}
