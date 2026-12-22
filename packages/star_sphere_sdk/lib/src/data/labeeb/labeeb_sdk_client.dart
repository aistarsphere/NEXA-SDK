import 'dart:async';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:meta/meta.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/data/network/gateway_scope.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_api.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_message_api.dart';

/// REST surface of contract `labeeb.sdk/1` beyond the chat event stream:
/// conversations and history, attachments, the tool catalogue and the
/// tool-call lifecycle, preferences and data deletion.
///
/// Uses the SDK's [Dio] (bearer `nxs_` token, `X-Nexa-App-Id`,
/// `X-Nexa-Sdk-Version`, installation id). Every failure is a mapped
/// `NexaException`; the gateway's `error.code` is kept, never guessed.
final class StarSphereSdkClient
    implements StarSphereInteractionApi, StarSphereVoiceMessageApi {
  StarSphereSdkClient(this._dio);

  final Dio _dio;

  Future<T> _call<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on Object catch (e) {
      throw mapError(e);
    }
  }

  /// An id as one path segment (ids come from the server and the model).
  static String _s(String id) => GatewayScope.segment(id);

  Map<String, Object?> _map(Object? v) =>
      v is Map ? v.cast<String, Object?>() : const {};

  // ------------------------------------------------------------ contract

  /// `GET /v1/sdk/contract` (unauthenticated document).
  Future<Map<String, Object?>> contract() => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/contract');
    return _map(r.data);
  });

  // ---------------------------------------------------------------- tools

  /// `GET /v1/sdk/tools` (scope `tools:use`).
  Future<StarSphereToolCatalogue> tools() => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/tools');
    final j = _map(r.data);
    return StarSphereToolCatalogue(
      enabled: j['enabled'] == true,
      tools: [
        for (final t in (j['tools'] as List?) ?? const [])
          if (t is Map && t['name'] is String)
            StarSphereToolEntry.fromJson(t.cast<String, Object?>()),
      ],
    );
  });

  String _tc(String sessionId, String toolCallId) =>
      '/v1/sdk/sessions/${_s(sessionId)}/tool-calls/${_s(toolCallId)}';

  NexaToolCall _toolCall(Object? data, String id) =>
      NexaToolCall.fromJson({'tool_call_id': id, ..._map(data)}) ??
      (throw const ContractViolationException('tool call missing'));

  /// `GET .../tool-calls/{id}` (also returns `result.ui`).
  Future<NexaToolCall> toolCall(String sessionId, String toolCallId) =>
      _call(() async {
        final r = await _dio.get<Object?>(_tc(sessionId, toolCallId));
        return _toolCall(r.data, toolCallId);
      });

  /// `POST .../approval {granted}`. For a reviewed proposal (interaction/v1
  /// Draft 4) also the revision the user saw, from the call's
  /// `result.interaction`: `interaction_id`, `revision`, `payload_version`
  /// (a mismatch is 409 `stale_revision`).
  Future<NexaToolCall> approve(
    String sessionId,
    String toolCallId, {
    required bool granted,
    String? interactionId,
    int? revision,
    String? payloadVersion,
  }) => _call(() async {
    final r = await _dio.post<Object?>(
      '${_tc(sessionId, toolCallId)}/approval',
      data: {
        'granted': granted,
        'interaction_id': ?interactionId,
        'revision': ?revision,
        'payload_version': ?payloadVersion,
      },
    );
    return _toolCall(r.data, toolCallId);
  });

  /// `POST .../result` with `{result}` or `{error}`; accepted once.
  Future<NexaToolCall> answer(
    String sessionId,
    String toolCallId,
    NexaToolCallAnswer answer,
  ) => _call(() async {
    final r = await _dio.post<Object?>(
      '${_tc(sessionId, toolCallId)}/result',
      data: answer.toJson(),
    );
    return _toolCall(r.data, toolCallId);
  });

  /// `POST .../cancel` (also cancels the GPU job of a long call).
  Future<void> cancelToolCall(String sessionId, String toolCallId) =>
      _call(() => _dio.post<Object?>('${_tc(sessionId, toolCallId)}/cancel'));

  // --------------------------------------------------------- interactions

  String _itx(String sessionId) =>
      '/v1/sdk/sessions/${_s(sessionId)}/interactions';

  /// Interaction routes: a gateway refusal becomes a
  /// [StarSphereInteractionException] with its `code`, `retryable`,
  /// `issues` and `retry_after_seconds`; a timeout is [StarSphereInteractionException.timeout].
  Future<T> _itxCall<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on DioException catch (e) {
      switch (e.type) {
        case DioExceptionType.receiveTimeout:
          // Sent, no answer yet: the platform may still be working on it.
          // (A connect or send timeout never arrived: a plain failure.)
          throw const StarSphereInteractionException.timeout();
        case DioExceptionType.badResponse:
          final status = e.response?.statusCode;
          final data = e.response?.data;
          final err = data is Map ? data['error'] : null;
          if (err is Map && err['code'] is String) {
            throw StarSphereInteractionException(
              code: err['code'] as String,
              status: status,
              retryable: err['retryable'] == true,
              issues: InteractionIssue.listFrom(err['issues']),
              retryAfterSeconds: _retryAfterSeconds(
                err['retry_after_seconds'],
                e.response?.headers.value('retry-after'),
              ),
            );
          }
          if (status == 404) {
            throw const StarSphereInteractionException(
              code: 'interaction_not_found',
              status: 404,
            );
          }
          throw mapError(e);
        default:
          throw mapError(e);
      }
    } on Object catch (e) {
      throw mapError(e);
    }
  }

  /// `error.retry_after_seconds`, else a `Retry-After` header in seconds
  /// (an HTTP date is not read). Bounded to a day.
  static int? _retryAfterSeconds(Object? body, String? header) {
    final n = body is num ? body.ceil() : int.tryParse(header?.trim() ?? '');
    if (n == null || n < 0) return null;
    return n > 86400 ? 86400 : n;
  }

  InteractionView _view(Object? data) =>
      InteractionView.tryParse(data) ??
      (throw const ContractViolationException('interaction view missing'));

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) =>
      _itxCall(() async {
        final r = await _dio.get<Object?>(
          _itx(sessionId),
          queryParameters: const {'open': 'true'},
        );
        final list = _map(r.data)['interactions'];
        return [
          if (list is List)
            for (final v in list) ?InteractionView.tryParse(v),
        ];
      });

  @override
  Future<InteractionView> interaction(String sessionId, String interactionId) =>
      _itxCall(() async {
        final r = await _dio.get<Object?>(
          '${_itx(sessionId)}/${_s(interactionId)}',
        );
        return _view(r.data);
      });

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) => _itxCall(() async {
    final r = await _dio.post<Object?>(
      '${_itx(sessionId)}/${_s(interactionId)}/answer',
      data: answer.toJson(),
      options: answer.action == InteractionAction.approve
          ? Options(receiveTimeout: starSphereApproveReceiveTimeout)
          : null,
    );
    return _view(r.data);
  });

  // -------------------------------------------------------- conversations

  /// `POST /v1/sdk/conversations` (idempotent per [clientRef]).
  Future<StarSphereConversation> createConversation({
    String? title,
    String kind = 'chat',
    String? clientRef,
  }) => _call(() async {
    final r = await _dio.post<Object?>(
      '/v1/sdk/conversations',
      data: {'title': ?title, 'kind': kind, 'client_ref': ?clientRef},
    );
    return StarSphereConversation.fromJson(_map(r.data));
  });

  /// `GET /v1/sdk/conversations` (newest activity first).
  Future<StarSphereConversationPage> conversations({
    String? cursor,
    int limit = 20,
    String? kind,
    String? installation,
  }) => _call(() async {
    final r = await _dio.get<Object?>(
      '/v1/sdk/conversations',
      queryParameters: {
        'limit': limit,
        'cursor': ?cursor,
        'kind': ?kind,
        'installation': ?installation,
      },
    );
    final j = _map(r.data);
    return StarSphereConversationPage([
      for (final c in (j['items'] as List?) ?? const [])
        if (c is Map)
          StarSphereConversation.fromJson(c.cast<String, Object?>()),
    ], nextCursor: j['next_cursor'] as String?);
  });

  Future<StarSphereConversation> conversation(String id) => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/conversations/${_s(id)}');
    return StarSphereConversation.fromJson(_map(r.data));
  });

  Future<StarSphereConversation> renameConversation(String id, String title) =>
      _call(() async {
        final r = await _dio.patch<Object?>(
          '/v1/sdk/conversations/${_s(id)}',
          data: {'title': title},
        );
        return StarSphereConversation.fromJson(_map(r.data));
      });

  /// Returns the server's `deleted` counts.
  Future<Map<String, int>> deleteConversation(String id) => _call(() async {
    final r = await _dio.delete<Object?>('/v1/sdk/conversations/${_s(id)}');
    return _counts(r.data);
  });

  /// `DELETE /v1/sdk/conversations[?kind=chat|voice]`.
  Future<Map<String, int>> clearConversations({String? kind}) =>
      _call(() async {
        final r = await _dio.delete<Object?>(
          '/v1/sdk/conversations',
          queryParameters: {'kind': ?kind},
        );
        return _counts(r.data);
      });

  Map<String, int> _counts(Object? data) {
    final d = _map(_map(data)['deleted']);
    return {
      for (final MapEntry(:key, :value) in d.entries)
        if (value is int) key: value,
    };
  }

  /// `GET /conversation-updates` (conversation-delivery/v1): the user's
  /// conversations with unread delivered messages, work that finishes later
  /// or a waiting question. A `404` means the platform does not offer it.
  Future<List<StarSphereConversationUpdate>> conversationUpdates() =>
      _call(() async {
        final r = await _dio.get<Object?>('/v1/sdk/conversation-updates');
        return [
          for (final i in (_map(r.data)['items'] as List?) ?? const [])
            if (i is Map)
              ?StarSphereConversationUpdate.tryParse(i.cast<String, Object?>()),
        ];
      });

  /// `POST /conversations/{id}/read`: the user has everything up to
  /// [upToMessageId] on screen. Returns the unread count that is left.
  Future<int> markRead(
    String conversationId, {
    required String upToMessageId,
  }) => _call(() async {
    final r = await _dio.post<Object?>(
      '/v1/sdk/conversations/${_s(conversationId)}/read',
      data: {'up_to_message_id': upToMessageId},
    );
    final n = _map(r.data)['unread_count'];
    return n is int ? n : 0;
  });

  /// Chronological page; [beforeSeq] pages to older messages.
  Future<StarSphereMessagePage> messages(
    String conversationId, {
    int limit = 50,
    int? beforeSeq,
  }) => _call(() async {
    final r = await _dio.get<Object?>(
      '/v1/sdk/conversations/${_s(conversationId)}/messages',
      queryParameters: {'limit': limit, 'before_seq': ?beforeSeq},
    );
    final j = _map(r.data);
    return StarSphereMessagePage([
      for (final m in (j['items'] as List?) ?? const [])
        if (m is Map) StarSphereMessage.fromJson(m.cast<String, Object?>()),
    ], nextBefore: j['next_before'] as int?);
  });

  /// Spoken turns of a call into the shared conversation (idempotent per
  /// `client_turn_id`). Returns `server_recorded`.
  Future<bool> reportVoiceTurns(
    String conversationId, {
    required String voiceSessionId,
    required List<StarSphereVoiceTurn> turns,
  }) => _call(() async {
    final r = await _dio.post<Object?>(
      '/v1/sdk/conversations/${_s(conversationId)}/voice-turns',
      data: {
        'voice_session_id': voiceSessionId,
        'turns': [for (final t in turns) t.toJson()],
      },
    );
    return _map(r.data)['server_recorded'] == true;
  });

  // --------------------------------------------------------------- assets

  /// Raw upload (`image/png|jpeg|webp`, `application/pdf`,
  /// `text/plain|markdown|csv`, `application/json`; 10 MB).
  ///
  /// [onProgress] receives the sent fraction (0..1); completing [cancel]
  /// aborts the upload (it then throws `CancelledException`).
  Future<NexaAssetRef> uploadAsset(
    String conversationId,
    Uint8List bytes, {
    required String mime,
    String? filename,
    void Function(double sent)? onProgress,
    Future<void>? cancel,
  }) => _call(() async {
    final token = cancel == null ? null : CancelToken();
    unawaited(cancel?.then((_) => token?.cancel()));
    final r = await _dio.post<Object?>(
      '/v1/sdk/conversations/${_s(conversationId)}/assets',
      // Chunked so the progress callback moves during the upload.
      data: Stream.fromIterable(_chunks(bytes)),
      cancelToken: token,
      onSendProgress: onProgress == null
          ? null
          : (sent, total) {
              final all = total > 0 ? total : bytes.length;
              if (all > 0) onProgress((sent / all).clamp(0.0, 1.0));
            },
      options: Options(
        contentType: mime,
        // Uploads only: a stalled link ends as the retryable timeout.
        sendTimeout: uploadSendTimeout(bytes.length),
        headers: {
          Headers.contentLengthHeader: bytes.length,
          'X-Nexa-Filename': ?filename,
        },
      ),
    );
    return NexaAssetRef.fromJson(_map(r.data)) ??
        (throw const ContractViolationException('asset missing'));
  });

  /// Send timeout of an upload of [bytes] bytes. The HTTP client applies it
  /// to the **whole** body (not to the gap between chunks), so it grows
  /// with the size: 60 s plus the time the body takes at 8 kB/s. A slow
  /// upload that keeps moving at that rate is never cut.
  @visibleForTesting
  static Duration uploadSendTimeout(int bytes) =>
      Duration(seconds: 60 + (bytes / (8 * 1024)).ceil());

  static Iterable<List<int>> _chunks(Uint8List bytes) sync* {
    const size = 32 * 1024;
    for (var i = 0; i < bytes.length; i += size) {
      yield Uint8List.sublistView(
        bytes,
        i,
        i + size > bytes.length ? bytes.length : i + size,
      );
    }
    if (bytes.isEmpty) yield bytes;
  }

  // ------------------------------------------------------ voice messages

  @override
  Future<String> uploadVoice(
    String conversationId,
    Uint8List wav, {
    void Function(double sent)? onProgress,
    Future<void>? cancel,
  }) async => (await uploadAsset(
    conversationId,
    wav,
    mime: 'audio/wav',
    filename: 'voice-message.wav',
    onProgress: onProgress,
    cancel: cancel,
  )).id;

  @override
  Future<Uint8List> voiceContent(String assetId) => assetContent(assetId);

  Future<NexaAssetRef> asset(String id) => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/assets/${_s(id)}');
    return NexaAssetRef.fromJson(_map(r.data)) ??
        (throw const ContractViolationException('asset missing'));
  });

  /// Asset bytes (never cached by the SDK beyond memory).
  Future<Uint8List> assetContent(String id) => _call(() async {
    final r = await _dio.get<List<int>>(
      '/v1/sdk/assets/${_s(id)}/content',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(r.data ?? const []);
  });

  Future<void> deleteAsset(String id) =>
      _call(() => _dio.delete<Object?>('/v1/sdk/assets/${_s(id)}'));

  // ---------------------------------------------------------- preferences

  Future<Map<String, Object?>> preferences() => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/me/preferences');
    return _map(_map(r.data)['preferences']);
  });

  /// Replaces all preferences (flat keys, ≤30, strings ≤200).
  Future<Map<String, Object?>> putPreferences(Map<String, Object?> p) =>
      _call(() async {
        final r = await _dio.put<Object?>(
          '/v1/sdk/me/preferences',
          data: {'preferences': p},
        );
        return _map(_map(r.data)['preferences']);
      });

  Future<void> deletePreferences() =>
      _call(() => _dio.delete<Object?>('/v1/sdk/me/preferences'));

  /// `GET /assistant`: the identity and appearance the company set for
  /// this application (data for the host to render in its own design).
  Future<StarSphereAssistantProfile> assistantProfile() => _call(() async {
    final r = await _dio.get<Object?>('/v1/sdk/assistant');
    return StarSphereAssistantProfile.fromJson(_map(r.data));
  });

  // -------------------------------------------------------- incoming calls

  /// voice-calls/v1 (draft.2): the user declined invitation [callId].
  /// Best effort, never throws: `true` when the gateway took it or the
  /// invitation had already ended (`410`); `false` on any other failure,
  /// including a gateway without the route (the invitation then expires).
  Future<bool> declineIncomingCall(String callId) async {
    try {
      await _dio.post<Object?>(
        '/v1/sdk/voice/invitations/${_s(callId)}/decline',
        data: const <String, Object?>{},
      );
      return true;
    } on DioException catch (e) {
      return e.response?.statusCode == 410;
    } on Object {
      return false;
    }
  }

  /// voice-calls/v1 (draft.2): registers this installation's push tokens so
  /// the platform can ring it. [platform] is `android` or `ios`; [tokens]
  /// maps a kind to its token: `fcm` (Android); `apns_voip` and `apns`
  /// (iOS: the regular token receives the background `call.cancel`). Call
  /// it after sign-in and whenever a token changes; the SDK token needs
  /// scope `push:register`. Best effort, never throws: `false` on any
  /// failure (including a gateway without the route). Tokens are never
  /// logged.
  Future<bool> registerPushTokens({
    required String installationId,
    required String platform,
    required Map<String, String> tokens,
  }) async {
    final list = [
      for (final e in tokens.entries)
        if (e.value.isNotEmpty) {'kind': e.key, 'token': e.value},
    ];
    if (list.isEmpty) return false;
    try {
      await _dio.put<Object?>(
        '/v1/sdk/push-tokens',
        data: {
          'installation_id': installationId,
          'platform': platform,
          'tokens': list,
        },
      );
      return true;
    } on Object {
      return false;
    }
  }

  /// voice-calls/v1 (draft.2): this installation stops ringing for the
  /// signed-in user. Call it before signing out. Best effort, never throws.
  Future<bool> unregisterPushTokens(String installationId) async {
    try {
      await _dio.delete<Object?>('/v1/sdk/push-tokens/${_s(installationId)}');
      return true;
    } on Object {
      return false;
    }
  }

  /// Everything this subject owns in this app.
  Future<Map<String, int>> deleteAssistantData() => _call(() async {
    final r = await _dio.delete<Object?>('/v1/sdk/me/assistant-data');
    return _counts(r.data);
  });
}

/// `GET /tools`.
@immutable
final class StarSphereToolCatalogue {
  const StarSphereToolCatalogue({required this.enabled, required this.tools});
  final bool enabled;
  final List<StarSphereToolEntry> tools;

  StarSphereToolEntry? operator [](String name) =>
      tools.where((t) => t.name == name).firstOrNull;
}

@immutable
final class StarSphereToolEntry {
  const StarSphereToolEntry({
    required this.name,
    required this.available,
    this.unavailableReason,
    this.side,
    this.group,
    this.raw = const {},
  });

  factory StarSphereToolEntry.fromJson(Map<String, Object?> j) =>
      StarSphereToolEntry(
        name: j['name']! as String,
        available: j['available'] == true,
        unavailableReason: j['unavailable_reason'] as String?,
        side: j['side'] as String?,
        group: j['group'] as String?,
        raw: j,
      );

  final String name;
  final bool available;

  /// `availability.tool_unavailable_reasons` (open).
  final String? unavailableReason;
  final String? side;
  final String? group;
  final Map<String, Object?> raw;
}

/// A server-owned conversation.
@immutable
final class StarSphereConversation {
  const StarSphereConversation({
    required this.id,
    this.title,
    this.titleSource,
    this.kind = 'chat',
    this.messageCount = 0,
    this.createdAt,
    this.updatedAt,
    this.lastMessageAt,
    this.activeSessionId,
    this.latestSessionId,
  });

  factory StarSphereConversation.fromJson(Map<String, Object?> j) {
    DateTime? at(String k) =>
        j[k] is String ? DateTime.tryParse(j[k]! as String) : null;
    final sessions = j['sessions'] is Map
        ? (j['sessions']! as Map).cast<String, Object?>()
        : const <String, Object?>{};
    return StarSphereConversation(
      id: j['id']! as String,
      title: j['title'] as String?,
      titleSource: j['title_source'] as String?,
      kind: j['kind'] as String? ?? 'chat',
      messageCount: j['message_count'] is int ? j['message_count']! as int : 0,
      createdAt: at('created_at'),
      updatedAt: at('updated_at'),
      lastMessageAt: at('last_message_at'),
      activeSessionId: sessions['active'] as String?,
      latestSessionId: sessions['latest'] as String?,
    );
  }

  final String id;
  final String? title;

  /// `auto|user`.
  final String? titleSource;
  final String kind;
  final int messageCount;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final DateTime? lastMessageAt;

  /// For resume (`GET /conversations/{id}` only).
  final String? activeSessionId;
  final String? latestSessionId;
}

/// One item of `GET /conversation-updates`.
@immutable
final class StarSphereConversationUpdate {
  const StarSphereConversationUpdate({
    required this.conversationId,
    this.unreadCount = 0,
    this.questionWaiting = false,
    this.pendingToolCalls = const [],
  });

  static StarSphereConversationUpdate? tryParse(Map<String, Object?> j) {
    final id = j['conversation_id'];
    if (id is! String || id.isEmpty) return null;
    final unread = j['unread_count'];
    return StarSphereConversationUpdate(
      conversationId: id,
      unreadCount: unread is int && unread > 0 ? unread : 0,
      questionWaiting: j['question_waiting'] == true,
      pendingToolCalls: [
        for (final p in (j['pending'] as List?) ?? const [])
          if (p is Map && p['tool_call_id'] is String)
            p['tool_call_id'] as String,
      ],
    );
  }

  final String conversationId;

  /// Delivered messages the user has not read, on any device. Ordinary
  /// replies are not counted.
  final int unreadCount;
  final bool questionWaiting;

  /// Calls whose outcome is still to come.
  final List<String> pendingToolCalls;
}

@immutable
final class StarSphereConversationPage {
  const StarSphereConversationPage(this.items, {this.nextCursor});
  final List<StarSphereConversation> items;
  final String? nextCursor;
}

/// A stored message (`role`, `text`, typed `parts`, `seq`).
@immutable
final class StarSphereMessage {
  const StarSphereMessage({
    required this.id,
    required this.role,
    required this.text,
    this.seq,
    this.channel,
    this.status,
    this.parts = const [],
    this.createdAt,
    this.sessionId,
  });

  factory StarSphereMessage.fromJson(Map<String, Object?> j) =>
      StarSphereMessage(
        id: j['id'] as String? ?? '',
        role: j['role'] as String? ?? 'assistant',
        text: j['text'] as String? ?? '',
        seq: j['seq'] as int?,
        channel: j['channel'] as String?,
        status: j['status'] as String?,
        parts: [
          for (final p in (j['parts'] as List?) ?? const [])
            if (p is Map) p.cast<String, Object?>(),
        ],
        createdAt: j['created_at'] is String
            ? DateTime.tryParse(j['created_at']! as String)
            : null,
        sessionId: j['session_id'] as String?,
      );

  final String id;

  /// `user|assistant` (others shown as assistant-side system text).
  final String role;
  final String text;
  final int? seq;

  /// `chat|voice`.
  final String? channel;
  final String? status;

  /// `contract.message_parts`: text, image, file, tool_request,
  /// tool_result, tool_error, ui_event, deleted_asset.
  final List<Map<String, Object?>> parts;
  final DateTime? createdAt;

  /// The chat session the message was exchanged in (`ses_*`): where its
  /// tool calls are read (`GET /sessions/{id}/tool-calls/{tc}`).
  final String? sessionId;

  bool get fromUser => role == 'user';

  /// The `delivery` of a message that arrived by itself
  /// (conversation-delivery/v1); null for an ordinary message.
  Map<String, Object?>? get delivery {
    for (final p in parts) {
      if (p['delivery'] case final Map<Object?, Object?> d) {
        return d.cast<String, Object?>();
      }
    }
    return null;
  }

  /// The server's shape (round-trips through [StarSphereMessage.fromJson]).
  Map<String, Object?> toJson() => {
    'id': id,
    'role': role,
    'text': text,
    'seq': ?seq,
    'channel': ?channel,
    'status': ?status,
    if (parts.isNotEmpty) 'parts': parts,
    if (createdAt != null) 'created_at': createdAt!.toUtc().toIso8601String(),
    'session_id': ?sessionId,
  };
}

@immutable
final class StarSphereMessagePage {
  const StarSphereMessagePage(this.items, {this.nextBefore});
  final List<StarSphereMessage> items;

  /// Pass as `before_seq` for older messages; null at the start.
  final int? nextBefore;
}

@immutable
final class StarSphereVoiceTurn {
  const StarSphereVoiceTurn({
    required this.role,
    required this.text,
    required this.clientTurnId,
  });
  final String role;
  final String text;
  final String clientTurnId;

  Map<String, Object?> toJson() => {
    'role': role,
    'text': text,
    'client_turn_id': clientTurnId,
  };
}

/// `GET /assistant`. Unset values are null; the host keeps its own
/// defaults for them. Only an https logo and a `#RRGGBB` colour are kept.
@immutable
final class StarSphereAssistantProfile {
  const StarSphereAssistantProfile({
    required this.applicationId,
    this.applicationName,
    this.environment,
    this.assistantName,
    this.accentColor,
    this.logoUrl,
    this.welcomeMessage,
  });

  factory StarSphereAssistantProfile.fromJson(Map<String, Object?> j) {
    final a = j['assistant'] is Map
        ? (j['assistant']! as Map).cast<String, Object?>()
        : const <String, Object?>{};
    String? text(Object? v) => v is String && v.trim().isNotEmpty ? v : null;
    final color = text(a['accent_color']);
    final logo = text(a['logo_url']);
    return StarSphereAssistantProfile(
      applicationId: j['application_id'] as String? ?? '',
      applicationName: text(j['application_name']),
      environment: text(j['environment']),
      assistantName: text(a['assistant_name']),
      accentColor: color != null && RegExp(r'^#[0-9A-Fa-f]{6}$').hasMatch(color)
          ? int.parse('FF${color.substring(1)}', radix: 16)
          : null,
      logoUrl: logo != null && isHttpsUrl(logo) ? Uri.parse(logo) : null,
      welcomeMessage: text(a['welcome_message']),
    );
  }

  final String applicationId;
  final String? applicationName;

  /// `dev|staging|prod`.
  final String? environment;
  final String? assistantName;

  /// ARGB, e.g. for `Color(accentColor!)`.
  final int? accentColor;
  final Uri? logoUrl;
  final String? welcomeMessage;
}
