import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:murajaah/core/sync/appwrite_session_guard.dart';
import 'package:murajaah/core/sync/guarded_appwrite_sync_api.dart';
import 'package:murajaah/core/sync/sync.dart';

final class _AccountApi implements AppwriteAccountApi {
  String? userId = 'retained-user';
  int signOutCalls = 0;
  int oauthCalls = 0;
  int passwordCalls = 0;
  Completer<void>? oauthStarted;
  Completer<void>? finishOAuth;

  @override
  Future<String?> currentUserId() async => userId;

  @override
  Future<List<String>> identityProviders() async => ['google'];

  @override
  Future<void> createOAuth2Session(String providerName) async {
    oauthCalls++;
    oauthStarted?.complete();
    await finishOAuth?.future;
    userId = 'retained-user';
  }

  @override
  Future<void> createEmailPasswordSession({
    required String email,
    required String password,
  }) async {
    passwordCalls++;
    userId = 'retained-user';
  }

  @override
  Future<void> deleteCurrentSession() async {
    signOutCalls++;
    userId = null;
  }
}

final class _SyncApi implements AppwriteSyncApi {
  int writes = 0;
  int reads = 0;
  Completer<void>? writeStarted;
  Completer<void>? finishWrite;

  @override
  Future<AppwriteSyncWriteOutcome> upsertRow({
    required String rowId,
    required Map<String, Object?> data,
    required List<String> permissions,
  }) async {
    writes++;
    writeStarted?.complete();
    await finishWrite?.future;
    return AppwriteSyncWriteOutcome.written;
  }

  @override
  Future<AppwriteSyncPage> listRowsAfter({
    required String cursor,
    required int limit,
  }) async {
    reads++;
    return AppwriteSyncPage(rows: [], lastRowId: null, hasMore: false);
  }
}

Matcher _transportReason(String reason) => throwsA(
  isA<SyncTransportException>().having(
    (error) => error.reason,
    'reason',
    reason,
  ),
);

Future<AppwriteSyncWriteOutcome> _write(AppwriteSyncApi api) => api.upsertRow(
  rowId: 'test-row',
  data: const {'userId': 'retained-user'},
  permissions: const [],
);

void main() {
  group('the session boundary', () {
    test(
      'identity change waits through the fresh read and running request',
      () async {
        final guard = AppwriteSessionGuard();
        final identityRead = Completer<String?>();
        final requestFinished = Completer<void>();
        final requestStarted = Completer<void>();
        var changeStarted = false;
        var extraRead = false;

        final request = guard.withVerifiedAccount(
          expectedUserId: 'retained-user',
          readUserId: () => identityRead.future,
          action: () async {
            requestStarted.complete();
            await requestFinished.future;
          },
        );
        final change = guard.changeIdentity(() async => changeStarted = true);

        expect(changeStarted, isFalse);
        await expectLater(
          guard.withVerifiedAccount(
            expectedUserId: 'retained-user',
            readUserId: () async {
              extraRead = true;
              return 'retained-user';
            },
            action: () async {},
          ),
          _transportReason('sync-account-changing'),
        );
        expect(extraRead, isFalse);

        identityRead.complete('retained-user');
        await requestStarted.future;
        expect(changeStarted, isFalse);
        requestFinished.complete();
        await request;
        await change;
        expect(changeStarted, isTrue);
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'concurrent changes are refused and a failed change releases the gate',
      () async {
        final guard = AppwriteSessionGuard();
        final finish = Completer<void>();
        var secondCalled = false;
        final first = guard.changeIdentity(() => finish.future);
        final firstFailure = expectLater(first, throwsStateError);

        await expectLater(
          guard.changeIdentity(() async => secondCalled = true),
          throwsA(isA<AppwriteSessionBusyException>()),
        );
        expect(secondCalled, isFalse);
        finish.completeError(StateError('synthetic failure'));
        await firstFailure;

        expect(
          await guard.withVerifiedAccount(
            expectedUserId: 'retained-user',
            readUserId: () async => 'retained-user',
            action: () async => 42,
          ),
          42,
        );
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test('signed out and wrong identities never execute a request', () async {
      final guard = AppwriteSessionGuard();
      var called = false;
      for (final userId in <String?>[null, 'other-user']) {
        await expectLater(
          guard.withVerifiedAccount(
            expectedUserId: 'retained-user',
            readUserId: () async => userId,
            action: () async => called = true,
          ),
          _transportReason(
            userId == null ? 'sync-unauthorized' : 'sync-account-mismatch',
          ),
        );
      }
      expect(called, isFalse);
      await guard.changeIdentity(() async {});
    });

    test(
      'a failed request still releases a waiting account change',
      () async {
        final guard = AppwriteSessionGuard();
        final finish = Completer<void>();
        final started = Completer<void>();
        var changed = false;
        final request = guard.withVerifiedAccount(
          expectedUserId: 'retained-user',
          readUserId: () async => 'retained-user',
          action: () {
            started.complete();
            return finish.future;
          },
        );
        final failure = expectLater(request, throwsStateError);
        await started.future;
        final change = guard.changeIdentity(() async => changed = true);
        expect(changed, isFalse);
        finish.completeError(StateError('synthetic network failure'));
        await failure;
        await change;
        expect(changed, isTrue);
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );
  });

  group('Account and TablesDB share one gate', () {
    late AppwriteSessionGuard guard;
    late _AccountApi accountApi;
    late _SyncApi transport;
    late AppwriteAccountGateway account;
    late GuardedAppwriteSyncApi sync;

    setUp(() {
      guard = AppwriteSessionGuard();
      accountApi = _AccountApi();
      transport = _SyncApi();
      account = AppwriteAccountGateway(
        accountApi,
        expectedUserId: 'retained-user',
        sessionGuard: guard,
      );
      sync = GuardedAppwriteSyncApi(
        delegate: transport,
        sessionGuard: guard,
        userId: 'retained-user',
        readUserId: accountApi.currentUserId,
      );
    });

    test(
      'a browser flow blocks both push and pull until identity is settled',
      () async {
        accountApi.oauthStarted = Completer<void>();
        accountApi.finishOAuth = Completer<void>();
        final signIn = account.signIn(SyncAuthProvider.google);
        await accountApi.oauthStarted!.future;

        await expectLater(
          _write(sync),
          _transportReason('sync-account-changing'),
        );
        await expectLater(
          sync.listRowsAfter(cursor: '', limit: 100),
          _transportReason('sync-account-changing'),
        );
        expect(transport.writes, 0);
        expect(transport.reads, 0);

        accountApi.finishOAuth!.complete();
        expect((await signIn).userId, 'retained-user');
        expect(await _write(sync), AppwriteSyncWriteOutcome.written);
        await sync.listRowsAfter(cursor: '', limit: 100);
        expect(transport.writes, 1);
        expect(transport.reads, 1);
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'sign-out waits for the running write; the next request rechecks identity',
      () async {
        transport.writeStarted = Completer<void>();
        transport.finishWrite = Completer<void>();
        final write = _write(sync);
        await transport.writeStarted!.future;
        final signOut = account.signOut();
        expect(accountApi.signOutCalls, 0);

        await expectLater(
          sync.listRowsAfter(cursor: '', limit: 100),
          _transportReason('sync-account-changing'),
        );
        transport.finishWrite!.complete();
        await write;
        await signOut;
        expect(accountApi.signOutCalls, 1);
        await expectLater(_write(sync), _transportReason('sync-unauthorized'));
        expect(transport.writes, 1);
        expect(transport.reads, 0);
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'a cached gateway cannot send after the live session changes',
      () async {
        accountApi.userId = 'other-user';

        await expectLater(
          _write(sync),
          _transportReason('sync-account-mismatch'),
        );
        await expectLater(
          sync.listRowsAfter(cursor: '', limit: 100),
          _transportReason('sync-account-mismatch'),
        );
        expect(transport.writes, 0);
        expect(transport.reads, 0);
      },
    );

    test(
      'all identity-changing gateway methods use the shared guard',
      () async {
        final finish = Completer<void>();
        final change = guard.changeIdentity(() => finish.future);
        for (final action in <Future<Object?> Function()>[
          () => account.signIn(SyncAuthProvider.google),
          () => account.linkIdentity(SyncAuthProvider.google),
          () => account.signInWithPassword(
            email: 'test@example.test',
            password: 'test-only',
          ),
          account.signOut,
        ]) {
          await expectLater(
            action(),
            throwsA(
              isA<SyncAccountException>().having(
                (error) => error.reason,
                'reason',
                'account-change-in-progress',
              ),
            ),
          );
        }
        expect(accountApi.oauthCalls, 0);
        expect(accountApi.passwordCalls, 0);
        expect(accountApi.signOutCalls, 0);
        finish.complete();
        await change;
      },
      timeout: const Timeout(Duration(seconds: 5)),
    );

    test(
      'identity-read failures remain retryable and do not leak server messages',
      () async {
        final failing = GuardedAppwriteSyncApi(
          delegate: transport,
          sessionGuard: guard,
          userId: 'retained-user',
          readUserId: () async => throw StateError('private@example.test'),
        );
        await expectLater(
          _write(failing),
          _transportReason('sync-account-unreachable'),
        );

        final paused = GuardedAppwriteSyncApi(
          delegate: transport,
          sessionGuard: guard,
          userId: 'retained-user',
          readUserId: () async =>
              throw const SyncAccountException('account-project-paused'),
        );
        await expectLater(
          _write(paused),
          _transportReason('sync-project-paused'),
        );
        expect(transport.writes, 0);
      },
    );
  });
}
