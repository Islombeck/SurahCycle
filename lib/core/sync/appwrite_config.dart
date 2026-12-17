/// The public half of the Appwrite client configuration.
///
/// Endpoint and project id are public by design: they ship inside every copy
/// of the app and identify a project, they do not authorise anything. They are
/// never a substitute for account authentication. An optional expected user id
/// can restrict a migration verification build to the retained account, but
/// grants it no access. An API key or an OAuth client secret in a client build
/// is not a secret at all
/// — it is a secret handed to every user who installs it — so those live in
/// the Appwrite Console and in the owner's local environment, never here.
///
/// Nothing in this file talks to Appwrite. It decides, before any request is
/// attempted, whether there is a usable configuration at all, so that a
/// missing one can be reported as missing rather than surfacing later as a
/// sync that quietly never happens.
library;

/// Why a configuration cannot be used, or that it can.
enum AppwriteConfigStatus {
  /// Usable: both values are present and well-formed.
  ready,

  /// Nothing was supplied. The app is local-first, so this is an ordinary
  /// state, not a fault — it means "no account features", not "sync failed".
  absent,

  /// Something was supplied and is wrong. This *is* a fault, and has to be
  /// visible: a typo in an endpoint would otherwise look identical to being
  /// offline, and the user would be told to check their connection forever.
  malformed,
}

final class AppwriteConfig {
  /// Production remains on Cloud until the owner approves a separate switch.
  static const String defaultEndpoint = 'https://fra.cloud.appwrite.io/v1';
  static const String defaultProjectId = '6aa91956000d1d490a3e';

  static final RegExp _appwriteId = RegExp(
    r'^[a-zA-Z0-9][a-zA-Z0-9._-]{0,35}$',
  );
  static final RegExp _callbackScheme = RegExp(r'^[a-z][a-z0-9+.-]*$');
  static final RegExp _authorityWithCredentials = RegExp(
    r'^https://[^/?#]*@',
    caseSensitive: false,
  );

  const AppwriteConfig._({
    required this.status,
    required this.endpoint,
    required this.projectId,
    required this.expectedUserId,
    required this.problem,
  });

  /// Validates a candidate configuration without contacting anything.
  factory AppwriteConfig.resolve({
    required String endpoint,
    required String projectId,
    String expectedUserId = '',
  }) {
    final trimmedEndpoint = endpoint.trim();
    final trimmedProjectId = projectId.trim();
    final trimmedExpectedUserId = expectedUserId.trim();

    AppwriteConfig malformed(String problem) => AppwriteConfig._(
      status: AppwriteConfigStatus.malformed,
      endpoint: trimmedEndpoint,
      projectId: trimmedProjectId,
      expectedUserId: trimmedExpectedUserId,
      problem: problem,
    );

    if (trimmedEndpoint.isEmpty && trimmedProjectId.isEmpty) {
      if (trimmedExpectedUserId.isNotEmpty) {
        return malformed(
          'An expected Appwrite user id requires an endpoint and project id.',
        );
      }
      return const AppwriteConfig._(
        status: AppwriteConfigStatus.absent,
        endpoint: '',
        projectId: '',
        expectedUserId: '',
        problem: null,
      );
    }
    // Half a configuration is a mistake, not an opt-out: someone meant to set
    // both and set one.
    if (trimmedEndpoint.isEmpty || trimmedProjectId.isEmpty) {
      return malformed(
        trimmedEndpoint.isEmpty
            ? 'The Appwrite endpoint is missing.'
            : 'The Appwrite project id is missing.',
      );
    }
    final uri = Uri.tryParse(trimmedEndpoint);
    if (uri == null || !uri.isAbsolute) {
      return malformed('The Appwrite endpoint is not an absolute URL.');
    }
    // Plain http would put every request, and every session token in it, on
    // the wire in the clear. There is no development exception here: a debug
    // build runs against the same real account.
    if (uri.scheme != 'https') {
      return malformed('The Appwrite endpoint must use https.');
    }
    if (!uri.hasAuthority ||
        uri.host.isEmpty ||
        RegExp(r'[\s%]').hasMatch(uri.host)) {
      return malformed('The Appwrite endpoint must have a valid host.');
    }
    // Uri normalizes an empty user-info marker away (`https://@host/v1`).
    // Check the original authority too so that such an input is refused.
    if (_authorityWithCredentials.hasMatch(trimmedEndpoint) ||
        uri.hasQuery ||
        uri.hasFragment) {
      return malformed(
        'The Appwrite endpoint must not contain credentials, a query or a fragment.',
      );
    }
    if (uri.hasPort && (uri.port < 1 || uri.port > 65535)) {
      return malformed('The Appwrite endpoint has an invalid port.');
    }
    if (!uri.path.endsWith('/v1')) {
      return malformed(
        'The Appwrite endpoint must end with the API version, /v1.',
      );
    }
    if (!_appwriteId.hasMatch(trimmedProjectId)) {
      return malformed('The Appwrite project id is invalid.');
    }
    // The pinned mobile SDK derives this exact scheme from the project id.
    // flutter_web_auth_2 rejects uppercase letters and underscores, even
    // though Appwrite itself permits them in an id. Do not silently lowercase
    // an id: that would select a different project.
    if (!_callbackScheme.hasMatch('appwrite-callback-$trimmedProjectId')) {
      return malformed(
        'The Appwrite project id cannot be used in a mobile OAuth callback.',
      );
    }
    if (trimmedExpectedUserId.isNotEmpty &&
        !_appwriteId.hasMatch(trimmedExpectedUserId)) {
      return malformed('The expected Appwrite user id is invalid.');
    }
    return AppwriteConfig._(
      status: AppwriteConfigStatus.ready,
      endpoint: uri.toString(),
      projectId: trimmedProjectId,
      expectedUserId: trimmedExpectedUserId,
      problem: null,
    );
  }

  /// What a build was compiled with.
  ///
  /// Values are read from the compile environment so a fork, a test
  /// project or a second region needs no code change. The defaults are the
  /// owner's real, public SurahCycle values.
  factory AppwriteConfig.fromEnvironment() => AppwriteConfig.resolve(
    endpoint: const String.fromEnvironment(
      'APPWRITE_ENDPOINT',
      defaultValue: defaultEndpoint,
    ),
    projectId: const String.fromEnvironment(
      'APPWRITE_PROJECT_ID',
      defaultValue: defaultProjectId,
    ),
    expectedUserId: const String.fromEnvironment('APPWRITE_EXPECTED_USER_ID'),
  );

  final AppwriteConfigStatus status;
  final String endpoint;
  final String projectId;

  /// Empty for ordinary builds. Set only from a verified migration manifest;
  /// matching email addresses are not a substitute for matching this id.
  final String expectedUserId;

  /// Human-readable reason, present exactly when [status] is
  /// [AppwriteConfigStatus.malformed].
  final String? problem;

  bool get isReady => status == AppwriteConfigStatus.ready;

  /// True when the user simply has no cloud configured. The app is local-first,
  /// so everything except account features keeps working.
  bool get isAbsent => status == AppwriteConfigStatus.absent;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppwriteConfig &&
          status == other.status &&
          endpoint == other.endpoint &&
          projectId == other.projectId &&
          expectedUserId == other.expectedUserId &&
          problem == other.problem;

  @override
  int get hashCode =>
      Object.hash(status, endpoint, projectId, expectedUserId, problem);

  /// Invalid input can contain mistakenly pasted credentials. Do not echo it
  /// into logs, and do not print a migration account's id.
  @override
  String toString() => isReady
      ? 'AppwriteConfig(${status.name}, endpoint: $endpoint, projectId: $projectId, '
            'expectedAccountGuard: ${expectedUserId.isNotEmpty})'
      : 'AppwriteConfig(${status.name}${problem == null ? '' : ', problem: $problem'})';
}
