import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'snapshot_replay_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final path = Platform.environment['SURAHCYCLE_MIGRATION_SNAPSHOT'];
  final enabled = path != null && path.trim().isNotEmpty;

  test(
    'private migration snapshot is consumable by the actual Flutter client',
    () async {
      try {
        final snapshot = await readVerifiedMigrationSnapshot(path!);
        final data = snapshot['data']! as Map<String, Object?>;
        final capture = snapshot['capture']! as Map<String, Object?>;
        final report = await replayMigrationJournal(
          userIds: [
            for (final user in data['users']! as List<Object?>)
              (user! as Map<String, Object?>)[r'$id']! as String,
          ],
          rows: [
            for (final row in data['rows']! as List<Object?>)
              row! as Map<String, Object?>,
          ],
          snapshotAtUtc: DateTime.parse(
            capture['completedAtUtc']! as String,
          ).toUtc(),
        );
        // Evidence is bound to the exact snapshot, without printing account
        // ids, endpoint, email addresses, journal contents or the private path.
        // ignore: avoid_print
        print(
          jsonEncode({
            'snapshotSha256': snapshot['sha256'],
            ...report.toSafeJson(),
          }),
        );
      } on MigrationReplayFailure catch (failure) {
        fail(failure.code);
      } on Object {
        fail('client-replay-rejected-private-input');
      }
    },
    skip: enabled
        ? false
        : 'Set SURAHCYCLE_MIGRATION_SNAPSHOT to a private local JSON produced by '
              'tool/hostinger_migration.py snapshot. No real-data client replay '
              'has been verified when this test is skipped.',
    timeout: const Timeout(Duration(minutes: 10)),
  );
}
