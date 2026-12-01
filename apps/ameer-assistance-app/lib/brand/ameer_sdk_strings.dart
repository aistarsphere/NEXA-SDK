import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER's wording of the Star Sphere SDK's built-in Arabic text.
///
/// The SDK ships neutral Modern Standard Arabic (audit UI-07). AMEER speaks
/// Iraqi Arabic, so the keys below replace the SDK text its users see in
/// normal use (chat, call, voice messages, interactions, tools, deletion).
/// Every other key, and English, is the SDK's own. Style rules, glossary and
/// the old → new table: `docs/ARABIC_COPY.md`.
class AmeerNexaLocalizationsAr extends NexaLocalizationsAr {
  AmeerNexaLocalizationsAr();

  /// The SDK keys this class replaces (for tests and the docs table).
  static const overriddenKeys = <String>[
    'voiceUnavailable',
    'cameraOn',
    'ixRestoredNotice',
    'ixSendChangesFirst',
    'ixExecuting',
    'ixFailedGeneric',
    'ixUnknownBody',
    'ixListReplaced',
    'ixOffline',
    'ixFilterEmpty',
    'ixActivityNoResults',
    'ixActivityRetry',
    'ixFormOpenInChat',
    'composerMicBusy',
    'vmStop',
    'vmDeleted',
    'vmSecondsLeft',
    'vmMicBlocked',
    'vmRecordFailed',
    'vmRecordingStatus',
    'vmSent',
    'vmNotSent',
    'vmTranscriptEmpty',
    'vmAudioFailed',
    'vmUnavailable',
    'vmCopied',
    'retry',
    'connecting',
    'thinking',
    'messageFailed',
    'sessionEnded',
    'sessionEndedQuota',
    'sessionError',
    'offline',
    'quotaWarning',
    'toolRunning',
    'toolFailed',
    'toolCancelled',
    'openNow',
    'permissionMicrophoneTitle',
    'permissionMicrophoneBody',
    'permissionDeny',
    'reconnecting',
    'authError',
    'sessionExpired',
    'rateLimited',
    'semanticsMessageFailed',
    'chatEmptyTitle',
    'chatEmptyBody',
    'messageCopied',
    'assistantStartVoice',
    'assistantHomeBody',
    'voiceRetry',
    'voiceStateConnecting',
    'voiceStateListening',
    'voiceStateUserSpeaking',
    'voiceStateThinking',
    'voiceStateAiSpeaking',
    'voiceStateBargeIn',
    'voiceReconnected',
    'voiceAgentIssue',
    'voiceStateReconnecting',
    'voiceStateModelBusy',
    'voiceStateMicrophoneDenied',
    'voiceStateQuotaExceeded',
    'voiceStateEnded',
    'voiceTranscriptYou',
    'voiceAgentWaiting',
    'semanticsMuteButton',
    'semanticsUnmuteButton',
    'voiceHintIdle',
    'voiceHintListening',
    'voiceHintUserSpeaking',
    'voiceHintTranscribing',
    'voiceHintAiSpeaking',
    'voiceHintBargeIn',
    'voiceHintMuted',
    'voiceHintWeakNetwork',
    'voiceHintDisconnected',
    'voiceHintReconnecting',
    'voiceHintModelBusy',
    'voiceHintMicrophoneDenied',
    'voiceHintQuotaExceeded',
    'voiceCaptionsEmpty',
    'voiceFlagMuted',
    'voiceResume',
    'voiceNoticeReplyFailed',
    'audioBusyInCall',
    'cameraExplain',
    'cameraDenied',
    'cameraUnavailable',
    'cameraError',
    'toolNotNow',
    'locationApproveBody',
    'cameraApproveBody',
    'locationWorking',
    'locationDenied',
    'locationTimeout',
    'locationFailed',
    'toolDeclined',
    'attachmentUploading',
    'attachmentFailed',
    'attachmentCancelled',
    'toolStateCancelled',
    'toolLocationApproval',
    'toolCameraApproval',
    'toolDenied',
    'toolUnavailable',
    'toolError',
    'toolApprovalPersonal',
    'toolApprovalExternal',
    'toolWorking',
    'panelWorking',
    'tcNotNow',
    'tcRunning',
    'tcSending',
    'tcFailed',
    'tcExpired',
    'tcCancelled',
    'tcJobStarted',
    'tcRateLimited',
    'tcGpuBusy',
    'tcTryAgain',
    'tcCouldNotRun',
    'tcAssetDeleted',
    'tcDeleteAssetBody',
    'tcDeleteFailed',
    'duiLoading',
    'duiEmpty',
    'duiError',
    'duiConfirmBody',
    'duiStepCancelled',
    'duiNotDelivered',
    'placesLoading',
    'placesEmpty',
    'placesLocationDenied',
    'placesError',
    'placesOpenNow',
    'directionsFailed',
    'historyEmpty',
    'listEmpty',
    'historyLoadFailed',
    'deletionWorking',
    'scopeNoteAllConversations',
    'deletionLocalDone',
    'deletionServerUnavailable',
    'deletionConfirmed',
    'deletionPartial',
    'deletionServerFailed',
    'deletionRetry',
    'ixTapToConfirm',
    'ixSayYes',
    'ixHighRisk',
    'ixStateFailed',
    'ixStateOutcomeUnknown',
    'ixStateRejected',
    'ixStateCancelled',
    'ixReviewUpdated',
    'ixSendFailed',
    'ixBusyRetry',
    'ixRetry',
    'ixFixFields',
    'ixChecking',
    'ixActivityFailed',
    'ixVoiceSayHint',
    'ixSurfaceLoading',
    'ixSayYesInCall',
    'vmTooShort',
    'vmWaitingNetwork',
    'vmTapToRetry',
    'vmRetry',
    'vmTranscriptFailed',
    'vmTranscriptUnavailable',
    'vmAudioUnavailable',
    'audioFailed',
    'recMicDenied',
    'voiceSwitching',
    'panelOpenToContinue',
    'toolStateUnavailable',
    'tcUnavailable',
    'tcGpuBlocked',
    'duiPartial',
    'duiDisabled',
    'ixIssueOptionDisabled',
  ];

  @override
  String get voiceUnavailable => 'الصوت مو متوفر هسه. جرّب بعد شوية.';

  @override
  String get cameraOn => 'الكاميرا شغّالة';

  @override
  String get ixRestoredNotice => 'رجعنا لمراجعتك المفتوحة · راجعها قبل التأكيد';

  @override
  String get ixSendChangesFirst => 'أرسل تعديلاتك أولاً، بعدين أكّد.';

  @override
  String get ixExecuting => 'جاري التنفيذ…';

  @override
  String get ixFailedGeneric => 'ما تمت العملية.';

  @override
  String get ixUnknownBody =>
      'ما تأكدنا إذا تمت العملية. لا تعيدها قبل ما نتأكد.';

  @override
  String get ixListReplaced => 'استُبدلت القائمة السابقة بهذي';

  @override
  String get ixOffline => 'مو متصل — راح تتفعّل لما يرجع الاتصال';

  @override
  String ixFilterEmpty(String query) => 'ماكو شي يطابق «$query»';

  @override
  String get ixActivityNoResults => 'ماكو نتائج';

  @override
  String get ixActivityRetry => 'جرّب مرة ثانية';

  @override
  String get ixFormOpenInChat => 'افتح بالمحادثة';

  @override
  String get composerMicBusy => 'المايك مشغول بالمكالمة';

  @override
  String get vmStop => 'وقّف التسجيل';

  @override
  String get vmDeleted => 'انحذف التسجيل';

  @override
  String vmSecondsLeft(int seconds) => 'باقي $seconds ثواني على الحد الأقصى';

  @override
  String get vmMicBlocked => 'المايك مقفول للتطبيق';

  @override
  String get vmRecordFailed => 'ما گدرنا نشغّل المايك';

  @override
  String vmRecordingStatus(String time) => 'جاري التسجيل، $time';

  @override
  String get vmSent => 'انرسلت';

  @override
  String get vmNotSent => 'ما انرسلت';

  @override
  String get vmTranscriptEmpty => 'ما انسمع كلام — سجّل مرة ثانية';

  @override
  String get vmAudioFailed => 'ما گدرنا نشغّل الصوت';

  @override
  String get vmUnavailable => 'الرسائل الصوتية مو متوفرة هسه';

  @override
  String get vmCopied => 'انتسخ النص';

  @override
  String get retry => 'جرّب مرة ثانية';

  @override
  String get connecting => 'جاري الاتصال…';

  @override
  String get thinking => 'جاري التفكير…';

  @override
  String get messageFailed => 'ما انرسلت هذي الرسالة.';

  @override
  String get sessionEnded => 'خلصت هذي المحادثة.';

  @override
  String get sessionEndedQuota => 'وصلت لحد الاستخدام بهذي المحادثة.';

  @override
  String get sessionError => 'صار خطأ. جرّب مرة ثانية.';

  @override
  String get offline =>
      'إنت مو متصل بالإنترنت. الرسائل ما راح تنرسل إلى أن يرجع الاتصال.';

  @override
  String quotaWarning(int remaining) => 'باقي $remaining رسالة';

  @override
  String get toolRunning => 'جاري العمل عليه…';

  @override
  String get toolFailed => 'ما تمت هذي الخطوة.';

  @override
  String get toolCancelled => 'انلغى. ما تمت مشاركة أي شي.';

  @override
  String get openNow => 'مفتوح هسه';

  @override
  String get permissionMicrophoneTitle => 'الوصول للمايك';

  @override
  String get permissionMicrophoneBody =>
      'اسمح بالوصول للمايك حتى تحچي ويا المساعد.';

  @override
  String get permissionDeny => 'مو هسه';

  @override
  String get reconnecting => 'جاري إعادة الاتصال…';

  @override
  String get authError => 'ما گدرنا نتأكد من صلاحية الوصول. جرّب مرة ثانية.';

  @override
  String get sessionExpired => 'انتهت صلاحية الجلسة. ابدأ من جديد حتى تكمل.';

  @override
  String get rateLimited => 'الطلبات هواية. انتظر شوية.';

  @override
  String get semanticsMessageFailed => 'ما انرسلت الرسالة';

  @override
  String get chatEmptyTitle => 'شلون أگدر أساعدك اليوم؟';

  @override
  String get chatEmptyBody =>
      'اسأل أي شي بالكتابة، أو ابدأ محادثة صوتية مباشرة.';

  @override
  String get messageCopied => 'انتسخ';

  @override
  String get assistantStartVoice => 'احچي مباشرة';

  @override
  String get assistantHomeBody => 'اكتب سؤالك، أو احچي ويّاي مباشرة.';

  @override
  String get voiceRetry => 'جرّب مرة ثانية';

  @override
  String get voiceStateConnecting => 'جاري الاتصال…';

  @override
  String get voiceStateListening => 'أسمعك';

  @override
  String get voiceStateUserSpeaking => 'تفضل، أسمعك';

  @override
  String get voiceStateThinking => 'جاري التفكير…';

  @override
  String get voiceStateAiSpeaking => 'يحچي';

  @override
  String get voiceStateBargeIn => 'أسمعك…';

  @override
  String get voiceReconnected => 'رجع الاتصال';

  @override
  String get voiceAgentIssue => 'عذرًا، الرد ما طلع. گولها مرة ثانية.';

  @override
  String get voiceStateReconnecting => 'جاري إعادة الاتصال…';

  @override
  String get voiceStateModelBusy => 'المساعد مشغول، لحظة بلا زحمة…';

  @override
  String get voiceStateMicrophoneDenied => 'الوصول للمايك مو مفعّل';

  @override
  String get voiceStateQuotaExceeded => 'وصلت لحد المحادثات الصوتية';

  @override
  String get voiceStateEnded => 'خلصت المكالمة';

  @override
  String get voiceTranscriptYou => 'إنت';

  @override
  String get voiceAgentWaiting => 'ننتظر المساعد ينضم…';

  @override
  String get semanticsMuteButton => 'كتم المايك';

  @override
  String get semanticsUnmuteButton => 'إلغاء كتم المايك';

  @override
  String get voiceHintIdle => 'الصوت والنص يبدون لما تضغط ابدأ';

  @override
  String get voiceHintListening => 'احچي بأي وقت';

  @override
  String get voiceHintUserSpeaking => 'وقّف شوية لما تخلّص';

  @override
  String get voiceHintTranscribing => 'نحوّل كلامك لنص';

  @override
  String get voiceHintAiSpeaking => 'احچي بأي وقت حتى تقاطع';

  @override
  String get voiceHintBargeIn => 'تفضل، أسمعك';

  @override
  String get voiceHintMuted => 'الغي الكتم حتى تحچي';

  @override
  String get voiceHintWeakNetwork => 'يمكن يتأخر الصوت، والنصوص تبقى ظاهرة.';

  @override
  String get voiceHintDisconnected => 'اضغط «جرّب مرة ثانية» حتى يرجع الاتصال';

  @override
  String get voiceHintReconnecting => 'ما راح يضيع شي أثناء إعادة الاتصال';

  @override
  String get voiceHintModelBusy => 'راح يكمّل تلقائيًا';

  @override
  String get voiceHintMicrophoneDenied => 'بعدك تگدر تكتب';

  @override
  String get voiceHintQuotaExceeded => 'المحادثة النصية بعدها متوفرة';

  @override
  String get voiceCaptionsEmpty => 'نصوص الطرفين تطلع هنا';

  @override
  String get voiceFlagMuted => 'المايك مكتوم';

  @override
  String get voiceResume => 'كمّل';

  @override
  String get voiceNoticeReplyFailed =>
      'ما گدرنا نشغّل هذا الرد. كمّل حچيك، المكالمة مستمرة.';

  @override
  String get audioBusyInCall => 'مو متوفر أثناء المكالمة';

  @override
  String get cameraExplain =>
      'وجّه الكاميرا على اللي تريد تعرضه. ما راح تتم مشاركة أي شي قبل ما تضغط «استخدام الصورة».';

  @override
  String get cameraDenied =>
      'الوصول للكاميرا متوقف. اسمح بيه من الإعدادات حتى تلتقط صورة.';

  @override
  String get cameraUnavailable => 'الكاميرا مو متوفرة على هذا الجهاز.';

  @override
  String get cameraError => 'ما گدرنا نشغّل الكاميرا.';

  @override
  String get toolNotNow => 'مو هسه';

  @override
  String get locationApproveBody =>
      'موقعك ينقرأ مرة وحدة لهذا الطلب وما يتم تتبّعه.';

  @override
  String get cameraApproveBody =>
      'التقط صورة وحدة حتى تعرضها. راح تراجعها قبل مشاركتها.';

  @override
  String get locationWorking => 'جاري تحديد موقعك…';

  @override
  String get locationDenied => 'الوصول للموقع متوقف.';

  @override
  String get locationTimeout => 'ما گدرنا نحدد الموقع بالوقت المحدد.';

  @override
  String get locationFailed => 'ما گدرنا نحدد موقعك.';

  @override
  String get toolDeclined => 'ما تمت المشاركة.';

  @override
  String get attachmentUploading => 'جاري الرفع…';

  @override
  String get attachmentFailed => 'ما تم الرفع';

  @override
  String get attachmentCancelled => 'انلغى';

  @override
  String get toolStateCancelled => 'انلغى';

  @override
  String get toolLocationApproval =>
      'مشاركة موقعك مرة وحدة؟ ما تتم مشاركة أي شي قبل ما تسمح.';

  @override
  String get toolCameraApproval =>
      'التقاط صورة لعرضها؟ الكاميرا ما تنفتح إلا بعد ما تسمح.';

  @override
  String get toolDenied =>
      'انرفض الوصول. تگدر تكمل بدونه أو تسمح بيه من الإعدادات.';

  @override
  String get toolUnavailable => 'هذا مو متوفر على هذا الجهاز.';

  @override
  String get toolError => 'ما اكتمل. ما تغيّر شي.';

  @override
  String toolApprovalPersonal(String name) =>
      'تسمح للمساعد يستخدم «$name»؟ ما تتم مشاركة أي شي قبل ما تسمح.';

  @override
  String toolApprovalExternal(String name) =>
      'تسمح للمساعد بـ«$name»؟ هذا راح ينفتح خارج التطبيق.';

  @override
  String get toolWorking => 'جاري التنفيذ…';

  @override
  String get panelWorking => 'جاري التنفيذ…';

  @override
  String get tcNotNow => 'مو هسه';

  @override
  String get tcRunning => 'جاري التنفيذ…';

  @override
  String get tcSending => 'جاري إرسال النتيجة…';

  @override
  String get tcFailed => 'ما اكتمل';

  @override
  String get tcExpired => 'خلصت المهلة بدون رد';

  @override
  String get tcCancelled => 'انلغى';

  @override
  String get tcJobStarted => 'بدأ التنفيذ. تگدر تكمل المحادثة.';

  @override
  String get tcRateLimited => 'المصدر مشغول. جرّب بعدين.';

  @override
  String get tcGpuBusy =>
      'خدمة الصور مشغولة هسه (محجوزة للمحادثة الصوتية). جرّب مرة ثانية بعد شوية.';

  @override
  String get tcTryAgain => 'صار خطأ. جرّب مرة ثانية.';

  @override
  String get tcCouldNotRun => 'المساعد ما گدر ينفّذ هذا.';

  @override
  String get tcAssetDeleted => 'انحذف الملف';

  @override
  String get tcDeleteAssetBody => 'راح ينحذف من المحادثة نهائيًا.';

  @override
  String get tcDeleteFailed => 'ما گدرنا نحذف الملف.';

  @override
  String get duiLoading => 'جاري التحميل…';

  @override
  String get duiEmpty => 'ماكو شي ينعرض هنا.';

  @override
  String get duiError => 'صار خطأ. ما تغيّر شي.';

  @override
  String get duiConfirmBody => 'تريد تكمل؟';

  @override
  String get duiStepCancelled => 'انلغى';

  @override
  String get duiNotDelivered => 'ما گدرنا نرسل هذا للمساعد. جرّب مرة ثانية.';

  @override
  String get placesLoading => 'جاري البحث قريب منك…';

  @override
  String get placesEmpty => 'ما لگينا أماكن قريبة.';

  @override
  String get placesLocationDenied => 'البحث القريب يحتاج موقعك.';

  @override
  String get placesError => 'ما گدرنا نحمّل الأماكن.';

  @override
  String get placesOpenNow => 'مفتوح هسه';

  @override
  String get directionsFailed => 'ما گدرنا نفتح الخرائط.';

  @override
  String get historyEmpty => 'ماكو محادثات محفوظة على هذا الجهاز لحد هسه.';

  @override
  String get listEmpty => 'ماكو محادثات لحد هسه. ابدأ وحدة بالكتابة أو بالحچي.';

  @override
  String get historyLoadFailed => 'ما گدرنا نحمّل السجل.';

  @override
  String get deletionWorking => 'جاري الحذف…';

  @override
  String get scopeNoteAllConversations =>
      'كل المحادثات والمكالمات بسجلك راح تنحذف من هذا الجهاز ومن الخدمة. ما يمكن التراجع عن هذا.';

  @override
  String get deletionLocalDone => 'انحذف من هذا الجهاز';

  @override
  String get deletionServerUnavailable =>
      'حذف البيانات من الخادم مو متوفر لحد هسه، لذلك ما انحذف شي من الخادم.';

  @override
  String get deletionConfirmed => 'انحذف من الخادم';

  @override
  String deletionPartial(int count) =>
      'انحذف جزئيًا: ما گدرنا نحذف $count عناصر.';

  @override
  String get deletionServerFailed => 'الخدمة ما أكدت الحذف.';

  @override
  String get deletionRetry => 'جرّب مرة ثانية';

  @override
  String get ixTapToConfirm => 'اضغط «تأكيد» حتى تكمل';

  @override
  String get ixSayYes => 'تگدر هم تگول «نعم»';

  @override
  String get ixHighRisk => 'راجع هذا بعناية قبل التأكيد.';

  @override
  String get ixStateFailed => 'ما تمت العملية';

  @override
  String get ixStateOutcomeUnknown => 'ما تأكدنا إذا تمت العملية';

  @override
  String get ixStateRejected => 'انرفض';

  @override
  String get ixStateCancelled => 'انلغى';

  @override
  String get ixReviewUpdated =>
      'تحدّثت هذي المراجعة. راجعها مرة ثانية قبل التأكيد.';

  @override
  String get ixSendFailed => 'ما انرسل. جرّب مرة ثانية.';

  @override
  String get ixBusyRetry => 'جرّب مرة ثانية لما يخلص الرد.';

  @override
  String get ixRetry => 'جرّب مرة ثانية';

  @override
  String get ixFixFields => 'بعض الحقول تحتاج مراجعة.';

  @override
  String get ixChecking => 'جاري التحقق…';

  @override
  String ixActivityFailed(String tool) => 'ما اكتمل: $tool';

  @override
  String get ixVoiceSayHint => 'گول الاسم أو الرقم — «الأول»، «الثاني»…';

  @override
  String get ixSurfaceLoading => 'جاري التحميل…';

  @override
  String get ixSayYesInCall => 'گول «أكّد» أو «لا»، أو اضغط';

  @override
  String get vmTooShort => 'التسجيل كلش قصير — اضغط مرة للتسجيل';

  @override
  String get vmWaitingNetwork => 'ننتظر الاتصال';

  @override
  String get vmTapToRetry => 'اضغط وجرّب مرة ثانية';

  @override
  String get vmRetry => 'جرّب';

  @override
  String get vmTranscriptFailed => 'ما طلع النص';

  @override
  String get vmTranscriptUnavailable => 'تحويل الصوت لنص مو متوفر';

  @override
  String get vmAudioUnavailable => 'الصوت مو متوفر';

  @override
  String get audioFailed => 'ما گدرنا نشغّل الصوت.';

  @override
  String get recMicDenied =>
      'الوصول للمايك متوقف. فعّله من الإعدادات حتى تسجّل.';

  @override
  String get voiceSwitching => 'جاري التبديل للصوت الجديد…';

  @override
  String get panelOpenToContinue => 'افتح حتى تكمل';

  @override
  String get toolStateUnavailable => 'مو متوفر';

  @override
  String tcUnavailable(String reason) => 'مو متوفر: $reason';

  @override
  String get tcGpuBlocked => 'خدمة الذكاء الاصطناعي ما تگدر تنفّذ هذا هسه.';

  @override
  String get duiPartial => 'جاري تحميل المزيد…';

  @override
  String get duiDisabled => 'مو متوفر هسه.';

  @override
  String get ixIssueOptionDisabled => 'هذا الخيار مو متوفر';
}

/// Loads [AmeerNexaLocalizationsAr] for Arabic. Other languages are not
/// supported here, so they fall through to the SDK's own delegate.
class AmeerSdkStringsDelegate extends LocalizationsDelegate<NexaLocalizations> {
  const AmeerSdkStringsDelegate();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';

  @override
  Future<NexaLocalizations> load(Locale locale) =>
      SynchronousFuture<NexaLocalizations>(AmeerNexaLocalizationsAr());

  @override
  bool shouldReload(AmeerSdkStringsDelegate old) => false;
}

/// The app's localisation delegates: AMEER's SDK text first, then the SDK's.
final List<LocalizationsDelegate<Object>> ameerLocalizationsDelegates =
    NexaLocale.delegatesWith(const AmeerSdkStringsDelegate());
