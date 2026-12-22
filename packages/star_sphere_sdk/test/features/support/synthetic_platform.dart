// SYNTHETIC platform for late-result tests: a local HTTP server with the
// published labeeb.sdk/1 routes the chat uses. It keeps the rules that
// matter here: `DELETE /sessions/{id}` cancels the session's open tool calls
// and closes its interactions, at most five sessions are open per user, and
// a message is stored in the conversation under the id its event names.
// Nothing here is a live run.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../../helpers.dart';

final Map<String, Object?> delayedJob =
    (jsonDecode(File('test/fixtures/delayed_job/job.json').readAsStringSync())
            as Map)
        .cast<String, Object?>();

final class _Session {
  _Session(this.id, this.conversation);
  final String id;
  final String conversation;
  final List<Map<String, Object?>> events = [];
  bool ended = false;
}

final class SyntheticPlatform {
  late final HttpServer _server;
  final sessions = <String, _Session>{};
  final conversations = <String, List<Map<String, Object?>>>{};
  final calls = <String, Map<String, Object?>>{};
  final interactions = <String, Map<String, Object?>>{};
  final List<String> requests = [];
  final List<Object?> answers = [];

  /// Every request fails while set (no connection).
  bool offline = false;

  /// History pages leave this message out: the server announced it before
  /// it was stored (seen live on 2026-12-22, for some seconds).
  String? notStoredYet;

  /// When the open slow turn started: its reply is dated by it, and so is
  /// the conversation's row (seen live on 2026-12-22).
  String? _startedAt;
  int _n = 0;
  DateTime _time = DateTime.now().toUtc().subtract(const Duration(hours: 1));

  Uri get base => Uri.parse('http://127.0.0.1:${_server.port}');
  List<String> get openSessions => [
    for (final s in sessions.values)
      if (!s.ended) s.id,
  ];
  int count(String request) => requests.where((r) => r == request).length;
  List<String> matching(String part) => [
    for (final r in requests)
      if (r.contains(part)) r,
  ];

  String tick() =>
      (_time = _time.add(const Duration(seconds: 5))).toIso8601String();

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((r) => unawaited(_handle(r)));
  }

  Future<void> stop() => _server.close(force: true);

  void addConversation(String id) => conversations[id] = [];

  void emit(
    String session,
    String type,
    Map<String, Object?> fields, {
    String? at,
    int? sequence,
  }) {
    final s = sessions[session]!;
    s.events.add({
      'type': type,
      'event_id': 'evt_${++_n}',
      'session_id': session,
      'sequence': sequence ?? s.events.length + 1,
      'occurred_at': at ?? tick(),
      ...fields,
    });
  }

  void store(
    String conversation,
    String id,
    String role,
    String text, {
    List<Map<String, Object?>> parts = const [],
    String? session,
    String? at,
  }) {
    final list = conversations[conversation]!;
    list.add({
      'id': id,
      'role': role,
      'text': text,
      'seq': list.length + 1,
      'channel': 'chat',
      'parts': parts,
      'created_at': at ?? tick(),
      'session_id': ?session,
    });
  }

  Map<String, Object?> _call(String status, {Object? result}) => {
    'tool_call_id': delayedJob['tool_call_id'],
    'tool': delayedJob['tool'],
    'side': 'server',
    'arguments': <String, Object?>{},
    'status': status,
    'approval_required': false,
    'result': result,
    'error': null,
    'asynchronous': true,
  };

  /// The user's message was accepted; the job runs in the background and
  /// the foreground turn is over.
  void acceptJob(String session) {
    final s = sessions[session]!;
    final id = delayedJob['tool_call_id']! as String;
    calls[id] = _call('running')..['_session'] = session;
    emit(session, 'tool_call_requested', _call('running'));
    final msg = 'msg_ack_${++_n}';
    final at = tick();
    final text = delayedJob['accepted_reply']! as String;
    emit(session, 'assistant_message_started', {'message_id': msg}, at: at);
    emit(session, 'assistant_message_completed', {
      'message_id': msg,
      'finish_reason': 'stop',
      'full_text': text,
    });
    store(
      s.conversation,
      msg,
      'assistant',
      text,
      session: session,
      at: at,
      parts: [
        {
          'type': 'tool_request',
          'tool_call_id': id,
          'name': delayedJob['tool'],
          'arguments': <String, Object?>{},
        },
      ],
    );
  }

  /// The reply started and its tool runs: the turn is still open.
  void startSlowTurn(String session) {
    final id = delayedJob['tool_call_id']! as String;
    calls[id] = {..._call('running'), 'asynchronous': false}
      ..['_session'] = session;
    emit(session, 'assistant_message_started', {
      'message_id': delayedJob['final_message_id'],
    }, at: _startedAt = tick());
    emit(session, 'tool_call_requested', {
      ..._call('running'),
      'asynchronous': false,
    });
  }

  /// The job ends: its outcome is stored once and, while the session is
  /// open, its events are sent. False when the job was cancelled.
  bool finishJob({bool events = true}) {
    final id = delayedJob['tool_call_id']! as String;
    final call = calls[id]!;
    if (call['status'] != 'running') return false;
    final session = sessions[call['_session']]!;
    calls[id] = _call('succeeded', result: {'ok': true})
      ..['_session'] = session.id;
    final msg = delayedJob['final_message_id']! as String;
    final text = delayedJob['final_answer']! as String;
    final at = _startedAt ?? tick();
    store(
      session.conversation,
      msg,
      'assistant',
      text,
      session: session.id,
      at: at,
    );
    if (events && !session.ended) {
      emit(session.id, 'tool_call_completed', _call('succeeded'));
      emit(session.id, 'assistant_message_started', {
        'message_id': msg,
      }, at: at);
      emit(session.id, 'assistant_message_completed', {
        'message_id': msg,
        'finish_reason': 'stop',
        'full_text': text,
      });
    }
    return true;
  }

  /// The job ends without an answer: the call failed, the turn is over.
  void failSlowTurn(String session) {
    final id = delayedJob['tool_call_id']! as String;
    calls[id] = {..._call('failed'), 'asynchronous': false}
      ..['_session'] = session;
    final error = {'code': 'provider_unavailable', 'message': 'x'};
    calls[id]!['error'] = error;
    emit(session, 'tool_call_failed', {..._call('failed'), 'error': error});
    emit(session, 'message_failed', {
      'message_id': delayedJob['final_message_id'],
      'error': error,
    });
  }

  void ask(String session, Map<String, Object?> view) {
    interactions[view['interaction_id']! as String] = {
      ...view,
      '_session': session,
    };
    emit(session, 'interaction_presented', view);
  }

  Future<void> _handle(HttpRequest request) async {
    final text = await utf8.decodeStream(request);
    final body = text.isEmpty ? null : jsonDecode(text);
    final seg = request.uri.pathSegments;
    requests.add('${request.method} ${request.uri.path}');
    if (offline) {
      final socket = await request.response.detachSocket(writeHeaders: false);
      socket.destroy();
      return;
    }
    var (status, json) = await _route(request, seg, body);
    if (json is Map && json.containsKey('_session')) {
      json = {...json}..remove('_session');
    }
    try {
      request.response
        ..statusCode = status
        ..headers.contentType = ContentType.json;
      if (status != 204) request.response.write(jsonEncode(json));
      await request.response.close();
    } on Object {
      // The client went away.
    }
  }

  (int, Object?) _error(int status, String code) => (
    status,
    {
      'error': {'code': code, 'message': code, 'retryable': false},
    },
  );

  Future<(int, Object?)> _route(
    HttpRequest r,
    List<String> seg,
    Object? body,
  ) async {
    final path = seg.skip(2).toList(); // v1/sdk
    final q = r.uri.queryParameters;
    switch (path) {
      case ['tools']:
        return (200, {'enabled': true, 'tools': <Object?>[]});
      case ['conversations'] when r.method == 'POST':
        final id = 'cnv_${++_n}';
        addConversation(id);
        return (201, {'id': id, 'kind': 'chat', 'message_count': 0});
      case ['conversations']:
        final items = [
          for (final MapEntry(:key, :value) in conversations.entries)
            if (value.isNotEmpty) _conversation(key),
        ]..sort((a, b) => '${b['updated_at']}'.compareTo('${a['updated_at']}'));
        return (200, {'items': items, 'next_cursor': null});
      case ['conversations', final id, ...] when !conversations.containsKey(id):
        return _error(404, 'conversation_not_found');
      case ['conversations', final id]:
        return (200, _conversation(id));
      case ['conversations', final id, 'messages']:
        return (
          200,
          {
            'items': [
              for (final m in conversations[id]!)
                if (m['id'] != notStoredYet) m,
            ],
            'next_before': null,
          },
        );
      case ['sessions'] when r.method == 'POST':
        if (openSessions.length >= 5) return _error(429, 'rate_limited');
        final cid = (body! as Map)['conversation_id'] as String?;
        if (cid != null && !conversations.containsKey(cid)) {
          return _error(404, 'conversation_not_found');
        }
        final id = 'ses_${++_n}';
        sessions[id] = _Session(id, cid ?? 'none');
        final expires = DateTime.now().toUtc().add(const Duration(hours: 1));
        emit(id, 'session_started', {'expires_at': expires.toIso8601String()});
        return (
          201,
          {
            'session_id': id,
            'expires_at': expires.toIso8601String(),
            'granted_capabilities': [
              'textChat',
              'toolCalling',
              'interactions',
              'interactions.proposal/1',
              'interactions.form/1',
              'interactions.form/2',
            ],
            'last_sequence': 0,
            'conversation_id': cid,
          },
        );
      case ['sessions', final id, ...] when !sessions.containsKey(id):
        return _error(404, 'session_not_found');
      case ['sessions', final id] when r.method == 'DELETE':
        // The published rule: ending the session cancels its open calls.
        endSession(id);
        return (204, null);
      case ['sessions', final id, 'events']:
        final s = sessions[id]!;
        final after = int.parse(q['after'] ?? '0');
        for (var i = 0; i < 20; i++) {
          final events = [
            for (final e in s.events)
              if ((e['sequence']! as int) > after) e,
          ];
          if (events.isNotEmpty || s.ended || offline) {
            return (
              200,
              {
                'events': events,
                'cursor': s.events.isEmpty ? after : s.events.last['sequence'],
                'done': s.ended,
              },
            );
          }
          await Future<void>.delayed(const Duration(milliseconds: 5));
        }
        return (200, {'events': <Object?>[], 'cursor': after});
      case ['sessions', final id, 'messages']:
        final s = sessions[id]!;
        if (s.ended) return _error(410, 'session_ended');
        final b = body! as Map;
        final msg = 'msg_u_${++_n}';
        final at = tick();
        emit(id, 'user_message_accepted', {
          'message_id': msg,
          'client_message_id': b['client_message_id'],
        }, at: at);
        store(s.conversation, msg, 'user', '${b['text']}', session: id, at: at);
        return (202, {'message_id': msg, 'status': 'accepted'});
      case ['sessions', _, 'tool-calls', final tc]:
        final c = calls[tc];
        return c == null ? _error(404, 'tool_call_not_found') : (200, c);
      case ['sessions', final id, 'interactions']:
        return (
          200,
          {
            'interactions': [
              for (final v in interactions.values)
                if (v['_session'] == id && v['state'] == 'presented')
                  {...v}..remove('_session'),
            ],
          },
        );
      case ['sessions', final id, 'interactions', final itx, 'answer']:
        if (sessions[id]!.ended) return _error(410, 'session_ended');
        answers.add(body);
        return (
          200,
          interactions[itx] = {
            ...interactions[itx]!,
            'state': 'approved',
            'answerable': <String>[],
          },
        );
      default:
        return _error(404, 'not_found');
    }
  }

  void endSession(String id) {
    final s = sessions[id]!..ended = true;
    for (final c in calls.values) {
      if (c['_session'] == id && c['status'] == 'running') {
        c['status'] = 'cancelled';
      }
    }
    for (final v in interactions.values) {
      if (v['_session'] == id && v['state'] == 'presented') {
        v['state'] = 'cancelled';
      }
    }
    s.events.add({
      'type': 'session_ended',
      'event_id': 'evt_${++_n}',
      'session_id': id,
      'sequence': s.events.length + 1,
      'occurred_at': tick(),
      'reason': 'expired',
    });
  }

  Map<String, Object?> _conversation(String id) {
    final m = conversations[id]!;
    final at = m.isEmpty
        ? tick()
        : m.last['role'] == 'user' && _startedAt != null
        ? _startedAt
        : m.last['created_at'];
    return {
      'id': id,
      'title': id,
      'kind': 'chat',
      'message_count': m.length,
      'created_at': at,
      'updated_at': at,
      'last_message_at': at,
    };
  }
}

/// A client over HTTP to [platform], with this account's device stores.
Future<StarSphereClient> syntheticClient(
  SyntheticPlatform platform, {
  StarSphereSessionStore? sessionStore,
  StarSphereChatCache? chatCache,
  StarSpherePendingStore? pendingStore,
  NexaDiagnostics? diagnostics,
}) => StarSphere.initialize(
  config: testConfig(
    gateway: platform.base,
    delivery: NexaEventDelivery.longPolling,
  ).copyWith(interactions: StarSphereInteractionsConfig.all),
  auth: MockAuthProvider(),
  overrides: NexaOverrides(diagnostics: diagnostics),
  history: NexaHistoryOptions(cache: InMemoryHistoryStore()),
  clientTools: NexaClientToolOptions(
    mediaStore: NexaMediaStore(
      root: Directory('${Directory.systemTemp.path}/synthetic_media'),
    ),
  ),
  sessionStore: sessionStore,
  chatCache: chatCache,
  pendingStore: pendingStore,
);
