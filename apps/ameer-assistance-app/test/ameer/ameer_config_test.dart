// AMEER configuration rules: production builds need AMEER, release AMEER
// builds need https and never carry the development token.
import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_config.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

void main() {
  String? problem({
    String baseUrl = 'https://ameer.example',
    String webClientId = 'web.apps.googleusercontent.com',
    bool release = false,
    bool devTools = false,
    bool devToken = false,
    bool mock = false,
    bool real = false,
  }) => AmeerConfig.problem(
    baseUrl: baseUrl,
    webClientId: webClientId,
    releaseBuild: release,
    devToolsBuild: devTools,
    devTokenDefined: devToken,
    useMock: mock,
    realBackend: real,
  );

  test('a valid AMEER release build starts', () {
    expect(problem(release: true), isNull);
  });

  test('release AMEER build with a dev token is refused', () {
    expect(
      problem(release: true, devToken: true),
      contains('must not contain NEXA_DEV_SDK_TOKEN'),
    );
    // Debug/profile may have the secrets file around; the token is not
    // compiled in AMEER mode anyway.
    expect(problem(devToken: true), isNull);
  });

  test('release AMEER build over http is refused; debug may use http', () {
    expect(
      problem(baseUrl: 'http://10.0.2.2:8000', release: true),
      contains('https'),
    );
    expect(problem(baseUrl: 'http://10.0.2.2:8000'), isNull);
  });

  test('a store build without AMEER is refused; dev builds keep working', () {
    expect(problem(baseUrl: '', release: true), contains('AMEER_BASE_URL'));
    expect(problem(baseUrl: '', release: true, devTools: true), isNull);
    expect(problem(baseUrl: ''), isNull);
  });

  test('AMEER needs the web client id and excludes mock/real-backend', () {
    expect(problem(webClientId: ''), contains('GOOGLE_WEB_CLIENT_ID'));
    expect(problem(mock: true), contains('NEXA_USE_MOCK'));
    expect(problem(real: true), contains('NEXA_REAL_BACKEND'));
    expect(problem(baseUrl: 'ameer.example'), contains('absolute'));
  });

  test('environment follows the AMEER scheme', () {
    expect(
      AmeerConfig.environmentFor(Uri.parse('https://a.example')),
      NexaEnvironment.production,
    );
    expect(
      AmeerConfig.environmentFor(Uri.parse('http://127.0.0.1:8000')),
      NexaEnvironment.development,
    );
  });

  test('this test build is not in AMEER mode (no defines)', () {
    expect(AmeerConfig.enabled, isFalse);
  });
}
