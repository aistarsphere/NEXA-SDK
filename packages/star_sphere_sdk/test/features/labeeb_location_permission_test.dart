import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

/// `device.location.get_current` and the Android runtime permission:
/// first request, already granted, denied, refused for good, location
/// services off, no activity, deadline-bounded fix, and one answer per
/// call (voice event and approval response racing).

typedef _Req = ({String method, String path, Object? body});

final class _Gateway implements HttpClientAdapter {
  final List<_Req> requests = [];
  final Map<String, (int, Object?) Function(_Req)> routes = {};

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

/// A phone whose permission state and location switch the test sets.
final class _Phone implements LocationPlatform {
  _Phone({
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

const _tool = 'device.location.get_current';
const _path = '/v1/sdk/sessions/ses_1/tool-calls/tc_1';

Map<String, Object?> _call(
  String status, {
  String deadline = '2030-01-01T00:00:00Z',
  Map<String, Object?>? result,
  Map<String, Object?>? error,
}) => {
  'tool_call_id': 'tc_1',
  'tool': _tool,
  'side': 'client',
  'arguments': const <String, Object?>{},
  'status': status,
  'approval_required': true,
  'deadline_at': deadline,
  'result': result,
  'error': error,
  'asynchronous': false,
};

ConversationEvent _event(String type, Map<String, Object?> f, int seq) =>
    ConversationEvent.tryParse({
      'type': type,
      'event_id': 'evt_$seq',
      'session_id': 'ses_1',
      'sequence': seq,
      'occurred_at': '2026-11-23T10:00:00.000Z',
      ...f,
    })!;

void main() {
  late _Gateway gw;
  late _Phone phone;
  late StarSphereToolCallController c;
  late NexaConversationMedia media;

  void build(_Phone p) {
    phone = p;
    gw = _Gateway();
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.test/nexa/api'))
      ..httpClientAdapter = gw;
    media = NexaConversationMedia();
    c = StarSphereToolCallController(
      api: StarSphereSdkClient(dio),
      media: media,
      tools: [StarSphereLocationTool(phone)],
    )..chatSession = (() => 'ses_1');
    addTearDown(c.dispose);
    gw.routes['POST $_path/approval'] = (r) => (200, _call('awaiting_client'));
    gw.routes['POST $_path/result'] = (r) {
      final body = r.body! as Map;
      return (
        200,
        body['error'] != null
            ? _call('failed', error: body['error'] as Map<String, Object?>)
            : _call(
                'succeeded',
                result: body['result'] as Map<String, Object?>,
              ),
      );
    };
  }

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 5));
    }
  }

  Future<void> host(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      supportedLocales: NexaLocale.supported,
      localizationsDelegates: NexaLocale.delegates,
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );

  /// The call arrives, the user taps Allow in the card.
  Future<void> requestAndAllow(WidgetTester tester) async {
    await host(
      tester,
      StarSphereToolCallCard(toolCallId: 'tc_1', controller: c),
    );
    c.ingest(_event('tool_call_requested', _call('awaiting_approval'), 1));
    await tester.pump();
    expect(phone.dialogs, 0, reason: 'no OS dialog before the user allows');
    await tester.tap(find.byKey(const Key('labeeb_tc_allow_tc_1')));
    await settle(tester);
    await tester.pump();
  }

  List<String> calls() => [
    for (final r in gw.requests) '${r.method} ${r.path}',
  ];

  Map<String, Object?> resultBody() =>
      (gw.requests.singleWhere((r) => r.path.endsWith('/result')).body! as Map)
          .cast<String, Object?>();

  testWidgets('first request: OS dialog after Allow, granted → one result '
      'with only the contract fields', (tester) async {
    build(_Phone());
    await requestAndAllow(tester);
    expect(phone.dialogs, 1);
    expect(phone.fixes, 1);
    expect(calls(), ['POST $_path/approval', 'POST $_path/result']);
    expect(phone.lastHighAccuracy, isFalse, reason: 'GPS only on fine');
    final result = resultBody()['result']! as Map;
    // Contract result only: no altitude, mock flag, address or history.
    expect(result.keys.toSet(), {
      'latitude',
      'longitude',
      'accuracy_m',
      'timestamp',
    });
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.succeeded);
    expect(c.activity('tc_1')!.recovery, isNull);
  });

  testWidgets('already granted: no OS dialog, result sent', (tester) async {
    build(_Phone(state: LocationPermissionState.granted));
    await requestAndAllow(tester);
    expect(phone.dialogs, 0);
    expect(phone.fixes, 1);
    expect(resultBody()['result'], isA<Map<Object?, Object?>>());
  });

  testWidgets('denied in the OS dialog: permission_denied, no fix, the '
      'assistant can ask for a city', (tester) async {
    build(_Phone(afterDialog: LocationPermissionState.denied));
    await requestAndAllow(tester);
    expect(phone.dialogs, 1);
    expect(phone.fixes, 0, reason: 'never invents or reads coordinates');
    expect(resultBody(), {
      'error': {
        'code': 'permission_denied',
        'message': StarSphereDeviceReasons.permissionDenied,
        'retryable': false,
      },
    });
    final l10n = NexaLocalizations.of(
      tester.element(find.byType(StarSphereToolCallCard)),
    );
    expect(find.text(l10n.toolDenied), findsOneWidget);
    // Denied once: Android asks again next time, so no Settings detour.
    expect(find.byKey(const Key('labeeb_tc_recover_tc_1')), findsNothing);
  });

  testWidgets('refused for good: no dialog; the request waits and the card '
      'opens app settings', (tester) async {
    build(_Phone(state: LocationPermissionState.blocked));
    await requestAndAllow(tester);
    expect(phone.dialogs, 0);
    expect(phone.fixes, 0);
    expect(
      c.activity('tc_1')!.location,
      StarSphereLocationState.permissionBlocked,
    );
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await tester.pump();
    expect(phone.appSettingsOpened, 1);
    expect(phone.locationSettingsOpened, 0);
    expect(calls(), ['POST $_path/approval'], reason: 'not answered yet');
    c.reset();
  });

  testWidgets('location services off: the first request still shows the OS '
      'dialog, then the card prompts for the location page and waits', (
    tester,
  ) async {
    build(_Phone(services: false));
    await requestAndAllow(tester);
    expect(phone.dialogs, 1, reason: 'permission is asked before services');
    expect(phone.fixes, 0);
    expect(calls(), ['POST $_path/approval'], reason: 'not answered yet');
    final l10n = NexaLocalizations.of(
      tester.element(find.byType(StarSphereToolCallCard)),
    );
    expect(find.text(l10n.tcLocServicesOffTitle), findsOneWidget);
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await tester.pump();
    expect(phone.locationSettingsOpened, 1);
    expect(calls(), hasLength(1));
    c.reset();
  });

  test('outside the controller (no wait): services off and refused for '
      'good answer at once with their codes', () async {
    Future<Map<String, Object?>> run(_Phone p) async {
      final answer = await StarSphereLocationTool(p).run(
        StarSphereToolRunContext(
          upload: (_, _, _) async => '',
          download: (_) async => Uint8List(0),
        ),
        NexaToolCall.fromJson(_call('awaiting_client'))!,
      );
      return answer.toJson();
    }

    expect(
      await run(
        _Phone(state: LocationPermissionState.granted, services: false),
      ),
      {
        'error': {
          'code': 'unavailable',
          'message': StarSphereDeviceReasons.locationServicesOff,
          'retryable': true,
        },
      },
    );
    expect(await run(_Phone(state: LocationPermissionState.blocked)), {
      'error': {
        'code': 'permission_denied',
        'message': StarSphereDeviceReasons.permissionBlocked,
        'retryable': false,
      },
    });
  });

  testWidgets('no activity for the dialog: answered once, no crash', (
    tester,
  ) async {
    build(_Phone(noActivity: true));
    await requestAndAllow(tester);
    expect(phone.fixes, 0);
    expect(
      (resultBody()['error']! as Map)['message'],
      StarSphereDeviceReasons.noActivity,
    );
  });

  testWidgets('voice: awaiting_client from the event and from the approval '
      'response → one run, one result', (tester) async {
    build(_Phone(state: LocationPermissionState.granted));
    // The approval response is slow; the voice event wins the race.
    gw.routes['POST $_path/approval'] = (r) {
      c.ingestVoice(
        'tool_call_updated',
        _call('awaiting_client'),
        toolsSessionId: 'ses_1',
      );
      return (200, _call('awaiting_client'));
    };
    await host(tester, StarSphereVoiceCompanion(media: media, controller: c));
    c.ingestVoice(
      'tool_call_requested',
      _call('awaiting_approval'),
      toolsSessionId: 'ses_1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('labeeb_tc_allow_tc_1')));
    await settle(tester);
    c.ingestVoice(
      'tool_call_updated',
      _call('awaiting_client'),
      toolsSessionId: 'ses_1',
    );
    await settle(tester);
    expect(phone.fixes, 1);
    expect(calls(), ['POST $_path/approval', 'POST $_path/result']);
  });

  testWidgets('voice: a call waiting for location services stays in the '
      'companion with its prompt', (tester) async {
    build(_Phone(state: LocationPermissionState.granted, services: false));
    await host(tester, StarSphereVoiceCompanion(media: media, controller: c));
    c.ingestVoice(
      'tool_call_requested',
      _call('awaiting_approval'),
      toolsSessionId: 'ses_1',
    );
    await tester.pump();
    await tester.tap(find.byKey(const Key('labeeb_tc_allow_tc_1')));
    await settle(tester);
    await tester.pump();
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.awaitingClient);
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsOneWidget);
    expect(calls(), ['POST $_path/approval']);
    c.reset();
  });

  test('the fix wait leaves time to answer before deadline_at', () {
    final now = DateTime.utc(2026, 11, 23, 10);
    final tool = StarSphereLocationTool(_Phone(), now: () => now);
    NexaToolCall call(Duration left) => NexaToolCall.fromJson(
      _call('awaiting_client', deadline: now.add(left).toIso8601String()),
    )!;
    expect(
      tool.fixWait(call(const Duration(seconds: 60))),
      StarSphereLocationTool.maxFixWait,
    );
    expect(
      tool.fixWait(call(const Duration(seconds: 12))),
      const Duration(seconds: 9),
    );
    expect(
      tool.fixWait(call(const Duration(seconds: 2))),
      StarSphereLocationTool.minFixWait,
    );
  });

  test('share my location: location off opens the location page, a '
      'refused permission opens app settings', () async {
    final p = _Phone(services: false);
    var appSettings = 0;
    final actions = NexaDeviceActions(
      options: NexaClientToolOptions(
        locationPlatform: p,
        onOpenSettings: () => appSettings++,
      ),
      media: NexaConversationMedia(),
    );
    const off = ClientToolError(
      ClientToolErrorCode.serviceDisabled,
      'serviceDisabled',
      canOpenSettings: true,
    );
    const blocked = ClientToolError(
      ClientToolErrorCode.permissionBlocked,
      'permissionBlocked',
      canOpenSettings: true,
    );
    expect(actions.canOpenSettingsFor(off), isTrue);
    await actions.openSettingsFor(off);
    expect(p.locationSettingsOpened, 1);
    expect(appSettings, 0);
    await actions.openSettingsFor(blocked);
    expect(appSettings, 1);
  });
}
