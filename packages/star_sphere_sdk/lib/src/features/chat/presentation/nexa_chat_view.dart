import 'dart:async';
import 'dart:io';
import 'dart:math' as math;

import 'package:clock/clock.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:star_sphere_device/star_sphere_device.dart'
    show PluginUrlOpener;
import 'package:star_sphere_sdk/src/data/network/error_mapper.dart';
import 'package:star_sphere_sdk/src/features/assistant/nexa_assistant_options.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_draft.dart';
import 'package:star_sphere_sdk/src/features/chat/attachments/star_sphere_attachment_strip.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_bloc.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_event.dart';
import 'package:star_sphere_sdk/src/features/chat/bloc/chat_state.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_surface_controller.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_surface_presentation.dart';
import 'package:star_sphere_sdk/src/features/dynamic_ui/nexa_ui_view.dart';
import 'package:star_sphere_sdk/src/features/history/nexa_history.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_entity_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_inline_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_host.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_interaction_text.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_question_card.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_ui_document_surface.dart';
import 'package:star_sphere_sdk/src/features/interactions/presentation/star_sphere_viewport_insets.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_interaction.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_active_ui_document.dart';
import 'package:star_sphere_sdk/src/features/interactions/star_sphere_interaction_controller.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_conversation_media.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_device_actions.dart';
import 'package:star_sphere_sdk/src/features/media/nexa_media_widgets.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_live_call_gate.dart';
import 'package:star_sphere_sdk/src/features/voice/nexa_voice_controller.dart';
import 'package:star_sphere_sdk/src/features/voice/presentation/star_sphere_call_pill.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_message_options.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_playback.dart';
import 'package:star_sphere_sdk/src/features/voice_messages/star_sphere_voice_recorder_port.dart';
import 'package:star_sphere_sdk/src/nexa_ui_settings.dart' as sdk;
import 'package:star_sphere_ui/star_sphere_ui.dart';

/// What the chat header says under the name.
enum NexaChatStatus { connecting, connected, reconnecting, offline, ended }

/// Embeddable chat body. Self-contained: installs the NEXA theme,
/// localisations and text direction so it renders correctly inside any host
/// widget tree, with or without the host's own localisation setup.
///
/// Obtain it via `StarSphereClient.chatView()`; do not construct directly.
class NexaChatView extends StatefulWidget {
  const NexaChatView({
    required this.createBloc,
    required this.settings,
    this.showEndAction = false,
    this.onEnded,
    this.suggestions,
    this.onVoice,
    this.media,
    this.deviceActions,
    this.history,
    this.surfaces,
    this.toolCalls,
    this.interactions,
    this.voice,
    this.callInteractions,
    this.onOpenCall,
    this.voiceMessages,
    this.voiceNotes,
    this.inlineInteractions = false,
    this.status,
    this.brand,
    super.key,
  });

  /// The assistant's name and mark for the head of each of its turns
  /// (null: the generic name and mark).
  final NexaBrand? brand;

  /// The chat's own interactions (lists, forms, reviews) are cards in the
  /// conversation, at their place, answered there; nothing slides over the
  /// chat by itself (a long list's "Show all" opens on a tap). False: the
  /// Active Interaction Surface (docked above the composer, Sheet, Focus).
  /// A live call's interactions keep their surface either way.
  final bool inlineInteractions;

  /// The chat's state for a header line (connected, reconnecting, ended).
  final ValueNotifier<NexaChatStatus>? status;

  /// Voice messages (`chat.voice_messages`): the composer's microphone,
  /// shown only while the session is granted `voiceMessages` (null: off).
  /// Voice messages already in the conversation are drawn either way.
  final StarSphereVoiceMessageOptions? voiceMessages;

  /// Local details of voice messages sent from this device (peaks, files).
  final StarSphereVoiceNotes? voiceNotes;

  /// The client's live voice (null: no call UI here). While a call is
  /// active the chat shows the call pill (state, time, mute, end; design
  /// "Compact call over chat").
  final NexaVoiceController? voice;

  /// The call's single active interaction
  /// (`StarSphereClient.callInteractions.active`; not owned here): shown in
  /// this chat's surface area, marked "from the call" (lists view only),
  /// and its interactions leave "from the call" chips in the history. The
  /// chat's own interactions stay on [interactions]; the two are composed,
  /// never merged.
  final StarSphereActiveInteractionController? callInteractions;

  /// The call pill was tapped: return to the full call screen (host
  /// navigation).
  final VoidCallback? onOpenCall;

  /// interaction/v1 reviews, forms and cards, shown at their tool call's
  /// place (null: off). Rendered only while the session has the
  /// capability; otherwise the confirmation card path applies.
  final StarSphereInteractionController? interactions;

  /// Host-local Dynamic UI surfaces (e.g. the theme picker).
  final NexaSurfaceController? surfaces;

  /// labeeb.sdk/1 tool calls, jobs, assets and `nexa.ui/1` documents.
  final StarSphereToolCallController? toolCalls;

  /// Records the conversation in the local history (null: off).
  final NexaHistoryController? history;

  /// Attachments / tool runs shared with live voice (null: text only).
  final NexaConversationMedia? media;

  /// Device actions behind the composer's attach button (null: hidden).
  final NexaDeviceActions? deviceActions;

  /// Factory for the screen's bloc (injected from the SDK container).
  final ChatBloc Function() createBloc;

  /// Live presentation settings.
  final ValueListenable<sdk.NexaUiSettings> settings;

  /// Whether an "end chat" affordance is rendered inside the view.
  final bool showEndAction;

  /// Called after the user ends the chat.
  final VoidCallback? onEnded;

  /// Suggested first messages for the empty conversation, per language code
  /// (`en`, `ar`). Tapping one sends it.
  final List<String> Function(String languageCode)? suggestions;

  /// When set, the composer shows a live-voice button that calls this.
  final VoidCallback? onVoice;

  @override
  State<NexaChatView> createState() => _NexaChatViewState();
}

class _NexaChatViewState extends State<NexaChatView> {
  late final ChatBloc _bloc = widget.createBloc()..add(const ChatStarted());

  @override
  void dispose() {
    _bloc.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<sdk.NexaUiSettings>(
      valueListenable: widget.settings,
      builder: (context, settings, _) {
        final locale = NexaLocale.fromTag(settings.languageTag);
        _bloc.languageTag = locale.languageCode;
        final theme = settings.resolveTheme(context, locale);
        return Localizations(
          locale: locale,
          delegates: NexaLocale.delegatesOf(context),
          child: Directionality(
            textDirection: NexaLocale.directionOf(locale),
            child: Theme(
              data: theme,
              child: BlocProvider.value(
                value: _bloc,
                child: _ChatBody(
                  showEndAction: widget.showEndAction,
                  onEnded: widget.onEnded,
                  suggestions:
                      widget.suggestions?.call(locale.languageCode) ?? const [],
                  onVoice: widget.onVoice,
                  media: widget.media,
                  actions: widget.deviceActions,
                  history: widget.history,
                  surfaces: widget.surfaces,
                  toolCalls: widget.toolCalls,
                  interactions: widget.interactions,
                  voice: widget.voice,
                  callInteractions: widget.callInteractions,
                  onOpenCall: widget.onOpenCall,
                  voiceMessages: widget.voiceMessages,
                  voiceNotes: widget.voiceNotes,
                  inlineInteractions: widget.inlineInteractions,
                  status: widget.status,
                  brand: widget.brand,
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _ChatBody extends StatefulWidget {
  const _ChatBody({
    required this.showEndAction,
    required this.suggestions,
    this.onEnded,
    this.onVoice,
    this.media,
    this.actions,
    this.history,
    this.surfaces,
    this.toolCalls,
    this.interactions,
    this.voice,
    this.callInteractions,
    this.onOpenCall,
    this.voiceMessages,
    this.voiceNotes,
    this.inlineInteractions = false,
    this.status,
    this.brand,
  });
  final bool inlineInteractions;

  /// The chat's state for a header line (connected, reconnecting, ended).
  final ValueNotifier<NexaChatStatus>? status;
  final NexaBrand? brand;
  final StarSphereVoiceMessageOptions? voiceMessages;
  final StarSphereVoiceNotes? voiceNotes;
  final NexaVoiceController? voice;
  final StarSphereActiveInteractionController? callInteractions;
  final VoidCallback? onOpenCall;
  final StarSphereInteractionController? interactions;
  final NexaSurfaceController? surfaces;
  final StarSphereToolCallController? toolCalls;
  final NexaHistoryController? history;
  final NexaConversationMedia? media;
  final NexaDeviceActions? actions;
  final bool showEndAction;
  final VoidCallback? onEnded;
  final List<String> suggestions;
  final VoidCallback? onVoice;

  @override
  State<_ChatBody> createState() => _ChatBodyState();
}

class _ChatBodyState extends State<_ChatBody> {
  static const _nearBottomThreshold = 72.0;

  final _scroll = ScrollController();
  final Set<String> _promptedPermissions = {};

  /// Whether the viewport is pinned to the newest message.
  bool _atBottom = true;

  /// New content arrived while scrolled up.
  bool _unseen = false;

  /// Messages on screen when the user was last at the newest one: the
  /// jump button counts the ones after (design "it counts new messages").
  int _seenMessages = 0;

  int get _newSinceSeen => math.max(
    0,
    (_bloc?.state.conversation.messages.length ?? 0) - _seenMessages,
  );

  /// Last accessibility announcement (only changes are announced).
  String? _announcement;
  ChatConnection? _announcedConnection;
  final Set<MessageId> _announcedCompleted = {};
  final Set<ClientMessageId> _announcedFailed = {};

  int _mediaCount = 0;
  StreamSubscription<ConversationEvent>? _toolEvents;

  /// The composer's field: typing in it collapses an expanded list.
  final _composerText = TextEditingController();
  final _composerFocus = FocusNode(debugLabel: 'nexa_composer');
  bool _composerHadText = false;

  /// The files of the message being written (host opted in with
  /// `NexaClientToolOptions.attachments`; needs the platform's assets).
  late final StarSphereAttachmentDraft? _draft =
      widget.actions?.options.attachments == null || widget.toolCalls == null
      ? null
      : StarSphereAttachmentDraft(
          limits: widget.actions!.options.attachments!,
          diagnostics: context.read<ChatBloc>().diagnostics,
        );

  /// The user started typing (focus gained, or the first character): an
  /// expanded list goes back to Peek. Edge-triggered so a chip the user
  /// opens while the keyboard is up still expands.
  void _onComposerFocus() {
    if (_composerFocus.hasFocus) _noteTyping();
  }

  void _onComposerText() {
    final has = _composerText.text.trim().isNotEmpty;
    if (has && !_composerHadText) _noteTyping();
    _composerHadText = has;
  }

  void _noteTyping() {
    _active?.noteUserTyping();
    widget.callInteractions?.noteUserTyping();
    _documents?.noteUserTyping();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bloc = context.read<ChatBloc>();
    final tc = widget.toolCalls;
    if (tc != null && _toolEvents == null) {
      // Tool calls are answered in this chat's session; device UI
      // (camera, pickers) is presented from this view.
      tc
        ..chatSession = (() => bloc.sessionId?.value)
        ..conversation = (() => bloc.conversationId)
        ..presenter = (() => mounted ? context : null)
        // A tool that records asks the host's permission handler.
        ..microphonePermission = (() =>
            mounted ? widget.voice?.microphonePermissionRequest : null)
        ..uiEventSink = bloc.sendUiEvent;
      _toolEvents = bloc.toolEvents.listen(tc.ingest);
    }
    if (tc != null && bloc.voiceApi == null) {
      bloc
        ..voiceApi = tc.api
        ..voiceLimits =
            widget.voiceMessages?.limits ?? const VoiceRecordingLimits();
    }
  }

  // ------------------------------------------------------ voice messages

  NexaVoiceRecorderController? _recorder;
  NexaVoicePlayback? _playback;
  bool _ownsPlayback = false;

  /// The chat's single voice player (created on first use).
  NexaVoicePlayback? get _voicePlayback {
    final existing = _playback;
    if (existing != null) return existing;
    final tc = widget.toolCalls;
    final custom = widget.voiceMessages?.playback;
    if (custom == null && tc == null) return null;
    _ownsPlayback = custom == null;
    return _playback =
        custom?.call() ??
        StarSphereVoicePlaybackController(content: tc!.api.voiceContent);
  }

  /// The composer's voice mode, or null (exactly the text composer) unless
  /// the host asked for voice messages and the session was granted them.
  NexaComposerVoice? _composerVoice(ChatBloc bloc) {
    final options = widget.voiceMessages;
    final cid = bloc.conversationId;
    if (options == null ||
        widget.toolCalls == null ||
        cid == null ||
        !bloc.voiceMessagesGranted) {
      return null;
    }
    final recorder = _recorder ??= NexaVoiceRecorderController(
      // The microphone is asked through the host's permission handler.
      port:
          options.recorder?.call() ??
          StarSphereVoiceRecorderPort(
            requestMicrophone: widget.voice?.microphonePermissionRequest,
          ),
      limits: options.limits,
      warnBefore: (options.style ?? const NexaVoiceMessageStyle()).warnBefore,
    );
    recorder.onSend = (rec) {
      // Taken only when the bloc will accept it; otherwise the take stays
      // in the preview (a recording is never dropped).
      if (!bloc.state.canSend ||
          bloc.sessionId == null ||
          bloc.voiceApi == null) {
        return false;
      }
      _active?.noteUserMessage();
      _documents?.noteUserTyping();
      bloc.add(ChatVoiceMessageSent(rec));
      return true;
    };
    unawaited(recorder.attach(cid));
    return NexaComposerVoice(
      controller: recorder,
      playback: _voicePlayback,
      style: options.style,
      onOpenSettings:
          options.onOpenSettings ?? widget.actions?.options.onOpenSettings,
    );
  }

  /// ✕ on an uploading bubble: the upload stops, the bubble goes, and the
  /// recording returns to the preview (nothing is lost).
  void _cancelVoiceUpload(ChatBloc bloc, ChatMessage m) {
    final v = m.voice;
    final local = v?.localId;
    if (v == null || local == null) return;
    bloc.add(ChatVoiceMessageDiscarded(local));
    final path = v.localPath;
    if (path != null) {
      unawaited(
        _recorder?.restore(
          VoiceRecording(
            path: path,
            duration: v.duration,
            sizeBytes: v.sizeBytes ?? 0,
            peaks: v.peaks,
          ),
        ),
      );
    }
  }

  /// Long press → delete on an unsent (failed) voice message.
  void _deleteUnsentVoice(ChatBloc bloc, ChatMessage m) {
    final v = m.voice;
    final local = v?.localId;
    if (v == null || local == null) return;
    unawaited(_playback?.release(local));
    bloc.add(ChatVoiceMessageDiscarded(local));
    final path = v.localPath;
    if (path != null) {
      final f = File(path);
      if (f.existsSync()) unawaited(f.delete().then((_) {}, onError: (_) {}));
    }
  }

  /// Voice messages the server knows: their peaks and files are kept on
  /// this device for history.
  void _rememberVoice(ConversationState conversation) {
    final notes = widget.voiceNotes;
    if (notes == null) return;
    for (final m in conversation.messages) {
      if (m.isVoice && m.role == MessageRole.user) unawaited(notes.remember(m));
    }
  }

  Future<bool> _openExternal(Uri url) {
    final opener = widget.actions?.options.urlOpener ?? const PluginUrlOpener();
    return opener.openInBrowser(url);
  }

  /// Sends [text]; an image the message refers to is uploaded to the
  /// conversation first and sent as an attachment (labeeb.sdk/1).
  Future<void> _send(ChatBloc bloc, String text) async {
    // The composer is tied to a question (PROPOSED): the text is that
    // question's answer, sent through the interaction route, never a chat
    // message.
    final ix = widget.interactions;
    final tied = ix?.composerTie.value;
    if (ix != null && tied != null) return _answerQuestion(ix, tied, text);
    // An ordinary message never answers an open question: it is still
    // waiting (the strip above the composer says so).
    ix?.noteUserMessage();
    // An expanded list goes back to Peek; nothing is cancelled.
    _active?.noteUserMessage();
    _documents?.noteUserTyping();
    final draft = _draft;
    if (draft != null && (draft.isNotEmpty || draft.uploading)) {
      return _sendWithFiles(bloc, text, draft);
    }
    final media = widget.media;
    final ref = media?.reference.value;
    final tc = widget.toolCalls;
    var attachments = const <String>[];
    if (ref != null && ref.localPath != null && tc != null) {
      final l10n = NexaLocalizations.of(context);
      final messenger = ScaffoldMessenger.maybeOf(context);
      final cid = bloc.conversationId;
      if (cid == null) {
        messenger?.showSnackBar(
          SnackBar(content: Text(l10n.tcUploadUnavailable)),
        );
        return;
      }
      try {
        final name = ref.name ?? ref.localPath!.split('/').last;
        final asset = await tc.api.uploadAsset(
          cid,
          await File(ref.localPath!).readAsBytes(),
          mime: uploadMimeFor(name) ?? ref.mimeType,
          filename: name,
        );
        attachments = [asset.id];
        media!.reference.value = ref.copyWith(
          remoteId: asset.id,
          status: NexaAttachmentStatus.uploaded,
        );
      } on Object catch (e) {
        final code = gatewayErrorCode(e);
        messenger?.showSnackBar(
          SnackBar(
            content: Text(
              code == 'forbidden' || code == null
                  ? l10n.tcUploadUnavailable
                  : starSphereErrorText(l10n, code),
            ),
          ),
        );
        return;
      }
    }
    bloc.add(ChatMessageSent(text, attachments: attachments));
    widget.actions?.onMessageSent(text);
  }

  /// Sends [text] as the answer of question [interactionId] (the composer
  /// is tied to it). Refused or failed: the text stays in the card's field
  /// (one home; the card says why and offers retry). Only when the
  /// question has no text field does it come back into the composer.
  Future<void> _answerQuestion(
    StarSphereInteractionController ix,
    String interactionId,
    String text,
  ) async {
    final r = await ix.answerQuestionWithText(interactionId, text);
    if (r.ok || !mounted || r.code != 'no_text_question') return;
    if (_composerText.text.trim().isEmpty) {
      _composerText.text = text;
      _composerText.selection = TextSelection.collapsed(offset: text.length);
    }
  }

  /// The waiting strip's tap: the question's card comes into view (the
  /// conversation's end first when it is not built yet).
  void _revealQuestion(String interactionId) {
    final ix = widget.interactions;
    if (ix == null || StarSphereQuestionCard.reveal(ix, interactionId)) return;
    _scrollToEnd(force: true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) StarSphereQuestionCard.reveal(ix, interactionId);
      });
    });
  }

  /// Uploads the message's files into its conversation (in order, each
  /// once), then sends the text with their asset ids as one message. Any
  /// failure sends nothing: the text goes back into the field and the
  /// files stay, the failed one with Retry.
  Future<void> _sendWithFiles(
    ChatBloc bloc,
    String text,
    StarSphereAttachmentDraft draft,
  ) async {
    final l10n = NexaLocalizations.of(context);
    final messenger = ScaffoldMessenger.maybeOf(context);
    void keepText() {
      if (_composerText.text.trim().isEmpty) {
        _composerText.text = text;
        _composerText.selection = TextSelection.collapsed(offset: text.length);
      }
    }

    void say(String line) => messenger?.showSnackBar(
      SnackBar(key: const Key('star_sphere_draft_notice'), content: Text(line)),
    );

    if (StarSphereDraftRefusals.of(draft).isNotEmpty) {
      // A refused file is still in the tray: it goes first.
      keepText();
      say(l10n.draftSendFailed);
      return;
    }
    if (draft.uploading) {
      keepText();
      say(l10n.draftBusy);
      return;
    }
    final tc = widget.toolCalls;
    final cid = bloc.conversationId;
    if (tc == null || cid == null) {
      keepText();
      say(l10n.tcUploadUnavailable);
      return;
    }
    final ids = await draft.uploadAll(
      cid,
      (
        conversation,
        bytes, {
        required mime,
        required filename,
        onProgress,
        cancel,
      }) async => (await tc.api.uploadAsset(
        conversation,
        bytes,
        mime: mime,
        filename: filename,
        onProgress: onProgress,
        cancel: cancel,
      )).id,
      errorCode: (e) => gatewayErrorCode(e) ?? 'upload_failed',
    );
    if (!mounted) return;
    // The conversation changed during the upload: these assets belong to
    // the old one and are never sent into the new one.
    if (ids == null || bloc.conversationId != cid) {
      keepText();
      final code = draft.failure;
      say(switch (code) {
        null || 'upload_failed' => l10n.draftSendFailed,
        'forbidden' => l10n.tcUploadUnavailable,
        _ => '${starSphereErrorText(l10n, code)}\n${l10n.draftSendFailed}',
      });
      return;
    }
    await _recordSentFiles(draft.files);
    if (!mounted) return;
    bloc.add(ChatMessageSent(text, attachments: ids));
    draft.clear();
    StarSphereDraftRefusals.of(draft).clear();
  }

  /// The sent files stay in the timeline (a local copy; the draft's own
  /// files are deleted).
  Future<void> _recordSentFiles(List<StarSphereDraftFile> files) async {
    final actions = widget.actions;
    final media = widget.media;
    if (actions == null || media == null) return;
    for (final f in files) {
      try {
        final a = f.isImage
            ? await actions.store.importImage(
                f.path,
                origin: NexaAttachmentOrigin.uploaded,
              )
            : await actions.store.importFile(f.path, f.name);
        media.add(
          NexaAttachmentItem(
            id: 'sent_${f.id}',
            createdAt: a.createdAt,
            attachment: a.copyWith(
              status: NexaAttachmentStatus.uploaded,
              remoteId: f.assetId,
            ),
          ),
        );
      } on Object {
        // Only the local preview is missing; the message is sent anyway.
      }
    }
  }

  /// Retry on a failed file: sends the message in the field again.
  void _retryFiles(ChatBloc bloc) {
    final text = _composerText.text.trim();
    if (text.isEmpty) {
      _composerFocus.requestFocus();
      return;
    }
    _composerText.clear();
    unawaited(_send(bloc, text));
  }

  @override
  void initState() {
    super.initState();
    _scroll.addListener(_onScroll);
    // Opened already ended: the divider closes the history, without a
    // time (when it ended is not known here).
    final initial = context.read<ChatBloc>().state.conversation;
    if (initial.phase == ConversationPhase.ended &&
        initial.messages.isNotEmpty) {
      _noteSessionEnd(initial, timed: false);
    }
    widget.media?.addListener(_onMedia);
    _mediaCount = widget.media?.items.length ?? 0;
    widget.interactions?.addListener(_onInteractions);
    _interactionCount = widget.interactions?.interactions.length ?? 0;
    if (widget.interactions case final ix?) {
      _noteConnection(context.read<ChatBloc>().state.connection);
      // The user's view of the surface (minimised, expanded, the chip
      // they opened) belongs to the conversation: a chat built again for
      // it shows the same thing, once.
      _active = StarSphereActiveInteractionController(
        ix,
        online: _online,
        keepViewState: true,
      );
      // Inline: documents stay cards at their place too.
      if (widget.toolCalls case final tc? when !widget.inlineInteractions) {
        _documents = StarSphereActiveUiDocumentController(tc);
      }
    }
    _seenDocuments.addAll(_documentIds());
    widget.toolCalls?.addListener(_onToolCalls);
    widget.voice?.state.addListener(_onCall);
    _callLive = widget.voice?.state.value.isActive ?? false;
    widget.callInteractions?.interactions.addListener(_onCallInteractions);
    widget.callInteractions?.addListener(_onCallActive);
    _composerFocus.addListener(_onComposerFocus);
    _composerText.addListener(_onComposerText);
    _chatOverlay.addListener(_onOverlay);
    _callOverlay.addListener(_onOverlay);
  }

  /// Tool calls that already made an open list step aside.
  final Set<String> _yieldedFor = {};

  /// Another tool call asks the user something (an approval, a device
  /// permission): the open list steps aside to its pill so the question is
  /// what the user sees (client-only; the list stays open).
  void _onToolCalls() {
    final active = _active;
    final tc = widget.toolCalls;
    final current = active?.active;
    if (active == null ||
        tc == null ||
        current == null ||
        !active.activeYields) {
      return;
    }
    for (final a in tc.activities) {
      final asks =
          a.call.status == NexaToolCallStatus.awaitingApproval ||
          a.phase == StarSphereLocalPhase.awaitingUser;
      if (asks &&
          a.call.id != current.view.toolCallId &&
          _yieldedFor.add(a.call.id)) {
        active.yieldToPrompt();
      }
    }
  }

  /// The chat's single active interaction (design: one surface above the
  /// composer; the history keeps chips).
  StarSphereActiveInteractionController? _active;

  /// The event stream is connected: interactions can be answered (offline,
  /// every answer is disabled; on reconnect they are re-read first).
  final ValueNotifier<bool> _online = ValueNotifier(true);

  /// The stream reconnects routinely (idle closes): only a connection that
  /// stays down this long counts as offline. Meanwhile an answer is still
  /// a plain request; if it fails, the controller reports it as before.
  static const _offlineAfter = Duration(seconds: 2);
  Timer? _offlineTimer;

  void _noteConnection(ChatConnection c) {
    if (c == ChatConnection.connected) {
      _offlineTimer?.cancel();
      _offlineTimer = null;
      _online.value = true;
      return;
    }
    if (!_online.value || _offlineTimer != null) return;
    _offlineTimer = Timer(_offlineAfter, () {
      _offlineTimer = null;
      if (mounted) _online.value = false;
    });
  }

  int _interactionCount = 0;

  /// A new interaction or progress line: rebuild (a new one scrolls into
  /// view; a replacement keeps the position).
  void _onInteractions() {
    if (!mounted) return;
    final n = widget.interactions!.interactions.length;
    final added = n > _interactionCount;
    _interactionCount = n;
    setState(() {});
    if (added) _scrollToEnd();
  }

  /// Tool calls that have a card in the timeline (their interactions are
  /// shown under it).
  Set<String> get _toolCardIds => {
    for (final i in widget.media?.items ?? const <NexaConversationItem>[])
      if (i is NexaToolCallItem) i.toolCallId,
  };

  /// The messages on screen, by id.
  Set<String> _messageIds = const {};

  /// A question belongs right after the text of the message that asks it
  /// (interaction/v1 §16.3), not under its tool call.
  bool _afterMessage(StarSphereInteraction e) =>
      e.view.kind == InteractionKind.question &&
      _messageIds.contains(e.view.messageId);

  /// One history chip per interaction (design "Reference chip").
  List<Widget> _references(
    List<StarSphereInteraction> list, {
    bool afterMessage = false,
  }) {
    final active = _active;
    if (active == null || widget.interactions!.capabilityFallback) {
      return const [];
    }
    return [
      for (final e in list)
        // An empty list leaves no chip: its activity line says so. Inline,
        // a replaced interaction leaves nothing (its newer one shows).
        if (_afterMessage(e) == afterMessage &&
            !_emptyCards(e.view.document) &&
            !(widget.inlineInteractions &&
                e.view.state == InteractionState.superseded))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _reference(active, e),
          ),
    ];
  }

  /// An interaction's trace in the history: its reference chip, or, for a
  /// receipt (Draft 9: history that is never the active surface), the
  /// receipt itself as a card at its place.
  Widget _reference(
    StarSphereActiveInteractionController owner,
    StarSphereInteraction e, {
    bool fromCall = false,
  }) => e.view.kind == InteractionKind.receipt
      ? _receipt(owner, e)
      : widget.inlineInteractions && !fromCall
      ? StarSphereInlineInteraction(
          key: ValueKey('ix_inline_${e.id}'),
          controller: owner.interactions,
          interactionId: e.id,
          onOpenUrl: _openExternal,
        )
      : StarSphereInteractionReference(
          active: owner,
          interactionId: e.id,
          onOpenUrl: _openExternal,
          fromCall: fromCall,
        );

  /// A receipt at its place. Receipts of one entity (an order seen when it
  /// was placed and again when its status was asked) are one card: the
  /// latest is the entity's card, the earlier ones its status history
  /// (StarSphereReceiptEntities). Without a known entity: the receipt as is.
  Widget _receipt(
    StarSphereActiveInteractionController owner,
    StarSphereInteraction e,
  ) {
    final place = _receiptPlaces()[e.id];
    if (place == null) {
      return StarSphereInteractionCard(
        key: ValueKey('ix_receipt_card_${e.id}'),
        controller: owner.interactions,
        interactionId: e.id,
        onOpenUrl: _openExternal,
      );
    }
    return place.latest
        ? StarSphereEntityCard(
            key: ValueKey('ix_entity_${e.id}'),
            controller: owner.interactions,
            interactionId: e.id,
            place: place,
            onOpenUrl: _openExternal,
          )
        : StarSphereEntityHistoryLine(
            key: ValueKey('ix_entity_${e.id}'),
            controller: owner.interactions,
            interactionId: e.id,
            place: place,
            onOpenUrl: _openExternal,
          );
  }

  /// Every receipt of this conversation (the chat's and the call's), placed
  /// by entity.
  Map<String, StarSphereEntityPlace> _receiptPlaces() {
    final chat = widget.interactions;
    final call = widget.callInteractions?.interactions;
    return starSpherePlaceReceipts([
      ...?chat?.interactions,
      if (call != null && !identical(call, chat)) ...call.interactions,
    ], chat?.entities ?? call?.entities);
  }

  static bool _emptyCards(InteractionDocument? d) =>
      d is CardsDocument && d.items.isEmpty;

  /// Whether live interactions without a tool card exist (shown last).
  bool _hasLooseInteractions(Set<String> cards) {
    final ix = widget.interactions;
    if (ix == null || ix.capabilityFallback) return false;
    return ix.interactions.any(
          (i) =>
              !i.stored &&
              !cards.contains(i.view.toolCallId) &&
              !_afterMessage(i),
        ) ||
        ix.progressMessages.keys.any((id) => !cards.contains(id));
  }

  /// Stored snapshots of earlier sessions whose tool call is not on a
  /// loaded page: placed by the time they were first shown.
  List<_StoredInteraction> _storedLoose(Set<String> cards) {
    final ix = widget.interactions;
    if (ix == null || ix.capabilityFallback || _active == null) return const [];
    return [
      for (final e in ix.interactions)
        if (e.stored && !cards.contains(e.view.toolCallId) && !_afterMessage(e))
          _StoredInteraction(
            e.id,
            e.firstSeenAt ?? DateTime.fromMillisecondsSinceEpoch(0),
          ),
    ];
  }

  /// A call is active: the pill shows (the call's surface follows its own
  /// active interaction).
  bool _callLive = false;

  /// The pill keeps one element (its timer) wherever it is placed.
  final GlobalKey _pillKey = GlobalKey(debugLabel: 'nexa_call_pill');

  /// A Sheet / Focus of the chat's or the call's host is up.
  final ValueNotifier<bool> _chatOverlay = ValueNotifier(false);
  final ValueNotifier<bool> _callOverlay = ValueNotifier(false);

  bool get _pillFloats => _chatOverlay.value || _callOverlay.value;

  void _onOverlay() => _rebuildSoon();

  Widget _callPill(NexaVoiceController voice) => KeyedSubtree(
    key: _pillKey,
    child: StarSphereCallPill(
      key: const ValueKey('nexa_call_pill'),
      voice: voice,
      onOpen: widget.onOpenCall,
    ),
  );

  void _onCall() {
    final live = widget.voice?.state.value.isActive ?? false;
    if (live == _callLive) return;
    _callLive = live;
    if (live) {
      // The call owns the microphone and the audio: a recording stops into
      // its preview (nothing sent or lost), playback pauses.
      unawaited(_recorder?.interrupt());
      unawaited(_playback?.pause());
    }
    _rebuildSoon();
  }

  /// Call interactions that already made the chat's open list step aside.
  final Set<String> _callYielded = {};

  /// One docked surface at a time: when the call's interaction comes on
  /// screen, the chat's open list steps aside to its pill (client-only;
  /// a chat review never yields).
  void _onCallActive() {
    final call = widget.callInteractions;
    final chat = _active;
    final id = call?.activeId;
    if (call == null ||
        chat == null ||
        id == null ||
        !starSphereInteractionShown(call) ||
        !_callYielded.add(id)) {
      return;
    }
    if (starSphereInteractionShown(chat) && chat.activeYields) {
      chat.yieldToPrompt();
    }
  }

  /// The call's interactions changed (a new chip, a state): rebuild the
  /// history.
  void _onCallInteractions() => _rebuildSoon();

  /// Rebuilds now, or after the current frame when the change arrives
  /// while the tree is locked (a call page ending the call as it unmounts).
  void _rebuildSoon() {
    if (!mounted) return;
    if (SchedulerBinding.instance.schedulerPhase ==
        SchedulerPhase.persistentCallbacks) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) setState(() {});
      });
      return;
    }
    setState(() {});
  }

  /// The call's interactions of [toolCallIds] not already the chat's own
  /// (one chip per interaction id).
  List<StarSphereInteraction> _callFor(Iterable<String> toolCallIds) {
    final call = widget.callInteractions?.interactions;
    if (call == null) return const [];
    final ids = toolCallIds.toSet();
    return [
      for (final e in call.interactions)
        if (ids.contains(e.view.toolCallId) && !_chatHas(e.id)) e,
    ];
  }

  bool _chatHas(String id) => widget.interactions?.interaction(id) != null;

  /// "From the call" chips (tapping opens the call's interaction in this
  /// chat's surface while it is open, a read-only snapshot after).
  List<Widget> _callReferences(List<StarSphereInteraction> list) {
    final call = widget.callInteractions;
    if (call == null) return const [];
    return [
      for (final e in list)
        if (!_emptyCards(e.view.document))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: _reference(call, e, fromCall: true),
          ),
    ];
  }

  /// The call's interactions whose tool call has no item in this timeline:
  /// placed by the time they were first shown.
  List<_StoredInteraction> _callLoose(Set<String> cards) {
    final call = widget.callInteractions?.interactions;
    if (call == null) return const [];
    return [
      for (final e in call.interactions)
        if (!cards.contains(e.view.toolCallId) && !_chatHas(e.id))
          _StoredInteraction(
            e.id,
            e.firstSeenAt ?? DateTime.fromMillisecondsSinceEpoch(0),
            call: true,
          ),
    ];
  }

  @override
  void dispose() {
    _draft?.dispose();
    _recorder?.dispose();
    final playback = _playback;
    if (_ownsPlayback && playback is StarSphereVoicePlaybackController) {
      playback.dispose();
    }
    widget.voice?.state.removeListener(_onCall);
    widget.callInteractions?.interactions.removeListener(_onCallInteractions);
    widget.callInteractions?.removeListener(_onCallActive);
    widget.media?.removeListener(_onMedia);
    widget.interactions?.removeListener(_onInteractions);
    widget.toolCalls?.removeListener(_onToolCalls);
    _active?.dispose();
    _chatOverlay.dispose();
    _callOverlay.dispose();
    _offlineTimer?.cancel();
    _online.dispose();
    _documents?.dispose();
    _composerFocus
      ..removeListener(_onComposerFocus)
      ..dispose();
    _composerText
      ..removeListener(_onComposerText)
      ..dispose();
    // This view's sender goes away with it (the client's fallback takes
    // over); never clear one a newer chat view installed.
    final tc = widget.toolCalls;
    if (tc != null && _bloc != null && tc.uiEventSink == _bloc!.sendUiEvent) {
      tc.uiEventSink = null;
    }
    unawaited(_toolEvents?.cancel());
    _scroll
      ..removeListener(_onScroll)
      ..dispose();
    super.dispose();
  }

  /// `nexa.ui/1` documents through the Active Interaction Surface (null:
  /// no surface here; they stay inline cards).
  StarSphereActiveUiDocumentController? _documents;

  /// Documents already on screen: only a fresh one opens the surface (a
  /// restored history never does).
  final Set<String> _seenDocuments = {};

  Iterable<String> _documentIds() => [
    for (final i in widget.media?.items ?? const <NexaConversationItem>[])
      if (i is NexaUiDocumentItem) i.uiId,
  ];

  void _presentFreshDocuments() {
    final docs = _documents;
    final now = DateTime.now().toUtc();
    for (final i in widget.media?.items ?? const <NexaConversationItem>[]) {
      if (i is! NexaUiDocumentItem || !_seenDocuments.add(i.uiId)) continue;
      final fresh =
          i.surface == NexaItemSurface.chat &&
          now.difference(i.createdAt).abs() < const Duration(minutes: 2);
      if (docs != null && fresh) {
        // A fresh document takes the surface from an open list (it steps
        // aside to its pill); a review on screen keeps it, and the
        // document waits behind it.
        final active = _active;
        if (starSphereInteractionShown(active) && active!.activeYields) {
          active.yieldToPrompt();
        }
        docs.present(i.uiId);
      }
    }
  }

  void _onMedia() {
    if (!mounted) return;
    _presentFreshDocuments();
    final n = widget.media!.items.length;
    final added = n > _mediaCount;
    _mediaCount = n;
    setState(() {});
    if (added) _scrollToEnd(force: true);
  }

  Future<void> _directions(
    BuildContext context,
    NexaDeviceActions actions,
    NexaPlace place,
  ) async {
    final messenger = ScaffoldMessenger.maybeOf(context);
    final failed = NexaLocalizations.of(context).directionsFailed;
    final r = await actions.openDirections(context, place);
    if (!r.isSuccess) {
      messenger?.showSnackBar(SnackBar(content: Text(failed)));
    }
  }

  /// Messages and media items in time order; the tool calls of one turn
  /// (adjacent, no message between them) are one entry.
  List<Object> _timeline(List<ChatMessage> messages) {
    final cards = _toolCardIds;
    _messageIds = {
      for (final m in messages)
        if (m.role == MessageRole.assistant) m.id.value,
    };
    final asked = {
      for (final e
          in widget.interactions?.interactions ??
              const <StarSphereInteraction>[])
        if (_afterMessage(e)) e.view.messageId!,
    };
    final base = _withQuestions(
      asked,
      _turns(
        _ordered(messages, [
          ..._storedLoose(cards),
          ..._callLoose(cards),
        ], _sessionEnds),
      ),
    );
    if (!_hasLooseInteractions(cards)) return _withTurns(_withDays(base));
    // The interactions without a tool card belong before a trailing
    // session-end divider (they are that session's).
    var at = base.length;
    while (at > 0 && base[at - 1] is _SessionEnd) {
      at--;
    }
    return _withTurns(
      _withDays([
        ...base.take(at),
        _LooseInteractions(cards),
        ...base.skip(at),
      ]),
    );
  }

  static List<Object> _withQuestions(Set<String> asked, List<Object> items) =>
      asked.isEmpty
      ? items
      : [
          for (final i in items) ...[
            i,
            if (i is ChatMessage && asked.contains(i.id.value))
              _MessageQuestions(i.id.value),
          ],
        ];

  /// Who an entry belongs to (design "A conversation with a clear rhythm"):
  /// the user's bubbles, the assistant's turn, or neither (day line,
  /// session end).
  static _Side _sideOf(Object item) => switch (item) {
    final ChatMessage m =>
      m.role == MessageRole.user ? _Side.user : _Side.assistant,
    final NexaAttachmentItem a => a.fromUser ? _Side.user : _Side.assistant,
    // A file the user sent, restored from the server's history.
    final NexaAssetItem a when a.asset.origin == 'user' => _Side.user,
    _DayChip() || _SessionEnd() => _Side.none,
    _UserMeta() || _PhotoGroup() => _Side.user,
    _AssistantHead() => _Side.assistant,
    _ => _Side.assistant,
  };

  /// The assistant's turn opens with its head (mark, name, time); the
  /// user's consecutive bubbles share one time and delivery line under
  /// the last.
  /// A user turn with nothing to show (an interaction answer the platform
  /// records as an empty message): the card shows the answer.
  static bool _silentUserTurn(Object item) =>
      item is ChatMessage &&
      item.role == MessageRole.user &&
      item.text.trim().isEmpty &&
      !item.isVoice &&
      item.status != MessageStatus.failed &&
      item.status != MessageStatus.pending;

  static List<Object> _withTurns(List<Object> input) {
    final items = _groupPhotos([
      for (final i in input)
        if (!_silentUserTurn(i)) i,
    ]);
    final out = <Object>[];
    var side = _Side.none;
    ChatMessage? lastUser;
    void closeUser() {
      final m = lastUser;
      if (m != null) out.add(_UserMeta(m));
      lastUser = null;
    }

    for (final item in items) {
      final s = _sideOf(item);
      if (s != _Side.user) closeUser();
      if (s == _Side.assistant && side != _Side.assistant) {
        out.add(_AssistantHead(_timeOf(item)));
      }
      out.add(item);
      if (item case final ChatMessage m when s == _Side.user) {
        lastUser = m;
      }
      side = s;
    }
    closeUser();
    return out;
  }

  /// A photo the user sent (on this device, or restored from history).
  static bool _userPhoto(Object item) => switch (item) {
    final NexaAttachmentItem a =>
      a.fromUser &&
          a.attachment.isImage &&
          a.attachment.status == NexaAttachmentStatus.uploaded,
    final NexaAssetItem a =>
      a.asset.origin == 'user' && (a.asset.mime ?? '').startsWith('image/'),
    _ => false,
  };

  /// Several photos sent together show as one grid (design "Several
  /// photos: a 2 × 2 grid").
  static List<Object> _groupPhotos(List<Object> items) {
    final out = <Object>[];
    var run = <NexaConversationItem>[];
    void close() {
      if (run.length > 1) {
        out.add(_PhotoGroup(run));
      } else {
        out.addAll(run);
      }
      run = [];
    }

    for (final item in items) {
      if (_userPhoto(item)) {
        final it = item as NexaConversationItem;
        if (run.isNotEmpty &&
            it.createdAt.difference(run.last.createdAt).abs() >
                const Duration(seconds: 5)) {
          close();
        }
        run.add(it);
        continue;
      }
      close();
      out.add(item);
    }
    close();
    return out;
  }

  static DateTime? _timeOf(Object item) => switch (item) {
    final ChatMessage m => m.createdAt,
    final NexaConversationItem i => i.createdAt,
    _ => null,
  };

  /// Space above [next]: 18 between turns, 3 between the user's bubbles,
  /// 10 inside the assistant's turn.
  static double _gapBetween(Object prev, Object next) {
    final a = _sideOf(prev);
    final b = _sideOf(next);
    if (next is _AssistantHead || a != b || b == _Side.none) return 18;
    if (b == _Side.user) return 3;
    if (prev is _AssistantHead) return 6;
    return 10;
  }

  /// A day chip before the first message of each day (the design's
  /// "Today · 11:40").
  static List<Object> _withDays(List<Object> items) {
    final out = <Object>[];
    DateTime? last;
    for (final item in items) {
      if (item is ChatMessage) {
        final l = item.createdAt.toLocal();
        final day = DateTime(l.year, l.month, l.day);
        if (day != last) {
          out.add(_DayChip(item.createdAt));
          last = day;
        }
      }
      out.add(item);
    }
    return out;
  }

  /// Where sessions of this conversation ended (design "Session recovery &
  /// end": a divider marks the end). Recorded on the device when the view
  /// sees it happen: the conversation state carries no end time.
  final List<_SessionEnd> _sessionEnds = [];
  final Set<String> _endedSessions = {};

  /// The newest time in the timeline: a divider is anchored after it even
  /// when the device clock is behind the server's message times.
  DateTime _latestItemTime(ConversationState conv) {
    var latest = DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);
    for (final m in conv.messages) {
      if (m.createdAt.isAfter(latest)) latest = m.createdAt;
    }
    for (final i in widget.media?.items ?? const <NexaConversationItem>[]) {
      if (i.createdAt.isAfter(latest)) latest = i.createdAt;
    }
    return latest;
  }

  /// The session ended ([timed]: seen now) or was replaced by a new one: a
  /// divider goes where it ended. Once per session.
  void _noteSessionEnd(
    ConversationState conv, {
    String? sessionId,
    bool timed = true,
  }) {
    final id = sessionId ?? conv.sessionId?.value ?? '';
    if (!_endedSessions.add(id)) return;
    final now = clock.now();
    // Right after the items present now (server times), whatever the
    // device clock says: later replies sort below it.
    final hasItems =
        conv.messages.isNotEmpty || (widget.media?.items.isNotEmpty ?? false);
    final anchor = hasItems
        ? _latestItemTime(conv).add(const Duration(microseconds: 1))
        : now;
    _sessionEnds.add(_SessionEnd(anchor, timed ? now : null));
  }

  void _trackSessionEnd(ChatState prev, ChatState now) {
    final a = prev.conversation;
    final b = now.conversation;
    // A cleared / new conversation starts without dividers.
    if (a.messages.isNotEmpty && b.messages.isEmpty) {
      _sessionEnds.clear();
      _endedSessions.clear();
    }
    // An idle session that timed out is renewed in the same conversation
    // without the user doing anything: nothing to mark (a line each few
    // idle minutes read as the chat ending). Only a real end is marked.
    if (b.phase == ConversationPhase.ended &&
        a.phase != ConversationPhase.ended &&
        !_renewed(b)) {
      _noteSessionEnd(b);
    }
  }

  /// The session ended only to be renewed (idle expiry).
  static bool _renewed(ConversationState c) =>
      c.endReason == SessionEndReason.expired;

  /// Folds adjacent tool call items into [_ToolTurn]s. A turn after the
  /// last user message may offer a retry of that message.
  static List<Object> _turns(List<Object> ordered) {
    final out = <Object>[];
    String? lastUser;
    var userAfter = <int>[];
    for (final o in ordered) {
      if (o is ChatMessage && o.role == MessageRole.user) {
        lastUser = o.text;
        userAfter = [
          for (final (i, e) in out.indexed)
            if (e is _ToolTurn) i,
        ];
      }
      if (o is NexaToolCallItem) {
        final prev = out.lastOrNull;
        if (prev is _ToolTurn) {
          out[out.length - 1] = prev.add(o.toolCallId);
        } else {
          out.add(_ToolTurn([o.toolCallId], userText: lastUser));
        }
        continue;
      }
      out.add(o);
    }
    // Turns followed by a newer user message are history: no retry there.
    for (final i in userAfter) {
      out[i] = (out[i] as _ToolTurn).withoutRetry();
    }
    return out;
  }

  List<Object> _ordered(
    List<ChatMessage> messages, [
    List<_StoredInteraction> stored = const [],
    List<_SessionEnd> ends = const [],
  ]) {
    final items = widget.media?.items ?? const <NexaConversationItem>[];
    if (items.isEmpty && stored.isEmpty && ends.isEmpty) return messages;
    final n = messages.length + items.length;
    final out =
        <(DateTime, int, Object)>[
          for (final (i, m) in messages.indexed) (m.createdAt, i, m),
          for (final (i, it) in items.indexed)
            (it.createdAt, messages.length + i, it),
          for (final (i, s) in stored.indexed) (s.at, n + i, s),
          for (final (i, e) in ends.indexed)
            (e.anchor, n + stored.length + i, e),
        ]..sort((a, b) {
          final c = a.$1.compareTo(b.$1);
          return c != 0 ? c : a.$2.compareTo(b.$2);
        });
    return [for (final e in out) e.$3];
  }

  /// The assistant's turn sits on one indent under its head's name.
  static Widget _indented(Object item, Widget child) =>
      _sideOf(item) == _Side.assistant && item is! _AssistantHead
      ? Padding(
          padding: const EdgeInsetsDirectional.only(
            start: _AssistantHeadView.indent,
          ),
          child: child,
        )
      : child;

  Widget _mediaRow(BuildContext context, NexaConversationItem item) {
    final actions = widget.actions;
    return switch (item) {
      NexaAttachmentItem() => NexaAttachmentBubble(
        item: item,
        onOpen: () => openNexaImage(context, item.attachment, actions),
      ),
      NexaToolRunItem() => NexaToolRunCard(item: item, actions: actions),
      NexaPlacesItem() => NexaPlacesCard(
        item: item,
        selectedPlaceId: widget.media?.selectedPlaceId,
        onSelect: widget.media?.selectPlace,
        onDirections: actions == null || !actions.canOpenDirections
            ? null
            : (place) => _directions(context, actions, place),
        onRetry: actions == null || !actions.canShareLocation
            ? null
            : () => actions.shareLocation(context),
        onOpenSettings: actions?.options.onOpenSettings,
      ),
      NexaSurfaceItem(:final surfaceId) => _surfaceRow(context, surfaceId),
      NexaTranscriptRefItem() => const SizedBox.shrink(),
      NexaToolCallItem(:final toolCallId) => _toolTurn(
        context,
        _ToolTurn([toolCallId]),
      ),
      NexaUiDocumentItem(:final uiId) => switch (widget.toolCalls) {
        // Through the surface: the history keeps a chip.
        final _? when _documents != null => StarSphereUiDocumentReference(
          documents: _documents!,
          uiId: uiId,
          interactions: _active,
          openExternal: _openExternal,
        ),
        final tc? => NexaUiDocumentCard(
          uiId: uiId,
          controller: tc,
          openExternal: _openExternal,
        ),
        null => const SizedBox.shrink(),
      },
      NexaAssetItem(:final asset, :final toolCallId) =>
        // Shown inside its tool card when that card is on screen.
        widget.toolCalls == null ||
                (toolCallId != null &&
                    widget.toolCalls!.activity(toolCallId) != null)
            ? const SizedBox.shrink()
            : StarSphereAssetView(
                asset: asset,
                bytes: widget.toolCalls!.assetBytes,
                onDelete: widget.toolCalls!.deleteAsset,
              ),
    };
  }

  /// The tool calls of one turn: the calls that need nothing from the user
  /// share one activity line (latest phrase, total count); a call that
  /// waits for the user keeps its card (Allow, Confirm, settings recovery,
  /// job cancel, files, result lists). Chips follow their call.
  Widget _toolTurn(BuildContext context, _ToolTurn turn) {
    final tc = widget.toolCalls;
    if (tc == null) return const SizedBox.shrink();
    final bloc = context.read<ChatBloc>();
    return ListenableBuilder(
      key: Key('labeeb_turn_${turn.ids.first}'),
      listenable: Listenable.merge([
        tc,
        ?widget.interactions,
        ?widget.callInteractions?.interactions,
      ]),
      builder: (context, _) {
        final quiet = <String>[];
        final calls = <String>[];
        for (final id in turn.ids) {
          final a = tc.activity(id);
          if (a == null) continue;
          calls.add(id);
          final refs =
              widget.interactions?.forToolCall(id) ??
              const <StarSphereInteraction>[];
          final callRefs = _callFor([id]);
          // A call answered by its interaction (the review is in the
          // surface) needs nothing more from its own card.
          if (StarSphereToolCallCard.isQuiet(a) ||
              (refs.isNotEmpty &&
                  _active != null &&
                  a.phase == StarSphereLocalPhase.idle &&
                  a.recovery == null &&
                  a.assets.isEmpty) ||
              (callRefs.isNotEmpty &&
                  a.phase == StarSphereLocalPhase.idle &&
                  a.recovery == null &&
                  a.assets.isEmpty)) {
            quiet.add(id);
          }
        }
        if (calls.isEmpty) return const SizedBox.shrink();
        final text = turn.userText;
        final retry = text == null || text.trim().isEmpty
            ? null
            : () {
                if (!bloc.state.canSend) return;
                _active?.noteUserMessage();
                bloc.add(ChatMessageSent(text));
              };
        List<Widget> refsOf(Iterable<String> ids) => [
          ..._references([
            for (final id in ids) ...?widget.interactions?.forToolCall(id),
          ]),
          ..._callReferences(_callFor(ids)),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final id in calls)
              if (!quiet.contains(id)) ...[
                StarSphereToolCallCard(
                  toolCallId: id,
                  controller: tc,
                  openExternal: _openExternal,
                ),
                ...refsOf([id]),
              ] else if (id == quiet.first) ...[
                StarSphereActivityLine.merged(
                  controller: tc,
                  toolCallIds: quiet,
                  interactions: widget.interactions,
                  onRetry: bloc.state.canSend ? retry : null,
                ),
                ...refsOf(quiet),
              ],
          ],
        );
      },
    );
  }

  Widget _surfaceRow(BuildContext context, String surfaceId) {
    final surfaces = widget.surfaces;
    final s = surfaces?.surface(surfaceId);
    if (surfaces == null || s == null) return const SizedBox.shrink();
    if (s.presentation == NexaPresentation.expandable) {
      return NexaSurfaceExpandable(surfaceId: surfaceId, controller: surfaces);
    }
    final overlay = const {
      NexaPresentation.bottomSheet,
      NexaPresentation.modal,
      NexaPresentation.fullScreen,
      NexaPresentation.floatingPanel,
    }.contains(s.presentation);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        NexaSurfaceCard(surfaceId: surfaceId, controller: surfaces),
        if (overlay)
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton.icon(
              key: Key('nexa_surface_open_$surfaceId'),
              onPressed: () => showNexaSurface(context, surfaces, surfaceId),
              icon: const Icon(Icons.open_in_full_rounded),
              label: Text(NexaLocalizations.of(context).duiOpen),
            ),
          ),
      ],
    );
  }

  /// Older messages were added in front (not a new message).
  bool _prepended(ChatState prev, ChatState now) {
    final a = prev.conversation.messages;
    final b = now.conversation.messages;
    return a.isNotEmpty &&
        b.length > a.length &&
        b.first.id != a.first.id &&
        b.last.id == a.last.id;
  }

  /// A prepend grows the list above the viewport: move by the added height
  /// so the message being read stays where it is.
  void _keepPositionAfterPrepend() {
    if (!_scroll.hasClients) return;
    final oldMax = _scroll.position.maxScrollExtent;
    final oldPixels = _scroll.position.pixels;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      _own(
        () => _scroll.jumpTo(
          oldPixels + (_scroll.position.maxScrollExtent - oldMax),
        ),
      );
    });
  }

  ChatBloc? _bloc;

  void _onScroll() {
    if (!_scroll.hasClients) return;
    final bloc = _bloc;
    if (bloc != null &&
        bloc.state.olderBefore != null &&
        !bloc.state.loadingOlder &&
        _scroll.position.pixels <= _scroll.position.minScrollExtent + 200) {
      bloc.add(const ChatOlderRequested());
    }
    final distance = _scroll.position.maxScrollExtent - _scroll.position.pixels;
    final atBottom = distance <= _nearBottomThreshold;
    if (atBottom) {
      _seenMessages = bloc?.state.conversation.messages.length ?? 0;
    }
    if (atBottom != _atBottom || (atBottom && _unseen)) {
      setState(() {
        _atBottom = atBottom;
        if (atBottom) _unseen = false;
      });
    }
  }

  /// The user's finger is on the list.
  bool _dragging = false;

  /// The first seconds after the chat opens, until the user scrolls: the
  /// list stays on the newest message while history arrives.
  final DateTime _openedAt = DateTime.now();
  bool get _opening =>
      !_userScrolled &&
      DateTime.now().difference(_openedAt) < const Duration(seconds: 4);
  bool _userScrolled = false;
  bool _settling = false;

  /// Runs a scroll this view makes itself (its scroll-start is not the
  /// reader's).
  void _own(void Function() scroll) {
    _settling = true;
    try {
      scroll();
    } finally {
      _settling = false;
    }
  }

  /// Jumps to the end over a few frames (rows are measured lazily, so the
  /// end moves as they lay out).
  void _settleAtEnd([int frames = 4]) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients || _userScrolled) return;
      if (_scroll.position.hasContentDimensions) {
        _own(() => _scroll.jumpTo(_scroll.position.maxScrollExtent));
        _seenMessages = _bloc?.state.conversation.messages.length ?? 0;
        if (_unseen || !_atBottom) {
          setState(() {
            _unseen = false;
            _atBottom = true;
          });
        }
      }
      if (frames > 1) _settleAtEnd(frames - 1);
    });
  }

  /// Content grew (a list card opening, a reply streaming in) while the
  /// reader was at the bottom: the bottom stays in view while it grows,
  /// instead of the new content sliding out below the screen.
  bool _onScrollNote(Notification n) {
    switch (n) {
      case ScrollStartNotification(:final dragDetails) when n.depth == 0:
        if (dragDetails != null) _dragging = true;
        // Any scroll that is not the opening's own jump hands the list to
        // the reader.
        if (!_settling) _userScrolled = true;
      case ScrollEndNotification() when n.depth == 0:
        _dragging = false;
      case ScrollMetricsNotification(:final metrics) when n.depth == 0:
        if (_atBottom &&
            !_dragging &&
            _scroll.hasClients &&
            metrics.extentAfter > 0 &&
            metrics.extentAfter <= 600) {
          _own(() => _scroll.jumpTo(_scroll.position.maxScrollExtent));
        }
      default:
        break;
    }
    return false;
  }

  void _scrollToEnd({bool force = false, int retries = 2}) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_scroll.hasClients) return;
      // The list may have attached this frame (first message after the
      // empty state) without being laid out yet: try again next frame.
      if (!_scroll.position.hasContentDimensions) {
        if (retries > 0) _scrollToEnd(force: force, retries: retries - 1);
        return;
      }
      if (!force && !_atBottom) {
        if (!_unseen) setState(() => _unseen = true);
        return;
      }
      final target = _scroll.position.maxScrollExtent;
      final duration = NexaMotion.of(context, NexaMotion.medium);
      _own(() {
        if (duration == Duration.zero) {
          _scroll.jumpTo(target);
        } else {
          unawaited(
            _scroll.animateTo(
              target,
              duration: duration,
              curve: NexaMotion.emphasizedDecelerate,
            ),
          );
        }
      });
      _seenMessages = _bloc?.state.conversation.messages.length ?? 0;
      if (_unseen) setState(() => _unseen = false);
    });
  }

  Future<void> _promptPermission(
    BuildContext context,
    PendingPermission p,
  ) async {
    if (!_promptedPermissions.add(p.requestId)) return;
    final bloc = context.read<ChatBloc>();
    final proceed = await showNexaPermissionRationale(
      context,
      permission: p.permission,
      reason: p.reason,
    );
    bloc.add(ChatPermissionAnswered(requestId: p.requestId, proceed: proceed));
  }

  /// Derives the next live-region announcement from a state transition.
  void _announce(ChatState prev, ChatState next, NexaLocalizations l10n) {
    String? text;
    if (next.connection != _announcedConnection) {
      _announcedConnection = next.connection;
      text = switch (next.connection) {
        ChatConnection.reconnecting => l10n.reconnecting,
        ChatConnection.connected =>
          prev.connection == ChatConnection.reconnecting
              ? l10n.connected
              : null,
        _ => null,
      };
    }
    for (final m in next.conversation.messages) {
      if (m.role == MessageRole.assistant &&
          m.status == MessageStatus.completed &&
          _announcedCompleted.add(m.id)) {
        text = l10n.semanticsAssistantFinished;
      }
      final cid = m.clientMessageId;
      if (cid != null &&
          m.status == MessageStatus.failed &&
          _announcedFailed.add(cid)) {
        text = l10n.semanticsMessageFailed;
      }
    }
    if (text != null && text != _announcement) {
      setState(() => _announcement = text);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    return BlocConsumer<ChatBloc, ChatState>(
      listener: (context, state) {
        final prev = _lastState ?? state;
        _lastState = state;
        _noteConnection(state.connection);
        _trackSessionEnd(prev, state);
        if (widget.status case final status?) {
          status.value =
              state.conversation.phase == ConversationPhase.ended &&
                  !_renewed(state.conversation)
              ? NexaChatStatus.ended
              : switch (state.connection) {
                  ChatConnection.connected => NexaChatStatus.connected,
                  ChatConnection.reconnecting => NexaChatStatus.reconnecting,
                  ChatConnection.disconnected => NexaChatStatus.offline,
                  ChatConnection.idle ||
                  ChatConnection.connecting => NexaChatStatus.connecting,
                };
        }
        if (_opening &&
            prev.conversation.messages != state.conversation.messages) {
          // Opening: the cached page, then the server's page merged into it,
          // land on the newest message (not where the merge left it).
          _settleAtEnd();
        } else if (_prepended(prev, state)) {
          _keepPositionAfterPrepend();
        } else if (prev.conversation.messages != state.conversation.messages) {
          final last = state.conversation.messages.lastOrNull;
          // A voice message enters from the composer; the list follows
          // only when the user was at the bottom (design).
          final ownNew =
              last != null &&
              last.role == MessageRole.user &&
              last.status == MessageStatus.pending &&
              !last.isVoice &&
              prev.conversation.messages.length <
                  state.conversation.messages.length;
          _scrollToEnd(force: ownNew);
        }
        for (final p in state.conversation.pendingPermissions) {
          _promptPermission(context, p);
        }
        _announce(prev, state, l10n);
        if (prev.conversation.messages != state.conversation.messages) {
          _rememberVoice(state.conversation);
        }
        final history = widget.history;
        if (history != null &&
            prev.conversation.messages != state.conversation.messages) {
          history.recordChat(
            state.conversation,
            conversationId: context.read<ChatBloc>().conversationId,
          );
        }
      },
      builder: (context, state) {
        final bloc = _bloc = context.read<ChatBloc>();
        final conv = state.conversation;
        final timeline = _timeline(conv.messages);
        final keyboard = MediaQuery.viewInsetsOf(context).bottom;
        return StarSphereViewportInsetsBuilder(
          builder: (context, viewport) => LayoutBuilder(
            builder: (context, box) {
              // What the conversation ends above: the keyboard, or the
              // host's floating call control when it is on this screen (a
              // call that this chat shows no pill for). The composer and the
              // surface stay above both.
              final bottomInset = math.max(keyboard, viewport.bottom);
              // The surface sizes its detents (Peek ≈ 40 %, Sheet up to the
              // whole conversation viewport) from this view's height less the
              // keyboard and the composer, so the composer always stays on
              // screen.
              final area =
                  (box.maxHeight.isFinite
                      ? box.maxHeight
                      : MediaQuery.sizeOf(context).height) -
                  bottomInset -
                  96 -
                  (_callLive ? StarSphereCallPill.height + 10 : 0);
              final content = _content(
                context,
                state,
                bloc,
                conv,
                timeline,
                l10n,
                bottomInset,
                area,
                area + 96,
              );
              final voice = widget.voice;
              if (voice == null) return content;
              // While a Sheet / Focus is up the pill floats at the top of the
              // chat, above the scrim (the overlays are sized to leave it that
              // room): mute and end stay one tap away. The conversation keeps
              // its element (scroll, composer) when the pill moves or goes.
              return Stack(
                children: [
                  Positioned.fill(
                    key: const ValueKey('nexa_chat_content'),
                    child: content,
                  ),
                  if (_callLive && _pillFloats)
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      child: _callPill(voice),
                    ),
                ],
              );
            },
          ),
        );
      },
    );
  }

  Widget _content(
    BuildContext context,
    ChatState state,
    ChatBloc bloc,
    ConversationState conv,
    List<Object> timeline,
    NexaLocalizations l10n,
    double bottomInset,
    double area,
    double full,
  ) =>
      // A question of the assistant names it ("Question from <brand>"),
      // inline and in the surfaces' Sheet / Focus; the card's "type in the
      // chat" focuses this composer.
      StarSphereQuestionAsker(
        name: widget.brand?.nameFor(
          Localizations.localeOf(context).languageCode,
        ),
        child: StarSphereQuestionComposerFocus(
          focus: _composerFocus.requestFocus,
          child: _contentBody(
            context,
            state,
            bloc,
            conv,
            timeline,
            l10n,
            bottomInset,
            area,
            full,
          ),
        ),
      );

  Widget _contentBody(
    BuildContext context,
    ChatState state,
    ChatBloc bloc,
    ConversationState conv,
    List<Object> timeline,
    NexaLocalizations l10n,
    double bottomInset,
    double area,
    double full,
  ) {
    final active = _active;
    Widget chat(BuildContext context, Widget? callDocked) {
      if (active == null || widget.inlineInteractions) {
        return _layout(
          context,
          state,
          bloc,
          conv,
          timeline,
          l10n,
          bottomInset,
          docked: callDocked,
        );
      }
      return StarSphereInteractionHost(
        active: active,
        // The call pill stays reachable: no Focus over the whole app while
        // a call is live (Focus and Sheet leave the pill's row free).
        focusOverApp: !_callLive,
        overlayShown: _chatOverlay,
        dockedHeight: area,
        overlayHeight: full,
        bottomInset: bottomInset,
        onOpenUrl: _openExternal,
        documents: _documents,
        openExternal: _openExternal,
        builder: (context, docked) => _layout(
          context,
          state,
          bloc,
          conv,
          timeline,
          l10n,
          bottomInset,
          // Both docked (the chat's list steps aside to its pill when the
          // call's comes, see _onCallActive): together they never push the
          // composer off screen; when space is short they scroll.
          docked: callDocked == null || docked == null
              ? callDocked ?? docked
              : ConstrainedBox(
                  constraints: BoxConstraints(maxHeight: math.max(0, area)),
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [callDocked, docked],
                    ),
                  ),
                ),
        ),
      );
    }

    final call = widget.callInteractions;
    if (call == null) return chat(context, null);
    // The call's interaction in this chat's surface area (composed with
    // the chat's own host, never merged into it): docked above the chat's,
    // its Sheet / Focus over the whole conversation. When the call ends
    // its interactions close and the surface goes; the chips stay.
    return StarSphereInteractionHost(
      active: call,
      fromCall: true,
      focusOverApp: !_callLive,
      overlayShown: _callOverlay,
      dockedHeight: area,
      overlayHeight: full,
      bottomInset: bottomInset,
      onOpenUrl: _openExternal,
      builder: chat,
    );
  }

  Widget _layout(
    BuildContext context,
    ChatState state,
    ChatBloc bloc,
    ConversationState conv,
    List<Object> timeline,
    NexaLocalizations l10n,
    double bottomInset, {
    Widget? docked,
  }) {
    return ColoredBox(
      color: Theme.of(context).colorScheme.surface,
      child: Padding(
        // Keyboard: when the host did not wrap us in a Scaffold the inset
        // is still here; a Scaffold body sees 0 (already consumed).
        padding: EdgeInsets.only(bottom: bottomInset),
        child: Column(
          children: [
            NexaLiveAnnouncer(message: _announcement),
            _Banners(state: state, l10n: l10n),
            // Everything above the composer. The docked surface is bounded
            // by the space that is really there (the composer below has
            // its own height: larger text, a recording), so it scrolls
            // inside instead of pushing anything off the screen.
            Expanded(
              child: LayoutBuilder(
                builder: (context, above) => Column(
                  children: [
                    Expanded(
                      child: Stack(
                        alignment: AlignmentDirectional.bottomCenter,
                        children: [
                          if (conv.messages.isEmpty &&
                              (widget.media?.items.isEmpty ?? true) &&
                              timeline.isEmpty)
                            _EmptyState(
                              l10n: l10n,
                              suggestions: widget.suggestions,
                              onSuggestion: state.canSend
                                  ? (text) => bloc.add(ChatMessageSent(text))
                                  : null,
                            )
                          else
                            NotificationListener<Notification>(
                              onNotification: _onScrollNote,
                              child: ListView.separated(
                                key: const Key('nexa_message_list'),
                                controller: _scroll,
                                keyboardDismissBehavior:
                                    ScrollViewKeyboardDismissBehavior.onDrag,
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  16,
                                  16,
                                  8,
                                ),
                                itemCount: timeline.length,
                                separatorBuilder: (_, i) => SizedBox(
                                  height: _gapBetween(
                                    timeline[i],
                                    timeline[i + 1],
                                  ),
                                ),
                                itemBuilder: (context, i) => _indented(
                                  timeline[i],
                                  switch (timeline[i]) {
                                    _AssistantHead(:final at) =>
                                      _AssistantHeadView(
                                        brand: widget.brand,
                                        at: at,
                                      ),
                                    _UserMeta(:final message) => _UserMetaView(
                                      message: message,
                                      queued:
                                          message.clientMessageId != null &&
                                          state.queued.contains(
                                            message.clientMessageId,
                                          ),
                                    ),
                                    _PhotoGroup(:final items) => NexaPhotoGroup(
                                      items: items,
                                      assetBytes: widget.toolCalls?.assetBytes,
                                    ),
                                    final ChatMessage m
                                        when m.isVoice &&
                                            m.role == MessageRole.user =>
                                      _voiceRow(context, bloc, state, m),
                                    final ChatMessage m => _MessageRow(
                                      message: m,
                                      state: state,
                                      onRetry: (id) =>
                                          bloc.add(ChatMessageRetried(id)),
                                      onToolAction: (a) =>
                                          bloc.add(ChatToolActionSubmitted(a)),
                                      onDelete: (id) =>
                                          bloc.add(ChatMessageDiscarded(id)),
                                      onEdit: (text) {
                                        _composerText
                                          ..text = text
                                          ..selection = TextSelection.collapsed(
                                            offset: text.length,
                                          );
                                        _composerFocus.requestFocus();
                                      },
                                    ),
                                    final NexaConversationItem it => _mediaRow(
                                      context,
                                      it,
                                    ),
                                    final _ToolTurn t => _toolTurn(context, t),
                                    _MessageQuestions(:final messageId) =>
                                      ListenableBuilder(
                                        key: Key('nexa_questions_$messageId'),
                                        listenable: widget.interactions!,
                                        builder: (context, _) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: _references([
                                            for (final e
                                                in widget
                                                    .interactions!
                                                    .interactions)
                                              if (e.view.messageId == messageId)
                                                e,
                                          ], afterMessage: true),
                                        ),
                                      ),
                                    _LooseInteractions(:final cards) =>
                                      ListenableBuilder(
                                        key: const Key(
                                          'nexa_loose_interactions',
                                        ),
                                        listenable: widget.interactions!,
                                        builder: (context, _) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: _references([
                                            for (final e
                                                in widget
                                                    .interactions!
                                                    .interactions)
                                              if (!e.stored &&
                                                  !cards.contains(
                                                    e.view.toolCallId,
                                                  ))
                                                e,
                                          ]),
                                        ),
                                      ),
                                    _StoredInteraction(:final id, call: true) =>
                                      ListenableBuilder(
                                        key: Key('nexa_call_interaction_$id'),
                                        listenable: widget
                                            .callInteractions!
                                            .interactions,
                                        builder: (context, _) => Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.stretch,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (widget
                                                    .callInteractions!
                                                    .interactions
                                                    .interaction(id)
                                                case final e?)
                                              ..._callReferences([e]),
                                          ],
                                        ),
                                      ),
                                    final _SessionEnd e =>
                                      StarSphereSessionEndDivider(
                                        key: Key(
                                          'nexa_session_end_${e.anchor.microsecondsSinceEpoch}',
                                        ),
                                        endedAt: e.at,
                                      ),
                                    _StoredInteraction(:final id) => Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.stretch,
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        if (widget.interactions!.interaction(id)
                                            case final e?)
                                          ..._references([e]),
                                      ],
                                    ),
                                    final _DayChip d => _DayChipView(at: d.at),
                                    _ => const SizedBox.shrink(),
                                  },
                                ),
                              ),
                            ),
                          if (state.loadingOlder)
                            const Align(
                              alignment: AlignmentDirectional.topCenter,
                              child: LinearProgressIndicator(
                                key: Key('nexa_older_loading'),
                                minHeight: 2,
                              ),
                            ),
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: NexaJumpToLatestButton(
                              visible: !_atBottom && _unseen,
                              count: _newSinceSeen,
                              onPressed: () => _scrollToEnd(force: true),
                            ),
                          ),
                        ],
                      ),
                    ),
                    // Design "Compact call over chat": the call pill sits just above
                    // the surface (or the composer); it moves to the top while an
                    // overlay is up.
                    if (_callLive && !_pillFloats && widget.voice != null)
                      _callPill(widget.voice!),
                    if (conv.phase != ConversationPhase.ended) ...[
                      if (widget.media case final media?)
                        ValueListenableBuilder(
                          valueListenable: media.reference,
                          builder: (context, ref, _) => ref == null
                              ? const SizedBox.shrink()
                              : NexaReferenceChip(
                                  attachment: ref,
                                  onClear: () => media.reference.value = null,
                                ),
                        ),
                      if (docked != null)
                        ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: math.max(
                              0,
                              above.maxHeight -
                                  (_callLive &&
                                          !_pillFloats &&
                                          widget.voice != null
                                      ? StarSphereCallPill.outerHeight
                                      : 0),
                            ),
                          ),
                          child: docked,
                        ),
                    ],
                  ],
                ),
              ),
            ),
            if (conv.phase == ConversationPhase.ended)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  switch (conv.endReason) {
                    SessionEndReason.quotaExceeded => l10n.sessionEndedQuota,
                    SessionEndReason.expired => l10n.sessionExpired,
                    _ => l10n.sessionEnded,
                  },
                  key: const Key('nexa_session_ended'),
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
              )
            else ...[
              if (_draft case final draft?)
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: _composerText,
                  builder: (context, value, _) => StarSphereAttachmentStrip(
                    draft: draft,
                    needsText: value.text.trim().isEmpty,
                    onRetry: () => _retryFiles(bloc),
                  ),
                ),
              if (widget.interactions case final ix?)
                StarSphereQuestionComposerBar(
                  controller: ix,
                  onReveal: _revealQuestion,
                ),
              NexaComposer(
                controller: _composerText,
                focusNode: _composerFocus,
                // Offline the composer stays usable: messages wait and go
                // out in order when the connection returns.
                enabled:
                    state.canSend || state.canQueue || state.queued.isNotEmpty,
                isGenerating: state.generating != null,
                onSend: (text) => _send(bloc, text),
                onStop: () => bloc.add(const ChatGenerationCancelled()),
                onVoice: widget.onVoice,
                // The call holds the microphone.
                micBusy: _callLive,
                voiceMessage: _composerVoice(bloc),
                onAttach: widget.actions == null
                    ? null
                    : () => showNexaAttachSheet(
                        context,
                        widget.actions!,
                        draft: _draft,
                      ),
              ),
            ],
            if (widget.showEndAction && conv.phase != ConversationPhase.ended)
              TextButton(
                key: const Key('nexa_end_session'),
                onPressed: () {
                  bloc.add(const ChatEnded());
                  widget.onEnded?.call();
                },
                child: Text(l10n.endSession),
              ),
          ],
        ),
      ),
    );
  }

  ChatState? _lastState;

  /// A user's voice message (`VoiceMessageBubble`), with the same retry
  /// gate as a typed message.
  Widget _voiceRow(
    BuildContext context,
    ChatBloc bloc,
    ChatState state,
    ChatMessage m,
  ) {
    final v = m.voice!;
    final local = v.localId;
    final transcriptRetry =
        v.status == VoiceTranscriptStatus.failed &&
        v.transcriptRetryable &&
        v.assetId != null;
    final canRetry =
        local != null &&
        !state.hasPendingUserMessage &&
        state.connection == ChatConnection.connected &&
        ((m.status == MessageStatus.failed && m.retryable) || transcriptRetry);
    return ValueListenableBuilder<bool>(
      key: ValueKey('nexa_voice_row_${local ?? m.id.value}'),
      valueListenable: StarSphereLiveCallGate.active,
      builder: (context, inCall, _) => NexaVoiceMessageBubble(
        message: m,
        playback: _voicePlayback,
        style: widget.voiceMessages?.style,
        animateIn: m.id.value.startsWith('local:'),
        // A second player would take the call's audio focus.
        playDisabledReason: inCall
            ? NexaLocalizations.of(context).audioBusyInCall
            : null,
        onRetry: canRetry
            ? () => bloc.add(ChatVoiceMessageRetried(local))
            : null,
        onCancelUpload: local == null
            ? null
            : () => _cancelVoiceUpload(bloc, m),
        onDelete: local == null ? null : () => _deleteUnsentVoice(bloc, m),
      ),
    );
  }
}

/// Timeline entry: the tool calls of one assistant turn (adjacent in the
/// timeline), with the user message a retry would send again.
final class _ToolTurn {
  const _ToolTurn(this.ids, {this.userText});
  final List<String> ids;
  final String? userText;

  _ToolTurn add(String id) => _ToolTurn([...ids, id], userText: userText);
  _ToolTurn withoutRetry() => _ToolTurn(ids);
}

/// Timeline entry: the questions a message asks, right after its text.
final class _MessageQuestions {
  const _MessageQuestions(this.messageId);
  final String messageId;
}

/// Timeline entry: the interactions whose tool call has no card here, in
/// presentation order, after everything else.
final class _LooseInteractions {
  const _LooseInteractions(this.cards);
  final Set<String> cards;
}

/// Timeline entry: a stored snapshot of an earlier session whose tool call
/// is not on a loaded page, at the time it was first shown.
final class _StoredInteraction {
  const _StoredInteraction(this.id, this.at, {this.call = false});
  final String id;
  final DateTime at;

  /// One of the call's interactions (`NexaChatView.callInteractions`).
  final bool call;
}

/// Timeline entry: a session of this conversation ended here.
final class _DayChip {
  const _DayChip(this.at);
  final DateTime at;
}

enum _Side { user, assistant, none }

/// Timeline entry: the head of an assistant turn (mark, name, time).
final class _AssistantHead {
  const _AssistantHead(this.at);
  final DateTime? at;
}

/// Timeline entry: photos the user sent together (one grid).
final class _PhotoGroup {
  const _PhotoGroup(this.items);
  final List<NexaConversationItem> items;
}

/// Timeline entry: the time and delivery line under the user's last bubble
/// of a turn.
final class _UserMeta {
  const _UserMeta(this.message);
  final ChatMessage message;
}

String _clock(BuildContext context, DateTime at) =>
    MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(at.toLocal()),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );

/// Design "AMEER's turn is one block": a small mark, the name and the
/// time; the turn's tool line, text and cards follow on one indent.
class _AssistantHeadView extends StatelessWidget {
  const _AssistantHeadView({required this.brand, required this.at});

  final NexaBrand? brand;
  final DateTime? at;

  static const double mark = 24;
  static const double indent = mark + 8;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final lang = Localizations.localeOf(context).languageCode;
    final b = brand;
    final name = b?.nameFor(lang) ?? l10n.voiceTranscriptAssistant;
    final time = at;
    return Semantics(
      key: const Key('nexa_assistant_head'),
      header: true,
      child: Row(
        children: [
          if (b != null)
            NexaBrandMark(brand: b, size: mark)
          else
            Container(
              width: mark,
              height: mark,
              decoration: BoxDecoration(
                color: skin.accentSoft,
                shape: BoxShape.circle,
              ),
              child: Icon(
                Icons.auto_awesome_rounded,
                size: 14,
                color: skin.accentInk,
              ),
            ),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: skin.ink,
              ),
            ),
          ),
          if (time != null) ...[
            const SizedBox(width: 6),
            Text(
              _clock(context, time),
              style: TextStyle(fontSize: 12, color: skin.muted),
            ),
          ],
        ],
      ),
    );
  }
}

/// Design "Your turn": one time and delivery mark under the last bubble
/// (sending: clock; sent: check). A failed message says so in its own row.
class _UserMetaView extends StatelessWidget {
  const _UserMetaView({required this.message, this.queued = false});

  final ChatMessage message;
  final bool queued;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final m = message;
    if (m.status == MessageStatus.failed) return const SizedBox.shrink();
    final pending = m.status == MessageStatus.pending;
    final state = queued
        ? l10n.turnQueued
        : pending
        ? l10n.turnSending
        : l10n.turnSent;
    final time = _clock(context, m.createdAt);
    return Align(
      alignment: AlignmentDirectional.centerEnd,
      child: Semantics(
        key: Key('nexa_user_meta_${m.id.value}'),
        label: '$time, $state',
        child: ExcludeSemantics(
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                queued ? state : time,
                style: TextStyle(fontSize: 11.5, color: skin.muted),
              ),
              const SizedBox(width: 4),
              Icon(
                pending ? Icons.schedule_rounded : Icons.done_rounded,
                size: 14,
                color: pending ? skin.muted : skin.accent,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// "Today · 11:40", "Yesterday 9:02", or a date: a small pill, centred.
class _DayChipView extends StatelessWidget {
  const _DayChipView({required this.at});
  final DateTime at;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final l10n = NexaLocalizations.of(context);
    final ml = MaterialLocalizations.of(context);
    final local = at.toLocal();
    final time = ml.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final now = clock.now().toLocal();
    final days = DateTime(
      now.year,
      now.month,
      now.day,
    ).difference(DateTime(local.year, local.month, local.day)).inDays;
    final text = days == 0
        ? l10n.chatTodayAt(time)
        : days == 1
        ? l10n.ixYesterdayAt(time)
        : '${ml.formatMediumDate(local)} · $time';
    return Padding(
      key: Key('nexa_day_${local.year}_${local.month}_${local.day}'),
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Center(
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: skin.chip,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            starSphereDigits(context, text),
            style: TextStyle(fontSize: 11.5, color: skin.muted),
          ),
        ),
      ),
    );
  }
}

final class _SessionEnd {
  const _SessionEnd(this.anchor, this.at);

  /// Sort position (never above the items present when it ended).
  final DateTime anchor;

  /// When the view saw it end; null when unknown (opened already ended).
  final DateTime? at;
}

/// "Session ended · 9:10 PM" across the history where a session ended
/// (design "Session recovery & end"); chips above keep their state. A quiet
/// rule, not a card; announced as one line.
class StarSphereSessionEndDivider extends StatelessWidget {
  const StarSphereSessionEndDivider({this.endedAt, super.key});

  /// When it ended (local time shown; "Yesterday …" or a date when not
  /// today). Null: no time.
  final DateTime? endedAt;

  @override
  Widget build(BuildContext context) {
    final l10n = NexaLocalizations.of(context);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final at = endedAt;
    final text = at == null
        ? l10n.ixRefSessionEnded
        : l10n.ixSessionEndedAt(starSphereDigits(context, _when(context, at)));
    final rule = Expanded(
      child: Divider(
        height: 1,
        thickness: 1,
        color: scheme.outlineVariant.withValues(alpha: 0.6),
      ),
    );
    return Semantics(
      container: true,
      label: text,
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            rule,
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10),
              child: Text(
                text,
                key: const Key('nexa_session_end_text'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            rule,
          ],
        ),
      ),
    );
  }

  static String _when(BuildContext context, DateTime at) {
    final ml = MaterialLocalizations.of(context);
    final local = at.toLocal();
    final time = ml.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    final now = clock.now().toLocal();
    final today = DateTime(now.year, now.month, now.day);
    final day = DateTime(local.year, local.month, local.day);
    final days = today.difference(day).inDays;
    if (days == 0) return time;
    if (days == 1) return NexaLocalizations.of(context).ixYesterdayAt(time);
    return '${ml.formatShortDate(local)} $time';
  }
}

class _Banners extends StatelessWidget {
  const _Banners({required this.state, required this.l10n});
  final ChatState state;
  final NexaLocalizations l10n;

  @override
  Widget build(BuildContext context) {
    final error = state.error;
    final quota = state.conversation.quota;
    final ended = state.conversation.phase == ConversationPhase.ended;
    final canRetry = state.connection == ChatConnection.disconnected && !ended;
    return Column(
      children: [
        if (state.connection == ChatConnection.connecting)
          NexaStatusBanner(
            key: const Key('nexa_connecting_banner'),
            message: l10n.connecting,
          ),
        if (state.connection == ChatConnection.reconnecting)
          NexaStatusBanner(
            key: const Key('nexa_reconnecting_banner'),
            tone: NexaBannerTone.warning,
            message: l10n.reconnecting,
          ),
        if (error != null)
          NexaStatusBanner(
            key: const Key('nexa_error_banner'),
            tone: NexaBannerTone.error,
            message: switch (error) {
              NetworkException() => l10n.offline,
              QuotaExceededException() => l10n.sessionEndedQuota,
              AuthenticationException() => l10n.authError,
              SessionExpiredException() => l10n.sessionExpired,
              RateLimitedException() => l10n.rateLimited,
              // The event stream was lost (not a failed request): say so;
              // it is tried again by itself, Retry does it now.
              TransportException(retryable: true) => l10n.connectionLost,
              _ => l10n.sessionError,
            },
            actionLabel: canRetry ? l10n.retry : null,
            onAction: canRetry
                ? () => context.read<ChatBloc>().add(const ChatStarted())
                : null,
          ),
        // The first page of a resumed conversation did not load: without
        // this the chat opens empty with no way to ask again.
        if (!state.loadingOlder &&
            context.read<ChatBloc>().canRetryFirstHistoryPage)
          NexaStatusBanner(
            key: const Key('nexa_history_failed_banner'),
            tone: NexaBannerTone.warning,
            message: l10n.historyLoadFailed,
            actionLabel: l10n.retry,
            onAction: () =>
                context.read<ChatBloc>().add(const ChatOlderRequested()),
          ),
        if (quota != null &&
            !state.conversation.quotaExceeded &&
            (quota.remaining ?? 99) <= 5)
          NexaStatusBanner(
            tone: NexaBannerTone.warning,
            message: l10n.quotaWarning(quota.remaining ?? 0),
          ),
      ],
    );
  }
}

/// Design (NEXA Assistant Phone, empty conversation): a greeting anchored
/// to the bottom, near the composer, with optional suggested prompts.
class _EmptyState extends StatelessWidget {
  const _EmptyState({
    required this.l10n,
    required this.suggestions,
    this.onSuggestion,
  });
  final NexaLocalizations l10n;
  final List<String> suggestions;
  final ValueChanged<String>? onSuggestion;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        key: const Key('nexa_chat_empty'),
        padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0, constraints.maxHeight - 28),
          ),
          child: IntrinsicHeight(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(height: math.max(24, constraints.maxHeight * 0.22)),
                Text(
                  l10n.chatEmptyTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  l10n.chatEmptyBody,
                  style: TextStyle(
                    fontSize: 14.5,
                    height: 1.5,
                    color: StarSphereSkin.of(context).muted,
                  ),
                ),
                const Spacer(),
                const SizedBox(height: 24),
                if (suggestions.isNotEmpty)
                  for (final (i, s) in suggestions.indexed) ...[
                    if (i > 0) const SizedBox(height: 10),
                    _Suggestion(
                      key: Key('nexa_suggestion_$i'),
                      text: s,
                      onTap: onSuggestion == null
                          ? null
                          : () => onSuggestion!(s),
                    ),
                  ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _Suggestion extends StatelessWidget {
  const _Suggestion({required this.text, this.onTap, super.key});
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final skin = StarSphereSkin.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    return StarSphereSkinSurface(
      radius: BorderRadius.circular(18),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 50),
            child: Padding(
              padding: const EdgeInsetsDirectional.fromSTEB(18, 10, 12, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w500,
                        color: skin.ink,
                      ),
                    ),
                  ),
                  Icon(
                    rtl
                        ? Icons.chevron_left_rounded
                        : Icons.chevron_right_rounded,
                    color: skin.accentInk,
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

/// "Spoken": the turn came from a live call (small microphone mark).
class _SpokenMark extends StatelessWidget {
  const _SpokenMark();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = theme.colorScheme.onSurfaceVariant;
    return Padding(
      key: const Key('nexa_message_spoken'),
      padding: const EdgeInsetsDirectional.only(top: 2, start: 4, end: 4),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.mic_none_rounded, size: 12, color: color),
          const SizedBox(width: 3),
          Text(
            NexaLocalizations.of(context).messageSpoken,
            style: theme.textTheme.labelSmall?.copyWith(color: color),
          ),
        ],
      ),
    );
  }
}

class _MessageRow extends StatelessWidget {
  const _MessageRow({
    required this.message,
    required this.state,
    required this.onRetry,
    required this.onToolAction,
    this.onDelete,
    this.onEdit,
  });

  final ChatMessage message;
  final ChatState state;
  final ValueChanged<ClientMessageId> onRetry;
  final ValueChanged<ClientMessageId>? onDelete;

  /// "Edit and resend": the text goes back into the composer.
  final ValueChanged<String>? onEdit;

  /// Long-press (design "the message lifts, actions beside it"): copy,
  /// edit and resend (the user's), delete for me (one not sent).
  Future<void> _menu(BuildContext context) async {
    final l10n = NexaLocalizations.of(context);
    final m = message;
    final id = m.clientMessageId;
    final mine = m.role == MessageRole.user;
    final deletable =
        mine &&
        id != null &&
        onDelete != null &&
        (m.status == MessageStatus.failed || state.queued.contains(id));
    await HapticFeedback.selectionClick();
    if (!context.mounted) return;
    final choice = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          key: const Key('nexa_message_menu'),
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('nexa_message_menu_copy'),
              leading: const Icon(Icons.copy_rounded),
              title: Text(l10n.messageCopy),
              onTap: () => Navigator.pop(sheet, 'copy'),
            ),
            if (mine && onEdit != null)
              ListTile(
                key: const Key('nexa_message_menu_edit'),
                leading: const Icon(Icons.edit_outlined),
                title: Text(l10n.messageEditResend),
                onTap: () => Navigator.pop(sheet, 'edit'),
              ),
            if (deletable)
              ListTile(
                key: const Key('nexa_message_menu_delete'),
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: StarSphereSkin.of(sheet).error,
                ),
                title: Text(
                  l10n.messageDeleteForMe,
                  style: TextStyle(color: StarSphereSkin.of(sheet).error),
                ),
                onTap: () => Navigator.pop(sheet, 'delete'),
              ),
          ],
        ),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'copy':
        await Clipboard.setData(ClipboardData(text: m.text));
        if (context.mounted) {
          ScaffoldMessenger.maybeOf(
            context,
          )?.showSnackBar(SnackBar(content: Text(l10n.messageCopied)));
        }
      case 'edit':
        onEdit?.call(m.text);
      case 'delete':
        onDelete?.call(id!);
    }
  }

  final NexaToolActionCallback onToolAction;

  @override
  Widget build(BuildContext context) {
    final tools = [
      for (final id in message.toolCallIds) ?state.conversation.toolCalls[id],
    ];
    final showBubble =
        message.role == MessageRole.user ||
        message.text.isNotEmpty ||
        // A reply that failed before any text (e.g. after its tools ran)
        // still shows its error row; otherwise the failure is silent.
        message.status == MessageStatus.failed ||
        (message.isInProgress && tools.isEmpty);
    final canRetry =
        message.clientMessageId != null &&
        message.retryable &&
        !state.hasPendingUserMessage;
    return Column(
      crossAxisAlignment: message.role == MessageRole.user
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (showBubble)
          GestureDetector(
            key: Key('nexa_message_press_${message.id.value}'),
            behavior: HitTestBehavior.translucent,
            onLongPress: message.text.isEmpty ? null : () => _menu(context),
            child: Opacity(
              // Written offline: it waits, dimmed, and goes out by itself.
              opacity:
                  message.clientMessageId != null &&
                      state.queued.contains(message.clientMessageId)
                  ? 0.6
                  : 1,
              child: NexaMessageBubble(
                message: message,
                onRetry: canRetry
                    ? () => onRetry(message.clientMessageId!)
                    : null,
                onDelete:
                    message.role == MessageRole.user &&
                        message.status == MessageStatus.failed &&
                        message.clientMessageId != null &&
                        onDelete != null
                    ? () => onDelete!(message.clientMessageId!)
                    : null,
              ),
            ),
          ),
        if (showBubble && message.origin == MessageOrigin.voice)
          const _SpokenMark(),
        for (final t in tools) ...[
          const SizedBox(height: 8),
          if (t.result case final r?)
            NexaToolResultCard(
              toolCallId: t.request.id,
              result: r,
              resolved: state.resolvedToolCalls.contains(t.request.id),
              onAction: onToolAction,
            )
          else if (t.pendingConfirmation case final c?)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: NexaConfirmationCard(
                  confirmation: c,
                  enabled: !state.resolvedToolCalls.contains(t.request.id),
                  onConfirm: () => onToolAction(
                    ToolAction.confirmed(
                      toolCallId: t.request.id,
                      confirmationId: c.id,
                    ),
                  ),
                  onDecline: () => onToolAction(
                    ToolAction.declined(
                      toolCallId: t.request.id,
                      confirmationId: c.id,
                    ),
                  ),
                ),
              ),
            )
          else
            NexaToolCallTile(toolCall: t),
        ],
      ],
    );
  }
}
