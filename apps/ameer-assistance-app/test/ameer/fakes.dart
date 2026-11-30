// Fakes for the AMEER auth tests: an HTTP-level AMEER Backend (no network),
// Google, secure storage and an SDK client factory on mock transports.
import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:nexa_example/ameer/ameer_api.dart';
import 'package:nexa_example/ameer/ameer_auth_provider.dart';
import 'package:nexa_example/ameer/ameer_session_store.dart';
import 'package:nexa_example/ameer/google_id_tokens.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

typedef Handler = FutureOr<http.Response> Function(http.Request request);

http.Response json(int status, Object body, {Map<String, String>? headers}) =>
    http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json', ...?headers},
    );

http.Response err(int status, String code, {Map<String, String>? headers}) =>
    json(status, {
      'error': {'code': code, 'message': 'm', 'retryable': status >= 429},
    }, headers: headers);

Map<String, Object?> tokensBody(String access, String refresh) => {
  'access_token': access,
  'token_type': 'Bearer',
  'expires_in': 900,
  'refresh_token': refresh,
  'refresh_expires_in': 2592000,
  'user': {
    'id': 'usr_1',
    'display_name': 'Test User',
    'email': 'test@example.com',
    'picture': null,
  },
};

Map<String, Object?> grantBody({
  String token = 'nxs_1',
  Duration? ttl,
  String applicationId = 'app_ameer',
}) => {
  'token': token,
  'expires_at': DateTime.now()
      .toUtc()
      .add(ttl ?? const Duration(minutes: 15))
      .toIso8601String(),
  'scopes': ['chat:session', 'voice:session'],
  'application_id': applicationId,
  'base_url': 'https://star.test/nexa/api',
};

/// AMEER Backend over `MockClient`. Each path has a queue of handlers; the
/// last one repeats. Every request is recorded (method, path, bearer).
final class FakeAmeer {
  FakeAmeer({List<String>? events}) : events = events ?? [];

  /// Shared ordering log (sign-out order test).
  final List<String> events;
  final requests =
      <({String path, String? bearer, Map<String, Object?> body})>[];
  final _routes = <String, List<Handler>>{};

  void on(String path, Handler h) => (_routes[path] ??= []).add(h);

  int count(String path) => requests.where((r) => r.path == path).length;

  List<String?> bearers(String path) => [
    for (final r in requests)
      if (r.path == path) r.bearer,
  ];

  late final http.Client client = MockClient((req) async {
    final path = req.url.path.replaceFirst('/base', '');
    final auth = req.headers['Authorization'];
    requests.add((
      path: path,
      bearer: auth?.replaceFirst('Bearer ', ''),
      body: req.body.isEmpty
          ? const {}
          : jsonDecode(req.body) as Map<String, Object?>,
    ));
    if (path == '/v1/auth/logout') events.add('ameer.logout');
    final q = _routes[path];
    if (q == null || q.isEmpty) return err(404, 'not_found');
    final h = q.length > 1 ? q.removeAt(0) : q.first;
    return h(req);
  });

  AmeerApi api() =>
      AmeerApi(baseUri: Uri.parse('https://ameer.test/base'), client: client);
}

final class FakeGoogle implements GoogleIdTokens {
  FakeGoogle({List<String>? events}) : events = events ?? [];
  final List<String> events;
  int initializeCalls = 0;
  int signInCalls = 0;
  int signOutCalls = 0;

  /// What the next sign-in does: return an id token or throw.
  FutureOr<String> Function() next = () => 'google-id-token';

  @override
  Future<void> initialize() async => initializeCalls++;

  @override
  Future<String> signIn() async {
    signInCalls++;
    return next();
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    events.add('google.signOut');
  }
}

final class RecordingStore extends InMemoryAmeerSessionStore {
  RecordingStore({AmeerTokens? tokens, List<String>? events})
    : events = events ?? [],
      super(tokens);
  final List<String> events;
  Object? readError;

  /// Runs inside [clear], after the storage is empty (race tests).
  Future<void> Function()? afterClear;

  @override
  Future<AmeerTokens?> read() async {
    if (readError case final e?) throw e;
    return super.read();
  }

  @override
  Future<void> clear() async {
    events.add('storage.clear');
    await super.clear();
    await afterClear?.call();
  }
}

/// `StarSphere.initialize` on mock transports with the AMEER provider.
final class FakeClientFactory {
  FakeClientFactory({List<String>? events}) : events = events ?? [];
  final List<String> events;
  final created = <StarSphereClient>[];
  final providers = <AmeerAuthProvider>[];
  final grants = <AmeerStarSphereGrant>[];

  Future<StarSphereClient> call(
    AmeerAuthProvider auth,
    AmeerStarSphereGrant grant,
  ) async {
    providers.add(auth);
    grants.add(grant);
    final client = await StarSphere.initialize(
      config: StarSphereConfig(
        applicationId: grant.applicationId,
        gatewayBaseUri: grant.baseUrl,
        environment: NexaEnvironment.production,
        requestedCapabilities: const {NexaCapability.textChat},
      ),
      auth: auth,
      history: NexaHistoryOptions(cache: InMemoryHistoryStore()),
      overrides: NexaOverrides(
        chatTransport: MockChatTransport(
          tokenDelay: Duration.zero,
          thinkDelay: Duration.zero,
        ),
      ),
    );
    client.authState.addListener(() {
      if (client.authState.value == StarSphereAuthState.signedOut &&
          !events.contains('sdk.signOut')) {
        events.add('sdk.signOut');
      }
    });
    created.add(client);
    return client;
  }
}
