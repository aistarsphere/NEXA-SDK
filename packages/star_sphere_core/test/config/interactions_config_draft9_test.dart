import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

void main() {
  const d8 = [
    'interactions',
    'interactions.proposal/1',
    'interactions.form/1',
    'interactions.cards/1',
  ];

  test('off requests nothing', () {
    expect(StarSphereInteractionsConfig.off.requestedTokens, isEmpty);
    expect(const StarSphereInteractionsConfig().enabled, isFalse);
  });

  test('`all` is still exactly the Draft 8 tokens', () {
    expect(StarSphereInteractionsConfig.all.requestedTokens, d8);
    expect(
      StarSphereInteractionsConfig.all,
      const StarSphereInteractionsConfig(
        proposal: true,
        form: true,
        cards: true,
      ),
    );
  });

  test('each Draft 9 token has its own switch', () {
    expect(const StarSphereInteractionsConfig(values: true).requestedTokens, [
      'interactions',
      'interactions.values/1',
    ]);
    expect(
      const StarSphereInteractionsConfig(standaloneForm: true).requestedTokens,
      ['interactions', 'interactions.form/2'],
    );
    expect(const StarSphereInteractionsConfig(detail: true).requestedTokens, [
      'interactions',
      'interactions.detail/1',
    ]);
    expect(const StarSphereInteractionsConfig(receipt: true).requestedTokens, [
      'interactions',
      'interactions.receipt/1',
    ]);
  });

  test('cards/2 is requested together with cards/1', () {
    expect(const StarSphereInteractionsConfig(cardsV2: true).requestedTokens, [
      'interactions',
      'interactions.cards/1',
      'interactions.cards/2',
    ]);
    expect(
      const StarSphereInteractionsConfig(
        cards: true,
        cardsV2: true,
      ).requestedTokens,
      ['interactions', 'interactions.cards/1', 'interactions.cards/2'],
    );
  });

  test('draft9 is everything, within the 16-token request limit', () {
    final tokens = StarSphereInteractionsConfig.draft9.requestedTokens;
    expect(tokens, [
      ...d8,
      'interactions.values/1',
      'interactions.cards/2',
      'interactions.form/2',
      'interactions.detail/1',
      'interactions.receipt/1',
      // PROPOSED (not published by the Engine): the question interaction.
      'interactions.question/1',
    ]);
    expect(tokens.toSet(), hasLength(tokens.length));
    expect(tokens.every((t) => t.length <= 64), isTrue);
    // Voice sends these plus `hostActions` (≤ 16 strings).
    expect(tokens.length + 1, lessThanOrEqualTo(16));
  });

  test('equality, hashCode and toString see the new switches', () {
    const a = StarSphereInteractionsConfig(cards: true, detail: true);
    const b = StarSphereInteractionsConfig(cards: true, detail: true);
    const c = StarSphereInteractionsConfig(cards: true, receipt: true);
    expect(a, b);
    expect(a.hashCode, b.hashCode);
    expect(a, isNot(c));
    expect(
      StarSphereInteractionsConfig.draft9,
      isNot(StarSphereInteractionsConfig.all),
    );
    expect(a.toString(), contains('interactions.detail/1'));
  });
}
