import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_output.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/nexa_voice_identity_note.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_surface.dart';
import 'package:star_sphere_sdk/src/nexa_ui_settings.dart' as sdk;
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The provider's phrase for what the call is doing now
/// (`tool_call_progress` on the call's tool session): the newest open
/// progress message, else the last phrase of a call-scoped tool that still
/// runs. Null when the provider sent none (the generic label applies).
String? starSphereCallProgressPhrase(
  StarSphereInteractionController? interactions,
  StarSphereToolCallController? tools,
  String locale,
) {
  if (interactions == null) return null;
  final open = interactions.progressMessages.values.toList()
    ..sort((a, b) {
      final x = a.acknowledgedAt, y = b.acknowledgedAt;
      if (x == null || y == null) return 0;
      return x.compareTo(y);
    });
  final latest = open.lastOrNull?.message.pick(locale);
  if (latest != null && latest.trim().isNotEmpty) return latest;
  final running = tools?.activities
      .where((a) => a.call.status == NexaToolCallStatus.running)
      .lastOrNull;
  final last = running == null
      ? null
      : interactions.lastProgressPhrase(running.call.id)?.pick(locale);
  return last == null || last.trim().isEmpty ? null : last;
}

/// Embeddable Live Voice Capsule bound to the SDK's voice controller. Like
/// `NexaChatView` it installs its own theme, localisations and direction.
///
/// Obtain through `StarSphereClient.voiceView()`.
class NexaVoiceView extends StatelessWidget {
  const NexaVoiceView({
    required this.controller,
    required this.settings,
    this.showTranscript = true,
    this.autoStart = false,
    this.onEnded,
    this.onOpenSettings,
    this.tools,
    this.interactions,
    this.onOpenChat,
    super.key,
  });

  /// Opens the conversation while the call goes on (host navigation). A
  /// review's form is never edited by voice: with this set, its "Edit on
  /// the screen" note has a button that opens it in the chat; without it
  /// only the note shows.
  final VoidCallback? onOpenChat;

  /// Call-scoped tools: a running one shows "Working on it…" in the capsule.
  final StarSphereToolCallController? tools;

  /// The call's active interaction (interaction/v1 §9.1): shown in the
  /// Active Interaction Surface above the call controls (≤ 42 %, 70 %
  /// expanded; cards read-only).
  final StarSphereActiveInteractionController? interactions;

  final NexaVoiceController controller;
  final ValueListenable<sdk.NexaUiSettings> settings;
  final bool showTranscript;

  /// Start the call as soon as the view is shown.
  final bool autoStart;

  /// Called when the call reaches `ended`.
  final VoidCallback? onEnded;

  /// Host hook to open OS settings when the microphone was denied.
  final VoidCallback? onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<sdk.NexaUiSettings>(
      valueListenable: settings,
      builder: (context, ui, _) {
        final locale = NexaLocale.fromTag(ui.languageTag);
        controller.languageTag = locale.languageCode;
        return Localizations(
          locale: locale,
          delegates: NexaLocale.delegatesOf(context),
          child: Directionality(
            textDirection: NexaLocale.directionOf(locale),
            child: Theme(
              data: ui.resolveTheme(context, locale),
              child: _VoiceBody(
                controller: controller,
                showTranscript: showTranscript,
                autoStart: autoStart,
                onEnded: onEnded,
                onOpenSettings: onOpenSettings,
                tools: tools,
                interactions: interactions,
                onOpenChat: onOpenChat,
              ),
            ),
          ),
        );
      },
    );
  }
}

class _VoiceBody extends StatefulWidget {
  const _VoiceBody({
    required this.controller,
    required this.showTranscript,
    required this.autoStart,
    this.onEnded,
    this.onOpenSettings,
    this.tools,
    this.interactions,
    this.onOpenChat,
  });
  final VoidCallback? onOpenChat;
  final StarSphereToolCallController? tools;
  final StarSphereActiveInteractionController? interactions;
  final NexaVoiceController controller;
  final bool showTranscript;
  final bool autoStart;
  final VoidCallback? onEnded;
  final VoidCallback? onOpenSettings;

  @override
  State<_VoiceBody> createState() => _VoiceBodyState();
}

class _VoiceBodyState extends State<_VoiceBody> {
  VoiceState? _lastPhase;

  /// The agent's voice level for the avatar, scaled so speech reaches
  /// about 0.6..0.9 (LiveKit's raw level sits near 0.05..0.3).
  final _agentLevel = ValueNotifier<double>(0);

  void _onLevels() => _agentLevel.value =
      (widget.controller.levels.value.agent * 3.5).clamp(0.0, 1.0);

  @override
  void initState() {
    super.initState();
    widget.controller.state.addListener(_onState);
    widget.controller.levels.addListener(_onLevels);
    if (widget.autoStart) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => widget.controller.start(),
      );
    }
  }

  @override
  void dispose() {
    widget.controller.state.removeListener(_onState);
    widget.controller.levels.removeListener(_onLevels);
    _agentLevel.dispose();
    _announcementTimer?.cancel();
    super.dispose();
  }

  String? _announcement;
  Timer? _announcementTimer;

  /// "Reconnected" for assistive technology after a reconnect (a live
  /// region, shown for a few seconds).
  void _announceReconnected() {
    _announcementTimer?.cancel();
    setState(
      () => _announcement = NexaLocalizations.of(context).voiceReconnected,
    );
    _announcementTimer = Timer(const Duration(seconds: 4), () {
      if (mounted) setState(() => _announcement = null);
    });
  }

  void _onState() {
    final phase = widget.controller.state.value.phase;
    if (_lastPhase == VoiceState.reconnecting &&
        phase != VoiceState.reconnecting &&
        widget.controller.state.value.isActive &&
        mounted) {
      _announceReconnected();
    }
    if (phase == VoiceState.ended && _lastPhase != VoiceState.ended) {
      widget.onEnded?.call();
    }
    _lastPhase = phase;
  }

  @override
  Widget build(BuildContext context) {
    // While this view is on screen it is the call's control: the host's
    // floating control hides (the call itself never depends on the view).
    return StarSphereCallSurface(
      voice: widget.controller,
      child: _body(context),
    );
  }

  Widget _body(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([
        widget.controller.state,
        ?widget.controller.callAudio?.state,
        ?widget.tools,
        ?widget.interactions,
        // The call's progress phrases (tool_call_progress).
        ?widget.interactions?.interactions,
      ]),
      builder: (context, _) {
        final s = widget.controller.state.value;
        final ix = widget.interactions;
        final phrase = starSphereCallProgressPhrase(
          ix?.interactions,
          widget.tools,
          starSphereInteractionLocale(context),
        );
        final openChat = widget.onOpenChat;
        // A reply failed but the call goes on: say so briefly; speaking
        // again (or the next reply) clears it.
        final issue = s.agentIssue != null && s.isActive
            ? NexaLocalizations.of(context).voiceAgentIssue
            : null;
        return Column(
          children: [
            NexaLiveAnnouncer(message: _announcement ?? issue),
            NexaVoiceIdentityNote(controller: widget.controller),
            Expanded(
              child: NexaVoiceCapsule(
                agentLevel: _agentLevel,
                state: s.phase,
                transcript: s.transcript,
                muted: s.muted,
                agentPresent: s.agentPresent,
                eventsVerified: s.eventsVerified,
                error: s.error,
                interruptConfirmed: s.interruptConfirmed,
                // The provider's phrase when there is one; the generic
                // "Working on it… (tool)" otherwise.
                progress: phrase,
                toolLabel: phrase != null
                    ? null
                    : starSphereWorkingLabel(
                        NexaLocalizations.of(context),
                        widget.tools,
                      ),
                showTranscript: widget.showTranscript,
                onStart: widget.controller.start,
                onEnd: widget.controller.end,
                onToggleMute: widget.controller.toggleMute,
                output: nexaVoiceOutputOf(widget.controller.callAudio),
                onToggleOutput: widget.controller.callAudio == null
                    ? null
                    : () => nexaToggleVoiceOutput(widget.controller.callAudio!),
                hold: s.hold,
                onResume: widget.controller.resumeAudio,
                notice: issue,
                onRetry: widget.controller.start,
                onOpenSettings: widget.onOpenSettings,
                // Design "Results during a call": the panel sits directly
                // above the call controls, captions above it.
                interaction: switch (ix) {
                  final ix? => StarSphereInteractionSurface(
                    active: ix,
                    availableHeight: MediaQuery.sizeOf(context).height,
                    voice: true,
                    onEditForm: openChat == null
                        ? null
                        : () {
                            // Opens where it was left (not minimised).
                            ix.restore();
                            openChat();
                          },
                  ),
                  null => null,
                },
                // The panel is open (not minimised to its pill): the orb
                // shrinks to make room.
                compact: ix?.activeId != null && !ix!.minimised,
              ),
            ),
          ],
        );
      },
    );
  }
}
