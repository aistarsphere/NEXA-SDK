import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// Debug builds only (`kDebugMode`): a small panel over the app during a
/// call with the audio facts the manual test sheet asks for (T1–T6): the
/// audio mode, the output in use, mute and microphone state, phone-call
/// hold, the engine's echo canceller, and this call's server counters.
/// Tap to collapse. No audio and no text are shown or stored.
class CallAudioDebugOverlay extends StatefulWidget {
  const CallAudioDebugOverlay({
    required this.voice,
    required this.child,
    super.key,
  });

  final NexaVoiceController voice;
  final Widget child;

  /// Whether the overlay exists in this build.
  static const bool enabled = kDebugMode;

  @override
  State<CallAudioDebugOverlay> createState() => _CallAudioDebugOverlayState();
}

class _CallAudioDebugOverlayState extends State<CallAudioDebugOverlay> {
  bool _open = true;
  late Listenable _sources;
  bool _queued = false;
  Timer? _poll;
  MicrophoneFlow? _flow;
  int? _perSecond;

  @override
  void initState() {
    super.initState();
    _sources = _listen(widget.voice);
    // Packets actually sent, once a second: "track on" is not "sending".
    _poll = Timer.periodic(const Duration(seconds: 1), (_) => _readFlow());
  }

  Future<void> _readFlow() async {
    if (!widget.voice.state.value.isActive) {
      if (_flow != null && mounted) {
        setState(() => _flow = _perSecond = null);
      }
      return;
    }
    final flow = await widget.voice.microphoneFlow();
    if (!mounted) return;
    final before = _flow?.packetsSent;
    setState(() {
      _perSecond = flow == null || before == null
          ? null
          : flow.packetsSent - before;
      _flow = flow;
    });
  }

  @override
  void didUpdateWidget(CallAudioDebugOverlay old) {
    super.didUpdateWidget(old);
    if (old.voice != widget.voice) {
      _sources.removeListener(_changed);
      _sources = _listen(widget.voice);
    }
  }

  Listenable _listen(NexaVoiceController v) => Listenable.merge([
    v.state,
    v.stats,
    ?v.callAudio?.state,
    NexaAudioProcessingPolicy.devOverride,
  ])..addListener(_changed);

  /// Deferred: the call page ends the call in its dispose, while the tree
  /// is locked; this overlay outlives it.
  void _changed() {
    if (_queued) return;
    _queued = true;
    scheduleMicrotask(() {
      _queued = false;
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _poll?.cancel();
    _sources.removeListener(_changed);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final v = widget.voice;
    final active = v.state.value.isActive;
    return Stack(
      children: [
        widget.child,
        if (active)
          PositionedDirectional(
            top: MediaQuery.paddingOf(context).top + 56,
            start: 8,
            child: _Panel(
              open: _open,
              onTap: () => setState(() => _open = !_open),
              onSwitchProcessing: cycleAudioProcessingOverride,
              rows: callAudioDebugRows(
                v,
                flow: _flow,
                packetsPerSecond: _perSecond,
              ),
            ),
          ),
      ],
    );
  }
}

/// The rows of the panel (also used by tests): label → value.
List<(String, String)> callAudioDebugRows(
  NexaVoiceController v, {
  MicrophoneFlow? flow,
  int? packetsPerSecond,
}) {
  final s = v.state.value;
  final st = v.stats.value;
  final a = v.callAudio?.state.value;
  String ms(int? x) => x == null ? '-' : '$x ms';
  return [
    ('phase', s.phase.name),
    ('muted (user)', '${s.muted}'),
    // What actually leaves the phone, not just "the track is on".
    (
      'mic packets sent',
      flow == null
          ? 'unknown (no stats)'
          : '${flow.packetsSent}'
                '${packetsPerSecond == null ? '' : ' (+$packetsPerSecond/s)'}',
    ),
    ('mic path (publisher)', flow?.publisherState ?? 'none'),
    ('mic track', v.microphoneEnabled ? 'on' : 'off'),
    ('hold', s.hold?.name ?? 'none'),
    ('focus', a?.focus ?? 'n/a'),
    ('route', a?.route.name ?? 'n/a'),
    (
      'choice',
      a == null ? 'n/a' : (a.speakerPreferred ? 'speaker' : 'earpiece'),
    ),
    ('mode (actual)', a?.mode ?? 'n/a'),
    if (a?.requestedMode != null) ('mode (requested)', a!.requestedMode!),
    (
      'AEC / NS / AGC',
      a == null || a.processing.isEmpty
          ? 'n/a'
          : '${a.processing['aec']} / ${a.processing['ns']} / '
                '${a.processing['agc']}',
    ),
    // Requested mode · software resolved+active · platform
    // available+resolved+active (1/0), see readLiveKitAudioProcessing.
    if (a != null && a.processing['aec_req'] != null)
      (
        'AEC req·sw·pf',
        '${a.processing['aec_req']}·${a.processing['aec_sw']}·'
            '${a.processing['aec_pf']}',
      ),
    (
      'processing choice',
      NexaAudioProcessingPolicy.devOverride.value?.name ?? 'policy (default)',
    ),
    if (a != null && a.capture.isNotEmpty) ...[
      (
        'capture source',
        '${a.capture['source'] ?? a.capture['input'] ?? '-'}'
            '${a.capture['silenced'] == 'true' ? ' (SILENCED)' : ''}'
            ' · recorders ${a.capture['recorders'] ?? '-'}',
      ),
      if (a.capture['client_fx'] != null)
        (
          'effects client / device',
          '${a.capture['client_fx']} / ${a.capture['device_fx']}',
        ),
      if (a.capture['vol'] != null)
        ('call volume', '${a.capture['vol']} / ${a.capture['vol_max']}'),
      if (a.capture['io_buffer_ms'] != null)
        (
          'io buffer / latency in·out',
          '${a.capture['io_buffer_ms']} / ${a.capture['in_latency_ms']}·'
              '${a.capture['out_latency_ms']} ms',
        ),
    ],
    (
      'bluetooth',
      a == null
          ? 'n/a'
          : '${a.bluetoothPresent ? 'present' : 'none'}'
                '${a.bluetoothPermissionNeeded ? ' (no permission)' : ''}',
    ),
    ('interruptions (server)', '${st.interruptions}'),
    ('speech starts (server)', '${st.speechStarts}'),
    ('last unmute / mute', '${ms(st.unmuteMs)} / ${ms(st.muteMs)}'),
    ('listening signal', st.listeningSignal ?? 'off (not announced)'),
    if (st.lastListeningSignal != null)
      ('last signal', st.lastListeningSignal!),
    ('caps in snapshot', st.snapshotCaps ?? 'none seen'),
  ];
}

/// Development A/B switch: policy → software → platform → automatic →
/// off (control run, no echo cancellation) → policy. Applies live to a
/// running call (the capture restarts); going back to "policy" does not
/// change a running call (pick `automatic` for that).
void cycleAudioProcessingOverride() {
  final o = NexaAudioProcessingPolicy.devOverride;
  o.value = switch (o.value) {
    null => NexaAudioProcessingMode.software,
    NexaAudioProcessingMode.software => NexaAudioProcessingMode.platform,
    NexaAudioProcessingMode.platform => NexaAudioProcessingMode.automatic,
    NexaAudioProcessingMode.automatic => NexaAudioProcessingMode.off,
    NexaAudioProcessingMode.off => null,
  };
}

class _Panel extends StatelessWidget {
  const _Panel({
    required this.open,
    required this.onTap,
    required this.onSwitchProcessing,
    required this.rows,
  });

  final bool open;
  final VoidCallback onTap;
  final VoidCallback onSwitchProcessing;
  final List<(String, String)> rows;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.labelSmall?.copyWith(
      color: Colors.white,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    return GestureDetector(
      key: const Key('call_audio_debug'),
      onTap: onTap,
      child: Material(
        color: Colors.black.withValues(alpha: 0.72),
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 260),
              // Values are English/ASCII: keep them left-to-right in Arabic.
              child: open
                  ? Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (k, v) in rows) Text('$k: $v', style: style),
                        GestureDetector(
                          key: const Key('call_audio_debug_switch_aec'),
                          onTap: onSwitchProcessing,
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: Text(
                              '[ switch echo canceller ]',
                              style: style?.copyWith(
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ),
                      ],
                    )
                  : Text('audio debug', style: style),
            ),
          ),
        ),
      ),
    );
  }
}
