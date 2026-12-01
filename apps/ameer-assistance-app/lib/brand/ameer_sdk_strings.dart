import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// AMEER's wording of the Star Sphere SDK's built-in Arabic text.
///
/// The SDK ships neutral Modern Standard Arabic (audit UI-07). AMEER speaks
/// Iraqi Arabic in the chat, call and voice-message surfaces, so the keys
/// below keep the Iraqi text its users already know. Every other key, and
/// English, is the SDK's own.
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
  String get ixOffline => 'غير متصل — راح تتفعّل لما يرجع الاتصال';

  @override
  String ixFilterEmpty(String query) => 'ما في شي يطابق «$query»';

  @override
  String get ixActivityNoResults => 'ما في نتائج';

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
  String get vmMicBlocked => 'الميكروفون مقفول للتطبيق';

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
  String get vmUnavailable => 'الرسائل الصوتية غير متاحة هسه';

  @override
  String get vmCopied => 'انتسخ النص';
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
