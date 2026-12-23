@Tags(['screenshot'])
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../support/screenshots.dart';
import '../support/test_app.dart';

/// Pictures of the key screens. After a planned change to how the app looks,
/// update them on Linux with the Flutter version that CI uses:
///
///     flutter test --update-goldens test/screenshots
const _boards = [
  Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology'),
  Board(sourceId: 'fourchan', boardId: 'p', title: 'Photography'),
  Board(sourceId: 'fourchan', boardId: 'diy', title: 'Do It Yourself'),
  Board(sourceId: 'fourchan', boardId: 'ck', title: 'Food & Cooking'),
];

const _topics = [
  ('Home server general', 'What are you running, and what does it cost you?'),
  ('Mechanical keyboards', 'Finally finished the split board. Three weekends.'),
  ('Linux on old laptops', 'What is the oldest machine you still use daily?'),
];

String _picture(int id) => 'https://i.4cdn.org/g/$id.png';
String _thumbnail(int id) => 'https://i.4cdn.org/g/${id}s.jpg';

Attachment _attachment(String threadId, int id) => Attachment(
  attachmentId: '$id',
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: threadId,
  postId: '$id',
  filename: 'photo_$id',
  extension: 'png',
  mimeType: 'image/png',
  mediaUrl: _picture(id),
  thumbnailUrl: _thumbnail(id),
  width: 1600,
  height: 1000,
  fileSizeBytes: 842000,
  mediaKind: MediaKind.image,
);

List<Thread> _catalog() {
  // Half a minute in, so a slow run doesn't tip "4m" over to "5m".
  final now = DateTime.now().subtract(const Duration(seconds: 30));
  return [
    for (final (i, (subject, text)) in _topics.indexed)
      Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '${1000 * (i + 1)}',
        subject: subject,
        replyCount: 142 - i * 40,
        imageCount: 31 - i * 9,
        lastModified: now.subtract(Duration(minutes: 4 + i * 13)),
        opPost: Post(
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '${1000 * (i + 1)}',
          postId: '${1000 * (i + 1)}',
          timestamp: DateTime(2026, 12, 23, 9),
          subject: subject,
          commentText: text,
          isOp: true,
          attachments: [_attachment('${1000 * (i + 1)}', 1000 * (i + 1))],
        ),
      ),
  ];
}

Thread _thread({DateTime? startedAt}) {
  final start = startedAt ?? DateTime(2026, 12, 23, 9);
  final op = _catalog().first.opPost;
  Post reply(
    int id,
    String text, {
    List<int> replyTo = const [],
    bool picture = false,
  }) => Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '1000',
    postId: '$id',
    timestamp: start.add(Duration(minutes: id - 1000)),
    commentText: text,
    replyToIds: [for (final r in replyTo) '$r'],
    attachments: [if (picture) _attachment('1000', id)],
  );

  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '1000',
    subject: op.subject,
    replyCount: 4,
    imageCount: 2,
    opPost: op,
    posts: [
      op,
      reply(
        1007,
        '>>1000\nOne mini PC and two drives. Under ten watts.',
        replyTo: [1000],
      ),
      reply(
        1014,
        '>>1007\nWhich model? Mine idles at twenty.',
        replyTo: [1007],
      ),
      reply(1021, 'A rack is overkill, but it looks great.', picture: true),
      reply(1028, '>be me\n>buy a rack\nNo regrets.'),
    ],
  );
}

enum _Page {
  picker,
  home,
  search,
  results,
  saved,
  thread,
  media,
  drawer,
  settings,
}

void main() {
  late Directory cacheDir;

  setUpAll(loadScreenshotFonts);
  setUp(() => cacheDir = Directory.systemTemp.createTempSync('orbixa_shots_'));
  tearDown(() => cacheDir.deleteSync(recursive: true));

  void screenshot(
    TestLayout layout,
    _Page page, {
    ThemeMode theme = ThemeMode.dark,
  }) {
    final name = '${layout.name}_${page.name}_${theme.name}';
    testWidgets(
      name,
      (tester) async {
        final cache = DiskMediaCache(cacheDirectory: cacheDir.path);
        await tester.runAsync(
          () => seedPictures(cache, [
            for (final id in const [1000, 2000, 3000, 1021]) ...[
              _picture(id),
              _thumbnail(id),
            ],
          ]),
        );
        await pumpOrbixaApp(
          tester,
          layout: layout,
          boards: _boards,
          starredBoards: page == _Page.picker
              ? const []
              : _boards.take(2).toList(),
          savedThreads: [
            // Search shows how long ago a post was made.
            if (page != _Page.picker)
              _thread(
                startedAt: DateTime.now().subtract(
                  const Duration(hours: 3, minutes: 30),
                ),
              ),
          ],
          catalog: _catalog(),
          thread: _thread(),
          mediaCache: cache,
          savedSettings: {'orbixa_theme_mode': theme.name},
          settle: settleScreen,
        );

        Future<void> tap(Finder finder) async {
          await tester.tap(finder.hitTestable().first);
          await settleScreen(tester);
        }

        switch (page) {
          case _Page.picker || _Page.home:
            break;
          case _Page.search:
            await tap(find.text('Search'));
          case _Page.results:
            await tap(find.text('Search'));
            await tester.enterText(find.byType(TextField), 'drives');
            await settleScreen(tester);
          case _Page.saved:
            await tap(find.text('Saved'));
          case _Page.media:
            await tap(find.text('Media'));
            // The size of the cache is counted once the page opens.
            await settleScreen(
              tester,
              until: () => find.textContaining('Cache: 0 B').evaluate().isEmpty,
            );
          case _Page.settings:
            await tap(find.byTooltip('Navigation menu'));
            await tap(find.text('Settings'));
          case _Page.drawer:
            await tap(find.byTooltip('Navigation menu'));
          case _Page.thread:
            await tap(find.text('/g/'));
            await tap(find.text(_topics.first.$1));
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
        // The app holds timers for images and refresh; let them go.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      },
      variant: TestLayoutVariant({layout}),
      skip: !Platform.isLinux,
    );
  }

  for (final page in _Page.values) {
    screenshot(TestLayout.iPhone, page);
  }
  screenshot(TestLayout.iPhone, _Page.home, theme: ThemeMode.light);
  screenshot(TestLayout.iPhone, _Page.thread, theme: ThemeMode.light);
  screenshot(TestLayout.androidPhone, _Page.home);
  screenshot(TestLayout.androidPhone, _Page.thread);
  screenshot(TestLayout.linuxDesktop, _Page.thread);
  screenshot(TestLayout.linuxDesktop, _Page.search);
}
