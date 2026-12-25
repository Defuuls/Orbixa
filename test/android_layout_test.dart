import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';

import 'package:orbixa/app/orbixa_shell.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';

import 'support/test_app.dart';

const _board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

Thread _thread(int id, {String subject = 'Home server general'}) {
  final posts = [
    Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '$id',
      postId: '$id',
      timestamp: DateTime(2026, 12, 23, 9),
      subject: subject,
      commentText: 'What are you running?',
      isOp: true,
    ),
    Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '$id',
      postId: '${id + 1}',
      timestamp: DateTime(2026, 12, 23, 10),
      commentText: 'One mini PC.',
    ),
  ];
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '$id',
    subject: subject,
    replyCount: 1,
    imageCount: 0,
    opPost: posts.first,
    posts: posts,
  );
}

Future<void> _open(WidgetTester tester, TestLayout layout) {
  final threads = [for (var i = 1; i <= 8; i++) _thread(i * 1000)];
  return pumpOrbixaApp(
    tester,
    layout: layout,
    boards: const [_board],
    starredBoards: const [_board],
    catalog: threads,
    thread: threads.first,
  );
}

void _expectReachable(WidgetTester tester, Finder finder, String reason) {
  expectTappable(finder, reason: reason);
  final size = tester.getSize(finder.first);
  expect(size.width, greaterThanOrEqualTo(48), reason: '$reason width');
  expect(size.height, greaterThanOrEqualTo(48), reason: '$reason height');
}

void main() {
  final android = TestLayoutVariant({TestLayout.androidPhone});
  final iphone = TestLayoutVariant({TestLayout.iPhone});
  final phones = TestLayoutVariant({
    TestLayout.androidPhone,
    TestLayout.iPhone,
  });

  testWidgets('Android keeps a 48px reach on the main controls', (
    tester,
  ) async {
    await _open(tester, android.current);

    await tester.tap(appTab('Search'));
    await tester.pumpAndSettle();
    _expectReachable(
      tester,
      find.byTooltip('Sync from imageboards.net'),
      'Sync sources',
    );
    _expectReachable(
      tester,
      find.byTooltip('Register Manual Source'),
      'Register source',
    );
    _expectReachable(
      tester,
      find.byTooltip('Unsubscribe from /g/'),
      'Board star',
    );

    await tester.tap(find.text('/g/ — Technology'));
    await tester.pumpAndSettle();
    _expectReachable(
      tester,
      find.byTooltip('Switch to Media Grid View'),
      'Grid toggle',
    );
    _expectReachable(tester, find.byTooltip('Refresh'), 'Refresh');

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    _expectReachable(tester, find.byTooltip('Bookmark').first, 'Bookmark');
    _expectReachable(tester, find.byTooltip('Media only'), 'Media only');

    await tester.tap(appTab('Media'));
    await tester.pumpAndSettle();
    _expectReachable(
      tester,
      find.byTooltip(RegExp(r'^Clear cache')),
      'Clear cache',
    );
  }, variant: android);

  testWidgets('a phone search keeps the full site name', (tester) async {
    await _open(tester, phones.current);
    await tester.tap(appTab('Search'));
    await tester.pumpAndSettle();

    final name = find.text('4chan (Read-Only)');
    expect(name, findsOneWidget);
    final paragraph = tester.renderObject<RenderParagraph>(name);
    expect(paragraph.didExceedMaxLines, isFalse);
  }, variant: phones);

  testWidgets('a phone thread keeps the counts and the live state', (
    tester,
  ) async {
    await _open(tester, phones.current);
    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();

    expect(find.text('/g/ · 2 posts · 0 media · Live'), findsOneWidget);
    expect(find.text('Home server general'), findsWidgets);
  }, variant: phones);

  testWidgets('the end of an Android feed stays above the tab bar', (
    tester,
  ) async {
    await _open(tester, android.current);
    await tester.drag(
      find.text('What are you running?').hitTestable().first,
      const Offset(0, -2400),
    );
    await tester.pumpAndSettle();

    final bar = tester.getRect(find.byType(OrbixaTabBar));
    final last = tester.getRect(find.byTooltip('Bookmark').hitTestable().last);
    expect(last.bottom, lessThanOrEqualTo(bar.top));
  }, variant: android);

  testWidgets('an iPhone feed sits just above the floating tab bar', (
    tester,
  ) async {
    await _open(tester, iphone.current);

    final bar = tester.getRect(find.byType(OrbixaTabBar));
    final feed = tester.getRect(find.byType(CatalogPane));
    expect(feed.bottom, lessThanOrEqualTo(bar.top));
    expect(bar.top - feed.bottom, lessThan(8));

    await tester.drag(
      find.text('What are you running?').hitTestable().first,
      const Offset(0, -2400),
    );
    await tester.pumpAndSettle();

    final endBar = tester.getRect(find.byType(OrbixaTabBar));
    final last = tester.getRect(find.byTooltip('Bookmark').hitTestable().last);
    expect(last.bottom, lessThanOrEqualTo(endBar.top));
    expect(endBar.top - last.bottom, lessThan(36));
  }, variant: iphone);
}
