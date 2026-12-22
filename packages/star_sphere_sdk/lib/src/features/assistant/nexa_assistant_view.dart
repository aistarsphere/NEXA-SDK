import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:flutter/material.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart'
    show PluginUrlOpener;
import 'package:star_sphere_sdk/src/features/assistant/nexa_assistant_options.dart';
import 'package:star_sphere_sdk/src/features/chat/presentation/nexa_chat_view.dart'
    show NexaChatStatus;
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_surface_presentation.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_conversation_list_page.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history_view.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_media_widgets.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_pending_store.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_voice_companion.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/nexa_voice_identity_note.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_overlay.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_surface.dart';
import 'package:star_sphere_sdk/src/features/voice/star_sphere_call_surfaces.dart';
import 'package:star_sphere_sdk/src/nexa.dart';
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// The complete, brand-neutral assistant experience: header with the host's
/// [NexaBrand], text chat, live voice and (optionally) a home screen, in one
/// widget. Obtain through `StarSphereClient.assistantView`.
///
/// Navigation inside the assistant (home → chat, chat → live voice) is
/// pushed on the host's navigator; everything else (settings screens, sign
/// in) stays with the host through callbacks.
class NexaAssistantView extends StatelessWidget {
  const NexaAssistantView({
    required this.client,
    required this.brand,
    this.launchMode = NexaLaunchMode.chat,
    this.features = const NexaAssistantFeatures(),
    this.suggestions,
    this.onOpenSettings,
    this.onOpenMicrophoneSettings,
    this.headerBadge,
    this.voiceRequests,
    this.onOpenCall,
    this.endCallOnPop = false,
    super.key,
  });

  /// Whether closing the call page (its close button, the system back
  /// button, a route replacement) ends the call, as it did before the call
  /// belonged to the client. Default false: the call goes on until the
  /// user hangs up, it fails, the platform ends it or the app exits, and
  /// the host shows `StarSphereCallOverlay` so the call keeps a control on
  /// every screen. See `docs/sdk/VOICE_LIFECYCLE.md`.
  final bool endCallOnPop;

  final StarSphereClient client;
  final NexaBrand brand;
  final NexaLaunchMode launchMode;
  final NexaAssistantFeatures features;
  final List<String> Function(String languageCode)? suggestions;

  /// Shows a settings action in the header (host screen). Null hides it.
  final VoidCallback? onOpenSettings;

  /// Opens the OS settings after the microphone was denied.
  final VoidCallback? onOpenMicrophoneSettings;

  /// Small widget after the brand name (e.g. a "DEV" tag).
  final Widget? headerBadge;

  /// Each event opens live voice (e.g. the host's own assistant button),
  /// unless a call is already open. The host decides when to fire
  /// it; the SDK never listens to the microphone for it.
  final Stream<void>? voiceRequests;

  /// Lets the host's router own the call route. Called instead of the
  /// SDK's own push whenever the user (or [voiceRequests]) opens live
  /// voice; the host shows [callPage] and must not open a second one.
  ///
  /// [fromHome] is true when the user started the call on the home splash:
  /// the host should show the conversation first so closing the call lands
  /// on it.
  final void Function(BuildContext context, {required bool fromHome})?
  onOpenCall;

  /// The chat page without the launch-mode switch, for a host route such as
  /// `/c/:id`.
  Widget chatPage() => _AssistantScope(
    client: client,
    child: _VoiceRequests(
      assistant: this,
      child: _ChatPage(assistant: this),
    ),
  );

  /// The conversation list (needs `history` configured; without it the chat
  /// page). The host owns navigation: [onNew] opens a fresh chat, [onOpen]
  /// resumes the entry, [onCall] starts a call (null hides it).
  Widget listPage({
    required void Function(BuildContext context) onNew,
    required void Function(BuildContext context, NexaHistoryEntry entry) onOpen,
    void Function(BuildContext context)? onCall,
  }) {
    final history = client.history;
    if (history == null || !features.history) return chatPage();
    return _AssistantScope(
      client: client,
      child: Builder(
        builder: (context) => NexaConversationListPage(
          history: history,
          actions: [?headerBadge],
          assistantName: brand.nameFor(
            Localizations.localeOf(context).languageCode,
          ),
          // The last line of chats opened on this device.
          lastMessageOf: (id) => switch (client.chatCache.lastMessage(id)) {
            final m? => NexaHistoryMessage(
              fromUser: m.fromUser,
              text: m.text,
              at: m.at ?? DateTime.now().toUtc(),
            ),
            null => null,
          },
          // During a live call another conversation is not opened or
          // started: the page says why, the host is not asked to navigate.
          onNew: () {
            if (!_explainSwitchBlock(context, client)) onNew(context);
          },
          onCall: voiceEnabled && onCall != null ? () => onCall(context) : null,
          onOpen: (e) {
            if (!_explainSwitchBlock(context, client, to: e.conversationId)) {
              onOpen(context, e);
            }
          },
          onOpenSettings: onOpenSettings,
          // The next message must not go to a conversation that is gone.
          onDeleted: (e) async {
            await client.toolCalls.pendingStore?.save(
              e.conversationId,
              const StarSpherePendingState(),
            );
            if (client.conversationId == e.conversationId &&
                client.conversationSwitchBlock() == null) {
              await client.newConversation();
            }
          },
        ),
      ),
    );
  }

  /// The live-call page for a host route such as `/c/:id/call`. The call
  /// starts on open (a call already running is shown, never started
  /// again) and **goes on when the page is closed or disposed**: it belongs
  /// to the client, and only the hang-up button, a failure, the platform or
  /// the app's exit end it. [onClose] is the close button (the host pops
  /// its route). With [endCallOnPop] true on the assistant view the page
  /// ends the call when it is disposed, as it did before.
  Widget callPage({VoidCallback? onClose}) => _AssistantScope(
    client: client,
    child: _LiveVoicePage(assistant: this, onClose: onClose),
  );

  /// Voice is offered only when the host allows it **and** requested the
  /// capability; the backend still decides whether a call may start.
  bool get voiceEnabled =>
      features.voice &&
      client.config.requestedCapabilities.contains(NexaCapability.liveVoice);

  @override
  Widget build(BuildContext context) => _AssistantScope(
    client: client,
    child: _VoiceRequests(
      assistant: this,
      child: switch (launchMode) {
        NexaLaunchMode.chat ||
        NexaLaunchMode.list => _ChatPage(assistant: this),
        NexaLaunchMode.voice => _LiveVoicePage(assistant: this, root: true),
        NexaLaunchMode.home => _HomePage(assistant: this),
      },
    ),
  );

  /// Opens live voice. At most one call page per client; from the home
  /// splash the chat is opened first so closing the call lands on the
  /// conversation.
  void _openVoice(BuildContext context, {bool fromHome = false}) {
    final host = onOpenCall;
    if (host != null) {
      host(context, fromHome: fromHome);
      return;
    }
    if (_callRouteOpen[client] ?? false) return;
    _callRouteOpen[client] = true;
    final nav = Navigator.of(context);
    if (fromHome) unawaited(nav.push(_chatRoute()));
    unawaited(
      nav
          .push(_liveVoiceRoute(this))
          .whenComplete(() => _callRouteOpen[client] = false),
    );
  }

  Route<void> _chatRoute() => MaterialPageRoute<void>(
    builder: (_) => _AssistantScope(
      client: client,
      child: _ChatPage(assistant: this, pushed: true),
    ),
  );

  void _openChat(BuildContext context) =>
      Navigator.of(context).push(_chatRoute());
}

/// Clients with an SDK-pushed call page open (never two call pages over
/// one call).
final Expando<bool> _callRouteOpen = Expando<bool>('nexa call route open');

/// Call pages mounted per client (SDK-pushed or on a host route).
final Expando<int> _callPages = Expando<int>('nexa call pages');

/// The call page handed its running call to the chat ("Chat"): only such a
/// call ends with the chat. Calls hosted elsewhere (a compact panel, a bare
/// `voiceView()`) are never ended by a chat page.
final Expando<bool> _callInChat = Expando<bool>('nexa call in chat');

/// Keeps the client's calls in its local history (voice session id and the
/// final transcript lines when transcripts are kept). One per client, with
/// one listener for the client's life: a call is recorded when it ends,
/// whether or not a call page is mounted then.
final class _CallRecorder {
  _CallRecorder._(this._client) {
    _client.voice.state.addListener(_onState);
    _onState();
  }

  static final Expando<_CallRecorder> _of = Expando('nexa call recorder');

  /// Installed by the first call page of [client].
  static void ensure(StarSphereClient client) =>
      _of[client] ??= _CallRecorder._(client);

  final StarSphereClient _client;
  String? _voiceSessionId;
  String? _conversationId;

  void _onState() {
    final voice = _client.voice;
    final id = voice.currentGrant?.voiceSessionId;
    if (id != null && id != _voiceSessionId) {
      _voiceSessionId = id;
      // The conversation the call was made in (the user may open another
      // one while it runs).
      _conversationId = _client.conversationId;
    }
    final phase = voice.state.value.phase;
    if (phase != VoiceState.ended && !phase.isTerminal) return;
    final ended = _voiceSessionId;
    final history = _client.history;
    if (ended == null) return;
    _voiceSessionId = null;
    if (history == null) return;
    unawaited(
      history.recordVoice(
        ended,
        voice.state.value.transcript,
        conversationId: _conversationId ?? _client.conversationId,
      ),
    );
  }
}

/// Locale, direction and theme of the assistant chrome (the chat and voice
/// views apply the same themselves).
class _AssistantScope extends StatelessWidget {
  const _AssistantScope({required this.client, required this.child});

  final StarSphereClient client;
  final Widget child;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: client.uiSettings,
    builder: (context, settings, _) {
      final locale = NexaLocale.fromTag(settings.languageTag);
      return Localizations.override(
        context: context,
        locale: locale,
        delegates: NexaLocale.delegatesOf(context),
        child: Directionality(
          textDirection: NexaLocale.directionOf(locale),
          child: Theme(
            data: settings.resolveTheme(context, locale),
            child: child,
          ),
        ),
      );
    },
  );
}

// ------------------------------------------------------------------ header

class _BrandTitle extends StatelessWidget {
  const _BrandTitle({required this.assistant, this.status, this.badge = true});
  final NexaAssistantView assistant;

  /// The chat's state, said under the name (instead of the brand line).
  final ValueListenable<NexaChatStatus>? status;

  /// Shows the host's header badge beside the name (else it is an action).
  final bool badge;

  /// Below this width the mark is dropped so the name still fits (a pushed
  /// page with a back button and several actions at large text).
  static const _minWidthForMark = 120.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final brand = assistant.brand;
    final subtitle = brand.subtitleFor(lang);
    return LayoutBuilder(
      builder: (context, box) => _row(
        context,
        theme,
        lang,
        brand,
        subtitle,
        mark: box.maxWidth >= _minWidthForMark,
      ),
    );
  }

  Widget _row(
    BuildContext context,
    ThemeData theme,
    String lang,
    NexaBrand brand,
    String? subtitle, {
    required bool mark,
  }) {
    return Row(
      children: [
        if (mark) ...[NexaBrandMark(brand: brand), const SizedBox(width: 10)],
        Flexible(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(
                      brand.nameFor(lang),
                      key: const Key('assistant_brand_name'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (badge)
                    if (assistant.headerBadge case final b?) ...[
                      const SizedBox(width: 8),
                      b,
                    ],
                ],
              ),
              if (status case final st?)
                ValueListenableBuilder(
                  valueListenable: st,
                  builder: (context, v, _) {
                    final l10n = NexaLocalizations.of(context);
                    final skin = StarSphereSkin.of(context);
                    return Text(
                      switch (v) {
                        NexaChatStatus.connected => l10n.connected,
                        NexaChatStatus.connecting => l10n.connecting,
                        NexaChatStatus.reconnecting => l10n.reconnecting,
                        NexaChatStatus.offline => l10n.headerOffline,
                        NexaChatStatus.ended => l10n.headerEnded,
                      },
                      key: const Key('assistant_status'),
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 12,
                        color: switch (v) {
                          NexaChatStatus.reconnecting ||
                          NexaChatStatus.offline => skin.warn,
                          _ => skin.muted,
                        },
                      ),
                    );
                  },
                )
              else if (subtitle != null)
                Text(
                  subtitle,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

Widget? _historyAction(
  BuildContext context,
  NexaAssistantView a, {
  void Function()? onResumed,
}) {
  final history = a.client.history;
  if (history == null || !a.features.history) return null;
  return IconButton(
    key: const Key('assistant_history'),
    tooltip: NexaLocalizations.of(context).historyTitle,
    onPressed: () => Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _AssistantScope(
          client: a.client,
          child: NexaHistoryView(
            history: history,
            deleteLocalMedia: a.client.deviceActions.deleteLocalMedia,
            onResume: onResumed == null
                ? null
                : (entry) async {
                    final nav = Navigator.of(context);
                    final chat = ModalRoute.of(context);
                    // During a live call only its own conversation opens.
                    if (_explainSwitchBlock(
                      context,
                      a.client,
                      to: entry.conversationId,
                    )) {
                      return;
                    }
                    await a.client.resumeConversation(entry.conversationId);
                    // Back to the chat, which mounts on that conversation.
                    nav.popUntil((r) => r == chat || r.isFirst);
                    onResumed();
                  },
          ),
        ),
      ),
    ),
    icon: const Icon(Icons.history_rounded),
  );
}

/// Another conversation ([to]; null: a new one) cannot be opened now (a
/// live call): tells the user why and returns true. False: go on.
bool _explainSwitchBlock(
  BuildContext context,
  StarSphereClient client, {
  String? to,
}) {
  if (client.conversationSwitchBlock(to: to) == null) return false;
  final l10n = NexaLocalizations.of(context);
  // The floating call control sits at the bottom of every route: the
  // explanation stays above it.
  final control = StarSphereCallControlInsets.of(context).bottom;
  ScaffoldMessenger.maybeOf(context)
    ?..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        key: const Key('assistant_call_blocks_switch'),
        behavior: control > 0 ? SnackBarBehavior.floating : null,
        margin: control > 0
            ? EdgeInsets.fromLTRB(16, 0, 16, control + 8)
            : null,
        content: Text(
          to == null
              ? l10n.callBlocksNewConversation
              : l10n.callBlocksOpenConversation,
        ),
      ),
    );
  return true;
}

Widget? _settingsAction(BuildContext context, NexaAssistantView a) {
  final open = a.onOpenSettings;
  if (open == null) return null;
  return IconButton(
    key: const Key('assistant_settings'),
    tooltip: NexaLocalizations.of(context).assistantSettings,
    onPressed: open,
    icon: const Icon(Icons.settings_outlined),
  );
}

// -------------------------------------------------------------------- chat

class _ChatPage extends StatefulWidget {
  const _ChatPage({required this.assistant, this.pushed = false});
  final NexaAssistantView assistant;
  final bool pushed;

  @override
  State<_ChatPage> createState() => _ChatPageState();
}

class _ChatPageState extends State<_ChatPage> {
  /// Bumped to mount a fresh chat view after "New conversation".
  int _conversation = 0;

  @override
  void dispose() {
    // The call belongs to the client: it goes on when this chat goes (the
    // host's `StarSphereCallOverlay` keeps its control on screen). Only
    // with `endCallOnPop` a call the call page left running for the chat
    // (its pill) ends with it, unless a call page shows it again.
    final a = widget.assistant;
    if (a.endCallOnPop &&
        a.voiceEnabled &&
        (_callInChat[a.client] ?? false) &&
        (_callPages[a.client] ?? 0) == 0) {
      _callInChat[a.client] = false;
      final voice = a.client.voice;
      if (voice.state.value.isActive) unawaited(voice.end());
    }
    _status.dispose();
    super.dispose();
  }

  Future<void> _newConversation() async {
    final l10n = NexaLocalizations.of(context);
    final messenger = ScaffoldMessenger.of(context);
    // A live call keeps its conversation: say why nothing starts.
    if (_explainSwitchBlock(context, widget.assistant.client)) return;
    await widget.assistant.client.newConversation();
    if (!mounted) return;
    setState(() => _conversation++);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(l10n.assistantNewConversationStarted)),
      );
  }

  /// The chat's state for the line under the name.
  final _status = ValueNotifier(NexaChatStatus.connecting);

  @override
  Widget build(BuildContext context) {
    final a = widget.assistant;
    final l10n = NexaLocalizations.of(context);
    final voice = a.voiceEnabled;
    final settings = _settingsAction(context, a);
    // With the list as the root, the list is the history.
    final listRoot = a.launchMode == NexaLaunchMode.list;
    final history = listRoot
        ? null
        : _historyAction(
            context,
            a,
            onResumed: () {
              if (mounted) setState(() => _conversation++);
            },
          );
    return Scaffold(
      appBar: AppBar(
        titleSpacing: widget.pushed ? 0 : 8,
        leading: widget.pushed ? null : history,
        title: _BrandTitle(assistant: a, status: _status, badge: false),
        actions: [
          if (a.features.newConversation)
            IconButton(
              key: const Key('assistant_new_conversation'),
              tooltip: l10n.assistantNewConversation,
              onPressed: _newConversation,
              icon: const Icon(Icons.edit_outlined),
            ),
          ?a.headerBadge,
          if (widget.pushed) ?history,
          ?settings,
          const SizedBox(width: 4),
        ],
      ),
      body: a.client.chatView(
        key: ValueKey('conversation_$_conversation'),
        status: _status,
        brand: a.brand,
        suggestions: a.features.suggestions ? a.suggestions : null,
        onVoice: voice ? () => a._openVoice(context) : null,
        // The call pill (a call left running from its page): back to it.
        onOpenCall: voice ? () => a._openVoice(context) : null,
      ),
    );
  }
}

// -------------------------------------------------------------------- home

class _HomePage extends StatelessWidget {
  const _HomePage({required this.assistant});
  final NexaAssistantView assistant;

  @override
  Widget build(BuildContext context) {
    final a = assistant;
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final settings = _settingsAction(context, a);
    return Scaffold(
      appBar: AppBar(actions: [?settings, const SizedBox(width: 4)]),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            key: const Key('assistant_home'),
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  NexaBrandMark(brand: a.brand, size: 72),
                  const SizedBox(height: 20),
                  Text(
                    a.brand.nameFor(lang),
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (a.brand.subtitleFor(lang) case final subtitle?) ...[
                    const SizedBox(height: 4),
                    Text(
                      subtitle,
                      textAlign: TextAlign.center,
                      style: theme.textTheme.titleSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    a.voiceEnabled
                        ? l10n.assistantHomeBody
                        : l10n.chatEmptyTitle,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodyLarge?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 28),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: const Key('assistant_home_chat'),
                      onPressed: () => a._openChat(context),
                      icon: const Icon(Icons.chat_bubble_outline_rounded),
                      label: Text(l10n.assistantStartChat),
                    ),
                  ),
                  if (a.voiceEnabled) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton.tonalIcon(
                        key: const Key('assistant_home_voice'),
                        onPressed: () => a._openVoice(context, fromHome: true),
                        icon: const Icon(Icons.graphic_eq_rounded),
                        label: Text(l10n.assistantStartVoice),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------- voice

/// Opens live voice for each [NexaAssistantView.voiceRequests] event, at
/// most one page at a time (the call itself is the client's single voice
/// controller). In [NexaLaunchMode.voice] the root page is the call, so a
/// request starts it there.
class _VoiceRequests extends StatefulWidget {
  const _VoiceRequests({required this.assistant, required this.child});
  final NexaAssistantView assistant;
  final Widget child;

  @override
  State<_VoiceRequests> createState() => _VoiceRequestsState();
}

class _VoiceRequestsState extends State<_VoiceRequests> {
  StreamSubscription<void>? _sub;

  @override
  void initState() {
    super.initState();
    _listen();
  }

  @override
  void didUpdateWidget(_VoiceRequests old) {
    super.didUpdateWidget(old);
    if (old.assistant.voiceRequests != widget.assistant.voiceRequests) {
      unawaited(_sub?.cancel());
      _listen();
    }
  }

  void _listen() =>
      _sub = widget.assistant.voiceRequests?.listen((_) => _onRequest());

  /// Opens the live-voice page; a call already running elsewhere (e.g. a
  /// compact assistant panel) continues on it.
  void _onRequest() {
    final a = widget.assistant;
    if (!mounted || !a.voiceEnabled) return;
    final voice = a.client.voice;
    if (a.launchMode == NexaLaunchMode.voice) {
      if (!voice.state.value.isActive) unawaited(voice.start());
      return;
    }
    a._openVoice(context);
  }

  @override
  void dispose() {
    unawaited(_sub?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// Opens live voice over the current page with a short rise-and-fade
/// (emphasized decelerate in, accelerate out).
Route<void> _liveVoiceRoute(NexaAssistantView assistant) =>
    PageRouteBuilder<void>(
      fullscreenDialog: true,
      transitionDuration: const Duration(milliseconds: 450),
      reverseTransitionDuration: const Duration(milliseconds: 300),
      pageBuilder: (context, _, _) => _AssistantScope(
        client: assistant.client,
        child: _LiveVoicePage(assistant: assistant),
      ),
      transitionsBuilder: (context, animation, _, child) {
        if (NexaMotion.reduced(context)) return child;
        final curved = CurvedAnimation(
          parent: animation,
          curve: NexaMotion.emphasizedDecelerate,
          reverseCurve: NexaMotion.emphasizedAccelerate,
        );
        return FadeTransition(
          opacity: curved,
          child: SlideTransition(
            position: Tween(
              begin: const Offset(0, 0.06),
              end: Offset.zero,
            ).animate(curved),
            child: child,
          ),
        );
      },
    );

/// Live conversation (design L1): status dot, title and elapsed time over
/// the SDK voice view. Pushed: the call starts on open (a running call is
/// shown, not started again) and goes on when the page closes; the
/// hang-up button ends it. As the root ([NexaLaunchMode.voice]): the user
/// starts it.
class _LiveVoicePage extends StatefulWidget {
  const _LiveVoicePage({
    required this.assistant,
    this.root = false,
    this.onClose,
  });
  final NexaAssistantView assistant;
  final bool root;

  /// Close button action; null pops the enclosing navigator route.
  final VoidCallback? onClose;

  @override
  State<_LiveVoicePage> createState() => _LiveVoicePageState();
}

class _LiveVoicePageState extends State<_LiveVoicePage> {
  late final NexaVoiceController _voice = widget.assistant.client.voice;
  DateTime? _since;
  Duration _elapsed = Duration.zero;
  Timer? _tick;

  static bool _isLive(VoiceState s) => switch (s) {
    VoiceState.idle ||
    VoiceState.ended ||
    VoiceState.microphoneDenied ||
    VoiceState.quotaExceeded ||
    VoiceState.disconnected ||
    VoiceState.connecting => false,
    _ => true,
  };

  void Function()? _removePresenter;

  /// The user went to the chat with the call still running ("Chat"): with
  /// `endCallOnPop` the page then closes without ending it, and that chat
  /// ends it when it goes (the chat's call pill comes back here).
  bool _keepCall = false;

  @override
  void initState() {
    super.initState();
    final client = widget.assistant.client;
    _callPages[client] = (_callPages[client] ?? 0) + 1;
    _callInChat[client] = false;
    _CallRecorder.ensure(client);
    _voice.state.addListener(_onState);
    // Re-opened on a call already live (from the chat's call pill).
    _syncTimer();
    // Device tools requested during the call open above this page.
    final tc = widget.assistant.client.toolCalls;
    _removePresenter = tc.addPresenter(() => mounted ? context : null);
  }

  /// Surfaces the user dismissed during this call.
  final Set<String> _dismissedSurfaces = {};

  @override
  void dispose() {
    _removePresenter?.call();
    _voice.state.removeListener(_onState);
    _tick?.cancel();
    final client = widget.assistant.client;
    _callPages[client] = (_callPages[client] ?? 1) - 1;
    // The call belongs to the client, not to this page: closing, popping
    // or replacing it keeps the call. Explicit only: `endCallOnPop`.
    if (widget.assistant.endCallOnPop && !_keepCall) {
      unawaited(_voice.end());
    }
    super.dispose();
  }

  /// To the chat with the call still running.
  void _toChat() {
    _keepCall = true;
    _callInChat[widget.assistant.client] = true;
    final close = widget.onClose;
    if (close != null) {
      close();
    } else {
      unawaited(Navigator.of(context).maybePop());
    }
  }

  void _onState() {
    _syncTimer();
    if (mounted) setState(() {});
  }

  /// The call's time, from the controller's start (the chat's call pill
  /// reads the same), so it does not restart when the page is reopened.
  void _syncTimer() {
    final live = _isLive(_voice.state.value.phase);
    if (live && _since == null) {
      _since = _voice.callStartedAt ?? DateTime.now();
      _elapsed = DateTime.now().difference(_since!);
      _tick = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) {
          final since = _voice.callStartedAt ?? _since!;
          setState(() => _elapsed = DateTime.now().difference(since));
        }
      });
    } else if (!live &&
        _since != null &&
        _voice.state.value.phase != VoiceState.reconnecting) {
      _tick?.cancel();
      _since = null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final a = widget.assistant;
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final colors = NexaColors.of(context);
    final phase = _voice.state.value.phase;
    final dot = switch (phase) {
      VoiceState.reconnecting ||
      VoiceState.weakNetwork ||
      VoiceState.connecting ||
      VoiceState.modelBusy => colors.warning,
      VoiceState.disconnected ||
      VoiceState.microphoneDenied ||
      VoiceState.quotaExceeded => scheme.error,
      VoiceState.idle || VoiceState.ended => scheme.outline,
      _ => colors.success,
    };
    final mm = _elapsed.inMinutes.toString().padLeft(2, '0');
    final ss = (_elapsed.inSeconds % 60).toString().padLeft(2, '0');
    final settings = widget.root ? _settingsAction(context, a) : null;
    final actions = a.client.deviceActions;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: false,
        leading: widget.root
            ? null
            : IconButton(
                key: const Key('live_voice_close'),
                tooltip: l10n.assistantClose,
                onPressed:
                    widget.onClose ?? () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.close_rounded),
              ),
        titleSpacing: widget.root ? 16 : 0,
        centerTitle: !widget.root,
        // The design's call header: the name, and "Call · 02:14" under it
        // (the dot carries the connection state).
        title: widget.root
            ? _BrandTitle(assistant: a)
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    a.brand.nameFor(
                      Localizations.localeOf(context).languageCode,
                    ),
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: NexaMotion.of(context, NexaMotion.medium),
                        width: 7,
                        height: 7,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 6),
                      Flexible(
                        child: Text(
                          l10n.assistantLiveConversation,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      if (_since != null || _elapsed > Duration.zero) ...[
                        Text(
                          ' · ',
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                        Text(
                          '$mm:$ss',
                          key: const Key('live_voice_timer'),
                          textDirection: TextDirection.ltr,
                          style: TextStyle(
                            fontSize: 12,
                            color: scheme.onSurfaceVariant,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
        actions: [
          // Showing something keeps the call running: the camera, picker
          // and location prompt open above this page.
          if (actions.anyEnabled)
            IconButton(
              key: const Key('live_voice_show'),
              tooltip: l10n.voiceShowSomething,
              onPressed: () => showNexaAttachSheet(
                context,
                actions,
                surface: NexaItemSurface.voice,
              ),
              icon: const Icon(Icons.add_a_photo_outlined),
            ),
          // Design "المحادثة": the chat, with the call still running
          // (its pill there comes back here).
          if (!widget.root)
            // An icon (with its label as tooltip) so the title keeps its
            // room at large text sizes.
            Padding(
              padding: const EdgeInsetsDirectional.only(end: 8),
              child: Tooltip(
                message: l10n.assistantBackToChat,
                child: Material(
                  color: scheme.surfaceContainerHigh,
                  shape: const StadiumBorder(),
                  child: InkWell(
                    key: const Key('live_voice_to_chat'),
                    customBorder: const StadiumBorder(),
                    onTap: _toChat,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                      child: Icon(
                        Icons.forum_outlined,
                        size: 20,
                        color: scheme.onSurface,
                        semanticLabel: l10n.assistantBackToChat,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ?settings,
          if (settings != null) const SizedBox(width: 4),
        ],
      ),
      body: Column(
        children: [
          NexaVoiceIdentityNote(controller: _voice),
          ListenableBuilder(
            listenable: a.client.media,
            builder: (context, _) {
              final items = a.client.media.items;
              final tool = items.whereType<NexaToolRunItem>().lastOrNull;
              final places = a.client.media.latestPlaces;
              final surface = items
                  .whereType<NexaSurfaceItem>()
                  .where((i) => !_dismissedSurfaces.contains(i.surfaceId))
                  .lastOrNull;
              return Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Rich content during the call; mic/audio controls stay
                  // below and the call keeps running.
                  if (surface != null)
                    NexaSurfaceCompanion(
                      surfaceId: surface.surfaceId,
                      controller: a.client.surfaces,
                      onDismiss: () => setState(
                        () => _dismissedSurfaces.add(surface.surfaceId),
                      ),
                    ),
                  // The call's tool cards (approvals) are drawn here: a
                  // request that arrives while this page is closed waits
                  // with the client and is marked on the call control.
                  StarSphereCallSurface(
                    voice: _voice,
                    kind: StarSphereCallSurfaceKind.requestCards,
                    child: StarSphereVoiceCompanion(
                      media: a.client.media,
                      controller: a.client.toolCalls,
                      interactions: a.client.callInteractions.controller,
                      openExternal: (u) =>
                          (actions.options.urlOpener ?? const PluginUrlOpener())
                              .openInBrowser(u),
                    ),
                  ),
                  NexaMediaTray(
                    items: [...items.whereType<NexaAttachmentItem>()],
                    onOpen: (att) => openNexaImage(context, att, actions),
                  ),
                  if (places != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: NexaPlacesCard(
                        item: places,
                        compact: true,
                        selectedPlaceId: a.client.media.selectedPlaceId,
                        onSelect: a.client.media.selectPlace,
                        onDirections: actions.canOpenDirections
                            ? (p) => actions.openDirections(
                                context,
                                p,
                                surface: NexaItemSurface.voice,
                              )
                            : null,
                      ),
                    ),
                  if (tool != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                      child: NexaToolRunCard(item: tool, actions: actions),
                    ),
                ],
              );
            },
          ),
          Expanded(
            child: a.client.voiceView(
              key: const Key('live_voice_view'),
              autoStart: !widget.root,
              onOpenSettings: a.onOpenMicrophoneSettings,
              // A review's form is edited in the chat, never by voice.
              onOpenChat: widget.root ? null : _toChat,
            ),
          ),
        ],
      ),
    );
  }
}
