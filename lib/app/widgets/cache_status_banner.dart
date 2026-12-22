import 'package:flutter/material.dart';
import '../providers.dart';

/// Compact operational banner informing users when cached/archived data is
/// being displayed instead of a fresh live response.
class CacheStatusBanner extends StatelessWidget {
  const CacheStatusBanner({
    super.key,
    required this.message,
    this.icon = Icons.offline_pin_outlined,
    this.actionLabel,
    this.onAction,
  });

  factory CacheStatusBanner.fromNotice({
    Key? key,
    required CacheNotice notice,
    required String resourceLabel,
    VoidCallback? onRetry,
  }) {
    final local = notice.cachedAt.toLocal();
    final hh = local.hour.toString().padLeft(2, '0');
    final mm = local.minute.toString().padLeft(2, '0');
    final staleReason = notice.isRevalidating
        ? 'checking for updates'
        : notice.liveError.title;
    return CacheStatusBanner(
      key: key,
      icon: notice.isRevalidating
          ? Icons.sync_rounded
          : Icons.cloud_off_rounded,
      message: 'Showing cached $resourceLabel as of $hh:$mm — $staleReason.',
      actionLabel: onRetry != null ? 'Retry' : null,
      onAction: onRetry,
    );
  }

  final String message;
  final IconData icon;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Material(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            children: [
              Icon(icon, size: 17, color: colors.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: Theme.of(context).textTheme.bodySmall,
                ),
              ),
              if (actionLabel != null && onAction != null)
                TextButton(onPressed: onAction, child: Text(actionLabel!)),
            ],
          ),
        ),
      ),
    );
  }
}
