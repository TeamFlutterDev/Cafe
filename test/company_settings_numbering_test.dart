import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  group('CompanySettings serialization & defaults', () {
    test('defaultsFor derives bill prefix and GST type from company', () {
      final s1 = CompanySettings.defaultsFor(
        'c1',
        companyCode: 'aroma',
        hasGst: true,
      );
      expect(s1.billPrefix, 'AROMA');
      expect(s1.gstType, GstType.regular);
      expect(s1.billNumberMode, NumberingMode.common);
      expect(s1.billDigits, 6);
      expect(s1.billSeparator, '/');
      expect(s1.billIncludeFy, isTrue);

      final s2 = CompanySettings.defaultsFor('c2', companyCode: '', hasGst: false);
      expect(s2.billPrefix, 'CAFE');
      expect(s2.gstType, GstType.none);
    });

    test('fromJson / toJson round-trips and normalizes Postgres time & lists', () {
      final parsed = CompanySettings.fromJson({
        'company_id': 'c1',
        'bill_number_mode': 'device',
        'bill_prefix': 'rb01',
        'bill_digits': 5,
        'bill_separator': '-',
        'bill_include_fy': false,
        'takeaway_separate_series': true,
        'takeaway_prefix': 'tk',
        'kot_number_mode': 'device',
        'kot_prefix': 'kt',
        'kot_digits': 3,
        'kot_separator': '/',
        'kot_reset': 'fy',
        'waiter_mode': 'main_system',
        'ask_pax': false,
        'discount_presets': [10, 5, 20],
        'allow_custom_discount': false,
        'max_discount_percent': 25,
        'cancel_reasons': ['Wrong item', 'Sold out'],
        'paid_table_visible_minutes': 5,
        'item_timings_enabled': false,
        'gst_type': 'composition',
        'prices_include_gst': true,
        'round_off': 'none',
        'service_charge_percent': 5,
        'packing_charge': 15,
        'fssai_no': '12422999000123',
        'payment_modes': ['upi', 'card'],
        'default_payment_mode': 'cash', // not in payment_modes -> clamped to 'upi'
        'upi_id': 'cafe@okicici',
        'kot_late_minutes': 20,
        'business_day_cutoff': '04:30:00',
        'timezone': 'Asia/Kolkata',
        'report_paper': 'A5',
        'auto_lock_minutes': 30,
        'manager_approval': {
          'discount_over_max': true,
          'cancel_after_print': false,
          'reprint': true,
        },
        'offline_login_days': 14,
      });

      expect(parsed.billNumberMode, NumberingMode.device);
      expect(parsed.billPrefix, 'RB01');
      expect(parsed.billDigits, 5);
      expect(parsed.billSeparator, '-');
      expect(parsed.billIncludeFy, isFalse);
      expect(parsed.takeawaySeparateSeries, isTrue);
      expect(parsed.takeawayPrefix, 'TK');
      expect(parsed.kotNumberMode, NumberingMode.device);
      expect(parsed.kotPrefix, 'KT');
      expect(parsed.kotDigits, 3);
      expect(parsed.kotSeparator, '/');
      expect(parsed.kotReset, KotResetMode.fy);
      expect(parsed.waiterMode, WaiterMode.mainSystem);
      expect(parsed.discountPresets, [5, 10, 20]);
      expect(parsed.defaultPaymentMode, 'upi');
      expect(parsed.businessDayCutoff, '04:30');
      expect(parsed.gstType, GstType.composition);
      expect(parsed.roundOff, RoundOffMode.none);
      expect(parsed.managerApproval.cancelAfterPrint, isFalse);
      expect(parsed.reportPaper, 'A5');

      final json = parsed.toJson();
      final again = CompanySettings.fromJson(json);
      expect(again.billPrefix, 'RB01');
      expect(again.businessDayCutoff, '04:30');
      expect(again.kotReset, KotResetMode.fy);
      expect(again.waiterMode, WaiterMode.mainSystem);
      expect(again.managerApproval.cancelAfterPrint, isFalse);
    });
  });

  group('Business date & financial year rollover (31 Mar -> 1 Apr)', () {
    test('night shift before 04:00 cutoff stays on 31 Mar and previous FY', () {
      final beforeMidnight = DateTime(2026, 3, 31, 23, 45);
      final afterMidnightBeforeCutoff = DateTime(2026, 4, 1, 2, 15);
      final exactlyAtCutoff = DateTime(2026, 4, 1, 4, 0);

      final bd1 = businessDateFor(beforeMidnight, cutoffTime: '04:00');
      final bd2 = businessDateFor(
        afterMidnightBeforeCutoff,
        cutoffTime: '04:00',
      );
      final bd3 = businessDateFor(exactlyAtCutoff, cutoffTime: '04:00');

      expect(formatBusinessDate(bd1), '2026-03-31');
      expect(formatBusinessDate(bd2), '2026-03-31');
      expect(formatBusinessDate(bd3), '2026-04-01');

      expect(financialYearFor(bd1), '2025-26');
      expect(financialYearFor(bd2), '2025-26');
      expect(financialYearFor(bd3), '2026-27');
    });

    test('pads 2-digit century rollover FY correctly', () {
      expect(financialYearFor(DateTime(2099, 4, 1)), '2099-00');
      expect(financialYearFor(DateTime(2000, 1, 15)), '1999-00');
    });
  });

  group('Bill & KOT number formatting', () {
    const base = CompanySettings(companyId: 'c1', billPrefix: 'CAFE');

    test('formats common and device-wise bill numbers', () {
      final bd = DateTime(2026, 5, 10);
      expect(
        formatBillNumber(base, sequence: 124, businessDate: bd),
        'CAFE/2026-27/000124',
      );

      final deviceWise = base.copyWith(billNumberMode: NumberingMode.device);
      expect(
        formatBillNumber(
          deviceWise,
          sequence: 124,
          businessDate: bd,
          deviceCode: 'P1',
        ),
        'CAFE/P1/2026-27/000124',
      );

      // Local offline fallback when Common mode is active
      expect(
        formatBillNumber(
          base,
          sequence: 1,
          businessDate: bd,
          deviceCode: 'P2',
          forceDeviceCode: true,
        ),
        'CAFE/P2/2026-27/000001',
      );
    });

    test('supports custom digits, dash separator, FY off, and takeaway series', () {
      final custom = base.copyWith(
        billDigits: 4,
        billSeparator: '-',
        billIncludeFy: false,
        takeawaySeparateSeries: true,
        takeawayPrefix: 'TA',
      );
      final bd = DateTime(2026, 5, 10);
      expect(
        formatBillNumber(custom, sequence: 7, businessDate: bd),
        'CAFE-0007',
      );
      expect(
        formatBillNumber(
          custom,
          sequence: 7,
          businessDate: bd,
          billType: 'takeaway',
        ),
        'TA-0007',
      );
      expect(
        billSeriesKey(custom, billType: 'delivery'),
        'bill_takeaway',
      );
      expect(billSeriesKey(custom, billType: 'dine_in'), 'bill');
      expect(billPeriodKey(custom, bd), 'all');
    });

    test('formats KOT numbers across modes and separators', () {
      expect(formatKotNumber(base, sequence: 42), 'K0042');

      final devDash = base.copyWith(
        kotNumberMode: NumberingMode.device,
        kotSeparator: '-',
      );
      expect(
        formatKotNumber(devDash, sequence: 42, deviceCode: 'P1'),
        'P1-K0042',
      );

      final devSlash = devDash.copyWith(kotSeparator: '/', kotDigits: 5);
      expect(
        formatKotNumber(devSlash, sequence: 42, deviceCode: 'D1'),
        'D1/K00042',
      );

      final devNone = devDash.copyWith(kotSeparator: '', kotPrefix: 'KT');
      expect(
        formatKotNumber(devNone, sequence: 9, deviceCode: 'P2'),
        'P2KT0009',
      );
    });

    test('computes KOT reset period keys for daily, FY, and never', () {
      final bd = DateTime(2026, 3, 31);
      expect(kotPeriodKey(base, bd), '2026-03-31');
      expect(
        kotPeriodKey(base.copyWith(kotReset: KotResetMode.fy), bd),
        '2025-26',
      );
      expect(
        kotPeriodKey(base.copyWith(kotReset: KotResetMode.never), bd),
        'all',
      );
    });
  });

  group('DeviceSettingsService', () {
    test('loads defaults and persists sanitized device code, chime & KDS compact prefs', () async {
      SharedPreferences.setMockInitialValues({});
      final initial = await DeviceSettingsService.load();
      expect(initial.kitchenChimeEnabled, isTrue);
      expect(initial.kitchenChimeSound, 'Bell');
      expect(initial.kitchenCompactMode, isFalse);
      expect(initial.kitchenCompactColumns, 7);
      expect(initial.kitchenCompactItemCap, 4);

      await DeviceSettingsService.save(
        const DeviceSettings(
          deviceCode: 'p-2!',
          kitchenChimeEnabled: false,
          kitchenChimeSound: 'Ding-dong',
          kitchenCancelSound: 'Buzzer',
          repeatChimeUntilSeen: true,
          kitchenCompactMode: true,
          kitchenCompactColumns: 15,
          kitchenCompactItemCap: 3,
        ),
      );

      final reloaded = await DeviceSettingsService.load();
      expect(reloaded.deviceCode, 'P2');
      expect(reloaded.kitchenChimeEnabled, isFalse);
      expect(reloaded.kitchenChimeSound, 'Ding-dong');
      expect(reloaded.kitchenCancelSound, 'Buzzer');
      expect(reloaded.repeatChimeUntilSeen, isTrue);
      expect(reloaded.kitchenCompactMode, isTrue);
      expect(reloaded.kitchenCompactColumns, 10);
      expect(reloaded.kitchenCompactItemCap, 3);
    });
  });
}
