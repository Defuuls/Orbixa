import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/media/orbixa_local_image.dart';

import 'support/screenshots.dart';
import 'support/test_app.dart';

/// Stealth Privacy Mode has to cover every thumbnail, on every page.
const _stealth = {'orbixa_stealth_privacy_mode': true};
const _board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

String _thumbnail(int id) => 'https://i.4cdn.org/g/${id}s.jpg';

Attachment _picture(int id) => Attachment(
  attachmentId: '$id',
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: '1',
  postId: '$id',
  filename: 'photo_$id',
  extension: 'png',
  mimeType: 'image/png',
  mediaUrl: 'https://i.4cdn.org/g/$id.png',
  thumbnailUrl: _thumbnail(id),
  width: 1600,
  height: 1000,
  mediaKind: MediaKind.image,
);

Post _post(int id, List<int> pictures, {bool isOp = false}) => Post(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: '1',
  postId: '$id',
  timestamp: DateTime(2026, 12, 23, 9),
  subject: isOp ? 'Stealth thread' : null,
  commentText: 'Post $id',
  isOp: isOp,
  attachments: [for (final p in pictures) _picture(p)],
);

final _op = _post(1, [10], isOp: true);

/// One post with a single picture and one with a group of three.
final _thread = Thread(
  sourceId: 'fourchan',
  boardId: 'g',
  threadId: '1',
  subject: 'Stealth thread',
  replyCount: 1,
  opPost: _op,
  posts: [
    _op,
    _post(2, [20, 21, 22]),
  ],
);

/// Pictures on screen that are painted without a blur.
List<Element> _clearPictures() =>
    find.byType(RawImage).evaluate().where((picture) {
      if ((picture.widget as RawImage).image == null) return false;
      var blurred = false;
      picture.visitAncestorElements((ancestor) {
        final widget = ancestor.widget;
        blurred = widget is ImageFiltered && widget.enabled;
        return !blurred;
      });
      return !blurred;
    }).toList();

void main() {
  late Directory dir;
  final layouts = TestLayoutVariant({
    TestLayout.iPhone,
    TestLayout.linuxDesktop,
  });

  setUp(() => dir = Directory.systemTemp.createTempSync('orbixa_stealth_'));
  tearDown(() => dir.deleteSync(recursive: true));

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  Future<void> open(
    WidgetTester tester, {
    Map<String, Object> settings = _stealth,
  }) async {
    final cache = DiskMediaCache(cacheDirectory: dir.path);
    await tester.runAsync(
      () => seedPictures(cache, [
        for (final id in const [10, 20, 21, 22]) ...[
          _thumbnail(id),
          'https://i.4cdn.org/g/$id.png',
        ],
      ]),
    );
    await pumpOrbixaApp(
      tester,
      layout: layouts.current,
      boards: const [_board],
      starredBoards: const [_board],
      savedThreads: [_thread],
      catalog: [_thread],
      thread: _thread,
      mediaCache: cache,
      savedSettings: settings,
      settle: settleScreen,
    );
  }

  Future<void> openThread(WidgetTester tester) async {
    await tester.tap(find.text('Stealth thread').hitTestable().first);
    await settleScreen(tester);
  }

  testWidgets('covers the pictures of the feed and of a thread', (
    tester,
  ) async {
    await open(tester);
    expect(find.byType(RawImage), findsWidgets);
    expect(_clearPictures(), isEmpty, reason: 'Home shows a clear picture');

    await openThread(tester);
    expect(find.text('Post 2'), findsWidgets);
    expect(find.byTooltip('Reveal blurred media'), findsWidgets);
    expect(_clearPictures(), isEmpty, reason: 'a thread shows one');
    await close(tester);
  }, variant: layouts);

  testWidgets('covers the pictures of bookmarks', (tester) async {
    await open(tester);
    await tester.tap(find.text('Saved').hitTestable().first);
    await settleScreen(tester);
    expect(find.text('Bookmarks'), findsOneWidget);
    expect(find.byType(RawImage), findsWidgets);
    expect(_clearPictures(), isEmpty);
    await close(tester);
  }, variant: layouts);

  testWidgets('leaves pictures clear while the mode is off', (tester) async {
    await open(tester, settings: const {});
    await openThread(tester);
    expect(_clearPictures(), isNotEmpty);
    expect(find.byTooltip('Reveal blurred media'), findsNothing);
    await close(tester);
  }, variant: layouts);

  group('one picture', () {
    late File file;

    setUp(() {
      file = File('${dir.path}/picture.png')
        ..writeAsBytesSync(img.encodePng(img.Image(width: 40, height: 40)));
    });

    Future<ProviderContainer> show(WidgetTester tester, Widget picture) async {
      final container = ProviderContainer();
      addTearDown(container.dispose);
      container.read(stealthPrivacyModeProvider.notifier).state = true;
      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            // A Wrap gives no height, as in an archived thread.
            home: Scaffold(body: Wrap(children: [picture])),
          ),
        ),
      );
      await settleScreen(tester);
      return container;
    }

    for (final (name, build) in <(String, Widget Function(bool blur))>[
      (
        'a saved file',
        (blur) => OrbixaLocalImage(
          file: file,
          width: 88,
          height: 88,
          blurInStealth: blur,
        ),
      ),
      (
        'a cached picture',
        (blur) => OrbixaCachedImage(
          url: file.uri.toString(),
          width: 88,
          height: 88,
          blurInStealth: blur,
        ),
      ),
    ]) {
      testWidgets('$name is covered and keeps its size', (tester) async {
        await show(tester, build(true));
        expect(_clearPictures(), isEmpty);
        expect(tester.getSize(find.byType(RawImage)), const Size(88, 88));
      });

      testWidgets('$name stays clear where the reader opened it', (
        tester,
      ) async {
        await show(tester, build(false));
        expect(_clearPictures(), hasLength(1));
      });
    }

    testWidgets('is revealed by a tap, and covered when the mode comes back', (
      tester,
    ) async {
      final container = await show(
        tester,
        OrbixaLocalImage(file: file, width: 88, height: 88),
      );
      await tester.tap(find.byTooltip('Reveal blurred media'));
      await tester.pump();
      expect(_clearPictures(), hasLength(1));

      final mode = container.read(stealthPrivacyModeProvider.notifier);
      mode.state = false;
      await tester.pump();
      mode.state = true;
      await tester.pump();
      expect(_clearPictures(), isEmpty);
    });

    testWidgets('is clear only while the mouse is over it', (tester) async {
      await show(tester, OrbixaLocalImage(file: file, width: 88, height: 88));
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(400, 400));
      await mouse.moveTo(tester.getCenter(find.byType(RawImage)));
      await tester.pump();
      expect(_clearPictures(), hasLength(1));
      await mouse.moveTo(const Offset(400, 400));
      await tester.pump();
      expect(_clearPictures(), isEmpty);
      await mouse.removePointer();
    });
  });
}
