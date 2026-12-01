import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

import '../helpers.dart';

/// In-memory recorder: "records" for as long as fake time runs.
class FakePort implements NexaVoiceRecorderPort {
  bool permission = true;
  int starts = 0;
  int cancels = 0;
  final deleted = <String>[];
  final drafts = <String, VoiceRecording?>{};
  // ignore: close_sinks
  final levels = StreamController<double>.broadcast();
  Duration recorded = Duration.zero;

  @override
  Future<bool> requestPermission() async => permission;

  @override
  Future<void> start() async => starts++;

  @override
  Stream<double> get level => levels.stream;

  @override
  Future<VoiceRecording?> stop({required Duration max}) async {
    final d = recorded > max ? max : recorded;
    return VoiceRecording(
      path: '/tmp/take_$starts.wav',
      duration: d,
      sizeBytes: 44 + d.inMilliseconds * 32,
      peaks: const [0.2, 0.8, 0.5],
    );
  }

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<VoiceRecording?> loadDraft(String key) async => drafts[key];

  @override
  Future<void> saveDraft(String key, VoiceRecording? draft) async =>
      drafts[key] = draft;

  @override
  Future<void> delete(VoiceRecording recording) async =>
      deleted.add(recording.path);

  @override
  Future<void> dispose() async {}
}

/// Records whatever the bubble asks of the player.
class FakePlayback extends ValueNotifier<NexaVoicePlaybackState>
    implements NexaVoicePlayback {
  FakePlayback() : super(const NexaVoicePlaybackState());
  final toggled = <String>[];
  final seeks = <double>[];
  int speedTaps = 0;

  @override
  Future<void> toggle(NexaVoiceSource source) async {
    toggled.add(source.id);
    final playing = !(value.isActive(source.id) && value.playing);
    value = value.copyWith(
      activeId: source.id,
      playing: playing,
      duration: source.duration,
    );
  }

  @override
  Future<void> seek(NexaVoiceSource source, double fraction) async {
    seeks.add(fraction);
    value = value.copyWith(
      activeId: source.id,
      position: source.duration * fraction,
      duration: source.duration,
    );
  }

  @override
  Future<void> cycleSpeed() async {
    speedTaps++;
    final i = nexaVoiceSpeeds.indexOf(value.speed);
    value = value.copyWith(speed: nexaVoiceSpeeds[(i + 1) % 3]);
  }

  @override
  Future<void> pause() async => value = value.copyWith(playing: false);

  @override
  Future<void> release(String id) async {}

  @override
  List<double>? peaksFor(String id) => null;
}

void main() {
  group('NexaVoiceRecorderController', () {
    late FakePort port;
    late NexaVoiceRecorderController c;
    final sent = <VoiceRecording>[];
    var accept = true;

    void make({Duration max = const Duration(seconds: 60)}) {
      port = FakePort();
      accept = true;
      sent.clear();
      c = NexaVoiceRecorderController(
        port: port,
        limits: VoiceRecordingLimits(maxDuration: max),
        onSend: (r) {
          if (!accept) return false;
          sent.add(r);
          return true;
        },
      );
    }

    testWidgets('tap: record → stop → preview → send', (tester) async {
      make();
      await c.attach('cnv_1');
      await c.tapMic();
      expect(c.phase, NexaVoiceRecorderPhase.recording);
      expect(c.holding, isFalse);
      port.recorded = const Duration(seconds: 3);
      await tester.pump(const Duration(seconds: 3));
      expect(c.elapsed, const Duration(seconds: 3));
      await c.stopToPreview();
      expect(c.phase, NexaVoiceRecorderPhase.preview);
      expect(port.drafts['cnv_1']?.duration, const Duration(seconds: 3));
      await c.send();
      expect(sent.single.duration, const Duration(seconds: 3));
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      expect(port.drafts['cnv_1'], isNull, reason: 'draft cleared on send');
      c.dispose();
    });

    testWidgets('hold: release sends', (tester) async {
      make();
      await c.holdStart();
      expect(c.holding, isTrue);
      port.recorded = const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      await c.holdEnd();
      expect(sent, hasLength(1));
      c.dispose();
    });

    testWidgets('hold: slide past 40 % arms cancel; release discards', (
      tester,
    ) async {
      make();
      await c.holdStart();
      port.recorded = const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      c.holdMove(towardStart: 0.39, up: 0);
      expect(c.cancelArmed, isFalse);
      c.holdMove(towardStart: 0.41, up: 0);
      expect(c.cancelArmed, isTrue);
      await c.holdEnd();
      expect(sent, isEmpty);
      expect(port.cancels, 1);
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      c.dispose();
    });

    testWidgets('hold: slide up 60 px locks (hands-free)', (tester) async {
      make();
      await c.holdStart();
      c.holdMove(towardStart: 0, up: 30);
      expect(c.holding, isTrue);
      expect(c.lockProgress, 0.5);
      c.holdMove(towardStart: 0, up: 60);
      expect(c.holding, isFalse, reason: 'locked: tap-mode bar');
      await c.holdEnd(); // release does not send once locked
      expect(sent, isEmpty);
      expect(c.phase, NexaVoiceRecorderPhase.recording);
      c.dispose();
    });

    testWidgets('under 1 s: not sent, too-short notice', (tester) async {
      make();
      await c.holdStart();
      port.recorded = const Duration(milliseconds: 600);
      await tester.pump(const Duration(milliseconds: 600));
      await c.holdEnd();
      expect(sent, isEmpty);
      expect(c.notice, NexaVoiceNotice.tooShort);
      expect(port.deleted, hasLength(1));
      c.dispose();
    });

    testWidgets('near the limit warns; at the limit stops into preview', (
      tester,
    ) async {
      make(max: const Duration(seconds: 15));
      await c.tapMic();
      port.recorded = const Duration(seconds: 4);
      await tester.pump(const Duration(seconds: 4));
      expect(c.nearLimit, isFalse);
      port.recorded = const Duration(seconds: 6);
      await tester.pump(const Duration(seconds: 2));
      expect(c.nearLimit, isTrue);
      expect(c.remaining, const Duration(seconds: 9));
      port.recorded = const Duration(seconds: 16);
      await tester.pump(const Duration(seconds: 10));
      await tester.pump();
      expect(c.phase, NexaVoiceRecorderPhase.preview);
      expect(c.draft!.duration, const Duration(seconds: 15));
      expect(sent, isEmpty, reason: 'never auto-sent');
      c.dispose();
    });

    testWidgets('send refused (chat cannot send): the take stays in the '
        'preview, never dropped', (tester) async {
      make();
      await c.attach('cnv_1');
      await c.tapMic();
      port.recorded = const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      accept = false;
      await c.send();
      expect(sent, isEmpty);
      expect(c.phase, NexaVoiceRecorderPhase.preview);
      expect(c.draft, isNotNull);
      expect(port.drafts['cnv_1'], isNotNull);
      expect(port.deleted, isEmpty);
      accept = true;
      await c.send();
      expect(sent, hasLength(1));
      c.dispose();
    });

    testWidgets('hold pointer cancelled: keeps recording in the tap bar '
        '(no send, no discard)', (tester) async {
      make();
      await c.holdStart();
      port.recorded = const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      c.holdCancelled();
      expect(c.holding, isFalse);
      expect(c.phase, NexaVoiceRecorderPhase.recording);
      await c.holdEnd();
      expect(sent, isEmpty);
      expect(port.cancels, 0);
      c.dispose();
    });

    testWidgets('permission denied: banner notice, nothing recorded', (
      tester,
    ) async {
      make();
      port.permission = false;
      await c.tapMic();
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      expect(c.notice, NexaVoiceNotice.permissionDenied);
      expect(port.starts, 0);
      c.dispose();
    });

    testWidgets('delete preview: 2 s undo, then the file goes', (tester) async {
      make();
      await c.attach('cnv_1');
      await c.tapMic();
      port.recorded = const Duration(seconds: 2);
      await tester.pump(const Duration(seconds: 2));
      await c.stopToPreview();
      await c.discard();
      expect(c.canUndo, isTrue);
      await c.undoDelete();
      expect(c.phase, NexaVoiceRecorderPhase.preview);
      await c.discard();
      await tester.pump(const Duration(seconds: 2));
      expect(c.canUndo, isFalse);
      expect(port.deleted, hasLength(1));
      c.dispose();
    });

    testWidgets('draft per conversation; a call interrupts into preview', (
      tester,
    ) async {
      make();
      port.drafts['cnv_2'] = const VoiceRecording(
        path: '/tmp/d.wav',
        duration: Duration(seconds: 4),
        sizeBytes: 128044,
      );
      await c.attach('cnv_1');
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      await c.attach('cnv_2');
      expect(c.draft?.path, '/tmp/d.wav');
      await c.attach('cnv_1');
      expect(c.draft, isNull);
      await c.tapMic();
      port.recorded = const Duration(seconds: 3);
      await tester.pump(const Duration(seconds: 3));
      await c.interrupt();
      expect(c.phase, NexaVoiceRecorderPhase.preview);
      expect(sent, isEmpty);
      c.dispose();
    });
  });

  group('NexaComposer voice mode', () {
    testWidgets('without voice mode: no microphone, send as today', (
      tester,
    ) async {
      await tester.pumpWidget(harness(NexaComposer(onSend: (_) {})));
      expect(find.byKey(const Key('nexa_composer_mic')), findsNothing);
      expect(find.byKey(const Key('nexa_composer_send')), findsOneWidget);
    });

    testWidgets('empty field → mic; text → send; tap records', (tester) async {
      final port = FakePort();
      final c = NexaVoiceRecorderController(port: port);
      final text = TextEditingController();
      await tester.pumpWidget(
        harness(
          NexaComposer(
            onSend: (_) {},
            controller: text,
            voiceMessage: NexaComposerVoice(controller: c),
          ),
        ),
      );
      expect(find.byKey(const Key('nexa_composer_mic')), findsOneWidget);
      expect(find.byKey(const Key('nexa_composer_send')), findsNothing);
      text.text = 'hi';
      await tester.pump();
      expect(find.byKey(const Key('nexa_composer_mic')), findsNothing);
      expect(find.byKey(const Key('nexa_composer_send')), findsOneWidget);
      text.clear();
      await tester.pump();
      await tester.tap(find.byKey(const Key('nexa_composer_mic')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.byKey(const Key('nexa_voice_recorder_bar')), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_delete')));
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      c.dispose();
    });

    testWidgets('mic busy during a call: disabled with the reason', (
      tester,
    ) async {
      final c = NexaVoiceRecorderController(port: FakePort());
      await tester.pumpWidget(
        harness(
          NexaComposer(
            onSend: (_) {},
            micBusy: true,
            voiceMessage: NexaComposerVoice(controller: c),
          ),
          locale: const Locale('ar'),
        ),
      );
      expect(find.text('الميكروفون مشغول بالمكالمة'), findsWidgets);
      await tester.tap(find.byKey(const Key('nexa_composer_mic')));
      await tester.pump();
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      c.dispose();
    });

    testWidgets('permission denied: banner with Settings', (tester) async {
      final port = FakePort()..permission = false;
      final c = NexaVoiceRecorderController(port: port);
      var settings = 0;
      await tester.pumpWidget(
        harness(
          NexaComposer(
            onSend: (_) {},
            voiceMessage: NexaComposerVoice(
              controller: c,
              onOpenSettings: () => settings++,
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('nexa_composer_mic')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('Microphone access is off'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_open_settings')));
      expect(settings, 1);
      c.dispose();
    });

    testWidgets('hold mode shows slide-to-cancel; release-to-cancel past '
        'the threshold', (tester) async {
      final port = FakePort();
      final c = NexaVoiceRecorderController(port: port);
      await tester.pumpWidget(
        harness(
          SizedBox(
            width: 400,
            child: NexaComposer(
              onSend: (_) {},
              voiceMessage: NexaComposerVoice(controller: c),
            ),
          ),
        ),
      );
      final mic = tester.getCenter(find.byKey(const Key('nexa_composer_mic')));
      final g = await tester.startGesture(mic);
      await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
      await tester.pump(const Duration(milliseconds: 250));
      expect(c.holding, isTrue);
      expect(
        find.byKey(const Key('nexa_voice_slide_to_cancel')),
        findsOneWidget,
      );
      await g.moveBy(const Offset(-200, 0));
      await tester.pump(const Duration(milliseconds: 200));
      expect(c.cancelArmed, isTrue);
      expect(
        find.byKey(const Key('nexa_voice_release_to_cancel')),
        findsOneWidget,
      );
      await g.up();
      await tester.pump(const Duration(milliseconds: 300));
      expect(c.phase, NexaVoiceRecorderPhase.idle);
      expect(port.cancels, 1);
      c.dispose();
    });
  });

  testWidgets('composer: a cancelled hold gesture falls back to the bar', (
    tester,
  ) async {
    final c = NexaVoiceRecorderController(port: FakePort());
    await tester.pumpWidget(
      harness(
        SizedBox(
          width: 400,
          child: NexaComposer(
            onSend: (_) {},
            voiceMessage: NexaComposerVoice(controller: c),
          ),
        ),
      ),
    );
    final g = await tester.startGesture(
      tester.getCenter(find.byKey(const Key('nexa_composer_mic'))),
    );
    await tester.pump(kLongPressTimeout + const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 250));
    expect(c.holding, isTrue);
    expect(find.byKey(const Key('nexa_voice_lock')), findsOneWidget);
    await g.cancel();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(c.holding, isFalse);
    expect(c.phase, NexaVoiceRecorderPhase.recording);
    expect(find.byKey(const Key('nexa_voice_recorder_bar')), findsOneWidget);
    await c.discard();
    c.dispose();
  });

  testWidgets('preview ↑ disabled while the chat cannot send', (tester) async {
    final port = FakePort()
      ..drafts['k'] = const VoiceRecording(
        path: '/tmp/d.wav',
        duration: Duration(seconds: 3),
        sizeBytes: 96044,
      );
    final c = NexaVoiceRecorderController(port: port);
    var sent = 0;
    c.onSend = (_) {
      sent++;
      return true;
    };
    await c.attach('k');
    await tester.pumpWidget(
      harness(
        NexaComposer(
          onSend: (_) {},
          enabled: false,
          voiceMessage: NexaComposerVoice(controller: c),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byKey(const Key('nexa_voice_preview_bar')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nexa_voice_send')));
    expect(sent, 0);
    c.dispose();
  });

  group('NexaVoiceMessageBubble', () {
    ChatMessage voiceMessage({
      MessageStatus status = MessageStatus.sent,
      VoiceMessagePart voice = const VoiceMessagePart(
        localId: 'rec_1',
        assetId: 'ast_1',
        localPath: '/tmp/a.wav',
        durationMs: 14000,
        peaks: [0.2, 0.9, 0.4],
        status: VoiceTranscriptStatus.transcribed,
        transcript: 'هلا، أريد باچة لشخصين للبيت بالكرادة',
      ),
      String text = 'هلا، أريد باچة لشخصين للبيت بالكرادة',
      bool retryable = false,
      String? errorCode,
    }) => ChatMessage(
      id: const MessageId('msg_U1'),
      role: MessageRole.user,
      status: status,
      createdAt: DateTime(2026, 11, 30, 11, 42),
      text: text,
      voice: voice,
      retryable: retryable,
      errorCode: errorCode,
    );

    testWidgets('play / seek / speed; audio row stays LTR in Arabic', (
      tester,
    ) async {
      final p = FakePlayback();
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(message: voiceMessage(), playback: p),
          locale: const Locale('ar'),
        ),
      );
      expect(find.text('0:14'), findsOneWidget);
      expect(find.bySemanticsLabel('تشغيل'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_play_rec_1')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(p.toggled, ['rec_1']);
      expect(find.bySemanticsLabel('إيقاف مؤقت'), findsOneWidget);
      // Speed chip while playing: 1× → 1.5×.
      expect(find.text('1×'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_speed')));
      await tester.pump();
      expect(find.text('1.5×'), findsOneWidget);
      // Waveform: left edge is the start even under RTL.
      final wave = find.byKey(const Key('nexa_voice_waveform_rec_1'));
      final rect = tester.getRect(wave);
      await tester.tapAt(Offset(rect.left + 2, rect.center.dy));
      await tester.pump();
      expect(p.seeks.last, lessThan(0.2));
      final play = tester.getCenter(
        find.byKey(const Key('nexa_voice_play_rec_1')),
      );
      expect(play.dx, lessThan(rect.left), reason: '▶ left of the waveform');
    });

    testWidgets('UI-23: the bubble padding mirrors in Arabic (8 at the '
        'start, 10 at the end); the audio row stays LTR', (tester) async {
      for (final locale in const [Locale('en'), Locale('ar')]) {
        await tester.pumpWidget(
          harness(
            NexaVoiceMessageBubble(
              message: voiceMessage(),
              playback: FakePlayback(),
            ),
            locale: locale,
          ),
        );
        await tester.pumpAndSettle();
        final box = tester.getRect(
          find.byKey(const Key('nexa_voice_bubble_rec_1')),
        );
        final play = tester.getRect(
          find.byKey(const Key('nexa_voice_play_rec_1')),
        );
        final wave = tester.getRect(
          find.byKey(const Key('nexa_voice_waveform_rec_1')),
        );
        expect(play.left, lessThan(wave.left), reason: '▶ stays on the left');
        expect(
          play.left - box.left,
          locale.languageCode == 'ar' ? 10 : 8,
          reason: '$locale',
        );
      }
    });

    testWidgets('VOICE-05: with a disabled reason Play does nothing and says '
        'why; without it Play works', (tester) async {
      final p = FakePlayback();
      Widget bubble(String? reason) => harness(
        NexaVoiceMessageBubble(
          message: voiceMessage(
            voice: const VoiceMessagePart(
              localId: 'rec_c',
              localPath: '/tmp/c.wav',
              durationMs: 14000,
              peaks: [0.2, 0.9, 0.4],
            ),
          ),
          playback: p,
          playDisabledReason: reason,
        ),
      );
      await tester.pumpWidget(bubble('Not available during a call'));
      await tester.tap(
        find.byKey(const Key('nexa_voice_play_rec_c')),
        warnIfMissed: false,
      );
      await tester.pump();
      expect(p.value.playing, isFalse);
      expect(find.byTooltip('Not available during a call'), findsOneWidget);
      await tester.pump(const Duration(seconds: 3));

      await tester.pumpWidget(bubble(null));
      await tester.tap(find.byKey(const Key('nexa_voice_play_rec_c')));
      await tester.pump();
      expect(p.value.playing, isTrue);
    });

    testWidgets('QA-16: a position tick rebuilds only the bubble that is '
        'playing; the waveform has its own repaint boundary', (tester) async {
      final p = FakePlayback();
      await tester.pumpWidget(
        harness(
          SingleChildScrollView(
            child: Column(
              children: [
                for (var i = 0; i < 10; i++)
                  NexaVoiceMessageBubble(
                    message: voiceMessage(
                      voice: VoiceMessagePart(
                        localId: 'rec_$i',
                        localPath: '/tmp/$i.wav',
                        durationMs: 14000,
                        peaks: const [0.2, 0.9, 0.4],
                      ),
                    ),
                    playback: p,
                  ),
              ],
            ),
          ),
        ),
      );
      await tester.tap(find.byKey(const Key('nexa_voice_play_rec_3')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));

      var rebuilt = 0;
      debugOnRebuildDirtyWidget = (e, _) {
        final w = e.widget;
        if (w is NexaVoiceMessageBubble ||
            w is ValueListenableBuilder<NexaVoicePlaybackState>) {
          rebuilt++;
        }
      };
      addTearDown(() => debugOnRebuildDirtyWidget = null);
      for (var i = 1; i <= 5; i++) {
        p.value = p.value.copyWith(position: Duration(seconds: i));
        await tester.pump();
      }
      expect(rebuilt, 5, reason: 'one bubble per tick, not ten');
      expect(find.text('0:05'), findsOneWidget, reason: 'elapsed still shown');

      // A state that concerns another bubble still reaches it.
      rebuilt = 0;
      p.value = p.value.copyWith(unavailable: {'rec_7'});
      await tester.pump();
      expect(rebuilt, 2, reason: 'the active bubble and rec_7');
      expect(
        tester
            .widget<NexaVoicePlayButton>(
              find.byKey(const Key('nexa_voice_play_rec_7')),
            )
            .onPressed,
        isNull,
      );
      debugOnRebuildDirtyWidget = null;

      expect(
        find.descendant(
          of: find.byKey(const Key('nexa_voice_waveform_rec_3')),
          matching: find.byType(RepaintBoundary),
        ),
        findsOneWidget,
      );
    });

    testWidgets('transcript toggle: expanded state, clamp, show all', (
      tester,
    ) async {
      final long = List.filled(
        30,
        'هلا أمير، باچر عدنا عزيمة بالبيت',
      ).join(' ');
      await tester.pumpWidget(
        harness(
          SingleChildScrollView(
            child: NexaVoiceMessageBubble(
              message: voiceMessage(
                text: long,
                voice: VoiceMessagePart(
                  localId: 'rec_1',
                  durationMs: 42000,
                  status: VoiceTranscriptStatus.transcribed,
                  transcript: long,
                ),
              ),
            ),
          ),
          locale: const Locale('ar'),
        ),
      );
      final handle = tester.ensureSemantics();
      expect(find.text('عرض النص'), findsOneWidget);
      final toggle = find.byKey(
        const Key('nexa_voice_transcript_toggle_rec_1'),
      );
      expect(
        tester.getSemantics(toggle).flagsCollection.isExpanded.toBoolOrNull(),
        isFalse,
      );
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('إخفاء النص'), findsOneWidget);
      expect(find.text('النص · تحويل تلقائي'), findsOneWidget);
      final text = tester.widget<Text>(
        find.byKey(const Key('nexa_voice_transcript_text')),
      );
      expect(text.maxLines, 4);
      expect(find.text('عرض الكل'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_transcript_show_all')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<Text>(find.byKey(const Key('nexa_voice_transcript_text')))
            .maxLines,
        isNull,
      );
      handle.dispose();
    });

    testWidgets('bubble semantics: voice message with its duration', (
      tester,
    ) async {
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(
        harness(NexaVoiceMessageBubble(message: voiceMessage())),
      );
      expect(
        find.bySemanticsLabel(RegExp('Voice message, 0:14')),
        findsOneWidget,
      );
      handle.dispose();
    });

    testWidgets('transcribing: spinner toggle, skeleton when opened', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(
            message: voiceMessage(
              text: '',
              voice: const VoiceMessagePart(localId: 'rec_1', durationMs: 3000),
            ),
          ),
        ),
      );
      expect(find.text('Transcribing…'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('nexa_voice_transcript_toggle_rec_1')),
      );
      await tester.pump(const Duration(milliseconds: 300));
      expect(
        find.byKey(const Key('nexa_voice_transcript_skeleton')),
        findsOneWidget,
      );
    });

    testWidgets('uploading: ring with ✕ cancels', (tester) async {
      var cancelled = 0;
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(
            message: voiceMessage(
              status: MessageStatus.pending,
              voice: const VoiceMessagePart(
                localId: 'rec_1',
                localPath: '/tmp/a.wav',
                durationMs: 14000,
                uploadPhase: VoiceUploadPhase.uploading,
                uploadProgress: 0.64,
              ),
            ),
            onCancelUpload: () => cancelled++,
          ),
        ),
      );
      expect(find.text('Uploading 64%'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_cancel_upload')));
      expect(cancelled, 1);
    });

    testWidgets('waiting for the network', (tester) async {
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(
            message: voiceMessage(
              status: MessageStatus.pending,
              voice: const VoiceMessagePart(
                localId: 'rec_1',
                localPath: '/tmp/a.wav',
                durationMs: 14000,
                uploadPhase: VoiceUploadPhase.waitingNetwork,
              ),
            ),
          ),
          locale: const Locale('ar'),
        ),
      );
      expect(find.text('بانتظار الاتصال'), findsOneWidget);
    });

    testWidgets('not sent: ↻ and "tap to retry"', (tester) async {
      var retried = 0;
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(
            message: voiceMessage(
              status: MessageStatus.failed,
              retryable: true,
              voice: const VoiceMessagePart(
                localId: 'rec_1',
                localPath: '/tmp/a.wav',
                durationMs: 14000,
                uploadPhase: VoiceUploadPhase.failed,
              ),
            ),
            onRetry: () => retried++,
          ),
        ),
      );
      expect(find.text('Not sent'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_retry')));
      await tester.tap(find.byKey(const Key('nexa_voice_tap_to_retry_rec_1')));
      expect(retried, 2);
    });

    testWidgets('UI-14: the error tone on a light bubble comes from the '
        'palette error colour', (tester) async {
      var onLight = 0;
      for (final brightness in Brightness.values) {
        await tester.pumpWidget(
          harness(
            NexaVoiceMessageBubble(
              message: voiceMessage(
                status: MessageStatus.failed,
                retryable: true,
                voice: const VoiceMessagePart(
                  localId: 'rec_1',
                  localPath: '/tmp/a.wav',
                  durationMs: 14000,
                  uploadPhase: VoiceUploadPhase.failed,
                ),
              ),
              onRetry: () {},
            ),
            brightness: brightness,
          ),
        );
        await tester.pumpAndSettle();
        final retry = find.byKey(const Key('nexa_voice_retry'));
        final context = tester.element(retry);
        final ink = NexaColors.of(context).onUserBubble;
        final icon = tester.widget<Icon>(
          find.descendant(of: retry, matching: find.byType(Icon)),
        );
        if (ink.computeLuminance() < 0.5) {
          onLight++;
          expect(icon.color, Color.lerp(ink, MochaPalette.lightError, 0.7));
        } else {
          expect(
            icon.color,
            Color.lerp(ink, Theme.of(context).colorScheme.error, 0.85),
          );
        }
      }
      expect(onLight, greaterThan(0), reason: 'a light user bubble is covered');
    });

    testWidgets('transcription failed: retry when retryable, else a note', (
      tester,
    ) async {
      var retried = 0;
      Widget bubble(bool retryable, String code) => harness(
        NexaVoiceMessageBubble(
          key: ValueKey('$retryable$code'),
          message: voiceMessage(
            text: '',
            voice: VoiceMessagePart(
              localId: 'rec_1',
              assetId: 'ast_1',
              durationMs: 14000,
              status: VoiceTranscriptStatus.failed,
              errorCode: code,
              transcriptRetryable: retryable,
            ),
          ),
          onRetry: () => retried++,
        ),
        locale: const Locale('ar'),
      );
      await tester.pumpWidget(bubble(true, 'voice_transcription_failed'));
      expect(find.text('تعذّر النص · إعادة'), findsOneWidget);
      await tester.tap(
        find.byKey(const Key('nexa_voice_transcript_retry_rec_1')),
      );
      expect(retried, 1);
      await tester.pumpWidget(bubble(false, 'voice_transcription_failed'));
      expect(find.text('تحويل الصوت لنص غير متاح'), findsOneWidget);
      await tester.pumpWidget(bubble(true, 'voice_transcript_empty'));
      expect(find.textContaining('لم يُسمع كلام'), findsOneWidget);
    });

    testWidgets('audio unavailable: ▶ disabled, transcript readable', (
      tester,
    ) async {
      final p = FakePlayback();
      await tester.pumpWidget(
        harness(
          NexaVoiceMessageBubble(
            message: voiceMessage(
              voice: const VoiceMessagePart(
                durationMs: 14000,
                deleted: true,
                status: VoiceTranscriptStatus.transcribed,
                transcript: 'hello there',
              ),
              text: 'hello there',
            ),
            playback: p,
          ),
        ),
      );
      expect(find.text('Audio unavailable'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nexa_voice_play_msg_U1')));
      expect(p.toggled, isEmpty);
      await tester.tap(
        find.byKey(const Key('nexa_voice_transcript_toggle_msg_U1')),
      );
      await tester.pumpAndSettle();
      expect(find.text('hello there'), findsOneWidget);
    });

    testWidgets('large text: 16 bars', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2)),
          child: harness(NexaVoiceMessageBubble(message: voiceMessage())),
        ),
      );
      final wave = tester.widget<NexaVoiceWaveform>(
        find.byKey(const Key('nexa_voice_waveform_rec_1')),
      );
      expect(wave.bars, 16);
    });
  });
}
