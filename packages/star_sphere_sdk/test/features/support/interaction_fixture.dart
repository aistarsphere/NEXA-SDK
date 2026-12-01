// Shared fixture of the 2026-11-30 audit's interaction UI tests: a fake
// interaction API, event builders and a small app shell.
import 'dart:convert';
import 'dart:io';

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

/// The Draft 8 tokens plus every Draft 9 one (contract §15).
const fxGranted9 = {
  ...fxGranted,
  'interactions.values/1',
  'interactions.cards/2',
  'interactions.form/2',
  'interactions.detail/1',
  'interactions.receipt/1',
};

Object? _asView(Object? v, [String? key]) {
  if (v is List) return [for (final e in v) _asView(e)];
  if (v is! Map) return v;
  if (key == 'next') return <String, Object?>{};
  final invoke = v['kind'] == 'invoke';
  return {
    for (final MapEntry(key: k, :value) in v.entries)
      if (!(invoke && (k == 'tool' || k == 'arguments')))
        k as String: _asView(value, k),
  };
}

/// A vendored contract fixture (Engine commit e33936f) in its client VIEW
/// shape: `invoke` without `tool` / `arguments`, `page.next: {}`. The
/// fixture's own `expires_at` (a fixed instant) is left out unless
/// [expiresAt] gives one.
Map<String, Object?> fxContractDoc(String name, {DateTime? expiresAt}) {
  final doc =
      (_asView(
                jsonDecode(
                  File(
                    '../star_sphere_core/test/fixtures/interaction_v1/'
                    'fixtures/valid/$name.json',
                  ).readAsStringSync(),
                ),
              )!
              as Map)
          .cast<String, Object?>()
        ..remove('expires_at');
  return {...doc, 'expires_at': ?expiresAt?.toUtc().toIso8601String()};
}

/// A Draft 9 view (`detail`, `form`, `receipt`, or a `cards` with the
/// Draft 9 members).
Map<String, Object?> fxView9(
  String id, {
  required String kind,
  required Map<String, Object?> document,
  List<String> answerable = const [],
  String state = 'presented',
  Map<String, Object?>? outcome,
}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_$id',
  'revision': 1,
  'kind': kind,
  'state': state,
  'requires_tap': false,
  'answerable': answerable,
  'document': document,
  'outcome': ?outcome,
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
  String? reason,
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
  'reason': ?reason,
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
fxStart(
  WidgetTester tester, {
  Duration arming = Duration.zero,
  Set<String> granted = fxGranted,
}) async {
  final api = FxApi();
  final ix = StarSphereInteractionController(
    api: api,
    presentArmingDelay: arming,
  );
  await tester.runAsync(
    () => ix.attachSession(fxSession, grantedTokens: granted),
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
