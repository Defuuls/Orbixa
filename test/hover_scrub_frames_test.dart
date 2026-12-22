import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/hover_scrub_frame_cache.dart';
import 'package:orbixa/features/media/hover_scrub_video_thumbnail.dart';

/// Minimal valid 1×1 JPEG used as a scrub-frame stand-in in widget tests.
final Uint8List _tinyJpeg = Uint8List.fromList(<int>[
  0xFF,
  0xD8,
  0xFF,
  0xE0,
  0x00,
  0x10,
  0x4A,
  0x46,
  0x49,
  0x46,
  0x00,
  0x01,
  0x01,
  0x00,
  0x00,
  0x01,
  0x00,
  0x01,
  0x00,
  0x00,
  0xFF,
  0xDB,
  0x00,
  0x43,
  0x00,
  0x08,
  0x06,
  0x06,
  0x07,
  0x06,
  0x05,
  0x08,
  0x07,
  0x07,
  0x07,
  0x09,
  0x09,
  0x08,
  0x0A,
  0x0C,
  0x14,
  0x0D,
  0x0C,
  0x0B,
  0x0B,
  0x0C,
  0x19,
  0x12,
  0x13,
  0x0F,
  0x14,
  0x1D,
  0x1A,
  0x1F,
  0x1E,
  0x1D,
  0x1A,
  0x1C,
  0x1C,
  0x20,
  0x24,
  0x2E,
  0x27,
  0x20,
  0x22,
  0x2C,
  0x23,
  0x1C,
  0x1C,
  0x28,
  0x37,
  0x29,
  0x2C,
  0x30,
  0x31,
  0x34,
  0x34,
  0x34,
  0x1F,
  0x27,
  0x39,
  0x3D,
  0x38,
  0x32,
  0x3C,
  0x2E,
  0x33,
  0x34,
  0x32,
  0xFF,
  0xC0,
  0x00,
  0x0B,
  0x08,
  0x00,
  0x01,
  0x00,
  0x01,
  0x01,
  0x01,
  0x11,
  0x00,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x00,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x03,
  0xFF,
  0xC4,
  0x00,
  0x14,
  0x10,
  0x01,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0x00,
  0xFF,
  0xDA,
  0x00,
  0x08,
  0x01,
  0x01,
  0x00,
  0x00,
  0x3F,
  0x00,
  0x37,
  0xFF,
  0xD9,
]);

void main() {
  group('ScrubFrameStrip', () {
    test('maps progress to 1-based keyframe indexes', () {
      final frames = List<Uint8List>.generate(10, (_) => _tinyJpeg);
      const empty = ScrubFrameStrip(
        mediaUrl: 'https://example.test/a.webm',
        frames: <Uint8List>[],
        complete: false,
      );
      final ready = ScrubFrameStrip(
        mediaUrl: 'https://example.test/a.webm',
        frames: frames,
        complete: true,
      );
      expect(empty.hasFrames, isFalse);
      expect(ready.keyframeIndex(0), 1);
      expect(ready.keyframeIndex(0.5), 6);
      expect(ready.keyframeIndex(1), 10);
      expect(ready.frameAt(0.5), same(frames[5]));
    });
  });

  group('HoverScrubFrameCache', () {
    test('caches generator output and skips re-generation', () async {
      var calls = 0;
      final cache = HoverScrubFrameCache(
        frameCount: 4,
        generator:
            (
              attachment, {
              required frameCount,
              required diskCache,
              onPartial,
              isCancelled,
            }) async {
              calls++;
              final frames = List<Uint8List>.generate(
                frameCount,
                (_) => _tinyJpeg,
              );
              onPartial?.call(frames);
              return frames;
            },
      );

      const att = Attachment(
        attachmentId: 'v1',
        sourceId: 'fourchan',
        boardId: 'wsg',
        threadId: '1',
        postId: '1',
        filename: 'clip',
        extension: 'webm',
        mimeType: 'video/webm',
        mediaUrl: 'https://i.4cdn.org/wsg/1.webm',
        mediaKind: MediaKind.video,
      );

      final first = await cache.ensureFrames(att);
      final second = await cache.ensureFrames(att);
      expect(first, isNotNull);
      expect(first!.frameCount, 4);
      expect(first.complete, isTrue);
      expect(identical(first, second), isTrue);
      expect(calls, 1);
      expect(cache.peek(att.mediaUrl)?.complete, isTrue);
    });

    test('does not claim complete when generator returns nothing', () async {
      final cache = HoverScrubFrameCache(
        generator:
            (
              attachment, {
              required frameCount,
              required diskCache,
              onPartial,
              isCancelled,
            }) async => null,
      );
      const att = Attachment(
        attachmentId: 'v2',
        sourceId: 'fourchan',
        boardId: 'wsg',
        threadId: '2',
        postId: '2',
        filename: 'clip',
        extension: 'webm',
        mimeType: 'video/webm',
        mediaUrl: 'https://i.4cdn.org/wsg/2.webm',
        mediaKind: MediaKind.video,
      );
      expect(await cache.ensureFrames(att), isNull);
      expect(cache.peek(att.mediaUrl), isNull);
    });
  });

  testWidgets(
    'HoverScrubVideoThumbnail shows real Keyframe n/N once frames exist',
    (tester) async {
      final cache = HoverScrubFrameCache(
        frameCount: 10,
        generator:
            (
              attachment, {
              required frameCount,
              required diskCache,
              onPartial,
              isCancelled,
            }) async {
              final frames = List<Uint8List>.generate(
                frameCount,
                (_) => _tinyJpeg,
              );
              onPartial?.call(frames);
              return frames;
            },
      );

      const att = Attachment(
        attachmentId: 'vid-scrub',
        sourceId: 'fourchan',
        boardId: 'wsg',
        threadId: '99',
        postId: '99',
        filename: 'clip',
        extension: 'webm',
        mimeType: 'video/webm',
        mediaUrl: 'https://i.4cdn.org/wsg/scrub.webm',
        thumbnailUrl: 'https://i.4cdn.org/wsg/scrubs.jpg',
        durationSeconds: 20,
        mediaKind: MediaKind.video,
      );

      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hoverScrubFrameCacheProvider.overrideWith((ref) => cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 120,
                child: HoverScrubVideoThumbnail(
                  attachment: att,
                  width: 200,
                  height: 120,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(HoverScrubVideoThumbnail)),
      );
      await gesture.moveBy(const Offset(100, 0));
      await tester.pump();
      // Allow ensureFrames future to settle.
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.textContaining('Keyframe'), findsOneWidget);
      expect(find.textContaining('/10'), findsOneWidget);

      await gesture.up();
      await tester.pump();
    },
  );

  testWidgets(
    'HoverScrubVideoThumbnail stays honest when frame generation fails',
    (tester) async {
      final cache = HoverScrubFrameCache(
        generator:
            (
              attachment, {
              required frameCount,
              required diskCache,
              onPartial,
              isCancelled,
            }) async => null,
      );

      const att = Attachment(
        attachmentId: 'vid-fail',
        sourceId: 'fourchan',
        boardId: 'wsg',
        threadId: '100',
        postId: '100',
        filename: 'clip',
        extension: 'webm',
        mimeType: 'video/webm',
        mediaUrl: 'https://i.4cdn.org/wsg/fail.webm',
        thumbnailUrl: 'https://i.4cdn.org/wsg/fails.jpg',
        durationSeconds: 12,
        mediaKind: MediaKind.video,
      );

      tester.view.physicalSize = const Size(800, 600);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            hoverScrubFrameCacheProvider.overrideWith((ref) => cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: SizedBox(
                width: 200,
                height: 120,
                child: HoverScrubVideoThumbnail(
                  attachment: att,
                  width: 200,
                  height: 120,
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(HoverScrubVideoThumbnail)),
      );
      await gesture.moveBy(const Offset(80, 0));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      await tester.pump();

      expect(find.textContaining('Keyframe'), findsNothing);
      expect(find.textContaining('/ 0:12'), findsOneWidget);

      await gesture.up();
      await tester.pump();
    },
  );
}
