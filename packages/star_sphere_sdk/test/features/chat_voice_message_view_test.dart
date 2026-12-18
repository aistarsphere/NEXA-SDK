// Voice messages in the chat view: capability gating of the microphone and
// a recorded message entering the timeline as a voice bubble.

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Port implements NexaVoiceRecorderPort {
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Stream<double> get level => const Stream.empty();
  @override
  Future<VoiceRecording?> stop({required Duration max}) async =>
      const VoiceRecording(
        path: '/nonexistent/take.wav',
        duration: Duration(seconds: 3),
        sizeBytes: 96044,
        peaks: [0.2, 1, 0.4],
      );
  @override
  Future<void> cancel() async {}
  @override
  Future<VoiceRecording?> loadDraft(String key) async => null;
  @override
  Future<void> saveDraft(String key, VoiceRecording? draft) async {}
  @override
  Future<void> delete(VoiceRecording recording) async {}
  @override
  Future<void> dispose() async {}
}

final class _Playback extends ValueNotifier<NexaVoicePlaybackState>
    implements NexaVoicePlayback {
  _Playback() : super(const NexaVoicePlaybackState());
  @override
  Future<void> toggle(NexaVoiceSource source) async {}
  @override
  Future<void> seek(NexaVoiceSource source, double fraction) async {}
  @override
  Future<void> cycleSpeed() async {}
  @override
  Future<void> pause() async {}
  @override
  Future<void> release(String id) async {}
  @override
  List<double>? peaksFor(String id) => null;
}

void main() {
  late StarSphereClient client;

  tearDown(() => client.dispose());

  Future<void> open(
    WidgetTester tester, {
    required bool granted,
    bool options = true,
  }) async {
    client = await initMockClient(
      transport: MockChatTransport(
        tokenDelay: Duration.zero,
        thinkDelay: Duration.zero,
        grantedCapabilities: {
          NexaCapability.textChat,
          if (granted) NexaCapability.voiceMessages,
        },
      ),
      config: testConfig().copyWith(
        requestedCapabilities: const {
          NexaCapability.textChat,
          NexaCapability.voiceMessages,
        },
      ),
    );
    client.injector<SessionManager>().conversationId = 'cnv_1';
    if (options) {
      client.voiceMessages = const StarSphereVoiceMessageOptions(
        recorder: _Port.new,
        playback: _Playback.new,
      );
    }
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: client.chatView())),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('not granted (server switch off): no microphone; the '
      'composer is the text composer', (tester) async {
    await open(tester, granted: false);
    expect(find.byKey(const Key('nexa_composer_mic')), findsNothing);
    expect(find.byKey(const Key('nexa_composer_send')), findsOneWidget);
  });

  testWidgets('granted but the host did not opt in: no microphone', (
    tester,
  ) async {
    await open(tester, granted: true, options: false);
    expect(find.byKey(const Key('nexa_composer_mic')), findsNothing);
  });

  testWidgets('granted: the microphone; a recording becomes a voice bubble', (
    tester,
  ) async {
    await open(tester, granted: true);
    expect(find.byKey(const Key('nexa_composer_mic')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_composer_mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('nexa_voice_recorder_bar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_voice_send')));
    await tester.pump();
    expect(find.byType(NexaVoiceMessageBubble), findsOneWidget);
    // Reading the (missing) file is real I/O.
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump(const Duration(milliseconds: 100));
    }
    // The file does not exist here: the bubble shows "not sent" and keeps
    // its place in the timeline (audio never silently dropped).
    expect(find.byType(NexaVoiceMessageBubble), findsOneWidget);
    expect(find.text('Not sent'), findsOneWidget);
  });
}
