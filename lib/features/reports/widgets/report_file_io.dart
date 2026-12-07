import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';
import 'package:printing/printing.dart';

/// Phones get the share sheet; computers get a file in Downloads.
/// Returns a message for the user.
Future<String> saveReportFile(String filename, Uint8List bytes) async {
  if (Platform.isAndroid || Platform.isIOS) {
    // `sharePdf` shares any bytes under the given file name.
    await Printing.sharePdf(bytes: bytes, filename: filename);
    return 'Shared $filename';
  }
  final dir =
      await getDownloadsDirectory() ?? await getApplicationDocumentsDirectory();
  final file = File('${dir.path}${Platform.pathSeparator}$filename');
  await file.writeAsBytes(bytes, flush: true);
  return 'Saved to ${file.path}';
}
