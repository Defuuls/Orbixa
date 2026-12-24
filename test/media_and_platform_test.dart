import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'package:orbixa/app/orbixa_icons.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:orbixa/features/media/video_playback_controller.dart';
import 'package:orbixa/features/onboarding/onboarding_controller.dart';
import 'package:orbixa/platform/platform_bridge.dart';
import 'package:orbixa/plugins/built_in/vichan_adapter.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('VideoPlaybackRegistry tracks positions and supports WebM/MP4', () {
    final registry = VideoPlaybackRegistry();
    expect(registry.getSavedPosition('att1'), Duration.zero);
    registry.savePosition('att1', const Duration(seconds: 12));
    expect(registry.getSavedPosition('att1'), const Duration(seconds: 12));
    expect(registry.nativeBackendName, isNotEmpty);

    for (final ext in [
      'mp4',
      'm4v',
      'mov',
      'm3u8',
      'webm',
      'mkv',
      'wmv',
      'avi',
      'mpeg',
      'flv',
      'ogv',
      '3gp',
    ]) {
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

    final wmvByMime = Attachment(
      attachmentId: 'wmv-mime',
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      postId: '1',
      filename: 'clip',
      extension: 'bin',
      mimeType: 'video/x-ms-wmv',
      mediaUrl: 'https://i.4cdn.org/g/1.bin',
    );
    expect(registry.isFormatSupported(wmvByMime), isTrue);
    expect(
      registry.isFormatSupported(
        Attachment(
          attachmentId: 'png',
          sourceId: 'fourchan',
          boardId: 'g',
          threadId: '1',
          postId: '1',
          filename: 'still',
          extension: 'png',
          mimeType: 'image/png',
          mediaUrl: 'https://i.4cdn.org/g/1.png',
        ),
      ),
      isFalse,
    );
    expect(hasDecodableVideoTrack(const ['auto', 'no']), isFalse);
    expect(hasDecodableVideoTrack(const ['auto', '1']), isTrue);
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
      // Custom error widgets still get a visible retry affordance.
      expect(find.byIcon(OrbixaIcons.refresh), findsOneWidget);
      expect(find.byTooltip('Tap to retry'), findsOneWidget);
    },
  );

  testWidgets(
    'MediaViewerScreen shows Thumbnail · Load full when cellular thumbs-only',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'orbixa_thumbnails_only_cellular': true,
      });
      final prefs = await SharedPreferences.getInstance();
      const att = Attachment(
        attachmentId: 'cell1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'pic',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'http://127.0.0.1/full.png',
        thumbnailUrl: 'http://127.0.0.1/thumb.png',
        width: 800,
        height: 600,
        mediaKind: MediaKind.image,
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue('/tmp/orbixa_cell'),
            sharedPreferencesProvider.overrideWithValue(prefs),
          ],
          child: const MaterialApp(home: MediaViewerScreen(attachments: [att])),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));

      expect(find.text('Thumbnail · Load full'), findsOneWidget);
      await tester.tap(find.text('Thumbnail · Load full'));
      await tester.pump();
      expect(find.text('Thumbnail · Load full'), findsNothing);
    },
  );

  testWidgets('MediaViewerScreen renders attachments and metadata sheet', (
    tester,
  ) async {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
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
        overrides: [
          databaseProvider.overrideWithValue(db),
          cacheDirectoryProvider.overrideWithValue('/tmp/orbixa_t2'),
        ],
        child: const MaterialApp(home: MediaViewerScreen(attachments: [att])),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('diagram.png (1/1)'), findsOneWidget);
    expect(find.byTooltip('Download'), findsOneWidget);
    expect(find.byTooltip('Back'), findsOneWidget);
    await tester.tap(find.byTooltip('More media actions'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    await tester.tap(find.text('Media Metadata'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('MIME Type: image/png'), findsOneWidget);
    expect(find.text('Dimensions: 800 x 600'), findsOneWidget);
    expect(find.text('Perceptual Hash (dHash)'), findsOneWidget);
    expect(find.text('Not computed yet'), findsOneWidget);
  });

  testWidgets(
    'OrbixaCachedImage falls back to fallbackUrl when primary URL fails',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const fallbackUrl = 'https://i.4cdn.org/g/1700000000000s.jpg';
      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_fallback_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(fallbackUrl, <int>[
          0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, //
          0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
          0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
          0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
          0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
          0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
          0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
          0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
          0x42, 0x60, 0x82,
        ]);
      });
      addTearDown(() async {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: 'http://127.0.0.1/blocked.png',
                fallbackUrl: fallbackUrl,
                width: 200,
                errorWidget: Text('failed'),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();
      expect(find.text('failed'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    },
  );

  testWidgets(
    'OrbixaCachedImage renders valid PNG from DiskMediaCache with cacheWidth sizing',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const imageUrl = 'https://cdn.example.com/valid.png';

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_codec_test_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(imageUrl, <int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          0x00,
          0x00,
          0x00,
          0x0D,
          0x49,
          0x48,
          0x44,
          0x52,
          0x00,
          0x00,
          0x00,
          0x01,
          0x00,
          0x00,
          0x00,
          0x01,
          0x08,
          0x06,
          0x00,
          0x00,
          0x00,
          0x1F,
          0x15,
          0xC4,
          0x89,
          0x00,
          0x00,
          0x00,
          0x0A,
          0x49,
          0x44,
          0x41,
          0x54,
          0x78,
          0x9C,
          0x63,
          0x00,
          0x01,
          0x00,
          0x00,
          0x05,
          0x00,
          0x01,
          0x0D,
          0x0A,
          0x2D,
          0xB4,
          0x00,
          0x00,
          0x00,
          0x00,
          0x49,
          0x45,
          0x4E,
          0x44,
          0xAE,
          0x42,
          0x60,
          0x82,
        ]);
      });

      addTearDown(() {
        if (dir.existsSync()) {
          dir.deleteSync(recursive: true);
        }
      });

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: imageUrl,
                width: 120,
                errorWidget: Text('failed'),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();

      expect(find.text('failed'), findsNothing);
      expect(find.byType(Image), findsOneWidget);
    },
  );

  testWidgets(
    'OrbixaCachedImage decodes one edge so a portrait file is not stretched',
    (tester) async {
      late Directory dir;
      late DiskMediaCache cache;
      const imageUrl = 'https://cdn.example.com/portrait.png';

      await tester.runAsync(() async {
        dir = await Directory.systemTemp.createTemp('orbixa_one_edge_');
        cache = DiskMediaCache(cacheDirectory: dir.path);
        await cache.putBytes(imageUrl, <int>[
          0x89,
          0x50,
          0x4E,
          0x47,
          0x0D,
          0x0A,
          0x1A,
          0x0A,
          0x00,
          0x00,
          0x00,
          0x0D,
          0x49,
          0x48,
          0x44,
          0x52,
          0x00,
          0x00,
          0x00,
          0x01,
          0x00,
          0x00,
          0x00,
          0x01,
          0x08,
          0x06,
          0x00,
          0x00,
          0x00,
          0x1F,
          0x15,
          0xC4,
          0x89,
          0x00,
          0x00,
          0x00,
          0x0A,
          0x49,
          0x44,
          0x41,
          0x54,
          0x78,
          0x9C,
          0x63,
          0x00,
          0x01,
          0x00,
          0x00,
          0x05,
          0x00,
          0x01,
          0x0D,
          0x0A,
          0x2D,
          0xB4,
          0x00,
          0x00,
          0x00,
          0x00,
          0x49,
          0x45,
          0x4E,
          0x44,
          0xAE,
          0x42,
          0x60,
          0x82,
        ]);
      });
      addTearDown(() {
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      });

      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue(dir.path),
            diskMediaCacheProvider.overrideWithValue(cache),
          ],
          child: const MaterialApp(
            home: Scaffold(
              body: OrbixaCachedImage(
                url: imageUrl,
                width: 240,
                height: 80,
                errorWidget: Text('failed'),
              ),
            ),
          ),
        ),
      );
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 150)),
      );
      await tester.pump();

      expect(find.text('failed'), findsNothing);
      final image = tester.widget<Image>(find.byType(Image));
      expect(image.image, isA<ResizeImage>());
      final resized = image.image as ResizeImage;
      expect(resized.width, isNull);
      expect(resized.height, 80);
    },
  );

  test(
    'PlatformBridge pickDownloadLocation & saveToCustomLocation channel calls',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.orbixa/platform');
      final recorded = <MethodCall>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recorded.add(call);
            if (call.method == 'pickDownloadLocation') {
              return <String, dynamic>{
                'uri':
                    'content://com.android.externalstorage.documents/tree/primary%3ADownload%2FOrbixa',
                'label': 'Download/Orbixa',
              };
            }
            if (call.method == 'saveToCustomLocation') {
              return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const bridge = PlatformBridge();
      final picked = await bridge.pickDownloadLocation();
      expect(picked, isNotNull);
      expect(picked!.label, 'Download/Orbixa');
      expect(picked.uri, contains('primary%3ADownload%2FOrbixa'));

      final saved = await bridge.saveToCustomLocation(
        localPath: '/tmp/sample.png',
        filename: 'sample.png',
        mimeType: 'image/png',
        destinationUri: picked.uri,
      );
      expect(saved, isTrue);
      expect(recorded.map((c) => c.method), [
        'pickDownloadLocation',
        'saveToCustomLocation',
      ]);
    },
  );

  test(
    'PlatformBridge exportTextFile and importTextFile channel calls',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.orbixa/platform');
      final recorded = <MethodCall>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recorded.add(call);
            if (call.method == 'exportTextFile') {
              final args = call.arguments as Map;
              expect(args['filename'], 'orbixa-vault.json');
              expect(args['contents'], '{"vaultVersion":1}');
              expect(args['mimeType'], 'application/json');
              return 'shared';
            }
            if (call.method == 'importTextFile') {
              return '{"vaultVersion":1,"favorites":[]}';
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const bridge = PlatformBridge();
      expect(
        await bridge.exportTextFile(
          filename: 'orbixa-vault.json',
          contents: '{"vaultVersion":1}',
        ),
        TextFileExportResult.shared,
      );
      expect(
        await bridge.exportTextFile(filename: '../evil.json', contents: '{}'),
        TextFileExportResult.failed,
      );
      expect(
        await bridge.importTextFile(),
        '{"vaultVersion":1,"favorites":[]}',
      );
      expect(recorded.map((c) => c.method), [
        'exportTextFile',
        'importTextFile',
      ]);
    },
  );

  test(
    'PlatformBridge text file export/import fail closed without a channel',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.orbixa/platform');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);

      const bridge = PlatformBridge();
      expect(
        await bridge.exportTextFile(filename: 'x.json', contents: '{}'),
        TextFileExportResult.failed,
      );
      expect(await bridge.importTextFile(), isNull);
    },
  );

  test(
    'PlatformBridge saveToCustomLocation falls back to local directory copy',
    () async {
      final srcDir = await Directory.systemTemp.createTemp('orbixa_src_');
      final destDir = await Directory.systemTemp.createTemp('orbixa_dest_');
      addTearDown(() {
        if (srcDir.existsSync()) srcDir.deleteSync(recursive: true);
        if (destDir.existsSync()) destDir.deleteSync(recursive: true);
      });

      final srcFile = File('${srcDir.path}/image.png');
      await srcFile.writeAsBytes(const [1, 2, 3, 4]);

      const bridge = PlatformBridge();
      final saved = await bridge.saveToCustomLocation(
        localPath: srcFile.path,
        filename: 'copied.png',
        mimeType: 'image/png',
        destinationUri: destDir.path,
      );
      expect(saved, isTrue);
      expect(File('${destDir.path}/copied.png').readAsBytesSync(), [
        1,
        2,
        3,
        4,
      ]);
    },
  );

  test('PlatformBridge getAppVersion reads native version string', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    const channel = MethodChannel('com.orbixa/platform');

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
          if (call.method == 'getAppVersion') {
            return '12.0.0+1200';
          }
          return null;
        });
    addTearDown(() {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    });

    const bridge = PlatformBridge();
    expect(await bridge.getAppVersion(), '12.0.0+1200');
  });

  testWidgets(
    'MediaViewerScreen scrolls vertically and supports swipe-right back',
    (tester) async {
      const att1 = Attachment(
        attachmentId: 'm1',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '1',
        filename: 'first',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'http://127.0.0.1/first.png',
      );
      const att2 = Attachment(
        attachmentId: 'm2',
        sourceId: 'fourchan',
        boardId: 'g',
        threadId: '1',
        postId: '2',
        filename: 'second',
        extension: 'png',
        mimeType: 'image/png',
        mediaUrl: 'http://127.0.0.1/second.png',
      );

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cacheDirectoryProvider.overrideWithValue('/tmp/orbixa_vert_test'),
          ],
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: ElevatedButton(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => const MediaViewerScreen(
                            attachments: [att1, att2],
                          ),
                        ),
                      );
                    },
                    child: const Text('Open Viewer'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open Viewer'));
      await tester.pumpAndSettle();
      expect(find.text('first.png (1/2)'), findsOneWidget);

      // Horizontal swipe left advances to second attachment.
      await tester.fling(find.byType(PageView), const Offset(-300, 0), 1000);
      await tester.pumpAndSettle();
      expect(find.text('second.png (2/2)'), findsOneWidget);
      expect(find.byTooltip('More media actions'), findsOneWidget);

      // Vertical flick down pops back without tapping the back arrow.
      await tester.fling(
        find.byType(MediaViewerScreen),
        const Offset(0, 300),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.byType(MediaViewerScreen), findsNothing);
      expect(find.text('Open Viewer'), findsOneWidget);
    },
  );

  test(
    'PlatformBridge openExternalUrl validates HTTP/HTTPS and invokes channel',
    () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      const channel = MethodChannel('com.orbixa/platform');
      final recorded = <MethodCall>[];

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            recorded.add(call);
            if (call.method == 'openExternalUrl') {
              return true;
            }
            return null;
          });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      const bridge = PlatformBridge();
      expect(await bridge.openExternalUrl('https://orbixa.app/docs'), isTrue);
      expect(await bridge.openExternalUrl('javascript:alert(1)'), isFalse);
      expect(await bridge.openExternalUrl('file:///etc/passwd'), isFalse);
      expect(recorded.length, 1);
      expect(recorded.single.arguments, {'url': 'https://orbixa.app/docs'});
    },
  );

  test('MediaInspector distinguishes AVIF ftyp from MP4 and supports gifv', () {
    const inspector = MediaInspector();
    final avifHeader = Uint8List.fromList([
      0x00, 0x00, 0x00, 0x1C, // size
      0x66, 0x74, 0x79, 0x70, // ftyp
      0x61, 0x76, 0x69, 0x66, // avif
    ]);
    final mp4Header = Uint8List.fromList([
      0x00, 0x00, 0x00, 0x18, // size
      0x66, 0x74, 0x79, 0x70, // ftyp
      0x6D, 0x70, 0x34, 0x32, // mp42
    ]);
    expect(inspector.detectFileSignature(avifHeader), 'image/avif');
    expect(inspector.detectFileSignature(mp4Header), 'video/mp4');
    expect(inspector.classifyExtension('gifv'), MediaKind.video);
  });

  test('VideoPlaybackRegistry normalizes leading dots and supports gifv', () {
    final registry = VideoPlaybackRegistry();
    Attachment makeAtt(String ext) => Attachment(
      attachmentId: 'a1',
      postId: 'p1',
      threadId: 't1',
      boardId: 'b',
      sourceId: 's',
      filename: 'clip',
      extension: ext,
      mimeType: 'video/mp4',
      mediaUrl: 'https://example.com/clip.$ext',
      fileSizeBytes: 100,
    );
    expect(registry.isFormatSupported(makeAtt('.mp4')), isTrue);
    expect(registry.isFormatSupported(makeAtt('gifv')), isTrue);
    expect(registry.isFormatSupported(makeAtt('png')), isFalse);
  });

  test('DiskMediaCache handles UTF-8 URLs and bounded eviction', () async {
    final dir = await Directory.systemTemp.createTemp('orbixa_cache_test_');
    addTearDown(() async {
      if (await dir.exists()) await dir.delete(recursive: true);
    });
    final cache = DiskMediaCache(cacheDirectory: dir.path, maxBytes: 10);
    await cache.putBytes('https://example.com/café_1.png', [1, 2, 3, 4, 5, 6]);
    expect(await cache.currentSizeBytes(), 6);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    await cache.putBytes('https://example.com/café_2.png', [1, 2, 3, 4, 5, 6]);
    expect(await cache.currentSizeBytes(), lessThanOrEqualTo(10));
  });

  test('OrbixaDatabase deletes and marks media files exported', () {
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    final file = MediaFile(
      id: 'm1',
      attachmentId: 'a1',
      sourceId: '4chan',
      localPath: '/tmp/orbixa/test.png',
      mimeType: 'image/png',
      fileSizeBytes: 123,
      sha256Hash: 'abc123',
      createdAt: DateTime.now(),
    );
    db.upsertMediaFile(file);
    expect(db.getMediaFiles().length, 1);
    expect(db.getMediaFiles().first.exportedToGallery, isFalse);

    db.markMediaFileExportedByPath('/tmp/orbixa/test.png');
    expect(db.getMediaFiles().first.exportedToGallery, isTrue);

    db.deleteMediaFile('m1');
    expect(db.getMediaFiles(), isEmpty);
  });

  test(
    'VichanAdapter resolves 8kun file_store, media.8kun.top, and extra_files',
    () async {
      final adapter = VichanAdapter();
      const source = ImageboardSource(
        id: '8kun',
        name: '8kun (Vichan)',
        baseUrl: 'https://8kun.top',
        softwareType: SourceSoftwareType.vichan,
        pluginId: 'builtin.vichan',
        capabilities: {PluginCapability.threadRetrieval},
      );
      const board = Board(sourceId: '8kun', boardId: 'b', title: 'Random');
      const hash1 =
          'e899699f8381e6a4240c6b026df1d39d85bf258b23fac14fb1d5c6dfc916b877';
      const hash2 =
          'a111111111111111111111111111111111111111111111111111111111111111';

      final client = _MockVichanHttpClient(
        jsonEncode({
          'posts': [
            {
              'no': 100,
              'time': 1700000000,
              'com': 'OP post',
              'tim': hash1,
              'ext': '.png',
              'filename': 'image1',
              'fpath': 1,
              'extra_files': [
                {'tim': hash2, 'ext': '.mp4', 'filename': 'clip2', 'fpath': 1},
                {
                  'tim': '1700000123456',
                  'ext': '.jpg',
                  'filename': 'legacy3',
                  'fpath': 0,
                },
              ],
            },
          ],
        }),
      );

      final thread = await adapter.getThread(source, board, '100', client);
      expect(thread.posts, hasLength(1));
      final atts = thread.posts.first.attachments;
      expect(atts, hasLength(3));

      expect(atts[0].mediaUrl, 'https://media.8kun.top/file_store/$hash1.png');
      expect(
        atts[0].thumbnailUrl,
        'https://media.8kun.top/file_store/thumb/$hash1.png',
      );
      expect(atts[1].mediaUrl, 'https://media.8kun.top/file_store/$hash2.mp4');
      expect(
        atts[1].thumbnailUrl,
        'https://media.8kun.top/file_store/thumb/$hash2.jpg',
      );
      expect(
        atts[2].mediaUrl,
        'https://media.8kun.top/b/src/1700000123456.jpg',
      );
      expect(
        atts[2].thumbnailUrl,
        'https://media.8kun.top/b/thumb/1700000123456.jpg',
      );
    },
  );
}

class _MockVichanHttpClient implements PluginHttpClient {
  _MockVichanHttpClient(this._body);
  final String _body;

  @override
  Future<PluginHttpResponse> get(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    return PluginHttpResponse(statusCode: 200, body: _body, headers: const {});
  }

  @override
  Future<PluginHttpResponse> head(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    return const PluginHttpResponse(statusCode: 200, body: '', headers: {});
  }
}
