// A client with mock voice for the call-ownership / call-overlay tests.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../../helpers.dart';

final class GrantAll implements NexaPermissionHandler {
  @override
  Future<bool> request(NexaPermission permission) async => true;
}

/// Records every diagnostics event (name + fields).
final class RecordingDiagnostics implements NexaDiagnostics {
  final List<(String, Map<String, Object?>)> events = [];

  @override
  bool get enabled => true;

  @override
  bool get captureContent => false;

  @override
  void record(String event, [Map<String, Object?> data = const {}]) =>
      events.add((event, data));

  Iterable<Map<String, Object?>> of(String name) =>
      events.where((e) => e.$1 == name).map((e) => e.$2);
}

final class CallHost {
  late MockRealtimeVoiceTransport transport;
  late MockVoiceProvisioner provisioner;
  late StarSphereClient client;
  final diagnostics = RecordingDiagnostics();

  NexaVoiceController get voice => client.voice;

  Future<void> init(
    WidgetTester tester, {
    VoiceProvisioner? provisionerOverride,
    StarSphereVoiceSessionStore? voiceSessionStore,
    NexaClientToolOptions clientTools = const NexaClientToolOptions(),
    NexaHistoryOptions? history,
    ChatTransport? chat,
    VoiceToolsGrant? toolsGrant,
  }) async {
    diagnostics.events.clear();
    transport = MockRealtimeVoiceTransport();
    provisioner = MockVoiceProvisioner();
    if (toolsGrant != null) provisioner.toolsGrant = toolsGrant;
    client = (await tester.runAsync(
      () => StarSphere.initialize(
        config: testConfig().copyWith(
          requestedCapabilities: const {
            NexaCapability.textChat,
            NexaCapability.liveVoice,
          },
        ),
        auth: MockAuthProvider(),
        voiceSessionStore: voiceSessionStore,
        clientTools: clientTools,
        history: history,
        overrides: NexaOverrides(
          chatTransport:
              chat ??
              MockChatTransport(
                tokenDelay: Duration.zero,
                thinkDelay: Duration.zero,
                grantedCapabilities: const {
                  NexaCapability.textChat,
                  NexaCapability.liveVoice,
                },
              ),
          voiceTransport: transport,
          voiceProvisioner: provisionerOverride ?? provisioner,
          permissionHandler: GrantAll(),
          diagnostics: diagnostics,
        ),
      ),
    ))!;
    // A failed test must not leave the client for the next one.
    addTearDown(() async {
      if (StarSphere.isInitialized) await client.dispose();
    });
  }

  Future<void> finish(WidgetTester tester) async {
    if (voice.state.value.isActive) {
      await voice.end();
      await settle(tester);
    }
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(client.dispose);
  }

  /// How often the microphone was switched on.
  int get microphoneOn => transport.microphoneCalls.where((on) => on).length;
}

Future<void> settle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

Future<void> phone(WidgetTester tester) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

/// The chat mock, with the event streams of the calls' tool sessions
/// ([toolSessions]) in the test's hands.
final class ToolStreamTransport implements ChatTransport {
  ToolStreamTransport(this.toolSessions);

  final Set<String> toolSessions;
  final inner = MockChatTransport(
    tokenDelay: Duration.zero,
    thinkDelay: Duration.zero,
    grantedCapabilities: const {
      NexaCapability.textChat,
      NexaCapability.liveVoice,
    },
  );

  /// Each time a tool session's stream was followed.
  final follows = <String>[];
  final streams = <String, StreamController<ConversationEvent>>{};

  /// Chat sessions ended by the client.
  final ended = <String>[];

  @override
  Stream<ConversationEvent> events(
    SessionId sessionId, {
    int afterSequence = 0,
  }) {
    if (!toolSessions.contains(sessionId.value)) {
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
  Future<void> endSession(SessionId sessionId) {
    ended.add(sessionId.value);
    return inner.endSession(sessionId);
  }

  @override
  Future<void> dispose() => inner.dispose();
}
