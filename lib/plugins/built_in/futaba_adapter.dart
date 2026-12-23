import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// Read-only adapter for Futaba-style (e.g., 2chan / bbs.cgi) imageboards.
///
/// Supports Futaba's `futaba.php?mode=json` / HTML catalog & thread structures.
class FutabaAdapter extends ImageboardAdapter {
  FutabaAdapter({MediaInspector mediaInspector = const MediaInspector()})
    : _media = mediaInspector;

  final MediaInspector _media;

  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.futaba',
    name: 'Futaba Imageboard Adapter',
    version: '1.0.0',
    description: 'Read-only adapter for Futaba-style imageboards.',
    softwareType: SourceSoftwareType.futaba,
    supportedDomains: [PluginSecurityGuard.sourceHostScope],
    capabilities: {
      PluginCapability.boardDiscovery,
      PluginCapability.catalogRetrieval,
      PluginCapability.threadRetrieval,
      PluginCapability.postParsing,
      PluginCapability.attachmentResolution,
      PluginCapability.pagination,
    },
  );

  @override
  Plugin get metadata => pluginMetadata;

  static final RegExp _threadBlockRegex = RegExp(
    r'''<a\s+[^>]*href=["'](?:[^"']*?/)?res/(\d+)\.htm["'][^>]*>(.*?)</a>''',
    caseSensitive: false,
    dotAll: true,
  );
  static final RegExp _imgRegex = RegExp(
    r'''<img[^>]+src=["']([^"']+)["']''',
    caseSensitive: false,
  );
  static final RegExp _postRegex = RegExp(
    r'No\.(\d+).*?<blockquote>(.*?)</blockquote>',
    caseSensitive: false,
    dotAll: true,
  );

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async {
    try {
      var resp = await client.get(sourceBaseUrl.replace(path: '/futaba.htm'));
      if (resp.statusCode != 200) {
        resp = await client.get(sourceBaseUrl.replace(path: '/b/futaba.htm'));
      }
      final isFutaba =
          resp.statusCode == 200 &&
          (resp.body.contains('futaba') || resp.body.contains('res/'));
      return SourceProbeResult(
        isCompatible: isFutaba,
        healthState: isFutaba
            ? SourceHealthState.operational
            : SourceHealthState.unknown,
        detectedSoftware: isFutaba ? SourceSoftwareType.futaba : null,
        detectedTitle: isFutaba ? 'Futaba Imageboard' : null,
      );
    } catch (e) {
      return SourceProbeResult(
        isCompatible: false,
        healthState: SourceHealthState.temporarilyUnavailable,
        message: e.toString(),
      );
    }
  }

  @override
  Future<List<Board>> getBoards(
    ImageboardSource source,
    PluginHttpClient client,
  ) async {
    final resp = await client.get(
      Uri.parse(source.baseUrl).replace(path: '/bbsmenu.html'),
    );
    if (resp.statusCode != 200) {
      return [Board(sourceId: source.id, boardId: 'b', title: source.name)];
    }
    final linkRegex = RegExp(r'href="https?://[^/]+/([^/"]+)/"[^>]*>([^<]+)<');
    final boards = <Board>[];
    final seen = <String>{};
    for (final m in linkRegex.allMatches(resp.body)) {
      final id = m.group(1)!;
      final title = m.group(2)!.trim();
      if (seen.add(id)) {
        boards.add(Board(sourceId: source.id, boardId: id, title: title));
      }
    }
    if (boards.isEmpty) {
      boards.add(Board(sourceId: source.id, boardId: 'b', title: source.name));
    }
    return boards;
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(source.baseUrl).replace(
      path: '/${board.boardId}/futaba.php',
      queryParameters: {'mode': 'cat'},
    );
    final resp = await client.get(uri);
    if (resp.statusCode != 200) {
      throw PluginException(
        'Failed to load Futaba catalog',
        statusCode: resp.statusCode,
      );
    }

    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final threads = <Thread>[];
    for (final match in _threadBlockRegex.allMatches(resp.body)) {
      final threadId = match.group(1)!;
      final inner = match.group(2)!;
      final imgMatch = _imgRegex.firstMatch(inner);
      final thumbPath = imgMatch?.group(1);
      final plain = PostHtmlUtils.htmlToPlainText(inner);

      final attachments = <Attachment>[];
      if (thumbPath != null && thumbPath.isNotEmpty) {
        final fullThumb = thumbPath.startsWith('http')
            ? thumbPath
            : thumbPath.startsWith('/')
            ? '$base$thumbPath'
            : '$base/${board.boardId}/$thumbPath';
        attachments.add(
          Attachment(
            attachmentId: '${source.id}:${board.boardId}:$threadId:thumb',
            sourceId: source.id,
            boardId: board.boardId,
            threadId: threadId,
            postId: threadId,
            filename: threadId,
            extension: 'jpg',
            mimeType: 'image/jpeg',
            mediaUrl: fullThumb,
            thumbnailUrl: fullThumb,
            mediaKind: MediaKind.image,
          ),
        );
      }

      final op = Post(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        postId: threadId,
        timestamp: DateTime.now(),
        commentRaw: inner,
        commentText: plain,
        attachments: attachments,
        isOp: true,
      );
      threads.add(
        Thread(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          opPost: op,
          subject: plain.isNotEmpty ? plain : 'Thread #$threadId',
        ),
      );
    }
    return threads;
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    final threads = await getCatalog(source, board, client);
    return BoardPage(pageNumber: page, threads: threads, hasNextPage: false);
  }

  @override
  Uri? threadPageUrl(
    ImageboardSource source,
    String boardId,
    String threadId, {
    String? postId,
  }) => sitePageUrl(source.baseUrl, [boardId, 'res', '$threadId.htm']);

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/${board.boardId}/res/$threadId.htm');
    final resp = await client.get(uri);
    if (resp.statusCode != 200) {
      throw PluginException(
        'Failed to load Futaba thread $threadId',
        statusCode: resp.statusCode,
      );
    }

    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final posts = <Post>[];
    var idx = 0;
    for (final m in _postRegex.allMatches(resp.body)) {
      final postId = m.group(1)!;
      final rawComment = m.group(2)!;
      final plain = PostHtmlUtils.htmlToPlainText(rawComment);
      final imgMatch = _imgRegex.firstMatch(rawComment);
      final atts = <Attachment>[];
      if (imgMatch != null) {
        final src = imgMatch.group(1)!;
        final ext = src.contains('.') ? src.split('.').last : 'jpg';
        final fullUrl = src.startsWith('http')
            ? src
            : '$base/${board.boardId}/$src';
        atts.add(
          Attachment(
            attachmentId: '${source.id}:${board.boardId}:$postId',
            sourceId: source.id,
            boardId: board.boardId,
            threadId: threadId,
            postId: postId,
            filename: postId,
            extension: ext,
            mimeType: 'image/$ext',
            mediaUrl: fullUrl,
            thumbnailUrl: fullUrl,
            mediaKind: _media.classifyExtension(ext),
          ),
        );
      }

      posts.add(
        Post(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          postId: postId,
          timestamp: DateTime.now(),
          commentRaw: rawComment,
          commentText: plain,
          attachments: atts,
          replyToIds: PostHtmlUtils.extractReplyIds(plain),
          isOp: idx == 0,
        ),
      );
      idx++;
    }

    if (posts.isEmpty) {
      throw PluginException('No posts parsed for Futaba thread $threadId');
    }

    return Thread(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      opPost: posts.first,
      subject: posts.first.subject,
      replyCount: posts.length - 1,
      posts: posts,
    );
  }
}
