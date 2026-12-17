import 'dart:convert';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exports and imports a portable JSON vault containing favorites,
/// archive snapshots, and app preferences for cross-device migration.
class VaultService {
  const VaultService();

  static const int currentVaultVersion = 1;

  String exportVaultJson({
    required OrbixaDatabase database,
    SharedPreferences? prefs,
  }) {
    final favorites = database.getFavorites();
    final snapshots = database.getArchiveSnapshots();

    final prefMap = <String, dynamic>{};
    if (prefs != null) {
      for (final key in prefs.getKeys()) {
        if (key.startsWith('orbixa_')) {
          prefMap[key] = prefs.get(key);
        }
      }
    }

    return const JsonEncoder.withIndent('  ').convert({
      'vaultVersion': currentVaultVersion,
      'exportedAt': DateTime.now().toIso8601String(),
      'preferences': prefMap,
      'favorites': favorites
          .map(
            (f) => {
              'id': f.id,
              'kind': f.kind.name,
              'sourceId': f.sourceId,
              'boardId': f.boardId,
              'threadId': f.threadId,
              'postId': f.postId,
              'title': f.title,
              'subtitle': f.subtitle,
              'thumbnailUrl': f.thumbnailUrl,
              'createdAt': f.createdAt.toIso8601String(),
            },
          )
          .toList(),
      'snapshots': snapshots
          .map(
            (s) => {
              'snapshotId': s.snapshotId,
              'sourceId': s.sourceId,
              'boardId': s.boardId,
              'threadId': s.threadId,
              'capturedAt': s.capturedAt.toIso8601String(),
              'mode': s.mode.name,
              'title': s.title,
              'sha256Manifest': s.sha256Manifest,
              'posts': s.posts
                  .map(
                    (p) => {
                      'postId': p.postId,
                      'author': p.author,
                      'subject': p.subject,
                      'timestamp': p.timestamp.toIso8601String(),
                      'commentText': p.commentText,
                      'isOp': p.isOp,
                    },
                  )
                  .toList(),
            },
          )
          .toList(),
    });
  }

  Future<({int favoritesRestored, int snapshotsRestored, int prefsRestored})>
  importVaultJson(
    String rawJson, {
    required OrbixaDatabase database,
    SharedPreferences? prefs,
  }) async {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    var prefsRestored = 0;
    if (prefs != null && map['preferences'] is Map<String, dynamic>) {
      final prefMap = map['preferences'] as Map<String, dynamic>;
      for (final entry in prefMap.entries) {
        final v = entry.value;
        if (v is bool) {
          await prefs.setBool(entry.key, v);
          prefsRestored++;
        } else if (v is int) {
          await prefs.setInt(entry.key, v);
          prefsRestored++;
        } else if (v is double) {
          await prefs.setDouble(entry.key, v);
          prefsRestored++;
        } else if (v is String) {
          await prefs.setString(entry.key, v);
          prefsRestored++;
        } else if (v is List) {
          await prefs.setStringList(
            entry.key,
            v.map((e) => e.toString()).toList(),
          );
          prefsRestored++;
        }
      }
    }

    var favRestored = 0;
    if (map['favorites'] is List) {
      for (final raw in map['favorites'] as List) {
        if (raw is! Map<String, dynamic>) continue;
        final kindName = raw['kind'] as String? ?? 'thread';
        final kind = FavoriteKind.values.firstWhere(
          (k) => k.name == kindName,
          orElse: () => FavoriteKind.thread,
        );
        database.upsertFavorite(
          Favorite(
            id: raw['id'] as String,
            kind: kind,
            sourceId: raw['sourceId'] as String,
            boardId: raw['boardId'] as String,
            threadId: raw['threadId'] as String?,
            postId: raw['postId'] as String?,
            title: raw['title'] as String? ?? '',
            subtitle: raw['subtitle'] as String? ?? '',
            thumbnailUrl: raw['thumbnailUrl'] as String?,
            createdAt:
                DateTime.tryParse(raw['createdAt'] as String? ?? '') ??
                DateTime.now(),
          ),
        );
        favRestored++;
      }
    }

    var snapRestored = 0;
    if (map['snapshots'] is List) {
      final existingIds = database
          .getArchiveSnapshots()
          .map((s) => s.snapshotId)
          .toSet();
      for (final raw in map['snapshots'] as List) {
        if (raw is! Map<String, dynamic>) continue;
        final snapId = raw['snapshotId'] as String?;
        if (snapId == null || existingIds.contains(snapId)) continue;
        final sourceId = raw['sourceId'] as String;
        final boardId = raw['boardId'] as String;
        final threadId = raw['threadId'] as String;
        final rawPosts = (raw['posts'] as List?) ?? const [];
        final posts = rawPosts.whereType<Map<String, dynamic>>().map((pm) {
          final postId = pm['postId'].toString();
          return Post(
            sourceId: sourceId,
            boardId: boardId,
            threadId: threadId,
            postId: postId,
            timestamp:
                DateTime.tryParse(pm['timestamp'] as String? ?? '') ??
                DateTime.now(),
            author: (pm['author'] as String?) ?? 'Anonymous',
            subject: pm['subject'] as String?,
            commentText: (pm['commentText'] as String?) ?? '',
            isOp: (pm['isOp'] as bool?) ?? (postId == threadId),
          );
        }).toList();
        database.insertArchiveSnapshot(
          ArchiveSnapshot(
            snapshotId: snapId,
            sourceId: sourceId,
            boardId: boardId,
            threadId: threadId,
            capturedAt:
                DateTime.tryParse(raw['capturedAt'] as String? ?? '') ??
                DateTime.now(),
            mode: ArchivePreservationMode.values.firstWhere(
              (m) => m.name == (raw['mode'] as String? ?? 'threadSnapshot'),
              orElse: () => ArchivePreservationMode.threadSnapshot,
            ),
            postCount: posts.length,
            attachmentCount: 0,
            sha256Manifest: raw['sha256Manifest'] as String?,
            title: (raw['title'] as String?) ?? 'Thread #$threadId',
            posts: posts,
          ),
        );
        snapRestored++;
      }
    }

    return (
      favoritesRestored: favRestored,
      snapshotsRestored: snapRestored,
      prefsRestored: prefsRestored,
    );
  }
}
