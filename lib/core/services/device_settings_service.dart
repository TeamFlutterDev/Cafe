import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../models/company_settings.dart';

const List<String> kKitchenChimeSounds = ['Bell', 'Ding-dong', 'Soft chime'];
const List<String> kKitchenCancelSounds = [
  'Alarm',
  'Buzzer',
  'Same as chime',
];

/// Per-device preferences saved locally on this device (not shared across
/// devices): device code for Device-wise numbering and kitchen chime options.
class DeviceSettings {
  const DeviceSettings({
    this.deviceCode = 'D1',
    this.kitchenChimeEnabled = true,
    this.kitchenChimeSound = 'Bell',
    this.kitchenCancelSound = 'Alarm',
    this.repeatChimeUntilSeen = false,
    this.billPrinterId,
  });

  final String deviceCode;
  final bool kitchenChimeEnabled;
  final String kitchenChimeSound;
  final String kitchenCancelSound;
  final bool repeatChimeUntilSeen;

  /// The printer THIS device prints bills on (null = ask / system dialog).
  final String? billPrinterId;

  DeviceSettings copyWith({
    String? deviceCode,
    bool? kitchenChimeEnabled,
    String? kitchenChimeSound,
    String? kitchenCancelSound,
    bool? repeatChimeUntilSeen,
    String? billPrinterId,
    bool clearBillPrinter = false,
  }) => DeviceSettings(
    deviceCode: deviceCode ?? this.deviceCode,
    kitchenChimeEnabled: kitchenChimeEnabled ?? this.kitchenChimeEnabled,
    kitchenChimeSound: kitchenChimeSound ?? this.kitchenChimeSound,
    kitchenCancelSound: kitchenCancelSound ?? this.kitchenCancelSound,
    repeatChimeUntilSeen: repeatChimeUntilSeen ?? this.repeatChimeUntilSeen,
    billPrinterId: clearBillPrinter
        ? null
        : (billPrinterId ?? this.billPrinterId),
  );
}

class DeviceSettingsService {
  DeviceSettingsService._();

  static const _keyDeviceCode = 'device_code';
  static const _keyChimeEnabled = 'kitchen_chime_enabled';
  static const _keyChimeSound = 'kitchen_chime_sound';
  static const _keyCancelSound = 'kitchen_cancel_sound';
  static const _keyRepeatChime = 'kitchen_repeat_chime';
  static const _keyBillPrinter = 'bill_printer_id';

  static String defaultDeviceCode() {
    if (kIsWeb) return 'D1';
    return switch (defaultTargetPlatform) {
      TargetPlatform.android || TargetPlatform.iOS => 'P1',
      _ => 'D1',
    };
  }

  static Future<DeviceSettings> load() async {
    final prefs = await SharedPreferences.getInstance();
    final fallbackCode = defaultDeviceCode();
    final rawCode = sanitizePrefix(
      prefs.getString(_keyDeviceCode) ?? '',
      maxLength: 6,
    );
    final chimeSound = prefs.getString(_keyChimeSound) ?? 'Bell';
    final cancelSound = prefs.getString(_keyCancelSound) ?? 'Alarm';
    return DeviceSettings(
      deviceCode: rawCode.isEmpty ? fallbackCode : rawCode,
      kitchenChimeEnabled: prefs.getBool(_keyChimeEnabled) ?? true,
      kitchenChimeSound:
          kKitchenChimeSounds.contains(chimeSound) ? chimeSound : 'Bell',
      kitchenCancelSound:
          kKitchenCancelSounds.contains(cancelSound) ? cancelSound : 'Alarm',
      repeatChimeUntilSeen: prefs.getBool(_keyRepeatChime) ?? false,
      billPrinterId: prefs.getString(_keyBillPrinter),
    );
  }

  static Future<void> save(DeviceSettings settings) async {
    final prefs = await SharedPreferences.getInstance();
    final cleanCode = sanitizePrefix(settings.deviceCode, maxLength: 6);
    await Future.wait([
      prefs.setString(
        _keyDeviceCode,
        cleanCode.isEmpty ? defaultDeviceCode() : cleanCode,
      ),
      prefs.setBool(_keyChimeEnabled, settings.kitchenChimeEnabled),
      prefs.setString(_keyChimeSound, settings.kitchenChimeSound),
      prefs.setString(_keyCancelSound, settings.kitchenCancelSound),
      prefs.setBool(_keyRepeatChime, settings.repeatChimeUntilSeen),
      if (settings.billPrinterId == null)
        prefs.remove(_keyBillPrinter)
      else
        prefs.setString(_keyBillPrinter, settings.billPrinterId!),
    ]);
  }
}
