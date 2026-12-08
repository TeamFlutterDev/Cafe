/// Device-local printing toggles that don't require extra database columns
/// (so existing Cloud/Local schemas keep working unchanged):
/// - whether a restaurant prints its logo on bills
/// - whether each thermal printer prints Tamil / local-language lines as a
///   raster image (`GS v 0`).
library;

import 'package:shared_preferences/shared_preferences.dart';

class PrintPrefs {
  PrintPrefs._();

  static String _logoKey(String companyId) => 'print_show_logo_$companyId';
  static String _localLangKey(String printerId) =>
      'print_local_lang_$printerId';

  static Future<bool> getShowLogo(String companyId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_logoKey(companyId)) ?? false;
  }

  static Future<void> setShowLogo(String companyId, bool value) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_logoKey(companyId), value);
  }

  static Future<bool> getPrintLocalLanguage(String printerId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getBool(_localLangKey(printerId)) ?? true;
  }

  static Future<void> setPrintLocalLanguage(
    String printerId,
    bool value,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_localLangKey(printerId), value);
  }
}
