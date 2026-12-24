import 'package:flutter/material.dart';

import '../orbixa_icons.dart';

/// A search field with a button that clears it.
class OrbixaSearchField extends StatelessWidget {
  const OrbixaSearchField({
    super.key,
    required this.controller,
    required this.hintText,
    required this.onChanged,
    this.onSubmitted,
    this.focusNode,
  });

  final TextEditingController controller;
  final FocusNode? focusNode;
  final String hintText;

  /// Called when the text changes, also when the button clears it.
  final ValueChanged<String> onChanged;
  final ValueChanged<String>? onSubmitted;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
    valueListenable: controller,
    builder: (context, value, _) => TextField(
      controller: controller,
      focusNode: focusNode,
      textInputAction: TextInputAction.search,
      decoration: InputDecoration(
        hintText: hintText,
        prefixIcon: const Icon(OrbixaIcons.search, size: 20),
        suffixIcon: value.text.isEmpty
            ? null
            : IconButton(
                icon: const Icon(OrbixaIcons.close, size: 18),
                tooltip: 'Clear search',
                onPressed: () {
                  controller.clear();
                  onChanged('');
                },
              ),
        isDense: true,
      ),
      onChanged: onChanged,
      onSubmitted: onSubmitted,
    ),
  );
}
