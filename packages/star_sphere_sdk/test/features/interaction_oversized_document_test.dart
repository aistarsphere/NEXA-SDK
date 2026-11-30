// AUTH-19: an oversized interaction document is never stored in the
// snapshot file and never becomes something the user can confirm.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

const _sid = 'ses_1';
const _id = 'itx_A0000001';
const _granted = {
  'textChat',
  'toolCalling',
  'interactions',
  'interactions.proposal/1',
  'interactions.form/1',
  'interactions.cards/1',
};

Map<String, Object?> _viewJson({required bool oversized}) => {
  'interaction_id': _id,
  'tool_call_id': 'tc_1',
  'revision': 1,
  'kind': 'proposal',
  'state': 'presented',
  'requires_tap': false,
  'payload_version': 'q1',
  'answerable': ['approve', 'reject', 'cancel'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'Order'},
    'summary': {'en': 'Order 2 items for 25,000 IQD.'},
    'risk': 'normal',
    if (oversized) 'x_padding': 'x' * (InteractionCaps.maxBytes + 1),
  },
  'confirmation': {'ui': true, 'voice': false},
};

final class _Api implements StarSphereInteractionApi {
  final answers = <InteractionAnswer>[];

  @override
  Future<List<InteractionView>> openInteractions(String sessionId) async =>
      const [];

  @override
  Future<InteractionView> interaction(String sessionId, String id) async =>
      throw const StarSphereInteractionException(
        code: 'interaction_not_found',
        status: 404,
      );

  @override
  Future<InteractionView> answerInteraction(
    String sessionId,
    String interactionId,
    InteractionAnswer answer,
  ) async {
    answers.add(answer);
    return InteractionView.tryParse({
      ..._viewJson(oversized: false),
      'state': 'approved',
      'answerable': <String>[],
    })!;
  }
}

ConversationEvent _presented({required bool oversized}) =>
    ConversationEvent.tryParse({
      'type': 'interaction_presented',
      'event_id': 'evt_1',
      'session_id': _sid,
      'sequence': 1,
      'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
      ..._viewJson(oversized: oversized),
    })!;

void main() {
  group('snapshot', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('itx_oversized'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('the oversized raw document is not written to the file', () async {
      final view = InteractionView.tryParse(_viewJson(oversized: true))!;
      final snapshot = InteractionSnapshot(
        view: view,
        seenAt: DateTime.utc(2026, 11, 30, 10),
      );
      expect(utf8.encode(jsonEncode(snapshot.toJson())).length, lessThan(600));
      final store = JsonFileInteractionSnapshotStore.forAccount(
        dir,
        applicationId: 'app_test',
        accountKey: 'account_1',
      );
      await store.save('cnv_1', [snapshot]);
      expect(store.file.lengthSync(), lessThan(1200));
      // Still restorable as a (document-less) chip.
      final restored = await store.load('cnv_1');
      expect(restored.single.interactionId, _id);
      expect(restored.single.view.proposal, isNull);
    });
  });

  group('confirmation safety', () {
    late _Api api;
    late StarSphereInteractionController c;

    setUp(() async {
      api = _Api();
      c = StarSphereInteractionController(
        api: api,
        presentArmingDelay: Duration.zero,
      );
      await c.attachSession(_sid, grantedTokens: _granted);
    });
    tearDown(() => c.dispose());

    test('a proposal whose document was dropped cannot be approved', () async {
      c.ingest(_presented(oversized: true));
      final e = c.interaction(_id)!;
      expect(e.view.document, isA<UnknownInteractionDocument>());
      expect(e.view.proposal, isNull);
      final r = await c.approve(_id);
      expect(r.status, isNot(StarSphereAnswerStatus.accepted));
      expect(api.answers, isEmpty, reason: 'nothing the user saw to approve');
      // Declining stays possible.
      final rejected = await c.reject(_id);
      expect(api.answers.single.action, InteractionAction.reject);
      expect(rejected.status, StarSphereAnswerStatus.accepted);
    });

    test('the same proposal within the limit is approved as before', () async {
      c.ingest(_presented(oversized: false));
      final r = await c.approve(_id);
      expect(r.status, StarSphereAnswerStatus.accepted);
      expect(api.answers.single.action, InteractionAction.approve);
    });
  });
}
