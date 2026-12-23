import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/core/errors/orbixa_error.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('describeOrbixaError (C3)', () {
    test('maps 404 thread error to non-retryable pruned thread state', () {
      const err = PluginException('Failed to load thread', statusCode: 404);
      final user = describeOrbixaError(err, resource: 'thread');
      expect(user.kind, OrbixaErrorKind.notFound);
      expect(user.title, 'Thread expired or pruned');
      expect(user.canRetry, isFalse);
      expect(user.message, isNot(contains('PluginException')));
    });

    test('maps 429, 503, timeouts, security, and format errors cleanly', () {
      final rateLimit = describeOrbixaError(
        const PluginException('Too many requests', statusCode: 429),
      );
      expect(rateLimit.kind, OrbixaErrorKind.rateLimited);
      expect(rateLimit.canRetry, isTrue);

      final server = describeOrbixaError(
        const PluginException('Bad gateway', statusCode: 503),
      );
      expect(server.kind, OrbixaErrorKind.serverError);
      expect(server.message, contains('503'));

      final timeout = describeOrbixaError(
        DioException(
          requestOptions: RequestOptions(path: '/g/catalog.json'),
          type: DioExceptionType.connectionTimeout,
        ),
      );
      expect(timeout.kind, OrbixaErrorKind.offline);
      expect(timeout.title, 'Connection timed out');

      final socket = describeOrbixaError(
        const SocketException('Failed host lookup'),
      );
      expect(socket.kind, OrbixaErrorKind.offline);

      final blocked = describeOrbixaError(
        const PluginSecurityException('Blocked private IP'),
      );
      expect(blocked.kind, OrbixaErrorKind.securityBlocked);
      expect(blocked.canRetry, isFalse);

      final malformed = describeOrbixaError(
        const FormatException('Unexpected token <'),
      );
      expect(malformed.kind, OrbixaErrorKind.parseError);
    });
  });

  group('SQLite thread & attachment cache + BoardThreadService fallback (A1)', () {
    const source = ImageboardSource(
      id: 'testchan',
      name: 'TestChan',
      baseUrl: 'https://testchan.example',
      softwareType: SourceSoftwareType.fourChan,
      pluginId: 'test.adapter',
      supportsArchives: true,
    );
    const board = Board(
      sourceId: 'testchan',
      boardId: 'g',
      title: 'Technology',
    );

    Thread sampleThread({
      required String id,
      bool isSticky = false,
      DateTime? lastModified,
    }) {
      final op = Post(
        sourceId: 'testchan',
        boardId: 'g',
        threadId: id,
        postId: id,
        timestamp: DateTime(2026, 12, 14, 12, 0),
        author: 'Alice',
        subject: 'Thread $id',
        commentText: 'Opening post for $id',
        isOp: true,
        posterId: 'OP12',
        attachments: [
          Attachment(
            attachmentId: 'att_$id',
            sourceId: 'testchan',
            boardId: 'g',
            threadId: id,
            postId: id,
            filename: 'photo_$id',
            extension: 'png',
            mimeType: 'image/png',
            mediaUrl: 'https://testchan.example/img/$id.png',
            thumbnailUrl: 'https://testchan.example/thumb/$id.jpg',
            width: 1280,
            height: 720,
            mediaKind: MediaKind.image,
          ),
        ],
      );
      final reply = Post(
        sourceId: 'testchan',
        boardId: 'g',
        threadId: id,
        postId: '${int.parse(id) + 1}',
        timestamp: DateTime(2026, 12, 14, 12, 5),
        author: 'Bob',
        commentText: '>>$id Cached reply body',
        replyToIds: [id],
        posterId: 'RP34',
      );
      return Thread(
        sourceId: 'testchan',
        boardId: 'g',
        threadId: id,
        subject: 'Thread $id',
        replyCount: 1,
        imageCount: 1,
        isSticky: isSticky,
        lastModified: lastModified ?? DateTime(2026, 12, 14, 12, 5),
        opPost: op,
        posts: [op, reply],
      );
    }

    test('cacheCatalog and cacheThread preserve attachments and metadata', () {
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);

      final sticky = sampleThread(
        id: '100',
        isSticky: true,
        lastModified: DateTime(2026, 12, 14, 10, 0),
      );
      final newer = sampleThread(
        id: '200',
        lastModified: DateTime(2026, 12, 14, 15, 0),
      );

      db.cacheCatalog([newer, sticky]);
      final cachedCatalog = db.getCachedCatalog('testchan', 'g');
      expect(cachedCatalog, hasLength(2));
      // Sticky thread sorts first despite older lastModified.
      expect(cachedCatalog.first.threadId, '100');
      expect(cachedCatalog.first.isSticky, isTrue);
      expect(cachedCatalog.first.opPost.attachments, hasLength(1));
      expect(cachedCatalog.first.opPost.attachments.first.width, 1280);

      db.cacheThread(newer);
      final cachedThread = db.getCachedThread('testchan', 'g', '200');
      expect(cachedThread, isNotNull);
      expect(cachedThread!.posts, hasLength(2));
      expect(cachedThread.posts.first.attachments, hasLength(1));
      expect(cachedThread.posts.last.replyToIds, ['200']);
      expect(cachedThread.posts.last.posterId, 'RP34');

      db.clearHistoryAndSearch();
      expect(db.getCachedCatalog('testchan', 'g'), isEmpty);
      expect(db.getCachedThread('testchan', 'g', '200'), isNull);
    });

    test(
      'BoardThreadService falls back to cache offline, but rethrows 404 pruned threads',
      () async {
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final thread = sampleThread(id: '300');
        final fakeAdapter = _ToggleFailureAdapter(
          catalogThreads: [thread],
          hydratedThread: thread,
        );
        final registry = PluginRegistry()..registerAdapter(fakeAdapter);
        final service = BoardThreadService(
          database: db,
          registry: registry,
          clientFactory: (_, _) => _NoopHttpClient(),
        );

        // Online fetch populates SQLite cache.
        final liveCatalog = await service.loadCatalogWithMeta(source, board);
        expect(liveCatalog.isFromCache, isFalse);
        expect(liveCatalog.data, hasLength(1));

        final liveThread = await service.loadThreadWithMeta(
          source,
          board,
          '300',
        );
        expect(liveThread.isFromCache, isFalse);
        expect(liveThread.data.posts, hasLength(2));

        // Offline transient error falls back to SQLite with isFromCache = true.
        fakeAdapter.nextError = const SocketException('Offline');
        final cachedCatalog = await service.loadCatalogWithMeta(source, board);
        expect(cachedCatalog.isFromCache, isTrue);
        expect(cachedCatalog.data.first.opPost.attachments, hasLength(1));
        expect(cachedCatalog.liveError, isA<SocketException>());

        final cachedThread = await service.loadThreadWithMeta(
          source,
          board,
          '300',
        );
        expect(cachedThread.isFromCache, isTrue);
        expect(cachedThread.data.posts, hasLength(2));

        // Pruned 404 must NOT silently return stale cache.
        fakeAdapter.nextError = const PluginException(
          'Not found',
          statusCode: 404,
        );
        await expectLater(
          service.loadThreadWithMeta(source, board, '300'),
          throwsA(
            isA<PluginException>().having((e) => e.statusCode, 'status', 404),
          ),
        );
      },
    );
  });

  group('UI error states, staleness banners & 404 recovery (C3/A1/U3)', () {
    testWidgets(
      'ThreadPane offers Open Cached Copy & Open Saved Snapshot on 404 without raw exception',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        final op = Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '4040',
          postId: '4040',
          timestamp: DateTime(2026, 12, 14, 14, 0),
          subject: 'Pruned Thread',
          commentText: 'Cached copy post text.',
          isOp: true,
        );
        final cachedThread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '4040',
          subject: 'Pruned Thread',
          opPost: op,
          posts: [op],
        );
        db.cacheThread(cachedThread);
        db.insertArchiveSnapshot(
          ArchiveSnapshot(
            snapshotId: 'snap_4040',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '4040',
            capturedAt: DateTime(2026, 12, 14, 14, 5),
            mode: ArchivePreservationMode.threadSnapshot,
            postCount: 1,
            attachmentCount: 0,
            sha256Manifest: 'abc',
            title: 'Pruned Thread',
            posts: [op],
          ),
        );

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            threadProvider.overrideWith(
              (_, _) async => throw const PluginException(
                'Failed to load thread 4040 on /g/',
                statusCode: 404,
              ),
            ),
          ],
        );
        addTearDown(container.dispose);
        container.read(selectedThreadSummaryProvider.notifier).state =
            cachedThread;

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SelectedThreadPane()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Thread expired or pruned'), findsOneWidget);
        expect(find.textContaining('PluginException'), findsNothing);
        expect(find.text('Retry'), findsNothing);
        expect(find.text('Open Saved Snapshot'), findsOneWidget);
        expect(find.text('Open Cached Copy'), findsOneWidget);
        expect(find.text('Search Archive'), findsOneWidget);

        // Open cached copy directly inside ThreadPane.
        await tester.tap(find.text('Open Cached Copy'));
        await tester.pumpAndSettle();
        expect(find.text('Cached copy post text.'), findsOneWidget);
        expect(find.textContaining('Viewing cached copy'), findsOneWidget);
      },
    );

    testWidgets(
      'CatalogPane displays CacheStatusBanner when showing cached catalog',
      (tester) async {
        SharedPreferences.setMockInitialValues({});
        final db = OrbixaDatabase.openInMemory();
        addTearDown(db.close);

        const board = Board(
          sourceId: 'fourchan',
          boardId: 'g',
          title: 'Technology',
        );
        final thread = Thread(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '500',
          subject: 'Cached Tech Thread',
          opPost: Post(
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '500',
            postId: '500',
            timestamp: DateTime(2026, 12, 14, 14, 5),
            subject: 'Cached Tech Thread',
            commentText: 'Offline catalog body',
            isOp: true,
          ),
        );

        final container = ProviderContainer(
          overrides: [
            databaseProvider.overrideWithValue(db),
            catalogProvider.overrideWith((_, _) async => [thread]),
          ],
        );
        addTearDown(container.dispose);
        container.read(selectedBoardProvider.notifier).state = board;
        container.read(cacheNoticesProvider.notifier).state = {
          catalogCacheKey('fourchan', 'g'): CacheNotice(
            cachedAt: DateTime(2026, 12, 14, 14, 5),
            liveError: describeOrbixaError(
              const SocketException('Offline'),
              resource: 'catalog',
            ),
          ),
        };

        await tester.pumpWidget(
          UncontrolledProviderScope(
            container: container,
            child: const MaterialApp(
              home: Scaffold(body: SelectedCatalogPane()),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Cached Tech Thread'), findsOneWidget);
        expect(
          find.textContaining('Showing cached catalog as of'),
          findsOneWidget,
        );
        expect(find.widgetWithText(TextButton, 'Retry'), findsOneWidget);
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

class _ToggleFailureAdapter extends ImageboardAdapter {
  _ToggleFailureAdapter({
    required this.catalogThreads,
    required this.hydratedThread,
  });

  final List<Thread> catalogThreads;
  final Thread hydratedThread;
  Object? nextError;

  @override
  Plugin get metadata => const Plugin(
    id: 'test.adapter',
    name: 'Test Adapter',
    version: '1.0.0',
    description: 'Fake adapter for resilience tests',
    softwareType: SourceSoftwareType.fourChan,
    supportedDomains: ['testchan.example'],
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
    if (nextError != null) throw nextError!;
    return const [Board(sourceId: 'testchan', boardId: 'g', title: 'Tech')];
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    if (nextError != null) throw nextError!;
    return catalogThreads;
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    if (nextError != null) throw nextError!;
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
    if (nextError != null) throw nextError!;
    return hydratedThread;
  }
}
