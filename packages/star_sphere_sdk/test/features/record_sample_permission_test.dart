// FX-02: `device.microphone.record_sample` asks for the microphone through
// the host's NexaPermissionHandler when the host supplied one (the SDK
// rule, as for voice messages in VOICE-20), not through the recording
// plugin's own OS prompt. Fake recorder: no microphone, no audio.
import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_core/testing.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import '../helpers.dart';

final class _Mic implements NexaMicrophoneRecorder {
  int asked = 0;
  int starts = 0;
  final _levels = StreamController<double>.broadcast();

  @override
  Future<bool> requestPermission() async {
    asked++;
    return true;
  }

  @override
  Future<void> start() async => starts++;
  @override
  Stream<double> get level => _levels.stream;
  @override
  Future<File?> stop() async => null;
  @override
  Future<void> cancel() async {}
  @override
  Future<void> dispose() => _levels.close();
}

final class _Handler implements NexaPermissionHandler {
  final asked = <NexaPermission>[];
  @override
  Future<bool> request(NexaPermission permission) async {
    asked.add(permission);
    return false;
  }
}

/// Records the run context the controller hands to a device tool.
final class _ProbeTool implements StarSphereDeviceTool {
  StarSphereToolRunContext? seen;

  @override
  String get name => StarSphereTools.recordSample;
  @override
  bool get needsUi => false;
  @override
  Future<bool> supported() async => true;

  @override
  Future<NexaToolCallAnswer> run(
    StarSphereToolRunContext ctx,
    NexaToolCall call,
  ) async {
    seen = ctx;
    return const NexaToolCallAnswer.failure(
      NexaToolCallError(NexaDeviceErrorCodes.cancelled),
    );
  }
}

final class _NoGateway implements HttpClientAdapter {
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => ResponseBody.fromString(
    '{"error":{"code":"not_found","retryable":false}}',
    404,
    headers: {
      Headers.contentTypeHeader: [Headers.jsonContentType],
    },
  );

  @override
  void close({bool force = false}) {}
}

NexaToolCall _call() => NexaToolCall.fromJson({
  'tool_call_id': 'tc_rec',
  'tool': StarSphereTools.recordSample,
  'side': 'client',
  'arguments': {'purpose': 'Create your voice'},
  'status': 'awaiting_client',
  'approval_required': true,
  'asynchronous': false,
})!;

void main() {
  group('the recording sheet', () {
    late _Mic mic;
    BuildContext? ctx;

    Future<void> open(
      WidgetTester tester, {
      Future<bool> Function()? requestMicrophone,
    }) async {
      mic = _Mic();
      await tester.pumpWidget(
        MaterialApp(
          supportedLocales: NexaLocale.supported,
          localizationsDelegates: NexaLocale.delegates,
          home: Scaffold(
            body: Builder(
              builder: (context) {
                ctx = context;
                return const SizedBox.expand();
              },
            ),
          ),
        ),
      );
      unawaited(
        StarSphereRecordSampleTool(recorder: () => mic).run(
          StarSphereToolRunContext(
            context: ctx,
            upload: (_, _, _) async => 'ast_voice',
            download: (_) async => Uint8List(0),
            requestMicrophone: requestMicrophone,
          ),
          _call(),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('asks the host request when one is given, never the plugin', (
      tester,
    ) async {
      var asked = 0;
      await open(
        tester,
        requestMicrophone: () async {
          asked++;
          return true;
        },
      );
      expect(asked, 0, reason: 'nothing is asked before Start');
      await tester.tap(find.byKey(const Key('labeeb_rec_start')));
      await tester.pump();
      expect(asked, 1);
      expect(mic.asked, 0);
      expect(mic.starts, 1);
      expect(find.byKey(const Key('labeeb_rec_live')), findsOneWidget);
      await tester.tap(find.byKey(const Key('labeeb_rec_cancel')));
      await tester.pumpAndSettle();
    });

    testWidgets('denied by the host: nothing records, the plugin is not '
        'asked', (tester) async {
      await open(tester, requestMicrophone: () async => false);
      await tester.tap(find.byKey(const Key('labeeb_rec_start')));
      await tester.pump();
      expect(find.byKey(const Key('labeeb_rec_denied')), findsOneWidget);
      expect(mic.asked, 0);
      expect(mic.starts, 0);
      await tester.tap(find.byKey(const Key('labeeb_rec_cancel')));
      await tester.pumpAndSettle();
    });

    testWidgets('without a host request it asks the recorder as before', (
      tester,
    ) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('labeeb_rec_start')));
      await tester.pump();
      expect(mic.asked, 1);
      expect(mic.starts, 1);
      await tester.tap(find.byKey(const Key('labeeb_rec_cancel')));
      await tester.pumpAndSettle();
    });
  });

  test('the tool-call controller hands its microphone request to the tool '
      'it runs', () async {
    final probe = _ProbeTool();
    final dio = Dio(BaseOptions(baseUrl: 'https://gw.test/nexa/api'))
      ..httpClientAdapter = _NoGateway();
    Future<bool> ask() async => true;
    Future<bool> Function()? current;
    final c =
        StarSphereToolCallController(
            api: StarSphereSdkClient(dio),
            media: NexaConversationMedia(),
            tools: [probe],
          )
          ..chatSession = (() => 'ses_1')
          ..conversation = (() => 'conv_1')
          ..microphonePermission = (() => current);
    addTearDown(c.dispose);
    current = ask; // read when the tool runs, not when it was set
    c.ingest(
      ConversationEvent.tryParse({
        'type': 'tool_call_updated',
        'event_id': 'evt_1',
        'session_id': 'ses_1',
        'sequence': 1,
        'occurred_at': '2026-10-28T10:00:00.000Z',
        'tool_call_id': 'tc_rec',
        'tool': StarSphereTools.recordSample,
        'side': 'client',
        'arguments': const <String, Object?>{},
        'status': 'awaiting_client',
        'approval_required': false,
        'asynchronous': false,
      })!,
    );
    // The tool runs asynchronously: wait for it (bounded), not for a fixed
    // time, so a loaded machine cannot fail this.
    for (var i = 0; i < 200 && probe.seen == null; i++) {
      await Future<void>.delayed(const Duration(milliseconds: 10));
    }
    expect(probe.seen, isNotNull);
    expect(probe.seen!.requestMicrophone, same(ask));
    // Let the run settle before the controller is disposed.
    await Future<void>.delayed(const Duration(milliseconds: 50));
  });

  testWidgets('the chat view gives the controller the host handler\'s '
      'microphone request', (tester) async {
    final handler = _Handler();
    final client = await tester.runAsync(
      () => StarSphere.initialize(
        config: testConfig(),
        auth: MockAuthProvider(),
        overrides: NexaOverrides(
          chatTransport: fastMock(),
          voiceTransport: MockRealtimeVoiceTransport(),
          voiceProvisioner: MockVoiceProvisioner(),
          permissionHandler: handler,
        ),
      ),
    );
    addTearDown(client!.dispose);
    expect(client.toolCalls.microphonePermission(), isNull);
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: client.chatView())),
    );
    await tester.pumpAndSettle();
    final ask = client.toolCalls.microphonePermission();
    expect(ask, isNotNull);
    expect(await ask!(), isFalse);
    expect(handler.asked, [NexaPermission.microphone]);
  });
}
