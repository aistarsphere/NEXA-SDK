import 'dart:async';

import 'package:clock/clock.dart';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/location_fixture.dart';

/// `device.location.get_current` as one flow with independent states: the
/// request waits where the user can fix the device (location services off,
/// permission refused for good, no fix in time) and resumes by itself.

void main() {
  late LocGateway gw;
  late LocPhone phone;
  late StarSphereToolCallController c;
  late NexaConversationMedia media;
  late LocDiagnostics diag;

  /// What the platform says the call is when it is read again.
  var remote = 'awaiting_client';

  void routesFor(String id, {String? deadline = '2030-01-01T00:00:00Z'}) {
    final path = locPath(id);
    gw.routes['POST $path/approval'] = (r) => (
      200,
      (r.body! as Map)['granted'] == true
          ? locCall('awaiting_client', id: id, deadline: deadline)
          : locCall('denied', id: id, deadline: deadline),
    );
    gw.routes['GET $path'] = (r) =>
        (200, locCall(remote, id: id, deadline: deadline));
    gw.routes['POST $path/result'] = (r) {
      final body = r.body! as Map;
      return (
        200,
        body['error'] != null
            ? locCall(
                'failed',
                id: id,
                error: body['error'] as Map<String, Object?>,
              )
            : locCall(
                'succeeded',
                id: id,
                result: body['result'] as Map<String, Object?>,
              ),
      );
    };
  }

  void build(LocPhone p) {
    phone = p;
    gw = LocGateway();
    diag = LocDiagnostics();
    remote = 'awaiting_client';
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.test/nexa/api'))
      ..httpClientAdapter = gw;
    media = NexaConversationMedia();
    c = StarSphereToolCallController(
      api: StarSphereSdkClient(dio),
      media: media,
      tools: [StarSphereLocationTool(phone)],
      diagnostics: diag,
    )..chatSession = (() => 'ses_1');
    routesFor('tc_1');
    addTearDown(c.dispose);
    addTearDown(
      () => TestWidgetsFlutterBinding.instance.handleAppLifecycleStateChanged(
        AppLifecycleState.resumed,
      ),
    );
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
  Future<void> requestAndAllow(
    WidgetTester tester, {
    String id = 'tc_1',
    String? deadline = '2030-01-01T00:00:00Z',
    bool card = true,
  }) async {
    if (card) {
      await host(tester, StarSphereToolCallCard(toolCallId: id, controller: c));
    }
    c.ingest(
      locEvent(
        'tool_call_requested',
        locCall('awaiting_approval', id: id, deadline: deadline),
        1,
      ),
    );
    await tester.pump();
    if (card) {
      await tester.tap(find.byKey(Key('labeeb_tc_allow_$id')));
    } else {
      unawaited(c.decide(id, allow: true));
    }
    await settle(tester);
  }

  List<Map<Object?, Object?>> results([String id = 'tc_1']) => [
    for (final r in gw.requests)
      if (r.path == '${locPath(id)}/result') r.body! as Map,
  ];

  NexaLocalizations l10nOf(WidgetTester tester) =>
      NexaLocalizations.of(tester.element(find.byType(StarSphereToolCallCard)));

  // ---------------------------------------------------------------- A

  testWidgets('A. permission granted, services off: not answered on Allow; '
      'services on + app resumed → one fix, answered succeeded once', (
    tester,
  ) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);

    expect(results(), isEmpty, reason: 'recoverable: nothing is answered');
    expect(phone.fixes, 0);
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.awaitingClient);

    // The user turns location on in Settings and comes back.
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);

    expect(phone.fixes, 1, reason: 'the fix is read once');
    expect(results(), hasLength(1));
    expect(results().single['result'], isA<Map<Object?, Object?>>());
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.succeeded);
    expect(phone.dialogs, 0);
  });

  // ---------------------------------------------------------------- B

  testWidgets('B. denied in the system dialog: answered permission_denied '
      'once, no fix, no "Try again" (one system prompt per request)', (
    tester,
  ) async {
    build(LocPhone(afterDialog: LocationPermissionState.denied));
    await requestAndAllow(tester);
    expect(phone.dialogs, 1);
    expect(phone.fixes, 0);
    expect(results().single, {
      'error': {
        'code': 'permission_denied',
        'message': 'permission_denied_by_user',
        'retryable': false,
      },
    });
    expect(c.activity('tc_1')!.location, isNull);
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsNothing);
    expect(find.text(l10nOf(tester).toolDenied), findsOneWidget);
    // Coming back to the app never asks or answers again.
    phone.state = LocationPermissionState.granted;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(phone.dialogs, 1);
    expect(phone.fixes, 0);
    expect(results(), hasLength(1));
  });

  testWidgets('B. refused for good: the request waits with "Open app '
      'settings"; allowed in Settings → resumes, answered once, no system '
      'dialog', (tester) async {
    build(LocPhone(state: LocationPermissionState.blocked));
    await requestAndAllow(tester);
    expect(results(), isEmpty, reason: 'waits instead of failing at once');
    expect(
      c.activity('tc_1')!.location,
      StarSphereLocationState.permissionBlocked,
    );
    final l10n = l10nOf(tester);
    expect(find.text(l10n.tcLocBlockedTitle), findsOneWidget);
    expect(find.text(l10n.tcLocOpenAppSettings), findsOneWidget);
    expect(find.text(l10n.tcNotNow), findsOneWidget);

    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await tester.pump();
    expect(phone.appSettingsOpened, 1);
    expect(phone.locationSettingsOpened, 0);
    expect(results(), isEmpty);

    phone.state = LocationPermissionState.granted;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.dialogs, 0);
    expect(phone.fixes, 1);
    expect(results().single['result'], isA<Map<Object?, Object?>>());
    expect(c.activity('tc_1')!.location, isNull);
    expect(diag.of('tool.location_resumed'), [
      {'tool_call_id': 'tc_1'},
    ]);
  });

  testWidgets('B. refused for good, wait bound reached: answered '
      'permission_denied / permission_blocked once', (tester) async {
    build(LocPhone(state: LocationPermissionState.blocked));
    final deadline = clock
        .now()
        .toUtc()
        .add(const Duration(seconds: 30))
        .toIso8601String();
    routesFor('tc_1', deadline: deadline);
    await requestAndAllow(tester, deadline: deadline);
    expect(results(), isEmpty);
    await tester.pump(const Duration(seconds: 28));
    await settle(tester);
    expect(results().single['error'], {
      'code': 'permission_denied',
      'message': 'permission_blocked',
      'retryable': false,
    });
  });

  // ---------------------------------------------------------------- C

  testWidgets('C. services turned on while the app stays in front (no '
      'lifecycle event): the poll resumes the request', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    expect(results(), isEmpty);
    phone.services = true; // the quick-settings tile
    await tester.pump(StarSphereLocationRequest.pollInterval);
    await settle(tester);
    expect(phone.fixes, 1);
    expect(results().single['result'], isA<Map<Object?, Object?>>());
  });

  testWidgets('C. the platform reports the location switch: resumed at '
      'once, before the next poll', (tester) async {
    final p = LocPhoneWithEvents(
      state: LocationPermissionState.granted,
      services: false,
    );
    build(p);
    await requestAndAllow(tester);
    expect(p.changes.hasListener, isTrue);
    p.services = true;
    p.changes.add(true);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump(const Duration(milliseconds: 50));
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
    expect(p.changes.hasListener, isFalse, reason: 'no listener is left');
    await p.changes.close();
  });

  testWidgets('C. resume, poll and switch event together: still one fix '
      'and one answer', (tester) async {
    final p = LocPhoneWithEvents(
      state: LocationPermissionState.granted,
      services: false,
    );
    build(p);
    await requestAndAllow(tester);
    p.services = true;
    p.changes.add(true);
    c.recheckLocationRequests();
    await leaveAndReturn(tester);
    await tester.pump(StarSphereLocationRequest.pollInterval);
    await settle(tester);
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
    await p.changes.close();
  });

  // ---------------------------------------------------------------- D

  testWidgets('D. no fix in time: "Couldn\'t get your location" with Try '
      'again; the retry works once', (tester) async {
    build(
      LocPhone(state: LocationPermissionState.granted)
        ..fixError = ClientToolErrorCode.timeout,
    );
    await requestAndAllow(tester);
    expect(phone.fixes, 1);
    expect(results(), isEmpty);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.fixFailed);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.locationFailed), findsOneWidget);
    expect(find.text(l10n.ixRetry), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    // Waiting on "Try again" never retries by itself.
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 6));
    expect(phone.fixes, 1);

    phone.fixError = null;
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await settle(tester);
    expect(phone.fixes, 2);
    expect(results().single['result'], isA<Map<Object?, Object?>>());
  });

  testWidgets('D. the retry is bounded: a second timeout answers '
      'unavailable / timeout once', (tester) async {
    build(
      LocPhone(state: LocationPermissionState.granted)
        ..fixError = ClientToolErrorCode.timeout,
    );
    await requestAndAllow(tester);
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await settle(tester);
    expect(phone.fixes, 2);
    expect(results().single['error'], {
      'code': 'unavailable',
      'message': 'timeout',
      'retryable': true,
    });
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsNothing);
    expect(find.text(l10nOf(tester).locationFailed), findsOneWidget);
    expect(diag.of('tool.answered').single['device_reason'], 'timeout');
  });

  testWidgets('D. no time left for another fix: the timeout is answered at '
      'once', (tester) async {
    build(
      LocPhone(state: LocationPermissionState.granted)
        ..fixError = ClientToolErrorCode.timeout,
    );
    final deadline = clock
        .now()
        .toUtc()
        .add(const Duration(seconds: 5))
        .toIso8601String();
    routesFor('tc_1', deadline: deadline);
    await requestAndAllow(tester, deadline: deadline);
    expect((results().single['error']! as Map)['message'], 'timeout');
  });

  // ------------------------------------------------- staying on the prompt

  testWidgets('back from Settings without enabling: the prompt stays, no '
      'new consent, no dialog, nothing answered', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
    await tester.pump();
    expect(phone.locationSettingsOpened, 1);
    final before = gw.requests.length;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 7));
    expect(results(), isEmpty);
    expect(gw.requests, hasLength(before), reason: 'nothing is sent');
    expect(phone.dialogs, 0);
    expect(phone.fixes, 0);
    final l10n = l10nOf(tester);
    expect(find.text(l10n.tcLocServicesOffTitle), findsOneWidget);
    expect(find.text(l10n.tcNotNow), findsOneWidget);
    expect(find.byKey(const Key('labeeb_tc_allow_tc_1')), findsNothing);
    expect(
      find.text(l10n.toolDenied),
      findsNothing,
      reason: 'never "permission denied" for services off',
    );
    c.reset();
  });

  testWidgets('"Not now" on the prompt: answered once as cancelled by the '
      'user; later signals do nothing', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    await tester.tap(find.byKey(const Key('labeeb_tc_loc_not_now_tc_1')));
    await settle(tester);
    expect(results().single, {
      'error': {
        'code': 'cancelled',
        'message': 'location_services_off',
        'retryable': false,
      },
    });
    expect(c.activity('tc_1')!.location, isNull);
    expect(diag.of('tool.location_wait_ended').single, {
      'tool_call_id': 'tc_1',
      'reason': 'declined',
    });
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 5));
    c.declineLocation('tc_1');
    await settle(tester);
    expect(phone.fixes, 0);
    expect(results(), hasLength(1));
  });

  testWidgets('voice: the prompt is in the in-call companion; dismissing '
      'it is "Not now" (answered once)', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await host(tester, StarSphereVoiceCompanion(media: media, controller: c));
    c.ingestVoice(
      'tool_call_requested',
      locCall('awaiting_approval'),
      toolsSessionId: 'ses_1',
    );
    await tester.pump();
    // Dismissing before the user answered the consent never answers.
    await tester.tap(find.byKey(const Key('labeeb_companion_dismiss')));
    await settle(tester);
    expect(gw.requests, isEmpty);
    await tester.tap(find.byKey(const Key('labeeb_tc_allow_tc_1')));
    await settle(tester);
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsOneWidget);
    expect(results(), isEmpty);
    await tester.tap(find.byKey(const Key('labeeb_companion_dismiss')));
    await settle(tester);
    expect((results().single['error']! as Map)['code'], 'cancelled');
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsNothing);
  });

  // ------------------------------------------------------- closed meanwhile

  testWidgets('the platform cancels the call during the wait: the prompt '
      'goes, nothing is answered, nothing resumes', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsOneWidget);
    c.ingest(locEvent('tool_call_failed', locCall('cancelled'), 2));
    await tester.pump();
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsNothing);
    expect(c.activity('tc_1')!.location, isNull);
    expect(diag.of('tool.location_wait_ended').single['reason'], 'cancelled');
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(phone.fixes, 0);
    expect(results(), isEmpty);
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.cancelled);
  });

  testWidgets('the call or session ends during the wait: stops at once, '
      'answers nothing, the card says the call is closed', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    remote = 'cancelled';
    c.sessionEnded('ses_other');
    await tester.pump();
    expect(
      c.activity('tc_1')!.location,
      StarSphereLocationState.servicesOff,
      reason: 'another session does not touch it',
    );
    c.sessionEnded('ses_1');
    await settle(tester);
    expect(c.activity('tc_1')!.location, isNull);
    expect(find.byKey(const Key('labeeb_tc_loc_action_tc_1')), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(phone.fixes, 0);
    expect(results(), isEmpty);
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.cancelled);
  });

  testWidgets('closed on the platform, found when resuming: no fix is '
      'read, nothing is answered', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    remote = 'expired';
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.fixes, 0, reason: 'no location read for a dead call');
    expect(results(), isEmpty);
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.expired);
    expect(c.activity('tc_1')!.location, isNull);
    expect(find.text(l10nOf(tester).tcExpired), findsOneWidget);
  });

  testWidgets('cancelled while the fix is being read: the fix is dropped, '
      'never sent', (tester) async {
    build(
      LocPhone(state: LocationPermissionState.granted)..fixGate = Completer(),
    );
    await requestAndAllow(tester);
    expect(phone.fixes, 1);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.gettingFix);
    c.ingest(locEvent('tool_call_failed', locCall('cancelled'), 2));
    phone.fixGate!.complete();
    await settle(tester);
    expect(results(), isEmpty);
  });

  testWidgets('no network when resuming: stays on the prompt, resumes once '
      'the call can be read again', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    gw.offline = true;
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.fixes, 0);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.servicesOff);
    gw.offline = false;
    await tester.pump(StarSphereLocationRequest.pollInterval);
    await settle(tester);
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
  });

  // ------------------------------------------------------------ wait bound

  testWidgets('the wait bound (deadline_at minus the answer margin) '
      'elapses: one answer unavailable / location_services_off', (
    tester,
  ) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    final deadline = clock
        .now()
        .toUtc()
        .add(const Duration(seconds: 30))
        .toIso8601String();
    routesFor('tc_1', deadline: deadline);
    await requestAndAllow(tester, deadline: deadline);
    await tester.pump(const Duration(seconds: 20));
    expect(results(), isEmpty, reason: 'still recoverable');
    await tester.pump(const Duration(seconds: 8));
    await settle(tester);
    expect(results().single, {
      'error': {
        'code': 'unavailable',
        'message': 'location_services_off',
        'retryable': true,
      },
    });
    expect(diag.of('tool.location_wait_ended').single['reason'], 'wait_bound');
    expect(
      diag.of('tool.answered').single,
      containsPair('device_reason', 'location_services_off'),
    );
    // The closed call keeps the existing recovery; it is never re-run.
    final l10n = l10nOf(tester);
    expect(find.text(l10n.locationServiceOff), findsOneWidget);
    expect(find.byKey(const Key('labeeb_tc_recover_tc_1')), findsOneWidget);
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(phone.fixes, 0);
    expect(results(), hasLength(1));
  });

  testWidgets('deadline_at passed while the app was away: nothing is '
      'sent, no fix; the card shows the status read from the platform', (
    tester,
  ) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    final deadline = clock
        .now()
        .toUtc()
        .add(const Duration(seconds: 30))
        .toIso8601String();
    routesFor('tc_1', deadline: deadline);
    await requestAndAllow(tester, deadline: deadline);
    remote = 'expired';
    phone.services = true;
    // Timers do not run while the app is suspended in Settings.
    withClock(
      Clock.fixed(clock.now().add(const Duration(seconds: 45))),
      c.recheckLocationRequests,
    );
    await settle(tester);
    expect(phone.fixes, 0);
    expect(results(), isEmpty);
    expect(c.activity('tc_1')!.location, isNull);
    expect(c.activity('tc_1')!.call.status, NexaToolCallStatus.expired);
    expect(
      diag.of('tool.location_wait_ended').single['reason'],
      'deadline_passed',
    );
    expect(find.text(l10nOf(tester).tcExpired), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('no deadline_at on the call: the named fallback bound '
      '(maxUserWait) ends the wait', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    routesFor('tc_1', deadline: null);
    await requestAndAllow(tester, deadline: null);
    await tester.pump(
      StarSphereLocationRequest.maxUserWait - const Duration(seconds: 5),
    );
    expect(results(), isEmpty);
    await tester.pump(const Duration(seconds: 6));
    await settle(tester);
    expect(
      (results().single['error']! as Map)['message'],
      'location_services_off',
    );
  });

  // ------------------------------------------------------------ invariants

  testWidgets('one request shows the system permission dialog at most '
      'once, also across a services-off wait', (tester) async {
    build(LocPhone(services: false));
    await requestAndAllow(tester);
    expect(phone.dialogs, 1);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.servicesOff);
    // Withdrawn meanwhile: the prompt changes, no second dialog.
    phone.state = LocationPermissionState.denied;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.dialogs, 1);
    expect(
      c.activity('tc_1')!.location,
      StarSphereLocationState.permissionBlocked,
    );
    phone
      ..state = LocationPermissionState.granted
      ..services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.dialogs, 1);
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
  });

  testWidgets('a repeated awaiting_client event during the wait starts '
      'nothing new', (tester) async {
    build(LocPhone(services: false));
    await requestAndAllow(tester);
    for (var i = 0; i < 3; i++) {
      c.ingestVoice(
        'tool_call_updated',
        locCall('awaiting_client'),
        toolsSessionId: 'ses_1',
      );
    }
    await settle(tester);
    expect(phone.dialogs, 1);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.servicesOff);
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
  });

  testWidgets('two location requests in a row do not share state', (
    tester,
  ) async {
    build(
      LocPhone(state: LocationPermissionState.granted)
        ..fixError = ClientToolErrorCode.timeout,
    );
    routesFor('tc_2');
    // The first one times out, is retried and times out again.
    await requestAndAllow(tester, card: false);
    unawaited(c.retryLocation('tc_1'));
    await settle(tester);
    expect((results().single['error']! as Map)['message'], 'timeout');
    // The second one starts clean: it waits, and has its own retry.
    await requestAndAllow(tester, id: 'tc_2', card: false);
    expect(c.activity('tc_2')!.location, StarSphereLocationState.fixFailed);
    expect(c.activity('tc_2')!.locationCanRetry, isTrue);
    expect(c.activity('tc_1')!.location, isNull);
    phone.fixError = null;
    unawaited(c.retryLocation('tc_1')); // finished: nothing happens
    await settle(tester);
    expect(results('tc_2'), isEmpty);
    unawaited(c.retryLocation('tc_2'));
    await settle(tester);
    expect(results('tc_2').single['result'], isA<Map<Object?, Object?>>());
    expect(results(), hasLength(1));
  });

  testWidgets('a new conversation drops the wait: nothing answered, no '
      'timer or listener left', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester, card: false);
    c.reset();
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 5));
    expect(phone.fixes, 0);
    expect(results(), isEmpty);
    expect(diag.of('tool.location_wait_ended').single['reason'], 'reset');
  });

  testWidgets('the network is lost while answering: shown as failed, the '
      'answer is not queued or re-sent, the tool is not re-run (the '
      'existing rule for tool answers)', (tester) async {
    build(
      LocPhone(state: LocationPermissionState.granted)..fixGate = Completer(),
    );
    await requestAndAllow(tester);
    gw.offline = true;
    phone.fixGate!.complete();
    await settle(tester);
    expect(results(), hasLength(1), reason: 'sent once, it did not arrive');
    final a = c.activity('tc_1')!;
    expect(a.phase, StarSphereLocalPhase.failed);
    expect(a.localError, 'network_error');
    expect(find.byType(CircularProgressIndicator), findsNothing);
    gw.offline = false;
    c.ingestVoice(
      'tool_call_updated',
      locCall('awaiting_client'),
      toolsSessionId: 'ses_1',
    );
    await leaveAndReturn(tester);
    await tester.pump(const Duration(seconds: 10));
    expect(results(), hasLength(1), reason: 'never re-sent');
    expect(phone.fixes, 1, reason: 'never re-run');
  });

  testWidgets('services turned on while the app is in the background (the '
      'user is still in Settings): no fix until the app is in front', (
    tester,
  ) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    for (final s in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    phone.services = true;
    final before = gw.requests.length;
    await tester.pump(StarSphereLocationRequest.pollInterval * 3);
    await settle(tester);
    expect(phone.fixes, 0, reason: 'never read from the background');
    expect(gw.requests, hasLength(before));
    for (final s in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(s);
    }
    await settle(tester);
    expect(phone.fixes, 1);
    expect(results(), hasLength(1));
  });

  testWidgets('the wait bound still ends the wait while the app is in the '
      'background', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    final deadline = clock
        .now()
        .toUtc()
        .add(const Duration(seconds: 30))
        .toIso8601String();
    routesFor('tc_1', deadline: deadline);
    await requestAndAllow(tester, deadline: deadline);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump(const Duration(seconds: 28));
    await settle(tester);
    expect(
      (results().single['error']! as Map)['message'],
      'location_services_off',
    );
  });

  testWidgets('the voice call ends (hang-up) during the wait: its location '
      'request stops at once; a chat request is not touched', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    routesFor('tc_2');
    // tc_1 belongs to the chat, tc_2 to the call.
    await requestAndAllow(tester, card: false);
    c.ingestVoice(
      'tool_call_requested',
      locCall('awaiting_approval', id: 'tc_2'),
      toolsSessionId: 'ses_1',
    );
    unawaited(c.decide('tc_2', allow: true));
    await settle(tester);
    expect(c.activity('tc_2')!.location, StarSphereLocationState.servicesOff);
    c.voiceCallEnded();
    await settle(tester);
    expect(c.activity('tc_2')!.location, isNull);
    expect(c.activity('tc_2')!.phase, StarSphereLocalPhase.failed);
    expect(c.activity('tc_1')!.location, StarSphereLocationState.servicesOff);
    expect(diag.of('tool.location_wait_ended').single, {
      'tool_call_id': 'tc_2',
      'reason': 'session_ended',
    });
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(results('tc_2'), isEmpty);
    expect(results(), hasLength(1), reason: 'the chat one resumed');
    expect(phone.fixes, 1);
  });

  testWidgets('while it waits the call says "waiting for the user" to '
      'every surface: phase, working label, not a quiet line', (tester) async {
    build(LocPhone(state: LocationPermissionState.granted, services: false));
    await requestAndAllow(tester);
    final a = c.activity('tc_1')!;
    expect(a.phase, StarSphereLocalPhase.awaitingUser);
    expect(a.call.status, NexaToolCallStatus.awaitingClient);
    expect(StarSphereToolCallCard.isQuiet(a), isFalse);
    final l10n = l10nOf(tester);
    expect(starSphereWorkingLabel(l10n, c), l10n.tcLocServicesOffTitle);
    // A decision is not possible any more: nothing is sent.
    final before = gw.requests.length;
    unawaited(c.decide('tc_1', allow: true));
    await settle(tester);
    expect(gw.requests, hasLength(before));
    phone.services = true;
    await leaveAndReturn(tester);
    await tester.pump(const Duration(milliseconds: 5));
    await settle(tester);
    expect(c.activity('tc_1')!.phase, StarSphereLocalPhase.answered);
    expect(results(), hasLength(1));
  });

  testWidgets('diagnostics: states, resume and ids only; never '
      'coordinates', (tester) async {
    build(LocPhone(services: false));
    await requestAndAllow(tester);
    phone.services = true;
    await leaveAndReturn(tester);
    await settle(tester);
    expect(
      [for (final f in diag.of('tool.location_state')) f['state']],
      ['checking', 'requestingPermission', 'servicesOff', 'gettingFix'],
    );
    expect(
      diag.of('tool.location_state').every((f) => f['tool_call_id'] == 'tc_1'),
      isTrue,
    );
    expect(diag.of('tool.location_resumed'), hasLength(1));
    expect(diag.of('tool.location_wait_ended'), isEmpty);
    final all = diag.events.map((e) => '${e.$1} ${e.$2}').join('\n');
    for (final secret in ['1.5', '2.5', 'latitude', 'longitude']) {
      expect(all.contains(secret), isFalse, reason: secret);
    }
  });

  // --------------------------------------------------------- card states

  group('card states', () {
    Future<void> show(
      WidgetTester tester,
      Locale locale, {
      TargetPlatform platform = TargetPlatform.android,
    }) async {
      tester.view.physicalSize = const Size(320, 1400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          locale: locale,
          theme: ThemeData(platform: platform),
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: Scaffold(
            body: SingleChildScrollView(
              child: StarSphereToolCallCard(toolCallId: 'tc_1', controller: c),
            ),
          ),
        ),
      );
      c.ingest(
        locEvent('tool_call_requested', locCall('awaiting_approval'), 1),
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('labeeb_tc_allow_tc_1')));
      await settle(tester);
    }

    for (final locale in const [Locale('en'), Locale('ar')]) {
      final rtl = locale.languageCode == 'ar';

      void expectLaidOut(WidgetTester tester) {
        expect(tester.takeException(), isNull, reason: 'no overflow');
        expect(
          Directionality.of(
            tester.element(find.byKey(const Key('labeeb_tc_loc_body_tc_1'))),
          ),
          rtl ? TextDirection.rtl : TextDirection.ltr,
        );
        // Every button is a full touch target and inside the card.
        final card = tester.getRect(find.byKey(const Key('labeeb_tc_tc_1')));
        for (final key in const [
          Key('labeeb_tc_loc_not_now_tc_1'),
          Key('labeeb_tc_loc_action_tc_1'),
        ]) {
          if (find.byKey(key).evaluate().isEmpty) continue;
          final r = tester.getRect(find.byKey(key));
          expect(r.height, greaterThanOrEqualTo(40));
          expect(r.left, greaterThanOrEqualTo(card.left));
          expect(r.right, lessThanOrEqualTo(card.right));
        }
      }

      testWidgets('services off ($locale, text scale 2.0): title, body, '
          '"Open location settings", "Not now", announced', (tester) async {
        build(
          LocPhone(state: LocationPermissionState.granted, services: false),
        );
        final handle = tester.ensureSemantics();
        await show(tester, locale);
        final l10n = l10nOf(tester);
        expect(find.text(l10n.tcLocServicesOffTitle), findsOneWidget);
        expect(find.text(l10n.tcLocServicesOffBody), findsOneWidget);
        expect(
          find.bySemanticsLabel(l10n.tcLocOpenLocationSettings),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(l10n.tcNotNow), findsOneWidget);
        expect(
          tester
              .getSemantics(find.byKey(const Key('labeeb_tc_loc_body_tc_1')))
              .flagsCollection
              .isLiveRegion,
          isTrue,
        );
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expectLaidOut(tester);
        expect(StarSphereToolCallCard.isQuiet(c.activity('tc_1')!), isFalse);
        c.reset();
        handle.dispose();
      });

      testWidgets('refused for good ($locale, text scale 2.0): "Open app '
          'settings", "Not now"', (tester) async {
        build(LocPhone(state: LocationPermissionState.blocked));
        final handle = tester.ensureSemantics();
        await show(tester, locale);
        final l10n = l10nOf(tester);
        expect(find.text(l10n.tcLocBlockedTitle), findsOneWidget);
        expect(find.text(l10n.tcLocBlockedBody), findsOneWidget);
        expect(
          find.bySemanticsLabel(l10n.tcLocOpenAppSettings),
          findsOneWidget,
        );
        expect(find.bySemanticsLabel(l10n.tcNotNow), findsOneWidget);
        expectLaidOut(tester);
        expect(StarSphereToolCallCard.isQuiet(c.activity('tc_1')!), isFalse);
        c.reset();
        handle.dispose();
      });

      testWidgets('no fix in time ($locale, text scale 2.0): "Try again", '
          '"Not now"', (tester) async {
        build(
          LocPhone(state: LocationPermissionState.granted)
            ..fixError = ClientToolErrorCode.timeout,
        );
        final handle = tester.ensureSemantics();
        await show(tester, locale);
        final l10n = l10nOf(tester);
        expect(find.text(l10n.locationFailed), findsOneWidget);
        expect(find.text(l10n.tcLocFixFailedBody), findsOneWidget);
        expect(find.bySemanticsLabel(l10n.ixRetry), findsOneWidget);
        expect(find.bySemanticsLabel(l10n.tcNotNow), findsOneWidget);
        expectLaidOut(tester);
        c.reset();
        handle.dispose();
      });

      testWidgets('getting the fix ($locale, text scale 2.0): "Getting '
          'your location…", no buttons', (tester) async {
        build(
          LocPhone(state: LocationPermissionState.granted)
            ..fixGate = Completer(),
        );
        await show(tester, locale);
        final l10n = l10nOf(tester);
        expect(find.text(l10n.locationWorking), findsOneWidget);
        expect(
          find.byKey(const Key('labeeb_tc_loc_not_now_tc_1')),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
        phone.fixGate!.complete();
        await settle(tester);
      });
    }

    testWidgets('iOS, services off: the action is "Open settings" (no page '
        'for the switch alone); the same flow', (tester) async {
      build(LocPhone(state: LocationPermissionState.granted, services: false));
      await show(tester, const Locale('en'), platform: TargetPlatform.iOS);
      final l10n = l10nOf(tester);
      expect(find.text(l10n.openSettings), findsOneWidget);
      expect(find.text(l10n.tcLocOpenLocationSettings), findsNothing);
      await tester.tap(find.byKey(const Key('labeeb_tc_loc_action_tc_1')));
      await tester.pump();
      expect(phone.locationSettingsOpened, 1);
      phone.services = true;
      await leaveAndReturn(tester);
      await settle(tester);
      expect(results(), hasLength(1));
    });
  });
}
