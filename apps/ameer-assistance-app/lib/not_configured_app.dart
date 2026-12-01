import 'package:flutter/material.dart';

/// AUTH-18: runs [validate] (`ExampleConfig.validate`). A refused build
/// configuration (a `StateError`) gives the screen to show instead of the
/// app; a valid one gives null. Without this the error stopped `main()`
/// before `runApp` and the user saw a blank screen.
///
/// The reason is printed for developers only (`debugPrint` is a no-op in
/// builds without the developer tools) and never shown.
Widget? notConfiguredScreen(void Function() validate) {
  try {
    validate();
    return null;
  } on StateError catch (e) {
    debugPrint('[config] ${e.message}');
    return const NotConfiguredApp();
  }
}

/// A static screen: no assets, no SDK, no configuration details.
class NotConfiguredApp extends StatelessWidget {
  const NotConfiguredApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      home: Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: Builder(
                builder: (context) {
                  final style = Theme.of(context).textTheme.titleMedium;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        'This build is not configured.',
                        key: const Key('not_configured_en'),
                        textAlign: TextAlign.center,
                        textDirection: TextDirection.ltr,
                        style: style,
                      ),
                      const SizedBox(height: 12),
                      Directionality(
                        textDirection: TextDirection.rtl,
                        child: Text(
                          'هذه النسخة غير مهيأة.',
                          key: const Key('not_configured_ar'),
                          textAlign: TextAlign.center,
                          style: style,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
