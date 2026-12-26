import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/features/saved/saved_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:orbixa/main.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/test_app.dart';

const _board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

Thread _thread() {
  final op = Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '9001',
    postId: '9001',
    timestamp: DateTime(2026, 12, 24, 12),
    subject: 'Home server general',
    commentText: 'Post what you are running.',
    isOp: true,
  );
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '9001',
    subject: 'Home server general',
    replyCount: 1,
    opPost: op,
    posts: [
      op,
      Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '9001',
        postId: '9002',
        timestamp: DateTime(2026, 12, 24, 12, 1),
        commentText: 'A reply in the thread.',
      ),
    ],
  );
}

Future<void> _pump(
  WidgetTester tester, {
  required Size size,
  TargetPlatform platform = TargetPlatform.android,
  String initialLocation = '/starred',
  List<Board> starred = const [_board],
}) async {
  SharedPreferences.setMockInitialValues({});
  final db = OrbixaDatabase.openInMemory();
  addTearDown(db.close);
  for (final board in starred) {
    db.upsertFavorite(
      Favorite(
        id: 'board:${board.scopedId}',
        kind: FavoriteKind.board,
        sourceId: board.sourceId,
        boardId: board.boardId,
        title: board.title,
        createdAt: DateTime(2026, 12, 24),
      ),
    );
  }
  final thread = _thread();
  db.cacheThread(thread);

  debugDefaultTargetPlatformOverride = platform;
  addTearDown(() => debugDefaultTargetPlatformOverride = null);

  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        databaseProvider.overrideWithValue(db),
        onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
        boardsProvider.overrideWith((_) async => const [_board]),
        catalogProvider.overrideWith((_, _) async => [thread]),
        starredCatalogProvider.overrideWith(
          (_) => Stream.value(
            StarredCatalogResult(
              threads: [thread],
              totalBoards: starred.length,
            ),
          ),
        ),
        threadProvider.overrideWith((_, _) async => thread),
      ],
      child: OrbixaApp(initialLocation: initialLocation),
    ),
  );
  await tester.pumpAndSettle();
}

Finder get _catalog => find.byType(CatalogPane);
Finder get _threadPane => find.byType(ThreadPane);

void _expectThreadFillsReadingArea(WidgetTester tester, Size size) {
  final thread = tester.getRect(_threadPane);
  expect(find.byType(NavigationRail), findsNothing);
  expect(find.byType(OrbixaTabBar), findsOneWidget);
  expect(thread.width, lessThanOrEqualTo(600));
  expect(thread.width, greaterThan(280));
  expect((thread.center.dx - size.width / 2).abs(), lessThan(8));
}

void main() {
  testWidgets('iPad portrait slides the catalog away when a thread opens', (
    tester,
  ) async {
    await _pump(tester, size: const Size(768, 1024));

    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(OrbixaTabBar), findsOneWidget);
    expect(_catalog.hitTestable(), findsOneWidget);
    expect(find.text('Home server general'), findsOneWidget);

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();

    expect(_threadPane, findsOneWidget);
    expect(
      find.descendant(
        of: _threadPane,
        matching: find.text('Post what you are running.'),
      ),
      findsOneWidget,
    );
    expect(_catalog.hitTestable(), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    _expectThreadFillsReadingArea(tester, const Size(768, 1024));

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(_catalog.hitTestable(), findsOneWidget);
    expect(find.text('Home server general').hitTestable(), findsOneWidget);
    expect(find.byTooltip('Back'), findsNothing);
  });

  testWidgets('iPad portrait on iOS uses the centered X chrome', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(768, 1024),
      platform: TargetPlatform.iOS,
    );

    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(OrbixaTabBar), findsOneWidget);
    expect(find.byTooltip('Navigation menu'), findsOneWidget);
    expect(find.text('All'), findsOneWidget);
    expect(tester.getRect(_catalog).width, lessThanOrEqualTo(600));
    expect((tester.getRect(_catalog).center.dx - 768 / 2).abs(), lessThan(8));

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expect(_catalog.hitTestable(), findsNothing);
    _expectThreadFillsReadingArea(tester, const Size(768, 1024));

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_catalog.hitTestable(), findsOneWidget);
  });

  testWidgets('iPad landscape swipe returns from the thread to the catalog', (
    tester,
  ) async {
    await _pump(
      tester,
      size: const Size(1024, 768),
      platform: TargetPlatform.iOS,
    );

    expect(find.byType(NavigationRail), findsNothing);
    expect(find.byType(OrbixaTabBar), findsOneWidget);
    expect(find.text('All'), findsOneWidget);

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expect(_catalog.hitTestable(), findsNothing);
    expect(_threadPane, findsOneWidget);
    _expectThreadFillsReadingArea(tester, const Size(1024, 768));

    await tester.fling(_threadPane, const Offset(240, 0), 800);
    await tester.pumpAndSettle();

    expect(_catalog.hitTestable(), findsOneWidget);
    expect(find.text('Home server general').hitTestable(), findsOneWidget);
  });

  testWidgets('system back on a compact tablet returns to the catalog', (
    tester,
  ) async {
    await _pump(tester, size: const Size(820, 1180));

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expect(_threadPane, findsOneWidget);

    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();

    expect(_catalog.hitTestable(), findsOneWidget);
    expect(_threadPane.hitTestable(), findsNothing);
  });

  testWidgets('Saved slides its list away and Back restores it', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final thread = _thread();
    db.cacheThread(thread);
    db.upsertFavorite(
      Favorite(
        id: thread.scopedId,
        kind: FavoriteKind.thread,
        sourceId: thread.sourceId,
        boardId: thread.boardId,
        threadId: thread.threadId,
        title: thread.displayTitle,
        subtitle: '/g/',
        createdAt: DateTime(2026, 12, 24),
      ),
    );

    tester.view.physicalSize = const Size(768, 1024);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          databaseProvider.overrideWithValue(db),
          onboardingCompletedProvider.overrideWith(CompletedOnboarding.new),
          boardsProvider.overrideWith((_) async => const [_board]),
          threadProvider.overrideWith((_, _) async => thread),
        ],
        child: const OrbixaApp(initialLocation: '/saved'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(SavedPane).hitTestable(), findsOneWidget);
    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();

    expect(_threadPane, findsOneWidget);
    expect(find.byType(SavedPane).hitTestable(), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(SavedPane).hitTestable(), findsOneWidget);
  });

  testWidgets('a large iPad still slides the catalog away', (tester) async {
    await _pump(
      tester,
      size: const Size(1366, 1024),
      platform: TargetPlatform.iOS,
    );

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();

    expect(_threadPane, findsOneWidget);
    expect(_catalog.hitTestable(), findsNothing);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);
    _expectThreadFillsReadingArea(tester, const Size(1366, 1024));
  });

  for (final platform in TargetPlatform.values) {
    for (final size in const [
      Size(1280, 900),
      Size(768, 1024),
      Size(844, 390),
    ]) {
      testWidgets(
        '${platform.name} ${size.width.toInt()}x${size.height.toInt()} uses the iPad reading layout',
        (tester) async {
          await _pump(tester, size: size, platform: platform);

          expect(find.byType(NavigationRail), findsNothing);
          expect(find.byType(OrbixaTabBar), findsOneWidget);
          expect(find.byTooltip('Navigation menu'), findsOneWidget);
          expect(find.text('All'), findsOneWidget);
          final catalog = tester.getRect(_catalog);
          expect(catalog.width, lessThanOrEqualTo(600));
          expect(catalog.center.dx, closeTo(size.width / 2, 8));
          final bar = tester.widget<OrbixaChrome>(
            find.descendant(
              of: find.byType(OrbixaTabBar),
              matching: find.byType(OrbixaChrome),
            ),
          );
          expect(bar.radius, BorderRadius.circular(28));

          await tester.tap(find.byTooltip('Navigation menu'));
          await tester.pumpAndSettle();
          expect(
            find.descendant(
              of: find.byType(Drawer),
              matching: find.text('Settings'),
            ),
            findsOneWidget,
          );
          await tester.binding.handlePopRoute();
          await tester.pumpAndSettle();
          expect(find.byType(Drawer), findsNothing);

          await tester.tap(
            find.text('Home server general').hitTestable().first,
          );
          await tester.pumpAndSettle();
          expect(_catalog.hitTestable(), findsNothing);
          expect(_threadPane.hitTestable(), findsOneWidget);
          _expectThreadFillsReadingArea(tester, size);

          await tester.tap(find.byTooltip('Back'));
          await tester.pumpAndSettle();
          expect(_catalog.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
          debugDefaultTargetPlatformOverride = null;
        },
      );
    }
  }

  for (final platform in [TargetPlatform.android, TargetPlatform.linux]) {
    testWidgets('${platform.name} wide layout follows the light theme', (
      tester,
    ) async {
      await _pump(tester, size: const Size(1280, 900), platform: platform);
      final container = ProviderScope.containerOf(
        tester.element(find.byType(OrbixaApp)),
      );
      container.read(themeModeProvider.notifier).state = OrbixaThemeMode.light;
      await tester.pumpAndSettle();
      final scaffold = tester.widget<Scaffold>(
        find.ancestor(of: _catalog, matching: find.byType(Scaffold)).first,
      );
      expect(scaffold.backgroundColor, OrbixaTheme.lightCanvas);
      debugDefaultTargetPlatformOverride = null;
    });
  }

  testWidgets('phone still opens the thread as its own page', (tester) async {
    await _pump(tester, size: const Size(400, 800));

    expect(find.byType(OrbixaTabBar), findsOneWidget);
    expect(find.byType(NavigationRail), findsNothing);

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();

    expect(_threadPane, findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    expect(_catalog, findsNothing);

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(_catalog, findsOneWidget);
    expect(find.text('Home server general'), findsOneWidget);
  });
}
