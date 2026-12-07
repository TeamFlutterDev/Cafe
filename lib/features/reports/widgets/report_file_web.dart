import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';

/// Downloads the file in the browser. Returns a message for the user.
Future<String> saveReportFile(String filename, Uint8List bytes) async {
  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final anchor = doc.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  const type =
      'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
  anchor.setProperty(
    'href'.toJS,
    'data:$type;base64,${base64Encode(bytes)}'.toJS,
  );
  anchor.setProperty('download'.toJS, filename.toJS);
  anchor.callMethod<JSAny?>('click'.toJS);
  return 'Downloaded $filename';
}
