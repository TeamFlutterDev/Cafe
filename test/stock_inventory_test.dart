import 'package:cafe/features/admin/presentation/stock/stock_dashboard_screen.dart';
import 'package:cafe/features/admin/presentation/stock/stock_style.dart';
import 'package:cafe/features/admin/presentation/stock/widgets/control_tower_tab.dart';
import 'package:cafe/features/admin/presentation/stock/widgets/day_end_audit_tab.dart';
import 'package:cafe/features/admin/presentation/stock/widgets/shift_handover_tab.dart';
import 'package:cafe/models/inventory_models.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/inventory_providers.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

List<MaterialInventoryItem> _sampleItems() => [
  const MaterialInventoryItem(
    material: RawMaterial(
      id: 'm_milk',
      companyId: 'c1',
      name: 'Full Cream Milk',
      unit: 'ml',
      openingStock: 18000,
      reorderLevel: 8000,
      costPerUnit: 0.066,
      category: 'Dairy',
      storageZone: 'Bar Fridge',
      packUnit: '1 L Pack',
      packSize: 1000,
      parLevel: 24000,
      supplierName: 'Nandini Dairy',
    ),
    currentStock: 4500,
    purchasedQty: 6000,
    kotConsumedQty: 18900,
    wastedQty: 450,
    adjustedQty: -150,
    dailyBurnRate: 7200,
    sevenDayBurn: [6000, 6500, 7000, 7200, 7500, 7100, 7200],
  ),
  const MaterialInventoryItem(
    material: RawMaterial(
      id: 'm_beans',
      companyId: 'c1',
      name: 'Arabica Espresso Beans',
      unit: 'g',
      openingStock: 4500,
      reorderLevel: 2000,
      costPerUnit: 1.2,
      category: 'Coffee & Tea',
      storageZone: 'Espresso Hopper',
      packUnit: '1 kg Bag',
      packSize: 1000,
      parLevel: 6000,
      supplierName: 'Blue Tokai',
    ),
    currentStock: 4760,
    purchasedQty: 2000,
    kotConsumedQty: 1680,
    wastedQty: 40,
    adjustedQty: -20,
    dailyBurnRate: 850,
    sevenDayBurn: [700, 800, 850, 900, 880, 820, 850],
  ),
];

List<Item> _sampleMenu() => [
  Item(
    id: 'g1',
    companyId: 'c1',
    itemCode: 'HOT',
    itemName: 'Hot Coffee',
    baseRate: 180,
    variants: [
      ItemVariant(
        id: 'v_capp',
        itemId: 'g1',
        variantName: 'Cappuccino',
        baseRate: 180,
      ),
      ItemVariant(
        id: 'v_matcha',
        itemId: 'g1',
        variantName: 'Matcha Tonic',
        baseRate: 280,
      ),
    ],
  ),
];

void _useDesktopSize(WidgetTester tester, [Size size = const Size(1280, 960)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(() {
    tester.view.resetPhysicalSize();
    tester.view.resetDevicePixelRatio();
  });
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.user);
  final UserProfile user;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(user);
}

void main() {
  test('InventoryMath calculates weighted average, handover variance, and recipe COGS', () {
    final avg = InventoryMath.weightedAverageCost(
      existingQty: 2000,
      existingUnitCost: 0.06,
      addedQty: 2000,
      addedTotalCost: 160,
    );
    expect(avg, closeTo(0.07, 0.0001));

    expect(
      InventoryMath.shiftHandoverVariance(
        expectedClosing: 4500,
        actualClosing: 4380,
      ),
      -120,
    );

    final items = _sampleItems();
    final byId = {for (final i in items) i.material.id: i};
    final metrics = InventoryMath.recipeMetrics(
      lines: const [
        VariantRecipe(id: 'r1', itemVariantId: 'v_capp', rawMaterialId: 'm_milk', qtyPerUnit: 180),
        VariantRecipe(id: 'r2', itemVariantId: 'v_capp', rawMaterialId: 'm_beans', qtyPerUnit: 18),
      ],
      byMaterialId: byId,
    );
    expect(metrics.cogs, closeTo(33.48, 0.01));
    expect(metrics.maxServings, 25);
    expect(metrics.limiterName, 'Full Cream Milk');
  });

  test('RawMaterial.fromJson handles legacy rows without extended columns', () {
    final m = RawMaterial.fromJson({
      'id': 'rm1',
      'company_id': 'c1',
      'name': 'Whole Milk',
      'unit': 'ml',
      'opening_stock': 5000,
      'reorder_level': 2000,
      'cost_per_unit': 0.06,
    });
    expect(m.category, 'Dairy');
    expect(m.storageZone, 'Main Store');
    expect(m.effectivePackSize, 1);
    expect(m.effectiveParLevel, 5000);
    expect(fmtStockInr(12450), '₹12,450');
  });

  testWidgets('ControlTowerTab shows flow equation, KPIs, and leak banner', (tester) async {
    _useDesktopSize(tester);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ControlTowerTab(
              items: _sampleItems(),
              menuItems: _sampleMenu(),
              recipesByVariant: const {
                'v_capp': [
                  VariantRecipe(id: 'r1', itemVariantId: 'v_capp', rawMaterialId: 'm_milk', qtyPerUnit: 180),
                ],
                'v_matcha': [],
              },
              isDemoMode: true,
              onJumpToTab: (_) {},
              onInspectMaterial: (_) {},
              onQuickRestock: (_) {},
              onFixUnmappedRecipe: (_) {},
              onAddMaterial: () {},
              onEnableDemo: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.textContaining('LIVE PERPETUAL INVENTORY FLOW'), findsOneWidget);
    expect(find.text('Total Stock Valuation'), findsOneWidget);
    expect(find.text('Full Cream Milk'), findsOneWidget);
    expect(find.textContaining('Matcha Tonic', findRichText: true), findsOneWidget);
  });

  testWidgets('DayEndAuditTab hides theoretical in Blind Mode and reconciles cleanly', (tester) async {
    _useDesktopSize(tester);
    List<({MaterialInventoryItem item, double actual, double theoretical, double variance, String reason})>?
        submitted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: DayEndAuditTab(
              items: _sampleItems(),
              onReconcile: (v) async => submitted = v,
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('🙈 Hidden until counted'), findsNWidgets(2));

    await tester.tap(find.text('Demo Realistic Counts'));
    await tester.pump();

    final reconcileBtn = find.text('✓ Reconcile & Close Day Audit');
    await tester.ensureVisible(reconcileBtn);
    await tester.tap(reconcileBtn);
    await tester.pumpAndSettle();

    expect(submitted, isNotNull);
    expect(submitted!.length, 1);
    expect(find.textContaining('Day-End Audit Reconciled'), findsOneWidget);

    await tester.tap(find.text('Start New Audit / Back'));
    await tester.pump();
    expect(find.text('End-of-Day Physical Stock Audit'), findsOneWidget);
  });

  testWidgets('ShiftHandoverTab posts ONLY net variance without double-deduction', (tester) async {
    _useDesktopSize(tester);
    List<({MaterialInventoryItem item, double actual, double expected, double variance})>?
        posted;

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ShiftHandoverTab(
              items: _sampleItems(),
              onPostHandover: ({required station, required shiftLabel, required variances}) async {
                posted = variances;
              },
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final fields = find.byType(TextField);
    await tester.enterText(fields.first, '4350');
    await tester.pump();

    final submitBtn = find.text('✓ Confirm Handover & Post Net Variances');
    await tester.ensureVisible(submitBtn);
    await tester.tap(submitBtn);
    await tester.pumpAndSettle();

    expect(posted, isNotNull);
    expect(posted!.length, 1);
    expect(posted!.first.variance, -150);
  });

  testWidgets('StockSectionScreen loads demo cafe, opens inspector drawer, and switches tabs', (tester) async {
    _useDesktopSize(tester, const Size(1360, 960));
    final fakeUser = UserProfile(
      id: 'u1',
      companyId: 'c1',
      employeeCode: 'ADM01',
      fullName: 'Aarav Mehta',
      username: 'aarav',
      role: 'admin',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(fakeUser)),
          inventoryItemsProvider('c1').overrideWith((ref) async => const []),
          stockLedgerProvider('c1').overrideWith((ref) async => const []),
          allItemsProvider('c1').overrideWith((ref) async => const []),
          companyRecipesProvider('c1').overrideWith((ref) async => const {}),
        ],
        child: const MaterialApp(home: StockSectionScreen()),
      ),
    );
    await tester.pumpAndSettle();

    // Empty live DB offers Interactive Demo button
    await tester.tap(find.text('Load Interactive Cafe Demo'));
    await tester.pumpAndSettle();

    expect(find.text('Full Cream Milk'), findsOneWidget);
    expect(find.text('● Interactive Demo'), findsOneWidget);

    // Inspect opens MaterialInspectorDrawer
    final inspectBtn = find.text('Inspect').first;
    await tester.ensureVisible(inspectBtn);
    await tester.tap(inspectBtn);
    await tester.pumpAndSettle();
    expect(find.text('CYCLE WATERFALL BREAKDOWN'), findsOneWidget);

    // Close drawer and verify Flow Fix Blueprint tab is absent, then check Stock Ledger
    await tester.tap(find.byIcon(Icons.close_rounded));
    await tester.pumpAndSettle();

    expect(find.text('Flow Fix Blueprint'), findsNothing);

    final ledgerTab = find.text('Stock Ledger');
    await tester.ensureVisible(ledgerTab);
    await tester.tap(ledgerTab);
    await tester.pumpAndSettle();
    expect(find.textContaining('3× Cappuccino (Reg) • KOT #1048'), findsWidgets);

    // Visit GRN, Recipes & COGS, and Waste & Prep Loss tabs without overflows
    for (final label in [
      'Stock-In (GRN) & Reorder',
      'Recipes & COGS',
      'Waste & Prep Loss',
    ]) {
      final tFinder = find.text(label);
      await tester.ensureVisible(tFinder);
      await tester.tap(tFinder);
      await tester.pumpAndSettle();
    }
    expect(find.text('Quick Waste / Staff Meal Logger'), findsOneWidget);
  });

  testWidgets('StockSectionScreen renders cleanly on 390px mobile viewport', (tester) async {
    _useDesktopSize(tester, const Size(390, 844));
    final fakeUser = UserProfile(
      id: 'u1',
      companyId: 'c1',
      employeeCode: 'ADM01',
      fullName: 'Aarav Mehta',
      username: 'aarav',
      role: 'admin',
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(fakeUser)),
          inventoryItemsProvider('c1').overrideWith((ref) async => const []),
          stockLedgerProvider('c1').overrideWith((ref) async => const []),
          allItemsProvider('c1').overrideWith((ref) async => const []),
          companyRecipesProvider('c1').overrideWith((ref) async => const {}),
        ],
        child: const MaterialApp(home: StockSectionScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final listFinder = find.byType(ListView).first;
    await tester.drag(listFinder, const Offset(0, -300));
    await tester.pumpAndSettle();

    final demoBtn = find.text('Load Interactive Cafe Demo');
    await tester.tap(demoBtn);
    await tester.pumpAndSettle();

    await tester.drag(listFinder, const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(find.text('Full Cream Milk'), findsOneWidget);
    // Mobile bottom bar should be rendered on 390px width
    expect(find.text('Control'), findsOneWidget);
    expect(find.text('Stock-In'), findsOneWidget);
  });

  testWidgets('StockSectionScreen opens Recipes & COGS directly for a preset variant', (tester) async {
    _useDesktopSize(tester, const Size(1360, 960));
    final fakeUser = UserProfile(
      id: 'u1',
      companyId: 'c1',
      employeeCode: 'ADM01',
      fullName: 'Aarav Mehta',
      username: 'aarav',
      role: 'admin',
    );
    final openReq = ValueNotifier<String?>(null);
    addTearDown(openReq.dispose);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          authStateProvider.overrideWith(() => _FakeAuthNotifier(fakeUser)),
          inventoryItemsProvider('c1').overrideWith((ref) async => _sampleItems()),
          stockLedgerProvider('c1').overrideWith((ref) async => const []),
          allItemsProvider('c1').overrideWith((ref) async => _sampleMenu()),
          companyRecipesProvider('c1').overrideWith((ref) async => const {}),
        ],
        child: MaterialApp(
          home: StockSectionScreen(
            initialTabIndex: 2,
            initialVariantId: 'v_matcha',
            openRecipeVariantRequest: openReq,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Menu Variants & Coverage'), findsOneWidget);
    expect(find.textContaining('Selling Price: ₹280'), findsOneWidget);
    expect(find.textContaining('selling Matcha Tonic'), findsOneWidget);

    openReq.value = 'v_capp';
    await tester.pumpAndSettle();

    expect(find.textContaining('Selling Price: ₹180'), findsOneWidget);
    expect(find.textContaining('selling Cappuccino'), findsOneWidget);
    expect(openReq.value, isNull);
  });
}
