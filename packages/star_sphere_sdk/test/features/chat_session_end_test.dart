// Design "Session recovery & end": a divider "Session ended · <time>"
// marks where the session ended in the history; what is above keeps its
// state, and the end text stays in place of the composer.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

Widget _app(Widget child, {Locale locale = const Locale('en')}) => MaterialApp(
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  locale: locale,
  home: Scaffold(body: child),
);

void main() {
  group('chat', () {
    late StarSphereClient client;
    tearDown(() => client.dispose());

    ChatBloc blocOf(WidgetTester tester) => tester
        .element(find.byKey(const Key('nexa_composer_field')))
        .read<ChatBloc>();

    testWidgets('the end of the session leaves a timed divider below the '
        'conversation; the end text stays', (tester) async {
      client = await initMockClient();
      await tester.pumpWidget(_app(client.chatView()));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('nexa_composer_field')),
        'hello',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('nexa_composer_send')));
      await tester.pumpAndSettle();
      expect(find.byType(StarSphereSessionEndDivider), findsNothing);

      blocOf(tester).add(const ChatEnded());
      await tester.pumpAndSettle();
      final divider = find.byType(StarSphereSessionEndDivider);
      expect(divider, findsOneWidget);
      expect(find.textContaining('Session ended · '), findsOneWidget);
      expect(find.byKey(const Key('nexa_session_ended')), findsOneWidget);
      // Below everything that was in the conversation.
      final hello = find.text('hello').first;
      expect(
        tester.getTopLeft(divider).dy,
        greaterThan(tester.getBottomLeft(hello).dy),
      );
    });
    testWidgets('an expired session renewed by Retry: one divider between '
        'the old and the new messages', (tester) async {
      client = await initMockClient();
      await tester.pumpWidget(_app(client.chatView()));
      await tester.pumpAndSettle();
      Future<void> send(String text) async {
        await tester.enterText(
          find.byKey(const Key('nexa_composer_field')),
          text,
        );
        await tester.pump();
        await tester.tap(find.byKey(const Key('nexa_composer_send')));
        await tester.pumpAndSettle();
      }

      await send('before');
      final bloc = blocOf(tester);
      final first = bloc.state.conversation.sessionId;
      bloc.add(const ChatTransportFailed(SessionExpiredException()));
      await tester.pumpAndSettle();
      if (find.text('Retry').evaluate().isNotEmpty) {
        await tester.tap(find.text('Retry'));
        await tester.pumpAndSettle();
      }
      await send('after');
      expect(bloc.state.conversation.sessionId, isNot(first));
      final divider = find.byType(StarSphereSessionEndDivider);
      expect(divider, findsOneWidget);
      expect(
        tester.getTopLeft(divider).dy,
        greaterThan(tester.getBottomLeft(find.text('before').first).dy),
      );
      expect(
        tester.getTopLeft(find.text('after').first).dy,
        greaterThan(tester.getBottomLeft(divider).dy),
      );
    });
  });

  group('divider', () {
    testWidgets('today: the time only', (tester) async {
      final now = DateTime(2026, 11, 30, 21, 10);
      await withClock(Clock.fixed(now), () async {
        await tester.pumpWidget(
          _app(StarSphereSessionEndDivider(endedAt: now)),
        );
      });
      expect(find.text('Session ended · 9:10 PM'), findsOneWidget);
    });

    testWidgets('yesterday, in Arabic', (tester) async {
      final now = DateTime(2026, 11, 30, 10);
      await withClock(Clock.fixed(now), () async {
        await tester.pumpWidget(
          _app(
            StarSphereSessionEndDivider(
              endedAt: DateTime(2026, 11, 29, 21, 10),
            ),
            locale: const Locale('ar'),
          ),
        );
      });
      final text = tester
          .widget<Text>(find.byKey(const Key('nexa_session_end_text')))
          .data!;
      expect(text, startsWith('انتهت الجلسة · أمس '));
    });

    testWidgets('no known time: "Session ended"', (tester) async {
      await tester.pumpWidget(_app(const StarSphereSessionEndDivider()));
      expect(find.text('Session ended'), findsOneWidget);
    });
  });
}
