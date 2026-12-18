import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_surface.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_surfaces.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The live call over another screen (design "The call pill"): a 56 px
/// pill in the accent (ink on hold, the warning tone on a weak network,
/// the error tone once it dropped) with the call's state and time, mute
/// and end one tap away. Tapping the pill ([onOpen]) returns to the full
/// call screen. Shown only while a call is active; nothing otherwise.
///
/// The one compact call control of the SDK: the chat places it inside the
/// conversation, and `StarSphereCallOverlay` floats the same pill over
/// every other screen of the host. It shows the state (connecting,
/// reconnecting, live with the elapsed time, muted, on hold), a mark when
/// a request of the call waits unseen ([attention]) and, with
/// [showFailure], a call that failed with "call again" and "dismiss".
class StarSphereCallPill extends StatefulWidget {
  const StarSphereCallPill({
    required this.voice,
    this.onOpen,
    this.attention,
    this.showFailure = false,
    this.onDismiss,
    this.inline = true,
    super.key,
  });

  final NexaVoiceController voice;

  /// Opens the full call screen (host navigation); null: the pill only
  /// shows the call.
  final VoidCallback? onOpen;

  /// True while a request of the call (a tool approval, a review) waits
  /// and no surface on screen shows it: the pill marks it and says so.
  /// Default: the client's own (`NexaVoiceController.attention`).
  final ValueListenable<bool>? attention;

  /// Also show a call that ended in an error (not one the user hung up),
  /// with "call again" and, when [onDismiss] is set, "dismiss". Off by
  /// default: inside a screen the pill simply goes when the call does.
  final bool showFailure;

  /// The user dismissed the failed call ([showFailure]).
  final VoidCallback? onDismiss;

  /// Placed inside a screen (true, the default): while it is on screen
  /// `StarSphereCallOverlay` shows no second control. The overlay's own
  /// pill passes false.
  final bool inline;

  static const double height = 56;

  /// A call that ended in an error (not by the user's hang-up, which
  /// leaves none).
  static bool callFailed(NexaVoiceState state) =>
      !state.isActive && state.error != null;

  /// The space the pill takes with its own margins.
  static const double outerHeight = height + 10;

  @override
  State<StarSphereCallPill> createState() => _StarSphereCallPillState();
}

class _StarSphereCallPillState extends State<StarSphereCallPill> {
  Timer? _tick;

  /// The agent's voice level for the small avatar (scaled to 0..1).
  final _level = ValueNotifier<double>(0);
  void _onLevels() =>
      _level.value = (widget.voice.levels.value.agent * 3.5).clamp(0.0, 1.0);

  ValueListenable<bool>? _attention;

  @override
  void initState() {
    super.initState();
    widget.voice.state.addListener(_onState);
    widget.voice.levels.addListener(_onLevels);
    _bindAttention();
    _onState();
  }

  void _bindAttention() {
    final next = widget.attention ?? widget.voice.attention;
    if (identical(next, _attention)) return;
    _attention?.removeListener(_onAttention);
    _attention = next?..addListener(_onAttention);
  }

  void _onAttention() {
    if (mounted) setState(() {});
  }

  @override
  void didUpdateWidget(StarSphereCallPill old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice) {
      old.voice.state.removeListener(_onState);
      old.voice.levels.removeListener(_onLevels);
      widget.voice.state.addListener(_onState);
      widget.voice.levels.addListener(_onLevels);
      _onState();
    }
    _bindAttention();
  }

  @override
  void dispose() {
    widget.voice.state.removeListener(_onState);
    widget.voice.levels.removeListener(_onLevels);
    _level.dispose();
    _attention?.removeListener(_onAttention);
    _tick?.cancel();
    super.dispose();
  }

  void _onState() {
    final live = widget.voice.state.value.isActive;
    if (live && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!live) {
      _tick?.cancel();
      _tick = null;
    }
    if (!mounted) return;
    // The call can end while the tree is locked (a call page ending it as
    // it unmounts): rebuild after that frame.
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// [pill] with its state as a live region of its own, outside the
  /// pill's button (whose label holds the running time).
  static Widget _announced(String message, Widget pill) => Stack(
    children: [
      PositionedDirectional(
        top: 0,
        start: 0,
        child: NexaLiveAnnouncer(
          key: const Key('star_sphere_call_pill_announcer'),
          message: message,
        ),
      ),
      pill,
    ],
  );

  String _elapsed() {
    final since = widget.voice.callStartedAt;
    final d = since == null ? Duration.zero : clock.now().difference(since);
    final mm = d.inMinutes.toString().padLeft(2, '0');
    final ss = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$mm:$ss';
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.voice.state.value;
    final failed = widget.showFailure && StarSphereCallPill.callFailed(s);
    if (!s.isActive && !failed) return const SizedBox.shrink();
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final attention = !failed && (_attention?.value ?? false);
    final weak =
        s.phase == VoiceState.reconnecting || s.phase == VoiceState.weakNetwork;
    // Design "The call pill": the accent while the call is live, ink while
    // the platform holds it, the warning tone for a weak network, the
    // error tone once it dropped.
    final (bg, fg) = failed
        ? (skin.error, skin.bg)
        : s.hold != null
        ? (skin.ink, skin.bg)
        : weak
        ? (skin.warn, skin.bg)
        : (skin.accent, skin.onAccent);
    final tint = fg.withValues(alpha: 0.2);
    final label = failed
        ? NexaVoiceCapsule.voiceErrorText(l10n, s.error!)
        : s.hold != null
        ? nexaVoiceHoldLabel(l10n, s.hold!)
        : NexaVoiceCapsule.voiceStateLabel(
            l10n,
            s.phase,
            interruptConfirmed: s.interruptConfirmed,
          );
    // What assistive technology hears: only when the kind of state
    // changes, never for the timer or for each listening / thinking /
    // speaking turn of a live call.
    final announcement = failed
        ? l10n.callControlFailed
        : attention
        ? l10n.callControlAttention
        : s.hold != null
        ? nexaVoiceHoldLabel(l10n, s.hold!)
        : switch (s.phase) {
            VoiceState.connecting => l10n.voiceStateConnecting,
            VoiceState.reconnecting => l10n.voiceStateReconnecting,
            VoiceState.weakNetwork => l10n.voiceStateWeakNetwork,
            _ when s.muted => l10n.voiceStateMuted,
            _ => l10n.callControlLive,
          };
    final canMute =
        s.phase != VoiceState.connecting && s.phase != VoiceState.reconnecting;
    // Above the host's navigator (`MaterialApp.builder`) there is no
    // `Overlay` for a tooltip: the label is given to semantics directly.
    final tooltips = Overlay.maybeOf(context) != null;
    Widget labelled(String label, VoidCallback? onPressed, Widget child) =>
        Semantics(
          container: true,
          button: true,
          enabled: onPressed != null,
          label: label,
          onTap: onPressed,
          excludeSemantics: true,
          child: child,
        );
    Widget round({
      required Key key,
      required IconData icon,
      required String tooltip,
      required Color bg,
      required Color color,
      required VoidCallback? onPressed,
      bool selected = false,
    }) {
      final button = IconButton(
        key: key,
        tooltip: tooltips ? tooltip : null,
        isSelected: selected,
        onPressed: onPressed,
        style: IconButton.styleFrom(
          fixedSize: const Size(40, 40),
          minimumSize: const Size(40, 40),
          backgroundColor: bg,
          foregroundColor: color,
          disabledBackgroundColor: bg,
          disabledForegroundColor: color.withValues(alpha: 0.5),
          tapTargetSize: MaterialTapTargetSize.padded,
        ),
        icon: Icon(icon, size: 20),
      );
      if (tooltips) return button;
      // One node per button: its name, its state and its tap.
      return Semantics(
        container: true,
        button: true,
        enabled: onPressed != null,
        selected: selected ? true : null,
        label: tooltip,
        onTap: onPressed,
        excludeSemantics: true,
        child: button,
      );
    }

    // A text action on the pill ("Call again", "Resume"): 36 px, the
    // pill's colour at 20 %.
    Widget chip({
      required Key key,
      required String text,
      required VoidCallback onPressed,
    }) => labelled(
      text,
      onPressed,
      MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: Material(
          key: key,
          color: tint,
          shape: const StadiumBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onPressed,
            child: Container(
              height: 36,
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 14),
              child: Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
            ),
          ),
        ),
      ),
    );

    final resume = !failed && s.hold == NexaVoiceHold.otherApp;
    final pill = Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: _announced(
        announcement,
        DecoratedBox(
          decoration: ShapeDecoration(
            shape: const StadiumBorder(),
            shadows: [
              BoxShadow(
                color: skin.shadow,
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: Material(
            key: const Key('star_sphere_call_pill'),
            color: bg,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: widget.onOpen,
              child: SizedBox(
                height: StarSphereCallPill.height,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      Semantics(
                        button: widget.onOpen != null,
                        label: l10n.callPillOpen,
                        child: SizedBox(
                          width: 40,
                          height: 40,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: tint,
                                  shape: BoxShape.circle,
                                ),
                                // A live call: the agent itself, small (the
                                // design's avatar inline in the call bar).
                                child:
                                    !failed &&
                                        !attention &&
                                        s.hold == null &&
                                        !weak &&
                                        !s.muted
                                    ? ClipOval(
                                        child: AgentBuddy(
                                          key: const Key(
                                            'star_sphere_call_pill_buddy',
                                          ),
                                          size: 40,
                                          showShadow: false,
                                          level: _level,
                                          colors: AgentBuddyColors.fromMain(
                                            skin.accent,
                                          ),
                                          state: switch (s.phase) {
                                            VoiceState.aiSpeaking =>
                                              AgentBuddyState.speak,
                                            VoiceState.transcribing ||
                                            VoiceState.thinking ||
                                            VoiceState.modelBusy ||
                                            VoiceState.connecting =>
                                              AgentBuddyState.think,
                                            _ => AgentBuddyState.listen,
                                          },
                                        ),
                                      )
                                    : Icon(
                                        failed
                                            ? Icons.call_end_rounded
                                            : attention
                                            ? Icons.description_outlined
                                            : s.hold != null
                                            ? Icons.call_rounded
                                            : weak
                                            ? Icons.wifi_rounded
                                            : Icons.mic_off_rounded,
                                        size: 20,
                                        color: fg,
                                      ),
                              ),
                              if (attention)
                                PositionedDirectional(
                                  top: -1,
                                  end: -1,
                                  child: Container(
                                    key: const Key(
                                      'star_sphere_call_pill_attention',
                                    ),
                                    width: 14,
                                    height: 14,
                                    decoration: BoxDecoration(
                                      color: skin.error,
                                      shape: BoxShape.circle,
                                      border: Border.all(color: bg, width: 2),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        // Two lines in a fixed 56 px pill: text grows to
                        // 130 % at most, so large text never overflows it.
                        child: MediaQuery.withClampedTextScaling(
                          maxScaleFactor: 1.3,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                label,
                                key: const Key('star_sphere_call_pill_state'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 14,
                                  height: 1.35,
                                  fontWeight: FontWeight.w700,
                                  color: fg,
                                ),
                              ),
                              Text(
                                failed
                                    ? l10n.callControlFailed
                                    : attention
                                    ? l10n.callControlAttention
                                    : l10n.callPillLabel(_elapsed()),
                                key: const Key('star_sphere_call_pill_time'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  height: 1.33,
                                  color: fg.withValues(alpha: 0.85),
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      if (failed) ...[
                        chip(
                          key: const Key('star_sphere_call_pill_retry'),
                          text: l10n.callControlRetry,
                          onPressed: () => unawaited(widget.voice.start()),
                        ),
                        if (widget.onDismiss != null) ...[
                          const SizedBox(width: 4),
                          round(
                            key: const Key('star_sphere_call_pill_dismiss'),
                            icon: Icons.close_rounded,
                            tooltip: l10n.callControlDismiss,
                            bg: tint,
                            color: fg,
                            onPressed: widget.onDismiss,
                          ),
                        ],
                      ] else ...[
                        if (resume)
                          chip(
                            key: const Key('star_sphere_call_pill_resume'),
                            text: l10n.voiceResume,
                            onPressed: () =>
                                unawaited(widget.voice.resumeAudio()),
                          )
                        else
                          round(
                            key: const Key('star_sphere_call_pill_mute'),
                            icon: s.muted
                                ? Icons.mic_off_rounded
                                : Icons.mic_rounded,
                            tooltip: s.muted
                                ? l10n.semanticsUnmuteButton
                                : l10n.semanticsMuteButton,
                            selected: s.muted,
                            // Muted: the button inverted.
                            bg: s.muted ? fg : tint,
                            color: s.muted ? bg : fg,
                            onPressed: canMute ? widget.voice.toggleMute : null,
                          ),
                        const SizedBox(width: 4),
                        round(
                          key: const Key('star_sphere_call_pill_end'),
                          icon: Icons.call_end_rounded,
                          tooltip: l10n.semanticsEndCallButton,
                          bg: StarSphereCallColors.endCall,
                          color: StarSphereCallColors.onEndCall,
                          onPressed: () => unawaited(widget.voice.end()),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    if (!widget.inline) return pill;
    return StarSphereCallSurface(
      voice: widget.voice,
      kind: StarSphereCallSurfaceKind.control,
      child: pill,
    );
  }
}

/// The call screen's top bar (design "The call screen, top to bottom"):
/// the assistant's name and "Call · 02:14" centred, and at the start
/// either "Chat ⌄" ([onOpenChat]: back to the conversation, the call goes
/// on) or, over the lock screen ([locked]), a "Locked" badge.
///
/// The time is the call's own (`NexaVoiceController.callStartedAt`, as on
/// the call pill), so it does not restart when the screen is reopened.
class StarSphereCallTopBar extends StatefulWidget
    implements PreferredSizeWidget {
  const StarSphereCallTopBar({
    required this.voice,
    this.title,
    this.onOpenChat,
    this.locked = false,
    this.onUnlock,
    super.key,
  });

  final NexaVoiceController voice;

  /// The assistant's (or caller's) name; null shows the time line only.
  final String? title;

  /// "Chat ⌄": opens the conversation with the call still running.
  final VoidCallback? onOpenChat;

  /// Over the lock screen: a "Locked" badge instead of "Chat".
  final bool locked;

  /// Tapping the "Locked" badge asks for the unlock.
  final VoidCallback? onUnlock;

  static const double height = 64;

  @override
  Size get preferredSize => const Size.fromHeight(height);

  @override
  State<StarSphereCallTopBar> createState() => _StarSphereCallTopBarState();
}

class _StarSphereCallTopBarState extends State<StarSphereCallTopBar> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    widget.voice.state.addListener(_onState);
    _onState();
  }

  @override
  void didUpdateWidget(StarSphereCallTopBar old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice) {
      old.voice.state.removeListener(_onState);
      widget.voice.state.addListener(_onState);
      _onState();
    }
  }

  @override
  void dispose() {
    widget.voice.state.removeListener(_onState);
    _tick?.cancel();
    super.dispose();
  }

  void _onState() {
    final live = widget.voice.state.value.isActive;
    if (live && _tick == null) {
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } else if (!live) {
      _tick?.cancel();
      _tick = null;
    }
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final skin = StarSphereSkin.of(context);
    final since = widget.voice.callStartedAt;
    final d = since == null ? Duration.zero : clock.now().difference(since);
    final time =
        '${d.inMinutes.toString().padLeft(2, '0')}:'
        '${(d.inSeconds % 60).toString().padLeft(2, '0')}';
    Widget badge({
      required Key key,
      required String text,
      required IconData icon,
      required VoidCallback? onTap,
    }) => Material(
      key: key,
      color: skin.surface2,
      shape: const StadiumBorder(),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 18, color: skin.ink),
              const SizedBox(width: 6),
              Text(
                text,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                  color: skin.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
    final leading = widget.locked
        ? badge(
            key: const Key('star_sphere_call_top_bar_locked'),
            text: l10n.callLockedBadge,
            icon: Icons.lock_outline_rounded,
            onTap: widget.onUnlock,
          )
        : widget.onOpenChat == null
        ? null
        : badge(
            key: const Key('star_sphere_call_top_bar_chat'),
            text: l10n.assistantBackToChat,
            icon: Icons.keyboard_arrow_down_rounded,
            onTap: widget.onOpenChat,
          );
    return Material(
      type: MaterialType.transparency,
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          key: const Key('star_sphere_call_top_bar'),
          height: StarSphereCallTopBar.height,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
            child: MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: NavigationToolbar(
                leading: leading,
                middleSpacing: 8,
                middle: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (widget.title case final title?)
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: skin.ink,
                        ),
                      ),
                    Text(
                      l10n.callPillLabel(time),
                      key: const Key('star_sphere_call_top_bar_time'),
                      maxLines: 1,
                      style: TextStyle(
                        fontSize: 12,
                        color: skin.muted,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
