import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../../../core/backend/backend.dart';
import '../../../../core/utils/api_helper.dart';
import '../../../../core/widgets/shell_menu_button.dart';
import '../../../../core/widgets/window_class.dart';
import '../../../../models/inventory_models.dart';
import '../../../../models/models.dart';
import '../../../../providers/inventory_providers.dart';
import '../../../../providers/providers.dart';
import 'stock_style.dart';
import 'widgets/control_tower_tab.dart';
import 'widgets/day_end_audit_tab.dart';
import 'widgets/grn_reorder_tab.dart';
import 'widgets/material_editor_dialog.dart';
import 'widgets/material_inspector_drawer.dart';
import 'widgets/recipes_cogs_tab.dart';
import 'widgets/shift_handover_tab.dart';
import 'widgets/stock_ledger_tab.dart';
import 'widgets/waste_loss_tab.dart';
import '../../../../core/access/access_guard.dart';

/// Unified Stock & Inventory Command Center matching `docs/web-view/stock_inventory_preview.html`.
///
/// Hosts all 7 closed-loop stages:
/// 0. Control Tower
/// 1. Stock-In (GRN) & Reorder
/// 2. Recipes & COGS
/// 3. Waste & Prep Loss
/// 4. Shift Handover (Net Variance — never double-deducts)
/// 5. Day-End Audit (Blind Mode)
/// 6. Stock Ledger
class StockSectionScreen extends ConsumerStatefulWidget {
  const StockSectionScreen({
    super.key,
    this.initialTabIndex = 0,
    this.initialVariantId,
    this.openRecipeVariantRequest,
  });

  final int initialTabIndex;
  final String? initialVariantId;
  final ValueNotifier<String?>? openRecipeVariantRequest;

  @override
  ConsumerState<StockSectionScreen> createState() => _StockSectionScreenState();
}

class _StockSectionScreenState extends ConsumerState<StockSectionScreen> {
  final ScrollController _bodyScrollCtrl = ScrollController();
  late int _tabIndex = widget.initialTabIndex;
  String? _inspectedMatId;
  String? _grnPresetMatId;
  String? _wastePresetMatId;
  late String? _recipePresetVariantId = widget.initialVariantId;

  @override
  void initState() {
    super.initState();
    widget.openRecipeVariantRequest?.addListener(_onOpenRecipeRequested);
    if (widget.openRecipeVariantRequest?.value != null) {
      _consumeOpenRecipeRequest();
    }
    // Orders and recipe edits elsewhere change this data while we're closed.
    final companyId = ref.read(authStateProvider).value?.companyId;
    // Deferred: providers can't be invalidated while the tree is building.
    if (companyId != null) {
      Future.microtask(() {
        if (mounted) _invalidateAll(companyId);
      });
    }
  }

  @override
  void didUpdateWidget(covariant StockSectionScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openRecipeVariantRequest != widget.openRecipeVariantRequest) {
      oldWidget.openRecipeVariantRequest?.removeListener(_onOpenRecipeRequested);
      widget.openRecipeVariantRequest?.addListener(_onOpenRecipeRequested);
      if (widget.openRecipeVariantRequest?.value != null) {
        _consumeOpenRecipeRequest();
      }
    }
  }

  @override
  void dispose() {
    widget.openRecipeVariantRequest?.removeListener(_onOpenRecipeRequested);
    _bodyScrollCtrl.dispose();
    super.dispose();
  }

  void _onOpenRecipeRequested() {
    if (!mounted || widget.openRecipeVariantRequest?.value == null) return;
    setState(_consumeOpenRecipeRequest);
  }

  void _consumeOpenRecipeRequest() {
    final req = widget.openRecipeVariantRequest;
    final variantId = req?.value;
    if (variantId == null) return;
    req!.value = null;
    _recipePresetVariantId = variantId;
    _tabIndex = 2;
    if (_bodyScrollCtrl.hasClients) {
      _bodyScrollCtrl.jumpTo(0);
    }
  }

  void _selectTab(int idx) {
    setState(() => _tabIndex = idx);
    if (_bodyScrollCtrl.hasClients) {
      _bodyScrollCtrl.jumpTo(0);
    }
  }

  void _invalidateAll(String companyId) {
    ref.invalidate(rawMaterialsProvider(companyId));
    ref.invalidate(currentStockProvider(companyId));
    ref.invalidate(stockLedgerProvider(companyId));
    ref.invalidate(companyRecipesProvider(companyId));
    ref.invalidate(inventoryItemsProvider(companyId));
  }

  Future<void> _openMaterialEditor(
    String companyId, {
    RawMaterial? existing,
  }) async {
    if (!await ensureAccess(context, 'stk.material') || !mounted) return;
    final demo = ref.read(inventoryDemoProvider);
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => MaterialEditorDialog(
        companyId: companyId,
        existing: existing,
        onSave: (mat) async {
          if (demo.enabled) {
            ref.read(inventoryDemoProvider.notifier).upsertDemoMaterial(mat);
            return;
          }
          await ref
              .read(inventoryMetaCacheProvider.notifier)
              .saveForMaterial(mat);
          await safeApiCall(
            () => Backend.upsertRawMaterial(mat.toExtendedJson()),
            timeout: const Duration(seconds: 20),
          );
          _invalidateAll(companyId);
        },
        onDeactivate: existing == null
            ? null
            : (mat) async {
                if (demo.enabled) {
                  ref
                      .read(inventoryDemoProvider.notifier)
                      .deactivateDemoMaterial(mat.id);
                  return;
                }
                await safeApiCall(
                  () => Backend.deleteRawMaterial(mat.id),
                  timeout: const Duration(seconds: 20),
                );
                _invalidateAll(companyId);
              },
      ),
    );
    if (saved == true && mounted) {
      AppFeedback.toast(context, 'Material saved');
      setState(() => _inspectedMatId = null);
    }
  }

  Future<void> _handlePostGrn(
    String companyId,
    String staffId, {
    required MaterialInventoryItem item,
    required double packs,
    required double pricePerPack,
    required String supplier,
    required String invoiceNo,
    required String zone,
  }) async {
    if (!await ensureAccess(context, 'stk.grn') || !mounted) return;
    final m = item.material;
    final addedBase = packs * m.effectivePackSize;
    final totalCost = packs * pricePerPack;
    final newAvgCost = InventoryMath.weightedAverageCost(
      existingQty: item.currentStock,
      existingUnitCost: m.costPerUnit,
      addedQty: addedBase,
      addedTotalCost: totalCost,
    );
    final note =
        'GRN ${invoiceNo.isEmpty ? '' : '#$invoiceNo • '}$supplier • '
        '${fmtStockNum(packs)} × ${m.packUnit}';

    final demo = ref.read(inventoryDemoProvider);
    if (demo.enabled) {
      ref.read(inventoryDemoProvider.notifier).applyMovement(
            companyId: companyId,
            rawMaterialId: m.id,
            qty: addedBase,
            movementType: StockMovementType.purchase,
            newUnitCost: newAvgCost,
            note: note,
            shiftLabel: zone,
          );
    } else {
      try {
        final updatedMat = m.copyWith(
          costPerUnit: newAvgCost,
          supplierName: supplier.isEmpty ? m.supplierName : supplier,
          storageZone: zone,
        );
        await ref
            .read(inventoryMetaCacheProvider.notifier)
            .saveForMaterial(updatedMat);
        await safeApiCall(
          () => Backend.upsertRawMaterial(updatedMat.toExtendedJson()),
          timeout: const Duration(seconds: 20),
        );
        await safeApiCall(
          () => Backend.submitStockAdjustment(
            companyId: companyId,
            rawMaterialId: m.id,
            qty: addedBase,
            movementType: StockMovementType.purchase,
            unitCost: addedBase > 0 ? totalCost / addedBase : m.costPerUnit,
            note: note,
            shiftLabel: zone,
            staffId: staffId,
          ),
          timeout: const Duration(seconds: 20),
        );
        _invalidateAll(companyId);
      } catch (e) {
        if (mounted) AppFeedback.toastError(context, e);
        return;
      }
    }
    if (mounted) {
      AppFeedback.toast(
        context,
        'Received +${fmtStockNum(addedBase)} ${m.unit} of ${m.name}',
      );
    }
  }

  Future<void> _handleLogWaste(
    String companyId,
    String staffId, {
    required MaterialInventoryItem item,
    required double qty,
    required String reason,
    required String station,
    required String note,
  }) async {
    if (!await ensureAccess(context, 'stk.waste') || !mounted) return;
    final m = item.material;
    final fullNote = note.isEmpty ? reason : '$reason — $note';
    final demo = ref.read(inventoryDemoProvider);
    if (demo.enabled) {
      ref.read(inventoryDemoProvider.notifier).applyMovement(
            companyId: companyId,
            rawMaterialId: m.id,
            qty: -qty,
            movementType: StockMovementType.wastage,
            note: fullNote,
            shiftLabel: station,
          );
    } else {
      try {
        await safeApiCall(
          () => Backend.submitStockAdjustment(
            companyId: companyId,
            rawMaterialId: m.id,
            qty: -qty,
            movementType: StockMovementType.wastage,
            unitCost: m.costPerUnit,
            note: fullNote,
            shiftLabel: station,
            staffId: staffId,
          ),
          timeout: const Duration(seconds: 20),
        );
        _invalidateAll(companyId);
      } catch (e) {
        if (mounted) AppFeedback.toastError(context, e);
        return;
      }
    }
    if (mounted) {
      AppFeedback.toast(
        context,
        'Logged −${fmtStockNum(qty)} ${m.unit} waste ($reason)',
      );
    }
  }

  Future<void> _handlePostHandover(
    String companyId,
    String staffId, {
    required String station,
    required String shiftLabel,
    required List<
            ({
              MaterialInventoryItem item,
              double actual,
              double expected,
              double variance,
            })>
        variances,
  }) async {
    if (!await ensureAccess(context, 'stk.count') || !mounted) return;
    final demo = ref.read(inventoryDemoProvider);
    try {
      for (final v in variances) {
        final note =
            '$shiftLabel • Net variance (Actual ${fmtStockNum(v.actual)} vs Expected ${fmtStockNum(v.expected)})';
        if (demo.enabled) {
          ref.read(inventoryDemoProvider.notifier).applyMovement(
                companyId: companyId,
                rawMaterialId: v.item.material.id,
                qty: v.variance,
                movementType: StockMovementType.handoverVariance,
                note: note,
                shiftLabel: '$station Handover',
              );
        } else {
          await safeApiCall(
            () => Backend.submitStockAdjustment(
              companyId: companyId,
              rawMaterialId: v.item.material.id,
              qty: v.variance,
              movementType: StockMovementType.handoverVariance,
              unitCost: v.item.material.costPerUnit,
              note: note,
              shiftLabel: '$station • $shiftLabel',
              staffId: staffId,
            ),
            timeout: const Duration(seconds: 20),
          );
        }
      }
      if (!demo.enabled) _invalidateAll(companyId);
      if (mounted) {
        AppFeedback.toast(
          context,
          variances.isEmpty
              ? 'Handover confirmed with zero variance'
              : 'Posted ${variances.length} net handover variance(s) (no double deduction)',
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    }
  }

  Future<void> _handleDayEndReconcile(
    String companyId,
    String staffId,
    List<
            ({
              MaterialInventoryItem item,
              double actual,
              double theoretical,
              double variance,
              String reason,
            })>
        variances,
  ) async {
    if (!await ensureAccess(context, 'stk.count') || !mounted) return;
    final demo = ref.read(inventoryDemoProvider);
    try {
      for (final v in variances) {
        final note =
            '${v.reason} (Counted ${fmtStockNum(v.actual)} vs ${fmtStockNum(v.theoretical)})';
        if (demo.enabled) {
          ref.read(inventoryDemoProvider.notifier).applyMovement(
                companyId: companyId,
                rawMaterialId: v.item.material.id,
                qty: v.variance,
                movementType: StockMovementType.dayEndAudit,
                note: note,
                shiftLabel: 'Day-End Audit',
              );
        } else {
          await safeApiCall(
            () => Backend.submitStockAdjustment(
              companyId: companyId,
              rawMaterialId: v.item.material.id,
              qty: v.variance,
              movementType: StockMovementType.dayEndAudit,
              unitCost: v.item.material.costPerUnit,
              note: note,
              shiftLabel: 'Day-End Audit',
              staffId: staffId,
            ),
            timeout: const Duration(seconds: 20),
          );
        }
      }
      if (!demo.enabled) _invalidateAll(companyId);
      if (mounted) {
        AppFeedback.toast(
          context,
          'Reconciled ${variances.length} day-end audit variances',
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final user = ref.watch(authStateProvider).value;
    if (user == null) return const SizedBox.shrink();
    final companyId = user.companyId;
    final demoState = ref.watch(inventoryDemoProvider);

    final itemsAsync = ref.watch(inventoryItemsProvider(companyId));
    final ledgerAsync = ref.watch(stockLedgerProvider(companyId));
    final menuItemsAsync = ref.watch(allItemsProvider(companyId));
    final recipesAsync = ref.watch(companyRecipesProvider(companyId));

    final List<MaterialInventoryItem> items = demoState.enabled
        ? demoState.items
        : (itemsAsync.value ?? const []);
    final List<StockLedgerEntry> ledger = demoState.enabled
        ? demoState.ledger
        : (ledgerAsync.value ?? const []);
    final List<Item> menuItems = demoState.enabled
        ? demoState.demoMenuItems
        : (menuItemsAsync.value ?? const []);
    final Map<String, List<VariantRecipe>> recipesByVariant = demoState.enabled
        ? demoState.recipes
        : (recipesAsync.value ?? const {});

    final lowCount = items.where((i) => i.health != StockHealth.healthy).length;
    final allVariantsCount = [
      for (final g in menuItems)
        for (final v in g.variants) v,
    ];
    final unmappedCount = allVariantsCount
        .where((v) => (recipesByVariant[v.id] ?? const []).isEmpty)
        .length;

    final inspectedItem = _inspectedMatId == null
        ? null
        : items.where((i) => i.material.id == _inspectedMatId).firstOrNull;

    final isCompact = context.windowClass == WindowClass.compact;
    final horizontalPad = isCompact ? 12.0 : 24.0;

    return Scaffold(
      backgroundColor: t.bg,
      body: Stack(
        children: [
          SafeArea(
            bottom: false,
            child: Column(
              children: [
                if (!isCompact)
                  Padding(
                    padding: EdgeInsets.fromLTRB(
                      horizontalPad,
                      18,
                      horizontalPad,
                      14,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _buildCommandHeader(
                          t,
                          companyId,
                          demoState.enabled,
                          isCompact,
                        ),
                        const SizedBox(height: 14),
                        _buildSubNav(t, lowCount, unmappedCount),
                      ],
                    ),
                  ),
                Expanded(
                  child: RefreshIndicator(
                    onRefresh: () async {
                      if (!demoState.enabled) {
                        _invalidateAll(companyId);
                        await ref.read(inventoryItemsProvider(companyId).future);
                      }
                    },
                    child: ListView(
                      controller: _bodyScrollCtrl,
                      padding: EdgeInsets.fromLTRB(
                        horizontalPad,
                        isCompact ? 10 : 2,
                        horizontalPad,
                        isCompact ? 20 : 40,
                      ),
                      children: [
                        if (isCompact) ...[
                          _buildCommandHeader(
                            t,
                            companyId,
                            demoState.enabled,
                            isCompact,
                          ),
                          const SizedBox(height: 10),
                          _buildSubNav(t, lowCount, unmappedCount),
                          const SizedBox(height: 12),
                        ],
                        if (!demoState.enabled && itemsAsync.isLoading)
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 64),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else if (!demoState.enabled && itemsAsync.hasError)
                          _buildErrorCard(t, companyId, itemsAsync.error!)
                        else
                          _buildTabContent(
                            t,
                            companyId: companyId,
                            staffId: user.id,
                            items: items,
                            ledger: ledger,
                            menuItems: menuItems,
                            recipesByVariant: recipesByVariant,
                            isDemo: demoState.enabled,
                          ),
                      ],
                    ),
                  ),
                ),
                if (isCompact) _buildMobileBottomNav(t),
              ],
            ),
          ),

          if (inspectedItem != null)
            MaterialInspectorDrawer(
              item: inspectedItem,
              menuItems: menuItems,
              recipesByVariant: recipesByVariant,
              ledgerEntries: ledger,
              onClose: () => setState(() => _inspectedMatId = null),
              onLogWaste: () {
                setState(() {
                  _wastePresetMatId = inspectedItem.material.id;
                  _inspectedMatId = null;
                  _tabIndex = 3;
                });
              },
              onReceiveStock: () {
                setState(() {
                  _grnPresetMatId = inspectedItem.material.id;
                  _inspectedMatId = null;
                  _tabIndex = 1;
                });
              },
              onEditMaterial: () => _openMaterialEditor(
                companyId,
                existing: inspectedItem.material,
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCommandHeader(
    StockTokens t,
    String companyId,
    bool isDemo,
    bool isCompact,
  ) {
    final commandButtons = [
      StockButton(
        label: 'New Material',
        icon: Icons.add_rounded,
        compact: isCompact,
        onPressed: () => _openMaterialEditor(companyId),
      ),
      StockButton(
        label: 'Log Waste',
        icon: Icons.delete_outline_rounded,
        compact: isCompact,
        onPressed: () => _selectTab(3),
      ),
      StockButton(
        label: 'Day-End Audit',
        icon: Icons.fact_check_outlined,
        compact: isCompact,
        onPressed: () => _selectTab(5),
      ),
      StockButton(
        label: 'Stock In (GRN)',
        icon: Icons.move_to_inbox_rounded,
        compact: isCompact,
        variant: StockButtonVariant.primary,
        onPressed: () => _selectTab(1),
      ),
    ];

    if (isCompact) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              ShellMenuButton(color: t.ink),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'Stock & Inventory',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.heading(18),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              StockPill(
                label: isDemo ? '● Demo' : '● Live',
                color: isDemo ? t.brandInk : t.success,
                bgColor: isDemo ? t.brandSoft : t.successBg,
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (var i = 0; i < commandButtons.length; i++) ...[
                  commandButtons[i],
                  if (i < commandButtons.length - 1) const SizedBox(width: 6),
                ],
              ],
            ),
          ),
        ],
      );
    }

    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            ShellMenuButton(color: t.ink),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'ADMIN MASTERS • INVENTORY COMMAND',
                        style: t.body(11.5, weight: FontWeight.w700, color: t.muted),
                      ),
                      StockPill(
                        label: isDemo ? '● Interactive Demo' : '● Live Ledger Synced',
                        color: isDemo ? t.brandInk : t.success,
                        bgColor: isDemo ? t.brandSoft : t.successBg,
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text('Stock & Inventory', style: t.heading(22)),
                  const SizedBox(height: 4),
                  Text(
                    'Perpetual dual-unit tracking · Purchase GRN → KOT Auto-Deduct → Waste → Shift Variance → Blind Audit',
                    style: t.body(14, color: t.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: commandButtons,
        ),
      ],
    );
  }

  Widget _buildSubNav(StockTokens t, int lowCount, int unmappedCount) {
    final tabs = [
      (0, Icons.analytics_outlined, 'Control Tower', lowCount > 0 ? '$lowCount' : null, t.danger, t.dangerBg),
      (1, Icons.move_to_inbox_rounded, 'Stock-In (GRN) & Reorder', lowCount > 0 ? '$lowCount Due' : null, t.warning, t.warningBg),
      (2, Icons.coffee_outlined, 'Recipes & COGS', unmappedCount > 0 ? '$unmappedCount Leak' : '100%', unmappedCount > 0 ? t.warning : t.success, unmappedCount > 0 ? t.warningBg : t.successBg),
      (3, Icons.delete_sweep_outlined, 'Waste & Prep Loss', null, t.muted, t.soft),
      (4, Icons.swap_horiz_rounded, 'Shift Handover', 'Fixed Math', t.success, t.successBg),
      (5, Icons.visibility_off_outlined, 'Day-End Audit', null, t.muted, t.soft),
      (6, Icons.receipt_long_outlined, 'Stock Ledger', null, t.muted, t.soft),
    ];

    return Container(
      padding: const EdgeInsets.all(6),
      decoration: t.cardDecoration(radius: 16),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: tabs.map((tab) {
            final idx = tab.$1;
            final active = _tabIndex == idx;
            return Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: () => _selectTab(idx),
                borderRadius: BorderRadius.circular(11),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 8),
                  decoration: BoxDecoration(
                    color: active ? t.ink : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tab.$2,
                        size: 16,
                        color: active ? t.surface : t.muted,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        tab.$3,
                        style: t.body(
                          12.5,
                          weight: FontWeight.w600,
                          color: active ? t.surface : t.muted,
                        ),
                      ),
                      if (tab.$4 != null) ...[
                        const SizedBox(width: 6),
                        StockPill(label: tab.$4!, color: tab.$5, bgColor: tab.$6),
                      ],
                    ],
                  ),
                ),
              ),
            );
          }).toList(),
        ),
      ),
    );
  }

  Widget _buildTabContent(
    StockTokens t, {
    required String companyId,
    required String staffId,
    required List<MaterialInventoryItem> items,
    required List<StockLedgerEntry> ledger,
    required List<Item> menuItems,
    required Map<String, List<VariantRecipe>> recipesByVariant,
    required bool isDemo,
  }) {
    switch (_tabIndex) {
      case 0:
        return ControlTowerTab(
          items: items,
          menuItems: menuItems,
          recipesByVariant: recipesByVariant,
          isDemoMode: isDemo,
          onJumpToTab: _selectTab,
          onInspectMaterial: (item) =>
              setState(() => _inspectedMatId = item.material.id),
          onQuickRestock: (item) {
            _grnPresetMatId = item.material.id;
            _selectTab(1);
          },
          onFixUnmappedRecipe: (variantId) {
            _recipePresetVariantId = variantId;
            _selectTab(2);
          },
          onAddMaterial: () => _openMaterialEditor(companyId),
          onEnableDemo: () =>
              ref.read(inventoryDemoProvider.notifier).enableDemo(companyId),
        );
      case 1:
        return GrnReorderTab(
          items: items,
          initialMaterialId: _grnPresetMatId,
          onPostGrn: ({
            required item,
            required packs,
            required pricePerPack,
            required supplier,
            required invoiceNo,
            required zone,
          }) =>
              _handlePostGrn(
                companyId,
                staffId,
                item: item,
                packs: packs,
                pricePerPack: pricePerPack,
                supplier: supplier,
                invoiceNo: invoiceNo,
                zone: zone,
              ),
        );
      case 2:
        return RecipesCogsTab(
          items: items,
          menuItems: menuItems,
          recipesByVariant: recipesByVariant,
          initialVariantId: _recipePresetVariantId,
          onUpsertLine: (line) async {
            if (!await ensureAccess(context, 'stk.recipe') || !mounted) return;
            try {
              if (isDemo) {
                ref.read(inventoryDemoProvider.notifier).upsertDemoRecipeLine(line);
              } else {
                await safeApiCall(
                  () => Backend.upsertRecipeLine(line.toJson()),
                  timeout: const Duration(seconds: 20),
                );
                _invalidateAll(companyId);
              }
              if (mounted) AppFeedback.toast(context, 'Recipe updated');
            } catch (e) {
              if (mounted) AppFeedback.toastError(context, e);
            }
          },
          onDeleteLine: (variantId, lineId) async {
            if (!await ensureAccess(context, 'stk.recipe') || !mounted) return;
            try {
              if (isDemo) {
                ref
                    .read(inventoryDemoProvider.notifier)
                    .deleteDemoRecipeLine(variantId, lineId);
              } else {
                await safeApiCall(
                  () => Backend.deleteRecipeLine(lineId),
                  timeout: const Duration(seconds: 20),
                );
                _invalidateAll(companyId);
              }
              if (mounted) AppFeedback.toast(context, 'Ingredient removed');
            } catch (e) {
              if (mounted) AppFeedback.toastError(context, e);
            }
          },
        );
      case 3:
        return WasteLossTab(
          items: items,
          ledgerEntries: ledger,
          initialMaterialId: _wastePresetMatId,
          onLogWaste: ({
            required item,
            required qty,
            required reason,
            required station,
            required note,
          }) =>
              _handleLogWaste(
                companyId,
                staffId,
                item: item,
                qty: qty,
                reason: reason,
                station: station,
                note: note,
              ),
        );
      case 4:
        return ShiftHandoverTab(
          items: items,
          onPostHandover: ({
            required station,
            required shiftLabel,
            required variances,
          }) =>
              _handlePostHandover(
                companyId,
                staffId,
                station: station,
                shiftLabel: shiftLabel,
                variances: variances,
              ),
        );
      case 5:
        return DayEndAuditTab(
          items: items,
          onReconcile: (variances) =>
              _handleDayEndReconcile(companyId, staffId, variances),
        );
      case 6:
      default:
        return StockLedgerTab(items: items, ledgerEntries: ledger);
    }
  }

  Widget _buildErrorCard(StockTokens t, String companyId, Object error) =>
      Container(
        padding: const EdgeInsets.all(24),
        decoration: t.cardDecoration(),
        child: Column(
          children: [
            Icon(Icons.cloud_off_rounded, size: 42, color: t.danger),
            const SizedBox(height: 12),
            Text('Unable to load live inventory', style: t.heading(18)),
            const SizedBox(height: 6),
            Text(
              '$error',
              textAlign: TextAlign.center,
              style: t.body(12.5, color: t.muted),
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              alignment: WrapAlignment.center,
              children: [
                StockButton(
                  label: 'Retry Live Sync',
                  icon: Icons.refresh_rounded,
                  onPressed: () => _invalidateAll(companyId),
                ),
                StockButton(
                  label: 'Load Interactive Cafe Demo',
                  icon: Icons.auto_awesome_rounded,
                  variant: StockButtonVariant.primary,
                  onPressed: () => ref
                      .read(inventoryDemoProvider.notifier)
                      .enableDemo(companyId),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _buildMobileBottomNav(StockTokens t) {
    const items = [
      (0, Icons.analytics_outlined, 'Control'),
      (1, Icons.move_to_inbox_rounded, 'Stock-In'),
      (2, Icons.coffee_outlined, 'Recipes'),
      (4, Icons.swap_horiz_rounded, 'Shift'),
      (5, Icons.visibility_off_outlined, 'Audit'),
    ];
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border)),
      ),
      padding: EdgeInsets.fromLTRB(
        8,
        6,
        8,
        6 + MediaQuery.paddingOf(context).bottom,
      ),
      child: Row(
        children: items.map((item) {
          final active = _tabIndex == item.$1;
          return Expanded(
            child: InkWell(
              onTap: () => _selectTab(item.$1),
              borderRadius: BorderRadius.circular(10),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(item.$2, size: 20, color: active ? t.brand : t.muted),
                    const SizedBox(height: 2),
                    Text(
                      item.$3,
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                      style: t.body(
                        10.5,
                        weight: FontWeight.w600,
                        color: active ? t.brand : t.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        }).toList(),
      ),
    );
  }
}
