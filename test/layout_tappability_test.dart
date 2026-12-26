import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/threads/thread_pane.dart';

import 'support/test_app.dart';

const _tech = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');
const _photo = Board(sourceId: 'fourchan', boardId: 'p', title: 'Photography');

Thread _thread() {
  Post post(int id, String text, {bool isOp = false}) => Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '9001',
    postId: '$id',
    timestamp: DateTime(2026, 12, 23, 9, id - 9001),
    subject: isOp ? 'Home server general' : null,
    commentText: text,
    isOp: isOp,
  );

  final posts = [
    post(9001, 'Post what you are running.', isOp: true),
    for (var i = 1; i <= 20; i++) post(9001 + i, 'Reply number $i'),
  ];
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '9001',
    subject: 'Home server general',
    replyCount: 20,
    opPost: posts.first,
    posts: posts,
  );
}

Future<void> _open(WidgetTester tester, TestLayout layout) {
  final thread = _thread();
  return pumpOrbixaApp(
    tester,
    layout: layout,
    boards: const [_tech, _photo],
    starredBoards: const [_tech, _photo],
    catalog: [thread],
    thread: thread,
  );
}

Finder _field(String hint) => find.byWidgetPredicate(
  (w) => w is TextField && (w.decoration?.hintText ?? '').startsWith(hint),
  description: 'text field "$hint"',
);

void main() {
  final phones = TestLayoutVariant({
    TestLayout.iPhone,
    TestLayout.androidPhone,
    TestLayout.narrowLinuxWindow,
  });

  testWidgets('Phone: page content starts below the header', (tester) async {
    await _open(tester, phones.current);

    final header = tester.getRect(find.byType(AppBar).first);
    final page = tester.getRect(find.byType(CatalogPane));
    expect(header.bottom, greaterThanOrEqualTo(phones.current.topInset + 56));
    expect(page.top, greaterThanOrEqualTo(header.bottom));
  }, variant: phones);

  testWidgets('Phone: every main control can be tapped', (tester) async {
    await _open(tester, phones.current);

    for (final tab in ['Home', 'Search', 'Saved', 'Media']) {
      expectTappable(appTab(tab), reason: '$tab tab');
    }
    expectTappable(
      find.byTooltip('Navigation menu'),
      reason: 'Navigation menu',
    );
    expectTappable(
      find.byTooltip('Filter and layout'),
      reason: 'Filter and layout',
    );
    // The tabs scroll beside the button on a narrow phone.
    await tester.ensureVisible(find.text('/p/').first);
    await tester.pumpAndSettle();
    expectTappable(find.text('/p/'), reason: 'Starred board tab');

    await tapAppTab(tester, 'Search');
    await tester.pumpAndSettle();
    expectTappable(_field('Search boards'), reason: 'Search field');
    expectTappable(
      find.byType(DropdownButtonFormField<String>),
      reason: 'Source picker',
    );
    expectTappable(
      find.byTooltip('Sync from imageboards.net'),
      reason: 'Sync sources',
    );

    await tester.tap(find.text('/g/ — Technology'));
    await tester.pumpAndSettle();
    expectTappable(find.byTooltip('Back'), reason: 'Back');
    expectTappable(_field('Filter /g/'), reason: 'Catalog filter');
    expectTappable(find.byTooltip('Refresh'), reason: 'Refresh');
    expectTappable(
      find.byTooltip('Switch to Media Grid View'),
      reason: 'Grid toggle',
    );

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expectTappable(find.byTooltip('Bookmark'), reason: 'Bookmark');
    expectTappable(find.byTooltip('Media only'), reason: 'Media only');
    expectTappable(find.byTooltip('Thread tools'), reason: 'Thread menu');

    await tapAppTab(tester, 'Media');
    await tester.pumpAndSettle();
    expectTappable(find.text('Grid'), reason: 'Media grid and wall switch');

    await openSettings(tester);
    expectTappable(_field('Search settings'), reason: 'Settings search');
  }, variant: phones);

  final desktop = TestLayoutVariant({TestLayout.linuxDesktop});
  testWidgets('Desktop: every main control can be tapped', (tester) async {
    await _open(tester, desktop.current);

    expect(find.byType(NavigationRail), findsNothing);
    for (final tab in ['Home', 'Search', 'Saved', 'Media']) {
      expectTappable(appTab(tab), reason: '$tab tab');
    }
    expectTappable(
      find.byTooltip('Navigation menu'),
      reason: 'Navigation menu',
    );
    expectTappable(find.text('/p/'), reason: 'Starred board tab');
    await tester.tap(find.text('/g/').hitTestable().first);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter and layout'));
    await tester.pumpAndSettle();
    expectTappable(_field('Filter /g/'), reason: 'Catalog filter');
    expectTappable(
      find.byTooltip('Switch to Media Grid View'),
      reason: 'Grid toggle',
    );
    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expectTappable(find.byTooltip('Bookmark'), reason: 'Bookmark');
    expectTappable(find.byTooltip('Back'), reason: 'Back');
  }, variant: desktop);

  testWidgets('Desktop: one centered feed column, replaced by an open thread', (
    tester,
  ) async {
    await _open(tester, desktop.current);

    expect(find.byType(ThreadPane), findsNothing);
    final feed = tester.getRect(find.byType(CatalogPane));
    expect(feed.width, lessThanOrEqualTo(600));
    expect(feed.center.dx, closeTo(1280 / 2, 8));
    await tester.tap(find.byTooltip('Navigation menu'));
    await tester.pumpAndSettle();
    final panelBoard = find.descendant(
      of: find.byType(Drawer),
      matching: find.text('/p/ — Photography'),
    );
    expectTappable(panelBoard, reason: 'Starred board in the drawer');

    await tester.tap(panelBoard);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter and layout'));
    await tester.pumpAndSettle();
    expectTappable(_field('Filter /p/'), reason: 'Feed of that board');

    await tester.tap(find.text('Home server general').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byType(CatalogPane).hitTestable(), findsNothing);
    final thread = tester.getRect(find.byType(ThreadPane));
    expect(thread.width, lessThanOrEqualTo(600));
    expect(thread.center.dx, closeTo(1280 / 2, 8));
    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();
    expect(find.byType(CatalogPane).hitTestable(), findsOneWidget);
  }, variant: desktop);
}
