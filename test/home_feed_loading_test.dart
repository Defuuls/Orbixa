import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/core/networking/app_http_client.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/plugins/built_in/fourchan_adapter.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';
import 'package:orbixa/services/board_thread_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _source = ImageboardSource(
  id: 'fourchan',
  name: '4chan',
  baseUrl: 'https://a.4cdn.org',
  softwareType: SourceSoftwareType.fourChan,
  pluginId: 'builtin.fourchan',
);

Thread _thread(String boardId, String id, {int bumped = 0}) {
  final op = Post(
    sourceId: 'fourchan',
    boardId: boardId,
    threadId: id,
    postId: id,
    timestamp: DateTime(2026, 12, 23),
    subject: '$boardId $id',
    commentText: 'Text',
    isOp: true,
  );
  return Thread(
    sourceId: 'fourchan',
    boardId: boardId,
    threadId: id,
    subject: op.subject,
    lastModified: DateTime(2026, 12, 23, 0, bumped),
    opPost: op,
    posts: [op],
  );
}

/// A site that answers when the test says so.
class _Site extends FourChanAdapter {
  final asked = <String>[];
  final clients = <PluginHttpClient>[];
  final _waiting = <String, List<Completer<List<Thread>>>>{};

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) {
    asked.add(board.boardId);
    clients.add(client);
    final answer = Completer<List<Thread>>();
    _waiting.putIfAbsent(board.boardId, () => []).add(answer);
    return answer.future;
  }

  void answer(String boardId, List<Thread> threads) =>
      _waiting[boardId]!.removeAt(0).complete(threads);

  void fail(String boardId) =>
      _waiting[boardId]!.removeAt(0).completeError(Exception('timeout'));
}

void main() {
  late OrbixaDatabase db;
  late _Site site;
  late BoardThreadService service;
  late ProviderContainer container;
  var isEphemeral = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    isEphemeral = false;
    db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    site = _Site();
    service = BoardThreadService(
      database: db,
      registry: PluginRegistry()..registerAdapter(site),
      isEphemeral: () => isEphemeral,
    );
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardThreadServiceProvider.overrideWithValue(service),
        sourcesProvider.overrideWith((_) => const [_source]),
      ],
    );
    addTearDown(container.dispose);
  });

  void star(List<String> boards) {
    for (final id in boards) {
      db.upsertFavorite(
        Favorite(
          id: 'board:fourchan:$id',
          kind: FavoriteKind.board,
          sourceId: 'fourchan',
          boardId: id,
          title: id,
          createdAt: DateTime(2026, 12, 23),
        ),
      );
    }
    container.read(favoritesListProvider.notifier).state = db.getFavorites();
  }

  group('loading', () {
    StarredCatalogResult result() =>
        container.read(starredCatalogProvider).requireValue;
    List<String> titles() => [for (final t in result().threads) t.subject!];

    Future<void> load() async {
      container.listen(starredCatalogProvider, (_, _) {});
      await pumpEventQueue();
    }

    Future<void> answer(String board, List<Thread> threads) async {
      site.answer(board, threads);
      await pumpEventQueue();
    }

    test('each board shows as soon as it answers', () async {
      star(['g', 'p']);
      await load();
      expect(result().waitingBoards, 2);
      expect(result().startedEmpty, isTrue);

      await answer('p', [_thread('p', '1', bumped: 1)]);
      expect(titles(), ['p 1']);
      expect(result().isComplete, isFalse);

      await answer('g', [_thread('g', '2', bumped: 2)]);
      expect(titles(), ['g 2', 'p 1']);
      expect(result().isComplete, isTrue);
    });

    test('a waiting board keeps its saved threads', () async {
      db.cacheCatalog([_thread('g', '1')]);
      star(['g', 'p']);
      await load();
      expect(titles(), ['g 1']);
      expect(result().startedEmpty, isFalse);
      await answer('p', [_thread('p', '5', bumped: 5)]);
      expect(titles(), ['p 5', 'g 1']);
      await answer('g', [_thread('g', '7', bumped: 7)]);
      expect(titles(), ['g 7', 'p 5']);
    });

    test('a failed board keeps its saved threads and is reported', () async {
      db.cacheCatalog([_thread('g', '1')]);
      star(['g', 'p']);
      await load();
      site
        ..fail('g')
        ..fail('p');
      await pumpEventQueue();
      expect(titles(), ['g 1']);
      expect(result().allFailed, isTrue);
      expect(result().isComplete, isTrue);
    });

    test('a board loaded within a minute is not asked again', () async {
      star(['g', 'p']);
      await load();
      await answer('g', [_thread('g', '1')]);
      site.fail('p');
      await pumpEventQueue();
      site.asked.clear();

      container.invalidate(starredCatalogProvider);
      await pumpEventQueue();
      expect(site.asked, ['p']);
      expect(titles(), ['g 1']);
      expect(result().failures, isEmpty);
    });

    test('also not when nothing is saved to the device', () async {
      isEphemeral = true;
      star(['g']);
      await load();
      await answer('g', [_thread('g', '1')]);
      expect(db.getCachedCatalog('fourchan', 'g'), isEmpty);
      container.invalidate(starredCatalogProvider);
      await pumpEventQueue();
      expect(site.asked, ['g']);
      expect(titles(), ['g 1']);
    });

    test('starring another board asks only for that one', () async {
      star(['g']);
      await load();
      await answer('g', [_thread('g', '1')]);
      star(['g', 'p']);
      await pumpEventQueue();
      expect(site.asked, ['g', 'p']);
      expect(titles(), ['g 1']);
    });

    test('offline asks for nothing', () async {
      db.cacheCatalog([_thread('g', '1')]);
      container.read(offlineOnlyProvider.notifier).state = true;
      star(['g', 'p']);
      await load();
      expect(site.asked, isEmpty);
      expect(titles(), ['g 1']);
      expect(result().isComplete, isTrue);
    });

    test('a site that was removed is reported', () async {
      container.read(sourcesProvider.notifier).state = const [];
      star(['g']);
      await load();
      expect(result().allFailed, isTrue);
      expect(result().isComplete, isTrue);
    });

    test('its requests wait behind those of the reader', () async {
      star(['g']);
      await load();
      expect((site.clients.single as AppPluginHttpClient).isBackground, isTrue);
      const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'g');
      unawaited(service.refreshCatalog(_source, board));
      expect((site.clients.last as AppPluginHttpClient).isBackground, isFalse);
      // Home joins a request that is already on its way.
      unawaited(service.refreshCatalog(_source, board, background: true));
      expect(site.asked, ['g', 'g']);
      site
        ..answer('g', [])
        ..answer('g', []);
    });
  });

  group('on screen', () {
    final pill = find.byKey(const ValueKey('catalog_refresh_pill'));
    final progress = find.byType(LinearProgressIndicator);

    Future<void> settle(WidgetTester tester) async {
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    Widget app({bool showFeed = true}) => UncontrolledProviderScope(
      container: container,
      child: MaterialApp(
        home: Scaffold(
          body: showFeed ? const CatalogPane(board: null) : const SizedBox(),
        ),
      ),
    );

    Future<void> open(WidgetTester tester) async {
      tester.view
        ..physicalSize = const Size(400, 700)
        ..devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(app());
      await settle(tester);
    }

    Future<void> answer(
      WidgetTester tester,
      String board,
      List<Thread> threads,
    ) async {
      site.answer(board, threads);
      await settle(tester);
    }

    testWidgets('new threads wait behind the pill', (tester) async {
      db.cacheCatalog([_thread('g', '1')]);
      star(['g', 'p']);
      await open(tester);
      expect(find.text('g 1'), findsOneWidget);
      expect(progress, findsOneWidget);

      await answer(tester, 'p', [_thread('p', '5', bumped: 5)]);
      expect(find.text('p 5'), findsNothing);
      expect(find.text('1 new thread'), findsOneWidget);

      await answer(tester, 'g', [
        _thread('g', '7', bumped: 7),
        _thread('g', '1'),
      ]);
      expect(find.text('2 new threads'), findsOneWidget);
      expect(progress, findsNothing);

      await tester.tap(pill);
      await settle(tester);
      expect(find.text('p 5'), findsOneWidget);
      expect(find.text('g 7'), findsOneWidget);
      expect(pill, findsNothing);
    });

    testWidgets('the pill goes to the top', (tester) async {
      db.cacheCatalog([for (var i = 0; i < 30; i++) _thread('g', '$i')]);
      star(['g', 'p']);
      await open(tester);
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await settle(tester);
      await answer(tester, 'p', [_thread('p', '5', bumped: 5)]);
      await tester.tap(pill);
      await settle(tester);
      expect(find.text('p 5'), findsOneWidget);
    });

    testWidgets('the first time, boards flow in at the top', (tester) async {
      star(['g', 'p', 'v']);
      await open(tester);
      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('No matching threads.'), findsNothing);

      await answer(tester, 'g', [
        for (var i = 0; i < 30; i++) _thread('g', '$i'),
      ]);
      await answer(tester, 'p', [_thread('p', '5', bumped: 5)]);
      expect(find.text('p 5'), findsOneWidget);
      expect(pill, findsNothing);

      // Not while the reader is further down.
      await tester.drag(find.byType(ListView), const Offset(0, -900));
      await settle(tester);
      await answer(tester, 'v', [_thread('v', '9', bumped: 9)]);
      expect(pill, findsOneWidget);
      expect(find.text('v 9', skipOffstage: false), findsNothing);
    });

    testWidgets('coming back from a thread keeps the list as it was', (
      tester,
    ) async {
      db.cacheCatalog([_thread('g', '1')]);
      star(['g', 'p']);
      await open(tester);
      await tester.pumpWidget(app(showFeed: false));
      site.answer('p', [_thread('p', '5', bumped: 5)]);
      await settle(tester);

      await tester.pumpWidget(app());
      await settle(tester);
      expect(find.text('g 1'), findsOneWidget);
      expect(find.text('p 5'), findsNothing);
      expect(pill, findsOneWidget);
    });

    testWidgets('unstarring a board takes its threads away at once', (
      tester,
    ) async {
      db
        ..cacheCatalog([_thread('g', '1')])
        ..cacheCatalog([_thread('p', '2')]);
      star(['g', 'p']);
      await open(tester);
      expect(find.text('p 2'), findsOneWidget);
      db.removeFavorite('board:fourchan:p');
      star([]);
      await settle(tester);
      expect(find.text('p 2'), findsNothing);
      expect(find.text('g 1'), findsOneWidget);
    });

    testWidgets('all boards failing still shows saved threads', (tester) async {
      db.cacheCatalog([_thread('g', '1')]);
      star(['g']);
      await open(tester);
      site.fail('g');
      await settle(tester);
      expect(find.text('g 1'), findsOneWidget);
      expect(
        find.text('All 1 starred board failed to load (/g/).'),
        findsOneWidget,
      );
    });

    testWidgets('pulling waits for the last board', (tester) async {
      star(['g', 'p']);
      await open(tester);
      await answer(tester, 'g', [_thread('g', '1')]);
      site.fail('p');
      await settle(tester);
      site.asked.clear();

      await tester.tap(find.byTooltip('Refresh'));
      await settle(tester);
      expect(site.asked, ['p']);
      expect(progress, findsOneWidget);
      await answer(tester, 'p', [_thread('p', '5', bumped: 5)]);
      expect(progress, findsNothing);
      expect(pill, findsOneWidget);
    });
  });
}
