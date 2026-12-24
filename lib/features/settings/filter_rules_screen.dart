import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/orbixa_icons.dart';
import '../../app/providers.dart';
import '../../app/widgets/orbixa_status_view.dart';

/// Dedicated ruleset manager for filtering threads/posts by keyword, regex,
/// original filename, or 64-bit perceptual media hash (dHash).
class FilterRulesScreen extends ConsumerStatefulWidget {
  const FilterRulesScreen({super.key});

  @override
  ConsumerState<FilterRulesScreen> createState() => _FilterRulesScreenState();
}

class _FilterRulesScreenState extends ConsumerState<FilterRulesScreen> {
  final TextEditingController _patternController = TextEditingController();
  String _kind = 'keyword';
  bool _dimOnly = true;

  @override
  void dispose() {
    _patternController.dispose();
    super.dispose();
  }

  void _addRule() {
    final pattern = _patternController.text.trim();
    if (pattern.isEmpty) return;
    if (_kind == 'regex') {
      try {
        RegExp(pattern);
      } on FormatException catch (e) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Invalid regex pattern: ${e.message}')),
        );
        return;
      }
    }
    ref
        .read(filterRulesProvider.notifier)
        .addRule(pattern: pattern, kind: _kind, dimOnly: _dimOnly);
    _patternController.clear();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Added $_kind rule "$pattern"'),
      ),
    );
  }

  Future<void> _confirmDeleteRule(dynamic rule) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Filter Rule?'),
        content: Text('Remove "${rule.pattern}" (${rule.kind.toUpperCase()})?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    ref.read(filterRulesProvider.notifier).removeRule(rule.id);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        behavior: SnackBarBehavior.floating,
        content: Text('Removed rule "${rule.pattern}"'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(filterRulesProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Regex & Hash Filter Manager')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: _patternController,
                  decoration: InputDecoration(
                    labelText: switch (_kind) {
                      'regex' => 'Regex pattern (e.g. \\bspoiler\\b)',
                      'filename' => 'Original filename substring',
                      'phash' => '16-char hex dHash (e.g. 8f3c1e...)',
                      _ => 'Keyword or phrase',
                    },
                    isDense: true,
                  ),
                  onSubmitted: (_) => _addRule(),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    DropdownButton<String>(
                      icon: const Icon(OrbixaIcons.chevronDown, size: 18),
                      value: _kind,
                      items: const [
                        DropdownMenuItem(
                          value: 'keyword',
                          child: Text('Keyword'),
                        ),
                        DropdownMenuItem(value: 'regex', child: Text('Regex')),
                        DropdownMenuItem(
                          value: 'filename',
                          child: Text('Filename'),
                        ),
                        DropdownMenuItem(
                          value: 'phash',
                          child: Text('Media Hash (dHash)'),
                        ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _kind = v);
                      },
                    ),
                    InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () => setState(() => _dimOnly = !_dimOnly),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Checkbox(
                              value: _dimOnly,
                              visualDensity: VisualDensity.compact,
                              onChanged: (v) =>
                                  setState(() => _dimOnly = v ?? true),
                            ),
                            const Text('Dim instead of hide'),
                          ],
                        ),
                      ),
                    ),
                    FilledButton.icon(
                      onPressed: _addRule,
                      icon: const Icon(OrbixaIcons.add, size: 18),
                      label: const Text('Add Rule'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: rules.isEmpty
                ? const OrbixaStatusView(
                    icon: OrbixaIcons.filter,
                    title: 'No filter rules yet',
                    message:
                        'Add a keyword, regex, filename, or perceptual hash rule above.',
                  )
                : ListView.separated(
                    padding: EdgeInsets.only(
                      bottom: 24 + MediaQuery.paddingOf(context).bottom,
                    ),
                    itemCount: rules.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final rule = rules[index];
                      return ListTile(
                        leading: Switch(
                          value: rule.enabled,
                          onChanged: (_) => ref
                              .read(filterRulesProvider.notifier)
                              .toggleEnabled(rule),
                        ),
                        title: Text(
                          rule.pattern,
                          style: TextStyle(
                            fontFamily: 'monospace',
                            color: rule.enabled
                                ? null
                                : colors.onSurfaceVariant,
                          ),
                        ),
                        subtitle: Text(
                          '${rule.kind.toUpperCase()} • ${rule.dimOnly ? 'Dim (preserve reply chain)' : 'Hide'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: rule.dimOnly
                                  ? 'Switch to Hide'
                                  : 'Switch to Dim instead of hide',
                              icon: Icon(
                                rule.dimOnly
                                    ? OrbixaIcons.opacity
                                    : OrbixaIcons.visibilityOff,
                              ),
                              onPressed: () => ref
                                  .read(filterRulesProvider.notifier)
                                  .toggleDimOnly(rule),
                            ),
                            IconButton(
                              tooltip: 'Delete rule',
                              icon: const Icon(OrbixaIcons.delete),
                              onPressed: () => _confirmDeleteRule(rule),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}
