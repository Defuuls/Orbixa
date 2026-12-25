import 'dart:convert';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// Read-only adapter for 4chan-compatible JSON APIs (e.g. a.4cdn.org / i.4cdn.org).
class FourChanAdapter extends ImageboardAdapter {
  FourChanAdapter({MediaInspector mediaInspector = const MediaInspector()})
    : _media = mediaInspector;

  final MediaInspector _media;

  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.fourchan',
    name: '4chan JSON Adapter',
    version: '1.0.0',
    description: 'Read-only adapter for 4chan-style JSON imageboard APIs.',
    softwareType: SourceSoftwareType.fourChan,
    supportedDomains: ['4chan.org', '4cdn.org', 'a.4cdn.org', 'i.4cdn.org'],
    capabilities: {
      PluginCapability.boardDiscovery,
      PluginCapability.catalogRetrieval,
      PluginCapability.threadRetrieval,
      PluginCapability.postParsing,
      PluginCapability.attachmentResolution,
      PluginCapability.pagination,
      PluginCapability.mediaMetadata,
    },
  );

  @override
  Plugin get metadata => pluginMetadata;

  Uri _apiRoot(Uri baseUrl) {
    if (baseUrl.host.contains('4chan.org')) {
      return Uri.parse('https://a.4cdn.org');
    }
    return baseUrl;
  }

  String _mediaBase(String sourceBaseUrl) {
    final parsed = Uri.parse(sourceBaseUrl);
    if (parsed.host.contains('4chan.org') || parsed.host.contains('4cdn.org')) {
      return 'https://i.4cdn.org';
    }
    return sourceBaseUrl.replaceAll(RegExp(r'/+$'), '');
  }

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async {
    try {
      final apiUri = _apiRoot(sourceBaseUrl).replace(path: '/boards.json');
      final response = await client.get(apiUri);
      if (response.statusCode == 200) {
        final json = jsonDecode(response.body);
        if (json is Map<String, dynamic> && json['boards'] is List) {
          return const SourceProbeResult(
            isCompatible: true,
            healthState: SourceHealthState.operational,
            detectedSoftware: SourceSoftwareType.fourChan,
            detectedTitle: '4chan-compatible Imageboard',
          );
        }
      }
      return SourceProbeResult(
        isCompatible: false,
        healthState: response.statusCode >= 500
            ? SourceHealthState.temporarilyUnavailable
            : SourceHealthState.unknown,
        message: 'Unexpected HTTP ${response.statusCode}',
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
    final uri = _apiRoot(
      Uri.parse(source.baseUrl),
    ).replace(path: '/boards.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load boards from ${source.name}',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawBoards = (data['boards'] as List?) ?? const [];
    return rawBoards.map((item) {
      final m = item as Map<String, dynamic>;
      return Board(
        sourceId: source.id,
        boardId: m['board'] as String,
        title: PostHtmlUtils.htmlToPlainText(
          (m['title'] as String?) ?? (m['board'] as String),
        ),
        description: PostHtmlUtils.htmlToPlainText(
          (m['meta_description'] as String?) ?? '',
        ),
        isNsfw: (m['ws_board'] as num? ?? 1) == 0,
        pages: (m['pages'] as num?)?.toInt() ?? 10,
        threadsPerPage: (m['per_page'] as num?)?.toInt() ?? 15,
        supportsCatalog: true,
        supportsArchive: (m['is_archived'] as num? ?? 0) == 1,
      );
    }).toList();
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    final uri = _apiRoot(
      Uri.parse(source.baseUrl),
    ).replace(path: '/${board.boardId}/catalog.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load catalog for /${board.boardId}/',
        statusCode: response.statusCode,
      );
    }
    final pages = jsonDecode(response.body) as List;
    final threads = <Thread>[];
    for (final pageObj in pages) {
      final pageMap = pageObj as Map<String, dynamic>;
      final rawThreads = (pageMap['threads'] as List?) ?? const [];
      for (final rawThread in rawThreads) {
        final tm = rawThread as Map<String, dynamic>;
        final op = _parsePost(
          source,
          board,
          tm['no'].toString(),
          tm,
          isOp: true,
        );
        threads.add(
          Thread(
            sourceId: source.id,
            boardId: board.boardId,
            threadId: op.postId,
            opPost: op,
            subject: op.subject,
            replyCount: (tm['replies'] as num?)?.toInt() ?? 0,
            imageCount: (tm['images'] as num?)?.toInt() ?? 0,
            isSticky: (tm['sticky'] as num? ?? 0) == 1,
            isLocked: (tm['closed'] as num? ?? 0) == 1,
            isArchived: (tm['archived'] as num? ?? 0) == 1,
            lastModified: tm['last_modified'] is num
                ? DateTime.fromMillisecondsSinceEpoch(
                    (tm['last_modified'] as num).toInt() * 1000,
                  )
                : null,
          ),
        );
      }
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
    final safePage = page < 1 ? 1 : page;
    final uri = _apiRoot(
      Uri.parse(source.baseUrl),
    ).replace(path: '/${board.boardId}/$safePage.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load page $safePage for /${board.boardId}/',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawThreads = (data['threads'] as List?) ?? const [];
    final threads = <Thread>[];
    for (final rawThread in rawThreads) {
      final tm = rawThread as Map<String, dynamic>;
      final postsList = (tm['posts'] as List?) ?? const [];
      if (postsList.isEmpty) continue;
      final first = postsList.first as Map<String, dynamic>;
      final threadId = first['no'].toString();
      final parsedPosts = <Post>[];
      for (var i = 0; i < postsList.length; i++) {
        parsedPosts.add(
          _parsePost(
            source,
            board,
            threadId,
            postsList[i] as Map<String, dynamic>,
            isOp: i == 0,
          ),
        );
      }
      final op = parsedPosts.first;
      threads.add(
        Thread(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          opPost: op,
          subject: op.subject,
          replyCount: (first['replies'] as num?)?.toInt() ?? 0,
          imageCount: (first['images'] as num?)?.toInt() ?? 0,
          isSticky: (first['sticky'] as num? ?? 0) == 1,
          isLocked: (first['closed'] as num? ?? 0) == 1,
          isArchived: (first['archived'] as num? ?? 0) == 1,
          posts: parsedPosts,
        ),
      );
    }
    return BoardPage(
      pageNumber: safePage,
      threads: threads,
      hasNextPage: safePage < board.pages,
    );
  }

  /// Other sites with this API name their pages differently, so only 4chan's
  /// own threads have a known address.
  @override
  Uri? threadPageUrl(
    ImageboardSource source,
    String boardId,
    String threadId, {
    String? postId,
  }) {
    final host = Uri.tryParse(source.baseUrl)?.host ?? '';
    final isFourChan = const [
      '4chan.org',
      '4cdn.org',
    ].any((domain) => host == domain || host.endsWith('.$domain'));
    if (!isFourChan) return null;
    return sitePageUrl('https://boards.4chan.org', [
      boardId,
      'thread',
      threadId,
    ], fragment: postId == null ? null : 'p$postId');
  }

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    final uri = _apiRoot(
      Uri.parse(source.baseUrl),
    ).replace(path: '/${board.boardId}/thread/$threadId.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load thread $threadId on /${board.boardId}/',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawPosts = (data['posts'] as List?) ?? const [];
    if (rawPosts.isEmpty) {
      throw PluginException('Thread $threadId returned no posts');
    }
    final posts = <Post>[];
    for (var i = 0; i < rawPosts.length; i++) {
      posts.add(
        _parsePost(
          source,
          board,
          threadId,
          rawPosts[i] as Map<String, dynamic>,
          isOp: i == 0,
        ),
      );
    }
    final first = rawPosts.first as Map<String, dynamic>;
    return Thread(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      opPost: posts.first,
      subject: posts.first.subject,
      replyCount: (first['replies'] as num?)?.toInt() ?? (posts.length - 1),
      imageCount: (first['images'] as num?)?.toInt() ?? 0,
      isSticky: (first['sticky'] as num? ?? 0) == 1,
      isLocked: (first['closed'] as num? ?? 0) == 1,
      isArchived: (first['archived'] as num? ?? 0) == 1,
      posts: posts,
    );
  }

  Post _parsePost(
    ImageboardSource source,
    Board board,
    String threadId,
    Map<String, dynamic> m, {
    required bool isOp,
  }) {
    final postId = m['no'].toString();
    final rawComment = (m['com'] as String?) ?? '';
    final plainComment = PostHtmlUtils.htmlToPlainText(rawComment);
    final attachments = <Attachment>[];

    if (m['tim'] != null && m['ext'] != null) {
      final tim = m['tim'].toString();
      final ext = (m['ext'] as String).replaceAll('.', '');
      final mediaBase = _mediaBase(source.baseUrl);
      final mediaKind = _media.classifyExtension(ext);
      attachments.add(
        Attachment(
          attachmentId: '${source.id}:${board.boardId}:$tim',
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          postId: postId,
          filename: (m['filename'] as String?) ?? tim,
          extension: ext,
          mimeType: _mimeFromExt(ext),
          mediaUrl: '$mediaBase/${board.boardId}/$tim.$ext',
          thumbnailUrl: '$mediaBase/${board.boardId}/${tim}s.jpg',
          fileSizeBytes: (m['fsize'] as num?)?.toInt() ?? 0,
          width: (m['w'] as num?)?.toInt(),
          height: (m['h'] as num?)?.toInt(),
          md5Hash: m['md5'] as String?,
          mediaKind: mediaKind,
          isSpoiler: (m['spoiler'] as num? ?? 0) == 1,
        ),
      );
    }

    return Post(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      postId: postId,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        ((m['time'] as num?)?.toInt() ?? 0) * 1000,
      ),
      author: (m['name'] as String?) ?? 'Anonymous',
      tripcode: m['trip'] as String?,
      subject: m['sub'] != null
          ? PostHtmlUtils.htmlToPlainText(m['sub'] as String)
          : null,
      commentRaw: rawComment,
      commentText: plainComment,
      attachments: attachments,
      replyToIds: PostHtmlUtils.extractReplyIds(plainComment),
      isOp: isOp,
      countryCode: m['country'] as String?,
      posterId: m['id'] as String?,
    );
  }

  String _mimeFromExt(String ext) {
    switch (ext.toLowerCase()) {
      case 'jpg':
      case 'jpeg':
        return 'image/jpeg';
      case 'png':
        return 'image/png';
      case 'gif':
        return 'image/gif';
      case 'webp':
        return 'image/webp';
      case 'webm':
        return 'video/webm';
      case 'mp4':
      case 'm4v':
      case 'mov':
      case 'gifv':
        return 'video/mp4';
      case 'mkv':
        return 'video/x-matroska';
      case 'wmv':
      case 'asf':
        return 'video/x-ms-wmv';
      case 'avi':
        return 'video/x-msvideo';
      case 'mpeg':
      case 'mpg':
        return 'video/mpeg';
      case 'flv':
        return 'video/x-flv';
      case 'ogv':
        return 'video/ogg';
      case '3gp':
      case '3g2':
        return 'video/3gpp';
      default:
        return 'application/octet-stream';
    }
  }
}
