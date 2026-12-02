// interaction/v1 events travel from the chat's session stream to
// StarSphereClient.interactions, which binds to the session's granted
// capabilities and closes everything when the session ends.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

/// A transport whose session grants [granted] and whose events the test
/// pushes.
final class _Transport implements ChatTransport {
  _Transport(this.granted);

  final Set<String> granted;
  final StreamController<ConversationEvent> _events =
      StreamController<ConversationEvent>.broadcast();
  int _seq = 0;

  void push(String type, Map<String, Object?> fields) {
    final e = ConversationEvent.tryParse({
      'type': type,
      'event_id': 'e${++_seq}',
      'session_id': 'ses_w',
      'sequence': _seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      ...fields,
    });
    _events.add(e!);
  }

  @override
  Future<SessionHandle> startSession({
    required SessionCredential credential,
    required Set<NexaCapability> requestedCapabilities,
    required String languageTag,
    Map<String, String> clientMetadata = const {},
    List<String> clientTools = const [],
    String? conversationId,
  }) async => SessionHandle(
    sessionId: const SessionId('ses_w'),
    expiresAt: DateTime.now().add(const Duration(hours: 1)),
    grantedCapabilities: requestedCapabilities,
    grantedCapabilityTokens: granted,
  );

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) => _events.stream;

  @override
  Future<void> sendMessage(
    SessionId sessionId,
    OutgoingMessage message,
  ) async {}

  @override
  Future<void> submitToolAction(SessionId sessionId, ToolAction action) async {}

  @override
  Future<void> reportPermissionResult(
    SessionId sessionId, {
    required String requestId,
    required bool granted,
  }) async {}

  @override
  Future<void> cancelMessage(SessionId sessionId, MessageId messageId) async {}

  @override
  Future<void> endSession(SessionId sessionId) async {}

  @override
  Future<void> dispose() async => _events.close();
}

Map<String, Object?> _presented(String id) => {
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': 1,
  'kind': 'proposal',
  'state': 'presented',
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
  Future<(StarSphereClient, _Transport, StarSphereChat)> open(
    Set<String> granted,
  ) async {
    final transport = _Transport(granted);
    final client = await initMockClient(
      transport: transport,
      config: testConfig().copyWith(
        interactions: StarSphereInteractionsConfig.all,
      ),
    );
    final chat = client.createChat();
    await waitFor(() => client.interactions.sessionId == 'ses_w');
    // The subscription is opened once the session is up.
    await settle();
    return (client, transport, chat);
  }

  test('granted: presented and updated events reach the controller, '
      'session end closes them', () async {
    final (client, transport, chat) = await open(const {
      'textChat',
      'toolCalling',
      'interactions',
      'interactions.proposal/1',
    });
    expect(client.interactions.enabled, isTrue);
    transport
      ..push('tool_call_progress', {
        'tool_call_id': 'tc_1',
        'tool': 'shop.place_order',
        'state': 'acknowledged',
        'message': {'en': 'Preparing your order…'},
      })
      ..push('interaction_presented', _presented('itx_W0000001'));
    await waitFor(() => client.interactions.interactions.isNotEmpty);
    expect(client.interactions.progressMessages.keys, ['tc_1']);
    transport.push('interaction_updated', {
      'interaction_id': 'itx_W0000001',
      'tool_call_id': 'tc_1',
      'revision': 1,
      'state': 'rejected',
      'reason': 'user_rejected',
    });
    await waitFor(
      () =>
          client.interactions.interaction('itx_W0000001')!.view.state ==
          InteractionState.rejected,
    );
    transport
      ..push('interaction_presented', _presented('itx_W0000002'))
      ..push('session_ended', {'reason': 'user_ended'});
    await waitFor(
      () =>
          client.interactions.interaction('itx_W0000002')?.view.state ==
          InteractionState.cancelled,
    );
    expect(client.interactions.progressMessages, isEmpty);
    await chat.close();
    await client.dispose();
  });

  test('not granted: interaction events are not rendered', () async {
    final (client, transport, chat) = await open(const {
      'textChat',
      'toolCalling',
    });
    expect(client.interactions.enabled, isFalse);
    transport.push('interaction_presented', _presented('itx_W0000001'));
    await settle();
    expect(client.interactions.interactions, isEmpty);
    await chat.close();
    await client.dispose();
  });
}
