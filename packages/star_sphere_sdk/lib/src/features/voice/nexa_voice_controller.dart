import 'dart:async';

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_realtime/star_sphere_realtime.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_live_call_gate.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_effective_config.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_signals.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_attention.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_surfaces.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_voice_session_store.dart';
import 'package:star_sphere_sdk/src/permissions/nexa_permission_handler.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart' show NexaVoiceHold;

/// Orchestrates one live voice session against contract `nexa.voice.v1`
/// (backend handoff 1.0.0).
///
/// `VoiceSessionMachine` (pure, in `nexa_core`) is the single source of the
/// displayed phase; this controller executes its commands against the host
/// permission handler, the `VoiceProvisioner` (gateway REST) and the
/// `RealtimeVoiceTransport` (LiveKit), and feeds outcomes back as
/// `VoiceEvent`s.
///
/// Lifecycle rules from the contract:
/// * `create` returns only after the agent joined; `503 voice_unavailable`
///   means nothing was created — a retry waits at least `Retry-After`.
/// * A server-side end deletes the room and usually sends **no** event: on
///   any unexpected disconnect the controller asks `GET` for the
///   authoritative state, then either ends (mapping `end_reason`) or
///   refreshes the join token and rejoins with the same identity.
/// * After the agent's `session_ended` (e.g. quota) REST still reports
///   `active`: the controller `DELETE`s, then disconnects. `DELETE` is sent
///   on every exit path.
/// * The 60 s join token is not the session lifetime; the call is capped by
///   `limits.max_seconds` server-side, with a client backstop.
/// * There is no interrupt command: barge-in is detected by the agent.
///
/// Obtain through `StarSphereClient.voice`; hosts never construct it.
final class NexaVoiceController {
  NexaVoiceController({
    required SessionManager sessions,
    required VoiceProvisioner provisioner,
    required RealtimeVoiceTransport transport,
    required NexaPermissionHandler permissions,
    required NexaLogger logger,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    NexaVoiceOptions options = const NexaVoiceOptions(),
    String languageTag = 'en',
    NexaCallAudio? callAudio,
  }) : _diagnostics = diagnostics,
       _callAudio = callAudio,
       _sessions = sessions,
       _provisioner = provisioner,
       _transport = transport,
       _permissions = permissions,
       _logger = logger,
       _options = options,
       _languageTag = languageTag {
    final audio = callAudio;
    if (audio != null) {
      _audioSubs
        ..add(audio.holdChanges.listen(_onHold))
        ..add(
          audio.changes.listen((_) {
            _onAudioChanged();
            _sendClientInfo();
            _sendRouteEvent();
            unawaited(_sendAecEvent());
          }),
        );
    }
  }

  /// Extra time after `max_seconds` before the client ends the call itself
  /// (the server normally ends it first with `quota_exceeded`).
  static const capBackstop = Duration(seconds: 15);

  final SessionManager _sessions;
  final VoiceProvisioner _provisioner;
  final RealtimeVoiceTransport _transport;
  final NexaPermissionHandler _permissions;
  final NexaLogger _logger;
  final NexaDiagnostics _diagnostics;
  final NexaVoiceOptions _options;
  final NexaCallAudio? _callAudio;
  final List<StreamSubscription<Object?>> _audioSubs = [];
  NexaCallHold? _holdReason;
  bool get _phoneHold => _holdReason != null;
  bool _phoneReleasing = false;
  bool _bluetoothAsked = false;
  late final NexaVoiceSignals _signals = NexaVoiceSignals(
    send: _transport.sendSignal,
    diagnostics: _diagnostics,
    onResult: (method, payload, result) {
      if (_disposed || method != _signals.listeningMethod) return;
      _stats.value = _stats.value.copyWith(
        lastListeningSignal:
            '${payload['listening']} (${payload['reason']}): ${result.name}',
      );
    },
  );

  void _noteSignals() => _stats.value = _stats.value.copyWith(
    listeningSignal: _signals.listeningMethod,
    clearListeningSignal: _signals.listeningMethod == null,
  );
  late final VoiceSessionMachine _machine = VoiceSessionMachine(
    waitForInterruptConfirmation: _options.waitForInterruptConfirmation,
  );
  Timer? _speakingWatchdog;
  bool _agentSilent = true;
  // The agent's audio was heard in this "speaking" stretch: the watchdog
  // counts only silence after real audio, never a reply whose level
  // updates have not arrived yet.
  bool _agentHeard = false;

  final _CountingNotifier<NexaVoiceState> _state = _CountingNotifier(
    const NexaVoiceState(),
  );

  /// Listeners on [state] now (tests: a view that closes leaves none).
  @visibleForTesting
  int get debugListenerCount => _state.count;
  final ValueNotifier<NexaVoiceLevels> _levels = ValueNotifier(
    NexaVoiceLevels.silent,
  );
  final ValueNotifier<NexaVoiceCallStats> _stats = ValueNotifier(
    const NexaVoiceCallStats(),
  );
  final ValueNotifier<NexaVoiceEffectiveConfigState> _effectiveConfig =
      ValueNotifier(const NexaVoiceEffectiveConfigState());
  Timer? _configFollowUp;
  bool _configReadAfterConnect = false;
  int _configReads = 0;
  final StreamController<NexaVoiceEvent> _events =
      StreamController<NexaVoiceEvent>.broadcast();
  final StreamController<NexaVoiceToolEvent> _toolEvents =
      StreamController<NexaVoiceToolEvent>.broadcast();
  final StreamController<NexaVoiceToolSession> _toolSessions =
      StreamController<NexaVoiceToolSession>.broadcast();
  final StreamController<NexaVoiceReplyCancelled> _cancelledReplies =
      StreamController<NexaVoiceReplyCancelled>.broadcast();

  /// Device tool names to request tools with (set by `StarSphereClient`).
  Future<List<String>> Function()? clientToolsProvider;

  /// interaction/v1 renderer tokens for the call's tool session (§9.1; set
  /// by `StarSphereClient` from `StarSphereConfig.interactions`). Empty or
  /// null: nothing is requested and the call keeps the fallback card.
  List<String> Function()? requestedCapabilitiesProvider;

  /// Reports a final spoken turn into the shared conversation
  /// (`POST /conversations/{id}/voice-turns`; set by `StarSphereClient`).
  Future<void> Function(
    String conversationId,
    String voiceSessionId,
    String role,
    String text,
    String clientTurnId,
  )?
  turnReporter;
  int _turnCounter = 0;

  StreamSubscription<RealtimeVoiceEvent>? _subscription;
  VoiceGrant? _grant;
  String? _voiceSessionId;

  /// Counts accepted [start] calls. A `_connect` whose number is no longer
  /// the current one belongs to a call that was ended and started again
  /// (both are `connecting`, so the phase alone cannot tell them apart).
  int _startGeneration = 0;
  Timer? _capTimer;
  DateTime? _retryNotBefore;
  String _languageTag;
  bool _disposed = false;
  bool _ending = false;
  bool _recovering = false;
  bool _tearingDown = false;
  Future<void>? _teardownDone;

  /// Agent `error`s since the last reply that reached the user (any
  /// `assistant_audio_started` resets it). Each one is non-terminal
  /// (contract §3); a run of them means the agent can no longer answer.
  int _agentErrorRun = 0;

  /// Consecutive agent errors after which the call is ended as failed
  /// instead of leaving the user in a call that never answers.
  static const maxConsecutiveAgentErrors = 3;
  Timer? _backgroundTimer;
  String _endReason = 'user';

  // Voice-stability contract §3 client events. Call-relative monotonic
  // clock for `at_ms`; playback follows the assistant's audio activity.
  final Stopwatch _callClock = Stopwatch();
  bool _playbackOn = false;
  Timer? _playbackStopTimer;

  /// `response_ids` calls only: the reply whose audio plays (the latest
  /// `assistant_audio_started.response_id`), whether the agent's track is
  /// audible now, and whether a cancelled reply's remaining energy must not
  /// announce a new `started` (until the next reply's audio starts).
  String? _playbackReply;
  bool _agentAudible = false;
  bool _playbackHeld = false;

  /// Between the agent's `user_speech_started` and `user_speech_ended`.
  bool _userSpeechActive = false;
  ({String state, int atMs, int sinceMs})? _netDown;
  Timer? _agentIssueTimer;

  /// Current snapshot; listen for UI binding.
  ValueListenable<NexaVoiceState> get state => _state;

  /// When the current call first became live (connected, past
  /// `connecting`), on the device clock; null outside a call. Reconnects
  /// keep it. One source for every call timer (call page, call pill).
  DateTime? get callStartedAt => _callStartedAt;
  DateTime? _callStartedAt;

  /// Real speaking levels from the media server (a few updates per
  /// second; silent outside a call). For visualisation only.
  ValueListenable<NexaVoiceLevels> get levels => _levels;

  /// Audio-quality counters of the current call (QA / debug panel).
  ValueListenable<NexaVoiceCallStats> get stats => _stats;

  /// Read-only diagnostics: the configuration the current (or last) call
  /// runs with, as the gateway froze it for the session (profile, STT, LLM,
  /// TTS, voice isolation). Taken from the create response when the gateway
  /// includes it, read again once the call connects and once more
  /// [NexaVoiceOptions.effectiveConfigFollowUp] later, and on demand with
  /// [refreshEffectiveConfig]. Kept after the call ends; cleared when the
  /// next call starts. Failures never affect the call.
  ValueListenable<NexaVoiceEffectiveConfigState> get effectiveConfig =>
      _effectiveConfig;

  /// `GET /v1/sdk/voice/sessions/{voiceSessionId}/config` (proposed
  /// contract), without touching [effectiveConfig]. Throws a
  /// `NexaException` (`ServerException` with `statusCode: 404` when the
  /// session is not the caller's).
  Future<VoiceEffectiveConfig> getEffectiveConfig(String voiceSessionId) async {
    _check();
    return _provisioner.effectiveConfig(voiceSessionId);
  }

  /// Reads the configuration of the session in [effectiveConfig] again
  /// (also after the call ended). No-op before the first call. Never
  /// throws: a failure shows as `unavailable` with its reason.
  Future<void> refreshEffectiveConfig() async {
    final id = _effectiveConfig.value.voiceSessionId;
    if (_disposed || id == null) return;
    await _readEffectiveConfig(id, 'manual');
  }

  /// Route choice (loudspeaker / earpiece) and the platform audio state;
  /// null when the transport is not LiveKit (tests, mocks).
  NexaCallAudio? get callAudio => _callAudio;

  /// Typed event stream for hosts (analytics, custom UI).
  Stream<NexaVoiceEvent> get events => _events.stream;

  /// A call's tool session granted interaction/v1 renderers (§9.1): its
  /// reviews and cards are on that session's event stream.
  Stream<NexaVoiceToolSession> get toolSessions => _toolSessions.stream;

  /// labeeb.sdk/1 tool events of the call (tool calls, assets, UI).
  Stream<NexaVoiceToolEvent> get toolEvents => _toolEvents.stream;

  /// A reply the agent cancelled (`interrupted` with `response_id`), with
  /// the tool calls it left open. Only when the agent advertises
  /// `capabilities.response_ids`; never in a v1 call.
  Stream<NexaVoiceReplyCancelled> get cancelledReplies =>
      _cancelledReplies.stream;

  /// Active grant (redacted `toString`), for diagnostics only.
  VoiceGrant? get currentGrant => _grant;

  /// Whether the microphone track is currently published and enabled.
  bool get microphoneEnabled => _transport.isMicrophoneEnabled;

  /// Set by the host: true while something keeps the call alive in the
  /// background (an Android foreground service, or the system assistant
  /// panel). Without it a backgrounded call is ended after
  /// `NexaVoiceOptions.backgroundGrace`.
  bool Function()? keepAliveInBackground;

  /// The app left the foreground. With a call running and nothing holding
  /// it, the call ends after the grace period (`endReason: background`).
  void notePaused() {
    _setForeground(false);
    if (_disposed || !_state.value.isActive) return;
    final held = keepAliveInBackground?.call() ?? false;
    _diagnostics.record('voice.app_paused', {
      'phase': _state.value.phase.name,
      'held': held,
    });
    _backgroundTimer?.cancel();
    if (held) return;
    _backgroundTimer = Timer(_options.backgroundGrace, () {
      if (_disposed || !_state.value.isActive) return;
      if (keepAliveInBackground?.call() ?? false) return;
      _diagnostics.record('voice.background_end');
      unawaited(end(reason: 'background'));
    });
  }

  /// The Flutter engine lost its view for good (`AppLifecycleState
  /// .detached`: the activity was destroyed, the window closed). With
  /// nothing holding the call (see [keepAliveInBackground]) nothing would
  /// run to end it later: it is ended now (`endReason: detached`). A call
  /// held by the host's call service goes on (the service decides, e.g.
  /// when the task is removed).
  void noteDetached() {
    if (_disposed || !_state.value.isActive) return;
    final held = keepAliveInBackground?.call() ?? false;
    _diagnostics.record('voice.app_detached', {
      'phase': _state.value.phase.name,
      'held': held,
    });
    if (held) return;
    _backgroundTimer?.cancel();
    unawaited(end(reason: 'detached'));
  }

  /// The app is back. A stalled reconnect is retried at once (the OS may
  /// have frozen the sockets while backgrounded).
  void noteResumed() {
    _setForeground(true);
    _backgroundTimer?.cancel();
    if (_disposed || !_state.value.isActive) return;
    _diagnostics.record('voice.app_resumed', {
      'phase': _state.value.phase.name,
    });
    if (_state.value.phase == VoiceState.reconnecting) unawaited(_recover());
  }

  /// The host's microphone permission request (the one a call uses), for
  /// the SDK's other microphone users (voice messages). Null when the host
  /// supplied no `NexaPermissionHandler`.
  Future<bool> Function()? get microphonePermissionRequest =>
      _permissions is DenyAllPermissionHandler
      ? null
      : () => _permissions.request(NexaPermission.microphone);

  /// Language sent as `language_tag` when a call is created (`en`/`ar`).
  set languageTag(String tag) => _languageTag = tag;

  // ------------------------------------------------------------ public API

  /// Incoming calls: the invitation the user answered (its `call_id`). The
  /// next [start] answers it (`POST …/invitations/{id}/accept`) instead of
  /// creating an ordinary call; a gateway without the route gets an
  /// ordinary call. Set by the host just before it opens the call screen.
  /// Every [start] clears it, used or not (already in a call), and it is
  /// ignored once older than [invitationLifetime], so a later call from the
  /// app is never sent as an answer.
  String? get incomingInvitation => _invitation;
  set incomingInvitation(String? id) {
    _invitation = id;
    _invitationAt = DateTime.now();
  }

  String? _invitation;
  DateTime? _invitationAt;

  /// The invitation the current start answers (taken by its create).
  String? _startInvitation;

  /// An answer older than this is not used (the ring lasts at most 60 s).
  static const invitationLifetime = Duration(seconds: 60);

  /// Starts a call: permission → `create` → room join → handshake. Returns
  /// once the request is accepted; progress is observable on [state]. Safe
  /// to call again after `ended` / `disconnected`. After a
  /// `503 voice_unavailable` it waits out `Retry-After` before creating.
  Future<void> start() async {
    _check();
    final answeredAt = _invitationAt;
    _startInvitation =
        answeredAt != null &&
            DateTime.now().difference(answeredAt) < invitationLifetime
        ? _invitation
        : null;
    _invitation = null;
    final phase = _state.value.phase;
    if (phase.isTerminal || phase == VoiceState.ended) {
      _dispatch(const VoiceReset());
    }
    if (_state.value.phase != VoiceState.idle &&
        _state.value.phase != VoiceState.disconnected) {
      return; // already in a call
    }
    _set(
      _state.value.copyWith(
        clearError: true,
        transcript: const [],
        agentPresent: false,
        agentAudioActive: false,
        rejectedEvents: 0,
        muted: _options.startMuted,
        clearEndReason: true,
        clearAgentIssue: true,
      ),
    );
    _agentErrorRun = 0;
    // Nothing of the previous call's mute carries over to the new track.
    if (_transport.isMicrophoneSilenced) {
      unawaited(_transport.setMicrophoneSilenced(silenced: false));
    }
    _stats.value = const NexaVoiceCallStats();
    _clearEffectiveConfig(); // never show the previous call's configuration
    _bluetoothAsked = false;
    _callAudioOff(); // nothing from a previous call carries over
    _diagnostics.record('voice.start', {
      'language': _languageTag,
      'muted': _options.startMuted,
      'chat_session_id': _sessions.current?.sessionId.value,
      'invitation': _startInvitation != null,
    });
    _startGeneration++;
    _dispatch(const VoiceStartRequested());
  }

  /// Ends the call (`DELETE`, then leave the room). Safe when no call is
  /// active.
  ///
  /// [reason] becomes `endReason` of the state and the `NexaVoiceEnded`
  /// event (`user` by default; `background` when the app was left).
  Future<void> end({String reason = 'user'}) async {
    if (_disposed) return;
    _endReason = reason;
    _ending = true;
    _dispatch(const VoiceEndRequested());
    _ending = false;
  }

  /// Which call surfaces are on screen (the call view, the chat's call
  /// pill, the host's `StarSphereCallOverlay`). The call itself never
  /// depends on them: a view that closes changes nothing here but what is
  /// shown.
  late final StarSphereCallSurfaces callSurfaces = StarSphereCallSurfaces()
    ..addListener(_noteControl);

  /// The call's requests that wait with no surface showing them (set by
  /// `StarSphereClient`; null for a controller built without a client).
  StarSphereCallAttention? attention;

  Timer? _withoutControl;

  /// How long a live call may have no control on screen before it is
  /// recorded (a view that opens with the call reports itself a frame
  /// later; a route change passes through such a moment too).
  static const withoutControlDelay = Duration(seconds: 1);

  /// A live call the user cannot reach from the screen (no call view, no
  /// call pill, no `StarSphereCallOverlay`): recorded once per stretch, so
  /// a host that pops its call page without mounting the overlay shows up
  /// in its diagnostics. The call goes on.
  void _noteControl() {
    if (_disposed) return;
    final without = _state.value.isActive && !callSurfaces.hasControl;
    if (!without) {
      _withoutControl?.cancel();
      _withoutControl = null;
      return;
    }
    _withoutControl ??= Timer(withoutControlDelay, () {
      if (_disposed || !_state.value.isActive || callSurfaces.hasControl) {
        _withoutControl = null;
        return;
      }
      // Kept (not null) until a control shows or the call ends: once.
      _diagnostics.record('voice.call_without_control', {
        'phase': _state.value.phase.name,
        'voice_session_id': _voiceSessionId,
      });
    });
  }

  /// Where the voice sessions this device opened and has not seen end are
  /// kept between runs (set by `StarSphereClient` from
  /// `StarSphere.initialize(voiceSessionStore:)`). Null: nothing is kept.
  StarSphereVoiceSessionStore? sessionMemory;

  /// Ends the voice sessions an earlier process left open
  /// ([sessionMemory]): `DELETE` each, best effort, within
  /// `NexaVoiceOptions.rememberedSessionEndTimeout`; never throws.
  ///
  /// Runs by itself before every call is created. A host that knows the
  /// user is signed in may call it at launch, so a session left by a
  /// killed process is released before the user asks for a call. Sessions
  /// whose `DELETE` could not be made stay listed for the next attempt;
  /// the platform's own expiry remains the fallback.
  Future<void> endRememberedSessions() {
    if (_disposed || sessionMemory == null) return Future.value();
    return _releasing ??= _endRemembered().whenComplete(
      () => _releasing = null,
    );
  }

  Future<void>? _releasing;

  /// Beyond `limits.max_seconds`, how long a listed session is still asked
  /// to end (the platform ends a call at its cap).
  static const rememberedSessionMargin = Duration(minutes: 2);

  Future<void> _endRemembered() async {
    final listed = await _memory((sessions) => sessions);
    final own = _voiceSessionId;
    final stale = [
      for (final s in listed)
        if (s.voiceSessionId != own) s.voiceSessionId,
    ];
    if (stale.isEmpty) return;
    final watch = Stopwatch()..start();
    final released = <String>{};
    await Future.wait([
      for (final id in stale)
        () async {
          // Null: the request could not be made; the id stays listed.
          if (await _provisioner.end(id) != null) released.add(id);
        }(),
    ]).timeout(_options.rememberedSessionEndTimeout, onTimeout: () => const []);
    final done = {...released};
    _diagnostics.record('voice.remembered_sessions_ended', {
      'found': stale.length,
      'ended': done.length,
      'ms': watch.elapsedMilliseconds,
    });
    if (done.isEmpty) return;
    await _memory(
      (sessions) => [
        for (final s in sessions)
          if (!done.contains(s.voiceSessionId)) s,
      ],
    );
  }

  /// The last store operation (null before the first): the next one waits
  /// for it.
  Future<void>? _memoryTail;

  /// Reads the listed sessions (those past their time dropped), applies
  /// [change] and writes the result when it differs. One at a time; never
  /// throws: the list is a convenience, a call works without it.
  Future<List<StarSphereOpenVoiceSession>> _memory(
    List<StarSphereOpenVoiceSession> Function(
      List<StarSphereOpenVoiceSession> sessions,
    )
    change,
  ) {
    final store = sessionMemory;
    if (store == null) return Future.value(const []);
    final previous = _memoryTail;
    final result = () async {
      if (previous != null) await previous;
      try {
        final stored = await store.read();
        final now = clock.now();
        final current = [
          for (final s in stored)
            if (s.endsBy.isAfter(now)) s,
        ];
        var next = change(current);
        if (next.length > StarSphereVoiceSessionStore.maxIds) {
          next = next.sublist(next.length - StarSphereVoiceSessionStore.maxIds);
        }
        if (next.length != stored.length ||
            !Iterable<int>.generate(
              next.length,
            ).every((i) => next[i] == stored[i])) {
          await store.write(next);
        }
        return next;
      } on Object catch (e) {
        _diagnostics.record('voice.session_store_failed', {
          'error': e.runtimeType.toString(),
        });
        return const <StarSphereOpenVoiceSession>[];
      }
    }();
    _memoryTail = result.then((_) {});
    return result;
  }

  /// The call [grant] was created: list it until its session has ended.
  Future<void> _remember(VoiceGrant grant) => _memory(
    (sessions) => [
      for (final s in sessions)
        if (s.voiceSessionId != grant.voiceSessionId) s,
      StarSphereOpenVoiceSession(
        voiceSessionId: grant.voiceSessionId,
        endsBy: clock.now().add(grant.maxDuration + rememberedSessionMargin),
      ),
    ],
  );

  /// The platform answered the `DELETE` of [voiceSessionId].
  Future<void> _forget(String voiceSessionId) => _memory(
    (sessions) => [
      for (final s in sessions)
        if (s.voiceSessionId != voiceSessionId) s,
    ],
  );

  /// Ends the call in progress and starts a new one in the same
  /// conversation, so a voice activated with `voice.profile.activate`
  /// applies (the contract changes the voice of the *next* session only;
  /// there is no hot swap). No-op when no call is active.
  bool get restartsOnVoiceActivation => _options.restartOnVoiceActivation;

  Future<void> restartForNewVoice() async {
    if (_disposed || !_state.value.isActive) return;
    _diagnostics.record('voice.restart_for_new_voice', {
      'voice_session_id': _voiceSessionId,
    });
    _set(_state.value.copyWith(switchingVoice: true));
    await end();
    await _settled();
    if (_disposed) return;
    await start();
    // A refused start leaves the flag set otherwise.
    if (!_state.value.isActive) {
      _set(_state.value.copyWith(switchingVoice: false));
    }
  }

  /// Sign-out: ends any call (bounded by [timeout]) and forgets the last
  /// call's transcript, error and effective configuration.
  Future<void> resetForSignOut({
    Duration timeout = const Duration(seconds: 5),
  }) async {
    if (_disposed) return;
    await end(reason: 'signed_out');
    await _settled().timeout(timeout, onTimeout: () {});
    if (_disposed) return;
    _set(
      _state.value.copyWith(
        transcript: const [],
        clearError: true,
        clearAgentIssue: true,
      ),
    );
    _clearEffectiveConfig();
  }

  /// Completes once the call is fully over (DELETE sent, room left).
  Future<void> _settled() {
    bool over(NexaVoiceState s) => !s.isActive;
    if (over(_state.value)) return Future.value();
    final done = Completer<void>();
    void check() {
      if (over(_state.value) && !done.isCompleted) done.complete();
    }

    _state.addListener(check);
    return done.future
        .timeout(const Duration(seconds: 20), onTimeout: () {})
        .whenComplete(() => _state.removeListener(check));
  }

  /// Completes once no call is active and the last teardown (server
  /// session end, room leave) has finished, or after [timeout]. For hosts
  /// that exit right after a call (e.g. a desktop app launched only for
  /// one conversation).
  Future<void> whenIdle({Duration timeout = const Duration(seconds: 5)}) async {
    final watch = Stopwatch()..start();
    while (!_disposed &&
        (_state.value.isActive || _tearingDown || _voiceSessionId != null) &&
        watch.elapsed < timeout) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
  }

  /// Mutes/unmutes the microphone (local only; the backend has no mute
  /// event). No-op outside a call.
  Future<void> setMuted({required bool muted}) async {
    _check();
    if (!_state.value.isActive || muted == _state.value.muted) return;
    _set(_state.value.copyWith(muted: muted));
    _diagnostics.record('voice.mute', {'muted': muted});
    _emit(NexaVoiceMuteChanged(clock.now(), muted: muted));
    _dispatch(VoiceMuteToggled(muted: muted));
    if (_earlyMic != null) {
      // Still connecting (the machine applies mute on connect) but the
      // microphone is already publishing: mute must reach it now.
      unawaited(_setMic(!muted && !_phoneHold).catchError(_micError));
    }
    _sendClientInfo();
  }

  /// Convenience for the capsule's single button.
  Future<void> toggleMute() => setMuted(muted: !_state.value.muted);

  // ------------------------------------------------------------ microphone

  bool? _micWanted;
  bool _micBusy = false;

  /// The microphone publish started as soon as the room connected, in
  /// parallel with waiting for `agent_ready` (publishing took ~0.8–2 s on
  /// the Nubia). Null when none is pending.
  Future<void>? _earlyMic;

  /// The early publish is running: it sends no `listening: true` signal
  /// (the agent has not announced yet; listening is the server's default).
  bool _earlyPublish = false;

  /// `agent_ready` arrived while [_earlyMic] was still running: the call
  /// keeps "connecting" until the microphone is live, and agent events
  /// received meanwhile are replayed afterwards. Null when not waiting.
  List<RealtimeVoiceEvent>? _heldEvents;
  int _micWaitGen = 0;

  /// How often the media gate checks whether microphone audio flows.
  static const _flowPoll = Duration(milliseconds: 250);

  RealtimeMicrophoneFlowSource? get _flowSource =>
      switch (_transport as Object) {
        final RealtimeMicrophoneFlowSource s => s,
        _ => null,
      };

  /// Development panels: whether microphone audio is actually leaving the
  /// device (publisher state and packets sent). Null when the transport
  /// cannot tell or no call is connected.
  Future<MicrophoneFlow?> microphoneFlow() async =>
      _flowSource?.microphoneFlow();

  /// Applies the newest wanted microphone state; rapid toggles collapse into
  /// at most one call in flight plus one for the final intent.
  Future<void> _setMic(bool enabled) async {
    _micWanted = enabled;
    if (_micBusy) return;
    _micBusy = true;
    try {
      while (_micWanted != null) {
        final want = _micWanted!;
        _micWanted = null;
        if (want == _transport.isMicrophoneEnabled) continue;
        await _timedMic(want);
      }
    } finally {
      _micBusy = false;
    }
  }

  /// A phone call took the audio (true) or ended (false). The microphone is
  /// off during it whatever the mute button says; afterwards the user's
  /// choice applies again and the communication mode is restored.
  Future<void> _onHold(NexaCallHold? reason) async {
    if (_disposed || _holdReason == reason) return;
    if (!_options.holdOnPhoneCall) return;
    final wasHeld = _phoneHold;
    _holdReason = reason;
    final active = reason != null;
    _set(
      _state.value.copyWith(
        hold: switch (reason) {
          NexaCallHold.phoneCall => NexaVoiceHold.phoneCall,
          NexaCallHold.otherApp => NexaVoiceHold.otherApp,
          null => null,
        },
        clearHold: reason == null,
      ),
    );
    _diagnostics.record('voice.phone_hold', {
      'active': active,
      'reason': reason?.name,
    });
    if (active && wasHeld) {
      // Only the reason changed (e.g. ringing → phone call): mic stays off.
      _signals.listening(listening: false, reason: _micOffReason());
      return;
    }
    if (!_state.value.isActive) return;
    if (active) {
      await _setMic(false);
      return;
    }
    await _callAudio?.recoverAfterPhoneCall();
    if (_disposed || !_state.value.isActive || _phoneHold) return;
    _phoneReleasing = true;
    try {
      // The microphone comes back for the agent; a muted user stays
      // silent (the transport keeps the silence across the republish).
      await _setMic(true);
    } finally {
      _phoneReleasing = false;
    }
    _sendClientInfo();
  }

  /// While "speaking", once the agent's audio was heard and then went
  /// silent, a timer returns the call to "listening" unless a server event
  /// or agent audio comes first (a lost `assistant_turn_ended` or
  /// `interrupted` must not leave the UI stuck on "speaking").
  void _armSpeakingWatchdog() {
    final timeout = _options.speakingSilenceTimeout;
    if (_disposed ||
        timeout <= Duration.zero ||
        _state.value.phase != VoiceState.aiSpeaking ||
        !_agentHeard ||
        !_agentSilent) {
      _speakingWatchdog?.cancel();
      _speakingWatchdog = null;
      return;
    }
    _speakingWatchdog ??= Timer(timeout, () {
      _speakingWatchdog = null;
      if (_disposed ||
          !_agentSilent ||
          _state.value.phase != VoiceState.aiSpeaking) {
        return;
      }
      _diagnostics.record('voice.speaking_timeout', {
        'ms': timeout.inMilliseconds,
      });
      _dispatch(const VoiceAssistantTurnEnded());
    });
  }

  String _micOffReason() => switch (_holdReason) {
    // The agreed reasons are mute | unmute | phone_call | phone_call_ended:
    // another app's call (WhatsApp, VoIP) is reported as a phone call.
    NexaCallHold.phoneCall || NexaCallHold.otherApp => 'phone_call',
    null => 'mute',
  };

  /// After another app took the audio for good (Android permanent focus
  /// loss), the user takes it back. No-op otherwise.
  Future<void> resumeAudio() async {
    if (_holdReason != NexaCallHold.otherApp) return;
    _diagnostics.record('voice.resume_requested');
    await _callAudio?.reacquireFocus();
  }

  /// The call is over (any path): stop polling platform audio, forget the
  /// agent's signal configuration and any phone-call hold.
  void _callAudioOff() {
    if (_callAudio?.state.value.active ?? false) {
      unawaited(_callAudio!.endCall());
    }
    _signals.reset();
    _resetClientEvents();
    if (_phoneHold) {
      _holdReason = null;
      _set(_state.value.copyWith(clearHold: true));
    }
  }

  bool _foreground = true;
  void _setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (_state.value.isActive) _sendClientInfo();
  }

  /// Whether the phone is locked, as the host knows it (Android: the
  /// incoming-call plugin). Sent in `client_info` as `device_locked`; null
  /// (unknown) is not sent, and the Engine then treats the phone as locked
  /// for an answered invitation: spoken approvals wait for the app
  /// (voice-calls/v1 draft.2).
  bool? get deviceLocked => _deviceLocked;
  set deviceLocked(bool? value) {
    if (_deviceLocked == value) return;
    _deviceLocked = value;
    if (_state.value.isActive) _sendClientInfo();
  }

  bool? _deviceLocked;

  /// Client info for the server's call trace (no content): which app and
  /// device, the route, mute and phone-call state. Sent on agent_ready and
  /// on every change, coalesced by [NexaVoiceSignals].
  void _sendClientInfo() {
    if (_disposed || !_signals.clientInfoEnabled) return;
    final audio = _callAudio?.state.value;
    _signals.clientInfo({
      'source': 'app',
      'sdk': 'nexa_flutter',
      'platform': audio?.platform ?? defaultTargetPlatform.name,
      'os_version': audio?.osVersion,
      'device_model': audio?.model,
      'route': audio?.route.name,
      'speaker_preferred': audio?.speakerPreferred,
      'audio_mode': audio?.mode,
      'muted': _state.value.muted,
      'microphone_on': _transport.isMicrophoneEnabled,
      // Agreed fields only; another app's call counts as a phone call.
      'phone_call': _holdReason != null,
      // voice-calls/v1 draft.2: lock state for approvals on answered calls.
      'device_locked': ?_deviceLocked,
      'app_foreground': _foreground,
    });
  }

  void _onAudioChanged() {
    if (_state.value.isActive) unawaited(_askBluetoothIfNeeded());
  }

  /// Android 12+: a Bluetooth headset is usable only with BLUETOOTH_CONNECT.
  /// Asked only when a headset is actually present, once per call; a
  /// refusal changes nothing (the call stays on the phone).
  Future<void> _askBluetoothIfNeeded() async {
    final audio = _callAudio;
    if (audio == null || _bluetoothAsked) return;
    await audio.refresh();
    final s = audio.state.value;
    if (!s.bluetoothPresent || !s.bluetoothPermissionNeeded) return;
    _bluetoothAsked = true;
    bool granted;
    try {
      granted = await _permissions
          .request(NexaPermission.bluetooth)
          .timeout(const Duration(seconds: 30), onTimeout: () => false);
    } on Object {
      granted = false;
    }
    _diagnostics.record('voice.bluetooth_permission', {'granted': granted});
    await audio.refresh();
  }

  Future<void> _silenceMic(bool silenced) async {
    if (_transport.isMicrophoneSilenced == silenced) return;
    final watch = Stopwatch()..start();
    await _transport.setMicrophoneSilenced(silenced: silenced);
    final ms = watch.elapsedMilliseconds;
    _diagnostics.record('voice.mic_silenced', {'silenced': silenced, 'ms': ms});
    if (_disposed) return;
    _stats.value = silenced
        ? _stats.value.copyWith(muteMs: ms)
        : _stats.value.copyWith(unmuteMs: ms);
  }

  /// Toggles the published microphone and records how long the engine took
  /// (the unmute budget is 1 s; the first unmute of a call that started
  /// muted also publishes the track and is the slow case).
  Future<void> _timedMic(bool enabled) async {
    final watch = Stopwatch()..start();
    await _transport.setMicrophoneEnabled(enabled: enabled);
    final ms = watch.elapsedMilliseconds;
    _diagnostics.record('voice.mic_applied', {'enabled': enabled, 'ms': ms});
    if (_disposed) return;
    if (!(enabled && _earlyPublish)) {
      _signals.listening(
        listening: enabled,
        reason: enabled
            ? (_phoneReleasing ? 'phone_call_ended' : 'unmute')
            : _micOffReason(),
      );
      _sendClientInfo();
    }
    // The engine resolves the echo canceller once capture runs.
    if (enabled) unawaited(_sendAecEvent());
    _stats.value = enabled
        ? _stats.value.copyWith(unmuteMs: ms)
        : _stats.value.copyWith(muteMs: ms);
  }

  Future<void> dispose() async {
    if (_disposed) return;
    _speakingWatchdog?.cancel();
    _playbackStopTimer?.cancel();
    _agentIssueTimer?.cancel();
    _configFollowUp?.cancel();
    if (_voiceSessionId != null) await _teardown();
    _disposed = true;
    _withoutControl?.cancel();
    StarSphereLiveCallGate.mark(this, active: false);
    _backgroundTimer?.cancel();
    _capTimer?.cancel();
    await _subscription?.cancel();
    for (final sub in _audioSubs) {
      await sub.cancel();
    }
    await _callAudio?.dispose();
    await _events.close();
    await _toolSessions.close();
    await _toolEvents.close();
    await _cancelledReplies.close();
    attention?.dispose();
    callSurfaces.dispose();
    _state.dispose();
    _levels.dispose();
    _stats.dispose();
    _effectiveConfig.dispose();
  }

  // --------------------------------------------------------------- engine

  void _dispatch(VoiceEvent event) {
    if (_disposed) return;
    final before = _state.value.phase;
    final transition = _machine.transition(before, event);
    if (transition.state != before) {
      _diagnostics.record('voice.phase', {
        'from': before.name,
        'to': transition.state.name,
        'cause': event.runtimeType.toString(),
      });
      // The confirmation belongs to one stretch of the user's speech.
      _set(
        _state.value.copyWith(
          phase: transition.state,
          interruptConfirmed: false,
        ),
      );
      if (!_state.value.isActive) {
        _callAudioOff();
        _clearAgentIssue();
      }
      if (transition.state == VoiceState.aiSpeaking) _agentHeard = false;
      _armSpeakingWatchdog();
      _emit(
        NexaVoicePhaseChanged(clock.now(), from: before, to: transition.state),
      );
      if (transition.state == VoiceState.quotaExceeded) {
        _finish('quota_exceeded');
      } else if (transition.state == VoiceState.ended) {
        _finish(_state.value.endReason ?? (_ending ? _endReason : 'server'));
      } else if (transition.state == VoiceState.microphoneDenied) {
        _set(
          _state.value.copyWith(
            error: const PermissionDeniedException('microphone'),
          ),
        );
        _finish('microphone_denied');
      }
    }
    for (final command in transition.commands) {
      unawaited(_execute(command));
    }
  }

  Future<void> _execute(VoiceCommand command) async {
    try {
      switch (command) {
        case RequestMicrophonePermission():
          final watch = Stopwatch()..start();
          final granted = await _permissions.request(NexaPermission.microphone);
          _diagnostics.record('voice.permission', {
            'granted': granted,
            'ms': watch.elapsedMilliseconds,
          });
          if (granted) await _askBluetoothIfNeeded();
          _dispatch(VoicePermissionResult(granted: granted));
        case ConnectTransport():
          final generation = _startGeneration;
          try {
            await _connect();
          } on Object catch (e) {
            // A call that was ended and started again meanwhile: its
            // failure is not the new call's.
            if (generation != _startGeneration) {
              _diagnostics.record('voice.connect_stale', {
                'error': e.runtimeType.toString(),
              });
              return;
            }
            if (e is! NexaException) rethrow;
            // Ended while joining: the teardown deleted the room, so the
            // join fails. That is not an error for the user.
            if (_callOver) {
              _diagnostics.record('voice.connect_aborted', nexaErrorFields(e));
              return;
            }
            rethrow;
          }
        case StartCapture():
          final early = _earlyMic;
          _earlyMic = null;
          if (early == null) {
            await _timedMic(!_state.value.muted && !_phoneHold);
          } else {
            // Published early (or failed: then this retries and reports).
            await early;
            await _setMic(!_state.value.muted && !_phoneHold);
          }
          if (_state.value.muted) {
            _dispatch(const VoiceMuteToggled(muted: true));
          }
        case StopCapture():
          // Ending: leaving the room releases the microphone. Muting first
          // is redundant and, on iOS, the voice-processing mute set here
          // survived into the next call (every later call was silent).
          if (_callOver) break;
          if (_transport.isMicrophoneEnabled) {
            await _transport.setMicrophoneEnabled(enabled: false);
          }
        case SetTransportMuted(:final muted):
          // The user's mute only replaces the voice with silence: the track
          // stays published and nothing is signalled, so the agent ends
          // and answers the sentence as usual (owner, 2026-11-26). A phone
          // call is different: it takes the microphone (_onPhoneHold).
          await _silenceMic(muted);
          if (!muted && !_phoneHold) await _setMic(true); // started muted
        case StartPlayback():
        case StopPlayback():
          break; // the engine plays the agent's track; nothing to do locally
        case SendInterrupt():
          await _transport.interrupt(); // local only: no server command
        case DisconnectTransport():
          await _teardown();
        case LogVoiceEvent(:final message):
          _logger.log(NexaLogLevel.info, message);
      }
    } on NexaException catch (e) {
      _fail(e);
    } on Object catch (e) {
      _logger.log(
        NexaLogLevel.warning,
        'voice command ${command.runtimeType} failed: ${e.runtimeType}',
      );
      _fail(UnknownNexaException('voice command failed', cause: e));
    }
  }

  Future<void> _connect() async {
    final generation = _startGeneration;
    // Ended and started again while this start was waiting.
    bool superseded() => generation != _startGeneration;
    // A call started while the previous one is still closing (DELETE and
    // room leave in flight) waits for it, so the old room's events cannot
    // reach the new call.
    final closing = _teardownDone;
    if (closing != null) await closing;
    final notBefore = _retryNotBefore;
    if (notBefore != null) {
      final wait = notBefore.difference(clock.now());
      if (wait > Duration.zero) {
        _diagnostics.record('voice.retry_wait', {'ms': wait.inMilliseconds});
        await Future<void>.delayed(wait);
      }
      _retryNotBefore = null;
    }
    if (superseded()) return;
    if (_state.value.phase != VoiceState.connecting) return; // ended meanwhile
    // Tools and saved spoken turns need the server conversation. A call
    // can start before the chat has created it (e.g. the assistant panel
    // on a cold start): join or create it first.
    if (_sessions.conversationId == null && _sessions.canCreateConversation) {
      try {
        await _sessions.start();
      } on NexaException catch (e) {
        _logger.log(
          NexaLogLevel.warning,
          'voice: no conversation (${e.code.name}); tools and saved turns '
          'are unavailable in this call',
        );
      }
      if (superseded() || _state.value.phase != VoiceState.connecting) return;
    }
    // A voice session an earlier process left open (killed during a call)
    // makes the platform refuse this create (429): end it first. Bounded;
    // if the create is refused all the same, its typed error is shown.
    if (sessionMemory != null) {
      await endRememberedSessions();
      if (superseded() || _state.value.phase != VoiceState.connecting) return;
    }
    VoiceGrant grant;
    final watch = Stopwatch()..start();
    var invitation = _startInvitation;
    _startInvitation = null;
    Future<VoiceGrant> create() async {
      final answered = invitation;
      invitation = null; // a retry after a stale conversation is ordinary
      return _provisioner.create(
        languageTag: _languageTag,
        chatSessionId: _sessions.current?.sessionId,
        conversationId: _sessions.conversationId,
        clientTools: clientToolsProvider == null
            ? const []
            : await clientToolsProvider!(),
        requestedCapabilities:
            requestedCapabilitiesProvider?.call() ?? const [],
        invitationId: answered,
      );
    }

    // Chats left with open work keep their sessions, which count toward the
    // user's open sessions: the call the user asked for comes before one
    // that only waits for the user, never before one that works.
    Future<VoiceGrant> createMakingRoom() async {
      final asked = invitation;
      try {
        return await create();
      } on RateLimitedException {
        if (!await _sessions.makeRoom()) rethrow;
        invitation = asked; // it was refused, not answered
        return create();
      }
    }

    try {
      try {
        grant = await createMakingRoom();
      } on NexaException catch (e) {
        final stale = _sessions.conversationId;
        final convGone = isConversationNotFound(e);
        // Unknown, ended or expired: a chat session continued after a
        // process restart may be over on the platform by now.
        final sessionGone =
            const {
              'session_not_found',
              'session_ended',
              'session_expired',
            }.contains(gatewayErrorCode(e)) &&
            _sessions.current != null;
        if (!(convGone && stale != null) && !sessionGone) rethrow;
        // The stored conversation (or the chat session joined to it) is
        // gone on the server: drop it, make a new one and retry once, so the
        // call the user tapped still starts (no second tap, no loop).
        _sessions.forgetStale(
          conversationId: convGone ? stale : null,
          sessionId: _sessions.current?.sessionId,
        );
        if (sessionGone || _sessions.canCreateConversation) {
          try {
            await _sessions.start();
          } on NexaException catch (e) {
            _logger.log(
              NexaLogLevel.warning,
              'voice: no new conversation (${e.code.name})',
            );
          }
        }
        if (superseded() || _state.value.phase != VoiceState.connecting) return;
        grant = await create();
        _sessions.noteStaleRecovered(stale, via: 'voice');
      }
    } on NexaException catch (e) {
      if (superseded()) rethrow; // not this call's failure: no Retry-After wait
      _diagnostics.record('voice.create_failed', {
        'ms': watch.elapsedMilliseconds,
        ...nexaErrorFields(e),
        if (e is ServerException && e.retryAfter != null)
          'retry_after_ms': e.retryAfter!.inMilliseconds,
      });
      if (e is ServerException && e.serverCode == 'voice_unavailable') {
        _retryNotBefore = clock.now().add(
          e.retryAfter ?? const Duration(seconds: 5),
        );
      }
      rethrow;
    }
    // An answered invitation runs in its own conversation (voice-calls/v1):
    // the chat follows it, so the call's transcript and cards land there.
    final callConversation = grant.conversationId;
    if (callConversation != null &&
        callConversation != _sessions.conversationId) {
      _diagnostics.record('voice.invitation_conversation', {
        'conversation_id': callConversation,
      });
      _sessions.coordinator?.adopt(callConversation);
    }
    // QA evidence (names only): can this call run tools, and which device
    // tools did the server accept?
    _logger.log(
      NexaLogLevel.info,
      'voice ${grant.voiceSessionId}: tools=${grant.tools.enabled}'
      '${grant.tools.reason == null ? '' : ' (${grant.tools.reason})'}'
      ' client_tools=${grant.tools.clientTools.join(',')}'
      ' server_tools=${grant.tools.tools.length}',
    );
    if (superseded()) {
      // The call was ended and started again while this create was in
      // flight. The new call has its own create: release this session and
      // touch nothing the new call owns.
      _diagnostics.record('voice.create_stale', {
        'ms': watch.elapsedMilliseconds,
        'voice_session_id': grant.voiceSessionId,
      });
      try {
        await _provisioner.end(grant.voiceSessionId);
      } on Object catch (e) {
        _logger.log(
          NexaLogLevel.debug,
          'voice: stale session not released (${e.runtimeType})',
        );
      }
      return;
    }
    _diagnostics.record('voice.created', {
      'ms': watch.elapsedMilliseconds,
      'voice_session_id': grant.voiceSessionId,
      'chat_session_id': _sessions.current?.sessionId.value,
      'tools_enabled': grant.tools.enabled,
      'tools_reason': grant.tools.reason,
      'granted_capabilities': grant.tools.grantedCapabilities?.join(','),
      'voice_path': grant.voicePath,
      'max_seconds': grant.maxDuration.inSeconds,
      'reconnect_grace_s': grant.reconnectGraceSeconds,
    });
    _grant = grant;
    _voiceSessionId = grant.voiceSessionId;
    // Kept across a process death, so the next launch can end it.
    unawaited(_remember(grant));
    _callClock
      ..reset()
      ..start();
    if (_state.value.phase != VoiceState.connecting) {
      // Ended while the create call was in flight: release it.
      await _teardown();
      return;
    }
    _beginEffectiveConfig(grant);
    if (grant.tools case VoiceToolsGrant(
      enabled: true,
      sessionId: final sid?,
      grantedCapabilities: final granted?,
    )) {
      if (!_toolSessions.isClosed) {
        _toolSessions.add(
          NexaVoiceToolSession(
            toolsSessionId: sid,
            grantedCapabilities: granted.toSet(),
          ),
        );
      }
    }
    _set(
      _state.value.copyWith(
        agentIdentity: grant.agentIdentity,
        eventsVerified: true,
        voiceIdentity: grant.voiceIdentity,
        clearVoiceIdentity: grant.voiceIdentity == null,
        switchingVoice: false,
      ),
    );
    _armCapBackstop(grant);
    await _subscription?.cancel();
    if (superseded()) return; // the teardown of the ended call released it
    _subscription = _transport.events.listen(_onTransportEvent);
    await _callAudio?.beginCall();
    if (superseded()) return;
    _callAudio?.connecting();
    await _transport.connect(grant);
    if (superseded()) return;
    _afterConnect();
  }

  /// Route, focus and audio mode first (as before), then the early
  /// microphone, so the track opens in the communication setup.
  void _afterConnect() {
    final audio = _callAudio;
    if (audio == null) {
      _startEarlyMic();
      return;
    }
    unawaited(audio.afterConnect().whenComplete(_startEarlyMic));
  }

  /// Publishes the microphone as soon as the room is connected instead of
  /// after `agent_ready`, so the publish overlaps the handshake (speech in
  /// the first ~2 s of a call was lost: FIRST_SECONDS_AUDIO_2026-11-21).
  /// Not when muted or held by a phone call. No data packets (contract §4).
  void _startEarlyMic() {
    final phase = _state.value.phase;
    if (!_options.earlyMicrophone ||
        _disposed ||
        (phase != VoiceState.connecting && phase != VoiceState.reconnecting) ||
        _state.value.muted ||
        _phoneHold ||
        _transport.isMicrophoneEnabled) {
      return;
    }
    _diagnostics.record('voice.early_mic');
    _earlyPublish = true;
    _earlyMic = _setMic(
      true,
    ).catchError(_micError).whenComplete(() => _earlyPublish = false);
  }

  void _micError(Object e) {
    _diagnostics.record('voice.early_mic_failed', {
      'error': e.runtimeType.toString(),
    });
  }

  /// `agent_ready` came while the early microphone was starting: say
  /// "listening" only once the microphone's audio actually leaves the
  /// device (publisher connected and audio packets sent), when the
  /// transport can tell. Not when muted or held. If it does not flow within
  /// [NexaVoiceOptions.microphoneFlowTimeout] the call fails with a visible
  /// network error instead of showing a "listening" nobody can hear.
  Future<void> _connectAfterMic(Future<void> early) async {
    final gen = ++_micWaitGen;
    _heldEvents = [];
    final watch = Stopwatch()..start();
    final limit = _options.microphoneFlowTimeout;
    bool stale() => _disposed || gen != _micWaitGen;
    await early.timeout(limit, onTimeout: () {});
    if (stale()) return;
    final source = _flowSource;
    MicrophoneFlow? flow;
    var timedOut = false;
    // A failed early publish is retried and reported by StartCapture.
    if (source != null && _transport.isMicrophoneEnabled) {
      while (!_state.value.muted && !_phoneHold) {
        flow = await source.microphoneFlow();
        if (stale()) return;
        if (flow?.flowing ?? false) break;
        if (watch.elapsed >= limit) {
          timedOut = true;
          break;
        }
        await Future<void>.delayed(_flowPoll);
        if (stale()) return;
      }
    }
    final held = _heldEvents ?? const <RealtimeVoiceEvent>[];
    _heldEvents = null;
    _diagnostics.record('voice.listening_after_mic', {
      'wait_ms': watch.elapsedMilliseconds,
      'mic': _transport.isMicrophoneEnabled,
      'publisher': flow?.publisherState,
      'packets': flow?.packetsSent,
      'held_events': held.length,
      'timed_out': timedOut,
    });
    if (timedOut) {
      _diagnostics.record('voice.mic_path_failed', {
        'wait_ms': watch.elapsedMilliseconds,
        'publisher': flow?.publisherState,
        'packets': flow?.packetsSent,
      });
      _fail(
        const NetworkException(
          NexaErrorCode.networkUnreachable,
          'Microphone audio is not reaching the voice server.',
        ),
      );
      return;
    }
    _dispatch(const VoiceConnected());
    for (final e in held) {
      _onTransportEvent(e);
    }
  }

  /// A drop or teardown voids the early publish and any wait on it.
  void _resetEarlyMic() {
    _earlyMic = null;
    _heldEvents = null;
    _micWaitGen++;
  }

  void _armCapBackstop(VoiceGrant grant) {
    _capTimer?.cancel();
    _capTimer = Timer(grant.maxDuration + capBackstop, () {
      if (!_state.value.isActive) return;
      unawaited(
        _resolveFromServer(
          fallbackError: const SessionExpiredException(
            'Voice session expired.',
          ),
          fallbackReason: 'expired',
        ),
      );
    });
  }

  void _onTransportEvent(RealtimeVoiceEvent e) {
    if (_disposed) return;
    final held = _heldEvents;
    if (held != null) {
      if (e is RealtimeReconnecting || e is RealtimeDisconnected) {
        _resetEarlyMic(); // handled below as usual
      } else if (e is RealtimeSessionEnding ||
          e is RealtimeQuotaExceeded ||
          e is RealtimeAgentUnresponsive ||
          (e is RealtimeAgentError && e.endsCall)) {
        // Terminal: applied at once, not after the media wait.
      } else if (e is! RealtimeAudioLevels) {
        held.add(e);
        return;
      }
    } else if (e is RealtimeReconnecting || e is RealtimeDisconnected) {
      _earlyMic = null;
    }
    if (e is! RealtimeAudioLevels && _speakingWatchdog != null) {
      // A server event: the silence timer restarts from it.
      _speakingWatchdog!.cancel();
      _speakingWatchdog = null;
      scheduleMicrotask(_armSpeakingWatchdog);
    }
    switch (e) {
      case RealtimeConnected():
        _diagnostics.record('voice.handshake_done');
        final early = _earlyMic;
        if (early == null) {
          _dispatch(const VoiceConnected());
        } else {
          unawaited(_connectAfterMic(early));
        }
        _noteNetUp();
        _readEffectiveConfigAfterConnect();
      case RealtimeReconnecting():
        _noteNetDown('reconnecting');
        _dispatch(const VoiceDisconnected(willReconnect: true));
      case RealtimeDisconnected(:final reason):
        // The echo of our own disconnect() (teardown of this or a previous
        // call) is never a lost connection: it must not turn a call that
        // is starting into `reconnecting`.
        if (reason == 'client') return;
        if (_tearingDown ||
            _state.value.phase == VoiceState.ended ||
            _state.value.phase == VoiceState.idle ||
            _state.value.phase.isTerminal) {
          return; // our own teardown or already over
        }
        _logger.log(NexaLogLevel.info, 'voice room disconnected: $reason');
        _noteNetDown('disconnected');
        _dispatch(const VoiceDisconnected(willReconnect: true));
        unawaited(_recover());
      case RealtimeAgentUnresponsive():
        _diagnostics.record('voice.agent_unresponsive');
        unawaited(
          _resolveFromServer(
            fallbackError: _agentUnavailable('agent did not answer resume'),
            fallbackReason: 'agent_lost',
          ),
        );
      case RealtimeAgentJoined(:final identity):
        _set(
          _state.value.copyWith(agentIdentity: identity, agentPresent: true),
        );
        _emit(
          NexaVoiceAgentPresence(
            clock.now(),
            identity: identity,
            present: true,
          ),
        );
      case RealtimeAgentReady(:final capabilities):
        _set(_state.value.copyWith(agentPresent: true));
        _signals.configure(capabilities);
        _noteSignals();
        _sendClientInfo();
        _sendInitialClientEvents();
        // Only a deliberate off state; the mic may simply not be started
        // yet when agent_ready arrives.
        if (_phoneHold) {
          _signals.listening(listening: false, reason: _micOffReason());
        }
      case RealtimeAgentAudioTrack(:final subscribed):
        _set(_state.value.copyWith(agentAudioActive: subscribed));
        if (!subscribed) _setPlayback(false, immediate: true);
      case RealtimeAgentPlayback(:final playing):
        _setPlayback(playing);
      case RealtimeAgentLeft(:final identity):
        // The server declares `agent_lost` after ~30 s and deletes the room;
        // the resulting disconnect drives the outcome. Only mark presence.
        _set(_state.value.copyWith(agentPresent: false));
        _emit(
          NexaVoiceAgentPresence(
            clock.now(),
            identity: identity,
            present: false,
          ),
        );
      case RealtimeSessionSnapshot(:final state, :final capabilities):
        final hasSignals =
            capabilities != null && capabilities['client_signals'] is Map;
        _diagnostics.record('voice.snapshot_caps', {
          'capabilities': capabilities != null,
          'client_signals': hasSignals,
        });
        _stats.value = _stats.value.copyWith(
          snapshotCaps: hasSignals ? 'present' : 'missing',
        );
        final learned = capabilities != null && _signals.update(capabilities);
        if (capabilities != null) _noteSignals();
        if (learned) {
          // Learned from a snapshot (agent_ready was missed): send the
          // current state, as agent_ready would have.
          _sendClientInfo();
          _sendInitialClientEvents();
          if (_phoneHold) {
            _signals.listening(listening: false, reason: _micOffReason());
          }
        }
        _applySnapshot(state);
      case RealtimeAudioLevels(:final local, :final agent):
        _levels.value = NexaVoiceLevels(
          local: _state.value.muted ? 0 : local,
          agent: agent,
        );
        _agentSilent = agent < 0.01;
        if (!_agentSilent) _agentHeard = true;
        _armSpeakingWatchdog();
      case RealtimeUserSpeechStarted():
        _userSpeechActive = true;
        _stats.value = _stats.value.copyWith(
          speechStarts: _stats.value.speechStarts + 1,
        );
        if (_state.value.phase == VoiceState.aiSpeaking) {
          // Barge-in attempt (QA analysis); the reply keeps playing until
          // the server confirms with `interrupted`.
          _diagnostics.record('voice.speech_during_reply');
        }
        _clearAgentIssue(); // the user speaks again
        _dispatch(const VoiceUserSpeechStarted());
      case RealtimeUserSpeechEnded():
        _userSpeechActive = false;
        _dispatch(const VoiceUserSpeechEnded());
      case RealtimeTranscript(:final text, :final isFinal):
        _transcript(VoiceSpeaker.user, text, isFinal);
        if (isFinal) {
          _dispatch(const VoiceTranscriptFinal());
          _reportTurn('user', text);
        }
      case RealtimeAssistantTranscript(:final text, :final isFinal):
        _transcript(VoiceSpeaker.assistant, text, isFinal);
        if (isFinal) _reportTurn('assistant', text);
      case RealtimeToolEvent(:final type, :final fields):
        // QA evidence: which tool events arrive (no arguments or results).
        _logger.log(
          NexaLogLevel.info,
          'voice tool event: $type '
          'tool=${fields['tool'] ?? (fields['ui'] is Map ? 'ui' : '-')} '
          'status=${fields['status'] ?? '-'} '
          'id=${fields['tool_call_id'] ?? '-'}',
        );
        if (!_toolEvents.isClosed) {
          _toolEvents.add(
            NexaVoiceToolEvent(type, fields, _grant?.tools.sessionId),
          );
        }
      case RealtimeAssistantThinking(:final responseId):
        if (responseId != null) _leaveCancelledReplyState();
        _dispatch(const VoiceAssistantThinking());
      case RealtimeAssistantSpeakingStarted(:final responseId):
        _agentErrorRun = 0;
        _clearAgentIssue(); // a reply plays again
        if (responseId != null) {
          _onReplyAudioStarted(responseId);
          _leaveCancelledReplyState();
        } else {
          // A reply without an id (allowed): never held by a cancelled one.
          _playbackHeld = false;
          _playbackReply = null;
        }
        _dispatch(const VoiceAssistantAudioStarted());
      case RealtimeAssistantSpeakingEnded():
        _dispatch(const VoiceAssistantTurnEnded());
      case RealtimeInterrupted(
        :final responseId,
        :final turnId,
        :final pendingToolCallIds,
      ):
        if (responseId != null) {
          _onReplyCancelled(responseId, turnId, pendingToolCallIds);
        }
        _stats.value = _stats.value.copyWith(
          interruptions: _stats.value.interruptions + 1,
        );
        final from = _state.value.phase;
        final wasBargeIn =
            from == VoiceState.bargeIn || from == VoiceState.aiSpeaking;
        _dispatch(const VoiceInterruptAcknowledged());
        if (wasBargeIn && _state.value.phase == VoiceState.userSpeaking) {
          _set(_state.value.copyWith(interruptConfirmed: true));
        }
      case RealtimeModelBusy():
        _dispatch(const VoiceModelBusy());
      case RealtimeModelAvailable():
        _dispatch(const VoiceModelAvailable());
      case RealtimeQuotaExceeded(:final quotaKind):
        _set(
          _state.value.copyWith(
            error: QuotaExceededException(quotaKind: quotaKind),
          ),
        );
        _dispatch(const VoiceQuotaExceeded());
      case RealtimeSessionEnding(:final reason):
        // Agent's session_ended: REST stays `active` until we DELETE.
        if (reason == 'quota_exceeded') {
          _dispatch(const VoiceQuotaExceeded()); // no-op if already there
        } else {
          _set(_state.value.copyWith(endReason: 'server:$reason'));
          _dispatch(const VoiceEndRequested());
        }
      case RealtimeNetworkQuality(:final weak):
        _dispatch(VoiceNetworkQualityChanged(weak: weak));
      case final RealtimeAgentError err:
        final code = err.code;
        _logger.log(
          NexaLogLevel.warning,
          'voice agent error $code (${err.component ?? '-'}) '
          'retryable=${err.retryable} recoverable=${err.recoverable} '
          'fatal=${err.fatal}',
        );
        // Contract §3: only an explicit `fatal` error (neither recoverable
        // nor retryable) ends the call. The agent keeps the session after
        // any other error (an OpenRouter 429 as `llm_error retryable:false`,
        // a TTS refusal of one sentence): it must not hang up on the user.
        if (err.endsCall) {
          _fail(
            ServerException(
              statusCode: 0,
              serverCode: code,
              message: 'Voice agent error: $code',
            ),
          );
        } else {
          _onAgentError(err);
        }
      case RealtimeEventRejected(:final reason):
        _set(
          _state.value.copyWith(
            rejectedEvents: _state.value.rejectedEvents + 1,
          ),
        );
        _emit(NexaVoiceEventRejected(clock.now(), reason));
      case RealtimeFailed(:final error):
        _fail(
          error is NexaException
              ? error
              : TransportException(
                  'Voice transport failed: $error',
                  cause: error,
                ),
        );
    }
  }

  // ------------------------------------------- recoverable agent errors

  /// Clears [NexaVoiceState.agentIssue] (the user or the assistant speaks
  /// again, the note's time passed, or the call is over).
  void _clearAgentIssue() {
    _agentIssueTimer?.cancel();
    _agentIssueTimer = null;
    if (!_disposed && _state.value.agentIssue != null) {
      _set(_state.value.copyWith(clearAgentIssue: true));
    }
  }

  // ------------------------------------- client events (contract §3)

  int get _atMs => _callClock.elapsedMilliseconds;

  /// Baseline right after the agent advertised its signals: network up,
  /// route and processing as known, playback only when audible now.
  void _sendInitialClientEvents() {
    if (!_signals.clientEventEnabled) return;
    _signals.clientEvent('net', {'state': 'connected', 'at_ms': _atMs});
    _sendRouteEvent();
    unawaited(_sendAecEvent());
    if (_playbackOn) {
      _signals.clientEvent('playback', _playbackFields('started'));
    }
  }

  /// `playback` fields; `response_id` only in a `response_ids` call (the
  /// dedupe key then includes it: a new reply is a new `started`).
  Map<String, Object?> _playbackFields(String state, [String? reply]) => {
    'state': state,
    'response_id': ?(reply ?? _playbackReply),
    'at_ms': _atMs,
  };

  /// Handoff §4 rule 4 (`response_ids` calls only): `interrupted(R)` of a
  /// reply that was speaking leaves the machine in `userSpeaking`. When the
  /// user is not actually speaking (the agent cancelled R itself), a
  /// replacement reply's `assistant_thinking` / `assistant_audio_started`
  /// must still move the call on: close that stale "user speaking" first.
  void _leaveCancelledReplyState() {
    if (_state.value.phase == VoiceState.userSpeaking && !_userSpeechActive) {
      _dispatch(const VoiceUserSpeechEnded());
    }
  }

  /// Handoff §4 rule 8: the reply whose audio now plays.
  void _onReplyAudioStarted(String reply) {
    _playbackReply = reply;
    _playbackHeld = false;
    if (_playbackOn) {
      _signals.clientEvent('playback', _playbackFields('started'));
    } else if (_agentAudible) {
      _setPlayback(true);
    }
  }

  /// Handoff §4 rules 5, 7, 8 for `interrupted(R)`. The SDK holds no agent
  /// audio of its own (WebRTC plays the agent's track as it arrives; the
  /// server stops publishing R's audio), so there is nothing to flush
  /// locally: R's playback is reported `stopped` at once and R's open tool
  /// calls are handed on to be re-read. A replacement reply's
  /// `assistant_thinking` changes nothing here.
  void _onReplyCancelled(String reply, String? turn, List<String> tools) {
    _diagnostics.record('voice.reply_cancelled', {
      'response_id': reply,
      'open_tool_calls': tools.length,
    });
    if (_playbackOn || _playbackReply == reply) {
      _playbackStopTimer?.cancel();
      _playbackStopTimer = null;
      _playbackOn = false;
      _playbackHeld = true;
      _signals.clientEvent('playback', _playbackFields('stopped', reply));
    }
    if (!_cancelledReplies.isClosed) {
      _cancelledReplies.add(
        NexaVoiceReplyCancelled(
          responseId: reply,
          turnId: turn,
          toolCallIds: List.unmodifiable(tools),
          toolsSessionId: _grant?.tools.sessionId,
        ),
      );
    }
  }

  /// The assistant's audio became audible (true) or silent (false) on this
  /// device's playout path ([RealtimeAgentPlayback]: decoded energy of the
  /// agent's track as it is pulled for playout, ~200 ms resolution; the
  /// output device's own buffer comes on top). `stopped` waits
  /// [NexaVoiceOptions.playbackStopHangover] so word gaps do not flap it;
  /// the track going away stops it at once.
  void _setPlayback(bool audible, {bool immediate = false}) {
    _agentAudible = audible;
    if (audible) {
      _playbackStopTimer?.cancel();
      _playbackStopTimer = null;
      if (_playbackOn || _playbackHeld) return;
      _playbackOn = true;
      _signals.clientEvent('playback', _playbackFields('started'));
      return;
    }
    if (!_playbackOn) return;
    void stop() {
      _playbackStopTimer = null;
      if (!_playbackOn || _disposed) return;
      _playbackOn = false;
      _signals.clientEvent('playback', _playbackFields('stopped'));
    }

    if (immediate || _options.playbackStopHangover <= Duration.zero) {
      _playbackStopTimer?.cancel();
      stop();
      return;
    }
    _playbackStopTimer ??= Timer(_options.playbackStopHangover, stop);
  }

  /// Contract routes: `speaker|earpiece|bluetooth|headset` (wired and USB
  /// headsets are `headset`); an unknown route is not sent.
  void _sendRouteEvent() {
    final route = switch (_callAudio?.state.value.route) {
      NexaAudioRoute.speaker => 'speaker',
      NexaAudioRoute.earpiece => 'earpiece',
      NexaAudioRoute.bluetooth => 'bluetooth',
      NexaAudioRoute.wired || NexaAudioRoute.usb => 'headset',
      _ => null,
    };
    if (route == null) return;
    _signals.clientEvent('route', {'route': route, 'at_ms': _atMs});
  }

  /// Requested echo cancellation / noise suppression / gain control and
  /// whether the engine reports it active (`{requested: bool, effective:
  /// bool|null}`, null when the engine cannot tell). `impl` adds the
  /// engine's own value (`platform`, `software`, `softwareAndPlatform`,
  /// `disabled`) and the requested AEC mode, for the echo diagnosis; an
  /// agent that does not know `impl` ignores it. Re-read on every send: the
  /// engine resolves it once capture runs and may change it per route.
  Future<void> _sendAecEvent() async {
    final audio = _callAudio;
    if (audio == null || !_signals.clientEventEnabled || _disposed) return;
    final effective = await audio.refreshProcessing();
    if (_disposed || !_state.value.isActive) return;
    // What was actually requested for this call's microphone (processing
    // policy, fallback, software AGC off with the platform AEC).
    final requested = switch (_transport as Object) {
      final LiveKitVoiceTransport t => t.requestedCapture,
      _ => LiveKitAudioSetup.capture,
    };
    Map<String, Object?> component(bool req, String key) => {
      'requested': req,
      'effective': switch (effective[key]) {
        'platform' || 'software' || 'softwareAndPlatform' => true,
        'disabled' => false,
        _ => null, // `unknown` or not reported: never guess
      },
    };
    _signals.clientEvent('aec', {
      'aec': component(requested.echoCancellation, 'aec'),
      'ns': component(requested.noiseSuppression, 'ns'),
      'agc': component(requested.autoGainControl, 'agc'),
      'impl': {
        for (final k in const ['aec', 'ns', 'agc'])
          if (effective[k] != null) k: effective[k],
        'aec_mode': requested.echoCancellationMode.constraintValue,
      },
      'at_ms': _atMs,
    });
  }

  /// The link dropped: `reconnecting` (engine retry) or `disconnected`
  /// (room lost, the controller rejoins). Nothing is sent now: an RPC
  /// cannot reach the agent while the link is down. The last transition is
  /// kept with its own `at_ms`.
  void _noteNetDown(String state) {
    final now = _atMs;
    _netDown = (state: state, atMs: now, sinceMs: _netDown?.sinceMs ?? now);
  }

  /// The handshake succeeded again: the last down transition (with the time
  /// it happened), then `reconnected` with the outage length.
  void _noteNetUp() {
    final down = _netDown;
    if (down == null) return;
    _netDown = null;
    // Distinct queue key so the down transition is not coalesced away by
    // the `reconnected` that follows; timestamps count for dedupe here.
    _signals
      ..clientEvent(
        'net',
        {'state': down.state, 'at_ms': down.atMs},
        queueKey: 'net.down',
        volatileKeys: const {},
        bestEffort: true,
      )
      ..clientEvent('net', {
        'state': 'reconnected',
        'down_ms': _atMs - down.sinceMs,
        'at_ms': _atMs,
      }, volatileKeys: const {});
  }

  void _resetClientEvents() {
    _playbackStopTimer?.cancel();
    _playbackStopTimer = null;
    _playbackOn = false;
    _playbackReply = null;
    _playbackHeld = false;
    _agentAudible = false;
    _userSpeechActive = false;
    _netDown = null;
  }

  // ------------------------------------ effective configuration (diagnostics)

  void _setEffectiveConfig(NexaVoiceEffectiveConfigState next) {
    if (!_disposed) _effectiveConfig.value = next;
  }

  void _clearEffectiveConfig() {
    _configFollowUp?.cancel();
    _configFollowUp = null;
    _configReadAfterConnect = false;
    _configReads++; // reads still in flight belong to the previous call
    _setEffectiveConfig(const NexaVoiceEffectiveConfigState());
  }

  /// The session exists: take `effective_config` from the create response
  /// when the gateway sent it.
  void _beginEffectiveConfig(VoiceGrant grant) {
    _clearEffectiveConfig();
    final config = grant.effectiveConfig;
    _setEffectiveConfig(
      NexaVoiceEffectiveConfigState(
        status: config == null
            ? NexaEffectiveConfigStatus.loading
            : NexaEffectiveConfigStatus.available,
        voiceSessionId: grant.voiceSessionId,
        config: config,
        fetchedAt: config == null ? null : clock.now(),
      ),
    );
    if (config != null) _recordEffectiveConfig(config, 'create');
  }

  /// Once per session, at the first handshake: read now and once more after
  /// the follow-up delay (the isolation runtime state is reported by the
  /// agent a few seconds into the call). A rejoin does not read again; the
  /// snapshot is frozen and [refreshEffectiveConfig] covers the rest.
  void _readEffectiveConfigAfterConnect() {
    final id = _voiceSessionId;
    if (id == null ||
        _configReadAfterConnect ||
        _effectiveConfig.value.voiceSessionId != id) {
      return;
    }
    _configReadAfterConnect = true;
    unawaited(_readEffectiveConfig(id, 'connected'));
    final delay = _options.effectiveConfigFollowUp;
    if (delay <= Duration.zero) return;
    _configFollowUp?.cancel();
    _configFollowUp = Timer(delay, () {
      _configFollowUp = null;
      if (_disposed || _voiceSessionId != id || !_state.value.isActive) return;
      unawaited(_readEffectiveConfig(id, 'follow_up'));
    });
  }

  /// One `GET …/config`. The result applies only while [effectiveConfig]
  /// still describes [id] and no newer read started; any failure becomes
  /// `unavailable` and never reaches the call.
  Future<void> _readEffectiveConfig(String id, String trigger) async {
    final read = ++_configReads;
    bool current() =>
        !_disposed &&
        read == _configReads &&
        _effectiveConfig.value.voiceSessionId == id;
    final before = _effectiveConfig.value;
    _setEffectiveConfig(
      before.copyWith(
        refreshing: true,
        status: before.config == null
            ? NexaEffectiveConfigStatus.loading
            : null,
      ),
    );
    try {
      final config = await _provisioner.effectiveConfig(id);
      if (!current()) return;
      _setEffectiveConfig(
        _effectiveConfig.value.copyWith(
          status: NexaEffectiveConfigStatus.available,
          config: config,
          fetchedAt: clock.now(),
          refreshing: false,
          clearFailure: true,
        ),
      );
      _recordEffectiveConfig(config, trigger);
    } on Object catch (e) {
      if (!current()) return;
      final error = e is NexaException
          ? e
          : UnknownNexaException('effective config read failed', cause: e);
      final reason = NexaEffectiveConfigUnavailableReason.of(error);
      _diagnostics.record('voice.effective_config_unavailable', {
        'voice_session_id': id,
        'trigger': trigger,
        'reason': reason.name,
        ...nexaErrorFields(error),
      });
      _setEffectiveConfig(
        _effectiveConfig.value.copyWith(
          status: NexaEffectiveConfigStatus.unavailable,
          reason: reason,
          error: error,
          refreshing: false,
        ),
      );
    }
  }

  /// QA evidence: names and versions only (no secrets exist in it).
  void _recordEffectiveConfig(VoiceEffectiveConfig c, String trigger) {
    _diagnostics.record('voice.effective_config', {
      'voice_session_id': c.voiceSessionId,
      'trigger': trigger,
      'source': c.source,
      'profile_code': c.configuration.profileCode,
      'profile_version': c.configuration.version,
      'stt': c.stt.model,
      'llm': c.llm.model,
      'tts': c.tts.model,
      'isolation_mode': c.isolation.mode,
      'isolation_runtime': c.isolation.runtime.state.wire,
    });
  }

  /// Reconciles the server state string (`session_state` / resume) with the
  /// machine. Only transitions the machine accepts take effect, so a stale
  /// snapshot cannot produce an impossible state.
  void _applySnapshot(String state) {
    switch (state) {
      case 'user_speaking':
        _dispatch(const VoiceUserSpeechStarted());
      case 'transcribing':
        _dispatch(const VoiceUserSpeechEnded());
      case 'thinking':
        _dispatch(const VoiceAssistantThinking());
      case 'ai_speaking':
        _dispatch(const VoiceAssistantAudioStarted());
      case 'model_busy':
        _dispatch(const VoiceModelBusy());
      case 'listening':
        final phase = _state.value.phase;
        if (phase == VoiceState.aiSpeaking || phase == VoiceState.thinking) {
          _dispatch(const VoiceAssistantTurnEnded());
        } else if (phase == VoiceState.modelBusy) {
          _dispatch(const VoiceModelAvailable());
        }
      default:
        break; // idle / barge_in / quota_exceeded / ended: events decide
    }
  }

  /// Contract §8 step 3: after a disconnect, `GET` first; ended → stop;
  /// active → refresh the join token and rejoin with the same identity.
  Future<void> _recover() async {
    if (_recovering) return;
    _recovering = true;
    final watch = Stopwatch()..start();
    var outcome = 'aborted';
    _diagnostics.record('voice.recover_started');
    try {
      final id = _voiceSessionId;
      final grant = _grant;
      if (id == null || grant == null) {
        // Nothing to rejoin: never rest in `reconnecting`.
        if (_state.value.phase == VoiceState.reconnecting) {
          _dispatch(const VoiceDisconnected(willReconnect: false));
        }
        return;
      }
      final status = await _statusWithin(
        Duration(seconds: grant.reconnectGraceSeconds),
      );
      if (status == null) {
        outcome = 'gateway_unreachable';
        _fail(
          const NetworkException(
            NexaErrorCode.networkUnreachable,
            'Could not reach the gateway to resume the call.',
          ),
        );
        return;
      }
      if (status.isEnded) {
        outcome = 'server_ended:${status.endReason ?? '-'}';
        _applyServerEnd(status);
        return;
      }
      final VoiceGrant fresh;
      try {
        fresh = await _provisioner.refreshToken(grant);
      } on VoiceSessionOverException {
        outcome = 'session_over';
        final after = await _statusWithin(const Duration(seconds: 5));
        _applyServerEnd(
          after ??
              VoiceSessionStatus(
                voiceSessionId: id,
                status: 'ended',
                agentState: 'ended',
              ),
        );
        return;
      }
      if (_state.value.phase != VoiceState.reconnecting) return;
      _grant = fresh;
      _callAudio?.connecting();
      await _transport.connect(fresh); // handshake → RealtimeConnected
      _afterConnect();
      outcome = 'rejoined';
    } on NexaException catch (e) {
      // Ended while rejoining: the transport abandoned the join; that is
      // not a failure of the (already ended) call.
      if (_callOver) {
        outcome = 'aborted_by_end';
        return;
      }
      outcome = 'failed:${e.code.name}';
      _fail(e);
    } finally {
      _diagnostics.record('voice.recover_done', {
        'outcome': outcome,
        'ms': watch.elapsedMilliseconds,
      });
      _recovering = false;
    }
  }

  /// `GET` with retries (network only) for up to [window].
  Future<VoiceSessionStatus?> _statusWithin(Duration window) async {
    final id = _voiceSessionId;
    if (id == null) return null;
    final deadline = clock.now().add(window);
    var delay = const Duration(milliseconds: 500);
    while (true) {
      try {
        return await _provisioner.status(id);
      } on NetworkException {
        if (clock.now().isAfter(deadline)) return null;
        await Future<void>.delayed(delay);
        delay = delay * 2 > const Duration(seconds: 4)
            ? const Duration(seconds: 4)
            : delay * 2;
      } on NexaException catch (e) {
        if (gatewayErrorCode(e) == 'voice_session_not_found') {
          // The server no longer knows this call: it is over, not lost.
          return VoiceSessionStatus(
            voiceSessionId: id,
            status: 'ended',
            agentState: 'ended',
            endReason: 'voice_session_not_found',
          );
        }
        _logger.log(NexaLogLevel.warning, 'voice GET failed: ${e.code.name}');
        return null;
      }
    }
  }

  /// `GET`, then end according to the server; when the server still says
  /// active, end the call ourselves with [fallbackError].
  Future<void> _resolveFromServer({
    required NexaException fallbackError,
    required String fallbackReason,
  }) async {
    final status = await _statusWithin(const Duration(seconds: 5));
    if (status != null && status.isEnded) {
      _applyServerEnd(status);
      return;
    }
    _set(
      _state.value.copyWith(error: fallbackError, endReason: fallbackReason),
    );
    _emit(NexaVoiceErrorOccurred(clock.now(), fallbackError));
    if (fallbackError is SessionExpiredException) {
      _dispatch(const VoiceEndRequested());
    } else {
      _dispatch(VoiceFailed(fallbackError)); // → disconnected + teardown
    }
  }

  /// Maps an authoritative `end_reason` onto the machine (contract §7).
  void _applyServerEnd(VoiceSessionStatus status) {
    final reason = status.endReason ?? 'ended';
    if (status.isAgentUnavailable) {
      final error = _agentUnavailable(reason);
      _set(_state.value.copyWith(error: error, endReason: reason));
      _emit(NexaVoiceErrorOccurred(clock.now(), error));
      _dispatch(VoiceFailed(error)); // disconnected + teardown, retry offered
    } else if (reason == 'quota_exceeded') {
      _set(
        _state.value.copyWith(
          error: const QuotaExceededException(quotaKind: 'voice_seconds'),
        ),
      );
      _dispatch(const VoiceQuotaExceeded());
    } else {
      _set(_state.value.copyWith(endReason: 'server:$reason'));
      _dispatch(const VoiceEndRequested());
    }
  }

  static ServerException _agentUnavailable(String detail) => ServerException(
    statusCode: 0,
    serverCode: 'agent_lost',
    message: 'Voice agent unavailable ($detail).',
    retryable: true,
  );

  /// Spoken turns join the shared conversation. Tool-enabled calls are
  /// recorded by the gateway itself (`server_recorded`).
  void _reportTurn(String role, String text) {
    final reporter = turnReporter;
    final grant = _grant;
    final conversation = _sessions.conversationId;
    if (reporter == null ||
        grant == null ||
        conversation == null ||
        grant.tools.enabled ||
        text.trim().isEmpty) {
      return;
    }
    // Production accepts `[A-Za-z0-9._-]{1,64}` (no `:`).
    final turnId = '${grant.voiceSessionId}_${++_turnCounter}';
    unawaited(
      _sendTurn(
        reporter,
        conversation,
        grant.voiceSessionId,
        role,
        text,
        turnId,
      ),
    );
  }

  // The reporter may return a typed future (`Future<bool>`), so failures are
  // caught here rather than with `catchError`, whose handler must match it.
  Future<void> _sendTurn(
    Future<void> Function(String, String, String, String, String) reporter,
    String conversation,
    String voiceSessionId,
    String role,
    String text,
    String turnId,
  ) async {
    try {
      await reporter(conversation, voiceSessionId, role, text, turnId);
    } on Object catch (e) {
      _diagnostics.record('voice.turn_report_failed', {
        'error': e.runtimeType.toString(),
      });
    }
  }

  void _transcript(VoiceSpeaker speaker, String text, bool isFinal) {
    if (!_options.keepTranscript || text.isEmpty) return;
    final entries = [..._state.value.transcript];
    final last = entries.isEmpty ? null : entries.last;
    final replace = last != null && last.speaker == speaker && !last.isFinal;
    final entry = replace
        ? last.copyWith(text: text, isFinal: isFinal)
        : VoiceTranscriptEntry(
            speaker: speaker,
            text: text,
            isFinal: isFinal,
            at: clock.now(),
          );
    if (replace) {
      entries[entries.length - 1] = entry;
    } else {
      entries.add(entry);
    }
    while (entries.length > _options.maxTranscriptEntries) {
      entries.removeAt(0);
    }
    _set(_state.value.copyWith(transcript: entries));
    _emit(NexaVoiceTranscriptUpdated(clock.now(), entry));
  }

  void _fail(NexaException error) {
    _logger.log(NexaLogLevel.warning, 'voice failed: ${error.code.name}');
    _diagnostics.record('voice.failed', nexaErrorFields(error));
    _set(_state.value.copyWith(error: error, endReason: 'failed'));
    _emit(NexaVoiceErrorOccurred(clock.now(), error));
    if (error is QuotaExceededException) {
      _dispatch(const VoiceQuotaExceeded());
    } else {
      _dispatch(VoiceFailed(error));
    }
  }

  /// A non-fatal agent `error{code, component, retryable, recoverable}`
  /// (contract §3: non-terminal). The reply in progress is dropped and the
  /// call stays connected with the microphone on (no `DELETE`), so the user
  /// can simply speak again; a short note ([NexaVoiceState.agentIssue])
  /// passes after [NexaVoiceOptions.agentNoticeDuration]. `retryable` only
  /// says whether the agent's framework retries that request itself; the
  /// call ends only through `session_ended`, a lost room, the server's
  /// status, an explicit `fatal`, or a run of [maxConsecutiveAgentErrors]
  /// errors with no reply played.
  void _onAgentError(RealtimeAgentError e) {
    final code = e.code;
    final retryable = e.retryable;
    _agentErrorRun++;
    _diagnostics.record('voice.agent_error', {
      'code': code,
      'component': e.component,
      'retryable': retryable,
      'recoverable': e.recoverable,
      'fatal': e.fatal,
      'run': _agentErrorRun,
    });
    final issue = NexaVoiceAgentIssue(
      code: code,
      component: e.component,
      retryable: retryable,
      recoverable: e.recoverable,
      at: clock.now(),
    );
    _set(_state.value.copyWith(agentIssue: issue));
    _emit(NexaVoiceAgentIssueOccurred(issue.at, issue));
    _agentIssueTimer?.cancel();
    _agentIssueTimer = _options.agentNoticeDuration > Duration.zero
        ? Timer(_options.agentNoticeDuration, _clearAgentIssue)
        : null;
    _dispatch(const VoiceTurnFailed());
    if (_agentErrorRun >= maxConsecutiveAgentErrors) {
      _fail(
        ServerException(
          statusCode: 0,
          serverCode: code,
          message: 'Voice agent error: $code ($_agentErrorRun in a row)',
        ),
      );
      return;
    }
    // Not retried by the agent: ask the server whether the call is still
    // running (its status is authoritative, contract §7).
    if (!retryable) unawaited(_checkStillActive());
  }

  Future<void> _checkStillActive() async {
    final id = _voiceSessionId;
    if (id == null) return;
    final status = await _statusWithin(const Duration(seconds: 5));
    if (_disposed || _voiceSessionId != id || !_state.value.isActive) return;
    if (status != null && status.isEnded) _applyServerEnd(status);
  }

  void _finish(String reason) {
    _diagnostics.record('voice.ended', {
      'reason': reason,
      'rejected_events': _state.value.rejectedEvents,
    });
    _set(_state.value.copyWith(endReason: reason));
    _emit(NexaVoiceEnded(clock.now(), reason));
  }

  /// Cleanup obligations (lifecycle §cleanup): stop capture, `DELETE`,
  /// disconnect, drop the grant. Idempotent.
  Future<void> _teardown() {
    if (_tearingDown) return _teardownDone ?? Future.value();
    return _teardownDone = _teardownOnce();
  }

  Future<void> _teardownOnce() async {
    _tearingDown = true;
    _resetEarlyMic();
    try {
      _capTimer?.cancel();
      _configFollowUp?.cancel(); // the session is over: no more reads
      _configFollowUp = null;
      _levels.value = NexaVoiceLevels.silent;
      final id = _voiceSessionId;
      _voiceSessionId = null;
      _grant = null;
      final watch = Stopwatch()..start();
      // No LiveKit mute: disconnect() unpublishes the microphone (see
      // StopCapture). Until then (the DELETE can take seconds) the track
      // sends silence: after "end" nothing the user says leaves the device.
      if (_transport.isMicrophoneEnabled && !_transport.isMicrophoneSilenced) {
        try {
          await _transport.setMicrophoneSilenced(silenced: true);
        } on Object {
          // best effort; the room is left right after the DELETE
        }
      }
      if (id != null) {
        // Forgotten only when the platform answered: a DELETE that could
        // not be made is repeated before the next call.
        if (await _provisioner.end(id) != null) unawaited(_forget(id));
      }
      try {
        await _transport.disconnect();
      } on Object catch (e) {
        _logger.log(NexaLogLevel.debug, 'voice disconnect: $e');
      }
      _callAudioOff();
      _set(_state.value.copyWith(agentPresent: false, agentAudioActive: false));
      _diagnostics.record('voice.teardown_done', {
        'voice_session_id': id,
        'ms': watch.elapsedMilliseconds,
      });
    } finally {
      _tearingDown = false;
      _teardownDone = null;
    }
  }

  /// The call is ending (no reconnect): capture stops with the room.
  bool get _callOver {
    final phase = _state.value.phase;
    return phase == VoiceState.ended ||
        phase == VoiceState.idle ||
        phase.isTerminal;
  }

  void _set(NexaVoiceState next) {
    if (_disposed) return;
    if (!next.isActive) {
      _callStartedAt = null;
    } else if (_callStartedAt == null && next.phase != VoiceState.connecting) {
      _callStartedAt = clock.now();
    }
    // The SDK's other players stay silent while a call is active.
    StarSphereLiveCallGate.mark(this, active: next.isActive);
    _state.value = next;
    _noteControl();
  }

  void _emit(NexaVoiceEvent event) {
    if (!_events.isClosed) _events.add(event);
  }

  void _check() {
    if (_disposed) throw const NotInitializedException('Voice disposed.');
  }
}

/// A `ValueNotifier` that knows how many listeners it has.
final class _CountingNotifier<T> extends ValueNotifier<T> {
  _CountingNotifier(super.value);

  final List<VoidCallback> _listeners = [];
  int get count => _listeners.length;

  @override
  void addListener(VoidCallback listener) {
    _listeners.add(listener);
    super.addListener(listener);
  }

  @override
  void removeListener(VoidCallback listener) {
    _listeners.remove(listener);
    super.removeListener(listener);
  }
}

/// A labeeb.sdk/1 tool event received in a call. [toolsSessionId] is the
/// hidden chat session (`tools.session_id`) that device tools answer in.
final class NexaVoiceToolEvent {
  const NexaVoiceToolEvent(this.type, this.fields, this.toolsSessionId);
  final String type;
  final Map<String, Object?> fields;
  final String? toolsSessionId;
}

/// A reply of a call that the agent cancelled (`interrupted` carrying
/// `response_id`; Flutter response-id handoff §4). [toolCallIds] are the
/// tool calls of that reply still open at the cancel: only these are
/// re-read; cards of a replacement reply of the same turn are untouched.
final class NexaVoiceReplyCancelled {
  const NexaVoiceReplyCancelled({
    required this.responseId,
    required this.turnId,
    required this.toolCallIds,
    required this.toolsSessionId,
  });
  final String responseId;
  final String? turnId;
  final List<String> toolCallIds;
  final String? toolsSessionId;
}
