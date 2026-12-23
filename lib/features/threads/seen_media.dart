import 'package:imageboard_database/imageboard_database.dart';
import 'package:imageboard_models/imageboard_models.dart';

/// Which images of one thread look like each other, or like images in other
/// saved threads.
///
/// Reads the database once per thread. Scrolling and redrawing use the copy
/// in memory.
class SeenMedia {
  SeenMedia(this._db, this._thread)
    : _version = _db.perceptualHashVersion,
      _hashes = _db.getMediaPerceptualHashes(
        sourceId: _thread.sourceId,
        attachmentIds: [
          for (final post in _thread.posts)
            for (final attachment in post.attachments) attachment.attachmentId,
        ],
      );

  /// Keeps [current] while it still fits [thread], and reads again otherwise.
  factory SeenMedia.reuse(
    SeenMedia? current,
    OrbixaDatabase db,
    Thread thread,
  ) {
    if (current != null &&
        identical(current._thread, thread) &&
        identical(current._db, db) &&
        current._version == db.perceptualHashVersion) {
      return current;
    }
    return SeenMedia(db, thread);
  }

  final OrbixaDatabase _db;
  final Thread _thread;
  final int _version;
  final Map<String, String> _hashes;
  final Map<String, List<PerceptualMatch>> _matches = {};

  // Only read when an image with a hash comes on screen.
  late final PerceptualHashIndex _index = _db.loadPerceptualHashIndex();

  String? hashOf(Attachment attachment) => _hashes[attachment.attachmentId];

  /// Other threads with an image that looks like [attachment].
  List<PerceptualMatch> otherThreads(Attachment attachment) {
    final hash = hashOf(attachment);
    if (hash == null) return const [];
    return _matches[hash] ??= _index.findThreads(
      hash,
      excludeThreadScopedId:
          '${_thread.sourceId}/${_thread.boardId}/${_thread.threadId}',
    );
  }
}
