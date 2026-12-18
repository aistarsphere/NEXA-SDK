import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The transient "Preparing your order…" line of tool calls that declared
/// a progress phrase (`tool_call_progress` `acknowledged`). It is a status,
/// never a success: it disappears when the tool returns or the reply
/// arrives.
class StarSphereInteractionProgress extends StatelessWidget {
  const StarSphereInteractionProgress({
    required this.controller,
    this.toolCallId,
    this.toolCallIds,
    super.key,
  });

  final StarSphereInteractionController controller;

  /// Only this tool call's message (null: every message, or [toolCallIds]).
  final String? toolCallId;

  /// Only these tool calls' messages.
  final Set<String>? toolCallIds;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final loc = starSphereInteractionLocale(context);
        final skin = StarSphereSkin.of(context);
        final messages = [
          for (final m in controller.progressMessages.values)
            if ((toolCallId == null || m.toolCallId == toolCallId) &&
                (toolCallIds == null || toolCallIds!.contains(m.toolCallId)))
              m,
        ];
        if (messages.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final m in messages)
              Padding(
                key: Key('ix_progress_${m.toolCallId}'),
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Semantics(
                  liveRegion: true,
                  child: Row(
                    children: [
                      SizedBox.square(
                        dimension: 14,
                        child: CircularProgressIndicator(
                          strokeWidth: 1.6,
                          color: skin.accentLine,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: StarSphereBidiText(
                          m.message.pick(loc),
                          // Design: the tool line, 13 --mut.
                          style: starSphereIxText(
                            context,
                            13,
                            FontWeight.w400,
                            skin.muted,
                            height: 18,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// The session's interactions as cards, oldest first (a superseding
/// proposal takes its predecessor's place), with the progress lines. Pass
/// [toolCallId] to place one tool call's interactions next to its card, or
/// [exclude] to leave out the tool calls shown elsewhere. Renders nothing
/// when the session fell back to the confirmation card.
class StarSphereInteractionList extends StatelessWidget {
  const StarSphereInteractionList({
    required this.controller,
    this.toolCallId,
    this.exclude,
    this.hidden,
    this.onOpenUrl,
    this.showProgress = true,
    this.spacing = 8,
    super.key,
  });

  final StarSphereInteractionController controller;
  final String? toolCallId;

  /// Tool calls whose interactions are placed elsewhere.
  final Set<String>? exclude;

  /// Interaction ids not to show (dismissed by the user).
  final Set<String>? hidden;
  final StarSphereInteractionUrlOpener? onOpenUrl;
  final bool showProgress;
  final double spacing;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        if (controller.capabilityFallback) return const SizedBox.shrink();
        final items = [
          for (final i in controller.interactions)
            if ((toolCallId == null || i.view.toolCallId == toolCallId) &&
                !(exclude?.contains(i.view.toolCallId) ?? false) &&
                !(hidden?.contains(i.id) ?? false))
              i,
        ];
        final progressIds = showProgress
            ? {
                for (final id in controller.progressMessages.keys)
                  if ((toolCallId == null || id == toolCallId) &&
                      !(exclude?.contains(id) ?? false))
                    id,
              }
            : const <String>{};
        if (items.isEmpty && progressIds.isEmpty) {
          return const SizedBox.shrink();
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (progressIds.isNotEmpty)
              StarSphereInteractionProgress(
                controller: controller,
                toolCallIds: progressIds,
              ),
            for (final i in items)
              Padding(
                padding: EdgeInsets.only(top: spacing),
                child: StarSphereInteractionCard(
                  key: ValueKey('ix_${i.id}'),
                  controller: controller,
                  interactionId: i.id,
                  onOpenUrl: onOpenUrl,
                ),
              ),
          ],
        );
      },
    );
  }
}
