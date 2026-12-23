import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

const _letters = <String, LogicalKeyboardKey>{
  'a': LogicalKeyboardKey.keyA,
  'b': LogicalKeyboardKey.keyB,
  'c': LogicalKeyboardKey.keyC,
  'd': LogicalKeyboardKey.keyD,
  'e': LogicalKeyboardKey.keyE,
  'f': LogicalKeyboardKey.keyF,
  'g': LogicalKeyboardKey.keyG,
  'h': LogicalKeyboardKey.keyH,
  'i': LogicalKeyboardKey.keyI,
  'j': LogicalKeyboardKey.keyJ,
  'k': LogicalKeyboardKey.keyK,
  'l': LogicalKeyboardKey.keyL,
  'm': LogicalKeyboardKey.keyM,
  'n': LogicalKeyboardKey.keyN,
  'o': LogicalKeyboardKey.keyO,
  'p': LogicalKeyboardKey.keyP,
  'q': LogicalKeyboardKey.keyQ,
  'r': LogicalKeyboardKey.keyR,
  's': LogicalKeyboardKey.keyS,
  't': LogicalKeyboardKey.keyT,
  'u': LogicalKeyboardKey.keyU,
  'v': LogicalKeyboardKey.keyV,
  'w': LogicalKeyboardKey.keyW,
  'x': LogicalKeyboardKey.keyX,
  'y': LogicalKeyboardKey.keyY,
  'z': LogicalKeyboardKey.keyZ,
  'space': LogicalKeyboardKey.space,
  '/': LogicalKeyboardKey.slash,
};

/// The key chosen in Settings for [action], or [fallback].
SingleActivator shortcutFor(
  Map<String, String> keybindings,
  String action,
  LogicalKeyboardKey fallback,
) => SingleActivator(
  _letters[keybindings[action]?.trim().toLowerCase()] ?? fallback,
);

/// True while the reader types in a text field, when letters aren't shortcuts.
bool isTyping() {
  final focused = FocusManager.instance.primaryFocus?.context;
  if (focused == null) return false;
  final widget = focused.widget;
  final field = widget is EditableText
      ? widget
      : focused.findAncestorWidgetOfExactType<EditableText>();
  return field != null && !field.readOnly;
}
