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

  test(
    'OrbixaDatabase.openFile enables WAL mode and skips unchanged posts on re-index',
    () async {
      final tmp = await Directory.systemTemp.createTemp('orbixa_db_wal_test_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final dbPath = '${tmp.path}/orbixa.sqlite';
      final db = OrbixaDatabase.openFile(dbPath);
      addTearDown(db.close);

      expect(db.journalMode, 'wal');

      final posts = List.generate(
        100,
        (i) => Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '${500 + i}',
          timestamp: DateTime(2026, 12, 14).add(Duration(seconds: i)),
          author: 'Anonymous',
          subject: i == 0 ? 'WAL Thread' : null,
          commentText: 'Post number $i about SQLite transactions',
          isOp: i == 0,
        ),
      );

      expect(db.indexPosts(posts), 100);
      expect(db.searchPosts('transactions'), hasLength(50)); // default limit 50

      // Re-indexing identical posts should skip all writes.
      expect(db.indexPosts(posts), 0);

      // Updating one post and adding one new post writes exactly 2 posts.
      final updated = [
        ...posts.take(99),
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '599',
          timestamp: DateTime(2026, 12, 14).add(const Duration(seconds: 99)),
          author: 'Anonymous',
          commentText: 'Updated nebula comment',
          isOp: false,
        ),
        Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          postId: '600',
          timestamp: DateTime(2026, 12, 14).add(const Duration(seconds: 100)),
          author: 'Anonymous',
          commentText: 'Brand new comet reply',
          isOp: false,
        ),
      ];
      expect(db.indexPosts(updated), 2);
      expect(db.searchPosts('nebula'), hasLength(1));
      expect(db.searchPosts('comet'), hasLength(1));
    },
  );

  test(
    'ArchiveService.deleteSnapshot persists deletion in SQLite across reloads',
    () async {
      final tmp = await Directory.systemTemp.createTemp('orbixa_snap_del_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final dbPath = '${tmp.path}/orbixa.sqlite';
      final db = OrbixaDatabase.openFile(dbPath);
      final archiveSvc = ArchiveService(
        database: db,
        registry: PluginRegistry(),
      );

      final op = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '77',
        postId: '77',
        timestamp: DateTime(2026, 12, 14),
        subject: 'Deletable Snapshot',
        commentText: 'Will be deleted',
        isOp: true,
      );
      final thread = Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '77',
        opPost: op,
        subject: 'Deletable Snapshot',
        posts: [op],
      );

      final snap = await archiveSvc.preserveThread(thread);
      expect(archiveSvc.getLocalSnapshots(), hasLength(1));

      archiveSvc.deleteSnapshot(snap.snapshotId);
      expect(archiveSvc.getLocalSnapshots(), isEmpty);
      db.close();

      // Reopen SQLite file to verify deletion persisted.
      final reopened = OrbixaDatabase.openFile(dbPath);
      addTearDown(reopened.close);
      expect(reopened.getArchiveSnapshots(), isEmpty);
    },
  );

  test(
    'OrbixaDatabase.pruneOldCachedData removes expired posts but preserves favorites and snapshots',
    () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final now = DateTime(2026, 12, 14);
      final oldTime = now.subtract(const Duration(days: 45));
      final recentTime = now.subtract(const Duration(days: 5));

      final expiredPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        timestamp: oldTime,
        commentText: 'Old unfavored post',
        isOp: true,
      );
      final favoritedOldPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '2',
        postId: '2',
        timestamp: oldTime,
        commentText: 'Old favorited post',
        isOp: true,
      );
      final recentPost = Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '3',
        postId: '3',
        timestamp: recentTime,
        commentText: 'Recent post',
        isOp: true,
      );

      db.cacheThread(
        Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          opPost: expiredPost,
          lastModified: oldTime,
          posts: [expiredPost],
        ),
      );
      db.cacheThread(
        Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '2',
          opPost: favoritedOldPost,
          lastModified: oldTime,
          posts: [favoritedOldPost],
        ),
      );
      db.cacheThread(
        Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '3',
          opPost: recentPost,
          lastModified: recentTime,
          posts: [recentPost],
        ),
      );
      db.upsertFavorite(
        Favorite(
          id: 'fourchan:g:2',
          kind: FavoriteKind.thread,
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '2',
          title: 'Fav Thread',
          createdAt: oldTime,
        ),
      );

      final pruned = db.pruneOldCachedData(
        retention: const Duration(days: 30),
        now: now,
      );
      expect(pruned, 1);
      expect(db.getCachedThread('fourchan', 'g', '1'), isNull);
      expect(db.getCachedThread('fourchan', 'g', '2'), isNotNull);
      expect(db.getCachedThread('fourchan', 'g', '3'), isNotNull);
      expect(db.searchPosts('unfavored'), isEmpty);
      expect(db.searchPosts('favorited'), hasLength(1));
    },
  );
}
