/// The real [AccountGateway], backed by Appwrite.
///
/// This file establishes **identity only**. Signing in here does not move a
/// single recitation: activation is a separate, explicit decision
/// ([SyncActivationGateway]), before the TablesDB sync log may be used. An
/// account that silently started rewriting local history on first login is the
/// one failure this architecture is built to prevent.
library;

import 'package:flutter/foundation.dart';

import 'appwrite_session_guard.dart';
import 'sync_ports.dart';

/// The slice of Appwrite's `Account` service this gateway needs.
///
/// It exists so the gateway's rules — what counts as signed out, when a link
/// is refused, what a changed user id means — are testable without a network,
/// a browser or a real project. The adapter that implements it against the SDK
/// holds no logic of its own.
abstract interface class AppwriteAccountApi {
  /// The signed-in user's id, or null when no session exists.
  ///
  /// Implementations must distinguish "no session" from "could not ask".
  /// Returning null on a network error would report a signed-in user as
  /// signed out and quietly strand their queued work.
  Future<String?> currentUserId();

  /// Provider names attached to the current account, as Appwrite spells them.
  Future<List<String>> identityProviders();

  /// Opens the provider's browser flow and completes the session.
  Future<void> createOAuth2Session(String providerName);

  /// Signs in with an email and a password. **Acceptance runs only.**
  ///
  /// See [DebugPasswordSignIn] for why this exists at all; the adapter merely
  /// performs it, and the refusal that keeps it out of a release build is one
  /// layer up, where it can be read next to the reason for it.
  Future<void> createEmailPasswordSession({
    required String email,
    required String password,
  });

  /// Ends the current session only. Other devices stay signed in.
  Future<void> deleteCurrentSession();
}

/// Signing in with a password, which the product deliberately does not offer.
///
/// The app authenticates with Google or Yandex and nothing else. That is the
/// right product decision and it is not changed here — but it means a test
/// account is a *Google account*, and the acceptance sequence needs two devices
/// sharing a dedicated test account. It must not register or modify a real
/// user's identity merely to satisfy a test.
///
/// So: a password sign-in that exists for acceptance runs against a **separate
/// Appwrite project** with no real data in it, kept off the [AccountGateway]
/// port so nothing in the product can reach it by accident, and **refused
/// outside a debug build** rather than merely hidden from the screen.
///
/// Password acceptance covers a different authentication path. Real OAuth
/// round-trip and session-persistence checks remain separate device tests.
abstract interface class DebugPasswordSignIn {
  /// Throws [SyncAccountException] `password-sign-in-is-debug-only` in a
  /// release build, before contacting anything.
  Future<SyncAccount> signInWithPassword({
    required String email,
    required String password,
  });
}

/// Raised when the account could not be reached or understood.
///
/// Deliberately distinct from [SyncIdentityLinkException]: one means "we do not
/// know", the other means "we know, and this is not allowed".
final class SyncAccountException implements Exception {
  const SyncAccountException(this.reason);

  /// A short category. Never a token, never a provider message that could
  /// carry the user's own address.
  final String reason;

  @override
  String toString() => 'SyncAccountException($reason)';
}

final class AppwriteAccountGateway
    implements AccountGateway, DebugPasswordSignIn {
  AppwriteAccountGateway(
    this._api, {
    this.expectedUserId = '',
    AppwriteSessionGuard? sessionGuard,
  }) : _sessionGuard = sessionGuard ?? AppwriteSessionGuard();

  final AppwriteAccountApi _api;
  final AppwriteSessionGuard _sessionGuard;

  /// Optional migration guard, supplied by a verified build configuration.
  ///
  /// A retained Appwrite user id is the identity boundary. An email address
  /// or a successful Google redirect does not prove that the imported account
  /// was used. Empty preserves the normal multi-account Cloud behavior.
  final String expectedUserId;

  /// While linking, an SDK error can happen after the browser changed the
  /// session. Keep the original identity until the link succeeds or the user
  /// explicitly signs out; a subsequent screen refresh must not accept the
  /// unintended account, even if best-effort session cleanup was offline.
  String? _linkingUserId;

  /// Appwrite's own provider spelling, which is also what the redirect URIs
  /// registered with Google and Yandex are keyed by.
  static const Map<SyncAuthProvider, String> _providerNames =
      <SyncAuthProvider, String>{
        SyncAuthProvider.google: 'google',
        SyncAuthProvider.yandex: 'yandex',
      };

  static SyncAuthProvider? _providerFromName(String name) {
    for (final entry in _providerNames.entries) {
      if (entry.value == name) {
        return entry.key;
      }
    }
    // An unknown provider is not an error: the Console may have others enabled,
    // and a provider this build does not model is simply not shown. Dropping it
    // is safe; guessing which one it is would not be.
    return null;
  }

  @override
  Future<SyncAccount?> currentAccount() async {
    final userId = await _api.currentUserId();
    if (userId == null) {
      return null;
    }
    return _accountFor(userId);
  }

  @override
  Future<SyncAccount> signIn(SyncAuthProvider provider) =>
      _changeIdentity(() async {
        final before = await _beforeSignIn();
        await _api.createOAuth2Session(_nameOf(provider));
        return _afterSignIn(before);
      });

  @override
  Future<SyncAccount> signInWithPassword({
    required String email,
    required String password,
  }) async {
    if (!kDebugMode) {
      // Refused here rather than hidden in the widget tree. A screen that does
      // not draw a button is one edit away from drawing it; this is the layer
      // that has to say no.
      throw const SyncAccountException('password-sign-in-is-debug-only');
    }
    return _changeIdentity(() async {
      final before = await _beforeSignIn();
      await _api.createEmailPasswordSession(email: email, password: password);
      return _afterSignIn(before);
    });
  }

  @override
  Future<SyncAccount> linkIdentity(
    SyncAuthProvider provider,
  ) => _changeIdentity(() async {
    final before = await _api.currentUserId();
    if (before == null) {
      // The port's rule, enforced rather than documented: an unauthenticated
      // OAuth login is a sign-in. If it could also link, anyone who controls an
      // email address could attach themselves to someone else's history.
      throw const SyncIdentityLinkException('not-signed-in');
    }
    _requireAllowedUser(before);
    _linkingUserId = before;

    await _api.createOAuth2Session(_nameOf(provider));

    final after = await _api.currentUserId();
    if (after == null) {
      throw const SyncAccountException('no-session-after-link');
    }
    if (after != before) {
      // Appwrite attaches the new session to the logged-in account, but if the
      // provider's email already belongs to a different user it signs into that
      // one instead. That is a silent account switch, and the caller asked to
      // link, not to switch. Revoke only the newly selected session. If that
      // fails, _linkingUserId keeps the account unavailable to sync.
      await _discardChangedSession(before: before, after: after);
      throw const SyncIdentityLinkException('provider-belongs-to-another-user');
    }
    final account = await _accountFor(after);
    _linkingUserId = null;
    return account;
  });

  @override
  Future<void> signOut() => _changeIdentity(() async {
    await _api.deleteCurrentSession();
    _linkingUserId = null;
  });

  @override
  Future<Map<String, Object?>> exportCloudData() async {
    // Sync data exists in TablesDB, but this port has no complete export
    // implementation. Returning an empty map would falsely claim a backup.
    throw const SyncAccountException('cloud-export-not-implemented');
  }

  @override
  Future<void> deleteCloudAccount() async {
    // Appwrite's client-side call is `account.updateStatus()`, and its own
    // documentation is explicit: "the user record is not deleted but
    // permanently blocked from any access. To completely delete a user, use
    // the Users API instead." The Users API needs an admin key, which this
    // repository forbids shipping in a client build.
    //
    // Blocking is not erasure. Offering it under this name would tell someone
    // exercising a data-deletion right that their record is gone while it is
    // retained, so this refuses until a server-side erasure path exists.
    throw const SyncAccountException('account-erasure-requires-server');
  }

  Future<SyncAccount> _accountFor(String userId) async {
    _requireAllowedUser(userId);
    final names = await _api.identityProviders();
    final providers = <SyncAuthProvider>{};
    for (final name in names) {
      final provider = _providerFromName(name);
      if (provider != null) {
        providers.add(provider);
      }
    }
    return SyncAccount(userId: userId, linkedProviders: providers);
  }

  Future<String?> _beforeSignIn() async {
    final userId = await _api.currentUserId();
    if (userId == null) {
      _linkingUserId = null;
    } else {
      // An existing session is never revoked merely because a migration build
      // expected another account. The screen offers an explicit sign-out.
      _requireAllowedUser(userId);
    }
    return userId;
  }

  Future<SyncAccount> _afterSignIn(String? before) async {
    final userId = await _api.currentUserId();
    if (userId == null) {
      throw const SyncAccountException('no-session-after-sign-in');
    }
    try {
      _requireAllowedUser(userId);
    } on SyncAccountException {
      await _discardChangedSession(before: before, after: userId);
      rethrow;
    }
    return _accountFor(userId);
  }

  void _requireAllowedUser(String userId) {
    if (expectedUserId.isNotEmpty && userId != expectedUserId) {
      throw const SyncAccountException('unexpected-account-id');
    }
    if (_linkingUserId != null && userId != _linkingUserId) {
      throw const SyncAccountException('account-session-rejected');
    }
  }

  Future<void> _discardChangedSession({
    required String? before,
    required String after,
  }) async {
    if (before == after) {
      return;
    }
    try {
      // Do not revoke a different session selected since the failed flow.
      if (await _api.currentUserId() == after) {
        await _api.deleteCurrentSession();
      }
    } on Object {
      // Keep the identity refusal as the primary error, without leaking an
      // SDK message. The expected-id/link guard remains in force on re-read.
    }
  }

  Future<T> _changeIdentity<T>(Future<T> Function() action) async {
    try {
      return await _sessionGuard.changeIdentity(action);
    } on AppwriteSessionBusyException {
      throw const SyncAccountException('account-change-in-progress');
    }
  }

  static String _nameOf(SyncAuthProvider provider) =>
      _providerNames[provider] ??
      (throw ArgumentError.value(provider, 'provider', 'Unsupported.'));
}
