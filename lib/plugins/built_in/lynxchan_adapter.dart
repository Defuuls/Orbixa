import 'dart:convert';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// Read-only adapter for Lynxchan JSON APIs.
class LynxchanAdapter extends ImageboardAdapter {
  LynxchanAdapter({MediaInspector mediaInspector = const MediaInspector()})
    : _media = mediaInspector;

  final MediaInspector _media;

  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.lynxchan',
    name: 'Lynxchan JSON Adapter',
    version: '1.0.0',
    description: 'Read-only adapter for Lynxchan JSON endpoints.',
    softwareType: SourceSoftwareType.lynxchan,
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
      final boardsUri = sourceBaseUrl.replace(
        path: '/boards.js',
        queryParameters: {'json': '1'},
      );
      final response = await client.get(boardsUri);
      if (response.statusCode == 200) {
        final decoded = jsonDecode(response.body);
        final payload =
            decoded is Map<String, dynamic> &&
                decoded['data'] is Map<String, dynamic>
            ? decoded['data'] as Map<String, dynamic>
            : decoded;
        if (payload is Map<String, dynamic> && payload['boards'] is List) {
          return const SourceProbeResult(
            isCompatible: true,
            healthState: SourceHealthState.operational,
            detectedSoftware: SourceSoftwareType.lynxchan,
            detectedTitle: 'Lynxchan Imageboard',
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
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/boards.js', queryParameters: {'json': '1'});
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Lynxchan boards',
        statusCode: response.statusCode,
      );
    }
    final decoded = jsonDecode(response.body) as Map<String, dynamic>;
    final data = decoded['data'] is Map<String, dynamic>
        ? decoded['data'] as Map<String, dynamic>
        : decoded;
    final rawBoards = (data['boards'] as List?) ?? const [];
    return rawBoards.map((item) {
      final m = item as Map<String, dynamic>;
      final boardId = m['boardUri'] as String;
      return Board(
        sourceId: source.id,
        boardId: boardId,
        title: (m['boardName'] as String?) ?? boardId,
        description: (m['boardDescription'] as String?) ?? '',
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
        'Failed to load Lynxchan catalog',
        statusCode: response.statusCode,
      );
    }
    final rawThreads = jsonDecode(response.body) as List;
    return rawThreads.map((item) {
      final tm = item as Map<String, dynamic>;
      final threadId = tm['threadId'].toString();
      final op = _parsePost(source, board, threadId, tm, isOp: true);
      return Thread(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        opPost: op,
        subject: op.subject,
        replyCount: (tm['postCount'] as num?)?.toInt() ?? 0,
        imageCount: (tm['fileCount'] as num?)?.toInt() ?? 0,
        isSticky: (tm['pinned'] as bool?) ?? false,
        isLocked: (tm['locked'] as bool?) ?? false,
      );
    }).toList();
  }

  @override
  Future<BoardPage> getBoardPage(
    ImageboardSource source,
    Board board,
    int page,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(
      source.baseUrl,
    ).replace(path: '/${board.boardId}/$page.json');
    final response = await client.get(uri);
    if (response.statusCode != 200) {
      throw PluginException(
        'Failed to load Lynxchan page $page',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final rawThreads = (data['threads'] as List?) ?? const [];
    final threads = rawThreads.map((item) {
      final tm = item as Map<String, dynamic>;
      final threadId = tm['threadId'].toString();
      final op = _parsePost(source, board, threadId, tm, isOp: true);
      return Thread(
        sourceId: source.id,
        boardId: board.boardId,
        threadId: threadId,
        opPost: op,
        subject: op.subject,
        posts: [op],
      );
    }).toList();
    final pageCount = (data['pageCount'] as num?)?.toInt() ?? board.pages;
    return BoardPage(
      pageNumber: page,
      threads: threads,
      hasNextPage: page < pageCount,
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
        'Failed to load Lynxchan thread $threadId',
        statusCode: response.statusCode,
      );
    }
    final data = jsonDecode(response.body) as Map<String, dynamic>;
    final op = _parsePost(source, board, threadId, data, isOp: true);
    final rawReplies = (data['posts'] as List?) ?? const [];
    final posts = <Post>[
      op,
      ...rawReplies.map(
        (r) => _parsePost(
          source,
          board,
          threadId,
          r as Map<String, dynamic>,
          isOp: false,
        ),
      ),
    ];
    return Thread(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      opPost: op,
      subject: op.subject,
      replyCount: rawReplies.length,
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
    final postId = (m['postId'] ?? m['threadId']).toString();
    final rawComment = (m['message'] as String?) ?? '';
    final plainComment = PostHtmlUtils.htmlToPlainText(rawComment);
    final base = source.baseUrl.replaceAll(RegExp(r'/+$'), '');
    final rawFiles = (m['files'] as List?) ?? const [];
    final attachments = <Attachment>[];

    for (var i = 0; i < rawFiles.length; i++) {
      final f = rawFiles[i] as Map<String, dynamic>;
      final path = (f['path'] as String?) ?? '';
      final thumb = (f['thumb'] as String?) ?? '';
      final originalName = (f['originalName'] as String?) ?? 'file_$i';
      final ext = originalName.contains('.')
          ? originalName.split('.').last.toLowerCase()
          : '';
      attachments.add(
        Attachment(
          attachmentId: '${source.id}:${board.boardId}:$postId:$i',
          sourceId: source.id,
          boardId: board.boardId,
          threadId: threadId,
          postId: postId,
          filename: originalName.replaceAll(RegExp(r'\.[^.]+$'), ''),
          extension: ext,
          mimeType: (f['mime'] as String?) ?? 'application/octet-stream',
          mediaUrl: path.startsWith('http') ? path : '$base$path',
          thumbnailUrl: thumb.isEmpty
              ? null
              : (thumb.startsWith('http') ? thumb : '$base$thumb'),
          fileSizeBytes: (f['size'] as num?)?.toInt() ?? 0,
          width: (f['width'] as num?)?.toInt(),
          height: (f['height'] as num?)?.toInt(),
          mediaKind: _media.classifyExtension(ext),
        ),
      );
    }

    final creationStr = m['creation'] as String?;
    final timestamp = creationStr != null
        ? (DateTime.tryParse(creationStr) ?? DateTime.now())
        : DateTime.now();

    return Post(
      sourceId: source.id,
      boardId: board.boardId,
      threadId: threadId,
      postId: postId,
      timestamp: timestamp,
      author: (m['name'] as String?) ?? 'Anonymous',
      subject: m['subject'] as String?,
      commentRaw: rawComment,
      commentText: plainComment,
      attachments: attachments,
      replyToIds: PostHtmlUtils.extractReplyIds(plainComment),
      isOp: isOp,
    );
  }
}
