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

Map<String, Object?> _viewJson({
  required bool oversized,
  String id = _id,
  int revision = 1,
  String? supersedes,
  String total = '25000',
}) => {
  'interaction_id': id,
  'tool_call_id': 'tc_1',
  'revision': revision,
  'kind': 'proposal',
  'state': 'presented',
  'supersedes': ?supersedes,
  'requires_tap': false,
  'payload_version': 'q$revision',
  'answerable': ['approve', 'reject', 'cancel'],
  'document': {
    'schema': 'interaction/v1',
    'kind': 'proposal',
    'title': {'en': 'Order'},
    'summary': {'en': 'Order 2 items.'},
    'risk': 'normal',
    'totals': [
      {
        'label': {'en': 'Total'},
        'amount': {'amount': total, 'currency': 'IQD'},
      },
    ],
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

int _seq = 0;

ConversationEvent _presented({
  required bool oversized,
  String id = _id,
  int revision = 1,
  String? supersedes,
  String total = '25000',
}) => ConversationEvent.tryParse({
  'type': 'interaction_presented',
  'event_id': 'evt_${++_seq}',
  'session_id': _sid,
  'sequence': _seq,
  'occurred_at': DateTime.utc(2026, 11, 30, 10).toIso8601String(),
  ..._viewJson(
    oversized: oversized,
    id: id,
    revision: revision,
    supersedes: supersedes,
    total: total,
  ),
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

  // A dropped revision between two shown ones must not hide a change: the
  // third revision is held and flagged exactly as if it followed the first.
  group('a dropped revision inside a chain', () {
    late _Api api;
    late StarSphereInteractionController c;

    setUp(() async {
      _seq = 0;
      api = _Api();
      c = StarSphereInteractionController(
        api: api,
        presentArmingDelay: const Duration(seconds: 30),
      );
      await c.attachSession(_sid, grantedTokens: _granted);
    });
    tearDown(() => c.dispose());

    Future<void> expectHeldAndFlagged(String id, int revision) async {
      final e = c.interaction(id)!;
      expect(e.view.revision, revision);
      expect(e.view.proposal, isNotNull);
      expect(e.valuesChanged, isTrue, reason: 'the total changed');
      expect(e.isArming(), isTrue, reason: 'Confirm is held again');
      expect(e.canAnswer(InteractionAction.approve), isFalse);
      final r = await c.approve(id);
      expect(r.status, isNot(StarSphereAnswerStatus.accepted));
      expect(api.answers, isEmpty);
    }

    test('same interaction: rev 1, rev 2 dropped, rev 3 changed', () async {
      c
        ..ingest(_presented(oversized: false))
        ..ingest(_presented(oversized: true, revision: 2, total: '99000'))
        ..ingest(_presented(oversized: false, revision: 3, total: '99000'));
      await expectHeldAndFlagged(_id, 3);
    });

    test('same interaction: rev 1 then rev 3 directly (reference)', () async {
      c
        ..ingest(_presented(oversized: false))
        ..ingest(_presented(oversized: false, revision: 3, total: '99000'));
      await expectHeldAndFlagged(_id, 3);
    });

    test('superseding chain: A, B dropped, C changed', () async {
      c
        ..ingest(_presented(oversized: false, id: 'itx_A0000001'))
        ..ingest(
          _presented(
            oversized: true,
            id: 'itx_B0000001',
            supersedes: 'itx_A0000001',
            total: '99000',
          ),
        )
        ..ingest(
          _presented(
            oversized: false,
            id: 'itx_C0000001',
            supersedes: 'itx_B0000001',
            total: '99000',
          ),
        );
      await expectHeldAndFlagged('itx_C0000001', 1);
    });

    test('superseding chain: A then C directly (reference)', () async {
      c
        ..ingest(_presented(oversized: false, id: 'itx_A0000001'))
        ..ingest(
          _presented(
            oversized: false,
            id: 'itx_C0000001',
            supersedes: 'itx_A0000001',
            total: '99000',
          ),
        );
      await expectHeldAndFlagged('itx_C0000001', 1);
    });
  });
}
