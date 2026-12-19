/// Star Sphere embeddable assistant SDK (chat, live voice, device tools,
/// dynamic interactions). Formerly the "NEXA Flutter SDK": the `Nexa*`
/// names still exported are kept for existing hosts (`MIGRATION.md`).
///
/// Public surface:
/// * [StarSphere] / [StarSphereClient] - initialise, sessions, open or embed chat, dispose.
/// * Configuration and auth contracts from `star_sphere_core` (re-exported).
/// * [NexaOverrides] - test/demo injection points.
/// * [NexaPermissionHandler] - host-side permission bridge.
/// * [NexaThemeOverrides] - approved branding knobs.
/// * [NexaVoiceController] / [NexaVoiceState] / [NexaVoiceOptions] - live voice.
library;

export 'package:star_sphere_core/star_sphere_core.dart';
export 'package:star_sphere_device/star_sphere_device.dart';
export 'package:star_sphere_realtime/star_sphere_realtime.dart'
    show
        MethodChannelCallAudioPlatform,
        NexaAudioProcessingDecision,
        NexaAudioProcessingMode,
        NexaAudioProcessingPolicy,
        NexaAudioRoute,
        NexaCallAudio,
        NexaCallAudioPlatform,
        NexaCallHold,
        NexaCallAudioState;
export 'package:star_sphere_ui/star_sphere_ui.dart'
    show
        NexaColors,
        NexaLocale,
        // Built-in text and its host override (NexaLocale.delegatesWith).
        NexaLocalizations,
        NexaLocalizationsAr,
        NexaLocalizationsEn,
        NexaStringsOverride,
        NexaMotion,
        NexaTheme,
        NexaThemeOverrides,
        NexaVoiceHold,
        NexaVoiceOutput,
        // Voice messages (chat.voice_messages).
        NexaComposer,
        NexaComposerVoice,
        NexaVoiceMessageBubble,
        NexaVoiceMessageStyle,
        NexaVoiceNotice,
        NexaVoicePlayback,
        NexaVoicePlaybackState,
        NexaVoiceRecorderController,
        NexaVoiceRecorderPhase,
        NexaVoiceRecorderPort,
        NexaVoiceSource,
        nexaVoiceSpeeds,
        // AMEER design styles (Glass, Pastel).
        StarSphereDesignStyle,
        StarSphereSkin,
        StarSphereSkinBackdrop,
        StarSphereSkinPageTransitions,
        StarSphereSkinSurface,
        starSpherePrimaryStyle,
        StarSphereSectionLabel,
        StarSphereRowGroup,
        StarSphereRow,
        StarSphereSegmented,
        StarSphereTone,
        StarSphereNotice,
        StarSphereEmptyState,
        StarSphereSkeletonRows,
        AgentBuddy,
        AgentBuddyState,
        AgentBuddyColors,
        AgentBuddyDock,
        AgentBuddyMood;

export 'src/compat/labeeb_names.dart';
export 'src/compat/legacy_names.dart';
export 'src/data/labeeb/labeeb_sdk_client.dart';
export 'src/data/network/error_mapper.dart'
    show gatewayErrorCode, gatewayStatus;
export 'src/features/assistant/nexa_assistant_options.dart';
export 'src/features/assistant/nexa_assistant_view.dart' show NexaAssistantView;
export 'src/features/chat/attachments/star_sphere_attachment_draft.dart';
export 'src/features/chat/attachments/star_sphere_attachment_strip.dart'
    show StarSphereAttachmentStrip;
export 'src/features/chat/bloc/chat_state.dart' show ChatConnection, ChatState;
export 'src/features/chat/star_sphere_chat.dart';
export 'src/features/chat/star_sphere_chat_cache.dart';
export 'src/features/conversation/conversation_coordinator.dart';
export 'src/features/conversation/star_sphere_conversation_guard.dart';
export 'src/features/dynamic_ui/nexa_host_capabilities.dart';
export 'src/features/dynamic_ui/nexa_surface_controller.dart';
export 'src/features/dynamic_ui/nexa_surface_presentation.dart';
export 'src/features/dynamic_ui/nexa_surface_view.dart';
export 'src/features/dynamic_ui/nexa_ui_view.dart';
export 'src/features/history/labeeb_conversations_api.dart';
export 'src/features/history/nexa_conversation_list_page.dart';
export 'src/features/history/nexa_history.dart';
export 'src/features/history/nexa_history_view.dart';
export 'src/features/interactions/presentation/star_sphere_cards_view.dart';
export 'src/features/interactions/presentation/star_sphere_detail_body.dart';
export 'src/features/interactions/presentation/star_sphere_entity_card.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_card.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_form.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_host.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_list.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_style.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_surface.dart';
export 'src/features/interactions/presentation/star_sphere_interaction_text.dart'
    show
        StarSphereBidiText,
        StarSphereInteractionImage,
        StarSphereMoneyText,
        starSphereFirstStrongDirection,
        starSphereMoneyLabel;
export 'src/features/interactions/presentation/star_sphere_local_filter.dart';
export 'src/features/interactions/presentation/star_sphere_proposal_body.dart';
export 'src/features/interactions/presentation/star_sphere_question_card.dart';
export 'src/features/interactions/presentation/star_sphere_receipt_body.dart';
export 'src/features/interactions/presentation/star_sphere_typed_value.dart';
export 'src/features/interactions/presentation/star_sphere_ui_document_surface.dart';
export 'src/features/interactions/star_sphere_active_interaction.dart';
export 'src/features/interactions/star_sphere_active_ui_document.dart';
export 'src/features/interactions/star_sphere_call_interactions.dart';
export 'src/features/interactions/star_sphere_interaction_api.dart';
export 'src/features/interactions/star_sphere_interaction_controller.dart';
export 'src/features/interactions/star_sphere_interaction_snapshots.dart';
export 'src/features/interactions/star_sphere_question_fixtures.dart';
export 'src/features/interactions/star_sphere_receipt_entities.dart';
export 'src/features/media/nexa_conversation_media.dart';
export 'src/features/media/nexa_device_actions.dart';
export 'src/features/media/nexa_media_widgets.dart'
    hide
        NexaUserPhoto,
        NexaFileCard,
        NexaFileCardState,
        NexaPhotoSource,
        nexaUserBubbleDecoration,
        nexaOnUserBubble,
        nexaPhotoWidth;
export 'src/features/tools/labeeb_audio_player.dart';
export 'src/features/tools/labeeb_device_tools.dart';
export 'src/features/tools/labeeb_pending_store.dart';
export 'src/features/tools/labeeb_record_sample.dart';
export 'src/features/tools/labeeb_tool_call_card.dart';
export 'src/features/tools/labeeb_tool_calls.dart';
export 'src/features/tools/labeeb_voice_companion.dart';
export 'src/features/tools/star_sphere_location_flow.dart';
export 'src/features/voice/nexa_voice_controller.dart';
export 'src/features/voice/nexa_voice_effective_config.dart';
export 'src/features/voice/nexa_voice_idle_timeout.dart';
export 'src/features/voice/nexa_voice_state.dart';
export 'src/features/voice/presentation/nexa_compact_voice_panel.dart';
export 'src/features/voice/presentation/nexa_voice_identity_note.dart';
export 'src/features/voice/presentation/nexa_voice_orb.dart';
export 'src/features/voice/presentation/star_sphere_call_overlay.dart';
export 'src/features/voice/presentation/star_sphere_call_pill.dart';
export 'src/features/voice/presentation/star_sphere_call_surface.dart';
export 'src/features/voice/star_sphere_call_attention.dart';
export 'src/features/voice/star_sphere_call_surfaces.dart';
export 'src/features/voice/star_sphere_voice_session_store.dart';
export 'src/features/voice_messages/star_sphere_voice_message_api.dart';
export 'src/features/voice_messages/star_sphere_voice_message_options.dart';
export 'src/features/voice_messages/star_sphere_voice_playback.dart';
export 'src/features/voice_messages/star_sphere_voice_recorder_port.dart';
export 'src/identity/nexa_installation.dart';
export 'src/nexa.dart';
export 'src/nexa_overrides.dart';
export 'src/nexa_ui_settings.dart';
export 'src/permissions/nexa_permission_handler.dart';
export 'src/session/session_store.dart';
export 'src/version.dart';
