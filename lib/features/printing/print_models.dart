/// Printer and layout settings (tables `printer` and `company_print_config`).
library;

import 'print_layout_design.dart';

enum PrinterConnection {
  /// Network printer reached by IP (raw ESC/POS on port 9100).
  lan('lan'),

  /// A printer installed on this computer (USB with a driver), printed
  /// silently without a dialog.
  usb('usb'),

  /// Paired Bluetooth printer (raw ESC/POS).
  bluetooth('bluetooth'),

  /// The normal print dialog (A4 / A5, reports).
  system('system');

  const PrinterConnection(this.wire);
  final String wire;

  static PrinterConnection fromWire(String? v) => switch (v) {
    'usb' => PrinterConnection.usb,
    'bluetooth' => PrinterConnection.bluetooth,
    'system' => PrinterConnection.system,
    _ => PrinterConnection.lan,
  };

  /// Sent as raw ESC/POS bytes (the rest are sent as a PDF).
  bool get isRaw =>
      this == PrinterConnection.lan || this == PrinterConnection.bluetooth;
}

class PrinterConfig {
  const PrinterConfig({
    required this.id,
    required this.companyId,
    required this.name,
    this.connection = PrinterConnection.lan,
    this.address = '',
    this.port = 9100,
    this.paper = '80',
    this.cutPaper = true,
    this.openDrawer = false,
    this.beep = false,
    this.isActive = true,
    this.sortOrder = 0,
    this.printLocalLanguage = false,
  });

  final String id;
  final String companyId;
  final String name;
  final PrinterConnection connection;

  /// LAN: IP address. Bluetooth: MAC address. USB: the installed printer's
  /// name. System dialog: unused.
  final String address;
  final int port;

  /// `80` / `58` (mm rolls) or `A4` / `A5` (system dialog).
  final String paper;
  final bool cutPaper;
  final bool openDrawer;
  final bool beep;
  final bool isActive;
  final int sortOrder;

  /// When true, lines with Tamil / non-Latin script are rasterized into ESC/POS
  /// `GS v 0` bitmaps instead of ASCII fallback `?`.
  final bool printLocalLanguage;

  int get paperMm => paper == '58' ? 58 : 80;
  bool get isRoll => paper == '58' || paper == '80';

  factory PrinterConfig.fromJson(Map<String, dynamic> json) => PrinterConfig(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String? ?? 'Printer',
    connection: PrinterConnection.fromWire(json['connection'] as String?),
    address: json['address'] as String? ?? '',
    port: (json['port'] as num?)?.toInt() ?? 9100,
    paper: json['paper'] as String? ?? '80',
    cutPaper: json['cut_paper'] as bool? ?? true,
    openDrawer: json['open_drawer'] as bool? ?? false,
    beep: json['beep'] as bool? ?? false,
    isActive: json['is_active'] as bool? ?? true,
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    printLocalLanguage: json['print_local_language'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'connection': connection.wire,
    'address': address.trim(),
    'port': port,
    'paper': paper,
    'cut_paper': cutPaper,
    'open_drawer': openDrawer,
    'beep': beep,
    'is_active': isActive,
    'sort_order': sortOrder,
  };

  PrinterConfig copyWith({
    String? name,
    PrinterConnection? connection,
    String? address,
    int? port,
    String? paper,
    bool? cutPaper,
    bool? openDrawer,
    bool? beep,
    bool? isActive,
    int? sortOrder,
    bool? printLocalLanguage,
  }) => PrinterConfig(
    id: id,
    companyId: companyId,
    name: name ?? this.name,
    connection: connection ?? this.connection,
    address: address ?? this.address,
    port: port ?? this.port,
    paper: paper ?? this.paper,
    cutPaper: cutPaper ?? this.cutPaper,
    openDrawer: openDrawer ?? this.openDrawer,
    beep: beep ?? this.beep,
    isActive: isActive ?? this.isActive,
    sortOrder: sortOrder ?? this.sortOrder,
    printLocalLanguage: printLocalLanguage ?? this.printLocalLanguage,
  );
}

/// Bill and KOT layout switches plus when to print (`company_print_config`).
/// Defaults match the approved Settings preview.
class PrintFlags {
  const PrintFlags({
    this.showLogo = false,
    this.showGstin = true,
    this.showFssai = true,
    this.showHsn = false,
    this.showTable = true,
    this.showWaiter = true,
    this.showPax = true,
    this.showTaxBreakup = true,
    this.showUpiQr = true,
    this.footerText = 'Thank you! Visit again',
    this.kotBigTable = true,
    this.kotShowWaiter = true,
    this.kotNotesBold = true,
    this.kotUseKitchenName = true,
    this.autoPrintKot = true,
    this.printCancelSlip = true,
    this.markDuplicate = true,
    this.copiesBill = 1,
    this.copiesKot = 1,
    this.design = const PrintLayoutDesign(),
  });

  final bool showLogo;
  final bool showGstin;
  final bool showFssai;
  final bool showHsn;
  final bool showTable;
  final bool showWaiter;
  final bool showPax;
  final bool showTaxBreakup;
  final bool showUpiQr;
  final String footerText;
  final bool kotBigTable;
  final bool kotShowWaiter;
  final bool kotNotesBold;
  final bool kotUseKitchenName;
  final bool autoPrintKot;
  final bool printCancelSlip;
  final bool markDuplicate;
  final int copiesBill;
  final int copiesKot;
  final PrintLayoutDesign design;

  factory PrintFlags.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrintFlags();
    bool b(String k, bool d) => json[k] as bool? ?? d;
    int n(String k, int d) =>
        ((json[k] as num?)?.toInt() ?? d).clamp(1, 5).toInt();
    const d = PrintFlags();
    return PrintFlags(
      // The first four reuse the column names that already exist in the
      // live `company_print_config` table.
      showLogo: b('show_logo', d.showLogo),
      showGstin: b('print_gstin', d.showGstin),
      showHsn: b('print_hsn', d.showHsn),
      showUpiQr: b('print_qr_code', d.showUpiQr),
      footerText: json['footer_text'] as String? ?? d.footerText,
      showFssai: b('show_fssai', d.showFssai),
      showTable: b('show_table', d.showTable),
      showWaiter: b('show_waiter', d.showWaiter),
      showPax: b('show_pax', d.showPax),
      showTaxBreakup: b('show_tax_breakup', d.showTaxBreakup),
      kotBigTable: b('kot_big_table', d.kotBigTable),
      kotShowWaiter: b('kot_show_waiter', d.kotShowWaiter),
      kotNotesBold: b('kot_notes_bold', d.kotNotesBold),
      kotUseKitchenName: b('kot_use_kitchen_name', d.kotUseKitchenName),
      autoPrintKot: b('auto_print_kot', d.autoPrintKot),
      printCancelSlip: b('print_cancel_slip', d.printCancelSlip),
      markDuplicate: b('mark_duplicate_reprint', d.markDuplicate),
      copiesBill: n('copies_bill', d.copiesBill),
      copiesKot: n('copies_kot', d.copiesKot),
    );
  }

  Map<String, dynamic> toJson() => {
    'print_gstin': showGstin,
    'print_hsn': showHsn,
    'print_qr_code': showUpiQr,
    'footer_text': footerText,
    'show_fssai': showFssai,
    'show_table': showTable,
    'show_waiter': showWaiter,
    'show_pax': showPax,
    'show_tax_breakup': showTaxBreakup,
    'kot_big_table': kotBigTable,
    'kot_show_waiter': kotShowWaiter,
    'kot_notes_bold': kotNotesBold,
    'kot_use_kitchen_name': kotUseKitchenName,
    'auto_print_kot': autoPrintKot,
    'print_cancel_slip': printCancelSlip,
    'mark_duplicate_reprint': markDuplicate,
    'copies_bill': copiesBill,
    'copies_kot': copiesKot,
  };

  PrintFlags copyWith({
    bool? showLogo,
    bool? showGstin,
    bool? showFssai,
    bool? showHsn,
    bool? showTable,
    bool? showWaiter,
    bool? showPax,
    bool? showTaxBreakup,
    bool? showUpiQr,
    String? footerText,
    bool? kotBigTable,
    bool? kotShowWaiter,
    bool? kotNotesBold,
    bool? kotUseKitchenName,
    bool? autoPrintKot,
    bool? printCancelSlip,
    bool? markDuplicate,
    int? copiesBill,
    int? copiesKot,
    PrintLayoutDesign? design,
  }) => PrintFlags(
    showLogo: showLogo ?? this.showLogo,
    showGstin: showGstin ?? this.showGstin,
    showFssai: showFssai ?? this.showFssai,
    showHsn: showHsn ?? this.showHsn,
    showTable: showTable ?? this.showTable,
    showWaiter: showWaiter ?? this.showWaiter,
    showPax: showPax ?? this.showPax,
    showTaxBreakup: showTaxBreakup ?? this.showTaxBreakup,
    showUpiQr: showUpiQr ?? this.showUpiQr,
    footerText: footerText ?? this.footerText,
    kotBigTable: kotBigTable ?? this.kotBigTable,
    kotShowWaiter: kotShowWaiter ?? this.kotShowWaiter,
    kotNotesBold: kotNotesBold ?? this.kotNotesBold,
    kotUseKitchenName: kotUseKitchenName ?? this.kotUseKitchenName,
    autoPrintKot: autoPrintKot ?? this.autoPrintKot,
    printCancelSlip: printCancelSlip ?? this.printCancelSlip,
    markDuplicate: markDuplicate ?? this.markDuplicate,
    copiesBill: copiesBill ?? this.copiesBill,
    copiesKot: copiesKot ?? this.copiesKot,
    design: design ?? this.design,
  );
}
