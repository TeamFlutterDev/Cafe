import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:uuid/uuid.dart';
import '../../../../../core/widgets/window_class.dart';
import '../../../../../models/inventory_models.dart';
import '../../../../../models/models.dart';
import '../stock_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Tab 3: Unified Recipes & COGS Studio — shows Menu Recipe Coverage,
/// unmapped-variant leak alerts, COGS %, Gross Margin, Max Makeable Portions,
/// and live ingredient editing right inside Stock & Inventory.
class RecipesCogsTab extends StatefulWidget {
  const RecipesCogsTab({
    super.key,
    required this.items,
    required this.menuItems,
    required this.recipesByVariant,
    this.initialVariantId,
    required this.onUpsertLine,
    required this.onDeleteLine,
  });

  final List<MaterialInventoryItem> items;
  final List<Item> menuItems;
  final Map<String, List<VariantRecipe>> recipesByVariant;
  final String? initialVariantId;
  final Future<void> Function(VariantRecipe line) onUpsertLine;
  final Future<void> Function(String variantId, String lineId) onDeleteLine;

  @override
  State<RecipesCogsTab> createState() => _RecipesCogsTabState();
}

class _RecipesCogsTabState extends State<RecipesCogsTab> {
  String? _selectedVariantId;
  String _filter = 'all'; // all, unmapped, highcost
  String? _addMaterialId;
  final _addQtyCtrl = TextEditingController(text: '18');
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _selectedVariantId = widget.initialVariantId;
  }

  @override
  void didUpdateWidget(covariant RecipesCogsTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.initialVariantId != null &&
        widget.initialVariantId != oldWidget.initialVariantId) {
      _selectedVariantId = widget.initialVariantId;
    }
  }

  @override
  void dispose() {
    _addQtyCtrl.dispose();
    super.dispose();
  }

  List<({Item group, ItemVariant variant})> _allVariants() => [
    for (final g in widget.menuItems)
      for (final v in g.variants) (group: g, variant: v),
  ];

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isWide = context.isWideWindow;
    final all = _allVariants();
    final byMatId = {for (final item in widget.items) item.material.id: item};

    if (all.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(32),
        decoration: t.cardDecoration(),
        child: Center(
          child: Text(
            'No menu variants found yet. Create menu items in Item Variant or load the Demo Cafe.',
            style: t.body(13, color: t.muted),
          ),
        ),
      );
    }

    final mappedCount = all
        .where((e) => (widget.recipesByVariant[e.variant.id] ?? const []).isNotEmpty)
        .length;

    final filtered = all.where((e) {
      final lines = widget.recipesByVariant[e.variant.id] ?? const [];
      final metrics = InventoryMath.recipeMetrics(
        lines: lines,
        byMaterialId: byMatId,
      );
      final price = e.group.effectiveRateFor(e.variant);
      final pct = price > 0 ? (metrics.cogs / price) * 100 : 0;
      if (_filter == 'unmapped') return lines.isEmpty;
      if (_filter == 'highcost') return pct > 30;
      return true;
    }).toList();

    final selectedPair = all.firstWhere(
      (e) => e.variant.id == _selectedVariantId,
      orElse: () => filtered.isNotEmpty ? filtered.first : all.first,
    );

    final listCard = _buildVariantListCard(
      t,
      filtered,
      byMatId,
      mappedCount,
      all.length,
    );
    final editorCard = _buildEditorCard(t, selectedPair, byMatId);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        StockBanner(
          tone: StockBannerTone.info,
          message: Text.rich(
            TextSpan(
              style: t.body(12.5, color: t.ink),
              children: const [
                TextSpan(
                  text: 'Real-World Flow — Integrated Recipe & Margin Studio: ',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                TextSpan(
                  text:
                      'See Recipe Coverage across your entire menu, live Food Cost %, Gross Margin, and Max Makeable Portions limited by current stock.',
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        if (isWide)
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(flex: 9, child: listCard),
              const SizedBox(width: 16),
              Expanded(flex: 13, child: editorCard),
            ],
          )
        else ...[
          listCard,
          const SizedBox(height: 14),
          editorCard,
        ],
      ],
    );
  }

  Widget _buildVariantListCard(
    StockTokens t,
    List<({Item group, ItemVariant variant})> variants,
    Map<String, MaterialInventoryItem> byMatId,
    int mappedCount,
    int totalCount,
  ) {
    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: 'Menu Variants & Coverage',
            subtitle: '$mappedCount / $totalCount variants mapped',
            trailing: SizedBox(
              width: 165,
              child: DropdownButtonFormField<String>(
                initialValue: _filter,
                isDense: true,
                isExpanded: true,
                items: const [
                  DropdownMenuItem(value: 'all', child: Text('All Items')),
                  DropdownMenuItem(value: 'unmapped', child: Text('Missing Recipe ⚠️')),
                  DropdownMenuItem(value: 'highcost', child: Text('High Cost (>30%)')),
                ],
                onChanged: (v) => setState(() => _filter = v ?? 'all'),
                decoration: t.inputDecoration(),
              ),
            ),
          ),
          if (variants.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Center(
                child: Text('No items match this filter.', style: t.body(12.5, color: t.muted)),
              ),
            )
          else
            for (final pair in variants)
              _buildVariantTile(t, pair, byMatId),
        ],
      ),
    );
  }

  Widget _buildVariantTile(
    StockTokens t,
    ({Item group, ItemVariant variant}) pair,
    Map<String, MaterialInventoryItem> byMatId,
  ) {
    final lines = widget.recipesByVariant[pair.variant.id] ?? const [];
    final metrics = InventoryMath.recipeMetrics(
      lines: lines,
      byMaterialId: byMatId,
    );
    final price = pair.group.effectiveRateFor(pair.variant);
    final pct = price > 0 ? (metrics.cogs / price) * 100 : 0.0;
    final active = _selectedVariantId == pair.variant.id ||
        (_selectedVariantId == null && pair.variant.id == _allVariants().first.variant.id);

    final (badgeText, badgeColor, badgeBg) = lines.isEmpty
        ? ('NO RECIPE ⚠️', t.danger, t.dangerBg)
        : (
            '${pct.toStringAsFixed(1)}% COGS',
            pct > 35 ? t.danger : (pct > 28 ? t.warning : t.success),
            pct > 35 ? t.dangerBg : (pct > 28 ? t.warningBg : t.successBg),
          );

    return InkWell(
      onTap: () => setState(() => _selectedVariantId = pair.variant.id),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        decoration: BoxDecoration(
          color: active ? t.tint : Colors.transparent,
          border: Border(
            bottom: BorderSide(color: t.border),
            left: BorderSide(
              color: active ? t.brand : Colors.transparent,
              width: 3,
            ),
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    pair.variant.variantName,
                    style: t.body(13.5, weight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  MoneyText(
                    '${pair.group.itemName} • Sell ${fmtStockInr(price)} • Cost ₹${metrics.cogs.toStringAsFixed(1)}',
                    style: t.body(11.5, color: t.muted),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            StockPill(label: badgeText, color: badgeColor, bgColor: badgeBg),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorCard(
    StockTokens t,
    ({Item group, ItemVariant variant}) pair,
    Map<String, MaterialInventoryItem> byMatId,
  ) {
    final lines = widget.recipesByVariant[pair.variant.id] ?? const [];
    final metrics = InventoryMath.recipeMetrics(
      lines: lines,
      byMaterialId: byMatId,
    );
    final price = pair.group.effectiveRateFor(pair.variant);
    final pct = price > 0 ? (metrics.cogs / price) * 100 : 0.0;
    final margin = price - metrics.cogs;
    final addMatId = _addMaterialId ??
        (widget.items.isNotEmpty ? widget.items.first.material.id : null);

    return Container(
      decoration: t.cardDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          StockCardHeader(
            title: pair.variant.variantName,
            subtitle:
                '${pair.group.sectionLabel ?? pair.group.itemName} • Selling Price: ${fmtStockInr(price)}',
            trailing: StockPill(
              label: '${lines.length} Ingredients',
              color: lines.isEmpty ? t.danger : t.info,
              bgColor: lines.isEmpty ? t.dangerBg : t.infoBg,
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // 3 Stat Tiles: COGS, Margin, Max Makeable
                Row(
                  children: [
                    Expanded(
                      child: _statBox(
                        t,
                        'RECIPE COGS',
                        '₹${metrics.cogs.toStringAsFixed(2)}',
                        '${pct.toStringAsFixed(1)}% food cost',
                        t.ink,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _statBox(
                        t,
                        'GROSS MARGIN',
                        '₹${margin.toStringAsFixed(2)}',
                        'Per unit sold',
                        t.success,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _statBox(
                        t,
                        'MAX MAKEABLE',
                        '${metrics.maxServings} Portions',
                        'Limit: ${metrics.limiterName}',
                        t.brand,
                        tinted: true,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),

                if (lines.isEmpty)
                  StockBanner(
                    tone: StockBannerTone.danger,
                    message: Text(
                      'Stock Leak! Add ingredients below so selling ${pair.variant.variantName} automatically deducts inventory on KOT.',
                      style: t.body(12.5, weight: FontWeight.w600),
                    ),
                  )
                else
                  Container(
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: t.border),
                    ),
                    child: Column(
                      children: [
                        for (final line in lines)
                          _RecipeIngredientRow(
                            key: ValueKey(line.id),
                            line: line,
                            item: byMatId[line.rawMaterialId],
                            onUpdateQty: (q) => widget.onUpsertLine(
                              VariantRecipe(
                                id: line.id,
                                itemVariantId: line.itemVariantId,
                                rawMaterialId: line.rawMaterialId,
                                qtyPerUnit: q,
                              ),
                            ),
                            onDelete: () =>
                                widget.onDeleteLine(pair.variant.id, line.id),
                          ),
                      ],
                    ),
                  ),

                const SizedBox(height: 14),
                Divider(color: t.border, height: 1),
                const SizedBox(height: 14),

                // Add Ingredient Bar
                if (widget.items.isNotEmpty)
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 240,
                        child: DropdownButtonFormField<String>(
                          initialValue: addMatId,
                          isExpanded: true,
                          items: widget.items
                              .map(
                                (item) => DropdownMenuItem(
                                  value: item.material.id,
                                  child: Text(
                                    '${item.material.name} (${item.material.unit})',
                                    style: t.body(13),
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              )
                              .toList(),
                          onChanged: (v) => setState(() => _addMaterialId = v),
                          decoration: t.inputDecoration(label: 'Ingredient'),
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: TextField(
                          controller: _addQtyCtrl,
                          style: t.mono(13),
                          keyboardType: const TextInputType.numberWithOptions(
                            decimal: true,
                          ),
                          inputFormatters: [
                            FilteringTextInputFormatter.allow(
                              RegExp(r'^\d*\.?\d{0,3}'),
                            ),
                          ],
                          decoration: t.inputDecoration(
                            label: 'Qty / serve',
                            suffixText: addMatId != null
                                ? byMatId[addMatId]?.material.unit
                                : null,
                          ),
                        ),
                      ),
                      StockButton(
                        label: _saving ? 'Adding…' : '＋ Add Ingredient',
                        variant: StockButtonVariant.primary,
                        onPressed: _saving || addMatId == null
                            ? null
                            : () async {
                                final qty =
                                    double.tryParse(_addQtyCtrl.text.trim()) ??
                                    0;
                                if (qty <= 0) return;
                                setState(() => _saving = true);
                                try {
                                  final existing = lines
                                      .where((l) => l.rawMaterialId == addMatId)
                                      .firstOrNull;
                                  await widget.onUpsertLine(
                                    VariantRecipe(
                                      id: existing?.id ?? const Uuid().v4(),
                                      itemVariantId: pair.variant.id,
                                      rawMaterialId: addMatId,
                                      qtyPerUnit: qty,
                                    ),
                                  );
                                } finally {
                                  if (mounted) setState(() => _saving = false);
                                }
                              },
                      ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _statBox(
    StockTokens t,
    String label,
    String value,
    String sub,
    Color valColor, {
    bool tinted = false,
  }) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: tinted ? t.tint : t.elevated,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(
        color: tinted ? t.brand.withValues(alpha: 0.25) : t.border,
      ),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: t.body(
            10.5,
            weight: FontWeight.w700,
            color: tinted ? t.brandInk : t.muted,
          ),
        ),
        const SizedBox(height: 3),
        MoneyText(value, style: t.mono(17, weight: FontWeight.w700, color: valColor)),
        const SizedBox(height: 2),
        MoneyText(
          sub,
          style: t.body(11, color: t.muted),
          overflow: TextOverflow.ellipsis,
        ),
      ],
    ),
  );
}

class _RecipeIngredientRow extends StatefulWidget {
  const _RecipeIngredientRow({
    super.key,
    required this.line,
    required this.item,
    required this.onUpdateQty,
    required this.onDelete,
  });

  final VariantRecipe line;
  final MaterialInventoryItem? item;
  final Future<void> Function(double qty) onUpdateQty;
  final Future<void> Function() onDelete;

  @override
  State<_RecipeIngredientRow> createState() => _RecipeIngredientRowState();
}

class _RecipeIngredientRowState extends State<_RecipeIngredientRow> {
  late final TextEditingController _ctrl;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: fmtRawInputNum(widget.line.qtyPerUnit));
  }

  @override
  void didUpdateWidget(covariant _RecipeIngredientRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.line.qtyPerUnit != widget.line.qtyPerUnit) {
      _ctrl.text = fmtRawInputNum(widget.line.qtyPerUnit);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final mat = widget.item?.material;
    final lineCost = (mat?.costPerUnit ?? 0) * widget.line.qtyPerUnit;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Icon(
            categoryIcon(mat?.category ?? 'General'),
            size: 16,
            color: categoryColor(t, mat?.category ?? 'General'),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              mat?.name ?? 'Unknown Material',
              style: t.body(13, weight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 82,
            child: TextField(
              controller: _ctrl,
              enabled: !_busy,
              textAlign: TextAlign.right,
              style: t.mono(13, weight: FontWeight.w600),
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [
                FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,3}')),
              ],
              onSubmitted: _busy
                  ? null
                  : (v) async {
                      final q = double.tryParse(v.trim()) ?? 0;
                      if (q <= 0 || _busy) return;
                      setState(() => _busy = true);
                      try {
                        await widget.onUpdateQty(q);
                      } finally {
                        if (mounted) setState(() => _busy = false);
                      }
                    },
              decoration: t.inputDecoration(),
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 34,
            child: Text(mat?.unit ?? '', style: t.body(12, color: t.muted)),
          ),
          SizedBox(
            width: 68,
            child: MoneyText(
              '₹${lineCost.toStringAsFixed(2)}',
              textAlign: TextAlign.right,
              style: t.mono(12.5),
            ),
          ),
          const SizedBox(width: 8),
          StockButton(
            label: _busy ? 'Removing…' : 'Remove',
            compact: true,
            variant: StockButtonVariant.dangerSoft,
            onPressed: _busy
                ? null
                : () async {
                    setState(() => _busy = true);
                    try {
                      await widget.onDelete();
                    } finally {
                      if (mounted) setState(() => _busy = false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}
