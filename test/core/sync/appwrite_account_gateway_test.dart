import 'package:flutter_test/flutter_test.dart';
import 'package:murajaah/core/sync/sync.dart';

/// A scripted stand-in for Appwrite's Account service.
///
/// It records what was asked of it and lets a test say what the session looks
/// like before and after an OAuth round trip, which is the only way to express
/// the case that matters most here: a "link" that silently lands on somebody
/// else's account.
final class _FakeAccountApi implements AppwriteAccountApi {
  _FakeAccountApi({
    this.userId,
    this.providers = const <String>[],
    this.userIdAfterOAuth = _unchanged,
  });

  static const String _unchanged = '__unchanged__';

  String? userId;
  List<String> providers;

  /// The id reported after [createOAuth2Session]. `_unchanged` keeps the
  /// current one; null means the session vanished.
  final String? userIdAfterOAuth;

  final List<String> oauthCalls = <String>[];

  /// The emails a password sign-in was attempted with. The password itself is
  /// deliberately not kept — here of all places.
  final List<String> passwordSignIns = <String>[];

  /// The id reported afterwards; null means no session was created.
  String? userIdAfterPassword = 'user-from-password';

  int signOutCalls = 0;
  bool failSignOut = false;
  bool failOAuthAfterSession = false;
  int identityReads = 0;
  final List<String?> revokedUsers = <String?>[];

  @override
  Future<String?> currentUserId() async => userId;

  @override
  Future<List<String>> identityProviders() async {
    identityReads++;
    return providers;
  }

  @override
  Future<void> createOAuth2Session(String providerName) async {
    oauthCalls.add(providerName);
    if (userIdAfterOAuth != _unchanged) {
      // May be null on purpose: the flow returned without leaving a session.
      userId = userIdAfterOAuth;
    } else {
      userId ??= 'user-from-oauth';
    }
    if (!providers.contains(providerName)) {
      providers = <String>[...providers, providerName];
    }
    if (failOAuthAfterSession) {
      throw const SyncAccountException('oauth-cancelled-or-unreachable');
    }
  }

  @override
  Future<void> createEmailPasswordSession({
    required String email,
    required String password,
  }) async {
    passwordSignIns.add(email);
    userId = userIdAfterPassword;
  }

  @override
  Future<void> deleteCurrentSession() async {
    signOutCalls++;
    if (failSignOut) {
      throw const SyncAccountException('account-unreachable');
    }
    revokedUsers.add(userId);
    userId = null;
    providers = const <String>[];
  }
}

/// An [AccountGateway] that only knows OAuth, which is what every
/// implementation was before the acceptance path existed and what any future
/// one will be unless it deliberately says otherwise.
final class _OAuthOnlyGateway implements AccountGateway {
  @override
  Future<SyncAccount?> currentAccount() async => null;

  @override
  Future<SyncAccount> signIn(SyncAuthProvider provider) async =>
      SyncAccount(userId: 'u', linkedProviders: const <SyncAuthProvider>{});

  @override
  Future<SyncAccount> linkIdentity(SyncAuthProvider provider) async =>
      SyncAccount(userId: 'u', linkedProviders: const <SyncAuthProvider>{});

  @override
  Future<void> signOut() async {}

  @override
  Future<Map<String, Object?>> exportCloudData() async =>
      const <String, Object?>{};

  @override
  Future<void> deleteCloudAccount() async {}
}

void main() {
  /// The acceptance-only password path.
  ///
  /// One thing here cannot be tested from inside the harness: the release-build
  /// refusal. `kDebugMode` is a compile-time constant and it is true under
  /// `flutter test`, so the guard's other branch is unreachable from here. What
  /// is checked is that the path exists, that it reports an absent session
  /// honestly, and that the capability is genuinely separate from the product
  /// port — which is the part a later edit could quietly undo.
  group('signing in with a password, for acceptance runs', () {
    test('is a capability asked for, not part of the port', () {
      final AccountGateway appwrite = AppwriteAccountGateway(_FakeAccountApi());
      final AccountGateway other = _OAuthOnlyGateway();

      expect(appwrite, isA<DebugPasswordSignIn>());
      expect(
        other,
        isNot(isA<DebugPasswordSignIn>()),
        reason:
            'an AccountGateway does not gain a password path by being one — '
            'which is what keeps this off the product surface',
      );
    });

    test('creates the session and reports the account', () async {
      final api = _FakeAccountApi();
      final gateway = AppwriteAccountGateway(api);

      final account = await gateway.signInWithPassword(
        email: 'tester@example.test',
        password: 'not-a-real-password',
      );

      expect(account.userId, 'user-from-password');
      expect(api.passwordSignIns, <String>['tester@example.test']);
      expect(
        api.oauthCalls,
        isEmpty,
        reason: 'it must not quietly fall back to a browser flow',
      );
    });

    test('refuses when no session came of it', () async {
      final api = _FakeAccountApi()..userIdAfterPassword = null;
      final gateway = AppwriteAccountGateway(api);

      await expectLater(
        () => gateway.signInWithPassword(
          email: 'tester@example.test',
          password: 'not-a-real-password',
        ),
        throwsA(
          isA<SyncAccountException>().having(
            (error) => error.reason,
            'reason',
            'no-session-after-sign-in',
          ),
        ),
      );
    });
  });

  group('currentAccount', () {
    test('is null when no session exists', () async {
      final gateway = AppwriteAccountGateway(_FakeAccountApi());

      expect(await gateway.currentAccount(), isNull);
    });

    test('maps Appwrite provider names onto the modelled providers', () async {
      final gateway = AppwriteAccountGateway(
        _FakeAccountApi(
          userId: 'user-1',
          providers: const <String>['google', 'yandex'],
        ),
      );

      final account = await gateway.currentAccount();

      expect(account, isNotNull);
      expect(account!.userId, 'user-1');
      expect(account.linkedProviders, <SyncAuthProvider>{
        SyncAuthProvider.google,
        SyncAuthProvider.yandex,
      });
    });

    test(
      'drops a provider this build does not model instead of guessing',
      () async {
        // The Console may have providers enabled that this app never offers.
        // Showing one as Google because it happened to be first would be a lie
        // about which account the history is attached to.
        final gateway = AppwriteAccountGateway(
          _FakeAccountApi(
            userId: 'user-1',
            providers: const <String>['google', 'apple'],
          ),
        );

        final account = await gateway.currentAccount();

        expect(account!.linkedProviders, <SyncAuthProvider>{
          SyncAuthProvider.google,
        });
      },
    );
  });

  group('signIn', () {
    test('opens the provider flow and returns the resulting account', () async {
      final api = _FakeAccountApi();
      final gateway = AppwriteAccountGateway(api);

      final account = await gateway.signIn(SyncAuthProvider.yandex);

      expect(api.oauthCalls, <String>['yandex']);
      expect(account.linkedProviders, contains(SyncAuthProvider.yandex));
    });

    test('refuses to report success when no session was left behind', () async {
      // The browser flow can return without completing. Reporting a signed-in
      // account here would put the screen into a state every later call
      // contradicts.
      final api = _FakeAccountApi(userIdAfterOAuth: null);
      final gateway = AppwriteAccountGateway(api);

      await expectLater(
        gateway.signIn(SyncAuthProvider.google),
        throwsA(isA<SyncAccountException>()),
      );
    });
  });

  group('retaining the migration account', () {
    test('a matching persisted account is accepted', () async {
      final gateway = AppwriteAccountGateway(
        _FakeAccountApi(userId: 'retained-user', providers: ['google']),
        expectedUserId: 'retained-user',
      );

      expect((await gateway.currentAccount())!.userId, 'retained-user');
    });

    test('startup blocks a different account without revoking it', () async {
      final api = _FakeAccountApi(userId: 'other-user');
      final gateway = AppwriteAccountGateway(
        api,
        expectedUserId: 'retained-user',
      );

      for (var attempt = 0; attempt < 2; attempt++) {
        await expectLater(
          gateway.currentAccount(),
          throwsA(
            isA<SyncAccountException>().having(
              (error) => error.reason,
              'reason',
              'unexpected-account-id',
            ),
          ),
        );
      }
      expect(api.signOutCalls, 0);
      expect(api.identityReads, 0);
      expect(api.userId, 'other-user');
    });

    test(
      'Google must return the retained id before exposing an account',
      () async {
        final api = _FakeAccountApi(userIdAfterOAuth: 'retained-user');
        final gateway = AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        );

        final account = await gateway.signIn(SyncAuthProvider.google);

        expect(account.userId, 'retained-user');
        expect(account.linkedProviders, contains(SyncAuthProvider.google));
        expect(api.signOutCalls, 0);
      },
    );

    test(
      'a newly selected wrong account is rejected and its session revoked',
      () async {
        final api = _FakeAccountApi(userIdAfterOAuth: 'other-user');
        final gateway = AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        );

        await expectLater(
          gateway.signIn(SyncAuthProvider.google),
          throwsA(
            isA<SyncAccountException>().having(
              (error) => error.reason,
              'reason',
              'unexpected-account-id',
            ),
          ),
        );

        expect(api.revokedUsers, ['other-user']);
        expect(api.identityReads, 0);
        expect(await gateway.currentAccount(), isNull);
      },
    );

    test('the guard survives failed cleanup and a recreated gateway', () async {
      final api = _FakeAccountApi(userIdAfterOAuth: 'other-user')
        ..failSignOut = true;
      final gateway = AppwriteAccountGateway(
        api,
        expectedUserId: 'retained-user',
      );

      await expectLater(
        gateway.signIn(SyncAuthProvider.google),
        throwsA(isA<SyncAccountException>()),
      );
      await expectLater(
        gateway.currentAccount(),
        throwsA(isA<SyncAccountException>()),
      );
      await expectLater(
        AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        ).currentAccount(),
        throwsA(isA<SyncAccountException>()),
      );
      expect(api.identityReads, 0);
    });

    test(
      'an existing wrong session needs explicit sign-out before OAuth',
      () async {
        final api = _FakeAccountApi(userId: 'other-user');
        final gateway = AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        );

        await expectLater(
          gateway.signIn(SyncAuthProvider.google),
          throwsA(isA<SyncAccountException>()),
        );
        await expectLater(
          gateway.linkIdentity(SyncAuthProvider.google),
          throwsA(isA<SyncAccountException>()),
        );
        expect(api.oauthCalls, isEmpty);
        expect(api.signOutCalls, 0);
      },
    );

    test(
      'cleanup revokes only the changed session, never the original user',
      () async {
        final api = _FakeAccountApi(
          userId: 'retained-user',
          userIdAfterOAuth: 'other-user',
        );
        final gateway = AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        );

        await expectLater(
          gateway.signIn(SyncAuthProvider.google),
          throwsA(isA<SyncAccountException>()),
        );

        expect(api.revokedUsers, ['other-user']);
      },
    );

    test(
      'the acceptance password path cannot bypass the same-id guard',
      () async {
        final api = _FakeAccountApi()..userIdAfterPassword = 'other-user';
        final gateway = AppwriteAccountGateway(
          api,
          expectedUserId: 'retained-user',
        );

        await expectLater(
          gateway.signInWithPassword(
            email: 'test@example.test',
            password: 'test-only',
          ),
          throwsA(isA<SyncAccountException>()),
        );

        expect(api.revokedUsers, ['other-user']);
        expect(api.identityReads, 0);
      },
    );
  });

  group('linkIdentity', () {
    test('is refused while signed out', () async {
      final api = _FakeAccountApi();
      final gateway = AppwriteAccountGateway(api);

      await expectLater(
        gateway.linkIdentity(SyncAuthProvider.google),
        throwsA(isA<SyncIdentityLinkException>()),
      );
      // The flow must not even be opened: an anonymous OAuth login is a
      // sign-in, and starting it would make it one.
      expect(api.oauthCalls, isEmpty);
    });

    test('attaches a second provider to the same account', () async {
      final api = _FakeAccountApi(
        userId: 'user-1',
        providers: const <String>['google'],
      );
      final gateway = AppwriteAccountGateway(api);

      final account = await gateway.linkIdentity(SyncAuthProvider.yandex);

      expect(account.userId, 'user-1');
      expect(account.linkedProviders, <SyncAuthProvider>{
        SyncAuthProvider.google,
        SyncAuthProvider.yandex,
      });
    });

    test('refuses when the provider belongs to a different user', () async {
      // Appwrite signs into the matching user instead of linking. The caller
      // asked to link; silently returning a stranger's account would attach
      // this device's history to it.
      final api = _FakeAccountApi(
        userId: 'user-1',
        providers: const <String>['google'],
        userIdAfterOAuth: 'user-2',
      );
      final gateway = AppwriteAccountGateway(api);

      await expectLater(
        gateway.linkIdentity(SyncAuthProvider.yandex),
        throwsA(isA<SyncIdentityLinkException>()),
      );
      expect(api.signOutCalls, 1);
      expect(await gateway.currentAccount(), isNull);
    });

    test(
      'failed session cleanup cannot expose the wrong linked account',
      () async {
        final api = _FakeAccountApi(
          userId: 'original-user',
          userIdAfterOAuth: 'other-user',
        )..failSignOut = true;
        final gateway = AppwriteAccountGateway(api);

        await expectLater(
          gateway.linkIdentity(SyncAuthProvider.google),
          throwsA(isA<SyncIdentityLinkException>()),
        );
        await expectLater(
          gateway.currentAccount(),
          throwsA(isA<SyncAccountException>()),
          reason: 'the screen re-reads the account after a failed link',
        );
      },
    );

    test(
      'a browser error after a session switch also blocks account refresh',
      () async {
        final api = _FakeAccountApi(
          userId: 'original-user',
          userIdAfterOAuth: 'other-user',
        )..failOAuthAfterSession = true;
        final gateway = AppwriteAccountGateway(api);

        await expectLater(
          gateway.linkIdentity(SyncAuthProvider.google),
          throwsA(isA<SyncAccountException>()),
        );
        await expectLater(
          gateway.currentAccount(),
          throwsA(
            isA<SyncAccountException>().having(
              (error) => error.reason,
              'reason',
              'account-session-rejected',
            ),
          ),
        );
        expect(api.identityReads, 0);

        // Only an explicit sign-out clears this in-memory link constraint.
        await gateway.signOut();
        api.userId = 'intentionally-selected-user';
        expect(
          (await gateway.currentAccount())!.userId,
          'intentionally-selected-user',
        );
      },
    );
  });

  test('signOut ends the session exactly once', () async {
    final api = _FakeAccountApi(userId: 'user-1');
    final gateway = AppwriteAccountGateway(api);

    await gateway.signOut();

    expect(api.signOutCalls, 1);
    expect(await gateway.currentAccount(), isNull);
  });

  group('what this gateway refuses to pretend', () {
    test(
      'exportCloudData fails rather than returning an empty export',
      () async {
        // TablesDB contains real sync data, but this port cannot produce a
        // complete export. An empty result would falsely claim a backup.
        final gateway = AppwriteAccountGateway(
          _FakeAccountApi(userId: 'user-1'),
        );

        await expectLater(
          gateway.exportCloudData(),
          throwsA(isA<SyncAccountException>()),
        );
      },
    );

    test('deleteCloudAccount fails because the client can only block', () async {
      // Appwrite's client call blocks the record; erasure needs the Users API
      // and an admin key this build must never carry. Offering blocking under
      // the name "delete" would misinform someone exercising a deletion right.
      final gateway = AppwriteAccountGateway(_FakeAccountApi(userId: 'user-1'));

      await expectLater(
        gateway.deleteCloudAccount(),
        throwsA(isA<SyncAccountException>()),
      );
    });
  });
}
