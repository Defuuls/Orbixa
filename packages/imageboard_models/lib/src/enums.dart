/// Supported imageboard software families.
enum SourceSoftwareType {
  fourChan,
  futaba,
  vichan,
  tinyboard,
  lynxchan,
  textboard,
  customApi,
  archive,
  unknown,
}

/// Connectivity and operational health states for a registered source.
enum SourceHealthState {
  reachable,
  operational,
  partiallySupported,
  authenticationRequired,
  temporarilyUnavailable,
  permanentlyUnavailable,
  unknown,
}

/// Capabilities that an imageboard or archive plugin can declare.
enum PluginCapability {
  boardDiscovery,
  catalogRetrieval,
  threadRetrieval,
  postParsing,
  attachmentResolution,
  pagination,
  mediaMetadata,
  archiveLookup,
  search,
  readAuthentication,
}

/// Classification of attachment media.
enum MediaKind {
  image,
  video,
  audio,
  document,
  unknown,
}

/// Verification lifecycle states for attachments and remote links.
enum VerificationState {
  unknown,
  checking,
  available,
  redirected,
  expired,
  invalidContent,
  downloaded,
  archived,
}

/// Preservation modes for local thread archives.
enum ArchivePreservationMode {
  threadSnapshot,
  completeLocalArchive,
}

/// Persistent download queue item status.
enum DownloadStatus {
  queued,
  downloading,
  paused,
  completed,
  failed,
  canceled,
}

/// Kind of favorite entry.
enum FavoriteKind {
  board,
  thread,
  post,
  attachment,
}
