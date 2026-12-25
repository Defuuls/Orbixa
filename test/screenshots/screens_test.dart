@Tags(['screenshot'])
library;

import 'dart:io';

import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/features/threads/post_row.dart';

import '../support/screenshots.dart';
import '../support/test_app.dart';

/// Pictures of the key screens. After a planned change to how the app looks,
/// update them on Linux with the Flutter version that CI uses:
///
///     flutter test --update-goldens test/screenshots
/// The time in every picture, so that "4m" stays "4m".
final _now = DateTime(2026, 12, 23, 12, 30);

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
  return [
    for (final (i, (subject, text)) in _topics.indexed)
      Thread(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '${1000 * (i + 1)}',
        subject: subject,
        replyCount: 142 - i * 40,
        imageCount: 31 - i * 9,
        lastModified: _now.subtract(Duration(minutes: 4 + i * 13)),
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

Thread _thread() {
  final op = _catalog().first.opPost;
  Post reply(
    int id,
    String text, {
    List<int> replyTo = const [],
    bool picture = false,
    String? posterId,
  }) => Post(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '1000',
    postId: '$id',
    timestamp: op.timestamp.add(Duration(minutes: id - 1000)),
    commentText: text,
    posterId: posterId,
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
        posterId: 'Kq3xPz9A',
      ),
      reply(
        1014,
        '>>1007\nWhich model? Mine idles at twenty.',
        replyTo: [1007],
        posterId: 'v7LmT0eR',
      ),
      reply(1021, 'A rack is overkill, but it looks great.', picture: true),
      reply(1028, '>be me\n>buy a rack\nNo regrets.'),
    ],
  );
}

enum _Page {
  picker,
  home,
  scrolled,
  search,
  results,
  saved,
  thread,
  replies,
  media,
  drawer,
  settings,
  privacy,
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
      (tester) => withClock(Clock.fixed(_now), () async {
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
          savedThreads: [if (page != _Page.picker) _thread()],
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
          case _Page.scrolled:
            await tester.drag(
              find.text(_topics.first.$1).first,
              const Offset(0, -200),
            );
            await settleScreen(tester);
          case _Page.search:
            await tap(appTab('Search'));
          case _Page.results:
            await tap(appTab('Search'));
            await tester.enterText(find.byType(TextField), 'drives');
            await settleScreen(tester);
          case _Page.saved:
            await tap(appTab('Saved'));
          case _Page.media:
            await tap(appTab('Media'));
            // The size of the cache is counted once the page opens.
            await settleScreen(
              tester,
              until: () =>
                  find.byTooltip('Clear cache · 0 B').evaluate().isEmpty,
            );
          case _Page.settings || _Page.privacy:
            if (layout != TestLayout.linuxDesktop) {
              await tap(find.byTooltip('Navigation menu'));
            }
            await tap(find.text('Settings'));
            if (page == _Page.privacy) await tap(find.text('Privacy'));
          case _Page.drawer:
            await tap(find.byTooltip('Navigation menu'));
          case _Page.thread || _Page.replies:
            await tap(find.text('/g/'));
            await tap(find.text(_topics.first.$1));
            if (page == _Page.replies) {
              await tester.drag(
                find.byType(PostRow).first,
                const Offset(0, -470),
              );
              await settleScreen(tester);
            }
        }
        await expectLater(
          find.byType(MaterialApp),
          matchesGoldenFile('goldens/$name.png'),
        );
        // The app holds timers for images and refresh; let them go.
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 5));
      }),
      variant: TestLayoutVariant({layout}),
      skip: !Platform.isLinux,
    );
  }

  for (final page in _Page.values) {
    screenshot(TestLayout.iPhone, page);
  }
  // The white theme on each kind of page.
  for (final page in [_Page.home, _Page.search, _Page.saved, _Page.settings]) {
    screenshot(TestLayout.iPhone, page, theme: ThemeMode.light);
  }
  screenshot(TestLayout.linuxDesktop, _Page.home, theme: ThemeMode.light);
  screenshot(TestLayout.iPhone, _Page.thread, theme: ThemeMode.light);
  screenshot(TestLayout.androidPhone, _Page.home);
  screenshot(TestLayout.androidPhone, _Page.thread);
  screenshot(TestLayout.linuxDesktop, _Page.home);
  screenshot(TestLayout.linuxDesktop, _Page.thread);
  screenshot(TestLayout.linuxDesktop, _Page.search);
  screenshot(TestLayout.linuxDesktop, _Page.settings);
}
