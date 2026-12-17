import '../../sync/sync.dart';
import 'drift_sync_outbox.dart';

/// Adds unsent Cloud events to an explicitly configured migration merge.
///
/// Normal background scans never copy the old queue. The first-sync gate calls
/// enqueueEverything only after taking a backup and receiving the merge choice.
/// Quarantined source events block activation for review rather than vanish.
final class DriftBackendMigrationBackfill implements SyncBackfill {
  const DriftBackendMigrationBackfill({
    required this.delegate,
    required this.source,
    required this.destination,
  });

  final SyncBackfill delegate;
  final DriftSyncOutbox source;
  final DriftSyncOutbox destination;

  @override
  Future<SyncBackfillReport> enqueueEverything({
    required DateTime nowUtc,
  }) async {
    final copied = await source.copyPendingTo(destination, nowUtc: nowUtc);
    final report = await delegate.enqueueEverything(nowUtc: nowUtc);
    final counts = <SyncEntityType, int>{...report.enqueuedByType};
    for (final entry in copied.entries) {
      counts.update(
        entry.key,
        (count) => count + entry.value,
        ifAbsent: () => entry.value,
      );
    }
    return SyncBackfillReport(
      enqueuedByType: counts,
      skippedByType: report.skippedByType,
      skippedFields: report.skippedFields,
    );
  }

  @override
  Future<SyncBackfillReport> enqueueChangedSince({
    required DateTime nowUtc,
    required DateTime since,
  }) => delegate.enqueueChangedSince(nowUtc: nowUtc, since: since);
}
