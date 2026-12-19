import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

import '../helpers.dart';

void main() {
  group('nexaTextDirectionOf', () {
    test('first strong character decides', () {
      expect(nexaTextDirectionOf('Hello, عالم'), TextDirection.ltr);
      expect(nexaTextDirectionOf('مرحبا world'), TextDirection.rtl);
      expect(nexaTextDirectionOf('123 — مرحبا'), TextDirection.rtl);
      expect(nexaTextDirectionOf('**Bold** text'), TextDirection.ltr);
      expect(nexaTextDirectionOf('42 😊'), isNull);
    });
  });

  group('NexaRichText', () {
    String plain(WidgetTester tester) => tester
        .widgetList<RichText>(find.byType(RichText))
        .map((r) => r.text.toPlainText())
        .join('\n')
        // Bidi isolates are invisible.
        .replaceAll(RegExp('[\u2066-\u2069]'), '');

    testWidgets('renders headings, lists and inline marks without syntax', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          const NexaRichText(
            '### Data & Analysis\n'
            '- Analyze **trends** in text\n'
            '2. Use `code` and *care*\n'
            '\n'
            'What would you like help with today?',
          ),
        ),
      );
      final text = plain(tester);
      expect(text, contains('Data & Analysis'));
      expect(text, contains('Analyze trends in text'));
      expect(text, contains('Use code and care'));
      expect(text, isNot(contains('**')));
      expect(text, isNot(contains('###')));
      expect(find.text('•'), findsOneWidget);
      expect(find.text('2.'), findsOneWidget);
    });

    testWidgets('ranges, bounds and code keep their order in Arabic', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          const NexaRichText(
            '- **Hemoglobin:** `10.2 g/dL` – أقل من المجال (`12.0 - 16.0`).\n'
            '- الصوديوم 135 ضمن 135 - 145 والـ CRP <0.5 mg/L بتاريخ 2026-04-08\n'
            '\n'
            'المصادر: [1] Hemoglobin Test، [2] Hematocrit Test',
          ),
          locale: const Locale('ar'),
        ),
      );
      final raw = tester
          .widgetList<RichText>(find.byType(RichText))
          .map((r) => r.text.toPlainText())
          .join('\n');
      // Code: first-strong isolate; measurements in Arabic text: LTR.
      expect(raw, contains('\u206812.0 - 16.0\u2069'));
      expect(raw, contains('\u206810.2 g/dL\u2069'));
      expect(raw, contains('\u2066135 - 145\u2069'));
      expect(raw, contains('\u2066<0.5\u2069'));
      expect(raw, contains('\u20662026-04-08\u2069'));
      // A citation mark stays with its source after Arabic text.
      expect(raw, contains('\u2066[1]\u2069 Hemoglobin Test'));
      // The characters themselves are unchanged.
      expect(plain(tester), contains('(12.0 - 16.0)'));
      expect(plain(tester), contains('CRP <0.5 mg/L'));
    });

    testWidgets('an English reply stays LTR inside the Arabic UI', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(
          NexaMessageBubble(
            message: ChatMessage(
              id: const MessageId('m'),
              role: MessageRole.assistant,
              text: 'Analyze trends in text data.',
              status: MessageStatus.completed,
              createdAt: DateTime(2026),
            ),
          ),
          locale: const Locale('ar'),
        ),
      );
      final rich = tester.widget<RichText>(
        find.byWidgetPredicate(
          (w) =>
              w is RichText &&
              w.text.toPlainText() == 'Analyze trends in text data.',
        ),
      );
      expect(rich.textDirection, TextDirection.ltr);
      expect(find.byKey(const Key('nexa_message_copy')), findsOneWidget);
    });

    testWidgets('unterminated code fence while streaming is still shown', (
      tester,
    ) async {
      await tester.pumpWidget(
        harness(const NexaRichText('Try:\n```\nprint(1)')),
      );
      expect(plain(tester), contains('print(1)'));
    });
  });
}
