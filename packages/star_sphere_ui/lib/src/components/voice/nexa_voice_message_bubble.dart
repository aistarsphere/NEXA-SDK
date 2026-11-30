import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_ui/l10n/generated/nexa_localizations.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_composer.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_playback.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_style.dart';
import 'package:star_sphere_ui/src/components/voice/nexa_voice_waveform.dart';
import 'package:star_sphere_ui/src/theme/mocha_palette.dart';
import 'package:star_sphere_ui/src/theme/nexa_colors.dart';
import 'package:star_sphere_ui/src/theme/nexa_motion.dart';

/// A user's voice message in the timeline (design `VoiceMessageBubble`):
/// same side, tint, corner and chronology as a typed message. The audio is
/// the message; the transcript annotates it on demand and never replaces
/// it.
///
/// * Audio row, always LTR: ▶/❚❚ (40 px) · 30-bar waveform (tap / drag
///   to seek) · duration (elapsed and a 1× / 1.5× / 2× chip while playing).
/// * Meta row: transcript toggle · status · time (wraps at large text).
/// * States: uploading (ring, ✕ cancels), waiting for the network,
///   sending, sent ✓, transcribing, transcribed, failed ↻ (upload / send /
///   transcript), audio unavailable (deleted: ▶ disabled, transcript
///   readable).
class NexaVoiceMessageBubble extends StatefulWidget {
  const NexaVoiceMessageBubble({
    required this.message,
    this.playback,
    this.onRetry,
    this.onCancelUpload,
    this.onDelete,
    this.style,
    this.animateIn = false,
    this.playDisabledReason,
    super.key,
  });

  /// A user message with [ChatMessage.voice].
  final ChatMessage message;

  /// The chat's single player (null: not playable here).
  final NexaVoicePlayback? playback;

  /// Retry: upload, send, or the transcript (same recording, new key).
  final VoidCallback? onRetry;

  /// ✕ on the upload ring: cancel the upload and remove the bubble.
  final VoidCallback? onCancelUpload;

  /// Delete an unsent message (long press on a failed one).
  final VoidCallback? onDelete;
  final NexaVoiceMessageStyle? style;

  /// Enter from the composer (280 ms emphasized-decelerate).
  final bool animateIn;

  /// Non-null: Play is disabled for this reason (shown as the tooltip and
  /// read by screen readers), for example during a live call. Pause still
  /// works.
  final String? playDisabledReason;

  @override
  State<NexaVoiceMessageBubble> createState() => _NexaVoiceMessageBubbleState();
}

class _NexaVoiceMessageBubbleState extends State<NexaVoiceMessageBubble> {
  bool _expanded = false;
  bool _showAll = false;
  bool _wasPlaying = false;
  String? _announcement;

  /// The player state this bubble last looked at (see [_onPlayback]).
  NexaVoicePlaybackState? _seen;

  VoiceMessagePart get _voice => widget.message.voice!;

  String get _id => _voice.localId ?? _voice.assetId ?? widget.message.id.value;

  NexaVoiceSource get _source => NexaVoiceSource(
    id: _id,
    localPath: _voice.localPath,
    assetId: _voice.assetId,
    duration: _voice.duration,
  );

  @override
  void initState() {
    super.initState();
    widget.playback?.addListener(_onPlayback);
    _seen = widget.playback?.value;
  }

  @override
  void didUpdateWidget(NexaVoiceMessageBubble old) {
    super.didUpdateWidget(old);
    if (old.playback != widget.playback) {
      old.playback?.removeListener(_onPlayback);
      widget.playback?.addListener(_onPlayback);
      _seen = widget.playback?.value;
    }
  }

  @override
  void dispose() {
    widget.playback?.removeListener(_onPlayback);
    super.dispose();
  }

  /// The one player of the chat changed. This bubble rebuilds only when the
  /// change concerns it (it is, or just stopped being, the loaded recording,
  /// or its unavailable / failed mark changed), not on every position tick
  /// of another message. Position announced when this message pauses.
  void _onPlayback() {
    final p = widget.playback?.value;
    if (p == null || !mounted) return;
    final before = _seen;
    _seen = p;
    final active = p.isActive(_id);
    final playing = active && p.playing;
    final concerned =
        active ||
        before == null ||
        before.isActive(_id) ||
        before.unavailable.contains(_id) != p.unavailable.contains(_id) ||
        before.failed.contains(_id) != p.failed.contains(_id);
    final paused = _wasPlaying && !playing && active;
    _wasPlaying = playing;
    if (!concerned) return;
    setState(() {
      if (paused) {
        final l10n = NexaLocalizations.of(context);
        _announcement = l10n.vmPausedAt(nexaVoiceClock(p.position));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final body = _bubble(context, widget.playback?.value);
    if (!widget.animateIn) return body;
    final reduced = NexaMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: Duration(milliseconds: reduced ? 120 : 280),
      curve: reduced ? Curves.linear : NexaMotion.emphasizedDecelerate,
      builder: (context, t, child) => Opacity(
        opacity: t,
        child: reduced
            ? child
            : Transform.translate(
                offset: Offset(0, 16 * (1 - t)),
                child: child,
              ),
      ),
      child: body,
    );
  }

  Widget _bubble(BuildContext context, NexaVoicePlaybackState? p) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final colors = NexaColors.of(context);
    final style = widget.style ?? NexaVoiceMessageStyle.of(context);
    final m = widget.message;
    final v = _voice;
    final ink = colors.onUserBubble;
    final accent = style.accent ?? ink;
    final screen = MediaQuery.sizeOf(context).width;
    final width = style.voiceBubbleWidth.clamp(
      0.0,
      screen * style.maxBubbleFraction,
    );
    final large = MediaQuery.textScalerOf(context).scale(10) >= 16;
    final bars = large ? style.compactWaveformBars : style.waveformBars;

    final active = p != null && p.isActive(_id);
    final playing = active && p.playing;
    final unavailable = v.deleted || (p?.unavailable.contains(_id) ?? false);
    final playFailed = p?.failed.contains(_id) ?? false;
    final uploading = v.uploadPhase == VoiceUploadPhase.uploading;
    final sendFailed = m.status == MessageStatus.failed;
    final total = active && p.duration > Duration.zero
        ? p.duration
        : v.duration;
    final position = active ? p.position : Duration.zero;
    final progress = total.inMilliseconds == 0
        ? 0.0
        : (position.inMilliseconds / total.inMilliseconds).clamp(0.0, 1.0);
    final canPlay = widget.playback != null && v.playable && !unavailable;
    final peaks = v.peaks.isNotEmpty
        ? v.peaks
        : widget.playback?.peaksFor(_id) ?? const <double>[];

    // ▶ / ring ✕ / ↻
    final Widget lead;
    if (uploading) {
      lead = _UploadRing(
        progress: v.uploadProgress,
        color: accent,
        onCancel: widget.onCancelUpload,
        tooltip: l10n.vmCancelUpload,
      );
    } else if (sendFailed && m.retryable && widget.onRetry != null) {
      lead = _RetryButton(
        color: _errorOnBubble(theme, colors.onUserBubble),
        background: theme.colorScheme.surface,
        tooltip: l10n.vmRetry,
        onPressed: widget.onRetry!,
      );
    } else {
      final blocked = widget.playDisabledReason != null && !playing;
      final button = NexaVoicePlayButton(
        key: Key('nexa_voice_play_$_id'),
        playing: playing,
        background: accent,
        foreground: colors.userBubble,
        onPressed: canPlay && !blocked
            ? () => unawaited(widget.playback!.toggle(_source))
            : null,
      );
      lead = blocked && canPlay
          ? Tooltip(
              message: widget.playDisabledReason,
              triggerMode: TooltipTriggerMode.tap,
              child: Semantics(
                hint: widget.playDisabledReason,
                child: Opacity(opacity: 0.5, child: button),
              ),
            )
          : button;
    }

    final clockStyle = theme.textTheme.labelMedium?.copyWith(
      color: ink.withValues(alpha: 0.8),
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    final audioRow = Directionality(
      textDirection: TextDirection.ltr,
      child: Row(
        children: [
          AnimatedSwitcher(
            duration: Duration(
              milliseconds: NexaMotion.reduced(context) ? 120 : 150,
            ),
            child: KeyedSubtree(
              key: ValueKey('${uploading}_${sendFailed}_$playing'),
              child: lead,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: NexaVoiceWaveform(
                  key: Key('nexa_voice_waveform_$_id'),
                  peaks: peaks,
                  bars: bars,
                  progress: progress,
                  playedColor: accent,
                  color: accent.withValues(alpha: 0.32),
                  semanticsLabel: l10n.vmPosition,
                  semanticsValue: nexaVoiceClock(position),
                  onSeek: canPlay && !uploading
                      ? (f) => unawaited(widget.playback!.seek(_source, f))
                      : null,
                ),
              ),
            ),
          ),
          const SizedBox(width: 6),
          if (active && (playing || position > Duration.zero))
            _SpeedChip(
              speed: p.speed,
              color: ink,
              onPressed: () => unawaited(widget.playback!.cycleSpeed()),
            )
          else
            Text(
              nexaVoiceClock(total),
              key: Key('nexa_voice_duration_$_id'),
              style: clockStyle,
            ),
        ],
      ),
    );

    final metaStyle = theme.textTheme.labelSmall?.copyWith(
      fontSize: 12,
      color: ink.withValues(alpha: 0.78),
    );
    final meta = _meta(
      context,
      l10n,
      metaStyle,
      ink,
      position: position,
      showElapsed: active && (playing || position > Duration.zero),
      unavailable: unavailable,
      playFailed: playFailed,
    );

    final showPanel = _expanded;
    final bubble = Container(
      key: Key('nexa_voice_bubble_$_id'),
      width: width,
      padding: const EdgeInsetsDirectional.fromSTEB(8, 8, 10, 6),
      decoration: BoxDecoration(
        color: colors.userBubble,
        borderRadius: const BorderRadiusDirectional.only(
          topStart: Radius.circular(20),
          topEnd: Radius.circular(20),
          bottomStart: Radius.circular(20),
          bottomEnd: Radius.circular(6),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          audioRow,
          const SizedBox(height: 2),
          Padding(
            padding: const EdgeInsetsDirectional.only(start: 4, end: 2),
            child: meta,
          ),
          AnimatedSize(
            duration: Duration(
              milliseconds: NexaMotion.reduced(context) ? 120 : 200,
            ),
            curve: NexaMotion.standard,
            alignment: AlignmentDirectional.topStart,
            child: showPanel
                ? _TranscriptPanel(
                    voice: v,
                    text: m.text,
                    ink: ink,
                    showAll: _showAll,
                    onShowAll: () => setState(() => _showAll = !_showAll),
                  )
                : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );

    final retryHint = sendFailed && m.retryable && widget.onRetry != null
        ? Padding(
            padding: const EdgeInsetsDirectional.only(top: 4, end: 4),
            child: InkWell(
              key: Key('nexa_voice_tap_to_retry_$_id'),
              onTap: widget.onRetry,
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 44),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      l10n.vmTapToRetry,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: _errorOnBubble(theme, colors.onUserBubble),
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.refresh_rounded,
                      size: 16,
                      color: _errorOnBubble(theme, colors.onUserBubble),
                    ),
                  ],
                ),
              ),
            ),
          )
        : null;

    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.end,
        mainAxisSize: MainAxisSize.min,
        children: [
          Semantics(
            container: true,
            explicitChildNodes: true,
            label: l10n.vmMessageLabel(nexaVoiceClock(v.duration)),
            child: GestureDetector(
              onLongPress: widget.onDelete == null || !sendFailed
                  ? null
                  : () => _confirmDelete(context, l10n),
              child: bubble,
            ),
          ),
          ?retryHint,
          if (_announcement case final a?)
            Semantics(
              liveRegion: true,
              label: a,
              child: const SizedBox.shrink(),
            ),
        ],
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    NexaLocalizations l10n,
  ) async {
    final delete = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListTile(
          key: const Key('nexa_voice_delete_unsent'),
          leading: const Icon(Icons.delete_outline_rounded),
          title: Text(l10n.vmDelete),
          onTap: () => Navigator.pop(context, true),
        ),
      ),
    );
    if (delete == true) widget.onDelete?.call();
  }

  Widget _meta(
    BuildContext context,
    NexaLocalizations l10n,
    TextStyle? style,
    Color ink, {
    required Duration position,
    required bool showElapsed,
    required bool unavailable,
    required bool playFailed,
  }) {
    final theme = Theme.of(context);
    final colors = NexaColors.of(context);
    final m = widget.message;
    final v = _voice;
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(m.createdAt.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final error = _errorOnBubble(theme, ink);

    // Start side: the transcript toggle, or what the message is waiting for.
    Widget? start;
    var key = 'none';
    if (m.status == MessageStatus.failed) {
      key = 'not_sent';
      final reason = switch (m.errorCode) {
        VoiceMessageErrorCodes.tooLong => l10n.vmTooLong,
        VoiceMessageErrorCodes.tooLarge => l10n.vmTooLarge,
        VoiceMessageErrorCodes.formatUnsupported ||
        VoiceMessageErrorCodes.notAudio => l10n.vmFormatUnsupported,
        'capability_not_granted' => l10n.vmUnavailable,
        _ => l10n.vmNotSent,
      };
      start = _MetaLabel(
        icon: Icons.warning_amber_rounded,
        text: reason,
        style: style?.copyWith(color: error, fontWeight: FontWeight.w600),
      );
    } else if (v.uploadPhase == VoiceUploadPhase.uploading) {
      key = 'uploading';
      start = Text(
        l10n.vmUploading((v.uploadProgress * 100).round()),
        style: style?.copyWith(
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      );
    } else if (v.uploadPhase == VoiceUploadPhase.waitingNetwork) {
      key = 'waiting';
      start = _MetaLabel(
        icon: Icons.wifi_off_rounded,
        text: l10n.vmWaitingNetwork,
        style: style?.copyWith(
          color: theme.brightness == Brightness.dark ? colors.warning : ink,
          fontWeight: FontWeight.w700,
        ),
      );
    } else if (m.status == MessageStatus.pending) {
      key = 'sending';
      start = Text(l10n.vmSending, style: style);
    } else if (v.status == VoiceTranscriptStatus.pending &&
        v.errorCode != null) {
      // The turn ended without a transcript: nothing to open or wait for.
      key = 'no_transcript';
      start = const SizedBox(height: 28);
    } else if (v.status == VoiceTranscriptStatus.failed) {
      key = 'transcript_failed_${v.errorCode}';
      final empty = v.errorCode == VoiceMessageErrorCodes.transcriptEmpty;
      if (v.transcriptRetryable && widget.onRetry != null) {
        start = _MetaButton(
          key: Key('nexa_voice_transcript_retry_$_id'),
          icon: Icons.refresh_rounded,
          text:
              '${empty ? l10n.vmTranscriptEmpty : l10n.vmTranscriptFailed} · ${l10n.vmRetry}',
          style: style?.copyWith(color: error, fontWeight: FontWeight.w600),
          onPressed: widget.onRetry!,
        );
      } else {
        start = _MetaLabel(
          icon: Icons.info_outline_rounded,
          text: empty ? l10n.vmTranscriptEmpty : l10n.vmTranscriptUnavailable,
          style: style,
        );
      }
    } else {
      final transcribing = v.status == VoiceTranscriptStatus.pending;
      key = transcribing ? 'transcribing_$_expanded' : 'toggle_$_expanded';
      start = Semantics(
        button: true,
        expanded: _expanded,
        label: _expanded
            ? l10n.vmHideText
            : (transcribing ? l10n.vmTranscribing : l10n.vmShowText),
        excludeSemantics: true,
        onTap: _toggle,
        child: InkWell(
          key: Key('nexa_voice_transcript_toggle_$_id'),
          onTap: _toggle,
          borderRadius: BorderRadius.circular(8),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 44),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (transcribing && !_expanded)
                  SizedBox.square(
                    dimension: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 1.5,
                      color: ink,
                    ),
                  )
                else
                  Icon(Icons.notes_rounded, size: 15, color: ink),
                const SizedBox(width: 4),
                Text(
                  _expanded
                      ? l10n.vmHideText
                      : transcribing
                      ? l10n.vmTranscribing
                      : l10n.vmShowText,
                  style: style?.copyWith(
                    color: ink,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  _expanded
                      ? Icons.keyboard_arrow_up_rounded
                      : Icons.keyboard_arrow_down_rounded,
                  size: 16,
                  color: ink,
                ),
              ],
            ),
          ),
        ),
      );
    }

    // End side: audio availability, ✓ and the time (elapsed while playing).
    final sent =
        m.status == MessageStatus.sent || m.status == MessageStatus.completed;
    final end = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showElapsed) ...[
          Text(
            nexaVoiceClock(position),
            style: style?.copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
          Text(' · ', style: style),
        ],
        if (sent) ...[
          Semantics(
            label: l10n.vmSent,
            child: Icon(
              Icons.done_rounded,
              size: 14,
              color: ink.withValues(alpha: 0.78),
            ),
          ),
          const SizedBox(width: 3),
        ],
        Text(time, style: style),
      ],
    );

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      runSpacing: 2,
      spacing: 8,
      children: [
        AnimatedSwitcher(
          duration: Duration(
            milliseconds: NexaMotion.reduced(context) ? 120 : 150,
          ),
          child: KeyedSubtree(key: ValueKey(key), child: start),
        ),
        if (unavailable || playFailed)
          _MetaLabel(
            key: Key('nexa_voice_unavailable_$_id'),
            icon: Icons.volume_off_rounded,
            text: unavailable ? l10n.vmAudioUnavailable : l10n.vmAudioFailed,
            style: style,
          ),
        end,
      ],
    );
  }

  void _toggle() => setState(() {
    _expanded = !_expanded;
    if (!_expanded) _showAll = false;
  });
}

class _TranscriptPanel extends StatelessWidget {
  const _TranscriptPanel({
    required this.voice,
    required this.text,
    required this.ink,
    required this.showAll,
    required this.onShowAll,
  });

  final VoiceMessagePart voice;
  final String text;
  final Color ink;
  final bool showAll;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final transcript = voice.transcript?.isNotEmpty ?? false
        ? voice.transcript!
        : text;
    final waiting =
        transcript.isEmpty && voice.status == VoiceTranscriptStatus.pending;
    final textStyle = theme.textTheme.bodyMedium?.copyWith(
      fontSize: 14.5,
      height: 23 / 14.5,
      color: ink,
    );
    final reduced = NexaMotion.reduced(context);
    return TweenAnimationBuilder<double>(
      key: const Key('nexa_voice_transcript_panel'),
      tween: Tween(begin: 0, end: 1),
      // Text fades in after the height starts opening (120 ms, 60 ms late).
      duration: Duration(milliseconds: reduced ? 120 : 180),
      curve: reduced ? Curves.linear : const Interval(1 / 3, 1),
      builder: (context, t, child) => Opacity(opacity: t, child: child),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Divider(
            height: 12,
            thickness: 0.5,
            color: ink.withValues(alpha: 0.25),
          ),
          Row(
            children: [
              Expanded(
                child: Text(
                  l10n.vmTranscriptLabel,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: ink.withValues(alpha: 0.78),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (!waiting && transcript.isNotEmpty)
                SizedBox.square(
                  dimension: 44,
                  child: IconButton(
                    key: const Key('nexa_voice_transcript_copy'),
                    tooltip: l10n.vmCopy,
                    iconSize: 16,
                    color: ink.withValues(alpha: 0.78),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: transcript));
                      if (!context.mounted) return;
                      ScaffoldMessenger.maybeOf(
                        context,
                      )?.showSnackBar(SnackBar(content: Text(l10n.vmCopied)));
                    },
                    icon: const Icon(Icons.content_copy_rounded),
                  ),
                ),
            ],
          ),
          if (waiting)
            _Skeleton(color: ink.withValues(alpha: 0.18))
          else if (transcript.isEmpty)
            const SizedBox.shrink()
          else
            Padding(
              padding: const EdgeInsets.only(bottom: 4),
              child: LayoutBuilder(
                builder: (context, box) {
                  final direction = _directionOf(transcript, context);
                  final painter = TextPainter(
                    text: TextSpan(text: transcript, style: textStyle),
                    textDirection: direction,
                    maxLines: 4,
                    textScaler: MediaQuery.textScalerOf(context),
                  )..layout(maxWidth: box.maxWidth);
                  final clamps = painter.didExceedMaxLines;
                  painter.dispose();
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        transcript,
                        key: const Key('nexa_voice_transcript_text'),
                        textDirection: direction,
                        maxLines: showAll ? null : 4,
                        overflow: showAll ? null : TextOverflow.ellipsis,
                        style: textStyle,
                      ),
                      if (clamps || showAll)
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton(
                            key: const Key('nexa_voice_transcript_show_all'),
                            onPressed: onShowAll,
                            style: TextButton.styleFrom(
                              foregroundColor: ink,
                              minimumSize: const Size(44, 36),
                              padding: EdgeInsets.zero,
                            ),
                            child: Text(
                              showAll ? l10n.vmShowLess : l10n.vmShowAll,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                        ),
                    ],
                  );
                },
              ),
            ),
        ],
      ),
    );
  }

  static TextDirection _directionOf(String text, BuildContext context) {
    for (final r in text.runes) {
      if ((r >= 0x0590 && r <= 0x08FF) || (r >= 0xFB1D && r <= 0xFEFC)) {
        return TextDirection.rtl;
      }
      if ((r >= 0x41 && r <= 0x5A) || (r >= 0x61 && r <= 0x7A)) {
        return TextDirection.ltr;
      }
    }
    return Directionality.of(context);
  }
}

class _Skeleton extends StatelessWidget {
  const _Skeleton({required this.color});
  final Color color;

  @override
  Widget build(BuildContext context) {
    Widget line(double f) => Padding(
      padding: const EdgeInsets.only(top: 8),
      child: FractionallySizedBox(
        alignment: AlignmentDirectional.centerStart,
        widthFactor: f,
        child: Container(
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(5),
          ),
        ),
      ),
    );
    return Padding(
      key: const Key('nexa_voice_transcript_skeleton'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(children: [line(1), line(0.8), line(0.55)]),
    );
  }
}

class _MetaLabel extends StatelessWidget {
  const _MetaLabel({
    required this.icon,
    required this.text,
    this.style,
    super.key,
  });
  final IconData icon;
  final String text;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(minHeight: 28),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: style?.color),
        const SizedBox(width: 4),
        Flexible(child: Text(text, style: style)),
      ],
    ),
  );
}

class _MetaButton extends StatelessWidget {
  const _MetaButton({
    required this.icon,
    required this.text,
    required this.onPressed,
    this.style,
    super.key,
  });
  final IconData icon;
  final String text;
  final VoidCallback onPressed;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    child: InkWell(
      onTap: onPressed,
      borderRadius: BorderRadius.circular(8),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 44),
        child: _MetaLabel(icon: icon, text: text, style: style),
      ),
    ),
  );
}

class _SpeedChip extends StatelessWidget {
  const _SpeedChip({
    required this.speed,
    required this.color,
    required this.onPressed,
  });
  final double speed;
  final Color color;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final label = '${speed == speed.roundToDouble() ? speed.toInt() : speed}×';
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: l10n.vmSpeed(label),
      excludeSemantics: true,
      onTap: onPressed,
      child: GestureDetector(
        key: const Key('nexa_voice_speed'),
        onTap: onPressed,
        behavior: HitTestBehavior.opaque,
        child: SizedBox(
          height: 44,
          child: Center(
            child: Container(
              height: 26,
              padding: const EdgeInsets.symmetric(horizontal: 9),
              decoration: BoxDecoration(
                color: scheme.surface,
                borderRadius: BorderRadius.circular(13),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: scheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _UploadRing extends StatelessWidget {
  const _UploadRing({
    required this.progress,
    required this.color,
    required this.onCancel,
    required this.tooltip,
  });
  final double progress;
  final Color color;
  final VoidCallback? onCancel;
  final String tooltip;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: tooltip,
      excludeSemantics: true,
      onTap: onCancel,
      child: SizedBox.square(
        dimension: 44,
        child: Stack(
          alignment: Alignment.center,
          children: [
            SizedBox.square(
              dimension: 40,
              child: CircularProgressIndicator(
                value: progress <= 0 ? null : progress,
                strokeWidth: 2.5,
                color: color,
                backgroundColor: color.withValues(alpha: 0.2),
              ),
            ),
            Material(
              key: const Key('nexa_voice_cancel_upload'),
              color: scheme.surface,
              shape: const CircleBorder(),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onCancel,
                child: SizedBox.square(
                  dimension: 34,
                  child: Icon(
                    Icons.close_rounded,
                    size: 18,
                    color: scheme.onSurface,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _RetryButton extends StatelessWidget {
  const _RetryButton({
    required this.color,
    required this.background,
    required this.tooltip,
    required this.onPressed,
  });
  final Color color;
  final Color background;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: tooltip,
    excludeSemantics: true,
    onTap: onPressed,
    child: SizedBox.square(
      dimension: 44,
      child: Center(
        child: Material(
          key: const Key('nexa_voice_retry'),
          color: background,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onPressed,
            child: SizedBox.square(
              dimension: 40,
              child: Icon(Icons.refresh_rounded, color: color),
            ),
          ),
        ),
      ),
    ),
  );
}

/// An error tone that stays readable on the user bubble: the theme's error
/// colour pulled toward the bubble's ink (the plain error colour of a dark
/// theme is too light on a light user bubble). Text and an icon carry the
/// state too, never colour alone.
Color _errorOnBubble(ThemeData theme, Color ink) {
  final bubbleIsLight = ink.computeLuminance() < 0.5;
  return bubbleIsLight
      ? Color.lerp(ink, MochaPalette.lightError, 0.7)!
      : Color.lerp(ink, theme.colorScheme.error, 0.85)!;
}
