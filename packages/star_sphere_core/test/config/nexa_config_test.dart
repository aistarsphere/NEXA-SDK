import 'package:star_sphere_core/star_sphere_core.dart';
import 'package:test/test.dart';

void main() {
  group('StarSphereConfig.validate', () {
    StarSphereConfig base({
      String appId = 'app_1',
      String uri = 'https://gw.example.com',
      NexaEnvironment env = NexaEnvironment.production,
      String lang = 'en',
      Map<String, String> meta = const {},
    }) => StarSphereConfig(
      applicationId: appId,
      gatewayBaseUri: Uri.parse(uri),
      environment: env,
      languageTag: lang,
      clientMetadata: meta,
    );

    test(
      'accepts a sane config',
      () => expect(base().validate, returnsNormally),
    );
    test(
      'rejects empty app id',
      () => expect(
        base(appId: ' ').validate,
        throwsA(isA<ConfigurationException>()),
      ),
    );
    test(
      'rejects http in production',
      () => expect(
        base(uri: 'http://gw').validate,
        throwsA(isA<ConfigurationException>()),
      ),
    );
    test(
      'allows http in development',
      () => expect(
        base(
          uri: 'http://localhost:8080',
          env: NexaEnvironment.development,
        ).validate,
        returnsNormally,
      ),
    );
    group('https everywhere except local development (security review)', () {
      for (final env in NexaEnvironment.values) {
        for (final uri in [
          'http://gw.example.com',
          'http://192.168.1.20:8080',
          'http://10.0.2.3:8080',
          'http://128.0.0.1',
          'http://127.example.com',
          'http://localhost.evil.example',
          'ws://localhost:8080',
          'ftp://localhost',
        ]) {
          test('$uri refused in ${env.name}', () {
            expect(
              base(uri: uri, env: env).validate,
              throwsA(isA<ConfigurationException>()),
            );
          });
        }
      }
      for (final uri in [
        'http://localhost:8080',
        'http://127.0.0.1:43210/nexa/api',
        'http://127.1.2.3',
        'http://[::1]:8080',
        'http://10.0.2.2:8080',
      ]) {
        test('$uri allowed in development only', () {
          expect(
            base(uri: uri, env: NexaEnvironment.development).validate,
            returnsNormally,
          );
          for (final env in [
            NexaEnvironment.staging,
            NexaEnvironment.production,
          ]) {
            expect(
              base(uri: uri, env: env).validate,
              throwsA(isA<ConfigurationException>()),
            );
          }
        });
      }
      test('https is accepted in every environment', () {
        for (final env in NexaEnvironment.values) {
          expect(
            base(uri: 'https://gw.example.com/nexa/api', env: env).validate,
            returnsNormally,
          );
        }
      });
    });
    test(
      'rejects unsupported language',
      () => expect(
        base(lang: 'fr').validate,
        throwsA(isA<ConfigurationException>()),
      ),
    );
    test(
      'rejects credential-looking metadata',
      () => expect(
        base(meta: {'api_key': 'x'}).validate,
        throwsA(isA<ConfigurationException>()),
      ),
    );
  });
}
