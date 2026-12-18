// Design "04 · Voice": the provider phrase under the caption (also while
// the assistant speaks) and the orb 120 → 64 px when a panel opens, with
// the call controls never moving.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

import '../helpers.dart';

void main() {
  Widget capsule({
    VoiceState state = VoiceState.listening,
    String? progress,
    String? toolLabel,
    bool compact = false,
    Widget? interaction,
    bool reducedMotion = false,
  }) => harness(
    SizedBox(
      width: 360,
      height: 640,
      child: NexaVoiceCapsule(
        state: state,
        transcript: [
          VoiceTranscriptEntry(
            speaker: VoiceSpeaker.assistant,
            text: 'Looking for places that are open now…',
            isFinal: false,
            at: DateTime(2026),
          ),
        ],
        muted: false,
        agentPresent: true,
        progress: progress,
        toolLabel: toolLabel,
        compact: compact,
        interaction: interaction,
        onEnd: () {},
        onToggleMute: () {},
      ),
    ),
    reducedMotion: reducedMotion,
  );

  group('progress phrase', () {
    testWidgets('shows under the caption while the assistant speaks', (
      tester,
    ) async {
      await tester.pumpWidget(
        capsule(state: VoiceState.aiSpeaking, progress: 'Searching nearby'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('nexa_voice_progress')), findsOneWidget);
      expect(find.text('Searching nearby'), findsOneWidget);
      // The state label stays the speaking state.
      expect(find.text('Speaking'), findsOneWidget);
      // Under the caption, above the controls.
      final caption = tester.getRect(
        find.textContaining(
          'Looking for places that are open now…',
          findRichText: true,
        ),
      );
      final pill = tester.getRect(find.byKey(const Key('nexa_voice_progress')));
      final controls = tester.getRect(find.byKey(const Key('nexa_voice_end')));
      expect(pill.top, greaterThanOrEqualTo(caption.bottom));
      expect(pill.bottom, lessThanOrEqualTo(controls.top));
    });

    testWidgets('without a phrase the generic tool label is the fallback', (
      tester,
    ) async {
      await tester.pumpWidget(capsule(toolLabel: 'Working on it… Places'));
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('nexa_voice_progress')), findsNothing);
      expect(find.text('Working on it… Places'), findsOneWidget);
    });

    testWidgets('outside a call nothing shows', (tester) async {
      await tester.pumpWidget(
        capsule(state: VoiceState.ended, progress: 'Searching nearby'),
      );
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.byKey(const Key('nexa_voice_progress')), findsNothing);
    });
  });

  group('orb', () {
    final orb = find.byKey(const Key('nexa_voice_orb_slot'));
    final end = find.byKey(const Key('nexa_voice_end'));
    final mute = find.byKey(const Key('nexa_voice_mute'));

    testWidgets('120 px alone, 64 px with a panel (300 ms), and back; the '
        'controls never move', (tester) async {
      await tester.pumpWidget(capsule());
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.getSize(orb).height, NexaVoiceCapsule.orbSize);
      final endRect = tester.getRect(end);
      final muteRect = tester.getRect(mute);
      const panel = SizedBox(key: Key('panel'), height: 200);
      await tester.pumpWidget(capsule(compact: true, interaction: panel));
      await tester.pump(const Duration(milliseconds: 150));
      final mid = tester.getSize(orb).height;
      expect(mid, lessThan(NexaVoiceCapsule.orbSize));
      expect(mid, greaterThan(NexaVoiceCapsule.orbCompactSize));
      expect(tester.getRect(end), endRect);
      expect(tester.getRect(mute), muteRect);
      await tester.pump(const Duration(milliseconds: 200));
      expect(tester.getSize(orb).height, NexaVoiceCapsule.orbCompactSize);
      expect(tester.getRect(end), endRect);
      await tester.pumpWidget(capsule());
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.getSize(orb).height, NexaVoiceCapsule.orbSize);
      expect(tester.getRect(end), endRect);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the pill scales inside the slot without overflowing', (
      tester,
    ) async {
      // The widest pill (speaking) at 120 px would be 390 px wide: it is
      // scaled down to fit the width.
      await tester.pumpWidget(capsule(state: VoiceState.aiSpeaking));
      await tester.pump(const Duration(milliseconds: 600));
      final pill = tester.getRect(find.byKey(const Key('nexa_voice_pill')));
      expect(pill.width, lessThanOrEqualTo(360));
      expect(tester.takeException(), isNull);
    });

    testWidgets('reduced motion: at once', (tester) async {
      await tester.pumpWidget(capsule(reducedMotion: true));
      await tester.pump();
      await tester.pumpWidget(
        capsule(
          reducedMotion: true,
          compact: true,
          interaction: const SizedBox(height: 200),
        ),
      );
      await tester.pump();
      expect(tester.getSize(orb).height, NexaVoiceCapsule.orbCompactSize);
    });
  });

  group('panel: the space above the controls', () {
    final end = find.byKey(const Key('nexa_voice_end'));
    final panel = find.byKey(const Key('panel'));

    testWidgets('a tall panel takes all the space above the controls and '
        'no more; a short one keeps its height at the bottom', (tester) async {
      await tester.pumpWidget(capsule());
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pumpWidget(
        capsule(
          compact: true,
          interaction: const SingleChildScrollView(
            key: Key('panel'),
            child: SizedBox(height: 2000),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final controls = tester.getRect(end);
      final tall = tester.getRect(panel);
      expect(tall.top, moreOrLessEquals(0, epsilon: 1));
      expect(tall.bottom, lessThanOrEqualTo(controls.top));
      expect(tall.height, greaterThan(640 * 0.5));
      expect(end.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(
        capsule(
          compact: true,
          interaction: const SizedBox(key: Key('panel'), height: 120),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      final short = tester.getRect(panel);
      expect(short.height, 120);
      expect(short.bottom, moreOrLessEquals(tall.bottom, epsilon: 1));
      // The caption is still readable above it.
      expect(
        tester
            .getRect(
              find.textContaining(
                'Looking for places that are open now…',
                findRichText: true,
              ),
            )
            .bottom,
        lessThanOrEqualTo(short.top),
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('with a connection banner, the progress phrase and text at '
        '200 %: the panel takes what is left, nothing overflows', (
      tester,
    ) async {
      tester.platformDispatcher.textScaleFactorTestValue = 2;
      addTearDown(tester.platformDispatcher.clearAllTestValues);
      await tester.pumpWidget(
        capsule(
          state: VoiceState.reconnecting,
          progress: 'Searching nearby',
          compact: true,
          interaction: const SingleChildScrollView(
            key: Key('panel'),
            child: SizedBox(height: 2000),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 600));
      expect(tester.takeException(), isNull);
      final banner = tester.getRect(
        find.byKey(const Key('nexa_voice_connection_banner')),
      );
      final r = tester.getRect(panel);
      expect(r.top, greaterThanOrEqualTo(banner.bottom));
      expect(r.bottom, lessThanOrEqualTo(tester.getRect(end).top));
      expect(end.hitTestable(), findsOneWidget);
    });
  });
}
