// AUTH-12 (iOS): ios/scripts/check_dev_tools.sh, run by the "Check Dev
// Tools" build phase, stops an archive (ACTION=install) of a Release
// configuration whose dart-defines turn the developer tools on, and nothing
// else. The script is run here with the environment Xcode gives it.
@TestOn('mac-os || linux')
library;

import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

const _script = 'ios/scripts/check_dev_tools.sh';

String _b64(String define) => base64.encode(utf8.encode(define));

/// DART_DEFINES as Flutter writes it: comma-separated base64 entries.
String _defines(List<String> defines) => defines.map(_b64).join(',');

Future<ProcessResult> _run({
  String? configuration,
  String? action,
  String? dartDefines,
}) => Process.run(
  '/bin/sh',
  [_script],
  includeParentEnvironment: false,
  environment: {
    'PATH': '/usr/bin:/bin',
    'CONFIGURATION': ?configuration,
    'ACTION': ?action,
    'DART_DEFINES': ?dartDefines,
  },
);

void main() {
  final devTools = _defines(['NEXA_LANGUAGE=ar', 'NEXA_DEV_TOOLS=true']);

  group('refused', () {
    test(
      'Release archive with NEXA_DEV_TOOLS=true (not the first entry)',
      () async {
        final r = await _run(
          configuration: 'Release',
          action: 'install',
          dartDefines: devTools,
        );
        expect(r.exitCode, 1);
        expect(r.stderr, contains('NEXA_DEV_TOOLS=true'));
        expect(r.stderr, contains('flutter build ipa'));
      },
    );

    test('the only entry', () async {
      final r = await _run(
        configuration: 'Release',
        action: 'install',
        dartDefines: _defines(['NEXA_DEV_TOOLS=true']),
      );
      expect(r.exitCode, 1);
    });

    test('a Release-<flavor> configuration', () async {
      final r = await _run(
        configuration: 'Release-prod',
        action: 'install',
        dartDefines: devTools,
      );
      expect(r.exitCode, 1);
    });

    test('never prints DART_DEFINES or another decoded entry', () async {
      final secret = _b64('NEXA_DEV_SDK_TOKEN=secret-value');
      final r = await _run(
        configuration: 'Release',
        action: 'install',
        dartDefines: '$secret,${_b64('NEXA_DEV_TOOLS=true')}',
      );
      expect(r.exitCode, 1);
      final out = '${r.stdout}${r.stderr}';
      expect(out, isNot(contains(secret)));
      expect(out, isNot(contains('secret-value')));
    });
  });

  group('allowed', () {
    Future<void> allowed({
      String? configuration,
      String? action,
      String? dartDefines,
    }) async {
      final r = await _run(
        configuration: configuration,
        action: action,
        dartDefines: dartDefines,
      );
      expect(r.exitCode, 0, reason: '${r.stderr}');
      expect('${r.stdout}${r.stderr}', isEmpty);
    }

    test(
      'Release build for a tethered device (ACTION=build) with dev tools',
      () => allowed(
        configuration: 'Release',
        action: 'build',
        dartDefines: devTools,
      ),
    );

    test('Debug and Profile, also as an archive', () async {
      for (final configuration in ['Debug', 'Profile']) {
        for (final action in ['build', 'install']) {
          await allowed(
            configuration: configuration,
            action: action,
            dartDefines: devTools,
          );
        }
      }
    });

    test(
      'Release archive without the define',
      () => allowed(
        configuration: 'Release',
        action: 'install',
        dartDefines: _defines(['NEXA_LANGUAGE=ar']),
      ),
    );

    test(
      'Release archive with NEXA_DEV_TOOLS=false',
      () => allowed(
        configuration: 'Release',
        action: 'install',
        dartDefines: _defines(['NEXA_DEV_TOOLS=false']),
      ),
    );

    test('Release archive with empty or missing DART_DEFINES', () async {
      await allowed(configuration: 'Release', action: 'install');
      await allowed(
        configuration: 'Release',
        action: 'install',
        dartDefines: '',
      );
    });

    test(
      'an entry that is not base64 is skipped',
      () => allowed(
        configuration: 'Release',
        action: 'install',
        dartDefines: '%%%not-base64%%%,${_b64('A=b')}',
      ),
    );

    test(
      'the text inside another value does not count',
      () => allowed(
        configuration: 'Release',
        action: 'install',
        dartDefines: _defines([
          'FOO=NEXA_DEV_TOOLS=true',
          'NEXA_DEV_TOOLS=true ',
          'NEXA_DEV_TOOLS=TRUE',
        ]),
      ),
    );

    test('no Xcode environment at all', () => allowed());
  });
}
