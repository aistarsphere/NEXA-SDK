import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_live_call_gate.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// Plays one local audio file (a seam for tests).
abstract interface class NexaAudioPlayback {
  Future<void> play(String path);
  Future<void> pause();
  Future<void> resume();

  /// Fires when playback reaches the end.
  Stream<void> get completed;
  Future<void> dispose();
}

/// [NexaAudioPlayback] backed by `audioplayers` (Android and iOS).
final class PluginAudioPlayback implements NexaAudioPlayback {
  final AudioPlayer _player = AudioPlayer();

  @override
  Future<void> play(String path) => _player.play(DeviceFileSource(path));

  @override
  Future<void> pause() => _player.pause();

  @override
  Future<void> resume() => _player.resume();

  @override
  Stream<void> get completed => _player.onPlayerComplete;

  @override
  Future<void> dispose() => _player.dispose();
}

/// An audio asset (e.g. a `voice.profile.preview` sample): downloaded on
/// the first Play into a private temporary file, deleted again on
/// dispose. The bytes are never logged. Nothing starts or resumes while a
/// live call is active (the player would take the call's audio focus);
/// what is playing when a call becomes active is paused, and Play then
/// says why it is off. This holds for a [playback] the host supplies too:
/// the tile itself decides when it is asked to play.
class StarSphereAudioAssetTile extends StatefulWidget {
  const StarSphereAudioAssetTile({
    required this.asset,
    required this.bytes,
    this.trailing,
    this.playback,
    super.key,
  });

  final NexaAssetRef asset;
  final Future<Uint8List> Function(String assetId) bytes;
  final Widget? trailing;
  final NexaAudioPlayback Function()? playback;

  @override
  State<StarSphereAudioAssetTile> createState() => _LabeebAudioAssetTileState();
}

enum _Audio { idle, loading, playing, paused, failed }

class _LabeebAudioAssetTileState extends State<StarSphereAudioAssetTile> {
  NexaAudioPlayback? _player;
  StreamSubscription<void>? _done;
  File? _file;
  _Audio _state = _Audio.idle;

  @override
  void initState() {
    super.initState();
    StarSphereLiveCallGate.active.addListener(_onCallGate);
  }

  /// A call became active: what is playing pauses (never resumed here).
  void _onCallGate() {
    if (!StarSphereLiveCallGate.active.value || _state != _Audio.playing) {
      return;
    }
    setState(() => _state = _Audio.paused);
    unawaited(_player?.pause());
  }

  Future<void> _toggle() async {
    switch (_state) {
      case _Audio.playing:
        await _player?.pause();
        if (mounted) setState(() => _state = _Audio.paused);
      case _Audio.paused:
        if (StarSphereLiveCallGate.active.value) return;
        await _player?.resume();
        if (mounted) setState(() => _state = _Audio.playing);
      case _Audio.loading:
        return;
      case _Audio.idle || _Audio.failed:
        if (StarSphereLiveCallGate.active.value) return;
        setState(() => _state = _Audio.loading);
        try {
          final file = _file ??= await _write();
          final player = _player ??=
              (widget.playback ?? PluginAudioPlayback.new)();
          _done ??= player.completed.listen((_) {
            if (mounted) setState(() => _state = _Audio.idle);
          });
          // A call started while the file was fetched: nothing plays.
          if (StarSphereLiveCallGate.active.value) {
            if (mounted) setState(() => _state = _Audio.idle);
            return;
          }
          await player.play(file.path);
          if (mounted) setState(() => _state = _Audio.playing);
        } on Object {
          if (mounted) setState(() => _state = _Audio.failed);
        }
    }
  }

  Future<File> _write() async {
    final data = await widget.bytes(widget.asset.id);
    final ext = switch (widget.asset.mime) {
      'audio/mpeg' => '.mp3',
      'audio/ogg' => '.ogg',
      'audio/mp4' || 'audio/aac' => '.m4a',
      _ => '.wav',
    };
    final f = await SdkTempFiles.file('labeeb_audio_${widget.asset.id}$ext');
    await f.writeAsBytes(data, flush: true);
    return f;
  }

  @override
  void dispose() {
    StarSphereLiveCallGate.active.removeListener(_onCallGate);
    unawaited(_done?.cancel());
    unawaited(_player?.dispose());
    final f = _file;
    if (f != null && f.existsSync()) f.deleteSync();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final scheme = Theme.of(context).colorScheme;
    final playing = _state == _Audio.playing;
    return ListTile(
      key: Key('labeeb_asset_${widget.asset.id}'),
      contentPadding: EdgeInsets.zero,
      leading: _state == _Audio.loading
          ? const SizedBox.square(
              dimension: 40,
              child: Padding(
                padding: EdgeInsets.all(10),
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            )
          : ValueListenableBuilder<bool>(
              valueListenable: StarSphereLiveCallGate.active,
              builder: (context, inCall, _) {
                // During a call only Pause is offered.
                final blocked = inCall && !playing;
                final button = IconButton.filledTonal(
                  key: Key('labeeb_audio_toggle_${widget.asset.id}'),
                  tooltip: blocked
                      ? null
                      : playing
                      ? l10n.audioPause
                      : l10n.audioPlay,
                  onPressed: blocked ? null : _toggle,
                  icon: Icon(
                    playing ? Icons.pause_rounded : Icons.play_arrow_rounded,
                  ),
                );
                // A tap on the disabled button says why (as on a voice
                // message), instead of doing nothing.
                return blocked
                    ? Tooltip(
                        message: l10n.audioBusyInCall,
                        triggerMode: TooltipTriggerMode.tap,
                        child: Semantics(
                          hint: l10n.audioBusyInCall,
                          child: button,
                        ),
                      )
                    : button;
              },
            ),
      title: Text(
        widget.asset.generated
            ? l10n.tcGenerated
            : widget.asset.filename ?? l10n.audioPlay,
      ),
      subtitle: _state == _Audio.failed
          ? Text(
              l10n.audioFailed,
              key: Key('labeeb_audio_failed_${widget.asset.id}'),
              style: TextStyle(color: scheme.error),
            )
          : null,
      trailing: widget.trailing,
    );
  }
}
