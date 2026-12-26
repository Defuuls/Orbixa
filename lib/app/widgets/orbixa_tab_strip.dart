import 'package:flutter/material.dart';

/// Text tabs with a line under the open one.
class OrbixaTabStrip<T> extends StatelessWidget {
  const OrbixaTabStrip({
    super.key,
    required this.tabs,
    required this.selected,
    required this.onSelected,
  });

  final Map<T, String> tabs;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final MapEntry(key: value, value: label) in tabs.entries)
          OrbixaTextTab(
            label: label,
            selected: value == selected,
            onTap: () => onSelected(value),
          ),
      ],
    ),
  );
}

/// One tab of an [OrbixaTabStrip].
class OrbixaTextTab extends StatelessWidget {
  const OrbixaTextTab({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                maxLines: 1,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                  color: selected ? colors.onSurface : colors.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 6),
              AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                curve: Curves.easeOutCubic,
                height: 3,
                width: selected ? 32 : 0,
                decoration: BoxDecoration(
                  color: colors.onSurface,
                  borderRadius: BorderRadius.circular(999),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
