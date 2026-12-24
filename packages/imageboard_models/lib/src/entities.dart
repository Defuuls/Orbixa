import 'enums.dart';

/// Registered imageboard source.
class ImageboardSource {
  const ImageboardSource({
    required this.id,
    required this.name,
    required this.baseUrl,
    required this.softwareType,
    required this.pluginId,
    this.capabilities = const <PluginCapability>{},
    this.healthState = SourceHealthState.unknown,
    this.lastVerifiedAt,
    this.supportsArchives = false,
    this.requiresAuth = false,
    this.isEnabled = true,
  });

  final String id;
  final String name;
  final String baseUrl;
  final SourceSoftwareType softwareType;
  final String pluginId;
  final Set<PluginCapability> capabilities;
  final SourceHealthState healthState;
  final DateTime? lastVerifiedAt;
  final bool supportsArchives;
  final bool requiresAuth;
  final bool isEnabled;

  ImageboardSource copyWith({
    String? name,
    String? baseUrl,
    SourceSoftwareType? softwareType,
    String? pluginId,
    Set<PluginCapability>? capabilities,
    SourceHealthState? healthState,
    DateTime? lastVerifiedAt,
    bool? supportsArchives,
    bool? requiresAuth,
    bool? isEnabled,
  }) {
    return ImageboardSource(
      id: id,
      name: name ?? this.name,
      baseUrl: baseUrl ?? this.baseUrl,
      softwareType: softwareType ?? this.softwareType,
      pluginId: pluginId ?? this.pluginId,
      capabilities: capabilities ?? this.capabilities,
      healthState: healthState ?? this.healthState,
      lastVerifiedAt: lastVerifiedAt ?? this.lastVerifiedAt,
      supportsArchives: supportsArchives ?? this.supportsArchives,
      requiresAuth: requiresAuth ?? this.requiresAuth,
      isEnabled: isEnabled ?? this.isEnabled,
    );
  }
}

/// Board metadata scoped to an [ImageboardSource].
class Board {
  const Board({
    required this.sourceId,
    required this.boardId,
    required this.title,
    this.description = '',
    this.isNsfw = false,
    this.pages = 10,
    this.threadsPerPage = 15,
    this.supportsCatalog = true,
    this.supportsArchive = false,
  });

  final String sourceId;
  final String boardId;
  final String title;
  final String description;
  final bool isNsfw;
  final int pages;
  final int threadsPerPage;
  final bool supportsCatalog;
  final bool supportsArchive;

  String get scopedId => '$sourceId:$boardId';
}

/// Media attachment with identity independent of mutable remote URLs.
class Attachment {
  const Attachment({
    required this.attachmentId,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.filename,
    required this.extension,
    required this.mimeType,
    required this.mediaUrl,
    this.thumbnailUrl,
    this.fileSizeBytes = 0,
    this.width,
    this.height,
    this.durationSeconds,
    this.md5Hash,
    this.sha256Hash,
    this.mediaKind = MediaKind.unknown,
    this.isSpoiler = false,
  });

  /// Stable logical identity independent of URL expiration.
  final String attachmentId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String filename;
  final String extension;
  final String mimeType;
  final String mediaUrl;
  final String? thumbnailUrl;
  final int fileSizeBytes;
  final int? width;
  final int? height;
  final double? durationSeconds;
  final String? md5Hash;
  final String? sha256Hash;
  final MediaKind mediaKind;
  final bool isSpoiler;

  String get fullFilename =>
      extension.isEmpty ? filename : '$filename.$extension';

  String get scopedId => '$sourceId:$boardId:$threadId:$postId:$attachmentId';

  /// True when the remote API stored a usable pixel size for this file.
  bool get hasKnownDimensions =>
      width != null && height != null && width! > 0 && height! > 0;

  /// Width divided by height when [hasKnownDimensions] is true.
  double? get aspectRatio {
    if (!hasKnownDimensions) return null;
    return width! / height!;
  }
}

/// Post entity scoped by source_id + board_id + thread_id + post_id.
class Post {
  const Post({
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.timestamp,
    this.author = 'Anonymous',
    this.tripcode,
    this.subject,
    this.commentRaw = '',
    this.commentText = '',
    this.attachments = const <Attachment>[],
    this.replyToIds = const <String>[],
    this.isOp = false,
    this.countryCode,
    this.posterId,
  });

  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final DateTime timestamp;
  final String author;
  final String? tripcode;
  final String? subject;
  final String commentRaw;
  final String commentText;
  final List<Attachment> attachments;
  final List<String> replyToIds;
  final bool isOp;
  final String? countryCode;
  final String? posterId;

  /// Canonical scoped post identity: source_id + board_id + thread_id + post_id.
  String get scopedId => '$sourceId:$boardId:$threadId:$postId';
}

/// Thread summary and optional hydrated posts.
class Thread {
  const Thread({
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.opPost,
    this.subject,
    this.replyCount = 0,
    this.imageCount = 0,
    this.isSticky = false,
    this.isLocked = false,
    this.isArchived = false,
    this.lastModified,
    this.posts = const <Post>[],
  });

  final String sourceId;
  final String boardId;
  final String threadId;
  final Post opPost;
  final String? subject;
  final int replyCount;
  final int imageCount;
  final bool isSticky;
  final bool isLocked;
  final bool isArchived;
  final DateTime? lastModified;
  final List<Post> posts;

  String get scopedId => '$sourceId:$boardId:$threadId';

  String get displayTitle {
    if (subject != null && subject!.trim().isNotEmpty) {
      return subject!.trim();
    }
    final text = opPost.commentText.trim();
    if (text.isNotEmpty) {
      return text.length > 80 ? '${text.substring(0, 80)}...' : text;
    }
    return 'Thread #$threadId';
  }
}

/// Local media file stored on filesystem (never as SQLite blob).
class MediaFile {
  const MediaFile({
    required this.id,
    required this.attachmentId,
    required this.sourceId,
    required this.localPath,
    required this.mimeType,
    required this.fileSizeBytes,
    required this.sha256Hash,
    required this.createdAt,
    this.width,
    this.height,
    this.exportedToGallery = false,
  });

  final String id;
  final String attachmentId;
  final String sourceId;
  final String localPath;
  final String mimeType;
  final int fileSizeBytes;
  final String sha256Hash;
  final DateTime createdAt;
  final int? width;
  final int? height;
  final bool exportedToGallery;
}

/// External archive provider metadata.
class Archive {
  const Archive({
    required this.id,
    required this.name,
    required this.baseUrl,
    this.supportedSourceIds = const <String>[],
    this.supportedSoftwareTypes = const <SourceSoftwareType>[],
    this.isAvailable = true,
    this.lastCheckedAt,
  });

  final String id;
  final String name;
  final String baseUrl;
  final List<String> supportedSourceIds;
  final List<SourceSoftwareType> supportedSoftwareTypes;
  final bool isAvailable;
  final DateTime? lastCheckedAt;
}

/// Immutable thread snapshot preserved locally or fetched from external archive.
class ArchiveSnapshot {
  const ArchiveSnapshot({
    required this.snapshotId,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.capturedAt,
    required this.mode,
    required this.postCount,
    required this.attachmentCount,
    this.archiveSourceId,
    this.storagePath,
    this.sha256Manifest,
    this.title = '',
    this.posts = const <Post>[],
  });

  final String snapshotId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final DateTime capturedAt;
  final ArchivePreservationMode mode;
  final int postCount;
  final int attachmentCount;
  final String? archiveSourceId;
  final String? storagePath;
  final String? sha256Manifest;
  final String title;
  final List<Post> posts;
}

/// Persistent download queue entry.
class Download {
  const Download({
    required this.id,
    required this.attachmentId,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.postId,
    required this.url,
    required this.destinationPath,
    required this.filename,
    required this.status,
    required this.createdAt,
    required this.updatedAt,
    this.bytesReceived = 0,
    this.totalBytes,
    this.supportsRange = false,
    this.etag,
    this.sha256Hash,
    this.retryCount = 0,
    this.errorMessage,
  });

  final String id;
  final String attachmentId;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String postId;
  final String url;
  final String destinationPath;
  final String filename;
  final DownloadStatus status;
  final DateTime createdAt;
  final DateTime updatedAt;
  final int bytesReceived;
  final int? totalBytes;
  final bool supportsRange;
  final String? etag;
  final String? sha256Hash;
  final int retryCount;
  final String? errorMessage;

  double? get progress {
    if (totalBytes == null || totalBytes! <= 0) return null;
    return (bytesReceived / totalBytes!).clamp(0.0, 1.0);
  }

  Download copyWith({
    String? destinationPath,
    DownloadStatus? status,
    DateTime? updatedAt,
    int? bytesReceived,
    int? totalBytes,
    bool? supportsRange,
    String? etag,
    String? sha256Hash,
    int? retryCount,
    String? errorMessage,
  }) {
    return Download(
      id: id,
      attachmentId: attachmentId,
      sourceId: sourceId,
      boardId: boardId,
      threadId: threadId,
      postId: postId,
      url: url,
      destinationPath: destinationPath ?? this.destinationPath,
      filename: filename,
      status: status ?? this.status,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      totalBytes: totalBytes ?? this.totalBytes,
      supportsRange: supportsRange ?? this.supportsRange,
      etag: etag ?? this.etag,
      sha256Hash: sha256Hash ?? this.sha256Hash,
      retryCount: retryCount ?? this.retryCount,
      errorMessage: errorMessage ?? this.errorMessage,
    );
  }
}

/// Saved favorite item.
class Favorite {
  const Favorite({
    required this.id,
    required this.kind,
    required this.sourceId,
    required this.boardId,
    required this.title,
    required this.createdAt,
    this.threadId,
    this.postId,
    this.subtitle = '',
    this.thumbnailUrl,
  });

  final String id;
  final FavoriteKind kind;
  final String sourceId;
  final String boardId;
  final String? threadId;
  final String? postId;
  final String title;
  final String subtitle;
  final String? thumbnailUrl;
  final DateTime createdAt;
}

/// Browsing history record.
class BrowsingHistory {
  const BrowsingHistory({
    required this.id,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.title,
    required this.visitedAt,
    this.lastReadPostId,
    this.thumbnailUrl,
  });

  final String id;
  final String sourceId;
  final String boardId;
  final String threadId;
  final String title;
  final DateTime visitedAt;
  final String? lastReadPostId;
  final String? thumbnailUrl;
}

/// Installed plugin metadata.
class Plugin {
  const Plugin({
    required this.id,
    required this.name,
    required this.version,
    required this.description,
    required this.softwareType,
    required this.supportedDomains,
    required this.capabilities,
    this.isBuiltIn = true,
    this.isEnabled = true,
  });

  final String id;
  final String name;
  final String version;
  final String description;
  final SourceSoftwareType softwareType;
  final List<String> supportedDomains;
  final Set<PluginCapability> capabilities;
  final bool isBuiltIn;
  final bool isEnabled;
}

/// Link and attachment verification result.
class VerificationResult {
  const VerificationResult({
    required this.attachmentId,
    required this.url,
    required this.state,
    required this.checkedAt,
    this.httpStatus,
    this.redirectDestination,
    this.contentType,
    this.fileSignature,
    this.contentLength,
    this.isSafe = true,
    this.errorMessage,
  });

  final String attachmentId;
  final String url;
  final VerificationState state;
  final DateTime checkedAt;
  final int? httpStatus;
  final String? redirectDestination;
  final String? contentType;
  final String? fileSignature;
  final int? contentLength;
  final bool isSafe;
  final String? errorMessage;
}
