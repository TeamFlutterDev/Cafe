import 'dart:js_interop';
import 'dart:js_interop_unsafe';

/// Downloads [csv] directly in the browser using an anchor element.
Future<bool> exportCsvText(String filename, String csv) async {
  final doc = globalContext.getProperty<JSObject>('document'.toJS);
  final anchor = doc.callMethod<JSObject>('createElement'.toJS, 'a'.toJS);
  final dataUri = 'data:text/csv;charset=utf-8,${Uri.encodeComponent(csv)}';
  anchor.setProperty('href'.toJS, dataUri.toJS);
  anchor.setProperty('download'.toJS, filename.toJS);
  anchor.callMethod<JSAny?>('click'.toJS);
  return true;
}
