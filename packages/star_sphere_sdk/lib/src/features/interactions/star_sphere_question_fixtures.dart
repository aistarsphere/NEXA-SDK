import 'package:clock/clock.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';

/// The fixture questions of [StarSphereQuestionFixtures] (DEV ONLY,
/// SIMULATED, synthetic data).
enum StarSphereQuestionFixture {
  /// One text question from a tool with an escape choice: a lab report's
  /// reference range (synthetic values).
  labRange,

  /// A group of three (single choice, multiple choice, free text) from a
  /// restaurant (synthetic).
  restaurantGroup,

  /// The assistant asks alone, before any tool (single choice).
  alone,
}

/// **DEV ONLY / SIMULATED.** Shows a fixture question card in the chat of
/// a development build and answers it locally: nothing is sent to the
/// platform, nothing is stored in the conversation's history, and the
/// session's capabilities are not consulted.
///
/// Does nothing unless [enabled] is true: pass it only from a dev menu of
/// a debug build, never in production.
///
/// ```dart
/// const StarSphereQuestionFixtures(enabled: kDebugMode).present(
///   client.interactions,
///   StarSphereQuestionFixture.labRange,
/// );
/// ```
///
/// A submit comes back accepted after [answerDelay] (the card folds to its
/// answer chip); a skip comes back cancelled (`user_cancelled`).
final class StarSphereQuestionFixtures {
  const StarSphereQuestionFixtures({
    required this.enabled,
    this.answerDelay = const Duration(milliseconds: 600),
  });

  /// Off (the default for anything but a dev build): [present] does
  /// nothing.
  final bool enabled;

  /// How long the simulated answer takes (to see "Sending…").
  final Duration answerDelay;

  static int _seq = 0;

  /// The document of [fixture] (the published question shape; synthetic).
  static Map<String, Object?> document(StarSphereQuestionFixture fixture) =>
      switch (fixture) {
        StarSphereQuestionFixture.labRange => _lab,
        StarSphereQuestionFixture.restaurantGroup => _group,
        StarSphereQuestionFixture.alone => _alone,
      };

  /// Injects [fixture] into [controller] (the chat's interactions,
  /// `StarSphereClient.interactions`) as a presented question of the
  /// current conversation. Returns its interaction id, or null when not
  /// [enabled].
  String? present(
    StarSphereInteractionController controller,
    StarSphereQuestionFixture fixture,
  ) {
    if (!enabled) return null;
    final id = 'itx_fixture_${fixture.name}_${++_seq}';
    final doc = document(fixture);
    final view = InteractionView.tryParse({
      'interaction_id': id,
      'tool_call_id': '',
      'revision': 1,
      'kind': 'form',
      'origin': fixture == StarSphereQuestionFixture.alone ? 'engine' : 'tool',
      'state': 'presented',
      'answerable': ['submit', 'cancel'],
      'document': doc,
    })!;
    controller.presentSimulated(
      view,
      answer: (a) async {
        await Future<void>.delayed(answerDelay);
        return switch (a.action) {
          InteractionAction.cancel => view.copyWith(
            state: InteractionState.cancelled,
            reason: InteractionReason.userCancelled,
            answerable: const {},
          ),
          _ => view.copyWith(
            answerable: const {},
            outcome: InteractionOutcome({
              'answered': {
                'via': 'ui',
                'values': a.values ?? const {},
                'at': clock.now().toUtc().toIso8601String(),
              },
            }),
          ),
        };
      },
    );
    return id;
  }
}

// The documents below equal the `document` of the versioned fixtures in
// test/fixtures/interaction_question/ (a test keeps them in sync).
const Map<String, Object?> _lab = {
  'schema': 'interaction/v1',
  'kind': 'form',
  'intent': 'question',
  'title': {'ar': 'سؤال واحد حتى أكمل', 'en': 'One question to finish'},
  'fields': [
    {
      'id': 'q_range',
      'type': 'text',
      'required': false,
      'label': {
        'ar': 'ما المدى الطبيعي المطبوع بجانب الفيريتين في ورقة التحليل؟',
        'en': 'What normal range is printed next to Ferritin on the report?',
      },
      'help': {
        'ar': 'أحتاجه لأقول إن كانت النتيجة 45 ng/mL طبيعية. لن أخمّن المدى.',
        'en':
            "I need it to say whether 45 ng/mL is normal. I won't guess the range.",
      },
      'max_length': 80,
    },
    {
      'id': 'not_printed',
      'type': 'toggle',
      'required': false,
      'label': {'ar': 'غير مطبوع في الورقة', 'en': 'Not printed on the sheet'},
    },
  ],
};

const Map<String, Object?> _group = {
  'schema': 'interaction/v1',
  'kind': 'form',
  'intent': 'question',
  'title': {'ar': '3 أسئلة عن طلبك', 'en': '3 questions about your order'},
  'fields': [
    {
      'id': 'q_size',
      'type': 'choice',
      'required': true,
      'label': {'ar': 'ما حجم الكباب؟', 'en': 'Which kebab size?'},
      'options': [
        {
          'id': 'regular',
          'label': {'ar': 'عادي', 'en': 'Regular'},
        },
        {
          'id': 'large',
          'label': {'ar': 'كبير', 'en': 'Large'},
        },
        {
          'id': 'family',
          'label': {'ar': 'عائلي', 'en': 'Family'},
        },
      ],
    },
    {
      'id': 'q_remove',
      'type': 'multi_choice',
      'required': false,
      'label': {'ar': 'هل تريد حذف شيء؟', 'en': 'Anything to leave out?'},
      'options': [
        {
          'id': 'no_onion',
          'label': {'ar': 'بدون بصل', 'en': 'No onion'},
        },
        {
          'id': 'no_spicy',
          'label': {'ar': 'بدون حار', 'en': 'Not spicy'},
        },
        {
          'id': 'no_tomato',
          'label': {'ar': 'بدون طماطم', 'en': 'No tomato'},
        },
      ],
      'max_selected': 3,
    },
    {
      'id': 'q_note',
      'type': 'text',
      'required': false,
      'label': {'ar': 'ملاحظة للمطعم', 'en': 'A note for the restaurant'},
      'max_length': 200,
    },
  ],
};

const Map<String, Object?> _alone = {
  'schema': 'interaction/v1',
  'kind': 'form',
  'intent': 'question',
  'title': {'ar': 'قبل أن أبحث', 'en': 'Before I search'},
  'fields': [
    {
      'id': 'q_people',
      'type': 'choice',
      'required': true,
      'label': {
        'ar': 'الطعام لكم شخص؟',
        'en': 'How many people is the food for?',
      },
      'options': [
        {
          'id': 'p1',
          'label': {'ar': 'شخص واحد', 'en': 'One person'},
        },
        {
          'id': 'p2',
          'label': {'ar': 'شخصان', 'en': 'Two people'},
        },
        {
          'id': 'p3_4',
          'label': {'ar': '3 إلى 4', 'en': '3 to 4'},
        },
        {
          'id': 'p5_plus',
          'label': {'ar': 'أكثر من 4', 'en': 'More than 4'},
        },
      ],
    },
  ],
};
