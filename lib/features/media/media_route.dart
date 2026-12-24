import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:imageboard_models/imageboard_models.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';
import '../onboarding/onboarding_controller.dart';
import '../onboarding/onboarding_screen.dart';
import 'media_viewer_screen.dart';

/// In-app path for a thread attachment. Not registered with the OS.
String orbixaMediaLocation({
  required String sourceId,
  required String boardId,
  required String threadId,
  required String attachmentId,
}) {
  return '/thread/${Uri.encodeComponent(sourceId)}/'
      '${Uri.encodeComponent(boardId)}/'
      '${Uri.encodeComponent(threadId)}/media/'
      '${Uri.encodeComponent(attachmentId)}';
}

/// Gallery payload passed when opening media from a mounted pane.
class MediaRouteLaunch {
  const MediaRouteLaunch({
    required this.attachments,
    this.initialIndex = 0,
    this.onAttachmentChanged,
  });

  final List<Attachment> attachments;
  final int initialIndex;
  final ValueChanged<Attachment>? onAttachmentChanged;
}

/// Opens [MediaViewerScreen] on the media route when a [GoRouter] is present.
///
/// Widget tests that pump a pane without go_router keep the previous
/// [Navigator.push] path so existing coverage still opens the viewer.
Future<void> openOrbixaMedia(
  BuildContext context, {
  required String sourceId,
  required String boardId,
  required String threadId,
  required String attachmentId,
  required List<Attachment> attachments,
  int initialIndex = 0,
  ValueChanged<Attachment>? onAttachmentChanged,
}) async {
  final launch = MediaRouteLaunch(
    attachments: attachments,
    initialIndex: initialIndex < 0 ? 0 : initialIndex,
    onAttachmentChanged: onAttachmentChanged,
  );
  final router = GoRouter.maybeOf(context);
  if (router != null) {
    await router.push<void>(
      orbixaMediaLocation(
        sourceId: sourceId,
        boardId: boardId,
        threadId: threadId,
        attachmentId: attachmentId,
      ),
      extra: launch,
    );
    return;
  }
  await Navigator.of(context).push<void>(
    PageRouteBuilder<void>(
      opaque: false,
      barrierColor: Colors.transparent,
      transitionDuration: const Duration(milliseconds: 180),
      reverseTransitionDuration: const Duration(milliseconds: 150),
      pageBuilder: (_, _, _) => MediaViewerScreen(
        attachments: attachments,
        initialIndex: launch.initialIndex,
        onAttachmentChanged: onAttachmentChanged,
      ),
      transitionsBuilder: (_, animation, _, child) =>
          FadeTransition(opacity: animation, child: child),
    ),
  );
}

List<Attachment> attachmentsFromThread(Thread thread) {
  final posts = thread.posts.isNotEmpty ? thread.posts : [thread.opPost];
  return posts.expand((post) => post.attachments).toList();
}

int mediaIndexForAttachmentId(
  List<Attachment> attachments,
  String attachmentId,
) {
  final byId = attachments.indexWhere(
    (att) => att.attachmentId == attachmentId,
  );
  if (byId >= 0) return byId;
  final asIndex = int.tryParse(attachmentId);
  if (asIndex != null && asIndex >= 0 && asIndex < attachments.length) {
    return asIndex;
  }
  return 0;
}

/// Rebuilds the viewer from a launch payload or the cached thread gallery.
class MediaRouteScreen extends ConsumerWidget {
  const MediaRouteScreen({
    super.key,
    required this.sourceId,
    required this.boardId,
    required this.threadId,
    required this.attachmentId,
  });

  final String sourceId;
  final String boardId;
  final String threadId;
  final String attachmentId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final completed = ref.watch(onboardingCompletedProvider);
    if (!completed) {
      return OnboardingScreen(
        onCompleted: () =>
            ref.read(onboardingCompletedProvider.notifier).completeOnboarding(),
      );
    }

    final extra = GoRouterState.of(context).extra;
    final launch = extra is MediaRouteLaunch ? extra : null;
    var attachments = launch?.attachments ?? const <Attachment>[];
    if (attachments.isEmpty) {
      attachments = _cachedAttachments(ref);
    }
    if (attachments.isEmpty) {
      return const Scaffold(
        body: OrbixaStatusView(
          icon: OrbixaIcons.brokenImage,
          title: 'Media unavailable',
          message:
              'This attachment is not in the cached thread. Open the thread once so Orbixa can restore the viewer.',
        ),
      );
    }

    final initialIndex =
        launch != null &&
            launch.initialIndex >= 0 &&
            launch.initialIndex < attachments.length
        ? launch.initialIndex
        : mediaIndexForAttachmentId(attachments, attachmentId);

    return MediaViewerScreen(
      attachments: attachments,
      initialIndex: initialIndex,
      onAttachmentChanged: launch?.onAttachmentChanged,
    );
  }

  List<Attachment> _cachedAttachments(WidgetRef ref) {
    final db = ref.read(databaseProvider);
    final thread = db.getCachedThread(sourceId, boardId, threadId);
    if (thread != null) {
      final cached = attachmentsFromThread(thread);
      if (cached.isNotEmpty) return cached;
    }
    if (boardId == 'local' && threadId == 'library') {
      return db
          .getMediaFiles()
          .where((file) => file.sourceId == sourceId)
          .map(_libraryAttachment)
          .toList();
    }
    return const <Attachment>[];
  }
}

Attachment _libraryAttachment(MediaFile file) {
  final base = file.localPath.split('/').last;
  final dot = base.lastIndexOf('.');
  final filename = dot > 0 ? base.substring(0, dot) : base;
  final extension = dot > 0 && dot < base.length - 1
      ? base.substring(dot + 1)
      : '';
  final kind = file.mimeType.startsWith('video/')
      ? MediaKind.video
      : file.mimeType.startsWith('image/')
      ? MediaKind.image
      : MediaKind.unknown;
  return Attachment(
    attachmentId: file.attachmentId,
    sourceId: file.sourceId,
    boardId: 'local',
    threadId: 'library',
    postId: file.id,
    filename: filename,
    extension: extension,
    mimeType: file.mimeType,
    mediaUrl: Uri.file(file.localPath).toString(),
    fileSizeBytes: file.fileSizeBytes,
    width: file.width,
    height: file.height,
    sha256Hash: file.sha256Hash,
    mediaKind: kind,
  );
}
