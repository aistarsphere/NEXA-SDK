import 'package:flutter/widgets.dart';

/// Notification Center strings (English and Modern Standard Arabic). The
/// notification texts themselves come from AMEER Backend, already
/// localised for the language the device registered with.
final class NotificationStrings {
  const NotificationStrings._(this.ar);

  final bool ar;

  static NotificationStrings of(BuildContext context) => NotificationStrings._(
    Localizations.localeOf(context).languageCode == 'ar',
  );

  String _t(String en, String a) => ar ? a : en;

  String get title => _t('Notifications', 'الإشعارات');
  String get open => _t('Open notifications', 'فتح الإشعارات');
  String unreadBadge(int n) => _t(
    n == 1 ? '1 unread notification' : '$n unread notifications',
    switch (n) {
      1 => 'إشعار واحد غير مقروء',
      2 => 'إشعاران غير مقروءين',
      >= 3 && <= 10 => '$n إشعارات غير مقروءة',
      _ => '$n إشعارًا غير مقروء',
    },
  );
  String get center => _t('Notification Center', 'مركز الإشعارات');
  String get all => _t('All', 'الكل');
  String get unread => _t('Unread', 'غير المقروءة');
  String get markAllRead => _t('Mark all as read', 'تعليم الكل كمقروء');
  String get markRead => _t('Mark as read', 'تعليم كمقروء');
  String get delete => _t('Delete', 'حذف');
  String get deleted => _t('Notification deleted', 'تم حذف الإشعار');
  String get undo => _t('Undo', 'تراجع');
  String get today => _t('Today', 'اليوم');
  String get yesterday => _t('Yesterday', 'أمس');
  String get thisWeek => _t('This week', 'هذا الأسبوع');
  String get earlier => _t('Earlier', 'سابقًا');
  String get justNow => _t('Now', 'الآن');
  String minutesAgo(int m) => _t('$m min', 'منذ $m د');
  String hoursAgo(int h) => _t('$h h', 'منذ $h س');

  String get emptyTitle => _t('No notifications yet', 'لا توجد إشعارات بعد');
  String get emptyBody => _t(
    'Updates about your requests and messages from AMEER will appear here.',
    'ستظهر هنا تحديثات طلباتك والرسائل من أمير.',
  );
  String get caughtUpTitle => _t("You're all caught up", 'لا جديد');
  String get caughtUpBody =>
      _t('You have no unread notifications.', 'لا توجد إشعارات غير مقروءة.');
  String get loadFailedTitle =>
      _t("Couldn't load notifications", 'تعذّر تحميل الإشعارات');
  String get loadFailedBody => _t(
    'Check your connection and try again.',
    'تحقّق من اتصالك وحاول مرة أخرى.',
  );
  String get refreshFailed => _t(
    "Couldn't update. Showing what's on this device.",
    'تعذّر التحديث. تُعرض الإشعارات المحفوظة على هذا الجهاز.',
  );
  String get tryAgain => _t('Try again', 'حاول مرة أخرى');
  String get loadMore => _t('Show older', 'عرض الأقدم');

  String get offTitle => _t('Notifications are off', 'الإشعارات متوقفة');
  String get offBody => _t(
    "Turn them on to hear about your requests even when AMEER isn't open.",
    'فعّلها لتصلك تحديثات طلباتك حتى عندما لا يكون أمير مفتوحًا.',
  );
  String get turnOn => _t('Turn on', 'تفعيل');
  String get openSettings => _t('Open settings', 'فتح الإعدادات');

  String get unavailable =>
      _t('This item is no longer available.', 'هذا العنصر لم يعد متاحًا.');
  String get stale => _t('Earlier update', 'تحديث سابق');
  String get staleNote => _t(
    'A newer update replaced this one. Ask AMEER for the current status.',
    'وصل تحديث أحدث بعد هذا. اسأل أمير عن الحالة الحالية.',
  );
  String get openAction => _t('Open', 'فتح');
  String get close => _t('Close', 'إغلاق');

  // Preferences.
  String get preferences => _t('Notification settings', 'إعدادات الإشعارات');
  String get preferencesIntro => _t(
    'Choose what AMEER sends to your phone. Everything still appears in '
        'your notification list.',
    'اختر ما يرسله أمير إلى هاتفك. تبقى كل الإشعارات في قائمة الإشعارات.',
  );
  String get preferencesLoadFailed =>
      _t("Couldn't load your settings.", 'تعذّر تحميل الإعدادات.');
  String get preferencesSaveFailed =>
      _t("Couldn't save. Try again.", 'تعذّر الحفظ. حاول مرة أخرى.');

  /// A category's name: the contract's categories are translated; any
  /// other (a new provider's) is shown as the server names it.
  String categoryTitle(String c) => switch (c) {
    'orders' => _t('Orders', 'الطلبات'),
    'reservations' => _t('Reservations', 'الحجوزات'),
    'assistant' => _t('Assistant', 'المساعد'),
    'account' => _t('Account', 'الحساب'),
    _ => _humanize(c),
  };

  static String _humanize(String c) {
    final words = c.replaceAll(RegExp('[_.-]+'), ' ').trim();
    if (words.isEmpty) return c;
    return words[0].toUpperCase() + words.substring(1);
  }

  String? categoryBody(String c) => switch (c) {
    'orders' => _t(
      'Order status and delivery updates',
      'حالة الطلبات وتحديثات التوصيل',
    ),
    'reservations' => _t(
      'Booking confirmations and changes',
      'تأكيد الحجوزات وتغييراتها',
    ),
    'assistant' => _t('Messages from AMEER', 'رسائل من أمير'),
    'account' => _t('Your account and security', 'حسابك والأمان'),
    _ => null,
  };

  // Settings.
  String get settingsOn => _t('On', 'مفعّلة');
  String get settingsOff => _t('Off', 'متوقفة');
  String get settingsUnavailable => _t(
    'Alerts not set up in this build',
    'التنبيهات غير مهيّأة في هذه النسخة',
  );
}
