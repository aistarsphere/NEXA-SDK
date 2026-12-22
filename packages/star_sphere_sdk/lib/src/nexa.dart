import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart'
    show
        AppLifecycleState,
        BuildContext,
        MaterialPageRoute,
        Navigator,
        Widget,
        WidgetsBinding,
        WidgetsBindingObserver;
import 'package:get_it/get_it.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/di/sdk_injector.dart';
import 'package:star_sphere_sdk/src/features/assistant/nexa_assistant_options.dart';
import 'package:star_sphere_sdk/src/features/assistant/nexa_assistant_view.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_screen.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart';
import 'package:star_sphere_sdk/src/features/chat/star_sphere_chat.dart';
import 'package:star_sphere_sdk/src/features/chat/star_sphere_chat_cache.dart';
import 'package:star_sphere_sdk/src/features/conversation/conversation_coordinator.dart';
import 'package:star_sphere_sdk/src/features/conversation/star_sphere_conversation_guard.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_host_capabilities.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_surface_controller.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_surface_presentation.dart';
import 'package:star_sphere_sdk/src/features/history/labeeb_conversations_api.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_call_interactions.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_snapshots.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_receipt_entities.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_conversation_media.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_device_actions.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_pending_store.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart'
    show StarSphereToolTitles;
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/tools/sdk_temp_files.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_lifecycle.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_state.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/nexa_voice_view.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_attention.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_voice_session_store.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_message_options.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_recorder_port.dart';
import 'package:star_sphere_sdk/src/identity/nexa_installation.dart';
import 'package:star_sphere_sdk/src/nexa_overrides.dart';
import 'package:star_sphere_sdk/src/nexa_ui_settings.dart';
import 'package:star_sphere_sdk/src/session/session_manager.dart';
import 'package:star_sphere_sdk/src/session/session_store.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart' show NexaThemeOverrides;
import 'package:uuid/uuid.dart';

/// Entry point of the NEXA SDK.
///
/// ```dart
/// final nexa = await StarSphere.initialize(
///   config: StarSphereConfig(
///     applicationId: 'app_123',
///     gatewayBaseUri: Uri.parse('https://gw.staging.nexa.example'),
///     environment: NexaEnvironment.staging,
///     languageTag: 'ar',
///     requestedCapabilities: {NexaCapability.textChat, NexaCapability.toolCalling},
///   ),
///   auth: MyBackendAuthProvider(), // fetches a short-lived session token
/// );
/// nexa.lifecycle.listen(print);
/// await nexa.openChat(context);
/// ```
abstract final class StarSphere {
  static StarSphereClient? _client;
  static bool _initializing = false;

  /// Initialises the SDK. Call once; call [StarSphereClient.dispose] before
  /// initialising again (e.g. on logout).
  ///
  /// [sessionStore] (one per application and signed-in account, e.g.
  /// `JsonFileSessionStore.forAccount`) keeps the open chat session across
  /// restarts: the next launch continues it instead of opening another
  /// one. Without it the session lives in memory only.
  ///
  /// [voiceSessionStore] (one per application and signed-in account, e.g.
  /// `JsonFileVoiceSessionStore.forAccount`) lists the voice session of a
  /// running call (ids only): a call that died with its process is ended
  /// before the next one is created, instead of the platform refusing it
  /// (`429 rate_limited`) until the old session expires there.
  static Future<StarSphereClient> initialize({
    required StarSphereConfig config,
    required StarSphereAuthProvider auth,
    NexaOverrides overrides = const NexaOverrides(),
    NexaVoiceOptions voiceOptions = const NexaVoiceOptions(),
    NexaClientToolOptions clientTools = const NexaClientToolOptions(),
    NexaHistoryOptions? history,
    NexaInstallationIdStore? installationStore,
    NexaHostCapabilities host = const NexaHostCapabilities(),
    StarSpherePendingStore? pendingStore,
    InteractionSnapshotStore? interactionSnapshots,
    StarSphereSessionStore? sessionStore,
    StarSphereVoiceSessionStore? voiceSessionStore,
    StarSphereChatCache? chatCache,
  }) async {
    // Checked and set before the first `await`: a second call while this
    // one is still pending is refused like a second call after it.
    if (_client != null || _initializing) {
      throw const ConfigurationException(
        'StarSphere.initialize called twice. Dispose the existing client first.',
      );
    }
    _initializing = true;
    try {
      return await _initialize(
        config: config,
        auth: auth,
        overrides: overrides,
        voiceOptions: voiceOptions,
        clientTools: clientTools,
        history: history,
        installationStore: installationStore,
        host: host,
        pendingStore: pendingStore,
        interactionSnapshots: interactionSnapshots,
        sessionStore: sessionStore,
        voiceSessionStore: voiceSessionStore,
        chatCache: chatCache,
      );
    } on Object {
      // Failed after the client was assigned (its container and
      // subscriptions exist): release it, or every later call would be
      // refused as "called twice". The original error is the one reported.
      final partial = _client;
      if (partial != null) {
        try {
          await partial.dispose();
        } on Object {
          // Best effort.
        }
        _client = null;
      }
      rethrow;
    } finally {
      _initializing = false;
    }
  }

  static Future<StarSphereClient> _initialize({
    required StarSphereConfig config,
    required StarSphereAuthProvider auth,
    required NexaOverrides overrides,
    required NexaVoiceOptions voiceOptions,
    required NexaClientToolOptions clientTools,
    required NexaHistoryOptions? history,
    required NexaInstallationIdStore? installationStore,
    required NexaHostCapabilities host,
    required StarSpherePendingStore? pendingStore,
    required InteractionSnapshotStore? interactionSnapshots,
    required StarSphereSessionStore? sessionStore,
    required StarSphereVoiceSessionStore? voiceSessionStore,
    StarSphereChatCache? chatCache,
  }) async {
    config.validate();
    final injector = buildSdkInjector(
      config: config,
      authProvider: auth,
      overrides: overrides,
      voiceOptions: voiceOptions,
    );
    final installation = await NexaInstallation.load(
      installationStore ?? InMemoryInstallationIdStore(),
    );
    // Correlation only; authentication stays the SDK session token.
    injector<Dio>().options.headers['X-Nexa-Installation-Id'] = installation.id;
    final api = StarSphereSdkClient(injector<Dio>());
    // A real gateway (no mock transport): labeeb.sdk/1 server history.
    final contract = overrides.chatTransport == null;
    final serverHistory =
        history != null &&
            contract &&
            history.server is UnavailableConversationsApi
        ? NexaHistoryOptions(
            cache: history.cache,
            server: StarSphereConversationsApi(api),
            maxCachedConversations: history.maxCachedConversations,
            maxCachedMessages: history.maxCachedMessages,
            pageSize: history.pageSize,
            retentionNotice: history.retentionNotice,
            onClearHostData: history.onClearHostData,
          )
        : history;
    final client = StarSphereClient._(
      config,
      injector,
      clientTools,
      serverHistory,
      installation,
      host,
      api,
    );
    _client = client;
    // An opened chat shows the messages last loaded on this device at once
    // (per account, when the host supplies a file cache).
    client.chatCache = chatCache ?? StarSphereChatCache.memory();
    StarSphereToolTitles.host = clientTools.toolTitle;
    unawaited(client.chatCache.load());
    // labeeb.sdk/1: declare the device tools this client can run, and join
    // a server-owned conversation (tools, attachments and voice need one).
    client._sessions.clientToolsProvider = client.toolCalls.declaredTools;
    // The open chat session survives a restart when the host supplies a
    // store (per application and account): the next launch continues it
    // instead of opening another one.
    client._sessions.sessionStore = sessionStore;
    // Leaving a chat never cancels what runs in it, and results that come
    // later reach the conversation (see [StarSphereClient.syncConversation]).
    client._sessions
      ..hasOpenWork = ((id) =>
          client.toolCalls.hasOpenWork(id.value) ||
          client.interactions.hasOpenWork(
            id.value,
            delivered: client.toolCalls.isDelivered,
          ))
      ..openCallsOf = ((id) => client.toolCalls.openCalls(id.value))
      ..onCallsContinued = ((id, calls) =>
          client.toolCalls.continueCalls(calls, sessionId: id.value))
      ..onHistoryMayHaveChanged = client._syncQuietly
      ..parkedWork = client._parkedWork
      ..onConversationUpdated = client._onConversationUpdated
      ..onWaiting = client.chatCache.markWaiting
      ..onSeen = (cid, m) {
        final shown = StarSphereMessage(
          id: m.id.value,
          role: m.role.name,
          text: m.text,
          createdAt: m.createdAt,
        );
        if (client.chatCache.noteShown(cid, shown)) {
          client.history?.noteRowsChanged();
        }
        client._onSeen(cid, m);
      };
    // Unfinished tool calls and half-filled forms survive a restart when
    // the host supplies a store (per account).
    client.toolCalls
      ..entities = client.receiptEntities
      ..pendingStore = pendingStore
      ..pendingConversation = (() => client.conversations.conversationId)
      ..fallbackUiEventSink = client._sendUiEventOnChatSession;
    // interaction/v1 (reviews, forms, cards): session events from the open
    // chats; bound to each session as it starts (restore when granted).
    // With a snapshot store (per account and application, from the host)
    // the chips of earlier sessions survive a session end and a restart.
    client.interactions
      ..snapshots = interactionSnapshots
      ..conversation = (() => client.conversations.conversationId);
    client
      .._interactionEvents = client._sessions.interactionEvents.listen(
        client.interactions.ingest,
      )
      .._sessionLifecycle = client._sessions.lifecycle.listen(
        client._onSessionLifecycle,
      );
    client
      .._serverConversations = contract
      .._sessions.coordinator = client.conversations;
    // A conversation the server no longer knows leaves the history cache.
    final cachedHistory = client.history;
    if (cachedHistory != null) {
      // A live call's conversation is never deleted under it.
      cachedHistory.deletionGuard = (scope, id) =>
          client.conversationDeletionBlock(scope, conversationId: id);
      client.conversations.onStaleConversation = (id) =>
          unawaited(cachedHistory.forgetConversation(id));
      if (contract) {
        cachedHistory
          ..localUnread = client._unreadOf
          ..onServerRows = ((rows) => unawaited(client._countUnread(rows)));
      }
      cachedHistory.onLocalDeletion = (scope, ids) async {
        // The messages kept on the device go with their conversation, and
        // so does a session left running in it.
        switch (scope) {
          case NexaDeletionScope.conversation || NexaDeletionScope.allVoice:
            ids.forEach(client.chatCache.remove);
            client._sessions.forgetParked(ids);
          case NexaDeletionScope.assets:
            break;
          case NexaDeletionScope.localCache:
            await client.chatCache.clear();
          case NexaDeletionScope.allConversations ||
              NexaDeletionScope.allChats ||
              NexaDeletionScope.everything:
            await client.chatCache.clear();
            client._sessions.forgetParked();
        }
        if (interactionSnapshots != null) {
          switch (scope) {
            case NexaDeletionScope.conversation || NexaDeletionScope.allVoice:
              client.interactions.forgetSnapshots(ids);
              client._callInteractions?.controller.forgetSnapshots(ids);
              for (final id in ids) {
                await interactionSnapshots.remove(id);
              }
            case NexaDeletionScope.assets:
              break;
            case NexaDeletionScope.localCache:
              // The conversations stay; only the device copy goes.
              await interactionSnapshots.clear();
            case NexaDeletionScope.allConversations ||
                NexaDeletionScope.allChats ||
                NexaDeletionScope.everything:
              client.interactions.forgetSnapshots();
              client._callInteractions?.controller.forgetSnapshots();
              await interactionSnapshots.clear();
          }
        }
      };
    }
    if (contract) {
      client._resume = _AppResume(client._onAppResumed)..attach();
      client._sessions
        ..historyLoader = client._earlierMessages
        ..cachedHistory = client._cachedEarlier
        ..conversationGone = (id) async {
          try {
            await api.conversation(id);
            return false;
          } on Object catch (e) {
            return isConversationNotFound(e);
          }
        };
    }
    if (injector.isRegistered<NexaVoiceController>()) {
      // Tools in a call: same lifecycle, answered in `tools.session_id`.
      final voice = injector<NexaVoiceController>()
        // The open voice session survives a process death when the host
        // supplies a store (per application and account): the next call
        // ends it first instead of being refused until it expires.
        ..sessionMemory = voiceSessionStore
        ..clientToolsProvider = client.toolCalls.declaredTools
        // interaction/v1 §9.1: the same renderers as chat, for the call's
        // tool session (empty when the host did not opt in).
        ..requestedCapabilitiesProvider = (() =>
            config.interactions.requestedTokens);
      if (contract) {
        voice.turnReporter = (cid, vsid, role, text, turnId) =>
            client.api.reportVoiceTurns(
              cid,
              voiceSessionId: vsid,
              turns: [
                StarSphereVoiceTurn(
                  role: role,
                  text: text,
                  clientTurnId: turnId,
                ),
              ],
            );
      }
      // The call's requests belong to the conversation: with the call
      // view closed they wait here, and the call control says so.
      voice.attention = StarSphereCallAttention(
        tools: client.toolCalls,
        interactions: client.callInteractions.controller,
        surfaces: voice.callSurfaces,
        call: voice.state,
        callActive: () => voice.state.value.isActive,
        diagnostics: injector<NexaDiagnostics>(),
      );
      client._voiceLifecycle = NexaVoiceLifecycle(voice)..attach();
      client._voiceEnded = voice.events
          .where((e) => e is NexaVoiceEnded)
          .listen((_) => unawaited(client._reconcileAfterCall(voiceOptions)));
      client._voiceCall = voice.toolSessions.listen(
        (t) => unawaited(
          client.callInteractions.begin(
            t.toolsSessionId,
            t.grantedCapabilities,
          ),
        ),
      );
      client._voiceCallEnded = voice.events
          .where((e) => e is NexaVoiceEnded)
          .listen((_) {
            // A location request that call asked for stops waiting at once
            // and answers nothing further.
            client.toolCalls.voiceCallEnded();
            unawaited(client.callInteractions.end());
          });
      // A call that failed leaves `isActive` without a `NexaVoiceEnded`
      // (it can be called again): its waiting requests end with it too, so
      // the next call inherits none.
      var callLive = voice.state.value.isActive;
      void onCallState() {
        final now = voice.state.value.isActive;
        if (callLive && !now) {
          client.toolCalls.voiceCallEnded();
          unawaited(client.callInteractions.end());
        }
        callLive = now;
      }

      voice.state.addListener(onCallState);
      client._callStateListener = onCallState;
      client._voiceTools = voice.toolEvents.listen(
        (e) => client.toolCalls.ingestVoice(
          e.type,
          e.fields,
          toolsSessionId: e.toolsSessionId,
        ),
      );
      client._voiceCancelledReplies = voice.cancelledReplies.listen(
        (r) => unawaited(
          client.toolCalls.recheckCancelledVoiceCalls(
            r.toolCallIds,
            toolsSessionId: r.toolsSessionId,
          ),
        ),
      );
      if (voice.restartsOnVoiceActivation) {
        client._voiceActivation = client.toolCalls.completed
            .where((c) => c.tool == StarSphereTools.voiceProfileActivate)
            .listen((_) => unawaited(voice.restartForNewVoice()));
      }
    }
    final credentials = injector<CredentialManager>();
    client._authState.value = credentials.state;
    client._authSub = credentials.states.listen(client._onAuthState);
    client._sessions.emit(NexaInitialized(clock.now()));
    return client;
  }

  /// The initialised client. Throws [NotInitializedException] otherwise.
  static StarSphereClient get instance {
    final c = _client;
    if (c == null) throw const NotInitializedException();
    return c;
  }

  /// Whether [initialize] has completed and [StarSphereClient.dispose] has not run.
  static bool get isInitialized => _client != null;

  /// Deletes the SDK's temporary files (voice-message drafts and recordings,
  /// played audio, shared assets: the `nexa_tmp` directory under the system
  /// temp folder). Needs no client.
  ///
  /// Only that directory, which the SDK created and alone writes to, is
  /// removed. No other file in the app's temporary or cache directory is
  /// touched: the host's files there stay.
  ///
  /// [StarSphereClient.signOut] already does this. Call it from a sign-out
  /// that has no client (e.g. the user signs out from an error screen, or
  /// a stored sign-in is dropped at start-up) so one account's files never
  /// stay on the device for the next. Safe to call when nothing exists.
  static Future<void> deleteTemporaryFiles() => SdkTempFiles.deleteAll();
}

/// Handle to the initialised SDK.
final class StarSphereClient {
  StarSphereClient._(
    this.config,
    this._injector,
    NexaClientToolOptions tools,
    NexaHistoryOptions? history,
    this.installation,
    this.host,
    this.api,
  ) : _settings = ValueNotifier(
        NexaUiSettings(languageTag: config.languageTag),
      ),
      _toolOptions = tools,
      history = history == null ? null : NexaHistoryController(history);

  /// What the host app lets the assistant control (e.g. its theme).
  final NexaHostCapabilities host;

  /// The newest page of each conversation as last loaded here: an opened
  /// chat shows it at once (the fresh page merges in when it arrives), and
  /// the chats list reads each row's last line from it.
  late StarSphereChatCache chatCache;

  /// REST surface of contract `labeeb.sdk/1` (conversations, assets,
  /// tools, tool calls, preferences, deletion).
  final StarSphereSdkClient api;

  /// labeeb.sdk/1 tool calls, long jobs, produced assets and `nexa.ui/1`
  /// documents of the conversation (chat and voice).
  late final StarSphereToolCallController toolCalls =
      StarSphereToolCallController(
        api: api,
        tools: starSphereDeviceTools(_toolOptions, theme: host.theme),
        media: media,
        host: host,
        priority: _toolOptions.declarationPriority,
        diagnostics: _injector<NexaDiagnostics>(),
      );

  /// interaction/v1 reviews (proposals with an optional form) and cards of
  /// the session, with their answers. Active only when the host requested
  /// renderers (`StarSphereConfig.interactions`) and the session was
  /// granted `interactions`; otherwise the confirmation card is the path.
  late final StarSphereInteractionController interactions =
      StarSphereInteractionController(
        api: api,
        diagnostics: _injector<NexaDiagnostics>(),
      )..entities = receiptEntities;

  /// Which entity (an order, a booking…) each receipt documents, read from
  /// the receipts' authoritative tool results through
  /// [StarSphereReceiptEntities.resolver] (set by the host; none: receipts
  /// are not grouped). The conversation shows one card per entity.
  late final StarSphereReceiptEntities receiptEntities =
      StarSphereReceiptEntities();

  /// interaction/v1 of the current voice call (contract §9.1): reviews,
  /// forms and display-only cards of the call's tool session, followed for
  /// the length of the call. Separate from [interactions] (the chat's).
  StarSphereCallInteractions get callInteractions =>
      _callInteractions ??= StarSphereCallInteractions(
        transport: _injector<ChatTransport>(),
        // Its snapshots go to the same store as the chat's, marked "from
        // the call"; the chat's controller draws them after a restart.
        controller:
            StarSphereInteractionController(
                api: api,
                diagnostics: _injector<NexaDiagnostics>(),
                fromCall: true,
              )
              ..entities = receiptEntities
              ..snapshots = interactions.snapshots
              ..conversation = interactions.conversation,
        diagnostics: _injector<NexaDiagnostics>(),
      );
  StarSphereCallInteractions? _callInteractions;

  /// The conversation changed (new, resumed, ended, signed out): the
  /// previous call's chips go with it. Not while a call is followed (its
  /// open interactions stay answerable until it ends).
  void _resetCallInteractions() {
    final call = _callInteractions;
    if (call != null && call.sessionId == null) call.controller.reset();
  }

  bool get _voiceAvailable => _injector.isRegistered<NexaVoiceController>();
  StreamSubscription<NexaVoiceToolSession>? _voiceCall;
  StreamSubscription<NexaVoiceEvent>? _voiceCallEnded;
  VoidCallback? _callStateListener;

  StreamSubscription<ConversationEvent>? _interactionEvents;
  StreamSubscription<NexaLifecycleEvent>? _sessionLifecycle;

  void _onSessionLifecycle(NexaLifecycleEvent e) {
    switch (e) {
      case NexaSessionStarted(:final sessionId):
        final handle = _sessions.current;
        if (handle == null || handle.sessionId != sessionId) return;
        unawaited(
          interactions.attachSession(
            sessionId.value,
            grantedTokens: handle.grantedCapabilityTokens,
          ),
        );
      case NexaSessionEnded(:final sessionId):
        interactions.sessionEnded(sessionId.value);
        // A location request of that session that waits for the user
        // stops at once (nothing can be answered any more).
        toolCalls.sessionEnded(sessionId.value);
      default:
        break;
    }
  }

  /// The server conversation of the current chat (null before the first
  /// session, or without server conversations).
  String? get conversationId => _sessions.conversationId;

  NexaVoiceLifecycle? _voiceLifecycle;
  StreamSubscription<NexaVoiceEvent>? _voiceEnded;
  StreamSubscription<NexaVoiceToolEvent>? _voiceTools;
  StreamSubscription<NexaVoiceReplyCancelled>? _voiceCancelledReplies;
  StreamSubscription<NexaToolCall>? _voiceActivation;

  /// Whether this client keeps server conversations (a real gateway, not a
  /// mock transport): only then does [conversations] create over the network.
  bool get hasServerConversations => _serverConversations;
  bool _serverConversations = false;

  /// Single owner of the current conversation id (create with a stable
  /// `client_ref`, resume, new).
  late final ConversationCoordinator conversations = ConversationCoordinator(
    installationId: installation.id,
    diagnostics: _injector<NexaDiagnostics>(),
    create: _serverConversations
        ? ({required clientRef}) async => (await api.createConversation(
            kind: 'chat',
            clientRef: clientRef,
          )).id
        : null,
  );

  /// Continues server conversation [conversationId] (history resume): the
  /// next session joins it and the chat shows its earlier messages.
  ///
  /// When the current chat session already belongs to [conversationId]
  /// (the user left the chat for the conversation list and opened the same
  /// conversation again) it is **kept**: nothing is ended or created, and
  /// what is open in it (a review, a list, a form, a device tool, a voice
  /// call's interactions) stays as it is and can still be answered. The
  /// chat opened next shows the conversation's earlier messages and the
  /// session's events, each once. This needs a session that is still the
  /// active one and has not expired, and a client that is not signed out
  /// or signing out.
  ///
  /// In every other case (another conversation, no session, an expired or
  /// ended one) the current session is ended first and the next chat or
  /// [startSession] opens a new one in [conversationId].
  ///
  /// **While a voice call is live** ([conversationSwitchBlock]):
  ///
  /// * another conversation is refused with a
  ///   [StarSphereConversationBlockedException]; nothing is ended, opened
  ///   or reset. The call's turns, tool calls and waiting requests belong
  ///   to its conversation and are not moved to another one;
  /// * the call's own conversation can always be opened again. When its
  ///   chat session is no longer usable (none yet, expired, ended) the next
  ///   chat starts a new one as above, and what the call is waiting for (a
  ///   consent, a review, a location request) stays as it is.
  Future<void> resumeConversation(String conversationId) async {
    _checkAlive();
    // Already found gone on the server (stale-id recovery): keep the
    // conversation that replaced it instead of reopening the old id.
    if (conversations.isGone(conversationId)) return;
    final callLive = _callLive;
    // Read before the state below is cleared.
    final openWork = _sessions.noteOpenWork();
    if (conversationSwitchBlock(to: conversationId) case final block?) {
      throw StarSphereConversationBlockedException(
        block,
        StarSphereConversationAction.open,
      );
    }
    // The same conversation again: its live session goes on. Media, tool
    // calls and interactions are the session's and stay: the chat opened
    // next replays the session's events, and what this client already
    // knows is what keeps a device tool from running twice and a review
    // from being held or answered again.
    if (_signingOut == null &&
        _authState.value != StarSphereAuthState.signedOut &&
        _sessions.keepFor(conversationId) != null) {
      // Earlier messages (of earlier sessions too) for the next chat.
      conversations.open(conversationId);
      return;
    }
    // The live call's own conversation, without a chat session to keep:
    // the media, tool calls and interactions here are the call's too (its
    // waiting requests): they stay. The ended chat session's own
    // interactions are closed by its end, as when a session expires under
    // an open chat.
    if (!callLive) {
      media.clear();
      toolCalls.reset();
      interactions.reset();
      _resetCallInteractions();
    }
    // A session of this very conversation stored by the previous run is
    // kept: the next start continues it.
    // With work open in the conversation left (a reply, a running tool, a
    // question) its session stays open: leaving a chat never cancels.
    await _sessions.leave(
      reason: 'resume',
      openWork: openWork,
      keepStoredFor: conversationId,
    );
    conversations.open(conversationId);
  }

  // ------------------------------------------------- late results and sync

  _AppResume? _resume;
  final Map<String, Future<StarSphereConversationSync>> _syncs = {};

  /// Counts sign-outs: what was asked for before one is dropped after it.
  int _account = 0;

  /// Reads the newest messages of [conversationId] from the server and
  /// brings this device up to date: the open chat gets what it lacks (each
  /// message once, by its id; the position and the composer stay), any
  /// other conversation its last line and unread count in the chats list.
  /// Never navigates and never changes the current conversation.
  ///
  /// The SDK calls it itself when the app comes back to the foreground,
  /// after an outage and when a session was renewed. A host calls it when
  /// something else says the conversation changed, for example a push:
  /// the push is only the hint, the conversation is the record.
  Future<StarSphereConversationSync> syncConversation(String conversationId) {
    _checkAlive();
    if (conversations.isGone(conversationId)) {
      return Future.value(StarSphereConversationSync.gone);
    }
    if (!_serverConversations ||
        _signingOut != null ||
        _authState.value == StarSphereAuthState.signedOut) {
      return Future.value(StarSphereConversationSync.unavailable);
    }
    // One is running: it may have read the page too early, so once more
    // after it (shared by everyone who asked meanwhile).
    if (_syncs[conversationId] case final running?) {
      return running.then(
        (_) => _disposed
            ? StarSphereConversationSync.unavailable
            : syncConversation(conversationId),
      );
    }
    return _syncs[conversationId] = _sync(conversationId).whenComplete(() {
      _syncs.remove(conversationId);
    });
  }

  Future<StarSphereConversationSync> _sync(String conversationId) async {
    final account = _account;
    bool stale() =>
        _disposed ||
        account != _account ||
        _authState.value == StarSphereAuthState.signedOut;
    bool current() => conversations.conversationId == conversationId;
    try {
      await chatCache.load();
      if (current()) {
        final page = await _earlierMessages(conversationId);
        if (stale()) return StarSphereConversationSync.unavailable;
        if (current()) conversations.publishPersisted(page.messages);
      } else {
        final page = await api.messages(conversationId, limit: 100);
        if (stale()) return StarSphereConversationSync.unavailable;
        chatCache.put(conversationId, page);
      }
      // The open chat marks what it shows as seen itself.
      if (!(current() && conversations.hasOpenChat)) {
        chatCache.count(conversationId);
      }
      history?.noteRowsChanged();
      return StarSphereConversationSync.synced;
    } on Object catch (e) {
      if (stale()) return StarSphereConversationSync.unavailable;
      if (isConversationNotFound(e)) {
        // Deleted, or not this account's (the server does not say which).
        // An open chat recovers by its own rule.
        if (!current()) _sessions.forgetStale(conversationId: conversationId);
        return StarSphereConversationSync.gone;
      }
      _injector<NexaDiagnostics>().record('chat.sync_failed', {
        'error': e.runtimeType.toString(),
      });
      return StarSphereConversationSync.unavailable;
    }
  }

  // --------------------------------------------- conversation-delivery/v1

  /// The platform's list, by conversation; null while it is not offered (or
  /// not read yet): unread messages are then counted on this device.
  Map<String, StarSphereConversationUpdate>? _updates;
  Future<void>? _readingUpdates;

  /// Reads the list of unread, unfinished and waiting conversations.
  Future<void> _readUpdates() =>
      _readingUpdates ??= _fetchUpdates().whenComplete(() {
        _readingUpdates = null;
      });

  Future<void> _fetchUpdates() async {
    final account = _account;
    try {
      final items = await api.conversationUpdates();
      if (_disposed || account != _account) return;
      _updates = {for (final u in items) u.conversationId: u};
      _injector<NexaDiagnostics>().record('chat.updates', {
        'unread': items.where((u) => u.unreadCount > 0).length,
        'pending': items.where((u) => u.pendingToolCalls.isNotEmpty).length,
        'questions': items.where((u) => u.questionWaiting).length,
      });
      final cid = conversations.conversationId;
      if (cid != null && conversations.hasOpenChat) {
        toolCalls.reconcilePending(
          _updates![cid]?.pendingToolCalls ?? const [],
        );
        _acknowledge(cid);
      }
      history?.noteRowsChanged();
    } on Object catch (e) {
      if (_disposed || account != _account) return;
      // 404: not offered here. Anything else keeps what was last read.
      final code = gatewayErrorCode(e);
      if (code == 'not_found' ||
          code == 'forbidden' ||
          (e is ServerException && e.statusCode == 404)) {
        _updates = null;
      }
      _injector<NexaDiagnostics>().record('chat.updates_failed', {
        'gateway_code': code,
      });
    }
  }

  int _unreadOf(String conversationId) {
    final updates = _updates;
    return chatCache.unreadOf(
      conversationId,
      delivered: updates == null
          ? null
          : updates[conversationId]?.unreadCount ?? 0,
    );
  }

  /// The newest reply the user had on screen, by conversation.
  final Map<String, String> _lastSeen = {};

  void _onSeen(String conversationId, ChatMessage message) {
    _lastSeen[conversationId] = message.id.value;
    _acknowledge(conversationId, delivered: message.delivered);
  }

  static bool get _inForeground {
    try {
      final s = WidgetsBinding.instance.lifecycleState;
      return s == null || s == AppLifecycleState.resumed;
    } on Object {
      return true; // no binding (headless use)
    }
  }

  /// Tells the platform that the open chat's delivered messages were read:
  /// only while the user can see them.
  void _acknowledge(String conversationId, {bool delivered = false}) {
    final updates = _updates;
    final known = updates?[conversationId];
    final upTo = _lastSeen[conversationId];
    if (updates == null ||
        upTo == null ||
        !(delivered || (known?.unreadCount ?? 0) > 0) ||
        !_inForeground ||
        conversations.conversationId != conversationId ||
        !conversations.hasOpenChat) {
      return;
    }
    final account = _account;
    unawaited(() async {
      try {
        final left = await api.markRead(conversationId, upToMessageId: upTo);
        if (_disposed || account != _account) return;
        final now = _updates?[conversationId];
        _updates?[conversationId] = StarSphereConversationUpdate(
          conversationId: conversationId,
          unreadCount: left,
          questionWaiting: now?.questionWaiting ?? false,
          pendingToolCalls: now?.pendingToolCalls ?? const [],
        );
        _injector<NexaDiagnostics>().record('chat.read', {'unread': left});
        history?.noteRowsChanged();
      } on Object catch (e) {
        // Asked again with the next list.
        if (_disposed || account != _account) return;
        _injector<NexaDiagnostics>().record('chat.read_failed', {
          'gateway_code': gatewayErrorCode(e),
        });
      }
    }());
  }

  /// `conversation_updated`: a message was delivered in another chat.
  void _onConversationUpdated(String conversationId, int unread) {
    final now = _updates?[conversationId];
    (_updates ??= {})[conversationId] = StarSphereConversationUpdate(
      conversationId: conversationId,
      unreadCount: unread,
      questionWaiting: now?.questionWaiting ?? false,
      pendingToolCalls: now?.pendingToolCalls ?? const [],
    );
    history?.noteRowsChanged();
    _syncQuietly(conversationId); // its last line
  }

  /// What ending the parked session of [record] would cut. Unknown counts
  /// as running: work is never cancelled on a guess.
  Future<StarSphereParkedWork> _parkedWork(
    StarSphereSessionRecord record,
  ) async {
    var waiting = false;
    try {
      for (final id in record.openCalls) {
        final NexaToolCall c;
        try {
          c = await api.toolCall(record.sessionId, id);
        } on Object catch (e) {
          if (_goneCodes.contains(gatewayErrorCode(e))) continue;
          rethrow;
        }
        if (c.status.terminal || c.pending != null) continue;
        if (c.status != NexaToolCallStatus.awaitingApproval) {
          return StarSphereParkedWork.running;
        }
        waiting = true;
      }
      final cid = record.conversationId;
      if (record.openTurn != null && cid != null) {
        final page = await api.messages(cid, limit: 20);
        final last = page.items.where((m) => m.delivery == null).lastOrNull;
        final asked = last?.createdAt ?? record.openTurn?.startedAt;
        final answered =
            last != null && !last.fromUser && last.status != 'streaming';
        if (!answered &&
            (asked == null || clock.now().difference(asked) < _longestTurn)) {
          return StarSphereParkedWork.running;
        }
      }
      if (!waiting &&
          record.grantedCapabilityTokens.contains(
            InteractionCapabilities.base,
          )) {
        final open = await interactions.api.openInteractions(record.sessionId);
        if (open.any((v) => v.state == InteractionState.executing)) {
          return StarSphereParkedWork.running;
        }
        waiting = open.any(
          (v) =>
              v.kind != InteractionKind.cards &&
              !v.kind.isHistory &&
              !(v.outcome?.isRecorded ?? false),
        );
      }
    } on Object catch (e) {
      if (_goneCodes.contains(gatewayErrorCode(e))) {
        return StarSphereParkedWork.none;
      }
      return StarSphereParkedWork.running;
    }
    return waiting ? StarSphereParkedWork.waiting : StarSphereParkedWork.none;
  }

  /// No reply is written longer than this.
  static const _longestTurn = Duration(minutes: 15);
  static const _goneCodes = {
    'session_not_found',
    'session_ended',
    'session_expired',
    'tool_call_not_found',
    'conversation_not_found',
    'not_found',
  };

  void _syncQuietly(String conversationId) {
    if (!_disposed) unawaited(syncConversation(conversationId));
  }

  void _onAppResumed() {
    if (_disposed || _authState.value == StarSphereAuthState.signedOut) return;
    final cid = conversations.conversationId;
    if (cid != null && conversations.hasOpenChat) _syncQuietly(cid);
    unawaited(_readUpdates());
    unawaited(history?.sync());
  }

  /// Most conversations read to count their unread messages when a list
  /// page arrives.
  static const _maxCounts = 5;

  Future<void> _countUnread(List<NexaHistoryEntry> rows) async {
    await chatCache.load();
    await _readUpdates();
    // The row of a conversation that is owed a result may not say that it
    // came: read those until something unread is found.
    final owed = await _sessions.conversationsWithOpenWork();
    var left = _maxCounts;
    for (final e in rows) {
      final id = e.conversationId;
      if (_disposed) return;
      if (e.unreadCount != null) continue; // the server counts
      if (id == conversations.conversationId && conversations.hasOpenChat) {
        continue;
      }
      final due = owed.contains(id) && _unreadOf(id) == 0;
      if (!chatCache.needsCount(id, e.updatedAt) && !due || left == 0) {
        continue;
      }
      left--;
      if (await syncConversation(id) == StarSphereConversationSync.synced) {
        chatCache.count(id, activity: e.updatedAt);
      }
    }
  }

  static const _uuid = Uuid();

  /// A selection made while no chat view is open (a voice-only call): join
  /// the conversation's chat session and post the `ui_event` there. Whether
  /// the gateway accepts it during a voice call is verified on device
  /// (T-M05-05); a refusal code goes back to the card unchanged.
  Future<String?> _sendUiEventOnChatSession(NexaUiEvent event) async {
    final clientMessageId = ClientMessageId(_uuid.v4());
    Future<void> send() async {
      final handle = await _sessions.start();
      try {
        await _sessions.transport.sendMessage(
          handle.sessionId,
          OutgoingMessage(
            clientMessageId: clientMessageId,
            languageTag: config.languageTag,
            uiEvent: event.toJson(),
          ),
        );
      } on NexaException catch (e) {
        // A session continued from the previous run that is over on the
        // platform: forget it, so the caller can send in a new one.
        if (_sessions.isAdopted(handle.sessionId)) {
          if (e is SessionExpiredException) {
            _sessions.markEnded(handle.sessionId, 'expired');
            throw _ContinuedSessionOver(e);
          }
          if (gatewayErrorCode(e) == 'session_not_found') {
            _sessions.forgetStale(sessionId: handle.sessionId);
            throw _ContinuedSessionOver(e);
          }
        }
        rethrow;
      }
    }

    try {
      try {
        await send();
      } on _ContinuedSessionOver {
        // Once: the next session is created by this process.
        await send();
      }
      return null;
    } on _ContinuedSessionOver catch (e) {
      return gatewayErrorCode(e.error) ?? e.error.code.name;
    } on NexaException catch (e) {
      return gatewayErrorCode(e) ?? e.code.name;
    }
  }

  /// After a call the gateway has recorded its turns in the conversation:
  /// fetch the newest page (at each delay of the options, the last turn is
  /// persisted around the `DELETE`) and hand it to the open chat.
  Future<void> _reconcileAfterCall(NexaVoiceOptions options) async {
    // A newer call's reconcile replaces this one (same page, fetched once).
    final generation = ++_reconcileGeneration;
    // Nothing to fetch without a server conversation: schedule nothing.
    if (conversations.conversationId == null ||
        _sessions.historyLoader == null) {
      return;
    }
    for (final delay in options.postCallReconcileDelays) {
      await Future<void>.delayed(delay);
      if (_disposed) return; // the injector is gone after dispose
      if (generation != _reconcileGeneration) return;
      final cid = conversations.conversationId;
      final load = _sessions.historyLoader;
      if (cid == null || load == null) return;
      try {
        final page = await load(cid);
        if (_disposed) return;
        conversations.publishPersisted(page.messages);
      } on Object {
        // Retried at the next delay and on the next call; the chat is still
        // correct (it only lacks the spoken turns until then).
        _injector<NexaDiagnostics>().record('chat.reconcile_failed');
      }
    }
  }

  int _reconcileGeneration = 0;

  Future<ChatHistoryPage> _earlierMessages(
    String conversationId, {
    int? beforeSeq,
  }) async {
    final account = _account;
    final page = await api.messages(
      conversationId,
      limit: 100,
      beforeSeq: beforeSeq,
    );
    if (account != _account) {
      throw const CancelledException('Signed out while loading messages.');
    }
    // Attachments, generated files, tool results and documents come back
    // as media items at their original time. Pending calls first learn
    // their sessions from the last run (a call's hidden tools session).
    if (beforeSeq == null) {
      await toolCalls.importPending(conversationId);
      // Chips of earlier sessions, before their tool calls come back.
      await interactions.loadSnapshots(conversationId);
    }
    // The user may have opened another conversation meanwhile: its calls
    // and files are not mixed with these.
    if (conversations.conversationId == conversationId) {
      toolCalls.restore(page.items);
    }
    if (beforeSeq == null) {
      chatCache.put(conversationId, page);
      unawaited(_readUpdates());
    }
    await voiceNotes.load();
    return ChatHistoryPage([
      for (final m in page.items) ?historyRow(m, voiceNote: voiceNotes.lookup),
    ], nextBefore: page.nextBefore);
  }

  /// The newest page of [conversationId] from [chatCache], or null. Its
  /// tool calls, attachments and documents are restored as for a fetch
  /// (restoring the fresh page again adds nothing twice).
  ChatHistoryPage? _cachedEarlier(String conversationId) {
    final page = chatCache.get(conversationId);
    if (page == null || page.items.isEmpty) return null;
    toolCalls.restore(page.items);
    return ChatHistoryPage([
      for (final m in page.items) ?historyRow(m, voiceNote: voiceNotes.lookup),
    ], nextBefore: page.nextBefore);
  }

  /// The chat row of a stored message, or null when it is not drawn: an
  /// empty message, or a cards selection's user turn (interaction/v1 §2.3;
  /// the card shows the choice and the turn's text names internal ids).
  ///
  /// A voice message (`parts[type=voice_message]`) is drawn as a voice
  /// bubble even before it has a transcript. A `deleted_asset` part is a
  /// deleted recording only when [voiceNote] knows the message as a voice
  /// message recorded on this device (the part carries no kind); its
  /// local details (peaks, duration) come from there too.
  @visibleForTesting
  static ChatMessage? historyRow(
    StarSphereMessage m, {
    VoiceMessagePart? Function(String messageId)? voiceNote,
  }) {
    final note = m.fromUser ? voiceNote?.call(m.id) : null;
    var voice = m.fromUser
        ? VoiceMessagePart.fromParts(m.parts, deletedIsVoice: note != null)
        : null;
    if (voice != null && note != null) {
      voice = note.mergeServer(voice);
    }
    // A stored turn still `pending` will not be transcribed any more.
    if (voice != null && voice.transcribing) {
      voice = voice.copyWith(errorCode: VoiceMessageErrorCodes.notTranscribed);
    }
    if (m.text.isEmpty && voice == null) return null;
    if (m.fromUser && InteractionSelectionTurn.isText(m.text)) return null;
    return ChatMessage(
      id: MessageId(m.id),
      role: m.fromUser ? MessageRole.user : MessageRole.assistant,
      status: m.fromUser ? MessageStatus.sent : MessageStatus.completed,
      createdAt: m.createdAt ?? clock.now().toUtc(),
      text: m.text,
      origin: m.channel == 'voice' ? MessageOrigin.voice : MessageOrigin.text,
      voice: voice,
      delivered: m.delivery != null,
    );
  }

  /// The user's conversations, most recently active first
  /// (`GET /v1/sdk/conversations`). Same user on another device: same
  /// list. Pass `nextCursor` of a page as [cursor] for the next one.
  Future<StarSphereConversationPage> listConversations({
    String? cursor,
    int limit = 20,
    String? kind,
  }) {
    _checkAlive();
    return api.conversations(cursor: cursor, limit: limit, kind: kind);
  }

  /// One page of a conversation's messages, chronological
  /// (`GET /v1/sdk/conversations/{id}/messages`). Pass `nextBefore` of a
  /// page as [beforeSeq] for the next older page.
  Future<StarSphereMessagePage> conversationMessages(
    String conversationId, {
    int? beforeSeq,
    int limit = 50,
  }) {
    _checkAlive();
    return api.messages(conversationId, limit: limit, beforeSeq: beforeSeq);
  }

  /// Headless chat on the current conversation (no widget): streaming,
  /// reconnect, send, retry, stop. Close it when done. With
  /// [bindToolCalls] the chat answers tool calls through [toolCalls], as a
  /// chat view does.
  StarSphereChat createChat({bool bindToolCalls = true}) {
    _checkAlive();
    return StarSphereChat.attach(
      _injector<ChatBloc>(),
      toolCalls: bindToolCalls ? toolCalls : null,
    );
  }

  /// Starts a fresh server conversation on the next session.
  ///
  /// Refused while a voice call is live ([conversationSwitchBlock]) with a
  /// [StarSphereConversationBlockedException]: nothing is ended or reset.
  Future<void> newConversation() async {
    _checkAlive();
    if (conversationSwitchBlock() case final block?) {
      throw StarSphereConversationBlockedException(
        block,
        StarSphereConversationAction.startNew,
      );
    }
    final openWork = _sessions.noteOpenWork();
    media.clear();
    toolCalls.reset();
    interactions.reset();
    _resetCallInteractions();
    await _sessions.leave(reason: 'new_conversation', openWork: openWork);
    conversations.startNew();
  }

  // ------------------------------------- conversations during a live call

  /// A voice call is live (from the moment it connects until it ended).
  bool get _callLive =>
      !_disposed &&
      _voiceAvailable &&
      _injector<NexaVoiceController>().state.value.isActive;

  /// The conversation the live voice call belongs to (null without a live
  /// call, and while a call that starts has no conversation yet).
  String? get callConversationId => _callLive ? conversationId : null;

  /// Why another conversation cannot be opened now, or null when it can.
  /// The one rule to ask **before** navigating:
  ///
  /// * [to] is the conversation the user wants to open
  ///   ([resumeConversation]); omit it for "new conversation"
  ///   ([newConversation]).
  /// * While a voice call is live the answer is
  ///   [StarSphereConversationBlock.liveCall] for every conversation but
  ///   the call's own ([callConversationId]), which can always be opened.
  ///
  /// The call is not transferred and its waiting requests are not moved:
  /// the user ends the call first. Browsing the conversation list and
  /// every screen of the host stays possible. [resumeConversation] and
  /// [newConversation] refuse the same cases.
  StarSphereConversationBlock? conversationSwitchBlock({String? to}) {
    if (!_callLive) return null;
    final own = conversationId;
    if (to != null && own != null && to == own) return null;
    return StarSphereConversationBlock.liveCall;
  }

  /// Why [scope] cannot be deleted now, or null when it can. While a voice
  /// call is live only **another** conversation can be deleted
  /// ([NexaDeletionScope.conversation] with a [conversationId] that is not
  /// [callConversationId]). Refused: the call's own conversation, every
  /// scope that includes it (all conversations, all chats, all voice,
  /// everything) and the scopes that clear the media and request cards
  /// shown in the call (assets, the device cache). `history.delete`
  /// refuses the same cases ([NexaDeletionOutcome.blocked]).
  StarSphereConversationBlock? conversationDeletionBlock(
    NexaDeletionScope scope, {
    String? conversationId,
  }) {
    if (!_callLive) return null;
    if (scope != NexaDeletionScope.conversation) {
      return StarSphereConversationBlock.liveCall;
    }
    final own = this.conversationId;
    return own != null && conversationId == own
        ? StarSphereConversationBlock.liveCall
        : null;
  }

  /// False while [conversationSwitchBlock] refuses "another conversation"
  /// (a voice call is live): for a host that disables its "new
  /// conversation" and "open" actions. Always true on a client without
  /// voice.
  ValueListenable<bool> get canSwitchConversation =>
      _switchGate ??= _voiceAvailable
      ? _CallGate(_injector<NexaVoiceController>().state)
      : ValueNotifier(true);
  ValueNotifier<bool>? _switchGate;

  /// Dynamic UI surfaces of this client (chat, voice, host pickers).
  late final NexaSurfaceController surfaces = NexaSurfaceController(
    host: host,
    deviceActions: deviceActions,
  );

  /// Opens the host's theme picker (design "Themes & appearance") as a
  /// bottom sheet: palette preview app-wide, Apply / Cancel / Reset. Shows
  /// the Unavailable state when the host registered no theme controller.
  Future<void> showThemePicker(BuildContext context) async {
    _checkAlive();
    final lang = _settings.value.languageTag;
    final theme = host.theme;
    surfaces.upsert(
      theme != null
          ? buildThemeSurface(theme, languageCode: lang)
          : parseNexaSurface({
              'schema_version': '1.0',
              'surface_id': 'srf_theme_local',
              'category': 'themes_appearance',
              'presentation': 'bottom_sheet',
              'title': lang == 'ar' ? 'مظهر التطبيق' : 'App theme',
              'fallback_text': '',
            })!,
    );
    await showNexaSurface(context, surfaces, 'srf_theme_local');
  }

  /// Anonymous, app-scoped installation identity (not authentication).
  final NexaInstallation installation;

  /// Conversation history: the service's when it offers it, shown from a
  /// bounded local cache otherwise (null unless the host enabled it).
  final NexaHistoryController? history;

  final NexaClientToolOptions _toolOptions;

  /// Attachments and tool runs of the current conversation, shared by the
  /// chat and live voice views.
  late final NexaConversationMedia media = NexaConversationMedia();

  /// Voice messages in the chat (`chat.voice_messages`): the composer's
  /// microphone appears only when this is set, `NexaCapability
  /// .voiceMessages` is requested in the configuration and the session was
  /// granted it. Null (the default): text composer only. Voice messages
  /// already in a conversation are always drawn and playable.
  StarSphereVoiceMessageOptions? voiceMessages;

  /// Local details (peaks, files) of voice messages sent from this device.
  final StarSphereVoiceNotes voiceNotes = StarSphereVoiceNotes();

  /// Device actions (camera, photo library, location) and the client tool
  /// registry.
  late final NexaDeviceActions deviceActions = NexaDeviceActions(
    options: _toolOptions,
    media: media,
    hostTools: [
      if (host.theme case final theme?) ...HostThemeTool.forHost(theme),
    ],
  );

  // ------------------------------------------------- authentication seam

  final ValueNotifier<StarSphereAuthState> _authState = ValueNotifier(
    StarSphereAuthState.unknown,
  );
  StreamSubscription<StarSphereAuthState>? _authSub;
  Future<void>? _signingOut;

  /// What the SDK knows about the user's authentication. Becomes
  /// [StarSphereAuthState.signedOut] when the host's auth provider throws
  /// `StarSphereSignedOutException` (the SDK then stops renewing and closes
  /// the chat session and voice call) or after [signOut].
  ValueListenable<StarSphereAuthState> get authState => _authState;

  CredentialManager get _credentials => _injector<CredentialManager>();

  void _onAuthState(StarSphereAuthState state) {
    _authState.value = state;
    if (state == StarSphereAuthState.signedOut &&
        _signingOut == null &&
        !_disposed) {
      // Reported by the host's provider: close, but keep device data (the
      // host calls signOut() to wipe it).
      unawaited(_closeSessions());
    }
  }

  /// Ends the voice call and the chat session, each bounded by a timeout.
  /// Never throws: the server ends abandoned sessions on its own.
  Future<void> _closeSessions() async {
    _sessions.beginSignOut();
    final diagnostics = _injector<NexaDiagnostics>();
    try {
      if (_injector.isRegistered<NexaVoiceController>()) {
        await _injector<NexaVoiceController>().resetForSignOut(
          timeout: _signOutStepTimeout,
        );
      }
    } on Object catch (e) {
      diagnostics.record('auth.sign_out_step_failed', {
        'step': 'voice',
        'error': e.runtimeType.toString(),
      });
    }
    try {
      await _sessions
          .end(reason: 'signed_out')
          .then((_) => _sessions.endParked())
          .timeout(_signOutStepTimeout, onTimeout: () {});
    } on Object catch (e) {
      diagnostics.record('auth.sign_out_step_failed', {
        'step': 'session',
        'error': e.runtimeType.toString(),
      });
    }
  }

  static const _signOutStepTimeout = Duration(seconds: 5);

  /// Signs the user out of the SDK on this device (host logout or account
  /// switch; shared-device isolation). In order:
  ///
  /// 1. ends the voice call and the chat session (best effort, bounded);
  ///    open chat views stop streaming and reconnecting;
  /// 2. drops every credential and stops renewing: no provider call until
  ///    [resumeAuthentication];
  /// 3. clears the cached conversation data on the device: the current
  ///    conversation (and its pending `client_ref`), media, tool calls and
  ///    surfaces in memory, the stored session record (the session store
  ///    is not written again by this client), the history cache store, the
  ///    pending tool-call store, the captured/attached media files and the
  ///    SDK temporary files (shared or played assets).
  ///
  /// The SDK never stores the user's subject. The anonymous installation id
  /// is app-scoped (not user data) and is kept. Call it **before** the
  /// host's own backend logout (which revokes the session tokens) so the
  /// sessions can still be closed on the server.
  ///
  /// Every step runs even when an earlier one fails. If clearing on-device
  /// data failed, the first such error is rethrown at the end. Safe to call
  /// repeatedly; concurrent calls share one run.
  Future<void> signOut() {
    _checkAlive();
    return _signingOut ??= _signOut().whenComplete(() => _signingOut = null);
  }

  /// Work a feature must do while this client's SDK token still works, at
  /// the start of every [signOut] (for example: this phone stops ringing for
  /// the account). Each task is bounded by [signOutTaskTimeout]; a failure
  /// is recorded and never stops the sign-out. Returns the remover.
  VoidCallback addSignOutTask(Future<void> Function() task) {
    _signOutTasks.add(task);
    return () => _signOutTasks.remove(task);
  }

  final List<Future<void> Function()> _signOutTasks = [];

  /// The bound of each [addSignOutTask] task.
  static const signOutTaskTimeout = Duration(seconds: 5);

  Future<void> _signOut() async {
    _account++;
    _updates = null;
    _lastSeen.clear();
    for (final task in List.of(_signOutTasks)) {
      try {
        await task().timeout(signOutTaskTimeout);
      } on Object catch (e) {
        _injector<NexaDiagnostics>().record('auth.sign_out_task_failed', {
          'error': e.runtimeType.toString(),
        });
      }
    }
    await _closeSessions();
    _credentials.signOut();
    _authState.value = StarSphereAuthState.signedOut;
    conversations.startNew();
    media.clear();
    toolCalls.reset();
    interactions.reset();
    _resetCallInteractions();
    receiptEntities.clear();
    surfaces.clear();
    voiceNotes.clear();
    Object? failure;
    StackTrace? failureStack;
    Future<void> wipe(String step, Future<Object?> Function() run) async {
      try {
        await run();
      } on Object catch (e, st) {
        _injector<NexaDiagnostics>().record('auth.sign_out_step_failed', {
          'step': step,
          'error': e.runtimeType.toString(),
        });
        failure ??= e;
        failureStack ??= st;
      }
    }

    // The stored session record belongs to the account that just left:
    // remove it and stop persisting for the rest of this client's life.
    await wipe('session_record', _sessions.forgetStore);
    await wipe('history', () async => history?.clearLocal());
    await wipe('chat_cache', chatCache.clear);
    await wipe('pending', () async => toolCalls.pendingStore?.clear());
    await wipe(
      'interaction_snapshots',
      () async => interactions.snapshots?.clear(),
    );
    await wipe('temp_files', SdkTempFiles.deleteAll);
    if (deviceActions.anyEnabled) {
      await wipe('media', deviceActions.store.deleteAll);
    }
    _injector<NexaDiagnostics>().record('auth.signed_out', {
      'local_data_cleared': failure == null,
    });
    if (failure case final Object error) {
      Error.throwWithStackTrace(error, failureStack ?? StackTrace.current);
    }
  }

  /// The host signed a user in again (after [signOut], or after its auth
  /// provider reported the user signed out): the next request asks the auth
  /// provider for a credential. Same or different account; for a different
  /// account call [signOut] first.
  void resumeAuthentication() {
    _checkAlive();
    _credentials.resume();
  }

  /// Immutable configuration supplied at initialisation.
  final StarSphereConfig config;
  final GetIt _injector;
  final ValueNotifier<NexaUiSettings> _settings;
  bool _disposed = false;

  SessionManager get _sessions => _injector<SessionManager>();

  /// Lifecycle and error events: initialised, session started/ended,
  /// credential refreshed, errors, disposed.
  Stream<NexaLifecycleEvent> get lifecycle => _sessions.lifecycle;

  /// Active session, if any.
  SessionHandle? get currentSession => _sessions.current;

  /// Current presentation settings.
  ValueListenable<NexaUiSettings> get uiSettings => _settings;

  /// Starts (or returns) the session without opening UI, e.g. to pre-warm or
  /// to check granted capabilities.
  Future<SessionHandle> startSession() {
    _checkAlive();
    return _sessions.start();
  }

  /// Ends the active session. Safe when none is active.
  ///
  /// While a voice call is live the call goes on, and the media and tool
  /// calls of the conversation (the call's waiting requests among them)
  /// are kept: only the chat session and its interactions end.
  Future<void> endSession() {
    _checkAlive();
    if (!_callLive) {
      media.clear();
      toolCalls.reset();
    }
    interactions.reset();
    _resetCallInteractions();
    return _sessions.end(reason: 'host');
  }

  /// Changes the UI language at runtime (`en` or `ar`).
  void setLanguage(String languageTag) {
    _checkAlive();
    if (!StarSphereConfig.supportedLanguageTags.contains(languageTag)) {
      throw ConfigurationException('Unsupported languageTag "$languageTag".');
    }
    _settings.value = _settings.value.copyWith(languageTag: languageTag);
  }

  /// Applies approved branding overrides at runtime.
  void setThemeOverrides(NexaThemeOverrides overrides) {
    _checkAlive();
    _settings.value = _settings.value.copyWith(themeOverrides: overrides);
  }

  /// Forces light/dark or follows the system.
  void setThemeMode(NexaThemeMode mode) {
    _checkAlive();
    _settings.value = _settings.value.copyWith(themeMode: mode);
  }

  /// Embeddable chat widget for the host's own layout. Each instance owns its
  /// bloc; the session is shared.
  ///
  /// [suggestions] supplies tappable first messages for an empty
  /// conversation, per language code. [onVoice] adds a live-voice button to
  /// the composer; the host decides how to present [voiceView].
  ///
  /// While a call is live the chat shows the call pill (state, time, mute,
  /// end) and the call's interactions ("from the call"); [onOpenCall] is
  /// the pill's tap (back to the host's call screen).
  ///
  /// [inlineInteractions] (default): lists, forms and reviews are cards in
  /// the conversation, answered there; nothing slides over the chat by
  /// itself. False: the Active Interaction Surface (docked above the
  /// composer, Sheet, Focus), as a call shows them.
  Widget chatView({
    Key? key,
    bool showEndAction = false,
    bool inlineInteractions = true,
    VoidCallback? onEnded,
    List<String> Function(String languageCode)? suggestions,
    VoidCallback? onVoice,
    VoidCallback? onOpenCall,
    ValueNotifier<NexaChatStatus>? status,
    NexaBrand? brand,
  }) {
    _checkAlive();
    final voiceOn = _voiceAvailable;
    return NexaChatView(
      status: status,
      key: key,
      createBloc: () => _injector<ChatBloc>(),
      media: media,
      deviceActions: deviceActions.anyEnabled ? deviceActions : null,
      history: history,
      surfaces: surfaces,
      toolCalls: toolCalls,
      interactions: interactions,
      settings: _settings,
      showEndAction: showEndAction,
      onEnded: onEnded,
      suggestions: suggestions,
      onVoice: onVoice,
      // A live call shows its pill here and its interactions in this
      // chat's surface ("from the call").
      voice: voiceOn ? voice : null,
      callInteractions: voiceOn ? callInteractions.active : null,
      onOpenCall: onOpenCall,
      voiceMessages: voiceMessages,
      voiceNotes: voiceNotes,
      inlineInteractions: inlineInteractions,
      brand: brand,
    );
  }

  /// Live voice controller: start/end a call, mute, observe typed state and
  /// events. Requires `NexaCapability.liveVoice` to be requested, a token
  /// with scope `voice:session` (the voice endpoint authorizes each call;
  /// the chat session's granted set does not), and a
  /// `NexaPermissionHandler` that can obtain the microphone permission.
  NexaVoiceController get voice {
    _checkAlive();
    return _injector<NexaVoiceController>();
  }

  /// Embeddable Live Voice Capsule bound to [voice]. The host owns
  /// navigation; the SDK never pushes routes for voice. [onOpenChat] opens
  /// the conversation while the call goes on (a review's form is edited
  /// there, never by voice).
  Widget voiceView({
    Key? key,
    bool showTranscript = true,
    bool autoStart = false,
    VoidCallback? onEnded,
    VoidCallback? onOpenSettings,
    VoidCallback? onOpenChat,

    /// The call shown over the lock screen: the call's controls only (state,
    /// mute, speaker, hang-up). No transcript, tool cards, results or
    /// reviews: those wait for the unlock.
    bool forLockScreen = false,
  }) {
    _checkAlive();
    return NexaVoiceView(
      key: key,
      controller: voice,
      settings: _settings,
      showTranscript: showTranscript && !forLockScreen,
      autoStart: autoStart,
      onEnded: onEnded,
      onOpenSettings: forLockScreen ? null : onOpenSettings,
      tools: forLockScreen ? null : toolCalls,
      interactions: forLockScreen ? null : callInteractions.active,
      onOpenChat: forLockScreen ? null : onOpenChat,
    );
  }

  /// The complete assistant (header with the host's [brand], chat, live
  /// voice, optional home) as one widget for the host's own route.
  ///
  /// * [launchMode]: chat-first, voice-only or a home screen.
  /// * [features]: hide voice, "new conversation" or suggestions. Features
  ///   can only be hidden: voice also needs `NexaCapability.liveVoice`
  ///   requested, and the backend enforces what the session may do.
  /// * The SDK inherits the host's `ThemeData` by default
  ///   (`NexaUiSettings.themeSource`); [setThemeOverrides] still applies.
  /// * [onOpenSettings] adds a settings action that opens the host's screen;
  ///   [onOpenMicrophoneSettings] opens the OS settings after a denial.
  /// * [voiceRequests]: each event opens live voice (for example the host's
  ///   own assistant button); ignored while a call is open.
  /// * [onOpenCall]: the host's router owns the call route (show
  ///   [NexaAssistantView.callPage]); the SDK pushes nothing itself.
  NexaAssistantView assistantView({
    required NexaBrand brand,
    Key? key,
    NexaLaunchMode launchMode = NexaLaunchMode.chat,
    NexaAssistantFeatures features = const NexaAssistantFeatures(),
    List<String> Function(String languageCode)? suggestions,
    VoidCallback? onOpenSettings,
    VoidCallback? onOpenMicrophoneSettings,
    Widget? headerBadge,
    Stream<void>? voiceRequests,
    void Function(BuildContext context, {required bool fromHome})? onOpenCall,
    bool endCallOnPop = false,
  }) {
    _checkAlive();
    return NexaAssistantView(
      key: key,
      client: this,
      brand: brand,
      launchMode: launchMode,
      features: features,
      suggestions: suggestions,
      onOpenSettings: onOpenSettings,
      onOpenMicrophoneSettings: onOpenMicrophoneSettings,
      headerBadge: headerBadge,
      voiceRequests: voiceRequests,
      onOpenCall: onOpenCall,
      endCallOnPop: endCallOnPop,
    );
  }

  /// Chooses where the SDK views take their theme from (default: the host).
  void setThemeSource(NexaThemeSource source) {
    _checkAlive();
    _settings.value = _settings.value.copyWith(themeSource: source);
  }

  /// Pushes the full-screen chat. Returns when it is popped.
  Future<void> openChat(BuildContext context) {
    _checkAlive();
    final view = chatView() as NexaChatView;
    return Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        fullscreenDialog: true,
        builder: (_) => NexaChatScreen(view: view),
      ),
    );
  }

  /// Ends the session, closes transports and releases the container. The
  /// client is unusable afterwards; call `StarSphere.initialize` again if needed.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    // Resolved before the container is reset; a logger that cannot be
    // built or that throws must not stop the teardown.
    NexaLogger? logger;
    try {
      logger = _injector<NexaLogger>();
    } on Object {
      logger = null;
    }
    Object? failure;
    StackTrace? failureStack;
    // Every step runs even when an earlier one throws, and the static
    // reference is always released: a failed teardown must not leave
    // `StarSphere.initialize` refusing every later call.
    Future<void> step(String name, FutureOr<void> Function() run) async {
      try {
        await run();
      } on Object catch (e, st) {
        try {
          logger?.log(
            NexaLogLevel.warning,
            'dispose step "$name" failed: ${e.runtimeType}',
          );
        } on Object {
          // Reported through the rethrow below.
        }
        failure ??= e;
        failureStack ??= st;
      }
    }

    try {
      await step('lifecycle', () => _sessions.emit(NexaDisposed(clock.now())));
      await step('subscriptions', () {
        unawaited(_authSub?.cancel());
        _resume?.detach();
        _voiceLifecycle?.detach();
        unawaited(_voiceEnded?.cancel());
        unawaited(_voiceTools?.cancel());
        unawaited(_voiceCancelledReplies?.cancel());
        unawaited(_voiceCall?.cancel());
        unawaited(_voiceCallEnded?.cancel());
        if (_callStateListener case final listener?) {
          _injector<NexaVoiceController>().state.removeListener(listener);
          _callStateListener = null;
        }
        unawaited(_voiceActivation?.cancel());
        unawaited(_interactionEvents?.cancel());
        unawaited(_sessionLifecycle?.cancel());
      });
      await step('switch_gate', () {
        _switchGate?.dispose();
        _switchGate = null;
      });
      await step('call_attention', () {
        if (!_injector.isRegistered<NexaVoiceController>()) return;
        final voice = _injector<NexaVoiceController>();
        // Before the controllers it listens to are disposed.
        voice.attention?.dispose();
        voice.attention = null;
      });
      await step('call_interactions', () async {
        await _callInteractions?.dispose();
      });
      if (_injector.isRegistered<NexaVoiceController>()) {
        await step('voice', () => _injector<NexaVoiceController>().dispose());
        await step(
          'voice_transport',
          () => _injector<RealtimeVoiceTransport>().dispose(),
        );
      }
      await step('sessions', () => _sessions.dispose());
      await step('conversations', conversations.dispose);
      await step('transport', () => _injector<ChatTransport>().dispose());
      await step('credentials', () => _credentials.dispose());
      await step('container', _injector.reset);
      await step('settings', _settings.dispose);
      await step('auth_state', _authState.dispose);
      await step('media', media.dispose);
      await step('surfaces', surfaces.dispose);
      await step('tool_calls', toolCalls.dispose);
      await step('interactions', interactions.dispose);
      await step('history', () => history?.dispose());
    } finally {
      StarSphere._client = null;
    }
    if (failure case final Object error) {
      Error.throwWithStackTrace(error, failureStack ?? StackTrace.current);
    }
  }

  /// Internal container, exposed for SDK tests only.
  @internal
  GetIt get injector => _injector;

  void _checkAlive() {
    if (_disposed) {
      throw const NotInitializedException('StarSphereClient was disposed.');
    }
  }
}

/// The stored session a client continued turned out to be over on the
/// platform (it was forgotten locally; [error] is what the platform said).
final class _ContinuedSessionOver implements Exception {
  const _ContinuedSessionOver(this.error);
  final NexaException error;
}

/// True while no voice call is live.
final class _CallGate extends ValueNotifier<bool> {
  _CallGate(this._call) : super(!_call.value.isActive) {
    _call.addListener(_sync);
  }

  final ValueListenable<NexaVoiceState> _call;

  void _sync() => value = !_call.value.isActive;

  @override
  void dispose() {
    _call.removeListener(_sync);
    super.dispose();
  }
}

/// What [StarSphereClient.syncConversation] found.
enum StarSphereConversationSync {
  /// This device has the conversation's newest messages.
  synced,

  /// The server does not know the conversation for this account: deleted, or
  /// never this account's. Do not open it.
  gone,

  /// Not known now (offline, signed out, no server conversations): what the
  /// device has stays as it is.
  unavailable,
}

/// Calls back when the app returns from the background (not when a desktop
/// window only regains the focus).
final class _AppResume with WidgetsBindingObserver {
  _AppResume(this._onResumed);

  final VoidCallback _onResumed;
  bool _attached = false;
  bool _away = false;

  void attach() {
    try {
      WidgetsBinding.instance.addObserver(this);
      _attached = true;
    } on Object {
      // No binding (headless use): the host calls syncConversation.
    }
  }

  void detach() {
    if (_attached) WidgetsBinding.instance.removeObserver(this);
    _attached = false;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      _away = true;
    } else if (state == AppLifecycleState.resumed && _away) {
      _away = false;
      _onResumed();
    }
  }
}
