import 'dart:convert';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// Read-only adapter for Vichan / Tinyboard-compatible JSON imageboards.
class VichanAdapter extends ImageboardAdapter {
  VichanAdapter({MediaInspector mediaInspector = const MediaInspector()})
    : _media = mediaInspector;

  final MediaInspector _media;

  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.vichan',
    name: 'Vichan / Tinyboard Adapter',
    version: '1.0.0',
    description: 'Read-only adapter for Vichan and Tinyboard JSON endpoints.',
    softwareType: SourceSoftwareType.vichan,
    supportedDomains: [PluginSecurityGuard.sourceHostScope],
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

  @override
  Future<SourceProbeResult> probeSource(
    Uri sourceBaseUrl,
    PluginHttpClient client,
  ) async {
    try {
      final boardsUri = sourceBaseUrl.replace(path: '/boards.json');
      final response = await client.get(boardsUri);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final isVichan =
            decoded is List ||
            (decoded is Map<String, dynamic> && decoded['boards'] is List);
        if (isVichan) {
          return const SourceProbeResult(
            isCompatible: true,
            healthState: SourceHealthState.operational,
            detectedSoftware: SourceSoftwareType.vichan,
            detectedTitle: 'Vichan / Tinyboard Imageboard',
          );
        }
      }
      return SourceProbeResult(
        isCompatible: false,
        healthState: response.statusCode >= 500
            ? SourceHealthState.temporarilyUnavailable
            : SourceHealthState.unknown,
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
    final uri = Uri.parse(source.baseUrl).replace(path: '/boards.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Vichan boards',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body);
    final rawList = decoded is List
        ? decoded
        : (decoded is Map<String, dynamic> && decoded['boards'] is List)
        ? decoded['boards'] as List
        : const [];

    return rawList.map((item) {
      final m = item as Map<String, dynamic>;
      final boardId = (m['uri'] as String?) ?? (m['board'] as String? ?? '');
      final rawSfw = m['sfw'];
      final isSfw = switch (rawSfw) {
        bool b => b,
        num n => n != 0,
        String s => s == '1' || s.toLowerCase() == 'true',
        _ => true,
      };
      return Board(
        sourceId: source.id,
        boardId: boardId,
        title: (m['title'] as String?) ?? boardId,
        description: (m['subtitle'] as String?) ?? '',
        isNsfw: !isSfw,
        pages: (m['max_pages'] as num?)?.toInt() ?? 10,
      );
    }).toList();
  }

  @override
  Future<List<Thread>> getCatalog(
    ImageboardSource source,
    Board board,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/${board.boardId}/catalog.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Vichan catalog',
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
            isLocked: (tm['locked'] as num? ?? 0) == 1,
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
    final zeroIndexed = (page - 1).clamp(0, 999);
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/${board.boardId}/$zeroIndexed.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Vichan page $page',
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
      final posts = <Post>[];
      for (var i = 0; i < postsList.length; i++) {
        posts.add(
          _parsePost(
            source,
            board,
            threadId,
            postsList[i] as Map<String, dynamic>,
            isOp: i == 0,
          ),
        );
      }
      threads.add(
        Thread(
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          opPost: posts.first,
          subject: posts.first.subject,
          replyCount: (first['replies'] as num?)?.toInt() ?? 0,
          imageCount: (first['images'] as num?)?.toInt() ?? 0,
          posts: posts,
        ),
      );
    }
    return BoardPage(
      pageNumber: page,
      threads: threads,
      hasNextPage: page < board.pages,
    );
  }

  @override
  Uri? threadPageUrl(
    ImageboardSource source,
    String boardId,
    String threadId, {
    String? postId,
  }) => sitePageUrl(source.baseUrl, [
    boardId,
    'res',
    '$threadId.html',
  ], fragment: postId);

  @override
  Future<Thread> getThread(
    ImageboardSource source,
    Board board,
    String threadId,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/${board.boardId}/res/$threadId.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Vichan thread $threadId',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawPosts = (data['posts'] as List?) ?? const [];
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
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final attachments = <Attachment>[];

    if (m['tim'] != null && m['ext'] != null) {
      attachments.add(
        _parseAttachment(
          source: source,
          board: board,
          threadId: threadId,
          postId: postId,
          base: base,
          fileMap: m,
        ),
      );
    }

    final extraFiles = m['extra_files'];
    if (extraFiles is List) {
      for (var i = 0; i < extraFiles.length; i++) {
        final item = extraFiles[i];
        if (item is Map<String, dynamic> &&
            item['tim'] != null &&
            item['ext'] != null) {
          attachments.add(
            _parseAttachment(
              source: source,
              board: board,
              threadId: threadId,
              postId: postId,
              base: base,
              fileMap: item,
              index: i + 1,
            ),
          );
        }
      }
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
    );
  }

  Attachment _parseAttachment({
    required ImageboardSource source,
    required Board board,
    required String threadId,
    required String postId,
    required String base,
    required Map<String, dynamic> fileMap,
    int index = 0,
  }) {
    final tim = fileMap['tim'].toString();
    final ext = (fileMap['ext'] as String).replaceAll('.', '').toLowerCase();
    final parsedBase = Uri.tryParse(base);
    final host = parsedBase?.host.toLowerCase() ?? '';
    final is8kun = host == '8kun.top' || host.endsWith('.8kun.top');
    final mediaBase = is8kun ? 'https://media.8kun.top' : base;

    final rawFpath = fileMap['fpath'];
    final isFileStore =
        rawFpath == 1 ||
        rawFpath == true ||
        rawFpath == '1' ||
        (rawFpath == null &&
            is8kun &&
            RegExp(r'^[0-9a-fA-F]{64}$').hasMatch(tim));

    final String mediaUrl;
    final String thumbnailUrl;
    if (isFileStore) {
      mediaUrl = '$mediaBase/file_store/$tim.$ext';
      final thumbExt =
          (ext == 'png' || ext == 'gif' || ext == 'webp' || ext == 'jpg')
          ? ext
          : 'jpg';
      thumbnailUrl = '$mediaBase/file_store/thumb/$tim.$thumbExt';
    } else {
      mediaUrl = '$mediaBase/${board.boardId}/src/$tim.$ext';
      thumbnailUrl = '$mediaBase/${board.boardId}/thumb/$tim.jpg';
    }

    final kind = _media.classifyExtension(ext);
    final suffix = index == 0 ? '' : ':$index';
    return Attachment(
      attachmentId: '${source.id}:${board.boardId}:$tim$suffix',
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      postId: postId,
      filename: (fileMap['filename'] as String?) ?? tim,
      extension: ext,
      mimeType: kind == MediaKind.video ? 'video/$ext' : 'image/$ext',
      mediaUrl: mediaUrl,
      thumbnailUrl: thumbnailUrl,
      fileSizeBytes: (fileMap['fsize'] as num?)?.toInt() ?? 0,
      width: (fileMap['w'] as num?)?.toInt(),
      height: (fileMap['h'] as num?)?.toInt(),
      md5Hash: fileMap['md5'] as String?,
      mediaKind: kind,
    );
  }
}
