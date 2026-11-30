import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';

/// The device side of recording a voice message: microphone, files and
/// per-conversation drafts. Implemented by the SDK (`record` plugin, WAV
/// 16 kHz mono); a seam for tests and previews. Nothing is uploaded here.
abstract interface class NexaVoiceRecorderPort {
  /// Asks the OS for microphone access when not yet decided; false when
  /// denied.
  Future<bool> requestPermission();

  /// Starts recording to a new private file.
  Future<void> start();

  /// Input level, 0..1, while recording.
  Stream<double> get level;

  /// Stops and finalises the recording: trimmed to [max], with its
  /// duration read from the file and waveform peaks. Null when nothing was
  /// recorded.
  Future<VoiceRecording?> stop({required Duration max});

  /// Stops and deletes the recording in progress.
  Future<void> cancel();

  /// The draft kept for conversation [key] (null: none).
  Future<VoiceRecording?> loadDraft(String key);

  /// Keeps [draft] for [key] (null forgets it; the file is not deleted).
  Future<void> saveDraft(String key, VoiceRecording? draft);

  /// Deletes a recording's file.
  Future<void> delete(VoiceRecording recording);

  Future<void> dispose();
}

/// Composer voice-message phases.
enum NexaVoiceRecorderPhase {
  /// Nothing recorded: the composer shows the field and the microphone.
  idle,

  /// Asking for permission / starting the microphone.
  starting,

  /// Recording (tap mode, hold mode or locked).
  recording,

  /// Stopping and finalising the file.
  finishing,

  /// A finished take to play, delete or send.
  preview,
}

/// One-line notices of the recorder.
enum NexaVoiceNotice {
  /// Under the minimum length: nothing was sent.
  tooShort,

  /// The OS denied the microphone (banner with a Settings link).
  permissionDenied,

  /// The microphone could not start or the file was unusable.
  failed,
}

/// State machine of the composer's voice-message mode (design
/// "Composer & recording controls"):
///
/// * tap the microphone: record (accessible default); stop → preview;
///   send; delete;
/// * hold it: record while held; slide toward the start edge past
///   [cancelThreshold] of the bar to arm cancel (release discards); slide
///   up [lockDistance] px to lock (hands-free, tap mode); release sends;
/// * under [VoiceRecordingLimits.minDuration]: not sent, [NexaVoiceNotice.tooShort];
/// * the last [warnBefore]: [nearLimit]; at the maximum it stops into the
///   preview by itself;
/// * deleting a preview can be undone for [undoWindow].
///
/// Time advances in [tick] steps (deterministic under fake time).
class NexaVoiceRecorderController extends ChangeNotifier {
  NexaVoiceRecorderController({
    required this.port,
    this.limits = const VoiceRecordingLimits(),
    this.warnBefore = const Duration(seconds: 10),
    this.tick = const Duration(milliseconds: 100),
    this.undoWindow = const Duration(seconds: 2),
    this.onSend,
  });

  final NexaVoiceRecorderPort port;
  final VoiceRecordingLimits limits;
  final Duration warnBefore;
  final Duration tick;
  final Duration undoWindow;

  /// Receives a finished recording to send and returns whether it was
  /// taken (the file is the receiver's from then on). When it returns
  /// false (e.g. the chat cannot send right now) the take stays in the
  /// preview: a recording is never dropped.
  bool Function(VoiceRecording recording)? onSend;

  /// Fraction of the bar's width toward the start edge that arms cancel.
  static const cancelThreshold = 0.4;

  /// Upward drag, in logical pixels, that locks a held recording.
  static const lockDistance = 60.0;

  NexaVoiceRecorderPhase _phase = NexaVoiceRecorderPhase.idle;
  NexaVoiceRecorderPhase get phase => _phase;

  bool _holding = false;

  /// Recording while the microphone is held (not locked).
  bool get holding => _holding;

  bool _cancelArmed = false;

  /// Held and slid past [cancelThreshold]: releasing discards.
  bool get cancelArmed => _cancelArmed;

  double _lockProgress = 0;

  /// 0..1 of the way to the lock while holding.
  double get lockProgress => _lockProgress;

  Duration _elapsed = Duration.zero;
  Duration get elapsed => _elapsed;

  Duration get remaining {
    final r = limits.maxDuration - _elapsed;
    return r.isNegative ? Duration.zero : r;
  }

  /// The last [warnBefore] of the allowed length.
  bool get nearLimit =>
      _phase == NexaVoiceRecorderPhase.recording && remaining <= warnBefore;

  final List<double> _levels = [];

  /// Recent input levels (oldest first), for the live waveform.
  List<double> get levels => List.unmodifiable(_levels);

  VoiceRecording? _draft;

  /// The take shown in the preview.
  VoiceRecording? get draft => _draft;

  NexaVoiceNotice? _notice;
  NexaVoiceNotice? get notice => _notice;

  VoiceRecording? _deleted;

  /// A deleted preview that can still be restored ([undoDelete]).
  bool get canUndo => _deleted != null;

  bool get active => _phase != NexaVoiceRecorderPhase.idle;

  String? _key;
  Timer? _ticker;
  Timer? _undoTimer;
  StreamSubscription<double>? _levelSub;
  bool _disposed = false;

  void _set(void Function() change) {
    if (_disposed) return;
    change();
    notifyListeners();
  }

  /// Shows the draft kept for conversation [key] (a different
  /// conversation's draft is put away first).
  Future<void> attach(String key) async {
    if (_key == key) return;
    if (_phase == NexaVoiceRecorderPhase.recording) await stopToPreview();
    _key = key;
    _set(() {
      _draft = null;
      if (_phase == NexaVoiceRecorderPhase.preview) {
        _phase = NexaVoiceRecorderPhase.idle;
      }
    });
    final d = await port.loadDraft(key);
    if (_key != key || d == null || _phase != NexaVoiceRecorderPhase.idle) {
      return;
    }
    _set(() {
      _draft = d;
      _phase = NexaVoiceRecorderPhase.preview;
    });
  }

  /// Tap on the microphone: records until stop / send / delete.
  Future<void> tapMic() => _start(hold: false);

  /// Press-and-hold on the microphone: records while held.
  Future<void> holdStart() => _start(hold: true);

  Future<void> _start({required bool hold}) async {
    if (_phase != NexaVoiceRecorderPhase.idle) return;
    _commitDelete();
    _set(() {
      _phase = NexaVoiceRecorderPhase.starting;
      _notice = null;
      _holding = hold;
      _cancelArmed = false;
      _lockProgress = 0;
      _elapsed = Duration.zero;
      _levels.clear();
    });
    bool granted;
    try {
      granted = await port.requestPermission();
    } on Object {
      granted = false;
    }
    if (!granted) {
      _set(() {
        _phase = NexaVoiceRecorderPhase.idle;
        _holding = false;
        _notice = NexaVoiceNotice.permissionDenied;
      });
      return;
    }
    try {
      await port.start();
    } on Object {
      _set(() {
        _phase = NexaVoiceRecorderPhase.idle;
        _holding = false;
        _notice = NexaVoiceNotice.failed;
      });
      return;
    }
    if (_disposed) {
      unawaited(port.cancel());
      return;
    }
    if (_phase != NexaVoiceRecorderPhase.starting) {
      // Released (or cancelled) before the microphone was ready.
      if (_phase == NexaVoiceRecorderPhase.idle) unawaited(port.cancel());
      return;
    }
    _levelSub = port.level.listen((v) {
      _levels.add(v.clamp(0.0, 1.0));
      if (_levels.length > 60) _levels.removeAt(0);
    });
    _set(() => _phase = NexaVoiceRecorderPhase.recording);
    if (_pendingRelease) {
      _pendingRelease = false;
      await holdEnd();
      return;
    }
    _ticker = Timer.periodic(tick, (_) => _onTick());
  }

  bool _pendingRelease = false;

  void _onTick() {
    if (_phase != NexaVoiceRecorderPhase.recording) return;
    _set(() => _elapsed += tick);
    if (_elapsed >= limits.maxDuration) unawaited(stopToPreview());
  }

  /// A held recording moved: [towardStart] is the fraction of the bar's
  /// width slid toward the start edge, [up] the upward distance in px.
  void holdMove({required double towardStart, required double up}) {
    if (!_holding) return;
    final lock = (up / lockDistance).clamp(0.0, 1.0);
    if (lock >= 1 && !_cancelArmed) {
      _set(() {
        _holding = false;
        _lockProgress = 1;
      });
      return;
    }
    final armed = towardStart >= cancelThreshold;
    if (armed != _cancelArmed || lock != _lockProgress) {
      _set(() {
        _cancelArmed = armed;
        _lockProgress = lock;
      });
    }
  }

  /// The held pointer was cancelled (a system gesture, a permission
  /// dialog, the app switching): never send or discard on a guess; keep
  /// recording hands-free in the tap-mode bar.
  void holdCancelled() {
    _pendingRelease = false;
    if (!_holding) return;
    _set(() {
      _holding = false;
      _cancelArmed = false;
      _lockProgress = 0;
    });
  }

  /// The held microphone was released: discard when cancel is armed, keep
  /// recording when locked, otherwise send.
  Future<void> holdEnd() async {
    if (_phase == NexaVoiceRecorderPhase.starting && _holding) {
      _pendingRelease = true;
      return;
    }
    if (!_holding) return;
    if (_cancelArmed) {
      await discard();
    } else {
      await send();
    }
  }

  /// Stops into the preview (■, the limit, or a call taking the mic).
  Future<void> stopToPreview() async {
    final rec = await _finish();
    if (rec == null) return;
    _set(() {
      _draft = rec;
      _phase = NexaVoiceRecorderPhase.preview;
    });
    final key = _key;
    if (key != null) await port.saveDraft(key, rec);
  }

  /// Sends the recording in progress or the preview (↑).
  Future<void> send() async {
    VoiceRecording? rec;
    if (_phase == NexaVoiceRecorderPhase.recording) {
      rec = await _finish();
    } else if (_phase == NexaVoiceRecorderPhase.preview) {
      rec = _draft;
    }
    if (rec == null) return;
    final taken = onSend?.call(rec) ?? false;
    if (!taken) {
      // Not sent: keep the take in the preview (and as the draft).
      _set(() {
        _draft = rec;
        _phase = NexaVoiceRecorderPhase.preview;
      });
      final key = _key;
      if (key != null) await port.saveDraft(key, rec);
      return;
    }
    _set(() {
      _draft = null;
      _phase = NexaVoiceRecorderPhase.idle;
    });
    final key = _key;
    if (key != null) await port.saveDraft(key, null);
  }

  /// 🗑: cancels a recording, or deletes the preview (undoable for
  /// [undoWindow]).
  Future<void> discard() async {
    switch (_phase) {
      case NexaVoiceRecorderPhase.recording || NexaVoiceRecorderPhase.starting:
        _stopTimers();
        _set(() {
          _phase = NexaVoiceRecorderPhase.idle;
          _holding = false;
          _cancelArmed = false;
        });
        await port.cancel();
      case NexaVoiceRecorderPhase.preview:
        _commitDelete();
        final d = _draft;
        _set(() {
          _deleted = d;
          _draft = null;
          _phase = NexaVoiceRecorderPhase.idle;
        });
        final key = _key;
        if (key != null) await port.saveDraft(key, null);
        _undoTimer = Timer(undoWindow, _commitDelete);
      case NexaVoiceRecorderPhase.idle || NexaVoiceRecorderPhase.finishing:
        return;
    }
  }

  /// Restores the preview deleted within [undoWindow].
  Future<void> undoDelete() async {
    final d = _deleted;
    if (d == null || _phase != NexaVoiceRecorderPhase.idle) return;
    _undoTimer?.cancel();
    _set(() {
      _deleted = null;
      _draft = d;
      _phase = NexaVoiceRecorderPhase.preview;
    });
    final key = _key;
    if (key != null) await port.saveDraft(key, d);
  }

  /// Puts [recording] back into the preview (e.g. its upload was
  /// cancelled), replacing nothing in progress.
  Future<void> restore(VoiceRecording recording) async {
    if (_phase != NexaVoiceRecorderPhase.idle) return;
    _set(() {
      _draft = recording;
      _phase = NexaVoiceRecorderPhase.preview;
    });
    final key = _key;
    if (key != null) await port.saveDraft(key, recording);
  }

  /// Something else takes the microphone (a live call): a recording stops
  /// into the preview, nothing is lost or sent.
  Future<void> interrupt() async {
    if (_phase == NexaVoiceRecorderPhase.recording) {
      _holding = false;
      await stopToPreview();
    } else if (_phase == NexaVoiceRecorderPhase.starting) {
      await discard();
    }
  }

  void clearNotice() {
    if (_notice != null) _set(() => _notice = null);
  }

  Future<VoiceRecording?> _finish() async {
    if (_phase != NexaVoiceRecorderPhase.recording) return null;
    _stopTimers();
    _set(() {
      _phase = NexaVoiceRecorderPhase.finishing;
      _holding = false;
      _cancelArmed = false;
    });
    VoiceRecording? rec;
    try {
      rec = await port.stop(max: limits.maxDuration);
    } on Object {
      rec = null;
    }
    if (rec == null) {
      _set(() {
        _phase = NexaVoiceRecorderPhase.idle;
        _notice = NexaVoiceNotice.failed;
      });
      return null;
    }
    if (rec.duration < limits.minDuration) {
      await port.delete(rec);
      _set(() {
        _phase = NexaVoiceRecorderPhase.idle;
        _notice = NexaVoiceNotice.tooShort;
      });
      return null;
    }
    return rec;
  }

  void _commitDelete() {
    _undoTimer?.cancel();
    _undoTimer = null;
    final d = _deleted;
    if (d == null) return;
    _deleted = null;
    unawaited(port.delete(d));
    if (!_disposed) notifyListeners();
  }

  void _stopTimers() {
    _ticker?.cancel();
    _ticker = null;
    unawaited(_levelSub?.cancel());
    _levelSub = null;
  }

  @override
  void dispose() {
    _stopTimers();
    _undoTimer?.cancel();
    final d = _deleted;
    if (d != null) unawaited(port.delete(d));
    if (_phase == NexaVoiceRecorderPhase.recording &&
        _elapsed >= limits.minDuration) {
      // Leaving the chat mid-recording keeps the take as the draft.
      final key = _key;
      unawaited(
        port.stop(max: limits.maxDuration).then((r) async {
          if (r != null && key != null) await port.saveDraft(key, r);
        }, onError: (Object _) {}),
      );
    } else if (_phase == NexaVoiceRecorderPhase.recording ||
        _phase == NexaVoiceRecorderPhase.starting) {
      unawaited(port.cancel());
    }
    _disposed = true;
    super.dispose();
  }
}
