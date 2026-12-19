// interaction/v1 on the wire: capability tokens in POST /v1/sdk/sessions
// (opt-in only), granted tokens on the handle, and the three interaction
// routes of StarSphereSdkClient with their error mapping.
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_chat_transport.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

class _Api extends Mock implements NexaGatewayApi {}

typedef _Handler = (int, Object?) Function(RequestOptions o);

final class _Gateway implements HttpClientAdapter {
  final List<RequestOptions> requests = [];
  _Handler handler = (_) => (200, const <String, Object?>{});
  Object? throwOnFetch;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final t = throwOnFetch;
    if (t != null) throw t;
    final (status, json) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> _view(String id, {String state = 'presented'}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': 1,
  'kind': 'proposal',
  'state': state,
  'payload_version': 'q1',
  'answerable': ['approve', 'reject'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'T'},
    'summary': {'en': 'S'},
    'risk': 'low',
  },
};

void main() {
  group('capability negotiation', () {
    setUpAll(() {
      registerFallbackValue(
        const CreateSessionRequestDto(
          applicationId: '',
          requestedCapabilities: [],
          languageTag: 'en',
          sdkVersion: '',
          platform: '',
        ),
      );
    });

    Future<(SessionHandle, CreateSessionRequestDto)> start(
      StarSphereConfig config, {
      List<String> granted = const ['textChat', 'toolCalling'],
    }) async {
      final api = _Api();
      when(() => api.createSession(any())).thenAnswer(
        (_) async => SessionDto(
          sessionId: 'ses',
          expiresAt: DateTime.utc(2027),
          grantedCapabilities: granted,
        ),
      );
      final transport = GatewayChatTransport(
        api: api,
        dio: Dio(),
        config: config,
        logger: const NoopNexaLogger(),
      );
      addTearDown(transport.dispose);
      final h = await transport.startSession(
        credential: SessionCredential(
          token: 't',
          expiresAt: DateTime.utc(2027),
        ),
        requestedCapabilities: config.requestedCapabilities,
        languageTag: 'en',
      );
      final sent =
          verify(() => api.createSession(captureAny())).captured.single
              as CreateSessionRequestDto;
      return (h, sent);
    }

    test('default config requests exactly the enum capabilities', () async {
      final (h, sent) = await start(testConfig());
      expect(sent.requestedCapabilities, [
        'textChat',
        'toolCalling',
        'richResults',
      ]);
      expect(sent.toJson()['requested_capabilities'], [
        'textChat',
        'toolCalling',
        'richResults',
      ]);
      expect(h.grants(InteractionCapabilities.base), isFalse);
    });

    test('opted in: interaction tokens are requested and granted ones '
        'kept', () async {
      final config = testConfig().copyWith(
        interactions: StarSphereInteractionsConfig.all,
      );
      final (h, sent) = await start(
        config,
        granted: const [
          'textChat',
          'toolCalling',
          'interactions',
          'interactions.proposal/1',
          'interactions.form/1',
        ],
      );
      expect(sent.requestedCapabilities, [
        'textChat',
        'toolCalling',
        'richResults',
        'interactions',
        'interactions.proposal/1',
        'interactions.form/1',
        'interactions.cards/1',
      ]);
      expect(h.grantedCapabilities, {
        NexaCapability.textChat,
        NexaCapability.toolCalling,
      });
      expect(h.grants('interactions'), isTrue);
      expect(h.grants('interactions.form/1'), isTrue);
      expect(h.grants('interactions.cards/1'), isFalse);
    });

    test('only the chosen renderers', () {
      expect(
        const StarSphereInteractionsConfig(proposal: true).requestedTokens,
        ['interactions', 'interactions.proposal/1'],
      );
      expect(StarSphereInteractionsConfig.off.requestedTokens, isEmpty);
      expect(testConfig().interactions, StarSphereInteractionsConfig.off);
    });

    test('Draft 9 tokens are requested only when the host opts into them, '
        'and the granted ones are kept', () async {
      final (h, sent) = await start(
        testConfig().copyWith(
          interactions: StarSphereInteractionsConfig.draft9,
        ),
        granted: const [
          'textChat',
          'toolCalling',
          'interactions',
          'interactions.cards/1',
          'interactions.cards/2',
          'interactions.receipt/1',
        ],
      );
      expect(sent.requestedCapabilities, [
        'textChat',
        'toolCalling',
        'richResults',
        'interactions',
        'interactions.proposal/1',
        'interactions.form/1',
        'interactions.cards/1',
        'interactions.values/1',
        'interactions.cards/2',
        'interactions.form/2',
        'interactions.detail/1',
        'interactions.receipt/1',
        // PROPOSED (not published by the Engine): the question interaction.
        'interactions.question/1',
      ]);
      expect(sent.requestedCapabilities.length, lessThanOrEqualTo(16));
      expect(h.grants(InteractionCapabilities.cards2), isTrue);
      expect(h.grants(InteractionCapabilities.receipt), isTrue);
      expect(h.grants(InteractionCapabilities.detail), isFalse);
      expect(h.grants(InteractionCapabilities.values), isFalse);
    });

    test(
      'one Draft 9 switch requests one token (cards/2 with cards/1)',
      () async {
        final (_, detail) = await start(
          testConfig().copyWith(
            interactions: const StarSphereInteractionsConfig(
              proposal: true,
              detail: true,
            ),
          ),
        );
        expect(detail.requestedCapabilities.skip(3), [
          'interactions',
          'interactions.proposal/1',
          'interactions.detail/1',
        ]);
        final (_, cards2) = await start(
          testConfig().copyWith(
            interactions: const StarSphereInteractionsConfig(cardsV2: true),
          ),
        );
        expect(cards2.requestedCapabilities.skip(3), [
          'interactions',
          'interactions.cards/1',
          'interactions.cards/2',
        ]);
      },
    );
  });

  group('StarSphereSdkClient interaction routes', () {
    late _Gateway gw;
    late StarSphereSdkClient client;

    setUp(() {
      gw = _Gateway();
      final dio = Dio(BaseOptions(baseUrl: 'https://gw.example'))
        ..httpClientAdapter = gw;
      client = StarSphereSdkClient(dio);
    });

    test('GET open list', () async {
      gw.handler = (_) => (
        200,
        {
          'interactions': [
            _view('itx_A0000001'),
            {'no': 'id'},
          ],
        },
      );
      final list = await client.openInteractions('ses_1');
      expect(list.single.interactionId, 'itx_A0000001');
      final r = gw.requests.single;
      expect(r.method, 'GET');
      expect(r.path, '/v1/sdk/sessions/ses_1/interactions');
      expect(r.queryParameters, {'open': 'true'});
    });

    test('GET one view', () async {
      gw.handler = (_) => (200, _view('itx_A0000001', state: 'approved'));
      final v = await client.interaction('ses_1', 'itx_A0000001');
      expect(v.state, InteractionState.approved);
      expect(
        gw.requests.single.path,
        '/v1/sdk/sessions/ses_1/interactions/itx_A0000001',
      );
    });

    test('POST answer: body, and ≥130 s receive timeout for approve', () async {
      gw.handler = (_) => (200, _view('itx_A0000001', state: 'succeeded'));
      final view = InteractionView.tryParse(_view('itx_A0000001'))!;
      await client.answerInteraction(
        'ses_1',
        'itx_A0000001',
        InteractionAnswer.approve(view),
      );
      final r = gw.requests.single;
      expect(r.method, 'POST');
      expect(r.path, '/v1/sdk/sessions/ses_1/interactions/itx_A0000001/answer');
      expect(r.data, {
        'action': 'approve',
        'revision': 1,
        'payload_version': 'q1',
      });
      expect(
        r.receiveTimeout,
        greaterThanOrEqualTo(const Duration(seconds: 130)),
      );
      await client.answerInteraction(
        'ses_1',
        'itx_A0000001',
        InteractionAnswer.reject(view),
      );
      expect(
        gw.requests.last.receiveTimeout,
        isNot(starSphereApproveReceiveTimeout),
      );
    });

    test('error body → code, retryable and issues', () async {
      gw.handler = (_) => (
        422,
        {
          'error': {
            'code': 'invalid_values',
            'message': 'x',
            'retryable': false,
            'issues': [
              {'field': 'quantity', 'code': 'out_of_range'},
              {'field': 1},
            ],
          },
        },
      );
      final view = InteractionView.tryParse(_view('itx_A0000001'))!;
      await expectLater(
        client.answerInteraction(
          'ses_1',
          'itx_A0000001',
          InteractionAnswer.edit(view, {'quantity': 99}),
        ),
        throwsA(
          isA<StarSphereInteractionException>()
              .having((e) => e.code, 'code', 'invalid_values')
              .having((e) => e.status, 'status', 422)
              .having((e) => e.issues, 'issues', const [
                InteractionIssue(field: 'quantity', code: 'out_of_range'),
              ]),
        ),
      );
    });

    for (final (status, code) in [
      (409, 'stale_revision'),
      (409, 'interaction_not_answerable'),
      (409, 'assistant_busy'),
      (410, 'interaction_expired'),
      (410, 'session_ended'),
      (410, 'session_expired'),
      (403, 'capability_not_granted'),
      (404, 'interaction_not_found'),
    ]) {
      test('$status $code keeps its code', () async {
        gw.handler = (_) => (
          status,
          {
            'error': {
              'code': code,
              'message': 'm',
              'retryable': code == 'assistant_busy',
            },
          },
        );
        await expectLater(
          client.interaction('ses_1', 'itx_A0000001'),
          throwsA(
            isA<StarSphereInteractionException>()
                .having((e) => e.code, 'code', code)
                .having((e) => e.status, 'status', status)
                .having(
                  (e) => e.retryable,
                  'retryable',
                  code == 'assistant_busy',
                ),
          ),
        );
      });
    }

    test('a connect timeout never arrived: a plain NexaException', () async {
      gw.throwOnFetch = DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.connectionTimeout,
      );
      await expectLater(
        client.interaction('ses_1', 'itx_A0000001'),
        throwsA(isA<NetworkException>()),
      );
    });

    test('a timeout is StarSphereInteractionException.timeout', () async {
      gw.throwOnFetch = DioException(
        requestOptions: RequestOptions(),
        type: DioExceptionType.receiveTimeout,
      );
      final view = InteractionView.tryParse(_view('itx_A0000001'))!;
      await expectLater(
        client.answerInteraction(
          'ses_1',
          'itx_A0000001',
          InteractionAnswer.approve(view),
        ),
        throwsA(
          isA<StarSphereInteractionException>().having(
            (e) => e.timedOut,
            'timedOut',
            isTrue,
          ),
        ),
      );
    });
  });
}
