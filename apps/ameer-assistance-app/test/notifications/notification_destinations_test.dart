import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:nexa_example/notifications/notification_destinations.dart';

import 'fakes.dart';

void main() {
  final now = DateTime.utc(2026, 11, 30, 12);

  Future<(GoRouter, List<String>)> router(WidgetTester tester) async {
    final visited = <String>[];
    Widget page(String name) => Builder(
      builder: (context) {
        visited.add(GoRouterState.of(context).uri.toString());
        return Text(name);
      },
    );
    final r = GoRouter(
      routes: [
        GoRoute(
          path: '/',
          builder: (_, _) => page('home'),
          routes: [
            GoRoute(path: 'settings', builder: (_, _) => page('settings')),
            GoRoute(path: 'orders/:id', builder: (_, _) => page('order')),
          ],
        ),
        GoRoute(path: '/c/:id', builder: (_, _) => page('chat')),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    return (r, visited);
  }

  testWidgets('conversation, chat and allowlisted route open', (tester) async {
    final (r, _) = await router(tester);
    final d = NotificationDestinations.standard(now: () => now);

    expect(
      await d.open(
        r,
        sample('1', destination: {'kind': 'conversation', 'id': 'conv_7'}),
      ),
      NotificationOpenResult.opened,
    );
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/c/conv_7');

    expect(
      await d.open(r, sample('2', destination: {'kind': 'chat'})),
      NotificationOpenResult.opened,
    );
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/c/new');

    expect(
      await d.open(
        r,
        sample('3', destination: {'kind': 'route', 'path': '/settings'}),
      ),
      NotificationOpenResult.opened,
    );
    await tester.pumpAndSettle();
    expect(r.state.uri.toString(), '/settings');
  });

  testWidgets('unsafe, unknown, expired and unhandled → details', (
    tester,
  ) async {
    final (r, _) = await router(tester);
    final d = NotificationDestinations.standard(now: () => now);
    Future<NotificationOpenResult> open(
      Map<String, Object?>? dest, {
      DateTime? expiresAt,
      Map<String, Object?>? resource,
    }) => d.open(
      r,
      sample('x', destination: dest, expiresAt: expiresAt, resource: resource),
    );

    expect(
      await open({'kind': 'route', 'path': 'https://evil.example/x'}),
      NotificationOpenResult.details,
    );
    expect(
      await open({'kind': 'route', 'path': '/settings/../dev'}),
      NotificationOpenResult.details,
    );
    expect(
      await open({'kind': 'route', 'path': '/dev'}),
      NotificationOpenResult.details,
      reason: 'not allowlisted',
    );
    expect(
      await open({'kind': 'conversation', 'id': '../../x'}),
      NotificationOpenResult.unavailable,
    );
    expect(await open({'kind': 'hologram'}), NotificationOpenResult.details);
    expect(
      await open({
        'kind': 'chat',
      }, expiresAt: now.subtract(const Duration(minutes: 1))),
      NotificationOpenResult.details,
      reason: 'expired never navigates',
    );
    expect(
      await open(null, resource: {'type': 'order', 'id': '9'}),
      NotificationOpenResult.details,
      reason: 'no page for orders in this app',
    );
    expect(await open(null), NotificationOpenResult.details);
  });

  testWidgets('a service registers its resource handler', (tester) async {
    final (r, _) = await router(tester);
    final d = NotificationDestinations.standard(now: () => now)
      ..registerResource('order', (router, n, _) async {
        final id = n.resource!.id;
        if (id == 'gone') return NotificationOpenResult.unavailable;
        unawaited(router.push<void>('/orders/$id'));
        return NotificationOpenResult.opened;
      });
    final order = sample('o', resource: {'type': 'order', 'id': '42'});
    expect(d.canOpen(order), isTrue);
    final pending = d.open(r, order);
    await tester.pumpAndSettle();
    expect(await pending, NotificationOpenResult.opened);
    expect(r.state.uri.toString(), '/orders/42');
    expect(
      await d.open(r, sample('g', resource: {'type': 'order', 'id': 'gone'})),
      NotificationOpenResult.unavailable,
    );
  });
}
