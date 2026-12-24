import 'package:flutter/material.dart';

/// Dark button that floats over a list while new content waits for the reader.
class RefreshPill extends StatelessWidget {
  const RefreshPill({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return FilledButton.icon(
      style: FilledButton.styleFrom(
        backgroundColor: isDark
            ? const Color(0xFF16181C)
            : const Color(0xFF0F1419),
        foregroundColor: Colors.white,
        side: BorderSide(
          color: isDark
              ? Theme.of(context).colorScheme.outlineVariant
              : Colors.transparent,
        ),
        elevation: 2,
        minimumSize: const Size(0, 38),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      ),
      icon: Icon(icon, size: 16),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      onPressed: onPressed,
    );
  }
}
