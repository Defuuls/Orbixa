import 'package:flutter_test/flutter_test.dart';
import 'package:imageboard_models/imageboard_models.dart';
import 'package:orbixa/features/media/media_viewer_screen.dart';

Attachment _item(String id, MediaKind kind) {
  return Attachment(
    attachmentId: id,
    sourceId: 'fourchan',
    boardId: 'gif',
    threadId: '1',
    postId: id,
    filename: id,
    extension: kind == MediaKind.video ? 'webm' : 'jpg',
    mimeType: kind == MediaKind.video ? 'video/webm' : 'image/jpeg',
    mediaUrl: 'https://i.4cdn.org/gif/$id',
    mediaKind: kind,
  );
}

void main() {
  test('splooge mode skips stills and stops after the last video', () {
    final items = [
      _item('v1', MediaKind.video),
      _item('still', MediaKind.image),
      _item('v2', MediaKind.video),
      _item('tail', MediaKind.image),
    ];

    expect(nextVideoIndex(items, 0), 2);
    expect(nextVideoIndex(items, 1), 2);
    expect(nextVideoIndex(items, 2), isNull);
    expect(nextVideoIndex(items, 3), isNull);
    expect(previousVideoIndex(items, 2), 0);
    expect(previousVideoIndex(items, 0), isNull);
  });
}
