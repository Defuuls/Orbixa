import 'package:flutter/material.dart';
import '../orbixa_icons.dart';
import '../providers.dart';

/// Compact operational banner informing users when cached/archived data is
/// being displayed instead of a fresh live response.
class CacheStatusBanner extends StatelessWidget {
  const CacheStatusBanner({
    super.key,
    required this.message,
    this.icon = OrbixaIcons.offlinePin,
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
      icon: notice.isRevalidating ? OrbixaIcons.sync : OrbixaIcons.cloudOff,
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
    return DecoratedBox(
      decoration: BoxDecoration(
        color: colors.surfaceContainer,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Row(
          children: [
            Icon(icon, size: 16, color: colors.onSurfaceVariant),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                message,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: colors.onSurfaceVariant),
              ),
            ),
            if (actionLabel != null && onAction != null)
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(44, 32),
                ),
                onPressed: onAction,
                child: Text(actionLabel!),
              ),
          ],
        ),
      ),
    );
  }
}
