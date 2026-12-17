import 'appwrite_account_gateway.dart';
import 'appwrite_session_guard.dart';
import 'appwrite_sync_gateway.dart';
import 'sync_ports.dart';

/// Every table request verifies the session under the same guard as OAuth.
///
/// [readUserId] must read Account from the same SDK Client/cookie jar used by
/// [delegate], never a cached provider value. The guard spans one REST request
/// so signing out waits for that request, not an entire history backfill.
final class GuardedAppwriteSyncApi implements AppwriteSyncApi {
  const GuardedAppwriteSyncApi({
    required this.delegate,
    required this.sessionGuard,
    required this.userId,
    required this.readUserId,
  });

  final AppwriteSyncApi delegate;
  final AppwriteSessionGuard sessionGuard;
  final String userId;
  final Future<String?> Function() readUserId;

  @override
  Future<AppwriteSyncWriteOutcome> upsertRow({
    required String rowId,
    required Map<String, Object?> data,
    required List<String> permissions,
  }) => _request(
    () =>
        delegate.upsertRow(rowId: rowId, data: data, permissions: permissions),
  );

  @override
  Future<AppwriteSyncPage> listRowsAfter({
    required String cursor,
    required int limit,
  }) => _request(() => delegate.listRowsAfter(cursor: cursor, limit: limit));

  Future<T> _request<T>(Future<T> Function() action) =>
      sessionGuard.withVerifiedAccount(
        expectedUserId: userId,
        readUserId: _readCurrentUserId,
        action: action,
      );

  Future<String?> _readCurrentUserId() async {
    try {
      return await readUserId();
    } on SyncAccountException catch (error) {
      throw SyncTransportException(switch (error.reason) {
        'account-project-paused' => 'sync-project-paused',
        'unexpected-account-id' ||
        'account-session-rejected' => 'sync-account-mismatch',
        _ => 'sync-account-unreachable',
      });
    } on SyncTransportException {
      rethrow;
    } on Object {
      throw const SyncTransportException('sync-account-unreachable');
    }
  }
}
