// The file behind the session store: one small JSON file per application
// and account, holding ids and capability names only.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

StarSphereSessionRecord _record({String id = 'ses_1', int sequence = 7}) =>
    StarSphereSessionRecord(
      sessionId: id,
      conversationId: 'conv_1',
      expiresAt: DateTime.utc(2026, 12, 1, 10),
      lastSequence: sequence,
      grantedCapabilities: const {'textChat', 'toolCalling'},
      grantedCapabilityTokens: const {'text_chat', 'interactions'},
      creationHash: 'abc123',
    );

void main() {
  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('session_store'));
  tearDown(() => dir.deleteSync(recursive: true));

  JsonFileSessionStore store({String app = 'app_1', String account = 'u1'}) =>
      JsonFileSessionStore.forAccount(
        dir,
        applicationId: app,
        accountKey: account,
      );

  List<String> names() => [
    for (final f in dir.listSync()) f.uri.pathSegments.last,
  ];

  test('round trip; the file name shows neither the application nor the '
      'account', () async {
    final s = store(account: 'person@example.com');
    expect(await s.read(), isNull);
    await s.write(_record());
    final back = (await s.read())!;
    expect(back.sessionId, 'ses_1');
    expect(back.conversationId, 'conv_1');
    expect(back.expiresAt, DateTime.utc(2026, 12, 1, 10));
    expect(back.lastSequence, 7);
    expect(back.grantedCapabilities, {'textChat', 'toolCalling'});
    expect(back.grantedCapabilityTokens, {'text_chat', 'interactions'});
    expect(back.creationHash, 'abc123');
    expect(back.clientToolsRefused, isFalse);

    expect(names(), hasLength(1), reason: 'no temporary file is left');
    expect(
      names().single,
      matches(RegExp(r'^session_[0-9a-f]{12}_[0-9a-f]{12}\.json$')),
    );
    expect(names().single, isNot(contains('person')));
    expect(names().single, isNot(contains('app_1')));

    await s.write(_record(sequence: 9));
    expect((await s.read())!.lastSequence, 9);
    await s.clear();
    expect(names(), isEmpty);
    await s.clear(); // safe when there is nothing
  });

  test(
    'one file per account and per application; none reads another\'s',
    () async {
      final a = store(account: 'A');
      final b = store(account: 'B');
      final otherApp = store(app: 'app_2', account: 'A');
      await a.write(_record(id: 'ses_A'));
      expect(await b.read(), isNull);
      expect(await otherApp.read(), isNull);
      await b.write(_record(id: 'ses_B'));
      expect((await a.read())!.sessionId, 'ses_A');
      expect((await b.read())!.sessionId, 'ses_B');
      expect(names(), hasLength(2));
      await b.clear();
      expect((await a.read())!.sessionId, 'ses_A', reason: 'B cleared only B');
    },
  );

  test('a file of another account placed under this account\'s name is '
      'not read, and is removed', () async {
    final a = store(account: 'A');
    final b = store(account: 'B');
    await a.write(_record(id: 'ses_A'));
    a.file!.copySync(b.file!.path);
    expect(await b.read(), isNull);
    expect(b.file!.existsSync(), isFalse);
    expect((await a.read())!.sessionId, 'ses_A');
  });

  test(
    'no account key (or application id): nothing is kept, no file',
    () async {
      for (final s in [
        store(account: ''),
        store(account: '   '),
        store(app: ''),
      ]) {
        expect(s.file, isNull);
        await s.write(_record());
        expect(await s.read(), isNull);
        await s.clear();
      }
      expect(names(), isEmpty);
    },
  );

  test('a corrupt, truncated, foreign-version or wrongly typed record is '
      'absent and removed, never a crash', () async {
    final s = store();
    await s.write(_record());
    final good = jsonDecode(s.file!.readAsStringSync()) as Map<String, Object?>;
    Map<String, Object?> session(Map<String, Object?> change) => {
      ...good,
      'session': {...good['session']! as Map<String, Object?>, ...change},
    };
    final bad = <String>[
      '',
      '{',
      'not json at all',
      '[]',
      '"text"',
      jsonEncode({...good, 'v': 2}),
      jsonEncode({...good, 'session': 'x'}),
      jsonEncode({...good}..remove('session')),
      jsonEncode(session({'session_id': 5})),
      jsonEncode(session({'session_id': ''})),
      jsonEncode(session({'session_id': 'x' * 300})),
      jsonEncode(session({'expires_at': 'soon'})),
      jsonEncode(session({'last_sequence': -1})),
      jsonEncode(session({'last_sequence': '7'})),
      jsonEncode(session({'creation_hash': null})),
      jsonEncode(session({'conversation_id': 9})),
      jsonEncode(session({'granted_capabilities': 'all'})),
      jsonEncode(
        session({
          'granted_capability_tokens': [1, 2],
        }),
      ),
    ];
    for (final content in bad) {
      s.file!.writeAsStringSync(content);
      expect(await s.read(), isNull, reason: content);
      expect(s.file!.existsSync(), isFalse, reason: content);
    }
    // Still usable afterwards.
    await s.write(_record());
    expect(await s.read(), isNotNull);
  });

  test('an oversized file is absent and removed', () async {
    final s = store();
    await s.write(_record());
    final good = jsonDecode(s.file!.readAsStringSync()) as Map<String, Object?>;
    s.file!.writeAsStringSync(
      jsonEncode({...good, 'padding': 'x' * JsonFileSessionStore.maxFileBytes}),
    );
    expect(await s.read(), isNull);
    expect(s.file!.existsSync(), isFalse);
  });

  test('deleteAll removes the session files of every account and nothing '
      'else', () async {
    await store(account: 'A').write(_record());
    await store(account: 'B').write(_record());
    await store(app: 'app_2', account: 'A').write(_record());
    File('${dir.path}/session_notes.txt').writeAsStringSync('host file');
    File('${dir.path}/history_12345678.json').writeAsStringSync('{}');
    await JsonFileSessionStore.deleteAll(dir);
    expect(names()..sort(), ['history_12345678.json', 'session_notes.txt']);
    await JsonFileSessionStore.deleteAll(Directory('${dir.path}/missing'));
  });
}
