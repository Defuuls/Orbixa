import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/core/networking/http_coordinator.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/catalogs/catalog_prefetch.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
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

  Attachment opAttachment({
    required String threadId,
    String? thumbnailUrl,
    String? mediaUrl,
  }) {
    return Attachment(
      attachmentId: 'att-$threadId',
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      postId: threadId,
      filename: 'pic',
      extension: 'jpg',
      mimeType: 'image/jpeg',
      mediaUrl: mediaUrl ?? 'https://i.4cdn.org/g/$threadId.jpg',
      thumbnailUrl: thumbnailUrl ?? 'https://i.4cdn.org/g/${threadId}s.jpg',
      mediaKind: MediaKind.image,
    );
  }

  Thread catalogThread(
    String id,
    String subject, {
    int replyCount = 2,
    bool withAttachment = false,
  }) {
    final op = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      postId: id,
      timestamp: DateTime(2026, 12, 14, 12, 0),
      subject: subject,
      commentText: subject,
      isOp: true,
      attachments: withAttachment ? [opAttachment(threadId: id)] : const [],
    );
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      subject: subject,
      replyCount: replyCount,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op],
    );
  }

  Thread hydratedThread(String id, String subject) {
    final op = catalogThread(id, subject).opPost;
    final reply = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      postId: '${id}1',
      timestamp: DateTime(2026, 12, 14, 12, 1),
      commentText: 'reply',
    );
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      subject: subject,
      replyCount: 1,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op, reply],
    );
  }

  BoardThreadService serviceFor(OrbixaDatabase db, _PrefetchAdapter adapter) {
    final registry = PluginRegistry()..registerAdapter(adapter);
    return BoardThreadService(
      database: db,
      registry: registry,
      clientFactory: (_, _) => _NoopHttpClient(),
    );
  }

  group('catalog prefetch helpers', () {
    test('treats catalog OP-only rows as not hydrated', () {
      expect(
        catalogThreadCacheLooksHydrated(catalogThread('1', 'Alpha')),
        isFalse,
      );
      expect(
        catalogThreadCacheLooksHydrated(hydratedThread('1', 'Alpha')),
        isTrue,
      );
      expect(
        catalogThreadCacheLooksHydrated(
          catalogThread('2', 'No replies', replyCount: 0),
        ),
        isTrue,
      );
    });

    test('returns the OP thumbnail and never the original media URL', () {
      final thread = catalogThread('9', 'Thumb', withAttachment: true);
      expect(catalogOpThumbnailUrl(thread), 'https://i.4cdn.org/g/9s.jpg');
      expect(
        catalogOpThumbnailUrl(thread),
        isNot(thread.opPost.attachments.first.mediaUrl),
      );
      expect(catalogOpThumbnailUrl(catalogThread('8', 'Text only')), isNull);
    });
  });

  group('BoardThreadService.prefetchThread', () {
    test('writes SQLite without recording browsing history', () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      db.cacheCatalog([catalogThread('100', 'Catalog OP')]);

      final live = hydratedThread('100', 'Hydrated');
      final adapter = _PrefetchAdapter(hydratedById: {'100': live});
      final service = serviceFor(db, adapter);

      final warmed = await service.prefetchThread(source, board, '100');
      expect(adapter.threadCalls, 1);
      expect(warmed?.posts, hasLength(2));
      expect(db.getCachedThread('fourchan', 'g', '100')?.posts, hasLength(2));
      expect(db.getHistory(), isEmpty);
    });

    test(
      'skips the adapter when a hydrated thread is already cached',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);
        db.cacheThread(hydratedThread('200', 'Already warm'));

        final adapter = _PrefetchAdapter(
          hydratedById: {'200': hydratedThread('200', 'Live')},
        );
        final service = serviceFor(db, adapter);

        final warmed = await service.prefetchThread(source, board, '200');
        expect(adapter.threadCalls, 0);
        expect(warmed?.subject, 'Already warm');
        expect(db.getHistory(), isEmpty);
      },
    );

    test('offline prefetch does not call the adapter', () async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      db.cacheCatalog([catalogThread('300', 'Offline OP')]);

      final adapter = _PrefetchAdapter(
        hydratedById: {'300': hydratedThread('300', 'Should not load')},
      );
      final service = serviceFor(db, adapter);

      final warmed = await service.prefetchThread(
        source,
        board,
        '300',
        offlineOnly: true,
      );
      expect(adapter.threadCalls, 0);
      expect(warmed?.posts, hasLength(1));
    });
  });

  group('CatalogPrefetchController', () {
    test('waits for the intent delay before prefetching', () async {
      final started = <String>[];
      final controller = CatalogPrefetchController(
        onPrefetch: (thread) async => started.add(thread.threadId),
      );
      addTearDown(controller.dispose);
      final thread = catalogThread('1', 'Alpha');

      controller.arm(thread);
      await Future<void>.delayed(const Duration(milliseconds: 40));
      expect(started, isEmpty);

      await Future<void>.delayed(kCatalogPrefetchIntentDelay);
      await Future<void>.delayed(Duration.zero);
      expect(started, ['1']);
    });

    test('cancels when the pointer leaves before the intent delay', () async {
      final started = <String>[];
      final controller = CatalogPrefetchController(
        onPrefetch: (thread) async => started.add(thread.threadId),
      );
      addTearDown(controller.dispose);
      final thread = catalogThread('1', 'Alpha');

      controller.arm(thread);
      controller.disarm(thread);
      await Future<void>.delayed(
        kCatalogPrefetchIntentDelay + const Duration(milliseconds: 40),
      );
      expect(started, isEmpty);
    });

    test(
      'keeps one in-flight prefetch and then runs the latest intent',
      () async {
        final started = <String>[];
        final release = Completer<void>();
        final controller = CatalogPrefetchController(
          onPrefetch: (thread) async {
            started.add(thread.threadId);
            if (thread.threadId == '1') {
              await release.future;
            }
          },
        );
        addTearDown(controller.dispose);
        final first = catalogThread('1', 'Alpha');
        final second = catalogThread('2', 'Bravo');

        controller.arm(first);
        await Future<void>.delayed(
          kCatalogPrefetchIntentDelay + const Duration(milliseconds: 20),
        );
        expect(started, ['1']);
        expect(controller.isInFlight, isTrue);

        controller.disarm(first);
        controller.arm(second);
        await Future<void>.delayed(
          kCatalogPrefetchIntentDelay + const Duration(milliseconds: 20),
        );
        expect(started, ['1']);

        release.complete();
        await Future<void>.delayed(const Duration(milliseconds: 20));
        expect(started, ['1', '2']);
      },
    );
  });

  group('HttpCoordinator catalog prefetch bounds', () {
    test('keeps 4chan API hosts at 1 req/s and leaves thumbs unthrottled', () {
      final coordinator = OrbixaHttpCoordinator();
      expect(OrbixaHttpCoordinator.isFourChanApiHost('a.4cdn.org'), isTrue);
      expect(
        coordinator.minIntervalForHost('a.4cdn.org'),
        OrbixaHttpCoordinator.fourChanApiMinInterval,
      );
      expect(coordinator.minIntervalForHost('i.4cdn.org'), Duration.zero);
    });
  });

  group('OrbixaCachedImage.prefetchThumbnail', () {
    test('skips unsafe URLs without throwing', () async {
      final cache = DiskMediaCache(cacheDirectory: '/tmp/orbixa-prefetch-test');
      await OrbixaCachedImage.prefetchThumbnail(
        url: 'http://127.0.0.1/secret.jpg',
        cache: cache,
      );
      await OrbixaCachedImage.prefetchThumbnail(url: '', cache: cache);
    });
  });

  group('CatalogPane hover and focus prefetch', () {
    Future<ProviderContainer> pumpCatalog(
      WidgetTester tester, {
      required List<Thread> threads,
      required BoardThreadService service,
      required OrbixaDatabase db,
    }) async {
      SharedPreferences.setMockInitialValues({});
      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          catalogProvider.overrideWith((_, _) async => threads),
          boardThreadServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedBoardProvider.notifier).state = board;

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: SelectedCatalogPane())),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      return container;
    }

    testWidgets('pointer hover prefetches one thread after the intent delay', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final threads = [
        catalogThread('1', 'Alpha card'),
        catalogThread('2', 'Bravo card'),
      ];
      db.cacheCatalog(threads);
      final adapter = _PrefetchAdapter(
        hydratedById: {
          '1': hydratedThread('1', 'Alpha card'),
          '2': hydratedThread('2', 'Bravo card'),
        },
      );
      final service = serviceFor(db, adapter);
      await pumpCatalog(tester, threads: threads, service: service, db: db);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(
          find.byKey(const ValueKey<String>('catalog_prefetch_fourchan:g:1')),
        ),
      );
      await tester.pump();
      expect(adapter.threadCalls, 0);

      await tester.pump(kCatalogPrefetchIntentDelay);
      await tester.pump();
      expect(adapter.threadCalls, 1);
      expect(adapter.requestedIds, ['1']);
      expect(db.getHistory(), isEmpty);
      expect(db.getCachedThread('fourchan', 'g', '1')?.posts, hasLength(2));
    });

    testWidgets('leaving before the intent delay does not prefetch', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final threads = [catalogThread('1', 'Alpha card')];
      db.cacheCatalog(threads);
      final adapter = _PrefetchAdapter(
        hydratedById: {'1': hydratedThread('1', 'Alpha card')},
      );
      final service = serviceFor(db, adapter);
      await pumpCatalog(tester, threads: threads, service: service, db: db);

      final gesture = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await gesture.addPointer(location: Offset.zero);
      addTearDown(gesture.removePointer);
      await tester.pump();
      await gesture.moveTo(
        tester.getCenter(
          find.byKey(const ValueKey<String>('catalog_prefetch_fourchan:g:1')),
        ),
      );
      await tester.pump();
      await gesture.moveTo(Offset.zero);
      await tester.pump();
      await tester.pump(
        kCatalogPrefetchIntentDelay + const Duration(milliseconds: 40),
      );
      expect(adapter.threadCalls, 0);
    });

    testWidgets('keyboard focus prefetches the focused catalog card', (
      tester,
    ) async {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final threads = [catalogThread('1', 'Alpha card')];
      db.cacheCatalog(threads);
      final adapter = _PrefetchAdapter(
        hydratedById: {'1': hydratedThread('1', 'Alpha card')},
      );
      final service = serviceFor(db, adapter);
      await pumpCatalog(tester, threads: threads, service: service, db: db);

      final card = find.byKey(
        const ValueKey<String>('catalog_prefetch_fourchan:g:1'),
      );
      final prefetchFocus = tester.widget<Focus>(
        find.descendant(
          of: card,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Focus &&
                widget.focusNode?.debugLabel == 'catalog-prefetch-fourchan:g:1',
          ),
        ),
      );
      prefetchFocus.focusNode!.requestFocus();
      await tester.pump();
      expect(adapter.threadCalls, 0);

      await tester.pump(kCatalogPrefetchIntentDelay);
      await tester.pump();
      expect(adapter.threadCalls, 1);
      expect(adapter.requestedIds, ['1']);
    });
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

class _PrefetchAdapter extends ImageboardAdapter {
  _PrefetchAdapter({required this.hydratedById});

  final Map<String, Thread> hydratedById;
  int threadCalls = 0;
  final List<String> requestedIds = <String>[];

  @override
  Plugin get metadata => const Plugin(
    id: 'builtin.fourchan',
    name: 'Prefetch Test Adapter',
    version: '1.0.0',
    description: 'Fake adapter for catalog prefetch tests',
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
  ) async => const [Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech')];

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async => hydratedById.values.toList();

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async => BoardPage(
    pageNumber: page,
    threads: hydratedById.values.toList(),
    hasNextPage: false,
  );

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    threadCalls += 1;
    requestedIds.add(threadId);
    final thread = hydratedById[threadId];
    if (thread == null) {
      throw const PluginException('Not found', statusCode: 404);
    }
    return thread;
  }
}
