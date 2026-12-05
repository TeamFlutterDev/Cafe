import 'package:flutter/services.dart';

/// Copies [csv] to the system clipboard on native targets.
Future<bool> exportCsvText(String filename, String csv) async {
  await Clipboard.setData(ClipboardData(text: csv));
  return false;
}
