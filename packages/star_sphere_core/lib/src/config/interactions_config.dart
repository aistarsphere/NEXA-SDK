import 'package:meta/meta.dart';
import 'package:star_sphere_core/src/interaction/interaction_view.dart';

/// Which interaction/v1 renderers the host opts into (contract §9). Off by
/// default: a session then requests exactly what it did before and keeps
/// receiving today's `ui_presented` confirmation card.
///
/// When any renderer is on, `POST /v1/sdk/sessions` also requests
/// `interactions` plus one token per renderer. The gateway grants them only
/// for an enabled tenant with `toolCalling`; read
/// `SessionHandle.grantedCapabilityTokens`.
///
/// Opting in changes what the platform sends: a granted session receives
/// reviews as `interaction_presented` **instead of** the `ui_presented`
/// confirmation card. The SDK's chat view renders them (at their tool
/// call's place); a host with its own layout places
/// `StarSphereInteractionList` / `StarSphereInteractionCard` over
/// `StarSphereClient.interactions` (docs/sdk/DYNAMIC_INTERACTIONS.md).
///
/// **Draft 9** (contract §15) adds one switch per new token, all off by
/// default and **not** part of [all]: a host that used [all] before keeps
/// requesting exactly the Draft 8 tokens. Opt in per token, or with
/// [draft9]. Request a token only when every member it enables is rendered.
@immutable
final class StarSphereInteractionsConfig {
  const StarSphereInteractionsConfig({
    this.proposal = false,
    this.form = false,
    this.cards = false,
    this.values = false,
    this.cardsV2 = false,
    this.standaloneForm = false,
    this.detail = false,
    this.receipt = false,
    this.question = false,
  });

  /// Nothing requested (the default).
  static const StarSphereInteractionsConfig off =
      StarSphereInteractionsConfig();

  /// Every renderer of interaction/v1 **up to Draft 8** (`proposal/1`,
  /// `form/1`, `cards/1`). Deliberately unchanged by Draft 9: see [draft9].
  static const StarSphereInteractionsConfig all = StarSphereInteractionsConfig(
    proposal: true,
    form: true,
    cards: true,
  );

  /// [all] plus every Draft 9 token (`values/1`, `cards/2`, `form/2`,
  /// `detail/1`, `receipt/1`) and Draft 10's `question/1`. Use it only
  /// with renderers for all of them.
  static const StarSphereInteractionsConfig draft9 =
      StarSphereInteractionsConfig(
        proposal: true,
        form: true,
        cards: true,
        values: true,
        cardsV2: true,
        standaloneForm: true,
        detail: true,
        receipt: true,
        question: true,
      );

  /// `interactions.proposal/1`: reviews with approve/reject.
  final bool proposal;

  /// `interactions.form/1`: editable fields inside a proposal.
  final bool form;

  /// `interactions.cards/1`: media-rich result lists with `select`.
  final bool cards;

  /// `interactions.values/1` (Draft 9): typed facts, `status` chips and
  /// struck-through `original_price`, on any document.
  final bool values;

  /// `interactions.cards/2` (Draft 9): multi-selection, pages (`more`),
  /// list expiry and `invoke` actions in cards and details. The platform
  /// expects it together with `cards/1`, so turning this on also requests
  /// `interactions.cards/1` (see [requestedTokens]).
  final bool cardsV2;

  /// `interactions.form/2` (Draft 9): standalone forms (`submit`/`cancel`).
  final bool standaloneForm;

  /// `interactions.detail/1` (Draft 9): `detail` screens.
  final bool detail;

  /// `interactions.receipt/1` (Draft 9): `receipt` cards.
  final bool receipt;

  /// `interactions.question/1` (Draft 10; granted together with `form/2`): a
  /// question card in the conversation (text, single or multiple choice,
  /// one or a group). Not granted, the platform's text fallback stands.
  final bool question;

  bool get enabled =>
      proposal ||
      form ||
      cards ||
      values ||
      cardsV2 ||
      standaloneForm ||
      detail ||
      receipt ||
      question;

  /// The capability tokens to add to `requested_capabilities` (empty when
  /// off). `cards/2` is always preceded by `cards/1`.
  List<String> get requestedTokens => [
    if (enabled) InteractionCapabilities.base,
    if (proposal) InteractionCapabilities.proposal,
    if (form) InteractionCapabilities.form,
    if (cards || cardsV2) InteractionCapabilities.cards,
    if (values) InteractionCapabilities.values,
    if (cardsV2) InteractionCapabilities.cards2,
    if (standaloneForm) InteractionCapabilities.form2,
    if (detail) InteractionCapabilities.detail,
    if (receipt) InteractionCapabilities.receipt,
    if (question) InteractionCapabilities.question,
  ];

  @override
  bool operator ==(Object other) =>
      other is StarSphereInteractionsConfig &&
      other.proposal == proposal &&
      other.form == form &&
      other.cards == cards &&
      other.values == values &&
      other.cardsV2 == cardsV2 &&
      other.standaloneForm == standaloneForm &&
      other.detail == detail &&
      other.receipt == receipt &&
      other.question == question;

  @override
  int get hashCode => Object.hash(
    proposal,
    form,
    cards,
    values,
    cardsV2,
    standaloneForm,
    detail,
    receipt,
    question,
  );

  @override
  String toString() =>
      'StarSphereInteractionsConfig(${requestedTokens.join(',')})';
}
