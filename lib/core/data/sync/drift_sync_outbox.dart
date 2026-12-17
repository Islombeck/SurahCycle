import 'dart:convert';

import 'package:drift/drift.dart';

import '../../sync/sync.dart';
import '../database/app_database.dart';

const String _pending = 'pending';
const String _quarantined = 'quarantined';

/// The durable [SyncOutbox]: the queue survives process death.
///
/// This is the implementation real sync runs on, and it has to pass the same
/// `runSyncOutboxContract` suite as the in-memory reference — the guarantees
/// are defined once, in one place, rather than re-argued per backing store.
///
/// Every row is scoped to a [SyncOwnerKey]. Two owners on one device share a
/// database and share nothing else: signing out of one account and into another
/// can never drain the first account's queue under the second's identity.
final class DriftSyncOutbox implements SyncOutbox {
  DriftSyncOutbox(this._database, {this.owner = SyncOwnerKey.local});

  final AppDatabase _database;
  final SyncOwnerKey owner;

  /// Copies pending work to the same retained account on a new backend.
  ///
  /// Called only by the migration backfill, after its backup/merge decision.
  /// Hard-deleted learning plans exist only as queued tombstones, so scanning
  /// domain rows alone would lose their deletions. IDs and idempotency keys
  /// survive the copy. The source remains available for recovery/rollback.
  Future<Map<SyncEntityType, int>> copyPendingTo(
    DriftSyncOutbox destination, {
    required DateTime nowUtc,
  }) {
    if (!identical(_database, destination._database) ||
        owner.userId == null ||
        !destination.owner.belongsToUser(owner.userId!)) {
      throw StateError('Migration must retain the database and account owner.');
    }
    if (owner == destination.owner) {
      throw StateError('Migration requires a different backend scope.');
    }
    return _database.transaction(() async {
      final rows =
          await (_database.select(_database.syncOutboxEntries)
                ..where((row) => row.ownerKey.equals(owner.value))
                ..orderBy(<OrderClauseGenerator<$SyncOutboxEntriesTable>>[
                  (row) => OrderingTerm.asc(row.enqueuedAtUs),
                  (row) =>
                      OrderingTerm.asc(const CustomExpression<int>('rowid')),
                ]))
              .get();
      if (rows.any((row) => row.status != _pending)) {
        // A permanently refused event needs inspection. Quietly ignoring it
        // would make migration appear complete while leaving work behind.
        throw const SyncActivationException(
          'migration-source-has-quarantined-changes',
        );
      }
      final counts = <SyncEntityType, int>{};
      for (final row in rows) {
        final envelope = SyncEnvelope.fromJson(
          jsonDecode(row.envelopeJson) as Map<String, Object?>,
        );
        if (envelope.userId != null && envelope.userId != owner.userId) {
          throw StateError('Migration envelope belongs to another account.');
        }
        final current = await destination._pendingForEntity(envelope.entityKey);
        if (current != null &&
            current.envelopeUpdatedAtUs >
                envelope.updatedAtUtc.microsecondsSinceEpoch) {
          // This is historical replay, not a new user deletion. The live
          // enqueue policy deliberately favours a newly issued tombstone, but
          // an old Cloud delete must not erase a newer destination restore.
          // The surrounding transaction makes this check and enqueue atomic.
          continue;
        }
        await destination.enqueue(envelope, nowUtc: nowUtc);
        counts.update(
          envelope.entityType,
          (count) => count + 1,
          ifAbsent: () => 1,
        );
      }
      return counts;
    });
  }

  @override
  Future<void> enqueue(SyncEnvelope envelope, {required DateTime nowUtc}) {
    if (!nowUtc.isUtc) {
      throw ArgumentError.value(nowUtc, 'nowUtc', 'Must be UTC.');
    }
    return _database.transaction(() async {
      final sameId = await _byEnvelopeId(envelope.id);
      // Reusing one envelope id for a different entity, or for something
      // already quarantined, is a programming error. Refuse it loudly instead
      // of overwriting a queued change that belongs to a different record.
      if (sameId != null &&
          (sameId.status == _quarantined ||
              sameId.entityKey != envelope.entityKey)) {
        throw StateError(
          'Envelope id "${envelope.id}" is already present in the outbox.',
        );
      }

      final pending = await _pendingForEntity(envelope.entityKey);
      if (pending != null) {
        if (!_supersedes(pending, envelope)) return;
        await (_database.delete(_database.syncOutboxEntries)..where(
              (row) =>
                  row.ownerKey.equals(owner.value) &
                  row.envelopeId.equals(pending.envelopeId),
            ))
            .go();
      }

      await _database
          .into(_database.syncOutboxEntries)
          .insert(
            SyncOutboxEntriesCompanion.insert(
              ownerKey: owner.value,
              envelopeId: envelope.id,
              entityKey: envelope.entityKey,
              status: _pending,
              isTombstone: Value<bool>(envelope.isTombstone),
              enqueuedAtUs: nowUtc.microsecondsSinceEpoch,
              envelopeUpdatedAtUs: envelope.updatedAtUtc.microsecondsSinceEpoch,
              envelopeJson: jsonEncode(envelope.toJson()),
            ),
          );
    });
  }

  /// Whether [incoming] replaces the [pending] entry for the same entity.
  ///
  /// A deletion always supersedes a queued edit, whatever the clock says: once
  /// the user has withdrawn a record there is nothing left for an earlier edit
  /// to describe, and two devices with skewed clocks must not be able to keep
  /// it alive.
  ///
  /// Everything else is decided by time, **including an upsert that follows a
  /// tombstone**. This rule used to read "a pending delete is only superseded
  /// by a later delete", on the reasoning that letting an edit through would
  /// resurrect the record on every other device. That was right while a
  /// deletion was final — and it stopped being right the day History gained an
  /// undo, because a restore *is* an upsert whose whole purpose is to resurrect
  /// the record everywhere. Under the old rule a delete-then-restore between
  /// two drains reached the account as the deletion alone, leaving this device
  /// showing a recitation the account believed gone, permanently. The timestamp
  /// is what still keeps a genuinely *stale* edit from resurrecting anything.
  static bool _supersedes(SyncOutboxEntryRow pending, SyncEnvelope incoming) {
    if (incoming.isTombstone && !pending.isTombstone) return true;
    final pendingUpdatedAt = DateTime.fromMicrosecondsSinceEpoch(
      pending.envelopeUpdatedAtUs,
      isUtc: true,
    );
    return !incoming.updatedAtUtc.isBefore(pendingUpdatedAt);
  }

  @override
  Future<List<SyncOutboxEntry>> peek({int limit = 50}) =>
      _read(status: _pending, limit: limit);

  @override
  Future<List<SyncOutboxEntry>> quarantined({int limit = 50}) =>
      _read(status: _quarantined, limit: limit);

  Future<List<SyncOutboxEntry>> _read({
    required String status,
    required int limit,
  }) async {
    if (limit <= 0) {
      throw ArgumentError.value(limit, 'limit', 'Must be positive.');
    }
    final query = _database.select(_database.syncOutboxEntries)
      ..where(
        (row) => row.ownerKey.equals(owner.value) & row.status.equals(status),
      )
      // Time first, then the order they were actually added.
      //
      // The second key used to be the envelope id, which is stable across
      // reads and says nothing about sequence: ids are random. That was
      // invisible while entries arrived one at a time, and wrong the moment a
      // backfill enqueued a whole history in one instant — nine hundred
      // entries sharing a microsecond drained in id order, so a rotation
      // adjustment could reach the account, and then another device, ahead of
      // the recitations it adjusts. The applier there rebuilds the projection
      // from the journal and refuses a score the missing recitations would
      // have made positive.
      //
      // `rowid` is SQLite's own insertion counter, always present on these
      // tables, and it costs no column and no migration. A coalesced entry is
      // deleted and re-inserted, so it correctly moves to the back.
      ..orderBy(<OrderClauseGenerator<$SyncOutboxEntriesTable>>[
        (row) => OrderingTerm.asc(row.enqueuedAtUs),
        (row) => OrderingTerm.asc(const CustomExpression<int>('rowid')),
      ])
      ..limit(limit);
    final rows = await query.get();
    return List<SyncOutboxEntry>.unmodifiable(rows.map(_toEntry));
  }

  @override
  Future<void> acknowledge(Iterable<String> envelopeIds) async {
    final ids = envelopeIds.toList();
    if (ids.isEmpty) return;
    await (_database.delete(_database.syncOutboxEntries)..where(
          (row) =>
              row.ownerKey.equals(owner.value) &
              row.status.equals(_pending) &
              row.envelopeId.isIn(ids),
        ))
        .go();
  }

  @override
  Future<void> recordFailure(Iterable<String> envelopeIds, String reason) =>
      // A failed push keeps the entry queued. Dropping it would lose a change
      // the user already watched succeed locally.
      _markAttempt(envelopeIds, reason: reason, newStatus: _pending);

  @override
  Future<void> quarantine(Iterable<String> envelopeIds, String reason) {
    if (reason.isEmpty) {
      throw ArgumentError.value(reason, 'reason', 'Must not be empty.');
    }
    return _markAttempt(envelopeIds, reason: reason, newStatus: _quarantined);
  }

  Future<void> _markAttempt(
    Iterable<String> envelopeIds, {
    required String reason,
    required String newStatus,
  }) async {
    final ids = envelopeIds.toList();
    if (ids.isEmpty) return;
    // `attempt_count = attempt_count + 1` has no companion form, and reading
    // then writing each row would race with a concurrent drain.
    final placeholders = List<String>.filled(ids.length, '?').join(', ');
    await _database.customUpdate(
      'UPDATE sync_outbox_entries '
      'SET status = ?, attempt_count = attempt_count + 1, '
      'last_failure_reason = ? '
      "WHERE owner_key = ? AND status = 'pending' "
      'AND envelope_id IN ($placeholders)',
      variables: <Variable<Object>>[
        Variable<String>(newStatus),
        Variable<String>(reason),
        Variable<String>(owner.value),
        for (final id in ids) Variable<String>(id),
      ],
      updates: <TableInfo<Table, Object>>{_database.syncOutboxEntries},
    );
  }

  @override
  Future<int> pendingCount() async {
    final count = _database.syncOutboxEntries.envelopeId.count();
    final query = _database.selectOnly(_database.syncOutboxEntries)
      ..addColumns(<Expression<Object>>[count])
      ..where(
        _database.syncOutboxEntries.ownerKey.equals(owner.value) &
            _database.syncOutboxEntries.status.equals(_pending),
      );
    return (await query.getSingle()).read(count) ?? 0;
  }

  @override
  @override
  Future<int> requeueQuarantined() => _database.transaction(() async {
    // The partial unique index allows one *pending* entry per entity, so
    // flipping a status is not enough: two entries for one entity would
    // collide, and the collision would be the recovery failing rather than a
    // refusal anyone could read.
    //
    // Two kinds are dropped rather than queued, and both are older copies of
    // something the queue already has a better answer for — transport state,
    // never the owner's records, which are untouched in their own tables:
    //
    // 1. a quarantined entry whose entity already has a pending one: that
    //    entry carries the newer state and this one would be overwritten by it
    //    the moment both arrived;
    // 2. all but the newest quarantined entry for one entity.
    await _database.customUpdate(
      'DELETE FROM sync_outbox_entries '
      "WHERE owner_key = ? AND status = 'quarantined' AND entity_key IN ("
      '  SELECT entity_key FROM sync_outbox_entries '
      "  WHERE owner_key = ? AND status = 'pending')",
      variables: <Variable<Object>>[
        Variable<String>(owner.value),
        Variable<String>(owner.value),
      ],
      updates: <ResultSetImplementation<Table, Object?>>{
        _database.syncOutboxEntries,
      },
    );
    // "Delete me if a better one exists", not "keep the group's maximum".
    //
    // `GROUP BY entity_key HAVING max(updated_at)` loses undated entries.
    // A bare `rowid` beside a GROUP BY is an arbitrary row of the group, and
    // `HAVING max(x)` filters on whether that maximum is truthy. Every entry
    // carrying `kUndatedByThisDevice` has the epoch value zero and would be
    // dropped, including rotation schemes and routine templates left undated
    // by schema v10. Compare candidate rows explicitly to preserve them.
    await _database.customUpdate(
      'DELETE FROM sync_outbox_entries '
      "WHERE owner_key = ? AND status = 'quarantined' AND EXISTS ("
      '  SELECT 1 FROM sync_outbox_entries AS better '
      '  WHERE better.owner_key = sync_outbox_entries.owner_key '
      "    AND better.status = 'quarantined' "
      '    AND better.entity_key = sync_outbox_entries.entity_key '
      '    AND (better.envelope_updated_at_us > '
      '           sync_outbox_entries.envelope_updated_at_us '
      '      OR (better.envelope_updated_at_us = '
      '            sync_outbox_entries.envelope_updated_at_us '
      '        AND better.rowid > sync_outbox_entries.rowid)))',
      variables: <Variable<Object>>[Variable<String>(owner.value)],
      updates: <ResultSetImplementation<Table, Object?>>{
        _database.syncOutboxEntries,
      },
    );
    return _database.customUpdate(
      'UPDATE sync_outbox_entries '
      "SET status = 'pending', attempt_count = 0, last_failure_reason = NULL "
      "WHERE owner_key = ? AND status = 'quarantined'",
      variables: <Variable<Object>>[Variable<String>(owner.value)],
      updates: <ResultSetImplementation<Table, Object?>>{
        _database.syncOutboxEntries,
      },
    );
  });

  @override
  Future<void> clear() async {
    await (_database.delete(
      _database.syncOutboxEntries,
    )..where((row) => row.ownerKey.equals(owner.value))).go();
  }

  Future<SyncOutboxEntryRow?> _byEnvelopeId(String envelopeId) =>
      (_database.select(_database.syncOutboxEntries)..where(
            (row) =>
                row.ownerKey.equals(owner.value) &
                row.envelopeId.equals(envelopeId),
          ))
          .getSingleOrNull();

  Future<SyncOutboxEntryRow?> _pendingForEntity(String entityKey) =>
      (_database.select(_database.syncOutboxEntries)..where(
            (row) =>
                row.ownerKey.equals(owner.value) &
                row.entityKey.equals(entityKey) &
                row.status.equals(_pending),
          ))
          .getSingleOrNull();

  static SyncOutboxEntry _toEntry(SyncOutboxEntryRow row) => SyncOutboxEntry(
    envelope: SyncEnvelope.fromJson(
      jsonDecode(row.envelopeJson) as Map<String, Object?>,
    ),
    enqueuedAtUtc: DateTime.fromMicrosecondsSinceEpoch(
      row.enqueuedAtUs,
      isUtc: true,
    ),
    attemptCount: row.attemptCount,
    lastFailureReason: row.lastFailureReason,
  );
}
