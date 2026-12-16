import 'package:flutter/material.dart';
import '../../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../../../../../models/models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 1: Control Tower — Perpetual inventory equation strip, 4 KPI cards,
/// unmapped-recipe leak banner, category/health/search filters, and visual
/// tank-level table with click-to-inspect drawer.
class ControlTowerTab extends StatefulWidget {
  const ControlTowerTab({
    super.key,
    required this.items,
    required this.menuItems,
    required this.recipesByVariant,
    required this.isDemoMode,
    required this.onJumpToTab,
    required this.onInspectMaterial,
    required this.onQuickRestock,
    required this.onFixUnmappedRecipe,
    required this.onAddMaterial,
    required this.onEnableDemo,
  });

  final List<MaterialInventoryItem> items;
  final List<Item> menuItems;
  final Map<String, List<VariantRecipe>> recipesByVariant;
  final bool isDemoMode;
  final void Function(int tabIndex) onJumpToTab;
  final void Function(MaterialInventoryItem item) onInspectMaterial;
  final void Function(MaterialInventoryItem item) onQuickRestock;
  final void Function(String variantId) onFixUnmappedRecipe;
  final VoidCallback onAddMaterial;
  final VoidCallback onEnableDemo;

  @override
  State<ControlTowerTab> createState() => _ControlTowerTabState();
}

class _ControlTowerTabState extends State<ControlTowerTab> {
  String _catFilter = 'All';
  String _healthFilter = 'all';
  String _searchQuery = '';
  bool _mobileFiltersExpanded = false;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final wc = context.windowClass;
    final isCompact = wc == WindowClass.compact;

    if (widget.items.isEmpty) {
      return _emptyState(t);
    }

    // Aggregate live ₹ totals across all tracked materials
    double openVal = 0, purVal = 0, kotVal = 0, wasteVal = 0, adjVal = 0, closeVal = 0;
    int lowCount = 0, critCount = 0;
    for (final item in widget.items) {
      final cost = item.material.costPerUnit;
      openVal += item.material.openingStock * cost;
      purVal += item.purchasedQty * cost;
      kotVal += item.kotConsumedQty * cost;
      wasteVal += item.wastedQty * cost;
      adjVal += item.adjustedQty * cost;
      closeVal += item.stockValue;
      if (item.health == StockHealth.critical) {
        critCount++;
        lowCount++;
      } else if (item.health == StockHealth.low) {
        lowCount++;
      }
    }

    final allVariants = [
      for (final g in widget.menuItems)
        for (final v in g.variants) v,
    ];
    final unmappedVariants = allVariants
        .where((v) => (widget.recipesByVariant[v.id] ?? const []).isEmpty)
        .toList();

    final categories = <String>{
      'All',
      for (final item in widget.items) item.material.category,
    }.toList();

    final filtered = widget.items.where((item) {
      if (_catFilter != 'All' && item.material.category != _catFilter) {
        return false;
      }
      if (_healthFilter == 'critical' && item.health != StockHealth.critical) {
        return false;
      }
      if (_healthFilter == 'low' && item.health == StockHealth.healthy) {
        return false;
      }
      if (_healthFilter == 'healthy' && item.health != StockHealth.healthy) {
        return false;
      }
      final q = _searchQuery.trim().toLowerCase();
      if (q.isNotEmpty) {
        final hay =
            '${item.material.name} ${item.material.storageZone} ${item.material.supplierName ?? ''} ${item.material.category}'
                .toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _FlowEquationStrip(
          openVal: openVal,
          purVal: purVal,
          kotVal: kotVal,
          wasteVal: wasteVal,
          adjVal: adjVal,
          closeVal: closeVal,
          materialCount: widget.items.length,
          onJumpToTab: widget.onJumpToTab,
        ),
        const SizedBox(height: 14),
        _KpiGrid(
          closeVal: closeVal,
          materialCount: widget.items.length,
          lowCount: lowCount,
          critCount: critCount,
          kotVal: kotVal,
          wasteVal: wasteVal,
          adjVal: adjVal,
          mappedVariants: allVariants.length - unmappedVariants.length,
          totalVariants: allVariants.length,
        ),
        if (unmappedVariants.isNotEmpty) ...[
          const SizedBox(height: 14),
          StockBanner(
            tone: StockBannerTone.warn,
            message: Text.rich(
              TextSpan(
                style: t.body(12.5, color: t.ink),
                children: [
                  const TextSpan(
                    text: 'Stock Leak Detected: ',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text:
                        '${unmappedVariants.first.variantName}'
                        '${unmappedVariants.length > 1 ? ' (+${unmappedVariants.length - 1} more)' : ''} '
                        'has no recipe mapped — POS sales deduct 0 stock!',
                  ),
                ],
              ),
            ),
            action: StockButton(
              label: 'Fix Recipe Now →',
              compact: true,
              variant: StockButtonVariant.primary,
              onPressed: () =>
                  widget.onFixUnmappedRecipe(unmappedVariants.first.id),
            ),
          ),
        ],
        const SizedBox(height: 14),
        Container(
          decoration: t.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Toolbar: category chips + health dropdown + search
              if (isCompact) ...[
                Builder(
                  builder: (context) {
                    final activeCount =
                        (_catFilter != 'All' ? 1 : 0) +
                        (_healthFilter != 'all' ? 1 : 0);
                    return Container(
                      padding: const EdgeInsets.all(11),
                      decoration: BoxDecoration(
                        color: t.elevated,
                        borderRadius: const BorderRadius.vertical(
                          top: Radius.circular(18),
                        ),
                        border: Border(bottom: BorderSide(color: t.border)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  textCapitalization:
                                      TextCapitalization.sentences,
                                  inputFormatters: const [
                                    FirstLetterCapsFormatter(),
                                  ],
                                  onChanged: (v) =>
                                      setState(() => _searchQuery = v),
                                  style: t.body(12.5),
                                  decoration: t.inputDecoration(
                                    hint: 'Search milk, beans, zone…',
                                    prefixIcon: Icon(
                                      Icons.search_rounded,
                                      size: 17,
                                      color: t.muted,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: 8),
                              InkWell(
                                onTap: () => setState(
                                  () => _mobileFiltersExpanded =
                                      !_mobileFiltersExpanded,
                                ),
                                borderRadius: BorderRadius.circular(10),
                                child: Container(
                                  height: 40,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                  ),
                                  decoration: BoxDecoration(
                                    color:
                                        _mobileFiltersExpanded ||
                                            activeCount > 0
                                        ? t.brandSoft
                                        : t.surface,
                                    borderRadius: BorderRadius.circular(10),
                                    border: Border.all(
                                      color:
                                          _mobileFiltersExpanded ||
                                              activeCount > 0
                                          ? t.brand
                                          : t.border,
                                    ),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Icon(
                                        Icons.tune_rounded,
                                        size: 16,
                                        color:
                                            _mobileFiltersExpanded ||
                                                activeCount > 0
                                            ? t.brand
                                            : t.ink,
                                      ),
                                      const SizedBox(width: 4),
                                      Text(
                                        activeCount > 0
                                            ? 'Filters ($activeCount)'
                                            : 'Filters',
                                        style: t.body(
                                          12,
                                          weight: FontWeight.w700,
                                          color:
                                              _mobileFiltersExpanded ||
                                                  activeCount > 0
                                              ? t.brandInk
                                              : t.ink,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                          if (_mobileFiltersExpanded) ...[
                            const SizedBox(height: 9),
                            SingleChildScrollView(
                              scrollDirection: Axis.horizontal,
                              child: Row(
                                children: categories.map((c) {
                                  final active = _catFilter == c;
                                  return Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: ChoiceChip(
                                      label: Text(c),
                                      selected: active,
                                      showCheckmark: false,
                                      visualDensity: VisualDensity.compact,
                                      selectedColor: t.brand,
                                      backgroundColor: t.surface,
                                      labelStyle: t.body(
                                        11.5,
                                        weight: FontWeight.w600,
                                        color: active ? t.onBrand : t.muted,
                                      ),
                                      side: BorderSide(
                                        color: active ? t.brand : t.border,
                                      ),
                                      shape: const StadiumBorder(),
                                      onSelected: (_) =>
                                          setState(() => _catFilter = c),
                                    ),
                                  );
                                }).toList(),
                              ),
                            ),
                            const SizedBox(height: 8),
                            DropdownButtonFormField<String>(
                              initialValue: _healthFilter,
                              isDense: true,
                              isExpanded: true,
                              items: const [
                                DropdownMenuItem(
                                  value: 'all',
                                  child: Text('All Health States'),
                                ),
                                DropdownMenuItem(
                                  value: 'critical',
                                  child: Text('Critical (< 1.5d)'),
                                ),
                                DropdownMenuItem(
                                  value: 'low',
                                  child: Text('At / Below Reorder'),
                                ),
                                DropdownMenuItem(
                                  value: 'healthy',
                                  child: Text('Healthy'),
                                ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _healthFilter = v ?? 'all'),
                              decoration: t.inputDecoration(),
                            ),
                          ],
                        ],
                      ),
                    );
                  },
                ),
              ] else
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: t.elevated,
                  borderRadius: const BorderRadius.vertical(top: Radius.circular(18)),
                  border: Border(bottom: BorderSide(color: t.border)),
                ),
                child: Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: categories.map((c) {
                        final active = _catFilter == c;
                        return ChoiceChip(
                          label: Text(c),
                          selected: active,
                          showCheckmark: false,
                          selectedColor: t.brand,
                          backgroundColor: t.surface,
                          labelStyle: t.body(
                            11.5,
                            weight: FontWeight.w600,
                            color: active ? t.onBrand : t.muted,
                          ),
                          side: BorderSide(color: active ? t.brand : t.border),
                          shape: const StadiumBorder(),
                          onSelected: (_) => setState(() => _catFilter = c),
                        );
                      }).toList(),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        SizedBox(
                          width: 175,
                          child: DropdownButtonFormField<String>(
                            initialValue: _healthFilter,
                            isDense: true,
                            isExpanded: true,
                            items: const [
                              DropdownMenuItem(value: 'all', child: Text('All Health States')),
                              DropdownMenuItem(value: 'critical', child: Text('Critical (< 1.5d)')),
                              DropdownMenuItem(value: 'low', child: Text('At / Below Reorder')),
                              DropdownMenuItem(value: 'healthy', child: Text('Healthy')),
                            ],
                            onChanged: (v) =>
                                setState(() => _healthFilter = v ?? 'all'),
                            decoration: t.inputDecoration(),
                          ),
                        ),
                        SizedBox(
                          width: isCompact ? double.infinity : 220,
                          child: TextField(
                            textCapitalization: TextCapitalization.sentences,
                            inputFormatters: const [FirstLetterCapsFormatter()],
                            onChanged: (v) => setState(() => _searchQuery = v),
                            style: t.body(12.5),
                            decoration: t.inputDecoration(
                              hint: 'Search milk, beans, zone…',
                              prefixIcon: Icon(
                                Icons.search_rounded,
                                size: 17,
                                color: t.muted,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (filtered.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(28),
                  child: Center(
                    child: Text(
                      'No materials match this filter.',
                      style: t.body(13, color: t.muted),
                    ),
                  ),
                )
              else if (isCompact)
                _buildCompactList(t, filtered)
              else
                _buildDesktopTable(t, filtered),
            ],
          ),
        ),
      ],
    );
  }

  Widget _emptyState(StockTokens t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 48),
    decoration: t.cardDecoration(),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 64,
          height: 64,
          decoration: BoxDecoration(
            color: t.brandSoft,
            borderRadius: BorderRadius.circular(18),
          ),
          child: Icon(Icons.inventory_2_rounded, size: 32, color: t.brand),
        ),
        const SizedBox(height: 16),
        Text('No raw materials tracked yet', style: t.heading(20)),
        const SizedBox(height: 6),
        Text(
          'Add your first cafe ingredient with dual-unit pack conversions, or load the interactive Specialty Cafe Demo to preview the full 7-stage stock workflow.',
          textAlign: TextAlign.center,
          style: t.body(13, color: t.muted),
        ),
        const SizedBox(height: 20),
        Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children: [
            StockButton(
              label: 'Add First Material',
              icon: Icons.add_rounded,
              variant: StockButtonVariant.primary,
              onPressed: widget.onAddMaterial,
            ),
            StockButton(
              label: 'Load Interactive Cafe Demo',
              icon: Icons.auto_awesome_rounded,
              onPressed: widget.onEnableDemo,
            ),
          ],
        ),
      ],
    ),
  );

  Widget _buildDesktopTable(StockTokens t, List<MaterialInventoryItem> rows) {
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: ConstrainedBox(
          constraints: BoxConstraints(minWidth: constraints.maxWidth),
          child: DataTable(
            showCheckboxColumn: false,
            columnSpacing: 16,
            horizontalMargin: 16,
            headingRowHeight: 42,
            dataRowMinHeight: 62,
            dataRowMaxHeight: 70,
            headingRowColor: WidgetStateProperty.all(t.elevated),
            dividerThickness: 0.7,
            columns: [
              DataColumn(label: _th(t, 'RAW MATERIAL & ZONE')),
              DataColumn(label: _th(t, 'RUNWAY & STOCK LEVEL')),
              DataColumn(label: _th(t, 'DAILY BURN')),
              DataColumn(label: _th(t, 'DAYS LEFT')),
              DataColumn(label: _th(t, 'AVG COST')),
              DataColumn(label: _th(t, 'VALUE')),
              DataColumn(label: _th(t, 'QUICK ACTIONS'), numeric: true),
            ],
            rows: rows.map((item) {
              final m = item.material;
              final (pillLbl, pillColor, pillBg) = _healthPill(t, item);
              return DataRow(
                onSelectChanged: (_) => widget.onInspectMaterial(item),
                cells: [
                  DataCell(
                    SizedBox(
                      width: 215,
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: categoryColor(
                                t,
                                m.category,
                              ).withValues(alpha: 0.14),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Icon(
                              categoryIcon(m.category),
                              size: 18,
                              color: categoryColor(t, m.category),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  m.name,
                                  style: t.body(13, weight: FontWeight.w700),
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  '${m.storageZone}${m.supplierName != null ? ' • ${m.supplierName}' : ''}',
                                  style: t.body(11, color: t.muted),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    SizedBox(
                      width: 168,
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(
                                '${fmtStockNum(item.currentStock)} ${m.unit}',
                                style: t.mono(12, weight: FontWeight.w700),
                              ),
                              const SizedBox(width: 6),
                              Flexible(
                                child: Text(
                                  '${item.packEquivalent.toStringAsFixed(1)} × ${m.packUnit}',
                                  style: t.body(10.5, color: t.muted),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          StockTankBar(
                            current: item.currentStock,
                            reorder: m.reorderLevel,
                            par: m.effectiveParLevel,
                            health: item.health,
                          ),
                        ],
                      ),
                    ),
                  ),
                  DataCell(
                    Text(
                      item.dailyBurnRate > 0
                          ? '${fmtStockNum(item.dailyBurnRate)} ${m.unit}/d'
                          : '—',
                      style: t.mono(12),
                    ),
                  ),
                  DataCell(
                    StockPill(label: pillLbl, color: pillColor, bgColor: pillBg),
                  ),
                  DataCell(
                    MoneyText(
                      '₹${m.costPerUnit.toStringAsFixed(m.costPerUnit < 1 ? 2 : 1)}/${m.unit}',
                      style: t.mono(12),
                    ),
                  ),
                  DataCell(
                    MoneyText(
                      fmtStockInr(item.stockValue),
                      style: t.mono(12.5, weight: FontWeight.w700),
                    ),
                  ),
                  DataCell(
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        StockButton(
                          label: 'Inspect',
                          compact: true,
                          onPressed: () => widget.onInspectMaterial(item),
                        ),
                        const SizedBox(width: 6),
                        StockButton(
                          label: '+ Stock',
                          compact: true,
                          variant: StockButtonVariant.primary,
                          onPressed: () => widget.onQuickRestock(item),
                        ),
                      ],
                    ),
                  ),
                ],
              );
            }).toList(),
          ),
        ),
      ),
    );
  }

  Widget _buildCompactList(StockTokens t, List<MaterialInventoryItem> rows) {
    return Column(
      children: rows.map((item) {
        final m = item.material;
        final (pillLbl, pillColor, pillBg) = _healthPill(t, item);
        return InkWell(
          onTap: () => widget.onInspectMaterial(item),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      categoryIcon(m.category),
                      size: 18,
                      color: categoryColor(t, m.category),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        m.name,
                        style: t.body(13.5, weight: FontWeight.w700),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StockPill(label: pillLbl, color: pillColor, bgColor: pillBg),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        '${fmtStockNum(item.currentStock)} ${m.unit} (${item.packEquivalent.toStringAsFixed(1)} × ${m.packUnit})',
                        style: t.mono(12, weight: FontWeight.w600),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    MoneyText(
                      fmtStockInr(item.stockValue),
                      style: t.mono(12.5, weight: FontWeight.w700),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                StockTankBar(
                  current: item.currentStock,
                  reorder: m.reorderLevel,
                  par: m.effectiveParLevel,
                  health: item.health,
                ),
                const SizedBox(height: 8),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Expanded(
                      child: Text(
                        m.storageZone,
                        style: t.body(11, color: t.muted),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    const SizedBox(width: 8),
                    StockButton(
                      label: '+ Stock',
                      compact: true,
                      variant: StockButtonVariant.primary,
                      onPressed: () => widget.onQuickRestock(item),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      }).toList(),
    );
  }

  Text _th(StockTokens t, String label) =>
      Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted));

  (String, Color, Color) _healthPill(StockTokens t, MaterialInventoryItem item) {
    final label = item.dailyBurnRate > 0
        ? '${item.daysLeft.toStringAsFixed(1)}d left'
        : (item.health == StockHealth.healthy ? 'OK' : 'Reorder');
    return switch (item.health) {
      StockHealth.critical => (label, t.danger, t.dangerBg),
      StockHealth.low => (label, t.warning, t.warningBg),
      StockHealth.healthy => (label, t.success, t.successBg),
    };
  }
}

class _FlowEquationStrip extends StatelessWidget {
  const _FlowEquationStrip({
    required this.openVal,
    required this.purVal,
    required this.kotVal,
    required this.wasteVal,
    required this.adjVal,
    required this.closeVal,
    required this.materialCount,
    required this.onJumpToTab,
  });

  final double openVal;
  final double purVal;
  final double kotVal;
  final double wasteVal;
  final double adjVal;
  final double closeVal;
  final int materialCount;
  final void Function(int) onJumpToTab;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isWide = context.isWideWindow;
    final isCompact = context.isCompactWindow;

    final nodes = [
      _FlowNode(
        label: 'OPENING STOCK',
        value: fmtStockInr(openVal),
        sub: 'Start of cycle',
        color: t.ink,
        onTap: () => onJumpToTab(6),
      ),
      _FlowNode(
        label: 'GRN STOCK-IN',
        value: '+${fmtStockInr(purVal)}',
        sub: 'Vendor invoices',
        color: t.success,
        onTap: () => onJumpToTab(1),
      ),
      _FlowNode(
        label: 'POS KOT BURN',
        value: '−${fmtStockInr(kotVal)}',
        sub: 'Recipe × Sales',
        color: t.info,
        onTap: () => onJumpToTab(2),
      ),
      _FlowNode(
        label: 'LOGGED WASTE',
        value: '−${fmtStockInr(wasteVal)}',
        sub: 'Spoil / Spill / Meal',
        color: t.warning,
        onTap: () => onJumpToTab(3),
      ),
      _FlowNode(
        label: 'NET VARIANCE',
        value: '${adjVal >= 0 ? '+' : '−'}${fmtStockInr(adjVal.abs())}',
        sub: 'Shift & Day Audit',
        color: t.danger,
        onTap: () => onJumpToTab(4),
      ),
      _FlowNode(
        label: 'LIVE CLOSING VALUE',
        value: fmtStockInr(closeVal),
        sub: '$materialCount Active Materials',
        color: t.brand,
        highlighted: true,
        onTap: () => onJumpToTab(5),
      ),
    ];

    const ops = ['+', '−', '−', '±', '='];

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 4,
            alignment: WrapAlignment.spaceBetween,
            children: [
              MoneyText(
                "⚡ LIVE PERPETUAL INVENTORY FLOW (IN ₹ VALUE)",
                style: t.body(11, weight: FontWeight.w700, color: t.muted),
              ),
              Text(
                'Click any stage to jump straight to that operation',
                style: t.body(11.5, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (isWide)
            Row(
              children: [
                for (var i = 0; i < nodes.length; i++) ...[
                  Expanded(flex: i == 5 ? 12 : 10, child: nodes[i]),
                  if (i < ops.length)
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 5),
                      child: Text(
                        ops[i],
                        style: t.heading(18, color: t.subtle),
                      ),
                    ),
                ],
              ],
            )
          else if (isCompact)
            SizedBox(
              height: 82,
              child: ListView(
                scrollDirection: Axis.horizontal,
                children: [
                  for (var i = 0; i < nodes.length; i++) ...[
                    SizedBox(width: 146, child: nodes[i]),
                    if (i < ops.length)
                      Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          child: Text(
                            ops[i],
                            style: t.heading(16, color: t.subtle),
                          ),
                        ),
                      ),
                  ],
                ],
              ),
            )
          else
            GridView.count(
              crossAxisCount: 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 8,
              mainAxisSpacing: 8,
              childAspectRatio: 2.05,
              children: nodes,
            ),
        ],
      ),
    );
  }
}

class _FlowNode extends StatelessWidget {
  const _FlowNode({
    required this.label,
    required this.value,
    required this.sub,
    required this.color,
    required this.onTap,
    this.highlighted = false,
  });

  final String label;
  final String value;
  final String sub;
  final Color color;
  final VoidCallback onTap;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: highlighted ? t.tint : t.elevated,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: highlighted ? t.brand.withValues(alpha: 0.45) : t.border,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              label,
              style: t.body(
                10,
                weight: FontWeight.w700,
                color: highlighted ? t.brandInk : t.muted,
              ),
              overflow: TextOverflow.ellipsis,
            ),
            const SizedBox(height: 2),
            MoneyText(value, style: t.mono(16, weight: FontWeight.w700, color: color), fit: true),
            MoneyText(
              sub,
              style: t.body(10.5, color: t.subtle),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.closeVal,
    required this.materialCount,
    required this.lowCount,
    required this.critCount,
    required this.kotVal,
    required this.wasteVal,
    required this.adjVal,
    required this.mappedVariants,
    required this.totalVariants,
  });

  final double closeVal;
  final int materialCount;
  final int lowCount;
  final int critCount;
  final double kotVal;
  final double wasteVal;
  final double adjVal;
  final int mappedVariants;
  final int totalVariants;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final wc = context.windowClass;
    final cols = wc.index >= WindowClass.expanded.index
        ? 4
        : (wc == WindowClass.medium ? 2 : 1);

    final shrinkPct = ((wasteVal + adjVal.abs()) / (kotVal > 0 ? kotVal : 1) * 100);
    final cogsPct = kotVal > 0 ? ((kotVal / 18400) * 100).clamp(0, 99) : 0.0;

    final cards = [
      _KpiCard(
        label: 'Total Stock Valuation',
        value: fmtStockInr(closeVal),
        icon: Icons.diamond_outlined,
        iconBg: t.brandSoft,
        iconColor: t.brand,
        pillText: 'Live',
        pillColor: t.success,
        pillBg: t.successBg,
        foot: 'Across $materialCount ingredients',
      ),
      _KpiCard(
        label: 'Reorder & Stockout Risk',
        value: '$lowCount Items',
        valueColor: lowCount > 0 ? t.danger : t.success,
        icon: Icons.warning_amber_rounded,
        iconBg: t.dangerBg,
        iconColor: t.danger,
        pillText: '$critCount Critical (<1.5d)',
        pillColor: t.danger,
        pillBg: t.dangerBg,
        foot: 'Tap to generate GRN',
      ),
      _KpiCard(
        label: 'Recipe COGS % (Cycle)',
        value: '${cogsPct.toStringAsFixed(1)}%',
        icon: Icons.coffee_rounded,
        iconBg: t.infoBg,
        iconColor: t.info,
        pillText: 'Target < 28%',
        pillColor: t.info,
        pillBg: t.infoBg,
        foot: '$mappedVariants/$totalVariants recipes mapped',
      ),
      _KpiCard(
        label: 'Waste & Variance Ratio',
        value: '${shrinkPct.toStringAsFixed(1)}%',
        icon: Icons.scale_rounded,
        iconBg: t.warningBg,
        iconColor: t.warning,
        pillText: '${fmtStockInr(wasteVal)} Waste',
        pillColor: t.warning,
        pillBg: t.warningBg,
        foot: '${fmtStockInr(adjVal.abs())} Shrinkage',
      ),
    ];

    if (cols == 4) {
      return IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < cards.length; i++) ...[
              Expanded(child: cards[i]),
              if (i < cards.length - 1) const SizedBox(width: 12),
            ],
          ],
        ),
      );
    }
    if (cols == 2) {
      return Column(
        children: [
          Row(children: [Expanded(child: cards[0]), const SizedBox(width: 10), Expanded(child: cards[1])]),
          const SizedBox(height: 10),
          Row(children: [Expanded(child: cards[2]), const SizedBox(width: 10), Expanded(child: cards[3])]),
        ],
      );
    }
    if (wc == WindowClass.compact) {
      return SizedBox(
        height: 176,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: cards.length,
          separatorBuilder: (_, _) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: 248, child: cards[i]),
        ),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < cards.length; i++) ...[
          cards[i],
          if (i < cards.length - 1) const SizedBox(height: 10),
        ],
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    this.valueColor,
    required this.icon,
    required this.iconBg,
    required this.iconColor,
    required this.pillText,
    required this.pillColor,
    required this.pillBg,
    required this.foot,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final IconData icon;
  final Color iconBg;
  final Color iconColor;
  final String pillText;
  final Color pillColor;
  final Color pillBg;
  final String foot;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  label,
                  style: t.body(11.5, weight: FontWeight.w600, color: t.muted),
                ),
              ),
              Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(9),
                ),
                child: Icon(icon, size: 16, color: iconColor),
              ),
            ],
          ),
          const SizedBox(height: 6),
          MoneyText(value, style: t.heading(24, color: valueColor ?? t.ink), fit: true),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              StockPill(label: pillText, color: pillColor, bgColor: pillBg),
              MoneyText(foot, style: t.body(11.5, color: t.muted)),
            ],
          ),
        ],
      ),
    );
  }
}
