import 'dart:convert';

import 'package:crypto/crypto.dart';

import 'appwrite_config.dart';
import 'sync_owner.dart';

/// Separates local transport state by the server that acknowledged it.
///
/// The published Cloud configuration keeps its existing keys, so installing
/// this preparation does not reset working accounts or change their queues.
/// An alternate endpoint/project starts inactive with its own cursor, inbox,
/// outbox and scan watermark, while the same domain database remains intact.
abstract final class SyncBackendScope {
  static bool isLegacyCloud(AppwriteConfig config) =>
      config.endpoint == AppwriteConfig.defaultEndpoint &&
      config.projectId == AppwriteConfig.defaultProjectId;

  static SyncOwnerKey ownerFor(AppwriteConfig config, String userId) {
    if (!config.isReady) {
      throw ArgumentError(
        'A sync owner requires a valid backend configuration.',
      );
    }
    if (isLegacyCloud(config)) return SyncOwnerKey.user(userId);
    final digest = sha256
        .convert(
          utf8.encode(jsonEncode(<String>[config.endpoint, config.projectId])),
        )
        .toString();
    return SyncOwnerKey.user(userId, backendId: digest);
  }
}
