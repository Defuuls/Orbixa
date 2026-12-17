import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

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
    ref.read(filterRulesProvider.notifier).addRule(
          pattern: pattern,
          kind: _kind,
          dimOnly: _dimOnly,
        );
    _patternController.clear();
  }

  @override
  Widget build(BuildContext context) {
    final rules = ref.watch(filterRulesProvider);
    final colors = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(title: const Text('Regex & Hash Filter Manager')),
      body: Column(
        children: [
          Card(
            margin: const EdgeInsets.all(12),
            child: Padding(
              padding: const EdgeInsets.all(14),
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
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onSubmitted: (_) => _addRule(),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      DropdownButton<String>(
                        value: _kind,
                        items: const [
                          DropdownMenuItem(
                            value: 'keyword',
                            child: Text('Keyword'),
                          ),
                          DropdownMenuItem(
                            value: 'regex',
                            child: Text('Regex'),
                          ),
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
                      FilterChip(
                        label: const Text('Dim instead of hide'),
                        selected: _dimOnly,
                        onSelected: (v) => setState(() => _dimOnly = v),
                      ),
                      FilledButton.icon(
                        onPressed: _addRule,
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Add Rule'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: rules.isEmpty
                ? const OrbixaStatusView(
                    icon: Icons.filter_alt_outlined,
                    title: 'No filter rules yet',
                    message:
                        'Add a keyword, regex, filename, or perceptual hash rule above.',
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 0, 12, 24),
                    itemCount: rules.length,
                    separatorBuilder: (_, _) => const SizedBox(height: 6),
                    itemBuilder: (context, index) {
                      final rule = rules[index];
                      return Card(
                        child: ListTile(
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
                                      ? Icons.opacity_rounded
                                      : Icons.visibility_off_outlined,
                                ),
                                onPressed: () => ref
                                    .read(filterRulesProvider.notifier)
                                    .toggleDimOnly(rule),
                              ),
                              IconButton(
                                tooltip: 'Delete rule',
                                icon: const Icon(Icons.delete_outline_rounded),
                                onPressed: () => ref
                                    .read(filterRulesProvider.notifier)
                                    .removeRule(rule.id),
                              ),
                            ],
                          ),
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
