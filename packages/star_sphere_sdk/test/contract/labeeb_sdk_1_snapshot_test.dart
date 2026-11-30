// QA-05: pins the SDK to the labeeb.sdk/1 contract snapshot
// (`docs/contracts/labeeb-sdk-1/contract-1.0.0.json`, 2026-10-28).
//
// * every `events.sse` type is parsed to a known event (or is listed in
//   [_ignoredEvents] with a reason);
// * every `errors.codes` entry maps to the documented `retryable` flag (or
//   is listed in [_retryableDifferences] with a reason);
//   [_retryableDifferencesWithoutFlag] records an open mapping gap;
// * every endpoint the SDK calls is in `endpoints` (or is listed in
//   [_notInSnapshot] with a reason).
//
// The exception lists are checked for stale entries, so a newer snapshot
// that closes a gap makes this test fail until the entry is removed.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_chat_transport.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_voice_provisioner.dart';
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

const _snapshot = '../../docs/contracts/labeeb-sdk-1/contract-1.0.0.json';

Map<String, Object?> _obj(Object? v) => (v! as Map).cast<String, Object?>();

// ------------------------------------------------------------------ events

const _iso = '2026-10-28T10:00:30.000Z';

const Map<String, Object?> _toolCall = {
  'tool_call_id': 'tc_1',
  'tool': 'device.location.get_current',
  'side': 'client',
  'arguments': {'accuracy': 'fine'},
  'status': 'awaiting_approval',
  'approval_required': true,
  'deadline_at': _iso,
  'result': null,
  'error': null,
  'asynchronous': false,
};

/// One payload per `events.sse` type, with exactly the snapshot's fields,
/// and the event class the SDK must parse it to.
final Map<String, (Map<String, Object?>, TypeMatcher<ConversationEvent>)>
_knownEvents = {
  'asset_created': (
    {
      'asset': {
        'id': 'ast_1',
        'kind': 'image',
        'mime': 'image/png',
        'size_bytes': 10,
        'origin': 'generated',
      },
      'message_id': 'msg_1',
      'tool_call_id': 'tc_1',
    },
    isA<AssetCreatedEvent>(),
  ),
  'assistant_message_completed': (
    {'finish_reason': 'stop', 'full_text': 'Hello', 'message_id': 'msg_1'},
    isA<AssistantMessageCompletedEvent>(),
  ),
  'assistant_message_started': (
    {'in_reply_to': 'msg_0', 'message_id': 'msg_1'},
    isA<AssistantMessageStartedEvent>(),
  ),
  'message_cancelled': ({'message_id': 'msg_1'}, isA<MessageCancelledEvent>()),
  'message_failed': (
    {
      'error': {'code': 'internal_error', 'message': 'x', 'retryable': true},
      'message_id': 'msg_1',
    },
    isA<MessageFailedEvent>(),
  ),
  'quota_updated': (
    {
      'exceeded': false,
      'quota': {'kind': 'messages', 'remaining': 5, 'limit': 10},
    },
    isA<QuotaUpdatedEvent>(),
  ),
  'session_ended': ({'reason': 'user_ended'}, isA<SessionEndedEvent>()),
  'session_started': ({'expires_at': _iso}, isA<SessionStartedEvent>()),
  'tool_call_completed': (_toolCall, isA<ContractToolCallEvent>()),
  'tool_call_failed': (_toolCall, isA<ContractToolCallEvent>()),
  'tool_call_progress': (
    {
      'state': 'reserving',
      'tool': 'image.generate',
      'tool_call_id': 'tc_1',
      'waited_s': 12,
    },
    isA<ToolCallProgressEvent>(),
  ),
  'tool_call_requested': (_toolCall, isA<ContractToolCallEvent>()),
  'tool_call_updated': (_toolCall, isA<ContractToolCallEvent>()),
  'ui_presented': (
    {
      'tool_call_id': 'tc_1',
      'ui': {'schema': 'nexa.ui/1'},
    },
    isA<UiPresentedEvent>(),
  ),
  'user_message_accepted': (
    {'client_message_id': 'c1', 'message_id': 'msg_1'},
    isA<UserMessageAcceptedEvent>(),
  ),
};

/// Snapshot event types the SDK drops on purpose: `type` -> reason.
const Map<String, String> _ignoredEvents = {};

// ------------------------------------------------------------------ errors

/// Codes whose SDK `retryable` differs from the snapshot on purpose:
/// `code` -> reason.
const Map<String, String> _retryableDifferences = {
  // Snapshot: true ("fetch a new token and retry once"). The SDK does that
  // renewal and retry inside the request (auth interceptor); a 401 that
  // still reaches the caller is a final AuthenticationException.
  'token_expired': 'the one retry already happened inside the request',
  // Snapshot: false (the same request can never succeed). The SDK maps 410
  // to SessionExpiredException(retryable: true), meaning "start a new
  // session and try again", which is what the session manager does.
  'session_ended': 'SDK flag means: recover with a new session',
  'session_expired': 'SDK flag means: recover with a new session',
  'voice_session_ended': 'SDK flag means: recover with a new session',
};

/// Further differences when the error body has no `retryable` member (out
/// of contract: the envelope always carries it). `GatewayErrorDto` defaults
/// the missing flag to false, so the SDK's "5xx is retryable" fallback only
/// applies when there is no error body at all. Open finding of QA-05, not
/// changed here: `code` -> reason.
const Map<String, String> _retryableDifferencesWithoutFlag = {
  'internal_error': 'missing flag reads as false; 5xx fallback not reached',
  'voice_unavailable': 'missing flag reads as false; 5xx fallback not reached',
  'unavailable': 'missing flag reads as false; 5xx fallback not reached',
};

// --------------------------------------------------------------- endpoints

/// Requests the SDK makes that the 2026-10-28 snapshot does not list:
/// `METHOD path` -> reason.
const Map<String, String> _notInSnapshot = {
  // interaction/v1 (reviews, forms, cards) is newer than the snapshot.
  'GET /v1/sdk/sessions/{}/interactions': 'interaction/v1, after 2026-10-28',
  'GET /v1/sdk/sessions/{}/interactions/{}': 'interaction/v1, after 2026-10-28',
  'POST /v1/sdk/sessions/{}/interactions/{}/answer':
      'interaction/v1, after 2026-10-28',
  // Effective voice configuration (read-only), added after the snapshot.
  'GET /v1/sdk/voice/sessions/{}/config': 'voice config, after 2026-10-28',
};

/// Records `METHOD path`; answers `{}` (an SSE end for the event stream).
final class _Recorder implements HttpClientAdapter {
  final calls = <String>{};

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    await requestStream?.drain<void>();
    calls.add('${options.method} ${options.uri.path}');
    if (options.uri.path.endsWith('/events/stream')) {
      final end = jsonEncode({
        'type': 'session_ended',
        'event_id': 'evt_1',
        'session_id': 'ses_1',
        'sequence': 1,
        'occurred_at': _iso,
        'reason': 'user_ended',
      });
      return ResponseBody(
        Stream.value(Uint8List.fromList(utf8.encode('data: $end\n\n'))),
        200,
        headers: {
          Headers.contentTypeHeader: ['text/event-stream'],
        },
      );
    }
    return ResponseBody.fromString(
      '{}',
      200,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// The ids used below, as the snapshot writes path parameters.
String _template(String call) => call
    .replaceAll('cnv_1', '{}')
    .replaceAll('ses_1', '{}')
    .replaceAll('msg_1', '{}')
    .replaceAll('req_1', '{}')
    .replaceAll('tc_1', '{}')
    .replaceAll('itx_1', '{}')
    .replaceAll('ast_1', '{}')
    .replaceAll('vs_1', '{}');

Future<void> _try(Future<Object?> Function() call) async {
  try {
    await call();
  } on Object {
    // `{}` is not a valid answer for most calls; only the request counts.
  }
}

void main() {
  final contract = _obj(jsonDecode(File(_snapshot).readAsStringSync()));

  test('the snapshot is labeeb.sdk/1', () {
    expect(contract['id'], 'labeeb.sdk/1');
    expect(contract['version'], '1.0.0');
  });

  group('events.sse', () {
    final sse = _obj(_obj(contract['events'])['sse']);

    test('every type is known to the parser or ignored on purpose', () {
      expect(
        {..._knownEvents.keys, ..._ignoredEvents.keys},
        sse.keys.toSet(),
        reason: 'snapshot types vs the lists in this test',
      );
      expect(
        _knownEvents.keys.toSet().intersection(_ignoredEvents.keys.toSet()),
        isEmpty,
      );
    });

    for (final MapEntry(key: type, value: (fields, matcher))
        in _knownEvents.entries) {
      test('$type parses to its event', () {
        // The payload is the snapshot's shape, not this test's guess.
        final documented = {
          for (final k in _obj(_obj(sse[type])['fields']).keys)
            k.replaceAll('?', ''),
        };
        expect(fields.keys.toSet(), documented, reason: 'fields of $type');
        final event = ConversationEvent.tryParse({
          'type': type,
          'event_id': 'evt_1',
          'session_id': 'ses_1',
          'sequence': 7,
          'occurred_at': _iso,
          ...fields,
        });
        expect(event, isNotNull);
        expect(event, isNot(isA<UnsupportedEvent>()));
        expect(event, matcher);
        expect(event!.sequence, 7);
      });
    }

    test('session_ended with a reason this SDK does not know still ends '
        'the session (2026-11-30 voice_ended incident)', () {
      final event = ConversationEvent.tryParse({
        'type': 'session_ended',
        'event_id': 'evt_1',
        'session_id': 'ses_1',
        'sequence': 7,
        'occurred_at': _iso,
        'reason': 'voice_ended',
      });
      expect(event, isA<SessionEndedEvent>());
    });
  });

  group('errors.codes', () {
    final codes = [
      for (final c in _obj(contract['errors'])['codes']! as List) _obj(c),
    ];

    NexaException mapped(Map<String, Object?> c, {required bool flagInBody}) {
      final options = RequestOptions(path: '/v1/sdk/x');
      return mapError(
        DioException.badResponse(
          statusCode: c['http']! as int,
          requestOptions: options,
          response: Response<Object?>(
            requestOptions: options,
            statusCode: c['http']! as int,
            data: <String, Object?>{
              'error': <String, Object?>{
                'code': c['code'],
                'message': 'developer text',
                if (flagInBody) 'retryable': c['retryable'],
              },
            },
          ),
        ),
      );
    }

    test('the list is the 42 documented codes', () {
      expect(codes, hasLength(42));
      expect({for (final c in codes) c['code']}, hasLength(42));
    });

    test('every code maps to the documented retryable flag', () {
      final differences = <String>{};
      for (final c in codes) {
        // The documented envelope always carries `retryable`.
        final e = mapped(c, flagInBody: true);
        if (e.retryable != c['retryable']) differences.add('${c['code']}');
      }
      expect(differences, _retryableDifferences.keys.toSet());
    });

    test('the same without `retryable` in the body', () {
      // The SDK's own defaults, when a gateway leaves the member out.
      final differences = <String>{};
      for (final c in codes) {
        final e = mapped(c, flagInBody: false);
        if (e.retryable != c['retryable']) differences.add('${c['code']}');
      }
      expect(differences, {
        ..._retryableDifferences.keys,
        ..._retryableDifferencesWithoutFlag.keys,
      });
    });

    test('the stable code stays readable after mapping', () {
      // "Switch on `code`": typed exceptions aside, `gatewayErrorCode`
      // returns the documented code for every entry.
      final typed = <String, Type>{};
      for (final c in codes) {
        final e = mapped(c, flagInBody: true);
        if (gatewayErrorCode(e) != c['code']) {
          typed['${c['code']}'] = e.runtimeType;
        }
      }
      expect(typed, {
        'quota_exceeded': QuotaExceededException,
        'capability_not_granted': CapabilityNotGrantedException,
        'session_ended': SessionExpiredException,
        'session_expired': SessionExpiredException,
        'voice_session_ended': SessionExpiredException,
      });
    });
  });

  group('endpoints', () {
    late Set<String> documented;
    late Set<String> called;

    setUpAll(() async {
      documented = {
        for (final e in contract['endpoints']! as List)
          '${_obj(e)['method']} '
              '${'${_obj(e)['path']}'.replaceAll(RegExp(r'\{[a-z_]+\}'), '{}')}',
      };
      final recorder = _Recorder();
      final dio = Dio(BaseOptions(baseUrl: 'https://gw.example.com'))
        ..httpClientAdapter = recorder;
      final api = StarSphereSdkClient(dio);
      final view = InteractionView.tryParse({
        'interaction_id': 'itx_1',
        'tool_call_id': 'tc_1',
        'revision': 1,
        'kind': 'proposal',
        'state': 'presented',
        'payload_version': 'q1',
      })!;
      for (final call in <Future<Object?> Function()>[
        api.contract,
        api.tools,
        () => api.toolCall('ses_1', 'tc_1'),
        () => api.approve('ses_1', 'tc_1', granted: true),
        () => api.answer('ses_1', 'tc_1', const NexaToolCallAnswer.success({})),
        () => api.cancelToolCall('ses_1', 'tc_1'),
        () => api.openInteractions('ses_1'),
        () => api.interaction('ses_1', 'itx_1'),
        () => api.answerInteraction(
          'ses_1',
          'itx_1',
          InteractionAnswer.reject(view),
        ),
        api.createConversation,
        api.conversations,
        () => api.conversation('cnv_1'),
        () => api.renameConversation('cnv_1', 'Title'),
        () => api.deleteConversation('cnv_1'),
        api.clearConversations,
        () => api.messages('cnv_1'),
        () => api.reportVoiceTurns(
          'cnv_1',
          voiceSessionId: 'vs_1',
          turns: const [],
        ),
        () => api.uploadAsset(
          'cnv_1',
          Uint8List.fromList([1]),
          mime: 'image/png',
        ),
        () => api.asset('ast_1'),
        () => api.assetContent('ast_1'),
        () => api.deleteAsset('ast_1'),
        api.preferences,
        () => api.putPreferences(const {}),
        api.deletePreferences,
        api.assistantProfile,
        api.deleteAssistantData,
      ]) {
        await _try(call);
      }

      final gateway = NexaGatewayApi(dio);
      for (final call in <Future<Object?> Function()>[
        () => gateway.createSession(
          const CreateSessionRequestDto(
            applicationId: 'app_test',
            requestedCapabilities: [],
            languageTag: 'en',
            sdkVersion: '0',
            platform: 'test',
          ),
        ),
        () => gateway.pollEvents('ses_1', 0, 0),
        () => gateway.postMessage(
          'ses_1',
          const MessageRequestDto(clientMessageId: 'c1', text: 'hi'),
          'key',
        ),
        () => gateway.postToolAction('ses_1', const {}),
        () => gateway.reportPermission(
          'ses_1',
          'req_1',
          const PermissionResultDto(granted: true),
        ),
        () => gateway.cancelMessage('ses_1', 'msg_1'),
        () => gateway.endSession('ses_1'),
      ]) {
        await _try(call);
      }

      final transport = GatewayChatTransport(
        api: gateway,
        dio: dio,
        config: testConfig(gateway: Uri.parse('https://gw.example.com')),
        logger: const NoopNexaLogger(),
        longPollWait: Duration.zero,
      );
      await _try(() => transport.events(const SessionId('ses_1')).toList());
      await transport.dispose();

      final voice = GatewayVoiceProvisioner(
        dio: dio,
        logger: const NoopNexaLogger(),
      );
      for (final call in <Future<Object?> Function()>[
        () => voice.create(languageTag: 'en'),
        () => voice.status('vs_1'),
        () => voice.effectiveConfig('vs_1'),
        () => voice.end('vs_1'),
      ]) {
        await _try(call);
      }
      await _try(
        () => voice.refreshToken(
          VoiceGrant(
            voiceSessionId: 'vs_1',
            liveKitUrl: Uri.parse('wss://lk.example'),
            roomName: 'room',
            participantIdentity: 'user',
            participantToken: 'jwt',
            tokenExpiresAt: DateTime.utc(2030),
            eventAlgorithm: VoiceEventAlgorithm.ed25519,
            eventKey: Uint8List(32),
            maxSeconds: 60,
          ),
        ),
      );

      called = recorder.calls.map(_template).toSet();
    });

    test('the SDK was driven through its whole HTTP surface', () {
      expect(called.length, greaterThanOrEqualTo(35));
      expect(called.every((c) => c.contains(' /v1/sdk/')), isTrue);
    });

    test('every endpoint the SDK calls is in the snapshot', () {
      expect(
        called.difference(documented),
        _notInSnapshot.keys.toSet(),
        reason: 'called but not documented',
      );
    });

    test('no documented endpoint is left uncalled without a note', () {
      expect(documented.difference(called), isEmpty);
    });
  });
}
