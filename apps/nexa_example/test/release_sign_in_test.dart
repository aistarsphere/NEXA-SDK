// Release builds must be able to sign in, or refuse to start (never ship
// the "assistant not connected" placeholder silently).
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/example_config.dart';

void main() {
  test('an internal test release with the dev token can sign in', () {
    expect(
      ExampleConfig.signInProblem(
        realBackend: true,
        useMock: false,
        devToken: 'tok',
        debugBuild: false,
      ),
      isNull,
    );
  });

  test('a release without any sign-in is refused with a clear reason', () {
    final problem = ExampleConfig.signInProblem(
      realBackend: true,
      useMock: false,
      devToken: '',
      debugBuild: false,
    );
    expect(problem, contains('cannot sign in'));
    expect(problem, contains('NEXA_DEV_TOOLS=true'));
  });

  test('mock and local-gateway builds need no dev token', () {
    for (final (real, mock) in [(false, false), (true, true)]) {
      expect(
        ExampleConfig.signInProblem(
          realBackend: real,
          useMock: mock,
          devToken: '',
          debugBuild: false,
        ),
        isNull,
      );
    }
  });
}
