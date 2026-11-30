// Shared fixture of the 2026-11-30 audit's interaction UI tests: a fake
// interaction API, event builders and a small app shell.
import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const fxSession = 'ses_1';
const fxGranted = {
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

final class FxApi implements StarSphereInteractionApi {
  final List<(String, InteractionAnswer)> answers = [];
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) =>
      throw const StarSphereInteractionException(code: 'interaction_not_found');

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) {
    answers.add((interactionId, answer));
    return onAnswer!(interactionId, answer);
  }
}

Map<String, Object?> fxProposalDoc({
  String risk = 'normal',
  bool totals = true,
}) => {
  'schema': 'interaction/v1',
  'kind': 'proposal',
  'title': {'en': 'Request', 'ar': 'طلب'},
  'summary': {'en': 'Three lines.', 'ar': 'ثلاثة عناصر.'},
  'risk': risk,
  'lines': [
    {
      'id': 'l1',
      'label': {'en': 'Line 1'},
      'quantity': 1,
    },
  ],
  if (totals)
    'totals': [
      {
        'label': {'en': 'Total'},
        'amount': {'amount': '21600', 'currency': 'IQD'},
      },
    ],
};

Map<String, Object?> fxItem(
  String id, {
  String title = 'Item',
  String? price,
  List<String> badges = const [],
  String? fact,
}) => {
  'id': id,
  'title': {'en': '$title $id'},
  if (price != null) 'price': {'amount': price, 'currency': 'IQD'},
  if (badges.isNotEmpty)
    'badges': [
      for (final b in badges) {'en': b},
    ],
  if (fact != null)
    'facts': [
      {
        'label': {'en': ''},
        'value': {'en': fact},
      },
    ],
  'actions': [
    {
      'id': 'choose',
      'label': {'en': 'Choose'},
      'kind': 'select',
    },
  ],
};

Map<String, Object?> fxCardsDoc({List<Map<String, Object?>>? items}) => {
  'schema': 'interaction/v1',
  'kind': 'cards',
  'layout': 'list',
  'title': {'en': 'Results'},
  'items': items ?? [fxItem('i1')],
};

Map<String, Object?> fxViewJson(
  String id, {
  String kind = 'proposal',
  String state = 'presented',
  int revision = 1,
  Map<String, Object?>? document,
  DateTime? expiresAt,
  Map<String, Object?>? outcome,
  String? toolCallId,
}) => {
  'interaction_id': id,
  'tool_call_id': toolCallId ?? 'tc_$id',
  'revision': revision,
  'kind': kind,
  'state': state,
  'requires_tap': false,
  'payload_version': kind == 'proposal' ? 'pv_$revision' : null,
  'answerable': kind == 'cards'
      ? ['select']
      : ['approve', 'reject', 'cancel', 'edit'],
  'document': document ?? (kind == 'cards' ? fxCardsDoc() : fxProposalDoc()),
  'confirmation': {'ui': true, 'voice': false},
  'expires_at': ?expiresAt?.toIso8601String(),
  'outcome': ?outcome,
};

int _seq = 0;

ConversationEvent fxPresented(String id, {Map<String, Object?>? view}) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_${++_seq}',
      'session_id': fxSession,
      'sequence': _seq,
      'occurred_at': clock.now().toUtc().toIso8601String(),
      ...view ?? fxViewJson(id),
    })!;

ConversationEvent fxUpdated(
  String id,
  String state, {
  Map<String, Object?>? outcome,
}) => ConversationEvent.tryParse({
  'type': 'interaction_updated',
  'event_id': 'evt_${++_seq}',
  'session_id': fxSession,
  'sequence': _seq,
  'occurred_at': clock.now().toUtc().toIso8601String(),
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'state': state,
  'outcome': ?outcome,
})!;

Widget fxApp(
  Widget child, {
  Locale locale = const Locale('en'),
  double textScale = 1,
  StarSphereInteractionStyle? style,
}) => MaterialApp(
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  locale: locale,
  home: Builder(
    builder: (context) {
      final body = MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: Scaffold(body: child),
      );
      return style == null
          ? body
          : StarSphereInteractionTheme(style: style, child: body);
    },
  ),
);

/// The chat layout: history, then the docked surface.
Widget fxHost(StarSphereActiveInteractionController active) =>
    StarSphereInteractionHost(
      active: active,
      // Inside the 800 × 600 test view.
      dockedHeight: 440,
      overlayHeight: 560,
      builder: (context, docked) => Column(
        children: [
          Expanded(
            child: Center(
              child: TextButton(
                key: const Key('history'),
                onPressed: () {},
                child: const Text('history message'),
              ),
            ),
          ),
          ?docked,
        ],
      ),
    );

Finder fxKey(String k) => find.byKey(Key(k));

/// A started controller pair (zero arming hold unless [arming] is given).
Future<
  ({
    FxApi api,
    StarSphereInteractionController ix,
    StarSphereActiveInteractionController active,
  })
>
fxStart(WidgetTester tester, {Duration arming = Duration.zero}) async {
  final api = FxApi();
  final ix = StarSphereInteractionController(
    api: api,
    presentArmingDelay: arming,
  );
  await tester.runAsync(
    () => ix.attachSession(fxSession, grantedTokens: fxGranted),
  );
  final active = StarSphereActiveInteractionController(ix);
  addTearDown(() {
    active.dispose();
    ix.dispose();
  });
  return (api: api, ix: ix, active: active);
}

/// Lets the surface's open / close motion finish (no pumpAndSettle: a
/// spinner or a countdown may be on screen).
Future<void> fxSettle(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pump(const Duration(milliseconds: 400));
}
