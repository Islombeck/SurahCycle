import 'package:flutter_test/flutter_test.dart';
import 'package:murajaah/core/sync/sync.dart';

/// Stage J §6.3: the endpoint and project id are public typed configuration
/// with a clear failure state, and a missing configuration is never dressed up
/// as a working sync.
///
/// Nothing here contacts Appwrite. The point is to decide, before any request
/// is attempted, whether there is a usable configuration at all.
void main() {
  group('a usable configuration', () {
    test('the owner\'s real published values resolve', () {
      final config = AppwriteConfig.fromEnvironment();

      expect(config.isReady, isTrue);
      expect(config.endpoint, 'https://fra.cloud.appwrite.io/v1');
      expect(config.projectId, '6aa91956000d1d490a3e');
      expect(config.endpoint, AppwriteConfig.defaultEndpoint);
      expect(config.projectId, AppwriteConfig.defaultProjectId);
      expect(config.expectedUserId, isEmpty);
      expect(config.problem, isNull);
    });

    test('surrounding whitespace is forgiven', () {
      final config = AppwriteConfig.resolve(
        endpoint: '  https://fra.cloud.appwrite.io/v1  ',
        projectId: '  6aa91956000d1d490a3e ',
      );

      expect(config.isReady, isTrue);
      expect(config.endpoint, 'https://fra.cloud.appwrite.io/v1');
    });

    test('a separate HTTPS API can pin the verified retained account', () {
      final config = AppwriteConfig.resolve(
        endpoint: ' https://appwrite.example.test:8443/api/v1 ',
        projectId: ' migration-project ',
        expectedUserId: ' Retained_user-1 ',
      );

      expect(config.isReady, isTrue);
      expect(config.endpoint, 'https://appwrite.example.test:8443/api/v1');
      expect(config.expectedUserId, 'Retained_user-1');
      expect(config.toString(), isNot(contains('Retained_user-1')));
    });
  });

  group('no configuration is an ordinary state, not a fault', () {
    test('both values empty means absent', () {
      final config = AppwriteConfig.resolve(endpoint: '', projectId: '');

      expect(config.status, AppwriteConfigStatus.absent);
      expect(config.isAbsent, isTrue);
      expect(config.isReady, isFalse);
      expect(
        config.problem,
        isNull,
        reason: 'the app is local-first: no cloud is not an error to report',
      );
    });
  });

  group('a broken configuration is a fault, and says why', () {
    test('half a configuration is a mistake, not an opt-out', () {
      final missingId = AppwriteConfig.resolve(
        endpoint: 'https://fra.cloud.appwrite.io/v1',
        projectId: '',
      );
      final missingEndpoint = AppwriteConfig.resolve(
        endpoint: '',
        projectId: '6aa91956000d1d490a3e',
      );

      expect(missingId.status, AppwriteConfigStatus.malformed);
      expect(missingId.problem, contains('project id'));
      expect(missingEndpoint.status, AppwriteConfigStatus.malformed);
      expect(missingEndpoint.problem, contains('endpoint'));
    });

    test('plain http is refused, with no development exception', () {
      // A debug build runs against the same real account, so there is no
      // build in which sending a session token in the clear is acceptable.
      final config = AppwriteConfig.resolve(
        endpoint: 'http://fra.cloud.appwrite.io/v1',
        projectId: '6aa91956000d1d490a3e',
      );

      expect(config.status, AppwriteConfigStatus.malformed);
      expect(config.problem, contains('https'));
    });

    test('a relative or unparseable endpoint is refused', () {
      final config = AppwriteConfig.resolve(
        endpoint: 'fra.cloud.appwrite.io/v1',
        projectId: '6aa91956000d1d490a3e',
      );

      expect(config.status, AppwriteConfigStatus.malformed);
      expect(config.problem, contains('absolute'));
    });

    test('an endpoint without the API version is refused', () {
      // Appwrite's REST base is versioned; dropping /v1 yields 404s that look
      // exactly like being offline.
      final config = AppwriteConfig.resolve(
        endpoint: 'https://fra.cloud.appwrite.io',
        projectId: '6aa91956000d1d490a3e',
      );

      expect(config.status, AppwriteConfigStatus.malformed);
      expect(config.problem, contains('/v1'));
    });

    test('https without a host cannot be used as an API endpoint', () {
      for (final endpoint in <String>['https:/v1', 'https:///v1']) {
        final config = AppwriteConfig.resolve(
          endpoint: endpoint,
          projectId: 'migration-project',
        );

        expect(config.isReady, isFalse, reason: endpoint);
        expect(config.problem, contains('host'));
      }
    });

    test('credentials, queries and fragments cannot enter the client URL', () {
      for (final endpoint in <String>[
        'https://private-user:private-value@appwrite.example.test/v1',
        'https://@appwrite.example.test/v1',
        'https://appwrite.example.test/v1?session=private-value',
        'https://appwrite.example.test/v1?',
        'https://appwrite.example.test/v1#private-value',
        'https://appwrite.example.test/v1#',
      ]) {
        final config = AppwriteConfig.resolve(
          endpoint: endpoint,
          projectId: 'migration-project',
        );

        expect(config.isReady, isFalse, reason: endpoint);
        expect(config.toString(), isNot(contains('private-value')));
        expect(config.toString(), isNot(contains('private-user')));
      }
    });

    test('project ids must work with the pinned mobile OAuth scheme', () {
      for (final projectId in <String>[
        '../project',
        'project id',
        '-project',
        'project_id',
        'ProjectID',
        'p' * 37,
      ]) {
        expect(
          AppwriteConfig.resolve(
            endpoint: 'https://appwrite.example.test/v1',
            projectId: projectId,
          ).isReady,
          isFalse,
          reason: projectId,
        );
      }
    });

    test('a malformed configuration is never ready', () {
      for (final endpoint in <String>[
        '',
        'nonsense',
        'http://fra.cloud.appwrite.io/v1',
        'https://fra.cloud.appwrite.io',
        'https://appwrite.example.test:0/v1',
        'https://appwrite.example.test:65536/v1',
      ]) {
        expect(
          AppwriteConfig.resolve(endpoint: endpoint, projectId: 'x').isReady,
          isFalse,
          reason: '"$endpoint" must not be treated as usable',
        );
      }
    });

    test('the migration account id is optional but must be an Appwrite id', () {
      for (final userId in <String>[
        'email@example.test',
        'user/id',
        'u' * 37,
      ]) {
        final config = AppwriteConfig.resolve(
          endpoint: AppwriteConfig.defaultEndpoint,
          projectId: AppwriteConfig.defaultProjectId,
          expectedUserId: userId,
        );

        expect(config.isReady, isFalse);
        expect(config.problem, contains('user id'));
        expect(config.toString(), isNot(contains(userId)));
      }
      expect(
        AppwriteConfig.resolve(
          endpoint: '',
          projectId: '',
          expectedUserId: 'retained-user',
        ).status,
        AppwriteConfigStatus.malformed,
      );
    });
  });

  test('two configurations with the same values are equal', () {
    expect(
      AppwriteConfig.resolve(
        endpoint: 'https://fra.cloud.appwrite.io/v1',
        projectId: '6aa91956000d1d490a3e',
      ),
      AppwriteConfig.fromEnvironment(),
    );
  });

  test('toString carries nothing that is not already public', () {
    // Guards the rule rather than the text: if someone later adds a secret to
    // this class, this is where it would start leaking into logs.
    final text = AppwriteConfig.fromEnvironment().toString();

    expect(text, contains('6aa91956000d1d490a3e'));
    expect(text, contains('fra.cloud.appwrite.io'));
    expect(text.toLowerCase(), isNot(contains('key')));
    expect(text.toLowerCase(), isNot(contains('secret')));
    expect(text.toLowerCase(), isNot(contains('token')));
  });

  test('changing the expected identity changes the configuration value', () {
    final normal = AppwriteConfig.fromEnvironment();
    final migration = AppwriteConfig.resolve(
      endpoint: normal.endpoint,
      projectId: normal.projectId,
      expectedUserId: 'retained-user',
    );

    expect(migration, isNot(normal));
    expect(<AppwriteConfig>{normal, migration}, hasLength(2));
  });
}
