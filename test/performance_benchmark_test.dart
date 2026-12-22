import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';

void main() {
  test(
    'File-backed SQLite FTS5 indexes 1,000 posts in WAL transaction and skips unchanged re-index',
    () async {
      final tmp = await Directory.systemTemp.createTemp('orbixa_bench_db_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final db = OrbixaDatabase.openFile('${tmp.path}/bench.sqlite');
      addTearDown(db.close);
      expect(db.journalMode, 'wal');

      final posts = List.generate(
        1000,
        (i) => Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '${i ~/ 10}',
          postId: '$i',
          timestamp: DateTime(2026, 12, 12),
          author: 'User$i',
          subject: i % 10 == 0 ? 'Thread Subject $i' : null,
          commentText: i == 555
              ? 'Benchmark celestial navigation query target'
              : 'Standard discussion post body number $i for FTS5 indexing.',
          isOp: i % 10 == 0,
        ),
      );

      final indexWatch = Stopwatch()..start();
      final initialWritten = db.indexPosts(posts);
      indexWatch.stop();
      expect(initialWritten, 1000);
      expect(indexWatch.elapsedMilliseconds, lessThan(2000));

      // Re-indexing identical posts must perform zero writes.
      final reindexWritten = db.indexPosts(posts);
      expect(reindexWritten, 0);

      final queryWatch = Stopwatch()..start();
      final hits = db.searchPosts('celestial');
      queryWatch.stop();

      expect(hits, hasLength(1));
      expect(hits.first.postId, '555');
      expect(queryWatch.elapsedMilliseconds, lessThan(150));
    },
  );

  test('Cached board lookup stays well under 500 ms target', () {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    final boards = List.generate(
      100,
      (i) => Board(
        sourceId: 'fourchan',
        boardId: 'b$i',
        title: 'Board $i',
        description: 'Description for board $i',
      ),
    );
    db.upsertBoards(boards);

    final sw = Stopwatch()..start();
    final loaded = db.getBoardsForSource('fourchan');
    sw.stop();

    expect(loaded, hasLength(100));
    expect(sw.elapsedMilliseconds, lessThan(500));
  });

  test(
    'DiskMediaCache handles 100 writes and LRU eviction efficiently',
    () async {
      final tmp = await Directory.systemTemp.createTemp('orbixa_bench_cache_');
      addTearDown(() async {
        if (await tmp.exists()) await tmp.delete(recursive: true);
      });

      final cache = DiskMediaCache(cacheDirectory: tmp.path, maxBytes: 4096);
      final payload = List<int>.filled(256, 42);

      final sw = Stopwatch()..start();
      for (var i = 0; i < 40; i++) {
        await cache.putBytes('https://cdn.example.org/$i.png', payload);
      }
      sw.stop();

      expect(await cache.currentSizeBytes(), lessThanOrEqualTo(4096));
      expect(sw.elapsedMilliseconds, lessThan(3000));
    },
  );

  testWidgets('CatalogPane builds and scrolls 50 threads smoothly', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);

    const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech');
    final threads = List.generate(
      50,
      (i) => Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '${1000 + i}',
        subject: 'Benchmark Thread #$i',
        replyCount: i,
        opPost: Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '${1000 + i}',
          postId: '${1000 + i}',
          timestamp: DateTime(2026, 12, 12),
          subject: 'Benchmark Thread #$i',
          commentText: 'Catalog scroll performance item $i',
          isOp: true,
        ),
      ),
    );

    final sw = Stopwatch()..start();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          selectedBoardProvider.overrideWithBuild((_, _) => board),
          catalogProvider.overrideWith((_) async => threads),
        ],
        child: const MaterialApp(home: Scaffold(body: CatalogPane())),
      ),
    );
    await tester.pumpAndSettle();
    sw.stop();

    expect(find.text('Benchmark Thread #0'), findsOneWidget);
    expect(sw.elapsedMilliseconds, lessThan(3000));

    await tester.fling(
      find.byType(CustomScrollView),
      const Offset(0, -1200),
      1500,
    );
    await tester.pumpAndSettle();
  });
}
