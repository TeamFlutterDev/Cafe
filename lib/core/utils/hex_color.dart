import 'package:flutter/painting.dart';

/// `#RRGGBB` → [Color], or null when [hex] is missing or malformed.
Color? hexColor(String? hex) {
  if (hex == null) return null;
  final clean = hex.replaceFirst('#', '');
  if (clean.length != 6) return null;
  final v = int.tryParse(clean, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}
