/// Which server this device uses (Cloud = Supabase, Local = the restaurant's
/// own MySQL), remembered after the first-launch choice.
library;

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:convert';

import 'local_db.dart';

enum AppMode {
  cloud('cloud'),
  local('local');

  const AppMode(this.wire);
  final String wire;

  static AppMode? fromWire(String? v) => switch (v) {
    'cloud' => AppMode.cloud,
    'local' => AppMode.local,
    _ => null,
  };
}

/// What this device remembers about its server.
class AppModeStore {
  AppModeStore._();

  static const _kMode = 'app_mode';
  static const _kHost = 'local_db_host';
  static const _kPort = 'local_db_port';
  static const _kDb = 'local_db_name';
  static const _kUser = 'local_db_user';
  static const _kPassword = 'local_db_password';
  static const _kCompany = 'local_company_id';
  static const _kDeviceId = 'local_device_id';

  static const _secure = FlutterSecureStorage();

  /// `--dart-define=APP_MODE=cloud|local` skips the first-launch question
  /// (handy for development and for fixed deployments).
  static const String fixedMode = String.fromEnvironment('APP_MODE');

  static Future<AppMode?> loadMode() async {
    final fixed = AppMode.fromWire(fixedMode);
    if (fixed != null) return fixed;
    final prefs = await SharedPreferences.getInstance();
    return AppMode.fromWire(prefs.getString(_kMode));
  }

  static Future<void> saveMode(AppMode mode) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kMode, mode.wire);
  }

  /// A device that is already signed in to Cloud from before this feature
  /// existed is never asked the question.
  static Future<bool> looksLikeExistingCloudInstall() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.containsKey('user_session') ||
        prefs.containsKey('user_permissions');
  }

  static Future<void> saveLocalConfig(
    LocalDbConfig config, {
    String? companyId,
    String? deviceId,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kHost, config.host);
    await prefs.setInt(_kPort, config.port);
    await prefs.setString(_kDb, config.database);
    await prefs.setString(_kUser, config.user);
    await _writeSecret(_kPassword, config.password);
    if (companyId != null) await prefs.setString(_kCompany, companyId);
    if (deviceId != null) await prefs.setString(_kDeviceId, deviceId);
  }

  static Future<LocalDbConfig?> loadLocalConfig() async {
    final prefs = await SharedPreferences.getInstance();
    final host = prefs.getString(_kHost);
    final db = prefs.getString(_kDb);
    final user = prefs.getString(_kUser);
    if (host == null || db == null || user == null) return null;
    return LocalDbConfig(
      host: host,
      port: prefs.getInt(_kPort) ?? 3306,
      database: db,
      user: user,
      password: await _readSecret(_kPassword) ?? '',
    );
  }

  static Future<String?> loadCompanyId() async =>
      (await SharedPreferences.getInstance()).getString(_kCompany);

  static Future<String?> loadDeviceId() async =>
      (await SharedPreferences.getInstance()).getString(_kDeviceId);

  /// Forget the saved server completely. Not used by "change server", which
  /// keeps it until another setup is finished.
  static Future<void> clear() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in [_kMode, _kHost, _kPort, _kDb, _kUser, _kCompany, _kDeviceId]) {
      await prefs.remove(k);
    }
    await _deleteSecret(_kPassword);
  }

  // The password goes to the platform's secure storage. If that isn't
  // available (some desktop setups), fall back to the app's private
  // preferences rather than losing the setting.
  static Future<void> _writeSecret(String key, String value) async {
    try {
      await _secure.write(key: key, value: value);
      return;
    } on Object catch (e) {
      debugPrint('Secure storage unavailable, using preferences: $e');
    }
    await (await SharedPreferences.getInstance()).setString('fallback_$key', value);
  }

  static Future<String?> _readSecret(String key) async {
    try {
      final v = await _secure.read(key: key);
      if (v != null) return v;
    } on Object {
      // fall through to the fallback
    }
    return (await SharedPreferences.getInstance()).getString('fallback_$key');
  }

  static Future<void> _deleteSecret(String key) async {
    try {
      await _secure.delete(key: key);
    } on Object {
      // nothing to delete
    }
    await (await SharedPreferences.getInstance()).remove('fallback_$key');
  }
}

/// The PIN our team uses to set up (or change) a device's server.
///
/// Release builds must be given the PIN's hash:
/// `--dart-define=SETUP_PIN_HASH=<sha256 of "cafe-setup:<pin>">`.
/// Without it a release build refuses to set up a server. Debug builds
/// accept `1234` so development isn't blocked.
class SetupPin {
  SetupPin._();

  static const String _configuredHash = String.fromEnvironment('SETUP_PIN_HASH');

  static String hashOf(String pin) =>
      sha256.convert(utf8.encode('cafe-setup:$pin')).toString();

  static bool get isConfigured => _configuredHash.isNotEmpty || kDebugMode;

  static bool verify(String pin, {String? configuredHash, bool? debug}) {
    final expected = (configuredHash ?? _configuredHash);
    if (expected.isNotEmpty) return hashOf(pin) == expected;
    return (debug ?? kDebugMode) && pin == '1234';
  }
}
