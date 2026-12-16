/// Self-aligned Bill and Kitchen KOT layout design configuration.
library;

import 'receipt_doc.dart';

enum LayoutBannerStyle { plain, ruled, invert }

enum LayoutRuleStyle { dash, doubleRule, invert, none }

enum LayoutDividerStyle { none, dot, dash }

enum MetaRowLayout { split, stacked, center }

enum LinePlacement { left, center, right, split }

enum BillItemRowMode { tabular, twoLine }

enum KotColPreset { qtyItem, itemQty, snoItemQty }

enum KotQtyFormat { num, xRight, xLeft }

enum KotTableBoxStyle { plain, box, invert }

enum BillSectionId { brand, compliance, title, meta, items, totals, footer }

enum KotSectionId { banner, table, meta, items, footer }

enum BillLayoutPreset { tabularGst, classicTwoLine, boldHeaderBar }

enum KotLayoutPreset { kitchenTable, passStyle, compactLeft }

ReceiptAlign _alignFromWire(String? v, ReceiptAlign fallback) => switch (v) {
  'left' => ReceiptAlign.left,
  'center' => ReceiptAlign.center,
  'right' => ReceiptAlign.right,
  _ => fallback,
};

String _alignToWire(ReceiptAlign a) => switch (a) {
  ReceiptAlign.left => 'left',
  ReceiptAlign.center => 'center',
  ReceiptAlign.right => 'right',
};

T _enumByName<T extends Enum>(List<T> values, String? name, T fallback) {
  if (name == null) return fallback;
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}

/// Configuration for a single column in the Bill or KOT item table.
class PrintColumnConfig {
  const PrintColumnConfig({
    this.enabled = true,
    this.label = '',
    this.align = ReceiptAlign.left,
  });

  final bool enabled;
  final String label;
  final ReceiptAlign align;

  factory PrintColumnConfig.fromJson(
    Map<String, dynamic>? json,
    PrintColumnConfig defaults,
  ) {
    if (json == null) return defaults;
    return PrintColumnConfig(
      enabled: json['on'] as bool? ?? defaults.enabled,
      label: (json['label'] as String?) ?? defaults.label,
      align: _alignFromWire(json['align'] as String?, defaults.align),
    );
  }

  Map<String, dynamic> toJson() => {
    'on': enabled,
    'label': label,
    'align': _alignToWire(align),
  };

  PrintColumnConfig copyWith({
    bool? enabled,
    String? label,
    ReceiptAlign? align,
  }) => PrintColumnConfig(
    enabled: enabled ?? this.enabled,
    label: label ?? this.label,
    align: align ?? this.align,
  );
}

/// Alignment, ordering, and item-table design for customer bills.
class BillLayoutDesign {
  const BillLayoutDesign({
    this.sectionOrder = defaultOrder,
    this.hiddenSections = const {},
    this.logoAlign = ReceiptAlign.center,
    this.nameAlign = ReceiptAlign.center,
    this.nameSize = 2,
    this.addressAlign = ReceiptAlign.center,
    this.showPhone = true,
    this.complianceAlign = ReceiptAlign.center,
    this.titleAlign = ReceiptAlign.center,
    this.titleStyle = LayoutBannerStyle.ruled,
    this.metaLayout = MetaRowLayout.split,
    this.itemRowMode = BillItemRowMode.tabular,
    this.showItemHeader = true,
    this.itemHeaderRule = LayoutRuleStyle.dash,
    this.itemDivider = LayoutDividerStyle.none,
    this.colSno = const PrintColumnConfig(
      enabled: false,
      label: '#',
      align: ReceiptAlign.left,
    ),
    this.colName = const PrintColumnConfig(
      enabled: true,
      label: 'ITEM',
      align: ReceiptAlign.left,
    ),
    this.colQty = const PrintColumnConfig(
      enabled: true,
      label: 'QTY',
      align: ReceiptAlign.center,
    ),
    this.colRate = const PrintColumnConfig(
      enabled: true,
      label: 'RATE',
      align: ReceiptAlign.right,
    ),
    this.colAmt = const PrintColumnConfig(
      enabled: true,
      label: 'AMT',
      align: ReceiptAlign.right,
    ),
    this.totalSize = 2,
    this.totalInvert = false,
    this.showPayment = true,
    this.qrAlign = ReceiptAlign.center,
    this.footerAlign = ReceiptAlign.center,
    this.feedLines = 1,
  });

  static const List<BillSectionId> defaultOrder = [
    BillSectionId.brand,
    BillSectionId.compliance,
    BillSectionId.title,
    BillSectionId.meta,
    BillSectionId.items,
    BillSectionId.totals,
    BillSectionId.footer,
  ];

  final List<BillSectionId> sectionOrder;
  final Set<BillSectionId> hiddenSections;
  final ReceiptAlign logoAlign;
  final ReceiptAlign nameAlign;
  final int nameSize;
  final ReceiptAlign addressAlign;
  final bool showPhone;
  final ReceiptAlign complianceAlign;
  final ReceiptAlign titleAlign;
  final LayoutBannerStyle titleStyle;
  final MetaRowLayout metaLayout;
  final BillItemRowMode itemRowMode;
  final bool showItemHeader;
  final LayoutRuleStyle itemHeaderRule;
  final LayoutDividerStyle itemDivider;
  final PrintColumnConfig colSno;
  final PrintColumnConfig colName;
  final PrintColumnConfig colQty;
  final PrintColumnConfig colRate;
  final PrintColumnConfig colAmt;
  final int totalSize;
  final bool totalInvert;
  final bool showPayment;
  final ReceiptAlign qrAlign;
  final ReceiptAlign footerAlign;
  final int feedLines;

  bool isVisible(BillSectionId id) => !hiddenSections.contains(id);

  BillLayoutDesign applyPreset(BillLayoutPreset preset) => switch (preset) {
    BillLayoutPreset.tabularGst => copyWith(
      logoAlign: ReceiptAlign.center,
      nameAlign: ReceiptAlign.center,
      addressAlign: ReceiptAlign.center,
      titleAlign: ReceiptAlign.center,
      titleStyle: LayoutBannerStyle.ruled,
      metaLayout: MetaRowLayout.split,
      itemRowMode: BillItemRowMode.tabular,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.dash,
      itemDivider: LayoutDividerStyle.none,
      colSno: const PrintColumnConfig(enabled: false, label: '#', align: ReceiptAlign.left),
      colName: const PrintColumnConfig(enabled: true, label: 'ITEM', align: ReceiptAlign.left),
      colQty: const PrintColumnConfig(enabled: true, label: 'QTY', align: ReceiptAlign.center),
      colRate: const PrintColumnConfig(enabled: true, label: 'RATE', align: ReceiptAlign.right),
      colAmt: const PrintColumnConfig(enabled: true, label: 'AMT', align: ReceiptAlign.right),
      totalInvert: false,
    ),
    BillLayoutPreset.classicTwoLine => copyWith(
      itemRowMode: BillItemRowMode.twoLine,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.dash,
      itemDivider: LayoutDividerStyle.none,
      colName: colName.copyWith(label: 'Item', align: ReceiptAlign.left),
      colAmt: colAmt.copyWith(label: 'Amount', align: ReceiptAlign.right),
      totalInvert: false,
    ),
    BillLayoutPreset.boldHeaderBar => copyWith(
      logoAlign: ReceiptAlign.left,
      nameAlign: ReceiptAlign.left,
      addressAlign: ReceiptAlign.left,
      titleStyle: LayoutBannerStyle.invert,
      itemRowMode: BillItemRowMode.tabular,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.invert,
      colSno: colSno.copyWith(enabled: true),
      totalInvert: true,
    ),
  };

  factory BillLayoutDesign.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const BillLayoutDesign();
    const d = BillLayoutDesign();
    final rawOrder = (json['order'] as List?)?.cast<String>();
    final parsedOrder = <BillSectionId>[];
    if (rawOrder != null) {
      for (final name in rawOrder) {
        final found = BillSectionId.values.where((e) => e.name == name).firstOrNull;
        if (found != null && !parsedOrder.contains(found)) parsedOrder.add(found);
      }
    }
    for (final id in defaultOrder) {
      if (!parsedOrder.contains(id)) parsedOrder.add(id);
    }
    final hidden = <BillSectionId>{};
    for (final name in ((json['hidden'] as List?) ?? const [])) {
      final found = BillSectionId.values.where((e) => e.name == name).firstOrNull;
      if (found != null) hidden.add(found);
    }
    return BillLayoutDesign(
      sectionOrder: parsedOrder,
      hiddenSections: hidden,
      logoAlign: _alignFromWire(json['logoAlign'] as String?, d.logoAlign),
      nameAlign: _alignFromWire(json['nameAlign'] as String?, d.nameAlign),
      nameSize: ((json['nameSize'] as num?)?.toInt() ?? d.nameSize).clamp(1, 2),
      addressAlign: _alignFromWire(json['addressAlign'] as String?, d.addressAlign),
      showPhone: json['showPhone'] as bool? ?? d.showPhone,
      complianceAlign: _alignFromWire(json['complianceAlign'] as String?, d.complianceAlign),
      titleAlign: _alignFromWire(json['titleAlign'] as String?, d.titleAlign),
      titleStyle: _enumByName(LayoutBannerStyle.values, json['titleStyle'] as String?, d.titleStyle),
      metaLayout: _enumByName(MetaRowLayout.values, json['metaLayout'] as String?, d.metaLayout),
      itemRowMode: _enumByName(BillItemRowMode.values, json['itemRowMode'] as String?, d.itemRowMode),
      showItemHeader: json['showItemHeader'] as bool? ?? d.showItemHeader,
      itemHeaderRule: _enumByName(LayoutRuleStyle.values, json['itemHeaderRule'] as String?, d.itemHeaderRule),
      itemDivider: _enumByName(LayoutDividerStyle.values, json['itemDivider'] as String?, d.itemDivider),
      colSno: PrintColumnConfig.fromJson(json['colSno'] as Map<String, dynamic>?, d.colSno),
      colName: PrintColumnConfig.fromJson(json['colName'] as Map<String, dynamic>?, d.colName),
      colQty: PrintColumnConfig.fromJson(json['colQty'] as Map<String, dynamic>?, d.colQty),
      colRate: PrintColumnConfig.fromJson(json['colRate'] as Map<String, dynamic>?, d.colRate),
      colAmt: PrintColumnConfig.fromJson(json['colAmt'] as Map<String, dynamic>?, d.colAmt),
      totalSize: ((json['totalSize'] as num?)?.toInt() ?? d.totalSize).clamp(1, 2),
      totalInvert: json['totalInvert'] as bool? ?? d.totalInvert,
      showPayment: json['showPayment'] as bool? ?? d.showPayment,
      qrAlign: _alignFromWire(json['qrAlign'] as String?, d.qrAlign),
      footerAlign: _alignFromWire(json['footerAlign'] as String?, d.footerAlign),
      feedLines: ((json['feedLines'] as num?)?.toInt() ?? d.feedLines).clamp(0, 2),
    );
  }

  Map<String, dynamic> toJson() => {
    'order': [for (final s in sectionOrder) s.name],
    'hidden': [for (final s in hiddenSections) s.name],
    'logoAlign': _alignToWire(logoAlign),
    'nameAlign': _alignToWire(nameAlign),
    'nameSize': nameSize,
    'addressAlign': _alignToWire(addressAlign),
    'showPhone': showPhone,
    'complianceAlign': _alignToWire(complianceAlign),
    'titleAlign': _alignToWire(titleAlign),
    'titleStyle': titleStyle.name,
    'metaLayout': metaLayout.name,
    'itemRowMode': itemRowMode.name,
    'showItemHeader': showItemHeader,
    'itemHeaderRule': itemHeaderRule.name,
    'itemDivider': itemDivider.name,
    'colSno': colSno.toJson(),
    'colName': colName.toJson(),
    'colQty': colQty.toJson(),
    'colRate': colRate.toJson(),
    'colAmt': colAmt.toJson(),
    'totalSize': totalSize,
    'totalInvert': totalInvert,
    'showPayment': showPayment,
    'qrAlign': _alignToWire(qrAlign),
    'footerAlign': _alignToWire(footerAlign),
    'feedLines': feedLines,
  };

  BillLayoutDesign copyWith({
    List<BillSectionId>? sectionOrder,
    Set<BillSectionId>? hiddenSections,
    ReceiptAlign? logoAlign,
    ReceiptAlign? nameAlign,
    int? nameSize,
    ReceiptAlign? addressAlign,
    bool? showPhone,
    ReceiptAlign? complianceAlign,
    ReceiptAlign? titleAlign,
    LayoutBannerStyle? titleStyle,
    MetaRowLayout? metaLayout,
    BillItemRowMode? itemRowMode,
    bool? showItemHeader,
    LayoutRuleStyle? itemHeaderRule,
    LayoutDividerStyle? itemDivider,
    PrintColumnConfig? colSno,
    PrintColumnConfig? colName,
    PrintColumnConfig? colQty,
    PrintColumnConfig? colRate,
    PrintColumnConfig? colAmt,
    int? totalSize,
    bool? totalInvert,
    bool? showPayment,
    ReceiptAlign? qrAlign,
    ReceiptAlign? footerAlign,
    int? feedLines,
  }) => BillLayoutDesign(
    sectionOrder: sectionOrder ?? this.sectionOrder,
    hiddenSections: hiddenSections ?? this.hiddenSections,
    logoAlign: logoAlign ?? this.logoAlign,
    nameAlign: nameAlign ?? this.nameAlign,
    nameSize: nameSize ?? this.nameSize,
    addressAlign: addressAlign ?? this.addressAlign,
    showPhone: showPhone ?? this.showPhone,
    complianceAlign: complianceAlign ?? this.complianceAlign,
    titleAlign: titleAlign ?? this.titleAlign,
    titleStyle: titleStyle ?? this.titleStyle,
    metaLayout: metaLayout ?? this.metaLayout,
    itemRowMode: itemRowMode ?? this.itemRowMode,
    showItemHeader: showItemHeader ?? this.showItemHeader,
    itemHeaderRule: itemHeaderRule ?? this.itemHeaderRule,
    itemDivider: itemDivider ?? this.itemDivider,
    colSno: colSno ?? this.colSno,
    colName: colName ?? this.colName,
    colQty: colQty ?? this.colQty,
    colRate: colRate ?? this.colRate,
    colAmt: colAmt ?? this.colAmt,
    totalSize: totalSize ?? this.totalSize,
    totalInvert: totalInvert ?? this.totalInvert,
    showPayment: showPayment ?? this.showPayment,
    qrAlign: qrAlign ?? this.qrAlign,
    footerAlign: footerAlign ?? this.footerAlign,
    feedLines: feedLines ?? this.feedLines,
  );
}

/// Alignment, ordering, header, and item-table design for kitchen KOT slips.
class KotLayoutDesign {
  const KotLayoutDesign({
    this.sectionOrder = defaultOrder,
    this.hiddenSections = const {},
    this.titleText = 'KITCHEN ORDER (KOT)',
    this.titleAlign = ReceiptAlign.center,
    this.titleStyle = LayoutBannerStyle.invert,
    this.titleSize = 1,
    this.kotNoAlign = LinePlacement.split,
    this.kotNoSize = 1,
    this.showOrderType = true,
    this.tableAlign = ReceiptAlign.center,
    this.tableStyle = KotTableBoxStyle.box,
    this.showCover = true,
    this.metaLayout = MetaRowLayout.split,
    this.showTime = true,
    this.showPax = false,
    this.showItemHeader = true,
    this.itemHeaderRule = LayoutRuleStyle.doubleRule,
    this.colPreset = KotColPreset.itemQty,
    this.colSno = const PrintColumnConfig(
      enabled: false,
      label: '#',
      align: ReceiptAlign.left,
    ),
    this.colName = const PrintColumnConfig(
      enabled: true,
      label: 'ITEM',
      align: ReceiptAlign.left,
    ),
    this.colQty = const PrintColumnConfig(
      enabled: true,
      label: 'QTY',
      align: ReceiptAlign.right,
    ),
    this.qtyFormat = KotQtyFormat.num,
    this.itemSize = 2,
    this.itemBold = true,
    this.uppercaseItems = false,
    this.groupByCategory = false,
    this.itemDivider = LayoutDividerStyle.dot,
    this.notePrefix = '>>',
    this.notesInvert = false,
    this.showSummary = true,
    this.summaryAlign = LinePlacement.split,
    this.showStation = true,
    this.stationAlign = ReceiptAlign.center,
    this.customNote = '',
    this.feedLines = 1,
  });

  static const List<KotSectionId> defaultOrder = [
    KotSectionId.banner,
    KotSectionId.table,
    KotSectionId.meta,
    KotSectionId.items,
    KotSectionId.footer,
  ];

  final List<KotSectionId> sectionOrder;
  final Set<KotSectionId> hiddenSections;
  final String titleText;
  final ReceiptAlign titleAlign;
  final LayoutBannerStyle titleStyle;
  final int titleSize;
  final LinePlacement kotNoAlign;
  final int kotNoSize;
  final bool showOrderType;
  final ReceiptAlign tableAlign;
  final KotTableBoxStyle tableStyle;
  final bool showCover;
  final MetaRowLayout metaLayout;
  final bool showTime;
  final bool showPax;
  final bool showItemHeader;
  final LayoutRuleStyle itemHeaderRule;
  final KotColPreset colPreset;
  final PrintColumnConfig colSno;
  final PrintColumnConfig colName;
  final PrintColumnConfig colQty;
  final KotQtyFormat qtyFormat;
  final int itemSize;
  final bool itemBold;
  final bool uppercaseItems;
  final bool groupByCategory;
  final LayoutDividerStyle itemDivider;
  final String notePrefix;
  final bool notesInvert;
  final bool showSummary;
  final LinePlacement summaryAlign;
  final bool showStation;
  final ReceiptAlign stationAlign;
  final String customNote;
  final int feedLines;

  bool isVisible(KotSectionId id) => !hiddenSections.contains(id);

  KotLayoutDesign applyPreset(KotLayoutPreset preset) => switch (preset) {
    KotLayoutPreset.kitchenTable => copyWith(
      titleText: 'KITCHEN ORDER (KOT)',
      titleAlign: ReceiptAlign.center,
      titleStyle: LayoutBannerStyle.invert,
      kotNoAlign: LinePlacement.split,
      tableStyle: KotTableBoxStyle.box,
      tableAlign: ReceiptAlign.center,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.doubleRule,
      colPreset: KotColPreset.itemQty,
      colSno: const PrintColumnConfig(enabled: false, label: '#', align: ReceiptAlign.left),
      colName: const PrintColumnConfig(enabled: true, label: 'ITEM', align: ReceiptAlign.left),
      colQty: const PrintColumnConfig(enabled: true, label: 'QTY', align: ReceiptAlign.right),
      qtyFormat: KotQtyFormat.num,
      itemSize: 2,
      itemDivider: LayoutDividerStyle.dot,
      groupByCategory: false,
    ),
    KotLayoutPreset.passStyle => copyWith(
      titleText: 'KITCHEN PASS',
      titleStyle: LayoutBannerStyle.ruled,
      kotNoAlign: LinePlacement.center,
      tableStyle: KotTableBoxStyle.invert,
      tableAlign: ReceiptAlign.center,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.invert,
      colPreset: KotColPreset.snoItemQty,
      colSno: const PrintColumnConfig(enabled: true, label: 'NO', align: ReceiptAlign.left),
      colName: const PrintColumnConfig(enabled: true, label: 'DISH', align: ReceiptAlign.left),
      colQty: const PrintColumnConfig(enabled: true, label: 'QTY', align: ReceiptAlign.right),
      qtyFormat: KotQtyFormat.xRight,
      itemSize: 1,
      groupByCategory: true,
      itemDivider: LayoutDividerStyle.none,
    ),
    KotLayoutPreset.compactLeft => copyWith(
      titleText: 'KOT',
      titleAlign: ReceiptAlign.left,
      titleStyle: LayoutBannerStyle.plain,
      kotNoAlign: LinePlacement.left,
      tableAlign: ReceiptAlign.left,
      tableStyle: KotTableBoxStyle.plain,
      metaLayout: MetaRowLayout.stacked,
      showItemHeader: true,
      itemHeaderRule: LayoutRuleStyle.dash,
      colPreset: KotColPreset.qtyItem,
      colSno: const PrintColumnConfig(enabled: false, label: '#', align: ReceiptAlign.left),
      colQty: const PrintColumnConfig(enabled: true, label: 'QTY', align: ReceiptAlign.left),
      colName: const PrintColumnConfig(enabled: true, label: 'ITEM', align: ReceiptAlign.left),
      qtyFormat: KotQtyFormat.xRight,
      itemSize: 1,
      itemDivider: LayoutDividerStyle.none,
      groupByCategory: false,
    ),
  };

  factory KotLayoutDesign.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const KotLayoutDesign();
    const d = KotLayoutDesign();
    final rawOrder = (json['order'] as List?)?.cast<String>();
    final parsedOrder = <KotSectionId>[];
    if (rawOrder != null) {
      for (final name in rawOrder) {
        final found = KotSectionId.values.where((e) => e.name == name).firstOrNull;
        if (found != null && !parsedOrder.contains(found)) parsedOrder.add(found);
      }
    }
    for (final id in defaultOrder) {
      if (!parsedOrder.contains(id)) parsedOrder.add(id);
    }
    final hidden = <KotSectionId>{};
    for (final name in ((json['hidden'] as List?) ?? const [])) {
      final found = KotSectionId.values.where((e) => e.name == name).firstOrNull;
      if (found != null) hidden.add(found);
    }
    return KotLayoutDesign(
      sectionOrder: parsedOrder,
      hiddenSections: hidden,
      titleText: json['titleText'] as String? ?? d.titleText,
      titleAlign: _alignFromWire(json['titleAlign'] as String?, d.titleAlign),
      titleStyle: _enumByName(LayoutBannerStyle.values, json['titleStyle'] as String?, d.titleStyle),
      titleSize: ((json['titleSize'] as num?)?.toInt() ?? d.titleSize).clamp(1, 2),
      kotNoAlign: _enumByName(LinePlacement.values, json['kotNoAlign'] as String?, d.kotNoAlign),
      kotNoSize: ((json['kotNoSize'] as num?)?.toInt() ?? d.kotNoSize).clamp(1, 2),
      showOrderType: json['showOrderType'] as bool? ?? d.showOrderType,
      tableAlign: _alignFromWire(json['tableAlign'] as String?, d.tableAlign),
      tableStyle: _enumByName(KotTableBoxStyle.values, json['tableStyle'] as String?, d.tableStyle),
      showCover: json['showCover'] as bool? ?? d.showCover,
      metaLayout: _enumByName(MetaRowLayout.values, json['metaLayout'] as String?, d.metaLayout),
      showTime: json['showTime'] as bool? ?? d.showTime,
      showPax: json['showPax'] as bool? ?? d.showPax,
      showItemHeader: json['showItemHeader'] as bool? ?? d.showItemHeader,
      itemHeaderRule: _enumByName(LayoutRuleStyle.values, json['itemHeaderRule'] as String?, d.itemHeaderRule),
      colPreset: _enumByName(KotColPreset.values, json['colPreset'] as String?, d.colPreset),
      colSno: PrintColumnConfig.fromJson(json['colSno'] as Map<String, dynamic>?, d.colSno),
      colName: PrintColumnConfig.fromJson(json['colName'] as Map<String, dynamic>?, d.colName),
      colQty: PrintColumnConfig.fromJson(json['colQty'] as Map<String, dynamic>?, d.colQty),
      qtyFormat: _enumByName(KotQtyFormat.values, json['qtyFormat'] as String?, d.qtyFormat),
      itemSize: ((json['itemSize'] as num?)?.toInt() ?? d.itemSize).clamp(1, 2),
      itemBold: json['itemBold'] as bool? ?? d.itemBold,
      uppercaseItems: json['uppercaseItems'] as bool? ?? d.uppercaseItems,
      groupByCategory: json['groupByCategory'] as bool? ?? d.groupByCategory,
      itemDivider: _enumByName(LayoutDividerStyle.values, json['itemDivider'] as String?, d.itemDivider),
      notePrefix: json['notePrefix'] as String? ?? d.notePrefix,
      notesInvert: json['notesInvert'] as bool? ?? d.notesInvert,
      showSummary: json['showSummary'] as bool? ?? d.showSummary,
      summaryAlign: _enumByName(LinePlacement.values, json['summaryAlign'] as String?, d.summaryAlign),
      showStation: json['showStation'] as bool? ?? d.showStation,
      stationAlign: _alignFromWire(json['stationAlign'] as String?, d.stationAlign),
      customNote: json['customNote'] as String? ?? d.customNote,
      feedLines: ((json['feedLines'] as num?)?.toInt() ?? d.feedLines).clamp(0, 2),
    );
  }

  Map<String, dynamic> toJson() => {
    'order': [for (final s in sectionOrder) s.name],
    'hidden': [for (final s in hiddenSections) s.name],
    'titleText': titleText,
    'titleAlign': _alignToWire(titleAlign),
    'titleStyle': titleStyle.name,
    'titleSize': titleSize,
    'kotNoAlign': kotNoAlign.name,
    'kotNoSize': kotNoSize,
    'showOrderType': showOrderType,
    'tableAlign': _alignToWire(tableAlign),
    'tableStyle': tableStyle.name,
    'showCover': showCover,
    'metaLayout': metaLayout.name,
    'showTime': showTime,
    'showPax': showPax,
    'showItemHeader': showItemHeader,
    'itemHeaderRule': itemHeaderRule.name,
    'colPreset': colPreset.name,
    'colSno': colSno.toJson(),
    'colName': colName.toJson(),
    'colQty': colQty.toJson(),
    'qtyFormat': qtyFormat.name,
    'itemSize': itemSize,
    'itemBold': itemBold,
    'uppercaseItems': uppercaseItems,
    'groupByCategory': groupByCategory,
    'itemDivider': itemDivider.name,
    'notePrefix': notePrefix,
    'notesInvert': notesInvert,
    'showSummary': showSummary,
    'summaryAlign': summaryAlign.name,
    'showStation': showStation,
    'stationAlign': _alignToWire(stationAlign),
    'customNote': customNote,
    'feedLines': feedLines,
  };

  KotLayoutDesign copyWith({
    List<KotSectionId>? sectionOrder,
    Set<KotSectionId>? hiddenSections,
    String? titleText,
    ReceiptAlign? titleAlign,
    LayoutBannerStyle? titleStyle,
    int? titleSize,
    LinePlacement? kotNoAlign,
    int? kotNoSize,
    bool? showOrderType,
    ReceiptAlign? tableAlign,
    KotTableBoxStyle? tableStyle,
    bool? showCover,
    MetaRowLayout? metaLayout,
    bool? showTime,
    bool? showPax,
    bool? showItemHeader,
    LayoutRuleStyle? itemHeaderRule,
    KotColPreset? colPreset,
    PrintColumnConfig? colSno,
    PrintColumnConfig? colName,
    PrintColumnConfig? colQty,
    KotQtyFormat? qtyFormat,
    int? itemSize,
    bool? itemBold,
    bool? uppercaseItems,
    bool? groupByCategory,
    LayoutDividerStyle? itemDivider,
    String? notePrefix,
    bool? notesInvert,
    bool? showSummary,
    LinePlacement? summaryAlign,
    bool? showStation,
    ReceiptAlign? stationAlign,
    String? customNote,
    int? feedLines,
  }) => KotLayoutDesign(
    sectionOrder: sectionOrder ?? this.sectionOrder,
    hiddenSections: hiddenSections ?? this.hiddenSections,
    titleText: titleText ?? this.titleText,
    titleAlign: titleAlign ?? this.titleAlign,
    titleStyle: titleStyle ?? this.titleStyle,
    titleSize: titleSize ?? this.titleSize,
    kotNoAlign: kotNoAlign ?? this.kotNoAlign,
    kotNoSize: kotNoSize ?? this.kotNoSize,
    showOrderType: showOrderType ?? this.showOrderType,
    tableAlign: tableAlign ?? this.tableAlign,
    tableStyle: tableStyle ?? this.tableStyle,
    showCover: showCover ?? this.showCover,
    metaLayout: metaLayout ?? this.metaLayout,
    showTime: showTime ?? this.showTime,
    showPax: showPax ?? this.showPax,
    showItemHeader: showItemHeader ?? this.showItemHeader,
    itemHeaderRule: itemHeaderRule ?? this.itemHeaderRule,
    colPreset: colPreset ?? this.colPreset,
    colSno: colSno ?? this.colSno,
    colName: colName ?? this.colName,
    colQty: colQty ?? this.colQty,
    qtyFormat: qtyFormat ?? this.qtyFormat,
    itemSize: itemSize ?? this.itemSize,
    itemBold: itemBold ?? this.itemBold,
    uppercaseItems: uppercaseItems ?? this.uppercaseItems,
    groupByCategory: groupByCategory ?? this.groupByCategory,
    itemDivider: itemDivider ?? this.itemDivider,
    notePrefix: notePrefix ?? this.notePrefix,
    notesInvert: notesInvert ?? this.notesInvert,
    showSummary: showSummary ?? this.showSummary,
    summaryAlign: summaryAlign ?? this.summaryAlign,
    showStation: showStation ?? this.showStation,
    stationAlign: stationAlign ?? this.stationAlign,
    customNote: customNote ?? this.customNote,
    feedLines: feedLines ?? this.feedLines,
  );
}

/// Combined Bill & Kitchen KOT self-align layout design.
class PrintLayoutDesign {
  const PrintLayoutDesign({
    this.bill = const BillLayoutDesign(),
    this.kot = const KotLayoutDesign(),
  });

  final BillLayoutDesign bill;
  final KotLayoutDesign kot;

  factory PrintLayoutDesign.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const PrintLayoutDesign();
    return PrintLayoutDesign(
      bill: BillLayoutDesign.fromJson(json['bill'] as Map<String, dynamic>?),
      kot: KotLayoutDesign.fromJson(json['kot'] as Map<String, dynamic>?),
    );
  }

  Map<String, dynamic> toJson() => {
    'bill': bill.toJson(),
    'kot': kot.toJson(),
  };

  PrintLayoutDesign copyWith({
    BillLayoutDesign? bill,
    KotLayoutDesign? kot,
  }) => PrintLayoutDesign(
    bill: bill ?? this.bill,
    kot: kot ?? this.kot,
  );
}
