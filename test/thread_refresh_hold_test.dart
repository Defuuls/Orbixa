import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/features/threads/thread_refresh.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Post post(
    String threadId,
    String postId,
    String comment, {
    bool isOp = false,
  }) {
    return Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      postId: postId,
      timestamp: DateTime(2026, 12, 14, 12, 0),
      subject: isOp ? comment : null,
      commentText: comment,
      isOp: isOp,
    );
  }

  Thread threadWithPosts(String threadId, List<Post> posts) {
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: threadId,
      subject: posts.first.commentText,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: posts.first,
      posts: posts,
    );
  }

  Thread simpleThread(String threadId, List<String> comments) {
    final posts = <Post>[
      for (var i = 0; i < comments.length; i++)
        post(
          threadId,
          i == 0 ? threadId : '$threadId$i',
          comments[i],
          isOp: i == 0,
        ),
    ];
    return threadWithPosts(threadId, posts);
  }

  group('thread refresh helpers', () {
    test('counts appended replies and keeps fetched order', () {
      final onScreen = simpleThread('100', ['OP body', 'First reply']);
      final fetched = simpleThread('100', [
        'OP body',
        'First reply',
        'Second reply',
        'Third reply',
      ]);
      final diff = diffThreadRefresh(onScreen, fetched);
      expect(diff.newReplyCount, 2);
      expect(diff.shouldHold, isTrue);
      expect(diff.pillLabel, '2 new replies');
      expect(diff.newPosts.map((p) => p.commentText), [
        'Second reply',
        'Third reply',
      ]);
    });

    test('does not hold when the fetched thread has no new post ids', () {
      final thread = simpleThread('100', ['OP body', 'First reply']);
      final diff = diffThreadRefresh(thread, thread);
      expect(diff.shouldHold, isFalse);
      expect(diff.newReplyCount, 0);
    });

    test('keys the last-visit marker off last_read_post_id', () {
      final thread = simpleThread('100', ['OP body', 'First reply', 'Later']);
      expect(firstPostIdAfter(thread.posts, '100'), '1001');
      expect(firstPostIdAfter(thread.posts, '1001'), '1002');
      expect(firstPostIdAfter(thread.posts, '1002'), isNull);
      expect(
        lastReadPostIdFromHistory([
          BrowsingHistory(
            id: 'fourchan:g:100',
            sourceId: 'fourchan',
            boardId: 'g',
            threadId: '100',
            title: 'OP body',
            visitedAt: DateTime(2026, 12, 14),
            lastReadPostId: '1001',
          ),
        ], 'fourchan:g:100'),
        '1001',
      );
    });
  });

  Future<ProviderContainer> pumpThread(
    WidgetTester tester, {
    required Thread thread,
    required List overrides,
    OrbixaDatabase? database,
    Size size = const Size(800, 700),
  }) async {
    SharedPreferences.setMockInitialValues({});
    final db = database ?? OrbixaDatabase.openInMemory();
    if (database == null) addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final container = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db), ...overrides],
    );
    addTearDown(container.dispose);
    container.read(selectedThreadSummaryProvider.notifier).state = thread;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedThreadPane())),
      ),
    );
    await tester.pumpAndSettle();
    return container;
  }

  testWidgets(
    'manual refresh holds new replies and scroll offset until the pill is tapped',
    (tester) async {
      var thread = simpleThread('200', [
        'Hold OP',
        for (var i = 1; i <= 12; i++) 'Held reply $i',
      ]);
      await pumpThread(
        tester,
        thread: thread,
        overrides: [threadProvider.overrideWith((_, _) async => thread)],
      );

      expect(find.text('Hold OP'), findsWidgets);
      await tester.drag(find.byType(ListView), const Offset(0, -280));
      await tester.pumpAndSettle();
      final offsetBefore = tester
          .widget<ListView>(find.byType(ListView))
          .controller!
          .offset;
      expect(offsetBefore, greaterThan(0));

      thread = simpleThread('200', [
        'Hold OP',
        for (var i = 1; i <= 12; i++) 'Held reply $i',
        'Arrived later',
      ]);
      await tester.tap(find.byTooltip('Thread tools'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Refresh Thread'));
      await tester.pumpAndSettle();

      expect(find.text('Arrived later'), findsNothing);
      expect(find.text('2 new replies'), findsNothing);
      expect(find.text('1 new reply'), findsOneWidget);
      expect(find.byKey(const ValueKey('thread_refresh_pill')), findsOneWidget);
      expect(
        tester.widget<ListView>(find.byType(ListView)).controller!.offset,
        offsetBefore,
      );

      await tester.tap(find.byKey(const ValueKey('thread_refresh_pill')));
      await tester.pumpAndSettle();

      expect(find.text('Arrived later', skipOffstage: false), findsWidgets);
      expect(find.byKey(const ValueKey('thread_refresh_pill')), findsNothing);
      expect(find.text('New since last visit'), findsOneWidget);
    },
  );

  // A Mac test of 21.0 found both controls lying over the text of posts.
  for (final (width, textScale) in [
    (140.0, 1.0),
    (320.0, 1.0),
    (390.0, 1.0),
    (390.0, 1.5),
    (800.0, 1.0),
  ]) {
    testWidgets(
      'nothing covers or moves the posts at ${width.toInt()} px, text x$textScale',
      (tester) async {
        final comments = [
          'A thread with a title too long for one line of a phone',
          for (var i = 1; i <= 30; i++) 'Reply $i',
        ];
        var thread = simpleThread('250', comments);
        tester.platformDispatcher.textScaleFactorTestValue = textScale;
        addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
        await pumpThread(
          tester,
          thread: thread,
          overrides: [threadProvider.overrideWith((_, _) async => thread)],
          size: Size(width, 844),
        );
        await tester.drag(find.byType(ListView), const Offset(0, -280));
        await tester.pumpAndSettle();
        final before = tester.getRect(find.byType(ListView));

        thread = simpleThread('250', [
          ...comments,
          for (var i = 1; i <= 12; i++) 'Arrived $i',
        ]);
        final refresh = find.byTooltip('Refresh Thread');
        if (refresh.evaluate().isNotEmpty) {
          await tester.tap(refresh);
        } else {
          await tester.tap(find.byTooltip('Thread tools'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Refresh Thread'));
        }
        await tester.pumpAndSettle();

        final posts = tester.getRect(find.byType(ListView));
        expect(posts, before);
        for (final control in [
          find.byKey(const ValueKey('thread_refresh_pill')),
          find.byTooltip('Media only'),
          find.byTooltip('Thread tools'),
        ]) {
          expect(control.hitTestable(), findsOneWidget);
          final rect = tester.getRect(control);
          expect(rect.bottom, lessThanOrEqualTo(posts.top));
          expect(rect.left, greaterThanOrEqualTo(0));
          expect(rect.right, lessThanOrEqualTo(width));
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('pull-to-refresh holds new replies until the pill is tapped', (
    tester,
  ) async {
    var thread = simpleThread('300', ['Pull OP', 'Stay put']);
    await pumpThread(
      tester,
      thread: thread,
      overrides: [threadProvider.overrideWith((_, _) async => thread)],
    );

    thread = simpleThread('300', ['Pull OP', 'Stay put', 'Pulled reply']);
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pumpAndSettle();

    expect(find.text('Stay put'), findsWidgets);
    expect(find.text('Pulled reply'), findsNothing);
    expect(find.byKey(const ValueKey('thread_refresh_pill')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('thread_refresh_pill')));
    await tester.pumpAndSettle();
    expect(find.text('Pulled reply'), findsWidgets);
    expect(find.text('New since last visit'), findsOneWidget);
  });

  testWidgets('auto-refresh holds new replies until the pill is tapped', (
    tester,
  ) async {
    var thread = simpleThread('400', ['Auto OP', 'Visible reply']);
    final container = await pumpThread(
      tester,
      thread: thread,
      overrides: [threadProvider.overrideWith((_, _) async => thread)],
    );

    container.read(threadAutoRefreshProvider.notifier).state = true;
    await tester.pump();

    thread = simpleThread('400', [
      'Auto OP',
      'Visible reply',
      'Auto-fetched reply',
    ]);
    await tester.pump(const Duration(seconds: 45));
    await tester.pumpAndSettle();

    expect(find.text('Visible reply'), findsWidgets);
    expect(find.text('Auto-fetched reply'), findsNothing);
    expect(find.byKey(const ValueKey('thread_refresh_pill')), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('thread_refresh_pill')));
    await tester.pumpAndSettle();
    expect(find.text('Auto-fetched reply'), findsWidgets);
  });

  testWidgets(
    'reopened thread keys New since last visit off browsing history',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final thread = simpleThread('500', [
        'History OP',
        'Last read reply',
        'Unread since last visit',
      ]);
      db.recordHistory(
        BrowsingHistory(
          id: thread.scopedId,
          sourceId: thread.sourceId,
          boardId: thread.boardId,
          threadId: thread.threadId,
          title: thread.displayTitle,
          visitedAt: DateTime(2026, 12, 13),
          lastReadPostId: '5001',
        ),
      );

      await pumpThread(
        tester,
        thread: thread,
        database: db,
        overrides: [threadProvider.overrideWith((_, _) async => thread)],
      );

      expect(find.text('Unread since last visit'), findsWidgets);
      expect(find.text('New since last visit'), findsOneWidget);
      expect(find.byKey(const ValueKey('thread_refresh_pill')), findsNothing);
    },
  );

  testWidgets(
    'cache-first first paint still replaces the thread with the live payload',
    (tester) async {
      SharedPreferences.setMockInitialValues({});
      final db = OrbixaDatabase.openInMemory();
      addTearDown(db.close);
      final cached = simpleThread('600', ['Cached OP', 'Cached reply']);
      db.cacheThread(cached);

      final live = simpleThread('600', [
        'Cached OP',
        'Cached reply',
        'Live first-paint reply',
      ]);
      final adapter = _GatedAdapter(hydratedThread: live);
      final registry = PluginRegistry()..registerAdapter(adapter);
      final service = BoardThreadService(
        database: db,
        registry: registry,
        clientFactory: (_, _) => _NoopHttpClient(),
      );
      final container = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          boardThreadServiceProvider.overrideWithValue(service),
        ],
      );
      addTearDown(container.dispose);
      container.read(selectedThreadSummaryProvider.notifier).state = cached;

      tester.view.physicalSize = const Size(800, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: const MaterialApp(home: Scaffold(body: SelectedThreadPane())),
        ),
      );
      await tester.pump();

      expect(find.text('Cached reply'), findsWidgets);
      expect(find.text('Live first-paint reply'), findsNothing);
      expect(find.byType(CircularProgressIndicator), findsNothing);

      adapter.release();
      await tester.pumpAndSettle();

      expect(find.text('Live first-paint reply'), findsWidgets);
      expect(find.byKey(const ValueKey('thread_refresh_pill')), findsOneWidget);
    },
  );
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
  _GatedAdapter({required this.hydratedThread});

  final Thread hydratedThread;
  final Completer<void> _gate = Completer<void>();

  void release() {
    if (!_gate.isCompleted) _gate.complete();
  }

  @override
  Plugin get metadata => const Plugin(
    id: 'builtin.fourchan',
    name: 'Gated Test Adapter',
    version: '1.0.0',
    description: 'Fake adapter for thread refresh hold tests',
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
    await _gate.future;
    return const [Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech')];
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    await _gate.future;
    return [hydratedThread];
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    await _gate.future;
    return BoardPage(
      pageNumber: page,
      threads: [hydratedThread],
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
    await _gate.future;
    return hydratedThread;
  }
}
