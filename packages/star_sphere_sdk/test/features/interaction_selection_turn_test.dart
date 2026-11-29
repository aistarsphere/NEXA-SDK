// interaction/v1 §2.3: a cards selection becomes the user's next turn. The
// card shows the choice, so the turn is never drawn as a chat bubble —
// neither live (no text on the wire) nor from history (internal ids).
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void main() {
  StarSphereMessage stored(String role, String text) =>
      StarSphereMessage(id: 'msg_1', role: role, text: text);

  test('a stored selection turn is not a history row', () {
    expect(
      StarSphereClient.historyRow(
        stored(
          'user',
          '[interaction] اختار المستخدم «X» (اختيار). '
              'interaction itx_1, item a, action choose.',
        ),
      ),
      isNull,
    );
  });

  test('ordinary and empty messages keep their behaviour', () {
    expect(StarSphereClient.historyRow(stored('user', 'hello'))?.text, 'hello');
    expect(
      StarSphereClient.historyRow(stored('assistant', '[interaction] x')),
      isNotNull,
    );
    expect(StarSphereClient.historyRow(stored('user', '')), isNull);
  });
}
