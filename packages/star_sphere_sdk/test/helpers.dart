import 'dart:async';

import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

StarSphereConfig testConfig({
  String lang = 'en',
  Uri? gateway,
  NexaEventDelivery delivery = NexaEventDelivery.serverSentEvents,
  int maxReconnectAttempts = 5,
  Duration eventPollInterval = const Duration(milliseconds: 1),
}) => StarSphereConfig(
  applicationId: 'app_test',
  gatewayBaseUri: gateway ?? Uri.parse('http://localhost:1'),
  environment: NexaEnvironment.development,
  languageTag: lang,
  requestedCapabilities: const {
    NexaCapability.textChat,
    NexaCapability.toolCalling,
    NexaCapability.richResults,
  },
  eventDelivery: delivery,
  eventPollInterval: eventPollInterval,
  maxReconnectAttempts: maxReconnectAttempts,
);

MockChatTransport fastMock() =>
    MockChatTransport(tokenDelay: Duration.zero, thinkDelay: Duration.zero);

Future<StarSphereClient> initMockClient({
  ChatTransport? transport,
  StarSphereAuthProvider? auth,
  NexaPermissionHandler? permissions,
  NexaLogger? logger,
  String lang = 'en',
  StarSphereConfig? config,
}) => StarSphere.initialize(
  config: config ?? testConfig(lang: lang),
  auth: auth ?? MockAuthProvider(),
  overrides: NexaOverrides(
    chatTransport: transport ?? fastMock(),
    permissionHandler: permissions,
    logger: logger,
  ),
);

/// Polls [condition] until true or [timeout] elapses (real time).
Future<void> waitFor(
  bool Function() condition, {
  Duration timeout = const Duration(seconds: 10),
  String? reason,
}) async {
  final deadline = DateTime.now().add(timeout);
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException(reason ?? 'waitFor timed out');
    }
    await Future<void>.delayed(const Duration(milliseconds: 10));
  }
}

Future<void> settle([int ms = 30]) =>
    Future<void>.delayed(Duration(milliseconds: ms));
