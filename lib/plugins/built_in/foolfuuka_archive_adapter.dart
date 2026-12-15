import 'dart:convert';
import 'package:imageboard_media/imageboard_media.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:imageboard_plugin_api/imageboard_plugin_api.dart';
import 'html_utils.dart';

/// External archive adapter for FoolFuuka-compatible archives (e.g., Desuarchive, Fireden).
class FoolFuukaArchiveAdapter extends ArchiveAdapter {
  FoolFuukaArchiveAdapter({
    MediaInspector mediaInspector = const MediaInspector(),
  }) : _media = mediaInspector;

  final MediaInspector _media;

  static const Plugin pluginMetadata = Plugin(
    id: 'builtin.foolfuuka',
    name: 'FoolFuuka Archive Adapter',
    version: '1.0.0',
    description: 'Read-only external archive lookup for FoolFuuka instances.',
    softwareType: SourceSoftwareType.archive,
    supportedDomains: [PluginSecurityGuard.sourceHostScope],
    capabilities: {
      PluginCapability.archiveLookup,
      PluginCapability.threadRetrieval,
      PluginCapability.postParsing,
      PluginCapability.attachmentResolution,
    },
  );

  @override
  Plugin get metadata => pluginMetadata;

  @override
  Future<bool> checkAvailability(
    Archive archive,
    PluginHttpClient client,
  ) async {
    try {
      final response = await client.get(Uri.parse(archive.baseUrl));
      return response.statusCode >= 200 && response.statusCode < 400;
    } catch (_) {
      return false;
    }
  }

  @override
  Future<ArchiveSnapshot?> lookupThread(
    Archive archive,
    String sourceId,
    String boardId,
    String threadId,
    PluginHttpClient client,
  ) async {
    final uri = Uri.parse(archive.baseUrl).replace(
      path: '/_/api/chan/thread/',
      queryParameters: {'board': boardId, 'num': threadId},
    );
    final response = await client.get(uri);
    if (response.statusCode != 200) return null;

    final decoded = jsonDecode(response.body);
    if (decoded is! Map<String, dynamic>) return null;
    final threadData = decoded[threadId] as Map<String, dynamic>?;
    if (threadData == null) return null;

    final posts = <Post>[];
    final opMap = threadData['op'] as Map<String, dynamic>?;
    if (opMap != null) {
      posts.add(
        _parseArchivePost(sourceId, boardId, threadId, opMap, isOp: true),
      );
    }
    final repliesMap = threadData['posts'] as Map<String, dynamic>?;
    if (repliesMap != null) {
      for (final entry in repliesMap.values) {
        if (entry is Map<String, dynamic>) {
          posts.add(
            _parseArchivePost(sourceId, boardId, threadId, entry, isOp: false),
          );
        }
      }
    }
    if (posts.isEmpty) return null;

    final attachmentCount = posts.fold<int>(
      0,
      (sum, p) => sum + p.attachments.length,
    );

    return ArchiveSnapshot(
      snapshotId: '${archive.id}:$sourceId:$boardId:$threadId',
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      capturedAt: DateTime.now(),
      mode: ArchivePreservationMode.threadSnapshot,
      postCount: posts.length,
      attachmentCount: attachmentCount,
      archiveSourceId: archive.id,
      title: posts.first.subject ?? 'Archived Thread #$threadId',
      posts: posts,
    );
  }

  Post _parseArchivePost(
    String sourceId,
    String boardId,
    String threadId,
    Map<String, dynamic> m, {
    required bool isOp,
  }) {
    final postId = (m['num'] ?? '').toString();
    final rawComment =
        (m['comment_processed'] as String?) ?? (m['comment'] as String?) ?? '';
    final plainComment = PostHtmlUtils.htmlToPlainText(rawComment);
    final attachments = <Attachment>[];

    final media = m['media'] as Map<String, dynamic>?;
    if (media != null && media['media_link'] != null) {
      final filename = (media['media_filename'] as String?) ?? 'media';
      final ext = filename.contains('.') ? filename.split('.').last : '';
      attachments.add(
        Attachment(
          attachmentId: 'archive:$sourceId:$boardId:$postId',
          sourceId: sourceId,
          boardId: boardId,
          threadId: threadId,
          postId: postId,
          filename: filename.replaceAll(RegExp(r'\.[^.]+$'), ''),
          extension: ext,
          mimeType: _media.classifyExtension(ext) == MediaKind.video
              ? 'video/$ext'
              : 'image/$ext',
          mediaUrl: media['media_link'] as String,
          thumbnailUrl: media['thumb_link'] as String?,
          fileSizeBytes: int.tryParse('${media['media_size'] ?? 0}') ?? 0,
          width: int.tryParse('${media['media_w'] ?? ''}'),
          height: int.tryParse('${media['media_h'] ?? ''}'),
          mediaKind: _media.classifyExtension(ext),
        ),
      );
    }

    return Post(
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      postId: postId,
      timestamp: DateTime.fromMillisecondsSinceEpoch(
        (int.tryParse('${m['timestamp'] ?? 0}') ?? 0) * 1000,
      ),
      author: (m['name'] as String?) ?? 'Anonymous',
      tripcode: m['trip'] as String?,
      subject: m['title'] as String?,
      commentRaw: rawComment,
      commentText: plainComment,
      attachments: attachments,
      replyToIds: PostHtmlUtils.extractReplyIds(plainComment),
      isOp: isOp,
    );
  }
}
