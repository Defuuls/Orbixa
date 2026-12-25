import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/app_router.dart';
import 'package:orbixa/app/orbixa_shell.dart';

import 'support/test_app.dart';

const _board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

final _catalog = [
  for (var i = 1; i <= 30; i++)
    Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '$i',
      subject: 'Thread $i',
      opPost: Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '$i',
        postId: '$i',
        timestamp: DateTime(2026, 12, 23),
        subject: 'Thread $i',
        commentText: 'First post $i',
        isOp: true,
      ),
    ),
];

Finder _tab(String label) => find.descendant(
  of: find.byType(OrbixaTabBar),
  matching: find.bySemanticsLabel(label),
);

Future<void> _open(WidgetTester tester, TestLayout layout) => pumpOrbixaApp(
  tester,
  layout: layout,
  boards: const [_board],
  starredBoards: const [_board],
  catalog: _catalog,
);

Future<void> _scroll(WidgetTester tester, double dy) async {
  await tester.drag(
    find.textContaining('First post').hitTestable().first,
    Offset(0, dy),
  );
  await tester.pumpAndSettle();
}

void main() {
  final floating = TestLayoutVariant({
    TestLayout.iPhone,
    TestLayout.narrowLinuxWindow,
  });
  final android = TestLayoutVariant({TestLayout.androidPhone});

  testWidgets('scrolling down leaves only Home and Search', (tester) async {
    await _open(tester, floating.current);
    await _scroll(tester, -400);
    expectTappable(_tab('Home'), reason: 'Home');
    expectTappable(_tab('Search'), reason: 'Search');
    expect(_tab('Saved'), findsNothing);
    expect(_tab('Media'), findsNothing);

    await _scroll(tester, 100);
    for (final label in ['Home', 'Search', 'Saved', 'Media']) {
      expectTappable(_tab(label), reason: label);
    }
  }, variant: floating);

  testWidgets('posts between the two buttons can be tapped', (tester) async {
    await _open(tester, floating.current);
    await _scroll(tester, -400);
    final gap = tester.getCenter(find.byType(OrbixaTabBar));
    final hit = tester.hitTestOnBinding(gap);
    final bar = tester.renderObject(find.byType(OrbixaTabBar));
    expect(hit.path.any((e) => e.target == bar), isFalse);
  }, variant: floating);

  testWidgets('opening Search brings every tab back', (tester) async {
    await _open(tester, floating.current);
    await _scroll(tester, -400);
    await tester.tap(_tab('Search'));
    await tester.pumpAndSettle();
    expect(
      tester.widget<OrbixaTabBar>(find.byType(OrbixaTabBar)).selected,
      AppTab.search,
    );
    expectTappable(_tab('Saved'), reason: 'Saved');
  }, variant: floating);

  testWidgets('a list that gets shorter brings every tab back', (tester) async {
    await _open(tester, floating.current);
    await tester.tap(find.byTooltip('Filter and layout'));
    await tester.pumpAndSettle();
    await _scroll(tester, -400);
    await tester.enterText(find.byType(TextField).first, 'Thread 30');
    await tester.pumpAndSettle();
    expect(find.text('Thread 30'), findsWidgets);
    expectTappable(_tab('Saved'), reason: 'Saved');
  }, variant: floating);

  testWidgets('with a screen reader every tab stays', (tester) async {
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(accessibleNavigation: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    await _open(tester, floating.current);
    await _scroll(tester, -400);
    expectTappable(_tab('Media'), reason: 'Media');
  }, variant: floating);

  testWidgets('Android shrinks the bar and keeps every tab', (tester) async {
    await _open(tester, android.current);
    final full = tester.getSize(find.byType(OrbixaTabBar)).height;
    await _scroll(tester, -400);
    expect(tester.getSize(find.byType(OrbixaTabBar)).height, lessThan(full));
    for (final label in ['Home', 'Search', 'Saved', 'Media']) {
      expectTappable(_tab(label), reason: label);
      expect(
        find.descendant(
          of: find.byType(OrbixaTabBar),
          matching: find.text(label),
        ),
        findsOneWidget,
      );
    }
  }, variant: android);
}
