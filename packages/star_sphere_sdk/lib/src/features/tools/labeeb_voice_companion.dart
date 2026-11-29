import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_ui_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_list.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_conversation_media.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Rich content of a live call (labeeb.sdk/1): the newest `nexa.ui/1`
/// document of the call and any tool call that needs the user or is still
/// running, and the call's interaction/v1 reviews and cards
/// ([interactions], contract §9.1; cards are display-only in a call).
/// Minimize / dismiss never touch the call; mic and audio controls stay
/// below.
class StarSphereVoiceCompanion extends StatefulWidget {
  const StarSphereVoiceCompanion({
    required this.media,
    required this.controller,
    this.openExternal,
    this.interactions,
    super.key,
  });

  final NexaConversationMedia media;
  final StarSphereToolCallController controller;
  final NexaExternalOpener? openExternal;

  /// The call's interactions (`StarSphereClient.callInteractions`).
  final StarSphereInteractionController? interactions;

  @override
  State<StarSphereVoiceCompanion> createState() => _LabeebVoiceCompanionState();
}

class _LabeebVoiceCompanionState extends State<StarSphereVoiceCompanion> {
  final Set<String> _dismissed = {};
  final Set<String> _dismissedIx = {};
  bool _minimized = false;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.media,
        widget.controller,
        ?widget.interactions,
      ]),
      builder: (context, _) {
        final items = widget.media.items
            .where((i) => i.surface == NexaItemSurface.voice)
            .toList();
        final doc = items
            .whereType<NexaUiDocumentItem>()
            .where((i) => !_dismissed.contains(i.id))
            .lastOrNull;
        final calls = [
          for (final i in items.whereType<NexaToolCallItem>())
            if (widget.controller.activity(i.toolCallId) case final a?
                when (!a.call.status.terminal || a.recovery != null) &&
                    !_dismissed.contains(i.id))
              i,
        ];
        final ix = widget.interactions;
        final shownIx = [
          if (ix != null && !ix.capabilityFallback)
            for (final i in ix.interactions)
              if (!_dismissedIx.contains(i.id)) i,
        ];
        if (doc == null && calls.isEmpty && shownIx.isEmpty) {
          return const SizedBox.shrink();
        }
        // A reviewed proposal whose confirmation card is on screen: the card
        // is the review (shown at once, while the assistant speaks) and its
        // Confirm is the tap; the call's own buttons would repeat it. A card
        // closed by a stale revision answers nothing: the call's own card
        // (with the newer revision and its "updated" notice) takes over.
        final docCall = doc == null
            ? null
            : widget.controller.document(doc.uiId)?.toolCallId;
        final review = docCall == null
            ? null
            : widget.controller.activity(docCall);
        final reviewOpen =
            review != null &&
            review.isReview &&
            review.call.status == NexaToolCallStatus.awaitingApproval &&
            !widget.controller.isUiExpired(doc!.uiId);
        // A call whose review or cards came as an interaction (the call's
        // tool session was granted renderers, §9.1) is answered on that
        // card only: its own approval buttons would be a second Confirm on
        // another route.
        final ixCalls = {
          if (ix != null && !ix.capabilityFallback)
            for (final i in ix.interactions) i.view.toolCallId,
        };
        final shownCalls = [
          for (final c in calls)
            if (!(reviewOpen && c.toolCallId == docCall) &&
                !ixCalls.contains(c.toolCallId))
              c,
        ];
        final l10n = NexaLocalizations.of(context);
        final theme = Theme.of(context);
        final titleCall = calls.isNotEmpty
            ? calls.last.toolCallId
            : shownIx.lastOrNull?.view.toolCallId;
        final titleTool = titleCall == null
            ? null
            : widget.controller.activity(titleCall)?.call.tool;
        final title = doc == null
            ? (titleTool == null ? '' : starSphereToolTitle(l10n, titleTool))
            : widget.controller
                      .document(doc.uiId)
                      ?.titleFor(
                        Localizations.localeOf(context).languageCode,
                      ) ??
                  '';
        return Padding(
          key: const Key('labeeb_voice_companion'),
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
          child: Material(
            color: theme.colorScheme.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
              side: BorderSide(color: theme.colorScheme.outlineVariant),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelLarge,
                      ),
                    ),
                    IconButton(
                      key: const Key('labeeb_companion_toggle'),
                      tooltip: _minimized ? l10n.duiExpand : l10n.duiMinimize,
                      onPressed: () => setState(() => _minimized = !_minimized),
                      icon: Icon(
                        _minimized
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                      ),
                    ),
                    if (doc != null)
                      IconButton(
                        key: const Key('labeeb_companion_open'),
                        tooltip: l10n.duiOpen,
                        onPressed: () => showNexaUi(
                          context,
                          widget.controller,
                          doc.uiId,
                          openExternal: widget.openExternal,
                          as: NexaUiPresentation.fullscreen,
                        ),
                        icon: const Icon(Icons.open_in_full_rounded),
                      ),
                    IconButton(
                      key: const Key('labeeb_companion_dismiss'),
                      tooltip: l10n.duiDismiss,
                      onPressed: () => setState(() {
                        if (doc != null) _dismissed.add(doc.id);
                        // Reviews waiting for an answer stay, as below.
                        for (final i in shownIx) {
                          if (i.view.answerable.isEmpty ||
                              i.view.state.isTerminal) {
                            _dismissedIx.add(i.id);
                          }
                        }
                        // Calls needing approval stay: the user must answer.
                        for (final c in calls) {
                          final a = widget.controller.activity(c.toolCallId);
                          if (a?.call.status !=
                              NexaToolCallStatus.awaitingApproval) {
                            _dismissed.add(c.id);
                          }
                        }
                      }),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                if (!_minimized)
                  ConstrainedBox(
                    constraints: BoxConstraints(
                      maxHeight: MediaQuery.sizeOf(context).height * 0.42,
                    ),
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final c in shownCalls) ...[
                            StarSphereToolCallCard(
                              toolCallId: c.toolCallId,
                              controller: widget.controller,
                              openExternal: widget.openExternal,
                              compact: true,
                            ),
                            const SizedBox(height: 8),
                          ],
                          if (doc != null)
                            NexaUiView(
                              uiId: doc.uiId,
                              controller: widget.controller,
                              openExternal: widget.openExternal,
                              compact: true,
                              onDismiss: () =>
                                  setState(() => _dismissed.add(doc.id)),
                            ),
                          if (reviewOpen && review.reviewUpdated)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: StarSphereReviewUpdatedNotice(
                                key: Key(
                                  'labeeb_review_updated_${review.call.id}',
                                ),
                              ),
                            ),
                          if (reviewOpen)
                            Padding(
                              padding: const EdgeInsets.only(top: 8),
                              child: StarSphereConfirmHint(
                                voiceAllowed: review.interaction!.voice,
                                requiresTap: false,
                              ),
                            ),
                          if (ix != null && shownIx.isNotEmpty)
                            StarSphereInteractionList(
                              key: const Key('labeeb_voice_interactions'),
                              controller: ix,
                              hidden: _dismissedIx,
                              onOpenUrl: widget.openExternal,
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
