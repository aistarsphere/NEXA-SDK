import 'package:clock/clock.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/location_fixture.dart';

/// [StarSphereLocationRequest] alone: no widgets, no controller, a fake
/// phone and a fake clock.

void main() {
  late List<StarSphereLocationState> states;
  late List<String> ended;
  late int resumed;
  NexaToolCallAnswer? answer;
  var answers = 0;

  StarSphereLocationRequest open(
    LocPhone phone, {
    Duration? deadlineIn = const Duration(seconds: 30),
    StarSphereCallOpen Function()? stillOpen,
  }) {
    states = [];
    ended = [];
    resumed = 0;
    answer = null;
    answers = 0;
    final call = NexaToolCall.fromJson(
      locCall(
        'awaiting_client',
        deadline: deadlineIn == null
            ? null
            : clock.now().toUtc().add(deadlineIn).toIso8601String(),
      ),
    )!;
    final r = StarSphereLocationTool(phone).request(
      call: () => call,
      onState: states.add,
      onResumed: () => resumed++,
      onWaitEnded: ended.add,
      stillOpen: stillOpen == null ? null : () async => stillOpen(),
    );
    r.done.then((a) {
      answers++;
      answer = a;
    });
    return r..start();
  }

  test('services off → on: waits, resumes on a signal, one fix', () {
    fakeAsync((async) {
      final phone = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      final r = open(phone);
      async.flushMicrotasks();
      expect(states, [
        StarSphereLocationState.checking,
        StarSphereLocationState.servicesOff,
      ]);
      expect(answers, 0);
      r.recheck();
      async.flushMicrotasks();
      expect(phone.fixes, 0, reason: 'still off: nothing changes');
      phone.services = true;
      r.recheck();
      async.flushMicrotasks();
      expect(states.last, StarSphereLocationState.gettingFix);
      expect(resumed, 1);
      expect(phone.fixes, 1);
      expect(answers, 1);
      expect(answer!.ok, isTrue);
      expect(ended, isEmpty);
      // Finished: no timer is left, later signals do nothing.
      expect(async.pendingTimers, isEmpty);
      r
        ..recheck()
        ..decline();
      async.elapse(const Duration(minutes: 5));
      expect(phone.fixes, 1);
      expect(answers, 1);
    });
  });

  test('a wait never shows the system dialog: only the first pass may, '
      'once', () {
    fakeAsync((async) {
      final phone = LocPhone(afterDialog: LocationPermissionState.blocked);
      final r = open(phone);
      async.flushMicrotasks();
      expect(phone.dialogs, 1);
      expect(r.prompted, isTrue);
      expect(states.last, StarSphereLocationState.permissionBlocked);
      // Back from Settings with "ask every time": no dialog from a wait.
      phone.state = LocationPermissionState.denied;
      async.elapse(const Duration(seconds: 10));
      r.recheck();
      async.flushMicrotasks();
      expect(phone.dialogs, 1);
      expect(states.last, StarSphereLocationState.permissionBlocked);
      expect(answers, 0);
      r.cancel('test');
    });
  });

  test('the wait bound: answered with the code of the state, shortly '
      'before deadline_at', () {
    fakeAsync((async) {
      open(LocPhone(state: LocationPermissionState.granted, services: false));
      async.elapse(const Duration(seconds: 26));
      expect(answers, 0);
      async.elapse(const Duration(seconds: 1));
      expect(answers, 1);
      expect(answer!.error!.code, NexaDeviceErrorCodes.unavailable);
      expect(
        answer!.error!.message,
        StarSphereDeviceReasons.locationServicesOff,
      );
      expect(ended, [StarSphereLocationWaitEnd.waitBound]);
      expect(async.pendingTimers, isEmpty);
    });
  });

  test('deadline_at already passed when the app comes back (timers did '
      'not run in the background): nothing is sent, no fix is read', () {
    fakeAsync((async) {
      final phone = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      final r = open(phone);
      async.flushMicrotasks();
      phone.services = true;
      final later = clock.now().add(const Duration(seconds: 40));
      withClock(Clock.fixed(later), r.recheck);
      async.flushMicrotasks();
      expect(answers, 1);
      expect(answer, isNull, reason: 'the platform expired the call');
      expect(phone.fixes, 0);
      expect(ended, [StarSphereLocationWaitEnd.deadlinePassed]);
    });
  });

  test('inside the answer margin when the app comes back: the state\'s '
      'code is sent, no fix is started', () {
    fakeAsync((async) {
      final phone = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      final r = open(phone);
      async.flushMicrotasks();
      phone.services = true;
      final later = clock.now().add(const Duration(seconds: 28));
      withClock(Clock.fixed(later), r.recheck);
      async.flushMicrotasks();
      expect(phone.fixes, 0);
      expect(
        answer!.error!.message,
        StarSphereDeviceReasons.locationServicesOff,
      );
    });
  });

  test('no deadline_at: maxUserWait bounds the wait', () {
    fakeAsync((async) {
      open(
        LocPhone(state: LocationPermissionState.granted, services: false),
        deadlineIn: null,
      );
      async.elapse(
        StarSphereLocationRequest.maxUserWait - const Duration(seconds: 1),
      );
      expect(answers, 0);
      async.elapse(const Duration(seconds: 1));
      expect(answers, 1);
    });
  });

  test('not in front: signals do not resume; the bound still applies', () {
    fakeAsync((async) {
      final phone = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      var front = false;
      final call = NexaToolCall.fromJson(
        locCall(
          'awaiting_client',
          deadline: clock
              .now()
              .toUtc()
              .add(const Duration(seconds: 30))
              .toIso8601String(),
        ),
      )!;
      NexaToolCallAnswer? got;
      final r = StarSphereLocationTool(
        phone,
      ).request(call: () => call, inForeground: () => front)..start();
      r.done.then((a) => got = a);
      async.flushMicrotasks();
      phone.services = true;
      async.elapse(const Duration(seconds: 10));
      expect(phone.fixes, 0);
      front = true;
      r.recheck();
      async.flushMicrotasks();
      expect(phone.fixes, 1);
      expect(got!.ok, isTrue);
    });
  });

  test('resuming asks whether the call is still open: closed → nothing '
      'read or sent; unknown → keeps waiting', () {
    fakeAsync((async) {
      final phone = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      var open_ = StarSphereCallOpen.unknown;
      final r = open(phone, stillOpen: () => open_);
      async.flushMicrotasks();
      phone.services = true;
      r.recheck();
      async.flushMicrotasks();
      expect(phone.fixes, 0);
      expect(answers, 0);
      expect(r.state, StarSphereLocationState.servicesOff);
      open_ = StarSphereCallOpen.closed;
      async.elapse(StarSphereLocationRequest.pollInterval);
      expect(phone.fixes, 0);
      expect(answers, 1);
      expect(answer, isNull);
      expect(ended, [StarSphereLocationWaitEnd.closed]);
    });
  });

  test('"Not now" in each waiting state: cancelled with the state\'s '
      'reason, once', () {
    fakeAsync((async) {
      for (final (phone, reason) in [
        (
          LocPhone(state: LocationPermissionState.granted, services: false),
          StarSphereDeviceReasons.locationServicesOff,
        ),
        (
          LocPhone(state: LocationPermissionState.blocked),
          StarSphereDeviceReasons.permissionBlocked,
        ),
        (
          LocPhone(state: LocationPermissionState.granted)
            ..fixError = ClientToolErrorCode.timeout,
          StarSphereDeviceReasons.fixTimeout,
        ),
      ]) {
        final r = open(phone);
        async.flushMicrotasks();
        expect(r.state!.waitsForUser, isTrue);
        r
          ..decline()
          ..decline();
        async.flushMicrotasks();
        expect(answers, 1);
        expect(answer!.error!.code, NexaDeviceErrorCodes.cancelled);
        expect(answer!.error!.message, reason);
        expect(ended, [StarSphereLocationWaitEnd.declined]);
        expect(async.pendingTimers, isEmpty);
      }
    });
  });

  test('open settings: the location page for services off, the app page '
      'for a refused permission, nothing otherwise', () {
    fakeAsync((async) {
      final off = LocPhone(
        state: LocationPermissionState.granted,
        services: false,
      );
      final r1 = open(off);
      async.flushMicrotasks();
      r1.openSettings();
      async.flushMicrotasks();
      expect((off.locationSettingsOpened, off.appSettingsOpened), (1, 0));
      r1.cancel('test');

      final blocked = LocPhone(state: LocationPermissionState.blocked);
      final r2 = open(blocked);
      async.flushMicrotasks();
      r2.openSettings();
      async.flushMicrotasks();
      expect(
        (blocked.locationSettingsOpened, blocked.appSettingsOpened),
        (0, 1),
      );
      r2.cancel('test');
      r2.openSettings();
      async.flushMicrotasks();
      expect(blocked.appSettingsOpened, 1, reason: 'finished: opens nothing');
    });
  });
}
