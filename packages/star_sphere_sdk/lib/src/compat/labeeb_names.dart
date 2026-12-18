// Deprecated `Labeeb*` names of the public API. The
// SDK is client-neutral: the types carry Star Sphere names now. These
// aliases keep existing host code compiling; see MIGRATION.md. Removal: not
// before 1.0. Wire identifiers (`labeeb.sdk/1`, tool names, storage keys)
// did not change.
// ignore_for_file: public_member_api_docs
import 'package:star_sphere_sdk/src/data/labeeb/labeeb_sdk_client.dart';
import 'package:star_sphere_sdk/src/features/history/labeeb_conversations_api.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_audio_player.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_device_tools.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_pending_store.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_record_sample.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_call_card.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_tool_calls.dart';
import 'package:star_sphere_sdk/src/features/tools/labeeb_voice_companion.dart';

@Deprecated('Use StarSphereAssetView (client-neutral name)')
typedef LabeebAssetView = StarSphereAssetView;

@Deprecated('Use StarSphereAssistantProfile (client-neutral name)')
typedef LabeebAssistantProfile = StarSphereAssistantProfile;

@Deprecated('Use StarSphereAudioAssetTile (client-neutral name)')
typedef LabeebAudioAssetTile = StarSphereAudioAssetTile;

@Deprecated('Use StarSphereCameraTool (client-neutral name)')
typedef LabeebCameraTool = StarSphereCameraTool;

@Deprecated('Use StarSphereConversation (client-neutral name)')
typedef LabeebConversation = StarSphereConversation;

@Deprecated('Use StarSphereConversationPage (client-neutral name)')
typedef LabeebConversationPage = StarSphereConversationPage;

@Deprecated('Use StarSphereConversationsApi (client-neutral name)')
typedef LabeebConversationsApi = StarSphereConversationsApi;

@Deprecated('Use StarSphereDeviceReasons (client-neutral name)')
typedef LabeebDeviceReasons = StarSphereDeviceReasons;

@Deprecated('Use StarSphereDeviceTool (client-neutral name)')
typedef LabeebDeviceTool = StarSphereDeviceTool;

@Deprecated('Use StarSphereDirectionsTool (client-neutral name)')
typedef LabeebDirectionsTool = StarSphereDirectionsTool;

@Deprecated('Use StarSphereFilePickTool (client-neutral name)')
typedef LabeebFilePickTool = StarSphereFilePickTool;

@Deprecated('Use StarSphereLocalPhase (client-neutral name)')
typedef LabeebLocalPhase = StarSphereLocalPhase;

@Deprecated('Use StarSphereLocationTool (client-neutral name)')
typedef LabeebLocationTool = StarSphereLocationTool;

@Deprecated('Use StarSphereMessage (client-neutral name)')
typedef LabeebMessage = StarSphereMessage;

@Deprecated('Use StarSphereMessagePage (client-neutral name)')
typedef LabeebMessagePage = StarSphereMessagePage;

@Deprecated('Use StarSphereNetworkTool (client-neutral name)')
typedef LabeebNetworkTool = StarSphereNetworkTool;

@Deprecated('Use StarSphereOpenUrlTool (client-neutral name)')
typedef LabeebOpenUrlTool = StarSphereOpenUrlTool;

@Deprecated('Use StarSpherePendingCall (client-neutral name)')
typedef LabeebPendingCall = StarSpherePendingCall;

@Deprecated('Use StarSpherePendingState (client-neutral name)')
typedef LabeebPendingState = StarSpherePendingState;

@Deprecated('Use StarSpherePendingStore (client-neutral name)')
typedef LabeebPendingStore = StarSpherePendingStore;

@Deprecated('Use StarSpherePhotoPickTool (client-neutral name)')
typedef LabeebPhotoPickTool = StarSpherePhotoPickTool;

@Deprecated('Use StarSphereRecordSampleSheet (client-neutral name)')
typedef LabeebRecordSampleSheet = StarSphereRecordSampleSheet;

@Deprecated('Use StarSphereRecordSampleTool (client-neutral name)')
typedef LabeebRecordSampleTool = StarSphereRecordSampleTool;

@Deprecated('Use StarSphereRecoverableTool (client-neutral name)')
typedef LabeebRecoverableTool = StarSphereRecoverableTool;

@Deprecated('Use StarSphereRecovery (client-neutral name)')
typedef LabeebRecovery = StarSphereRecovery;

@Deprecated('Use StarSphereResultList (client-neutral name)')
typedef LabeebResultList = StarSphereResultList;

@Deprecated('Use StarSphereSampleCancelled (client-neutral name)')
typedef LabeebSampleCancelled = StarSphereSampleCancelled;

@Deprecated('Use StarSphereSampleDenied (client-neutral name)')
typedef LabeebSampleDenied = StarSphereSampleDenied;

@Deprecated('Use StarSphereSampleFailed (client-neutral name)')
typedef LabeebSampleFailed = StarSphereSampleFailed;

@Deprecated('Use StarSphereSampleOutcome (client-neutral name)')
typedef LabeebSampleOutcome = StarSphereSampleOutcome;

@Deprecated('Use StarSphereSampleRecorded (client-neutral name)')
typedef LabeebSampleRecorded = StarSphereSampleRecorded;

@Deprecated('Use StarSphereSdkClient (client-neutral name)')
typedef LabeebSdkClient = StarSphereSdkClient;

@Deprecated('Use StarSphereSessionResolver (client-neutral name)')
typedef LabeebSessionResolver = StarSphereSessionResolver;

@Deprecated('Use StarSphereSettingsTool (client-neutral name)')
typedef LabeebSettingsTool = StarSphereSettingsTool;

@Deprecated('Use StarSphereShareTool (client-neutral name)')
typedef LabeebShareTool = StarSphereShareTool;

@Deprecated('Use StarSphereThemeApplyTool (client-neutral name)')
typedef LabeebThemeApplyTool = StarSphereThemeApplyTool;

@Deprecated('Use StarSphereThemeResetTool (client-neutral name)')
typedef LabeebThemeResetTool = StarSphereThemeResetTool;

@Deprecated('Use StarSphereToolActivity (client-neutral name)')
typedef LabeebToolActivity = StarSphereToolActivity;

@Deprecated('Use StarSphereToolCallCard (client-neutral name)')
typedef LabeebToolCallCard = StarSphereToolCallCard;

@Deprecated('Use StarSphereToolCallController (client-neutral name)')
typedef LabeebToolCallController = StarSphereToolCallController;

@Deprecated('Use StarSphereToolCatalogue (client-neutral name)')
typedef LabeebToolCatalogue = StarSphereToolCatalogue;

@Deprecated('Use StarSphereToolEntry (client-neutral name)')
typedef LabeebToolEntry = StarSphereToolEntry;

@Deprecated('Use StarSphereToolRunContext (client-neutral name)')
typedef LabeebToolRunContext = StarSphereToolRunContext;

@Deprecated('Use StarSphereVoiceCompanion (client-neutral name)')
typedef LabeebVoiceCompanion = StarSphereVoiceCompanion;

@Deprecated('Use StarSphereVoiceTurn (client-neutral name)')
typedef LabeebVoiceTurn = StarSphereVoiceTurn;

@Deprecated('Use starSphereDeviceTools (client-neutral name)')
const labeebDeviceTools = starSphereDeviceTools;

@Deprecated('Use starSphereErrorText (client-neutral name)')
const labeebErrorText = starSphereErrorText;

@Deprecated('Use starSphereToolTitle (client-neutral name)')
const labeebToolTitle = starSphereToolTitle;

@Deprecated('Use starSphereWorkingLabel (client-neutral name)')
const labeebWorkingLabel = starSphereWorkingLabel;

@Deprecated('Use starSphereRecoveryOf (client-neutral name)')
const labeebRecoveryOf = starSphereRecoveryOf;

@Deprecated('Use starSphereMaxUploadBytes (client-neutral name)')
const labeebMaxUploadBytes = starSphereMaxUploadBytes;
