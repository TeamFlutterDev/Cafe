/// Restaurant-wide settings (`company_settings`) and deterministic
/// Bill / KOT numbering helpers.
///
/// Matches `docs/superpowers/specs/2026-12-05-configuration-design.md`,
/// `docs/superpowers/specs/2026-12-05-supabase-additive-changes.md`, and
/// the locked `docs/web-view/settings_config_preview.html`.
library;

enum NumberingMode {
  common('common'),
  device('device');

  const NumberingMode(this.wire);
  final String wire;

  static NumberingMode fromWire(String? v) =>
      v == 'device' ? NumberingMode.device : NumberingMode.common;
}

enum KotResetMode {
  daily('daily'),
  fy('fy'),
  never('never');

  const KotResetMode(this.wire);
  final String wire;

  static KotResetMode fromWire(String? v) => switch (v) {
    'fy' => KotResetMode.fy,
    'never' => KotResetMode.never,
    _ => KotResetMode.daily,
  };
}

enum GstType {
  regular('regular'),
  composition('composition'),
  none('none');

  const GstType(this.wire);
  final String wire;

  static GstType fromWire(String? v) => switch (v) {
    'composition' => GstType.composition,
    'none' => GstType.none,
    _ => GstType.regular,
  };
}

enum RoundOffMode {
  nearest1('nearest_1'),
  none('none');

  const RoundOffMode(this.wire);
  final String wire;

  static RoundOffMode fromWire(String? v) =>
      v == 'none' ? RoundOffMode.none : RoundOffMode.nearest1;
}

enum WaiterMode {
  ownDevice('own_device'),
  mainSystem('main_system');

  const WaiterMode(this.wire);
  final String wire;

  static WaiterMode fromWire(String? v) =>
      v == 'main_system' ? WaiterMode.mainSystem : WaiterMode.ownDevice;
}

class ManagerApprovalRules {
  const ManagerApprovalRules({
    this.discountOverMax = true,
    this.cancelAfterPrint = true,
    this.reprint = true,
  });

  final bool discountOverMax;
  final bool cancelAfterPrint;
  final bool reprint;

  factory ManagerApprovalRules.fromJson(Object? raw) {
    if (raw is Map) {
      return ManagerApprovalRules(
        discountOverMax: raw['discount_over_max'] as bool? ?? true,
        cancelAfterPrint: raw['cancel_after_print'] as bool? ?? true,
        reprint: raw['reprint'] as bool? ?? true,
      );
    }
    return const ManagerApprovalRules();
  }

  Map<String, dynamic> toJson() => {
    'discount_over_max': discountOverMax,
    'cancel_after_print': cancelAfterPrint,
    'reprint': reprint,
  };

  ManagerApprovalRules copyWith({
    bool? discountOverMax,
    bool? cancelAfterPrint,
    bool? reprint,
  }) => ManagerApprovalRules(
    discountOverMax: discountOverMax ?? this.discountOverMax,
    cancelAfterPrint: cancelAfterPrint ?? this.cancelAfterPrint,
    reprint: reprint ?? this.reprint,
  );
}

const List<String> kDefaultCancelReasons = [
  'Customer cancelled',
  'Wrong item',
  'Not available',
  'Quality complaint',
];

const List<int> kDefaultDiscountPresets = [5, 10, 15];
const List<String> kAllPaymentModes = ['cash', 'upi', 'card'];

class CompanySettings {
  const CompanySettings({
    required this.companyId,
    this.billNumberMode = NumberingMode.common,
    this.billPrefix = 'CAFE',
    this.billDigits = 6,
    this.billSeparator = '/',
    this.billIncludeFy = true,
    this.takeawaySeparateSeries = false,
    this.takeawayPrefix = 'TA',
    this.kotNumberMode = NumberingMode.common,
    this.kotPrefix = 'K',
    this.kotDigits = 4,
    this.kotSeparator = '-',
    this.kotReset = KotResetMode.daily,
    this.waiterMode = WaiterMode.ownDevice,
    this.askPax = true,
    this.discountPresets = kDefaultDiscountPresets,
    this.allowCustomDiscount = true,
    this.maxDiscountPercent = 15,
    this.cancelReasons = kDefaultCancelReasons,
    this.paidTableVisibleMinutes = 3,
    this.itemTimingsEnabled = true,
    this.gstType = GstType.regular,
    this.pricesIncludeGst = false,
    this.roundOff = RoundOffMode.nearest1,
    this.serviceChargePercent = 0,
    this.packingCharge = 0,
    this.fssaiNo,
    this.paymentModes = kAllPaymentModes,
    this.defaultPaymentMode = 'cash',
    this.upiId,
    this.kotLateMinutes = 15,
    this.businessDayCutoff = '04:00',
    this.timezone = 'Asia/Kolkata',
    this.reportPaper = 'A4',
    this.autoLockMinutes = 10,
    this.managerApproval = const ManagerApprovalRules(),
    this.offlineLoginDays = 7,
  });

  final String companyId;

  // Numbering
  final NumberingMode billNumberMode;
  final String billPrefix;
  final int billDigits;
  final String billSeparator;
  final bool billIncludeFy;
  final bool takeawaySeparateSeries;
  final String takeawayPrefix;
  final NumberingMode kotNumberMode;
  final String kotPrefix;
  final int kotDigits;
  final String kotSeparator;
  final KotResetMode kotReset;

  // Waiter & ordering
  final WaiterMode waiterMode;
  final bool askPax;
  final List<int> discountPresets;
  final bool allowCustomDiscount;
  final double maxDiscountPercent;
  final List<String> cancelReasons;
  final int paidTableVisibleMinutes;
  final bool itemTimingsEnabled;

  // Tax & charges
  final GstType gstType;
  final bool pricesIncludeGst;
  final RoundOffMode roundOff;
  final double serviceChargePercent;
  final double packingCharge;
  final String? fssaiNo;

  // Payments
  final List<String> paymentModes;
  final String defaultPaymentMode;
  final String? upiId;

  /// Enabled payment modes, lower-case, never empty (falls back to cash).
  List<String> get enabledPaymentModes {
    final modes = paymentModes
        .map((m) => m.trim().toLowerCase())
        .where(kAllPaymentModes.contains)
        .toList();
    return modes.isEmpty ? const ['cash'] : modes;
  }

  /// Default mode, lower-case, guaranteed to be one of [enabledPaymentModes].
  String get effectiveDefaultPaymentMode {
    final modes = enabledPaymentModes;
    final def = defaultPaymentMode.trim().toLowerCase();
    return modes.contains(def) ? def : modes.first;
  }

  // Kitchen, business day & region, security
  final int kotLateMinutes;
  final String businessDayCutoff;
  final String timezone;
  final String reportPaper;
  final int autoLockMinutes;
  final ManagerApprovalRules managerApproval;
  final int offlineLoginDays;

  factory CompanySettings.defaultsFor(
    String companyId, {
    String? companyCode,
    bool hasGst = true,
  }) {
    final cleanCode = sanitizePrefix(companyCode ?? '');
    return CompanySettings(
      companyId: companyId,
      billPrefix: cleanCode.isEmpty ? 'CAFE' : cleanCode,
      gstType: hasGst ? GstType.regular : GstType.none,
    );
  }

  factory CompanySettings.fromJson(
    Map<String, dynamic> json, {
    String? fallbackCompanyCode,
    bool fallbackHasGst = true,
  }) {
    final cleanFallback = sanitizePrefix(fallbackCompanyCode ?? '');
    final rawPrefix = sanitizePrefix(json['bill_prefix'] as String? ?? '');
    final resolvedPrefix = rawPrefix.isNotEmpty
        ? rawPrefix
        : (cleanFallback.isNotEmpty ? cleanFallback : 'CAFE');

    final rawModes = json['payment_modes'];
    // Key absent → legacy default (all modes). Key present but empty/invalid
    // → Cash only, never silently re-enable every mode.
    final List<String> safeModes;
    if (rawModes is List) {
      final modes = rawModes
          .map((e) => e?.toString().trim().toLowerCase() ?? '')
          .where(kAllPaymentModes.contains)
          .toList();
      safeModes = modes.isEmpty ? const ['cash'] : modes;
    } else {
      safeModes = kAllPaymentModes;
    }
    final rawDefaultMode = (json['default_payment_mode'] as String? ?? 'cash')
        .toLowerCase();
    final safeDefaultMode = safeModes.contains(rawDefaultMode)
        ? rawDefaultMode
        : safeModes.first;

    final rawGst = json['gst_type'] as String?;
    final gstType = rawGst != null
        ? GstType.fromWire(rawGst)
        : (fallbackHasGst ? GstType.regular : GstType.none);

    return CompanySettings(
      companyId: json['company_id'] as String,
      billNumberMode: NumberingMode.fromWire(
        json['bill_number_mode'] as String?,
      ),
      billPrefix: resolvedPrefix,
      billDigits: _clampInt(json['bill_digits'], min: 4, max: 6, fallback: 6),
      billSeparator: json['bill_separator'] == '-' ? '-' : '/',
      billIncludeFy: json['bill_include_fy'] as bool? ?? true,
      takeawaySeparateSeries:
          json['takeaway_separate_series'] as bool? ?? false,
      takeawayPrefix: _nonEmptyOr(
        sanitizePrefix(json['takeaway_prefix'] as String? ?? ''),
        'TA',
      ),
      kotNumberMode: NumberingMode.fromWire(json['kot_number_mode'] as String?),
      kotPrefix: sanitizePrefix(json['kot_prefix'] as String? ?? 'K'),
      kotDigits: _clampInt(json['kot_digits'], min: 3, max: 5, fallback: 4),
      kotSeparator: _normalizeKotSep(json['kot_separator'] as String?),
      kotReset: KotResetMode.fromWire(json['kot_reset'] as String?),
      waiterMode: WaiterMode.fromWire(json['waiter_mode'] as String?),
      askPax: json['ask_pax'] as bool? ?? true,
      discountPresets: _parseIntList(
        json['discount_presets'],
        fallback: kDefaultDiscountPresets,
      ),
      allowCustomDiscount: json['allow_custom_discount'] as bool? ?? true,
      maxDiscountPercent:
          (json['max_discount_percent'] as num?)?.toDouble() ?? 15,
      cancelReasons: _parseStringList(
        json['cancel_reasons'],
        fallback: kDefaultCancelReasons,
      ),
      paidTableVisibleMinutes: _clampInt(
        json['paid_table_visible_minutes'],
        min: 0,
        max: 60,
        fallback: 3,
      ),
      itemTimingsEnabled: json['item_timings_enabled'] as bool? ?? true,
      gstType: gstType,
      pricesIncludeGst: json['prices_include_gst'] as bool? ?? false,
      roundOff: RoundOffMode.fromWire(json['round_off'] as String?),
      serviceChargePercent:
          (json['service_charge_percent'] as num?)?.toDouble() ?? 0,
      packingCharge: (json['packing_charge'] as num?)?.toDouble() ?? 0,
      fssaiNo: _nullableTrim(json['fssai_no'] as String?),
      paymentModes: safeModes,
      defaultPaymentMode: safeDefaultMode,
      upiId: _nullableTrim(json['upi_id'] as String?),
      kotLateMinutes: _clampInt(
        json['kot_late_minutes'],
        min: 1,
        max: 120,
        fallback: 15,
      ),
      businessDayCutoff: normalizeCutoffTime(
        json['business_day_cutoff'] as String?,
      ),
      timezone: _nonEmptyOr(
        (json['timezone'] as String?)?.trim() ?? '',
        'Asia/Kolkata',
      ),
      reportPaper: json['report_paper'] == 'A5' ? 'A5' : 'A4',
      autoLockMinutes: _clampInt(
        json['auto_lock_minutes'],
        min: 0,
        max: 120,
        fallback: 10,
      ),
      managerApproval: ManagerApprovalRules.fromJson(json['manager_approval']),
      offlineLoginDays: _clampInt(
        json['offline_login_days'],
        min: 1,
        max: 30,
        fallback: 7,
      ),
    );
  }

  Map<String, dynamic> toJson() => {
    'company_id': companyId,
    'bill_number_mode': billNumberMode.wire,
    'bill_prefix': sanitizePrefix(billPrefix),
    'bill_digits': billDigits,
    'bill_separator': billSeparator,
    'bill_include_fy': billIncludeFy,
    'takeaway_separate_series': takeawaySeparateSeries,
    'takeaway_prefix': sanitizePrefix(takeawayPrefix),
    'kot_number_mode': kotNumberMode.wire,
    'kot_prefix': sanitizePrefix(kotPrefix),
    'kot_digits': kotDigits,
    'kot_separator': kotSeparator,
    'kot_reset': kotReset.wire,
    'waiter_mode': waiterMode.wire,
    'ask_pax': askPax,
    'discount_presets': discountPresets,
    'allow_custom_discount': allowCustomDiscount,
    'max_discount_percent': maxDiscountPercent,
    'cancel_reasons': cancelReasons,
    'paid_table_visible_minutes': paidTableVisibleMinutes,
    'item_timings_enabled': itemTimingsEnabled,
    'gst_type': gstType.wire,
    'prices_include_gst': pricesIncludeGst,
    'round_off': roundOff.wire,
    'service_charge_percent': serviceChargePercent,
    'packing_charge': packingCharge,
    'fssai_no': _nullableTrim(fssaiNo),
    'payment_modes': paymentModes,
    'default_payment_mode': defaultPaymentMode,
    'upi_id': _nullableTrim(upiId),
    'kot_late_minutes': kotLateMinutes,
    'business_day_cutoff': normalizeCutoffTime(businessDayCutoff),
    'timezone': timezone,
    'report_paper': reportPaper,
    'auto_lock_minutes': autoLockMinutes,
    'manager_approval': managerApproval.toJson(),
    'offline_login_days': offlineLoginDays,
  };

  CompanySettings copyWith({
    NumberingMode? billNumberMode,
    String? billPrefix,
    int? billDigits,
    String? billSeparator,
    bool? billIncludeFy,
    bool? takeawaySeparateSeries,
    String? takeawayPrefix,
    NumberingMode? kotNumberMode,
    String? kotPrefix,
    int? kotDigits,
    String? kotSeparator,
    KotResetMode? kotReset,
    WaiterMode? waiterMode,
    bool? askPax,
    List<int>? discountPresets,
    bool? allowCustomDiscount,
    double? maxDiscountPercent,
    List<String>? cancelReasons,
    int? paidTableVisibleMinutes,
    bool? itemTimingsEnabled,
    GstType? gstType,
    bool? pricesIncludeGst,
    RoundOffMode? roundOff,
    double? serviceChargePercent,
    double? packingCharge,
    String? fssaiNo,
    bool clearFssaiNo = false,
    List<String>? paymentModes,
    String? defaultPaymentMode,
    String? upiId,
    bool clearUpiId = false,
    int? kotLateMinutes,
    String? businessDayCutoff,
    String? timezone,
    String? reportPaper,
    int? autoLockMinutes,
    ManagerApprovalRules? managerApproval,
    int? offlineLoginDays,
  }) => CompanySettings(
    companyId: companyId,
    billNumberMode: billNumberMode ?? this.billNumberMode,
    billPrefix: billPrefix ?? this.billPrefix,
    billDigits: billDigits ?? this.billDigits,
    billSeparator: billSeparator ?? this.billSeparator,
    billIncludeFy: billIncludeFy ?? this.billIncludeFy,
    takeawaySeparateSeries:
        takeawaySeparateSeries ?? this.takeawaySeparateSeries,
    takeawayPrefix: takeawayPrefix ?? this.takeawayPrefix,
    kotNumberMode: kotNumberMode ?? this.kotNumberMode,
    kotPrefix: kotPrefix ?? this.kotPrefix,
    kotDigits: kotDigits ?? this.kotDigits,
    kotSeparator: kotSeparator ?? this.kotSeparator,
    kotReset: kotReset ?? this.kotReset,
    waiterMode: waiterMode ?? this.waiterMode,
    askPax: askPax ?? this.askPax,
    discountPresets: discountPresets ?? this.discountPresets,
    allowCustomDiscount: allowCustomDiscount ?? this.allowCustomDiscount,
    maxDiscountPercent: maxDiscountPercent ?? this.maxDiscountPercent,
    cancelReasons: cancelReasons ?? this.cancelReasons,
    paidTableVisibleMinutes:
        paidTableVisibleMinutes ?? this.paidTableVisibleMinutes,
    itemTimingsEnabled: itemTimingsEnabled ?? this.itemTimingsEnabled,
    gstType: gstType ?? this.gstType,
    pricesIncludeGst: pricesIncludeGst ?? this.pricesIncludeGst,
    roundOff: roundOff ?? this.roundOff,
    serviceChargePercent: serviceChargePercent ?? this.serviceChargePercent,
    packingCharge: packingCharge ?? this.packingCharge,
    fssaiNo: clearFssaiNo ? null : (fssaiNo ?? this.fssaiNo),
    paymentModes: paymentModes ?? this.paymentModes,
    defaultPaymentMode: defaultPaymentMode ?? this.defaultPaymentMode,
    upiId: clearUpiId ? null : (upiId ?? this.upiId),
    kotLateMinutes: kotLateMinutes ?? this.kotLateMinutes,
    businessDayCutoff: businessDayCutoff ?? this.businessDayCutoff,
    timezone: timezone ?? this.timezone,
    reportPaper: reportPaper ?? this.reportPaper,
    autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
    managerApproval: managerApproval ?? this.managerApproval,
    offlineLoginDays: offlineLoginDays ?? this.offlineLoginDays,
  );
}

// ─── Numbering & business-day helpers ────────────────────────────────────────

/// Uppercase A-Z and 0-9 only, capped at [maxLength].
String sanitizePrefix(String input, {int maxLength = 8}) {
  final clean = input.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
  return clean.length > maxLength ? clean.substring(0, maxLength) : clean;
}

/// Normalizes a time string (`"04:00:00"` or `"4:0"`) into `"HH:mm"`.
String normalizeCutoffTime(String? raw) {
  if (raw == null || raw.trim().isEmpty) return '04:00';
  final parts = raw.trim().split(':');
  if (parts.length < 2) return '04:00';
  final h = int.tryParse(parts[0]);
  final m = int.tryParse(parts[1]);
  if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
    return '04:00';
  }
  return '${h.toString().padLeft(2, '0')}:${m.toString().padLeft(2, '0')}';
}

/// Computes the business calendar date (`yyyy-MM-dd` at midnight) for [instant],
/// rolling hours strictly before [cutoffTime] back to the previous day.
DateTime businessDateFor(DateTime instant, {String cutoffTime = '04:00'}) {
  final local = instant.isUtc ? instant.toLocal() : instant;
  final norm = normalizeCutoffTime(cutoffTime).split(':');
  final cutoffMinutes = int.parse(norm[0]) * 60 + int.parse(norm[1]);
  final currentMinutes = local.hour * 60 + local.minute;
  final base = DateTime(local.year, local.month, local.day);
  return currentMinutes < cutoffMinutes
      ? DateTime(base.year, base.month, base.day - 1)
      : base;
}

/// Formats a date as `yyyy-MM-dd`.
String formatBusinessDate(DateTime businessDate) {
  final y = businessDate.year.toString().padLeft(4, '0');
  final m = businessDate.month.toString().padLeft(2, '0');
  final d = businessDate.day.toString().padLeft(2, '0');
  return '$y-$m-$d';
}

/// Indian financial year (1 April – 31 March) for a [businessDate], e.g. `2026-27`.
String financialYearFor(DateTime businessDate) {
  final startYear = businessDate.month >= 4
      ? businessDate.year
      : businessDate.year - 1;
  final endShort = ((startYear + 1) % 100).toString().padLeft(2, '0');
  return '$startYear-$endShort';
}

/// Key identifying which bill counter series an order belongs to.
String billSeriesKey(CompanySettings settings, {String billType = 'dine_in'}) {
  final t = billType.toLowerCase();
  if (settings.takeawaySeparateSeries && (t == 'takeaway' || t == 'delivery')) {
    return 'bill_takeaway';
  }
  return 'bill';
}

/// Counter period key for bill numbering (`2026-27` or `all`).
String billPeriodKey(CompanySettings settings, DateTime businessDate) =>
    settings.billIncludeFy ? financialYearFor(businessDate) : 'all';

/// Counter period key for KOT numbering (`yyyy-MM-dd`, `2026-27`, or `all`).
String kotPeriodKey(CompanySettings settings, DateTime businessDate) =>
    switch (settings.kotReset) {
      KotResetMode.daily => formatBusinessDate(businessDate),
      KotResetMode.fy => financialYearFor(businessDate),
      KotResetMode.never => 'all',
    };

/// Formats a bill number following the locked rules:
/// - Common: `CAFE/2026-27/000124`
/// - Device-wise: `CAFE/P1/2026-27/000124`
String formatBillNumber(
  CompanySettings settings, {
  required int sequence,
  required DateTime businessDate,
  String? deviceCode,
  String billType = 'dine_in',
  bool forceDeviceCode = false,
}) {
  final useTakeaway =
      settings.takeawaySeparateSeries &&
      (billType.toLowerCase() == 'takeaway' ||
          billType.toLowerCase() == 'delivery');
  final rawPrefix = useTakeaway ? settings.takeawayPrefix : settings.billPrefix;
  final prefix = sanitizePrefix(rawPrefix);
  final cleanDev =
      (forceDeviceCode || settings.billNumberMode == NumberingMode.device)
      ? sanitizePrefix(deviceCode ?? '', maxLength: 6)
      : '';
  final fy = settings.billIncludeFy ? financialYearFor(businessDate) : '';
  final numPart = sequence.toString().padLeft(settings.billDigits, '0');

  return [
    if (prefix.isNotEmpty) prefix,
    if (cleanDev.isNotEmpty) cleanDev,
    if (fy.isNotEmpty) fy,
    numPart,
  ].join(settings.billSeparator);
}

/// Formats a KOT number following the locked rules:
/// - Common: `K0042` (or `0042` if prefix empty)
/// - Device-wise: `P1-K0042`
String formatKotNumber(
  CompanySettings settings, {
  required int sequence,
  String? deviceCode,
  bool forceDeviceCode = false,
}) {
  final prefix = sanitizePrefix(settings.kotPrefix, maxLength: 6);
  final numPart = sequence.toString().padLeft(settings.kotDigits, '0');
  final code = '$prefix$numPart';
  final cleanDev =
      (forceDeviceCode || settings.kotNumberMode == NumberingMode.device)
      ? sanitizePrefix(deviceCode ?? '', maxLength: 6)
      : '';
  return [if (cleanDev.isNotEmpty) cleanDev, code].join(settings.kotSeparator);
}

// ─── Small parsing helpers ───────────────────────────────────────────────────

String? _nullableTrim(String? v) {
  if (v == null) return null;
  final t = v.trim();
  return t.isEmpty ? null : t;
}

String _nonEmptyOr(String value, String fallback) =>
    value.isEmpty ? fallback : value;

String _normalizeKotSep(String? raw) => (raw == '/' || raw == '') ? raw! : '-';

int _clampInt(
  Object? raw, {
  required int min,
  required int max,
  required int fallback,
}) {
  final v = (raw as num?)?.toInt();
  if (v == null || v < min || v > max) return fallback;
  return v;
}

List<int> _parseIntList(Object? raw, {required List<int> fallback}) {
  if (raw is! List) return fallback;
  final parsed =
      raw
          .map((e) => (e as num?)?.toInt())
          .whereType<int>()
          .where((n) => n > 0 && n <= 100)
          .toSet()
          .toList()
        ..sort();
  return parsed.isEmpty ? fallback : parsed;
}

List<String> _parseStringList(Object? raw, {required List<String> fallback}) {
  if (raw is! List) return fallback;
  final parsed = raw
      .map((e) => e?.toString().trim() ?? '')
      .where((s) => s.isNotEmpty)
      .toList();
  return parsed.isEmpty ? fallback : parsed;
}
