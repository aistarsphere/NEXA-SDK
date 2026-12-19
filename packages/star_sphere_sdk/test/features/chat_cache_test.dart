// An opened chat shows the messages last loaded on this device at once;
// the server's fresh page merges into them. The cache is per account,
// bounded, and gone after sign-out.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

StarSphereMessage msg(String id, String role, String text, int s) =>
    StarSphereMessage(
      id: id,
      role: role,
      text: text,
      seq: s,
      createdAt: DateTime.utc(2026, 12, 19, 10, 0, s),
      parts: const [
        {'type': 'text', 'text': 'x'},
      ],
    );

void main() {
  late Directory tmp;
  setUp(() => tmp = Directory.systemTemp.createTempSync('chat_cache'));
  tearDown(() => tmp.deleteSync(recursive: true));

  test('pages survive a restart through the account file', () async {
    final a = StarSphereChatCache.forAccount(tmp, 'user-1');
    await a.load();
    a.put(
      'conv_1',
      StarSphereMessagePage([
        msg('m1', 'user', 'هلا', 1),
        msg('m2', 'assistant', 'هلا بيك', 2),
      ]),
    );
    await a.flush();
    final b = StarSphereChatCache.forAccount(tmp, 'user-1');
    await b.load();
    expect(b.get('conv_1')!.items.map((m) => m.text), ['هلا', 'هلا بيك']);
    expect(b.get('conv_1')!.items.first.parts, isNotEmpty);
    expect(b.lastMessage('conv_1'), (
      fromUser: false,
      text: 'هلا بيك',
      at: DateTime.utc(2026, 12, 19, 10, 0, 2),
    ));
    // Another account never reads it.
    final other = StarSphereChatCache.forAccount(tmp, 'user-2');
    await other.load();
    expect(other.get('conv_1'), isNull);
  });

  test('bounded: newest messages and newest conversations', () async {
    final c = StarSphereChatCache.memory();
    c.put(
      'conv_big',
      StarSphereMessagePage([
        for (var i = 0; i < 150; i++) msg('m$i', 'user', 't$i', i + 1),
      ]),
    );
    final page = c.get('conv_big')!;
    expect(page.items, hasLength(StarSphereChatCache.maxMessages));
    expect(page.items.last.text, 't149');
    expect(page.nextBefore, page.items.first.seq);
    for (var i = 0; i < 40; i++) {
      c.put('conv_$i', StarSphereMessagePage([msg('x', 'user', 'a', 1)]));
    }
    expect(c.get('conv_big'), isNull);
    expect(c.get('conv_39'), isNotNull);
  });

  test('clear forgets everything and deletes the file', () async {
    final c = StarSphereChatCache.forAccount(tmp, 'user-1');
    c.put('conv_1', StarSphereMessagePage([msg('m1', 'user', 'a', 1)]));
    await c.flush();
    expect(tmp.listSync(), isNotEmpty);
    await c.clear();
    expect(c.get('conv_1'), isNull);
    expect(tmp.listSync(), isEmpty);
  });
}
