// Voice messages (Engine guide "Voice messages in text chat"): request
// shapes on the wire and the ChatBloc lifecycle (upload → send, retries,
// cancel, waiting for the network), with a controllable transport.
import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/data/gateway/gateway_dtos.dart';
import 'package:star_sphere_sdk/src/data/gateway/nexa_gateway_api.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_message_api.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Capture implements HttpClientAdapter {
  final requests = <RequestOptions>[];
  final bodies = <List<int>>[];
  Object? reply = {'id': 'ast_7Qe', 'kind': 'audio', 'mime': 'audio/wav'};
  int status = 201;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final body = <int>[];
    if (requestStream != null) {
      await for (final c in requestStream) {
        body.addAll(c);
      }
    }
    bodies.add(body);
    return ResponseBody.fromString(
      reply == null ? '' : jsonEncode(reply),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// Scripted upload results; records what was uploaded.
final class _VoiceApi implements StarSphereVoiceMessageApi {
  final uploads = <(String, int)>[];
  final scripted = <Object?>[]; // null: succeed; else throw it
  Completer<void>? hold;
  int ids = 0;

  @override
  Future<String> uploadVoice(
    String conversationId,
    Uint8List wav, {
    void Function(double sent)? onProgress,
    Future<void>? cancel,
  }) async {
    uploads.add((conversationId, wav.length));
    onProgress?.call(0.5);
    final h = hold;
    if (h != null) {
      await Future.any([h.future, ?cancel]);
    }
    final i = uploads.length - 1;
    final outcome = i < scripted.length ? scripted[i] : null;
    if (outcome != null) throw outcome;
    onProgress?.call(1);
    return 'ast_${++ids}';
  }

  @override
  Future<Uint8List> voiceContent(String assetId) async => Uint8List(0);
}

/// Mock transport with scripted send failures; records every message.
final class _Transport implements ChatTransport {
  _Transport(this.inner);
  final MockChatTransport inner;
  final sent = <OutgoingMessage>[];
  final sendErrors = <NexaException?>[];

  @override
  Future<void> sendMessage(SessionId sessionId, OutgoingMessage message) {
    sent.add(message);
    final i = sent.length - 1;
    final e = i < sendErrors.length ? sendErrors[i] : null;
    if (e != null) throw e;
    return inner.sendMessage(sessionId, message);
  }

  @override
  Stream<ConversationEvent> events(SessionId s, {int afterSequence = 0}) =>
      inner.events(s, afterSequence: afterSequence);

  @override
  Future<SessionHandle> startSession({
    required SessionCredential credential,
    required Set<NexaCapability> requestedCapabilities,
    required String languageTag,
    Map<String, String> clientMetadata = const {},
    List<String> clientTools = const [],
    String? conversationId,
  }) => inner.startSession(
    credential: credential,
    requestedCapabilities: requestedCapabilities,
    languageTag: languageTag,
    conversationId: conversationId,
  );

  @override
  Future<void> cancelMessage(SessionId s, MessageId m) =>
      inner.cancelMessage(s, m);

  @override
  Future<void> endSession(SessionId s) => inner.endSession(s);

  @override
  Future<void> reportPermissionResult(
    SessionId s, {
    required String requestId,
    required bool granted,
  }) => inner.reportPermissionResult(s, requestId: requestId, granted: granted);

  @override
  Future<void> submitToolAction(SessionId s, ToolAction a) =>
      inner.submitToolAction(s, a);

  @override
  Future<void> dispose() => inner.dispose();
}

Uint8List _wav(int ms) => VoiceWav.encodePcm16([
  for (var i = 0; i < 16 * ms; i++) (i % 40 < 20 ? 6000 : -6000),
]);

const _rec = VoiceRecording(
  path: '/tmp/rec.wav',
  duration: Duration(milliseconds: 1500),
  sizeBytes: 48044,
  peaks: [0.3, 1, 0.5],
);

void main() {
  group('wire', () {
    test(
      'upload: POST /conversations/{id}/assets, audio/wav, raw bytes',
      () async {
        final capture = _Capture();
        final dio = Dio(BaseOptions(baseUrl: 'https://gw.example'))
          ..httpClientAdapter = capture;
        final progress = <double>[];
        final id = await StarSphereSdkClient(
          dio,
        ).uploadVoice('cnv_1', _wav(1000), onProgress: progress.add);
        expect(id, 'ast_7Qe');
        final r = capture.requests.single;
        expect(r.method, 'POST');
        expect(r.path, '/v1/sdk/conversations/cnv_1/assets');
        expect(r.contentType, 'audio/wav');
        expect(capture.bodies.single, _wav(1000));
        expect(progress, isNotEmpty);
      },
    );

    test(
      'send: text "", voice_asset_id, language_tag; Idempotency-Key',
      () async {
        final capture = _Capture()
          ..reply = null
          ..status = 202;
        final dio = Dio(BaseOptions(baseUrl: 'https://gw.example'))
          ..httpClientAdapter = capture;
        await NexaGatewayApi(dio).postMessage(
          'ses_1',
          const MessageRequestDto(
            clientMessageId: 'cm-42',
            text: '',
            voiceAssetId: 'ast_7Qe',
            languageTag: 'ar',
          ),
          'cm-42',
        );
        final r = capture.requests.single;
        expect(r.path, '/v1/sdk/sessions/ses_1/messages');
        expect(r.headers['Idempotency-Key'], 'cm-42');
        expect(jsonDecode(utf8.decode(capture.bodies.single)), {
          'client_message_id': 'cm-42',
          'text': '',
          'voice_asset_id': 'ast_7Qe',
          'language_tag': 'ar',
        });
      },
    );
  });

  group('ChatBloc voice messages', () {
    late _Transport transport;
    late _VoiceApi api;
    late StarSphereClient client;

    setUp(() {
      transport = _Transport(fastMock());
      api = _VoiceApi();
    });

    tearDown(() => client.dispose());

    Future<ChatBloc> start({Map<String, Uint8List>? files}) async {
      client = await initMockClient(transport: transport);
      client.injector<SessionManager>().conversationId = 'cnv_1';
      final all = files ?? {'/tmp/rec.wav': _wav(1500)};
      Future<Uint8List> read(String path) async =>
          all[path] ?? (throw StateError('missing'));
      final bloc = client.injector<ChatBloc>()
        ..voiceApi = api
        ..readVoiceFile = read
        ..add(const ChatStarted());
      await waitFor(
        () => bloc.state.conversation.phase == ConversationPhase.active,
      );
      return bloc;
    }

    ChatMessage voiceOf(ChatBloc b) =>
        b.state.conversation.messages.firstWhere((m) => m.isVoice);

    ChatMessage? voiceOrNull(ChatBloc b) {
      for (final m in b.state.conversation.messages) {
        if (m.isVoice) return m;
      }
      return null;
    }

    test('uploads, then sends text "" with the asset under one key', () async {
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => transport.sent.isNotEmpty);
      expect(api.uploads.single, ('cnv_1', _wav(1500).length));
      final msg = transport.sent.single;
      expect(msg.text, '');
      expect(msg.voiceAssetId, 'ast_1');
      expect(msg.uiEvent, isNull);
      await waitFor(() => voiceOrNull(bloc)?.status != MessageStatus.pending);
      final m = voiceOf(bloc);
      expect(m.clientMessageId, msg.clientMessageId);
      expect(m.voice!.localPath, '/tmp/rec.wav', reason: 'audio kept');
      expect(m.voice!.peaks, [0.3, 1, 0.5]);
      expect(m.voice!.assetId, 'ast_1');
    });

    test('upload failure: not sent; retry uploads again, then sends', () async {
      api.scripted.add(const ServerException(statusCode: 500, message: 'boom'));
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.failed);
      expect(voiceOf(bloc).voice!.uploadPhase, VoiceUploadPhase.failed);
      expect(voiceOf(bloc).retryable, isTrue);
      expect(transport.sent, isEmpty);
      bloc.add(ChatVoiceMessageRetried(voiceOf(bloc).voice!.localId!));
      await waitFor(() => transport.sent.isNotEmpty);
      expect(api.uploads, hasLength(2));
      expect(transport.sent.single.voiceAssetId, 'ast_1');
    });

    test('send failure: retry resends the same asset under the SAME key '
        '(no re-upload)', () async {
      transport.sendErrors.add(const TransportException('drop'));
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.failed);
      bloc.add(ChatVoiceMessageRetried(voiceOf(bloc).voice!.localId!));
      await waitFor(() => transport.sent.length == 2);
      expect(api.uploads, hasLength(1));
      expect(
        transport.sent[1].clientMessageId,
        transport.sent[0].clientMessageId,
      );
      expect(transport.sent[1].voiceAssetId, transport.sent[0].voiceAssetId);
    });

    test(
      'transcript failed: retry = same asset, NEW key, same bubble',
      () async {
        final bloc = await start();
        bloc.add(const ChatVoiceMessageSent(_rec));
        await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.sent);
        final first = transport.sent.single;
        final local = voiceOf(bloc).voice!.localId!;
        // The platform reports the transcript failure on the user message.
        bloc.add(
          ChatTransportEventReceived(
            ConversationEvent.messageFailed(
              eventId: const EventId('ev_fail'),
              sessionId: bloc.sessionId!,
              sequence: bloc.state.conversation.lastSequence + 1,
              occurredAt: DateTime.now().toUtc(),
              messageId: voiceOf(bloc).id,
              error: const EventError(
                code: 'voice_transcription_failed',
                message: 'stt',
                retryable: true,
              ),
            ),
          ),
        );
        await waitFor(
          () =>
              voiceOrNull(bloc)?.voice?.status == VoiceTranscriptStatus.failed,
        );
        bloc.add(ChatVoiceMessageRetried(local));
        await waitFor(() => transport.sent.length == 2);
        final again = transport.sent[1];
        expect(api.uploads, hasLength(1), reason: 'no re-upload');
        expect(again.voiceAssetId, first.voiceAssetId);
        expect(again.clientMessageId, isNot(first.clientMessageId));
        expect(
          bloc.state.conversation.messages.where((m) => m.isVoice),
          hasLength(1),
        );
      },
    );

    test('not retryable transcript failure: retry does nothing', () async {
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.sent);
      bloc.add(
        ChatTransportEventReceived(
          ConversationEvent.messageFailed(
            eventId: const EventId('ev_fail'),
            sessionId: bloc.sessionId!,
            sequence: bloc.state.conversation.lastSequence + 1,
            occurredAt: DateTime.now().toUtc(),
            messageId: voiceOf(bloc).id,
            error: const EventError(
              code: 'voice_transcription_failed',
              message: 'no stt',
            ),
          ),
        ),
      );
      await waitFor(
        () => voiceOrNull(bloc)?.voice?.status == VoiceTranscriptStatus.failed,
      );
      bloc.add(ChatVoiceMessageRetried(voiceOf(bloc).voice!.localId!));
      await settle(100);
      expect(transport.sent, hasLength(1));
    });

    test('413 refusal: not retryable, code kept', () async {
      transport.sendErrors.add(
        const ServerException(
          statusCode: 413,
          message: 'too long',
          serverCode: VoiceMessageErrorCodes.tooLong,
        ),
      );
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.failed);
      expect(voiceOf(bloc).errorCode, 'voice_message_too_long');
      expect(voiceOf(bloc).retryable, isFalse);
    });

    test('404 asset_not_found: a retry uploads the local file again', () async {
      transport.sendErrors.add(
        const ServerException(
          statusCode: 404,
          message: 'gone',
          serverCode: 'asset_not_found',
        ),
      );
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.failed);
      expect(voiceOf(bloc).voice!.assetId, isNull);
      bloc.add(ChatVoiceMessageRetried(voiceOf(bloc).voice!.localId!));
      await waitFor(() => transport.sent.length == 2);
      expect(api.uploads, hasLength(2));
      expect(transport.sent[1].voiceAssetId, 'ast_2');
    });

    test('client-side limits: an over-long file is never uploaded', () async {
      final bloc = await start(files: {'/tmp/rec.wav': _wav(3000)});
      bloc.voiceLimits = const VoiceRecordingLimits(
        maxDuration: Duration(seconds: 2),
      );
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => voiceOrNull(bloc)?.status == MessageStatus.failed);
      expect(voiceOf(bloc).errorCode, VoiceMessageErrorCodes.tooLong);
      expect(api.uploads, isEmpty);
    });

    test('network down: waiting for the network, then resumes', () async {
      api.scripted.add(
        const NetworkException(NexaErrorCode.networkUnreachable, 'offline'),
      );
      final bloc = await start();
      final phases = <(VoiceUploadPhase, MessageStatus)>[];
      final sub = bloc.stream.listen((s) {
        for (final m in s.conversation.messages) {
          if (m.isVoice) phases.add((m.voice!.uploadPhase, m.status));
        }
      });
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(() => transport.sent.isNotEmpty);
      await sub.cancel();
      expect(
        phases,
        contains((VoiceUploadPhase.waitingNetwork, MessageStatus.pending)),
      );
      expect(api.uploads, hasLength(2));
    });

    test('cancel during upload removes the bubble; nothing is sent', () async {
      api.hold = Completer<void>();
      final bloc = await start();
      bloc.add(const ChatVoiceMessageSent(_rec));
      await waitFor(
        () => bloc.state.conversation.messages.any((m) => m.isVoice),
      );
      bloc.add(ChatVoiceMessageDiscarded(voiceOf(bloc).voice!.localId!));
      await waitFor(
        () => !bloc.state.conversation.messages.any((m) => m.isVoice),
      );
      api.hold!.complete();
      await settle(100);
      expect(transport.sent, isEmpty);
    });

    test('not granted by default (server switch off)', () async {
      final bloc = await start();
      expect(bloc.voiceMessagesGranted, isFalse);
    });
  });

  group('history', () {
    StarSphereMessage stored(List<Map<String, Object?>> parts, String text) =>
        StarSphereMessage(
          id: 'msg_U1',
          role: 'user',
          text: text,
          channel: 'chat',
          parts: parts,
          createdAt: DateTime.utc(2026, 11, 30),
        );

    test('voice_message part → a voice row (even without a transcript)', () {
      final row = StarSphereClient.historyRow(
        stored([
          {
            'type': 'voice_message',
            'asset_id': 'ast_1',
            'duration_ms': 4000,
            'status': 'failed',
            'error_code': 'voice_transcript_empty',
          },
        ], ''),
      )!;
      expect(row.voice!.assetId, 'ast_1');
      expect(row.voice!.status, VoiceTranscriptStatus.failed);
    });

    test('deleted_asset: a voice row only when known locally', () {
      final parts = [
        {'type': 'text', 'text': 'hi'},
        {'type': 'deleted_asset'},
      ];
      expect(StarSphereClient.historyRow(stored(parts, 'hi'))!.voice, isNull);
      final row = StarSphereClient.historyRow(
        stored(parts, 'hi'),
        voiceNote: (id) =>
            const VoiceMessagePart(durationMs: 4000, peaks: [0.5, 1]),
      )!;
      expect(row.voice!.deleted, isTrue);
      expect(row.voice!.peaks, [0.5, 1]);
      expect(row.text, 'hi');
    });
  });
}
