import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/app/providers.dart';
import 'package:orbixa/features/catalogs/catalog_pane.dart';
import 'package:orbixa/features/media/orbixa_cached_image.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  const board = Board(sourceId: 'fourchan', boardId: 'g', title: 'Technology');

  Attachment attachment({int? width, int? height, String id = 'att'}) {
    return Attachment(
      attachmentId: id,
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: '1',
      postId: '1',
      filename: 'pic',
      extension: 'jpg',
      mimeType: 'image/jpeg',
      mediaUrl: 'https://i.4cdn.org/g/1.jpg',
      thumbnailUrl: 'https://i.4cdn.org/g/1s.jpg',
      width: width,
      height: height,
      mediaKind: MediaKind.image,
    );
  }

  Thread thread(
    String id,
    String subject, {
    int? width,
    int? height,
    bool withAttachment = true,
  }) {
    final op = Post(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      postId: id,
      timestamp: DateTime(2026, 12, 14, 12, 0),
      subject: subject,
      commentText: subject,
      isOp: true,
      attachments: withAttachment
          ? [attachment(width: width, height: height, id: id)]
          : const <Attachment>[],
    );
    return Thread(
      sourceId: 'fourchan',
      boardId: 'g',
      threadId: id,
      subject: subject,
      lastModified: DateTime(2026, 12, 14, 12, 5),
      opPost: op,
      posts: [op],
    );
  }

  group('Attachment dimension helpers', () {
    test('reports known dimensions and aspect when width and height exist', () {
      final sized = attachment(width: 1200, height: 1600);
      expect(sized.hasKnownDimensions, isTrue);
      expect(sized.aspectRatio, closeTo(1200 / 1600, 0.0001));
    });

    test('omits aspect when the API left dimensions empty or invalid', () {
      expect(attachment().hasKnownDimensions, isFalse);
      expect(attachment().aspectRatio, isNull);
      expect(attachment(width: 0, height: 100).hasKnownDimensions, isFalse);
      expect(attachment(width: 100, height: 0).aspectRatio, isNull);
    });
  });

  group('catalog density helpers', () {
    test('keeps two columns on a phone-width pane and grows on desktop', () {
      expect(catalogGridColumnCount(390), 2);
      expect(catalogGridColumnCount(360), 2);
      expect(catalogGridColumnCount(800), 4);
      expect(catalogGridColumnCount(1280), 6);
      expect(catalogGridColumnCount(0), 2);
    });

    test('reserves image height from attachment aspect and falls back', () {
      const cardWidth = 180.0;
      expect(
        catalogCardImageHeight(
          cardWidth: cardWidth,
          attachment: attachment(width: 100, height: 200),
        ),
        closeTo(360, 0.01),
      );
      expect(
        catalogCardImageHeight(cardWidth: cardWidth, attachment: attachment()),
        kCatalogCardFallbackImageHeight,
      );
      expect(
        catalogCardImageHeight(cardWidth: cardWidth),
        kCatalogCardFallbackImageHeight,
      );
    });
  });

  Future<void> pumpCatalog(
    WidgetTester tester, {
    required List<Thread> threads,
    required Size size,
  }) async {
    SharedPreferences.setMockInitialValues({
      'orbixa_catalog_view_mode': 'masonryGrid',
    });
    final db = OrbixaDatabase.openInMemory();
    addTearDown(db.close);
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        catalogProvider.overrideWith((_) async => threads),
      ],
    );
    addTearDown(container.dispose);
    container.read(selectedBoardProvider.notifier).state = board;
    container.read(catalogViewModeProvider.notifier).state =
        CatalogViewMode.masonryGrid;

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: const MaterialApp(home: Scaffold(body: CatalogPane())),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  testWidgets('phone catalog pane stays two columns', (tester) async {
    await pumpCatalog(
      tester,
      size: const Size(390, 844),
      threads: [
        thread('1', 'One', withAttachment: false),
        thread('2', 'Two', withAttachment: false),
        thread('3', 'Three', withAttachment: false),
        thread('4', 'Four', withAttachment: false),
      ],
    );

    expect(find.byType(CustomScrollView), findsOneWidget);
    final cards = find.byTooltip('Thread options');
    expect(cards, findsNWidgets(4));
    final first = tester.getRect(cards.at(0));
    final second = tester.getRect(cards.at(1));
    final third = tester.getRect(cards.at(2));
    expect((first.top - second.top).abs(), lessThan(2));
    expect(third.top, greaterThan(first.top + 20));
    expect(second.left, greaterThan(first.left + 40));
  });

  testWidgets('wide catalog pane uses more than two columns', (tester) async {
    await pumpCatalog(
      tester,
      size: const Size(800, 700),
      threads: [
        thread('1', 'One', withAttachment: false),
        thread('2', 'Two', withAttachment: false),
        thread('3', 'Three', withAttachment: false),
        thread('4', 'Four', withAttachment: false),
        thread('5', 'Five', withAttachment: false),
      ],
    );

    expect(catalogGridColumnCount(800), 4);
    final cards = find.byTooltip('Thread options');
    expect(cards, findsNWidgets(5));
    final one = tester.getRect(cards.at(0));
    final four = tester.getRect(cards.at(3));
    final five = tester.getRect(cards.at(4));
    expect((one.top - four.top).abs(), lessThan(2));
    expect(five.top, greaterThan(one.top + 20));
  });

  testWidgets(
    'catalog card reserves image height from OP dimensions and falls back',
    (tester) async {
      await pumpCatalog(
        tester,
        size: const Size(390, 844),
        threads: [
          thread('1', 'Portrait OP', width: 100, height: 200),
          thread('2', 'Unknown OP'),
        ],
      );

      final images = tester
          .widgetList<OrbixaCachedImage>(find.byType(OrbixaCachedImage))
          .toList();
      expect(images, hasLength(2));
      final portrait = tester.getRect(find.byType(OrbixaCachedImage).at(0));
      final fallback = tester.getRect(find.byType(OrbixaCachedImage).at(1));
      expect(portrait.height / portrait.width, closeTo(2.0, 0.05));
      expect(fallback.height, closeTo(kCatalogCardFallbackImageHeight, 0.5));
      expect(images.every((image) => image.fit == BoxFit.cover), isTrue);
    },
  );
}
