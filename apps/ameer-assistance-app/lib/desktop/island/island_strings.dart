import 'package:flutter/widgets.dart';
import 'package:nexa_example/desktop/island/island_model.dart';

/// Desktop island strings (English and Modern Standard Arabic).
final class IslandStrings {
  const IslandStrings._(this._ar);

  final bool _ar;

  static IslandStrings of(BuildContext context) =>
      IslandStrings._(Localizations.localeOf(context).languageCode == 'ar');

  String _t(String en, String ar) => _ar ? ar : en;

  String phase(IslandPhase p, {bool muted = false}) => switch (p) {
    IslandPhase.waking => _t('Yes?', 'نعم؟'),
    IslandPhase.connecting => _t('Connecting…', 'جارٍ الاتصال…'),
    IslandPhase.listening when muted => _t('Muted', 'الميكروفون مكتوم'),
    IslandPhase.listening => _t('Listening', 'أستمع إليك'),
    IslandPhase.thinking => _t('Thinking…', 'أفكر…'),
    IslandPhase.speaking => _t('Speaking', 'أتحدث'),
    IslandPhase.error => _t('Voice is unavailable', 'الصوت غير متاح'),
    IslandPhase.ended => _t('Conversation ended', 'انتهت المحادثة'),
  };

  String get mute => _t('Mute', 'كتم');
  String get unmute => _t('Unmute', 'إلغاء الكتم');
  String get end => _t('End', 'إنهاء');
  String get retry => _t('Try again', 'إعادة المحاولة');
  String get openInApp => _t('Open in AMEER', 'فتح في أمير');
  String get expand => _t('Show more', 'عرض المزيد');
  String get collapse => _t('Show less', 'عرض أقل');
  String get micDenied => _t(
    'Allow the microphone for AMEER in System Settings',
    'اسمح لأمير باستخدام الميكروفون من إعدادات النظام',
  );
  String get openSettings => _t('Open Settings', 'فتح الإعدادات');
}
