// Tap mapping (§6 of the AMEER handoff) onto this app's router:
// order/reservation open their conversation first, conversation opens
// conversation_id, restaurant/none/unknown fall back to the Center.
import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';

import 'fakes.dart';

void main() {
  Future<GoRouter> router(WidgetTester tester) async {
    final r = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => const Text('home'),
          routes: [
            GoRoute(
              path: 'restaurants/:id',
              builder: (_, _) => const Text('restaurant'),
            ),
          ],
        ),
        GoRoute(path: '/c/:id', builder: (_, _) => const Text('chat')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    return r;
  }

  for (final kind in ['order', 'reservation']) {
    testWidgets('$kind with conversation_id opens that conversation', (
      tester,
    ) async {
      final r = await router(tester);
      final d = NotificationDestinations.standard();
      final n = sample('1', kind: kind, conversationId: 'cnv_7Hq2LmXw0aRt');
      expect(d.canOpen(n), isTrue);
      expect(await d.open(r, n), NotificationOpenResult.opened);
      await tester.pumpAndSettle();
      expect(r.state.uri.toString(), '/c/cnv_7Hq2LmXw0aRt');
    });

    testWidgets('$kind without conversation_id: the Center', (tester) async {
      final r = await router(tester);
      final d = NotificationDestinations.standard();
      final n = sample('1', kind: kind);
      expect(d.canOpen(n), isFalse);
      expect(await d.open(r, n), NotificationOpenResult.details);
      expect(r.state.uri.toString(), '/');
    });
  }

  testWidgets('conversation opens conversation_id (or id)', (tester) async {
    final r = await router(tester);
    final d = NotificationDestinations.standard();
    expect(
      await d.open(
        r,
        sample(
          '1',
          kind: 'conversation',
          destinationId: null,
          conversationId: 'cnv_1',
        ),
      ),
      NotificationOpenResult.opened,
    );
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/c/cnv_1');
  });

  testWidgets('restaurant, none and unknown kinds: the Center', (tester) async {
    final r = await router(tester);
    final d = NotificationDestinations.standard();
    for (final kind in ['restaurant', 'none', 'wallet']) {
      expect(
        await d.open(r, sample('1', kind: kind)),
        NotificationOpenResult.details,
        reason: kind,
      );
    }
    expect(r.state.uri.toString(), '/');
  });

  testWidgets('an unsafe conversation id is not navigated to', (tester) async {
    final r = await router(tester);
    final d = NotificationDestinations.standard();
    final n = sample('1', kind: 'conversation', conversationId: '../x');
    expect(d.canOpen(n), isFalse);
    expect(await d.open(r, n), NotificationOpenResult.unavailable);
    expect(r.state.uri.toString(), '/');
  });

  testWidgets('a screen added later registers its kind', (tester) async {
    final r = await router(tester);
    final d = NotificationDestinations.standard()
      ..register('restaurant', (router, _, dest) {
        unawaited(router.push<void>('/restaurants/${dest.id}'));
        return NotificationOpenResult.opened;
      });
    final n = sample('1', kind: 'restaurant', destinationId: 'r1');
    expect(d.canOpen(n), isTrue);
    expect(await d.open(r, n), NotificationOpenResult.opened);
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/restaurants/r1');
  });
}
