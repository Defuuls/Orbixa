import 'dart:convert';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import '../core/networking/app_http_client.dart';
import '../plugins/registry/plugin_registry.dart';
import 'download_service.dart';

/// Manages local immutable thread snapshots, complete archives, and external archive lookups.
class ArchiveService {
  ArchiveService({
    required OrbixaDatabase database,
    required PluginRegistry registry,
    DownloadService? downloadService,
    MediaInspector mediaInspector = const MediaInspector(),
  }) : _db = database,
       _registry = registry,
       _downloads = downloadService,
       _media = mediaInspector;

  final OrbixaDatabase _db;
  final PluginRegistry _registry;
  final DownloadService? _downloads;
  final MediaInspector _media;

  List<ArchiveSnapshot> getLocalSnapshots() => _db.getArchiveSnapshots();

  void deleteSnapshot(String snapshotId) =>
      _db.deleteArchiveSnapshot(snapshotId);

  /// Preserves a new immutable snapshot of [thread].
  ///
  /// Previous snapshots are never overwritten (Section 8).
  Future<ArchiveSnapshot> preserveThread(
    Thread thread, {
    ArchivePreservationMode mode = ArchivePreservationMode.threadSnapshot,
    bool skipHeavyVideos = false,
    String? filenameTemplate,
    String? customRoot,
    void Function(int completed, int total)? onProgress,
  }) async {
    final now = DateTime.now();
    final posts = thread.posts.isNotEmpty ? thread.posts : [thread.opPost];
    final targetAttachments = <Attachment>[];
    for (final post in posts) {
      for (final att in post.attachments) {
        if (skipHeavyVideos &&
            att.mediaKind == MediaKind.video &&
            (att.fileSizeBytes == 0 || att.fileSizeBytes > 5 * 1024 * 1024)) {
          continue;
        }
        targetAttachments.add(att);
      }
    }
    final attachmentCount = targetAttachments.length;

    if (mode == ArchivePreservationMode.completeLocalArchive &&
        _downloads != null) {
      var completed = 0;
      onProgress?.call(0, attachmentCount);
      for (final att in targetAttachments) {
        final queued = _downloads.enqueue(
          att,
          filenameTemplate: filenameTemplate,
          customRoot: customRoot,
        );
        await _downloads.processDownload(queued);
        completed += 1;
        onProgress?.call(completed, attachmentCount);
      }
    }

    final manifestPayload = jsonEncode(
      posts
          .map(
            (p) => {
              'scopedId': p.scopedId,
              'comment': p.commentText,
              'attachments': p.attachments.map((a) => a.attachmentId).toList(),
            },
          )
          .toList(),
    );
    final manifestHash = _media.sha256Hex(utf8.encode(manifestPayload));

    final snapshot = ArchiveSnapshot(
      snapshotId:
          'snap:${thread.sourceId}:${thread.boardId}:${thread.threadId}:${now.microsecondsSinceEpoch}',
      sourceId: thread.sourceId,
      boardId: thread.boardId,
      threadId: thread.threadId,
      capturedAt: now,
      mode: mode,
      postCount: posts.length,
      attachmentCount: attachmentCount,
      sha256Manifest: manifestHash,
      title: thread.displayTitle,
      posts: posts,
    );

    _db.insertArchiveSnapshot(snapshot);
    return snapshot;
  }

  /// Queries external archive plugins for a historical thread snapshot.
  Future<ArchiveSnapshot?> lookupExternalThread({
    required Archive archive,
    required String pluginId,
    required String sourceId,
    required String boardId,
    required String threadId,
    PluginHttpClient? client,
  }) async {
    final adapter = _registry.getArchiveAdapter(pluginId);
    if (adapter == null) return null;
    final httpClient =
        client ??
        AppPluginHttpClient(
          plugin: adapter.metadata,
          sourceBaseUrl: archive.baseUrl,
        );
    final snapshot = await adapter.lookupThread(
      archive,
      sourceId,
      boardId,
      threadId,
      httpClient,
    );
    if (snapshot != null) {
      _db.insertArchiveSnapshot(snapshot);
    }
    return snapshot;
  }

  /// Exports a snapshot as portable JSON for backup/sharing.
  String exportSnapshotJson(ArchiveSnapshot snapshot) {
    return const JsonEncoder.withIndent('  ').convert({
      'snapshotId': snapshot.snapshotId,
      'sourceId': snapshot.sourceId,
      'boardId': snapshot.boardId,
      'threadId': snapshot.threadId,
      'capturedAt': snapshot.capturedAt.toIso8601String(),
      'mode': snapshot.mode.name,
      'title': snapshot.title,
      'sha256Manifest': snapshot.sha256Manifest,
      'posts': snapshot.posts
          .map(
            (p) => {
              'postId': p.postId,
              'author': p.author,
              'subject': p.subject,
              'timestamp': p.timestamp.toIso8601String(),
              'commentText': p.commentText,
            },
          )
          .toList(),
    });
  }

  /// Imports a portable JSON snapshot into the local immutable archive store.
  ArchiveSnapshot importSnapshotJson(String rawJson) {
    final map = jsonDecode(rawJson) as Map<String, dynamic>;
    final sourceId = map['sourceId'] as String;
    final boardId = map['boardId'] as String;
    final threadId = map['threadId'] as String;
    final rawPosts = (map['posts'] as List?) ?? const [];
    final posts = rawPosts.map((item) {
      final pm = item as Map<String, dynamic>;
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
        isOp: postId == threadId,
      );
    }).toList();

    final snapshot = ArchiveSnapshot(
      snapshotId:
          'import:$sourceId:$boardId:$threadId:${DateTime.now().microsecondsSinceEpoch}',
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      capturedAt: DateTime.now(),
      mode: ArchivePreservationMode.threadSnapshot,
      postCount: posts.length,
      attachmentCount: 0,
      sha256Manifest: map['sha256Manifest'] as String?,
      title: (map['title'] as String?) ?? 'Imported Thread #$threadId',
      posts: posts,
    );
    _db.insertArchiveSnapshot(snapshot);
    return snapshot;
  }
}
