// K: a new call right after the previous one ended (its DELETE still in
// flight) starts cleanly and receives its own interactions: the late end
// of the first call never closes the second call's tool session.
import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Allow implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

const _granted = ['interactions', 'interactions.cards/1'];

/// The chat mock, with the streams of the calls' tool sessions in the
/// test's hands.
final class _Transport implements ChatTransport {
  final inner = fastMock();
  final follows = <String>[];
  final streams = <String, StreamController<ConversationEvent>>{};

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) {
    if (!sessionId.value.startsWith('ses_tools_')) {
      return inner.events(sessionId, afterSequence: afterSequence);
    }
    follows.add(sessionId.value);
    return (streams[sessionId.value] = StreamController()).stream;
  }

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
  }) => inner.reportPermissionResult(
    sessionId,
    requestId: requestId,
    granted: granted,
  );

  @override
  Future<void> cancelMessage(SessionId sessionId, MessageId messageId) =>
      inner.cancelMessage(sessionId, messageId);

  @override
  Future<void> endSession(SessionId sessionId) => inner.endSession(sessionId);

  @override
  Future<void> dispose() => inner.dispose();
}

ConversationEvent _cards(String id, String session, int seq) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_${session}_$seq',
      'session_id': session,
      'sequence': seq,
      'occurred_at': DateTime.now().toUtc().toIso8601String(),
      'interaction_id': id,
      'tool_call_id': 'tc_$id',
      'revision': 1,
      'kind': 'cards',
      'state': 'presented',
      'requires_tap': false,
      'answerable': <String>[],
      'document': {
        'schema': 'interaction/v1',
        'kind': 'cards',
        'layout': 'list',
        'title': {'en': 'Nearby'},
        'items': [
          {
            'id': 'p1',
            'title': {'en': 'Place'},
          },
        ],
      },
      'confirmation': {'ui': true, 'voice': false},
    })!;

void main() {
  test('K: end, then start at once (slow DELETE): the new call follows its '
      'own tool session and its interactions arrive', () async {
    final chat = _Transport();
    final voiceTransport = MockRealtimeVoiceTransport();
    final provisioner = MockVoiceProvisioner()
      ..endDelay = const Duration(milliseconds: 200)
      ..toolsGrant = const VoiceToolsGrant(
        enabled: true,
        sessionId: 'ses_tools_1',
        grantedCapabilities: _granted,
      );
    final client = await StarSphere.initialize(
      config: testConfig(),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: chat,
        voiceTransport: voiceTransport,
        voiceProvisioner: provisioner,
        permissionHandler: _Allow(),
      ),
    );
    addTearDown(client.dispose);
    final voice = client.voice;
    final call = client.callInteractions;
    Future<void> live() =>
        waitFor(() => voice.state.value.phase == VoiceState.listening);

    await voice.start();
    await live();
    await waitFor(() => call.sessionId == 'ses_tools_1');
    chat.streams['ses_tools_1']!.add(_cards('itx_1', 'ses_tools_1', 1));
    await waitFor(() => call.controller.interactions.isNotEmpty);

    // Hang up and call again before the first DELETE has answered.
    provisioner.toolsGrant = const VoiceToolsGrant(
      enabled: true,
      sessionId: 'ses_tools_2',
      grantedCapabilities: _granted,
    );
    await voice.end();
    await voice.start();
    await live();
    await waitFor(() => call.sessionId == 'ses_tools_2');
    await settle(300); // every late answer of the first call has arrived

    expect(voice.currentGrant!.voiceSessionId, 'vs_mock_2');
    expect(provisioner.ended, ['vs_mock_1']);
    expect(voiceTransport.grants.map((g) => g.voiceSessionId), [
      'vs_mock_1',
      'vs_mock_2',
    ]);
    expect(call.sessionId, 'ses_tools_2');
    expect(chat.follows, ['ses_tools_1', 'ses_tools_2']);

    chat.streams['ses_tools_2']!.add(_cards('itx_2', 'ses_tools_2', 1));
    await waitFor(
      () => call.controller.interactions.any((i) => i.id == 'itx_2'),
      reason: 'the new call\'s interaction',
    );
    final second = call.controller.interactions.firstWhere(
      (i) => i.id == 'itx_2',
    );
    expect(second.closedLocally, isFalse);
    expect(call.active.activeId, 'itx_2');
  });
}
