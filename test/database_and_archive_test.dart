import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/archive_service.dart';
import 'package:orbixa/services/download_service.dart';

void main() {
  test(
    'OrbixaDatabase indexes posts into FTS5 and supports full-text search',
    () {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      db.indexPosts([
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '100',
          postId: '100',
          timestamp: DateTime(2026, 12, 12),
          author: 'Alice',
          subject: 'Celestial Navigation',
          commentText:
              'Building a modular Flutter imageboard reader with SQLite FTS5.',
          isOp: true,
        ),
      ]);

      final hits = db.searchPosts('Celestial');
      expect(hits, hasLength(1));
      expect(hits.first.postId, '100');
      expect(hits.first.author, 'Alice');
    },
  );

  test('DownloadService persists queue across restarts', () {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    final svc = DownloadService(
      database: db,
      downloadsDirectory: '/tmp/orbixa_test_dl',
    );

    const att = Attachment(
      attachmentId: 'att1',
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '100',
      postId: '101',
      filename: 'diagram',
      extension: 'png',
      mimeType: 'image/png',
      mediaUrl: 'https://i.4cdn.org/g/123.png',
    );

    final queued = svc.enqueue(att);
    expect(queued.status, DownloadStatus.queued);

    // Simulate app restart with a new DownloadService instance sharing the DB
    final recoveredSvc = DownloadService(
      database: db,
      downloadsDirectory: '/tmp/orbixa_test_dl',
    );
    final queue = recoveredSvc.getQueue();
    expect(queue, hasLength(1));
    expect(queue.first.filename, 'diagram.png');
  });

  test(
    'ArchiveService creates immutable snapshots and never overwrites previous ones',
    () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final archiveSvc = ArchiveService(
        database: db,
        registry: PluginRegistry(),
      );

      final op = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '42',
        postId: '42',
        timestamp: DateTime(2026, 12, 12),
        subject: 'Snapshot Test',
        commentText: 'First version',
        isOp: true,
      );
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '42',
        opPost: op,
        subject: 'Snapshot Test',
        posts: [op],
      );

      final snap1 = await archiveSvc.preserveThread(thread);
      final snap2 = await archiveSvc.preserveThread(thread);

      expect(snap1.snapshotId, isNot(snap2.snapshotId));
      expect(db.getArchiveSnapshots(), hasLength(2));

      final exported = archiveSvc.exportSnapshotJson(snap1);
      final imported = archiveSvc.importSnapshotJson(exported);
      expect(imported.threadId, '42');
      expect(db.getArchiveSnapshots(), hasLength(3));
    },
  );

  test('DiskMediaCache enforces maxBytes via LRU eviction', () async {
    final tmp = await Directory.systemTemp.createTemp('orbixa_cache_test_');
    addTearDown(() async {
      if (await tmp.exists()) await tmp.delete(recursive: true);
    });

    final cache = DiskMediaCache(cacheDirectory: tmp.path, maxBytes: 10);
    await cache.putBytes('https://example.com/1.png', [1, 2, 3, 4, 5, 6]);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await cache.putBytes('https://example.com/2.png', [1, 2, 3, 4, 5, 6]);

    expect(await cache.currentSizeBytes(), lessThanOrEqualTo(10));
    expect(await cache.getFile('https://example.com/2.png'), isNotNull);
  });
}
