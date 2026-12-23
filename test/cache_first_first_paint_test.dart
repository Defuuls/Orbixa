import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const source = ImageboardSource(
    id: 'fourchan',
    name: '4chan (Read-Only)',
    baseUrl: 'https://a.4cdn.org',
    softwareType: SourceSoftwareType.fourChan,
    pluginId: 'builtin.fourchan',
    supportsArchives: true,
  );
  const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

  Thread threadWithSubject(String id, String subject, {String? comment}) {
    final op = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      postId: id,
      timestamp: DateTime(2026, 12, 14, 12, 0),
      subject: subject,
      commentText: comment ?? subject,
      isOp: true,
    );
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      subject: subject,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op],
    );
  }

  BoardThreadService serviceFor(OrbixaDatabase db, _GatedAdapter adapter) {
    final registry = PluginRegistry()..registerAdapter(adapter);
    return BoardThreadService(
      database: db,
      registry: registry,
      clientFactory: (_, _) => _NoopHttpClient(),
    );
  }

  group('BoardThreadService cache-first streams', () {
    test(
      'watchCatalogWithMeta emits SQLite rows before the live catalog',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final cached = threadWithSubject('100', 'Cached catalog thread');
        db.cacheCatalog([cached]);

        final live = threadWithSubject('200', 'Live catalog thread');
        final adapter = _GatedAdapter(
          catalogThreads: [live],
          hydratedThread: live,
        );
        final service = serviceFor(db, adapter);

        final events = <CachedFetchResult<List<Thread>>>[];
        final done = Completer<void>();
        final sub = service
            .watchCatalogWithMeta(source, board)
            .listen(
              events.add,
              onError: done.completeError,
              onDone: done.complete,
            );
        addTearDown(sub.cancel);

        await Future<void>.delayed(Duration.zero);
        expect(events, isNotEmpty);
        expect(events.first.isFromCache, isTrue);
        expect(events.first.isRevalidating, isTrue);
        expect(events.first.data.single.subject, 'Cached catalog thread');
        expect(adapter.catalogCalls, 1);

        adapter.release();
        await done.future;
        expect(events, hasLength(2));
        expect(events.last.isFromCache, isFalse);
        expect(events.last.data.single.subject, 'Live catalog thread');
      },
    );

    test('watchThreadWithMeta still throws 404 after painting cache', () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final cached = threadWithSubject('300', 'Cached pruned thread');
      db.cacheThread(cached);

      final adapter = _GatedAdapter(
        catalogThreads: [cached],
        hydratedThread: cached,
      )..nextError = const PluginException('Not found', statusCode: 404);
      final service = serviceFor(db, adapter);

      final events = <CachedFetchResult<Thread>>[];
      Object? error;
      final done = Completer<void>();
      service
          .watchThreadWithMeta(source, board, '300')
          .listen(
            events.add,
            onError: (Object e) {
              error = e;
              if (!done.isCompleted) done.complete();
            },
            onDone: () {
              if (!done.isCompleted) done.complete();
            },
            cancelOnError: true,
          );

      adapter.release();
      await done.future;
      expect(events, isNotEmpty);
      expect(events.first.isRevalidating, isTrue);
      expect(events.first.data.subject, 'Cached pruned thread');
      expect(
        error,
        isA<PluginException>().having((e) => e.statusCode, 'status', 404),
      );
    });

    test('offline catalog and thread reads stay cache-only', () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final cached = threadWithSubject('400', 'Offline catalog thread');
      db.cacheCatalog([cached]);
      db.cacheThread(cached);

      final adapter = _GatedAdapter(
        catalogThreads: [threadWithSubject('401', 'Should not load')],
        hydratedThread: threadWithSubject('401', 'Should not load'),
      );
      final service = serviceFor(db, adapter);

      final catalog = await service.loadCatalogWithMeta(
        source,
        board,
        offlineOnly: true,
      );
      expect(catalog.isFromCache, isTrue);
      expect(catalog.isRevalidating, isFalse);
      expect(catalog.data.single.subject, 'Offline catalog thread');

      final thread = await service.loadThreadWithMeta(
        source,
        board,
        '400',
        offlineOnly: true,
      );
      expect(thread.isFromCache, isTrue);
      expect(adapter.catalogCalls, 0);
      expect(adapter.threadCalls, 0);
    });

    test(
      'security-blocked catalog does not fall back to a silent cache',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        db.cacheCatalog([threadWithSubject('500', 'Cached blocked catalog')]);
        final adapter = _GatedAdapter(
          catalogThreads: const [],
          hydratedThread: threadWithSubject('500', 'Cached blocked catalog'),
        )..nextError = const PluginSecurityException('Blocked private IP');
        adapter.release();
        final service = serviceFor(db, adapter);

        await expectLater(
          service.loadCatalogWithMeta(source, board),
          throwsA(isA<PluginSecurityException>()),
        );
      },
    );
  });

  group('CatalogPane and ThreadPane cache-first first paint', () {
    testWidgets(
      'CatalogPane paints cached threads while the live catalog is still loading',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        db.cacheCatalog([
          threadWithSubject('600', 'Cached first paint thread'),
        ]);

        final live = threadWithSubject('601', 'Live replacement thread');
        final adapter = _GatedAdapter(
          catalogThreads: [live],
          hydratedThread: live,
        );
        final service = serviceFor(db, adapter);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            boardThreadServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);
        container.read(selectedBoardProvider.notifier).state = board;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SelectedCatalogPane()),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Cached first paint thread'), findsWidgets);
        expect(find.text('Live replacement thread'), findsNothing);
        expect(find.byType(CircularProgressIndicator), findsNothing);
        expect(
          find.textContaining('Showing cached catalog as of'),
          findsOneWidget,
        );
        expect(find.textContaining('checking for updates'), findsOneWidget);

        adapter.release();
        await tester.pumpAndSettle();

        expect(find.text('Live replacement thread'), findsWidgets);
        expect(find.text('Cached first paint thread'), findsNothing);
        expect(
          find.textContaining('Showing cached catalog as of'),
          findsNothing,
        );
      },
    );

    testWidgets(
      'ThreadPane shows recovery after a cached thread 404s instead of staying stale',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        final cached = threadWithSubject(
          '700',
          'Cached pruned thread',
          comment: 'Stale cached body',
        );
        db.cacheThread(cached);

        final adapter = _GatedAdapter(
          catalogThreads: [cached],
          hydratedThread: cached,
        )..nextError = const PluginException('Not found', statusCode: 404);
        final service = serviceFor(db, adapter);
        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            boardThreadServiceProvider.overrideWithValue(service),
          ],
        );
        addTearDown(container.dispose);
        container.read(selectedThreadSummaryProvider.notifier).state = cached;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SelectedThreadPane()),
            ),
          ),
        );
        await tester.pump();

        expect(find.text('Stale cached body'), findsOneWidget);
        expect(find.byType(CircularProgressIndicator), findsNothing);

        adapter.release();
        await tester.pumpAndSettle();

        expect(find.text('Thread expired or pruned'), findsOneWidget);
        expect(find.text('Open Cached Copy'), findsOneWidget);
        expect(find.text('Stale cached body'), findsNothing);
      },
    );
  });
}

class _NoopHttpClient implements PluginHttpClient {
  @override
  Future<PluginHttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
    Duration? timeout,
  }) {
    throw UnimplementedError();
  }

  @override
  Future<PluginHttpResponse> head(
    Uri uri, {
    Map<String, String>? headers,
    Duration? timeout,
  }) {
    throw UnimplementedError();
  }
}

class _GatedAdapter extends ImageboardAdapter {
  _GatedAdapter({required this.catalogThreads, required this.hydratedThread});

  final List<Thread> catalogThreads;
  final Thread hydratedThread;
  final Completer<void> _gate = Completer<void>();
  Object? nextError;
  int catalogCalls = 0;
  int threadCalls = 0;

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  Future<void> _awaitGate() async {
    await _gate.future;
    final error = nextError;
    if (error != null) throw error;
  }

  @override
  Plugin get metadata => const Plugin(
    id: 'builtin.fourchan',
    name: 'Gated Test Adapter',
    version: '1.0.0',
    description: 'Fake adapter for cache-first tests',
    softwareType: SourceSoftwareType.fourChan,
    supportedDomains: ['4cdn.org'],
    capabilities: <PluginCapability>{},
  );

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async => const SourceProbeResult(
    isCompatible: true,
    healthState: SourceHealthState.operational,
  );

  @override
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  ) async {
    await _awaitGate();
    return const [Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech')];
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    catalogCalls += 1;
    await _awaitGate();
    return catalogThreads;
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    await _awaitGate();
    return BoardPage(
      pageNumber: page,
      threads: catalogThreads,
      hasNextPage: false,
    );
  }

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    threadCalls += 1;
    await _awaitGate();
    return hydratedThread;
  }
}
