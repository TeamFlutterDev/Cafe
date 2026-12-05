import 'package:flutter/material.dart';
import '../../../../../core/widgets/window_class.dart';
import '../stock_style.dart';

/// Tab 8: Real Flow Blueprint — 7-stage closed-loop F&B architecture + fixes for
/// the legacy stock flow bugs + interactive simulation controls.
class FlowBlueprintTab extends StatelessWidget {
  const FlowBlueprintTab({
    super.key,
    required this.isDemoMode,
    required this.onToggleDemo,
    required this.onSimSale,
    required this.onSimVoid,
    required this.onOpenControlTower,
  });

  final bool isDemoMode;
  final VoidCallback onToggleDemo;
  final VoidCallback onSimSale;
  final VoidCallback onSimVoid;
  final VoidCallback onOpenControlTower;

  @override
  Widget build(BuildContext context) {
    final t = StockTokens.of(context);
    final isWide = context.isWideWindow;

    const stages = [
      (
        '1',
        'Dual-Unit Master',
        'Buy in Packs (1 L / 1 kg / Tray), convert automatically to Base (ml / g / pcs) with Par & Reorder levels.',
      ),
      (
        '2',
        'Stock-In (GRN)',
        'Receive Vendor Bills. Logs +qty, updates Weighted Avg Cost & tracks perishable expiry dates.',
      ),
      (
        '3',
        'Prep & Recipes',
        'Map every selling variant. Enforce 100% Menu Coverage, COGS % and Max Makeable Portions.',
      ),
      (
        '4',
        'POS KOT & Voids',
        'KOT insert deducts -recipe×qty. Cancelled KOT before prep triggers +void_reversal automatically.',
      ),
      (
        '5',
        'Waste & Staff Meal',
        'Tagged -qty for spoiled milk, spills, remakes, or staff meals — keeps wastage separate from theft.',
      ),
      (
        '6',
        'Station Handover',
        'Multi-item shift sheet. Posts ONLY Actual − Expected net variance (never double-deducts KOTs).',
      ),
      (
        '7',
        'Blind Audit & PO',
        'Blind shelf count locks daily shrinkage, calculates Days-of-Runway & triggers fast Supplier GRNs.',
      ),
    ];

    final cards = [
      (
        'FIXED • CRITICAL MATH',
        'No Double-Deduction on Shift Handover',
        t.danger,
        t.dangerBg,
        'Previously shift_handover_screen.dart sent -(start - end) even though trg_deduct_stock already deducted KOT sales — subtracting everything twice.',
        'Posts ONLY variance = actualClosing − expectedClosing where expected = start + restocks − kot − waste.',
      ),
      (
        'ADDED • CORE FLOW',
        'Dedicated Purchase / Stock-In (GRN) Flow',
        t.success,
        t.successBg,
        'Previously there was zero UI to receive supplier deliveries, forcing managers to overwrite opening_stock or fake count discrepancies.',
        'Dedicated Stock-In (GRN) screen with Vendor, Invoice #, Dual-Unit Pack conversion & Moving Weighted Avg Cost.',
      ),
      (
        'FIXED • COUNTING & RESET',
        'Blind Day-End Count & Clean State Reset',
        t.warning,
        t.warningBg,
        'Previously day_end_count_screen.dart pre-filled actual counts with theoretical and trapped users on _SummaryView via Navigator.maybePop.',
        'Blind Mode hides theoretical until counted, tracks ₹ variance loss, and cleanly starts a fresh cycle.',
      ),
      (
        'ADDED • LEAK & VOID',
        'KOT Void Reversals & Recipe Leak Alerts',
        t.info,
        t.infoBg,
        'Cancelled KOTs never returned stock, and recipes were hidden in Item Variant with no warning when menu items lacked recipes.',
        'Added void_reversal SQL trigger + unified Recipes & COGS Studio with live leak alerts.',
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Interactive Sandbox Controls
        Container(
          padding: const EdgeInsets.all(16),
          decoration: t.cardDecoration(color: t.tint, borderColor: t.brand.withValues(alpha: 0.3)),
          child: Wrap(
            spacing: 12,
            runSpacing: 10,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    isDemoMode
                        ? 'Interactive Cafe Demo Sandbox: ACTIVE'
                        : 'Connected to Live Backend Database',
                    style: t.body(14, weight: FontWeight.w700, color: t.brandInk),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    isDemoMode
                        ? 'Test KOT auto-deductions, void reversals, GRNs & blind counts safely in memory.'
                        : 'Switch to Demo Cafe anytime to test every stage with pre-populated specialty cafe data.',
                    style: t.body(12, color: t.muted),
                  ),
                ],
              ),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  StockButton(
                    label: isDemoMode
                        ? 'Switch to Live DB'
                        : 'Load Interactive Cafe Demo',
                    icon: Icons.auto_awesome_rounded,
                    onPressed: onToggleDemo,
                  ),
                  if (isDemoMode) ...[
                    StockButton(
                      label: '☕ Sim Sale: 5× Cappuccino',
                      variant: StockButtonVariant.emerald,
                      onPressed: onSimSale,
                    ),
                    StockButton(
                      label: '↩ Sim KOT Void',
                      variant: StockButtonVariant.dangerSoft,
                      onPressed: onSimVoid,
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 7-Stage Pipeline
        Container(
          decoration: t.cardDecoration(),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              StockCardHeader(
                title: 'How Real Cafe & Restaurant Inventory Works (7-Stage Closed Loop)',
                subtitle:
                    'Every rupee of raw material tracked from Vendor Invoice → Bar/Kitchen → Customer Bill → Day Close',
                trailing: StockButton(
                  label: 'Open Control Tower →',
                  compact: true,
                  variant: StockButtonVariant.primary,
                  onPressed: onOpenControlTower,
                ),
              ),
              Padding(
                padding: const EdgeInsets.all(16),
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      for (final st in stages)
                        Container(
                          width: 175,
                          margin: const EdgeInsets.only(right: 10),
                          padding: const EdgeInsets.all(13),
                          decoration: BoxDecoration(
                            color: t.elevated,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: t.border),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: t.brand,
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: Center(
                                  child: Text(
                                    st.$1,
                                    style: t.body(
                                      11.5,
                                      weight: FontWeight.w800,
                                      color: t.onBrand,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(st.$2, style: t.body(13, weight: FontWeight.w700)),
                              const SizedBox(height: 4),
                              Text(
                                st.$3,
                                style: t.body(11.5, color: t.muted),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),

        // 2x2 Architecture Fix Cards
        if (isWide)
          Column(
            children: [
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _bugCard(t, cards[0])),
                    const SizedBox(width: 14),
                    Expanded(child: _bugCard(t, cards[1])),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: _bugCard(t, cards[2])),
                    const SizedBox(width: 14),
                    Expanded(child: _bugCard(t, cards[3])),
                  ],
                ),
              ),
            ],
          )
        else
          for (final c in cards) ...[
            _bugCard(t, c),
            const SizedBox(height: 12),
          ],
      ],
    );
  }

  Widget _bugCard(
    StockTokens t,
    (String tag, String title, Color c, Color bg, String oldIssue, String fix) d,
  ) => Container(
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: t.surface,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: t.border),
      boxShadow: [
        BoxShadow(
          color: Colors.black.withValues(alpha: t.isDark ? 0.25 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ],
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        StockPill(label: d.$1, color: d.$3, bgColor: d.$4),
        const SizedBox(height: 10),
        Text(d.$2, style: t.body(15, weight: FontWeight.w700)),
        const SizedBox(height: 6),
        Text(d.$5, style: t.body(12.5, color: t.muted)),
        const SizedBox(height: 10),
        Divider(color: t.border, height: 1),
        const SizedBox(height: 10),
        Text(
          'Fix: ${d.$6}',
          style: t.body(12, weight: FontWeight.w600, color: t.success),
        ),
      ],
    ),
  );
}
