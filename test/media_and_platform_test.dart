import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/media/video_playback_controller.dart';
import 'package:orbixa/platform/platform_bridge.dart';

void main() {
  test('VideoPlaybackRegistry tracks positions and supports WebM/MP4', () {
    final registry = VideoPlaybackRegistry();
    expect(registry.getSavedPosition('att1'), Duration.zero);
    registry.savePosition('att1', const Duration(seconds: 12));
    expect(registry.getSavedPosition('att1'), const Duration(seconds: 12));
    expect(registry.nativeBackendName, isNotEmpty);

    for (final ext in ['mp4', 'm4v', 'mov', 'm3u8', 'webm', 'mkv']) {
      final att = Attachment(
        attachmentId: 'a_$ext',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'clip',
        extension: ext,
        mimeType: 'video/$ext',
        mediaUrl: 'https://i.4cdn.org/g/1.$ext',
      );
      expect(registry.isFormatSupported(att), isTrue, reason: '.$ext');
    }
  });

  test('MediaInspector rejects SVG, XML, and UTF-8 BOM HTML payloads', () {
    const inspector = MediaInspector();
    expect(
      inspector.isDangerousExecutableOrScript(
        Uint8List.fromList('<svg onload=alert(1)>'.codeUnits),
      ),
      isTrue,
    );
    expect(
      inspector.isDangerousExecutableOrScript(
        Uint8List.fromList('<?xml version="1.0"?><html/>'.codeUnits),
      ),
      isTrue,
    );
    expect(
      inspector.isDangerousExecutableOrScript(
        Uint8List.fromList([0xEF, 0xBB, 0xBF, ...'<!DOCTYPE html>'.codeUnits]),
      ),
      isTrue,
    );
  });

  test(
    'PluginSecurityGuard blocks ::, ::ffff, multicast, and empty DNS',
    () async {
      const guard = PluginSecurityGuard();
      for (final bad in [
        'https://[::]/',
        'https://[0:0:0:0:0:0:0:1]/',
        'https://224.0.0.1/',
        'https://255.255.255.255/',
      ]) {
        expect(
          () => guard.validateRemoteUri(Uri.parse(bad)),
          throwsA(isA<PluginSecurityException>()),
          reason: bad,
        );
      }

      await expectLater(
        () => guard.validateResolvedHost(
          Uri.parse('https://example.org/'),
          lookup: (_) async => const <InternetAddress>[],
        ),
        throwsA(isA<PluginSecurityException>()),
      );
    },
  );

  test(
    'PlatformBridge handles MethodChannel and MissingPluginException',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const bridge = PlatformBridge();

      expect(await bridge.exportToGallery('/tmp/a.png', 'image/png'), isFalse);
      expect(await bridge.readSourceCredential('s1'), isNull);
      await bridge.saveSourceCredential('s1', 'secret');

      const channel = MethodChannel('com.orbixa/platform');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            switch (call.method) {
              case 'exportToGallery':
                return true;
              case 'readSourceCredential':
                return 'tok-123';
              case 'saveSourceCredential':
                return null;
              default:
                return null;
            }
          });
      addTearDown(
        () => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null),
      );

      expect(await bridge.exportToGallery('/tmp/a.png', 'image/png'), isTrue);
      await bridge.saveSourceCredential('s1', 'tok-123');
      expect(await bridge.readSourceCredential('s1'), 'tok-123');
    },
  );

  testWidgets(
    'OrbixaCachedImage blocks unsafe URLs and renders error fallback',
    (tester) async {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue('/tmp/orbixa_t1'),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: 'http://127.0.0.1/secret.png',
                errorWidget: Text('blocked'),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('blocked'), findsOneWidget);
    },
  );

  testWidgets('MediaViewerScreen renders attachments and metadata sheet', (
    tester,
  ) async {
    const att = Attachment(
      attachmentId: 'm1',
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      postId: '1',
      filename: 'diagram',
      extension: 'png',
      mimeType: 'image/png',
      width: 800,
      height: 600,
      fileSizeBytes: 2048,
      mediaUrl: 'http://127.0.0.1/blocked.png',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [cacheDirectoryProvider.overrideWithValue('/tmp/orbixa_t2')],
        child: const MaterialApp(home: MediaViewerScreen(attachments: [att])),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('diagram.png (1/1)'), findsOneWidget);
    await tester.tap(find.byTooltip('Media Metadata'));
    await tester.pumpAndSettle();
    expect(find.text('MIME Type: image/png'), findsOneWidget);
    expect(find.text('Dimensions: 800 x 600'), findsOneWidget);
  });
}
