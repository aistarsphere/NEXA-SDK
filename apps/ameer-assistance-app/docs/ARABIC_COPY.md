# AMEER Arabic copy (Iraqi)

AMEER speaks **Iraqi (Baghdadi) Arabic**: friendly, short, educated; not slang-heavy, not comic. The reference voice is
the assistant greeting ("هلا بيك! ويا أمير، إنت تصير أمير. تفضل، شتحتاج؟") and the first 26 SDK overrides.

This file lists the rules, the glossary and every string changed in the copy pass of 2026-12-01. **A native Iraqi reader
should review it** (see "To review" at the end). English text, keys and the SDK's own Arabic (`packages/**`, neutral
Modern Standard Arabic) did not change.

Where the text lives:

| Text | File |
|---|---|
| App shell (settings, sign-in, account, diagnostics, suggestions) | `lib/assistant/app_strings.dart` |
| SDK screens (chat, call, voice messages, interactions, tools, deletion) | `lib/brand/ameer_sdk_strings.dart` (overrides of the SDK text; see `docs/sdk/BUILT_IN_TEXT.md` for the mechanism) |
| "Build not configured" screen | `lib/not_configured_app.dart` |
| iOS permission prompts | `ios/Runner/ar.lproj/InfoPlist.strings` |
| Notifications | `lib/notifications/**` (not part of this pass) |

## Style rules

1. Dialect goes in sentences. One-word labels that an Iraqi app would also write in standard Arabic stay as they are
   (الإعدادات، حذف، إلغاء، إرسال، تأكيد، إغلاق، المظهر، اللغة، الحساب، الخصوصية، كتم، colour names, diagnostics field names).
2. One word per idea (glossary below), on every screen.
3. Security, permission, privacy, deletion and error texts keep every condition and consequence of the original. Where a
   dialect sentence would blur a clause, the sentence stays in simple standard Arabic ("Kept as is" below).
4. iOS permission prompts are read by Apple's reviewers: light dialect only, and "الميكروفون" (the word iOS Settings
   shows) instead of "المايك".
5. Placeholders, quoted button names («…»), digits, punctuation and length stay as in the original. A text that quotes a
   button uses the button's exact label.
6. «أمير», Google and technical ids never change. Developer-only text is not translated to dialect.
7. Letters گ and چ are used (گدرنا، تحچي), as in the first overrides.

## Glossary

"Not used" applies to the app's own text and to the overridden SDK keys. SDK keys that are not overridden (rare screens,
see "Kept as is") still carry the SDK's standard wording.

| Idea | AMEER wording | Not used |
|---|---|---|
| Retry (button) | جرّب مرة ثانية | حاول مرة أخرى، إعادة المحاولة |
| Retry (short chip) | جرّب | إعادة |
| Try again in a moment / later | جرّب بعد شوية / جرّب بعدين | حاول بعد قليل، حاول لاحقًا |
| Microphone | المايك (iOS prompt only: الميكروفون) | الميكروفون |
| Now | هسه | الآن، حاليًا |
| Not now | مو هسه | ليس الآن |
| Not yet | لحد هسه | بعد |
| Not available | مو متوفر / مو متوفرة | غير متاح |
| Not connected | مو متصل | غير متصل |
| There is no… | ماكو… | لا يوجد، لا توجد، ما في |
| Couldn't… (we) | ما گدرنا + verb | تعذّر |
| Something went wrong | صار خطأ | حدث خطأ |
| Did not complete / happen | ما اكتمل / ما تمت | لم يكتمل، لم تتم، فشل |
| Was deleted / sent / copied / cancelled / refused | انحذف / انرسل / انتسخ / انلغى / انرفض | حُذف، أُرسل، تم…، أُلغي |
| Will… | راح + verb | سـ، سوف، لن (→ ما راح) |
| In progress | جاري… (جاري التحميل، جاري الاتصال) | جارٍ |
| You can / you still can | تگدر / بعدك تگدر | يمكنك، ما زال بإمكانك |
| Can't be undone (impersonal, kept formal) | ما يمكن التراجع عن هذا | |
| So that / in order to | حتى + verb | لـ + مصدر، لكي |
| When | لما | عندما |
| Until | إلى أن | حتى (kept for "so that") |
| With | ويا | مع |
| Speak / say | احچي / گول | تحدّث، قل |
| I'm listening | أسمعك | أستمع إليك |
| Ended (call, conversation, time limit) | خلصت | انتهت (kept for "انتهت صلاحية…": expired) |
| Continue | كمّل / تكمل | تابع، المتابعة |
| This (feminine) | هذي | هذه |
| One (feminine) | وحدة | واحدة |
| Anything / nothing | أي شي / ماكو شي | شيء |
| You | إنت | أنت |
| Welcome | هلا بيك | مرحبًا بك |
| Please / one moment | بلا زحمة | من فضلك، يرجى |
| Sign in / sign out | تسجيل الدخول (verb: سجّل دخولك) / تسجيل الخروج | |
| Settings | الإعدادات | |
| Cancel / delete (buttons) | إلغاء / حذف | |
| Conversation / call / live voice | المحادثة / المكالمة / محادثة صوتية | |
| Assistant / service / device | المساعد / الخدمة / هذا الجهاز | |
| Notifications | الإشعارات | |
| Server | الخادم (SDK word, kept) | |

## App shell: `lib/assistant/app_strings.dart` (35 strings)

| Key | Before | Now |
|---|---|---|
| `historyUnavailable` | سجل المحادثات غير متاح بعد. تستمر المحادثة حتى تبدأ محادثة جديدة. | سجل المحادثات مو متوفر لحد هسه. المحادثة تستمر إلى أن تبدأ محادثة جديدة. |
| `historyServer` | تحتفظ الخدمة بمحادثاتك. افتح السجل لمتابعة محادثة أو إعادة تسميتها أو حذفها. | الخدمة تحتفظ بمحادثاتك. افتح السجل حتى تكمل محادثة أو تغيّر اسمها أو تحذفها. |
| `clearCacheBody` | يحذف الملفات المؤقتة والصور المحفوظة على هذا الجهاز. تبقى محادثاتك لدى الخدمة. | يحذف الملفات المؤقتة والصور المحفوظة على هذا الجهاز. محادثاتك تبقى عند الخدمة. |
| `about` | حول التطبيق | عن التطبيق |
| `deleteData` | حذف بياناتي لدى المساعد | حذف بياناتي عند المساعد |
| `deleteDataBody` | يحذف محادثاتك وملفاتك وأصواتك المحفوظة وتفضيلاتك في هذا التطبيق. لا يمكن التراجع عن ذلك. | يحذف محادثاتك وملفاتك وأصواتك المحفوظة وتفضيلاتك بهذا التطبيق. ما يمكن التراجع عن هذا. |
| `deleteDataDone` | تم حذف بياناتك لدى المساعد. | انحذفت بياناتك عند المساعد. |
| `deleteDataFailed` | تعذّر حذف بياناتك. حاول مرة أخرى. | ما گدرنا نحذف بياناتك. جرّب مرة ثانية. |
| `privacyNote` | يُستخدم الميكروفون فقط أثناء المحادثة الصوتية المباشرة. | المايك يُستخدم فقط أثناء المحادثة الصوتية المباشرة. |
| `notConnectedTitle` | المساعد غير متصل | المساعد مو متصل |
| `notConnectedBody` | هذه النسخة لا تحتوي على خدمة تسجيل دخول بعد، لذلك لا يمكنها بدء محادثة. يمنح خادم مؤسستك الوصول إلى أمير. | هذي النسخة ما بيها خدمة تسجيل دخول لحد هسه، لذلك ما ممكن تبدأ بيها محادثة. الوصول إلى أمير يمنحه خادم مؤسستك. |
| `signInTitle` | مرحبًا بك في أمير | هلا بيك بأمير |
| `signInBody` | سجّل الدخول لمتابعة محادثاتك على كل أجهزتك. | سجّل دخولك حتى تكمل محادثاتك على كل أجهزتك. |
| `signInCancelled` | تم إلغاء تسجيل الدخول. | انلغى تسجيل الدخول. |
| `signInFailed` | تعذّر تسجيل دخولك. حاول مرة أخرى. | ما گدرنا نسجّل دخولك. جرّب مرة ثانية. |
| `signInUnavailable` | تسجيل الدخول غير متاح مؤقتًا. حاول بعد قليل. | تسجيل الدخول مو متوفر مؤقتًا. جرّب بعد شوية. |
| `accountDisabled` | هذا الحساب معطّل. تواصل مع المسؤول. | هذا الحساب معطّل. تواصل ويا المسؤول. |
| `assistantUnavailableTitle` | المساعد غير متاح | المساعد مو متوفر |
| `assistantUnavailableBody` | أنت مسجّل الدخول، لكن المساعد غير متاح حاليًا. حاول بعد قليل. | إنت مسجّل دخولك، لكن المساعد مو متوفر هسه. جرّب بعد شوية. |
| `connectionProblemTitle` | تعذّر الاتصال | ما گدرنا نتصل |
| `connectionProblemBody` | ما زلت مسجّل الدخول. تحقّق من اتصالك وحاول مرة أخرى. | بعدك مسجّل دخولك. تأكد من اتصالك وجرّب مرة ثانية. |
| `tryAgain` | حاول مرة أخرى | جرّب مرة ثانية |
| `signOutConfirmBody` | ستحتاج إلى تسجيل الدخول مرة أخرى لاستخدام المساعد على هذا الجهاز. | راح تحتاج تسجّل دخولك مرة ثانية حتى تستخدم المساعد على هذا الجهاز. |
| `diagnosticsCopied` | تم نسخ معلومات التشخيص | انتسخت معلومات التشخيص |
| `diagNoCall` | لا توجد مكالمة بعد. ابدأ مكالمة لعرض إعداداتها. | ماكو مكالمة لحد هسه. ابدأ مكالمة حتى تشوف إعداداتها. |
| `diagLoading` | جارٍ التحميل… | جاري التحميل… |
| `diagAvailable` | كما أبلغت عنها الخدمة لهذه المكالمة. | مثل ما بلّغت عنها الخدمة لهذي المكالمة. |
| `diagUnavailable` | غير متاح: {reason}. تُعرض آخر قيم معروفة. | مو متوفر: {reason}. نعرض آخر قيم معروفة. |
| `unavailableReason (notFound)` | لا تقدّمها الخدمة | الخدمة ما تقدّمها |
| `unavailableReason (unauthorized)` | تم رفض الوصول | انرفض الوصول |
| `unavailableReason (network)` | لا يوجد اتصال | ماكو اتصال |
| `suggestions[0]` | بماذا يمكنك مساعدتي؟ | بشنو تگدر تساعدني؟ |
| `suggestions[1]` | لخّص لي موضوعًا في ثلاث نقاط | لخّصلي موضوع بثلاث نقاط |
| `suggestions[2]` | ساعدني في كتابة رسالة قصيرة ومهذبة | ساعدني أكتب رسالة قصيرة ومؤدبة |
| `suggestions[3]` | أريدك أن تتحدث بصوتي | أريدك تحچي بصوتي |

`lib/not_configured_app.dart`: "هذه النسخة غير مهيأة." → "هذي النسخة مو مهيأة."

## SDK text: overrides normalised to the glossary (5)

These five were already Iraqi (the first 26 overrides). Their wording changed so that one idea has one word.

| Key | Before | Now |
|---|---|---|
| `vmMicBlocked` | الميكروفون مقفول للتطبيق | المايك مقفول للتطبيق |
| `vmUnavailable` | الرسائل الصوتية غير متاحة هسه | الرسائل الصوتية مو متوفرة هسه |
| `ixOffline` | غير متصل — راح تتفعّل لما يرجع الاتصال | مو متصل — راح تتفعّل لما يرجع الاتصال |
| `ixFilterEmpty` | ما في شي يطابق «{query}» | ماكو شي يطابق «{query}» |
| `ixActivityNoResults` | ما في نتائج | ماكو نتائج |

The other 21 of the first 26 overrides did not change (table in `docs/sdk/BUILT_IN_TEXT.md`).

## SDK text: new overrides (158)

The keys AMEER users meet in normal use. "Before" is the SDK's Modern Standard Arabic, which other host apps still get.

| Key | English | Before (SDK) | Now (AMEER) |
|---|---|---|---|
| `retry` | Retry | إعادة المحاولة | جرّب مرة ثانية |
| `connecting` | Connecting… | جارٍ الاتصال… | جاري الاتصال… |
| `thinking` | Thinking… | جارٍ التفكير… | جاري التفكير… |
| `messageFailed` | Couldn't send this message. | تعذّر إرسال هذه الرسالة. | ما انرسلت هذي الرسالة. |
| `sessionEnded` | This chat has ended. | انتهت هذه المحادثة. | خلصت هذي المحادثة. |
| `sessionEndedQuota` | You've reached the usage limit for this chat. | لقد وصلت إلى حد الاستخدام لهذه المحادثة. | وصلت لحد الاستخدام بهذي المحادثة. |
| `sessionError` | Something went wrong. Please try again. | حدث خطأ ما. يرجى المحاولة مرة أخرى. | صار خطأ. جرّب مرة ثانية. |
| `offline` | You're offline. Messages will fail until you reconnect. | أنت غير متصل بالإنترنت. لن تُرسل الرسائل حتى تعود للاتصال. | إنت مو متصل بالإنترنت. الرسائل ما راح تنرسل إلى أن يرجع الاتصال. |
| `quotaWarning` | {remaining} messages left | تبقّى {remaining} رسالة | باقي {remaining} رسالة |
| `toolRunning` | Working on it… | جارٍ العمل عليه… | جاري العمل عليه… |
| `toolFailed` | This step failed. | فشلت هذه الخطوة. | ما تمت هذي الخطوة. |
| `toolCancelled` | Cancelled. Nothing was shared. | أُلغي. لم تتم مشاركة أي شيء. | انلغى. ما تمت مشاركة أي شي. |
| `openNow` | Open now | مفتوح الآن | مفتوح هسه |
| `permissionMicrophoneTitle` | Microphone access | الوصول إلى الميكروفون | الوصول للمايك |
| `permissionMicrophoneBody` | Allow microphone access to talk with the assistant. | اسمح بالوصول إلى الميكروفون للتحدث مع المساعد. | اسمح بالوصول للمايك حتى تحچي ويا المساعد. |
| `permissionDeny` | Not now | ليس الآن | مو هسه |
| `reconnecting` | Reconnecting… | جارٍ إعادة الاتصال… | جاري إعادة الاتصال… |
| `authError` | We couldn't verify your access. Please try again. | تعذّر التحقق من صلاحية الوصول. يرجى المحاولة مرة أخرى. | ما گدرنا نتأكد من صلاحية الوصول. جرّب مرة ثانية. |
| `sessionExpired` | Your session expired. Start again to continue. | انتهت صلاحية الجلسة. ابدأ من جديد للمتابعة. | انتهت صلاحية الجلسة. ابدأ من جديد حتى تكمل. |
| `rateLimited` | Too many requests. Please wait a moment. | طلبات كثيرة جداً. يرجى الانتظار قليلاً. | الطلبات هواية. انتظر شوية. |
| `semanticsMessageFailed` | Message failed to send | تعذّر إرسال الرسالة | ما انرسلت الرسالة |
| `chatEmptyTitle` | How can I help you today? | كيف يمكنني مساعدتك اليوم؟ | شلون أگدر أساعدك اليوم؟ |
| `chatEmptyBody` | Ask anything by text, or start a live voice conversation. | اسأل أي شيء كتابةً، أو ابدأ محادثة صوتية مباشرة. | اسأل أي شي بالكتابة، أو ابدأ محادثة صوتية مباشرة. |
| `messageCopied` | Copied | تم النسخ | انتسخ |
| `assistantStartVoice` | Talk live | تحدّث مباشرة | احچي مباشرة |
| `assistantHomeBody` | Type your question, or talk to me live. | اكتب سؤالك، أو تحدّث معي مباشرة. | اكتب سؤالك، أو احچي ويّاي مباشرة. |
| `voiceRetry` | Try again | حاول مرة أخرى | جرّب مرة ثانية |
| `voiceStateConnecting` | Connecting… | جارٍ الاتصال… | جاري الاتصال… |
| `voiceStateListening` | Listening | أستمع إليك | أسمعك |
| `voiceStateUserSpeaking` | Go on, I'm listening | تفضّل، أنا أستمع | تفضل، أسمعك |
| `voiceStateThinking` | Thinking… | جارٍ التفكير… | جاري التفكير… |
| `voiceStateAiSpeaking` | Speaking | يتحدث | يحچي |
| `voiceStateBargeIn` | Listening to you… | أستمع إليك… | أسمعك… |
| `voiceReconnected` | Reconnected | عاد الاتصال | رجع الاتصال |
| `voiceAgentIssue` | Sorry, I couldn't answer that. Please say it again. | عذرًا، تعذّر الرد. قلها مرة أخرى. | عذرًا، الرد ما طلع. گولها مرة ثانية. |
| `voiceStateReconnecting` | Reconnecting… | جارٍ إعادة الاتصال… | جاري إعادة الاتصال… |
| `voiceStateModelBusy` | The assistant is busy, hold on… | المساعد مشغول، لحظة من فضلك… | المساعد مشغول، لحظة بلا زحمة… |
| `voiceStateMicrophoneDenied` | Microphone access is off | الوصول إلى الميكروفون غير مفعّل | الوصول للمايك مو مفعّل |
| `voiceStateQuotaExceeded` | Voice limit reached | وصلت إلى حد المحادثات الصوتية | وصلت لحد المحادثات الصوتية |
| `voiceStateEnded` | Call ended | انتهت المكالمة | خلصت المكالمة |
| `voiceTranscriptYou` | You | أنت | إنت |
| `voiceAgentWaiting` | Waiting for the assistant to join… | بانتظار انضمام المساعد… | ننتظر المساعد ينضم… |
| `semanticsMuteButton` | Mute microphone | كتم الميكروفون | كتم المايك |
| `semanticsUnmuteButton` | Unmute microphone | إلغاء كتم الميكروفون | إلغاء كتم المايك |
| `voiceHintIdle` | Voice and captions start when you tap Start | يبدأ الصوت والنص عند الضغط على ابدأ | الصوت والنص يبدون لما تضغط ابدأ |
| `voiceHintListening` | Speak anytime | تحدّث في أي وقت | احچي بأي وقت |
| `voiceHintUserSpeaking` | Pause briefly when you finish | توقّف قليلًا عندما تنتهي | وقّف شوية لما تخلّص |
| `voiceHintTranscribing` | Turning your speech into text | نحوّل كلامك إلى نص | نحوّل كلامك لنص |
| `voiceHintAiSpeaking` | Talk anytime to interrupt | تحدّث في أي وقت للمقاطعة | احچي بأي وقت حتى تقاطع |
| `voiceHintBargeIn` | Go ahead, I'm listening | تفضّل، أنا أستمع | تفضل، أسمعك |
| `voiceHintMuted` | Unmute to talk | ألغِ الكتم لتتحدث | الغي الكتم حتى تحچي |
| `voiceHintWeakNetwork` | Audio may be delayed. Captions stay on. | قد يتأخر الصوت، وتبقى النصوص ظاهرة. | يمكن يتأخر الصوت، والنصوص تبقى ظاهرة. |
| `voiceHintDisconnected` | Tap Retry to reconnect | اضغط «حاول مرة أخرى» لإعادة الاتصال | اضغط «جرّب مرة ثانية» حتى يرجع الاتصال |
| `voiceHintReconnecting` | Nothing is lost while we reconnect | لن يضيع شيء أثناء إعادة الاتصال | ما راح يضيع شي أثناء إعادة الاتصال |
| `voiceHintModelBusy` | It will continue automatically | سيستمر تلقائيًا | راح يكمّل تلقائيًا |
| `voiceHintMicrophoneDenied` | You can still type | ما زال بإمكانك الكتابة | بعدك تگدر تكتب |
| `voiceHintQuotaExceeded` | Text chat still works | المحادثة النصية ما زالت متاحة | المحادثة النصية بعدها متوفرة |
| `voiceCaptionsEmpty` | Captions of both sides appear here | تظهر هنا نصوص الطرفين | نصوص الطرفين تطلع هنا |
| `voiceFlagMuted` | Mic muted | الميكروفون مكتوم | المايك مكتوم |
| `voiceResume` | Resume | استئناف | كمّل |
| `voiceNoticeReplyFailed` | That reply could not be played. Keep talking, the call is still on. | تعذّر تشغيل هذا الرد. تابع الحديث، فالمكالمة مستمرة. | ما گدرنا نشغّل هذا الرد. كمّل حچيك، المكالمة مستمرة. |
| `audioBusyInCall` | Not available during a call | غير متاح أثناء المكالمة | مو متوفر أثناء المكالمة |
| `cameraExplain` | Point the camera at what you want to show. Nothing is shared until you tap Use photo. | وجّه الكاميرا إلى ما تريد عرضه. لن تتم مشاركة أي شيء قبل أن تضغط «استخدام الصورة». | وجّه الكاميرا على اللي تريد تعرضه. ما راح تتم مشاركة أي شي قبل ما تضغط «استخدام الصورة». |
| `cameraDenied` | Camera access is off. Allow it in Settings to take a photo. | الوصول إلى الكاميرا متوقف. اسمح به من الإعدادات لالتقاط صورة. | الوصول للكاميرا متوقف. اسمح بيه من الإعدادات حتى تلتقط صورة. |
| `cameraUnavailable` | The camera isn't available on this device. | الكاميرا غير متاحة على هذا الجهاز. | الكاميرا مو متوفرة على هذا الجهاز. |
| `cameraError` | The camera couldn't start. | تعذّر تشغيل الكاميرا. | ما گدرنا نشغّل الكاميرا. |
| `toolNotNow` | Not now | ليس الآن | مو هسه |
| `locationApproveBody` | Your location is read once for this request and is not tracked. | يُقرأ موقعك مرة واحدة لهذا الطلب ولا يتم تتبّعه. | موقعك ينقرأ مرة وحدة لهذا الطلب وما يتم تتبّعه. |
| `cameraApproveBody` | Take one photo to show. You review it before it is shared. | التقط صورة واحدة لعرضها. ستراجعها قبل مشاركتها. | التقط صورة وحدة حتى تعرضها. راح تراجعها قبل مشاركتها. |
| `locationWorking` | Getting your location… | جارٍ تحديد موقعك… | جاري تحديد موقعك… |
| `locationDenied` | Location access is off. | الوصول إلى الموقع متوقف. | الوصول للموقع متوقف. |
| `locationTimeout` | Couldn't get a location in time. | تعذّر تحديد الموقع في الوقت المحدد. | ما گدرنا نحدد الموقع بالوقت المحدد. |
| `locationFailed` | Couldn't get your location. | تعذّر تحديد موقعك. | ما گدرنا نحدد موقعك. |
| `toolDeclined` | Not shared. | لم تتم المشاركة. | ما تمت المشاركة. |
| `attachmentUploading` | Uploading… | جارٍ الرفع… | جاري الرفع… |
| `attachmentFailed` | Upload failed | فشل الرفع | ما تم الرفع |
| `attachmentCancelled` | Cancelled | أُلغي | انلغى |
| `toolStateCancelled` | Cancelled | أُلغي | انلغى |
| `toolLocationApproval` | Share your location once? Nothing is shared until you allow it. | مشاركة موقعك مرة واحدة؟ لا تتم مشاركة أي شيء قبل أن تسمح. | مشاركة موقعك مرة وحدة؟ ما تتم مشاركة أي شي قبل ما تسمح. |
| `toolCameraApproval` | Take a photo to show? The camera opens only after you allow it. | التقاط صورة لعرضها؟ لا تُفتح الكاميرا إلا بعد أن تسمح. | التقاط صورة لعرضها؟ الكاميرا ما تنفتح إلا بعد ما تسمح. |
| `toolDenied` | Access was denied. You can continue without it or allow it in Settings. | تم رفض الوصول. يمكنك المتابعة بدونه أو السماح به من الإعدادات. | انرفض الوصول. تگدر تكمل بدونه أو تسمح بيه من الإعدادات. |
| `toolUnavailable` | This isn't available on this device. | هذا غير متاح على هذا الجهاز. | هذا مو متوفر على هذا الجهاز. |
| `toolError` | It didn't complete. Nothing was changed. | لم يكتمل. لم يتغير شيء. | ما اكتمل. ما تغيّر شي. |
| `toolApprovalPersonal` | Allow the assistant to use “{name}”? Nothing is shared until you allow it. | السماح للمساعد باستخدام «{name}»؟ لا تتم مشاركة أي شيء قبل أن تسمح. | تسمح للمساعد يستخدم «{name}»؟ ما تتم مشاركة أي شي قبل ما تسمح. |
| `toolApprovalExternal` | Allow the assistant to “{name}”? This opens outside the app. | السماح للمساعد بـ«{name}»؟ سيُفتح هذا خارج التطبيق. | تسمح للمساعد بـ«{name}»؟ هذا راح ينفتح خارج التطبيق. |
| `toolWorking` | Working… | جارٍ التنفيذ… | جاري التنفيذ… |
| `panelWorking` | Working on it… | جارٍ التنفيذ… | جاري التنفيذ… |
| `tcNotNow` | Not now | ليس الآن | مو هسه |
| `tcRunning` | Working… | جارٍ التنفيذ… | جاري التنفيذ… |
| `tcSending` | Sending the result… | جارٍ إرسال النتيجة… | جاري إرسال النتيجة… |
| `tcFailed` | Didn't complete | لم يكتمل | ما اكتمل |
| `tcExpired` | Expired: no answer in time | انتهت المهلة دون رد | خلصت المهلة بدون رد |
| `tcCancelled` | Cancelled | أُلغي | انلغى |
| `tcJobStarted` | Started. You can keep chatting. | بدأ التنفيذ. يمكنك متابعة المحادثة. | بدأ التنفيذ. تگدر تكمل المحادثة. |
| `tcRateLimited` | The source is busy. Try again later. | المصدر مشغول. حاول لاحقًا. | المصدر مشغول. جرّب بعدين. |
| `tcGpuBusy` | The image service is busy right now (it's kept free for live voice). Try again in a moment. | خدمة الصور مشغولة الآن (محجوزة للمحادثة الصوتية). حاول مرة أخرى بعد قليل. | خدمة الصور مشغولة هسه (محجوزة للمحادثة الصوتية). جرّب مرة ثانية بعد شوية. |
| `tcTryAgain` | Something went wrong. Try again. | حدث خطأ. حاول مرة أخرى. | صار خطأ. جرّب مرة ثانية. |
| `tcCouldNotRun` | The assistant couldn't run this. | تعذّر على المساعد تنفيذ ذلك. | المساعد ما گدر ينفّذ هذا. |
| `tcAssetDeleted` | File deleted | تم حذف الملف | انحذف الملف |
| `tcDeleteAssetBody` | It will be removed from the conversation for good. | سيُحذف من المحادثة نهائيًا. | راح ينحذف من المحادثة نهائيًا. |
| `tcDeleteFailed` | The file couldn't be deleted. | تعذّر حذف الملف. | ما گدرنا نحذف الملف. |
| `duiLoading` | Loading… | جارٍ التحميل… | جاري التحميل… |
| `duiEmpty` | Nothing to show here. | لا يوجد شيء لعرضه هنا. | ماكو شي ينعرض هنا. |
| `duiError` | Something went wrong. Nothing was changed. | حدث خطأ. لم يتغير شيء. | صار خطأ. ما تغيّر شي. |
| `duiConfirmBody` | Do you want to continue? | هل تريد المتابعة؟ | تريد تكمل؟ |
| `duiStepCancelled` | Cancelled | أُلغي | انلغى |
| `duiNotDelivered` | Couldn't send that to the assistant. Try again. | تعذر إرسال ذلك إلى المساعد. حاول مرة أخرى. | ما گدرنا نرسل هذا للمساعد. جرّب مرة ثانية. |
| `placesLoading` | Searching nearby… | جارٍ البحث بالقرب منك… | جاري البحث قريب منك… |
| `placesEmpty` | No places found nearby. | لم يُعثر على أماكن قريبة. | ما لگينا أماكن قريبة. |
| `placesLocationDenied` | Searching nearby needs your location. | يحتاج البحث القريب إلى موقعك. | البحث القريب يحتاج موقعك. |
| `placesError` | Couldn't load places. | تعذّر تحميل الأماكن. | ما گدرنا نحمّل الأماكن. |
| `placesOpenNow` | Open now | مفتوح الآن | مفتوح هسه |
| `directionsFailed` | Couldn't open maps. | تعذّر فتح الخرائط. | ما گدرنا نفتح الخرائط. |
| `historyEmpty` | No conversations saved on this device yet. | لا توجد محادثات محفوظة على هذا الجهاز بعد. | ماكو محادثات محفوظة على هذا الجهاز لحد هسه. |
| `listEmpty` | No conversations yet. Start one by typing or by talking. | لا توجد محادثات بعد. ابدأ واحدة بالكتابة أو بالتحدث. | ماكو محادثات لحد هسه. ابدأ وحدة بالكتابة أو بالحچي. |
| `historyLoadFailed` | Couldn't load history. | تعذّر تحميل السجل. | ما گدرنا نحمّل السجل. |
| `deletionWorking` | Deleting… | جارٍ الحذف… | جاري الحذف… |
| `scopeNoteAllConversations` | Every chat and call in your history is deleted from this device and from the service. This can't be undone. | تُحذف كل المحادثات والمكالمات في سجلك من هذا الجهاز ومن الخدمة. لا يمكن التراجع عن ذلك. | كل المحادثات والمكالمات بسجلك راح تنحذف من هذا الجهاز ومن الخدمة. ما يمكن التراجع عن هذا. |
| `deletionLocalDone` | Removed from this device | حُذف من هذا الجهاز | انحذف من هذا الجهاز |
| `deletionServerUnavailable` | Server deletion isn't available yet, so nothing was deleted on the server. | حذف البيانات من الخادم غير متاح بعد، لذلك لم يُحذف شيء من الخادم. | حذف البيانات من الخادم مو متوفر لحد هسه، لذلك ما انحذف شي من الخادم. |
| `deletionConfirmed` | Deleted on the server | حُذف من الخادم | انحذف من الخادم |
| `deletionPartial` | Partly deleted: {count} items couldn't be removed. | حُذف جزئيًا: تعذّر حذف {count} عناصر. | انحذف جزئيًا: ما گدرنا نحذف {count} عناصر. |
| `deletionServerFailed` | The service didn't confirm the deletion. | لم تؤكد الخدمة الحذف. | الخدمة ما أكدت الحذف. |
| `deletionRetry` | Retry | إعادة المحاولة | جرّب مرة ثانية |
| `ixTapToConfirm` | Tap Confirm to continue | اضغط «تأكيد» للمتابعة | اضغط «تأكيد» حتى تكمل |
| `ixSayYes` | You can also say yes | يمكنك أيضًا أن تقول «نعم» | تگدر هم تگول «نعم» |
| `ixHighRisk` | Please review this carefully before you confirm. | يرجى مراجعة هذا بعناية قبل التأكيد. | راجع هذا بعناية قبل التأكيد. |
| `ixStateFailed` | This didn't go through | لم تتم العملية | ما تمت العملية |
| `ixStateOutcomeUnknown` | We couldn't confirm whether this went through | تعذّر التأكد مما إذا تمت العملية | ما تأكدنا إذا تمت العملية |
| `ixStateRejected` | Declined | تم الرفض | انرفض |
| `ixStateCancelled` | Cancelled | أُلغي | انلغى |
| `ixReviewUpdated` | This review was updated. Please check it again before confirming. | تم تحديث هذه المراجعة. يرجى مراجعتها مرة أخرى قبل التأكيد. | تحدّثت هذي المراجعة. راجعها مرة ثانية قبل التأكيد. |
| `ixSendFailed` | Couldn't send. Try again. | تعذّر الإرسال. حاول مرة أخرى. | ما انرسل. جرّب مرة ثانية. |
| `ixBusyRetry` | Try again when the reply finishes. | حاول مرة أخرى عند انتهاء الرد. | جرّب مرة ثانية لما يخلص الرد. |
| `ixRetry` | Try again | حاول مرة أخرى | جرّب مرة ثانية |
| `ixFixFields` | Some fields need attention. | بعض الحقول تحتاج إلى مراجعة. | بعض الحقول تحتاج مراجعة. |
| `ixChecking` | Checking… | جارٍ التحقق… | جاري التحقق… |
| `ixActivityFailed` | Couldn't finish: {tool} | تعذّر الإكمال: {tool} | ما اكتمل: {tool} |
| `ixVoiceSayHint` | Say the name or number: “the first”, “the second”… | قل الاسم أو الرقم — «الأول»، «الثاني»… | گول الاسم أو الرقم — «الأول»، «الثاني»… |
| `ixSurfaceLoading` | Loading… | يتم التحميل… | جاري التحميل… |
| `ixSayYesInCall` | Say “confirm” or “no”, or tap | قل «أكّد» أو «لا»، أو اضغط | گول «أكّد» أو «لا»، أو اضغط |
| `vmTooShort` | Too short — tap once to record | التسجيل قصير جداً — اضغط مرة للتسجيل | التسجيل كلش قصير — اضغط مرة للتسجيل |
| `vmWaitingNetwork` | Waiting for connection | بانتظار الاتصال | ننتظر الاتصال |
| `vmTapToRetry` | Tap to retry | اضغط للإعادة | اضغط وجرّب مرة ثانية |
| `vmRetry` | Retry | إعادة | جرّب |
| `vmTranscriptFailed` | Couldn't transcribe | تعذّر النص | ما طلع النص |
| `vmTranscriptUnavailable` | Speech to text isn't available | تحويل الصوت لنص غير متاح | تحويل الصوت لنص مو متوفر |
| `vmAudioUnavailable` | Audio unavailable | الصوت غير متاح | الصوت مو متوفر |
| `audioFailed` | The audio couldn't be played. | تعذّر تشغيل الصوت. | ما گدرنا نشغّل الصوت. |
| `voiceSwitching` | Switching to the new voice… | جارٍ التبديل إلى الصوت الجديد… | جاري التبديل للصوت الجديد… |
| `panelOpenToContinue` | Open to continue | افتح للمتابعة | افتح حتى تكمل |
| `toolStateUnavailable` | Unavailable | غير متاح | مو متوفر |
| `tcUnavailable` | Not available: {reason} | غير متاح: {reason} | مو متوفر: {reason} |
| `tcGpuBlocked` | The AI service can't run this right now. | خدمة الذكاء الاصطناعي لا تستطيع تنفيذ ذلك الآن. | خدمة الذكاء الاصطناعي ما تگدر تنفّذ هذا هسه. |
| `duiPartial` | Loading more… | جارٍ تحميل المزيد… | جاري تحميل المزيد… |
| `duiDisabled` | Not available right now. | غير متاح حاليًا. | مو متوفر هسه. |
| `ixIssueOptionDisabled` | This option isn't available | هذا الخيار غير متاح | هذا الخيار مو متوفر |
| `recMicDenied` | Microphone access is off. Allow it in Settings to record. | الوصول إلى الميكروفون متوقف. فعّله من الإعدادات للتسجيل. | الوصول للمايك متوقف. فعّله من الإعدادات حتى تسجّل. |

## iOS permission prompts: `ios/Runner/ar.lproj/InfoPlist.strings` (4)

| Key | Before | Now |
|---|---|---|
| `NSMicrophoneUsageDescription` | يستخدم أمير الميكروفون للمحادثات الصوتية المباشرة مع المساعد، وللرسائل الصوتية التي تسجّلها في المحادثة، وعند طلبك فقط لتسجيل عيّنة صوتية قصيرة. | يستخدم أمير الميكروفون للمحادثات الصوتية المباشرة ويا المساعد، وللرسائل الصوتية اللي تسجّلها بالمحادثة، وعند طلبك فقط لتسجيل عيّنة صوتية قصيرة. |
| `NSCameraUsageDescription` | يستخدم أمير الكاميرا فقط عندما تختار التقاط صورة لعرضها على المساعد. | يستخدم أمير الكاميرا فقط لما تختار التقاط صورة لعرضها على المساعد. |
| `NSLocationWhenInUseUsageDescription` | يقرأ أمير موقعك مرة واحدة، فقط عندما تطلب شيئًا قريبًا منك أو تختار مشاركته. | يقرأ أمير موقعك مرة وحدة، فقط لما تطلب شي قريب منك أو تختار مشاركته. |
| `NSPhotoLibraryUsageDescription` | يفتح أمير مكتبة الصور فقط عندما تختار صورة لعرضها على المساعد. | يفتح أمير مكتبة الصور فقط لما تختار صورة لعرضها على المساعد. |

`android/app/src/main/res/values-ar/strings.xml` holds only the app name (أمير): no change.

## Kept as is (reviewed)

- **Precision first (standard Arabic kept):** the SDK's `scopeNoteLocalCache`, `scopeNoteEverything` (billing and
  security-audit retention), `scopeNoteDefault`, `retentionDefault`, `recIntro`, `voiceIdentityNotApplied`,
  `toolNotDelivered`, `attachmentNotSent`, `referenceNotSent`, `historyResumeUnavailable`, `historyCacheNote`; the app's
  `deleteAllConversationsBody` (already reads naturally in Iraqi) and `tokenExpiredTitle`.
- **Labels that are the same in Iraqi usage:** الإعدادات، إغلاق، اللغة، المظهر، النظام، فاتح، داكن، ألوان التطبيق، المحادثات،
  حذف كل المحادثات، مسح الذاكرة المؤقتة، الخصوصية، حذف، إلغاء، الحساب، تسجيل الخروج، محادثة صوتية، مكالمة مباشرة، محادثة جديدة،
  إنهاء المكالمة، مكالمة أمير، مساعدك الذكي، نعم، لا، تحديث، نسخ التشخيص, the diagnostics field names, and the SDK's one-word
  buttons and tool names.
- **Google's wording:** "تسجيل الدخول باستخدام Google".
- **Theme names** (`lib/brand/labeeb_theme_controller.dart`): colour names, no dialect form.
- **Developer-only text:** `devTokenBody`, `developer`, `developerOnly`, `playground`, `playgroundBody`, `lib/dev/**`.
- **SDK plural texts** (`ixRefCount`, `ixMoreLines`) and rarely seen SDK text (Jira, dynamic-UI edge states, server
  "not available yet" notes, file-type errors) stay Modern Standard Arabic.

## To review (native Iraqi reader, owner)

1. `ماكو` replaced `ما في` in two of the first overrides (`ixFilterEmpty`, `ixActivityNoResults`), and three more were
   normalised (table above). If the owner prefers the earlier wording, revert these five and change the glossary rows.
2. `المايك` in the app, `الميكروفون` in the iOS permission prompt: intended, but a deliberate exception.
3. Words that are clearly dialect and may feel too informal for some screens: `هواية` (`rateLimited`), `كلش`
   (`vmTooShort`), `بلا زحمة` (`voiceStateModelBusy`), `شلون` (`chatEmptyTitle`), `بشنو` (first suggestion), `لخّصلي`.
4. `vmRetry` is the single word "جرّب" (it sits after another text, e.g. "ما طلع النص · جرّب"); `vmTapToRetry` is
   "اضغط وجرّب مرة ثانية".
5. `voiceStateAiSpeaking` "يحچي", `voiceStateListening` "أسمعك", `voiceHintUserSpeaking` "وقّف شوية لما تخلّص".
6. `connectionProblemTitle` "ما گدرنا نتصل" (was "تعذّر الاتصال") and `voiceAgentIssue` "عذرًا، الرد ما طلع. گولها مرة ثانية.".
   "No longer" has no unambiguous short Iraqi form here ("بعد" also means "after" and "yet"), so `ixNotAnswerable`
   and `tcClosed` stay standard Arabic.
7. `privacyNote` says the microphone is used only during a live voice conversation, in both languages. The iOS prompt
   also lists voice messages and a voice sample. The meaning was not changed here; the owner should decide the text.
8. `docs/sdk/BUILT_IN_TEXT.md` still says AMEER overrides "exactly these 26 keys". The list is now in
   `AmeerNexaLocalizationsAr.overriddenKeys`.
9. Notification text (`lib/notifications/**`) is still Modern Standard Arabic.
