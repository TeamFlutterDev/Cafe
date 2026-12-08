import 'dart:io' show Directory, Platform;

import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart' as sqflite;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

bool _ffiInitialized = false;

Future<DatabaseFactory> resolveSqliteFactory() async {
  final isDesktopOrTest =
      Platform.isWindows ||
      Platform.isLinux ||
      Platform.isMacOS ||
      Platform.environment.containsKey('FLUTTER_TEST');
  if (isDesktopOrTest) {
    if (!_ffiInitialized) {
      sqfliteFfiInit();
      _ffiInitialized = true;
    }
    return databaseFactoryFfi;
  }
  return sqflite.databaseFactory;
}

Future<String> defaultOfflineDbPath(String name) async {
  final dir = await getApplicationSupportDirectory();
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  final sep = Platform.pathSeparator;
  return '${dir.path}$sep$name';
}

Future<void> deleteDbDirectoryIfNeeded(String path) async {
  final dir = Directory(path).parent;
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
}
