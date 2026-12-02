// interaction/v1 Draft 9 on the wire (handoff "Answers" table): the exact
// answer bodies, the `invoked` member of the response, and the refusals
// 409 `not_invokable` / `voice_session`, 429 `rate_limited`, 422
// `invalid_values`.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Gateway implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  (int, Object?, Map<String, List<String>>) Function(RequestOptions o) handler =
      (_) => (200, const <String, Object?>{}, const {});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, json, headers) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
        ...headers,
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _view(String kind, List<String> answerable) => {
  'interaction_id': 'itx_A0000001',
  'tool_call_id': 'tc_1',
  'revision': 2,
  'kind': kind,
  'state': 'presented',
  'payload_version': null,
  'answerable': answerable,
};

void main() {
  late _Gateway gw;
  late StarSphereSdkClient client;
  final cards = InteractionView.tryParse(
    _view('cards', ['select', 'invoke', 'more']),
  )!;
  final detail = InteractionView.tryParse(
    _view('detail', ['select', 'invoke']),
  )!;
  final form = InteractionView.tryParse(_view('form', ['submit', 'cancel']))!;

  setUp(() {
    gw = _Gateway();
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.example'))
      ..httpClientAdapter = gw;
    client = StarSphereSdkClient(dio);
  });

  Future<InteractionView> send(InteractionAnswer a) =>
      client.answerInteraction('ses_1', 'itx_A0000001', a);

  test('every Draft 9 answer body, exactly', () async {
    gw.handler = (_) => (200, _view('cards', []), const {});
    final bodies = <InteractionAnswer, Map<String, Object?>>{
      InteractionAnswer.selectMany(
        cards,
        itemIds: ['p1', 'p2'],
        actionId: 'pick',
      ): {
        'action': 'select',
        'revision': 2,
        'item_ids': ['p1', 'p2'],
        'action_id': 'pick',
      },
      InteractionAnswer.selectAction(detail, actionId: 'choose'): {
        'action': 'select',
        'revision': 2,
        'action_id': 'choose',
      },
      InteractionAnswer.invoke(cards, itemId: 'p1', actionId: 'details'): {
        'action': 'invoke',
        'revision': 2,
        'item_id': 'p1',
        'action_id': 'details',
      },
      InteractionAnswer.invoke(detail, actionId: 'reviews'): {
        'action': 'invoke',
        'revision': 2,
        'action_id': 'reviews',
      },
      InteractionAnswer.more(cards): {'action': 'more', 'revision': 2},
      InteractionAnswer.submit(form, {'name': 'Sara', 'seats': 2}): {
        'action': 'submit',
        'revision': 2,
        'values': {'name': 'Sara', 'seats': 2},
      },
      InteractionAnswer.cancel(form): {'action': 'cancel', 'revision': 2},
    };
    for (final MapEntry(:key, :value) in bodies.entries) {
      await send(key);
      final r = gw.requests.last;
      expect(r.method, 'POST');
      expect(r.path, '/v1/sdk/sessions/ses_1/interactions/itx_A0000001/answer');
      expect(r.data, value);
      // Never what runs: the platform owns it.
      expect((r.data as Map).containsKey('arguments'), isFalse);
      expect((r.data as Map).containsKey('tool'), isFalse);
    }
  });

  test('the response of invoke carries `invoked`', () async {
    gw.handler = (_) => (
      200,
      {
        ..._view('cards', ['select', 'invoke', 'more']),
        'invoked': {
          'tool_call_id': 'tc_77',
          'status': 'succeeded',
          'interaction_id': 'itx_B0000002',
        },
      },
      const {},
    );
    final v = await send(
      InteractionAnswer.invoke(cards, itemId: 'p1', actionId: 'details'),
    );
    expect(v.interactionId, 'itx_A0000001');
    expect(v.invoked!.toolCallId, 'tc_77');
    expect(v.invoked!.status, 'succeeded');
    expect(v.invoked!.interactionId, 'itx_B0000002');
  });

  for (final code in ['not_invokable', 'voice_session']) {
    test('409 $code', () async {
      gw.handler = (_) => (
        409,
        {
          'error': {'code': code, 'message': 'x', 'retryable': false},
        },
        const {},
      );
      await expectLater(
        send(InteractionAnswer.more(cards)),
        throwsA(
          isA<StarSphereInteractionException>()
              .having((e) => e.code, 'code', code)
              .having((e) => e.status, 'status', 409)
              .having((e) => e.retryAfterSeconds, 'retryAfter', isNull),
        ),
      );
      expect(gw.requests, hasLength(1));
    });
  }

  test('429 rate_limited: retry_after_seconds, one request only', () async {
    gw.handler = (_) => (
      429,
      {
        'error': {
          'code': 'rate_limited',
          'message': 'x',
          'retryable': true,
          'retry_after_seconds': 7,
        },
      },
      const {
        'retry-after': ['30'],
      },
    );
    await expectLater(
      send(InteractionAnswer.more(cards)),
      throwsA(
        isA<StarSphereInteractionException>()
            .having((e) => e.code, 'code', 'rate_limited')
            .having((e) => e.status, 'status', 429)
            .having((e) => e.retryAfterSeconds, 'seconds', 7)
            .having(
              (e) => e.retryAfter,
              'duration',
              const Duration(seconds: 7),
            ),
      ),
    );
    // The client never resends by itself.
    expect(gw.requests, hasLength(1));
  });

  test('429: the Retry-After header when the body has none', () async {
    gw.handler = (_) => (
      429,
      {
        'error': {'code': 'rate_limited', 'message': 'x'},
      },
      const {
        'retry-after': ['12'],
      },
    );
    await expectLater(
      send(InteractionAnswer.more(cards)),
      throwsA(
        isA<StarSphereInteractionException>().having(
          (e) => e.retryAfterSeconds,
          'seconds',
          12,
        ),
      ),
    );
  });

  test('422 invalid_values for submit carries the issues (as edit)', () async {
    gw.handler = (_) => (
      422,
      {
        'error': {
          'code': 'invalid_values',
          'message': 'x',
          'issues': [
            {'field': 'seats', 'code': 'out_of_range'},
          ],
        },
      },
      const {},
    );
    await expectLater(
      send(InteractionAnswer.submit(form, {'seats': 99})),
      throwsA(
        isA<StarSphereInteractionException>()
            .having((e) => e.code, 'code', 'invalid_values')
            .having((e) => e.issues, 'issues', const [
              InteractionIssue(field: 'seats', code: 'out_of_range'),
            ]),
      ),
    );
  });
}
