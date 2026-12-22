// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'nexa_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class NexaLocalizationsAr extends NexaLocalizations {
  NexaLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get chatTitle => 'المساعد';

  @override
  String get composerHint => 'اكتب رسالة';

  @override
  String get send => 'إرسال';

  @override
  String get cancel => 'إلغاء';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get stopGenerating => 'إيقاف';

  @override
  String get endSession => 'إنهاء المحادثة';

  @override
  String get connecting => 'جارٍ الاتصال…';

  @override
  String get thinking => 'جارٍ التفكير…';

  @override
  String get assistantTyping => 'المساعد يكتب';

  @override
  String get messageFailed => 'تعذّر إرسال هذه الرسالة.';

  @override
  String get messageCancelled => 'تم الإيقاف.';

  @override
  String get sessionEnded => 'انتهت هذه المحادثة.';

  @override
  String get sessionEndedQuota => 'لقد وصلت إلى حد الاستخدام لهذه المحادثة.';

  @override
  String get sessionError => 'حدث خطأ ما. يرجى المحاولة مرة أخرى.';

  @override
  String get offline =>
      'أنت غير متصل بالإنترنت. لن تُرسل الرسائل حتى تعود للاتصال.';

  @override
  String quotaWarning(int remaining) {
    return 'تبقّى $remaining رسالة';
  }

  @override
  String get toolRunning => 'جارٍ العمل عليه…';

  @override
  String get toolFailed => 'فشلت هذه الخطوة.';

  @override
  String get toolCancelled => 'أُلغي. لم تتم مشاركة أي شيء.';

  @override
  String get invalidResult => 'أعاد المساعد شيئاً لم نتمكن من عرضه.';

  @override
  String get confirm => 'تأكيد';

  @override
  String get decline => 'إلغاء';

  @override
  String get submit => 'إرسال';

  @override
  String get requiredField => 'مطلوب';

  @override
  String get selectOne => 'اختر واحداً';

  @override
  String get selectMany => 'اختر واحداً أو أكثر';

  @override
  String get openNow => 'مفتوح الآن';

  @override
  String get closed => 'مغلق';

  @override
  String distanceKm(String km) {
    return '$km كم';
  }

  @override
  String distanceM(int m) {
    return '$m م';
  }

  @override
  String routeSummary(String distance, int minutes) {
    return '$distance · $minutes دقيقة';
  }

  @override
  String weatherFeelsLike(int temp) {
    return 'الإحساس كأنها $temp°';
  }

  @override
  String weatherHumidity(int percent) {
    return 'الرطوبة $percent٪';
  }

  @override
  String weatherWind(int kph) {
    return 'الرياح $kph كم/س';
  }

  @override
  String get permissionMicrophoneTitle => 'الوصول إلى الميكروفون';

  @override
  String get permissionMicrophoneBody =>
      'اسمح بالوصول إلى الميكروفون للتحدث مع المساعد.';

  @override
  String get permissionAllow => 'السماح';

  @override
  String get permissionDeny => 'ليس الآن';

  @override
  String get mediaPlay => 'تشغيل';

  @override
  String semanticsUserMessage(String text) {
    return 'قلت: $text';
  }

  @override
  String semanticsAssistantMessage(String text) {
    return 'قال المساعد: $text';
  }

  @override
  String get semanticsSendButton => 'إرسال الرسالة';

  @override
  String get semanticsStopButton => 'إيقاف التوليد';

  @override
  String get reconnecting => 'جارٍ إعادة الاتصال…';

  @override
  String get connected => 'متصل';

  @override
  String get authError =>
      'تعذّر التحقق من صلاحية الوصول. يرجى المحاولة مرة أخرى.';

  @override
  String get sessionExpired => 'انتهت صلاحية الجلسة. ابدأ من جديد للمتابعة.';

  @override
  String get rateLimited => 'طلبات كثيرة جداً. يرجى الانتظار قليلاً.';

  @override
  String get jumpToLatest => 'الانتقال إلى الأحدث';

  @override
  String get semanticsAssistantResponding => 'المساعد يجيب';

  @override
  String get semanticsAssistantFinished => 'أنهى المساعد الرد';

  @override
  String get semanticsMessageFailed => 'تعذّر إرسال الرسالة';

  @override
  String get voiceTitle => 'محادثة صوتية';

  @override
  String get voiceStart => 'ابدأ الصوت';

  @override
  String get voiceEnd => 'إنهاء المكالمة';

  @override
  String get voiceMute => 'كتم';

  @override
  String get voiceUnmute => 'إلغاء الكتم';

  @override
  String get voiceRetry => 'حاول مرة أخرى';

  @override
  String get voiceOpenSettings => 'افتح الإعدادات';

  @override
  String get voiceStateIdle => 'جاهز';

  @override
  String get voiceStateConnecting => 'جارٍ الاتصال…';

  @override
  String get voiceStateListening => 'أستمع إليك';

  @override
  String get voiceStateUserSpeaking => 'تفضّل، أنا أستمع';

  @override
  String get voiceStateTranscribing => 'فهمت…';

  @override
  String get voiceStateThinking => 'جارٍ التفكير…';

  @override
  String get voiceStateAiSpeaking => 'يتحدث';

  @override
  String get voiceStateBargeIn => 'أستمع إليك…';

  @override
  String get voiceReconnected => 'عاد الاتصال';

  @override
  String get voiceAgentIssue => 'عذرًا، تعذّر الرد. قلها مرة أخرى.';

  @override
  String get voiceStateInterrupted => 'تمت المقاطعة';

  @override
  String get voiceStateMuted => 'الصوت مكتوم';

  @override
  String get voiceStateWeakNetwork => 'الاتصال ضعيف';

  @override
  String get voiceStateDisconnected => 'انقطع الاتصال';

  @override
  String get voiceStateReconnecting => 'جارٍ إعادة الاتصال…';

  @override
  String get voiceStateModelBusy => 'المساعد مشغول، لحظة من فضلك…';

  @override
  String get voiceStateMicrophoneDenied => 'الوصول إلى الميكروفون غير مفعّل';

  @override
  String get voiceStateQuotaExceeded => 'وصلت إلى حد المحادثات الصوتية';

  @override
  String get voiceStateEnded => 'انتهت المكالمة';

  @override
  String get voiceTranscriptYou => 'أنت';

  @override
  String get voiceTranscriptAssistant => 'المساعد';

  @override
  String get voiceUnverifiedEvents => 'وضع التطوير: أحداث المساعد غير موقّعة.';

  @override
  String get voiceAgentWaiting => 'بانتظار انضمام المساعد…';

  @override
  String semanticsVoiceOrb(String state) {
    return 'حالة الصوت: $state';
  }

  @override
  String get semanticsMuteButton => 'كتم الميكروفون';

  @override
  String get semanticsUnmuteButton => 'إلغاء كتم الميكروفون';

  @override
  String get semanticsEndCallButton => 'إنهاء المكالمة الصوتية';

  @override
  String get voiceUnavailable => 'الصوت غير متاح الآن. حاول بعد قليل.';

  @override
  String get voiceCallEnded => 'انتهت هذه المكالمة.';

  @override
  String get voiceAlreadyInCall => 'أنت في مكالمة بالفعل.';

  @override
  String get callUnlockToOpenApp => 'افتح القفل لفتح التطبيق';

  @override
  String get callLockedBadge => 'مقفل';

  @override
  String get incomingCallTitle => 'مكالمة واردة';

  @override
  String get incomingCallAnswer => 'رد';

  @override
  String get incomingCallDecline => 'رفض';

  @override
  String get chatEmptyTitle => 'كيف يمكنني مساعدتك اليوم؟';

  @override
  String get chatEmptyBody =>
      'اسأل أي شيء كتابةً، أو ابدأ محادثة صوتية مباشرة.';

  @override
  String get messageCopy => 'نسخ';

  @override
  String get messageCopied => 'تم النسخ';

  @override
  String get composerLiveVoice => 'ابدأ محادثة صوتية مباشرة';

  @override
  String get voiceHintIdle => 'يبدأ الصوت والنص عند الضغط على ابدأ';

  @override
  String get voiceHintConnecting => 'نجهّز جلسة آمنة';

  @override
  String get voiceHintListening => 'تحدّث في أي وقت';

  @override
  String get voiceHintUserSpeaking => 'توقّف قليلًا عندما تنتهي';

  @override
  String get voiceHintTranscribing => 'نحوّل كلامك إلى نص';

  @override
  String get voiceHintThinking => 'نجهّز الرد';

  @override
  String get voiceHintAiSpeaking => 'تحدّث في أي وقت للمقاطعة';

  @override
  String get voiceHintBargeIn => 'تفضّل، أنا أستمع';

  @override
  String get voiceHintMuted => 'ألغِ الكتم لتتحدث';

  @override
  String get voiceHintWeakNetwork => 'قد يتأخر الصوت، وتبقى النصوص ظاهرة.';

  @override
  String get voiceHintDisconnected => 'اضغط «حاول مرة أخرى» لإعادة الاتصال';

  @override
  String get voiceHintReconnecting => 'لن يضيع شيء أثناء إعادة الاتصال';

  @override
  String get voiceHintModelBusy => 'سيستمر تلقائيًا';

  @override
  String get voiceHintMicrophoneDenied => 'ما زال بإمكانك الكتابة';

  @override
  String get voiceHintQuotaExceeded => 'المحادثة النصية ما زالت متاحة';

  @override
  String get voiceHintEnded => 'اضغط «ابدأ» لمحادثة جديدة';

  @override
  String get voiceCaptionsEmpty => 'تظهر هنا نصوص الطرفين';

  @override
  String get voiceShowCaptions => 'إظهار النصوص';

  @override
  String get voiceHideCaptions => 'إخفاء النصوص';

  @override
  String get voiceCaptionsHidden => 'النصوص مخفية';

  @override
  String get voiceCaptionsTitle => 'النص المباشر';

  @override
  String get voiceCaptionsHide => 'إخفاء';

  @override
  String get voiceCaptionsShow => 'إظهار';

  @override
  String get voicePartial => 'جزئي';

  @override
  String get voiceFlagMuted => 'الميكروفون مكتوم';

  @override
  String get voiceFlagWeakNetwork => 'شبكة ضعيفة';

  @override
  String get assistantLiveVoice => 'محادثة صوتية';

  @override
  String get assistantLiveConversation => 'مكالمة مباشرة';

  @override
  String get assistantNewConversation => 'محادثة جديدة';

  @override
  String get assistantNewConversationStarted => 'بدأت محادثة جديدة';

  @override
  String get assistantSettings => 'الإعدادات';

  @override
  String get assistantClose => 'إغلاق';

  @override
  String get assistantStartChat => 'ابدأ محادثة';

  @override
  String get assistantStartVoice => 'تحدّث مباشرة';

  @override
  String get assistantHomeBody => 'اكتب سؤالك، أو تحدّث معي مباشرة.';

  @override
  String get attachTitle => 'إضافة إلى المحادثة';

  @override
  String get attachButton => 'إرفاق';

  @override
  String get attachTakePhoto => 'التقاط صورة';

  @override
  String get attachChooseImage => 'اختيار من المعرض';

  @override
  String get attachShareLocation => 'مشاركة موقعي';

  @override
  String get previewAdd => 'إضافة';

  @override
  String get cameraExplain =>
      'وجّه الكاميرا إلى ما تريد عرضه. لن تتم مشاركة أي شيء قبل أن تضغط «استخدام الصورة».';

  @override
  String get cameraCapture => 'التقاط';

  @override
  String get cameraRetake => 'إعادة';

  @override
  String get cameraUsePhoto => 'استخدام الصورة';

  @override
  String get cameraDenied =>
      'الوصول إلى الكاميرا متوقف. اسمح به من الإعدادات لالتقاط صورة.';

  @override
  String get cameraUnavailable => 'الكاميرا غير متاحة على هذا الجهاز.';

  @override
  String get cameraError => 'تعذّر تشغيل الكاميرا.';

  @override
  String get openSettings => 'فتح الإعدادات';

  @override
  String get toolAllow => 'سماح';

  @override
  String get toolNotNow => 'ليس الآن';

  @override
  String get locationApproveTitle => 'مشاركة موقعك الحالي؟';

  @override
  String get locationApproveBody =>
      'يُقرأ موقعك مرة واحدة لهذا الطلب ولا يتم تتبّعه.';

  @override
  String get cameraApproveTitle => 'فتح الكاميرا؟';

  @override
  String get cameraApproveBody =>
      'التقط صورة واحدة لعرضها. ستراجعها قبل مشاركتها.';

  @override
  String get locationResultTitle => 'موقعك';

  @override
  String locationAccuracy(int meters) {
    return 'بدقة تقارب $meters م';
  }

  @override
  String get locationWorking => 'جارٍ تحديد موقعك…';

  @override
  String get locationDenied => 'الوصول إلى الموقع متوقف.';

  @override
  String get locationServiceOff => 'خدمات الموقع متوقفة.';

  @override
  String get locationTimeout => 'تعذّر تحديد الموقع في الوقت المحدد.';

  @override
  String get locationFailed => 'تعذّر تحديد موقعك.';

  @override
  String get toolDeclined => 'لم تتم المشاركة.';

  @override
  String get toolNotDelivered =>
      'لم يُرسل إلى المساعد: الخادم لا يستقبل نتائج الجهاز بعد.';

  @override
  String get attachmentNotSent =>
      'على هذا الجهاز فقط: الخادم لا يستقبل المرفقات بعد.';

  @override
  String get attachmentUploading => 'جارٍ الرفع…';

  @override
  String get attachmentFailed => 'فشل الرفع';

  @override
  String get attachmentCancelled => 'أُلغي';

  @override
  String get imageShare => 'مشاركة';

  @override
  String get imageAskAbout => 'اسأل عن هذه الصورة';

  @override
  String get imageReference => 'حول هذه الصورة';

  @override
  String get referenceNotSent =>
      'لم تُرسل الإشارة إلى الصورة: الخادم لا يستقبل الصور بعد.';

  @override
  String get voiceShowSomething => 'اعرض شيئًا';

  @override
  String get historyTitle => 'السجل';

  @override
  String get historyEmpty => 'لا توجد محادثات محفوظة على هذا الجهاز بعد.';

  @override
  String get messageSpoken => 'بالصوت';

  @override
  String get listEmpty =>
      'لا توجد محادثات بعد. ابدأ واحدة بالكتابة أو بالتحدث.';

  @override
  String get historyChat => 'محادثة';

  @override
  String get historyVoice => 'مكالمة صوتية';

  @override
  String get historyUntitled => 'محادثة';

  @override
  String historyMessages(int count) {
    return 'الرسائل: $count';
  }

  @override
  String get historyRename => 'إعادة تسمية';

  @override
  String get historyResume => 'متابعة المحادثة';

  @override
  String get historyResumeUnavailable =>
      'متابعة محادثة سابقة تتطلب سجلًا على الخادم، وهو غير متاح بعد.';

  @override
  String get deleteAction => 'حذف';

  @override
  String get deletionWorking => 'جارٍ الحذف…';

  @override
  String get placesTitle => 'أماكن قريبة';

  @override
  String get placesLoading => 'جارٍ البحث بالقرب منك…';

  @override
  String get placesEmpty => 'لم يُعثر على أماكن قريبة.';

  @override
  String get placesLocationDenied => 'يحتاج البحث القريب إلى موقعك.';

  @override
  String get placesError => 'تعذّر تحميل الأماكن.';

  @override
  String get placesDirections => 'الاتجاهات';

  @override
  String placesDistanceM(int meters) {
    return 'على بعد $meters م';
  }

  @override
  String placesDistanceKm(String km) {
    return 'على بعد $km كم';
  }

  @override
  String get placesOpenNow => 'مفتوح الآن';

  @override
  String get placesClosed => 'مغلق';

  @override
  String get directionsFailed => 'تعذّر فتح الخرائط.';

  @override
  String get dataPrivacyTitle => 'البيانات والخصوصية';

  @override
  String get retentionDefault =>
      'مدة احتفاظ الخدمة بالمحادثات يحددها مشغّل التطبيق.';

  @override
  String get scopeConversation => 'حذف هذه المحادثة';

  @override
  String get scopeAllConversations => 'حذف كل المحادثات';

  @override
  String get scopeAllChats => 'مسح سجل المحادثات';

  @override
  String get scopeAllVoice => 'مسح سجل المكالمات الصوتية';

  @override
  String get scopeAssets => 'حذف الملفات المرفوعة والمُنشأة';

  @override
  String get scopeLocalCache => 'مسح ذاكرة الجهاز المؤقتة';

  @override
  String get scopeEverything => 'طلب حذف كل بياناتي لدى المساعد';

  @override
  String get scopeNoteLocalCache =>
      'البيانات المخزّنة مؤقتًا على هذا الجهاز فقط. لا يتأثر السجل على الخادم.';

  @override
  String get scopeNoteEverything =>
      'يُرسل الطلب إلى الخدمة. تُحفظ سجلات الفوترة والتدقيق الأمني وفق سياسة الاحتفاظ.';

  @override
  String get scopeNoteAllConversations =>
      'تُحذف كل المحادثات والمكالمات في سجلك من هذا الجهاز ومن الخدمة. لا يمكن التراجع عن ذلك.';

  @override
  String deletionQuestion(String title) {
    return '$title؟';
  }

  @override
  String get scopeNoteDefault => 'لا يمكن استرجاع ما تمت مشاركته خارج التطبيق.';

  @override
  String get scopeServerUnavailable => 'على الخادم: غير متاح بعد';

  @override
  String get deletionLocalDone => 'حُذف من هذا الجهاز';

  @override
  String get deletionServerUnavailable =>
      'حذف البيانات من الخادم غير متاح بعد، لذلك لم يُحذف شيء من الخادم.';

  @override
  String get deletionRequested => 'مطلوب · بانتظار تأكيد الخدمة';

  @override
  String get deletionConfirmed => 'حُذف من الخادم';

  @override
  String deletionPartial(int count) {
    return 'حُذف جزئيًا: تعذّر حذف $count عناصر.';
  }

  @override
  String get deletionServerFailed => 'لم تؤكد الخدمة الحذف.';

  @override
  String deletionRequestId(String id) {
    return 'الطلب $id';
  }

  @override
  String get deletionRetry => 'إعادة المحاولة';

  @override
  String get done => 'تم';

  @override
  String get historySearch => 'بحث';

  @override
  String get historyLoadFailed => 'تعذّر تحميل السجل.';

  @override
  String get historyCacheNote =>
      'معروض من ذاكرة هذا الجهاز المؤقتة. الخادم لا يوفّر سجل المحادثات بعد.';

  @override
  String get historyRenameUnavailable =>
      'إعادة التسمية تتطلب سجلًا على الخادم، وهو غير متاح بعد.';

  @override
  String get toolOriginDevice => 'الجهاز';

  @override
  String get toolOriginServer => 'الخادم';

  @override
  String get toolOriginCompany => 'الشركة';

  @override
  String get toolStateApproval => 'بانتظار الموافقة';

  @override
  String get toolStateDenied => 'مرفوض';

  @override
  String get toolStateRunning => 'قيد التنفيذ';

  @override
  String get toolStateSuccess => 'تم';

  @override
  String get toolStateError => 'فشل';

  @override
  String get toolStateCancelled => 'أُلغي';

  @override
  String get toolStateUnavailable => 'غير متاح';

  @override
  String get toolStateSetup => 'يحتاج إعدادًا';

  @override
  String get toolAllowOnce => 'سماح لمرة واحدة';

  @override
  String get toolRunAgain => 'تشغيل مجددًا';

  @override
  String get toolDismiss => 'إغلاق';

  @override
  String get toolLocationName => 'الموقع الحالي';

  @override
  String get toolCameraName => 'التقاط صورة';

  @override
  String get toolDirectionsName => 'فتح الملاحة';

  @override
  String get toolWhereDevice => 'يعمل على هذا الجهاز';

  @override
  String get toolWhereOtherApp => 'يفتح تطبيقًا آخر';

  @override
  String get toolLocationApproval =>
      'مشاركة موقعك مرة واحدة؟ لا تتم مشاركة أي شيء قبل أن تسمح.';

  @override
  String get toolCameraApproval =>
      'التقاط صورة لعرضها؟ لا تُفتح الكاميرا إلا بعد أن تسمح.';

  @override
  String get toolCameraRunning => 'بانتظار الكاميرا…';

  @override
  String get toolCameraSuccess => 'تم التقاط الصورة وإرفاقها.';

  @override
  String get toolDirectionsSuccess => 'تم فتح الاتجاهات.';

  @override
  String get toolDenied =>
      'تم رفض الوصول. يمكنك المتابعة بدونه أو السماح به من الإعدادات.';

  @override
  String get toolUnavailable => 'هذا غير متاح على هذا الجهاز.';

  @override
  String get toolSetup => 'لم يفعّل التطبيق هذه الميزة.';

  @override
  String get toolError => 'لم يكتمل. لم يتغير شيء.';

  @override
  String get toolRowCoordinates => 'الإحداثيات';

  @override
  String get toolRowAccuracy => 'الدقة';

  @override
  String get toolRowShared => 'المشاركة';

  @override
  String get toolRowSharedOnce => 'مرة واحدة، لهذا الطلب فقط';

  @override
  String get toolRowPhoto => 'الصورة';

  @override
  String get toolRowSentAs => 'أُرسلت كـ';

  @override
  String get toolRowDestination => 'الوجهة';

  @override
  String get toolRowOpenedIn => 'تُفتح في';

  @override
  String get toolOpenedApp => 'تطبيق الخرائط';

  @override
  String get toolOpenedBrowser => 'المتصفح';

  @override
  String toolAboutMeters(int meters) {
    return 'حوالي $meters م';
  }

  @override
  String get cameraOn => 'الكاميرا تعمل';

  @override
  String get attachChooseFile => 'اختيار ملف';

  @override
  String get fileTooLarge => 'هذا الملف أكبر من 10 ميغابايت.';

  @override
  String get fileUnsupported => 'نوع هذا الملف غير مدعوم.';

  @override
  String get imageGenerated => 'مُنشأة بالذكاء الاصطناعي';

  @override
  String get imageEdited => 'معدّلة · ذكاء اصطناعي';

  @override
  String get attachmentCancel => 'إلغاء الرفع';

  @override
  String get attachmentReady => 'جاهز';

  @override
  String get toolNetworkName => 'حالة الشبكة';

  @override
  String get toolWifiName => 'شبكة الواي فاي';

  @override
  String get toolBrowserName => 'فتح موقع ويب';

  @override
  String get toolAppName => 'فتح تطبيق';

  @override
  String get toolAppsName => 'التطبيقات المدعومة';

  @override
  String get toolShareName => 'مشاركة';

  @override
  String get toolFilesName => 'اختيار ملف';

  @override
  String get toolSettingsName => 'فتح الإعدادات';

  @override
  String toolApprovalPersonal(String name) {
    return 'السماح للمساعد باستخدام «$name»؟ لا تتم مشاركة أي شيء قبل أن تسمح.';
  }

  @override
  String toolApprovalExternal(String name) {
    return 'السماح للمساعد بـ«$name»؟ سيُفتح هذا خارج التطبيق.';
  }

  @override
  String get toolWorking => 'جارٍ التنفيذ…';

  @override
  String get toolDoneGeneric => 'تم.';

  @override
  String get toolWhereServer => 'يعمل على الخادم';

  @override
  String get toolRowNetwork => 'الشبكة';

  @override
  String get toolRowWebsite => 'الموقع';

  @override
  String get toolRowApp => 'التطبيق';

  @override
  String get toolRowStatus => 'الحالة';

  @override
  String get toolRowFile => 'الملف';

  @override
  String get toolRowSsidHidden => 'غير متاح (النظام لا يسمح)';

  @override
  String get toolFileTooLarge => 'الملف أكبر من 10 ميغابايت.';

  @override
  String get toolFileUnsupported => 'نوع هذا الملف غير مدعوم.';

  @override
  String get duiDemo => 'بيانات تجريبية';

  @override
  String get duiLoading => 'جارٍ التحميل…';

  @override
  String get duiPartial => 'جارٍ تحميل المزيد…';

  @override
  String get duiEmpty => 'لا يوجد شيء لعرضه هنا.';

  @override
  String get duiError => 'حدث خطأ. لم يتغير شيء.';

  @override
  String get duiProviderUnavailable => 'المزوّد غير متاح، لذلك لا تُعرض نتائج.';

  @override
  String get duiOffline => 'غير متصل · يُعرض آخر نتيجة';

  @override
  String get duiDisabled => 'غير متاح حاليًا.';

  @override
  String get duiUnsupported => 'لا يمكن عرض هذا المحتوى في إصدار التطبيق هذا.';

  @override
  String get duiActionUnsupported => 'غير متاح في إصدار التطبيق هذا';

  @override
  String get duiHostUnavailable => 'هذا التطبيق لا يسمح بتغيير مظهره.';

  @override
  String get duiConfirmTitle => 'تأكيد';

  @override
  String get duiConfirmBody => 'هل تريد المتابعة؟';

  @override
  String get duiConfirm => 'تأكيد';

  @override
  String duiSource(String name) {
    return 'المصدر: $name';
  }

  @override
  String get duiOpen => 'فتح';

  @override
  String get duiExpand => 'توسيع';

  @override
  String get duiMinimize => 'تصغير';

  @override
  String get duiDismiss => 'إغلاق';

  @override
  String duiPosition(int position, int count, String label) {
    return '$position من $count، $label';
  }

  @override
  String get duiSelected => 'محدد';

  @override
  String get duiPreviewing => 'معاينة';

  @override
  String get duiApplied => 'مطبّق';

  @override
  String get duiThemeApplied => 'تم تطبيق المظهر.';

  @override
  String get duiThemeReset => 'تمت استعادة المظهر الأصلي.';

  @override
  String get duiSelectionsLocal =>
      'تبقى الاختيارات على هذا الجهاز حتى يتمكن المساعد من استقبالها.';

  @override
  String get duiLive => 'مباشر';

  @override
  String get duiUpcoming => 'قادمة';

  @override
  String get duiFinished => 'انتهت';

  @override
  String get duiStepDone => 'تم';

  @override
  String get duiStepRunning => 'قيد التنفيذ';

  @override
  String get duiStepWaiting => 'بانتظار';

  @override
  String get duiStepFailed => 'فشل';

  @override
  String get duiStepCancelled => 'أُلغي';

  @override
  String get duiMapPreview => 'معاينة الخريطة';

  @override
  String duiPages(int count) {
    return '$count صفحات';
  }

  @override
  String get duiCompare => 'مقارنة';

  @override
  String get duiOpenLinkTitle => 'فتح هذا الرابط في المتصفح؟';

  @override
  String get duiStale => 'هذا الخيار لم يعد حاليًا. اطلب خيارات جديدة.';

  @override
  String get duiNotDelivered => 'تعذر إرسال ذلك إلى المساعد. حاول مرة أخرى.';

  @override
  String get duiSend => 'إرسال';

  @override
  String get tcAllow => 'سماح';

  @override
  String get tcNotNow => 'ليس الآن';

  @override
  String get tcLocServicesOffTitle => 'شغّل خدمات الموقع';

  @override
  String get tcLocServicesOffBody =>
      'الموقع متوقف في هذا الجهاز. شغّله للمتابعة، وسيكتمل طلبك تلقائيًا.';

  @override
  String get tcLocOpenLocationSettings => 'فتح إعدادات الموقع';

  @override
  String get tcLocBlockedTitle => 'الوصول إلى الموقع متوقف لهذا التطبيق';

  @override
  String get tcLocBlockedBody =>
      'اسمح بالموقع لهذا التطبيق من الإعدادات للمتابعة، وسيكتمل طلبك تلقائيًا.';

  @override
  String get tcLocOpenAppSettings => 'فتح إعدادات التطبيق';

  @override
  String get tcLocFixFailedBody =>
      'لم يصل موقعك في الوقت المحدد. حاول مرة أخرى أو تابع بدونه.';

  @override
  String get tcWaitingForYou => 'بانتظار موافقتك';

  @override
  String get tcRunning => 'جارٍ التنفيذ…';

  @override
  String get tcSending => 'جارٍ إرسال النتيجة…';

  @override
  String get tcDone => 'تم';

  @override
  String get tcFailed => 'لم يكتمل';

  @override
  String get tcDenied => 'رفضت الطلب';

  @override
  String get tcExpired => 'انتهت المهلة دون رد';

  @override
  String get tcCancelled => 'أُلغي';

  @override
  String get tcClosed => 'هذا الطلب لم يعد مفتوحًا.';

  @override
  String get tcCancelJob => 'إيقاف';

  @override
  String get tcJobStarted => 'بدأ التنفيذ. يمكنك متابعة المحادثة.';

  @override
  String get tcJobQueued => 'بانتظار مكان متاح…';

  @override
  String tcJobWaited(int seconds) {
    return 'الانتظار $seconds ث';
  }

  @override
  String tcUnavailable(String reason) {
    return 'غير متاح: $reason';
  }

  @override
  String tcErrorCode(String code) {
    return 'خطأ: $code';
  }

  @override
  String get tcThemePreview => 'معاينة الألوان الجديدة';

  @override
  String get tcApplyTheme => 'تطبيق';

  @override
  String get tcToolLocation => 'استخدام موقعك الحالي';

  @override
  String get tcToolCamera => 'التقاط صورة';

  @override
  String get tcToolPhoto => 'اختيار صورة';

  @override
  String get tcToolFile => 'اختيار ملف';

  @override
  String get tcToolDirections => 'فتح الاتجاهات في الخرائط';

  @override
  String get tcToolOpenUrl => 'فتح رابط في المتصفح';

  @override
  String get tcToolNetwork => 'التحقق من الاتصال';

  @override
  String get tcToolShare => 'مشاركة';

  @override
  String get tcToolSettings => 'فتح إعدادات التطبيق';

  @override
  String get tcToolTheme => 'تغيير ألوان التطبيق';

  @override
  String get tcToolThemeReset => 'استعادة الألوان الأصلية';

  @override
  String get tcToolPlaces => 'البحث عن أماكن';

  @override
  String get tcToolVision => 'تحليل الصورة';

  @override
  String get tcToolImageGenerate => 'إنشاء صورة';

  @override
  String get tcToolImageEdit => 'تعديل الصورة';

  @override
  String get tcToolOcr => 'قراءة النص من الصورة';

  @override
  String get tcToolFileRead => 'قراءة الملف';

  @override
  String get tcToolFileCreate => 'إنشاء ملف';

  @override
  String get tcToolWeb => 'البحث في الويب';

  @override
  String get tcToolNews => 'البحث في الأخبار';

  @override
  String get tcToolSports => 'التحقق من نتائج المباريات';

  @override
  String get tcToolVideo => 'البحث عن فيديوهات';

  @override
  String get tcToolPalettes => 'عرض ألوان المظهر';

  @override
  String get tcToolJobs => 'التحقق من مهامك';

  @override
  String get tcToolOther => 'أداة المساعد';

  @override
  String get tcProviderBlocked =>
      'هذا المصدر غير متصل بعد، لذلك لا توجد نتائج.';

  @override
  String get tcRateLimited => 'المصدر مشغول. حاول لاحقًا.';

  @override
  String get tcGpuBlocked => 'خدمة الذكاء الاصطناعي لا تستطيع تنفيذ ذلك الآن.';

  @override
  String get tcEncyclopedia => 'مقالات مرجعية (موسوعة)، وليست نتائج ويب مباشرة';

  @override
  String tcSeenAt(String time) {
    return 'أول ظهور $time';
  }

  @override
  String get tcOpenLink => 'فتح';

  @override
  String get tcGenerated => 'صورة مولدة';

  @override
  String tcPurpose(String purpose) {
    return 'السبب: $purpose';
  }

  @override
  String get tcUploadUnavailable => 'المرفقات غير مفعّلة لهذا التطبيق بعد.';

  @override
  String get tcGpuBusy =>
      'خدمة الصور مشغولة الآن (محجوزة للمحادثة الصوتية). حاول مرة أخرى بعد قليل.';

  @override
  String get tcNotEnabled => 'هذه الميزة غير مفعّلة لهذا التطبيق بعد.';

  @override
  String get tcTryAgain => 'حدث خطأ. حاول مرة أخرى.';

  @override
  String get tcDomainNotAllowed => 'هذا الموقع غير مسموح به لهذا التطبيق.';

  @override
  String get tcNotReadable => 'لا يمكن قراءة هذا الملف كنص.';

  @override
  String get tcJobNotFound => 'هذه المهمة لم تعد موجودة.';

  @override
  String get tcCouldNotRun => 'تعذّر على المساعد تنفيذ ذلك.';

  @override
  String get tcAssetDeleted => 'تم حذف الملف';

  @override
  String get tcDeleteAssetTitle => 'حذف هذا الملف؟';

  @override
  String get tcDeleteAssetBody => 'سيُحذف من المحادثة نهائيًا.';

  @override
  String get tcShare => 'مشاركة';

  @override
  String get tcDeleteFailed => 'تعذّر حذف الملف.';

  @override
  String get recTitle => 'سجّل صوتك';

  @override
  String get recIntro =>
      'يُلتقط فقط ما تسجّله الآن، ويُستخدم لإنشاء صوتك الخاص.';

  @override
  String recHint(int min, int max) {
    return 'تحدّث بشكل طبيعي من $min إلى $max ثانية، ثم اضغط إنهاء.';
  }

  @override
  String get recStart => 'ابدأ التسجيل';

  @override
  String get recFinish => 'إنهاء';

  @override
  String get recRecording => 'جارٍ التسجيل';

  @override
  String recMore(int seconds) {
    return 'واصل الحديث: $seconds ث أخرى';
  }

  @override
  String recElapsed(int seconds, int max) {
    return '$seconds من $max ث';
  }

  @override
  String get recUploading => 'جارٍ إرسال التسجيل…';

  @override
  String get recMicDenied =>
      'الوصول إلى الميكروفون متوقف. فعّله من الإعدادات للتسجيل.';

  @override
  String get audioPlay => 'تشغيل';

  @override
  String get audioPause => 'إيقاف مؤقت';

  @override
  String get audioFailed => 'تعذّر تشغيل الصوت.';

  @override
  String get voiceIdentityApplied => 'يتحدث بصوتك';

  @override
  String get voiceIdentityNotApplied => 'لا يُستخدم صوتك في هذه المكالمة';

  @override
  String get voiceSwitching => 'جارٍ التبديل إلى الصوت الجديد…';

  @override
  String get panelExpand => 'فتح بملء الشاشة';

  @override
  String get panelClose => 'إغلاق المساعد';

  @override
  String get panelVoiceVerified => 'صوتك';

  @override
  String get panelWorking => 'جارٍ التنفيذ…';

  @override
  String get panelNeedsApproval => 'يحتاج موافقتك';

  @override
  String get panelOpenToContinue => 'افتح للمتابعة';

  @override
  String get panelShowOptions => 'عرض الخيارات';

  @override
  String get tcJiraNotConnected => 'لم يتم ربط Jira لمؤسستك بعد.';

  @override
  String get tcJiraReconnect => 'يحتاج المسؤول إلى إعادة ربط Jira.';

  @override
  String get tcJiraForbidden => 'ليس لديك صلاحية الوصول إلى هذا في Jira.';

  @override
  String get tcJiraNotFound => 'غير موجود في Jira.';

  @override
  String get tcUnsupportedMedia => 'لا يمكن إرسال هذا النوع من الملفات.';

  @override
  String get tcToolVoiceProfile => 'صوتك';

  @override
  String get tcToolJira => 'Jira';

  @override
  String get voiceOutputSpeaker => 'السماعة الخارجية';

  @override
  String get voiceOutputEarpiece => 'سماعة الهاتف';

  @override
  String get voiceOutputHeadset => 'سماعة الرأس';

  @override
  String get voiceOutputSpeakerTooltip =>
      'السماعة الخارجية مشغّلة. اضغط لاستخدام سماعة الهاتف';

  @override
  String get voiceOutputEarpieceTooltip =>
      'سماعة الهاتف. اضغط لاستخدام السماعة الخارجية';

  @override
  String get voiceOutputHeadsetTooltip =>
      'سماعة الرأس موصولة. اضغط لتغيير سماعة الهاتف عند فصلها';

  @override
  String get voicePhoneCallHold => 'متوقف بسبب مكالمة هاتفية';

  @override
  String get voiceOtherAppHold => 'متوقف: تطبيق آخر يستخدم الصوت';

  @override
  String get voiceResume => 'استئناف';

  @override
  String get voiceNoticeReplyFailed =>
      'تعذّر تشغيل هذا الرد. تابع الحديث، فالمكالمة مستمرة.';

  @override
  String get ixConfirm => 'تأكيد';

  @override
  String get ixReject => 'رفض';

  @override
  String get ixUpdate => 'حدّث';

  @override
  String get ixTapToConfirm => 'اضغط «تأكيد» للمتابعة';

  @override
  String get ixSayYes => 'يمكنك أيضًا أن تقول «نعم»';

  @override
  String get ixHighRisk => 'يرجى مراجعة هذا بعناية قبل التأكيد.';

  @override
  String ixExpiresIn(String time) {
    return 'تنتهي خلال $time';
  }

  @override
  String get ixStateApproved => 'تم التأكيد';

  @override
  String get ixStateApprovedVoice => 'تم التأكيد بالصوت';

  @override
  String get ixStateInProgress => 'قيد التنفيذ…';

  @override
  String get ixStateSucceeded => 'تم';

  @override
  String get ixStateFailed => 'لم تتم العملية';

  @override
  String get ixStateOutcomeUnknown => 'تعذّر التأكد مما إذا تمت العملية';

  @override
  String get ixStateRejected => 'تم الرفض';

  @override
  String get ixStateExpired => 'انتهت';

  @override
  String get ixStateCancelled => 'أُلغي';

  @override
  String get ixStateSuperseded => 'استُبدل بنسخة أحدث';

  @override
  String get ixStale => 'تغيّر هذا. راجعه وقرّر من جديد.';

  @override
  String get ixReviewUpdated =>
      'تم تحديث هذه المراجعة. يرجى مراجعتها مرة أخرى قبل التأكيد.';

  @override
  String get ixNotAnswerable => 'لم يعد بالإمكان الرد على هذا.';

  @override
  String get ixSendFailed => 'تعذّر الإرسال. حاول مرة أخرى.';

  @override
  String get ixBusyRetry => 'حاول مرة أخرى عند انتهاء الرد.';

  @override
  String get ixRetry => 'حاول مرة أخرى';

  @override
  String get ixChosen => 'تم الاختيار';

  @override
  String get ixFixFields => 'بعض الحقول تحتاج إلى مراجعة.';

  @override
  String get ixChecking => 'جارٍ التحقق…';

  @override
  String get ixChooseDate => 'اختر تاريخًا';

  @override
  String get ixChooseTime => 'اختر وقتًا';

  @override
  String get ixChoose => 'اختر';

  @override
  String get ixIncrease => 'زيادة';

  @override
  String get ixDecrease => 'إنقاص';

  @override
  String get ixIssueRequired => 'مطلوب';

  @override
  String get ixIssueTooShort => 'قصير جدًا';

  @override
  String get ixIssueTooLong => 'طويل جدًا';

  @override
  String get ixIssueOutOfRange => 'خارج النطاق المسموح';

  @override
  String get ixIssueStep => 'قيمة غير مسموحة';

  @override
  String get ixIssueNotAnOption => 'اختر أحد الخيارات';

  @override
  String get ixIssueOptionDisabled => 'هذا الخيار غير متاح';

  @override
  String get ixIssueTooFew => 'اختر خيارات أكثر';

  @override
  String get ixIssueTooMany => 'تم اختيار عدد كبير جدًا';

  @override
  String get ixIssueInvalid => 'تحقّق من هذه القيمة';

  @override
  String ixRefCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count نتيجة',
      many: '$count نتيجة',
      few: '$count نتائج',
      two: 'نتيجتان',
      one: 'نتيجة واحدة',
      zero: 'لا نتائج',
    );
    return '$_temp0';
  }

  @override
  String ixRefChosen(String item) {
    return 'اخترت $item';
  }

  @override
  String get ixRefOpenBelow => 'مفتوحة بالأسفل';

  @override
  String get ixRefOpen => 'مفتوحة';

  @override
  String get ixRefReplaced => 'استُبدلت';

  @override
  String get ixRefSessionEnded => 'انتهت الجلسة';

  @override
  String ixRefRevision(int n) {
    return 'مراجعة $n';
  }

  @override
  String get ixSurfaceRegion => 'التفاعل النشط';

  @override
  String ixSurfaceShowAll(int count) {
    return 'عرض الكل ($count)';
  }

  @override
  String get ixSurfaceRestored => 'استُعيدت';

  @override
  String get ixSnapshotReadOnly => 'للعرض فقط: لم تعد مفتوحة';

  @override
  String get ixSnapshotSessionEnded => 'انتهت الجلسة — للعرض فقط';

  @override
  String get ixRestoredNotice =>
      'عدنا إلى مراجعتك المفتوحة · راجعها قبل التأكيد';

  @override
  String get ixOpenReview => 'فتح المراجعة';

  @override
  String get ixRefEndedBeforeConfirm => 'انتهت الجلسة قبل التأكيد';

  @override
  String get ixUnknownAcknowledge => 'فهمت';

  @override
  String ixActivityFailed(String tool) {
    return 'تعذّر الإكمال: $tool';
  }

  @override
  String get ixVoiceViewOnly => 'للعرض فقط';

  @override
  String get ixVoiceSayHint => 'قل الاسم أو الرقم — «الأول»، «الثاني»…';

  @override
  String get ixSendChangesFirst => 'أرسل تعديلاتك أولًا، ثم أكّد.';

  @override
  String get ixExecuting => 'جارٍ التنفيذ…';

  @override
  String get ixFailedGeneric => 'لم تتم العملية.';

  @override
  String get ixBackToChat => 'رجوع للمحادثة';

  @override
  String get ixUnknownBody =>
      'لم نتأكد من إتمام العملية. لا تُعدها قبل أن نتأكد.';

  @override
  String get ixValuesChanged => 'تم تحديث المراجعة · راجع القيم الجديدة';

  @override
  String get ixListReplaced => 'استُبدلت القائمة السابقة بهذه';

  @override
  String get ixConfirmArming => 'يتهيأ التأكيد';

  @override
  String get ixOffline => 'غير متصل — تُفعَّل عند عودة الاتصال';

  @override
  String get ixSurfaceLoading => 'يتم التحميل…';

  @override
  String get ixEdited => 'معدّل';

  @override
  String ixEditedWas(String value) {
    return 'معدّل: كان $value';
  }

  @override
  String get ixFilterHint => 'ابحث في النتائج';

  @override
  String ixFilterMatches(String items) {
    return 'يطابق: $items';
  }

  @override
  String ixFilterEmpty(String query) {
    return 'لم أجد نتائج لـ «$query»';
  }

  @override
  String get ixFilterClear => 'مسح البحث';

  @override
  String get ixActivityNoResults => 'لا توجد نتائج';

  @override
  String get ixActivityRetry => 'حاول مرة أخرى';

  @override
  String get ixUiDocument => 'لوحة';

  @override
  String get ixVoiceOffUpdate =>
      'هذا التحديث يحتاج لمسة — التأكيد بالصوت متوقف';

  @override
  String get ixVoiceOffTap => 'هذا يحتاج لمسة — التأكيد بالصوت متوقف';

  @override
  String get ixSayYesInCall => 'قل «أكّد» أو «لا»، أو اضغط';

  @override
  String get ixFormEditOnScreen => 'عدّل من الشاشة';

  @override
  String get ixFormOpenInChat => 'افتح في المحادثة';

  @override
  String get ixFromCall => 'من المكالمة';

  @override
  String get ixFromCallViewOnly => 'من المكالمة · للعرض فقط';

  @override
  String get ixViewOnlyAction => 'للعرض';

  @override
  String get callPillOpen => 'ارجع للمكالمة';

  @override
  String callPillLabel(String time) {
    return 'مكالمة · $time';
  }

  @override
  String get callControlLive => 'المكالمة جارية';

  @override
  String get callControlAttention => 'يوجد طلب بانتظارك';

  @override
  String get callControlFailed => 'انقطعت المكالمة';

  @override
  String get callControlRetry => 'اتصل مرة أخرى';

  @override
  String get callControlDismiss => 'إغلاق';

  @override
  String get callBlocksOpenConversation => 'أنهِ المكالمة لفتح محادثة أخرى.';

  @override
  String get callBlocksNewConversation => 'أنهِ المكالمة لبدء محادثة جديدة.';

  @override
  String get callBlocksDeleteConversation => 'أنهِ المكالمة لحذف هذه المحادثة.';

  @override
  String get callBlocksDelete => 'أنهِ المكالمة لحذف هذه البيانات.';

  @override
  String get assistantBackToChat => 'المحادثة';

  @override
  String ixMoreLines(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '+ $count عنصر',
      many: '+ $count عنصر',
      few: '+ $count عناصر',
      two: '+ عنصرين',
      one: '+ عنصر واحد',
    );
    return '$_temp0';
  }

  @override
  String ixSessionEndedAt(String time) {
    return 'انتهت الجلسة · $time';
  }

  @override
  String ixYesterdayAt(String time) {
    return 'أمس $time';
  }

  @override
  String get ixRemove => 'إزالة';

  @override
  String get ixMoreActions => 'خيارات أكثر';

  @override
  String get composerMicBusy => 'الميكروفون مشغول بالمكالمة';

  @override
  String get vmRecord => 'سجّل رسالة صوتية';

  @override
  String get vmSlideToCancel => 'اسحب للإلغاء';

  @override
  String get vmReleaseToCancel => 'اترك للإلغاء';

  @override
  String get vmLock => 'ثبّت التسجيل';

  @override
  String get vmStop => 'أوقف التسجيل';

  @override
  String get vmSend => 'أرسل الرسالة الصوتية';

  @override
  String get vmDelete => 'احذف التسجيل';

  @override
  String get vmDeleted => 'حُذف التسجيل';

  @override
  String get vmUndo => 'تراجع';

  @override
  String get vmTooShort => 'التسجيل قصير جداً — اضغط مرة للتسجيل';

  @override
  String vmSecondsLeft(int seconds) {
    return 'بقي $seconds ثوانٍ على الحد الأقصى';
  }

  @override
  String get vmMicBlocked => 'الوصول إلى الميكروفون متوقف';

  @override
  String get vmOpenSettings => 'الإعدادات';

  @override
  String get vmRecordFailed => 'تعذّر تشغيل الميكروفون';

  @override
  String vmRecordingStatus(String time) {
    return 'جارٍ التسجيل، $time';
  }

  @override
  String vmPreviewLabel(String duration) {
    return 'التسجيل جاهز للإرسال، $duration';
  }

  @override
  String vmMessageLabel(String duration) {
    return 'رسالة صوتية، المدة $duration';
  }

  @override
  String get vmPlay => 'تشغيل';

  @override
  String get vmPause => 'إيقاف مؤقت';

  @override
  String vmPausedAt(String position) {
    return 'متوقف عند $position';
  }

  @override
  String get vmPosition => 'الموضع';

  @override
  String vmSpeed(String speed) {
    return 'سرعة التشغيل $speed';
  }

  @override
  String get vmShowText => 'عرض النص';

  @override
  String get vmHideText => 'إخفاء النص';

  @override
  String get vmTranscriptLabel => 'النص · تحويل تلقائي';

  @override
  String get vmShowAll => 'عرض الكل';

  @override
  String get vmShowLess => 'عرض أقل';

  @override
  String get vmTranscribing => 'يحوّل لنص…';

  @override
  String vmUploading(int percent) {
    return 'يرفع $percent٪';
  }

  @override
  String get vmCancelUpload => 'إلغاء الرفع';

  @override
  String get vmWaitingNetwork => 'بانتظار الاتصال';

  @override
  String get vmSending => 'يرسل…';

  @override
  String get vmSent => 'أُرسلت';

  @override
  String get vmNotSent => 'لم تُرسل';

  @override
  String get vmTapToRetry => 'اضغط للإعادة';

  @override
  String get vmRetry => 'إعادة';

  @override
  String get vmTranscriptFailed => 'تعذّر النص';

  @override
  String get vmTranscriptEmpty => 'لم يُسمع كلام — سجّل مرة أخرى';

  @override
  String get vmTranscriptUnavailable => 'تحويل الصوت لنص غير متاح';

  @override
  String get vmAudioUnavailable => 'الصوت غير متاح';

  @override
  String get vmAudioFailed => 'تعذّر تشغيل الصوت';

  @override
  String get vmTooLong => 'التسجيل أطول من المسموح';

  @override
  String get vmTooLarge => 'حجم التسجيل أكبر من المسموح';

  @override
  String get vmFormatUnsupported => 'صيغة التسجيل غير مدعومة';

  @override
  String get vmUnavailable => 'الرسائل الصوتية غير متاحة الآن';

  @override
  String get vmCopied => 'تم نسخ النص';

  @override
  String get vmCopy => 'انسخ النص';

  @override
  String get audioBusyInCall => 'غير متاح أثناء المكالمة';

  @override
  String ixDurationMinutes(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n دقيقة',
      many: '$n دقيقة',
      few: '$n دقائق',
      two: 'دقيقتان',
      one: 'دقيقة واحدة',
    );
    return '$_temp0';
  }

  @override
  String ixDurationHours(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n ساعة',
      many: '$n ساعة',
      few: '$n ساعات',
      two: 'ساعتان',
      one: 'ساعة واحدة',
    );
    return '$_temp0';
  }

  @override
  String ixDurationDays(int n) {
    String _temp0 = intl.Intl.pluralLogic(
      n,
      locale: localeName,
      other: '$n يوم',
      many: '$n يومًا',
      few: '$n أيام',
      two: 'يومان',
      one: 'يوم واحد',
    );
    return '$_temp0';
  }

  @override
  String ixDurationJoin(String a, String b) {
    return '$a و$b';
  }

  @override
  String ixRatingOf(String value, String max) {
    return '$value من $max';
  }

  @override
  String get ixYes => 'نعم';

  @override
  String get ixNo => 'لا';

  @override
  String ixPriceWas(String price, String original) {
    return '$price، السعر السابق $original';
  }

  @override
  String ixDiscountOff(String percent) {
    return 'خصم $percent%';
  }

  @override
  String ixSelectedCount(String count) {
    return 'تم اختيار $count';
  }

  @override
  String ixSelectedCountOf(String count, String max) {
    return 'تم اختيار $count من $max';
  }

  @override
  String ixSelectAtLeast(String min) {
    return 'اختر $min على الأقل';
  }

  @override
  String ixSelectRange(String min, String max) {
    return 'اختر من $min إلى $max';
  }

  @override
  String ixSelectUpTo(String max) {
    return 'اختر حتى $max';
  }

  @override
  String ixSubmitWithCount(String label, String count) {
    return '$label ($count)';
  }

  @override
  String get ixSubmitSelection => 'إرسال الاختيار';

  @override
  String get ixShowMore => 'عرض المزيد';

  @override
  String ixShownOfTotal(String shown, String total) {
    return '$shown من $total';
  }

  @override
  String get ixRateLimited => 'طلبات كثيرة. حاول بعد قليل.';

  @override
  String get ixInvokeNothing => 'لا يوجد ما يمكن عرضه.';

  @override
  String get ixBackToList => 'العودة إلى القائمة';

  @override
  String get ixSent => 'تم الإرسال';

  @override
  String ixIssuedOn(String date) {
    return 'صدر في $date';
  }

  @override
  String get entityActive => 'نشط';

  @override
  String get entityFinal => 'منتهي';

  @override
  String entityUpdated(String time) {
    return 'آخر تحديث $time';
  }

  @override
  String entityEarlier(String status, String time) {
    return 'حالة سابقة: $status · $time';
  }

  @override
  String get entityShowDetails => 'اعرض التفاصيل';

  @override
  String get entityHideDetails => 'أخفِ التفاصيل';

  @override
  String get entityNotLive => 'الحالة حسب آخر تحقق، وليست مباشرة';

  @override
  String get connectionLost => 'انقطع الاتصال بالمحادثة.';

  @override
  String get listTitle => 'المحادثات';

  @override
  String get listSearchHint => 'ابحث بالمحادثات';

  @override
  String get listYesterday => 'أمس';

  @override
  String get listMore => 'خيارات';

  @override
  String get listDelete => 'حذف';

  @override
  String get listRenameSave => 'حفظ';

  @override
  String get listNoMatches => 'لا توجد محادثات تطابق البحث.';

  @override
  String get listEmptyBody => 'ابدأ محادثة وأخبر المساعد بما تريد.';

  @override
  String get listOffline => 'لا يوجد اتصال. تعرض آخر نسخة محفوظة.';

  @override
  String get listEmptyTitle => 'لا توجد محادثات بعد';

  @override
  String get composerTalk => 'تكلّم';

  @override
  String get headerOffline => 'غير متصل';

  @override
  String get headerEnded => 'انتهت الجلسة';

  @override
  String get attachTakePhotoSub => 'الكاميرا';

  @override
  String get attachChooseImageSub => 'صور من جهازك';

  @override
  String get attachChooseFileSub => 'PDF أو مستند';

  @override
  String get attachShareLocationSub => 'حتى يعرف المساعد مكان التوصيل';

  @override
  String get permissionLocationTitle => 'نحتاج موقعك للتوصيل';

  @override
  String get permissionLocationBody =>
      'نستخدم موقعك فقط لإيجاد مطاعم قريبة وتحديد عنوان التوصيل.';

  @override
  String get permissionCameraTitle => 'السماح بالكاميرا';

  @override
  String get permissionCameraBody =>
      'نستخدمها فقط لالتقاط صورة ترسلها في المحادثة.';

  @override
  String get permissionNotificationsTitle => 'السماح بالإشعارات';

  @override
  String get permissionNotificationsBody =>
      'تحديثات طلباتك حتى عندما يكون التطبيق مغلقًا.';

  @override
  String get permissionBluetoothTitle => 'السماح بصوت البلوتوث';

  @override
  String get permissionBluetoothBody => 'لتتحدث عبر سماعتك أثناء المكالمة.';

  @override
  String chatTodayAt(String time) {
    return 'اليوم · $time';
  }

  @override
  String ixHighRiskAmount(String amount) {
    return 'مبلغ كبير: $amount. يرجى مراجعته بعناية قبل التأكيد.';
  }

  @override
  String get ixConfirmArmingNote =>
      'يتفعّل الزر بعد لحظات حتى لا يُضغط بالخطأ.';

  @override
  String get ixListExpired => 'انتهت صلاحية هذه القائمة';

  @override
  String draftRemove(String name) {
    return 'إزالة $name';
  }

  @override
  String draftUploading(int percent) {
    return 'جارٍ الرفع $percent٪';
  }

  @override
  String get draftReady => 'جاهز للإرسال';

  @override
  String get draftUploaded => 'تم الرفع';

  @override
  String get draftFailed => 'لم يُرفع';

  @override
  String draftTooMany(int count) {
    return 'يمكنك إرفاق $count ملفات كحدٍّ أقصى في الرسالة الواحدة.';
  }

  @override
  String draftTooLarge(String name, String size) {
    return 'حجم $name أكبر من $size.';
  }

  @override
  String draftTotalTooLarge(String name, String size) {
    return 'لم يُضف $name: سيتجاوز حجم الملفات معًا $size.';
  }

  @override
  String draftUnsupported(String name) {
    return 'نوع $name غير مدعوم. اختر ملف PDF أو PNG أو JPEG.';
  }

  @override
  String draftHeic(String name) {
    return '$name صورة HEIC لا يستطيع هذا الهاتف تحويلها. اختر صورة JPEG أو PNG.';
  }

  @override
  String draftUnreadable(String name) {
    return 'تعذّرت قراءة $name.';
  }

  @override
  String get draftNeedsText => 'اكتب رسالة لإرسالها مع الملفات.';

  @override
  String get draftSendFailed =>
      'لم تُرسل الملفات، وبقيت رسالتك. اضغط إعادة المحاولة.';

  @override
  String get draftBusy => 'انتظر حتى ينتهي رفع الملفات.';

  @override
  String get draftTakePhotoSub => 'صورة لصفحة أو تقرير';

  @override
  String draftDocumentsSub(int count) {
    return 'PDF أو PNG أو JPEG، حتى $count ملفات';
  }

  @override
  String draftPhotosSub(int count) {
    return 'اختر حتى $count صور';
  }

  @override
  String get draftFilesLabel => 'الملفات المرفقة';

  @override
  String get draftPickFailed => 'تعذّر فتح منتقي الملفات. حاول مرة أخرى.';

  @override
  String get chatsToday => 'اليوم';

  @override
  String get chatsYesterday => 'أمس';

  @override
  String get chatsThisWeek => 'هذا الأسبوع';

  @override
  String get chatsEarlier => 'سابقًا';

  @override
  String get chatsFilterAll => 'الكل';

  @override
  String get chatsFilterOrders => 'الطلبات';

  @override
  String get chatsFilterBookings => 'الحجوزات';

  @override
  String get chatsFilterCalls => 'المكالمات';

  @override
  String get chatsSpeakerAssistant => 'المساعد';

  @override
  String get chatsSpeakerYou => 'أنت';

  @override
  String chatsUnread(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة غير مقروءة',
      few: '$count رسائل غير مقروءة',
      two: 'رسالتان غير مقروءتين',
      one: 'رسالة واحدة غير مقروءة',
    );
    return '$_temp0';
  }

  @override
  String chatsResults(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count نتيجة',
      few: '$count نتائج',
      two: 'نتيجتان',
      one: 'نتيجة واحدة',
      zero: 'لا نتائج',
    );
    return '$_temp0';
  }

  @override
  String get chatsRenameTitle => 'إعادة تسمية المحادثة';

  @override
  String get chatsRenameLabel => 'الاسم';

  @override
  String get chatsClearSearch => 'مسح البحث';

  @override
  String get chatsDeleted => 'حُذفت المحادثة';

  @override
  String get chatsUndo => 'تراجع';

  @override
  String get mediaYou => 'أنت';

  @override
  String get mediaResend => 'إعادة الإرسال';

  @override
  String get mediaOpen => 'فتح';

  @override
  String get mediaPhoto => 'صورة';

  @override
  String get mediaClose => 'إغلاق';

  @override
  String mediaPhotos(int count) {
    return '$count صور';
  }

  @override
  String mediaMorePhotos(int count) {
    return '$count صور أخرى';
  }

  @override
  String mediaCounter(int index, int total) {
    return 'الصورة $index من $total';
  }

  @override
  String get turnSent => 'أُرسلت';

  @override
  String get turnSending => 'جارٍ الإرسال';

  @override
  String get turnQueued => 'سيُرسل عند عودة الاتصال';

  @override
  String get messageNotSent => 'لم تُرسل';

  @override
  String get messageResend => 'إعادة الإرسال';

  @override
  String get messageDelete => 'حذف';

  @override
  String jumpNewMessages(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count رسالة جديدة',
      few: '$count رسائل جديدة',
      two: 'رسالتان جديدتان',
      one: 'رسالة جديدة',
    );
    return '$_temp0';
  }

  @override
  String get messageEditResend => 'تعديل وإعادة الإرسال';

  @override
  String get messageDeleteForMe => 'حذف من عندي';

  @override
  String questionFrom(String name) {
    return 'سؤال من $name';
  }

  @override
  String get questionFromAssistant => 'سؤال لك';

  @override
  String get questionFromService => 'سؤال من خدمة';

  @override
  String questionCount(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: '$count سؤال',
      many: '$count سؤالًا',
      few: '$count أسئلة',
      two: 'سؤالان',
      one: 'سؤال واحد',
    );
    return '$_temp0';
  }

  @override
  String questionProgress(String answered, String total) {
    return '$answered من $total مُجاب عنها';
  }

  @override
  String get questionRequired => 'مطلوب';

  @override
  String get questionOptional => 'اختياري';

  @override
  String get questionSend => 'إرسال الجواب';

  @override
  String get questionSendAll => 'إرسال الأجوبة';

  @override
  String get questionSkip => 'تخطّي';

  @override
  String get questionTypeHint => 'أو اكتب جوابك بالمحادثة';

  @override
  String get questionDraftKept => 'أجوبتك محفوظة';

  @override
  String get questionSending => 'يُرسَل…';

  @override
  String get questionAnswered => 'أجبت';

  @override
  String get questionByVoice => 'بالصوت';

  @override
  String get questionSkipped => 'تخطّيته';

  @override
  String get questionExpired => 'انتهت المهلة';

  @override
  String get questionCancelled => 'أُلغي';

  @override
  String get questionReplaced => 'استُبدل';

  @override
  String get questionUpdated => 'تم تحديث السؤال. أجب عن النسخة الجديدة.';

  @override
  String questionChoiceGone(String label) {
    return '«$label» لم يعد متاحًا. اختر غيره.';
  }

  @override
  String get questionWaiting => 'سؤال ينتظر جوابك';

  @override
  String get questionGoTo => 'الانتقال إلى السؤال';

  @override
  String get questionReplyTo => 'جواب على سؤال';

  @override
  String get questionUntie => 'إلغاء الجواب';

  @override
  String get questionViewOnly => 'للعرض فقط';

  @override
  String get questionSayChoice => 'قل الرقم أو الاسم، أو اضغط';

  @override
  String questionChoiceNumber(String number) {
    return 'الخيار $number';
  }
}
