import 'dart:convert';

import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Exports and imports a portable JSON vault containing favorites,
/// archive snapshots, and app preferences for cross-device migration.
class VaultService {
  const VaultService();

  static const int currentVaultVersion = 1;

  /// Suggested filename for a Portable Vault JSON export (UTC stamp).
  static String suggestedExportFilename([DateTime? at]) {
    final stamp = (at ?? DateTime.now().toUtc())
        .toIso8601String()
        .replaceAll(':', '-')
        .replaceAll('.', '-');
    return 'orbixa-vault-$stamp.json';
  }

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
    final decoded = jsonDecode(rawJson);
    if (decoded is! Map) {
      throw const FormatException('Vault JSON must be an object');
    }
    final map = Map<String, dynamic>.from(decoded);
    var prefsRestored = 0;
    if (prefs != null && map['preferences'] is Map) {
      final prefMap = Map<String, dynamic>.from(map['preferences'] as Map);
      for (final entry in prefMap.entries) {
        // Mirror export: only restore Orbixa-owned keys so a malicious vault
        // cannot inject arbitrary SharedPreferences entries (proxy, paths, etc.).
        if (!entry.key.startsWith('orbixa_')) {
          continue;
        }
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
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final id = item['id']?.toString();
        final sourceId = item['sourceId']?.toString();
        final boardId = item['boardId']?.toString();
        if (id == null ||
            id.isEmpty ||
            sourceId == null ||
            sourceId.isEmpty ||
            boardId == null ||
            boardId.isEmpty) {
          continue;
        }
        final kindName = item['kind'] as String? ?? 'thread';
        final kind = FavoriteKind.values.firstWhere(
          (k) => k.name == kindName,
          orElse: () => FavoriteKind.thread,
        );
        database.upsertFavorite(
          Favorite(
            id: id,
            kind: kind,
            sourceId: sourceId,
            boardId: boardId,
            threadId: item['threadId']?.toString(),
            postId: item['postId']?.toString(),
            title: item['title']?.toString() ?? '',
            subtitle: item['subtitle']?.toString() ?? '',
            thumbnailUrl: item['thumbnailUrl']?.toString(),
            createdAt:
                DateTime.tryParse(item['createdAt']?.toString() ?? '') ??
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
        if (raw is! Map) continue;
        final item = Map<String, dynamic>.from(raw);
        final snapId = item['snapshotId']?.toString();
        if (snapId == null || snapId.isEmpty || existingIds.contains(snapId)) {
          continue;
        }
        final sourceId = item['sourceId']?.toString();
        final boardId = item['boardId']?.toString();
        final threadId = item['threadId']?.toString();
        if (sourceId == null ||
            sourceId.isEmpty ||
            boardId == null ||
            boardId.isEmpty ||
            threadId == null ||
            threadId.isEmpty) {
          continue;
        }
        final rawPosts = item['posts'] is List
            ? item['posts'] as List
            : const [];
        final posts = rawPosts
            .whereType<Map>()
            .map((pm) {
              final post = Map<String, dynamic>.from(pm);
              final postId = post['postId']?.toString();
              if (postId == null || postId.isEmpty) return null;
              return Post(
                sourceId: sourceId,
                boardId: boardId,
                threadId: threadId,
                postId: postId,
                timestamp:
                    DateTime.tryParse(post['timestamp']?.toString() ?? '') ??
                    DateTime.now(),
                author: post['author']?.toString() ?? 'Anonymous',
                subject: post['subject']?.toString(),
                commentText: post['commentText']?.toString() ?? '',
                isOp: post['isOp'] == true || postId == threadId,
              );
            })
            .whereType<Post>()
            .toList();
        database.insertArchiveSnapshot(
          ArchiveSnapshot(
            snapshotId: snapId,
            sourceId: sourceId,
            boardId: boardId,
            threadId: threadId,
            capturedAt:
                DateTime.tryParse(item['capturedAt']?.toString() ?? '') ??
                DateTime.now(),
            mode: ArchivePreservationMode.values.firstWhere(
              (m) => m.name == (item['mode']?.toString() ?? 'threadSnapshot'),
              orElse: () => ArchivePreservationMode.threadSnapshot,
            ),
            postCount: posts.length,
            attachmentCount: 0,
            sha256Manifest: item['sha256Manifest']?.toString(),
            title: item['title']?.toString() ?? 'Thread #$threadId',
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
