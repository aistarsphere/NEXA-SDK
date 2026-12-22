import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:intl/intl.dart' as intl;

import 'nexa_localizations_ar.dart';
import 'nexa_localizations_en.dart';

// ignore_for_file: type=lint

/// Callers can lookup localized strings with an instance of NexaLocalizations
/// returned by `NexaLocalizations.of(context)`.
///
/// Applications need to include `NexaLocalizations.delegate()` in their app's
/// `localizationDelegates` list, and the locales they support in the app's
/// `supportedLocales` list. For example:
///
/// ```dart
/// import 'generated/nexa_localizations.dart';
///
/// return MaterialApp(
///   localizationsDelegates: NexaLocalizations.localizationsDelegates,
///   supportedLocales: NexaLocalizations.supportedLocales,
///   home: MyApplicationHome(),
/// );
/// ```
///
/// ## Update pubspec.yaml
///
/// Please make sure to update your pubspec.yaml to include the following
/// packages:
///
/// ```yaml
/// dependencies:
///   # Internationalization support.
///   flutter_localizations:
///     sdk: flutter
///   intl: any # Use the pinned version from flutter_localizations
///
///   # Rest of dependencies
/// ```
///
/// ## iOS Applications
///
/// iOS applications define key application metadata, including supported
/// locales, in an Info.plist file that is built into the application bundle.
/// To configure the locales supported by your app, you’ll need to edit this
/// file.
///
/// First, open your project’s ios/Runner.xcworkspace Xcode workspace file.
/// Then, in the Project Navigator, open the Info.plist file under the Runner
/// project’s Runner folder.
///
/// Next, select the Information Property List item, select Add Item from the
/// Editor menu, then select Localizations from the pop-up menu.
///
/// Select and expand the newly-created Localizations item then, for each
/// locale your application supports, add a new item and select the locale
/// you wish to add from the pop-up menu in the Value field. This list should
/// be consistent with the languages listed in the NexaLocalizations.supportedLocales
/// property.
abstract class NexaLocalizations {
  NexaLocalizations(String locale)
    : localeName = intl.Intl.canonicalizedLocale(locale.toString());

  final String localeName;

  static NexaLocalizations of(BuildContext context) {
    return Localizations.of<NexaLocalizations>(context, NexaLocalizations)!;
  }

  static const LocalizationsDelegate<NexaLocalizations> delegate =
      _NexaLocalizationsDelegate();

  /// A list of this localizations delegate along with the default localizations
  /// delegates.
  ///
  /// Returns a list of localizations delegates containing this delegate along with
  /// GlobalMaterialLocalizations.delegate, GlobalCupertinoLocalizations.delegate,
  /// and GlobalWidgetsLocalizations.delegate.
  ///
  /// Additional delegates can be added by appending to this list in
  /// MaterialApp. This list does not have to be used at all if a custom list
  /// of delegates is preferred or required.
  static const List<LocalizationsDelegate<dynamic>> localizationsDelegates =
      <LocalizationsDelegate<dynamic>>[
        delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
      ];

  /// A list of this localizations delegate's supported locales.
  static const List<Locale> supportedLocales = <Locale>[
    Locale('ar'),
    Locale('en'),
  ];

  /// No description provided for @chatTitle.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get chatTitle;

  /// No description provided for @composerHint.
  ///
  /// In en, this message translates to:
  /// **'Message'**
  String get composerHint;

  /// No description provided for @send.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get send;

  /// No description provided for @cancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get cancel;

  /// No description provided for @retry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get retry;

  /// No description provided for @stopGenerating.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get stopGenerating;

  /// No description provided for @endSession.
  ///
  /// In en, this message translates to:
  /// **'End chat'**
  String get endSession;

  /// No description provided for @connecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get connecting;

  /// No description provided for @thinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get thinking;

  /// No description provided for @assistantTyping.
  ///
  /// In en, this message translates to:
  /// **'Assistant is typing'**
  String get assistantTyping;

  /// No description provided for @messageFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send this message.'**
  String get messageFailed;

  /// No description provided for @messageCancelled.
  ///
  /// In en, this message translates to:
  /// **'Stopped.'**
  String get messageCancelled;

  /// No description provided for @sessionEnded.
  ///
  /// In en, this message translates to:
  /// **'This chat has ended.'**
  String get sessionEnded;

  /// No description provided for @sessionEndedQuota.
  ///
  /// In en, this message translates to:
  /// **'You\'ve reached the usage limit for this chat.'**
  String get sessionEndedQuota;

  /// No description provided for @sessionError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Please try again.'**
  String get sessionError;

  /// No description provided for @offline.
  ///
  /// In en, this message translates to:
  /// **'You\'re offline. Messages will fail until you reconnect.'**
  String get offline;

  /// No description provided for @quotaWarning.
  ///
  /// In en, this message translates to:
  /// **'{remaining} messages left'**
  String quotaWarning(int remaining);

  /// No description provided for @toolRunning.
  ///
  /// In en, this message translates to:
  /// **'Working on it…'**
  String get toolRunning;

  /// No description provided for @toolFailed.
  ///
  /// In en, this message translates to:
  /// **'This step failed.'**
  String get toolFailed;

  /// No description provided for @toolCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled. Nothing was shared.'**
  String get toolCancelled;

  /// No description provided for @invalidResult.
  ///
  /// In en, this message translates to:
  /// **'The assistant returned something we couldn\'t display.'**
  String get invalidResult;

  /// No description provided for @confirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get confirm;

  /// No description provided for @decline.
  ///
  /// In en, this message translates to:
  /// **'Cancel'**
  String get decline;

  /// No description provided for @submit.
  ///
  /// In en, this message translates to:
  /// **'Submit'**
  String get submit;

  /// No description provided for @requiredField.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get requiredField;

  /// No description provided for @selectOne.
  ///
  /// In en, this message translates to:
  /// **'Choose one'**
  String get selectOne;

  /// No description provided for @selectMany.
  ///
  /// In en, this message translates to:
  /// **'Choose one or more'**
  String get selectMany;

  /// No description provided for @openNow.
  ///
  /// In en, this message translates to:
  /// **'Open now'**
  String get openNow;

  /// No description provided for @closed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get closed;

  /// No description provided for @distanceKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km'**
  String distanceKm(String km);

  /// No description provided for @distanceM.
  ///
  /// In en, this message translates to:
  /// **'{m} m'**
  String distanceM(int m);

  /// No description provided for @routeSummary.
  ///
  /// In en, this message translates to:
  /// **'{distance} · {minutes} min'**
  String routeSummary(String distance, int minutes);

  /// No description provided for @weatherFeelsLike.
  ///
  /// In en, this message translates to:
  /// **'Feels like {temp}°'**
  String weatherFeelsLike(int temp);

  /// No description provided for @weatherHumidity.
  ///
  /// In en, this message translates to:
  /// **'Humidity {percent}%'**
  String weatherHumidity(int percent);

  /// No description provided for @weatherWind.
  ///
  /// In en, this message translates to:
  /// **'Wind {kph} km/h'**
  String weatherWind(int kph);

  /// No description provided for @permissionMicrophoneTitle.
  ///
  /// In en, this message translates to:
  /// **'Microphone access'**
  String get permissionMicrophoneTitle;

  /// No description provided for @permissionMicrophoneBody.
  ///
  /// In en, this message translates to:
  /// **'Allow microphone access to talk with the assistant.'**
  String get permissionMicrophoneBody;

  /// No description provided for @permissionAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get permissionAllow;

  /// No description provided for @permissionDeny.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get permissionDeny;

  /// No description provided for @mediaPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get mediaPlay;

  /// No description provided for @semanticsUserMessage.
  ///
  /// In en, this message translates to:
  /// **'You said: {text}'**
  String semanticsUserMessage(String text);

  /// No description provided for @semanticsAssistantMessage.
  ///
  /// In en, this message translates to:
  /// **'Assistant said: {text}'**
  String semanticsAssistantMessage(String text);

  /// No description provided for @semanticsSendButton.
  ///
  /// In en, this message translates to:
  /// **'Send message'**
  String get semanticsSendButton;

  /// No description provided for @semanticsStopButton.
  ///
  /// In en, this message translates to:
  /// **'Stop generating'**
  String get semanticsStopButton;

  /// No description provided for @reconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get reconnecting;

  /// No description provided for @connected.
  ///
  /// In en, this message translates to:
  /// **'Connected'**
  String get connected;

  /// No description provided for @authError.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t verify your access. Please try again.'**
  String get authError;

  /// No description provided for @sessionExpired.
  ///
  /// In en, this message translates to:
  /// **'Your session expired. Start again to continue.'**
  String get sessionExpired;

  /// No description provided for @rateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Please wait a moment.'**
  String get rateLimited;

  /// No description provided for @jumpToLatest.
  ///
  /// In en, this message translates to:
  /// **'Jump to latest'**
  String get jumpToLatest;

  /// No description provided for @semanticsAssistantResponding.
  ///
  /// In en, this message translates to:
  /// **'Assistant is responding'**
  String get semanticsAssistantResponding;

  /// No description provided for @semanticsAssistantFinished.
  ///
  /// In en, this message translates to:
  /// **'Assistant finished responding'**
  String get semanticsAssistantFinished;

  /// No description provided for @semanticsMessageFailed.
  ///
  /// In en, this message translates to:
  /// **'Message failed to send'**
  String get semanticsMessageFailed;

  /// No description provided for @voiceTitle.
  ///
  /// In en, this message translates to:
  /// **'Live voice'**
  String get voiceTitle;

  /// No description provided for @voiceStart.
  ///
  /// In en, this message translates to:
  /// **'Start voice'**
  String get voiceStart;

  /// No description provided for @voiceEnd.
  ///
  /// In en, this message translates to:
  /// **'End call'**
  String get voiceEnd;

  /// No description provided for @voiceMute.
  ///
  /// In en, this message translates to:
  /// **'Mute'**
  String get voiceMute;

  /// No description provided for @voiceUnmute.
  ///
  /// In en, this message translates to:
  /// **'Unmute'**
  String get voiceUnmute;

  /// No description provided for @voiceRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get voiceRetry;

  /// No description provided for @voiceOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get voiceOpenSettings;

  /// No description provided for @voiceStateIdle.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get voiceStateIdle;

  /// No description provided for @voiceStateConnecting.
  ///
  /// In en, this message translates to:
  /// **'Connecting…'**
  String get voiceStateConnecting;

  /// No description provided for @voiceStateListening.
  ///
  /// In en, this message translates to:
  /// **'Listening'**
  String get voiceStateListening;

  /// No description provided for @voiceStateUserSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Go on, I\'m listening'**
  String get voiceStateUserSpeaking;

  /// No description provided for @voiceStateTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Got it…'**
  String get voiceStateTranscribing;

  /// No description provided for @voiceStateThinking.
  ///
  /// In en, this message translates to:
  /// **'Thinking…'**
  String get voiceStateThinking;

  /// No description provided for @voiceStateAiSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Speaking'**
  String get voiceStateAiSpeaking;

  /// No description provided for @voiceStateBargeIn.
  ///
  /// In en, this message translates to:
  /// **'Listening to you…'**
  String get voiceStateBargeIn;

  /// No description provided for @voiceReconnected.
  ///
  /// In en, this message translates to:
  /// **'Reconnected'**
  String get voiceReconnected;

  /// A reply failed on the server (e.g. the AI provider was busy); the call is still connected and the user can speak again.
  ///
  /// In en, this message translates to:
  /// **'Sorry, I couldn\'t answer that. Please say it again.'**
  String get voiceAgentIssue;

  /// No description provided for @voiceStateInterrupted.
  ///
  /// In en, this message translates to:
  /// **'Interrupted'**
  String get voiceStateInterrupted;

  /// No description provided for @voiceStateMuted.
  ///
  /// In en, this message translates to:
  /// **'Muted'**
  String get voiceStateMuted;

  /// No description provided for @voiceStateWeakNetwork.
  ///
  /// In en, this message translates to:
  /// **'Weak connection'**
  String get voiceStateWeakNetwork;

  /// No description provided for @voiceStateDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Disconnected'**
  String get voiceStateDisconnected;

  /// No description provided for @voiceStateReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Reconnecting…'**
  String get voiceStateReconnecting;

  /// No description provided for @voiceStateModelBusy.
  ///
  /// In en, this message translates to:
  /// **'The assistant is busy, hold on…'**
  String get voiceStateModelBusy;

  /// No description provided for @voiceStateMicrophoneDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is off'**
  String get voiceStateMicrophoneDenied;

  /// No description provided for @voiceStateQuotaExceeded.
  ///
  /// In en, this message translates to:
  /// **'Voice limit reached'**
  String get voiceStateQuotaExceeded;

  /// No description provided for @voiceStateEnded.
  ///
  /// In en, this message translates to:
  /// **'Call ended'**
  String get voiceStateEnded;

  /// No description provided for @voiceTranscriptYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get voiceTranscriptYou;

  /// No description provided for @voiceTranscriptAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get voiceTranscriptAssistant;

  /// No description provided for @voiceUnverifiedEvents.
  ///
  /// In en, this message translates to:
  /// **'Development mode: agent events are not signed.'**
  String get voiceUnverifiedEvents;

  /// No description provided for @voiceAgentWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the assistant to join…'**
  String get voiceAgentWaiting;

  /// No description provided for @semanticsVoiceOrb.
  ///
  /// In en, this message translates to:
  /// **'Voice status: {state}'**
  String semanticsVoiceOrb(String state);

  /// No description provided for @semanticsMuteButton.
  ///
  /// In en, this message translates to:
  /// **'Mute microphone'**
  String get semanticsMuteButton;

  /// No description provided for @semanticsUnmuteButton.
  ///
  /// In en, this message translates to:
  /// **'Unmute microphone'**
  String get semanticsUnmuteButton;

  /// No description provided for @semanticsEndCallButton.
  ///
  /// In en, this message translates to:
  /// **'End voice call'**
  String get semanticsEndCallButton;

  /// No description provided for @voiceUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Voice isn\'t available right now. Try again in a moment.'**
  String get voiceUnavailable;

  /// No description provided for @voiceCallEnded.
  ///
  /// In en, this message translates to:
  /// **'This call has ended.'**
  String get voiceCallEnded;

  /// No description provided for @voiceAlreadyInCall.
  ///
  /// In en, this message translates to:
  /// **'You\'re already in a call.'**
  String get voiceAlreadyInCall;

  /// No description provided for @callUnlockToOpenApp.
  ///
  /// In en, this message translates to:
  /// **'Unlock to open the app'**
  String get callUnlockToOpenApp;

  /// No description provided for @callLockedBadge.
  ///
  /// In en, this message translates to:
  /// **'Locked'**
  String get callLockedBadge;

  /// No description provided for @incomingCallTitle.
  ///
  /// In en, this message translates to:
  /// **'Incoming call'**
  String get incomingCallTitle;

  /// No description provided for @incomingCallAnswer.
  ///
  /// In en, this message translates to:
  /// **'Answer'**
  String get incomingCallAnswer;

  /// No description provided for @incomingCallDecline.
  ///
  /// In en, this message translates to:
  /// **'Decline'**
  String get incomingCallDecline;

  /// No description provided for @chatEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'How can I help you today?'**
  String get chatEmptyTitle;

  /// No description provided for @chatEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Ask anything by text, or start a live voice conversation.'**
  String get chatEmptyBody;

  /// No description provided for @messageCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy'**
  String get messageCopy;

  /// No description provided for @messageCopied.
  ///
  /// In en, this message translates to:
  /// **'Copied'**
  String get messageCopied;

  /// No description provided for @composerLiveVoice.
  ///
  /// In en, this message translates to:
  /// **'Start a live voice conversation'**
  String get composerLiveVoice;

  /// No description provided for @voiceHintIdle.
  ///
  /// In en, this message translates to:
  /// **'Voice and captions start when you tap Start'**
  String get voiceHintIdle;

  /// No description provided for @voiceHintConnecting.
  ///
  /// In en, this message translates to:
  /// **'Setting up a secure session'**
  String get voiceHintConnecting;

  /// No description provided for @voiceHintListening.
  ///
  /// In en, this message translates to:
  /// **'Speak anytime'**
  String get voiceHintListening;

  /// No description provided for @voiceHintUserSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Pause briefly when you finish'**
  String get voiceHintUserSpeaking;

  /// No description provided for @voiceHintTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Turning your speech into text'**
  String get voiceHintTranscribing;

  /// No description provided for @voiceHintThinking.
  ///
  /// In en, this message translates to:
  /// **'Preparing a reply'**
  String get voiceHintThinking;

  /// No description provided for @voiceHintAiSpeaking.
  ///
  /// In en, this message translates to:
  /// **'Talk anytime to interrupt'**
  String get voiceHintAiSpeaking;

  /// No description provided for @voiceHintBargeIn.
  ///
  /// In en, this message translates to:
  /// **'Go ahead, I\'m listening'**
  String get voiceHintBargeIn;

  /// No description provided for @voiceHintMuted.
  ///
  /// In en, this message translates to:
  /// **'Unmute to talk'**
  String get voiceHintMuted;

  /// No description provided for @voiceHintWeakNetwork.
  ///
  /// In en, this message translates to:
  /// **'Audio may be delayed. Captions stay on.'**
  String get voiceHintWeakNetwork;

  /// No description provided for @voiceHintDisconnected.
  ///
  /// In en, this message translates to:
  /// **'Tap Retry to reconnect'**
  String get voiceHintDisconnected;

  /// No description provided for @voiceHintReconnecting.
  ///
  /// In en, this message translates to:
  /// **'Nothing is lost while we reconnect'**
  String get voiceHintReconnecting;

  /// No description provided for @voiceHintModelBusy.
  ///
  /// In en, this message translates to:
  /// **'It will continue automatically'**
  String get voiceHintModelBusy;

  /// No description provided for @voiceHintMicrophoneDenied.
  ///
  /// In en, this message translates to:
  /// **'You can still type'**
  String get voiceHintMicrophoneDenied;

  /// No description provided for @voiceHintQuotaExceeded.
  ///
  /// In en, this message translates to:
  /// **'Text chat still works'**
  String get voiceHintQuotaExceeded;

  /// No description provided for @voiceHintEnded.
  ///
  /// In en, this message translates to:
  /// **'Tap Start for a new conversation'**
  String get voiceHintEnded;

  /// No description provided for @voiceCaptionsEmpty.
  ///
  /// In en, this message translates to:
  /// **'Captions of both sides appear here'**
  String get voiceCaptionsEmpty;

  /// No description provided for @voiceShowCaptions.
  ///
  /// In en, this message translates to:
  /// **'Show captions'**
  String get voiceShowCaptions;

  /// No description provided for @voiceHideCaptions.
  ///
  /// In en, this message translates to:
  /// **'Hide captions'**
  String get voiceHideCaptions;

  /// No description provided for @voiceCaptionsHidden.
  ///
  /// In en, this message translates to:
  /// **'Captions are hidden'**
  String get voiceCaptionsHidden;

  /// No description provided for @voiceCaptionsTitle.
  ///
  /// In en, this message translates to:
  /// **'Live captions'**
  String get voiceCaptionsTitle;

  /// No description provided for @voiceCaptionsHide.
  ///
  /// In en, this message translates to:
  /// **'Hide'**
  String get voiceCaptionsHide;

  /// No description provided for @voiceCaptionsShow.
  ///
  /// In en, this message translates to:
  /// **'Show'**
  String get voiceCaptionsShow;

  /// No description provided for @voicePartial.
  ///
  /// In en, this message translates to:
  /// **'Partial'**
  String get voicePartial;

  /// No description provided for @voiceFlagMuted.
  ///
  /// In en, this message translates to:
  /// **'Mic muted'**
  String get voiceFlagMuted;

  /// No description provided for @voiceFlagWeakNetwork.
  ///
  /// In en, this message translates to:
  /// **'Weak network'**
  String get voiceFlagWeakNetwork;

  /// No description provided for @assistantLiveVoice.
  ///
  /// In en, this message translates to:
  /// **'Live voice'**
  String get assistantLiveVoice;

  /// No description provided for @assistantLiveConversation.
  ///
  /// In en, this message translates to:
  /// **'Live conversation'**
  String get assistantLiveConversation;

  /// No description provided for @assistantNewConversation.
  ///
  /// In en, this message translates to:
  /// **'New conversation'**
  String get assistantNewConversation;

  /// No description provided for @assistantNewConversationStarted.
  ///
  /// In en, this message translates to:
  /// **'Started a new conversation'**
  String get assistantNewConversationStarted;

  /// No description provided for @assistantSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get assistantSettings;

  /// No description provided for @assistantClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get assistantClose;

  /// No description provided for @assistantStartChat.
  ///
  /// In en, this message translates to:
  /// **'Start a chat'**
  String get assistantStartChat;

  /// No description provided for @assistantStartVoice.
  ///
  /// In en, this message translates to:
  /// **'Talk live'**
  String get assistantStartVoice;

  /// No description provided for @assistantHomeBody.
  ///
  /// In en, this message translates to:
  /// **'Type your question, or talk to me live.'**
  String get assistantHomeBody;

  /// No description provided for @attachTitle.
  ///
  /// In en, this message translates to:
  /// **'Add to conversation'**
  String get attachTitle;

  /// No description provided for @attachButton.
  ///
  /// In en, this message translates to:
  /// **'Attach'**
  String get attachButton;

  /// No description provided for @attachTakePhoto.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get attachTakePhoto;

  /// No description provided for @attachChooseImage.
  ///
  /// In en, this message translates to:
  /// **'Choose from library'**
  String get attachChooseImage;

  /// No description provided for @attachShareLocation.
  ///
  /// In en, this message translates to:
  /// **'Share my location'**
  String get attachShareLocation;

  /// No description provided for @previewAdd.
  ///
  /// In en, this message translates to:
  /// **'Add'**
  String get previewAdd;

  /// No description provided for @cameraExplain.
  ///
  /// In en, this message translates to:
  /// **'Point the camera at what you want to show. Nothing is shared until you tap Use photo.'**
  String get cameraExplain;

  /// No description provided for @cameraCapture.
  ///
  /// In en, this message translates to:
  /// **'Take photo'**
  String get cameraCapture;

  /// No description provided for @cameraRetake.
  ///
  /// In en, this message translates to:
  /// **'Retake'**
  String get cameraRetake;

  /// No description provided for @cameraUsePhoto.
  ///
  /// In en, this message translates to:
  /// **'Use photo'**
  String get cameraUsePhoto;

  /// No description provided for @cameraDenied.
  ///
  /// In en, this message translates to:
  /// **'Camera access is off. Allow it in Settings to take a photo.'**
  String get cameraDenied;

  /// No description provided for @cameraUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The camera isn\'t available on this device.'**
  String get cameraUnavailable;

  /// No description provided for @cameraError.
  ///
  /// In en, this message translates to:
  /// **'The camera couldn\'t start.'**
  String get cameraError;

  /// No description provided for @openSettings.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get openSettings;

  /// No description provided for @toolAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get toolAllow;

  /// No description provided for @toolNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get toolNotNow;

  /// No description provided for @locationApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Share your current location?'**
  String get locationApproveTitle;

  /// No description provided for @locationApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Your location is read once for this request and is not tracked.'**
  String get locationApproveBody;

  /// No description provided for @cameraApproveTitle.
  ///
  /// In en, this message translates to:
  /// **'Open the camera?'**
  String get cameraApproveTitle;

  /// No description provided for @cameraApproveBody.
  ///
  /// In en, this message translates to:
  /// **'Take one photo to show. You review it before it is shared.'**
  String get cameraApproveBody;

  /// No description provided for @locationResultTitle.
  ///
  /// In en, this message translates to:
  /// **'Your location'**
  String get locationResultTitle;

  /// No description provided for @locationAccuracy.
  ///
  /// In en, this message translates to:
  /// **'Accurate to about {meters} m'**
  String locationAccuracy(int meters);

  /// No description provided for @locationWorking.
  ///
  /// In en, this message translates to:
  /// **'Getting your location…'**
  String get locationWorking;

  /// No description provided for @locationDenied.
  ///
  /// In en, this message translates to:
  /// **'Location access is off.'**
  String get locationDenied;

  /// No description provided for @locationServiceOff.
  ///
  /// In en, this message translates to:
  /// **'Location services are turned off.'**
  String get locationServiceOff;

  /// No description provided for @locationTimeout.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t get a location in time.'**
  String get locationTimeout;

  /// No description provided for @locationFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t get your location.'**
  String get locationFailed;

  /// No description provided for @toolDeclined.
  ///
  /// In en, this message translates to:
  /// **'Not shared.'**
  String get toolDeclined;

  /// No description provided for @toolNotDelivered.
  ///
  /// In en, this message translates to:
  /// **'Not sent to the assistant: the server can\'t receive device results yet.'**
  String get toolNotDelivered;

  /// No description provided for @attachmentNotSent.
  ///
  /// In en, this message translates to:
  /// **'On this device only: the server can\'t receive attachments yet.'**
  String get attachmentNotSent;

  /// No description provided for @attachmentUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading…'**
  String get attachmentUploading;

  /// No description provided for @attachmentFailed.
  ///
  /// In en, this message translates to:
  /// **'Upload failed'**
  String get attachmentFailed;

  /// No description provided for @attachmentCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get attachmentCancelled;

  /// No description provided for @imageShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get imageShare;

  /// No description provided for @imageAskAbout.
  ///
  /// In en, this message translates to:
  /// **'Ask about this image'**
  String get imageAskAbout;

  /// No description provided for @imageReference.
  ///
  /// In en, this message translates to:
  /// **'About this image'**
  String get imageReference;

  /// No description provided for @referenceNotSent.
  ///
  /// In en, this message translates to:
  /// **'Image reference not sent: the server can\'t receive images yet.'**
  String get referenceNotSent;

  /// No description provided for @voiceShowSomething.
  ///
  /// In en, this message translates to:
  /// **'Show something'**
  String get voiceShowSomething;

  /// No description provided for @historyTitle.
  ///
  /// In en, this message translates to:
  /// **'History'**
  String get historyTitle;

  /// No description provided for @historyEmpty.
  ///
  /// In en, this message translates to:
  /// **'No conversations saved on this device yet.'**
  String get historyEmpty;

  /// No description provided for @messageSpoken.
  ///
  /// In en, this message translates to:
  /// **'Spoken'**
  String get messageSpoken;

  /// No description provided for @listEmpty.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet. Start one by typing or by talking.'**
  String get listEmpty;

  /// No description provided for @historyChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get historyChat;

  /// No description provided for @historyVoice.
  ///
  /// In en, this message translates to:
  /// **'Voice call'**
  String get historyVoice;

  /// No description provided for @historyUntitled.
  ///
  /// In en, this message translates to:
  /// **'Conversation'**
  String get historyUntitled;

  /// No description provided for @historyMessages.
  ///
  /// In en, this message translates to:
  /// **'Messages: {count}'**
  String historyMessages(int count);

  /// No description provided for @historyRename.
  ///
  /// In en, this message translates to:
  /// **'Rename'**
  String get historyRename;

  /// No description provided for @historyResume.
  ///
  /// In en, this message translates to:
  /// **'Continue conversation'**
  String get historyResume;

  /// No description provided for @historyResumeUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Continuing an earlier conversation needs server history, which isn\'t available yet.'**
  String get historyResumeUnavailable;

  /// No description provided for @deleteAction.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get deleteAction;

  /// No description provided for @deletionWorking.
  ///
  /// In en, this message translates to:
  /// **'Deleting…'**
  String get deletionWorking;

  /// No description provided for @placesTitle.
  ///
  /// In en, this message translates to:
  /// **'Nearby places'**
  String get placesTitle;

  /// No description provided for @placesLoading.
  ///
  /// In en, this message translates to:
  /// **'Searching nearby…'**
  String get placesLoading;

  /// No description provided for @placesEmpty.
  ///
  /// In en, this message translates to:
  /// **'No places found nearby.'**
  String get placesEmpty;

  /// No description provided for @placesLocationDenied.
  ///
  /// In en, this message translates to:
  /// **'Searching nearby needs your location.'**
  String get placesLocationDenied;

  /// No description provided for @placesError.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load places.'**
  String get placesError;

  /// No description provided for @placesDirections.
  ///
  /// In en, this message translates to:
  /// **'Directions'**
  String get placesDirections;

  /// No description provided for @placesDistanceM.
  ///
  /// In en, this message translates to:
  /// **'{meters} m away'**
  String placesDistanceM(int meters);

  /// No description provided for @placesDistanceKm.
  ///
  /// In en, this message translates to:
  /// **'{km} km away'**
  String placesDistanceKm(String km);

  /// No description provided for @placesOpenNow.
  ///
  /// In en, this message translates to:
  /// **'Open now'**
  String get placesOpenNow;

  /// No description provided for @placesClosed.
  ///
  /// In en, this message translates to:
  /// **'Closed'**
  String get placesClosed;

  /// No description provided for @directionsFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open maps.'**
  String get directionsFailed;

  /// No description provided for @dataPrivacyTitle.
  ///
  /// In en, this message translates to:
  /// **'Data & privacy'**
  String get dataPrivacyTitle;

  /// No description provided for @retentionDefault.
  ///
  /// In en, this message translates to:
  /// **'How long the service keeps conversations is set by the app\'s operator.'**
  String get retentionDefault;

  /// No description provided for @scopeConversation.
  ///
  /// In en, this message translates to:
  /// **'Delete this conversation'**
  String get scopeConversation;

  /// No description provided for @scopeAllConversations.
  ///
  /// In en, this message translates to:
  /// **'Delete all conversations'**
  String get scopeAllConversations;

  /// No description provided for @scopeAllChats.
  ///
  /// In en, this message translates to:
  /// **'Clear chat history'**
  String get scopeAllChats;

  /// No description provided for @scopeAllVoice.
  ///
  /// In en, this message translates to:
  /// **'Clear voice history'**
  String get scopeAllVoice;

  /// No description provided for @scopeAssets.
  ///
  /// In en, this message translates to:
  /// **'Delete uploaded and generated files'**
  String get scopeAssets;

  /// No description provided for @scopeLocalCache.
  ///
  /// In en, this message translates to:
  /// **'Clear local cache'**
  String get scopeLocalCache;

  /// No description provided for @scopeEverything.
  ///
  /// In en, this message translates to:
  /// **'Request deletion of all my assistant data'**
  String get scopeEverything;

  /// No description provided for @scopeNoteLocalCache.
  ///
  /// In en, this message translates to:
  /// **'Only data cached on this device. History on the server is not affected.'**
  String get scopeNoteLocalCache;

  /// No description provided for @scopeNoteEverything.
  ///
  /// In en, this message translates to:
  /// **'The request is sent to the service. Billing and security audit records are kept as its retention policy requires.'**
  String get scopeNoteEverything;

  /// No description provided for @scopeNoteAllConversations.
  ///
  /// In en, this message translates to:
  /// **'Every chat and call in your history is deleted from this device and from the service. This can\'t be undone.'**
  String get scopeNoteAllConversations;

  /// No description provided for @deletionQuestion.
  ///
  /// In en, this message translates to:
  /// **'{title}?'**
  String deletionQuestion(String title);

  /// No description provided for @scopeNoteDefault.
  ///
  /// In en, this message translates to:
  /// **'Items already shared outside the app are not recalled.'**
  String get scopeNoteDefault;

  /// No description provided for @scopeServerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'On the server: not available yet'**
  String get scopeServerUnavailable;

  /// No description provided for @deletionLocalDone.
  ///
  /// In en, this message translates to:
  /// **'Removed from this device'**
  String get deletionLocalDone;

  /// No description provided for @deletionServerUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Server deletion isn\'t available yet, so nothing was deleted on the server.'**
  String get deletionServerUnavailable;

  /// No description provided for @deletionRequested.
  ///
  /// In en, this message translates to:
  /// **'Requested · waiting for the service to confirm'**
  String get deletionRequested;

  /// No description provided for @deletionConfirmed.
  ///
  /// In en, this message translates to:
  /// **'Deleted on the server'**
  String get deletionConfirmed;

  /// No description provided for @deletionPartial.
  ///
  /// In en, this message translates to:
  /// **'Partly deleted: {count} items couldn\'t be removed.'**
  String deletionPartial(int count);

  /// No description provided for @deletionServerFailed.
  ///
  /// In en, this message translates to:
  /// **'The service didn\'t confirm the deletion.'**
  String get deletionServerFailed;

  /// No description provided for @deletionRequestId.
  ///
  /// In en, this message translates to:
  /// **'Request {id}'**
  String deletionRequestId(String id);

  /// No description provided for @deletionRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get deletionRetry;

  /// No description provided for @done.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get done;

  /// No description provided for @historySearch.
  ///
  /// In en, this message translates to:
  /// **'Search'**
  String get historySearch;

  /// No description provided for @historyLoadFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t load history.'**
  String get historyLoadFailed;

  /// No description provided for @historyCacheNote.
  ///
  /// In en, this message translates to:
  /// **'Shown from this device\'s cache. The server doesn\'t offer conversation history yet.'**
  String get historyCacheNote;

  /// No description provided for @historyRenameUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Renaming needs server history, which isn\'t available yet.'**
  String get historyRenameUnavailable;

  /// No description provided for @toolOriginDevice.
  ///
  /// In en, this message translates to:
  /// **'DEVICE'**
  String get toolOriginDevice;

  /// No description provided for @toolOriginServer.
  ///
  /// In en, this message translates to:
  /// **'SERVER'**
  String get toolOriginServer;

  /// No description provided for @toolOriginCompany.
  ///
  /// In en, this message translates to:
  /// **'COMPANY'**
  String get toolOriginCompany;

  /// No description provided for @toolStateApproval.
  ///
  /// In en, this message translates to:
  /// **'Needs approval'**
  String get toolStateApproval;

  /// No description provided for @toolStateDenied.
  ///
  /// In en, this message translates to:
  /// **'Denied'**
  String get toolStateDenied;

  /// No description provided for @toolStateRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get toolStateRunning;

  /// No description provided for @toolStateSuccess.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get toolStateSuccess;

  /// No description provided for @toolStateError.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get toolStateError;

  /// No description provided for @toolStateCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get toolStateCancelled;

  /// No description provided for @toolStateUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Unavailable'**
  String get toolStateUnavailable;

  /// No description provided for @toolStateSetup.
  ///
  /// In en, this message translates to:
  /// **'Requires setup'**
  String get toolStateSetup;

  /// No description provided for @toolAllowOnce.
  ///
  /// In en, this message translates to:
  /// **'Allow once'**
  String get toolAllowOnce;

  /// No description provided for @toolRunAgain.
  ///
  /// In en, this message translates to:
  /// **'Run again'**
  String get toolRunAgain;

  /// No description provided for @toolDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get toolDismiss;

  /// No description provided for @toolLocationName.
  ///
  /// In en, this message translates to:
  /// **'Current location'**
  String get toolLocationName;

  /// No description provided for @toolCameraName.
  ///
  /// In en, this message translates to:
  /// **'Camera capture'**
  String get toolCameraName;

  /// No description provided for @toolDirectionsName.
  ///
  /// In en, this message translates to:
  /// **'Open navigation'**
  String get toolDirectionsName;

  /// No description provided for @toolWhereDevice.
  ///
  /// In en, this message translates to:
  /// **'Runs on this device'**
  String get toolWhereDevice;

  /// No description provided for @toolWhereOtherApp.
  ///
  /// In en, this message translates to:
  /// **'Opens another app'**
  String get toolWhereOtherApp;

  /// No description provided for @toolLocationApproval.
  ///
  /// In en, this message translates to:
  /// **'Share your location once? Nothing is shared until you allow it.'**
  String get toolLocationApproval;

  /// No description provided for @toolCameraApproval.
  ///
  /// In en, this message translates to:
  /// **'Take a photo to show? The camera opens only after you allow it.'**
  String get toolCameraApproval;

  /// No description provided for @toolCameraRunning.
  ///
  /// In en, this message translates to:
  /// **'Waiting for the camera…'**
  String get toolCameraRunning;

  /// No description provided for @toolCameraSuccess.
  ///
  /// In en, this message translates to:
  /// **'Photo captured and attached.'**
  String get toolCameraSuccess;

  /// No description provided for @toolDirectionsSuccess.
  ///
  /// In en, this message translates to:
  /// **'Opened directions.'**
  String get toolDirectionsSuccess;

  /// No description provided for @toolDenied.
  ///
  /// In en, this message translates to:
  /// **'Access was denied. You can continue without it or allow it in Settings.'**
  String get toolDenied;

  /// No description provided for @toolUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This isn\'t available on this device.'**
  String get toolUnavailable;

  /// No description provided for @toolSetup.
  ///
  /// In en, this message translates to:
  /// **'The app hasn\'t enabled this.'**
  String get toolSetup;

  /// No description provided for @toolError.
  ///
  /// In en, this message translates to:
  /// **'It didn\'t complete. Nothing was changed.'**
  String get toolError;

  /// No description provided for @toolRowCoordinates.
  ///
  /// In en, this message translates to:
  /// **'Coordinates'**
  String get toolRowCoordinates;

  /// No description provided for @toolRowAccuracy.
  ///
  /// In en, this message translates to:
  /// **'Accuracy'**
  String get toolRowAccuracy;

  /// No description provided for @toolRowShared.
  ///
  /// In en, this message translates to:
  /// **'Shared'**
  String get toolRowShared;

  /// No description provided for @toolRowSharedOnce.
  ///
  /// In en, this message translates to:
  /// **'Once, this request only'**
  String get toolRowSharedOnce;

  /// No description provided for @toolRowPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get toolRowPhoto;

  /// No description provided for @toolRowSentAs.
  ///
  /// In en, this message translates to:
  /// **'Sent as'**
  String get toolRowSentAs;

  /// No description provided for @toolRowDestination.
  ///
  /// In en, this message translates to:
  /// **'Destination'**
  String get toolRowDestination;

  /// No description provided for @toolRowOpenedIn.
  ///
  /// In en, this message translates to:
  /// **'Opens in'**
  String get toolRowOpenedIn;

  /// No description provided for @toolOpenedApp.
  ///
  /// In en, this message translates to:
  /// **'Maps app'**
  String get toolOpenedApp;

  /// No description provided for @toolOpenedBrowser.
  ///
  /// In en, this message translates to:
  /// **'Browser'**
  String get toolOpenedBrowser;

  /// No description provided for @toolAboutMeters.
  ///
  /// In en, this message translates to:
  /// **'About {meters} m'**
  String toolAboutMeters(int meters);

  /// No description provided for @cameraOn.
  ///
  /// In en, this message translates to:
  /// **'Camera on'**
  String get cameraOn;

  /// No description provided for @attachChooseFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get attachChooseFile;

  /// No description provided for @fileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'This file is larger than 10 MB.'**
  String get fileTooLarge;

  /// No description provided for @fileUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This file type isn\'t supported.'**
  String get fileUnsupported;

  /// No description provided for @imageGenerated.
  ///
  /// In en, this message translates to:
  /// **'AI-generated'**
  String get imageGenerated;

  /// No description provided for @imageEdited.
  ///
  /// In en, this message translates to:
  /// **'Edited · AI'**
  String get imageEdited;

  /// No description provided for @attachmentCancel.
  ///
  /// In en, this message translates to:
  /// **'Cancel upload'**
  String get attachmentCancel;

  /// No description provided for @attachmentReady.
  ///
  /// In en, this message translates to:
  /// **'Ready'**
  String get attachmentReady;

  /// No description provided for @toolNetworkName.
  ///
  /// In en, this message translates to:
  /// **'Network status'**
  String get toolNetworkName;

  /// No description provided for @toolWifiName.
  ///
  /// In en, this message translates to:
  /// **'Wi-Fi network'**
  String get toolWifiName;

  /// No description provided for @toolBrowserName.
  ///
  /// In en, this message translates to:
  /// **'Open website'**
  String get toolBrowserName;

  /// No description provided for @toolAppName.
  ///
  /// In en, this message translates to:
  /// **'Open app'**
  String get toolAppName;

  /// No description provided for @toolAppsName.
  ///
  /// In en, this message translates to:
  /// **'Supported apps'**
  String get toolAppsName;

  /// No description provided for @toolShareName.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get toolShareName;

  /// No description provided for @toolFilesName.
  ///
  /// In en, this message translates to:
  /// **'Pick a file'**
  String get toolFilesName;

  /// No description provided for @toolSettingsName.
  ///
  /// In en, this message translates to:
  /// **'Open settings'**
  String get toolSettingsName;

  /// No description provided for @toolApprovalPersonal.
  ///
  /// In en, this message translates to:
  /// **'Allow the assistant to use “{name}”? Nothing is shared until you allow it.'**
  String toolApprovalPersonal(String name);

  /// No description provided for @toolApprovalExternal.
  ///
  /// In en, this message translates to:
  /// **'Allow the assistant to “{name}”? This opens outside the app.'**
  String toolApprovalExternal(String name);

  /// No description provided for @toolWorking.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get toolWorking;

  /// No description provided for @toolDoneGeneric.
  ///
  /// In en, this message translates to:
  /// **'Done.'**
  String get toolDoneGeneric;

  /// No description provided for @toolWhereServer.
  ///
  /// In en, this message translates to:
  /// **'Runs on the server'**
  String get toolWhereServer;

  /// No description provided for @toolRowNetwork.
  ///
  /// In en, this message translates to:
  /// **'Network'**
  String get toolRowNetwork;

  /// No description provided for @toolRowWebsite.
  ///
  /// In en, this message translates to:
  /// **'Website'**
  String get toolRowWebsite;

  /// No description provided for @toolRowApp.
  ///
  /// In en, this message translates to:
  /// **'App'**
  String get toolRowApp;

  /// No description provided for @toolRowStatus.
  ///
  /// In en, this message translates to:
  /// **'Status'**
  String get toolRowStatus;

  /// No description provided for @toolRowFile.
  ///
  /// In en, this message translates to:
  /// **'File'**
  String get toolRowFile;

  /// No description provided for @toolRowSsidHidden.
  ///
  /// In en, this message translates to:
  /// **'Not available (the system doesn\'t allow it)'**
  String get toolRowSsidHidden;

  /// No description provided for @toolFileTooLarge.
  ///
  /// In en, this message translates to:
  /// **'The file is larger than 10 MB.'**
  String get toolFileTooLarge;

  /// No description provided for @toolFileUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This file type isn\'t supported.'**
  String get toolFileUnsupported;

  /// No description provided for @duiDemo.
  ///
  /// In en, this message translates to:
  /// **'DEMO DATA'**
  String get duiDemo;

  /// No description provided for @duiLoading.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get duiLoading;

  /// No description provided for @duiPartial.
  ///
  /// In en, this message translates to:
  /// **'Loading more…'**
  String get duiPartial;

  /// No description provided for @duiEmpty.
  ///
  /// In en, this message translates to:
  /// **'Nothing to show here.'**
  String get duiEmpty;

  /// No description provided for @duiError.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Nothing was changed.'**
  String get duiError;

  /// No description provided for @duiProviderUnavailable.
  ///
  /// In en, this message translates to:
  /// **'The provider is unavailable, so no results are shown.'**
  String get duiProviderUnavailable;

  /// No description provided for @duiOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline · showing the last result'**
  String get duiOffline;

  /// No description provided for @duiDisabled.
  ///
  /// In en, this message translates to:
  /// **'Not available right now.'**
  String get duiDisabled;

  /// No description provided for @duiUnsupported.
  ///
  /// In en, this message translates to:
  /// **'This content can\'t be shown in this app version.'**
  String get duiUnsupported;

  /// No description provided for @duiActionUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Not available in this app version'**
  String get duiActionUnsupported;

  /// No description provided for @duiHostUnavailable.
  ///
  /// In en, this message translates to:
  /// **'This app doesn\'t allow changing its theme.'**
  String get duiHostUnavailable;

  /// No description provided for @duiConfirmTitle.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get duiConfirmTitle;

  /// No description provided for @duiConfirmBody.
  ///
  /// In en, this message translates to:
  /// **'Do you want to continue?'**
  String get duiConfirmBody;

  /// No description provided for @duiConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get duiConfirm;

  /// No description provided for @duiSource.
  ///
  /// In en, this message translates to:
  /// **'Source: {name}'**
  String duiSource(String name);

  /// No description provided for @duiOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get duiOpen;

  /// No description provided for @duiExpand.
  ///
  /// In en, this message translates to:
  /// **'Expand'**
  String get duiExpand;

  /// No description provided for @duiMinimize.
  ///
  /// In en, this message translates to:
  /// **'Minimize'**
  String get duiMinimize;

  /// No description provided for @duiDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get duiDismiss;

  /// No description provided for @duiPosition.
  ///
  /// In en, this message translates to:
  /// **'{position} of {count}, {label}'**
  String duiPosition(int position, int count, String label);

  /// No description provided for @duiSelected.
  ///
  /// In en, this message translates to:
  /// **'selected'**
  String get duiSelected;

  /// No description provided for @duiPreviewing.
  ///
  /// In en, this message translates to:
  /// **'Previewing'**
  String get duiPreviewing;

  /// No description provided for @duiApplied.
  ///
  /// In en, this message translates to:
  /// **'Applied'**
  String get duiApplied;

  /// No description provided for @duiThemeApplied.
  ///
  /// In en, this message translates to:
  /// **'Theme applied.'**
  String get duiThemeApplied;

  /// No description provided for @duiThemeReset.
  ///
  /// In en, this message translates to:
  /// **'Original theme restored.'**
  String get duiThemeReset;

  /// No description provided for @duiSelectionsLocal.
  ///
  /// In en, this message translates to:
  /// **'Selections stay on this device until the assistant can receive them.'**
  String get duiSelectionsLocal;

  /// No description provided for @duiLive.
  ///
  /// In en, this message translates to:
  /// **'Live'**
  String get duiLive;

  /// No description provided for @duiUpcoming.
  ///
  /// In en, this message translates to:
  /// **'Upcoming'**
  String get duiUpcoming;

  /// No description provided for @duiFinished.
  ///
  /// In en, this message translates to:
  /// **'Finished'**
  String get duiFinished;

  /// No description provided for @duiStepDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get duiStepDone;

  /// No description provided for @duiStepRunning.
  ///
  /// In en, this message translates to:
  /// **'Running'**
  String get duiStepRunning;

  /// No description provided for @duiStepWaiting.
  ///
  /// In en, this message translates to:
  /// **'Waiting'**
  String get duiStepWaiting;

  /// No description provided for @duiStepFailed.
  ///
  /// In en, this message translates to:
  /// **'Failed'**
  String get duiStepFailed;

  /// No description provided for @duiStepCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get duiStepCancelled;

  /// No description provided for @duiMapPreview.
  ///
  /// In en, this message translates to:
  /// **'Map preview'**
  String get duiMapPreview;

  /// No description provided for @duiPages.
  ///
  /// In en, this message translates to:
  /// **'{count} pages'**
  String duiPages(int count);

  /// No description provided for @duiCompare.
  ///
  /// In en, this message translates to:
  /// **'Compare'**
  String get duiCompare;

  /// No description provided for @duiOpenLinkTitle.
  ///
  /// In en, this message translates to:
  /// **'Open this link in your browser?'**
  String get duiOpenLinkTitle;

  /// No description provided for @duiStale.
  ///
  /// In en, this message translates to:
  /// **'This choice is no longer current. Ask again for fresh options.'**
  String get duiStale;

  /// No description provided for @duiNotDelivered.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send that to the assistant. Try again.'**
  String get duiNotDelivered;

  /// No description provided for @duiSend.
  ///
  /// In en, this message translates to:
  /// **'Send'**
  String get duiSend;

  /// No description provided for @tcAllow.
  ///
  /// In en, this message translates to:
  /// **'Allow'**
  String get tcAllow;

  /// No description provided for @tcNotNow.
  ///
  /// In en, this message translates to:
  /// **'Not now'**
  String get tcNotNow;

  /// No description provided for @tcLocServicesOffTitle.
  ///
  /// In en, this message translates to:
  /// **'Turn on location services'**
  String get tcLocServicesOffTitle;

  /// No description provided for @tcLocServicesOffBody.
  ///
  /// In en, this message translates to:
  /// **'Location is turned off on this device. Turn it on to continue; your request will carry on by itself.'**
  String get tcLocServicesOffBody;

  /// No description provided for @tcLocOpenLocationSettings.
  ///
  /// In en, this message translates to:
  /// **'Open location settings'**
  String get tcLocOpenLocationSettings;

  /// No description provided for @tcLocBlockedTitle.
  ///
  /// In en, this message translates to:
  /// **'Location access is off for this app'**
  String get tcLocBlockedTitle;

  /// No description provided for @tcLocBlockedBody.
  ///
  /// In en, this message translates to:
  /// **'Allow location for this app in Settings to continue; your request will carry on by itself.'**
  String get tcLocBlockedBody;

  /// No description provided for @tcLocOpenAppSettings.
  ///
  /// In en, this message translates to:
  /// **'Open app settings'**
  String get tcLocOpenAppSettings;

  /// No description provided for @tcLocFixFailedBody.
  ///
  /// In en, this message translates to:
  /// **'Your location did not arrive in time. Try again, or continue without it.'**
  String get tcLocFixFailedBody;

  /// No description provided for @tcWaitingForYou.
  ///
  /// In en, this message translates to:
  /// **'Waiting for your approval'**
  String get tcWaitingForYou;

  /// No description provided for @tcRunning.
  ///
  /// In en, this message translates to:
  /// **'Working…'**
  String get tcRunning;

  /// No description provided for @tcSending.
  ///
  /// In en, this message translates to:
  /// **'Sending the result…'**
  String get tcSending;

  /// No description provided for @tcDone.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get tcDone;

  /// No description provided for @tcFailed.
  ///
  /// In en, this message translates to:
  /// **'Didn\'t complete'**
  String get tcFailed;

  /// No description provided for @tcDenied.
  ///
  /// In en, this message translates to:
  /// **'You said no'**
  String get tcDenied;

  /// No description provided for @tcExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired: no answer in time'**
  String get tcExpired;

  /// No description provided for @tcCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get tcCancelled;

  /// No description provided for @tcClosed.
  ///
  /// In en, this message translates to:
  /// **'This request is no longer open.'**
  String get tcClosed;

  /// No description provided for @tcCancelJob.
  ///
  /// In en, this message translates to:
  /// **'Stop'**
  String get tcCancelJob;

  /// No description provided for @tcJobStarted.
  ///
  /// In en, this message translates to:
  /// **'Started. You can keep chatting.'**
  String get tcJobStarted;

  /// No description provided for @tcJobQueued.
  ///
  /// In en, this message translates to:
  /// **'Waiting for a free slot…'**
  String get tcJobQueued;

  /// No description provided for @tcJobWaited.
  ///
  /// In en, this message translates to:
  /// **'Waiting {seconds}s'**
  String tcJobWaited(int seconds);

  /// No description provided for @tcUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Not available: {reason}'**
  String tcUnavailable(String reason);

  /// No description provided for @tcErrorCode.
  ///
  /// In en, this message translates to:
  /// **'Error: {code}'**
  String tcErrorCode(String code);

  /// No description provided for @tcThemePreview.
  ///
  /// In en, this message translates to:
  /// **'Previewing the new colors'**
  String get tcThemePreview;

  /// No description provided for @tcApplyTheme.
  ///
  /// In en, this message translates to:
  /// **'Apply'**
  String get tcApplyTheme;

  /// No description provided for @tcToolLocation.
  ///
  /// In en, this message translates to:
  /// **'Use your current location'**
  String get tcToolLocation;

  /// No description provided for @tcToolCamera.
  ///
  /// In en, this message translates to:
  /// **'Take a photo'**
  String get tcToolCamera;

  /// No description provided for @tcToolPhoto.
  ///
  /// In en, this message translates to:
  /// **'Choose a photo'**
  String get tcToolPhoto;

  /// No description provided for @tcToolFile.
  ///
  /// In en, this message translates to:
  /// **'Choose a file'**
  String get tcToolFile;

  /// No description provided for @tcToolDirections.
  ///
  /// In en, this message translates to:
  /// **'Open directions in Maps'**
  String get tcToolDirections;

  /// No description provided for @tcToolOpenUrl.
  ///
  /// In en, this message translates to:
  /// **'Open a link in your browser'**
  String get tcToolOpenUrl;

  /// No description provided for @tcToolNetwork.
  ///
  /// In en, this message translates to:
  /// **'Check your connection'**
  String get tcToolNetwork;

  /// No description provided for @tcToolShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get tcToolShare;

  /// No description provided for @tcToolSettings.
  ///
  /// In en, this message translates to:
  /// **'Open app settings'**
  String get tcToolSettings;

  /// No description provided for @tcToolTheme.
  ///
  /// In en, this message translates to:
  /// **'Change the app colors'**
  String get tcToolTheme;

  /// No description provided for @tcToolThemeReset.
  ///
  /// In en, this message translates to:
  /// **'Restore the original colors'**
  String get tcToolThemeReset;

  /// No description provided for @tcToolPlaces.
  ///
  /// In en, this message translates to:
  /// **'Searching places'**
  String get tcToolPlaces;

  /// No description provided for @tcToolVision.
  ///
  /// In en, this message translates to:
  /// **'Looking at the image'**
  String get tcToolVision;

  /// No description provided for @tcToolImageGenerate.
  ///
  /// In en, this message translates to:
  /// **'Creating an image'**
  String get tcToolImageGenerate;

  /// No description provided for @tcToolImageEdit.
  ///
  /// In en, this message translates to:
  /// **'Editing the image'**
  String get tcToolImageEdit;

  /// No description provided for @tcToolOcr.
  ///
  /// In en, this message translates to:
  /// **'Reading text from the image'**
  String get tcToolOcr;

  /// No description provided for @tcToolFileRead.
  ///
  /// In en, this message translates to:
  /// **'Reading the file'**
  String get tcToolFileRead;

  /// No description provided for @tcToolFileCreate.
  ///
  /// In en, this message translates to:
  /// **'Creating a file'**
  String get tcToolFileCreate;

  /// No description provided for @tcToolWeb.
  ///
  /// In en, this message translates to:
  /// **'Searching the web'**
  String get tcToolWeb;

  /// No description provided for @tcToolNews.
  ///
  /// In en, this message translates to:
  /// **'Searching the news'**
  String get tcToolNews;

  /// No description provided for @tcToolSports.
  ///
  /// In en, this message translates to:
  /// **'Checking match results'**
  String get tcToolSports;

  /// No description provided for @tcToolVideo.
  ///
  /// In en, this message translates to:
  /// **'Finding videos'**
  String get tcToolVideo;

  /// No description provided for @tcToolPalettes.
  ///
  /// In en, this message translates to:
  /// **'Listing color themes'**
  String get tcToolPalettes;

  /// No description provided for @tcToolJobs.
  ///
  /// In en, this message translates to:
  /// **'Checking your tasks'**
  String get tcToolJobs;

  /// No description provided for @tcToolOther.
  ///
  /// In en, this message translates to:
  /// **'Assistant tool'**
  String get tcToolOther;

  /// No description provided for @tcProviderBlocked.
  ///
  /// In en, this message translates to:
  /// **'This source isn\'t connected yet, so no results are shown.'**
  String get tcProviderBlocked;

  /// No description provided for @tcRateLimited.
  ///
  /// In en, this message translates to:
  /// **'The source is busy. Try again later.'**
  String get tcRateLimited;

  /// No description provided for @tcGpuBlocked.
  ///
  /// In en, this message translates to:
  /// **'The AI service can\'t run this right now.'**
  String get tcGpuBlocked;

  /// No description provided for @tcEncyclopedia.
  ///
  /// In en, this message translates to:
  /// **'Reference articles (encyclopedia), not live web results'**
  String get tcEncyclopedia;

  /// No description provided for @tcSeenAt.
  ///
  /// In en, this message translates to:
  /// **'First seen {time}'**
  String tcSeenAt(String time);

  /// No description provided for @tcOpenLink.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get tcOpenLink;

  /// No description provided for @tcGenerated.
  ///
  /// In en, this message translates to:
  /// **'Generated image'**
  String get tcGenerated;

  /// No description provided for @tcPurpose.
  ///
  /// In en, this message translates to:
  /// **'Why: {purpose}'**
  String tcPurpose(String purpose);

  /// No description provided for @tcUploadUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Attachments aren\'t enabled for this app yet.'**
  String get tcUploadUnavailable;

  /// No description provided for @tcGpuBusy.
  ///
  /// In en, this message translates to:
  /// **'The image service is busy right now (it\'s kept free for live voice). Try again in a moment.'**
  String get tcGpuBusy;

  /// No description provided for @tcNotEnabled.
  ///
  /// In en, this message translates to:
  /// **'This feature isn\'t enabled for this app yet.'**
  String get tcNotEnabled;

  /// No description provided for @tcTryAgain.
  ///
  /// In en, this message translates to:
  /// **'Something went wrong. Try again.'**
  String get tcTryAgain;

  /// No description provided for @tcDomainNotAllowed.
  ///
  /// In en, this message translates to:
  /// **'That site isn\'t allowed for this app.'**
  String get tcDomainNotAllowed;

  /// No description provided for @tcNotReadable.
  ///
  /// In en, this message translates to:
  /// **'This file can\'t be read as text.'**
  String get tcNotReadable;

  /// No description provided for @tcJobNotFound.
  ///
  /// In en, this message translates to:
  /// **'This job no longer exists.'**
  String get tcJobNotFound;

  /// No description provided for @tcCouldNotRun.
  ///
  /// In en, this message translates to:
  /// **'The assistant couldn\'t run this.'**
  String get tcCouldNotRun;

  /// No description provided for @tcAssetDeleted.
  ///
  /// In en, this message translates to:
  /// **'File deleted'**
  String get tcAssetDeleted;

  /// No description provided for @tcDeleteAssetTitle.
  ///
  /// In en, this message translates to:
  /// **'Delete this file?'**
  String get tcDeleteAssetTitle;

  /// No description provided for @tcDeleteAssetBody.
  ///
  /// In en, this message translates to:
  /// **'It will be removed from the conversation for good.'**
  String get tcDeleteAssetBody;

  /// No description provided for @tcShare.
  ///
  /// In en, this message translates to:
  /// **'Share'**
  String get tcShare;

  /// No description provided for @tcDeleteFailed.
  ///
  /// In en, this message translates to:
  /// **'The file couldn\'t be deleted.'**
  String get tcDeleteFailed;

  /// No description provided for @recTitle.
  ///
  /// In en, this message translates to:
  /// **'Record your voice'**
  String get recTitle;

  /// No description provided for @recIntro.
  ///
  /// In en, this message translates to:
  /// **'Only what you record now is captured. It is used to create your private voice.'**
  String get recIntro;

  /// No description provided for @recHint.
  ///
  /// In en, this message translates to:
  /// **'Speak naturally for {min} to {max} seconds, then tap Finish.'**
  String recHint(int min, int max);

  /// No description provided for @recStart.
  ///
  /// In en, this message translates to:
  /// **'Start recording'**
  String get recStart;

  /// No description provided for @recFinish.
  ///
  /// In en, this message translates to:
  /// **'Finish'**
  String get recFinish;

  /// No description provided for @recRecording.
  ///
  /// In en, this message translates to:
  /// **'Recording'**
  String get recRecording;

  /// No description provided for @recMore.
  ///
  /// In en, this message translates to:
  /// **'Keep talking: {seconds} s more'**
  String recMore(int seconds);

  /// No description provided for @recElapsed.
  ///
  /// In en, this message translates to:
  /// **'{seconds} of {max} s'**
  String recElapsed(int seconds, int max);

  /// No description provided for @recUploading.
  ///
  /// In en, this message translates to:
  /// **'Sending the recording…'**
  String get recUploading;

  /// No description provided for @recMicDenied.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is off. Allow it in Settings to record.'**
  String get recMicDenied;

  /// No description provided for @audioPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get audioPlay;

  /// No description provided for @audioPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get audioPause;

  /// No description provided for @audioFailed.
  ///
  /// In en, this message translates to:
  /// **'The audio couldn\'t be played.'**
  String get audioFailed;

  /// No description provided for @voiceIdentityApplied.
  ///
  /// In en, this message translates to:
  /// **'Speaking in your voice'**
  String get voiceIdentityApplied;

  /// No description provided for @voiceIdentityNotApplied.
  ///
  /// In en, this message translates to:
  /// **'Your voice isn\'t used in this call'**
  String get voiceIdentityNotApplied;

  /// No description provided for @voiceSwitching.
  ///
  /// In en, this message translates to:
  /// **'Switching to the new voice…'**
  String get voiceSwitching;

  /// No description provided for @panelExpand.
  ///
  /// In en, this message translates to:
  /// **'Open full screen'**
  String get panelExpand;

  /// No description provided for @panelClose.
  ///
  /// In en, this message translates to:
  /// **'Close assistant'**
  String get panelClose;

  /// No description provided for @panelVoiceVerified.
  ///
  /// In en, this message translates to:
  /// **'Your voice'**
  String get panelVoiceVerified;

  /// No description provided for @panelWorking.
  ///
  /// In en, this message translates to:
  /// **'Working on it…'**
  String get panelWorking;

  /// No description provided for @panelNeedsApproval.
  ///
  /// In en, this message translates to:
  /// **'Needs your OK'**
  String get panelNeedsApproval;

  /// No description provided for @panelOpenToContinue.
  ///
  /// In en, this message translates to:
  /// **'Open to continue'**
  String get panelOpenToContinue;

  /// No description provided for @panelShowOptions.
  ///
  /// In en, this message translates to:
  /// **'Show options'**
  String get panelShowOptions;

  /// No description provided for @tcJiraNotConnected.
  ///
  /// In en, this message translates to:
  /// **'Jira isn\'t connected for your organization yet.'**
  String get tcJiraNotConnected;

  /// No description provided for @tcJiraReconnect.
  ///
  /// In en, this message translates to:
  /// **'Your administrator needs to reconnect Jira.'**
  String get tcJiraReconnect;

  /// No description provided for @tcJiraForbidden.
  ///
  /// In en, this message translates to:
  /// **'You don\'t have access to this in Jira.'**
  String get tcJiraForbidden;

  /// No description provided for @tcJiraNotFound.
  ///
  /// In en, this message translates to:
  /// **'Not found in Jira.'**
  String get tcJiraNotFound;

  /// No description provided for @tcUnsupportedMedia.
  ///
  /// In en, this message translates to:
  /// **'This file type can\'t be sent.'**
  String get tcUnsupportedMedia;

  /// No description provided for @tcToolVoiceProfile.
  ///
  /// In en, this message translates to:
  /// **'Your voice'**
  String get tcToolVoiceProfile;

  /// No description provided for @tcToolJira.
  ///
  /// In en, this message translates to:
  /// **'Jira'**
  String get tcToolJira;

  /// No description provided for @voiceOutputSpeaker.
  ///
  /// In en, this message translates to:
  /// **'Speaker'**
  String get voiceOutputSpeaker;

  /// No description provided for @voiceOutputEarpiece.
  ///
  /// In en, this message translates to:
  /// **'Earpiece'**
  String get voiceOutputEarpiece;

  /// No description provided for @voiceOutputHeadset.
  ///
  /// In en, this message translates to:
  /// **'Headset'**
  String get voiceOutputHeadset;

  /// No description provided for @voiceOutputSpeakerTooltip.
  ///
  /// In en, this message translates to:
  /// **'Speaker on. Tap to use the phone earpiece'**
  String get voiceOutputSpeakerTooltip;

  /// No description provided for @voiceOutputEarpieceTooltip.
  ///
  /// In en, this message translates to:
  /// **'Phone earpiece. Tap to use the speaker'**
  String get voiceOutputEarpieceTooltip;

  /// No description provided for @voiceOutputHeadsetTooltip.
  ///
  /// In en, this message translates to:
  /// **'Headset connected. Tap to change the phone output for when it is removed'**
  String get voiceOutputHeadsetTooltip;

  /// No description provided for @voicePhoneCallHold.
  ///
  /// In en, this message translates to:
  /// **'Paused for a phone call'**
  String get voicePhoneCallHold;

  /// No description provided for @voiceOtherAppHold.
  ///
  /// In en, this message translates to:
  /// **'Paused: another app is using the audio'**
  String get voiceOtherAppHold;

  /// No description provided for @voiceResume.
  ///
  /// In en, this message translates to:
  /// **'Resume'**
  String get voiceResume;

  /// Passing notice during a voice call: the assistant had a recoverable problem (e.g. text-to-speech failed for one reply); the call continues.
  ///
  /// In en, this message translates to:
  /// **'That reply could not be played. Keep talking, the call is still on.'**
  String get voiceNoticeReplyFailed;

  /// No description provided for @ixConfirm.
  ///
  /// In en, this message translates to:
  /// **'Confirm'**
  String get ixConfirm;

  /// No description provided for @ixReject.
  ///
  /// In en, this message translates to:
  /// **'Reject'**
  String get ixReject;

  /// No description provided for @ixUpdate.
  ///
  /// In en, this message translates to:
  /// **'Update'**
  String get ixUpdate;

  /// No description provided for @ixTapToConfirm.
  ///
  /// In en, this message translates to:
  /// **'Tap Confirm to continue'**
  String get ixTapToConfirm;

  /// No description provided for @ixSayYes.
  ///
  /// In en, this message translates to:
  /// **'You can also say yes'**
  String get ixSayYes;

  /// No description provided for @ixHighRisk.
  ///
  /// In en, this message translates to:
  /// **'Please review this carefully before you confirm.'**
  String get ixHighRisk;

  /// Countdown of a review that expires; time is mm:ss.
  ///
  /// In en, this message translates to:
  /// **'Expires in {time}'**
  String ixExpiresIn(String time);

  /// No description provided for @ixStateApproved.
  ///
  /// In en, this message translates to:
  /// **'Confirmed'**
  String get ixStateApproved;

  /// No description provided for @ixStateApprovedVoice.
  ///
  /// In en, this message translates to:
  /// **'Confirmed by voice'**
  String get ixStateApprovedVoice;

  /// No description provided for @ixStateInProgress.
  ///
  /// In en, this message translates to:
  /// **'In progress…'**
  String get ixStateInProgress;

  /// No description provided for @ixStateSucceeded.
  ///
  /// In en, this message translates to:
  /// **'Done'**
  String get ixStateSucceeded;

  /// No description provided for @ixStateFailed.
  ///
  /// In en, this message translates to:
  /// **'This didn\'t go through'**
  String get ixStateFailed;

  /// No description provided for @ixStateOutcomeUnknown.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confirm whether this went through'**
  String get ixStateOutcomeUnknown;

  /// No description provided for @ixStateRejected.
  ///
  /// In en, this message translates to:
  /// **'Declined'**
  String get ixStateRejected;

  /// No description provided for @ixStateExpired.
  ///
  /// In en, this message translates to:
  /// **'Expired'**
  String get ixStateExpired;

  /// No description provided for @ixStateCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get ixStateCancelled;

  /// No description provided for @ixStateSuperseded.
  ///
  /// In en, this message translates to:
  /// **'Replaced by a newer version'**
  String get ixStateSuperseded;

  /// No description provided for @ixStale.
  ///
  /// In en, this message translates to:
  /// **'This changed. Check it and decide again.'**
  String get ixStale;

  /// No description provided for @ixReviewUpdated.
  ///
  /// In en, this message translates to:
  /// **'This review was updated. Please check it again before confirming.'**
  String get ixReviewUpdated;

  /// No description provided for @ixNotAnswerable.
  ///
  /// In en, this message translates to:
  /// **'This can no longer be answered.'**
  String get ixNotAnswerable;

  /// No description provided for @ixSendFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t send. Try again.'**
  String get ixSendFailed;

  /// No description provided for @ixBusyRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again when the reply finishes.'**
  String get ixBusyRetry;

  /// No description provided for @ixRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get ixRetry;

  /// No description provided for @ixChosen.
  ///
  /// In en, this message translates to:
  /// **'Chosen'**
  String get ixChosen;

  /// No description provided for @ixFixFields.
  ///
  /// In en, this message translates to:
  /// **'Some fields need attention.'**
  String get ixFixFields;

  /// No description provided for @ixChecking.
  ///
  /// In en, this message translates to:
  /// **'Checking…'**
  String get ixChecking;

  /// No description provided for @ixChooseDate.
  ///
  /// In en, this message translates to:
  /// **'Choose a date'**
  String get ixChooseDate;

  /// No description provided for @ixChooseTime.
  ///
  /// In en, this message translates to:
  /// **'Choose a time'**
  String get ixChooseTime;

  /// No description provided for @ixChoose.
  ///
  /// In en, this message translates to:
  /// **'Choose'**
  String get ixChoose;

  /// No description provided for @ixIncrease.
  ///
  /// In en, this message translates to:
  /// **'Increase'**
  String get ixIncrease;

  /// No description provided for @ixDecrease.
  ///
  /// In en, this message translates to:
  /// **'Decrease'**
  String get ixDecrease;

  /// No description provided for @ixIssueRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get ixIssueRequired;

  /// No description provided for @ixIssueTooShort.
  ///
  /// In en, this message translates to:
  /// **'Too short'**
  String get ixIssueTooShort;

  /// No description provided for @ixIssueTooLong.
  ///
  /// In en, this message translates to:
  /// **'Too long'**
  String get ixIssueTooLong;

  /// No description provided for @ixIssueOutOfRange.
  ///
  /// In en, this message translates to:
  /// **'Out of the allowed range'**
  String get ixIssueOutOfRange;

  /// No description provided for @ixIssueStep.
  ///
  /// In en, this message translates to:
  /// **'Not an allowed value'**
  String get ixIssueStep;

  /// No description provided for @ixIssueNotAnOption.
  ///
  /// In en, this message translates to:
  /// **'Choose one of the options'**
  String get ixIssueNotAnOption;

  /// No description provided for @ixIssueOptionDisabled.
  ///
  /// In en, this message translates to:
  /// **'This option isn\'t available'**
  String get ixIssueOptionDisabled;

  /// No description provided for @ixIssueTooFew.
  ///
  /// In en, this message translates to:
  /// **'Choose more options'**
  String get ixIssueTooFew;

  /// No description provided for @ixIssueTooMany.
  ///
  /// In en, this message translates to:
  /// **'Too many selected'**
  String get ixIssueTooMany;

  /// No description provided for @ixIssueInvalid.
  ///
  /// In en, this message translates to:
  /// **'Check this value'**
  String get ixIssueInvalid;

  /// No description provided for @ixRefCount.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 result} other{{count} results}}'**
  String ixRefCount(int count);

  /// No description provided for @ixRefChosen.
  ///
  /// In en, this message translates to:
  /// **'Chose {item}'**
  String ixRefChosen(String item);

  /// No description provided for @ixRefOpenBelow.
  ///
  /// In en, this message translates to:
  /// **'open below'**
  String get ixRefOpenBelow;

  /// No description provided for @ixRefOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get ixRefOpen;

  /// No description provided for @ixRefReplaced.
  ///
  /// In en, this message translates to:
  /// **'Replaced'**
  String get ixRefReplaced;

  /// No description provided for @ixRefSessionEnded.
  ///
  /// In en, this message translates to:
  /// **'Session ended'**
  String get ixRefSessionEnded;

  /// No description provided for @ixRefRevision.
  ///
  /// In en, this message translates to:
  /// **'Review {n}'**
  String ixRefRevision(int n);

  /// No description provided for @ixSurfaceRegion.
  ///
  /// In en, this message translates to:
  /// **'Active interaction'**
  String get ixSurfaceRegion;

  /// No description provided for @ixSurfaceShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all ({count})'**
  String ixSurfaceShowAll(int count);

  /// No description provided for @ixSurfaceRestored.
  ///
  /// In en, this message translates to:
  /// **'Restored'**
  String get ixSurfaceRestored;

  /// No description provided for @ixSnapshotReadOnly.
  ///
  /// In en, this message translates to:
  /// **'View only: this is no longer open'**
  String get ixSnapshotReadOnly;

  /// No description provided for @ixSnapshotSessionEnded.
  ///
  /// In en, this message translates to:
  /// **'Session ended — view only'**
  String get ixSnapshotSessionEnded;

  /// No description provided for @ixRestoredNotice.
  ///
  /// In en, this message translates to:
  /// **'Back to your open review · check it before confirming'**
  String get ixRestoredNotice;

  /// No description provided for @ixOpenReview.
  ///
  /// In en, this message translates to:
  /// **'Open review'**
  String get ixOpenReview;

  /// No description provided for @ixRefEndedBeforeConfirm.
  ///
  /// In en, this message translates to:
  /// **'Session ended before confirming'**
  String get ixRefEndedBeforeConfirm;

  /// No description provided for @ixUnknownAcknowledge.
  ///
  /// In en, this message translates to:
  /// **'Got it'**
  String get ixUnknownAcknowledge;

  /// No description provided for @ixActivityFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t finish: {tool}'**
  String ixActivityFailed(String tool);

  /// Meta of a cards list shown during a voice call (no actions).
  ///
  /// In en, this message translates to:
  /// **'View only'**
  String get ixVoiceViewOnly;

  /// Footer of a numbered list during a voice call.
  ///
  /// In en, this message translates to:
  /// **'Say the name or number: “the first”, “the second”…'**
  String get ixVoiceSayHint;

  /// Under a review whose form has unsent edits; Confirm is unavailable.
  ///
  /// In en, this message translates to:
  /// **'Send your changes first, then confirm.'**
  String get ixSendChangesFirst;

  /// A review was approved; the action runs. Replaces the buttons (provider-neutral).
  ///
  /// In en, this message translates to:
  /// **'Working on it…'**
  String get ixExecuting;

  /// Failed review without a provider reason.
  ///
  /// In en, this message translates to:
  /// **'It didn\'t go through.'**
  String get ixFailedGeneric;

  /// Closes a failed review to its chip (client-only).
  ///
  /// In en, this message translates to:
  /// **'Back to conversation'**
  String get ixBackToChat;

  /// Body of a review whose outcome is unknown.
  ///
  /// In en, this message translates to:
  /// **'We couldn\'t confirm whether it went through. Don\'t try again until it\'s checked.'**
  String get ixUnknownBody;

  /// Subtle notice: the revision on screen changed values (lines, totals, form, summary).
  ///
  /// In en, this message translates to:
  /// **'Review updated · check the new values'**
  String get ixValuesChanged;

  /// One-time notice (3 s) inside a list that replaced the previous list in the surface.
  ///
  /// In en, this message translates to:
  /// **'Replaced the previous list with this one'**
  String get ixListReplaced;

  /// Screen-reader label of Confirm during its arming hold (the visible label does not change).
  ///
  /// In en, this message translates to:
  /// **'Confirm getting ready'**
  String get ixConfirmArming;

  /// Banner in the interaction surface while the connection is down; nothing is answered.
  ///
  /// In en, this message translates to:
  /// **'Offline — actions come back when you\'re connected'**
  String get ixOffline;

  /// Pending interaction: the skeleton's title/meta and its screen-reader label.
  ///
  /// In en, this message translates to:
  /// **'Loading…'**
  String get ixSurfaceLoading;

  /// Pill on a form field the user changed and has not sent yet.
  ///
  /// In en, this message translates to:
  /// **'Edited'**
  String get ixEdited;

  /// Pill on a changed quantity/number field, with the presented value.
  ///
  /// In en, this message translates to:
  /// **'Edited: was {value}'**
  String ixEditedWas(String value);

  /// No description provided for @ixFilterHint.
  ///
  /// In en, this message translates to:
  /// **'Search in results'**
  String get ixFilterHint;

  /// No description provided for @ixFilterMatches.
  ///
  /// In en, this message translates to:
  /// **'Matches: {items}'**
  String ixFilterMatches(String items);

  /// No description provided for @ixFilterEmpty.
  ///
  /// In en, this message translates to:
  /// **'No results for “{query}”'**
  String ixFilterEmpty(String query);

  /// No description provided for @ixFilterClear.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get ixFilterClear;

  /// No description provided for @ixActivityNoResults.
  ///
  /// In en, this message translates to:
  /// **'No results'**
  String get ixActivityNoResults;

  /// No description provided for @ixActivityRetry.
  ///
  /// In en, this message translates to:
  /// **'Try again'**
  String get ixActivityRetry;

  /// No description provided for @ixUiDocument.
  ///
  /// In en, this message translates to:
  /// **'Panel'**
  String get ixUiDocument;

  /// No description provided for @ixVoiceOffUpdate.
  ///
  /// In en, this message translates to:
  /// **'This update needs a tap — voice confirmation is off'**
  String get ixVoiceOffUpdate;

  /// No description provided for @ixVoiceOffTap.
  ///
  /// In en, this message translates to:
  /// **'This needs a tap — voice confirmation is off'**
  String get ixVoiceOffTap;

  /// No description provided for @ixSayYesInCall.
  ///
  /// In en, this message translates to:
  /// **'Say “confirm” or “no”, or tap'**
  String get ixSayYesInCall;

  /// No description provided for @ixFormEditOnScreen.
  ///
  /// In en, this message translates to:
  /// **'Edit on the screen'**
  String get ixFormEditOnScreen;

  /// No description provided for @ixFormOpenInChat.
  ///
  /// In en, this message translates to:
  /// **'Open in chat'**
  String get ixFormOpenInChat;

  /// No description provided for @ixFromCall.
  ///
  /// In en, this message translates to:
  /// **'From the call'**
  String get ixFromCall;

  /// No description provided for @ixFromCallViewOnly.
  ///
  /// In en, this message translates to:
  /// **'From the call · view only'**
  String get ixFromCallViewOnly;

  /// No description provided for @ixViewOnlyAction.
  ///
  /// In en, this message translates to:
  /// **'View'**
  String get ixViewOnlyAction;

  /// No description provided for @callPillOpen.
  ///
  /// In en, this message translates to:
  /// **'Back to the call'**
  String get callPillOpen;

  /// No description provided for @callPillLabel.
  ///
  /// In en, this message translates to:
  /// **'Call · {time}'**
  String callPillLabel(String time);

  /// No description provided for @callControlLive.
  ///
  /// In en, this message translates to:
  /// **'Call in progress'**
  String get callControlLive;

  /// No description provided for @callControlAttention.
  ///
  /// In en, this message translates to:
  /// **'A request is waiting for you'**
  String get callControlAttention;

  /// No description provided for @callControlFailed.
  ///
  /// In en, this message translates to:
  /// **'The call was disconnected'**
  String get callControlFailed;

  /// No description provided for @callControlRetry.
  ///
  /// In en, this message translates to:
  /// **'Call again'**
  String get callControlRetry;

  /// No description provided for @callControlDismiss.
  ///
  /// In en, this message translates to:
  /// **'Dismiss'**
  String get callControlDismiss;

  /// No description provided for @callBlocksOpenConversation.
  ///
  /// In en, this message translates to:
  /// **'End the call to open another conversation.'**
  String get callBlocksOpenConversation;

  /// No description provided for @callBlocksNewConversation.
  ///
  /// In en, this message translates to:
  /// **'End the call to start a new conversation.'**
  String get callBlocksNewConversation;

  /// No description provided for @callBlocksDeleteConversation.
  ///
  /// In en, this message translates to:
  /// **'End the call to delete this conversation.'**
  String get callBlocksDeleteConversation;

  /// No description provided for @callBlocksDelete.
  ///
  /// In en, this message translates to:
  /// **'End the call to delete this data.'**
  String get callBlocksDelete;

  /// No description provided for @assistantBackToChat.
  ///
  /// In en, this message translates to:
  /// **'Chat'**
  String get assistantBackToChat;

  /// A review's collapsed lines (design "Review block").
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{+ 1 more item} other{+ {count} more items}}'**
  String ixMoreLines(int count);

  /// Divider in the history where the session ended.
  ///
  /// In en, this message translates to:
  /// **'Session ended · {time}'**
  String ixSessionEndedAt(String time);

  /// No description provided for @ixYesterdayAt.
  ///
  /// In en, this message translates to:
  /// **'Yesterday {time}'**
  String ixYesterdayAt(String time);

  /// No description provided for @ixRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove'**
  String get ixRemove;

  /// No description provided for @ixMoreActions.
  ///
  /// In en, this message translates to:
  /// **'More actions'**
  String get ixMoreActions;

  /// Composer hint and voice button label while a live call holds the microphone.
  ///
  /// In en, this message translates to:
  /// **'Mic is in use by the call'**
  String get composerMicBusy;

  /// No description provided for @vmRecord.
  ///
  /// In en, this message translates to:
  /// **'Record a voice message'**
  String get vmRecord;

  /// No description provided for @vmSlideToCancel.
  ///
  /// In en, this message translates to:
  /// **'Slide to cancel'**
  String get vmSlideToCancel;

  /// No description provided for @vmReleaseToCancel.
  ///
  /// In en, this message translates to:
  /// **'Release to cancel'**
  String get vmReleaseToCancel;

  /// No description provided for @vmLock.
  ///
  /// In en, this message translates to:
  /// **'Lock recording'**
  String get vmLock;

  /// No description provided for @vmStop.
  ///
  /// In en, this message translates to:
  /// **'Stop recording'**
  String get vmStop;

  /// No description provided for @vmSend.
  ///
  /// In en, this message translates to:
  /// **'Send voice message'**
  String get vmSend;

  /// No description provided for @vmDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete recording'**
  String get vmDelete;

  /// No description provided for @vmDeleted.
  ///
  /// In en, this message translates to:
  /// **'Recording deleted'**
  String get vmDeleted;

  /// No description provided for @vmUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get vmUndo;

  /// No description provided for @vmTooShort.
  ///
  /// In en, this message translates to:
  /// **'Too short — tap once to record'**
  String get vmTooShort;

  /// No description provided for @vmSecondsLeft.
  ///
  /// In en, this message translates to:
  /// **'{seconds} seconds left'**
  String vmSecondsLeft(int seconds);

  /// No description provided for @vmMicBlocked.
  ///
  /// In en, this message translates to:
  /// **'Microphone access is off'**
  String get vmMicBlocked;

  /// No description provided for @vmOpenSettings.
  ///
  /// In en, this message translates to:
  /// **'Settings'**
  String get vmOpenSettings;

  /// No description provided for @vmRecordFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t start the microphone'**
  String get vmRecordFailed;

  /// No description provided for @vmRecordingStatus.
  ///
  /// In en, this message translates to:
  /// **'Recording, {time}'**
  String vmRecordingStatus(String time);

  /// No description provided for @vmPreviewLabel.
  ///
  /// In en, this message translates to:
  /// **'Recording ready to send, {duration}'**
  String vmPreviewLabel(String duration);

  /// No description provided for @vmMessageLabel.
  ///
  /// In en, this message translates to:
  /// **'Voice message, {duration}'**
  String vmMessageLabel(String duration);

  /// No description provided for @vmPlay.
  ///
  /// In en, this message translates to:
  /// **'Play'**
  String get vmPlay;

  /// No description provided for @vmPause.
  ///
  /// In en, this message translates to:
  /// **'Pause'**
  String get vmPause;

  /// No description provided for @vmPausedAt.
  ///
  /// In en, this message translates to:
  /// **'Paused at {position}'**
  String vmPausedAt(String position);

  /// No description provided for @vmPosition.
  ///
  /// In en, this message translates to:
  /// **'Position'**
  String get vmPosition;

  /// No description provided for @vmSpeed.
  ///
  /// In en, this message translates to:
  /// **'Playback speed {speed}'**
  String vmSpeed(String speed);

  /// No description provided for @vmShowText.
  ///
  /// In en, this message translates to:
  /// **'Show text'**
  String get vmShowText;

  /// No description provided for @vmHideText.
  ///
  /// In en, this message translates to:
  /// **'Hide text'**
  String get vmHideText;

  /// No description provided for @vmTranscriptLabel.
  ///
  /// In en, this message translates to:
  /// **'Text · automatic'**
  String get vmTranscriptLabel;

  /// No description provided for @vmShowAll.
  ///
  /// In en, this message translates to:
  /// **'Show all'**
  String get vmShowAll;

  /// No description provided for @vmShowLess.
  ///
  /// In en, this message translates to:
  /// **'Show less'**
  String get vmShowLess;

  /// No description provided for @vmTranscribing.
  ///
  /// In en, this message translates to:
  /// **'Transcribing…'**
  String get vmTranscribing;

  /// No description provided for @vmUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading {percent}%'**
  String vmUploading(int percent);

  /// No description provided for @vmCancelUpload.
  ///
  /// In en, this message translates to:
  /// **'Cancel upload'**
  String get vmCancelUpload;

  /// No description provided for @vmWaitingNetwork.
  ///
  /// In en, this message translates to:
  /// **'Waiting for connection'**
  String get vmWaitingNetwork;

  /// No description provided for @vmSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get vmSending;

  /// No description provided for @vmSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get vmSent;

  /// No description provided for @vmNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get vmNotSent;

  /// No description provided for @vmTapToRetry.
  ///
  /// In en, this message translates to:
  /// **'Tap to retry'**
  String get vmTapToRetry;

  /// No description provided for @vmRetry.
  ///
  /// In en, this message translates to:
  /// **'Retry'**
  String get vmRetry;

  /// No description provided for @vmTranscriptFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t transcribe'**
  String get vmTranscriptFailed;

  /// No description provided for @vmTranscriptEmpty.
  ///
  /// In en, this message translates to:
  /// **'No speech heard — record again'**
  String get vmTranscriptEmpty;

  /// No description provided for @vmTranscriptUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Speech to text isn\'t available'**
  String get vmTranscriptUnavailable;

  /// No description provided for @vmAudioUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Audio unavailable'**
  String get vmAudioUnavailable;

  /// No description provided for @vmAudioFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t play the audio'**
  String get vmAudioFailed;

  /// No description provided for @vmTooLong.
  ///
  /// In en, this message translates to:
  /// **'Recording is too long'**
  String get vmTooLong;

  /// No description provided for @vmTooLarge.
  ///
  /// In en, this message translates to:
  /// **'Recording is too large'**
  String get vmTooLarge;

  /// No description provided for @vmFormatUnsupported.
  ///
  /// In en, this message translates to:
  /// **'Recording format isn\'t supported'**
  String get vmFormatUnsupported;

  /// No description provided for @vmUnavailable.
  ///
  /// In en, this message translates to:
  /// **'Voice messages aren\'t available now'**
  String get vmUnavailable;

  /// No description provided for @vmCopied.
  ///
  /// In en, this message translates to:
  /// **'Text copied'**
  String get vmCopied;

  /// No description provided for @vmCopy.
  ///
  /// In en, this message translates to:
  /// **'Copy text'**
  String get vmCopy;

  /// Why Play is disabled on a voice message or audio preview while a live call is active.
  ///
  /// In en, this message translates to:
  /// **'Not available during a call'**
  String get audioBusyInCall;

  /// No description provided for @ixDurationMinutes.
  ///
  /// In en, this message translates to:
  /// **'{n} min'**
  String ixDurationMinutes(int n);

  /// No description provided for @ixDurationHours.
  ///
  /// In en, this message translates to:
  /// **'{n} h'**
  String ixDurationHours(int n);

  /// No description provided for @ixDurationDays.
  ///
  /// In en, this message translates to:
  /// **'{n, plural, =1{1 day} other{{n} days}}'**
  String ixDurationDays(int n);

  /// Two parts of a duration, e.g. "2 h 30 min".
  ///
  /// In en, this message translates to:
  /// **'{a} {b}'**
  String ixDurationJoin(String a, String b);

  /// A typed rating, read by screen readers.
  ///
  /// In en, this message translates to:
  /// **'{value} of {max}'**
  String ixRatingOf(String value, String max);

  /// No description provided for @ixYes.
  ///
  /// In en, this message translates to:
  /// **'Yes'**
  String get ixYes;

  /// No description provided for @ixNo.
  ///
  /// In en, this message translates to:
  /// **'No'**
  String get ixNo;

  /// A price with its struck-through original price (screen readers).
  ///
  /// In en, this message translates to:
  /// **'{price}, was {original}'**
  String ixPriceWas(String price, String original);

  /// No description provided for @ixDiscountOff.
  ///
  /// In en, this message translates to:
  /// **'{percent}% off'**
  String ixDiscountOff(String percent);

  /// No description provided for @ixSelectedCount.
  ///
  /// In en, this message translates to:
  /// **'{count} selected'**
  String ixSelectedCount(String count);

  /// No description provided for @ixSelectedCountOf.
  ///
  /// In en, this message translates to:
  /// **'{count} of {max} selected'**
  String ixSelectedCountOf(String count, String max);

  /// No description provided for @ixSelectAtLeast.
  ///
  /// In en, this message translates to:
  /// **'Choose at least {min}'**
  String ixSelectAtLeast(String min);

  /// No description provided for @ixSelectRange.
  ///
  /// In en, this message translates to:
  /// **'Choose {min} to {max}'**
  String ixSelectRange(String min, String max);

  /// No description provided for @ixSelectUpTo.
  ///
  /// In en, this message translates to:
  /// **'Choose up to {max}'**
  String ixSelectUpTo(String max);

  /// No description provided for @ixSubmitWithCount.
  ///
  /// In en, this message translates to:
  /// **'{label} ({count})'**
  String ixSubmitWithCount(String label, String count);

  /// No description provided for @ixSubmitSelection.
  ///
  /// In en, this message translates to:
  /// **'Send selection'**
  String get ixSubmitSelection;

  /// No description provided for @ixShowMore.
  ///
  /// In en, this message translates to:
  /// **'Show more'**
  String get ixShowMore;

  /// No description provided for @ixShownOfTotal.
  ///
  /// In en, this message translates to:
  /// **'{shown} of {total}'**
  String ixShownOfTotal(String shown, String total);

  /// No description provided for @ixRateLimited.
  ///
  /// In en, this message translates to:
  /// **'Too many requests. Try again shortly.'**
  String get ixRateLimited;

  /// No description provided for @ixInvokeNothing.
  ///
  /// In en, this message translates to:
  /// **'Nothing to show for this.'**
  String get ixInvokeNothing;

  /// No description provided for @ixBackToList.
  ///
  /// In en, this message translates to:
  /// **'Back to the list'**
  String get ixBackToList;

  /// No description provided for @ixSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get ixSent;

  /// No description provided for @ixIssuedOn.
  ///
  /// In en, this message translates to:
  /// **'Issued {date}'**
  String ixIssuedOn(String date);

  /// No description provided for @entityActive.
  ///
  /// In en, this message translates to:
  /// **'Active'**
  String get entityActive;

  /// No description provided for @entityFinal.
  ///
  /// In en, this message translates to:
  /// **'Final'**
  String get entityFinal;

  /// No description provided for @entityUpdated.
  ///
  /// In en, this message translates to:
  /// **'Last update {time}'**
  String entityUpdated(String time);

  /// No description provided for @entityEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier status: {status} · {time}'**
  String entityEarlier(String status, String time);

  /// No description provided for @entityShowDetails.
  ///
  /// In en, this message translates to:
  /// **'Show details'**
  String get entityShowDetails;

  /// No description provided for @entityHideDetails.
  ///
  /// In en, this message translates to:
  /// **'Hide details'**
  String get entityHideDetails;

  /// No description provided for @entityNotLive.
  ///
  /// In en, this message translates to:
  /// **'Status as of the last check, not live'**
  String get entityNotLive;

  /// No description provided for @connectionLost.
  ///
  /// In en, this message translates to:
  /// **'Lost the connection to the conversation.'**
  String get connectionLost;

  /// No description provided for @listTitle.
  ///
  /// In en, this message translates to:
  /// **'Conversations'**
  String get listTitle;

  /// No description provided for @listSearchHint.
  ///
  /// In en, this message translates to:
  /// **'Search conversations'**
  String get listSearchHint;

  /// No description provided for @listYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get listYesterday;

  /// No description provided for @listMore.
  ///
  /// In en, this message translates to:
  /// **'Options'**
  String get listMore;

  /// No description provided for @listDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get listDelete;

  /// No description provided for @listRenameSave.
  ///
  /// In en, this message translates to:
  /// **'Save'**
  String get listRenameSave;

  /// No description provided for @listNoMatches.
  ///
  /// In en, this message translates to:
  /// **'No conversations match your search.'**
  String get listNoMatches;

  /// No description provided for @listEmptyBody.
  ///
  /// In en, this message translates to:
  /// **'Start a conversation and tell AMEER what you need.'**
  String get listEmptyBody;

  /// No description provided for @listOffline.
  ///
  /// In en, this message translates to:
  /// **'No connection. You\'re seeing the last saved copy.'**
  String get listOffline;

  /// No description provided for @listEmptyTitle.
  ///
  /// In en, this message translates to:
  /// **'No conversations yet'**
  String get listEmptyTitle;

  /// No description provided for @composerTalk.
  ///
  /// In en, this message translates to:
  /// **'Talk live'**
  String get composerTalk;

  /// No description provided for @headerOffline.
  ///
  /// In en, this message translates to:
  /// **'Offline'**
  String get headerOffline;

  /// No description provided for @headerEnded.
  ///
  /// In en, this message translates to:
  /// **'Session ended'**
  String get headerEnded;

  /// No description provided for @attachTakePhotoSub.
  ///
  /// In en, this message translates to:
  /// **'Camera'**
  String get attachTakePhotoSub;

  /// No description provided for @attachChooseImageSub.
  ///
  /// In en, this message translates to:
  /// **'Photos on your device'**
  String get attachChooseImageSub;

  /// No description provided for @attachChooseFileSub.
  ///
  /// In en, this message translates to:
  /// **'PDF or a document'**
  String get attachChooseFileSub;

  /// No description provided for @attachShareLocationSub.
  ///
  /// In en, this message translates to:
  /// **'So the assistant knows where to deliver'**
  String get attachShareLocationSub;

  /// No description provided for @permissionLocationTitle.
  ///
  /// In en, this message translates to:
  /// **'We need your location for delivery'**
  String get permissionLocationTitle;

  /// No description provided for @permissionLocationBody.
  ///
  /// In en, this message translates to:
  /// **'Used only to find nearby restaurants and set the delivery address.'**
  String get permissionLocationBody;

  /// No description provided for @permissionCameraTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow the camera'**
  String get permissionCameraTitle;

  /// No description provided for @permissionCameraBody.
  ///
  /// In en, this message translates to:
  /// **'Used only to take a photo you send in the conversation.'**
  String get permissionCameraBody;

  /// No description provided for @permissionNotificationsTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow notifications'**
  String get permissionNotificationsTitle;

  /// No description provided for @permissionNotificationsBody.
  ///
  /// In en, this message translates to:
  /// **'Updates about your orders, even when the app is closed.'**
  String get permissionNotificationsBody;

  /// No description provided for @permissionBluetoothTitle.
  ///
  /// In en, this message translates to:
  /// **'Allow Bluetooth audio'**
  String get permissionBluetoothTitle;

  /// No description provided for @permissionBluetoothBody.
  ///
  /// In en, this message translates to:
  /// **'Used to talk through your headset during a call.'**
  String get permissionBluetoothBody;

  /// No description provided for @chatTodayAt.
  ///
  /// In en, this message translates to:
  /// **'Today · {time}'**
  String chatTodayAt(String time);

  /// No description provided for @ixHighRiskAmount.
  ///
  /// In en, this message translates to:
  /// **'Large amount: {amount}. Please review it carefully before you confirm.'**
  String ixHighRiskAmount(String amount);

  /// No description provided for @ixConfirmArmingNote.
  ///
  /// In en, this message translates to:
  /// **'The button turns on in a moment, so it isn\'t tapped by mistake.'**
  String get ixConfirmArmingNote;

  /// No description provided for @ixListExpired.
  ///
  /// In en, this message translates to:
  /// **'This list has expired'**
  String get ixListExpired;

  /// No description provided for @draftRemove.
  ///
  /// In en, this message translates to:
  /// **'Remove {name}'**
  String draftRemove(String name);

  /// No description provided for @draftUploading.
  ///
  /// In en, this message translates to:
  /// **'Uploading {percent}%'**
  String draftUploading(int percent);

  /// No description provided for @draftReady.
  ///
  /// In en, this message translates to:
  /// **'Ready to send'**
  String get draftReady;

  /// No description provided for @draftUploaded.
  ///
  /// In en, this message translates to:
  /// **'Uploaded'**
  String get draftUploaded;

  /// No description provided for @draftFailed.
  ///
  /// In en, this message translates to:
  /// **'Not uploaded'**
  String get draftFailed;

  /// No description provided for @draftTooMany.
  ///
  /// In en, this message translates to:
  /// **'You can attach up to {count} files to one message.'**
  String draftTooMany(int count);

  /// No description provided for @draftTooLarge.
  ///
  /// In en, this message translates to:
  /// **'{name} is larger than {size}.'**
  String draftTooLarge(String name, String size);

  /// No description provided for @draftTotalTooLarge.
  ///
  /// In en, this message translates to:
  /// **'{name} wasn\'t added: the files together would exceed {size}.'**
  String draftTotalTooLarge(String name, String size);

  /// No description provided for @draftUnsupported.
  ///
  /// In en, this message translates to:
  /// **'{name} isn\'t a supported type. Choose a PDF, PNG or JPEG.'**
  String draftUnsupported(String name);

  /// No description provided for @draftHeic.
  ///
  /// In en, this message translates to:
  /// **'{name} is a HEIC photo this phone can\'t convert. Choose a JPEG or PNG.'**
  String draftHeic(String name);

  /// No description provided for @draftUnreadable.
  ///
  /// In en, this message translates to:
  /// **'{name} couldn\'t be read.'**
  String draftUnreadable(String name);

  /// No description provided for @draftNeedsText.
  ///
  /// In en, this message translates to:
  /// **'Write a message to send with the files.'**
  String get draftNeedsText;

  /// No description provided for @draftSendFailed.
  ///
  /// In en, this message translates to:
  /// **'The files weren\'t sent. Your message is kept; tap Retry.'**
  String get draftSendFailed;

  /// No description provided for @draftBusy.
  ///
  /// In en, this message translates to:
  /// **'Wait until the files finish uploading.'**
  String get draftBusy;

  /// No description provided for @draftTakePhotoSub.
  ///
  /// In en, this message translates to:
  /// **'A photo of a page or a report'**
  String get draftTakePhotoSub;

  /// No description provided for @draftDocumentsSub.
  ///
  /// In en, this message translates to:
  /// **'PDF, PNG or JPEG, up to {count} files'**
  String draftDocumentsSub(int count);

  /// No description provided for @draftPhotosSub.
  ///
  /// In en, this message translates to:
  /// **'Choose up to {count} photos'**
  String draftPhotosSub(int count);

  /// No description provided for @draftFilesLabel.
  ///
  /// In en, this message translates to:
  /// **'Attached files'**
  String get draftFilesLabel;

  /// No description provided for @draftPickFailed.
  ///
  /// In en, this message translates to:
  /// **'Couldn\'t open the picker. Try again.'**
  String get draftPickFailed;

  /// No description provided for @chatsToday.
  ///
  /// In en, this message translates to:
  /// **'Today'**
  String get chatsToday;

  /// No description provided for @chatsYesterday.
  ///
  /// In en, this message translates to:
  /// **'Yesterday'**
  String get chatsYesterday;

  /// No description provided for @chatsThisWeek.
  ///
  /// In en, this message translates to:
  /// **'This week'**
  String get chatsThisWeek;

  /// No description provided for @chatsEarlier.
  ///
  /// In en, this message translates to:
  /// **'Earlier'**
  String get chatsEarlier;

  /// No description provided for @chatsFilterAll.
  ///
  /// In en, this message translates to:
  /// **'All'**
  String get chatsFilterAll;

  /// No description provided for @chatsFilterOrders.
  ///
  /// In en, this message translates to:
  /// **'Orders'**
  String get chatsFilterOrders;

  /// No description provided for @chatsFilterBookings.
  ///
  /// In en, this message translates to:
  /// **'Bookings'**
  String get chatsFilterBookings;

  /// No description provided for @chatsFilterCalls.
  ///
  /// In en, this message translates to:
  /// **'Calls'**
  String get chatsFilterCalls;

  /// No description provided for @chatsSpeakerAssistant.
  ///
  /// In en, this message translates to:
  /// **'Assistant'**
  String get chatsSpeakerAssistant;

  /// No description provided for @chatsSpeakerYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get chatsSpeakerYou;

  /// No description provided for @chatsUnread.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 unread message} other{{count} unread messages}}'**
  String chatsUnread(int count);

  /// No description provided for @chatsResults.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 result} other{{count} results}}'**
  String chatsResults(int count);

  /// No description provided for @chatsRenameTitle.
  ///
  /// In en, this message translates to:
  /// **'Rename conversation'**
  String get chatsRenameTitle;

  /// No description provided for @chatsRenameLabel.
  ///
  /// In en, this message translates to:
  /// **'Name'**
  String get chatsRenameLabel;

  /// No description provided for @chatsClearSearch.
  ///
  /// In en, this message translates to:
  /// **'Clear search'**
  String get chatsClearSearch;

  /// No description provided for @chatsDeleted.
  ///
  /// In en, this message translates to:
  /// **'Conversation deleted'**
  String get chatsDeleted;

  /// No description provided for @chatsUndo.
  ///
  /// In en, this message translates to:
  /// **'Undo'**
  String get chatsUndo;

  /// No description provided for @mediaYou.
  ///
  /// In en, this message translates to:
  /// **'You'**
  String get mediaYou;

  /// No description provided for @mediaResend.
  ///
  /// In en, this message translates to:
  /// **'Resend'**
  String get mediaResend;

  /// No description provided for @mediaOpen.
  ///
  /// In en, this message translates to:
  /// **'Open'**
  String get mediaOpen;

  /// No description provided for @mediaPhoto.
  ///
  /// In en, this message translates to:
  /// **'Photo'**
  String get mediaPhoto;

  /// No description provided for @mediaClose.
  ///
  /// In en, this message translates to:
  /// **'Close'**
  String get mediaClose;

  /// No description provided for @mediaPhotos.
  ///
  /// In en, this message translates to:
  /// **'{count} photos'**
  String mediaPhotos(int count);

  /// No description provided for @mediaMorePhotos.
  ///
  /// In en, this message translates to:
  /// **'{count} more photos'**
  String mediaMorePhotos(int count);

  /// No description provided for @mediaCounter.
  ///
  /// In en, this message translates to:
  /// **'Photo {index} of {total}'**
  String mediaCounter(int index, int total);

  /// No description provided for @turnSent.
  ///
  /// In en, this message translates to:
  /// **'Sent'**
  String get turnSent;

  /// No description provided for @turnSending.
  ///
  /// In en, this message translates to:
  /// **'Sending'**
  String get turnSending;

  /// No description provided for @turnQueued.
  ///
  /// In en, this message translates to:
  /// **'Sends when you\'re back online'**
  String get turnQueued;

  /// No description provided for @messageNotSent.
  ///
  /// In en, this message translates to:
  /// **'Not sent'**
  String get messageNotSent;

  /// No description provided for @messageResend.
  ///
  /// In en, this message translates to:
  /// **'Resend'**
  String get messageResend;

  /// No description provided for @messageDelete.
  ///
  /// In en, this message translates to:
  /// **'Delete'**
  String get messageDelete;

  /// No description provided for @jumpNewMessages.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 new message} other{{count} new messages}}'**
  String jumpNewMessages(int count);

  /// No description provided for @messageEditResend.
  ///
  /// In en, this message translates to:
  /// **'Edit and resend'**
  String get messageEditResend;

  /// No description provided for @messageDeleteForMe.
  ///
  /// In en, this message translates to:
  /// **'Delete for me'**
  String get messageDeleteForMe;

  /// Who asks (PROPOSED question card): the assistant's or the service's name.
  ///
  /// In en, this message translates to:
  /// **'Question from {name}'**
  String questionFrom(String name);

  /// Asker: the assistant, when the host gave no name.
  ///
  /// In en, this message translates to:
  /// **'A question for you'**
  String get questionFromAssistant;

  /// Asker: a tool without a name.
  ///
  /// In en, this message translates to:
  /// **'A question from a service'**
  String get questionFromService;

  /// Title of a group of questions without its own title.
  ///
  /// In en, this message translates to:
  /// **'{count, plural, =1{1 question} other{{count} questions}}'**
  String questionCount(int count);

  /// A group's progress line.
  ///
  /// In en, this message translates to:
  /// **'{answered} of {total} answered'**
  String questionProgress(String answered, String total);

  /// No description provided for @questionRequired.
  ///
  /// In en, this message translates to:
  /// **'Required'**
  String get questionRequired;

  /// No description provided for @questionOptional.
  ///
  /// In en, this message translates to:
  /// **'Optional'**
  String get questionOptional;

  /// No description provided for @questionSend.
  ///
  /// In en, this message translates to:
  /// **'Send answer'**
  String get questionSend;

  /// No description provided for @questionSendAll.
  ///
  /// In en, this message translates to:
  /// **'Send answers'**
  String get questionSendAll;

  /// No description provided for @questionSkip.
  ///
  /// In en, this message translates to:
  /// **'Skip'**
  String get questionSkip;

  /// No description provided for @questionTypeHint.
  ///
  /// In en, this message translates to:
  /// **'Or type your answer in the chat'**
  String get questionTypeHint;

  /// No description provided for @questionDraftKept.
  ///
  /// In en, this message translates to:
  /// **'Your answers are saved'**
  String get questionDraftKept;

  /// No description provided for @questionSending.
  ///
  /// In en, this message translates to:
  /// **'Sending…'**
  String get questionSending;

  /// No description provided for @questionAnswered.
  ///
  /// In en, this message translates to:
  /// **'Answered'**
  String get questionAnswered;

  /// No description provided for @questionByVoice.
  ///
  /// In en, this message translates to:
  /// **'By voice'**
  String get questionByVoice;

  /// No description provided for @questionSkipped.
  ///
  /// In en, this message translates to:
  /// **'Skipped'**
  String get questionSkipped;

  /// No description provided for @questionExpired.
  ///
  /// In en, this message translates to:
  /// **'Timed out'**
  String get questionExpired;

  /// No description provided for @questionCancelled.
  ///
  /// In en, this message translates to:
  /// **'Cancelled'**
  String get questionCancelled;

  /// No description provided for @questionReplaced.
  ///
  /// In en, this message translates to:
  /// **'Replaced'**
  String get questionReplaced;

  /// No description provided for @questionUpdated.
  ///
  /// In en, this message translates to:
  /// **'The question was updated. Answer the new version.'**
  String get questionUpdated;

  /// A choice the service no longer offers.
  ///
  /// In en, this message translates to:
  /// **'“{label}” is no longer available. Choose another.'**
  String questionChoiceGone(String label);

  /// The strip above the composer; the question's label follows it.
  ///
  /// In en, this message translates to:
  /// **'A question is waiting for your answer'**
  String get questionWaiting;

  /// No description provided for @questionGoTo.
  ///
  /// In en, this message translates to:
  /// **'Go to the question'**
  String get questionGoTo;

  /// The composer's bar while it is tied to a question.
  ///
  /// In en, this message translates to:
  /// **'Answer to a question'**
  String get questionReplyTo;

  /// No description provided for @questionUntie.
  ///
  /// In en, this message translates to:
  /// **'Cancel the answer'**
  String get questionUntie;

  /// No description provided for @questionViewOnly.
  ///
  /// In en, this message translates to:
  /// **'View only'**
  String get questionViewOnly;

  /// In a call, above numbered choices.
  ///
  /// In en, this message translates to:
  /// **'Say the number or the name, or tap'**
  String get questionSayChoice;

  /// Screen reader: a numbered choice in a call.
  ///
  /// In en, this message translates to:
  /// **'Choice {number}'**
  String questionChoiceNumber(String number);
}

class _NexaLocalizationsDelegate
    extends LocalizationsDelegate<NexaLocalizations> {
  const _NexaLocalizationsDelegate();

  @override
  Future<NexaLocalizations> load(Locale locale) {
    return SynchronousFuture<NexaLocalizations>(
      lookupNexaLocalizations(locale),
    );
  }

  @override
  bool isSupported(Locale locale) =>
      <String>['ar', 'en'].contains(locale.languageCode);

  @override
  bool shouldReload(_NexaLocalizationsDelegate old) => false;
}

NexaLocalizations lookupNexaLocalizations(Locale locale) {
  // Lookup logic when only language code is specified.
  switch (locale.languageCode) {
    case 'ar':
      return NexaLocalizationsAr();
    case 'en':
      return NexaLocalizationsEn();
  }

  throw FlutterError(
    'NexaLocalizations.delegate failed to load unsupported locale "$locale". This is likely '
    'an issue with the localizations generation tool. Please file an issue '
    'on GitHub with a reproducible sample app and the gen-l10n configuration '
    'that was used.',
  );
}
