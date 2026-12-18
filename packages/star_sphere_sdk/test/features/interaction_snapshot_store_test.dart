// InteractionSnapshotStore: what survives a session end or a restart so
// history chips can be drawn read-only. Per account and application, bounded,
// tolerant of a corrupt file, and never holding answerable data.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

import 'support/interaction_fixture.dart';

InteractionSnapshot _snap(
  String id, {
  String state = 'presented',
  DateTime? at,
  String kind = 'cards',
}) => InteractionSnapshot(
  view: InteractionView.tryParse({
    'interaction_id': id,
    'tool_call_id': 'tc_$id',
    'revision': 2,
    'kind': kind,
    'state': state,
    'reason': state == 'cancelled' ? 'session_ended' : null,
    'payload_version': 'pv_secret',
    'answerable': ['select', 'approve'],
    'expires_at': '2030-01-01T00:00:00Z',
    'document': kind == 'cards'
        ? {
            'schema': 'interaction/v1',
            'kind': 'cards',
            'title': {'en': 'Nearby'},
            'items': [
              {
                'id': 'i1',
                'title': {'en': 'Place one'},
                'actions': [
                  {
                    'id': 'pick',
                    'kind': 'select',
                    'label': {'en': 'Choose'},
                  },
                ],
              },
            ],
          }
        : {
            'schema': 'interaction/v1',
            'kind': 'proposal',
            'title': {'en': 'Your cart'},
            'summary': {'en': 'Order 3 items.'},
            'risk': 'normal',
          },
    'outcome': {
      'selected': {'item_id': 'i1', 'action_id': 'pick'},
    },
  })!,
  seenAt: at ?? DateTime.utc(2026, 11, 30, 10),
);

void main() {
  late Directory dir;

  setUp(() => dir = Directory.systemTemp.createTempSync('ix_snap_'));
  tearDown(() {
    if (dir.existsSync()) dir.deleteSync(recursive: true);
  });

  JsonFileInteractionSnapshotStore store({
    String app = 'app_one',
    String account = 'user_1',
  }) => JsonFileInteractionSnapshotStore.forAccount(
    dir,
    applicationId: app,
    accountKey: account,
  );

  test('round trip keeps what draws the chip, never answerable data', () async {
    final s = store();
    await s.save('conv_1', [_snap('itx_1'), _snap('itx_2', kind: 'proposal')]);
    final back = await s.load('conv_1');
    expect(back.map((e) => e.interactionId), ['itx_1', 'itx_2']);
    final v = back.first.view;
    expect(v.kind, InteractionKind.cards);
    expect(v.state, InteractionState.presented);
    expect(v.revision, 2);
    expect(v.toolCallId, 'tc_itx_1');
    expect(v.cards!.title!.pick('en'), 'Nearby');
    expect(v.outcome!.selected!.itemId, 'i1');
    expect(back.first.seenAt, DateTime.utc(2026, 11, 30, 10));
    // Nothing that could answer or time an answer is kept.
    expect(v.answerable, isEmpty);
    expect(v.payloadVersion, isNull);
    expect(v.expiresAt, isNull);
    final raw = s.file.readAsStringSync();
    expect(raw, isNot(contains('pv_secret')));
    expect(raw, isNot(contains('answerable')));
    // Neither id is readable from the file name or the file.
    expect(s.file.path, isNot(contains('user_1')));
    expect(s.file.path, isNot(contains('app_one')));
    expect(raw, isNot(contains('user_1')));
    expect(raw, isNot(contains('app_one')));
  });

  test('save merges by interaction id and drops replaced ones', () async {
    final s = store();
    await s.save('conv_1', [_snap('itx_1'), _snap('itx_2')]);
    await s.save(
      'conv_1',
      [_snap('itx_1', state: 'cancelled'), _snap('itx_3')],
      drop: {'itx_2'},
    );
    final back = await s.load('conv_1');
    expect(back.map((e) => e.interactionId), ['itx_1', 'itx_3']);
    expect(back.first.view.state, InteractionState.cancelled);
    expect(await s.load('conv_other'), isEmpty);
  });

  test('accounts and applications never share snapshots', () async {
    await store().save('conv_1', [_snap('itx_1')]);
    expect(await store(account: 'user_2').load('conv_1'), isEmpty);
    expect(await store(app: 'app_two').load('conv_1'), isEmpty);
    expect(await store().load('conv_1'), hasLength(1));
    // A file renamed to another account's name is not read as theirs.
    final mine = store().file;
    final theirs = store(account: 'user_2').file;
    mine.copySync(theirs.path);
    expect(await store(account: 'user_2').load('conv_1'), isEmpty);
  });

  test(
    'bounded: receipts (records of real operations) are evicted last',
    () async {
      final base = DateTime.utc(2026);
      final receipt = InteractionSnapshot(
        view: InteractionView.tryParse(
          fxView9(
            'itx_order',
            kind: 'receipt',
            document: fxContractDoc('receipt-order'),
          ),
        )!,
        seenAt: base,
        entity: const StarSphereEntityRef(key: 'order:o1'),
      );
      for (final s in <InteractionSnapshotStore>[
        store(),
        InMemoryInteractionSnapshotStore(),
      ]) {
        await s.save('conv_1', [
          receipt,
          for (var i = 0; i < 210; i++)
            _snap('itx_$i', at: base.add(Duration(minutes: i + 1))),
        ]);
        final kept = await s.load('conv_1');
        expect(kept, hasLength(InteractionSnapshotLimits.maxInteractions));
        final r = kept.where((e) => e.interactionId == 'itx_order');
        expect(r, hasLength(1), reason: '${s.runtimeType}: the oldest, kept');
        expect(r.single.entity, const StarSphereEntityRef(key: 'order:o1'));
      }
    },
  );

  test('bounded: 200 interactions, 50 conversations, newest kept', () async {
    final s = store();
    final base = DateTime.utc(2026);
    await s.save('conv_big', [
      for (var i = 0; i < 230; i++)
        _snap('itx_$i', at: base.add(Duration(minutes: i))),
    ]);
    final big = await s.load('conv_big');
    expect(big, hasLength(InteractionSnapshotLimits.maxInteractions));
    expect(big.first.interactionId, 'itx_30');
    expect(big.last.interactionId, 'itx_229');

    final m = InMemoryInteractionSnapshotStore();
    for (var c = 0; c < 55; c++) {
      await m.save('conv_$c', [
        _snap('itx_c$c', at: base.add(Duration(days: c))),
      ]);
    }
    expect(await m.load('conv_0'), isEmpty);
    expect(await m.load('conv_54'), hasLength(1));

    for (var c = 0; c < 55; c++) {
      await s.save('c_$c', [_snap('x_$c', at: base.add(Duration(days: c)))]);
    }
    final all =
        (jsonDecode(s.file.readAsStringSync()) as Map)['conversations'] as Map;
    expect(all.length, InteractionSnapshotLimits.maxConversations);
    expect(await s.load('c_54'), hasLength(1));
  });

  test(
    'a corrupt file reads as empty and is replaced on the next write',
    () async {
      final s = store();
      s.file
        ..parent.createSync(recursive: true)
        ..writeAsStringSync('{not json');
      expect(await s.load('conv_1'), isEmpty);
      await s.save('conv_1', [_snap('itx_1')]);
      expect(await s.load('conv_1'), hasLength(1));
      // Unusable entries inside a valid file are skipped.
      final j = jsonDecode(s.file.readAsStringSync()) as Map<String, Object?>;
      ((j['conversations']! as Map)['conv_1']! as Map)['items'] = [
        'junk',
        {'interaction_id': 'itx_k', 'kind': 'mystery'},
        ...(((j['conversations']! as Map)['conv_1']! as Map)['items']! as List),
      ];
      s.file.writeAsStringSync(jsonEncode(j));
      expect((await s.load('conv_1')).map((e) => e.interactionId), ['itx_1']);
    },
  );

  test('remove, clear (sign-out) and deleteAll', () async {
    final s = store();
    await s.save('conv_1', [_snap('itx_1')]);
    await s.save('conv_2', [_snap('itx_2')]);
    await s.remove('conv_1');
    expect(await s.load('conv_1'), isEmpty);
    expect(await s.load('conv_2'), hasLength(1));
    await s.clear();
    expect(s.file.existsSync(), isFalse);
    expect(await s.load('conv_2'), isEmpty);

    await store(account: 'a').save('c', [_snap('x')]);
    await store(app: 'b').save('c', [_snap('y')]);
    File('${dir.path}/unrelated.json').writeAsStringSync('{}');
    await JsonFileInteractionSnapshotStore.deleteAll(dir);
    expect(dir.listSync().map((f) => f.uri.pathSegments.last), [
      'unrelated.json',
    ]);
  });
}
