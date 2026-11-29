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
@immutable
final class StarSphereInteractionsConfig {
  const StarSphereInteractionsConfig({
    this.proposal = false,
    this.form = false,
    this.cards = false,
  });

  /// Nothing requested (the default).
  static const StarSphereInteractionsConfig off =
      StarSphereInteractionsConfig();

  /// Every renderer of interaction/v1.
  static const StarSphereInteractionsConfig all = StarSphereInteractionsConfig(
    proposal: true,
    form: true,
    cards: true,
  );

  /// `interactions.proposal/1`: reviews with approve/reject.
  final bool proposal;

  /// `interactions.form/1`: editable fields inside a proposal.
  final bool form;

  /// `interactions.cards/1`: media-rich result lists with `select`.
  final bool cards;

  bool get enabled => proposal || form || cards;

  /// The capability tokens to add to `requested_capabilities` (empty when
  /// off).
  List<String> get requestedTokens => [
    if (enabled) InteractionCapabilities.base,
    if (proposal) InteractionCapabilities.proposal,
    if (form) InteractionCapabilities.form,
    if (cards) InteractionCapabilities.cards,
  ];

  @override
  bool operator ==(Object other) =>
      other is StarSphereInteractionsConfig &&
      other.proposal == proposal &&
      other.form == form &&
      other.cards == cards;

  @override
  int get hashCode => Object.hash(proposal, form, cards);

  @override
  String toString() =>
      'StarSphereInteractionsConfig(${requestedTokens.join(',')})';
}
