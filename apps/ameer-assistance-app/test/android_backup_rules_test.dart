import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

// AUTH-04: nothing this app stores may reach a cloud backup or a
// device-to-device transfer. These files are read as text, so an edit that
// turns backup on again (or drops a domain) fails here.

/// Every `domain` the Auto Backup rules accept
/// (developer.android.com/identity/data/autobackup, "XML config syntax").
const _domains = {
  'root',
  'file',
  'database',
  'sharedpref',
  'external',
  'device_root',
  'device_file',
  'device_database',
  'device_sharedpref',
};

const _main = 'android/app/src/main';

String _read(String path) => File(path).readAsStringSync();

/// The text between `<tag ...>` and `</tag>`.
String _section(String xml, String tag) {
  final m = RegExp(
    '<$tag(?:\\s[^>]*)?>(.*?)</$tag>',
    dotAll: true,
  ).firstMatch(xml.replaceAll(RegExp('<!--.*?-->', dotAll: true), ''));
  expect(m, isNotNull, reason: 'no <$tag> section');
  return m!.group(1)!;
}

/// The domains a section excludes completely (`path="."`).
Set<String> _wholeDomainExcludes(String section) => {
  for (final m in RegExp(
    r'<exclude\s+domain="([^"]+)"\s+path="\."\s*/>',
  ).allMatches(section))
    m.group(1)!,
};

void _expectExcludesEverything(String section) {
  expect(section, isNot(contains('<include')));
  expect(_wholeDomainExcludes(section), _domains);
}

void main() {
  test('the manifest turns backup off and names both rule files', () {
    final manifest = _read('$_main/AndroidManifest.xml');
    final application = RegExp(
      r'<application\s[^>]*>',
      dotAll: true,
    ).firstMatch(manifest)!.group(0)!;
    expect(application, contains('android:allowBackup="false"'));
    expect(
      application,
      contains('android:fullBackupContent="@xml/backup_rules"'),
    );
    expect(
      application,
      contains('android:dataExtractionRules="@xml/data_extraction_rules"'),
    );
  });

  test('Android 11 and lower: every domain is excluded', () {
    _expectExcludesEverything(
      _section(_read('$_main/res/xml/backup_rules.xml'), 'full-backup-content'),
    );
  });

  test('Android 12+: cloud backup and device transfer exclude every '
      'domain', () {
    final rules = _read('$_main/res/xml/data_extraction_rules.xml');
    _expectExcludesEverything(_section(rules, 'cloud-backup'));
    // allowBackup="false" does not stop a device-to-device transfer on
    // every manufacturer's Android 12+, so this section must exist: a
    // missing one means "transfer everything".
    _expectExcludesEverything(_section(rules, 'device-transfer'));
  });

  test('no build-type manifest turns backup on again', () {
    for (final type in ['debug', 'profile']) {
      final file = File('android/app/src/$type/AndroidManifest.xml');
      if (!file.existsSync()) continue;
      expect(file.readAsStringSync(), isNot(contains('allowBackup')));
    }
  });
}
