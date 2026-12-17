import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:drift/native.dart';
import 'package:murajaah/core/data/data.dart';
import 'package:murajaah/core/sync/sync.dart';
import 'package:murajaah/features/quran/data/providers/tanzil_metadata_provider.dart';

/// Only fixed categories cross this boundary. Never stringify a private row,
/// a decoder exception, a SQL error, a user id or the supplied file path.
final class MigrationReplayFailure implements Exception {
  const MigrationReplayFailure(this.code);

  final String code;

  @override
  String toString() => 'MigrationReplayFailure($code)';
}

final class MigrationReplayReport {
  const MigrationReplayReport({
    required this.ownerCount,
    required this.rowCount,
    required this.tombstoneCount,
    required this.replayPasses,
    required this.tieGroupCount,
    required this.orderingsChecked,
    required this.materializedEntities,
    required this.withdrawalMarks,
  });

  final int ownerCount;
  final int rowCount;
  final int tombstoneCount;
  final int replayPasses;
  final int tieGroupCount;
  final int orderingsChecked;
  final int materializedEntities;
  final int withdrawalMarks;

  Map<String, Object> toSafeJson() => {
    'clientReplay': 'passed',
    'owners': ownerCount,
    'journalRows': rowCount,
    'tombstones': tombstoneCount,
    'replayPasses': replayPasses,
    'equalServerTimestampGroups': tieGroupCount,
    'serverTimestampOrderingsChecked': orderingsChecked,
    'tieOrderCheck': 'all-permutations-within-bounded-gate',
    'materializedEntities': materializedEntities,
    'withdrawalMarks': withdrawalMarks,
    'networkUsed': false,
    'database': 'memory-only',
    'productionReadiness': 'other-gates-still-required',
  };
}

/// Uses the existing Python validator for provenance, completeness and private
/// file permissions. Its only successful output is a hash of the exact bytes
/// validated. Dart checks that hash before using the file, so a changed input
/// cannot acquire another snapshot's validation result.
Future<Map<String, Object?>> readVerifiedMigrationSnapshot(String path) async {
  const validator = '''
import hashlib, sys
from tool.hostinger_migration import MAX_SNAPSHOT, private_read, parse_json, validate_snapshot
try:
    raw = private_read(sys.argv[1], MAX_SNAPSHOT)
    validate_snapshot(parse_json(raw))
    print(hashlib.sha256(raw).hexdigest())
except Exception:
    raise SystemExit(2)
''';
  try {
    final result = await Process.run(
      'python3',
      ['-c', validator, path],
      environment: {'PYTHONDONTWRITEBYTECODE': '1'},
    ).timeout(const Duration(minutes: 1));
    final validatedHash = (result.stdout as String).trim();
    if (result.exitCode != 0 ||
        !RegExp(r'^[a-f0-9]{64}$').hasMatch(validatedHash)) {
      throw const MigrationReplayFailure('snapshot-validation-failed');
    }
    final file = File(path);
    if (await file.length() > 512 * 1024 * 1024) {
      throw const MigrationReplayFailure('snapshot-too-large');
    }
    final bytes = await file.readAsBytes();
    if (sha256.convert(bytes).toString() != validatedHash) {
      throw const MigrationReplayFailure('snapshot-changed-after-validation');
    }
    final parsed = jsonDecode(utf8.decode(bytes));
    if (parsed is! Map<String, Object?>) {
      throw const MigrationReplayFailure('snapshot-structure-invalid');
    }
    return parsed;
  } on MigrationReplayFailure {
    rethrow;
  } on Object {
    throw const MigrationReplayFailure(
      'snapshot-read-or-validator-unavailable',
    );
  }
}

/// Replays flat REST rows through the real client decoder, cycle runner, Drift
/// store, dependency router and domain appliers. Each owner gets a fresh,
/// explicitly in-memory database and the app's bundled catalogue.
///
/// Snapshot capture order is by row id, not journal order. The actual API asks
/// for $createdAt ascending without defining a secondary key. We check every
/// combination of tie-group permutations, within a strict resource bound, and
/// require their semantic states to agree. If the complete set exceeds that
/// bound, the result is unverified and refused rather than inferred from two
/// opposite orders. No guessed tie order is asserted to be the server's order.
Future<MigrationReplayReport> replayMigrationJournal({
  required List<String> userIds,
  required List<Map<String, Object?>> rows,
  required DateTime snapshotAtUtc,
  int pageSize = 100,
}) async {
  try {
    if (userIds.isEmpty || rows.isEmpty || pageSize < 1 || pageSize > 100) {
      throw const MigrationReplayFailure('empty-or-invalid-journal');
    }
    final byOwner = {
      for (final user in userIds) user: <Map<String, Object?>>[],
    };
    for (final row in rows) {
      final ownerRows = byOwner[row['userId']];
      if (ownerRows == null) {
        throw const MigrationReplayFailure('journal-owner-not-in-snapshot');
      }
      ownerRows.add(row);
    }

    var passes = 0;
    var ties = 0;
    var orderingsChecked = 0;
    var entities = 0;
    var withdrawals = 0;
    for (final owner in byOwner.entries) {
      final ordered = _allBoundedJournalOrders(owner.value);
      ties += ordered.tieGroups;
      orderingsChecked += ordered.orders.length;
      final normal = await _replayOwner(
        owner.key,
        ordered.orders.first,
        snapshotAtUtc,
        pageSize: pageSize,
        repeat: true,
      );
      passes += 2;
      entities += normal.entities;
      withdrawals += normal.withdrawals;
      for (final alternative in ordered.orders.skip(1)) {
        final replay = await _replayOwner(
          owner.key,
          alternative,
          snapshotAtUtc,
          pageSize: pageSize,
          repeat: false,
        );
        passes++;
        if (normal.digest != replay.digest) {
          throw const MigrationReplayFailure(
            'equal-timestamp-order-changes-state',
          );
        }
      }
    }
    return MigrationReplayReport(
      ownerCount: byOwner.length,
      rowCount: rows.length,
      tombstoneCount: rows.where((row) => row['operation'] == 'delete').length,
      replayPasses: passes,
      tieGroupCount: ties,
      orderingsChecked: orderingsChecked,
      materializedEntities: entities,
      withdrawalMarks: withdrawals,
    );
  } on MigrationReplayFailure {
    rethrow;
  } on Object {
    throw const MigrationReplayFailure('client-replay-rejected-private-input');
  }
}

typedef _JournalOrder = List<Map<String, Object?>>;

// A real snapshot can contain more than ten thousand rows. Do not replay it
// factorially or silently sample an incomplete set of possible server orders.
const _maxJournalOrderings = 6;

({List<_JournalOrder> orders, int tieGroups}) _allBoundedJournalOrders(
  _JournalOrder rows,
) {
  final ordered = _ordered(rows);
  final groups = <_JournalOrder>[];
  DateTime? previous;
  for (final row in ordered) {
    final at = DateTime.parse(row[r'$createdAt']! as String).toUtc();
    if (at != previous) groups.add(<Map<String, Object?>>[]);
    groups.last.add(row);
    previous = at;
  }

  var combinations = 1;
  for (final group in groups) {
    // Multiplication stops as soon as the bound is crossed, before either
    // integer growth or materialisation of a large permutation set.
    for (var factor = 2; factor <= group.length; factor++) {
      combinations *= factor;
      if (combinations > _maxJournalOrderings) {
        throw const MigrationReplayFailure('equal-timestamp-order-unverified');
      }
    }
  }

  var orders = <_JournalOrder>[<Map<String, Object?>>[]];
  for (final group in groups) {
    if (group.length == 1) {
      for (final order in orders) {
        order.add(group.single);
      }
    } else {
      // Cartesian product matters: reversing every group at once can miss a
      // state reached by reversing one group but keeping another unchanged.
      orders = [
        for (final prefix in orders)
          for (final permutation in _permutations(group))
            <Map<String, Object?>>[...prefix, ...permutation],
      ];
    }
  }
  return (
    orders: orders,
    tieGroups: groups.where((group) => group.length > 1).length,
  );
}

Iterable<_JournalOrder> _permutations(_JournalOrder items) sync* {
  if (items.length <= 1) {
    yield List<Map<String, Object?>>.of(items);
    return;
  }
  for (var index = 0; index < items.length; index++) {
    final remaining = List<Map<String, Object?>>.of(items)..removeAt(index);
    for (final tail in _permutations(remaining)) {
      yield <Map<String, Object?>>[items[index], ...tail];
    }
  }
}

_JournalOrder _ordered(_JournalOrder rows) =>
    List<Map<String, Object?>>.of(rows)..sort((left, right) {
      final byCreated = DateTime.parse(
        left[r'$createdAt']! as String,
      ).compareTo(DateTime.parse(right[r'$createdAt']! as String));
      if (byCreated != 0) return byCreated;
      return (left[r'$id']! as String).compareTo(right[r'$id']! as String);
    });

typedef _StateFingerprint = ({String digest, int entities, int withdrawals});

Future<_StateFingerprint> _replayOwner(
  String userId,
  List<Map<String, Object?>> rows,
  DateTime nowUtc, {
  required int pageSize,
  required bool repeat,
}) async {
  final database = AppDatabase(NativeDatabase.memory());
  try {
    final catalog = await TanzilMetadataProvider().loadSurahs();
    await SurahRepository(database).upsertCatalog(
      catalog,
      sourceId: TanzilMetadataProvider.sourceId,
      sourceVersion: TanzilMetadataProvider.version,
    );
    final store = DriftSyncStore(database, owner: SyncOwnerKey.user(userId));
    // This is a fresh empty memory database, never a user's installation.
    await store.recordActivationChoice(
      choice: SyncActivationChoice.merge,
      backupId: 'in-memory-replay-only',
      decidedAtUtc: nowUtc,
    );
    final api = _SnapshotRows(rows, pageSize);
    final runner = SyncCycleRunner(
      database: database,
      store: store,
      gateway: AppwriteSyncGateway(api: api, userId: userId),
      nowUtc: () => nowUtc,
      // No scan/backfill on the runner: this acceptance check only receives.
    );
    await _consumeAll(runner, store, api);
    final fingerprint = await _fingerprint(database, nowUtc);
    if (repeat) {
      await store.applyPulledPage(
        SyncPullPage(
          envelopes: [],
          cursor: SyncCursor.beginning,
          hasMore: true,
        ),
        apply: (_) async {},
        nowUtc: nowUtc,
      );
      api.delivered = 0;
      api.deliveredTombstones = 0;
      await _consumeAll(runner, store, api);
      if ((await _fingerprint(database, nowUtc)).digest != fingerprint.digest) {
        throw const MigrationReplayFailure('journal-replay-not-idempotent');
      }
    }
    return fingerprint;
  } finally {
    await database.close();
  }
}

Future<void> _consumeAll(
  SyncCycleRunner runner,
  DriftSyncStore store,
  _SnapshotRows api,
) async {
  var previousPosition = -1;
  var previousPending = 0;
  // The runner deliberately bounds a cycle. Continue only while its committed
  // cursor or pending inbox makes progress; do not confuse 10,000 rows in one
  // cycle with the entire historical journal of more than 10,000 rows.
  for (var cycles = 0; cycles <= api.rows.length + 1; cycles++) {
    final outcome = await runner.runOnce();
    final cursor = (await store.pullCursor()).value;
    final position = api.positionOf(cursor);
    final pending = await store.unresolvedInboxCount();
    if (position == api.rows.length - 1 && pending == 0) {
      if (outcome.failureReason != null ||
          api.delivered != api.rows.length ||
          api.deliveredTombstones != api.tombstones ||
          await store.outbox.pendingCount() != 0 ||
          (await store.transportSnapshot()).quarantinedCount != 0) {
        throw const MigrationReplayFailure('client-replay-incomplete');
      }
      return;
    }
    if (position <= previousPosition && pending >= previousPending) {
      throw const MigrationReplayFailure('client-replay-stalled-or-unresolved');
    }
    previousPosition = position;
    previousPending = pending;
  }
  throw const MigrationReplayFailure('client-replay-progress-limit');
}

/// Fingerprints exported domain state and its derived rotation projection.
/// Local journal sequence allocation and arrival timestamps are deliberately
/// excluded; retained withdrawal marks and aliases remain part of the check.
Future<_StateFingerprint> _fingerprint(
  AppDatabase database,
  DateTime nowUtc,
) async {
  final outbox = InMemorySyncOutbox();
  var ids = 0;
  final backfill = await DriftSyncBackfill(
    database: database,
    outbox: outbox,
    deviceId: () async => 'in-memory-acceptance',
    newId: () => 'acceptance-${++ids}',
  ).enqueueEverything(nowUtc: nowUtc);
  if (backfill.skippedCount != 0) {
    throw const MigrationReplayFailure('replayed-state-cannot-be-exported');
  }
  final entries = await outbox.peek(limit: backfill.enqueuedCount + 1);
  final domain = [
    for (final entry in entries)
      _canonical({
        'entityType': entry.envelope.entityType.name,
        'entityId': entry.envelope.entityId,
        'operation': entry.envelope.operation.name,
        'createdAtUtc': entry.envelope.createdAtUtc.toIso8601String(),
        'updatedAtUtc': entry.envelope.updatedAtUtc.toIso8601String(),
        'payload': entry.envelope.payload,
      }),
  ]..sort();
  Future<List<Map<String, Object?>>> query(String sql) async => [
    for (final row in await database.customSelect(sql).get())
      Map<String, Object?>.from(row.data),
  ];
  final marks = await query(
    "SELECT entity_key, envelope_updated_at_us FROM sync_inbox_entries "
    "WHERE status = 'withdrawn' ORDER BY entity_key, envelope_updated_at_us",
  );
  final state = {
    'domain': domain,
    'rotation': await query(
      'SELECT rotation_target, projection_version FROM rotation_states',
    ),
    'standing': await query(
      'SELECT surah_id, cached_rotation_score, cached_total_recitations, '
      'cached_last_used_at_utc FROM mastered_surahs ORDER BY surah_id',
    ),
    'withdrawals': marks,
    'aliases': await query(
      'SELECT alias_id, canonical_id, kind FROM sync_entity_aliases ORDER BY alias_id',
    ),
  };
  return (
    digest: sha256.convert(utf8.encode(_canonical(state))).toString(),
    entities: entries.length,
    withdrawals: marks.length,
  );
}

String _canonical(Object? value) {
  Object? ordered(Object? item) {
    if (item is Map<String, Object?>) {
      final keys = item.keys.toList()..sort();
      return {for (final key in keys) key: ordered(item[key])};
    }
    if (item is List<Object?>) return item.map(ordered).toList();
    return item;
  }

  return jsonEncode(ordered(value));
}

final class _SnapshotRows implements AppwriteSyncApi {
  _SnapshotRows(this.rows, this.pageSize)
    : _positions = {
        for (var i = 0; i < rows.length; i++) rows[i][r'$id']! as String: i,
      },
      tombstones = rows.where((row) => row['operation'] == 'delete').length;

  final List<Map<String, Object?>> rows;
  final int pageSize;
  final Map<String, int> _positions;
  final int tombstones;
  int delivered = 0;
  int deliveredTombstones = 0;

  int positionOf(String cursor) {
    if (cursor.isEmpty) return -1;
    return _positions[cursor] ??
        (throw const MigrationReplayFailure('unknown-journal-cursor'));
  }

  @override
  Future<AppwriteSyncWriteOutcome> upsertRow({
    required String rowId,
    required Map<String, Object?> data,
    required List<String> permissions,
  }) async => throw const MigrationReplayFailure('unexpected-outgoing-sync');

  @override
  Future<AppwriteSyncPage> listRowsAfter({
    required String cursor,
    required int limit,
  }) async {
    final start = positionOf(cursor) + 1;
    final amount = limit < pageSize ? limit : pageSize;
    final end = start + amount < rows.length ? start + amount : rows.length;
    final page = rows.sublist(start, end);
    delivered += page.length;
    deliveredTombstones += page
        .where((row) => row['operation'] == 'delete')
        .length;
    return AppwriteSyncPage(
      rows: page,
      lastRowId: page.isEmpty ? null : page.last[r'$id']! as String,
      hasMore: end < rows.length,
    );
  }
}
