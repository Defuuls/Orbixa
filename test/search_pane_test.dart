import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/search/search_pane.dart';

const _g = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');
const _p = Board(sourceId: 'fourchan', boardId: 'p', title: 'Photography');

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;
  final opened = <String>[];

  Future<void> open(WidgetTester tester) async {
    opened.clear();
    db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    db.indexPosts([
      for (final (id, subject, text, day) in const [
        ('1', null, 'An old camera and its lens', 1),
        ('2', 'Camera general', 'Post your camera', 2),
        ('3', null, 'I dropped a camera on my long walk through town', 9),
      ])
        Post(
          sourceId: 'fourchan',
          boardId: 'p',
          threadId: id,
          postId: id,
          timestamp: DateTime(2026, 12, day),
          subject: subject,
          commentText: text,
        ),
    ]);
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        boardsProvider.overrideWith((_) async => const [_g, _p]),
      ],
    );
    addTearDown(container.dispose);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          home: Scaffold(
            body: SearchPane(
              onBoardSelected: () => opened.add('board'),
              onThreadSelected: () => opened.add('thread'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> type(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField), text);
    await tester.pump(SearchPane.pause);
    await tester.pumpAndSettle();
  }

  Finder hit(String text) => find.textContaining(text, findRichText: true);

  testWidgets('shows the boards until something is typed', (tester) async {
    await open(tester);
    expect(hit('/g/ — Technology'), findsOneWidget);
    expect(find.text('Top'), findsNothing);
    await type(tester, '   ');
    expect(find.text('Top'), findsNothing);
  });

  testWidgets('waits for a pause in typing', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'cam');
    await tester.pump(const Duration(milliseconds: 200));
    await tester.enterText(find.byType(TextField), 'camera');
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('Top'), findsNothing);
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.text('Top'), findsOneWidget);
    expect(hit('Camera general'), findsOneWidget);
  });

  testWidgets('Top has the best match first, Latest the newest', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'camera');
    double top(String text) => tester.getTopLeft(hit(text)).dy;
    expect(top('/p/ Camera general'), lessThan(top('/p/ #3')));
    await tester.tap(find.text('Latest'));
    await tester.pumpAndSettle();
    expect(top('/p/ #3'), lessThan(top('/p/ Camera general')));
    expect(top('/p/ Camera general'), lessThan(top('/p/ #1')));
  });

  testWidgets('a result opens its thread', (tester) async {
    await open(tester);
    await type(tester, 'camera');
    await tester.tap(hit('Camera general'));
    await tester.pumpAndSettle();
    expect(opened, ['thread']);
    expect(container.read(selectedThreadSummaryProvider)?.threadId, '2');
  });

  testWidgets('a matching board is above the posts and can be starred', (
    tester,
  ) async {
    await open(tester);
    await type(tester, 'photo');
    await tester.tap(find.byTooltip('Subscribe to /p/'));
    await tester.pumpAndSettle();
    expect(container.read(starredBoardsProvider).single.boardId, 'p');
    await tester.tap(hit('/p/ — Photography'));
    await tester.pumpAndSettle();
    expect(opened, ['board']);
    expect(container.read(selectedBoardProvider)?.boardId, 'p');

    await tester.tap(find.text('Boards'));
    await tester.pumpAndSettle();
    expect(hit('/p/ — Photography'), findsOneWidget);
    expect(hit('/g/ — Technology'), findsNothing);
  });

  testWidgets('says so when nothing is found, and clears', (tester) async {
    await open(tester);
    await type(tester, 'zzz');
    expect(find.text('Nothing found for "zzz"'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pumpAndSettle();
    expect(hit('/g/ — Technology'), findsOneWidget);
    expect(find.text('Top'), findsNothing);
  });

  testWidgets('clearing right after typing cancels the search', (tester) async {
    await open(tester);
    await tester.enterText(find.byType(TextField), 'camera');
    await tester.pump();
    await tester.tap(find.byTooltip('Clear search'));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Top'), findsNothing);
  });
}
