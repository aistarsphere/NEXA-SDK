// A host replaces some of the SDK's built-in text (UI-07): the override
// installed on the host `MaterialApp` with `NexaLocale.delegatesWith` must
// reach the SDK views, which build their own `Localizations`.
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

const _hostHint = 'نص التطبيق المضيف';
const _hostTitle = 'عنوان المضيف';
const _hostStart = 'ابدأ من المضيف';

class _HostAr extends NexaLocalizationsAr {
  @override
  String get composerHint => _hostHint;

  @override
  String get chatTitle => _hostTitle;

  @override
  String get voiceStart => _hostStart;
}

class _HostStrings extends LocalizationsDelegate<NexaLocalizations> {
  const _HostStrings();

  @override
  bool isSupported(Locale locale) => locale.languageCode == 'ar';

  @override
  Future<NexaLocalizations> load(Locale locale) =>
      SynchronousFuture<NexaLocalizations>(_HostAr());

  @override
  bool shouldReload(_HostStrings old) => false;
}

void main() {
  late StarSphereClient client;

  setUp(() async {
    client = await StarSphere.initialize(
      config: testConfig().copyWith(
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
          grantedCapabilities: const {
            NexaCapability.textChat,
            NexaCapability.liveVoice,
          },
        ),
        voiceTransport: MockRealtimeVoiceTransport(),
        voiceProvisioner: MockVoiceProvisioner(),
      ),
    );
  });
  tearDown(() => client.dispose());

  Widget host(Widget home, {bool override = true}) => MaterialApp(
    supportedLocales: NexaLocale.supported,
    localizationsDelegates: override
        ? NexaLocale.delegatesWith(const _HostStrings())
        : NexaLocale.delegates,
    home: home,
  );

  testWidgets('chat view: the host text wins for ar, even when the host '
      'app itself is in English', (tester) async {
    client.setLanguage('ar');
    await tester.pumpWidget(host(Scaffold(body: client.chatView())));
    await tester.pumpAndSettle();
    expect(find.text(_hostHint), findsOneWidget);
    expect(find.text('اكتب رسالة'), findsNothing);
  });

  testWidgets('chat view: a locale the host does not cover keeps the SDK '
      'text', (tester) async {
    client.setLanguage('en');
    await tester.pumpWidget(host(Scaffold(body: client.chatView())));
    await tester.pumpAndSettle();
    expect(find.text('Message'), findsOneWidget);
  });

  testWidgets('chat view: without an override the SDK text is unchanged', (
    tester,
  ) async {
    client.setLanguage('ar');
    await tester.pumpWidget(
      host(Scaffold(body: client.chatView()), override: false),
    );
    await tester.pumpAndSettle();
    expect(find.text('اكتب رسالة'), findsOneWidget);
  });

  testWidgets('full-screen chat route (openChat): app bar and composer', (
    tester,
  ) async {
    client.setLanguage('ar');
    await tester.pumpWidget(
      host(
        Builder(
          builder: (context) => TextButton(
            onPressed: () => client.openChat(context),
            child: const Text('go'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
    expect(find.text(_hostTitle), findsOneWidget);
    expect(find.text(_hostHint), findsOneWidget);
  });

  testWidgets('assistant view', (tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.reset);
    client.setLanguage('ar');
    await tester.pumpWidget(
      host(client.assistantView(brand: const NexaBrand(name: 'HOST'))),
    );
    await tester.pumpAndSettle();
    expect(find.text(_hostHint), findsOneWidget);
    expect(find.text('اكتب رسالة'), findsNothing);
  });

  testWidgets('voice view', (tester) async {
    client.setLanguage('ar');
    await tester.pumpWidget(host(Scaffold(body: client.voiceView())));
    await tester.pumpAndSettle();
    expect(find.text(_hostStart), findsOneWidget);
    expect(find.text('ابدأ الصوت'), findsNothing);
  });
}
