import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mocktail/mocktail.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_chat_transport.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart';

import '../helpers.dart';

class _Api extends Mock implements NexaGatewayApi {}

/// Answers every SSE request with [status] (a proxy that breaks streaming).
final class _SseStatus implements HttpClientAdapter {
  _SseStatus(this.status);
  int status;
  int requests = 0;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests++;
    return ResponseBody.fromString(
      jsonEncode({
        'error': {'code': 'bad_gateway', 'message': 'proxy'},
      }),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// One SSE response: a broken event quoting user text, then the end.
final class _SseBody implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    final text =
        'data: {"type":"user_message","text":"my card is 4111 secret\n\n'
        'data: ${jsonEncode(raw(1, type: 'session_ended'))}\n\n';
    return ResponseBody(
      Stream.value(Uint8List.fromList(utf8.encode(text))),
      200,
      headers: {
        Headers.contentTypeHeader: ['text/event-stream'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// One SSE response with [text] as its body.
final class _SseText implements HttpClientAdapter {
  _SseText(this.text);
  final String text;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody(
    Stream.value(Uint8List.fromList(utf8.encode(text))),
    200,
    headers: {
      Headers.contentTypeHeader: ['text/event-stream'],
    },
  );

  @override
  void close({bool force = false}) {}
}

Map<String, Object?> raw(int seq, {String type = 'assistant_text_delta'}) => {
  'type': type,
  'event_id': 'e$seq',
  'session_id': 's',
  'sequence': seq,
  'occurred_at': '2026-10-22T12:00:00Z',
  if (type == 'assistant_text_delta') ...{
    'message_id': 'm',
    'delta_index': seq,
    'text': 'x',
  },
  if (type == 'session_ended') 'reason': 'user_ended',
};

void main() {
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
    registerFallbackValue(
      const MessageRequestDto(clientMessageId: '', text: ''),
    );
  });

  late _Api api;
  late GatewayChatTransport transport;

  setUp(() {
    api = _Api();
    transport = GatewayChatTransport(
      api: api,
      dio: Dio(),
      config: testConfig(delivery: NexaEventDelivery.longPolling),
      logger: const NoopNexaLogger(),
      longPollWait: Duration.zero,
    );
  });

  tearDown(() => transport.dispose());

  group('GatewayChatTransport (proposed contract, mocked API)', () {
    test(
      'startSession maps DTO to SessionHandle and filters unknown capabilities',
      () async {
        when(() => api.createSession(any())).thenAnswer(
          (_) async => SessionDto(
            sessionId: 'ses',
            expiresAt: DateTime.utc(2027),
            grantedCapabilities: const ['textChat', 'somethingNew'],
            lastSequence: 4,
          ),
        );
        final h = await transport.startSession(
          credential: SessionCredential(
            token: 't',
            expiresAt: DateTime.utc(2027),
          ),
          requestedCapabilities: {NexaCapability.textChat},
          languageTag: 'en',
        );
        expect(h.sessionId, const SessionId('ses'));
        expect(h.grantedCapabilities, {NexaCapability.textChat});
        expect(h.lastSequence, 4);
        final sent =
            verify(() => api.createSession(captureAny())).captured.single
                as CreateSessionRequestDto;
        expect(sent.applicationId, 'app_test');
        expect(sent.requestedCapabilities, ['textChat']);
      },
    );

    test(
      'events: polls with advancing cursor, skips malformed, stops on done',
      () async {
        final pages = <EventPageDto>[
          EventPageDto(events: [raw(1), raw(2)], cursor: 2),
          EventPageDto(
            events: [
              {'type': 'garbage'},
              raw(3),
            ],
            cursor: 3,
          ),
          EventPageDto(
            events: [raw(4, type: 'session_ended')],
            cursor: 4,
            done: true,
          ),
        ];
        final seen = <int>[];
        when(() => api.pollEvents(any(), any(), any())).thenAnswer((inv) async {
          seen.add(inv.positionalArguments[1] as int);
          return pages.removeAt(0);
        });
        final events = await transport.events(const SessionId('s')).toList();
        expect(events.map((e) => e.sequence), [1, 2, 3, 4]);
        expect(seen, [0, 2, 3]);
      },
    );

    test('events: a failure ends the subscription with a mapped error '
        '(reconnect policy belongs to ChatBloc)', () async {
      var calls = 0;
      when(() => api.pollEvents(any(), any(), any())).thenAnswer((_) async {
        calls++;
        if (calls == 1) return EventPageDto(events: [raw(1)], cursor: 1);
        throw DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.connectionTimeout,
        );
      });
      final received = <ConversationEvent>[];
      Object? error;
      try {
        await for (final e in transport.events(const SessionId('s'))) {
          received.add(e);
        }
      } on Object catch (e) {
        error = e;
      }
      expect(received.single.sequence, 1);
      expect(error, isA<NetworkException>());
      expect((error! as NexaException).retryable, isTrue);
      expect(calls, 2, reason: 'no internal retry loop');
    });

    test('events: session-level failures map to SessionExpired', () async {
      when(() => api.pollEvents(any(), any(), any())).thenThrow(
        DioException(
          requestOptions: RequestOptions(),
          type: DioExceptionType.badResponse,
          response: Response<Object?>(
            requestOptions: RequestOptions(),
            statusCode: 410,
          ),
        ),
      );
      expect(
        transport.events(const SessionId('s')).toList(),
        throwsA(isA<SessionExpiredException>()),
      );
    });

    test(
      'sendMessage uses clientMessageId as Idempotency-Key and maps errors',
      () async {
        when(
          () => api.postMessage(any(), any(), any()),
        ).thenAnswer((_) async {});
        await transport.sendMessage(
          const SessionId('s'),
          const OutgoingMessage(
            clientMessageId: ClientMessageId('cm1'),
            text: 'hi',
            languageTag: 'ar',
          ),
        );
        verify(() => api.postMessage('s', any(), 'cm1')).called(1);

        when(() => api.postMessage(any(), any(), any())).thenThrow(
          DioException(
            requestOptions: RequestOptions(),
            type: DioExceptionType.badResponse,
            response: Response<Object?>(
              requestOptions: RequestOptions(),
              statusCode: 429,
            ),
          ),
        );
        expect(
          transport.sendMessage(
            const SessionId('s'),
            const OutgoingMessage(
              clientMessageId: ClientMessageId('x'),
              text: 'y',
            ),
          ),
          throwsA(isA<RateLimitedException>()),
        );
      },
    );

    test('tool actions are serialised with the kind discriminator', () async {
      when(() => api.postToolAction(any(), any())).thenAnswer((_) async {});
      await transport.submitToolAction(
        const SessionId('s'),
        const ToolAction.confirmed(
          toolCallId: ToolCallId('t'),
          confirmationId: 'c',
        ),
      );
      final body =
          verify(() => api.postToolAction('s', captureAny())).captured.single
              as Map<String, Object?>;
      expect(body['kind'], 'confirmed');
      expect(body['tool_call_id'], 't');
    });

    test('disposed transport refuses calls', () async {
      await transport.dispose();
      expect(
        () => transport.events(const SessionId('s')),
        throwsA(isA<NotInitializedException>()),
      );
    });
  });

  group('SSE → long-poll fallback', () {
    Future<Object?> failureOf(Stream<ConversationEvent> events) async {
      try {
        await events.toList();
      } on Object catch (e) {
        return e;
      }
      return null;
    }

    GatewayChatTransport sse(_SseStatus adapter) => GatewayChatTransport(
      api: api,
      dio: Dio(BaseOptions(baseUrl: 'https://gw.example/nexa/api'))
        ..httpClientAdapter = adapter,
      config: testConfig(),
      logger: const NoopNexaLogger(),
      longPollWait: Duration.zero,
    );

    test('two early SSE failures switch the transport to long-poll', () async {
      final adapter = _SseStatus(502);
      final t = sse(adapter);
      expect(await failureOf(t.events(const SessionId('s'))), isNotNull);
      expect(t.usingLongPollFallback, isFalse);
      expect(await failureOf(t.events(const SessionId('s'))), isNotNull);
      expect(t.usingLongPollFallback, isTrue);
      when(() => api.pollEvents(any(), any(), any())).thenAnswer(
        (_) async => EventPageDto(
          events: [
            raw(1),
            raw(2, type: 'session_ended'),
          ],
          cursor: 2,
          done: true,
        ),
      );
      final events = await t.events(const SessionId('s')).toList();
      expect(events.map((e) => e.sequence), [1, 2]);
      expect(adapter.requests, 2, reason: 'no further SSE request');
      await t.dispose();
    });

    test('a broken event is logged without its content', () async {
      final logger = MemoryNexaLogger();
      final t = GatewayChatTransport(
        api: api,
        dio: Dio()..httpClientAdapter = _SseBody(),
        config: testConfig(),
        logger: logger,
        longPollWait: Duration.zero,
      );
      final events = await t.events(const SessionId('s')).toList();
      expect(events.map((e) => e.sequence), [1]);
      final line = logger.lines.singleWhere((l) => l.contains('unparseable'));
      expect(line, isNot(contains('secret')));
      expect(line, isNot(contains('4111')));
      await t.dispose();
    });

    test('an unsupported event is logged without the parser text', () async {
      // AUTH-11: the parser error can quote a field value.
      final logger = MemoryNexaLogger();
      final t = GatewayChatTransport(
        api: api,
        dio: Dio()
          ..httpClientAdapter = _SseText(
            'data: ${jsonEncode({...raw(1, type: 'session_started'), 'expires_at': 'PRIVATE-VALUE-7731'})}\n\n'
            'data: ${jsonEncode(raw(2, type: 'session_ended'))}\n\n',
          ),
        config: testConfig(),
        logger: logger,
        longPollWait: Duration.zero,
      );
      final events = await t.events(const SessionId('s')).toList();
      expect(events.first, isA<UnsupportedEvent>());
      expect((events.first as UnsupportedEvent).reason, contains('PRIVATE'));
      final line = logger.lines.singleWhere((l) => l.contains('Unsupported'));
      expect(line, contains('session_started'));
      expect(line, isNot(contains('PRIVATE-VALUE-7731')));
      await t.dispose();
    });

    test('connection failures (offline, refused) never trigger it', () async {
      final t = GatewayChatTransport(
        api: api,
        // Nothing listens on port 1: connection refused before any response.
        dio: Dio(BaseOptions(baseUrl: 'http://127.0.0.1:1/nexa/api')),
        config: testConfig(),
        logger: const NoopNexaLogger(),
        longPollWait: Duration.zero,
      );
      for (var i = 0; i < 3; i++) {
        expect(
          await failureOf(t.events(const SessionId('s'))),
          isA<NetworkException>(),
        );
      }
      expect(t.usingLongPollFallback, isFalse);
      await t.dispose();
    });

    test('auth and rate-limit failures never trigger the fallback', () async {
      final adapter = _SseStatus(401);
      final t = sse(adapter);
      for (var i = 0; i < 3; i++) {
        expect(
          await failureOf(t.events(const SessionId('s'))),
          isA<AuthenticationException>(),
        );
      }
      adapter.status = 429;
      for (var i = 0; i < 3; i++) {
        expect(
          await failureOf(t.events(const SessionId('s'))),
          isA<RateLimitedException>(),
        );
      }
      expect(t.usingLongPollFallback, isFalse);
      await t.dispose();
    });
  });
}
