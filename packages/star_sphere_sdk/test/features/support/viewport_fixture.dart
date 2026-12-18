// Shared fixture of the "full conversation viewport" tests: an interaction
// API that records answers and lists what is open, a chat-shaped page
// around `StarSphereInteractionHost`, and long / short documents made from
// the vendored contract fixtures.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'call_host.dart';
import 'interaction_fixture.dart';

/// Records every answer; `GET …?open=true` returns [open].
final class VpApi implements StarSphereInteractionApi {
  final List<(String, InteractionAnswer)> answers = [];
  List<Map<String, Object?>> open = [];
  int openCalls = 0;
  Future<InteractionView> Function(String id, InteractionAnswer a)? onAnswer;

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async {
    openCalls++;
    return [for (final v in open) InteractionView.tryParse(v)!];
  }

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
    final f = onAnswer;
    if (f == null) {
      throw const StarSphereInteractionException(code: 'unavailable');
    }
    return f(interactionId, answer);
  }
}

typedef VpState = ({
  VpApi api,
  StarSphereInteractionController ix,
  StarSphereActiveInteractionController active,
  RecordingDiagnostics diagnostics,
});

/// A started controller pair (no arming hold unless [arming] is given).
/// Disposed by [vpFinish] inside the test.
Future<VpState> vpStart(
  WidgetTester tester, {
  Duration arming = Duration.zero,
  bool fromCall = false,
  ValueListenable<bool>? online,
}) async {
  final api = VpApi();
  final diagnostics = RecordingDiagnostics();
  final ix = StarSphereInteractionController(
    api: api,
    diagnostics: diagnostics,
    presentArmingDelay: arming,
    reviewArmingDelay: arming,
    fromCall: fromCall,
  );
  await tester.runAsync(
    () => ix.attachSession(fxSession, grantedTokens: fxGranted9),
  );
  final active = StarSphereActiveInteractionController(
    ix,
    selectHold: Duration.zero,
    online: online,
  );
  return (api: api, ix: ix, active: active, diagnostics: diagnostics);
}

Future<void> vpFinish(WidgetTester tester, VpState s) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 5));
  s.active.dispose();
  s.ix.dispose();
}

/// Sets the test view: size in dp, status bar / keyboard insets, text
/// scale and reduced motion (the real window values, which Focus reads).
void vpView(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  double top = 0,
  double keyboard = 0,
  double textScale = 1,
  bool reduceMotion = false,
}) {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1
    ..padding = FakeViewPadding(top: top)
    ..viewPadding = FakeViewPadding(top: top)
    ..viewInsets = FakeViewPadding(bottom: keyboard);
  tester.platformDispatcher
    ..textScaleFactorTestValue = textScale
    ..accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
      disableAnimations: reduceMotion,
    );
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
}

Map<String, Object?> vpReviewView(
  String id, {
  int revision = 1,
  int lines = 1,
  String risk = 'normal',
  String title = 'Request',
  String? supersedes,
  String state = 'presented',
}) => {
  ...fxViewJson(
    id,
    revision: revision,
    state: state,
    document: {
      'schema': 'interaction/v1',
      'kind': 'proposal',
      'title': {'en': title, 'ar': 'طلب'},
      'summary': {'en': '$title summary', 'ar': 'ملخص الطلب'},
      'risk': risk,
      'lines': [
        for (var i = 1; i <= lines; i++)
          {
            'id': 'l$i',
            'label': {'en': '$title line $i', 'ar': 'عنصر $i'},
            'quantity': 1,
          },
      ],
      'totals': [
        {
          'label': {'en': 'Total', 'ar': 'المجموع'},
          'amount': {'amount': '21600', 'currency': 'IQD'},
        },
      ],
    },
  ),
  'supersedes': ?supersedes,
};

/// A list of [n] rows (lazy from 12 on).
Map<String, Object?> vpListView(String id, int n, {String title = 'Results'}) =>
    fxViewJson(
      id,
      kind: 'cards',
      document: {
        'schema': 'interaction/v1',
        'kind': 'cards',
        'layout': 'list',
        'title': {'en': title, 'ar': 'النتائج'},
        'items': [for (var i = 1; i <= n; i++) fxItem('i$i', title: title)],
      },
    );

/// The contract's multi-selection list (pager, submit bar), as a list.
Map<String, Object?> vpMultiView(String id, {int items = 2}) {
  final doc = fxContractDoc('cards-multi-select-paged');
  final base = (doc['items']! as List).cast<Map<String, Object?>>();
  return fxView9(
    id,
    kind: 'cards',
    answerable: const ['select', 'invoke', 'more'],
    document: {
      ...doc,
      'layout': 'list',
      'items': [
        for (var i = 0; i < items; i++)
          {
            ...base[i % base.length],
            'id': 'p${i + 1}',
            'title': {'en': 'Add-on ${i + 1}', 'ar': 'إضافة ${i + 1}'},
          },
      ],
    },
  );
}

/// The contract's detail, with [sections] extra sections (long when many).
Map<String, Object?> vpDetailView(String id, {int sections = 0}) {
  final doc = fxContractDoc('detail-stay');
  return fxView9(
    id,
    kind: 'detail',
    answerable: const ['select', 'invoke'],
    document: {
      ...doc,
      'sections': [
        ...(doc['sections']! as List),
        for (var i = 0; i < sections; i++)
          {
            'title': {'en': 'More $i'},
            'facts': [
              for (var j = 0; j < 3; j++)
                {
                  'label': {'en': 'Fact $i.$j'},
                  'value': {'en': 'Value $i.$j'},
                },
            ],
          },
      ],
    },
  );
}

Map<String, Object?> vpFormView(String id) => fxView9(
  id,
  kind: 'form',
  answerable: const ['submit', 'cancel'],
  document: fxContractDoc('form-standalone'),
);

void vpPresent(VpState s, Map<String, Object?> view) =>
    s.ix.ingest(fxPresented(view['interaction_id']! as String, view: view));

/// A chat-shaped page: a header, the history (one chip per interaction),
/// the docked surface, a composer.
class VpPage extends StatelessWidget {
  const VpPage(
    this.active, {
    this.header = 56,
    this.focusOverApp = true,
    super.key,
  });

  final StarSphereActiveInteractionController active;
  final double header;
  final bool focusOverApp;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      SizedBox(key: const Key('vp_header'), height: header),
      Expanded(
        child: LayoutBuilder(
          builder: (context, box) {
            final keyboard = MediaQuery.viewInsetsOf(context).bottom;
            final h = box.maxHeight - keyboard;
            return StarSphereInteractionHost(
              active: active,
              focusOverApp: focusOverApp,
              dockedHeight: h - 56,
              overlayHeight: h,
              bottomInset: keyboard,
              builder: (context, docked) => Padding(
                padding: EdgeInsets.only(bottom: keyboard),
                child: Column(
                  children: [
                    Expanded(
                      child: ListenableBuilder(
                        listenable: active.interactions,
                        builder: (context, _) => ListView(
                          key: const Key('vp_history'),
                          children: [
                            const Text('history message'),
                            for (final e in active.interactions.interactions)
                              StarSphereInteractionReference(
                                active: active,
                                interactionId: e.id,
                              ),
                          ],
                        ),
                      ),
                    ),
                    ?docked,
                    const SizedBox(key: Key('vp_composer'), height: 56),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    ],
  );
}

Widget vpApp(
  Widget body, {
  Locale locale = const Locale('en'),
  bool resize = true,
  StarSphereClient? callOverlay,
}) => MaterialApp(
  locale: locale,
  localizationsDelegates: NexaLocale.delegates,
  supportedLocales: NexaLocale.supported,
  builder: callOverlay == null
      ? null
      : (context, child) =>
            StarSphereCallOverlay(client: callOverlay, child: child!),
  home: Scaffold(resizeToAvoidBottomInset: resize, body: body),
);

Finder vpKey(String k) => find.byKey(Key(k));

/// Frames until every surface motion is over (no pumpAndSettle: a spinner
/// or a countdown may be on screen).
Future<void> vpSettle(WidgetTester tester, [int frames = 20]) async {
  for (var i = 0; i < frames; i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
}

/// Whether [finder]'s widget receives a tap at its centre.
bool vpHittable(Finder finder) => finder.hitTestable().evaluate().isNotEmpty;

/// The lowest opacity an ancestor [Opacity] gives [finder] now (1: none).
double vpOpacity(WidgetTester tester, Finder finder) {
  var o = 1.0;
  for (final w in tester.widgetList<Opacity>(
    find.ancestor(of: finder, matching: find.byType(Opacity)),
  )) {
    if (w.opacity < o) o = w.opacity;
  }
  return o;
}
