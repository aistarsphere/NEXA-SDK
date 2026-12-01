# Built-in text of the SDK

The SDK's own widgets (chat, call, voice messages, interactions, tools) take every user-facing string from
`NexaLocalizations` (generated from `packages/star_sphere_ui/lib/l10n/nexa_en.arb` and `nexa_ar.arb`).

- English and Arabic are shipped.
- The built-in Arabic is **neutral Modern Standard Arabic** (owner decision on audit finding UI-07). The SDK does not
  ship a dialect. A test (`packages/star_sphere_ui/test/l10n/l10n_copy_test.dart`) fails when a dialect letter or word
  (گ, چ, هسه, راح, شنو, ماكو, أكو, مو, بعدين, ...) enters `nexa_ar.arb`.
- One idea has one text: retry is "حاول مرة أخرى" (`ixRetry`, `ixActivityRetry`), working is "جارٍ التنفيذ…"
  (`panelWorking`, `ixExecuting`).
- A host app that wants another register, a dialect or its own wording replaces the strings it needs (below).

## Customising built-in text

Subclass the generated class of the language, override the getters / methods you want, and install your delegate with
`NexaLocale.delegatesWith(...)` on your `MaterialApp`. All of these names come from
`package:star_sphere_sdk/star_sphere_sdk.dart`.

```dart
class MyArabic extends NexaLocalizationsAr {
  @override
  String get vmNotSent => 'ما انرسلت';
  @override
  String ixFilterEmpty(String query) => 'ما في شي يطابق «$query»';
}

class MyStrings extends LocalizationsDelegate<NexaLocalizations> {
  const MyStrings();
  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';
  @override
  Future<NexaLocalizations> load(Locale locale) =>
      SynchronousFuture<NexaLocalizations>(MyArabic());
  @override
  bool shouldReload(MyStrings old) => false;
}

MaterialApp(
  supportedLocales: NexaLocale.supported,
  localizationsDelegates: NexaLocale.delegatesWith(const MyStrings()),
  // ...
);
```

Rules:

- Use `NexaLocale.delegatesWith(yours)`, not `[yours, ...NexaLocale.delegates]`. The SDK views build their own
  `Localizations` (their language follows `client.setLanguage`, which may differ from the app's locale), so a delegate
  that is only in the `MaterialApp` list does not reach them. `delegatesWith` also installs a small carrier that every
  SDK view, route, dialog and sheet reads (`NexaLocale.delegatesOf(context)`).
- Your delegate wins for every locale its `isSupported` accepts. Other locales fall through to the SDK's text, so an
  Arabic-only delegate leaves English untouched.
- Return a `SynchronousFuture` from `load`. An asynchronous load shows an empty frame in every SDK view.
- Keep placeholders (`{query}`, `{seconds}`, ...) in the text you return. Mark every member `@override`: if a later SDK
  version removes or renames a key, the analyzer reports it (`override_on_non_overriding_member`), and a changed
  method signature does not compile.
- Without an override nothing changes: `NexaLocale.delegates` still works as before.
- If you embed an SDK view under your own `Localizations` widget, pass `NexaLocale.delegatesOf(context)` (or
  `delegatesWith`) to it.

## The Modern Standard Arabic pass (2026-12-01, UI-07)

No key was renamed, added or removed, and English did not change.

The AMEER app kept the previous wording of these 26 keys (since 2026-12-02 it overrides many more; its own list is `apps/ameer-assistance-app/docs/ARABIC_COPY.md`)
(`apps/ameer-assistance-app/lib/brand/ameer_sdk_strings.dart`), so its users see no change. The last two rows are a
spelling unification ("جاري" → "جارٍ"), not dialect.

| Key | Before | Now (Modern Standard Arabic) |
|---|---|---|
| `voiceUnavailable` | الصوت مو متوفر هسه. جرّب بعد شوية. | الصوت غير متاح الآن. حاول بعد قليل. |
| `cameraOn` | الكاميرا شغّالة | الكاميرا تعمل |
| `ixRestoredNotice` | رجعنا لمراجعتك المفتوحة · راجعها قبل التأكيد | عدنا إلى مراجعتك المفتوحة · راجعها قبل التأكيد |
| `ixSendChangesFirst` | أرسل تعديلاتك أولاً، بعدين أكّد. | أرسل تعديلاتك أولًا، ثم أكّد. |
| `ixFailedGeneric` | ما تمت العملية. | لم تتم العملية. |
| `ixUnknownBody` | ما تأكدنا إذا تمت العملية. لا تعيدها قبل ما نتأكد. | لم نتأكد من إتمام العملية. لا تُعدها قبل أن نتأكد. |
| `ixListReplaced` | استُبدلت القائمة السابقة بهذي | استُبدلت القائمة السابقة بهذه |
| `ixOffline` | غير متصل — راح تتفعّل لما يرجع الاتصال | غير متصل — تُفعَّل عند عودة الاتصال |
| `ixFilterEmpty` | ما في شي يطابق «{query}» | لا شيء يطابق «{query}» |
| `ixActivityNoResults` | ما في نتائج | لا توجد نتائج |
| `ixActivityRetry` | جرّب مرة ثانية | حاول مرة أخرى |
| `ixFormOpenInChat` | افتح بالمحادثة | افتح في المحادثة |
| `composerMicBusy` | المايك مشغول بالمكالمة | الميكروفون مشغول بالمكالمة |
| `vmStop` | وقّف التسجيل | أوقف التسجيل |
| `vmDeleted` | انحذف التسجيل | حُذف التسجيل |
| `vmSecondsLeft` | باقي {seconds} ثواني على الحد الأقصى | بقي {seconds} ثوانٍ على الحد الأقصى |
| `vmMicBlocked` | الميكروفون مقفول للتطبيق | الوصول إلى الميكروفون متوقف |
| `vmRecordFailed` | ما گدرنا نشغّل المايك | تعذّر تشغيل الميكروفون |
| `vmSent` | انرسلت | أُرسلت |
| `vmNotSent` | ما انرسلت | لم تُرسل |
| `vmTranscriptEmpty` | ما انسمع كلام — سجّل مرة ثانية | لم يُسمع كلام — سجّل مرة أخرى |
| `vmAudioFailed` | ما گدرنا نشغّل الصوت | تعذّر تشغيل الصوت |
| `vmUnavailable` | الرسائل الصوتية غير متاحة هسه | الرسائل الصوتية غير متاحة الآن |
| `vmCopied` | انتسخ النص | تم نسخ النص |
| `ixExecuting` | جاري التنفيذ… | جارٍ التنفيذ… |
| `vmRecordingStatus` | جاري التسجيل، {time} | جارٍ التسجيل، {time} |
