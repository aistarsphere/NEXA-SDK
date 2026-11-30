// Developer-only voice messages preview: the STUB platform drives the
// SDK's real composer voice mode, reducer and bubbles (no server).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/dev/voice_messages_preview/voice_messages_preview_page.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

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
        path: '/stub/take.wav',
        duration: Duration(seconds: 4),
        sizeBytes: 128044,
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

void main() {
  Future<void> record(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('nexa_composer_mic')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    await tester.tap(find.byKey(const Key('nexa_voice_send')));
    await tester.pump();
  }

  Future<void> open(WidgetTester tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: VoiceMessagesPreviewPage(
          recorder: _Port.new,
          step: Duration(milliseconds: 100),
        ),
      ),
    );
    await tester.pump();
    expect(find.byKey(const Key('vm_preview_stub_banner')), findsOneWidget);
  }

  testWidgets('transcribed: sent ✓, transcript behind the toggle', (
    tester,
  ) async {
    await open(tester);
    await record(tester);
    expect(find.byType(NexaVoiceMessageBubble), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('عرض النص'), findsOneWidget);
    expect(find.textContaining('رد تجريبي'), findsOneWidget);
  });

  testWidgets('transcription failed, then retried', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('vm_preview_transcriptionFailed')));
    await record(tester);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('تعذّر النص · إعادة'), findsOneWidget);
    await tester.tap(find.text('تعذّر النص · إعادة'));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('عرض النص'), findsOneWidget);
  });

  testWidgets('upload fails: not sent with retry', (tester) async {
    await open(tester);
    await tester.ensureVisible(find.byKey(const Key('vm_preview_uploadFails')));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.tap(find.byKey(const Key('vm_preview_uploadFails')));
    await tester.pump();
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('vm_preview_uploadFails')))
          .selected,
      isTrue,
    );
    await record(tester);
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('ما انرسلت'), findsOneWidget);
  });
}
