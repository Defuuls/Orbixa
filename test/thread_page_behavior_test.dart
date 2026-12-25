import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/threads/thread_pane.dart';

/// Pins what the thread page does today, so splitting it up can't drop a
/// feature unnoticed. Refresh holding, muting by keyword, badges, archives and
/// restoring the reading position have their own test files.
Post _post(
  int id,
  String text, {
  String threadId = '100',
  List<int> replyTo = const [],
  String? posterId,
  bool image = false,
}) => Post(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: threadId,
  postId: '$id',
  timestamp: DateTime(2026, 12, 23, 9),
  subject: '$id' == threadId ? 'Home servers' : null,
  commentText: text,
  posterId: posterId,
  replyToIds: [for (final r in replyTo) '$r'],
  isOp: '$id' == threadId,
  attachments: [
    if (image)
      Attachment(
        attachmentId: 'img$id',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: threadId,
        postId: '$id',
        filename: 'photo$id',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'https://i.4cdn.org/g/$id.png',
        mediaKind: MediaKind.image,
      ),
  ],
);

Thread _thread(List<Post> posts) => Thread(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: posts.first.threadId,
  subject: 'Home servers',
  replyCount: posts.length - 1,
  opPost: posts.first,
  posts: posts,
);

/// 100 ← 101 ← 102, and 103 on its own with the only reply image.
final _chain = _thread([
  _post(100, 'What are you running?', posterId: 'OPID'),
  _post(101, '>>100\nOne mini PC', replyTo: [100], posterId: 'AAA'),
  _post(102, '>>101\nWhich model?', replyTo: [101]),
  _post(103, 'My rack', image: true),
]);

final _long = _thread([
  _post(100, 'What are you running?'),
  for (var i = 101; i < 160; i++) _post(i, 'Reply body $i'),
  _post(160, '>>100\nLast word', replyTo: [100]),
]);

/// Image tiles show a spinner until their download ends, which never happens
/// here, so `pumpAndSettle` would time out.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 12; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  late OrbixaDatabase db;
  late ProviderContainer container;

  Future<void> open(
    WidgetTester tester,
    Thread thread, {
    Size size = const Size(412, 900),
    void Function(ProviderContainer container)? before,
  }) async {
    db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    tester.view
      ..devicePixelRatio = 1
      ..physicalSize = size;
    addTearDown(tester.view.reset);

    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        threadProvider.overrideWith(
          (ref, key) async => ref.watch(
            selectedThreadSummaryProvider.select(
              (t) => t != null && threadKeyOf(t) == key ? t : null,
            ),
          ),
        ),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedThreadSummaryProvider.notifier).state = thread;
    before?.call(container);
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: SelectedThreadPane())),
      ),
    );
    await settle(tester);
  }

  ScrollController scroll(WidgetTester tester) =>
      tester.widget<ListView>(find.byType(ListView)).controller!;

  // Comments are selectable rich text, which find.text reads through its
  // EditableText.
  Finder body(String text) => find.textContaining(text, findRichText: true);

  Future<void> threadTool(WidgetTester tester, String label) async {
    await tester.tap(find.byTooltip('Thread tools'));
    await settle(tester);
    await tester.tap(find.text(label));
    await settle(tester);
  }

  group('header', () {
    testWidgets('sums up the thread', (tester) async {
      await open(tester, _chain);
      expect(find.text('/g/ · 4 posts · 1 media · Live'), findsOneWidget);
      expect(find.byTooltip('Isolate reply chain'), findsWidgets);
    });

    testWidgets('a phone reply keeps the name Anonymous whole', (tester) async {
      await open(tester, _chain, size: const Size(393, 852));
      expect(find.text('Anonymous'), findsWidgets);
      for (final element in find.text('Anonymous').evaluate()) {
        final paragraph = element.renderObject! as RenderParagraph;
        expect(paragraph.didExceedMaxLines, isFalse);
      }
      expect(find.text('ID:AAA'), findsOneWidget);
    });

    testWidgets('a phone reply keeps the full poster ID', (tester) async {
      final thread = _thread([
        _post(100, 'What are you running?'),
        _post(101, 'One mini PC', replyTo: [100], posterId: 'Kq3xPz9A'),
      ]);
      await open(tester, thread, size: const Size(393, 852));
      final paragraph =
          tester.renderObject(find.text('ID:Kq3xPz9A')) as RenderParagraph;
      expect(paragraph.didExceedMaxLines, isFalse);
      for (final element in find.text('Anonymous').evaluate()) {
        final name = element.renderObject! as RenderParagraph;
        expect(name.didExceedMaxLines, isFalse);
      }
      expect(find.text('No.101'), findsOneWidget);
    });

    testWidgets('the bookmark saves and removes the thread', (tester) async {
      await open(tester, _chain);
      expect(find.byTooltip('Bookmark'), findsNWidgets(2));
      await tester.tap(find.byTooltip('Bookmark').first);
      await tester.pump();
      expect(db.getFavorites().single.id, 'fourchan:g:100');
      expect(find.text('Bookmarked'), findsOneWidget);
      await settle(tester);

      await tester.tap(find.byTooltip('Remove bookmark').first);
      await tester.pump();
      expect(db.getFavorites(), isEmpty);
      expect(find.byTooltip('Bookmark'), findsNWidgets(2));
    });

    testWidgets('jumps to the bottom and back to the top', (tester) async {
      await open(tester, _long);
      await threadTool(tester, 'Jump to Bottom');
      expect(scroll(tester).offset, greaterThan(1000));
      await threadTool(tester, 'Jump to Top');
      expect(scroll(tester).offset, 0);
    });

    testWidgets('auto-refresh can be turned on and off', (tester) async {
      await open(tester, _chain);
      expect(container.read(threadAutoRefreshProvider), isFalse);
      await threadTool(tester, 'Auto-refresh (45s)');
      expect(container.read(threadAutoRefreshProvider), isTrue);
      await threadTool(tester, 'Disable auto-refresh');
      expect(container.read(threadAutoRefreshProvider), isFalse);
    });

    testWidgets('auto-refresh and refresh are off when offline', (
      tester,
    ) async {
      await open(
        tester,
        _chain,
        before: (c) => c.read(offlineOnlyProvider.notifier).state = true,
      );
      await threadTool(tester, 'Auto-refresh unavailable in Offline Mode');
      expect(container.read(threadAutoRefreshProvider), isFalse);
    });
  });

  group('filters', () {
    testWidgets('"Media only" keeps posts with images, and can be undone', (
      tester,
    ) async {
      await open(tester, _chain);
      await tester.tap(find.byTooltip('Media only'));
      await settle(tester);
      expect(body('My rack'), findsOneWidget);
      expect(body('What are you running?'), findsNothing);

      await tester.tap(find.byTooltip('Show all posts'));
      await settle(tester);
      expect(body('What are you running?'), findsOneWidget);
    });

    testWidgets('a reply chain follows replies to replies, and closes', (
      tester,
    ) async {
      await open(tester, _chain);
      await tester.tap(find.byTooltip('Isolate reply chain').first);
      await settle(tester);
      expect(find.text('Chain #100'), findsOneWidget);
      expect(body('Which model?'), findsOneWidget);
      expect(body('My rack'), findsNothing);

      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await settle(tester);
      expect(find.text('Chain #100'), findsNothing);
      expect(body('My rack'), findsOneWidget);

      await tester.tap(find.byTooltip('Isolate reply chain').first);
      await settle(tester);
      expect(body('My rack'), findsNothing);
      await tester.tap(find.text('Show all'));
      await settle(tester);
      expect(find.text('Chain #100'), findsNothing);
      expect(body('My rack'), findsOneWidget);
    });

    testWidgets('opening another thread clears the filters', (tester) async {
      await open(tester, _chain);
      await tester.tap(find.byTooltip('Media only'));
      await settle(tester);
      expect(body('What are you running?'), findsNothing);

      container.read(selectedThreadSummaryProvider.notifier).state = _thread([
        _post(200, 'A different thread', threadId: '200'),
      ]);
      await settle(tester);
      expect(body('A different thread'), findsOneWidget);
      expect(body('What are you running?'), findsNothing);
    });

    testWidgets('each thread keeps its own reading position', (tester) async {
      await open(tester, _long);
      scroll(tester).jumpTo(700);
      await settle(tester);

      final other = _thread([
        for (var i = 200; i < 240; i++) _post(i, 'Other $i', threadId: '200'),
      ]);
      container.read(selectedThreadSummaryProvider.notifier).state = other;
      await settle(tester);
      expect(body('Other 200'), findsOneWidget);

      container.read(selectedThreadSummaryProvider.notifier).state = _long;
      await settle(tester);
      expect(scroll(tester).offset, 700);
    });

    testWidgets('a dim-only rule fades a post without hiding it', (
      tester,
    ) async {
      await open(tester, _chain);
      container
          .read(filterRulesProvider.notifier)
          .addRule(pattern: 'which model', kind: 'keyword', dimOnly: true);
      await settle(tester);
      double opacityOf(String text) => tester
          .widgetList<Opacity>(
            find.ancestor(of: body(text), matching: find.byType(Opacity)),
          )
          .fold(1, (value, widget) => value * widget.opacity);
      expect(opacityOf('Which model?'), 0.45);
      expect(opacityOf('One mini PC'), 1);
      expect(find.textContaining('hidden by active'), findsNothing);
    });

    testWidgets('a filename rule hides posts by their file name', (
      tester,
    ) async {
      await open(tester, _chain);
      container
          .read(filterRulesProvider.notifier)
          .addRule(pattern: 'PHOTO103', kind: 'filename', dimOnly: false);
      await settle(tester);
      expect(body('My rack'), findsNothing);
      expect(find.text('1 post hidden by active filters'), findsOneWidget);
    });

    testWidgets('hiding every post offers to show them', (tester) async {
      await open(
        tester,
        _thread([_post(100, 'Only post here')]),
        before: (c) =>
            c.read(mutedKeywordsProvider.notifier).state = ['only post'],
      );
      expect(body('Only post here'), findsNothing);
      await tester.tap(find.text('Show Hidden Posts'));
      await settle(tester);
      expect(body('Only post here'), findsOneWidget);
    });
  });

  group('post menu', () {
    testWidgets('mutes a poster', (tester) async {
      await open(tester, _chain);
      await tester.tap(find.byTooltip('Post options').at(1));
      await settle(tester);
      await tester.tap(find.text('Mute Poster ID (AAA)'));
      await settle(tester);
      expect(container.read(mutedKeywordsProvider), ['AAA']);
      expect(body('One mini PC'), findsNothing);
      expect(find.text('1 muted post hidden'), findsOneWidget);
    });

    testWidgets('mutes a keyword, unless cancelled', (tester) async {
      await open(tester, _chain);
      Future<void> openDialog() async {
        await tester.tap(find.byTooltip('Post options').first);
        await settle(tester);
        await tester.tap(find.text('Mute Keyword from Post...'));
        await settle(tester);
        await tester.enterText(find.byType(TextField), ' model ');
      }

      await openDialog();
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(container.read(mutedKeywordsProvider), isEmpty);

      await openDialog();
      await tester.tap(find.widgetWithText(FilledButton, 'Mute'));
      await settle(tester);
      expect(container.read(mutedKeywordsProvider), ['model']);
      expect(body('Which model?'), findsNothing);
    });
  });

  group('quotes', () {
    /// Taps the `>>id` link inside a comment, not the pill above it.
    void tapQuoteLink(WidgetTester tester, String quote, Finder comment) {
      TapGestureRecognizer? link;
      tester.widget<SelectableText>(comment).textSpan!.visitChildren((span) {
        if (span is TextSpan && span.text == quote) {
          link = span.recognizer as TapGestureRecognizer?;
        }
        return link == null;
      });
      expect(link, isNotNull, reason: '$quote is not a link');
      link!.onTap!();
    }

    Finder comment(String text) => find.byWidgetPredicate(
      (w) =>
          w is SelectableText &&
          (w.textSpan?.toPlainText().contains(text) ?? false),
    );

    testWidgets('a quote in a comment jumps to that post', (tester) async {
      await open(tester, _long);
      await threadTool(tester, 'Jump to Bottom');
      expect(body('What are you running?'), findsNothing);

      tapQuoteLink(tester, '>>100', comment('Last word'));
      await settle(tester);
      await tester.tap(find.text('Jump to post'));
      await settle(tester);
      expect(body('What are you running?').hitTestable(), findsOneWidget);
    });

    testWidgets('on a phone, a preview walks back through quotes', (
      tester,
    ) async {
      await open(tester, _chain);
      tapQuoteLink(tester, '>>101', comment('Which model?'));
      await settle(tester);
      expect(find.text('Anonymous • No.101'), findsOneWidget);

      tapQuoteLink(tester, '>>100', comment('One mini PC').last);
      await settle(tester);
      expect(find.text('Anonymous • No.100'), findsOneWidget);
      expect(find.text('#101 › #100'), findsOneWidget);

      await tester.tap(find.byTooltip('Back to previous quote'));
      await settle(tester);
      expect(find.text('Anonymous • No.101'), findsOneWidget);
    });

    testWidgets('a phone preview can jump to its post', (tester) async {
      await open(tester, _long);
      await threadTool(tester, 'Jump to Bottom');
      tapQuoteLink(tester, '>>100', comment('Last word'));
      await settle(tester);
      await tester.tap(find.text('Jump to post'));
      await settle(tester);
      expect(find.text('Anonymous • No.100'), findsNothing);
      expect(body('What are you running?').hitTestable(), findsOneWidget);
    });

    testWidgets('on a wide window, the preview is a dialog', (tester) async {
      await open(tester, _long, size: const Size(1000, 800));
      await threadTool(tester, 'Jump to Bottom');
      tapQuoteLink(tester, '>>100', comment('Last word'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsOneWidget);
      expect(find.text('Anonymous • No.100'), findsOneWidget);

      await tester.tap(find.text('Close'));
      await settle(tester);
      expect(find.byType(AlertDialog), findsNothing);

      tapQuoteLink(tester, '>>100', comment('Last word'));
      await settle(tester);
      await tester.tap(find.text('Jump to post'));
      await settle(tester);
      expect(body('What are you running?').hitTestable(), findsOneWidget);
    });

    testWidgets('a quote of a missing post is not a link', (tester) async {
      await open(
        tester,
        _thread([
          _post(100, 'Start'),
          _post(101, '>>99\nGone', replyTo: [99]),
        ]),
      );
      TapGestureRecognizer? link;
      tester.widget<SelectableText>(comment('Gone')).textSpan!.visitChildren((
        span,
      ) {
        if (span is TextSpan && span.text == '>>99') {
          link = span.recognizer as TapGestureRecognizer?;
        }
        return link == null;
      });
      expect(link, isNull);
    });
  });

  testWidgets('J and K move between posts', (tester) async {
    await open(tester, _long, size: const Size(1000, 800));
    for (var i = 0; i < 30; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyJ);
      await settle(tester);
    }
    expect(body('Reply body 129').hitTestable(), findsOneWidget);
    final down = scroll(tester).offset;
    expect(down, greaterThan(0));
    for (var i = 0; i < 5; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.keyK);
      await settle(tester);
    }
    expect(scroll(tester).offset, lessThan(down));
  });
}
