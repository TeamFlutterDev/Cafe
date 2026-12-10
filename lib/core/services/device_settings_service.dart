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
/// devices): device code for Device-wise numbering, kitchen chime options,
/// and kitchen compact layout preferences.
class DeviceSettings {
  const DeviceSettings({
    this.deviceCode = 'D1',
    this.kitchenChimeEnabled = true,
    this.kitchenChimeSound = 'Bell',
    this.kitchenCancelSound = 'Alarm',
    this.repeatChimeUntilSeen = false,
    this.billPrinterId,
    this.kitchenCompactMode = false,
    this.kitchenCompactColumns = 7,
    this.kitchenCompactItemCap = 4,
    this.tableCardWidth = 176,
  });

  final String deviceCode;
  final bool kitchenChimeEnabled;
  final String kitchenChimeSound;
  final String kitchenCancelSound;
  final bool repeatChimeUntilSeen;

  /// The printer THIS device prints bills on (null = ask / system dialog).
  final String? billPrinterId;

  /// Kitchen Display System (KDS) compact density preferences on this device.
  final bool kitchenCompactMode;
  final int kitchenCompactColumns;
  final int kitchenCompactItemCap;

  /// Preferred minimum table card width (in logical px) on Tables & KOT.
  final int tableCardWidth;

  DeviceSettings copyWith({
    String? deviceCode,
    bool? kitchenChimeEnabled,
    String? kitchenChimeSound,
    String? kitchenCancelSound,
    bool? repeatChimeUntilSeen,
    String? billPrinterId,
    bool clearBillPrinter = false,
    bool? kitchenCompactMode,
    int? kitchenCompactColumns,
    int? kitchenCompactItemCap,
    int? tableCardWidth,
  }) => DeviceSettings(
    deviceCode: deviceCode ?? this.deviceCode,
    kitchenChimeEnabled: kitchenChimeEnabled ?? this.kitchenChimeEnabled,
    kitchenChimeSound: kitchenChimeSound ?? this.kitchenChimeSound,
    kitchenCancelSound: kitchenCancelSound ?? this.kitchenCancelSound,
    repeatChimeUntilSeen: repeatChimeUntilSeen ?? this.repeatChimeUntilSeen,
    billPrinterId: clearBillPrinter
        ? null
        : (billPrinterId ?? this.billPrinterId),
    kitchenCompactMode: kitchenCompactMode ?? this.kitchenCompactMode,
    kitchenCompactColumns:
        (kitchenCompactColumns ?? this.kitchenCompactColumns).clamp(4, 10),
    kitchenCompactItemCap:
        kitchenCompactItemCap ?? this.kitchenCompactItemCap,
    tableCardWidth: (tableCardWidth ?? this.tableCardWidth).clamp(116, 252),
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
  static const _keyKitchenCompact = 'kitchen_compact_mode';
  static const _keyKitchenCompactCols = 'kitchen_compact_columns';
  static const _keyKitchenCompactCap = 'kitchen_compact_item_cap';
  static const _keyTableCardWidth = 'table_card_width';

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
    final rawCols = prefs.getInt(_keyKitchenCompactCols) ?? 7;
    final rawCap = prefs.getInt(_keyKitchenCompactCap) ?? 4;
    final rawTableWidth = prefs.getInt(_keyTableCardWidth) ?? 176;
    return DeviceSettings(
      deviceCode: rawCode.isEmpty ? fallbackCode : rawCode,
      kitchenChimeEnabled: prefs.getBool(_keyChimeEnabled) ?? true,
      kitchenChimeSound:
          kKitchenChimeSounds.contains(chimeSound) ? chimeSound : 'Bell',
      kitchenCancelSound:
          kKitchenCancelSounds.contains(cancelSound) ? cancelSound : 'Alarm',
      repeatChimeUntilSeen: prefs.getBool(_keyRepeatChime) ?? false,
      billPrinterId: prefs.getString(_keyBillPrinter),
      kitchenCompactMode: prefs.getBool(_keyKitchenCompact) ?? false,
      kitchenCompactColumns: rawCols.clamp(4, 10),
      kitchenCompactItemCap: const [0, 3, 4].contains(rawCap) ? rawCap : 4,
      tableCardWidth: rawTableWidth.clamp(116, 252),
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
      prefs.setBool(_keyKitchenCompact, settings.kitchenCompactMode),
      prefs.setInt(
        _keyKitchenCompactCols,
        settings.kitchenCompactColumns.clamp(4, 10),
      ),
      prefs.setInt(
        _keyKitchenCompactCap,
        const [0, 3, 4].contains(settings.kitchenCompactItemCap)
            ? settings.kitchenCompactItemCap
            : 4,
      ),
      prefs.setInt(
        _keyTableCardWidth,
        settings.tableCardWidth.clamp(116, 252),
      ),
      if (settings.billPrinterId == null)
        prefs.remove(_keyBillPrinter)
      else
        prefs.setString(_keyBillPrinter, settings.billPrinterId!),
    ]);
  }
}
