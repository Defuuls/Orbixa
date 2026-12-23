import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/catalogs/catalog_rows.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/counting_database.dart';

Attachment _image(String boardId, String threadId, String postId) => Attachment(
  attachmentId: 'img$postId',
  sourceId: 'fourchan',
  boardId: boardId,
  threadId: threadId,
  postId: postId,
  filename: 'img$postId',
  extension: 'png',
  mimeType: 'image/png',
  mediaUrl: 'https://i.4cdn.org/$boardId/$postId.png',
  mediaKind: MediaKind.image,
);

Thread _thread(
  String id,
  String subject, {
  String boardId = 'g',
  int bumped = 0,
  bool images = false,
}) {
  Post post(String postId) => Post(
    sourceId: 'fourchan',
    boardId: boardId,
    threadId: id,
    postId: postId,
    timestamp: DateTime(2026, 12, 23, 9),
    subject: postId == id ? subject : null,
    commentText: 'Text of $postId',
    isOp: postId == id,
    attachments: [if (images) _image(boardId, id, postId)],
  );
  return Thread(
    sourceId: 'fourchan',
    boardId: boardId,
    threadId: id,
    subject: subject,
    lastModified: DateTime(2026, 12, 23, 9, bumped),
    opPost: post(id),
    posts: [post(id), post('${id}1'), post('${id}2')],
  );
}

Favorite _starred(String boardId) => Favorite(
  id: 'board:$boardId',
  kind: FavoriteKind.board,
  sourceId: 'fourchan',
  boardId: boardId,
  title: boardId,
  createdAt: DateTime(2026, 12, 23),
);

/// Sites that never answer.
class _SilentSites extends BoardThreadService {
  _SilentSites({required super.database, required super.registry});

  @override
  Future<CachedFetchResult<List<Thread>>> refreshCatalog(
    ImageboardSource source,
    Board board, {
    bool background = false,
  }) => Completer<CachedFetchResult<List<Thread>>>().future;
}

void main() {
  late ReadCounter counter;
  late OrbixaDatabase db;
  late ProviderContainer container;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    counter = ReadCounter();
    db = counter.database;
    addTearDown(db.close);
  });

  Future<void> settle(WidgetTester tester) async {
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  /// Opens the feed while its live copy never arrives.
  Future<void> openLoading(WidgetTester tester, {Board? board}) async {
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        catalogProvider.overrideWith(
          (_, _) => Completer<List<Thread>>().future,
        ),
        boardThreadServiceProvider.overrideWithValue(
          _SilentSites(database: db, registry: PluginRegistry()),
        ),
      ],
    );
    addTearDown(container.dispose);
    if (board != null) {
      container.read(selectedBoardProvider.notifier).state = board;
    }
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedCatalogPane())),
      ),
    );
    await settle(tester);
  }

  testWidgets('typing in the filter reads nothing while the feed loads', (
    tester,
  ) async {
    db.cacheCatalog([_thread('1', 'Mechanical keyboards')]);
    db.cacheCatalog([_thread('2', 'Home servers')]);
    await openLoading(
      tester,
      board: const Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech'),
    );
    expect(find.text('Home servers'), findsOneWidget);

    final reads = await counter.during(() async {
      for (final text in ['k', 'ke', 'key']) {
        await tester.enterText(find.byType(TextField), text);
        await settle(tester);
      }
    });
    expect(reads, 0);
    expect(find.text('Mechanical keyboards'), findsOneWidget);
    expect(find.text('Home servers'), findsNothing);
  });

  testWidgets('starred boards show their saved threads, newest first', (
    tester,
  ) async {
    db
      ..upsertFavorite(_starred('g'))
      ..upsertFavorite(_starred('p'))
      ..cacheCatalog([
        _thread('1', 'Oldest', bumped: 1),
        _thread('2', 'Newest', bumped: 9),
      ])
      ..cacheCatalog([_thread('3', 'Middle', boardId: 'p', bumped: 5)]);
    await openLoading(tester);

    double top(String title) => tester.getTopLeft(find.text(title)).dy;
    expect(top('Newest'), lessThan(top('Middle')));
    expect(top('Middle'), lessThan(top('Oldest')));

    final reads = await counter.during(() async {
      await tester.enterText(find.byType(TextField), 'mid');
      await settle(tester);
    });
    expect(reads, 0);
    expect(find.text('Newest'), findsNothing);
  });

  testWidgets('another board shows its own saved threads', (tester) async {
    db
      ..cacheCatalog([_thread('1', 'About tech')])
      ..cacheCatalog([_thread('2', 'About photos', boardId: 'p')]);
    await openLoading(
      tester,
      board: const Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech'),
    );
    container.read(selectedBoardProvider.notifier).state = const Board(
      sourceId: 'fourchan',
      boardId: 'p',
      title: 'Photos',
    );
    await settle(tester);
    expect(find.text('About photos'), findsOneWidget);
    expect(find.text('About tech'), findsNothing);
  });

  test('a saved feed has the first post\'s images', () {
    db.cacheThread(_thread('1', 'With images', images: true));
    final thread = db.getCachedCatalog('fourchan', 'g').single;
    expect(thread.opPost.attachments.single.attachmentId, 'img1');
  });

  group('swiping a row', () {
    Future<List<String>> swipe(
      WidgetTester tester, {
      required String left,
      required String right,
    }) async {
      final actions = <String>[];
      container = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      addTearDown(container.dispose);
      container.read(catalogSwipeLeftActionProvider.notifier).state = left;
      container.read(catalogSwipeRightActionProvider.notifier).state = right;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: SwipeableThread(
                key: const ValueKey('row'),
                onAction: actions.add,
                child: const SizedBox(
                  height: 100,
                  width: double.infinity,
                  child: Text('Row'),
                ),
              ),
            ),
          ),
        ),
      );
      for (final dx in [-500.0, 500.0]) {
        await tester.fling(find.text('Row'), Offset(dx, 0), 2000);
        await tester.pumpAndSettle();
        expect(find.text('Row'), findsOneWidget);
      }
      return actions;
    }

    testWidgets('runs the action of each direction', (tester) async {
      expect(await swipe(tester, left: 'hide', right: 'favorite'), [
        'hide',
        'favorite',
      ]);
    });

    testWidgets('does nothing in a direction without an action', (
      tester,
    ) async {
      expect(await swipe(tester, left: 'none', right: 'archive'), ['archive']);
    });

    testWidgets('does nothing when both are off', (tester) async {
      expect(await swipe(tester, left: 'none', right: 'none'), isEmpty);
    });
  });
}
