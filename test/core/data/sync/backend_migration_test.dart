import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:murajaah/core/data/data.dart';
import 'package:murajaah/core/data/sync/drift_backend_migration_backfill.dart';
import 'package:murajaah/core/sync/sync.dart';

import '../../sync/sync_fixtures.dart';

void main() {
  final cloud = AppwriteConfig.resolve(
    endpoint: AppwriteConfig.defaultEndpoint,
    projectId: AppwriteConfig.defaultProjectId,
  );
  final destination = AppwriteConfig.resolve(
    endpoint: 'https://appwrite.example.test/v1',
    projectId: AppwriteConfig.defaultProjectId,
  );
  const user = 'retained-user';
  late AppDatabase database;
  late DriftSyncStore oldStore;
  late DriftSyncStore newStore;

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    addTearDown(database.close);
    oldStore = DriftSyncStore(
      database,
      owner: SyncBackendScope.ownerFor(cloud, user),
    );
    newStore = DriftSyncStore(
      database,
      owner: SyncBackendScope.ownerFor(destination, user),
    );
  });

  test('Cloud keeps legacy keys; either backend value isolates state', () {
    expect(oldStore.owner, SyncOwnerKey.user(user));
    expect(newStore.owner, isNot(oldStore.owner));
    expect(newStore.owner.belongsToUser(user), isTrue);
    expect(newStore.owner.belongsToUser('different-user'), isFalse);
    expect(SyncOwnerKey.stored(newStore.owner.value), newStore.owner);
    final differentProject = AppwriteConfig.resolve(
      endpoint: destination.endpoint,
      projectId: 'another-project',
    );
    expect(
      SyncBackendScope.ownerFor(differentProject, user),
      isNot(newStore.owner),
    );
    expect(
      () => SyncBackendScope.ownerFor(
        AppwriteConfig.resolve(endpoint: '', projectId: ''),
        user,
      ),
      throwsArgumentError,
    );
  });

  test(
    'a same-ID login cannot inherit old activation, cursor or queue',
    () async {
      await oldStore.recordActivationChoice(
        choice: SyncActivationChoice.merge,
        backupId: 'old-backup',
        decidedAtUtc: at(0),
      );
      await oldStore.applyPulledPage(
        SyncPullPage(
          envelopes: const [],
          cursor: const SyncCursor('old-page'),
          hasMore: false,
        ),
        apply: (_) async {},
        nowUtc: at(1),
      );
      await oldStore.recordPushWatermark(at(1));
      await oldStore.outbox.enqueue(
        envelopeOf(entityId: 'theme'),
        nowUtc: at(1),
      );
      final gateway = _CountingGateway();
      final runner = SyncCycleRunner(
        database: database,
        store: newStore,
        gateway: gateway,
        nowUtc: () => at(2),
      );
      expect((await runner.runOnce()).ran, isFalse);
      expect(gateway.calls, 0);
      expect(await newStore.pullCursor(), SyncCursor.beginning);
      expect(await newStore.outbox.pendingCount(), 0);
      expect(await oldStore.isSyncActive(), isTrue);
      expect(await oldStore.pullCursor(), const SyncCursor('old-page'));
      expect(await oldStore.outbox.pendingCount(), 1);
    },
  );

  test(
    'retained account can activate destination only after backup and merge',
    () async {
      final tombstone = tombstoneOf(
        entityId: 'removed-plan',
        entityType: SyncEntityType.learningState,
      );
      await oldStore.outbox.enqueue(tombstone, nowUtc: at(1));
      final backups = _Backups();
      final activation = SyncActivationCoordinator(
        store: newStore,
        backups: backups,
        inventory: _Inventory(),
        backfill: DriftBackendMigrationBackfill(
          delegate: _EmptyBackfill(),
          source: oldStore.outbox,
          destination: newStore.outbox,
        ),
        nowUtc: () => at(2),
        createToken: () => 'preview',
      );
      final preview = await activation.prepareFirstSync(
        SyncAccount(
          userId: user,
          linkedProviders: const [SyncAuthProvider.google],
        ),
      );
      expect(backups.count, 1);
      expect(await newStore.isSyncActive(), isFalse);
      expect(await newStore.outbox.pendingCount(), 0);
      await activation.finishFirstSync(
        previewToken: preview.token,
        choice: SyncActivationChoice.merge,
      );
      expect(await activation.isSyncActiveFor(user), isTrue);
      final copied = (await newStore.outbox.peek()).single.envelope;
      expect(copied, tombstone);
      expect(copied.idempotencyKey, tombstone.idempotencyKey);
      expect(copied.isTombstone, isTrue);
      expect((await oldStore.outbox.peek()).single.envelope, tombstone);
    },
  );

  test(
    'declining destination leaves the old queue and activation intact',
    () async {
      await oldStore.recordActivationChoice(
        choice: SyncActivationChoice.merge,
        backupId: 'old',
        decidedAtUtc: at(0),
      );
      await oldStore.outbox.enqueue(
        tombstoneOf(entityId: 'removed'),
        nowUtc: at(1),
      );
      final activation = SyncActivationCoordinator(
        store: newStore,
        backups: _Backups(),
        inventory: _Inventory(),
        backfill: DriftBackendMigrationBackfill(
          delegate: _EmptyBackfill(),
          source: oldStore.outbox,
          destination: newStore.outbox,
        ),
        nowUtc: () => at(2),
        createToken: () => 'preview',
      );
      await activation.prepareFirstSync(
        SyncAccount(userId: user, linkedProviders: const []),
      );
      await activation.finishFirstSync(
        previewToken: 'preview',
        choice: SyncActivationChoice.keepDeviceLocalOnly,
      );
      expect(await newStore.isSyncActive(), isFalse);
      expect(await newStore.outbox.pendingCount(), 0);
      expect(await oldStore.isSyncActive(), isTrue);
      expect(await oldStore.outbox.pendingCount(), 1);
    },
  );

  test(
    'copy retries preserve idempotency and never remove source events',
    () async {
      final event = envelopeOf(entityId: 'theme', userId: user);
      await oldStore.outbox.enqueue(event, nowUtc: at(1));
      for (var attempt = 0; attempt < 2; attempt++) {
        await oldStore.outbox.copyPendingTo(newStore.outbox, nowUtc: at(2));
      }
      expect(await oldStore.outbox.pendingCount(), 1);
      expect(await newStore.outbox.pendingCount(), 1);
      expect((await newStore.outbox.peek()).single.envelope, event);
    },
  );

  test('a newer destination edit wins over a copied stale event', () async {
    await oldStore.outbox.enqueue(envelopeOf(entityId: 'theme'), nowUtc: at(1));
    final newer = envelopeOf(entityId: 'theme', id: 'newer', updatedMinute: 4);
    await newStore.outbox.enqueue(newer, nowUtc: at(4));
    await oldStore.outbox.copyPendingTo(newStore.outbox, nowUtc: at(5));
    expect((await newStore.outbox.peek()).single.envelope, newer);
  });

  test(
    'a stale Cloud tombstone cannot replace a newer destination restore',
    () async {
      final deleted = tombstoneOf(entityId: 'restored-record');
      final restored = envelopeOf(
        entityId: 'restored-record',
        id: 'newer-restore',
        updatedMinute: 4,
      );
      await oldStore.outbox.enqueue(deleted, nowUtc: at(1));
      await newStore.outbox.enqueue(restored, nowUtc: at(4));

      for (var attempt = 0; attempt < 2; attempt++) {
        final copied = await oldStore.outbox.copyPendingTo(
          newStore.outbox,
          nowUtc: at(5),
        );
        expect((await newStore.outbox.peek()).single.envelope, restored);
        expect((await oldStore.outbox.peek()).single.envelope, deleted);
        expect(copied, isEmpty);
      }
    },
  );

  test(
    'quarantine blocks migration without copying a partial source queue',
    () async {
      await oldStore.outbox.enqueue(envelopeOf(entityId: 'one'), nowUtc: at(1));
      await oldStore.outbox.enqueue(
        envelopeOf(entityId: 'two', id: 'two'),
        nowUtc: at(1),
      );
      await oldStore.outbox.quarantine(['two'], 'schema-mismatch');
      await expectLater(
        oldStore.outbox.copyPendingTo(newStore.outbox, nowUtc: at(2)),
        throwsA(isA<SyncActivationException>()),
      );
      expect(await newStore.outbox.pendingCount(), 0);
      expect(await oldStore.outbox.pendingCount(), 1);
      expect((await oldStore.outbox.quarantined()).length, 1);
    },
  );

  test('foreign envelope rolls back the whole copy', () async {
    await oldStore.outbox.enqueue(envelopeOf(entityId: 'valid'), nowUtc: at(1));
    await oldStore.outbox.enqueue(
      envelopeOf(entityId: 'foreign', id: 'foreign', userId: 'someone-else'),
      nowUtc: at(1),
    );
    await expectLater(
      oldStore.outbox.copyPendingTo(newStore.outbox, nowUtc: at(2)),
      throwsStateError,
    );
    expect(await newStore.outbox.pendingCount(), 0);
    expect(await oldStore.outbox.pendingCount(), 2);
  });

  test('another user cannot receive the migrated queue', () async {
    final other = DriftSyncStore(
      database,
      owner: SyncBackendScope.ownerFor(destination, 'another-user'),
    );
    expect(
      () => oldStore.outbox.copyPendingTo(other.outbox, nowUtc: at(1)),
      throwsStateError,
    );
  });

  test('background scan never recopies the dormant Cloud queue', () async {
    await oldStore.outbox.enqueue(envelopeOf(entityId: 'theme'), nowUtc: at(1));
    final wrapper = DriftBackendMigrationBackfill(
      delegate: _EmptyBackfill(),
      source: oldStore.outbox,
      destination: newStore.outbox,
    );
    await wrapper.enqueueChangedSince(nowUtc: at(2), since: at(0));
    expect(await newStore.outbox.pendingCount(), 0);
  });
}

final class _EmptyBackfill implements SyncBackfill {
  @override
  Future<SyncBackfillReport> enqueueEverything({
    required DateTime nowUtc,
  }) async => SyncBackfillReport(enqueuedByType: const {});

  @override
  Future<SyncBackfillReport> enqueueChangedSince({
    required DateTime nowUtc,
    required DateTime since,
  }) => enqueueEverything(nowUtc: nowUtc);
}

final class _Backups implements LocalBackupGateway {
  int count = 0;
  @override
  Future<LocalBackupDescriptor> createBackup() async {
    count++;
    return LocalBackupDescriptor(
      id: 'backup-$count',
      schemaVersion: 11,
      createdAtUtc: at(2),
    );
  }

  @override
  Future<Map<String, Object?>> exportLocalData() async => const {};
  @override
  Future<void> restoreBackup(String backupId) async {}
}

final class _Inventory implements SyncInventory {
  @override
  Future<Map<String, DateTime?>> localEntities() async => const {};
  @override
  Future<Map<String, DateTime?>> remoteEntities(String userId) async =>
      const {};
}

final class _CountingGateway implements SyncGateway {
  int calls = 0;
  @override
  Future<SyncPushResult> push(List<SyncEnvelope> envelopes) async {
    calls++;
    return SyncPushResult(acceptedEnvelopeIds: const []);
  }

  @override
  Future<SyncPullPage> pull({
    required SyncCursor after,
    int limit = 100,
  }) async {
    calls++;
    return SyncPullPage(envelopes: const [], cursor: after, hasMore: false);
  }
}
