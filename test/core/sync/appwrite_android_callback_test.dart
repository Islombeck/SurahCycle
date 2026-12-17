import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:murajaah/core/sync/appwrite_config.dart';
import 'package:xml/xml.dart';

/// Cross-file packaging contracts; these do not claim a merged manifest or a
/// device OAuth round trip. Both still need an Android build and acceptance.
void main() {
  const androidNamespace = 'http://schemas.android.com/apk/res/android';

  test(
    'the OAuth activity uses the build-derived callback and isolated task',
    () {
      final manifest = XmlDocument.parse(
        File('android/app/src/main/AndroidManifest.xml').readAsStringSync(),
      );
      final callback = manifest
          .findAllElements('activity')
          .singleWhere(
            (activity) =>
                activity.getAttribute('name', namespaceUri: androidNamespace) ==
                'com.linusu.flutter_web_auth_2.CallbackActivity',
          );

      expect(
        callback.getAttribute('exported', namespaceUri: androidNamespace),
        'true',
      );
      expect(
        callback.getAttribute('taskAffinity', namespaceUri: androidNamespace),
        '',
      );
      expect(
        callback
            .findAllElements('data')
            .single
            .getAttribute('scheme', namespaceUri: androidNamespace),
        r'${appwriteCallbackScheme}',
        reason: 'a literal Cloud callback would break a project override',
      );
    },
  );

  test('native and Dart fallback projects cannot drift apart', () {
    final gradle = File('android/app/build.gradle.kts').readAsStringSync();
    final fallback = RegExp(
      r'dartDefines\["APPWRITE_PROJECT_ID"\]\s*\?:\s*"([^"]+)"',
    ).firstMatch(gradle);

    expect(fallback, isNotNull);
    expect(fallback!.group(1), AppwriteConfig.defaultProjectId);
  });
}
