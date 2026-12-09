import 'dart:async';
import 'dart:convert';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/backend/backend.dart';
import '../core/local/app_bootstrap.dart';
import '../models/inventory_models.dart';
import '../models/models.dart';
import 'providers.dart';

/// Riverpod providers for the Inventory / Stock module.

// ─── LOCAL EXTENDED METADATA STORE ───────────────────────
/// Persists extended material fields (`category`, `storageZone`, `packUnit`,
/// `packSize`, `parLevel`, `supplierName`, `expiryDays`) locally so they work
/// seamlessly even on DB instances that have not yet run the extended SQL
/// column migration.
final inventoryMetaCacheProvider =
    NotifierProvider<InventoryMetaCacheNotifier, Map<String, Map<String, dynamic>>>(
      InventoryMetaCacheNotifier.new,
    );

class InventoryMetaCacheNotifier
    extends Notifier<Map<String, Map<String, dynamic>>> {
  static const _prefKey = 'inventory_material_meta_v1';

  @override
  Map<String, Map<String, dynamic>> build() {
    _load();
    return {};
  }

  Future<void> _load() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_prefKey);
      if (raw == null || raw.isEmpty) return;
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      state = {
        for (final e in decoded.entries)
          e.key: Map<String, dynamic>.from(e.value as Map),
      };
    } catch (_) {}
  }

  Future<void> saveForMaterial(RawMaterial m) async {
    final entry = <String, dynamic>{
      'category': m.category,
      'storage_zone': m.storageZone,
      'pack_unit': m.packUnit,
      'pack_size': m.effectivePackSize,
      'par_level': m.effectiveParLevel,
      'supplier_name': m.supplierName,
      'expiry_days': m.expiryDays,
    };
    state = {...state, m.id: entry};
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_prefKey, jsonEncode(state));
    } catch (_) {}
  }

  RawMaterial merge(RawMaterial m) {
    final cached = state[m.id];
    if (cached == null) return m;
    return m.copyWith(
      category: (cached['category'] as String?) ?? m.category,
      storageZone: (cached['storage_zone'] as String?) ?? m.storageZone,
      packUnit: (cached['pack_unit'] as String?) ?? m.packUnit,
      packSize: (cached['pack_size'] as num?)?.toDouble() ?? m.packSize,
      parLevel: (cached['par_level'] as num?)?.toDouble() ?? m.parLevel,
      supplierName: (cached['supplier_name'] as String?) ?? m.supplierName,
      expiryDays: (cached['expiry_days'] as num?)?.toInt() ?? m.expiryDays,
    );
  }
}

// ─── RAW MATERIALS (by company) ──────────────────────────
final rawMaterialsProvider = FutureProvider.family<List<RawMaterial>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getRawMaterials(
    companyId,
  ).timeout(const Duration(seconds: 20));
  final metaNotifier = ref.read(inventoryMetaCacheProvider.notifier);
  ref.watch(inventoryMetaCacheProvider);
  return res.map((e) => metaNotifier.merge(RawMaterial.fromJson(e))).toList();
});

// ─── VARIANT RECIPE (by item variant) ────────────────────
final variantRecipeProvider =
    FutureProvider.family<List<VariantRecipe>, String>((
      ref,
      itemVariantId,
    ) async {
      final res = await Backend.getRecipeForVariant(
        itemVariantId,
      ).timeout(const Duration(seconds: 20));
      return res.map((e) => VariantRecipe.fromJson(e)).toList();
    });

// ─── ALL COMPANY RECIPES (grouped by itemVariantId) ──────
final companyRecipesProvider =
    FutureProvider.family<Map<String, List<VariantRecipe>>, String>((
      ref,
      companyId,
    ) async {
      final List<Map<String, dynamic>> res;
      if (AppBootstrap.isLocalMode) {
        res = await Backend.getAllRecipesForCompany(
          companyId,
        ).timeout(const Duration(seconds: 20));
      } else {
        final items = await ref.watch(allItemsProvider(companyId).future);
        final variantIds = <String>[
          for (final item in items)
            for (final v in item.variants) v.id,
        ];
        res = await Backend.getAllRecipesForCompany(
          companyId,
          variantIds: variantIds,
        ).timeout(const Duration(seconds: 25));
      }
      final grouped = <String, List<VariantRecipe>>{};
      for (final row in res) {
        final recipe = VariantRecipe.fromJson(row);
        grouped.putIfAbsent(recipe.itemVariantId, () => []).add(recipe);
      }
      return grouped;
    });

// ─── CURRENT STOCK (by company) ──────────────────────────
final currentStockProvider =
    FutureProvider.family<List<CurrentStockRow>, String>((ref, companyId) async {
      final res = await Backend.getCurrentStock(
        companyId,
      ).timeout(const Duration(seconds: 20));
      return res.map((e) => CurrentStockRow.fromJson(e)).toList();
    });

// ─── STOCK LEDGER (by company) ───────────────────────────
final stockLedgerProvider =
    FutureProvider.family<List<StockLedgerEntry>, String>((ref, companyId) async {
      final res = await Backend.getStockLedger(
        companyId,
        limit: 300,
      ).timeout(const Duration(seconds: 25));
      return res.map((e) => StockLedgerEntry.fromJson(e)).toList();
    });

// ─── LOW STOCK ALERTS (derived from current stock) ───────
final lowStockAlertsProvider =
    FutureProvider.family<List<CurrentStockRow>, String>((ref, companyId) async {
      final all = await ref.watch(currentStockProvider(companyId).future);
      return all.where((r) => r.isLowStock).toList();
    });

// ─── UNIFIED INVENTORY SNAPSHOT (materials + ledger math) ─
final inventoryItemsProvider =
    FutureProvider.family<List<MaterialInventoryItem>, String>((
      ref,
      companyId,
    ) async {
      final materials = await ref.watch(rawMaterialsProvider(companyId).future);
      final currentRows = await ref.watch(currentStockProvider(companyId).future);
      List<StockLedgerEntry> ledger = const [];
      try {
        ledger = await ref.watch(stockLedgerProvider(companyId).future);
      } catch (_) {}

      final currentById = {for (final r in currentRows) r.id: r};
      final now = DateTime.now();
      final todayStart = DateTime(now.year, now.month, now.day);

      return materials.map((m) {
        final matEntries = ledger.where((l) => l.rawMaterialId == m.id).toList();
        double purchased = 0;
        double kotConsumed = 0;
        double wasted = 0;
        double adjusted = 0;
        double ledgerSum = 0;
        final sevenDay = List<double>.filled(7, 0);

        for (final entry in matEntries) {
          ledgerSum += entry.qty;
          switch (entry.movementType) {
            case StockMovementType.purchase:
              if (entry.qty > 0) purchased += entry.qty;
              break;
            case StockMovementType.consumed:
              kotConsumed += (-entry.qty);
              break;
            case StockMovementType.voidReversal:
              kotConsumed -= entry.qty;
              break;
            case StockMovementType.wastage:
              wasted += (-entry.qty);
              break;
            default:
              adjusted += entry.qty;
          }
          if (entry.movementType == StockMovementType.consumed ||
              entry.movementType == StockMovementType.wastage) {
            final entryDay = DateTime(
              entry.createdAt.year,
              entry.createdAt.month,
              entry.createdAt.day,
            );
            final daysAgo = todayStart.difference(entryDay).inDays;
            if (daysAgo >= 0 && daysAgo < 7) {
              sevenDay[6 - daysAgo] += (-entry.qty).clamp(0, double.infinity);
            }
          }
        }
        if (kotConsumed < 0) kotConsumed = 0;

        final viewRow = currentById[m.id];
        final current = viewRow?.currentStock ?? (m.openingStock + ledgerSum);
        final sevenDayTotal = sevenDay.fold<double>(0, (s, v) => s + v);
        final avgDaily = sevenDayTotal > 0 ? sevenDayTotal / 7.0 : 0.0;

        return MaterialInventoryItem(
          material: m,
          currentStock: current < 0 ? 0 : current,
          purchasedQty: purchased,
          kotConsumedQty: kotConsumed,
          wastedQty: wasted,
          adjustedQty: adjusted,
          dailyBurnRate: avgDaily,
          sevenDayBurn: sevenDay,
        );
      }).toList();
    });

// ─── STAFF CONSUMPTION ───────────────────────────────────
typedef StaffConsumptionArgs = ({
  String companyId,
  DateTime? from,
  DateTime? to,
  String? staffId,
});

final staffConsumptionProvider =
    FutureProvider.family<List<StaffConsumptionRow>, StaffConsumptionArgs>((
      ref,
      args,
    ) async {
      final res = await Backend.getStaffConsumption(
        args.companyId,
        from: args.from,
        to: args.to,
        staffId: args.staffId,
      );
      return res.map((e) => StaffConsumptionRow.fromJson(e)).toList();
    });

// ─── INTERACTIVE DEMO / SANDBOX CONTROLLER ───────────────
/// Optional self-contained sandbox dataset mirroring the HTML preview so the
/// user can explore every flow interactively even before configuring live DB
/// materials/RLS policies, or simulate KOT deductions & void reversals safely.
class InventoryDemoState {
  final bool enabled;
  final List<MaterialInventoryItem> items;
  final List<Item> demoMenuItems;
  final Map<String, List<VariantRecipe>> recipes;
  final List<StockLedgerEntry> ledger;

  const InventoryDemoState({
    this.enabled = false,
    this.items = const [],
    this.demoMenuItems = const [],
    this.recipes = const {},
    this.ledger = const [],
  });

  InventoryDemoState copyWith({
    bool? enabled,
    List<MaterialInventoryItem>? items,
    List<Item>? demoMenuItems,
    Map<String, List<VariantRecipe>>? recipes,
    List<StockLedgerEntry>? ledger,
  }) => InventoryDemoState(
    enabled: enabled ?? this.enabled,
    items: items ?? this.items,
    demoMenuItems: demoMenuItems ?? this.demoMenuItems,
    recipes: recipes ?? this.recipes,
    ledger: ledger ?? this.ledger,
  );
}

final inventoryDemoProvider =
    NotifierProvider<InventoryDemoNotifier, InventoryDemoState>(
      InventoryDemoNotifier.new,
    );

class InventoryDemoNotifier extends Notifier<InventoryDemoState> {
  @override
  InventoryDemoState build() => const InventoryDemoState();

  void enableDemo(String companyId) {
    final now = DateTime.now();
    final materials = <MaterialInventoryItem>[
      _demoItem(
        companyId,
        id: 'm_milk',
        name: 'Full Cream Milk',
        cat: 'Dairy',
        zone: 'Bar Fridge',
        unit: 'ml',
        packUnit: '1 L Pack',
        packSize: 1000,
        opening: 18000,
        purchased: 6000,
        kot: 18900,
        wasted: 450,
        adjusted: -150,
        reorder: 8000,
        par: 24000,
        cost: 0.066,
        burn: 7200,
        supplier: 'Nandini Dairy Distributors',
        expiry: 3,
      ),
      _demoItem(
        companyId,
        id: 'm_oat',
        name: 'Oat Milk (Barista)',
        cat: 'Dairy',
        zone: 'Bar Fridge',
        unit: 'ml',
        packUnit: '1 L Carton',
        packSize: 1000,
        opening: 4000,
        purchased: 0,
        kot: 2200,
        wasted: 100,
        adjusted: 0,
        reorder: 3000,
        par: 8000,
        cost: 0.24,
        burn: 1400,
        supplier: 'Metro Cash & Carry',
        expiry: 18,
      ),
      _demoItem(
        companyId,
        id: 'm_beans',
        name: 'House Arabica Espresso Beans',
        cat: 'Coffee & Tea',
        zone: 'Espresso Hopper',
        unit: 'g',
        packUnit: '1 kg Bag',
        packSize: 1000,
        opening: 4500,
        purchased: 2000,
        kot: 1680,
        wasted: 40,
        adjusted: -20,
        reorder: 2000,
        par: 6000,
        cost: 1.20,
        burn: 850,
        supplier: 'Blue Tokai Roasters',
        expiry: 45,
      ),
      _demoItem(
        companyId,
        id: 'm_vanilla',
        name: 'Madagascar Vanilla Syrup',
        cat: 'Syrups',
        zone: 'Bar Shelf',
        unit: 'ml',
        packUnit: '750 ml Bottle',
        packSize: 750,
        opening: 1500,
        purchased: 0,
        kot: 360,
        wasted: 0,
        adjusted: 0,
        reorder: 750,
        par: 2250,
        cost: 0.95,
        burn: 210,
        supplier: 'Monin Syrups India',
        expiry: 120,
      ),
      _demoItem(
        companyId,
        id: 'm_hazel',
        name: 'Roasted Hazelnut Syrup',
        cat: 'Syrups',
        zone: 'Bar Shelf',
        unit: 'ml',
        packUnit: '750 ml Bottle',
        packSize: 750,
        opening: 950,
        purchased: 0,
        kot: 510,
        wasted: 0,
        adjusted: 0,
        reorder: 600,
        par: 2250,
        cost: 0.98,
        burn: 260,
        supplier: 'Monin Syrups India',
        expiry: 110,
      ),
      _demoItem(
        companyId,
        id: 'm_croissant',
        name: 'Butter Croissant (Frozen Proof)',
        cat: 'Bakery',
        zone: 'Freezer',
        unit: 'unit',
        packUnit: 'Box of 20',
        packSize: 20,
        opening: 28,
        purchased: 0,
        kot: 19,
        wasted: 2,
        adjusted: 0,
        reorder: 12,
        par: 40,
        cost: 38.0,
        burn: 12,
        supplier: 'Artisan Bakery Supply',
        expiry: 14,
      ),
      _demoItem(
        companyId,
        id: 'm_mozz',
        name: 'Shredded Mozzarella Cheese',
        cat: 'Kitchen',
        zone: 'Walk-in Cooler',
        unit: 'g',
        packUnit: '2 kg Block',
        packSize: 2000,
        opening: 3200,
        purchased: 0,
        kot: 1450,
        wasted: 50,
        adjusted: 0,
        reorder: 1500,
        par: 4000,
        cost: 0.52,
        burn: 680,
        supplier: 'Metro Cash & Carry',
        expiry: 9,
      ),
      _demoItem(
        companyId,
        id: 'm_oil',
        name: 'Sunflower Cooking Oil',
        cat: 'Kitchen',
        zone: 'Hot Kitchen',
        unit: 'ml',
        packUnit: '5 L Can',
        packSize: 5000,
        opening: 8500,
        purchased: 0,
        kot: 1900,
        wasted: 0,
        adjusted: -80,
        reorder: 3000,
        par: 10000,
        cost: 0.15,
        burn: 750,
        supplier: 'Metro Cash & Carry',
        expiry: 90,
      ),
      _demoItem(
        companyId,
        id: 'm_cup',
        name: '12oz Double-Wall Paper Cup',
        cat: 'Packaging',
        zone: 'Dry Store',
        unit: 'unit',
        packUnit: 'Sleeve of 50',
        packSize: 50,
        opening: 320,
        purchased: 0,
        kot: 145,
        wasted: 4,
        adjusted: 0,
        reorder: 150,
        par: 500,
        cost: 4.50,
        burn: 72,
        supplier: 'Metro Cash & Carry',
        expiry: 365,
      ),
    ];

    final menuItems = <Item>[
      _demoGroup(companyId, 'g_hot', 'Hot Coffee', [
        _demoVar('g_hot', 'v_capp', 'Cappuccino (Regular 250ml)', 180),
      ]),
      _demoGroup(companyId, 'g_cold', 'Cold Coffee', [
        _demoVar('g_cold', 'v_latte_hz', 'Iced Hazelnut Oat Latte', 260),
        _demoVar('g_cold', 'v_van_frappe', 'Vanilla Velvet Cold Coffee', 230),
      ]),
      _demoGroup(companyId, 'g_bake', 'Bakery', [
        _demoVar('g_bake', 'v_crois', 'Warm Butter Croissant', 160),
      ]),
      _demoGroup(companyId, 'g_kit', 'Kitchen', [
        _demoVar('g_kit', 'v_melt', 'Triple Cheese Grilled Melt', 240),
      ]),
      _demoGroup(companyId, 'g_sig', 'Signature', [
        _demoVar('g_sig', 'v_matcha', 'Matcha Espresso Tonic', 280),
      ]),
    ];

    final recipes = <String, List<VariantRecipe>>{
      'v_capp': const [
        VariantRecipe(id: 'r1', itemVariantId: 'v_capp', rawMaterialId: 'm_beans', qtyPerUnit: 18),
        VariantRecipe(id: 'r2', itemVariantId: 'v_capp', rawMaterialId: 'm_milk', qtyPerUnit: 180),
        VariantRecipe(id: 'r3', itemVariantId: 'v_capp', rawMaterialId: 'm_cup', qtyPerUnit: 1),
      ],
      'v_latte_hz': const [
        VariantRecipe(id: 'r4', itemVariantId: 'v_latte_hz', rawMaterialId: 'm_beans', qtyPerUnit: 18),
        VariantRecipe(id: 'r5', itemVariantId: 'v_latte_hz', rawMaterialId: 'm_oat', qtyPerUnit: 200),
        VariantRecipe(id: 'r6', itemVariantId: 'v_latte_hz', rawMaterialId: 'm_hazel', qtyPerUnit: 20),
        VariantRecipe(id: 'r7', itemVariantId: 'v_latte_hz', rawMaterialId: 'm_cup', qtyPerUnit: 1),
      ],
      'v_van_frappe': const [
        VariantRecipe(id: 'r8', itemVariantId: 'v_van_frappe', rawMaterialId: 'm_beans', qtyPerUnit: 18),
        VariantRecipe(id: 'r9', itemVariantId: 'v_van_frappe', rawMaterialId: 'm_milk', qtyPerUnit: 210),
        VariantRecipe(id: 'r10', itemVariantId: 'v_van_frappe', rawMaterialId: 'm_vanilla', qtyPerUnit: 25),
        VariantRecipe(id: 'r11', itemVariantId: 'v_van_frappe', rawMaterialId: 'm_cup', qtyPerUnit: 1),
      ],
      'v_crois': const [
        VariantRecipe(id: 'r12', itemVariantId: 'v_crois', rawMaterialId: 'm_croissant', qtyPerUnit: 1),
      ],
      'v_melt': const [
        VariantRecipe(id: 'r13', itemVariantId: 'v_melt', rawMaterialId: 'm_mozz', qtyPerUnit: 85),
        VariantRecipe(id: 'r14', itemVariantId: 'v_melt', rawMaterialId: 'm_oil', qtyPerUnit: 20),
      ],
      'v_matcha': const [],
    };

    final ledger = <StockLedgerEntry>[
      StockLedgerEntry(
        id: 'l1',
        companyId: companyId,
        rawMaterialId: 'm_milk',
        movementType: StockMovementType.consumed,
        qty: -540,
        unitCost: 0.066,
        note: '3× Cappuccino (Reg) • KOT #1048',
        shiftLabel: 'Espresso Bar',
        createdAt: now.subtract(const Duration(minutes: 18)),
      ),
      StockLedgerEntry(
        id: 'l2',
        companyId: companyId,
        rawMaterialId: 'm_beans',
        movementType: StockMovementType.consumed,
        qty: -54,
        unitCost: 1.20,
        note: '3× Cappuccino (Reg) • KOT #1048',
        shiftLabel: 'Espresso Bar',
        createdAt: now.subtract(const Duration(minutes: 18)),
      ),
      StockLedgerEntry(
        id: 'l3',
        companyId: companyId,
        rawMaterialId: 'm_milk',
        movementType: StockMovementType.wastage,
        qty: -250,
        unitCost: 0.066,
        note: 'Spoiled / Curdled — Steam wand purge',
        shiftLabel: 'Espresso Bar • Evening',
        createdAt: now.subtract(const Duration(minutes: 45)),
      ),
      StockLedgerEntry(
        id: 'l4',
        companyId: companyId,
        rawMaterialId: 'm_croissant',
        movementType: StockMovementType.wastage,
        qty: -2,
        unitCost: 38.0,
        note: 'Expired — Day-old pastry discard',
        shiftLabel: 'Bakery Display',
        createdAt: now.subtract(const Duration(hours: 3)),
      ),
      StockLedgerEntry(
        id: 'l5',
        companyId: companyId,
        rawMaterialId: 'm_milk',
        movementType: StockMovementType.handoverVariance,
        qty: -150,
        unitCost: 0.066,
        note: 'Morning Shift Handover Net Variance (Actual − Expected)',
        shiftLabel: 'Morning → Evening',
        createdAt: now.subtract(const Duration(hours: 4, minutes: 30)),
      ),
      StockLedgerEntry(
        id: 'l6',
        companyId: companyId,
        rawMaterialId: 'm_milk',
        movementType: StockMovementType.purchase,
        qty: 6000,
        unitCost: 0.066,
        note: 'GRN #103 • Nandini Dairy • 6 × 1 L Pack',
        shiftLabel: 'Bar Fridge',
        createdAt: now.subtract(const Duration(hours: 8)),
      ),
      StockLedgerEntry(
        id: 'l7',
        companyId: companyId,
        rawMaterialId: 'm_beans',
        movementType: StockMovementType.purchase,
        qty: 2000,
        unitCost: 1.20,
        note: 'GRN #102 • Blue Tokai • 2 × 1 kg Bag',
        shiftLabel: 'Espresso Hopper',
        createdAt: now.subtract(const Duration(hours: 10)),
      ),
    ];

    state = InventoryDemoState(
      enabled: true,
      items: materials,
      demoMenuItems: menuItems,
      recipes: recipes,
      ledger: ledger,
    );
  }

  void disableDemo() => state = const InventoryDemoState();

  void upsertDemoMaterial(RawMaterial m) {
    final idx = state.items.indexWhere((x) => x.material.id == m.id);
    if (idx >= 0) {
      final old = state.items[idx];
      final updated = MaterialInventoryItem(
        material: m,
        currentStock: (m.openingStock + old.purchasedQty - old.kotConsumedQty - old.wastedQty + old.adjustedQty).clamp(0, double.infinity),
        purchasedQty: old.purchasedQty,
        kotConsumedQty: old.kotConsumedQty,
        wastedQty: old.wastedQty,
        adjustedQty: old.adjustedQty,
        dailyBurnRate: old.dailyBurnRate,
        sevenDayBurn: old.sevenDayBurn,
      );
      final next = [...state.items]..[idx] = updated;
      state = state.copyWith(items: next);
    } else {
      final created = MaterialInventoryItem(
        material: m,
        currentStock: m.openingStock,
        purchasedQty: 0,
        kotConsumedQty: 0,
        wastedQty: 0,
        adjustedQty: 0,
        dailyBurnRate: m.reorderLevel > 0 ? m.reorderLevel * 0.25 : 10,
        sevenDayBurn: List.filled(7, m.reorderLevel > 0 ? m.reorderLevel * 0.25 : 10),
      );
      state = state.copyWith(items: [...state.items, created]);
    }
  }

  void deactivateDemoMaterial(String id) {
    state = state.copyWith(
      items: state.items.where((x) => x.material.id != id).toList(),
    );
  }

  void applyMovement({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    required String movementType,
    double? newUnitCost,
    String? note,
    String? shiftLabel,
  }) {
    final idx = state.items.indexWhere((x) => x.material.id == rawMaterialId);
    if (idx < 0) return;
    final old = state.items[idx];
    final nextMat = newUnitCost != null
        ? old.material.copyWith(costPerUnit: newUnitCost)
        : old.material;
    var purchased = old.purchasedQty;
    var kot = old.kotConsumedQty;
    var wasted = old.wastedQty;
    var adj = old.adjustedQty;

    switch (movementType) {
      case StockMovementType.purchase:
        purchased += qty;
        break;
      case StockMovementType.consumed:
        kot += (-qty);
        break;
      case StockMovementType.voidReversal:
        kot = (kot - qty).clamp(0, double.infinity);
        break;
      case StockMovementType.wastage:
        wasted += (-qty);
        break;
      default:
        adj += qty;
    }

    final nextCurrent = (nextMat.openingStock + purchased - kot - wasted + adj)
        .clamp(0.0, double.infinity);
    final updatedItem = MaterialInventoryItem(
      material: nextMat,
      currentStock: nextCurrent,
      purchasedQty: purchased,
      kotConsumedQty: kot,
      wastedQty: wasted,
      adjustedQty: adj,
      dailyBurnRate: old.dailyBurnRate,
      sevenDayBurn: old.sevenDayBurn,
    );
    final nextItems = [...state.items]..[idx] = updatedItem;
    final entry = StockLedgerEntry(
      id: 'demo_${DateTime.now().microsecondsSinceEpoch}',
      companyId: companyId,
      rawMaterialId: rawMaterialId,
      movementType: movementType,
      qty: qty,
      unitCost: newUnitCost ?? nextMat.costPerUnit,
      note: note,
      shiftLabel: shiftLabel,
      createdAt: DateTime.now(),
    );
    state = state.copyWith(items: nextItems, ledger: [entry, ...state.ledger]);
  }

  void simulateCappuccinoSale(String companyId, {int cups = 5}) {
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_milk',
      qty: -180.0 * cups,
      movementType: StockMovementType.consumed,
      note: '$cups× Cappuccino Auto-Deduct • KOT #1049',
      shiftLabel: 'Espresso Bar',
    );
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_beans',
      qty: -18.0 * cups,
      movementType: StockMovementType.consumed,
      note: '$cups× Cappuccino Auto-Deduct • KOT #1049',
      shiftLabel: 'Espresso Bar',
    );
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_cup',
      qty: -1.0 * cups,
      movementType: StockMovementType.consumed,
      note: '$cups× Cappuccino Auto-Deduct • KOT #1049',
      shiftLabel: 'Espresso Bar',
    );
  }

  void simulateKotVoid(String companyId) {
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_milk',
      qty: 180,
      movementType: StockMovementType.voidReversal,
      note: '1× Cappuccino cancelled before prep',
      shiftLabel: 'KOT Void Reversal',
    );
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_beans',
      qty: 18,
      movementType: StockMovementType.voidReversal,
      note: '1× Cappuccino cancelled before prep',
      shiftLabel: 'KOT Void Reversal',
    );
    applyMovement(
      companyId: companyId,
      rawMaterialId: 'm_cup',
      qty: 1,
      movementType: StockMovementType.voidReversal,
      note: '1× Cappuccino cancelled before prep',
      shiftLabel: 'KOT Void Reversal',
    );
  }

  void upsertDemoRecipeLine(VariantRecipe line) {
    final existing = [...(state.recipes[line.itemVariantId] ?? const <VariantRecipe>[])];
    final idx = existing.indexWhere((l) => l.rawMaterialId == line.rawMaterialId);
    if (idx >= 0) {
      existing[idx] = line;
    } else {
      existing.add(line);
    }
    state = state.copyWith(recipes: {...state.recipes, line.itemVariantId: existing});
  }

  void deleteDemoRecipeLine(String variantId, String lineId) {
    final existing = [...(state.recipes[variantId] ?? const <VariantRecipe>[])];
    existing.removeWhere((l) => l.id == lineId);
    state = state.copyWith(recipes: {...state.recipes, variantId: existing});
  }

  static MaterialInventoryItem _demoItem(
    String companyId, {
    required String id,
    required String name,
    required String cat,
    required String zone,
    required String unit,
    required String packUnit,
    required double packSize,
    required double opening,
    required double purchased,
    required double kot,
    required double wasted,
    required double adjusted,
    required double reorder,
    required double par,
    required double cost,
    required double burn,
    required String supplier,
    required int expiry,
  }) {
    final cur = (opening + purchased - kot - wasted + adjusted).clamp(0.0, double.infinity);
    return MaterialInventoryItem(
      material: RawMaterial(
        id: id,
        companyId: companyId,
        name: name,
        unit: unit,
        openingStock: opening,
        reorderLevel: reorder,
        costPerUnit: cost,
        category: cat,
        storageZone: zone,
        packUnit: packUnit,
        packSize: packSize,
        parLevel: par,
        supplierName: supplier,
        expiryDays: expiry,
      ),
      currentStock: cur,
      purchasedQty: purchased,
      kotConsumedQty: kot,
      wastedQty: wasted,
      adjustedQty: adjusted,
      dailyBurnRate: burn,
      sevenDayBurn: [
        burn * 0.78,
        burn * 0.92,
        burn * 0.85,
        burn * 1.08,
        burn * 1.15,
        burn * 0.96,
        burn,
      ],
    );
  }

  static Item _demoGroup(
    String companyId,
    String id,
    String name,
    List<ItemVariant> variants,
  ) => Item(
    id: id,
    companyId: companyId,
    itemCode: id.toUpperCase(),
    itemName: name,
    baseRate: variants.first.baseRate,
    sectionLabel: name,
    variants: variants,
  );

  static ItemVariant _demoVar(
    String itemId,
    String id,
    String name,
    double price,
  ) => ItemVariant(
    id: id,
    itemId: itemId,
    variantName: name,
    baseRate: price,
  );
}
