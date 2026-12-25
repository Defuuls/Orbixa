import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/threads/post_reveal.dart';
import 'package:orbixa/features/threads/post_row.dart';
import 'package:orbixa/features/threads/thread_pane.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Posts from one line to several screens long, some with a picture.
Thread _thread(int count, int seed) {
  final random = Random(seed);
  final posts = [
    for (var i = 0; i < count; i++)
      Post(
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '100',
        postId: '${100 + i}',
        timestamp: DateTime(2026, 12, 24),
        isOp: i == 0,
        commentText:
            'Post $i ${'word ' * (pow(random.nextDouble(), 4) * 900).round()}',
      ),
  ];
  return Thread(
    sourceId: 'fourchan',
    boardId: 'g',
    threadId: '100',
    subject: 'Long thread',
    opPost: posts.first,
    posts: posts,
  );
}

void main() {
  // The search used to draw its guesses. One past the end of the list left the
  // screen blank, and a long way down it gave up before the reply.
  for (final (read, arrived, place) in [
    (30, 2, 'top'),
    (30, 40, 'middle'),
    (80, 2, 'top'),
    (80, 40, 'top'),
  ]) {
    for (final seed in [1, 2]) {
      testWidgets(
        '$arrived new replies to $read posts open from the $place with no '
        'blank screen, #$seed',
        (tester) async {
          SharedPreferences.setMockInitialValues({});
          tester.view
            ..devicePixelRatio = 1
            ..physicalSize = const Size(393, 852);
          addTearDown(tester.view.reset);
          final db = OrbixaDatabase.openInMemory();
          addTearDown(db.close);
          var thread = _thread(read, seed);
          final container = ProviderContainer(
            overrides: [
              databaseProvider.overrideWithValue(db),
              threadProvider.overrideWith((_, _) async => thread),
            ],
          );
          addTearDown(container.dispose);
          container.read(selectedThreadSummaryProvider.notifier).state = thread;
          final screen = GlobalKey();
          await tester.pumpWidget(
            UncontrolledProviderScope(
              container: container,
              child: RepaintBoundary(
                key: screen,
                child: const MaterialApp(
                  home: Scaffold(body: SelectedThreadPane()),
                ),
              ),
            ),
          );
          await tester.pumpAndSettle();
          final scroll = tester
              .widget<ListView>(find.byType(ListView))
              .controller!;
          if (place == 'middle') {
            scroll.jumpTo(scroll.position.maxScrollExtent / 2);
            await tester.pumpAndSettle();
          }

          thread = _thread(read + arrived, seed);
          await tester.tap(find.byTooltip('Thread tools'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Refresh Thread'));
          await tester.pumpAndSettle();

          final list = tester.getRect(find.byType(ListView));
          // The pixels where the posts are.
          Future<Uint8List> posts() async {
            final boundary =
                screen.currentContext!.findRenderObject()!
                    as RenderRepaintBoundary;
            final data = await tester.runAsync(() async {
              final image = await boundary.toImage();
              final data = await image.toByteData();
              image.dispose();
              return data!;
            });
            final row = 393 * 4;
            return data!.buffer.asUint8List(
              list.top.ceil() * row,
              (list.height.floor() - 1) * row,
            );
          }

          await tester.tap(find.byKey(const ValueKey('thread_refresh_pill')));
          final freeze = tester
              .widget<SnapshotWidget>(
                find
                    .ancestor(
                      of: find.byType(ListView),
                      matching: find.byType(SnapshotWidget),
                    )
                    .first,
              )
              .controller;
          var searching = 0;
          late Uint8List held;
          for (var frame = 0; frame < 30; frame++) {
            await tester.pump(const Duration(milliseconds: 16));
            if (freeze.allowSnapshotting) {
              searching++;
              final now = await posts();
              if (searching == 1) held = now;
              // Drawing the held picture rounds a colour. Board-name labels
              // on the avatars can differ by a little more than a plain icon.
              for (var i = 0; i < now.length; i++) {
                if ((now[i] - held[i]).abs() > 12) {
                  fail('The posts changed during the search, frame $searching');
                }
              }
              continue;
            }
            final rows =
                find
                    .byType(PostRow)
                    .evaluate()
                    .map((e) {
                      final box = e.renderObject! as RenderBox;
                      return box.localToGlobal(Offset.zero) & box.size;
                    })
                    .where((r) => r.overlaps(list))
                    .toList()
                  ..sort((a, b) => a.top.compareTo(b.top));
            var bottom = list.top;
            for (final row in rows) {
              // Room for the "New since last visit" line.
              expect(row.top - bottom, lessThan(60));
              bottom = max(bottom, row.bottom);
            }
            expect(list.bottom - bottom, lessThan(60));
          }
          // Without a search this would not test anything.
          expect(searching, inInclusiveRange(2, 20));
          final reply = find.textContaining('Post $read ', findRichText: true);
          expect(tester.getRect(reply.first).overlaps(list), isTrue);
        },
        variant: TargetPlatformVariant.only(TargetPlatform.iOS),
      );
    }
  }

  group('revealRow', () {
    const count = 400;
    late ScrollController controller;
    late SnapshotController freeze;
    late List<GlobalKey> keys;

    Future<void> pumpList(WidgetTester tester) async {
      controller = ScrollController();
      freeze = SnapshotController();
      addTearDown(controller.dispose);
      addTearDown(freeze.dispose);
      keys = [for (var i = 0; i < count; i++) GlobalKey()];
      final random = Random(7);
      final heights = [
        for (var i = 0; i < count; i++)
          40 + pow(random.nextDouble(), 6) * 3000.0,
      ];
      await tester.pumpWidget(
        MaterialApp(
          home: SnapshotWidget(
            controller: freeze,
            child: ListView.builder(
              controller: controller,
              itemCount: count,
              itemBuilder: (_, i) => SizedBox(key: keys[i], height: heights[i]),
            ),
          ),
        ),
      );
    }

    Future<bool> reveal(
      WidgetTester tester,
      int target, {
      bool Function()? isCancelled,
    }) async {
      bool? found;
      revealRow(
        controller: controller,
        freeze: freeze,
        rowCount: count,
        target: target,
        contextOf: (i) => keys[i].currentContext,
        isCancelled: isCancelled ?? () => false,
      ).then((value) => found = value);
      for (var i = 0; i < 60 && found == null; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      return found!;
    }

    testWidgets('finds rows far down and far up', (tester) async {
      await pumpList(tester);
      for (final target in [250, 3, 399, 120, 0, 398]) {
        expect(await reveal(tester, target), isTrue, reason: 'row $target');
        expect(
          tester
              .getRect(find.byKey(keys[target]))
              .overlaps(tester.getRect(find.byType(ListView))),
          isTrue,
          reason: 'row $target',
        );
        expect(
          controller.offset,
          inInclusiveRange(0, controller.position.maxScrollExtent),
        );
        expect(freeze.allowSnapshotting, isFalse);
      }
    });

    testWidgets('stops when cancelled, and leaves the picture to the next '
        'jump', (tester) async {
      await pumpList(tester);
      var checks = 0;
      expect(
        await reveal(tester, 300, isCancelled: () => ++checks > 2),
        isFalse,
      );
      expect(freeze.allowSnapshotting, isTrue);
      expect(await reveal(tester, 300), isTrue);
      expect(freeze.allowSnapshotting, isFalse);
    });
  });
}
