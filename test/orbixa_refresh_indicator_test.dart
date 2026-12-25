import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_refresh_indicator.dart';
import 'package:orbixa/features/boards/boards_pane.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<void> pumpIndicator(
    WidgetTester tester, {
    required RefreshCallback onRefresh,
    bool reduceMotion = false,
  }) async {
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: OrbixaTheme.dark(),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(disableAnimations: reduceMotion),
          child: child!,
        ),
        home: Scaffold(
          body: OrbixaRefreshIndicator(
            onRefresh: onRefresh,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: 24,
              itemBuilder: (_, index) =>
                  SizedBox(height: 56, child: Text('row $index')),
            ),
          ),
        ),
      ),
    );
  }

  OrbixaRefreshGlyph glyphOf(WidgetTester tester) {
    return tester.widget<OrbixaRefreshGlyph>(find.byType(OrbixaRefreshGlyph));
  }

  testWidgets('idle pull-to-refresh hides the brand mark', (tester) async {
    await pumpIndicator(tester, onRefresh: () async {});
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
    expect(find.byType(RefreshIndicator), findsNothing);
  });

  testWidgets('pulling fills the brand mark with the drag on iOS', (
    tester,
  ) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes += 1;
      },
    );

    final gesture = await tester.startGesture(const Offset(200, 280));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump();

    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshes, 0);
  });

  testWidgets('pulling fills the brand mark with the drag', (tester) async {
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes += 1;
      },
    );

    final gesture = await tester.startGesture(const Offset(200, 280));
    await gesture.moveBy(const Offset(0, 70));
    await tester.pump();

    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    final partial = glyphOf(tester);
    expect(partial.progress, greaterThan(0.05));
    expect(partial.progress, lessThan(1.0));
    expect(partial.glowing, isFalse);

    await gesture.moveBy(const Offset(0, 220));
    await tester.pump();
    final armed = glyphOf(tester);
    expect(armed.progress, 1.0);
    expect(armed.glowing, isFalse);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshes, 1);
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('releasing before the trigger hides the glyph without refresh', (
    tester,
  ) async {
    var refreshes = 0;
    await pumpIndicator(
      tester,
      onRefresh: () async {
        refreshes += 1;
      },
    );

    final gesture = await tester.startGesture(const Offset(200, 280));
    await gesture.moveBy(const Offset(0, 48));
    await tester.pump();
    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);

    await gesture.up();
    await tester.pumpAndSettle();
    expect(refreshes, 0);
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('in-flight refresh runs the orbit and pulses, then hides', (
    tester,
  ) async {
    final hold = Completer<void>();
    await pumpIndicator(tester, onRefresh: () => hold.future);

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    expect(glyphOf(tester).glowing, isTrue);
    expect(glyphOf(tester).progress, 1.0);
    expect(find.bySemanticsLabel('Refreshing'), findsOneWidget);

    final before = glyphOf(tester);
    await tester.pump(const Duration(milliseconds: 400));
    final after = glyphOf(tester);
    expect(after.glowing, isTrue);
    expect(after.orbitTurn, isNot(before.orbitTurn));
    expect(after.glowT, isNot(before.glowT));

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('a fast refresh still spins the star for a full turn', (
    tester,
  ) async {
    await pumpIndicator(tester, onRefresh: () async {});

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    expect(glyphOf(tester).glowing, isTrue);
    final before = glyphOf(tester).orbitTurn;
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    expect(glyphOf(tester).glowing, isTrue);
    expect(glyphOf(tester).orbitTurn, isNot(before));

    await tester.pump(OrbixaRefreshIndicator.minSpinDuration);
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('with reduced motion the mark stays lit and still', (
    tester,
  ) async {
    final hold = Completer<void>();
    await pumpIndicator(
      tester,
      onRefresh: () => hold.future,
      reduceMotion: true,
    );
    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    for (var i = 0; i < 3; i++) {
      await tester.pump(const Duration(milliseconds: 300));
      expect(glyphOf(tester).glowing, isTrue);
      expect(glyphOf(tester).glowT, 1.0);
      expect(glyphOf(tester).orbitTurn, 0.0);
    }
    hold.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('catalog, thread and boards use the Orbixa refresh indicator', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    tester.view.physicalSize = const Size(800, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    const board = Board(
      sourceId: 'fourchan',
      boardId: 'g',
      title: 'Technology',
    );
    final op = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      postId: '1',
      timestamp: DateTime(2026, 12, 14, 12),
      subject: 'Compass thread',
      commentText: 'Readable post',
      isOp: true,
    );
    final thread = Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      subject: 'Compass thread',
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op],
    );

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardsProvider.overrideWith((_) async => const [board]),
        catalogProvider.overrideWith((_, _) async => [thread]),
        threadProvider.overrideWith((_, _) async => thread),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedBoardProvider.notifier).state = board;
    container.read(selectedThreadSummaryProvider.notifier).state = thread;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedCatalogPane())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshIndicator), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsNothing);
    expect(find.byTooltip('Refresh'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedThreadPane())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshIndicator), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsNothing);
    expect(find.byTooltip('Thread tools'), findsOneWidget);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: BoardsPane())),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshIndicator), findsOneWidget);
    expect(find.byType(RefreshIndicator), findsNothing);

    final gesture = await tester.startGesture(const Offset(400, 280));
    await gesture.moveBy(const Offset(0, 90));
    await tester.pump();
    expect(find.byType(OrbixaRefreshGlyph), findsOneWidget);
    await gesture.up();
    await tester.pumpAndSettle();
  });

  testWidgets('a pill inset keeps the spinning star below that band', (
    tester,
  ) async {
    final hold = Completer<void>();
    tester.view.physicalSize = const Size(400, 700);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        theme: OrbixaTheme.dark(),
        home: Scaffold(
          body: OrbixaRefreshIndicator(
            topInset: 72,
            onRefresh: () => hold.future,
            child: ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              itemCount: 24,
              itemBuilder: (_, index) =>
                  SizedBox(height: 56, child: Text('row $index')),
            ),
          ),
        ),
      ),
    );

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final glyph = tester.getRect(find.byType(OrbixaRefreshGlyph));
    expect(glyph.top, greaterThanOrEqualTo(72));
    expect(glyphOf(tester).glowing, isTrue);
    final before = glyphOf(tester).orbitTurn;
    await tester.pump(const Duration(milliseconds: 400));
    expect(glyphOf(tester).orbitTurn, isNot(before));

    hold.complete();
    await tester.pumpAndSettle();
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });

  testWidgets('pulling down displaces the list below the glyph and collapses', (
    tester,
  ) async {
    final hold = Completer<void>();
    await pumpIndicator(tester, onRefresh: () => hold.future);

    final initialRowTop = tester.getTopLeft(find.text('row 0')).dy;
    expect(initialRowTop, 0.0);

    await tester.fling(find.byType(ListView), const Offset(0, 400), 1000);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final glyphRect = tester.getRect(find.byType(OrbixaRefreshGlyph));
    final refreshingRowTop = tester.getTopLeft(find.text('row 0')).dy;
    expect(refreshingRowTop, greaterThanOrEqualTo(glyphRect.bottom));

    hold.complete();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('row 0')).dy, initialRowTop);
    expect(find.byType(OrbixaRefreshGlyph), findsNothing);
  });
}
