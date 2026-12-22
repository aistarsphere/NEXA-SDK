import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_ui_view.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ix_kit.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_media_widgets.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_audio_player.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/features/tools/star_sphere_location_flow.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// "Working on it… (tool title)" while a call-scoped tool runs or waits (same rule
/// as the compact panel); null when none does.
String? starSphereWorkingLabel(
  NexaLocalizations l10n,
  StarSphereToolCallController? tools,
) {
  final active = tools?.activities
      .where(
        (a) => switch (a.call.status) {
          NexaToolCallStatus.awaitingApproval ||
          NexaToolCallStatus.awaitingClient ||
          NexaToolCallStatus.running => true,
          _ => false,
        },
      )
      .lastOrNull;
  if (active == null) return null;
  // A location request waiting for the user is not "working": say what it
  // waits for.
  if (active.location case final state? when state.waitsForUser) {
    return starSphereLocationPromptTitle(l10n, state);
  }
  return '${l10n.panelWorking} ${starSphereToolTitle(l10n, active.call.tool)}';
}

/// What a waiting location request asks of the user, in one line.
String starSphereLocationPromptTitle(
  NexaLocalizations l10n,
  StarSphereLocationState state,
) => switch (state) {
  StarSphereLocationState.servicesOff => l10n.tcLocServicesOffTitle,
  StarSphereLocationState.permissionBlocked => l10n.tcLocBlockedTitle,
  _ => l10n.locationFailed,
};

/// The host's own names for its tools (`NexaClientToolOptions.toolTitle`),
/// asked first: a host tool reads as what it does ("بحث بالمطاعم"), not as
/// the generic "assistant tool".
abstract final class StarSphereToolTitles {
  static String? Function(String tool, String languageCode)? host;
}

/// User-facing title of a contract tool (never the raw name).
String starSphereToolTitle(NexaLocalizations l10n, String tool) =>
    StarSphereToolTitles.host?.call(tool, l10n.localeName.split('_').first) ??
    switch (tool) {
      StarSphereTools.location => l10n.tcToolLocation,
      StarSphereTools.camera => l10n.tcToolCamera,
      StarSphereTools.photoPick => l10n.tcToolPhoto,
      StarSphereTools.filePick => l10n.tcToolFile,
      StarSphereTools.directions => l10n.tcToolDirections,
      StarSphereTools.openUrl => l10n.tcToolOpenUrl,
      StarSphereTools.network => l10n.tcToolNetwork,
      StarSphereTools.share => l10n.tcToolShare,
      StarSphereTools.openSettings => l10n.tcToolSettings,
      StarSphereTools.themeApply => l10n.tcToolTheme,
      StarSphereTools.themeReset => l10n.tcToolThemeReset,
      StarSphereTools.placesNearby ||
      StarSphereTools.placesText => l10n.tcToolPlaces,
      StarSphereTools.vision => l10n.tcToolVision,
      StarSphereTools.imageGenerate => l10n.tcToolImageGenerate,
      StarSphereTools.imageEdit => l10n.tcToolImageEdit,
      StarSphereTools.ocr => l10n.tcToolOcr,
      StarSphereTools.fileRead => l10n.tcToolFileRead,
      StarSphereTools.fileCreate => l10n.tcToolFileCreate,
      StarSphereTools.webSearch => l10n.tcToolWeb,
      StarSphereTools.news => l10n.tcToolNews,
      StarSphereTools.sports => l10n.tcToolSports,
      StarSphereTools.video => l10n.tcToolVideo,
      StarSphereTools.themePalettes => l10n.tcToolPalettes,
      StarSphereTools.jobsStatus ||
      StarSphereTools.jobsCancel => l10n.tcToolJobs,
      StarSphereTools.recordSample => l10n.recTitle,
      // Tool families: new tools of a known group need no SDK change.
      _ when tool.startsWith('voice.profile.') => l10n.tcToolVoiceProfile,
      _ when tool.startsWith('jira.') => l10n.tcToolJira,
      _ => l10n.tcToolOther,
    };

IconData _toolIcon(String tool) => switch (tool) {
  StarSphereTools.location ||
  StarSphereTools.directions ||
  StarSphereTools.placesNearby ||
  StarSphereTools.placesText => Icons.place_outlined,
  StarSphereTools.camera => Icons.photo_camera_outlined,
  StarSphereTools.photoPick ||
  StarSphereTools.vision ||
  StarSphereTools.imageGenerate ||
  StarSphereTools.imageEdit => Icons.image_outlined,
  StarSphereTools.filePick ||
  StarSphereTools.fileRead ||
  StarSphereTools.fileCreate ||
  StarSphereTools.ocr => Icons.description_outlined,
  StarSphereTools.openUrl || StarSphereTools.webSearch => Icons.travel_explore,
  StarSphereTools.network => Icons.wifi_rounded,
  StarSphereTools.share => Icons.ios_share_rounded,
  StarSphereTools.openSettings => Icons.settings_outlined,
  StarSphereTools.themeApply ||
  StarSphereTools.themeReset ||
  StarSphereTools.themePalettes => Icons.palette_outlined,
  StarSphereTools.news => Icons.article_outlined,
  StarSphereTools.sports => Icons.sports_soccer_outlined,
  StarSphereTools.video => Icons.play_circle_outline,
  StarSphereTools.recordSample => Icons.mic_none_rounded,
  _ when tool.startsWith('voice.profile.') => Icons.record_voice_over_outlined,
  _ when tool.startsWith('jira.') => Icons.view_kanban_outlined,
  _ => Icons.auto_awesome_outlined,
};

/// The message for a contract error code (provider/GPU blocks are said
/// plainly; nothing is faked).
String starSphereErrorText(
  NexaLocalizations l10n,
  String code,
) => switch (code) {
  'requires_configuration' ||
  'provider_unavailable' ||
  'provider_unreachable' ||
  'provider_credentials_rejected' ||
  'places_api_not_enabled' => l10n.tcProviderBlocked,
  'provider_rate_limited' || 'rate_limited' => l10n.tcRateLimited,
  'gpu_busy' || 'gpu_capacity' => l10n.tcGpuBusy,
  'gpu_unavailable' ||
  'gpu_rejected' ||
  'model_not_ready' ||
  'no_model_selected' => l10n.tcGpuBlocked,
  // Operator action needed (GPU, app feature or token scope).
  'gpu_not_permitted' || 'forbidden' || 'tools_disabled' => l10n.tcNotEnabled,
  'tool_call_closed' ||
  'call_ended' ||
  'not_awaiting_approval' => l10n.tcClosed,
  'stale_revision' => l10n.ixStale,
  StarSphereToolCallController.reviewUpdatedCode => l10n.ixReviewUpdated,
  'cancelled' => l10n.tcCancelled,
  'permission_denied' => l10n.toolDenied,
  'domain_not_allowed' => l10n.tcDomainNotAllowed,
  'not_readable' => l10n.tcNotReadable,
  'job_not_found' => l10n.tcJobNotFound,
  'invalid_arguments' ||
  'unknown_tool' ||
  'jira_bad_request' ||
  'jira_no_sprints' => l10n.tcCouldNotRun,
  // Company admin action (organization's Jira connection).
  'jira_not_connected' || 'jira_site_not_selected' => l10n.tcJiraNotConnected,
  'jira_reconnect_required' => l10n.tcJiraReconnect,
  'jira_forbidden' => l10n.tcJiraForbidden,
  'jira_not_found' => l10n.tcJiraNotFound,
  'unsupported_media_type' || 'asset_too_large' => l10n.tcUnsupportedMedia,
  // chat.voice_messages refusals and transcript failures.
  'voice_message_too_long' => l10n.vmTooLong,
  'voice_message_too_large' => l10n.vmTooLarge,
  'voice_format_unsupported' ||
  'voice_asset_not_audio' => l10n.vmFormatUnsupported,
  'voice_transcription_failed' => l10n.vmTranscriptFailed,
  'voice_transcript_empty' => l10n.vmTranscriptEmpty,
  'deadline_exceeded' ||
  'internal_error' ||
  'network_error' ||
  'timeout' => l10n.tcTryAgain,
  _ => l10n.tcErrorCode(code),
};

/// One tool call in the timeline: approval, progress, result or error.
class StarSphereToolCallCard extends StatelessWidget {
  const StarSphereToolCallCard({
    required this.toolCallId,
    required this.controller,
    this.openExternal,
    this.compact = false,
    super.key,
  });

  final String toolCallId;
  final StarSphereToolCallController controller;
  final NexaExternalOpener? openExternal;
  final bool compact;

  /// Whether the call needs nothing from the user and shows nothing a line
  /// would lose, so the history shows a quiet activity line instead of this
  /// card (design "Activity line"). False while it waits for an Allow /
  /// Confirm, offers a recovery (settings), can be cancelled (a job),
  /// produced files, is a reviewed proposal (voice fallback card), or
  /// returned a source-attributed result list.
  static bool isQuiet(StarSphereToolActivity a) {
    final c = a.call;
    if (c.status == NexaToolCallStatus.awaitingApproval) return false;
    if (a.phase == StarSphereLocalPhase.awaitingUser ||
        a.phase == StarSphereLocalPhase.approving ||
        a.phase == StarSphereLocalPhase.failed) {
      return false;
    }
    if (a.recovery != null || a.isReview || a.assets.isNotEmpty) return false;
    // A location request waiting for the user shows its prompt.
    if (a.location?.waitsForUser ?? false) return false;
    if (c.asynchronous && !c.status.terminal && c.pending == null) return false;
    if (c.status == NexaToolCallStatus.succeeded && c.result != null) {
      final key = StarSphereResultList._listKeys[c.tool];
      if (key != null && (c.result![key] as List?)?.isNotEmpty == true) {
        return false;
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final a = controller.activity(toolCallId);
        if (a == null) return const SizedBox.shrink();
        final l10n = NexaLocalizations.of(context);
        final theme = Theme.of(context);
        final skin = StarSphereSkin.of(context);
        final c = a.call;
        final title = starSphereToolTitle(l10n, c.tool);
        final purpose = c.arguments['purpose'];
        // The prompt of a location request that waits for the user.
        final waiting =
            c.status == NexaToolCallStatus.awaitingClient &&
                (a.location?.waitsForUser ?? false)
            ? a.location
            : null;

        // Closed with its voice call: no longer waiting for anybody.
        final callEnded = a.closedWithCall;
        final (String status, Color color, Widget? lead) = switch (c.status) {
          NexaToolCallStatus.awaitingApproval when callEnded => (
            starSphereErrorText(l10n, a.localError!),
            skin.error,
            null,
          ),
          NexaToolCallStatus.awaitingApproval => (
            a.phase == StarSphereLocalPhase.approving
                ? l10n.tcRunning
                : c.tool == StarSphereTools.themeApply
                ? l10n.tcThemePreview
                : l10n.tcWaitingForYou,
            skin.warn,
            null,
          ),
          // A location request waiting for the user: a prompt, no spinner.
          NexaToolCallStatus.awaitingClient when waiting != null => (
            starSphereLocationPromptTitle(l10n, waiting),
            skin.warn,
            null,
          ),
          // Nothing can be sent any more (closed, deadline passed, the
          // answer did not arrive): said plainly, no spinner.
          NexaToolCallStatus.awaitingClient
              when a.phase == StarSphereLocalPhase.failed =>
            (
              starSphereErrorText(l10n, a.localError ?? 'tool_call_closed'),
              skin.error,
              null,
            ),
          NexaToolCallStatus.awaitingClient => (
            a.phase == StarSphereLocalPhase.answering
                ? l10n.tcSending
                : a.location == StarSphereLocationState.gettingFix
                ? l10n.locationWorking
                : l10n.tcRunning,
            skin.info,
            const _Spinner(),
          ),
          NexaToolCallStatus.running => (
            c.asynchronous && a.progress == null
                ? l10n.tcJobStarted
                : a.progress?.state == 'queued'
                ? l10n.tcJobQueued
                : l10n.tcRunning,
            skin.info,
            const _Spinner(),
          ),
          NexaToolCallStatus.succeeded => (l10n.tcDone, skin.ok, null),
          NexaToolCallStatus.failed => (
            a.recovery == StarSphereRecovery.locationServices
                ? l10n.locationServiceOff
                : c.tool == StarSphereTools.location &&
                      c.error?.message == StarSphereDeviceReasons.fixTimeout
                ? l10n.locationFailed
                : starSphereErrorText(l10n, c.error?.code ?? 'internal_error'),
            skin.error,
            null,
          ),
          NexaToolCallStatus.denied => (l10n.tcDenied, skin.muted, null),
          NexaToolCallStatus.expired => (l10n.tcExpired, skin.muted, null),
          NexaToolCallStatus.cancelled => (l10n.tcCancelled, skin.muted, null),
          NexaToolCallStatus.unknown => (l10n.tcRunning, skin.muted, null),
        };

        // A reviewed proposal (voice): its states in the review's words.
        final review = a.isReview;
        final reviewStatus = !review
            ? null
            : switch (c.status) {
                NexaToolCallStatus.running => l10n.ixStateInProgress,
                NexaToolCallStatus.succeeded => l10n.ixStateSucceeded,
                NexaToolCallStatus.denied => l10n.ixStateRejected,
                NexaToolCallStatus.expired => l10n.ixStateExpired,
                NexaToolCallStatus.cancelled => l10n.ixStateCancelled,
                _ => null,
              };
        // Approved (by a tap here, elsewhere, or by voice): the same
        // confirmed state.
        final confirmed =
            review &&
            (c.status == NexaToolCallStatus.running ||
                c.status == NexaToolCallStatus.succeeded ||
                c.status == NexaToolCallStatus.failed);
        final waited = a.progress?.waitedSeconds;
        final children = <Widget>[
          Row(
            children: [
              // Design "Card header": the tool's icon on the 36 px
              // `--acS` tile.
              StarSphereIxIconTile(_toolIcon(c.tool)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: starSphereIxText(
                        context,
                        16,
                        FontWeight.w700,
                        StarSphereSkin.of(context).ink,
                        height: 22,
                      ),
                    ),
                    Row(
                      children: [
                        if (lead != null) ...[lead, const SizedBox(width: 6)],
                        Flexible(
                          child: Text(
                            reviewStatus ?? status,
                            key: Key('labeeb_tc_status_${c.id}'),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: color,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              if (c.asynchronous && !c.status.terminal)
                TextButton(
                  key: Key('labeeb_tc_cancel_${c.id}'),
                  onPressed: () => controller.cancel(c.id),
                  child: Text(l10n.tcCancelJob),
                ),
            ],
          ),
          if (confirmed)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                key: Key('labeeb_tc_confirmed_${c.id}'),
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 16,
                    color: skin.ok,
                  ),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      a.interaction?.approvedVia == 'voice'
                          ? l10n.ixStateApprovedVoice
                          : l10n.ixStateApproved,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: skin.ok,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          if (purpose is String && purpose.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                l10n.tcPurpose(purpose),
                style: theme.textTheme.bodySmall,
              ),
            ),
          if (c.status == NexaToolCallStatus.running && waited != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 4),
                  Text(
                    l10n.tcJobWaited(waited),
                    style: theme.textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          if (waiting != null) _LocationPrompt(a: a, controller: controller),
          if (a.localError != null &&
              !callEnded &&
              c.status != NexaToolCallStatus.failed &&
              !(c.status == NexaToolCallStatus.awaitingClient &&
                  a.phase == StarSphereLocalPhase.failed))
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                starSphereErrorText(l10n, a.localError!),
                key: Key('labeeb_tc_local_error_${c.id}'),
                style: theme.textTheme.bodySmall?.copyWith(color: skin.error),
              ),
            ),
          if (a.recovery != null)
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: TextButton.icon(
                key: Key('labeeb_tc_recover_${c.id}'),
                onPressed: () => controller.recover(c.id),
                icon: Icon(
                  a.recovery == StarSphereRecovery.locationServices
                      ? Icons.location_on_outlined
                      : Icons.settings_outlined,
                  size: 18,
                ),
                label: Text(l10n.openSettings),
              ),
            ),
          if (review &&
              c.status == NexaToolCallStatus.awaitingApproval &&
              (a.phase == StarSphereLocalPhase.awaitingUser ||
                  a.phase == StarSphereLocalPhase.approving)) ...[
            if (a.reviewUpdated)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: StarSphereReviewUpdatedNotice(
                  key: Key('labeeb_tc_review_updated_${c.id}'),
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: StarSphereConfirmHint(
                voiceAllowed: a.interaction!.voice,
                requiresTap: false,
              ),
            ),
          ],
          if (c.status == NexaToolCallStatus.awaitingApproval &&
              (a.phase == StarSphereLocalPhase.awaitingUser ||
                  a.phase == StarSphereLocalPhase.approving))
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Wrap(
                spacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    key: Key('labeeb_tc_deny_${c.id}'),
                    style: OutlinedButton.styleFrom(
                      backgroundColor: StarSphereSkin.of(context).surface2,
                      foregroundColor: StarSphereSkin.of(context).ink,
                      side: BorderSide.none,
                      shape: const StadiumBorder(),
                      minimumSize: const Size(64, 44),
                    ),
                    onPressed: a.phase == StarSphereLocalPhase.approving
                        ? null
                        : () => controller.decide(c.id, allow: false),
                    child: Text(review ? l10n.ixReject : l10n.tcNotNow),
                  ),
                  FilledButton(
                    key: Key('labeeb_tc_allow_${c.id}'),
                    // The primary pill (Glass: the accent's gradient).
                    style: starSphereIxPrimaryStyle(context, footer: false),
                    onPressed:
                        a.phase == StarSphereLocalPhase.approving ||
                            a.isArming()
                        ? null
                        : () => controller.decide(c.id, allow: true),
                    child: Text(
                      review
                          ? l10n.ixConfirm
                          : c.tool == StarSphereTools.themeApply
                          ? l10n.tcApplyTheme
                          : l10n.tcAllow,
                    ),
                  ),
                ],
              ),
            ),
          if (c.status == NexaToolCallStatus.succeeded && c.result != null)
            StarSphereResultList(
              tool: c.tool,
              result: c.result!,
              openExternal: openExternal,
            ),
          for (final asset in a.assets)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: StarSphereAssetView(
                asset: asset,
                bytes: controller.assetBytes,
                onDelete: controller.deleteAsset,
              ),
            ),
        ];
        // The design's card surface (Glass: translucent over a blur).
        return StarSphereSkinSurface(
          key: Key('labeeb_tc_${c.id}'),
          radius: BorderRadius.circular(20),
          child: Material(
            type: MaterialType.transparency,
            child: Padding(
              padding: EdgeInsets.all(compact ? 10 : 14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children,
              ),
            ),
          ),
        );
      },
    );
  }
}

/// What a waiting location request asks of the user: what is wrong, the
/// one action that fixes it, and "Not now". Nothing was answered yet; the
/// request resumes by itself when the user comes back.
class _LocationPrompt extends StatelessWidget {
  const _LocationPrompt({required this.a, required this.controller});

  final StarSphereToolActivity a;
  final StarSphereToolCallController controller;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final id = a.call.id;
    final state = a.location!;
    final ios = theme.platform == TargetPlatform.iOS;
    final (String body, String? action, IconData icon) = switch (state) {
      StarSphereLocationState.servicesOff => (
        l10n.tcLocServicesOffBody,
        // iOS has no page for the switch alone: the Settings app opens.
        ios ? l10n.openSettings : l10n.tcLocOpenLocationSettings,
        Icons.location_on_outlined,
      ),
      StarSphereLocationState.permissionBlocked => (
        l10n.tcLocBlockedBody,
        l10n.tcLocOpenAppSettings,
        Icons.settings_outlined,
      ),
      _ => (
        l10n.tcLocFixFailedBody,
        a.locationCanRetry ? l10n.ixRetry : null,
        Icons.refresh_rounded,
      ),
    };
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(
            container: true,
            liveRegion: true,
            child: Text(
              body,
              key: Key('labeeb_tc_loc_body_$id'),
              style: theme.textTheme.bodySmall,
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            alignment: WrapAlignment.end,
            children: [
              OutlinedButton(
                key: Key('labeeb_tc_loc_not_now_$id'),
                onPressed: () => controller.declineLocation(id),
                child: Text(l10n.tcNotNow),
              ),
              if (action != null)
                FilledButton.icon(
                  key: Key('labeeb_tc_loc_action_$id'),
                  onPressed: () => state == StarSphereLocationState.fixFailed
                      ? controller.retryLocation(id)
                      : controller.openLocationSettings(id),
                  icon: Icon(icon, size: 18),
                  label: Text(action),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Design "Progress": a small `--acL` spinner on a `--ln` ring.
class _Spinner extends StatelessWidget {
  const _Spinner();
  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return SizedBox.square(
      dimension: 14,
      child: CircularProgressIndicator(
        strokeWidth: 2,
        color: skin.accentLine,
        backgroundColor: skin.line,
      ),
    );
  }
}

/// Source-attributed results of search tools (web, news, sports, video,
/// places). Items show only what the gateway returned; attribution rules
/// of contract `sources` apply (news: "first seen", never "published";
/// `coverage: encyclopedia_only` labelled as reference articles).
class StarSphereResultList extends StatelessWidget {
  const StarSphereResultList({
    required this.tool,
    required this.result,
    this.openExternal,
    super.key,
  });

  final String tool;
  final Map<String, Object?> result;
  final NexaExternalOpener? openExternal;

  static const _listKeys = {
    StarSphereTools.webSearch: 'results',
    StarSphereTools.news: 'articles',
    StarSphereTools.sports: 'matches',
    StarSphereTools.video: 'videos',
    StarSphereTools.placesNearby: 'places',
    StarSphereTools.placesText: 'places',
  };

  @override
  Widget build(BuildContext context) {
    final key = _listKeys[tool];
    if (key == null) return const SizedBox.shrink();
    final items = [
      for (final i in (result[key] as List?) ?? const [])
        if (i is Map) i.cast<String, Object?>(),
    ];
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    String? s(Map<String, Object?> m, List<String> keys) {
      for (final k in keys) {
        final v = m[k];
        if (v is String && v.isNotEmpty) return v;
      }
      return null;
    }

    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Column(
        key: Key('labeeb_results_$tool'),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (result['coverage'] == 'encyclopedia_only')
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Text(
                l10n.tcEncyclopedia,
                key: const Key('labeeb_results_encyclopedia'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ),
          for (final (i, m) in items.take(10).indexed)
            Builder(
              builder: (context) {
                final title = s(m, const ['title', 'name', 'headline']);
                final url = s(m, const ['url', 'link', 'google_maps_uri']);
                final https = url != null && isHttpsUrl(url) ? url : null;
                final source = s(m, const [
                  'publisher',
                  'source',
                  'channel',
                  'attribution',
                  'address',
                ]);
                final seen = s(m, const ['seen_at']);
                final sub = [
                  ?source,
                  if (seen != null) l10n.tcSeenAt(seen),
                  if (m['state'] == 'live') l10n.duiLive,
                ].join(' · ');
                return ListTile(
                  contentPadding: EdgeInsets.zero,
                  dense: true,
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: scheme.surfaceContainerHighest,
                    child: Text(
                      '${m['rank'] ?? i + 1}',
                      style: theme.textTheme.labelSmall,
                    ),
                  ),
                  title: Text(title ?? '—'),
                  subtitle: sub.isEmpty ? null : Text(sub),
                  trailing: https == null || openExternal == null
                      ? null
                      : IconButton(
                          tooltip: l10n.tcOpenLink,
                          icon: const Icon(Icons.open_in_new_rounded),
                          onPressed: () => openExternal!(Uri.parse(https)),
                        ),
                );
              },
            ),
        ],
      ),
    );
  }
}

/// A server asset (owner-only bytes): images inline (tap for full screen),
/// files as a tile, a deleted file as a placeholder. Share and Delete are
/// in the menu; deletion is confirmed first ([onDelete] returns the
/// gateway error code, null when deleted).
class StarSphereAssetView extends StatefulWidget {
  const StarSphereAssetView({
    required this.asset,
    required this.bytes,
    this.onDelete,
    this.share,
    this.playback,
    super.key,
  });

  final NexaAssetRef asset;

  /// Audio player for audio assets; the plugin's by default.
  final NexaAudioPlayback Function()? playback;
  final Future<Uint8List> Function(String assetId) bytes;
  final Future<String?> Function(String assetId)? onDelete;

  /// The share sheet; the plugin's by default.
  final NexaShareSheet? share;

  @override
  State<StarSphereAssetView> createState() => _LabeebAssetViewState();
}

class _LabeebAssetViewState extends State<StarSphereAssetView> {
  late final Future<Uint8List>? _data = widget.asset.isImage
      ? widget.bytes(widget.asset.id)
      : null;
  bool _busy = false;

  NexaAssetRef get _asset => widget.asset;

  Future<void> _share() async {
    setState(() => _busy = true);
    try {
      final bytes = await widget.bytes(_asset.id);
      final ext = switch (_asset.mime) {
        'image/png' => '.png',
        'image/jpeg' => '.jpg',
        'image/webp' => '.webp',
        'application/pdf' => '.pdf',
        'text/plain' => '.txt',
        'audio/wav' || 'audio/x-wav' => '.wav',
        'audio/mpeg' => '.mp3',
        _ => '',
      };
      // The file name comes from the server: one safe name in the SDK's
      // temp directory, deleted after the share sheet closes.
      final f = await SdkTempFiles.file(
        _asset.filename ?? 'file_${_asset.id}$ext',
        fallback: 'file$ext',
      );
      await f.writeAsBytes(bytes, flush: true);
      try {
        await (widget.share ?? const PluginShareSheet()).share(
          filePaths: [f.path],
        );
      } finally {
        if (f.existsSync()) await f.delete();
      }
    } on Object {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(NexaLocalizations.of(context).tcTryAgain)),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final l10n = NexaLocalizations.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(l10n.tcDeleteAssetTitle),
        content: Text(l10n.tcDeleteAssetBody),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(l10n.cancel),
          ),
          TextButton(
            key: const Key('labeeb_asset_delete_confirm'),
            onPressed: () => Navigator.pop(context, true),
            child: Text(l10n.deleteAction),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    final code = await widget.onDelete!(_asset.id);
    if (!mounted) return;
    setState(() => _busy = false);
    if (code != null) {
      ScaffoldMessenger.maybeOf(
        context,
      )?.showSnackBar(SnackBar(content: Text(l10n.tcDeleteFailed)));
    }
  }

  void _open() => unawaited(
    openNexaPhotos(
      context,
      [
        NexaPhotoSource.asset(
          _asset.id,
          (_) => _data!,
          fromUser: _asset.origin == 'user',
        ),
      ],
      // The user's: "You" (the viewer's default); generated: the AI
      // label; anything else: its file name, as before.
      sender: _asset.generated
          ? NexaLocalizations.of(context).tcGenerated
          : _asset.origin == 'user'
          ? null
          : _asset.filename ?? '',
    ),
  );

  /// The user's own photo or file restored from history: the same shapes
  /// as when it was sent (Media board), at the end side.
  Widget _usersShape(NexaLocalizations l10n) {
    final skin = StarSphereSkin.of(context);
    if (_data == null) {
      return Align(
        alignment: AlignmentDirectional.centerEnd,
        child: NexaFileCard(
          key: Key('labeeb_asset_${_asset.id}'),
          name: _asset.filename ?? _asset.mime ?? 'file',
          mime: _asset.mime,
          sizeBytes: _asset.sizeBytes,
          trailing: _menu(l10n, color: nexaOnUserBubble(context)),
        ),
      );
    }
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: NexaUserPhoto(
        key: Key('labeeb_asset_${_asset.id}'),
        source: NexaPhotoSource.asset(_asset.id, (_) => _data),
        onOpen: _open,
        overlay: [
          PositionedDirectional(
            top: 4,
            end: 4,
            child: Material(
              color: skin.scrim,
              shape: const CircleBorder(),
              // On the scrim over the photo, in every skin.
              child: _menu(l10n, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }

  Widget _menu(NexaLocalizations l10n, {Color? color}) => _busy
      ? const Padding(
          padding: EdgeInsets.all(12),
          child: SizedBox.square(
            dimension: 18,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        )
      : PopupMenuButton<String>(
          key: Key('labeeb_asset_menu_${_asset.id}'),
          icon: Icon(Icons.more_vert_rounded, color: color),
          onSelected: (v) => unawaited(v == 'share' ? _share() : _delete()),
          itemBuilder: (context) => [
            PopupMenuItem(
              value: 'share',
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                leading: const Icon(Icons.ios_share_rounded),
                title: Text(l10n.tcShare),
              ),
            ),
            if (widget.onDelete != null)
              PopupMenuItem(
                key: Key('labeeb_asset_delete_${_asset.id}'),
                value: 'delete',
                child: ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.delete_outline_rounded),
                  title: Text(l10n.deleteAction),
                ),
              ),
          ],
        );

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    if (_asset.deleted) {
      return ListTile(
        key: Key('labeeb_asset_deleted_${_asset.id}'),
        contentPadding: EdgeInsets.zero,
        leading: Icon(
          Icons.hide_image_outlined,
          color: scheme.onSurfaceVariant,
        ),
        title: Text(
          l10n.tcAssetDeleted,
          style: TextStyle(color: scheme.onSurfaceVariant),
        ),
      );
    }
    if (_asset.isAudio) {
      return StarSphereAudioAssetTile(
        asset: _asset,
        bytes: widget.bytes,
        playback: widget.playback,
        trailing: _menu(l10n),
      );
    }
    if (_asset.origin == 'user') return _usersShape(l10n);
    if (_data == null) {
      return ListTile(
        key: Key('labeeb_asset_${_asset.id}'),
        contentPadding: EdgeInsets.zero,
        leading: const Icon(Icons.description_outlined),
        title: Text(_asset.filename ?? _asset.mime ?? 'file'),
        trailing: _menu(l10n),
      );
    }
    return Semantics(
      image: true,
      label: _asset.generated ? l10n.tcGenerated : null,
      child: ClipRRect(
        key: Key('labeeb_asset_${_asset.id}'),
        borderRadius: BorderRadius.circular(16),
        child: FutureBuilder<Uint8List>(
          future: _data,
          builder: (context, snap) => snap.hasData
              ? Stack(
                  children: [
                    GestureDetector(
                      onTap: _open,
                      child: Image.memory(
                        snap.data!,
                        fit: BoxFit.cover,
                        // Never wider than the screen.
                        cacheWidth:
                            (MediaQuery.sizeOf(context).width *
                                    MediaQuery.devicePixelRatioOf(context))
                                .round(),
                        errorBuilder: (_, _, _) => Container(
                          height: 160,
                          color: scheme.surfaceContainerHigh,
                          alignment: Alignment.center,
                          child: Icon(
                            Icons.broken_image_outlined,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ),
                    if (_asset.generated)
                      PositionedDirectional(
                        top: 8,
                        start: 8,
                        child: DecoratedBox(
                          decoration: BoxDecoration(
                            color: scheme.surface.withValues(alpha: 0.85),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            child: Text(
                              l10n.tcGenerated,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ),
                        ),
                      ),
                    PositionedDirectional(
                      top: 4,
                      end: 4,
                      child: Material(
                        color: scheme.surface.withValues(alpha: 0.85),
                        shape: const CircleBorder(),
                        child: _menu(l10n),
                      ),
                    ),
                  ],
                )
              : Container(
                  height: 160,
                  color: scheme.surfaceContainerHigh,
                  alignment: Alignment.center,
                  child: snap.hasError
                      ? Icon(
                          Icons.broken_image_outlined,
                          color: scheme.onSurfaceVariant,
                        )
                      : const CircularProgressIndicator(strokeWidth: 2),
                ),
        ),
      ),
    );
  }
}
