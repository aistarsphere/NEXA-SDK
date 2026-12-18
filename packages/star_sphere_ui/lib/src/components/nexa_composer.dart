import 'package:flutter/material.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/components/nexa_rich_text.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_composer.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_recorder.dart';
import 'package:star_sphere_ui/src/theme/nexa_motion.dart';
import 'package:star_sphere_ui/src/theme/star_sphere_skin.dart';

/// Message input with a send/stop action button.
///
/// Design (NEXA Assistant Phone): a 52 dp pill field with an optional
/// in-field voice button, and a separate 52 dp round send button that turns
/// into a squarer inverse "stop" button while a reply is generating.
class NexaComposer extends StatefulWidget {
  const NexaComposer({
    required this.onSend,
    this.onStop,
    this.onVoice,
    this.onAttach,
    this.enabled = true,
    this.isGenerating = false,
    this.controller,
    this.focusNode,
    this.micBusy = false,
    this.voiceMessage,
    super.key,
  });

  /// Voice-message mode (`chat.voice_messages`): with an empty field the
  /// action is a microphone (tap to record, hold for hold mode); recording
  /// and the preview replace the field. Null (the default, and whenever the
  /// session was not granted `voiceMessages`): the text composer only.
  final NexaComposerVoice? voiceMessage;

  /// A live call holds the microphone (design "Compact call over chat"):
  /// the hint says so and the voice button is disabled with that label.
  /// Typing stays available.
  final bool micBusy;

  /// Called with trimmed, non-empty text.
  final ValueChanged<String> onSend;

  /// Called when the user taps stop while [isGenerating].
  final VoidCallback? onStop;

  /// When set, a voice button inside the field starts a live voice
  /// conversation (the host decides how to present it).
  final VoidCallback? onVoice;

  /// When set, an attach button before the field opens the host/SDK
  /// attachment menu (photo, library, location).
  final VoidCallback? onAttach;

  /// Whether input is accepted.
  final bool enabled;

  /// Shows the stop button instead of send.
  final bool isGenerating;

  final TextEditingController? controller;
  final FocusNode? focusNode;

  @override
  State<NexaComposer> createState() => _NexaComposerState();
}

class _NexaComposerState extends State<NexaComposer> {
  late final TextEditingController _controller =
      widget.controller ?? TextEditingController();
  late final FocusNode _focusNode = widget.focusNode ?? FocusNode();

  @override
  void dispose() {
    if (widget.controller == null) _controller.dispose();
    if (widget.focusNode == null) _focusNode.dispose();
    super.dispose();
  }

  void _submit() {
    final text = _controller.text.trim();
    if (text.isEmpty || !widget.enabled) return;
    widget.onSend(text);
    _controller.clear();
    _focusNode.requestFocus();
  }

  /// The pill text field with the optional in-field live-voice button.
  Widget _field(
    BuildContext context,
    TextEditingValue value, {
    double endInset = 0,
  }) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final duration = NexaMotion.of(context, NexaMotion.medium);
    return AnimatedOpacity(
      duration: duration,
      opacity: widget.enabled ? 1 : 0.5,
      child: Container(
        constraints: const BoxConstraints(minHeight: 48),
        padding: EdgeInsetsDirectional.only(start: 18, end: 18 + endInset),
        decoration: BoxDecoration(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(24),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: TextField(
                key: const Key('nexa_composer_field'),
                controller: _controller,
                focusNode: _focusNode,
                enabled: widget.enabled,
                minLines: 1,
                maxLines: 5,
                textInputAction: TextInputAction.send,
                textDirection: nexaTextDirectionOf(value.text),
                onSubmitted: (_) => _submit(),
                style: theme.textTheme.bodyLarge,
                decoration: InputDecoration(
                  hintText: widget.micBusy
                      ? l10n.composerMicBusy
                      : l10n.composerHint,
                  filled: false,
                  isDense: true,
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  disabledBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The round "+" before the field.
  Widget _attach(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: _RoundAction(
        key: const Key('nexa_composer_attach'),
        tooltip: l10n.attachButton,
        onPressed: widget.enabled ? widget.onAttach : null,
        radius: 24,
        size: 48,
        background: scheme.surfaceContainerHigh,
        foreground: scheme.onSurface,
        icon: Icons.add_rounded,
      ),
    );
  }

  /// Stop while a reply is generating, send with text, else "Talk" (live
  /// voice) when the host offers it; null: nothing at the end.
  Widget? _endAction(BuildContext context, {required bool hasText}) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final canSend = widget.enabled && hasText;
    if (widget.isGenerating) {
      return _RoundAction(
        key: const Key('nexa_composer_stop'),
        tooltip: l10n.semanticsStopButton,
        onPressed: widget.onStop,
        radius: 18,
        background: scheme.inverseSurface,
        foreground: scheme.onInverseSurface,
        icon: Icons.stop_rounded,
      );
    }
    if (hasText || widget.onVoice == null) {
      return _RoundAction(
        key: const Key('nexa_composer_send'),
        tooltip: l10n.semanticsSendButton,
        onPressed: canSend ? _submit : null,
        radius: 24,
        size: 48,
        background: canSend ? scheme.primary : scheme.surfaceContainerHigh,
        foreground: canSend ? scheme.onPrimary : scheme.onSurfaceVariant,
        icon: Icons.arrow_upward_rounded,
      );
    }
    final on = widget.enabled && !widget.micBusy;
    final fill = Theme.of(context).extension<StarSphereSkin>()?.accentFill;
    // Large text: the icon alone keeps the field usable.
    final compact = MediaQuery.textScalerOf(context).scale(15) > 20;
    return Semantics(
      button: true,
      enabled: on,
      label: widget.micBusy ? l10n.composerMicBusy : l10n.composerLiveVoice,
      excludeSemantics: true,
      child: Material(
        color: on && fill != null
            ? Colors.transparent
            : on
            ? scheme.primary
            : scheme.surfaceContainerHigh,
        shape: const StadiumBorder(),
        child: Ink(
          // Glass: the logo's copper gradient (`--acG`).
          decoration: on && fill != null
              ? ShapeDecoration(shape: const StadiumBorder(), gradient: fill)
              : null,
          child: InkWell(
            key: const Key('nexa_composer_voice'),
            customBorder: const StadiumBorder(),
            onTap: on ? widget.onVoice : null,
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: compact ? 14 : 16),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      widget.micBusy
                          ? Icons.mic_off_rounded
                          : Icons.graphic_eq_rounded,
                      size: 20,
                      color: on ? scheme.onPrimary : scheme.onSurfaceVariant,
                    ),
                    if (!compact) ...[
                      const SizedBox(width: 6),
                      Text(
                        l10n.composerTalk,
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: on
                              ? scheme.onPrimary
                              : scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.voiceMessage case final voice?) {
      return _buildVoice(context, voice);
    }
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
        child: ValueListenableBuilder<TextEditingValue>(
          valueListenable: _controller,
          builder: (context, value, _) {
            final end = _endAction(
              context,
              hasText: value.text.trim().isNotEmpty,
            );
            return Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (widget.onAttach != null) _attach(context),
                Expanded(child: _field(context, value)),
                if (end != null) ...[const SizedBox(width: 8), end],
              ],
            );
          },
        ),
      ),
    );
  }

  /// Voice-message mode: the field, hold bar, recorder bar or preview in
  /// one slot (morph 200 ms; reduced motion: a 120 ms fade), notices above.
  Widget _buildVoice(BuildContext context, NexaComposerVoice voice) {
    final reduced = NexaMotion.reduced(context);
    final morph = Duration(milliseconds: reduced ? 120 : 200);
    return ListenableBuilder(
      listenable: voice.controller,
      builder: (context, _) {
        final c = voice.controller;
        final phase = c.phase;
        final holdMode =
            c.holding &&
            (phase == NexaVoiceRecorderPhase.starting ||
                phase == NexaVoiceRecorderPhase.recording);
        final barMode =
            !holdMode &&
            (phase == NexaVoiceRecorderPhase.recording ||
                phase == NexaVoiceRecorderPhase.finishing ||
                phase == NexaVoiceRecorderPhase.starting);
        final preview = phase == NexaVoiceRecorderPhase.preview;
        Widget slot;
        if (barMode) {
          slot = NexaVoiceRecorderBar(voice: voice);
        } else if (preview) {
          slot = NexaVoicePreviewBar(voice: voice, canSend: widget.enabled);
        } else {
          slot = LayoutBuilder(
            key: const ValueKey('nexa_composer_text_row'),
            builder: (context, box) => ValueListenableBuilder<TextEditingValue>(
              valueListenable: _controller,
              builder: (context, value, _) {
                final hasText = value.text.trim().isNotEmpty;
                final end = holdMode
                    ? null
                    : (hasText || widget.isGenerating || widget.onVoice != null)
                    ? _endAction(context, hasText: hasText)
                    : null;
                final showMic = !hasText;
                // In the field when "Talk" holds the end (fixed for the
                // whole hold, so the long press is never interrupted).
                final micInField = widget.onVoice != null;
                // The microphone keeps its place (and its long press) while
                // the field turns into the hold bar under it.
                final mic = Stack(
                  key: const ValueKey('nexa_composer_mic_slot'),
                  clipBehavior: Clip.none,
                  alignment: Alignment.bottomCenter,
                  children: [
                    NexaVoiceMicButton(
                      key: const Key('nexa_composer_mic'),
                      voice: voice,
                      enabled: widget.enabled || holdMode,
                      busy: widget.micBusy,
                      inField: micInField,
                      barWidth: box.maxWidth - 60,
                    ),
                    if (holdMode)
                      Positioned(
                        bottom: 72,
                        child: NexaVoiceLockHint(
                          progress: c.lockProgress,
                          onLock: () => c.holdMove(
                            towardStart: 0,
                            up: NexaVoiceRecorderController.lockDistance,
                          ),
                        ),
                      ),
                  ],
                );
                return Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (widget.onAttach != null && !holdMode) _attach(context),
                    Expanded(
                      key: const ValueKey('nexa_composer_middle'),
                      child: Stack(
                        clipBehavior: Clip.none,
                        alignment: AlignmentDirectional.bottomEnd,
                        children: [
                          AnimatedSwitcher(
                            duration: morph,
                            child: holdMode
                                ? NexaVoiceHoldBar(voice: voice)
                                : _field(
                                    context,
                                    value,
                                    endInset: showMic && micInField ? 32 : 0,
                                  ),
                          ),
                          if (showMic && micInField)
                            PositionedDirectional(
                              end: holdMode ? -4 : 2,
                              bottom: holdMode ? -6 : 2,
                              child: mic,
                            ),
                        ],
                      ),
                    ),
                    if (end != null) ...[const SizedBox(width: 8), end],
                    if (!micInField && showMic) ...[
                      const SizedBox(width: 8),
                      mic,
                    ],
                  ],
                );
              },
            ),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            NexaVoiceNoticeBanner(voice: voice),
            SafeArea(
              top: false,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 6, 12, 10),
                child: AnimatedSwitcher(
                  duration: morph,
                  switchInCurve: NexaMotion.standard,
                  switchOutCurve: NexaMotion.standard,
                  // A fade (no clipping size transition): the lock above a
                  // held microphone paints outside the row.
                  transitionBuilder: (child, a) =>
                      FadeTransition(opacity: a, child: child),
                  // Field ↔ hold bar keep the microphone's element (its
                  // long-press gesture continues), so they share a key.
                  child: KeyedSubtree(
                    key: ValueKey(
                      barMode
                          ? 'bar'
                          : preview
                          ? 'preview'
                          : 'text',
                    ),
                    child: slot,
                  ),
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// 52 dp square-ish action whose corner radius and colours animate between
/// states (Material 3 Expressive shape morph).
class _RoundAction extends StatelessWidget {
  const _RoundAction({
    required this.tooltip,
    required this.onPressed,
    required this.radius,
    required this.background,
    required this.foreground,
    required this.icon,
    this.size = 52,
    super.key,
  });

  final double size;
  final String tooltip;
  final VoidCallback? onPressed;
  final double radius;
  final Color background;
  final Color foreground;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    final duration = NexaMotion.of(context, NexaMotion.medium);
    return Semantics(
      button: true,
      enabled: onPressed != null,
      label: tooltip,
      excludeSemantics: true,
      child: Tooltip(
        message: tooltip,
        child: AnimatedContainer(
          duration: duration,
          curve: NexaMotion.emphasized,
          width: size,
          height: size,
          decoration: BoxDecoration(
            color: background,
            borderRadius: BorderRadius.circular(radius),
          ),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              borderRadius: BorderRadius.circular(radius),
              onTap: onPressed,
              child: Icon(icon, color: foreground),
            ),
          ),
        ),
      ),
    );
  }
}
