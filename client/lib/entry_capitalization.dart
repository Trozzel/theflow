import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

// Desktop keyboards don't respond to the sentence-case keyboard hint.
// Only change an initial keystroke, preserving pasted text and IME composition.
final initialCapitalization = [
  TextInputFormatter.withFunction((oldValue, value) {
    if (defaultTargetPlatform != TargetPlatform.macOS ||
        oldValue.text.isNotEmpty ||
        value.text.length != 1 ||
        !value.composing.isCollapsed ||
        HardwareKeyboard.instance.isMetaPressed ||
        HardwareKeyboard.instance.isControlPressed) {
      return value;
    }
    final upper = value.text.toUpperCase();
    return upper.length == 1 ? value.copyWith(text: upper) : value;
  }),
];
