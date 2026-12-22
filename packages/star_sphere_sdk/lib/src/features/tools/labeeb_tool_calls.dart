import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_host_capabilities.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_receipt_entities.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_conversation_media.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_pending_store.dart';
import 'package:star_sphere_sdk/src/features/tools/star_sphere_location_flow.dart';

/// What the device is doing with a call (the gateway's status is
/// authoritative; this only covers the local part).
enum StarSphereLocalPhase {
  /// Nothing to do on the device (server tool, or not our turn yet).
  idle,

  /// Waiting for the user's Allow / Not now (status awaiting_approval).
  awaitingUser,

  /// Sending the approval.
  approving,

  /// Running the device tool.
  running,

  /// Posting the result.
  answering,

  /// The gateway accepted the answer.
  answered,

  /// The answer could not be delivered ([StarSphereToolActivity.localError]).
  failed,
}

/// `result.interaction` of a tool call backed by an interaction/v1
/// proposal (contract §8, Draft 4): `{id, revision, payload_version,
/// confirmation}`. A client without the renderer (the phone during a voice
/// call) echoes it on the tool-call approval route so a late tap never
/// approves a revision it did not show.
@immutable
final class StarSphereToolInteraction {
  const StarSphereToolInteraction({
    required this.interactionId,
    required this.revision,
    this.payloadVersion,
    this.voice = false,
    this.approvedVia,
  });

  /// `itx_…` (`id`; `interaction_id` is accepted too).
  final String interactionId;
  final int revision;
  final String? payloadVersion;

  /// `confirmation.voice`: a spoken "yes" may approve this revision. Show
  /// the "you can also say yes" hint only then.
  final bool voice;

  /// `ui`, `voice` or `text` when the platform reports how it was approved.
  final String? approvedVia;

  /// Null unless [json] names an interaction id and a revision.
  static StarSphereToolInteraction? tryParse(Object? json) {
    if (json is! Map) return null;
    final id = json['id'] ?? json['interaction_id'];
    final revision = json['revision'];
    if (id is! String || id.isEmpty || revision is! int) return null;
    final pv = json['payload_version'];
    final confirmation = json['confirmation'];
    final via = json['approved_via'];
    return StarSphereToolInteraction(
      interactionId: id,
      revision: revision,
      payloadVersion: pv is String ? pv : null,
      voice: confirmation is Map && confirmation['voice'] == true,
      approvedVia: via is String ? via : null,
    );
  }
}

/// The live state of one tool call.
@immutable
final class StarSphereToolActivity {
  const StarSphereToolActivity({
    required this.call,
    required this.firstSeen,
    this.progress,
    this.assets = const [],
    this.phase = StarSphereLocalPhase.idle,
    this.localError,
    this.surface = NexaItemSurface.chat,
    this.recovery,
    this.interaction,
    this.reviewUpdated = false,
    this.confirmArmedAt,
    this.location,
    this.locationCanRetry = false,
  });

  final NexaToolCall call;
  final DateTime firstSeen;
  final NexaToolCallProgress? progress;
  final List<NexaAssetRef> assets;
  final StarSphereLocalPhase phase;

  /// Gateway or device error code of the local step (e.g.
  /// `tool_call_closed`, `permission_denied`).
  final String? localError;
  final NexaItemSurface surface;

  /// What the user can fix on the device after this call failed locally
  /// (location services off, permission refused for good).
  final StarSphereRecovery? recovery;

  /// Where an approved location request stands on the device while the
  /// call is `awaiting_client` (null for every other tool, and once the
  /// request answered or was closed). While it
  /// [StarSphereLocationState.waitsForUser] the card shows a prompt with
  /// its action and "Not now"; nothing was answered yet.
  final StarSphereLocationState? location;

  /// With [location] `fixFailed`: "Try again" is still offered.
  final bool locationCanRetry;

  /// The latest `result.interaction` seen for this call (kept when a later
  /// event carries no result): the revision a tap approves.
  final StarSphereToolInteraction? interaction;

  /// A reviewed proposal the user answers in the voice UI: its approval
  /// goes through [StarSphereToolCallController.decide] with the revision.
  bool get isReview => interaction != null && !call.isClient;

  /// It was still waiting for the user when its voice call ended: closed
  /// on the device for display, never answerable or run again
  /// (`StarSphereToolCallController.voiceCallEnded`).
  bool get closedWithCall =>
      phase == StarSphereLocalPhase.failed &&
      localError == StarSphereToolCallController.callEndedCode;

  /// A 409 `stale_revision` replaced the revision the user tapped with a
  /// newer one: show the "review was updated" notice.
  final bool reviewUpdated;

  /// With [reviewUpdated]: an approval is not sent before this device time
  /// (a double tap on the older revision cannot carry over).
  final DateTime? confirmArmedAt;

  /// Confirm is still held after a replacement ([confirmArmedAt]).
  bool isArming([DateTime? now]) {
    final at = confirmArmedAt;
    return at != null && (now ?? clock.now()).isBefore(at);
  }

  StarSphereToolActivity copyWith({
    NexaToolCall? call,
    NexaToolCallProgress? progress,
    List<NexaAssetRef>? assets,
    StarSphereLocalPhase? phase,
    String? localError,
    bool clearError = false,
    StarSphereRecovery? recovery,
    StarSphereToolInteraction? interaction,
    bool? reviewUpdated,
    DateTime? confirmArmedAt,
    StarSphereLocationState? location,
    bool? locationCanRetry,
    bool clearLocation = false,
  }) => StarSphereToolActivity(
    call: call ?? this.call,
    firstSeen: firstSeen,
    progress: progress ?? this.progress,
    assets: assets ?? this.assets,
    phase: phase ?? this.phase,
    localError: clearError ? null : localError ?? this.localError,
    surface: surface,
    recovery: recovery ?? this.recovery,
    interaction: interaction ?? this.interaction,
    reviewUpdated: reviewUpdated ?? this.reviewUpdated,
    confirmArmedAt: confirmArmedAt ?? this.confirmArmedAt,
    location: clearLocation ? null : location ?? this.location,
    locationCanRetry:
        !clearLocation && (locationCanRetry ?? this.locationCanRetry),
  );
}

/// Where tool calls are answered. The chat session in chat; the voice
/// call's `tools.session_id` in voice.
typedef StarSphereSessionResolver = String? Function();

/// Runs the `labeeb.sdk/1` tool-call lifecycle on the device and keeps the
/// state of every call, long job, produced asset and `nexa.ui/1` document
/// of the conversation, for both the chat and the live voice views.
///
/// * Client tools: `awaiting_approval` → the user decides in the card →
///   `POST .../approval` → `awaiting_client` → the device tool runs →
///   `POST .../result` once. A closed call (409 `tool_call_closed`) is
///   shown as such, never retried.
/// * Location: the approved request may wait for the user (location
///   services off, permission refused for good, no fix in time) and
///   resumes by itself, bounded by the call's `deadline_at`
///   ([StarSphereLocationRequest]); it is still answered once.
/// * Server tools and jobs: shown with their status and progress; a job is
///   never shown as finished before `tool_call_completed`/`asset_created`.
/// * Nothing runs that the gateway did not request, and only tools this
///   device declared in `client_tools`.
final class StarSphereToolCallController extends ChangeNotifier {
  /// Successful results are offered to it (live and restored), so receipts
  /// can be grouped by the entity their result describes.
  StarSphereReceiptEntities? entities;

  void _noteEntity(NexaToolCall c) {
    final e = entities;
    if (e == null || c.status != NexaToolCallStatus.succeeded) return;
    if (c.result?['truncated'] == true) {
      // Too large for one voice packet (the worker sends `{truncated:
      // true}`): the full result is read over HTTPS, for the entity only.
      if (e.resolver != null) unawaited(_loadEntity(c.id));
      return;
    }
    e.noteResult(c.id, c.tool, c.result);
  }

  final Set<String> _entityLoads = {};

  Future<void> _loadEntity(String toolCallId) async {
    // After the event that brought it has recorded the call's session.
    await Future<void>.value();
    final sid = _session(toolCallId);
    if (sid == null || !_entityLoads.add(toolCallId)) return;
    try {
      final full = await api.toolCall(sid, toolCallId);
      if (_disposed || full.status != NexaToolCallStatus.succeeded) return;
      entities?.noteResult(full.id, full.tool, full.result);
    } on Object catch (e) {
      _diagnostics.record('tool.result_load_failed', {
        'tool_call_id': toolCallId,
        'gateway_code': gatewayErrorCode(e),
      });
    } finally {
      _entityLoads.remove(toolCallId);
    }
  }

  StarSphereToolCallController({
    required this.api,
    required List<StarSphereDeviceTool> tools,
    required this.media,
    this.host = const NexaHostCapabilities(),
    List<String>? priority,
    NexaDiagnostics diagnostics = const NoopNexaDiagnostics(),
    this.reviewArmingDelay = const Duration(milliseconds: 1500),
  }) : _tools = {for (final t in tools) t.name: t},
       _priority = priority ?? declarationPriority,
       _diagnostics = diagnostics;

  final StarSphereSdkClient api;
  final NexaConversationMedia media;
  final NexaHostCapabilities host;
  final Map<String, StarSphereDeviceTool> _tools;
  final List<String> _priority;
  final NexaDiagnostics _diagnostics;

  /// How long Confirm stays held after a `stale_revision` replaced the
  /// revision of a reviewed proposal ([StarSphereToolActivity.reviewUpdated]).
  final Duration reviewArmingDelay;

  /// Local refusal of [decide]/[sendUiEvent] while Confirm is held after a
  /// review update (nothing was sent).
  static const reviewUpdatedCode = 'review_updated';

  final Map<String, Timer> _armTimers = {};

  /// Session used to answer chat tool calls (set by the chat view).
  StarSphereSessionResolver chatSession = () => null;

  /// Conversation used for uploads (set by the chat view).
  StarSphereSessionResolver conversation = () => null;

  /// Conversation whose pending state is persisted (defaults to
  /// [conversation]; the client points it at the coordinator so a
  /// voice-only call is covered too).
  StarSphereSessionResolver? pendingConversation;

  /// Where unfinished calls and half-filled forms survive a restart. Null:
  /// nothing is persisted.
  StarSpherePendingStore? pendingStore;

  /// The host's microphone permission request for device tools that
  /// record (set by the chat view, read when a tool runs). It returns null
  /// when the host supplied no `NexaPermissionHandler`: the recorder then
  /// asks the OS itself, as it does when no chat view set this.
  Future<bool> Function()? Function() microphonePermission = () => null;

  /// The view that can present device UI (camera, pickers, sheets).
  BuildContext? Function() _presenter = () => null;
  final List<BuildContext? Function()> _overlayPresenters = [];

  /// Resolves the screen to show device UI on: the newest page that was added
  /// with [addPresenter] and is still on screen, else the chat view's own.
  BuildContext? Function() get presenter => () {
    for (final overlay in _overlayPresenters.reversed) {
      final c = overlay();
      if (c != null && c.mounted) return c;
    }
    return _presenter();
  };

  /// The chat view's presenter (the base).
  set presenter(BuildContext? Function() value) => _presenter = value;

  /// A page stacked above the chat (the call) that can present device UI.
  /// Returns the function that removes it; removing never touches a
  /// presenter another view installed meanwhile.
  void Function() addPresenter(BuildContext? Function() presenter) {
    _overlayPresenters.add(presenter);
    return () => _overlayPresenters.remove(presenter);
  }

  /// Sends a `nexa.ui/1` event (chat: `POST /messages` `ui_event`).
  /// Returns the gateway error code, null when accepted.
  Future<String?> Function(NexaUiEvent event)? uiEventSink;

  final LinkedHashMap<String, StarSphereToolActivity> _calls = LinkedHashMap();
  final Map<String, NexaUiDocument> _documents = {};
  final Map<String, String> _sessionOf = {};
  final Set<String> _answered = {};
  final Map<String, Map<String, Object?>> _uiValues = {};
  final Map<String, Future<Uint8List>> _bytes = {};
  StarSphereToolCatalogue? _catalogue;
  Object? _catalogueError;
  bool _disposed = false;

  /// Production refuses more than 8 `client_tools` (observed 2026-10-28:
  /// 9+ answer 422 `validation_failed`; not stated in labeeb.sdk/1).
  static const maxDeclaredTools = 8;

  /// Declaration order when more tools exist than may be declared:
  /// E2E-verified flows first, then the host features.
  static const declarationPriority = [
    StarSphereTools.location,
    StarSphereTools.directions,
    StarSphereTools.camera,
    StarSphereTools.photoPick,
    StarSphereTools.filePick,
    StarSphereTools.openUrl,
    StarSphereTools.themeApply,
    StarSphereTools.recordSample,
    StarSphereTools.themeReset,
    StarSphereTools.share,
    StarSphereTools.openSettings,
    StarSphereTools.network,
  ];

  /// Device tools this client can run (what `client_tools` declares),
  /// at most [maxDeclaredTools], in the host's priority order (default
  /// [declarationPriority]). When the catalogue is readable, only tools it
  /// lists as `available` for this application are declared: an
  /// unavailable tool can never run, and would take a scarce slot. Never
  /// waits for the catalogue: session start must not depend on it.
  Future<List<String>> declaredTools() async {
    if (_catalogue == null && _catalogueError == null) {
      unawaited(refreshCatalogue());
    }
    final catalogue = _catalogue;
    final supported = [
      for (final t in _tools.values)
        if ((catalogue == null || _declarable(catalogue[t.name])) &&
            await t.supported())
          t.name,
    ];
    int rank(String n) {
      final i = _priority.indexOf(n);
      return i < 0 ? _priority.length : i;
    }

    supported.sort((a, b) => rank(a).compareTo(rank(b)));
    return supported.take(maxDeclaredTools).toList();
  }

  // `client_does_not_support` only means this device has not declared it.
  static bool _declarable(StarSphereToolEntry? e) =>
      e != null &&
      (e.available || e.unavailableReason == 'client_does_not_support');

  StarSphereToolActivity? activity(String toolCallId) => _calls[toolCallId];
  Iterable<StarSphereToolActivity> get activities => _calls.values;
  NexaUiDocument? document(String uiId) => _documents[uiId];

  /// Jobs still running (for "ask about my jobs" and the voice companion).
  Iterable<StarSphereToolActivity> get runningJobs => _calls.values.where(
    (a) => a.call.asynchronous && !a.call.status.terminal,
  );

  // ----------------------------------------------------------- catalogue

  StarSphereToolCatalogue? get catalogue => _catalogue;

  /// Why the catalogue is unavailable (e.g. `forbidden`: the token has no
  /// `tools:use` scope; `tools_disabled`).
  String? get catalogueUnavailable => _catalogueError == null
      ? null
      : gatewayErrorCode(_catalogueError!) ?? 'unavailable';

  /// `GET /tools`; availability comes only from here, never from model
  /// names.
  Future<void> refreshCatalogue() async {
    try {
      final catalogue = await api.tools();
      _catalogue = catalogue;
      _catalogueError = null;
      // Tool names and availability only (platform metadata, no user
      // data): shows which tools the platform offers this application.
      // Chunked: one log line holds ~1 KB.
      final available = [
        for (final t in catalogue.tools)
          if (t.available) t.name,
      ];
      final unavailable = [
        for (final t in catalogue.tools)
          if (!t.available) '${t.name}:${t.unavailableReason ?? '?'}',
      ];
      _diagnostics.record('tools.catalogue', {
        'enabled': catalogue.enabled,
        'count': catalogue.tools.length,
        'available_count': available.length,
        'unavailable_count': unavailable.length,
      });
      for (var i = 0; i < available.length; i += 15) {
        _diagnostics.record('tools.catalogue_available', {
          'from': i,
          'names': available.skip(i).take(15).join(','),
        });
      }
      for (var i = 0; i < unavailable.length; i += 10) {
        _diagnostics.record('tools.catalogue_unavailable', {
          'from': i,
          'names': unavailable.skip(i).take(10).join(','),
        });
      }
    } on Object catch (e) {
      _catalogue = null;
      _catalogueError = e;
    }
    // May finish after dispose (refreshed in the background).
    if (!_disposed) notifyListeners();
  }

  // --------------------------------------------------------------- events

  /// Feeds a chat event (from `ChatBloc.toolEvents`).
  void ingest(
    ConversationEvent e, {
    NexaItemSurface surface = NexaItemSurface.chat,
    String? sessionId,
  }) {
    switch (e) {
      case ContractToolCallEvent(:final call):
        final c = NexaToolCall.fromJson(call);
        if (c != null) {
          _onCall(
            c,
            surface: surface,
            sessionId: sessionId ?? e.sessionId.value,
          );
        }
      case ToolCallProgressEvent(:final toolCallId, :final tool, :final state):
        final a = _calls[toolCallId];
        final p = NexaToolCallProgress(
          toolCallId: toolCallId,
          tool: tool,
          state: state,
          waitedSeconds: e.waitedS,
        );
        // Late progress never reopens a finished call.
        if (a != null && !a.call.status.terminal) {
          _calls[toolCallId] = a.copyWith(progress: p);
          notifyListeners();
        }
      case AssetCreatedEvent(:final asset, :final toolCallId):
        final ref = NexaAssetRef.fromJson(asset);
        if (ref != null) onAsset(ref, toolCallId: toolCallId, surface: surface);
      case UiPresentedEvent(:final ui, :final toolCallId):
        onUi(ui, toolCallId: toolCallId, surface: surface);
      case AssistantMessageCompletedEvent(:final delivery?):
        _onDelivered(delivery, sessionId: sessionId ?? e.sessionId.value);
      default:
        break;
    }
  }

  /// Voice: a tool event from the sealed voice channel (same fields as the
  /// SSE events). [toolsSessionId] is `tools.session_id` of the call.
  void ingestVoice(
    String type,
    Map<String, Object?> data, {
    required String? toolsSessionId,
  }) {
    switch (type) {
      case 'tool_call_requested' ||
          'tool_call_updated' ||
          'tool_call_completed' ||
          'tool_call_failed':
        final c = NexaToolCall.fromJson(data);
        if (c != null) {
          _onCall(c, surface: NexaItemSurface.voice, sessionId: toolsSessionId);
        }
      case 'tool_call_progress':
        final id = data['tool_call_id'];
        final a = id is String ? _calls[id] : null;
        if (a != null && !a.call.status.terminal) {
          _calls[a.call.id] = a.copyWith(
            progress: NexaToolCallProgress(
              toolCallId: a.call.id,
              tool: a.call.tool,
              state: '${data['state'] ?? ''}',
              waitedSeconds: data['waited_s'] as int?,
            ),
          );
          notifyListeners();
        }
      case 'asset_created':
        final ref = NexaAssetRef.fromJson(data['asset']);
        if (ref != null) {
          onAsset(
            ref,
            toolCallId: data['tool_call_id'] as String?,
            surface: NexaItemSurface.voice,
          );
        }
      case 'ui_presented':
        if (data['ui'] case final Map<Object?, Object?> ui) {
          onUi(
            ui.cast<String, Object?>(),
            toolCallId: data['tool_call_id'] as String?,
            surface: NexaItemSurface.voice,
            sessionId: toolsSessionId,
          );
        }
    }
  }

  /// Voice: the agent cancelled the reply that requested [toolCallIds]
  /// (`interrupted` with `response_id`). Each of those calls that is still
  /// open is re-read once over HTTPS; a terminal answer (cancelled, failed,
  /// succeeded…) is applied, anything else leaves the card exactly as it is
  /// (never re-run, re-prompted or re-armed). Nothing is closed, answered
  /// or sent locally. Calls of other replies are not touched.
  Future<void> recheckCancelledVoiceCalls(
    List<String> toolCallIds, {
    required String? toolsSessionId,
  }) async {
    for (final id in toolCallIds) {
      final a = _calls[id];
      if (a == null || a.call.status.terminal) continue;
      final sid = _sessionOf[id] ?? toolsSessionId;
      if (sid == null) continue;
      try {
        final c = await api.toolCall(sid, id);
        if (_disposed || _calls[id] == null) continue;
        _diagnostics.record('tool.reply_cancelled_reread', {
          'tool_call_id': id,
          'status': c.status.wire,
        });
        if (c.status.terminal) {
          _onCall(c, surface: a.surface, sessionId: sid);
        }
      } on Object catch (e) {
        _diagnostics.record('tool.reply_cancelled_reread_failed', {
          'tool_call_id': id,
          'gateway_code': gatewayErrorCode(e),
        });
      }
    }
  }

  /// Calls whose outcome is a message of the conversation by now.
  final Set<String> _delivered = {};

  /// Whether the outcome of [toolCallId] was delivered as a message.
  bool isDelivered(String toolCallId) => _delivered.contains(toolCallId);

  /// The outcome of a call that finished later is in the conversation: its
  /// progress ends. Its real end (done or failed) is then read once.
  void _onDelivered(Map<String, Object?> delivery, {String? sessionId}) {
    final id = delivery['tool_call_id'];
    if (id is! String || !_delivered.add(id)) return;
    _recovering.remove(id)?.cancel();
    final a = _calls[id];
    if (a == null || a.call.status.terminal) return;
    _diagnostics.record('tool.delivered', {'tool_call_id': id});
    _calls[id] = a.copyWith(
      call: a.call.withStatus(NexaToolCallStatus.succeeded),
    );
    notifyListeners();
    _schedulePersist();
    final sid = _sessionOf[id] ?? sessionId;
    if (sid != null) unawaited(_readEnd(id, sid));
  }

  Future<void> _readEnd(String id, String sessionId) async {
    final generation = _generation;
    try {
      final c = await api.toolCall(sessionId, id);
      final a = _calls[id];
      if (_disposed || generation != _generation || a == null) return;
      if (c.status.terminal) {
        _calls[id] = a.copyWith(call: c);
        notifyListeners();
      }
    } on Object catch (e) {
      _diagnostics.record('tool.recover_failed', {
        'tool_call_id': id,
        'gateway_code': gatewayErrorCode(e),
      });
    }
  }

  /// The platform's list of the open conversation's unfinished calls
  /// ([ids]) against what is shown: one shown as waiting that is not listed
  /// is read again, one listed shows as still being worked on.
  void reconcilePending(List<String> ids) {
    for (final a in List.of(_calls.values)) {
      final id = a.call.id;
      final sid = _sessionOf[id];
      if (a.call.pending != null && !ids.contains(id) && sid != null) {
        unawaited(_follow(id, sid, at: a.firstSeen));
      } else if (ids.contains(id) &&
          !_delivered.contains(id) &&
          a.call.status == NexaToolCallStatus.succeeded) {
        _calls[id] = a.copyWith(
          call: NexaToolCall(
            id: id,
            tool: a.call.tool,
            arguments: a.call.arguments,
            status: NexaToolCallStatus.running,
            result: const {'pending': <String, Object?>{}},
          ),
        );
        notifyListeners();
      }
    }
  }

  /// Whether [c] is older than what is known: the call already ended, and an
  /// end is final (a duplicated or delayed event, a read or a cached page
  /// from before it).
  bool _outdated(NexaToolCall c) {
    final known = _calls[c.id];
    if (known == null || c.status.terminal) return false;
    if (!known.call.status.terminal) {
      // An earlier progress report that arrived late.
      final a = known.call.pending;
      final b = c.pending;
      return a != null && b != null && b.seq < a.seq;
    }
    _diagnostics.record('tool.outdated_ignored', {
      'tool_call_id': c.id,
      'status': c.status.wire,
      'known': known.call.status.wire,
    });
    return true;
  }

  /// Whether ending [sessionId] would cancel a platform tool call: one that
  /// runs, or a review that waits for the user. A call the provider
  /// finishes later (`result.pending`) is the platform's: it goes on. Device tools are not work
  /// of the platform: they stop with the screen that runs them.
  bool hasOpenWork(String sessionId) => openCalls(sessionId).isNotEmpty;

  /// The platform tool calls open in [sessionId].
  List<String> openCalls(String sessionId) => [
    for (final a in _calls.values)
      if (!a.call.isClient &&
          !a.call.status.terminal &&
          a.call.status != NexaToolCallStatus.unknown &&
          a.call.pending == null &&
          _sessionOf[a.call.id] == sessionId)
        a.call.id,
  ];

  /// Shows the calls left running in a session that is continued: their
  /// state is read, nothing is run or answered again.
  void continueCalls(List<String> ids, {required String sessionId}) {
    for (final id in ids) {
      if (_calls.containsKey(id)) continue;
      _sessionOf[id] = sessionId;
      unawaited(_follow(id, sessionId));
    }
  }

  void _onCall(
    NexaToolCall c, {
    required NexaItemSurface surface,
    String? sessionId,
  }) {
    if (_outdated(c)) return;
    _noteEntity(c);
    if (sessionId != null) _sessionOf[c.id] = sessionId;
    _schedulePersist();
    final existing = _calls[c.id];
    var a =
        existing?.copyWith(call: c) ??
        StarSphereToolActivity(
          call: c,
          firstSeen: DateTime.now().toUtc(),
          surface: surface,
        );
    if (existing == null) {
      media.add(
        NexaToolCallItem(
          id: 'tc:${c.id}',
          createdAt: a.firstSeen,
          toolCallId: c.id,
          surface: surface,
        ),
      );
    }
    final marker = StarSphereToolInteraction.tryParse(c.result?['interaction']);
    if (marker != null) {
      final newer = a.interaction?.interactionId != marker.interactionId;
      a = a.copyWith(interaction: marker, clearError: newer);
      final tapped = _staleTaps[c.id];
      if (newer &&
          tapped != null &&
          marker.interactionId != tapped &&
          c.status == NexaToolCallStatus.awaitingApproval) {
        // The revision the user tapped went stale and this one replaces it
        // (from the re-read, or from a later event): say so, hold Confirm.
        _staleTaps.remove(c.id);
        a = _armed(c.id, a, updated: true);
      }
    }
    if (a.isReview && a.surface == NexaItemSurface.voice) {
      // Voice: the call's tool session has no interaction renderer, so the
      // review (the relayed confirmation card) is answered from the call UI
      // through the approval route, echoing the revision (Draft 4).
      if (c.status == NexaToolCallStatus.awaitingApproval &&
          a.phase == StarSphereLocalPhase.idle) {
        a = a.copyWith(phase: StarSphereLocalPhase.awaitingUser);
      } else if (c.status != NexaToolCallStatus.awaitingApproval &&
          a.phase == StarSphereLocalPhase.awaitingUser) {
        a = a.copyWith(phase: StarSphereLocalPhase.idle);
      }
      if (c.status != NexaToolCallStatus.awaitingApproval) {
        _closeReviewCards(c.id);
      }
    }
    if (surface == NexaItemSurface.voice &&
        !c.isClient &&
        marker == null &&
        c.status == NexaToolCallStatus.awaitingApproval &&
        c.result?['truncated'] == true) {
      // Too large for one voice packet: read the call over HTTPS for its
      // `result.interaction`.
      unawaited(_loadReview(c.id));
    }
    _diagnostics.record('tool.call', {
      'tool_call_id': c.id,
      'tool': c.tool,
      'side': c.side.name,
      'status': c.status.wire,
      'surface': surface.name,
      // Result shape only (member names, no values): shows whether a
      // result carries something renderable (`ui` nexa.ui/1, `interaction`
      // interaction/v1) or only data for the model.
      if (c.result case final r?) ...{
        'result_keys': (r.keys.toList()..sort()).join(','),
        if (r['ui'] case final Map<Object?, Object?> ui)
          'ui_kind': '${ui['kind'] ?? ui['type'] ?? ui['component'] ?? '?'}',
        if (r['interaction'] case final Map<Object?, Object?> ix)
          'interaction_kind': '${ix['kind'] ?? '?'}',
      },
    });
    if (c.isClient && !c.status.terminal && !_answered.contains(c.id)) {
      final tool = _tools[c.tool];
      if (tool == null) {
        // Not declared by this device: refuse cleanly, never run.
        unawaited(_refuseUnknown(c));
      } else if (c.status == NexaToolCallStatus.awaitingApproval &&
          a.phase == StarSphereLocalPhase.idle) {
        a = a.copyWith(phase: StarSphereLocalPhase.awaitingUser);
        if (c.tool == StarSphereTools.themeApply) {
          // The preview is what the user approves.
          final spec = themeSpecOf(c);
          if (spec != null) unawaited(host.theme?.previewSpec(spec));
        }
      } else if (c.status == NexaToolCallStatus.awaitingClient &&
          // A location request in progress (it may wait for the user) is
          // never started twice by a repeated event.
          !_locationRuns.containsKey(c.id) &&
          (a.phase == StarSphereLocalPhase.idle ||
              a.phase == StarSphereLocalPhase.awaitingUser ||
              a.phase == StarSphereLocalPhase.approving)) {
        a = a.copyWith(phase: StarSphereLocalPhase.running);
        _calls[c.id] = a;
        unawaited(_run(c, tool));
      }
    }
    if (c.status.terminal && _locationRuns.containsKey(c.id)) {
      // The platform closed the call (cancelled, expired, reply cut, hang
      // up): stop waiting at once, clear the prompt, answer nothing.
      _answered.add(c.id);
      _endLocation(c.id, StarSphereLocationWaitEnd.cancelled);
      a = a.copyWith(
        phase: a.phase == StarSphereLocalPhase.awaitingUser
            ? StarSphereLocalPhase.idle
            : null,
        clearLocation: true,
      );
    }
    if (c.status.terminal && c.tool == StarSphereTools.themeApply) {
      // Denied/expired/cancelled: drop a preview that was never applied.
      if (c.status != NexaToolCallStatus.succeeded) {
        unawaited(host.theme?.cancelPreview());
      }
    }
    if (!c.isClient &&
        c.status == NexaToolCallStatus.succeeded &&
        existing?.call.status != NexaToolCallStatus.succeeded) {
      unawaited(_adoptResultAsset(c, surface));
      if (!_completed.isClosed) _completed.add(c);
    }
    _calls[c.id] = a;
    notifyListeners();
  }

  /// Server tools that just succeeded (each once), e.g. so the host can
  /// react to `voice.profile.activate`.
  Stream<NexaToolCall> get completed => _completed.stream;
  final StreamController<NexaToolCall> _completed =
      StreamController<NexaToolCall>.broadcast();

  /// A result naming an `asset_id` the client has not seen (no
  /// `asset_created`, e.g. `voice.profile.preview`) is shown from its
  /// metadata, so any tool producing a file needs no SDK change.
  Future<void> _adoptResultAsset(
    NexaToolCall c,
    NexaItemSurface surface,
  ) async {
    final id = c.result?['asset_id'];
    if (id is! String || id.isEmpty) return;
    if (media.items.any((i) => i.id == 'ast:$id')) return;
    try {
      final ref = await api.asset(id);
      if (!_disposed) onAsset(ref, toolCallId: c.id, surface: surface);
    } on Object catch (e) {
      // The card still shows the call's status; nothing is invented.
      _diagnostics.record('tool.result_asset_failed', {
        'tool_call_id': c.id,
        'error': e.runtimeType.toString(),
      });
    }
  }

  String? _session(String toolCallId) =>
      _sessionOf[toolCallId] ?? chatSession();

  Future<void> _refuseUnknown(NexaToolCall c) async {
    final sid = _session(c.id);
    if (sid == null || !_answered.add(c.id)) return;
    try {
      if (c.status == NexaToolCallStatus.awaitingApproval) {
        await api.approve(sid, c.id, granted: false);
      } else if (c.status == NexaToolCallStatus.awaitingClient) {
        await api.answer(
          sid,
          c.id,
          const NexaToolCallAnswer.failure(
            NexaToolCallError(NexaDeviceErrorCodes.unsupported),
          ),
        );
      }
    } on Object catch (e) {
      _diagnostics.record('tool.refuse_failed', {
        'tool_call_id': c.id,
        'gateway_code': gatewayErrorCode(e),
      });
    }
  }

  // ------------------------------------------------------------- approval

  /// The user's decision in the tool card (status `awaiting_approval`).
  ///
  /// For a reviewed proposal ([StarSphereToolActivity.isReview], the phone
  /// during a voice call) the request also echoes `interaction_id`,
  /// `revision` and `payload_version` of the latest `result.interaction`
  /// the user saw. A tap is final; a 409 `stale_revision` re-reads the call
  /// so the newer revision is shown, and is never resubmitted.
  Future<void> decide(String toolCallId, {required bool allow}) async {
    await _decide(toolCallId, allow: allow);
  }

  /// [decide]; returns the gateway refusal code, null when accepted,
  /// [uiEventInFlight] while a decision is already on its way.
  Future<String?> _decide(String toolCallId, {required bool allow}) async {
    final a = _calls[toolCallId];
    final sid = _session(toolCallId);
    if (a == null || sid == null) return 'unavailable';
    if (a.phase == StarSphereLocalPhase.approving) return uiEventInFlight;
    if (a.phase != StarSphereLocalPhase.awaitingUser ||
        a.call.status != NexaToolCallStatus.awaitingApproval) {
      return 'not_awaiting_approval';
    }
    // The revision changed under the user's tap: give them time to read it.
    if (allow && a.isArming()) return reviewUpdatedCode;
    _set(
      toolCallId,
      a.copyWith(phase: StarSphereLocalPhase.approving, clearError: true),
    );
    if (!allow && a.call.tool == StarSphereTools.themeApply) {
      await host.theme?.cancelPreview();
    }
    final seen = a.interaction;
    try {
      final updated = await api.approve(
        sid,
        toolCallId,
        granted: allow,
        interactionId: seen?.interactionId,
        revision: seen?.revision,
        payloadVersion: seen?.payloadVersion,
      );
      // A restored call was marked answered so history never runs; the
      // user's approval is what lets its device step run (once).
      if (allow) _answered.remove(toolCallId);
      _diagnostics.record('tool.approval', {
        'tool_call_id': toolCallId,
        'granted': allow,
        'status': updated.status.wire,
        'interaction_id': ?seen?.interactionId,
        'revision': ?seen?.revision,
      });
      _onCall(updated, surface: a.surface, sessionId: sid);
      final now = _calls[toolCallId]!;
      if (!allow || updated.status != NexaToolCallStatus.awaitingClient) {
        if (now.phase == StarSphereLocalPhase.approving) {
          _set(toolCallId, now.copyWith(phase: StarSphereLocalPhase.idle));
        }
      }
      return null;
    } on Object catch (e) {
      final code = gatewayErrorCode(e) ?? 'network_error';
      _diagnostics.record('tool.approval_refused', {
        'tool_call_id': toolCallId,
        'code': code,
        'interaction_id': ?seen?.interactionId,
        'revision': ?seen?.revision,
      });
      var next = _calls[toolCallId]!.copyWith(
        // A closed call stays closed; otherwise the user may try again.
        phase: code == 'tool_call_closed' || code == 'not_awaiting_approval'
            ? StarSphereLocalPhase.failed
            : StarSphereLocalPhase.awaitingUser,
        localError: code,
      );
      if (code == 'stale_revision' && seen != null) {
        // Confirm is held from this moment (not only once the re-read
        // returns), and the revision that replaces the tapped one, whenever
        // it arrives, carries the "updated" notice.
        final moved = next.interaction?.interactionId != seen.interactionId;
        if (moved) {
          _staleTaps.remove(toolCallId);
        } else {
          _staleTaps[toolCallId] = seen.interactionId;
        }
        next = _armed(toolCallId, next, updated: moved);
      }
      _set(toolCallId, next);
      if (code == 'stale_revision') {
        // A newer revision exists: the card of the one sent sends nothing
        // more; the call is read again so the newer one is shown and the
        // user decides again (never resubmitted).
        if (seen != null) _closeReviewCards(toolCallId, only: seen);
        await _loadReview(toolCallId);
      }
      return code;
    }
  }

  /// Reviewed calls whose tapped revision (`interaction_id`) went stale
  /// before the revision replacing it arrived.
  final Map<String, String> _staleTaps = {};

  /// [a] with approval held for [reviewArmingDelay] (a rebuild is scheduled
  /// for when it ends); with [updated], also flagged
  /// [StarSphereToolActivity.reviewUpdated] (a newer revision replaced the
  /// one the user tapped). The caller stores it.
  StarSphereToolActivity _armed(
    String toolCallId,
    StarSphereToolActivity a, {
    required bool updated,
  }) {
    _armTimers.remove(toolCallId)?.cancel();
    _armTimers[toolCallId] = Timer(reviewArmingDelay, () {
      _armTimers.remove(toolCallId);
      if (!_disposed) notifyListeners();
    });
    if (updated) {
      _diagnostics.record('tool.review_updated', {
        'tool_call_id': toolCallId,
        'interaction_id': ?a.interaction?.interactionId,
        'revision': ?a.interaction?.revision,
      });
    }
    return a.copyWith(
      reviewUpdated: updated ? true : null,
      confirmArmedAt: clock.now().add(reviewArmingDelay),
    );
  }

  final Set<String> _reviewLoads = {};

  /// Reads a reviewed call over HTTPS (`GET …/tool-calls/{id}`) for its
  /// current `result.interaction` (a truncated voice event, or after a
  /// `stale_revision`). Failures leave the call as it is.
  Future<void> _loadReview(String toolCallId) async {
    final sid = _session(toolCallId);
    if (sid == null || !_reviewLoads.add(toolCallId)) return;
    try {
      final full = await api.toolCall(sid, toolCallId);
      final a = _calls[toolCallId];
      if (_disposed || a == null) return;
      _onCall(full, surface: a.surface, sessionId: sid);
    } on Object catch (e) {
      _diagnostics.record('tool.review_load_failed', {
        'tool_call_id': toolCallId,
        'gateway_code': gatewayErrorCode(e),
      });
    } finally {
      _reviewLoads.remove(toolCallId);
    }
  }

  /// The confirmation cards of a decided review send nothing more.
  /// With [only], just the cards that showed that revision.
  void _closeReviewCards(String toolCallId, {StarSphereToolInteraction? only}) {
    for (final d in _documents.values) {
      if (d.toolCallId != toolCallId) continue;
      if (only != null && _cardRevision[d.id] != only.interactionId) continue;
      _expiredUi.add(d.id);
    }
  }

  Future<void> _run(NexaToolCall c, StarSphereDeviceTool tool) async {
    final shown = presenter();
    final context = shown != null && shown.mounted ? shown : null;
    final sid = _session(c.id);
    if (sid == null) return;
    NexaToolCallAnswer answer;
    if (tool.needsUi && context == null) {
      // No screen to show the camera/picker on: the deadline decides.
      _set(
        c.id,
        _calls[c.id]!.copyWith(phase: StarSphereLocalPhase.awaitingUser),
      );
      return;
    }
    if (tool is StarSphereLocationTool) {
      await _runLocation(c, tool, sid);
      return;
    }
    try {
      answer = await tool.run(
        StarSphereToolRunContext(
          context: context,
          upload: _upload,
          download: assetBytes,
          theme: host.theme,
          saveThemePreference: _saveTheme,
          requestMicrophone: microphonePermission(),
        ),
        c,
      );
    } on Object catch (e) {
      answer = NexaToolCallAnswer.failure(
        NexaToolCallError(
          gatewayErrorCode(e) ?? NexaDeviceErrorCodes.deviceError,
          retryable: true,
        ),
      );
    }
    await _answer(c, answer, sid);
  }

  Future<void> _answer(
    NexaToolCall c,
    NexaToolCallAnswer answer,
    String sid,
  ) async {
    if (!_answered.add(c.id)) return; // answer once
    _set(
      c.id,
      _calls[c.id]!.copyWith(
        phase: StarSphereLocalPhase.answering,
        recovery: starSphereRecoveryOf(answer),
      ),
    );
    try {
      final updated = await api.answer(sid, c.id, answer);
      _diagnostics.record('tool.answered', {
        'tool_call_id': c.id,
        'tool': c.tool,
        'ok': answer.ok,
        if (!answer.ok) 'device_code': answer.error!.code,
        // Location reasons are fixed words (never free text): they tell
        // "services off" from "no fix in time" under the same code.
        if (!answer.ok && c.tool == StarSphereTools.location)
          'device_reason': ?answer.error!.message,
        'status': updated.status.wire,
      });
      _set(
        c.id,
        _calls[c.id]!.copyWith(
          call: updated,
          phase: StarSphereLocalPhase.answered,
          localError: answer.ok ? null : answer.error!.code,
        ),
      );
    } on Object catch (e) {
      final code = gatewayErrorCode(e) ?? 'network_error';
      _diagnostics.record('tool.answer_failed', {
        'tool_call_id': c.id,
        'gateway_code': code,
      });
      _set(
        c.id,
        _calls[c.id]!.copyWith(
          phase: StarSphereLocalPhase.failed,
          localError: code,
        ),
      );
    }
  }

  // ------------------------------------------------------------ location

  final Map<String, StarSphereLocationRequest> _locationRuns = {};
  AppLifecycleListener? _locationLifecycle;

  /// Runs an approved location request as a state machine that may wait
  /// for the user and resume ([StarSphereLocationRequest]). Its one answer
  /// goes through [_answer]; a request the platform closed sends nothing.
  Future<void> _runLocation(
    NexaToolCall c,
    StarSphereLocationTool tool,
    String sid,
  ) async {
    final id = c.id;
    String? ended;
    late final StarSphereLocationRequest run;
    run = tool.request(
      call: () => _calls[id]?.call ?? c,
      onState: (state) {
        _diagnostics.record('tool.location_state', {
          'tool_call_id': id,
          'state': state.name,
        });
        final a = _calls[id];
        if (a == null || !identical(_locationRuns[id], run)) return;
        _set(
          id,
          a.copyWith(
            // Waiting for the user is said as such: the surfaces that only
            // know the phase (the compact call panel's "open to continue",
            // the chat's active interaction giving way) show it.
            phase: state.waitsForUser
                ? StarSphereLocalPhase.awaitingUser
                : StarSphereLocalPhase.running,
            location: state,
            locationCanRetry: state == StarSphereLocationState.fixFailed,
          ),
        );
      },
      onResumed: () =>
          _diagnostics.record('tool.location_resumed', {'tool_call_id': id}),
      onWaitEnded: (reason) {
        ended = reason;
        _diagnostics.record('tool.location_wait_ended', {
          'tool_call_id': id,
          'reason': reason,
        });
      },
      stillOpen: () => _locationStillOpen(id, sid),
      inForeground: _appInForeground,
    );
    _locationRuns[id] = run;
    _watchLocationLifecycle();
    run.start();
    final answer = await run.done;
    if (identical(_locationRuns[id], run)) {
      _locationRuns.remove(id);
      _watchLocationLifecycle();
    }
    final a = _calls[id];
    if (_disposed || a == null) return;
    if (answer != null) {
      _calls[id] = a.copyWith(clearLocation: true);
      await _answer(c, answer, sid);
      return;
    }
    if (a.call.status.terminal) return; // closed by the platform: shown as is
    // Nothing may be sent any more (deadline passed, session over, call
    // closed): never run or answered again; its real status is read once.
    _answered.add(id);
    _set(
      id,
      a.copyWith(
        phase: StarSphereLocalPhase.failed,
        localError: a.closedWithCall
            ? callEndedCode
            : ended == StarSphereLocationWaitEnd.deadlinePassed
            ? 'deadline_exceeded'
            : 'tool_call_closed',
        clearLocation: true,
      ),
    );
    unawaited(_loadReview(id));
  }

  static bool _appInForeground() {
    try {
      final state = WidgetsBinding.instance.lifecycleState;
      return state == null || state == AppLifecycleState.resumed;
    } on Object {
      return true; // no widgets binding
    }
  }

  /// Follows the app coming back to the front only while a location
  /// request is open.
  void _watchLocationLifecycle() {
    if (_locationRuns.isEmpty || _disposed) {
      _locationLifecycle?.dispose();
      _locationLifecycle = null;
    } else {
      try {
        _locationLifecycle ??= AppLifecycleListener(
          onResume: recheckLocationRequests,
        );
      } on Object {
        // No widgets binding (a pure Dart host): the request's poll and
        // [recheckLocationRequests] cover it.
      }
    }
  }

  /// Looks again at every waiting location request (the app came back from
  /// the system settings). Called by the SDK on app resume; a request also
  /// polls while the app stays in front. Never shows a system dialog.
  void recheckLocationRequests() {
    for (final run in _locationRuns.values.toList()) {
      unawaited(run.recheck());
    }
  }

  /// Reads the call again before a waiting request reads a fix: only a
  /// call that is still `awaiting_client` is resumed.
  Future<StarSphereCallOpen> _locationStillOpen(String id, String sid) async {
    try {
      final c = await api.toolCall(sid, id);
      final a = _calls[id];
      if (_disposed || a == null || !_locationRuns.containsKey(id)) {
        return StarSphereCallOpen.closed;
      }
      if (c.status == NexaToolCallStatus.awaitingClient) {
        // Keeps the latest `deadline_at`.
        _calls[id] = a.copyWith(call: c);
        return StarSphereCallOpen.open;
      }
      _onCall(c, surface: a.surface, sessionId: sid);
      return StarSphereCallOpen.closed;
    } on Object catch (e) {
      return switch (gatewayErrorCode(e)) {
        'tool_call_not_found' ||
        'session_not_found' ||
        'not_found' ||
        'session_ended' ||
        'session_expired' ||
        'tool_call_closed' => StarSphereCallOpen.closed,
        _ => StarSphereCallOpen.unknown,
      };
    }
  }

  void _endLocation(String toolCallId, String reason) {
    final run = _locationRuns.remove(toolCallId);
    run?.cancel(reason);
    _watchLocationLifecycle();
  }

  /// Opens the system page the waiting location request [toolCallId] needs
  /// (the location page, or the app's settings). The request keeps waiting
  /// and resumes by itself when the user comes back.
  Future<bool> openLocationSettings(String toolCallId) async {
    final run = _locationRuns[toolCallId];
    if (run == null) return false;
    _diagnostics.record('tool.recover', {
      'tool_call_id': toolCallId,
      'recovery': run.state?.name,
    });
    return run.openSettings();
  }

  /// "Try again" on a location request whose fix did not arrive in time
  /// (bounded: [StarSphereLocationRequest.maxFixRetries]).
  Future<void> retryLocation(String toolCallId) async =>
      _locationRuns[toolCallId]?.retry();

  /// "Not now" on a waiting location request (also when its prompt is
  /// dismissed): answered once as cancelled by the user. Does nothing for
  /// a call that is not in its location flow.
  void declineLocation(String toolCallId) =>
      _locationRuns[toolCallId]?.decline();

  /// The chat session or voice call [sessionId] ended: its waiting
  /// location requests stop at once and answer nothing.
  void sessionEnded(String sessionId) {
    for (final id in _locationRuns.keys.toList()) {
      if (_session(id) == sessionId) {
        _locationRuns[id]?.cancel(StarSphereLocationWaitEnd.sessionEnded);
      }
    }
  }

  /// The voice call ended (hang-up, failure, the platform): what that call
  /// was waiting for stops at once and answers nothing. For the owner of
  /// the call, who may not know its tools session id.
  ///
  /// * Its waiting location requests stop.
  /// * Its calls that still wait for the user (a consent or review
  ///   `awaiting_approval`, a device tool `awaiting_client`) are closed on
  ///   the device: they stay in the conversation for display
  ///   ([StarSphereLocalPhase.failed], `localError` [callEndedCode]), can
  ///   no longer be answered, and are never run. Nothing is approved,
  ///   refused or cancelled on the user's behalf; the platform closes them
  ///   with their session. The next call starts with none of them.
  void voiceCallEnded() {
    for (final id in _locationRuns.keys.toList()) {
      if (_calls[id]?.surface == NexaItemSurface.voice) {
        _locationRuns[id]?.cancel(StarSphereLocationWaitEnd.sessionEnded);
      }
    }
    var closed = 0;
    for (final a in _calls.values.toList()) {
      final c = a.call;
      if (a.surface != NexaItemSurface.voice || c.status.terminal) continue;
      final waitsForUser =
          c.status == NexaToolCallStatus.awaitingApproval ||
          (c.isClient && c.status == NexaToolCallStatus.awaitingClient);
      if (!waitsForUser || a.phase == StarSphereLocalPhase.failed) continue;
      _answered.add(c.id);
      _armTimers.remove(c.id)?.cancel();
      _staleTaps.remove(c.id);
      _closeReviewCards(c.id);
      _calls[c.id] = a.copyWith(
        phase: StarSphereLocalPhase.failed,
        localError: callEndedCode,
        clearLocation: true,
      );
      closed++;
    }
    if (closed == 0) return;
    _diagnostics.record('tool.call_ended_closed', {'count': closed});
    _schedulePersist();
    notifyListeners();
  }

  /// `localError` of a call's request that was still waiting for the user
  /// when its voice call ended (nothing was sent).
  static const callEndedCode = 'call_ended';

  /// Opens the system page that fixes a failed device call (location
  /// services, app permissions). Never re-runs the call: the assistant
  /// asks again in the same conversation once the user is ready.
  Future<bool> recover(String toolCallId) async {
    final a = _calls[toolCallId];
    final recovery = a?.recovery;
    if (a == null || recovery == null) return false;
    if (_tools[a.call.tool] case final StarSphereRecoverableTool tool) {
      _diagnostics.record('tool.recover', {
        'tool_call_id': toolCallId,
        'recovery': recovery.name,
      });
      try {
        return await tool.recover(recovery);
      } on Object {
        return false;
      }
    }
    return false;
  }

  /// Stops a running server call or long job (`POST .../cancel`).
  Future<String?> cancel(String toolCallId) async {
    final sid = _session(toolCallId);
    if (sid == null) return 'session_not_found';
    try {
      await api.cancelToolCall(sid, toolCallId);
      return null;
    } on Object catch (e) {
      return gatewayErrorCode(e) ?? 'network_error';
    }
  }

  void _set(String id, StarSphereToolActivity a) {
    _calls[id] = a;
    notifyListeners();
  }

  // ------------------------------------------------------- assets and UI

  Future<String> _upload(Uint8List bytes, String mime, String? name) async {
    final cid = conversation();
    if (cid == null) {
      throw const ContractViolationException('conversation_required');
    }
    final ref = await api.uploadAsset(cid, bytes, mime: mime, filename: name);
    return ref.id;
  }

  Future<void> _saveTheme(String paletteId, NexaAppearance mode) async {
    try {
      final current = await api.preferences();
      await api.putPreferences({
        ...current,
        'theme.palette_id': paletteId,
        'theme.mode': mode.name,
      });
    } on Object catch (e) {
      // The host already persisted locally; the server copy is best effort.
      _diagnostics.record('theme.preference_failed', {
        'gateway_code': gatewayErrorCode(e),
      });
    }
  }

  /// Asset bytes (owner only), cached in memory for this conversation.
  Future<Uint8List> assetBytes(String assetId) {
    if (_bytes.length > 40) _bytes.remove(_bytes.keys.first);
    return _bytes.putIfAbsent(
      assetId,
      () => api.assetContent(assetId).catchError((Object e) {
        _bytes.remove(assetId);
        throw e;
      }),
    );
  }

  void onAsset(
    NexaAssetRef ref, {
    String? toolCallId,
    NexaItemSurface surface = NexaItemSurface.chat,
    DateTime? at,
  }) {
    if (toolCallId != null) {
      final a = _calls[toolCallId];
      if (a != null && a.assets.every((x) => x.id != ref.id)) {
        _calls[toolCallId] = a.copyWith(assets: [...a.assets, ref]);
      }
    }
    // Once per asset: a file this device sent with a message is already in
    // the timeline (with the asset id it was uploaded as).
    if (media.items.any(
      (i) =>
          i.id == 'ast:${ref.id}' ||
          (i is NexaAttachmentItem && i.attachment.remoteId == ref.id),
    )) {
      return;
    }
    media.add(
      NexaAssetItem(
        id: 'ast:${ref.id}',
        createdAt: at ?? DateTime.now().toUtc(),
        asset: ref,
        toolCallId: toolCallId,
        surface: surface,
      ),
    );
    notifyListeners();
  }

  /// A presented document; a truncated (voice) one is read in full from
  /// its tool call. Malformed documents are dropped, never rendered.
  void onUi(
    Map<String, Object?> json, {
    String? toolCallId,
    NexaItemSurface surface = NexaItemSurface.chat,
    String? sessionId,
    DateTime? at,
  }) {
    NexaUiDocument doc;
    try {
      doc = parseNexaUiDocument(
        json,
        toolCallId: toolCallId,
        extensionTypes: host.uiComponents.keys.toSet(),
      );
    } on NexaUiDocumentException catch (e) {
      _diagnostics.record('ui.rejected', {'reason': e.reason});
      return;
    }
    if (sessionId != null && toolCallId != null) {
      _sessionOf[toolCallId] = sessionId;
    }
    final fresh = !_documents.containsKey(doc.id);
    _documents[doc.id] = doc;
    _diagnostics.record('ui.presented', {
      'ui_id': doc.id,
      'tool_call_id': toolCallId,
      'surface': surface.name,
      'fresh': fresh,
    });
    if (fresh && toolCallId != null) {
      // The revision this card shows: a tap on it never approves a newer one.
      final shown = _calls[toolCallId]?.interaction?.interactionId;
      if (shown != null) _cardRevision[doc.id] = shown;
    }
    if (fresh) {
      media.add(
        NexaUiDocumentItem(
          id: 'ui:${doc.id}',
          createdAt: at ?? DateTime.now().toUtc(),
          uiId: doc.id,
          surface: surface,
        ),
      );
    }
    notifyListeners();
    if (doc.truncated && toolCallId != null) unawaited(_loadFull(doc));
  }

  Future<void> _loadFull(NexaUiDocument doc) async {
    final sid = _session(doc.toolCallId!);
    if (sid == null) return;
    try {
      final call = await api.toolCall(sid, doc.toolCallId!);
      final ui = call.result?['ui'];
      if (ui is Map) {
        final full = parseNexaUiDocument(
          ui.cast<String, Object?>(),
          toolCallId: doc.toolCallId,
          extensionTypes: host.uiComponents.keys.toSet(),
        );
        _documents[doc.id] = full;
        notifyListeners();
      }
    } on Object catch (e) {
      _diagnostics.record('ui.full_failed', {
        'gateway_code': gatewayErrorCode(e),
      });
    }
  }

  // ------------------------------------------------- nexa.ui/1 selections

  /// The local value of [componentId] in document [uiId] (option ids,
  /// switch/slider/input value), optimistic until the assistant answers.
  Object? uiValue(String uiId, String componentId) =>
      _uiValues[uiId]?[componentId];

  void setUiValue(String uiId, String componentId, Object? value) {
    _uiValues.putIfAbsent(uiId, () => {})[componentId] = value;
    notifyListeners();
    _schedulePersist();
  }

  /// Result of [sendUiEvent] for a second tap on a component whose event
  /// is still on its way (nothing was sent; not an error to show).
  static const uiEventInFlight = 'in_flight';

  /// Used while no chat view provides [uiEventSink] (a voice-only call):
  /// the client posts the event on the conversation's chat session.
  Future<String?> Function(NexaUiEvent event)? fallbackUiEventSink;

  final Set<String> _uiInFlight = {};
  final Set<String> _expiredUi = {};

  /// The gateway said this document is no longer current
  /// (`unknown_ui_component`/`unknown_ui_option`): it stays visible but
  /// greyed out and sends nothing more.
  bool isUiExpired(String uiId) => _expiredUi.contains(uiId);

  void markUiExpired(String uiId) {
    if (_expiredUi.add(uiId)) notifyListeners();
  }

  /// An event of [componentId] in document [uiId] is on its way.
  bool isUiEventInFlight(String uiId, String componentId) =>
      _uiInFlight.contains('$uiId:$componentId');

  /// Sends [event]; returns the gateway error code when refused, null when
  /// accepted, [uiEventInFlight] when the same component is already
  /// sending (one tap, one event).
  Future<String?> sendUiEvent(NexaUiEvent event) async {
    final key = '${event.uiId}:${event.componentId}';
    final review = _reviewOf(event);
    if (review != null) {
      // The relayed confirmation card of a reviewed proposal during a call:
      // its confirm/cancel is the tap on the tool-call approval route, with
      // the revision the user saw (interaction/v1 §8).
      if (_staleCard(event.uiId, _calls[review]!)) {
        // An older revision's card: nothing is sent; the newer one shows.
        markUiExpired(event.uiId);
        return 'stale_revision';
      }
      if (!_uiInFlight.add(key)) return uiEventInFlight;
      notifyListeners();
      try {
        return await _decide(review, allow: event.event == 'confirm');
      } finally {
        _uiInFlight.remove(key);
        if (!_disposed) notifyListeners();
      }
    }
    if (!_uiInFlight.add(key)) return uiEventInFlight;
    notifyListeners();
    try {
      final sink = uiEventSink ?? fallbackUiEventSink;
      if (sink == null) return 'unavailable';
      return await sink(event);
    } finally {
      _uiInFlight.remove(key);
      if (!_disposed) notifyListeners();
    }
  }

  /// The tool call a confirmation card event answers when that call is a
  /// reviewed proposal shown in a voice call (`cf_<tool_call_id>`).
  String? _reviewOf(NexaUiEvent event) {
    if (event.event != 'confirm' && event.event != 'cancel') return null;
    final id = event.componentId;
    if (!id.startsWith('cf_')) return null;
    final a = _calls[id.substring(3)];
    if (a == null || !a.isReview || a.surface != NexaItemSurface.voice) {
      return null;
    }
    return a.call.id;
  }

  /// Interaction id each confirmation card showed when it arrived.
  final Map<String, String> _cardRevision = {};

  /// Whether card [uiId] shows an older revision than its call's latest.
  bool _staleCard(String uiId, StarSphereToolActivity a) {
    final shown = _cardRevision[uiId];
    return shown != null && shown != a.interaction?.interactionId;
  }

  // ------------------------------------------------- pending state (D-01)

  bool _persistQueued = false;

  /// Writes the pending state after the current event (several changes in
  /// one turn become one write).
  void _schedulePersist() {
    if (pendingStore == null || _persistQueued || _disposed) return;
    _persistQueued = true;
    scheduleMicrotask(() {
      _persistQueued = false;
      unawaited(flushPending());
    });
  }

  /// Writes the pending state now (tests, and before leaving).
  Future<void> flushPending() async {
    final store = pendingStore;
    final cid = (pendingConversation ?? conversation)();
    if (store == null || cid == null) return;
    try {
      await store.save(cid, _pendingSnapshot());
    } on Object catch (e) {
      _diagnostics.record('tool.pending_save_failed', {
        'error': e.runtimeType.toString(),
      });
    }
  }

  /// Unfinished calls (with the session that can answer them) and the
  /// form values the user typed. No arguments, results or message text.
  StarSpherePendingState _pendingSnapshot() => StarSpherePendingState(
    calls: {
      for (final a in _calls.values)
        if (!a.call.status.terminal && _sessionOf[a.call.id] != null)
          a.call.id: StarSpherePendingCall(
            sessionId: _sessionOf[a.call.id]!,
            status: a.call.status.wire,
            seenAt: a.firstSeen,
          ),
    },
    uiValues: {
      for (final e in _uiValues.entries)
        if (_jsonSafeMap(e.value) case final safe when safe.isNotEmpty)
          e.key: safe,
    },
  );

  static Map<String, Object?> _jsonSafeMap(Map<String, Object?> m) => {
    for (final e in m.entries)
      if (_jsonSafe(e.value)) e.key: e.value,
  };

  static bool _jsonSafe(Object? v) => switch (v) {
    null || bool() || num() || String() => true,
    final List<Object?> l => l.every(_jsonSafe),
    final Map<Object?, Object?> m =>
      m.keys.every((k) => k is String) && m.values.every(_jsonSafe),
    _ => false,
  };

  /// Loads the pending state of [conversationId] saved by an earlier run:
  /// the sessions that can answer its calls, and the form values. Call
  /// before [restore].
  Future<void> importPending(String conversationId) async {
    final store = pendingStore;
    if (store == null) return;
    final StarSpherePendingState saved;
    try {
      saved = await store.load(conversationId);
    } on Object {
      return;
    }
    if (_disposed) return;
    for (final MapEntry(:key, :value) in saved.calls.entries) {
      _sessionOf.putIfAbsent(key, () => value.sessionId);
    }
    for (final MapEntry(:key, :value) in saved.uiValues.entries) {
      final mine = _uiValues.putIfAbsent(key, () => {});
      for (final e in value.entries) {
        mine.putIfAbsent(e.key, () => e.value);
      }
    }
    if (saved.uiValues.isNotEmpty) notifyListeners();
  }

  // ------------------------------------------------------ history resume

  final Map<String, Timer> _recovering = {};
  int _generation = 0;

  /// Restores the media of a reopened conversation from its history
  /// messages (`message_parts`): attachments and generated files, deleted
  /// files, tool results and errors, and presented documents. Restored
  /// calls never run or ask again; a job still `running` is followed with
  /// `GET .../tool-calls/{id}` in its original session until it ends.
  void restore(List<StarSphereMessage> messages) {
    final requests = <String, (NexaToolCall, StarSphereMessage)>{};
    final done = <String>{};
    for (final m in messages) {
      if (m.delivery case final d?) _onDelivered(d, sessionId: m.sessionId);
    }
    for (final m in messages) {
      final at = m.createdAt ?? DateTime.now().toUtc();
      if (m.delivery case final d?) {
        if (d['ui'] case final Map<Object?, Object?> ui) {
          onUi(
            ui.cast<String, Object?>(),
            toolCallId: d['tool_call_id'] as String?,
            sessionId: m.sessionId,
            at: at,
          );
        }
      }
      final sid = m.sessionId;
      for (final (i, p) in m.parts.indexed) {
        switch (p['type']) {
          case 'image' || 'file':
            if (NexaAssetRef.fromPart(p) case final ref?) {
              onAsset(ref, at: at);
            }
          case 'deleted_asset':
            onAsset(NexaAssetRef.deleted('${m.id}:$i'), at: at);
          case 'tool_request':
            if (NexaToolCall.fromJson({...p, 'status': 'unknown'})
                case final c?) {
              requests[c.id] = (c, m);
            }
          case 'tool_result' || 'tool_error':
            final c = _storedCall(p);
            if (c == null) continue;
            done.add(c.id);
            final known = requests[c.id]?.$1;
            _restoreCall(
              NexaToolCall(
                id: c.id,
                tool: c.tool,
                status: c.status,
                arguments: known?.arguments ?? c.arguments,
                result: c.result,
                error: c.error,
                asynchronous:
                    c.status == NexaToolCallStatus.running && c.pending == null,
              ),
              at: requests[c.id]?.$2.createdAt ?? at,
              sessionId: sid,
            );
            if (c.result?['ui'] case final Map<Object?, Object?> ui) {
              onUi(
                ui.cast<String, Object?>(),
                toolCallId: c.id,
                sessionId: sid,
                at: at,
              );
            }
        }
      }
    }
    // A request without a stored result: only its live status says what
    // happened (expired, still running…); nothing is assumed.
    for (final MapEntry(key: id, value: (c, m)) in requests.entries) {
      // The message may not say which session holds the call (a voice call's
      // tools session): use the one saved by an earlier run.
      final sid = m.sessionId ?? _sessionOf[id];
      if (done.contains(id) || sid == null) continue;
      // Its end is known (the event came before the stored result).
      if (_calls[id]?.call.status.terminal ?? false) continue;
      // Known from the chat's live session and not answered yet (waiting
      // for the user, or its device tool is running): its events say what
      // happens to it. Marking it as history would swallow its answer.
      if (sid == chatSession() &&
          _calls.containsKey(id) &&
          !_answered.contains(id)) {
        // A platform call that runs is read once: its end may have been
        // stored while no event could arrive.
        final known = _calls[id]!.call;
        if (!known.isClient && known.status == NexaToolCallStatus.running) {
          unawaited(recheckCancelledVoiceCalls([id], toolsSessionId: sid));
        }
        continue;
      }
      unawaited(_follow(id, sid, at: m.createdAt, request: c));
    }
  }

  /// The call of a stored `tool_result` / `tool_error` part. A provider's
  /// "pending" is stored as it was told to the model (`{status: pending,
  /// job, message?}`): still owed, unless its outcome was delivered.
  NexaToolCall? _storedCall(Map<String, Object?> p) {
    final result = p['result'];
    final status = p['type'] == 'tool_error'
        ? 'failed'
        : p['status'] ?? 'unknown';
    final told = result is Map ? result : p;
    if (status != 'pending' &&
        !(told['status'] == 'pending' && told['job'] is Map)) {
      return NexaToolCall.fromJson({...p, 'status': status});
    }
    final id = p['tool_call_id'];
    final job = told['job'];
    return NexaToolCall.fromJson({
      ...p,
      'status': _delivered.contains(id) ? 'succeeded' : 'running',
      'result': {
        'pending': {if (job is Map) ...job, 'message': ?told['message']},
      },
    });
  }

  void _restoreCall(
    NexaToolCall c, {
    required DateTime at,
    required String? sessionId,
  }) {
    if (_outdated(c)) return;
    if (sessionId != null) _sessionOf[c.id] = sessionId;
    _noteEntity(c);
    _answered.add(c.id); // history is never executed or answered again
    final existing = _calls[c.id];
    _calls[c.id] =
        existing?.copyWith(call: c) ??
        StarSphereToolActivity(call: c, firstSeen: at);
    if (existing == null) {
      media.add(
        NexaToolCallItem(id: 'tc:${c.id}', createdAt: at, toolCallId: c.id),
      );
    }
    // A restored call that still waits for approval can be approved or
    // denied again by the user (never by itself), in its own session.
    final restored = _calls[c.id]!;
    if (c.status == NexaToolCallStatus.awaitingApproval &&
        _sessionOf[c.id] != null &&
        restored.phase == StarSphereLocalPhase.idle) {
      _calls[c.id] = restored.copyWith(
        phase: StarSphereLocalPhase.awaitingUser,
      );
    }
    notifyListeners();
    _schedulePersist();
    if (!c.status.terminal && sessionId != null) {
      unawaited(_follow(c.id, sessionId, at: at));
    }
  }

  /// Reads a restored call until it is terminal (5 s, slowing to 30 s).
  Future<void> _follow(
    String id,
    String sessionId, {
    DateTime? at,
    NexaToolCall? request,
    int attempt = 0,
  }) async {
    _recovering.remove(id)?.cancel();
    final generation = _generation;
    try {
      final c = await api.toolCall(sessionId, id);
      if (generation != _generation) return; // conversation changed
      _restoreCall(c, at: at ?? DateTime.now().toUtc(), sessionId: null);
      // Its outcome comes as a message: nothing to ask for again.
      if (c.pending != null) return;
      if (c.status.terminal) {
        _diagnostics.record('tool.recovered', {
          'tool_call_id': id,
          'status': c.status.wire,
        });
        if (c.result?['ui'] case final Map<Object?, Object?> ui) {
          onUi(ui.cast<String, Object?>(), toolCallId: id, at: at);
        }
        if (c.status == NexaToolCallStatus.succeeded) {
          await _restoreRecentAssets();
        }
        return;
      }
    } on Object catch (e) {
      if (generation != _generation) return;
      final code = gatewayErrorCode(e);
      _diagnostics.record('tool.recover_failed', {
        'tool_call_id': id,
        'gateway_code': code,
      });
      final a = _calls[id];
      if (a != null) {
        _set(id, a.copyWith(localError: code ?? 'network_error'));
      }
      // No scope / no such call: the status cannot be read; stop asking.
      if (code == 'forbidden' ||
          code == 'tool_call_not_found' ||
          code == 'session_not_found' ||
          code == 'not_found') {
        return;
      }
    }
    if (attempt >= 120) return;
    final delay = Duration(seconds: (5 + attempt * 5).clamp(5, 30));
    _recovering[id] = Timer(
      delay,
      () => unawaited(
        _follow(id, sessionId, at: at, request: request, attempt: attempt + 1),
      ),
    );
  }

  /// A recovered job finished: its file is in the newest messages.
  Future<void> _restoreRecentAssets() async {
    final cid = conversation();
    if (cid == null) return;
    try {
      final page = await api.messages(cid, limit: 20);
      for (final m in page.items) {
        for (final p in m.parts) {
          if (NexaAssetRef.fromPart(p) case final ref?) {
            onAsset(ref, at: m.createdAt);
          }
        }
      }
    } on Object catch (e) {
      _diagnostics.record('tool.recover_assets_failed', {
        'gateway_code': gatewayErrorCode(e),
      });
    }
  }

  /// Deletes an asset the user owns (`DELETE /assets/{id}`); the item
  /// becomes the "deleted" placeholder. Returns the gateway error code.
  Future<String?> deleteAsset(String assetId) async {
    try {
      await api.deleteAsset(assetId);
    } on Object catch (e) {
      final code = gatewayErrorCode(e) ?? 'network_error';
      if (code != 'asset_not_found') return code;
    }
    _bytes.remove(assetId)?.ignore();
    for (final MapEntry(:key, :value) in _calls.entries.toList()) {
      if (value.assets.any((x) => x.id == assetId)) {
        _calls[key] = value.copyWith(
          assets: [
            for (final x in value.assets)
              x.id == assetId ? NexaAssetRef.deleted(assetId) : x,
          ],
        );
      }
    }
    final item = media.items.whereType<NexaAssetItem>().where(
      (i) => i.asset.id == assetId,
    );
    for (final it in item.toList()) {
      media.replace(
        NexaAssetItem(
          id: it.id,
          createdAt: it.createdAt,
          asset: NexaAssetRef.deleted(assetId),
          toolCallId: it.toolCallId,
          surface: it.surface,
        ),
      );
    }
    notifyListeners();
    return null;
  }

  /// Forgets everything (new conversation).
  void reset() {
    for (final t in _recovering.values) {
      t.cancel();
    }
    _recovering.clear();
    for (final t in _armTimers.values) {
      t.cancel();
    }
    _armTimers.clear();
    _staleTaps.clear();
    _cancelLocations();
    _generation++;
    _calls.clear();
    _documents.clear();
    _sessionOf.clear();
    _answered.clear();
    _delivered.clear();
    _uiValues.clear();
    _uiInFlight.clear();
    _expiredUi.clear();
    _cardRevision.clear();
    _bytes.clear();
    notifyListeners();
  }

  void _cancelLocations() {
    final runs = _locationRuns.values.toList();
    _locationRuns.clear();
    for (final run in runs) {
      run.cancel(StarSphereLocationWaitEnd.reset);
    }
    _watchLocationLifecycle();
  }

  @override
  void dispose() {
    _disposed = true;
    _cancelLocations();
    unawaited(_completed.close());
    for (final t in _recovering.values) {
      t.cancel();
    }
    _recovering.clear();
    for (final t in _armTimers.values) {
      t.cancel();
    }
    _armTimers.clear();
    super.dispose();
  }
}
