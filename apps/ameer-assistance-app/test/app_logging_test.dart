// AUTH-11: a build without the developer tools (a store build) prints
// nothing; a debug or QA build logs as before.

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/app_logging.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void main() {
  late List<String?> printed;
  late DebugPrintCallback original;

  void record(String? message, {int? wrapWidth}) => printed.add(message);

  setUp(() {
    printed = [];
    original = debugPrint;
  });
  tearDown(() => debugPrint = original);

  group('AUTH-11 debugPrint', () {
    test('without dev tools it discards every line', () {
      debugPrint = debugPrintFor(devTools: false, current: record);

      debugPrint('[ameer] startup: stored session found');
      debugPrint('[nexa warn] gateway said: something from the server');

      expect(printed, isEmpty);
    });

    test('with dev tools it is left exactly as it was', () {
      expect(debugPrintFor(devTools: true, current: record), same(record));
    });
  });

  group('AUTH-11 SDK logger', () {
    test('without dev tools the SDK gets no logger (its default discards '
        'everything)', () {
      expect(sdkLoggerFor(devTools: false), isNull);
    });

    test('with dev tools SDK lines go to debugPrint, so the QA log mirror '
        'still sees them', () {
      debugPrint = record;

      sdkLoggerFor(
        devTools: true,
      )!.log(NexaLogLevel.warning, 'refresh failed', error: 'code');

      expect(printed, ['[nexa warning] refresh failed code']);
    });

    test('with dev tools a line without an error has no trailing text', () {
      debugPrint = record;

      sdkLoggerFor(devTools: true)!.log(NexaLogLevel.info, 'connected');

      expect(printed, ['[nexa info] connected']);
    });
  });
}
