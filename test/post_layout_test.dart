import 'package:clock/clock.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/format.dart';
import 'package:orbixa/app/post_actions.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/app/theme.dart';
import 'package:orbixa/app/widgets/orbixa_avatar.dart';
import 'package:orbixa/app/widgets/post_layout.dart';
import 'package:orbixa/features/catalogs/catalog_rows.dart';
import 'package:orbixa/features/threads/post_row.dart';
import 'package:orbixa/platform/platform_bridge.dart';
import 'package:orbixa/plugins/registry/plugin_registry.dart';

import 'support/test_app.dart';

Thread _thread({
  String boardId = 'g',
  String sourceId = 'fourchan',
  bool isSticky = false,
}) {
  Post post(String id, {bool isOp = false, String? posterId, int media = 0}) =>
      Post(
        sourceId: sourceId,
        boardId: boardId,
        threadId: '100',
        postId: id,
        timestamp: DateTime(2026, 12, 23, 9),
        commentText: 'Text of $id',
        isOp: isOp,
        posterId: posterId,
        replyToIds: [if (id == '101') '100'],
        attachments: [
          for (var i = 0; i < media; i++)
            Attachment(
              attachmentId: '$id-$i',
              sourceId: sourceId,
              boardId: boardId,
              threadId: '100',
              postId: id,
              filename: 'file$i',
              extension: 'png',
              mimeType: 'image/png',
              mediaUrl: '',
              thumbnailUrl: '',
              mediaKind: MediaKind.image,
            ),
        ],
      );
  final op = post('100', isOp: true);
  return Thread(
    sourceId: sourceId,
    boardId: boardId,
    threadId: '100',
    subject: 'Keyboards',
    replyCount: 12,
    imageCount: 7,
    isSticky: isSticky,
    opPost: op,
    posts: [
      op,
      post('101', posterId: 'AbC', media: 2),
      post('102', posterId: 'AbC'),
      post('103'),
    ],
  );
}

/// Answers the share sheet, and records what was copied.
class _Device {
  _Device(WidgetTester tester, {required this.hasShareSheet}) {
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(
      const MethodChannel('com.orbixa/platform'),
      (call) async {
        if (call.method != 'shareLink') return null;
        if (!hasShareSheet) throw MissingPluginException();
        shared.add((call.arguments as Map)['url'] as String);
        return true;
      },
    );
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') {
        copied.add((call.arguments as Map)['text'] as String);
      }
      return null;
    });
    addTearDown(() {
      messenger.setMockMethodCallHandler(
        const MethodChannel('com.orbixa/platform'),
        null,
      );
      messenger.setMockMethodCallHandler(SystemChannels.platform, null);
    });
  }

  final bool hasShareSheet;
  final shared = <String>[];
  final copied = <String>[];
}

Widget _host(Widget child, {double width = 360, double textScale = 1}) =>
    ProviderScope(
      child: MaterialApp(
        theme: OrbixaTheme.dark(),
        home: Scaffold(
          body: MediaQuery.withClampedTextScaling(
            minScaleFactor: textScale,
            child: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(width: width, child: child),
            ),
          ),
        ),
      ),
    );

Widget _feedRow({
  Thread? thread,
  bool isBookmarked = false,
  bool isLocallyArchived = false,
  VoidCallback? onTap,
  VoidCallback? onToggleBookmark,
  VoidCallback? onShare,
  VoidCallback? onHide,
}) => TimelineThreadRow(
  thread: thread ?? _thread(),
  attachment: null,
  selected: false,
  isBookmarked: isBookmarked,
  isLocallyArchived: isLocallyArchived,
  fullHeightMedia: false,
  onTap: onTap ?? () {},
  onToggleBookmark: onToggleBookmark ?? () {},
  onShare: onShare,
  onHide: onHide ?? () {},
);

void main() {
  group('avatar', () {
    test('white text is readable on every colour', () {
      for (var i = 0; i < 2000; i++) {
        final ratio = 1.05 / (avatarColor('seed$i').computeLuminance() + 0.05);
        expect(ratio, greaterThanOrEqualTo(4.5), reason: 'seed$i');
      }
    });

    test('a seed keeps its colour in later versions', () {
      expect(avatarColor('AbC'), avatarColor('AbC'));
      expect(avatarColor('AbC'), isNot(avatarColor('AbD')));
      expect(
        avatarColor('fourchan:g').toARGB32().toRadixString(16),
        'ff22773c',
      );
    });

    testWidgets('has a colour with a poster ID and is grey without', (
      tester,
    ) async {
      Color colorOf(Finder avatar) {
        final box = tester.widget<Container>(
          find.descendant(of: avatar, matching: find.byType(Container)),
        );
        return (box.decoration! as BoxDecoration).color!;
      }

      await tester.pumpWidget(
        _host(
          Column(
            children: [
              OrbixaAvatar.poster('AbC', key: const Key('id')),
              OrbixaAvatar.poster('', key: const Key('blank')),
              OrbixaAvatar.poster(null, key: const Key('none')),
              OrbixaAvatar.poster(
                null,
                key: const Key('anon'),
                sourceId: 'fourchan',
                boardId: 'g',
              ),
            ],
          ),
        ),
      );
      expect(colorOf(find.byKey(const Key('id'))), avatarColor('AbC'));
      final grey = OrbixaTheme.dark().colorScheme.surfaceContainerHighest;
      expect(colorOf(find.byKey(const Key('blank'))), grey);
      expect(colorOf(find.byKey(const Key('none'))), grey);
      expect(colorOf(find.byKey(const Key('anon'))), avatarColor('fourchan:g'));
      expect(find.text('/g/'), findsOneWidget);
    });

    testWidgets('fits a long board name', (tester) async {
      await tester.pumpWidget(
        _host(
          Align(
            child: OrbixaAvatar.board(sourceId: 's', boardId: 'technology'),
          ),
          textScale: 3,
        ),
      );
      expect(tester.takeException(), isNull);
      expect(
        tester.getSize(find.byType(OrbixaAvatar)),
        const Size.square(OrbixaAvatar.size),
      );
    });
  });

  group('short age', () {
    final now = DateTime(2026, 12, 23, 12);
    for (final (age, expected) in const [
      (Duration(hours: -2), 'now'),
      (Duration(seconds: 59), 'now'),
      (Duration(minutes: 1), '1m'),
      (Duration(minutes: 59), '59m'),
      (Duration(hours: 23), '23h'),
      (Duration(days: 29), '29d'),
      (Duration(days: 30), '1mo'),
      (Duration(days: 364), '12mo'),
      (Duration(days: 365), '1y'),
      (Duration(days: 4000), '10y'),
    ]) {
      test('$age is $expected', () {
        withClock(Clock.fixed(now), () {
          expect(formatShortAge(now.subtract(age)), expected);
          expect(
            formatAge(now.subtract(age)),
            expected == 'now' ? 'just now' : '$expected ago',
          );
        });
      });
    }
  });

  test('file sizes', () {
    expect(formatBytes(-1), '0 B');
    expect(formatBytes(0), '0 B');
    expect(formatBytes(1023), '1023 B');
    expect(formatBytes(1024), '1 KB');
    expect(formatBytes(1572864), '1.5 MB');
    expect(formatBytes(3 * 1024 * 1024 * 1024), '3.00 GB');
  });

  group('feed row', () {
    testWidgets('shows the board, the counts and no share without a link', (
      tester,
    ) async {
      await tester.pumpWidget(_host(_feedRow()));
      expect(find.text('/g/'), findsWidgets);
      expect(find.text('Keyboards'), findsOneWidget);
      expect(find.bySemanticsLabel('12 replies'), findsOneWidget);
      expect(find.bySemanticsLabel('7 media'), findsOneWidget);
      expect(find.byTooltip('Share link'), findsNothing);
    });

    testWidgets('buttons act without opening the thread', (tester) async {
      final log = <String>[];
      await tester.pumpWidget(
        _host(
          _feedRow(
            onTap: () => log.add('open'),
            onToggleBookmark: () => log.add('bookmark'),
            onShare: () => log.add('share'),
            onHide: () => log.add('hide'),
          ),
        ),
      );
      await tester.tap(find.byTooltip('Bookmark'));
      await tester.tap(find.byTooltip('Share link'));
      await tester.tap(find.byTooltip('Thread options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hide thread'));
      await tester.pumpAndSettle();
      expect(log, ['bookmark', 'share', 'hide']);

      await tester.tap(find.bySemanticsLabel('12 replies'));
      expect(log.last, 'open');
    });

    testWidgets('shows a bookmarked, sticky and saved thread as such', (
      tester,
    ) async {
      await tester.pumpWidget(
        _host(
          _feedRow(
            thread: _thread(isSticky: true),
            isBookmarked: true,
            isLocallyArchived: true,
          ),
        ),
      );
      expect(find.byTooltip('Remove bookmark'), findsOneWidget);
      expect(find.text('Sticky'), findsOneWidget);
      expect(find.text('Saved'), findsOneWidget);
    });

    for (final (width, textScale) in const [
      (180.0, 1.0),
      (320.0, 2.0),
      (320.0, 3.2),
    ]) {
      testWidgets('fits $width wide with text at ${textScale}x', (
        tester,
      ) async {
        await tester.pumpWidget(
          _host(
            _feedRow(onShare: () {}),
            width: width,
            textScale: textScale,
          ),
        );
        expect(tester.takeException(), isNull);
        expectTappable(find.byTooltip('Bookmark'), reason: 'Bookmark');
        expectTappable(find.byTooltip('Share link'), reason: 'Share');
      });
    }
  });

  group('action bar', () {
    test('is empty when there is nothing to show', () {
      expect(const PostActionBar().isEmpty, isTrue);
      expect(const PostActionBar(replies: 0).isEmpty, isFalse);
      expect(PostActionBar(onShare: () {}).isEmpty, isFalse);
    });

    testWidgets('one reply is not plural', (tester) async {
      await tester.pumpWidget(_host(const PostActionBar(replies: 1)));
      expect(find.bySemanticsLabel('1 reply'), findsOneWidget);
    });
  });

  group('in the app', () {
    final phone = TestLayoutVariant({TestLayout.androidPhone});
    const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Tech');

    Future<void> openThread(
      WidgetTester tester, {
      String sourceId = 'fourchan',
    }) async {
      final thread = _thread(sourceId: sourceId);
      await pumpOrbixaApp(
        tester,
        layout: phone.current,
        boards: const [board],
        starredBoards: const [board],
        catalog: [thread],
        thread: thread,
      );
      await tester.tap(find.text('Keyboards'));
      await tester.pumpAndSettle();
    }

    Finder inPost(String id, Finder finder) => find.descendant(
      of: find.byWidgetPredicate((w) => w is PostRow && w.post.postId == id),
      matching: finder,
    );

    testWidgets('sharing the first post shares the thread', (tester) async {
      final device = _Device(tester, hasShareSheet: true);
      await openThread(tester);
      await tester.tap(inPost('100', find.byTooltip('Share link')));
      await tester.pumpAndSettle();
      expect(device.shared, ['https://boards.4chan.org/g/thread/100']);
      expect(device.copied, isEmpty);
    }, variant: phone);

    testWidgets('sharing a reply points at it', (tester) async {
      final device = _Device(tester, hasShareSheet: true);
      await openThread(tester);
      final share = inPost('101', find.byTooltip('Share link'));
      await tester.ensureVisible(share);
      await tester.pumpAndSettle();
      await tester.tap(share);
      await tester.pumpAndSettle();
      expect(device.shared, ['https://boards.4chan.org/g/thread/100#p101']);
    }, variant: phone);

    testWidgets('without a share sheet the link is copied', (tester) async {
      final device = _Device(tester, hasShareSheet: false);
      await openThread(tester);
      await tester.tap(inPost('100', find.byTooltip('Share link')));
      await tester.pumpAndSettle();
      expect(device.copied, ['https://boards.4chan.org/g/thread/100']);
      expect(find.text('Link copied'), findsOneWidget);
    }, variant: phone);

    testWidgets('a site without known addresses has no share button', (
      tester,
    ) async {
      await openThread(tester, sourceId: 'gone');
      expect(inPost('100', find.byTooltip('Bookmark')), findsOneWidget);
      expect(find.byTooltip('Share link'), findsNothing);
    }, variant: phone);

    testWidgets('only the first post bookmarks, and replies count media', (
      tester,
    ) async {
      await openThread(tester);
      expect(inPost('100', find.byTooltip('Bookmark')), findsOneWidget);
      await tester.ensureVisible(inPost('101', find.byTooltip('Share link')));
      await tester.pumpAndSettle();
      expect(inPost('101', find.byTooltip('Bookmark')), findsNothing);
      expect(inPost('101', find.bySemanticsLabel('2 media')), findsOneWidget);
      expect(find.byType(OrbixaAvatar), findsWidgets);
    }, variant: phone);
  });

  test('a link needs a known site with its plugin turned on', () {
    final registry = PluginRegistry();
    final container = ProviderContainer(
      overrides: [
        sourcesProvider.overrideWith((_) => const []),
        pluginRegistryProvider.overrideWithValue(registry),
      ],
    );
    addTearDown(container.dispose);
    expect(container.read(threadLinksProvider).of(_thread()), isNull);
  });

  testWidgets('a failing share sheet counts as none', (tester) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('com.orbixa/platform'),
      (_) async => throw PlatformException(code: 'broken'),
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        const MethodChannel('com.orbixa/platform'),
        null,
      ),
    );
    expect(
      await const PlatformBridge().shareLink(Uri.parse('https://a.example/')),
      isFalse,
    );
  });
}
