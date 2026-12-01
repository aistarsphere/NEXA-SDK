// AUTH-05 (b): the SDK's conversation cache and pending tool calls are
// kept per AMEER account and application, and the wipe removes both the
// per-account files and the application-keyed files of earlier builds.

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nexa_example/ameer/ameer_local_files.dart';
import 'package:star_sphere_sdk/star_sphere_sdk.dart';

NexaHistoryEntry _entry(String id) => NexaHistoryEntry(
  id: id,
  kind: NexaHistoryKind.chat,
  sessionId: id,
  title: 'private',
  startedAt: DateTime.utc(2026, 12),
  updatedAt: DateTime.utc(2026, 12),
);

void main() {
  late Directory support;

  setUp(() => support = Directory.systemTemp.createTempSync('ameer_cache'));
  tearDown(() => support.deleteSync(recursive: true));

  List<String> names() => [
    for (final f in support.listSync().whereType<File>())
      f.uri.pathSegments.last,
  ]..sort();

  group('AUTH-05 per-account conversation files', () {
    test('two accounts of one application never share a file', () async {
      final a = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      );
      final b = ameerConversationStores(
        support,
        userId: 'usr_b',
        applicationId: 'app_1',
      );
      await a.history.save([_entry('conv_a')]);

      expect(await b.history.load(), isEmpty);
      expect((await a.history.load()).single.sessionId, 'conv_a');
      expect(
        (a.pending as JsonFilePendingStore).file.path,
        isNot((b.pending as JsonFilePendingStore).file.path),
      );
    });

    test('one account keeps separate files per application', () async {
      final one = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      );
      final two = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_2',
      );
      await one.history.save([_entry('conv_1')]);

      expect(await two.history.load(), isEmpty);
    });

    test('the same account and application get the same files again '
        '(the cache survives a restart)', () async {
      await ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      ).history.save([_entry('conv_a')]);

      final again = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      );
      expect((await again.history.load()).single.sessionId, 'conv_a');
    });

    test('neither id is readable from a file name', () async {
      await ameerConversationStores(
        support,
        userId: 'usr_secret',
        applicationId: 'app_secret',
      ).history.save([_entry('c')]);

      expect(names().join(), isNot(contains('secret')));
    });

    test('without a user id nothing is written to disk', () async {
      for (final id in [null, '']) {
        final stores = ameerConversationStores(
          support,
          userId: id,
          applicationId: 'app_1',
        );
        await stores.history.save([_entry('c')]);
        expect(stores.pending, isA<InMemoryPendingStore>());
      }
      expect(names(), isEmpty);
    });
  });

  group('AUTH-05 wipe', () {
    test('removes per-account files, application-keyed files of earlier '
        'builds and the device-wide ones; keeps everything else', () async {
      final stores = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      );
      await stores.history.save([_entry('conv_a')]);
      (stores.pending as JsonFilePendingStore).file.writeAsStringSync('{}');
      const old = [
        'star_sphere_history_app_1.json',
        'star_sphere_pending_app_1.json',
        'star_sphere_history.json',
        'star_sphere_pending.json',
      ];
      const kept = [
        'star_sphere_installation_id',
        'labeeb_theme.json',
        'ameer_notifications_0a1b2c3d.json',
        'history_notes.txt',
      ];
      for (final n in [...old, ...kept]) {
        File('${support.path}/$n').writeAsStringSync('x');
      }
      expect(names(), hasLength(old.length + kept.length + 2));

      await wipeAmeerConversationFiles(support);

      expect(names(), [...kept]..sort());
    });

    test('a missing directory is not an error', () async {
      await wipeAmeerConversationFiles(Directory('${support.path}/none'));
    });
  });

  group('AUTH-05 upgrade', () {
    test('application-keyed files of earlier builds are removed; the '
        "signed-in account's own files stay", () async {
      final stores = ameerConversationStores(
        support,
        userId: 'usr_a',
        applicationId: 'app_1',
      );
      await stores.history.save([_entry('conv_a')]);
      File(
        '${support.path}/star_sphere_history_app_1.json',
      ).writeAsStringSync('[]');
      File(
        '${support.path}/star_sphere_pending_app_1.json',
      ).writeAsStringSync('{}');

      await deleteLegacyAmeerConversationFiles(support);

      expect(names(), hasLength(1));
      expect((await stores.history.load()).single.sessionId, 'conv_a');
    });
  });
}
