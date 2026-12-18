import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/components/agent_buddy/agent_buddy.dart';
import 'package:star_sphere_ui/src/components/agent_buddy/agent_buddy_mood.dart';
import 'package:star_sphere_ui/src/components/nexa_rich_text.dart';
import 'package:star_sphere_ui/src/components/nexa_status_banner.dart';
import 'package:star_sphere_ui/src/theme/nexa_motion.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Where the call is heard, for the output button: the user's choice
/// (loudspeaker / earpiece) or a connected headset, which takes priority.
enum NexaVoiceOutput { speaker, earpiece, headset }

/// Why the platform holds the call's microphone off.
enum NexaVoiceHold {
  /// A phone call.
  phoneCall,

  /// Another app took the audio (a WhatsApp or other VoIP call, a
  /// ringtone). It may not give it back by itself: offer Resume.
  otherApp,
}

/// The call screen's body (design "The call screen, top to bottom"):
/// banners at the top, the orb with its state label and one-line hint in
/// the middle (the progress pill under them while a tool runs), the live
/// captions on one card above the controls, and the round controls (audio
/// route, mute, hang-up) on the page. A panel ([interaction]) rises over
/// the area above the controls; the orb then shrinks and the newest
/// caption line is read under its label.
///
/// Pure presentation: it renders a [VoiceState] plus transcript and raises
/// callbacks. State changes come from the voice controller (real connection
/// and agent events), never from timers inside this widget. The orb moves
/// only in live states and stays still under reduced motion, where its
/// shape and the text label carry the state. Every colour comes from the
/// skin (the user's accent), except the hang-up red.
class NexaVoiceCapsule extends StatefulWidget {
  const NexaVoiceCapsule({
    required this.state,
    required this.transcript,
    required this.muted,
    this.agentPresent = false,
    this.eventsVerified = true,
    this.error,
    this.toolLabel,
    this.interruptConfirmed = false,
    this.showTranscript = true,
    this.onStart,
    this.onEnd,
    this.onToggleMute,
    this.onRetry,
    this.onOpenSettings,
    this.output,
    this.onToggleOutput,
    this.hold,
    this.onResume,
    this.notice,
    this.interaction,
    this.agentLevel,
    this.compact = false,
    this.progress,
    super.key,
  });

  /// The provider's phrase for the tool that runs now (`tool_call_progress`,
  /// e.g. "Looking for nearby restaurants"): a quiet pill under the live
  /// caption (design "Speaking with tool progress"), shown in every in-call
  /// state, also while the assistant speaks. Null: nothing (the state
  /// label's [toolLabel] remains the generic fallback).
  final String? progress;

  /// The orb's size without a panel; it scales to [orbCompactSize] when
  /// [compact] (design "Transitions · Voice", 300 ms; instant under reduced
  /// motion). The call controls never move.
  static const double orbSize = 190;

  /// The stage's avatar slot while a panel is open: empty, the avatar is
  /// docked by the controls ([buddyDockedSize]).
  static const double orbCompactSize = 0;

  /// The avatar by the call controls while a panel is open.
  static const double buddyDockedSize = 56;

  /// The avatar's flight between the stage and the controls, and the
  /// stage's room opening or closing with it.
  static const Duration flight = Duration(milliseconds: 460);
  static const Curve flightCurve = Curves.easeInOutCubic;

  /// A host panel docked directly above the call controls (the SDK's Active
  /// Interaction Surface). It never covers the controls: it takes at most
  /// the area above them less a strip for the captions, and scrolls inside.
  final Widget? interaction;

  /// The agent's voice level (0..1) for the avatar's sound bars; null: a
  /// built-in simulated level.
  final ValueListenable<double>? agentLevel;

  /// Something is shown in [interaction]: the state area shrinks (no hint
  /// line, tighter spacing) so the panel and the captions get the room.
  final bool compact;

  final VoiceState state;

  /// A passing, non-blocking status (e.g. one reply could not be played);
  /// the call goes on. Shown as a warning, never with "Try again".
  final String? notice;

  /// Current output; null hides the output button.
  final NexaVoiceOutput? output;

  /// Switches loudspeaker ⇄ earpiece.
  final VoidCallback? onToggleOutput;

  /// The platform holds the audio; the label says why.
  final NexaVoiceHold? hold;

  /// Takes the audio back after [NexaVoiceHold.otherApp].
  final VoidCallback? onResume;
  final List<VoiceTranscriptEntry> transcript;
  final bool muted;

  /// Whether the assistant participant is in the room.
  final bool agentPresent;

  /// False when agent events are accepted unsigned (development mode).
  final bool eventsVerified;

  final NexaException? error;

  /// A call-scoped tool is running (e.g. "Working on it… Web search"). It
  /// replaces the state label unless the user or the assistant is speaking.
  final String? toolLabel;

  /// The agent confirmed that the user interrupted the assistant.
  final bool interruptConfirmed;

  /// Initial captions visibility; the user can toggle it in the panel.
  final bool showTranscript;

  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  final VoidCallback? onToggleMute;
  final VoidCallback? onRetry;
  final VoidCallback? onOpenSettings;

  /// Localised label for a voice state (also used by hosts and tests).
  static String voiceStateLabel(
    NexaLocalizations l10n,
    VoiceState state, {
    bool interruptConfirmed = false,
  }) => switch (state) {
    VoiceState.userSpeaking when interruptConfirmed =>
      l10n.voiceStateInterrupted,
    VoiceState.idle => l10n.voiceStateIdle,
    VoiceState.connecting => l10n.voiceStateConnecting,
    VoiceState.listening => l10n.voiceStateListening,
    VoiceState.userSpeaking => l10n.voiceStateUserSpeaking,
    VoiceState.transcribing => l10n.voiceStateTranscribing,
    VoiceState.thinking => l10n.voiceStateThinking,
    VoiceState.aiSpeaking => l10n.voiceStateAiSpeaking,
    VoiceState.bargeIn => l10n.voiceStateBargeIn,
    VoiceState.muted => l10n.voiceStateMuted,
    VoiceState.weakNetwork => l10n.voiceStateWeakNetwork,
    VoiceState.disconnected => l10n.voiceStateDisconnected,
    VoiceState.reconnecting => l10n.voiceStateReconnecting,
    VoiceState.modelBusy => l10n.voiceStateModelBusy,
    VoiceState.microphoneDenied => l10n.voiceStateMicrophoneDenied,
    VoiceState.quotaExceeded => l10n.voiceStateQuotaExceeded,
    VoiceState.ended => l10n.voiceStateEnded,
  };

  /// Plain-language text for a voice error (also used by compact panels).
  static String voiceErrorText(NexaLocalizations l10n, NexaException error) =>
      switch (error) {
        NetworkException() => l10n.offline,
        QuotaExceededException() => l10n.voiceStateQuotaExceeded,
        RateLimitedException() => l10n.rateLimited,
        PermissionDeniedException() => l10n.voiceStateMicrophoneDenied,
        AuthenticationException() => l10n.authError,
        // An incoming AI call answered too late (cancelled, expired,
        // answered elsewhere) or not the user's (voice-calls/v1).
        ServerException(
          serverCode: 'invitation_ended' || 'invitation_not_found',
        ) =>
          l10n.voiceCallEnded,
        ServerException(serverCode: 'voice_session_active') =>
          l10n.voiceAlreadyInCall,
        SessionExpiredException() => l10n.sessionExpired,
        CapabilityNotGrantedException() => l10n.sessionError,
        // 503 at creation (no voice capacity / voice_unavailable), or the
        // agent was lost mid-call (contract v1 §7): "try again".
        ServerException(serverCode: 'voice_unavailable' || 'agent_lost') ||
        ServerException(statusCode: 503) => l10n.voiceUnavailable,
        _ => l10n.sessionError,
      };

  /// Localised one-line hint under the state label.
  static String voiceStateHint(NexaLocalizations l10n, VoiceState state) =>
      switch (state) {
        VoiceState.idle => l10n.voiceHintIdle,
        VoiceState.connecting => l10n.voiceHintConnecting,
        VoiceState.listening => l10n.voiceHintListening,
        VoiceState.userSpeaking => l10n.voiceHintUserSpeaking,
        VoiceState.transcribing => l10n.voiceHintTranscribing,
        VoiceState.thinking => l10n.voiceHintThinking,
        VoiceState.aiSpeaking => l10n.voiceHintAiSpeaking,
        VoiceState.bargeIn => l10n.voiceHintBargeIn,
        VoiceState.muted => l10n.voiceHintMuted,
        VoiceState.weakNetwork => l10n.voiceHintWeakNetwork,
        VoiceState.disconnected => l10n.voiceHintDisconnected,
        VoiceState.reconnecting => l10n.voiceHintReconnecting,
        VoiceState.modelBusy => l10n.voiceHintModelBusy,
        VoiceState.microphoneDenied => l10n.voiceHintMicrophoneDenied,
        VoiceState.quotaExceeded => l10n.voiceHintQuotaExceeded,
        VoiceState.ended => l10n.voiceHintEnded,
      };

  @override
  State<NexaVoiceCapsule> createState() => _NexaVoiceCapsuleState();
}

class _NexaVoiceCapsuleState extends State<NexaVoiceCapsule>
    with SingleTickerProviderStateMixin {
  late bool _captions = widget.showTranscript;

  /// The avatar's flight between the stage and its place by the controls:
  /// one avatar travels (position and size) while the two places keep
  /// their room and stay empty.
  final GlobalKey _stack = GlobalKey(debugLabel: 'nexa_voice_stack');
  final GlobalKey _stageBuddy = GlobalKey(debugLabel: 'nexa_voice_stage');
  final GlobalKey _dockBuddy = GlobalKey(debugLabel: 'nexa_voice_dock');
  late final AnimationController _flight =
      AnimationController(vsync: this, duration: NexaVoiceCapsule.flight)
        // Each tick, before the frame is built: where the avatar is going
        // (its place may itself be moving while the panel opens).
        ..addListener(() {
          _lastTarget =
              _rectOf(widget.compact ? _dockBuddy : _stageBuddy) ?? _lastTarget;
        })
        ..addStatusListener((status) {
          if (status == AnimationStatus.completed && mounted) {
            setState(() {}); // the avatar lands in its place
          }
        });
  Rect? _from;
  Rect? _lastTarget;

  bool get _flying => _flight.isAnimating;

  /// [key]'s box in the capsule's coordinates (as last laid out; scaled
  /// boxes included); null before its first layout.
  Rect? _rectOf(GlobalKey key) {
    final box = key.currentContext?.findRenderObject();
    final stack = _stack.currentContext?.findRenderObject();
    if (box is! RenderBox || stack is! RenderBox) return null;
    if (!box.attached || !box.hasSize || !stack.attached) return null;
    final r = MatrixUtils.transformRect(
      box.getTransformTo(stack),
      Offset.zero & box.size,
    );
    return r.isFinite && !r.isEmpty ? r : null;
  }

  /// One avatar state for the call, whether the avatar is on the stage or
  /// docked by the controls (moving it keeps its greeting and timers).
  late final AgentBuddyMood _mood = AgentBuddyMood(level: widget.agentLevel);

  @override
  void didUpdateWidget(NexaVoiceCapsule oldWidget) {
    super.didUpdateWidget(oldWidget);
    _mood.level = widget.agentLevel;
    final wasDocked = oldWidget.compact && _wasInCall(oldWidget.state);
    final docked = widget.compact && _inCall;
    if (wasDocked == docked) return;
    // Measured now, before this frame's layout: where the avatar is seen.
    final from = _flying
        ? _lastTarget == null || _from == null
              ? null
              : Rect.lerp(
                  _from,
                  _lastTarget,
                  NexaVoiceCapsule.flightCurve.transform(_flight.value),
                )
        : _rectOf(wasDocked ? _dockBuddy : _stageBuddy);
    if (from == null ||
        NexaMotion.of(context, NexaVoiceCapsule.flight) == Duration.zero) {
      _flight.value = 1;
      return;
    }
    _from = from;
    _lastTarget = null;
    _flight.forward(from: 0);
  }

  static bool _wasInCall(VoiceState s) => switch (s) {
    VoiceState.idle ||
    VoiceState.ended ||
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded ||
    VoiceState.disconnected => false,
    _ => true,
  };

  @override
  void dispose() {
    _flight.dispose();
    _mood.dispose();
    super.dispose();
  }

  bool get _inCall => switch (widget.state) {
    VoiceState.idle ||
    VoiceState.ended ||
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded ||
    VoiceState.disconnected => false,
    _ => true,
  };

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final state = widget.state;
    final error = widget.error;
    final phrase = widget.progress;
    final progress = _inCall && phrase != null && phrase.trim().isNotEmpty
        ? phrase
        : null;
    _mood.update(state, inCall: _inCall);
    // The design: the page itself (the style's backdrop shows through),
    // banners at the top, the orb with its label in the middle, the
    // captions card above the controls, the controls on the page.
    final page = Column(
      children: [
        // The controls keep their natural height at the bottom. The area
        // above them is shared: banners take their own height (at most
        // half of it, scrolling inside; they can be tall at large text) and
        // the call's content gets the rest.
        Expanded(
          child: LayoutBuilder(
            builder: (context, area) => Column(
              children: [
                ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: area.maxHeight * 0.5),
                  child: SingleChildScrollView(
                    child: Column(
                      children: [
                        if (!widget.eventsVerified && _inCall)
                          NexaStatusBanner(
                            key: const Key('nexa_voice_unverified_banner'),
                            tone: NexaBannerTone.warning,
                            message: l10n.voiceUnverifiedEvents,
                          ),
                        if (error != null)
                          NexaStatusBanner(
                            key: const Key('nexa_voice_error_banner'),
                            tone: NexaBannerTone.error,
                            message: NexaVoiceCapsule.voiceErrorText(
                              l10n,
                              error,
                            ),
                            actionLabel: state == VoiceState.microphoneDenied
                                ? (widget.onOpenSettings == null
                                      ? null
                                      : l10n.voiceOpenSettings)
                                : (widget.onRetry == null
                                      ? null
                                      : l10n.voiceRetry),
                            onAction: state == VoiceState.microphoneDenied
                                ? widget.onOpenSettings
                                : widget.onRetry,
                          )
                        else if (state == VoiceState.weakNetwork ||
                            state == VoiceState.reconnecting)
                          // One notice for connection trouble, weak or lost.
                          NexaStatusBanner(
                            key: const Key('nexa_voice_connection_banner'),
                            tone: NexaBannerTone.warning,
                            message: state == VoiceState.weakNetwork
                                ? l10n.voiceHintWeakNetwork
                                : l10n.voiceHintReconnecting,
                          )
                        else if (widget.notice != null)
                          NexaStatusBanner(
                            key: const Key('nexa_voice_agent_issue'),
                            tone: NexaBannerTone.warning,
                            message: widget.notice!,
                          ),
                      ],
                    ),
                  ),
                ),
                // The rest is the call's own content. A panel (a review,
                // a list, a detail, a form) rises from the bottom and takes
                // what it needs, up to all of it, scrolling inside beyond
                // that; the orb, its label and the live caption get what
                // is left above it. The controls below keep their place
                // whatever the panel's size.
                Expanded(
                  child: CustomMultiChildLayout(
                    delegate: _CallBodyLayout(
                      // The orb (compact), its label and, on hold by
                      // another app, Resume always stay above a panel.
                      // The state label and the newest caption line.
                      stageMin:
                          104 +
                          (_inCall &&
                                  widget.hold == NexaVoiceHold.otherApp &&
                                  widget.onResume != null
                              ? 54
                              : 0),
                    ),
                    children: [
                      LayoutId(
                        id: _CallBodySlot.stage,
                        child: _Stage(
                          state: state,
                          muted: widget.muted,
                          inCall: _inCall,
                          agentPresent: widget.agentPresent,
                          toolLabel: widget.toolLabel,
                          interruptConfirmed: widget.interruptConfirmed,
                          hold: widget.hold,
                          onResume: widget.onResume,
                          progress: progress,
                          compact: widget.compact,
                          agentLevel: widget.agentLevel,
                          mood: _mood,
                          buddyKey: _stageBuddy,
                          hideBuddy: _flying,
                          // With a panel open the captions card makes room:
                          // the newest line is read under the label.
                          caption: widget.compact && _captions
                              ? widget.transcript.lastOrNull
                              : null,
                        ),
                      ),
                      if (!widget.compact)
                        LayoutId(
                          id: _CallBodySlot.captions,
                          child: _CaptionsCard(
                            entries: widget.transcript,
                            shown: _captions,
                            onToggle: () =>
                                setState(() => _captions = !_captions),
                          ),
                        ),
                      if (widget.interaction case final panel?)
                        LayoutId(id: _CallBodySlot.panel, child: panel),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        _Controls(
          inCall: _inCall,
          canMute:
              _inCall &&
              state != VoiceState.connecting &&
              state != VoiceState.reconnecting,
          muted: widget.muted,
          // The error banner already offers "Try again"; avoid two.
          startLabel:
              error == null &&
                  (state == VoiceState.disconnected ||
                      state == VoiceState.ended)
              ? l10n.voiceRetry
              : l10n.voiceStart,
          onStart: widget.onStart,
          onEnd: widget.onEnd,
          onToggleMute: widget.onToggleMute,
          output: widget.output,
          onToggleOutput: widget.onToggleOutput,
          // A panel open (a tool, a list, a form): the avatar sits by the
          // controls, the panel gets the room above them.
          buddy: _inCall && widget.compact
              ? SizedBox.square(
                  key: _dockBuddy,
                  dimension: NexaVoiceCapsule.buddyDockedSize,
                  child: _flying
                      ? null
                      : _Buddy(
                          key: const Key('nexa_voice_buddy_docked'),
                          mood: _mood,
                          level: widget.agentLevel,
                          size: NexaVoiceCapsule.buddyDockedSize,
                        ),
                )
              : null,
        ),
      ],
    );
    return Stack(
      key: _stack,
      fit: StackFit.expand,
      children: [
        page,
        if (_flying)
          IgnorePointer(
            child: ExcludeSemantics(
              child: AnimatedBuilder(
                animation: _flight,
                builder: (context, _) {
                  final to = _lastTarget ?? _from!;
                  final t = NexaVoiceCapsule.flightCurve.transform(
                    _flight.value,
                  );
                  final r = Rect.lerp(_from, to, t)!;
                  // A slight arc: it lifts on the way, as if hopping over.
                  final lift = math.sin(math.pi * t) * 28;
                  return Stack(
                    children: [
                      Positioned.fromRect(
                        rect: r.shift(Offset(0, -lift)),
                        child: _Buddy(
                          key: const Key('nexa_voice_buddy_flying'),
                          mood: _mood,
                          level: widget.agentLevel,
                          size: r.shortestSide,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
      ],
    );
  }
}

enum _CallBodySlot { stage, captions, panel }

/// The call's content above the controls: the panel at the bottom with
/// the height it asks for (at most what is there less [stageMin]), the
/// captions card above the controls with its own height (at most 40 % of
/// the area), the orb and its label centred in what is left.
class _CallBodyLayout extends MultiChildLayoutDelegate {
  _CallBodyLayout({required this.stageMin});

  /// Kept for the orb and its label whatever the panel's size.
  final double stageMin;

  @override
  void performLayout(Size size) {
    var panel = Size.zero;
    if (hasChild(_CallBodySlot.panel)) {
      panel = layoutChild(
        _CallBodySlot.panel,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          maxHeight: math.max(0, size.height - stageMin),
        ),
      );
      positionChild(_CallBodySlot.panel, Offset(0, size.height - panel.height));
    }
    var captions = Size.zero;
    if (hasChild(_CallBodySlot.captions)) {
      final room = (size.height - panel.height).clamp(0.0, size.height);
      captions = layoutChild(
        _CallBodySlot.captions,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          maxHeight: math.min(room, size.height * 0.4),
        ),
      );
      positionChild(
        _CallBodySlot.captions,
        Offset(0, size.height - panel.height - captions.height),
      );
    }
    final rest = (size.height - panel.height - captions.height).clamp(
      0.0,
      size.height,
    );
    layoutChild(
      _CallBodySlot.stage,
      BoxConstraints.tight(Size(size.width, rest)),
    );
    positionChild(_CallBodySlot.stage, Offset.zero);
  }

  @override
  bool shouldRelayout(_CallBodyLayout oldDelegate) =>
      oldDelegate.stageMin != stageMin;
}

/// The orb, the state label and its one-line hint, centred; under them the
/// provider's progress phrase and, on hold by another app, Resume. With a
/// panel open ([compact]) the orb shrinks and the newest caption line is
/// read here instead of the captions card.
class _Stage extends StatelessWidget {
  const _Stage({
    required this.state,
    required this.muted,
    required this.inCall,
    required this.agentPresent,
    required this.compact,
    this.toolLabel,
    this.interruptConfirmed = false,
    this.hold,
    this.onResume,
    this.progress,
    required this.mood,
    required this.buddyKey,
    this.hideBuddy = false,
    this.caption,
    this.agentLevel,
  });

  final AgentBuddyMood mood;

  /// The avatar's place on the stage (measured for its flight).
  final GlobalKey buddyKey;

  /// The avatar is flying to or from here: its room stays, empty.
  final bool hideBuddy;
  final ValueListenable<double>? agentLevel;
  final VoiceState state;
  final bool muted;
  final bool inCall;
  final bool agentPresent;
  final bool compact;
  final String? toolLabel;
  final bool interruptConfirmed;
  final NexaVoiceHold? hold;
  final VoidCallback? onResume;
  final String? progress;
  final VoiceTranscriptEntry? caption;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: mood,
    // The label follows the avatar: the agent heard speaks even when the
    // server's phase says listening (its greeting, a reply's tail).
    builder: (context, _) => _build(
      context,
      mood.value == AgentBuddyState.speak &&
              (state == VoiceState.listening ||
                  state == VoiceState.transcribing ||
                  state == VoiceState.thinking)
          ? VoiceState.aiSpeaking
          : state,
    ),
  );

  Widget _build(BuildContext context, VoiceState state) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final showTool =
        toolLabel != null &&
        inCall &&
        state != VoiceState.aiSpeaking &&
        state != VoiceState.userSpeaking &&
        state != VoiceState.bargeIn;
    final held = inCall ? hold : null;
    final mutedNow =
        inCall &&
        muted &&
        (state == VoiceState.listening ||
            state == VoiceState.userSpeaking ||
            state == VoiceState.muted);
    final label = held != null
        ? nexaVoiceHoldLabel(l10n, held)
        : showTool
        ? toolLabel!
        : mutedNow
        ? l10n.voiceStateMuted
        : NexaVoiceCapsule.voiceStateLabel(
            l10n,
            state,
            interruptConfirmed: interruptConfirmed,
          );
    final waiting = inCall && !agentPresent;
    final hint = mutedNow
        ? l10n.voiceHintMuted
        : NexaVoiceCapsule.voiceStateHint(l10n, state);
    Widget content(VoiceTranscriptEntry? line) => Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Semantics(
          label: l10n.semanticsVoiceOrb(label),
          child: ExcludeSemantics(
            // 190 px alone; while a panel is open the slot closes and the
            // avatar sits by the controls.
            child: AnimatedContainer(
              key: const Key('nexa_voice_orb_slot'),
              duration: NexaMotion.of(context, NexaVoiceCapsule.flight),
              curve: NexaVoiceCapsule.flightCurve,
              height: compact
                  ? NexaVoiceCapsule.orbCompactSize
                  : NexaVoiceCapsule.orbSize,
              alignment: Alignment.center,
              clipBehavior: Clip.hardEdge,
              decoration: const BoxDecoration(),
              // The agent's avatar (AgentBuddy), large on the stage.
              child: compact
                  ? null
                  // Always its full size (the slot clips it while it
                  // opens): the flight lands on the final size.
                  : OverflowBox(
                      maxHeight: NexaVoiceCapsule.orbSize,
                      child: SizedBox.square(
                        key: buddyKey,
                        dimension: NexaVoiceCapsule.orbSize,
                        child: hideBuddy
                            ? null
                            : _Buddy(
                                key: const Key('nexa_voice_pill'),
                                mood: mood,
                                level: agentLevel,
                                size: NexaVoiceCapsule.orbSize,
                              ),
                      ),
                    ),
            ),
          ),
        ),
        SizedBox(height: compact ? 0 : 14),
        Semantics(
          liveRegion: true,
          child: AnimatedSwitcher(
            duration: NexaMotion.of(context, NexaMotion.medium),
            switchInCurve: NexaMotion.emphasizedDecelerate,
            transitionBuilder: (child, a) => FadeTransition(
              opacity: a,
              child: SlideTransition(
                position: Tween(
                  begin: const Offset(0, 0.25),
                  end: Offset.zero,
                ).animate(a),
                child: child,
              ),
            ),
            child: Text(
              label,
              key: const Key('nexa_voice_state_label'),
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: compact ? 13.5 : 17,
                height: 1.35,
                fontWeight: FontWeight.w700,
                color: compact ? skin.accentInk : _labelColor(skin),
              ),
            ),
          ),
        ),
        if (!compact || waiting) ...[
          const SizedBox(height: 6),
          Text(
            waiting ? l10n.voiceAgentWaiting : hint,
            key: waiting
                ? const Key('nexa_voice_agent_waiting')
                : const Key('nexa_voice_state_hint'),
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13.5, height: 1.48, color: skin.muted),
          ),
        ],
        if (line != null) ...[
          const SizedBox(height: 6),
          Text.rich(
            TextSpan(text: line.text),
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            textAlign: TextAlign.center,
            textDirection: nexaTextDirectionOf(line.text),
            style: TextStyle(
              fontSize: 15,
              height: 1.6,
              fontWeight: FontWeight.w500,
              color: line.isFinal ? skin.ink : skin.muted,
            ),
          ),
        ],
        if (progress case final phrase?) ...[
          const SizedBox(height: 12),
          _ProgressPill(text: phrase),
        ],
        if (held == NexaVoiceHold.otherApp && onResume != null) ...[
          const SizedBox(height: 14),
          FilledButton.icon(
            key: const Key('nexa_voice_resume'),
            onPressed: onResume,
            style: FilledButton.styleFrom(
              minimumSize: const Size(0, 40),
              padding: const EdgeInsets.symmetric(horizontal: 18),
              backgroundColor: skin.accent,
              foregroundColor: skin.onAccent,
              shape: const StadiumBorder(),
              textStyle: const TextStyle(
                fontSize: 14.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            icon: const Icon(Icons.play_arrow_rounded, size: 20),
            label: Text(l10n.voiceResume),
          ),
        ],
      ],
    );
    // Whatever room is left: centred, scaled down (never overflowing) when
    // a tall panel or large text leaves little.
    // Text wraps at the stage's width; only the height is scaled.
    return ClipRect(
      child: LayoutBuilder(
        builder: (context, box) => Center(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox(
              width: box.maxWidth,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                // The caption line goes first when the room is small: the
                // orb and its label never shrink for it.
                child: content(box.maxHeight >= 200 ? caption : null),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Color _labelColor(StarSphereSkin skin) => switch (state) {
    VoiceState.bargeIn ||
    VoiceState.reconnecting ||
    VoiceState.weakNetwork => skin.warn,
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded ||
    VoiceState.disconnected => skin.error,
    _ => skin.ink,
  };
}

/// The captions of both sides on one card above the controls: a header
/// ("Live captions" and Hide / Show) and the turns, the newest at the
/// bottom.
class _CaptionsCard extends StatelessWidget {
  const _CaptionsCard({
    required this.entries,
    required this.shown,
    required this.onToggle,
  });

  final List<VoiceTranscriptEntry> entries;
  final bool shown;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final empty = Text(
      shown ? l10n.voiceCaptionsEmpty : l10n.voiceCaptionsHidden,
      style: TextStyle(fontSize: 13.5, height: 1.5, color: skin.muted),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
      child: StarSphereSkinSurface(
        radius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(14, 4, 4, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      l10n.voiceCaptionsTitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: skin.muted,
                      ),
                    ),
                  ),
                  Semantics(
                    button: true,
                    label: shown
                        ? l10n.voiceHideCaptions
                        : l10n.voiceShowCaptions,
                    excludeSemantics: true,
                    child: TextButton(
                      key: const Key('nexa_voice_captions'),
                      onPressed: onToggle,
                      style: TextButton.styleFrom(
                        foregroundColor: skin.accentInk,
                        minimumSize: const Size(48, 36),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: const TextStyle(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      child: Text(
                        shown ? l10n.voiceCaptionsHide : l10n.voiceCaptionsShow,
                      ),
                    ),
                  ),
                ],
              ),
              if (!shown || entries.isEmpty)
                Flexible(
                  child: SingleChildScrollView(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: empty,
                  ),
                )
              else
                Flexible(
                  child: Padding(
                    padding: const EdgeInsetsDirectional.only(end: 10),
                    child: ListView.separated(
                      key: const Key('nexa_voice_transcript'),
                      reverse: true,
                      shrinkWrap: true,
                      padding: EdgeInsets.zero,
                      itemCount: entries.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final e = entries[entries.length - 1 - i];
                        return _Turn(
                          entry: e,
                          key: ValueKey('turn_${e.at}_${e.speaker}'),
                        );
                      },
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Turn extends StatelessWidget {
  const _Turn({required this.entry, super.key});
  final VoiceTranscriptEntry entry;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final isUser = entry.speaker == VoiceSpeaker.user;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 44,
          child: Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              isUser ? l10n.voiceTranscriptYou : l10n.voiceTranscriptAssistant,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12,
                height: 1.5,
                fontWeight: FontWeight.w700,
                color: isUser ? skin.muted : skin.accentInk,
              ),
            ),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text.rich(
            TextSpan(
              children: [
                TextSpan(text: entry.text),
                if (!entry.isFinal)
                  TextSpan(
                    text: ' · ${l10n.voicePartial}',
                    style: TextStyle(fontSize: 11.5, color: skin.muted),
                  ),
              ],
            ),
            textDirection: nexaTextDirectionOf(entry.text),
            style: TextStyle(
              fontSize: 14,
              height: 1.5,
              fontWeight: isUser ? FontWeight.w400 : FontWeight.w500,
              color: entry.isFinal ? skin.ink : skin.muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _Controls extends StatelessWidget {
  const _Controls({
    required this.inCall,
    required this.canMute,
    required this.muted,
    required this.startLabel,
    this.onStart,
    this.onEnd,
    this.onToggleMute,
    this.output,
    this.onToggleOutput,
    this.buddy,
  });

  /// The avatar docked at the start of the controls (a panel is open).
  final Widget? buddy;
  final NexaVoiceOutput? output;
  final VoidCallback? onToggleOutput;
  final bool inCall;
  final bool canMute;
  final bool muted;
  final String startLabel;
  final VoidCallback? onStart;
  final VoidCallback? onEnd;
  final VoidCallback? onToggleMute;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    if (!inCall) {
      return SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 14, 24, 24),
          child: SizedBox(
            height: 56,
            width: double.infinity,
            child: FilledButton.icon(
              key: const Key('nexa_voice_start'),
              onPressed: onStart,
              style: FilledButton.styleFrom(
                backgroundColor: skin.accent,
                foregroundColor: skin.onAccent,
                shape: const StadiumBorder(),
                textStyle: const TextStyle(
                  fontSize: 15.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              icon: const Icon(Icons.mic_rounded, size: 24),
              label: Text(startLabel),
            ),
          ),
        ),
      );
    }
    // The design: three 64 px round buttons on the page, the audio route
    // at the start, mute in the middle, hang-up at the end.
    Widget round({
      required Key key,
      required String tooltip,
      required IconData icon,
      required VoidCallback? onPressed,
      required Color bg,
      required Color fg,
      bool selected = false,
      String? semanticLabel,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      isSelected: selected,
      onPressed: onPressed,
      iconSize: 26,
      style: IconButton.styleFrom(
        fixedSize: const Size(64, 64),
        backgroundColor: bg,
        foregroundColor: fg,
        disabledBackgroundColor: bg.withValues(alpha: bg.a * 0.5),
        disabledForegroundColor: fg.withValues(alpha: 0.5),
        shape: const CircleBorder(),
      ),
      icon: Icon(icon, semanticLabel: semanticLabel),
    );
    final buttons = [
      if (output case final out?)
        round(
          key: const Key('nexa_voice_output'),
          tooltip: nexaVoiceOutputTooltip(l10n, out),
          icon: nexaVoiceOutputIcon(out),
          onPressed: onToggleOutput,
          selected: out == NexaVoiceOutput.speaker,
          bg: out == NexaVoiceOutput.speaker ? skin.accentSoft : skin.surface2,
          fg: out == NexaVoiceOutput.speaker ? skin.accentInk : skin.ink,
        ),
      round(
        key: const Key('nexa_voice_mute'),
        tooltip: muted ? l10n.semanticsUnmuteButton : l10n.semanticsMuteButton,
        icon: muted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
        onPressed: canMute ? onToggleMute : null,
        selected: muted,
        bg: muted ? skin.ink : skin.surface2,
        fg: muted ? skin.bg : skin.ink,
      ),
      round(
        key: const Key('nexa_voice_end'),
        tooltip: l10n.semanticsEndCallButton,
        icon: Icons.call_end_rounded,
        onPressed: onEnd,
        bg: StarSphereCallColors.endCall,
        fg: StarSphereCallColors.onEndCall,
        semanticLabel: l10n.voiceEnd,
      ),
    ];
    final motion = NexaMotion.of(context, NexaVoiceCapsule.flight);
    final docked = buddy == null
        ? const SizedBox(height: 64)
        : Padding(
            padding: const EdgeInsetsDirectional.only(end: 16),
            child: ExcludeSemantics(child: buddy),
          );
    return SafeArea(
      top: false,
      child: Padding(
        padding: EdgeInsetsDirectional.fromSTEB(
          buddy == null ? 32 : 20,
          14,
          32,
          24,
        ),
        child: Row(
          children: [
            // (AnimatedSize cannot run with a zero duration: reduced
            // motion swaps at once.)
            if (motion == Duration.zero)
              docked
            else
              AnimatedSize(
                duration: motion,
                curve: NexaVoiceCapsule.flightCurve,
                child: docked,
              ),
            Expanded(
              child: Row(
                mainAxisAlignment: buttons.length > 2
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.spaceEvenly,
                children: buttons,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The colours of call meanings that stay the same in every style and
/// accent.
abstract final class StarSphereCallColors {
  /// Hang up / decline.
  static const Color endCall = Color(0xFFD93A2F);

  /// The icon on [endCall].
  static const Color onEndCall = Color(0xFFFFFFFF);
}

/// The orb's looks (design "Voice states and the orb"): each is distinct
/// by shape as well as colour, so a still frame (reduced motion) still
/// reads.
enum StarSphereOrbLook {
  /// Before a call and after it: a quiet disc.
  idle,

  /// Ringing: the accent's soft disc with two halos and a phone.
  wake,

  /// Setting up: a dashed accent ring.
  connecting,

  /// The microphone is open: an accent ring with a microphone.
  listening,

  /// The user speaks: the ring with bars and a halo.
  userSpeaking,

  /// Thinking or busy: a soft disc with dots.
  thinking,

  /// A tool runs: a turning accent arc and a search glass.
  tool,

  /// The assistant speaks: a filled accent disc with bars and a halo.
  speaking,

  /// Muted or on hold: a quiet ring with a crossed microphone.
  muted,

  /// Weak network or reconnecting: a dashed warning ring.
  weak,

  /// Microphone denied, quota reached or failed: an error ring.
  error,
}

/// The assistant's presence on the call screen, the ringing screen and the
/// compact call: a disc whose look follows a real state. Every colour
/// comes from the skin (the user's accent).
class StarSphereCallOrb extends StatefulWidget {
  const StarSphereCallOrb({
    required this.look,
    this.size = 120,
    this.animate = true,
    super.key,
  });

  final StarSphereOrbLook look;
  final double size;

  /// False: a still frame (also under reduced motion).
  final bool animate;

  /// The look for a voice phase.
  static StarSphereOrbLook lookFor(VoiceState state) => switch (state) {
    VoiceState.idle || VoiceState.ended => StarSphereOrbLook.idle,
    VoiceState.connecting => StarSphereOrbLook.connecting,
    VoiceState.listening => StarSphereOrbLook.listening,
    VoiceState.userSpeaking ||
    VoiceState.bargeIn => StarSphereOrbLook.userSpeaking,
    VoiceState.transcribing ||
    VoiceState.thinking ||
    VoiceState.modelBusy => StarSphereOrbLook.thinking,
    VoiceState.aiSpeaking => StarSphereOrbLook.speaking,
    VoiceState.muted => StarSphereOrbLook.muted,
    VoiceState.weakNetwork || VoiceState.reconnecting => StarSphereOrbLook.weak,
    VoiceState.disconnected ||
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded => StarSphereOrbLook.error,
  };

  @override
  State<StarSphereCallOrb> createState() => _StarSphereCallOrbState();
}

class _StarSphereCallOrbState extends State<StarSphereCallOrb>
    with SingleTickerProviderStateMixin {
  // One clock drives bars, dots, rings and the wake halo.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 2400),
  );

  bool get _moves => switch (widget.look) {
    StarSphereOrbLook.idle ||
    StarSphereOrbLook.listening ||
    StarSphereOrbLook.muted ||
    StarSphereOrbLook.error => false,
    _ => true,
  };

  bool get _reduced => !widget.animate || NexaMotion.reduced(context);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant StarSphereCallOrb oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    if (_reduced || !_moves) {
      _clock
        ..stop()
        ..value = 0;
    } else if (!_clock.isAnimating) {
      unawaited(_clock.repeat());
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final s = widget.size;
    final look = widget.look;
    final reduced = _reduced;
    // Board sizes are for a 120 px orb.
    final k = s / 120;
    Color mix(Color c, double a) => c.withValues(alpha: c.a * a);
    final (bg, fg) = switch (look) {
      StarSphereOrbLook.idle => (skin.surface2, skin.muted),
      StarSphereOrbLook.wake ||
      StarSphereOrbLook.listening ||
      StarSphereOrbLook.userSpeaking ||
      StarSphereOrbLook.thinking => (skin.accentSoft, skin.accentInk),
      StarSphereOrbLook.connecting => (skin.surface2, skin.muted),
      StarSphereOrbLook.tool => (skin.surface2, skin.accentInk),
      StarSphereOrbLook.speaking => (skin.accent, skin.onAccent),
      StarSphereOrbLook.muted => (skin.surface2, skin.muted),
      StarSphereOrbLook.weak => (skin.warnSoft, skin.warn),
      StarSphereOrbLook.error => (skin.errorSoft, skin.error),
    };
    final ring = switch (look) {
      StarSphereOrbLook.listening ||
      StarSphereOrbLook.userSpeaking => skin.accent,
      StarSphereOrbLook.muted => skin.line,
      StarSphereOrbLook.error => skin.error,
      _ => null,
    };
    return AnimatedBuilder(
      animation: _clock,
      builder: (context, _) {
        final t = _clock.value;
        final pulse = reduced ? 0.5 : 0.5 + 0.5 * math.sin(t * 2 * math.pi);
        final halos = switch (look) {
          StarSphereOrbLook.speaking => [(15 * k, mix(skin.accent, 0.22))],
          StarSphereOrbLook.userSpeaking => [(14 * k, mix(skin.accent, 0.28))],
          StarSphereOrbLook.thinking => [(13 * k, mix(skin.accentSoft, 0.55))],
          StarSphereOrbLook.wake => [
            ((27 + 5 * pulse) * k, mix(skin.accent, 0.10)),
            (13 * k, mix(skin.accent, 0.22)),
          ],
          _ => const <(double, Color)>[],
        };
        final Widget mark = switch (look) {
          StarSphereOrbLook.speaking ||
          StarSphereOrbLook.userSpeaking => _bars(fg, k, t, reduced),
          StarSphereOrbLook.thinking ||
          StarSphereOrbLook.connecting => _dots(fg, k, t, reduced),
          _ => Icon(
            switch (look) {
              StarSphereOrbLook.idle => Icons.graphic_eq_rounded,
              StarSphereOrbLook.wake => Icons.call_rounded,
              StarSphereOrbLook.listening => Icons.mic_none_rounded,
              StarSphereOrbLook.tool => Icons.search_rounded,
              StarSphereOrbLook.muted => Icons.mic_off_rounded,
              StarSphereOrbLook.weak => Icons.wifi_rounded,
              _ => Icons.warning_amber_rounded,
            },
            color: fg,
            size: 34 * k,
          ),
        };
        final arc = switch (look) {
          StarSphereOrbLook.connecting => (skin.accent, true),
          StarSphereOrbLook.weak => (skin.warn, true),
          StarSphereOrbLook.tool => (skin.accentLine, false),
          _ => null,
        };
        return SizedBox.square(
          dimension: s,
          child: AnimatedContainer(
            duration: NexaMotion.of(context, NexaMotion.medium),
            curve: NexaMotion.emphasized,
            decoration: BoxDecoration(
              color: bg,
              shape: BoxShape.circle,
              border: ring == null ? null : Border.all(color: ring, width: 3),
              boxShadow: [
                for (final (spread, color) in halos)
                  BoxShadow(color: color, spreadRadius: spread),
              ],
            ),
            alignment: Alignment.center,
            child: arc == null
                ? mark
                : CustomPaint(
                    size: Size.square(s),
                    painter: _OrbRing(
                      color: arc.$1,
                      track: skin.line,
                      dashed: arc.$2,
                      turn: t,
                    ),
                    child: Center(child: mark),
                  ),
          ),
        );
      },
    );
  }

  /// Six bars (design heights), moving while someone speaks.
  Widget _bars(Color color, double k, double t, bool reduced) {
    const heights = [15.0, 30.0, 40.0, 24.0, 30.0, 13.0];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (var i = 0; i < heights.length; i++) ...[
          if (i > 0) SizedBox(width: 4 * k),
          AnimatedContainer(
            // Live bars follow the clock frame by frame.
            duration: Duration.zero,
            width: 4 * k,
            height: heights[i] * k * (reduced ? 1 : _barScale(i, t)),
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(2 * k),
            ),
          ),
        ],
      ],
    );
  }

  static double _barScale(int i, double t) {
    final period = 0.36 + ((i * 7) % 5) * 0.08; // seconds
    final phase = (t * 2.4 / period) + i * 0.035 / period;
    final f = phase - phase.floorToDouble();
    final tri = f < 0.5 ? f * 2 : 2 - f * 2;
    return 0.45 + 0.55 * Curves.easeInOut.transform(tri);
  }

  Widget _dots(Color color, double k, double t, bool reduced) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      for (var i = 0; i < 3; i++) ...[
        if (i > 0) SizedBox(width: 6 * k),
        Opacity(
          opacity: reduced ? 1 : 0.4 + 0.6 * _dot(t * 2.18 - i * 0.16),
          child: Container(
            width: 8 * k,
            height: 8 * k,
            decoration: BoxDecoration(color: color, shape: BoxShape.circle),
          ),
        ),
      ],
    ],
  );

  /// 0→1→0 bump.
  static double _dot(double x) {
    final f = x - x.floorToDouble();
    return f < 0.5 ? math.sin(f * 2 * math.pi).abs() : 0;
  }
}

/// A dashed ring (connecting, weak network) or a track with a turning arc
/// (a tool runs), on the orb's edge.
class _OrbRing extends CustomPainter {
  _OrbRing({
    required this.color,
    required this.track,
    required this.dashed,
    required this.turn,
  });

  final Color color;
  final Color track;
  final bool dashed;
  final double turn;

  @override
  void paint(Canvas canvas, Size size) {
    const w = 3.0;
    final rect = (Offset.zero & size).deflate(w / 2);
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = w
      ..color = color;
    final start = turn * 2 * math.pi;
    if (dashed) {
      const dashes = 18;
      const step = 2 * math.pi / dashes;
      for (var i = 0; i < dashes; i++) {
        canvas.drawArc(rect, start / 4 + i * step, step * 0.55, false, paint);
      }
      return;
    }
    canvas
      ..drawArc(
        rect,
        0,
        2 * math.pi,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = w
          ..color = track,
      )
      ..drawArc(
        rect,
        start - math.pi / 2,
        math.pi / 2,
        false,
        paint..strokeCap = StrokeCap.round,
      );
  }

  @override
  bool shouldRepaint(_OrbRing old) =>
      old.color != color ||
      old.track != track ||
      old.dashed != dashed ||
      old.turn != turn;
}

/// Icon of the output button (also used by the compact panel).
IconData nexaVoiceOutputIcon(NexaVoiceOutput output) => switch (output) {
  NexaVoiceOutput.speaker => Icons.volume_up_rounded,
  NexaVoiceOutput.earpiece => Icons.phone_in_talk_rounded,
  NexaVoiceOutput.headset => Icons.headset_rounded,
};

/// Says what the output is now and what a tap does.
String nexaVoiceOutputTooltip(NexaLocalizations l10n, NexaVoiceOutput output) =>
    switch (output) {
      NexaVoiceOutput.speaker => l10n.voiceOutputSpeakerTooltip,
      NexaVoiceOutput.earpiece => l10n.voiceOutputEarpieceTooltip,
      NexaVoiceOutput.headset => l10n.voiceOutputHeadsetTooltip,
    };

/// Short label of the output button (compact panel).
String nexaVoiceOutputLabel(NexaLocalizations l10n, NexaVoiceOutput output) =>
    switch (output) {
      NexaVoiceOutput.speaker => l10n.voiceOutputSpeaker,
      NexaVoiceOutput.earpiece => l10n.voiceOutputEarpiece,
      NexaVoiceOutput.headset => l10n.voiceOutputHeadset,
    };

/// Label while the platform holds the microphone off.
String nexaVoiceHoldLabel(NexaLocalizations l10n, NexaVoiceHold hold) =>
    switch (hold) {
      NexaVoiceHold.phoneCall => l10n.voicePhoneCallHold,
      NexaVoiceHold.otherApp => l10n.voiceOtherAppHold,
    };

/// The quiet progress pill under the label ("Working on it…" or the
/// provider's phrase): a small accent spinner (still under reduced motion).
class _ProgressPill extends StatelessWidget {
  const _ProgressPill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final reduced = NexaMotion.reduced(context);
    return Semantics(
      liveRegion: true,
      child: Container(
        key: const Key('nexa_voice_progress'),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: skin.surface2,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            SizedBox.square(
              dimension: 16,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                value: reduced ? 0.25 : null,
                color: skin.accentLine,
                backgroundColor: skin.line,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textDirection: nexaTextDirectionOf(text),
                style: TextStyle(fontSize: 13, color: skin.ink),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The avatar with the call's state ([AgentBuddyMood]) and colours from
/// the accent.
class _Buddy extends StatelessWidget {
  const _Buddy({required this.mood, required this.size, this.level, super.key});

  final AgentBuddyMood mood;
  final double size;
  final ValueListenable<double>? level;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    return ListenableBuilder(
      listenable: mood,
      builder: (context, _) => AgentBuddy(
        state: mood.value,
        size: size,
        level: level,
        showShadow: size > 100,
        colors: AgentBuddyColors.fromMain(skin.accent),
      ),
    );
  }
}
