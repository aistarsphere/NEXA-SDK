import 'package:flutter/widgets.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart'
    show NexaEffectiveConfigUnavailableReason, VoiceIsolationRuntimeState;

/// Host-app chrome strings (the SDK localises its own widgets). English and
/// Iraqi Arabic (see docs/ARABIC_COPY.md), following the SDK's language
/// setting.
final class AppStrings {
  const AppStrings._(this._ar);

  final bool _ar;

  static AppStrings of(BuildContext context) =>
      AppStrings._(Localizations.localeOf(context).languageCode == 'ar');

  /// Without a context (the call notification is built outside the tree).
  static AppStrings ofCode(String languageCode) =>
      AppStrings._(languageCode == 'ar');

  String _t(String en, String ar) => _ar ? ar : en;

  // Call notification (Android in-call foreground service).
  String get callNotificationTitle => _t('AMEER call', 'مكالمة أمير');
  String get callNotificationEnd => _t('End call', 'إنهاء المكالمة');

  String get appName => _t('AMEER', 'أمير');
  String get assistantSubtitle => _t('Your assistant', 'مساعدك الذكي');
  String get liveVoice => _t('Live voice', 'محادثة صوتية');
  String get liveConversation => _t('Live conversation', 'مكالمة مباشرة');
  String get newConversation => _t('New conversation', 'محادثة جديدة');
  String get newConversationStarted =>
      _t('Started a new conversation', 'بدأت محادثة جديدة');
  String get settings => _t('Settings', 'الإعدادات');
  String get close => _t('Close', 'إغلاق');

  String get language => _t('Language', 'اللغة');
  String get appearance => _t('Appearance', 'المظهر');
  String get system => _t('System', 'النظام');
  String get light => _t('Light', 'فاتح');
  String get dark => _t('Dark', 'داكن');
  String get colorTheme => _t('Color theme', 'ألوان التطبيق');
  String get conversations => _t('Conversations', 'المحادثات');
  String get historyUnavailable => _t(
    'Conversation history isn\'t available yet. A conversation lasts until '
        'you start a new one.',
    'سجل المحادثات مو متوفر لحد هسه. المحادثة تستمر إلى أن تبدأ محادثة جديدة.',
  );
  String get historyServer => _t(
    'Your conversations are kept by the service. Open History to continue '
        'one, rename it or delete it.',
    'الخدمة تحتفظ بمحادثاتك. افتح السجل حتى تكمل محادثة أو تغيّر اسمها أو '
        'تحذفها.',
  );
  String get deleteAllConversations =>
      _t('Delete all conversations', 'حذف كل المحادثات');
  String get deleteAllConversationsBody => _t(
    'Removes every chat and call from this device and the service.',
    'يحذف كل المحادثات والمكالمات من هذا الجهاز ومن الخدمة.',
  );
  String get clearCache => _t('Clear cache', 'مسح الذاكرة المؤقتة');
  String get clearCacheBody => _t(
    'Removes temporary files and images kept on this device. Your '
        'conversations stay on the service.',
    'يحذف الملفات المؤقتة والصور المحفوظة على هذا الجهاز. محادثاتك تبقى '
        'عند الخدمة.',
  );
  String get about => _t('About', 'عن التطبيق');
  String get privacy => _t('Privacy', 'الخصوصية');
  String get deleteData =>
      _t('Delete my assistant data', 'حذف بياناتي عند المساعد');
  String get deleteDataBody => _t(
    'Deletes your conversations, files, saved voices and preferences in '
        'this app. This can\'t be undone.',
    'يحذف محادثاتك وملفاتك وأصواتك المحفوظة وتفضيلاتك بهذا التطبيق. '
        'ما يمكن التراجع عن هذا.',
  );
  String get delete => _t('Delete', 'حذف');
  String get cancel => _t('Cancel', 'إلغاء');
  String get deleteDataDone =>
      _t('Your assistant data was deleted.', 'انحذفت بياناتك عند المساعد.');
  String get deleteDataFailed => _t(
    "Your data couldn't be deleted. Try again.",
    'ما گدرنا نحذف بياناتك. جرّب مرة ثانية.',
  );
  String version(String v) => _t('Version $v', 'الإصدار $v');
  String get privacyNote => _t(
    'The microphone is used only during a live conversation, and when '
        'you record a voice message or a voice sample you asked for.',
    'المايك يُستخدم فقط أثناء المحادثة الصوتية المباشرة، ولما تسجّل رسالة '
        'صوتية أو عيّنة صوتية إنت طلبتها.',
  );

  String get notConnectedTitle =>
      _t('Assistant not connected', 'المساعد مو متصل');
  String get notConnectedBody => _t(
    'This build has no sign-in service yet, so it can\'t start a '
        'conversation. Access to AMEER is issued by your organisation\'s '
        'server.',
    'هذي النسخة ما بيها خدمة تسجيل دخول لحد هسه، لذلك ما ممكن تبدأ '
        'بيها محادثة. الوصول إلى أمير يمنحه خادم مؤسستك.',
  );
  String get tokenExpiredTitle => _t('Access expired', 'انتهت صلاحية الوصول');
  String get devTokenBody => _t(
    'Development build: put a short-lived SDK token in your secrets file '
        '(NEXA_DEV_SDK_TOKEN) and rebuild with:',
    'نسخة تطوير: ضع رمز SDK قصير الصلاحية في ملف الأسرار '
        '(NEXA_DEV_SDK_TOKEN) ثم أعد البناء باستخدام:',
  );

  // AMEER sign-in (AMEER mode only).
  String get signInTitle => _t('Welcome to AMEER', 'هلا بيك بأمير');
  String get signInBody => _t(
    'Sign in to continue your conversations on every device.',
    'سجّل دخولك حتى تكمل محادثاتك على كل أجهزتك.',
  );
  String get signInWithGoogle =>
      _t('Sign in with Google', 'تسجيل الدخول باستخدام Google');
  String get signInCancelled =>
      _t('Sign-in was cancelled.', 'انلغى تسجيل الدخول.');
  String get signInFailed => _t(
    "Couldn't sign you in. Try again.",
    'ما گدرنا نسجّل دخولك. جرّب مرة ثانية.',
  );
  String get signInUnavailable => _t(
    'Sign-in is temporarily unavailable. Try again in a moment.',
    'تسجيل الدخول مو متوفر مؤقتًا. جرّب بعد شوية.',
  );
  String get accountDisabled => _t(
    'This account is disabled. Contact your administrator.',
    'هذا الحساب معطّل. تواصل ويا المسؤول.',
  );
  String get assistantUnavailableTitle =>
      _t('Assistant unavailable', 'المساعد مو متوفر');
  String get assistantUnavailableBody => _t(
    "You're signed in, but the assistant isn't available right now. Try "
        'again in a moment.',
    'إنت مسجّل دخولك، لكن المساعد مو متوفر هسه. جرّب بعد شوية.',
  );
  String get connectionProblemTitle => _t("Can't connect", 'ما گدرنا نتصل');
  String get connectionProblemBody => _t(
    "You're still signed in. Check your connection and try again.",
    'بعدك مسجّل دخولك. تأكد من اتصالك وجرّب مرة ثانية.',
  );
  String get tryAgain => _t('Try again', 'جرّب مرة ثانية');
  String get account => _t('Account', 'الحساب');
  String get signOut => _t('Sign out', 'تسجيل الخروج');
  String get signOutConfirmBody => _t(
    'You will need to sign in again to use the assistant on this device.',
    'راح تحتاج تسجّل دخولك مرة ثانية حتى تستخدم المساعد على هذا الجهاز.',
  );

  String get developer => _t('Developer', 'المطوّر');
  String get developerOnly =>
      _t('Visible in development builds only.', 'يظهر في نسخ التطوير فقط.');
  String get playground => _t('SDK playground', 'ساحة تجربة SDK');
  String get playgroundBody => _t(
    'Embedded and modal chat, the voice event log and theme overrides.',
    'المحادثة المضمّنة والنافذة، وسجل أحداث الصوت، وتخصيص المظهر.',
  );
  String get diagnostics => _t('Diagnostics', 'التشخيص');

  // Settings → Voice call → Diagnostics (effective configuration).
  String get voiceCall => _t('Voice call', 'المكالمة الصوتية');
  String get unknown => _t('Unknown', 'غير معروف');
  String get yes => _t('Yes', 'نعم');
  String get no => _t('No', 'لا');
  String get refresh => _t('Refresh', 'تحديث');
  String get copyDiagnostics => _t('Copy diagnostics', 'نسخ التشخيص');
  String get diagnosticsCopied =>
      _t('Diagnostics copied', 'انتسخت معلومات التشخيص');
  String get diagNoCall => _t(
    'No call yet. Start a call to see its configuration.',
    'ماكو مكالمة لحد هسه. ابدأ مكالمة حتى تشوف إعداداتها.',
  );
  String get diagLoading => _t('Loading…', 'جاري التحميل…');
  String get diagAvailable => _t(
    'As reported by the service for this call.',
    'مثل ما بلّغت عنها الخدمة لهذي المكالمة.',
  );
  String diagUnavailable(String reason, {required bool lastKnown}) => _t(
    'Unavailable: $reason${lastKnown ? '. Showing the last known values.' : ''}',
    'مو متوفر: $reason${lastKnown ? '. نعرض آخر قيم معروفة.' : ''}',
  );
  String unavailableReason(NexaEffectiveConfigUnavailableReason? r) =>
      switch (r) {
        NexaEffectiveConfigUnavailableReason.notFound => _t(
          'not provided by the service',
          'الخدمة ما تقدّمها',
        ),
        NexaEffectiveConfigUnavailableReason.unauthorized => _t(
          'access refused',
          'انرفض الوصول',
        ),
        NexaEffectiveConfigUnavailableReason.network => _t(
          'no connection',
          'ماكو اتصال',
        ),
        NexaEffectiveConfigUnavailableReason.invalidResponse => _t(
          'unreadable response',
          'استجابة غير مقروءة',
        ),
        NexaEffectiveConfigUnavailableReason.other ||
        null => _t('error', 'خطأ'),
      };
  String isolationRuntime(VoiceIsolationRuntimeState state) => switch (state) {
    VoiceIsolationRuntimeState.active => _t('Active', 'نشط'),
    VoiceIsolationRuntimeState.bypassed => _t('Bypassed', 'متجاوَز'),
    VoiceIsolationRuntimeState.failed => _t('Failed', 'فشل'),
    VoiceIsolationRuntimeState.unknown => unknown,
  };
  String get diagSessionId => _t('Session ID', 'معرّف الجلسة');
  String get diagProfileName => _t('Configuration', 'الإعداد');
  String get diagProfileCode => _t('Configuration code', 'رمز الإعداد');
  String get diagProfileVersion => _t('Version', 'الإصدار');
  String get diagActivatedAt => _t('Activated at', 'وقت التفعيل');
  String get diagSource => _t('Source', 'المصدر');
  String get diagSttProvider =>
      _t('Speech recognition provider', 'مزوّد التعرّف على الكلام');
  String get diagSttModel =>
      _t('Speech recognition model', 'نموذج التعرّف على الكلام');
  String get diagLlmProvider =>
      _t('Language model provider', 'مزوّد النموذج اللغوي');
  String get diagLlmModel => _t('Language model', 'النموذج اللغوي');
  String get diagTtsProvider =>
      _t('Speech provider', 'مزوّد تحويل النص إلى كلام');
  String get diagTtsModel => _t('Speech model', 'نموذج تحويل النص إلى كلام');
  String get diagTtsVoice => _t('Voice', 'الصوت');
  String get diagIsolationMode => _t('Voice isolation mode', 'وضع عزل الصوت');
  String get diagIsolationEnabled =>
      _t('Voice isolation enabled', 'عزل الصوت مفعّل');
  String get diagIsolationRuntime =>
      _t('Voice isolation state', 'حالة عزل الصوت');
  String get diagIsolationDetail =>
      _t('Voice isolation detail', 'تفاصيل عزل الصوت');
  String get diagResolvedAt => _t('Resolved at', 'وقت التحديد');
  String get diagFetchedAt => _t('Fetched at', 'وقت الجلب');

  List<String> suggestions() => _ar
      ? const [
          'بشنو تگدر تساعدني؟',
          'لخّصلي موضوع بثلاث نقاط',
          'ساعدني أكتب رسالة قصيرة ومؤدبة',
          'أريدك تحچي بصوتي',
        ]
      : const [
          'What can you help me with?',
          'Summarise a topic for me in three points',
          'Help me write a short, polite message',
          'I want you to speak in my voice',
        ];

  static List<String> suggestionsFor(String languageCode) =>
      AppStrings._(languageCode == 'ar').suggestions();
}
