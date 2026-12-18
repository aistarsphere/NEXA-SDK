// AUTH-11: SDK log lines carry an error code or type, never the exception
// text (it holds the gateway's `error.message` or a Dart error verbatim).
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

const _serverText = 'SERVER-SUPPLIED-TEXT-4471';
const _handlerText = 'HANDLER-ERROR-TEXT-9920';

/// The mock, except that ending a session and reporting a permission fail
/// with a gateway error carrying [_serverText].
final class _FailingTransport implements ChatTransport {
  final MockChatTransport inner = fastMock();

  static const _error = ServerException(statusCode: 500, message: _serverText);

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
    clientMetadata: clientMetadata,
    clientTools: clientTools,
    conversationId: conversationId,
  );

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) => inner.events(sessionId, afterSequence: afterSequence);

  @override
  Future<void> sendMessage(SessionId sessionId, OutgoingMessage message) =>
      inner.sendMessage(sessionId, message);

  @override
  Future<void> submitToolAction(SessionId sessionId, ToolAction action) =>
      inner.submitToolAction(sessionId, action);

  @override
  Future<void> reportPermissionResult(
    SessionId sessionId, {
    required String requestId,
    required bool granted,
  }) async => throw _error;

  @override
  Future<void> cancelMessage(SessionId sessionId, MessageId messageId) =>
      inner.cancelMessage(sessionId, messageId);

  @override
  Future<void> endSession(SessionId sessionId) async => throw _error;

  @override
  Future<void> dispose() => inner.dispose();
}

final class _ThrowingPermissions implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async =>
      throw StateError(_handlerText);
}

void main() {
  late MemoryNexaLogger logger;
  late StarSphereClient client;

  setUp(() async {
    logger = MemoryNexaLogger();
    client = await initMockClient(
      transport: _FailingTransport(),
      permissions: _ThrowingPermissions(),
      logger: logger,
    );
  });

  tearDown(() => client.dispose());

  String line(String marker) =>
      logger.lines.singleWhere((l) => l.contains(marker));

  void expectNoErrorText() {
    final all = logger.lines.join('\n');
    expect(all, isNot(contains(_serverText)));
    expect(all, isNot(contains(_handlerText)));
  }

  test('endSession failure: the error code only', () async {
    await client.startSession();
    await client.endSession();
    expect(line('endSession failed'), endsWith('endSession failed: server'));
    expectNoErrorText();
  });

  test('permission handler / report failures: type and code only', () async {
    final bloc = client.injector<ChatBloc>()..add(const ChatStarted());
    await settle();
    bloc.add(const ChatMessageSent('turn on the mic'));
    await settle(60);
    final pending = bloc.state.conversation.pendingPermissions.single;
    bloc.add(
      ChatPermissionAnswered(requestId: pending.requestId, proceed: true),
    );
    await settle();
    expect(line('permission handler threw'), endsWith('threw: StateError'));
    expect(line('reportPermissionResult failed'), endsWith('failed: server'));
    expectNoErrorText();
    await bloc.close();
  });
}
