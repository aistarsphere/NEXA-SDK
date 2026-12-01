// AMEER's Iraqi wording of the SDK's built-in Arabic (audit UI-07): the SDK
// ships Modern Standard Arabic, the app overrides a fixed list of keys.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/brand/ameer_sdk_strings.dart';
import 'package:nexa_example/dev/voice_messages_preview/voice_messages_preview_page.dart';
import 'package:nexa_example/main.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// One reader per overridden key. A key removed from (or renamed in) the
/// SDK's generated class stops this file from compiling.
final _readers = <String, String Function(NexaLocalizations l)>{
  'voiceUnavailable': (l) => l.voiceUnavailable,
  'cameraOn': (l) => l.cameraOn,
  'ixRestoredNotice': (l) => l.ixRestoredNotice,
  'ixSendChangesFirst': (l) => l.ixSendChangesFirst,
  'ixExecuting': (l) => l.ixExecuting,
  'ixFailedGeneric': (l) => l.ixFailedGeneric,
  'ixUnknownBody': (l) => l.ixUnknownBody,
  'ixListReplaced': (l) => l.ixListReplaced,
  'ixOffline': (l) => l.ixOffline,
  'ixFilterEmpty': (l) => l.ixFilterEmpty('zz'),
  'ixActivityNoResults': (l) => l.ixActivityNoResults,
  'ixActivityRetry': (l) => l.ixActivityRetry,
  'ixFormOpenInChat': (l) => l.ixFormOpenInChat,
  'composerMicBusy': (l) => l.composerMicBusy,
  'vmStop': (l) => l.vmStop,
  'vmDeleted': (l) => l.vmDeleted,
  'vmSecondsLeft': (l) => l.vmSecondsLeft(3),
  'vmMicBlocked': (l) => l.vmMicBlocked,
  'vmRecordFailed': (l) => l.vmRecordFailed,
  'vmRecordingStatus': (l) => l.vmRecordingStatus('0:03'),
  'vmSent': (l) => l.vmSent,
  'vmNotSent': (l) => l.vmNotSent,
  'vmTranscriptEmpty': (l) => l.vmTranscriptEmpty,
  'vmAudioFailed': (l) => l.vmAudioFailed,
  'vmUnavailable': (l) => l.vmUnavailable,
  'vmCopied': (l) => l.vmCopied,
  'retry': (l) => l.retry,
  'connecting': (l) => l.connecting,
  'thinking': (l) => l.thinking,
  'messageFailed': (l) => l.messageFailed,
  'sessionEnded': (l) => l.sessionEnded,
  'sessionEndedQuota': (l) => l.sessionEndedQuota,
  'sessionError': (l) => l.sessionError,
  'offline': (l) => l.offline,
  'quotaWarning': (l) => l.quotaWarning(3),
  'toolRunning': (l) => l.toolRunning,
  'toolFailed': (l) => l.toolFailed,
  'toolCancelled': (l) => l.toolCancelled,
  'openNow': (l) => l.openNow,
  'permissionMicrophoneTitle': (l) => l.permissionMicrophoneTitle,
  'permissionMicrophoneBody': (l) => l.permissionMicrophoneBody,
  'permissionDeny': (l) => l.permissionDeny,
  'reconnecting': (l) => l.reconnecting,
  'authError': (l) => l.authError,
  'sessionExpired': (l) => l.sessionExpired,
  'rateLimited': (l) => l.rateLimited,
  'semanticsMessageFailed': (l) => l.semanticsMessageFailed,
  'chatEmptyTitle': (l) => l.chatEmptyTitle,
  'chatEmptyBody': (l) => l.chatEmptyBody,
  'messageCopied': (l) => l.messageCopied,
  'assistantStartVoice': (l) => l.assistantStartVoice,
  'assistantHomeBody': (l) => l.assistantHomeBody,
  'voiceRetry': (l) => l.voiceRetry,
  'voiceStateConnecting': (l) => l.voiceStateConnecting,
  'voiceStateListening': (l) => l.voiceStateListening,
  'voiceStateUserSpeaking': (l) => l.voiceStateUserSpeaking,
  'voiceStateThinking': (l) => l.voiceStateThinking,
  'voiceStateAiSpeaking': (l) => l.voiceStateAiSpeaking,
  'voiceStateBargeIn': (l) => l.voiceStateBargeIn,
  'voiceReconnected': (l) => l.voiceReconnected,
  'voiceAgentIssue': (l) => l.voiceAgentIssue,
  'voiceStateReconnecting': (l) => l.voiceStateReconnecting,
  'voiceStateModelBusy': (l) => l.voiceStateModelBusy,
  'voiceStateMicrophoneDenied': (l) => l.voiceStateMicrophoneDenied,
  'voiceStateQuotaExceeded': (l) => l.voiceStateQuotaExceeded,
  'voiceStateEnded': (l) => l.voiceStateEnded,
  'voiceTranscriptYou': (l) => l.voiceTranscriptYou,
  'voiceAgentWaiting': (l) => l.voiceAgentWaiting,
  'semanticsMuteButton': (l) => l.semanticsMuteButton,
  'semanticsUnmuteButton': (l) => l.semanticsUnmuteButton,
  'voiceHintIdle': (l) => l.voiceHintIdle,
  'voiceHintListening': (l) => l.voiceHintListening,
  'voiceHintUserSpeaking': (l) => l.voiceHintUserSpeaking,
  'voiceHintTranscribing': (l) => l.voiceHintTranscribing,
  'voiceHintAiSpeaking': (l) => l.voiceHintAiSpeaking,
  'voiceHintBargeIn': (l) => l.voiceHintBargeIn,
  'voiceHintMuted': (l) => l.voiceHintMuted,
  'voiceHintWeakNetwork': (l) => l.voiceHintWeakNetwork,
  'voiceHintDisconnected': (l) => l.voiceHintDisconnected,
  'voiceHintReconnecting': (l) => l.voiceHintReconnecting,
  'voiceHintModelBusy': (l) => l.voiceHintModelBusy,
  'voiceHintMicrophoneDenied': (l) => l.voiceHintMicrophoneDenied,
  'voiceHintQuotaExceeded': (l) => l.voiceHintQuotaExceeded,
  'voiceCaptionsEmpty': (l) => l.voiceCaptionsEmpty,
  'voiceFlagMuted': (l) => l.voiceFlagMuted,
  'voiceResume': (l) => l.voiceResume,
  'voiceNoticeReplyFailed': (l) => l.voiceNoticeReplyFailed,
  'audioBusyInCall': (l) => l.audioBusyInCall,
  'cameraExplain': (l) => l.cameraExplain,
  'cameraDenied': (l) => l.cameraDenied,
  'cameraUnavailable': (l) => l.cameraUnavailable,
  'cameraError': (l) => l.cameraError,
  'toolNotNow': (l) => l.toolNotNow,
  'locationApproveBody': (l) => l.locationApproveBody,
  'cameraApproveBody': (l) => l.cameraApproveBody,
  'locationWorking': (l) => l.locationWorking,
  'locationDenied': (l) => l.locationDenied,
  'locationTimeout': (l) => l.locationTimeout,
  'locationFailed': (l) => l.locationFailed,
  'toolDeclined': (l) => l.toolDeclined,
  'attachmentUploading': (l) => l.attachmentUploading,
  'attachmentFailed': (l) => l.attachmentFailed,
  'attachmentCancelled': (l) => l.attachmentCancelled,
  'toolStateCancelled': (l) => l.toolStateCancelled,
  'toolLocationApproval': (l) => l.toolLocationApproval,
  'toolCameraApproval': (l) => l.toolCameraApproval,
  'toolDenied': (l) => l.toolDenied,
  'toolUnavailable': (l) => l.toolUnavailable,
  'toolError': (l) => l.toolError,
  'toolApprovalPersonal': (l) => l.toolApprovalPersonal('zz'),
  'toolApprovalExternal': (l) => l.toolApprovalExternal('zz'),
  'toolWorking': (l) => l.toolWorking,
  'panelWorking': (l) => l.panelWorking,
  'tcNotNow': (l) => l.tcNotNow,
  'tcRunning': (l) => l.tcRunning,
  'tcSending': (l) => l.tcSending,
  'tcFailed': (l) => l.tcFailed,
  'tcExpired': (l) => l.tcExpired,
  'tcCancelled': (l) => l.tcCancelled,
  'tcJobStarted': (l) => l.tcJobStarted,
  'tcRateLimited': (l) => l.tcRateLimited,
  'tcGpuBusy': (l) => l.tcGpuBusy,
  'tcTryAgain': (l) => l.tcTryAgain,
  'tcCouldNotRun': (l) => l.tcCouldNotRun,
  'tcAssetDeleted': (l) => l.tcAssetDeleted,
  'tcDeleteAssetBody': (l) => l.tcDeleteAssetBody,
  'tcDeleteFailed': (l) => l.tcDeleteFailed,
  'duiLoading': (l) => l.duiLoading,
  'duiEmpty': (l) => l.duiEmpty,
  'duiError': (l) => l.duiError,
  'duiConfirmBody': (l) => l.duiConfirmBody,
  'duiStepCancelled': (l) => l.duiStepCancelled,
  'duiNotDelivered': (l) => l.duiNotDelivered,
  'placesLoading': (l) => l.placesLoading,
  'placesEmpty': (l) => l.placesEmpty,
  'placesLocationDenied': (l) => l.placesLocationDenied,
  'placesError': (l) => l.placesError,
  'placesOpenNow': (l) => l.placesOpenNow,
  'directionsFailed': (l) => l.directionsFailed,
  'historyEmpty': (l) => l.historyEmpty,
  'listEmpty': (l) => l.listEmpty,
  'historyLoadFailed': (l) => l.historyLoadFailed,
  'deletionWorking': (l) => l.deletionWorking,
  'scopeNoteAllConversations': (l) => l.scopeNoteAllConversations,
  'deletionLocalDone': (l) => l.deletionLocalDone,
  'deletionServerUnavailable': (l) => l.deletionServerUnavailable,
  'deletionConfirmed': (l) => l.deletionConfirmed,
  'deletionPartial': (l) => l.deletionPartial(3),
  'deletionServerFailed': (l) => l.deletionServerFailed,
  'deletionRetry': (l) => l.deletionRetry,
  'ixTapToConfirm': (l) => l.ixTapToConfirm,
  'ixSayYes': (l) => l.ixSayYes,
  'ixHighRisk': (l) => l.ixHighRisk,
  'ixStateFailed': (l) => l.ixStateFailed,
  'ixStateOutcomeUnknown': (l) => l.ixStateOutcomeUnknown,
  'ixStateRejected': (l) => l.ixStateRejected,
  'ixStateCancelled': (l) => l.ixStateCancelled,
  'ixReviewUpdated': (l) => l.ixReviewUpdated,
  'ixSendFailed': (l) => l.ixSendFailed,
  'ixBusyRetry': (l) => l.ixBusyRetry,
  'ixRetry': (l) => l.ixRetry,
  'ixFixFields': (l) => l.ixFixFields,
  'ixChecking': (l) => l.ixChecking,
  'ixActivityFailed': (l) => l.ixActivityFailed('zz'),
  'ixVoiceSayHint': (l) => l.ixVoiceSayHint,
  'ixSurfaceLoading': (l) => l.ixSurfaceLoading,
  'ixSayYesInCall': (l) => l.ixSayYesInCall,
  'vmTooShort': (l) => l.vmTooShort,
  'vmWaitingNetwork': (l) => l.vmWaitingNetwork,
  'vmTapToRetry': (l) => l.vmTapToRetry,
  'vmRetry': (l) => l.vmRetry,
  'vmTranscriptFailed': (l) => l.vmTranscriptFailed,
  'vmTranscriptUnavailable': (l) => l.vmTranscriptUnavailable,
  'vmAudioUnavailable': (l) => l.vmAudioUnavailable,
  'audioFailed': (l) => l.audioFailed,
  'recMicDenied': (l) => l.recMicDenied,
  'voiceSwitching': (l) => l.voiceSwitching,
  'panelOpenToContinue': (l) => l.panelOpenToContinue,
  'toolStateUnavailable': (l) => l.toolStateUnavailable,
  'tcUnavailable': (l) => l.tcUnavailable('zz'),
  'tcGpuBlocked': (l) => l.tcGpuBlocked,
  'duiPartial': (l) => l.duiPartial,
  'duiDisabled': (l) => l.duiDisabled,
  'ixIssueOptionDisabled': (l) => l.ixIssueOptionDisabled,
};

final class _Port implements NexaVoiceRecorderPort {
  @override
  Future<bool> requestPermission() async => true;
  @override
  Future<void> start() async {}
  @override
  Stream<double> get level => const Stream.empty();
  @override
  Future<VoiceRecording?> stop({required Duration max}) async =>
      const VoiceRecording(
        path: '/stub/take.wav',
        duration: Duration(seconds: 4),
        sizeBytes: 128044,
        peaks: [0.2, 1, 0.4],
      );
  @override
  Future<void> cancel() async {}
  @override
  Future<VoiceRecording?> loadDraft(String key) async => null;
  @override
  Future<void> saveDraft(String key, VoiceRecording? draft) async {}
  @override
  Future<void> delete(VoiceRecording recording) async {}
  @override
  Future<void> dispose() async {}
}

void main() {
  group('override list', () {
    final ameer = AmeerNexaLocalizationsAr();
    final sdk = NexaLocalizationsAr();

    test('is not empty and is exactly the keys the class replaces', () {
      expect(AmeerNexaLocalizationsAr.overriddenKeys, isNotEmpty);
      expect(
        AmeerNexaLocalizationsAr.overriddenKeys.toSet(),
        _readers.keys.toSet(),
      );
      expect(
        AmeerNexaLocalizationsAr.overriddenKeys.toSet().length,
        AmeerNexaLocalizationsAr.overriddenKeys.length,
      );
    });

    test('every listed key really differs from the SDK text', () {
      for (final e in _readers.entries) {
        expect(e.value(ameer), isNot(e.value(sdk)), reason: e.key);
        expect(e.value(ameer), isNotEmpty, reason: e.key);
      }
    });

    test('placeholders survive the override', () {
      expect(ameer.ixFilterEmpty('zz'), contains('«zz»'));
      expect(ameer.vmSecondsLeft(7), contains('7'));
      expect(ameer.vmRecordingStatus('0:03'), endsWith('0:03'));
    });

    test('keys that are not listed stay the SDK text', () {
      expect(ameer.composerHint, sdk.composerHint);
      expect(ameer.send, sdk.send);
      expect(ameer.voiceEnd, sdk.voiceEnd);
      expect(ameer.localeName, 'ar');
    });

    test('glossary: one word per idea in every overridden text', () {
      // Retry is "جرّب" (never "حاول" / "إعادة"), the microphone is
      // "المايك", now is "هسه", not available is "مو متوفر".
      for (final key in const [
        'retry',
        'voiceRetry',
        'ixRetry',
        'ixActivityRetry',
        'deletionRetry',
        'vmRetry',
        'vmTapToRetry',
      ]) {
        expect(_readers[key]!(ameer), contains('جرّب'), reason: key);
      }
      for (final e in _readers.entries) {
        final text = e.value(ameer);
        for (final word in const [
          'حاول',
          'الميكروفون',
          'الآن',
          'غير متاح',
          'تعذّر',
          'ما في ',
        ]) {
          expect(text, isNot(contains(word)), reason: '${e.key}: $word');
        }
      }
      expect(ameer.voiceHintDisconnected, contains('«${ameer.voiceRetry}»'));
      expect(ameer.cameraExplain, contains('«${ameer.cameraUsePhoto}»'));
      expect(ameer.ixTapToConfirm, contains('«${ameer.ixConfirm}»'));
    });

    test('the delegate covers Arabic only', () {
      const delegate = AmeerSdkStringsDelegate();
      expect(delegate.isSupported(const Locale('ar')), isTrue);
      expect(delegate.isSupported(const Locale('ar', 'IQ')), isTrue);
      expect(delegate.isSupported(const Locale('en')), isFalse);
      expect(ameerLocalizationsDelegates.first, isA<AmeerSdkStringsDelegate>());
      expect(ameerLocalizationsDelegates, containsAll(NexaLocale.delegates));
    });
  });

  group('in the SDK widgets (voice message that fails to upload)', () {
    Future<void> failedUpload(
      WidgetTester tester,
      List<LocalizationsDelegate<Object>> delegates,
    ) async {
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: delegates,
          home: const VoiceMessagesPreviewPage(
            recorder: _Port.new,
            step: Duration(milliseconds: 100),
          ),
        ),
      );
      await tester.pump();
      final chip = find.byKey(const Key('vm_preview_uploadFails'));
      await tester.ensureVisible(chip);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.tap(chip);
      await tester.pump();
      await tester.tap(find.byKey(const Key('nexa_composer_mic')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      await tester.tap(find.byKey(const Key('nexa_voice_send')));
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    testWidgets('AMEER delegates: the Iraqi text', (tester) async {
      await failedUpload(tester, ameerLocalizationsDelegates);
      expect(find.text('ما انرسلت'), findsOneWidget);
      expect(find.text('لم تُرسل'), findsNothing);
    });

    testWidgets('SDK delegates only: Modern Standard Arabic', (tester) async {
      await failedUpload(tester, NexaLocale.delegates);
      expect(find.text('لم تُرسل'), findsOneWidget);
      expect(find.text('ما انرسلت'), findsNothing);
    });
  });

  testWidgets('the app installs the override: the SDK chat resolves AMEER\'s '
      'text in Arabic and the SDK\'s in English', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    final client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: 'app_test',
        gatewayBaseUri: Uri.parse('http://localhost'),
        environment: NexaEnvironment.development,
        requestedCapabilities: const {
          NexaCapability.textChat,
          NexaCapability.liveVoice,
        },
      ),
      auth: MockAuthProvider(),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(
          tokenDelay: Duration.zero,
          thinkDelay: Duration.zero,
        ),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
      ),
    );
    addTearDown(client.dispose);
    await tester.pumpWidget(
      ExampleApp(client: client, auth: MockAuthProvider()),
    );
    client.setLanguage('ar');
    await tester.pumpAndSettle();

    // Inside the SDK's own view (it builds its own `Localizations`).
    NexaLocalizations inSdk() => NexaLocalizations.of(
      tester.element(find.text(AmeerNexaLocalizationsAr().chatEmptyTitle)),
    );
    final arabic = inSdk();
    expect(arabic, isA<AmeerNexaLocalizationsAr>());
    expect(arabic.vmNotSent, 'ما انرسلت');

    client.setLanguage('en');
    await tester.pumpAndSettle();
    final english = NexaLocalizations.of(
      tester.element(find.text(NexaLocalizationsEn().chatEmptyTitle)),
    );
    expect(english, isNot(isA<AmeerNexaLocalizationsAr>()));
    expect(english.vmNotSent, 'Not sent');
  });
}
