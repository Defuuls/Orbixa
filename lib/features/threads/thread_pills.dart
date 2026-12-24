import 'package:flutter/material.dart';

import '../../app/providers.dart';

class ArchiveProgressPill extends StatelessWidget {
  const ArchiveProgressPill({
    super.key,
    required this.state,
    required this.onToggleCollapse,
    required this.onDismiss,
  });

  final ArchiveProgressState state;
  final VoidCallback onToggleCollapse;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasError = state.errorMessage != null;
    final statusLabel = state.isRunning
        ? (state.total > 0
              ? 'Archiving ${state.completed}/${state.total}'
              : 'Archiving thread...')
        : (hasError ? 'Archive failed' : 'Thread archived');

    return Material(
      elevation: 4,
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(999),
        side: BorderSide(color: colors.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (state.isRunning)
              SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  value: state.fraction,
                ),
              )
            else
              Icon(
                hasError
                    ? Icons.error_outline_rounded
                    : Icons.check_circle_outline_rounded,
                size: 16,
                color: hasError ? colors.error : colors.primary,
              ),
            if (!state.isCollapsed) ...[
              const SizedBox(width: 8),
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      statusLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      state.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
            IconButton(
              icon: Icon(
                state.isCollapsed
                    ? Icons.expand_less_rounded
                    : Icons.expand_more_rounded,
                size: 18,
              ),
              tooltip: state.isCollapsed
                  ? 'Expand archive status'
                  : 'Collapse archive status',
              onPressed: onToggleCollapse,
            ),
            if (!state.isRunning)
              IconButton(
                icon: const Icon(Icons.close_rounded, size: 18),
                tooltip: 'Dismiss archive status',
                onPressed: onDismiss,
              ),
          ],
        ),
      ),
    );
  }
}

/// Says that only one reply chain is listed, with a button to leave it.
class ReplyChainBar extends StatelessWidget {
  const ReplyChainBar({
    super.key,
    required this.rootPostId,
    required this.onExit,
  });

  final String rootPostId;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) => _ThreadNoticeBar(
    icon: Icons.account_tree_outlined,
    message: 'Chain #$rootPostId',
    actionLabel: 'Show all',
    onAction: onExit,
  );
}

/// Says how many posts are hidden, with a button to show them.
class HiddenPostsBar extends StatelessWidget {
  const HiddenPostsBar({
    super.key,
    required this.count,
    required this.hiddenByRule,
    required this.isShowing,
    required this.onToggle,
  });

  final int count;
  final bool hiddenByRule;
  final bool isShowing;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final posts = count == 1 ? 'post' : 'posts';
    final String message;
    if (isShowing) {
      message = 'Showing $count ${hiddenByRule ? 'filtered' : 'muted'} $posts';
    } else if (hiddenByRule) {
      message = '$count $posts hidden by active filters';
    } else {
      message = '$count muted $posts hidden';
    }
    return _ThreadNoticeBar(
      icon: isShowing
          ? Icons.visibility_outlined
          : Icons.visibility_off_outlined,
      message: message,
      actionLabel: isShowing ? 'Hide' : 'Show',
      onAction: onToggle,
    );
  }
}

/// Row between the thread's header and its posts: a note and one button.
class _ThreadNoticeBar extends StatelessWidget {
  const _ThreadNoticeBar({
    required this.icon,
    required this.message,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String message;
  final String actionLabel;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.45),
        border: Border(bottom: BorderSide(color: theme.dividerColor)),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: colors.onSurfaceVariant),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: theme.textTheme.bodySmall?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
          ),
          TextButton(onPressed: onAction, child: Text(actionLabel)),
        ],
      ),
    );
  }
}

/// One-time tip that points at the media rail.
class MediaRailTip extends StatelessWidget {
  const MediaRailTip({super.key, required this.onDismiss});

  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Material(
      elevation: 4,
      color: colors.surfaceContainer,
      shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.tips_and_updates_outlined,
              size: 14,
              color: colors.onSurfaceVariant,
            ),
            const SizedBox(width: 6),
            Text(
              (Theme.of(context).platform == TargetPlatform.iOS ||
                      Theme.of(context).platform == TargetPlatform.android ||
                      MediaQuery.sizeOf(context).width < 600)
                  ? 'Drag the edge to jump to media'
                  : 'Hover/drag rail to jump to media',
              style: theme.textTheme.labelSmall?.copyWith(
                color: colors.onSurface,
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: onDismiss,
              child: Text(
                'Got it',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: colors.primary,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
