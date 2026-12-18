import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

typedef LocReq = ({String method, String path, Object? body});

/// A gateway that records every request and answers from [routes].
final class LocGateway implements HttpClientAdapter {
  final List<LocReq> requests = [];
  final Map<String, (int, Object?) Function(LocReq)> routes = {};

  /// Set: every request fails without a response (no network).
  bool offline = false;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    Object? body = options.data;
    if (requestStream != null) {
      final bytes = await requestStream.expand((c) => c).toList();
      body = jsonDecode(utf8.decode(bytes));
    }
    final req = (method: options.method, path: options.path, body: body);
    requests.add(req);
    if (offline) {
      throw DioException.connectionError(
        requestOptions: options,
        reason: 'offline',
      );
    }
    final handler = routes['${options.method} ${options.path}'];
    final (status, json) = handler == null
        ? (
            404,
            {
              'error': {'code': 'not_found', 'retryable': false},
            },
          )
        : handler(req);
    return ResponseBody.fromString(
      jsonEncode(json),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

/// A phone whose permission state, location switch and fix the test sets.
final class LocPhone implements LocationPlatform {
  LocPhone({
    this.state = LocationPermissionState.notDetermined,
    this.afterDialog = LocationPermissionState.granted,
    this.services = true,
    this.noActivity = false,
  });

  LocationPermissionState state;

  /// What the user picks in the OS dialog.
  LocationPermissionState afterDialog;
  bool services;
  bool noActivity;

  /// Set: the next fixes fail with this code (e.g. a timeout).
  ClientToolErrorCode? fixError;

  /// Set: a fix completes only when the test completes this.
  Completer<void>? fixGate;
  int dialogs = 0;
  int fixes = 0;
  int appSettingsOpened = 0;
  int locationSettingsOpened = 0;
  Duration? lastTimeout;
  bool? lastHighAccuracy;

  @override
  Future<bool> serviceEnabled() async => services;
  @override
  Future<LocationPermissionState> permission() async => state;
  @override
  Future<LocationPermissionState> requestPermission() async {
    if (noActivity) throw StateError('ACTIVITY_MISSING');
    // Android: "don't ask again" answers without a dialog.
    if (state == LocationPermissionState.blocked) return state;
    dialogs++;
    return state = afterDialog;
  }

  @override
  Future<LocationFix> currentFix({
    required bool highAccuracy,
    required Duration timeout,
  }) async {
    fixes++;
    lastTimeout = timeout;
    lastHighAccuracy = highAccuracy;
    await fixGate?.future;
    if (fixError case final code?) throw LocationFixException(code);
    return LocationFix(
      latitude: 1.5,
      longitude: 2.5,
      accuracyMeters: 30,
      timestamp: DateTime.utc(2026, 11, 23, 10),
      altitudeMeters: 40,
      isMocked: false,
    );
  }

  @override
  Future<bool> openAppSettings() async {
    appSettingsOpened++;
    return true;
  }

  @override
  Future<bool> openLocationSettings() async {
    locationSettingsOpened++;
    return true;
  }
}

/// [LocPhone] that also reports the location switch (the plugin's status
/// stream).
final class LocPhoneWithEvents extends LocPhone
    implements LocationServiceEvents {
  LocPhoneWithEvents({super.state, super.services});

  // Closed by the test that uses it.
  // ignore: close_sinks
  final StreamController<bool> changes = StreamController.broadcast();

  @override
  Stream<bool> serviceChanges() => changes.stream;
}

const locTool = 'device.location.get_current';

String locPath([String id = 'tc_1']) => '/v1/sdk/sessions/ses_1/tool-calls/$id';

Map<String, Object?> locCall(
  String status, {
  String id = 'tc_1',
  String? deadline = '2030-01-01T00:00:00Z',
  Map<String, Object?>? result,
  Map<String, Object?>? error,
}) => {
  'tool_call_id': id,
  'tool': locTool,
  'side': 'client',
  'arguments': const <String, Object?>{},
  'status': status,
  'approval_required': true,
  'deadline_at': ?deadline,
  'result': result,
  'error': error,
  'asynchronous': false,
};

ConversationEvent locEvent(String type, Map<String, Object?> f, int seq) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_$seq',
      'session_id': 'ses_1',
      'sequence': seq,
      'occurred_at': '2026-11-23T10:00:00.000Z',
      ...f,
    })!;

/// Diagnostics kept in memory.
final class LocDiagnostics implements NexaDiagnostics {
  final List<(String, Map<String, Object?>)> events = [];

  @override
  bool get enabled => true;

  @override
  bool get captureContent => false;

  @override
  void record(String event, [Map<String, Object?> data = const {}]) =>
      events.add((event, data));

  List<Map<String, Object?>> of(String event) => [
    for (final (e, f) in events)
      if (e == event) f,
  ];
}

/// The app goes to the background (system Settings) and comes back.
Future<void> leaveAndReturn(WidgetTester tester) async {
  for (final s in [
    AppLifecycleState.inactive,
    AppLifecycleState.hidden,
    AppLifecycleState.paused,
    AppLifecycleState.hidden,
    AppLifecycleState.inactive,
    AppLifecycleState.resumed,
  ]) {
    tester.binding.handleAppLifecycleStateChanged(s);
  }
  await tester.pump();
}
