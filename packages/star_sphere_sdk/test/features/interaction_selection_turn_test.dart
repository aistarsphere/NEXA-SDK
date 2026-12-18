// interaction/v1 §2.3: a cards selection becomes the user's next turn. The
// card shows the choice, so the turn is never drawn as a chat bubble —
// neither live (no text on the wire) nor from history (internal ids).
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Messages implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    jsonEncode({
      'items': [
        {'id': 'm1', 'role': 'user', 'text': 'burgers please'},
        {'id': 'm2', 'role': 'assistant', 'text': 'Here are two.'},
        {
          'id': 'm3',
          'role': 'user',
          'text':
              '[interaction] The user chose "A" (Choose). interaction itx_1.',
        },
        {'id': 'm4', 'role': 'assistant', 'text': 'Good choice.'},
      ],
      'next_before': null,
    }),
    200,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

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

  test('the history screen does not read back a selection turn', () async {
    final dio = Dio()..httpClientAdapter = _Messages();
    final messages = await StarSphereConversationsApi(
      StarSphereSdkClient(dio),
    ).open('conv_1');
    expect(messages.map((m) => m.text), [
      'burgers please',
      'Here are two.',
      'Good choice.',
    ]);
  });
}
