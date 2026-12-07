// Inventory / Stock module models.
//
// Maps to the Supabase/MySQL tables & views:
//   - raw_material        → RawMaterial
//   - variant_recipe      → VariantRecipe
//   - stock_ledger        → StockLedgerEntry
//   - v_current_stock     → CurrentStockRow   (read-only view)
//   - v_staff_consumption → StaffConsumptionRow (read-only view)

/// Allowed base units of measure for a raw material.
const List<String> kUnits = ['ml', 'l', 'g', 'kg', 'unit', 'pinch'];

/// Standard cafe material categories.
const List<String> kMaterialCategories = [
  'Dairy',
  'Coffee & Tea',
  'Syrups',
  'Bakery',
  'Kitchen',
  'Packaging',
  'General',
];

/// Standard storage zones inside a cafe/kitchen.
const List<String> kStorageZones = [
  'Bar Fridge',
  'Espresso Hopper',
  'Bar Shelf',
  'Walk-in Cooler',
  'Hot Kitchen',
  'Freezer',
  'Dry Store',
  'Main Store',
];

/// Canonical movement types stored in `stock_ledger.movement_type`.
class StockMovementType {
  StockMovementType._();

  static const String purchase = 'purchase';
  static const String consumed = 'consumed';
  static const String voidReversal = 'void_reversal';
  static const String wastage = 'wastage';
  static const String handoverVariance = 'handover_variance';
  static const String dayEndAudit = 'day_end_audit';
  static const String adjustment = 'adjustment';
  static const String opening = 'opening';
}

/// Health classification based on days-of-runway and reorder level.
enum StockHealth { critical, low, healthy }

/// A tracked raw material / ingredient (table: `raw_material`).
class RawMaterial {
  final String id;
  final String companyId;
  final String name;

  /// Base consumption/recipe unit: ml, l, g, kg, unit, pinch.
  final String unit;
  final double openingStock;
  final double reorderLevel;
  final double costPerUnit;
  final bool isActive;

  // Extended real-world inventory metadata (safe defaults for legacy DB rows).
  final String category;
  final String storageZone;
  final String packUnit;
  final double packSize;
  final double parLevel;
  final String? supplierName;
  final int? expiryDays;

  const RawMaterial({
    required this.id,
    required this.companyId,
    required this.name,
    required this.unit,
    this.openingStock = 0,
    this.reorderLevel = 0,
    this.costPerUnit = 0,
    this.isActive = true,
    this.category = 'General',
    this.storageZone = 'Main Store',
    String? packUnit,
    this.packSize = 1,
    double? parLevel,
    this.supplierName,
    this.expiryDays,
  }) : packUnit = packUnit ?? unit,
       parLevel = parLevel ?? (reorderLevel > 0 ? reorderLevel * 2.5 : 0);

  double get effectivePackSize => packSize > 0 ? packSize : 1;
  double get effectiveParLevel =>
      parLevel > 0 ? parLevel : (reorderLevel > 0 ? reorderLevel * 2.5 : 1);

  factory RawMaterial.fromJson(Map<String, dynamic> json) {
    final unit = json['unit'] as String? ?? 'unit';
    final reorder = (json['reorder_level'] as num?)?.toDouble() ?? 0;
    final rawPar = (json['par_level'] as num?)?.toDouble() ?? 0;
    final rawPackSize = (json['pack_size'] as num?)?.toDouble() ?? 1;
    return RawMaterial(
      id: json['id'] as String,
      companyId: json['company_id'] as String,
      name: json['name'] as String? ?? '',
      unit: unit,
      openingStock: (json['opening_stock'] as num?)?.toDouble() ?? 0,
      reorderLevel: reorder,
      costPerUnit: (json['cost_per_unit'] as num?)?.toDouble() ?? 0,
      isActive: json['is_active'] as bool? ?? true,
      category: (json['category'] as String?)?.trim().isNotEmpty == true
          ? json['category'] as String
          : inferCategoryFromName(json['name'] as String? ?? ''),
      storageZone: (json['storage_zone'] as String?)?.trim().isNotEmpty == true
          ? json['storage_zone'] as String
          : 'Main Store',
      packUnit: (json['pack_unit'] as String?)?.trim().isNotEmpty == true
          ? json['pack_unit'] as String
          : unit,
      packSize: rawPackSize > 0 ? rawPackSize : 1,
      parLevel: rawPar > 0 ? rawPar : (reorder > 0 ? reorder * 2.5 : 0),
      supplierName: json['supplier_name'] as String?,
      expiryDays: (json['expiry_days'] as num?)?.toInt(),
    );
  }

  /// Core schema payload compatible with legacy `raw_material` tables.
  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name,
    'unit': unit,
    'opening_stock': openingStock,
    'reorder_level': reorderLevel,
    'cost_per_unit': costPerUnit,
    'is_active': isActive,
  };

  /// Full payload including extended dual-unit & categorization columns.
  Map<String, dynamic> toExtendedJson() => {
    ...toJson(),
    'category': category,
    'storage_zone': storageZone,
    'pack_unit': packUnit,
    'pack_size': effectivePackSize,
    'par_level': effectiveParLevel,
    'supplier_name': supplierName,
    'expiry_days': expiryDays,
  };

  RawMaterial copyWith({
    String? id,
    String? companyId,
    String? name,
    String? unit,
    double? openingStock,
    double? reorderLevel,
    double? costPerUnit,
    bool? isActive,
    String? category,
    String? storageZone,
    String? packUnit,
    double? packSize,
    double? parLevel,
    String? supplierName,
    int? expiryDays,
  }) => RawMaterial(
    id: id ?? this.id,
    companyId: companyId ?? this.companyId,
    name: name ?? this.name,
    unit: unit ?? this.unit,
    openingStock: openingStock ?? this.openingStock,
    reorderLevel: reorderLevel ?? this.reorderLevel,
    costPerUnit: costPerUnit ?? this.costPerUnit,
    isActive: isActive ?? this.isActive,
    category: category ?? this.category,
    storageZone: storageZone ?? this.storageZone,
    packUnit: packUnit ?? this.packUnit,
    packSize: packSize ?? this.packSize,
    parLevel: parLevel ?? this.parLevel,
    supplierName: supplierName ?? this.supplierName,
    expiryDays: expiryDays ?? this.expiryDays,
  );

  static String inferCategoryFromName(String name) {
    final n = name.toLowerCase();
    if (n.contains('milk') || n.contains('cream') || n.contains('butter')) {
      return 'Dairy';
    }
    if (n.contains('bean') || n.contains('coffee') || n.contains('tea') || n.contains('matcha')) {
      return 'Coffee & Tea';
    }
    if (n.contains('syrup') || n.contains('sauce') || n.contains('vanilla') || n.contains('hazelnut')) {
      return 'Syrups';
    }
    if (n.contains('bread') || n.contains('bun') || n.contains('croissant') || n.contains('flour')) {
      return 'Bakery';
    }
    if (n.contains('cup') || n.contains('lid') || n.contains('box') || n.contains('straw')) {
      return 'Packaging';
    }
    if (n.contains('oil') || n.contains('cheese') || n.contains('paneer')) {
      return 'Kitchen';
    }
    return 'General';
  }
}

/// One line of an item variant's recipe / BOM (table: `variant_recipe`).
class VariantRecipe {
  final String id;
  final String itemVariantId;
  final String rawMaterialId;
  final double qtyPerUnit;

  const VariantRecipe({
    required this.id,
    required this.itemVariantId,
    required this.rawMaterialId,
    this.qtyPerUnit = 0,
  });

  factory VariantRecipe.fromJson(Map<String, dynamic> json) => VariantRecipe(
    id: json['id'] as String,
    itemVariantId: json['item_variant_id'] as String,
    rawMaterialId: json['raw_material_id'] as String,
    qtyPerUnit: (json['qty_per_unit'] as num?)?.toDouble() ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'item_variant_id': itemVariantId,
    'raw_material_id': rawMaterialId,
    'qty_per_unit': qtyPerUnit,
  };
}

/// A single stock movement (table: `stock_ledger`). Negative [qty] reduces
/// stock (consumption / wastage / loss), positive adds it (purchase / void reversal).
class StockLedgerEntry {
  final String id;
  final String companyId;
  final String rawMaterialId;
  final String movementType;
  final double qty;
  final double? unitCost;
  final String? kotItemId;
  final String? staffId;
  final String? note;
  final String? shiftLabel;
  final DateTime createdAt;

  const StockLedgerEntry({
    required this.id,
    required this.companyId,
    required this.rawMaterialId,
    required this.movementType,
    required this.qty,
    required this.createdAt,
    this.unitCost,
    this.kotItemId,
    this.staffId,
    this.note,
    this.shiftLabel,
  });

  bool get isInbound => qty >= 0;

  String get displayTypeLabel => switch (movementType) {
    StockMovementType.purchase => 'GRN Stock-In',
    StockMovementType.consumed => 'POS KOT',
    StockMovementType.voidReversal => 'Void Reversal',
    StockMovementType.wastage => 'Waste',
    StockMovementType.handoverVariance => 'Handover Var.',
    StockMovementType.dayEndAudit => 'Day Audit',
    StockMovementType.opening => 'Opening',
    _ => 'Adjustment',
  };

  factory StockLedgerEntry.fromJson(Map<String, dynamic> json) =>
      StockLedgerEntry(
        id: json['id'] as String,
        companyId: json['company_id'] as String? ?? '',
        rawMaterialId: json['raw_material_id'] as String? ?? '',
        movementType: json['movement_type'] as String? ?? 'adjustment',
        qty: (json['qty'] as num?)?.toDouble() ?? 0,
        unitCost: (json['unit_cost'] as num?)?.toDouble(),
        kotItemId: json['kot_item_id'] as String?,
        staffId: json['staff_id'] as String?,
        note: json['note'] as String?,
        shiftLabel: json['shift_label'] as String?,
        createdAt: json['created_at'] != null
            ? DateTime.parse(json['created_at'] as String)
            : DateTime.now(),
      );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'raw_material_id': rawMaterialId,
    'movement_type': movementType,
    'qty': qty,
    if (unitCost != null) 'unit_cost': unitCost,
    'kot_item_id': kotItemId,
    'staff_id': staffId,
    'note': note,
    'shift_label': shiftLabel,
    'created_at': createdAt.toIso8601String(),
  };
}

/// A row from the read-only `v_current_stock` view.
class CurrentStockRow {
  final String id;
  final String companyId;
  final String name;
  final String unit;
  final double openingStock;
  final double currentStock;
  final double reorderLevel;
  final double costPerUnit;
  final bool isLowStock;

  const CurrentStockRow({
    required this.id,
    required this.companyId,
    required this.name,
    required this.unit,
    required this.openingStock,
    required this.currentStock,
    required this.reorderLevel,
    this.costPerUnit = 0,
    required this.isLowStock,
  });

  factory CurrentStockRow.fromJson(Map<String, dynamic> json) {
    final current = (json['current_stock'] as num?)?.toDouble() ?? 0;
    final reorder = (json['reorder_level'] as num?)?.toDouble() ?? 0;
    return CurrentStockRow(
      id: json['id'] as String,
      companyId: json['company_id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      unit: json['unit'] as String? ?? 'unit',
      openingStock: (json['opening_stock'] as num?)?.toDouble() ?? 0,
      currentStock: current,
      reorderLevel: reorder,
      costPerUnit: (json['cost_per_unit'] as num?)?.toDouble() ?? 0,
      isLowStock: (json['is_low_stock'] as bool?) ?? (current <= reorder),
    );
  }
}

/// A row from `v_staff_consumption` or date-filtered `stock_ledger`.
class StaffConsumptionRow {
  final String? staffId;
  final String? staffName;
  final String rawMaterialId;
  final String rawMaterialName;
  final String unit;
  final double totalConsumed;

  const StaffConsumptionRow({
    required this.rawMaterialId,
    required this.rawMaterialName,
    required this.unit,
    required this.totalConsumed,
    this.staffId,
    this.staffName,
  });

  factory StaffConsumptionRow.fromJson(Map<String, dynamic> json) =>
      StaffConsumptionRow(
        staffId: json['staff_id'] as String?,
        staffName: json['staff_name'] as String?,
        rawMaterialId:
            (json['raw_material_id'] ?? json['id']) as String? ?? '',
        rawMaterialName:
            (json['raw_material_name'] ?? json['name']) as String? ?? '',
        unit: json['unit'] as String? ?? 'unit',
        totalConsumed: (json['total_consumed'] as num?)?.toDouble() ?? 0,
      );
}

/// Unified analytical snapshot for a single raw material combining master
/// metadata, computed current stock, ledger breakdowns, and runway metrics.
class MaterialInventoryItem {
  final RawMaterial material;
  final double currentStock;
  final double purchasedQty;
  final double kotConsumedQty;
  final double wastedQty;
  final double adjustedQty;
  final double dailyBurnRate;
  final List<double> sevenDayBurn;

  const MaterialInventoryItem({
    required this.material,
    required this.currentStock,
    required this.purchasedQty,
    required this.kotConsumedQty,
    required this.wastedQty,
    required this.adjustedQty,
    required this.dailyBurnRate,
    this.sevenDayBurn = const [0, 0, 0, 0, 0, 0, 0],
  });

  double get stockValue => currentStock * material.costPerUnit;

  double get daysLeft =>
      dailyBurnRate > 0 ? (currentStock / dailyBurnRate) : 99.0;

  double get packEquivalent => currentStock / material.effectivePackSize;

  StockHealth get health {
    if (currentStock <= material.reorderLevel * 0.5 ||
        (dailyBurnRate > 0 && daysLeft < 1.5)) {
      return StockHealth.critical;
    }
    if (currentStock <= material.reorderLevel) {
      return StockHealth.low;
    }
    return StockHealth.healthy;
  }

  /// Suggested packs to purchase to reach Par Level.
  int get suggestedOrderPacks {
    final deficit = material.effectiveParLevel - currentStock;
    if (deficit <= 0) return 1;
    return (deficit / material.effectivePackSize).ceil().clamp(1, 999);
  }
}

/// Pure helpers for inventory math (keeps widgets thin and easily unit-tested).
class InventoryMath {
  InventoryMath._();

  /// Computes weighted average unit cost after receiving new stock.
  static double weightedAverageCost({
    required double existingQty,
    required double existingUnitCost,
    required double addedQty,
    required double addedTotalCost,
  }) {
    final safeExisting = existingQty > 0 ? existingQty : 0.0;
    final totalQty = safeExisting + addedQty;
    if (totalQty <= 0) return existingUnitCost;
    return ((safeExisting * existingUnitCost) + addedTotalCost) / totalQty;
  }

  /// Computes net handover variance (`actualClosing - expectedClosing`),
  /// preventing double-deduction of POS KOT consumption.
  static double shiftHandoverVariance({
    required double expectedClosing,
    required double actualClosing,
  }) => actualClosing - expectedClosing;

  /// Computes recipe cost (COGS) and maximum makeable portions from stock.
  static ({double cogs, int maxServings, String limiterName}) recipeMetrics({
    required List<VariantRecipe> lines,
    required Map<String, MaterialInventoryItem> byMaterialId,
  }) {
    if (lines.isEmpty) {
      return (cogs: 0, maxServings: 0, limiterName: 'No Recipe Mapped');
    }
    double cogs = 0;
    int? minServings;
    var limiter = '';
    for (final line in lines) {
      final item = byMaterialId[line.rawMaterialId];
      if (item == null) continue;
      cogs += item.material.costPerUnit * line.qtyPerUnit;
      if (line.qtyPerUnit > 0) {
        final possible = (item.currentStock / line.qtyPerUnit).floor();
        if (minServings == null || possible < minServings) {
          minServings = possible;
          limiter = item.material.name;
        }
      }
    }
    return (
      cogs: cogs,
      maxServings: minServings ?? 0,
      limiterName: limiter.isEmpty ? 'Unknown' : limiter,
    );
  }
}
