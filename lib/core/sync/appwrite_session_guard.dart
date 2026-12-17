import 'dart:async';

import 'sync_ports.dart';

/// A second identity change cannot begin while the first owns the session.
final class AppwriteSessionBusyException implements Exception {
  const AppwriteSessionBusyException();

  @override
  String toString() =>
      'AppwriteSessionBusyException(account-change-in-progress)';
}

/// Coordinates the one session shared by Account and TablesDB clients.
///
/// Each REST request holds a read lease from its fresh identity check through
/// completion. A sign-in, link or sign-out marks a change synchronously, stops
/// new requests, and waits only for requests already running. No UI cache is
/// evidence of which cookie a transport request will actually use.
final class AppwriteSessionGuard {
  bool _changingIdentity = false;
  int _activeRequests = 0;
  Completer<void>? _requestsDrained;

  Future<T> changeIdentity<T>(Future<T> Function() action) async {
    if (_changingIdentity) {
      throw const AppwriteSessionBusyException();
    }
    _changingIdentity = true;
    try {
      if (_activeRequests > 0) {
        final drained = _requestsDrained ??= Completer<void>();
        await drained.future;
      }
      return await action();
    } finally {
      _changingIdentity = false;
    }
  }

  Future<T> withVerifiedAccount<T>({
    required String expectedUserId,
    required Future<String?> Function() readUserId,
    required Future<T> Function() action,
  }) async {
    if (expectedUserId.isEmpty) {
      throw ArgumentError('A sync request needs an account id.');
    }
    if (_changingIdentity) {
      throw const SyncTransportException('sync-account-changing');
    }
    _activeRequests++;
    try {
      final current = await readUserId();
      if (current == null) {
        throw const SyncTransportException('sync-unauthorized');
      }
      if (current != expectedUserId) {
        throw const SyncTransportException('sync-account-mismatch');
      }
      return await action();
    } finally {
      _activeRequests--;
      if (_activeRequests == 0) {
        final drained = _requestsDrained;
        _requestsDrained = null;
        drained?.complete();
      }
    }
  }
}
