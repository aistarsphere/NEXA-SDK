import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The live call over another screen (design "Compact call over chat"): a
/// 56 px pill with the call's state and time, mute and end one tap away.
/// Tapping the pill ([onOpen]) returns to the full call screen. Shown only
/// while a call is active; nothing otherwise.
class StarSphereCallPill extends StatefulWidget {
  const StarSphereCallPill({required this.voice, this.onOpen, super.key});

  final NexaVoiceController voice;

  /// Opens the full call screen (host navigation); null: the pill only
  /// shows the call.
  final VoidCallback? onOpen;

  static const double height = 56;

  @override
  State<StarSphereCallPill> createState() => _StarSphereCallPillState();
}

class _StarSphereCallPillState extends State<StarSphereCallPill> {
  Timer? _tick;

  @override
  void initState() {
    super.initState();
    widget.voice.state.addListener(_onState);
    _onState();
  }

  @override
  void didUpdateWidget(StarSphereCallPill old) {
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
    if (!s.isActive) return const SizedBox.shrink();
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final fg = scheme.onInverseSurface;
    final label = s.hold != null
        ? nexaVoiceHoldLabel(l10n, s.hold!)
        : NexaVoiceCapsule.voiceStateLabel(
            l10n,
            s.phase,
            interruptConfirmed: s.interruptConfirmed,
          );
    final canMute =
        s.phase != VoiceState.connecting && s.phase != VoiceState.reconnecting;
    Widget round({
      required Key key,
      required IconData icon,
      required String tooltip,
      required Color bg,
      required Color color,
      required VoidCallback? onPressed,
      bool selected = false,
    }) => IconButton(
      key: key,
      tooltip: tooltip,
      isSelected: selected,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        fixedSize: const Size(40, 40),
        minimumSize: const Size(40, 40),
        backgroundColor: bg,
        foregroundColor: color,
        disabledBackgroundColor: bg,
        tapTargetSize: MaterialTapTargetSize.padded,
      ),
      icon: Icon(icon, size: 20),
    );
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 6),
      child: Material(
        key: const Key('star_sphere_call_pill'),
        color: scheme.inverseSurface,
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
                    child: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: scheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        Icons.graphic_eq_rounded,
                        size: 20,
                        color: scheme.onPrimary,
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    // Two lines in a fixed 56 px pill: text grows to 130 %
                    // at most, so large text never overflows it.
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
                            style: theme.textTheme.labelLarge?.copyWith(
                              color: fg,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Text(
                            l10n.callPillLabel(_elapsed()),
                            key: const Key('star_sphere_call_pill_time'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: fg.withValues(alpha: 0.8),
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  round(
                    key: const Key('star_sphere_call_pill_mute'),
                    icon: s.muted ? Icons.mic_off_rounded : Icons.mic_rounded,
                    tooltip: s.muted
                        ? l10n.semanticsUnmuteButton
                        : l10n.semanticsMuteButton,
                    selected: s.muted,
                    bg: s.muted
                        ? scheme.errorContainer
                        : fg.withValues(alpha: 0.18),
                    color: s.muted ? scheme.onErrorContainer : fg,
                    onPressed: canMute ? widget.voice.toggleMute : null,
                  ),
                  const SizedBox(width: 4),
                  round(
                    key: const Key('star_sphere_call_pill_end'),
                    icon: Icons.call_end_rounded,
                    tooltip: l10n.semanticsEndCallButton,
                    bg: const Color(0xFFC4342B),
                    color: Colors.white,
                    onPressed: () => unawaited(widget.voice.end()),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
