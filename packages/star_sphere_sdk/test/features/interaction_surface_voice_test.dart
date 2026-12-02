// Voice policy of the Active Interaction Surface: a review opens as tall as
// its content, up to the space the call screen gives it (the earlier 42 %
// / 70 % caps are superseded); the call controls below stay on screen, and
// nothing overflows at phone size. A list still opens at 42 % and expands
// (interaction_call_control_test.dart).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

final class _Api implements StarSphereInteractionApi {
  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];
  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw UnimplementedError();
  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) => throw UnimplementedError();
}

void main() {
  testWidgets('a long review in a call takes the space it is given, more '
      'than the old 42 % cap, and the controls stay', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final ix = StarSphereInteractionController(
      api: _Api(),
      presentArmingDelay: Duration.zero,
    );
    addTearDown(ix.dispose);
    await tester.runAsync(
      () => ix.attachSession(
        'ses_tools',
        grantedTokens: const {'interactions', 'interactions.proposal/1'},
      ),
    );
    final active = StarSphereActiveInteractionController(ix);
    addTearDown(active.dispose);
    ix.ingest(
      ConversationEvent.tryParse({
        'type': 'interaction_presented',
        'event_id': 'evt_1',
        'session_id': 'ses_tools',
        'sequence': 1,
        'occurred_at': DateTime.utc(2026, 11, 30).toIso8601String(),
        'interaction_id': 'itx_V1',
        'tool_call_id': 'tc_1',
        'revision': 1,
        'kind': 'proposal',
        'state': 'presented',
        'requires_tap': true,
        'payload_version': 'pv_1',
        'answerable': ['approve', 'reject', 'cancel'],
        'document': {
          'schema': 'interaction/v1',
          'kind': 'proposal',
          'title': {'en': 'Order'},
          'summary': {'en': 'Order 8 items.'},
          'risk': 'high',
          'lines': [
            for (var i = 0; i < 8; i++)
              {
                'id': 'l$i',
                'label': {'en': 'Line $i'},
                'quantity': 1,
              },
          ],
        },
        'confirmation': {'ui': true, 'voice': false},
      })!,
    );
    await tester.pumpWidget(
      MaterialApp(
        localizationsDelegates: NexaLocale.delegates,
        home: Scaffold(
          body: Column(
            children: [
              // The call screen bounds the panel above its controls.
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 600),
                child: StarSphereInteractionSurface(
                  active: active,
                  availableHeight: 844,
                  voice: true,
                ),
              ),
              const Expanded(child: Placeholder(key: Key('call_controls'))),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    final panel = tester.getSize(find.byKey(const Key('ix_surface')));
    expect(panel.height, greaterThan(844 * 0.42 + 1));
    expect(panel.height, lessThanOrEqualTo(600));
    expect(
      tester.getSize(find.byKey(const Key('call_controls'))).height,
      greaterThanOrEqualTo(844 - 600),
    );
    // Nothing to expand: it already has the height its content needs.
    expect(find.byKey(const Key('ix_surface_expand')), findsNothing);
    expect(find.byKey(const Key('ix_surface_collapse')), findsNothing);
    expect(
      find.byKey(const Key('ix_confirm_itx_V1')).hitTestable(),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
