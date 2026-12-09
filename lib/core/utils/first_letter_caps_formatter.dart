import 'package:flutter/services.dart';

/// Capitalizes the first non-whitespace character of text input when it is a
/// lowercase letter, so desktop/web physical keyboards behave like mobile
/// `TextCapitalization.sentences`.
class FirstLetterCapsFormatter extends TextInputFormatter {
  const FirstLetterCapsFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final text = newValue.text;
    if (text.isEmpty) return newValue;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (ch.trim().isEmpty) continue;
      final upper = ch.toUpperCase();
      if (upper != ch && ch.toLowerCase() == ch && upper.length == 1) {
        return newValue.copyWith(
          text: '${text.substring(0, i)}$upper${text.substring(i + 1)}',
        );
      }
      break;
    }
    return newValue;
  }
}

/// True when [keyboardType] accepts free text rather than numbers, emails,
/// phone numbers, URLs, or passwords.
bool shouldCapitalizeFirstForKeyboard(
  TextInputType? keyboardType, {
  bool obscureText = false,
}) {
  if (obscureText) return false;
  if (keyboardType == null) return true;
  final index = keyboardType.index;
  if (index == TextInputType.number.index ||
      index == TextInputType.phone.index ||
      index == TextInputType.emailAddress.index ||
      index == TextInputType.url.index ||
      index == TextInputType.visiblePassword.index) {
    return false;
  }
  return true;
}

/// Returns [existing] formatters with [FirstLetterCapsFormatter] appended when
/// [enabled] is true.
List<TextInputFormatter> withFirstLetterCaps(
  List<TextInputFormatter>? existing, {
  bool enabled = true,
}) {
  if (!enabled) return existing ?? const [];
  return [
    if (existing != null) ...existing,
    const FirstLetterCapsFormatter(),
  ];
}
