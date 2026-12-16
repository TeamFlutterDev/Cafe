import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../admin/presentation/widgets/admin_ui.dart';
import '../print_layout_design.dart';
import '../print_models.dart';
import '../printing_providers.dart';
import 'layout_designer_widgets.dart';

List<T> _moveInList<T>(List<T> list, int index, int delta) {
  final next = index + delta;
  if (next < 0 || next >= list.length) return list;
  final copy = List<T>.of(list);
  final item = copy.removeAt(index);
  copy.insert(next, item);
  return copy;
}

Set<T> _toggleHidden<T>(Set<T> hidden, T id, bool visible) {
  final copy = Set<T>.of(hidden);
  if (visible) {
    copy.remove(id);
  } else {
    copy.add(id);
  }
  return copy;
}

/// Reorderable, self-aligning section list for customer bills.
class BillSectionsColumn extends StatelessWidget {
  const BillSectionsColumn({
    super.key,
    required this.flags,
    required this.identity,
    required this.footerController,
    required this.expandedSection,
    required this.onToggleExpand,
    required this.onChange,
  });

  final PrintFlags flags;
  final PrintIdentity identity;
  final TextEditingController footerController;
  final BillSectionId? expandedSection;
  final ValueChanged<BillSectionId> onToggleExpand;
  final ValueChanged<PrintFlags> onChange;

  BillLayoutDesign get _b => flags.design.bill;

  void _updateBill(BillLayoutDesign next) =>
      onChange(flags.copyWith(design: flags.design.copyWith(bill: next)));

  static const _meta = <BillSectionId, (String, String, String?)>{
    BillSectionId.brand: (
      '1. Store Header & Logo',
      'Logo alignment, restaurant name size & contact lines',
      null,
    ),
    BillSectionId.compliance: (
      '2. Tax & Licence Lines',
      'GSTIN & FSSAI alignment',
      null,
    ),
    BillSectionId.title: (
      '3. Document Title Bar',
      'TAX INVOICE / BILL OF SUPPLY banner & alignment',
      null,
    ),
    BillSectionId.meta: (
      '4. Bill No, Date, Table & Waiter',
      'Stacked, centered, or 2-column split',
      null,
    ),
    BillSectionId.items: (
      '5. Item-Wise Header & Values',
      'Align header columns (Item, Qty, Rate, Amt) & rows below',
      'Column Align',
    ),
    BillSectionId.totals: (
      '6. Totals & Tax Breakup',
      'CGST/SGST, Grand Total size & payment lines',
      null,
    ),
    BillSectionId.footer: (
      '7. UPI QR & Footer Note',
      'QR placement, thank-you text & bottom feed',
      null,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final order = _b.sectionOrder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < order.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _buildCard(context, order[i], i, order.length),
        ],
      ],
    );
  }

  Widget _buildCard(
    BuildContext context,
    BillSectionId id,
    int index,
    int total,
  ) {
    final (title, sub, badge) = _meta[id]!;
    return DesignerSectionCard(
      title: title,
      subtitle: sub,
      badge: badge,
      enabled: _b.isVisible(id),
      expanded: expandedSection == id,
      canMoveUp: index > 0,
      canMoveDown: index < total - 1,
      onToggleExpand: () => onToggleExpand(id),
      onToggleEnabled: (v) =>
          _updateBill(_b.copyWith(hiddenSections: _toggleHidden(_b.hiddenSections, id, v))),
      onMoveUp: () => _updateBill(_b.copyWith(sectionOrder: _moveInList(_b.sectionOrder, index, -1))),
      onMoveDown: () => _updateBill(_b.copyWith(sectionOrder: _moveInList(_b.sectionOrder, index, 1))),
      child: _bodyFor(context, id),
    );
  }

  Widget _bodyFor(BuildContext context, BillSectionId id) {
    final t = AdminTokens.of(context);
    final b = _b;
    return switch (id) {
      BillSectionId.brand => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Logo align',
                child: DesignerAlignSeg(
                  value: b.logoAlign,
                  onChanged: (a) => _updateBill(b.copyWith(logoAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Name align',
                child: DesignerAlignSeg(
                  value: b.nameAlign,
                  onChanged: (a) => _updateBill(b.copyWith(nameAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Name size',
                child: DesignerSeg<int>(
                  options: const [(1, '1x Normal'), (2, '2x Large')],
                  value: b.nameSize,
                  onChanged: (s) => _updateBill(b.copyWith(nameSize: s)),
                ),
              ),
              DesignerControl(
                label: 'Address & phone align',
                child: DesignerAlignSeg(
                  value: b.addressAlign,
                  onChanged: (a) => _updateBill(b.copyWith(addressAlign: a)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Logo',
            subtitle: 'Prints the restaurant mark at the top of bills',
            value: flags.showLogo,
            onChanged: (v) => onChange(flags.copyWith(showLogo: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Show phone number',
            value: b.showPhone,
            onChanged: (v) => _updateBill(b.copyWith(showPhone: v)),
          ),
        ],
      ),
      BillSectionId.compliance => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesignerControl(
            label: 'Alignment',
            child: DesignerAlignSeg(
              value: b.complianceAlign,
              onChanged: (a) => _updateBill(b.copyWith(complianceAlign: a)),
            ),
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'GSTIN',
            subtitle: 'Hidden automatically when the GST type is “No GST”',
            value: flags.showGstin,
            onChanged: (v) => onChange(flags.copyWith(showGstin: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'FSSAI licence no.',
            subtitle: 'Required on food bills in India',
            value: flags.showFssai,
            onChanged: (v) => onChange(flags.copyWith(showFssai: v)),
          ),
          const SizedBox(height: 10),
          Text(
            'FSSAI: ${identity.company.fssai ?? 'not set'}  ·  '
            'UPI: ${identity.company.upiId ?? 'not set'} '
            '(change in Settings → Tax & other settings)',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ],
      ),
      BillSectionId.title => Wrap(
        spacing: 14,
        runSpacing: 12,
        children: [
          DesignerControl(
            label: 'Title alignment',
            child: DesignerAlignSeg(
              value: b.titleAlign,
              onChanged: (a) => _updateBill(b.copyWith(titleAlign: a)),
            ),
          ),
          DesignerControl(
            label: 'Banner style',
            child: DesignerSeg<LayoutBannerStyle>(
              options: const [
                (LayoutBannerStyle.plain, 'Plain'),
                (LayoutBannerStyle.ruled, 'Dashed rules'),
                (LayoutBannerStyle.invert, 'Black bar'),
              ],
              value: b.titleStyle,
              onChanged: (s) => _updateBill(b.copyWith(titleStyle: s)),
            ),
          ),
        ],
      ),
      BillSectionId.meta => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesignerControl(
            label: 'Metadata alignment',
            child: DesignerSeg<MetaRowLayout>(
              options: const [
                (MetaRowLayout.split, 'Split L / R'),
                (MetaRowLayout.stacked, 'Left stacked'),
                (MetaRowLayout.center, 'Centered'),
              ],
              value: b.metaLayout,
              onChanged: (m) => _updateBill(b.copyWith(metaLayout: m)),
            ),
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Table & covers',
            value: flags.showTable,
            onChanged: (v) => onChange(flags.copyWith(showTable: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Waiter name',
            value: flags.showWaiter,
            onChanged: (v) => onChange(flags.copyWith(showWaiter: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Guests (pax)',
            value: flags.showPax,
            onChanged: (v) => onChange(flags.copyWith(showPax: v)),
          ),
        ],
      ),
      BillSectionId.items => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Item row design',
                child: DesignerSeg<BillItemRowMode>(
                  options: const [
                    (BillItemRowMode.tabular, 'Tabular columns'),
                    (BillItemRowMode.twoLine, '2-line (Qty×Rate below)'),
                  ],
                  value: b.itemRowMode,
                  onChanged: (m) => _updateBill(b.copyWith(itemRowMode: m)),
                ),
              ),
              DesignerControl(
                label: 'Header bar style',
                child: DesignerSeg<LayoutRuleStyle>(
                  options: const [
                    (LayoutRuleStyle.dash, '--- Rule'),
                    (LayoutRuleStyle.doubleRule, '=== Rule'),
                    (LayoutRuleStyle.invert, 'Black bar'),
                    (LayoutRuleStyle.none, 'None'),
                  ],
                  value: b.itemHeaderRule,
                  onChanged: (r) => _updateBill(b.copyWith(itemHeaderRule: r)),
                ),
              ),
              DesignerControl(
                label: 'Between items',
                child: DesignerSeg<LayoutDividerStyle>(
                  options: const [
                    (LayoutDividerStyle.none, 'Tight'),
                    (LayoutDividerStyle.dot, '··· Dot'),
                    (LayoutDividerStyle.dash, '--- Dash'),
                  ],
                  value: b.itemDivider,
                  onChanged: (d) => _updateBill(b.copyWith(itemDivider: d)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Show item-wise column header',
            subtitle: 'Aligns header labels directly above values below',
            value: b.showItemHeader,
            onChanged: (v) => _updateBill(b.copyWith(showItemHeader: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'HSN code per item',
            value: flags.showHsn,
            onChanged: (v) => onChange(flags.copyWith(showHsn: v)),
          ),
          const SizedBox(height: 12),
          DesignerColumnTable(
            rows: [
              DesignerColumnRow(
                keyId: 'bill_sno',
                title: 'S.No',
                config: b.colSno,
                onChanged: (c) => _updateBill(b.copyWith(colSno: c)),
              ),
              DesignerColumnRow(
                keyId: 'bill_name',
                title: 'Item Name',
                config: b.colName,
                toggleable: false,
                onChanged: (c) => _updateBill(b.copyWith(colName: c)),
              ),
              DesignerColumnRow(
                keyId: 'bill_qty',
                title: 'Qty',
                config: b.colQty,
                onChanged: (c) => _updateBill(b.copyWith(colQty: c)),
              ),
              DesignerColumnRow(
                keyId: 'bill_rate',
                title: 'Rate',
                config: b.colRate,
                onChanged: (c) => _updateBill(b.copyWith(colRate: c)),
              ),
              DesignerColumnRow(
                keyId: 'bill_amt',
                title: 'Amount',
                config: b.colAmt,
                toggleable: false,
                onChanged: (c) => _updateBill(b.copyWith(colAmt: c)),
              ),
            ],
          ),
        ],
      ),
      BillSectionId.totals => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Grand total size',
                child: DesignerSeg<int>(
                  options: const [(1, '1x Normal'), (2, '2x Large')],
                  value: b.totalSize,
                  onChanged: (s) => _updateBill(b.copyWith(totalSize: s)),
                ),
              ),
              DesignerControl(
                label: 'Grand total style',
                child: DesignerSeg<bool>(
                  options: const [(false, 'Bold text'), (true, 'Black bar')],
                  value: b.totalInvert,
                  onChanged: (inv) => _updateBill(b.copyWith(totalInvert: inv)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Tax breakup (CGST / SGST)',
            value: flags.showTaxBreakup,
            onChanged: (v) => onChange(flags.copyWith(showTaxBreakup: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Show paid & change lines',
            value: b.showPayment,
            onChanged: (v) => _updateBill(b.copyWith(showPayment: v)),
          ),
        ],
      ),
      BillSectionId.footer => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminSwitchTile(
            title: 'UPI QR with bill amount',
            subtitle: 'Customer scans and pays the exact amount',
            value: flags.showUpiQr,
            onChanged: (v) => onChange(flags.copyWith(showUpiQr: v)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'QR alignment',
                child: DesignerAlignSeg(
                  value: b.qrAlign,
                  onChanged: (a) => _updateBill(b.copyWith(qrAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Footer alignment',
                child: DesignerAlignSeg(
                  value: b.footerAlign,
                  onChanged: (a) => _updateBill(b.copyWith(footerAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Bottom feed',
                child: DesignerSeg<int>(
                  options: const [(0, '0'), (1, '1 line'), (2, '2 lines')],
                  value: b.feedLines,
                  onChanged: (f) => _updateBill(b.copyWith(feedLines: f)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminTextField(
            label: 'Footer text',
            controller: footerController,
            onChanged: (v) => onChange(flags.copyWith(footerText: v)),
          ),
        ],
      ),
    };
  }
}

/// Reorderable, self-aligning section list for kitchen KOT slips.
class KotSectionsColumn extends StatefulWidget {
  const KotSectionsColumn({
    super.key,
    required this.flags,
    required this.expandedSection,
    required this.onToggleExpand,
    required this.onChange,
  });

  final PrintFlags flags;
  final KotSectionId? expandedSection;
  final ValueChanged<KotSectionId> onToggleExpand;
  final ValueChanged<PrintFlags> onChange;

  @override
  State<KotSectionsColumn> createState() => _KotSectionsColumnState();
}

class _KotSectionsColumnState extends State<KotSectionsColumn> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _noteCtrl;

  KotLayoutDesign get _k => widget.flags.design.kot;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: _k.titleText);
    _noteCtrl = TextEditingController(text: _k.customNote);
  }

  @override
  void didUpdateWidget(covariant KotSectionsColumn oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_k.titleText != _titleCtrl.text) _titleCtrl.text = _k.titleText;
    if (_k.customNote != _noteCtrl.text) _noteCtrl.text = _k.customNote;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  void _updateKot(KotLayoutDesign next) => widget.onChange(
    widget.flags.copyWith(design: widget.flags.design.copyWith(kot: next)),
  );

  static const _meta = <KotSectionId, (String, String, String?)>{
    KotSectionId.banner: (
      '1. KOT Title & Number',
      'Banner style, KOT # alignment & order type badge',
      null,
    ),
    KotSectionId.table: (
      '2. Table & Cover Highlight',
      'Size, box/invert highlight & alignment for kitchen pass',
      'High Vis',
    ),
    KotSectionId.meta: (
      '3. Waiter, Time & Pax',
      'Header metadata layout before the item list',
      null,
    ),
    KotSectionId.items: (
      '4. Kitchen Item Header & Values',
      'Item-wise header bar, Qty/Item columns, alignment & notes',
      'Column Align',
    ),
    KotSectionId.footer: (
      '5. KOT Totals, Station & Tear Margin',
      'Item/Qty summary, station footer & feed space',
      null,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final order = _k.sectionOrder;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < order.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _buildCard(order[i], i, order.length),
        ],
      ],
    );
  }

  Widget _buildCard(KotSectionId id, int index, int total) {
    final (title, sub, badge) = _meta[id]!;
    return DesignerSectionCard(
      title: title,
      subtitle: sub,
      badge: badge,
      enabled: _k.isVisible(id),
      expanded: widget.expandedSection == id,
      canMoveUp: index > 0,
      canMoveDown: index < total - 1,
      onToggleExpand: () => widget.onToggleExpand(id),
      onToggleEnabled: (v) =>
          _updateKot(_k.copyWith(hiddenSections: _toggleHidden(_k.hiddenSections, id, v))),
      onMoveUp: () => _updateKot(_k.copyWith(sectionOrder: _moveInList(_k.sectionOrder, index, -1))),
      onMoveDown: () => _updateKot(_k.copyWith(sectionOrder: _moveInList(_k.sectionOrder, index, 1))),
      child: _bodyFor(id),
    );
  }

  Widget _bodyFor(KotSectionId id) {
    final f = widget.flags;
    final k = _k;
    return switch (id) {
      KotSectionId.banner => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminTextField(
            label: 'KOT header text',
            controller: _titleCtrl,
            compact: true,
            onChanged: (v) => _updateKot(k.copyWith(titleText: v)),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Title alignment',
                child: DesignerAlignSeg(
                  value: k.titleAlign,
                  onChanged: (a) => _updateKot(k.copyWith(titleAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Title style',
                child: DesignerSeg<LayoutBannerStyle>(
                  options: const [
                    (LayoutBannerStyle.plain, 'Plain'),
                    (LayoutBannerStyle.ruled, '=== Box'),
                    (LayoutBannerStyle.invert, 'Black bar'),
                  ],
                  value: k.titleStyle,
                  onChanged: (s) => _updateKot(k.copyWith(titleStyle: s)),
                ),
              ),
              DesignerControl(
                label: 'Title size',
                child: DesignerSeg<int>(
                  options: const [(1, '1x'), (2, '2x Big')],
                  value: k.titleSize,
                  onChanged: (s) => _updateKot(k.copyWith(titleSize: s)),
                ),
              ),
              DesignerControl(
                label: 'KOT # alignment',
                child: DesignerSeg<LinePlacement>(
                  options: const [
                    (LinePlacement.left, 'Left'),
                    (LinePlacement.center, 'Center'),
                    (LinePlacement.right, 'Right'),
                    (LinePlacement.split, 'Split L/R'),
                  ],
                  value: k.kotNoAlign,
                  onChanged: (p) => _updateKot(k.copyWith(kotNoAlign: p)),
                ),
              ),
              DesignerControl(
                label: 'KOT # size',
                child: DesignerSeg<int>(
                  options: const [(1, '1x'), (2, '2x Big')],
                  value: k.kotNoSize,
                  onChanged: (s) => _updateKot(k.copyWith(kotNoSize: s)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Show order type badge ([DINE-IN] / [TAKEAWAY])',
            value: k.showOrderType,
            onChanged: (v) => _updateKot(k.copyWith(showOrderType: v)),
          ),
        ],
      ),
      KotSectionId.table => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Table alignment',
                child: DesignerAlignSeg(
                  value: k.tableAlign,
                  onChanged: (a) => _updateKot(k.copyWith(tableAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Highlight box',
                child: DesignerSeg<KotTableBoxStyle>(
                  options: const [
                    (KotTableBoxStyle.plain, 'None'),
                    (KotTableBoxStyle.box, '=== Frame'),
                    (KotTableBoxStyle.invert, 'Black bar'),
                  ],
                  value: k.tableStyle,
                  onChanged: (s) => _updateKot(k.copyWith(tableStyle: s)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Big table number',
            value: f.kotBigTable,
            onChanged: (v) => widget.onChange(f.copyWith(kotBigTable: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Show cover label (e.g. T5 · Cover 1)',
            value: k.showCover,
            onChanged: (v) => _updateKot(k.copyWith(showCover: v)),
          ),
        ],
      ),
      KotSectionId.meta => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DesignerControl(
            label: 'Meta row layout',
            child: DesignerSeg<MetaRowLayout>(
              options: const [
                (MetaRowLayout.split, 'Split L / R'),
                (MetaRowLayout.stacked, 'Left stacked'),
                (MetaRowLayout.center, 'Centered'),
              ],
              value: k.metaLayout,
              onChanged: (m) => _updateKot(k.copyWith(metaLayout: m)),
            ),
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Waiter name & time',
            value: f.kotShowWaiter,
            onChanged: (v) => widget.onChange(f.copyWith(kotShowWaiter: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Order time',
            value: k.showTime,
            onChanged: (v) => _updateKot(k.copyWith(showTime: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Guests (pax)',
            value: k.showPax,
            onChanged: (v) => _updateKot(k.copyWith(showPax: v)),
          ),
        ],
      ),
      KotSectionId.items => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Column order',
                child: DesignerSeg<KotColPreset>(
                  options: const [
                    (KotColPreset.qtyItem, 'Qty | Item'),
                    (KotColPreset.itemQty, 'Item | Qty'),
                    (KotColPreset.snoItemQty, 'S.No | Item | Qty'),
                  ],
                  value: k.colPreset,
                  onChanged: (p) => _updateKot(
                    k.copyWith(
                      colPreset: p,
                      colSno: k.colSno.copyWith(enabled: p == KotColPreset.snoItemQty),
                    ),
                  ),
                ),
              ),
              DesignerControl(
                label: 'Header bar style',
                child: DesignerSeg<LayoutRuleStyle>(
                  options: const [
                    (LayoutRuleStyle.dash, '--- Rule'),
                    (LayoutRuleStyle.doubleRule, '=== Rule'),
                    (LayoutRuleStyle.invert, 'Black bar'),
                  ],
                  value: k.itemHeaderRule,
                  onChanged: (r) => _updateKot(k.copyWith(itemHeaderRule: r)),
                ),
              ),
              DesignerControl(
                label: 'Qty format',
                child: DesignerSeg<KotQtyFormat>(
                  options: const [
                    (KotQtyFormat.num, '2'),
                    (KotQtyFormat.xRight, '2x'),
                    (KotQtyFormat.xLeft, 'x2'),
                  ],
                  value: k.qtyFormat,
                  onChanged: (q) => _updateKot(k.copyWith(qtyFormat: q)),
                ),
              ),
              DesignerControl(
                label: 'Item font size',
                child: DesignerSeg<int>(
                  options: const [(1, '1x Compact'), (2, '2x Kitchen')],
                  value: k.itemSize,
                  onChanged: (s) => _updateKot(k.copyWith(itemSize: s)),
                ),
              ),
              DesignerControl(
                label: 'Between items',
                child: DesignerSeg<LayoutDividerStyle>(
                  options: const [
                    (LayoutDividerStyle.none, 'Tight'),
                    (LayoutDividerStyle.dot, '··· Dot'),
                    (LayoutDividerStyle.dash, '--- Dash'),
                  ],
                  value: k.itemDivider,
                  onChanged: (d) => _updateKot(k.copyWith(itemDivider: d)),
                ),
              ),
              DesignerControl(
                label: 'Note prefix',
                child: DesignerSeg<String>(
                  options: const [('>>', '>> note'), ('*', '* note'), ('NOTE:', 'NOTE:')],
                  value: k.notePrefix,
                  onChanged: (p) => _updateKot(k.copyWith(notePrefix: p)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Show item-wise header row',
            subtitle: 'Aligns column titles directly above kitchen items below',
            value: k.showItemHeader,
            onChanged: (v) => _updateKot(k.copyWith(showItemHeader: v)),
          ),
          const SizedBox(height: 12),
          DesignerColumnTable(
            rows: [
              if (k.colPreset == KotColPreset.snoItemQty)
                DesignerColumnRow(
                  keyId: 'kot_sno',
                  title: 'S.No',
                  config: k.colSno,
                  toggleable: false,
                  onChanged: (c) => _updateKot(k.copyWith(colSno: c)),
                ),
              if (k.colPreset == KotColPreset.qtyItem) ...[
                DesignerColumnRow(
                  keyId: 'kot_qty',
                  title: 'Qty',
                  config: k.colQty,
                  toggleable: false,
                  onChanged: (c) => _updateKot(k.copyWith(colQty: c)),
                ),
                DesignerColumnRow(
                  keyId: 'kot_name',
                  title: 'Item Name',
                  config: k.colName,
                  toggleable: false,
                  onChanged: (c) => _updateKot(k.copyWith(colName: c)),
                ),
              ] else ...[
                DesignerColumnRow(
                  keyId: 'kot_name',
                  title: 'Item Name',
                  config: k.colName,
                  toggleable: false,
                  onChanged: (c) => _updateKot(k.copyWith(colName: c)),
                ),
                DesignerColumnRow(
                  keyId: 'kot_qty',
                  title: 'Qty',
                  config: k.colQty,
                  toggleable: false,
                  onChanged: (c) => _updateKot(k.copyWith(colQty: c)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Use short kitchen names',
            subtitle: 'e.g. “M DOSA” instead of “Masala Dosa”',
            value: f.kotUseKitchenName,
            onChanged: (v) => widget.onChange(f.copyWith(kotUseKitchenName: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'UPPERCASE item names',
            value: k.uppercaseItems,
            onChanged: (v) => _updateKot(k.copyWith(uppercaseItems: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Bold item rows',
            value: k.itemBold,
            onChanged: (v) => _updateKot(k.copyWith(itemBold: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Group items by category',
            subtitle: 'Prints [ TIFFIN ], [ MEALS ] headers',
            value: k.groupByCategory,
            onChanged: (v) => _updateKot(k.copyWith(groupByCategory: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Item notes in bold',
            subtitle: '“less spicy”, “no onion”',
            value: f.kotNotesBold,
            onChanged: (v) => widget.onChange(f.copyWith(kotNotesBold: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Invert notes (black highlight)',
            value: k.notesInvert,
            onChanged: (v) => _updateKot(k.copyWith(notesInvert: v)),
          ),
        ],
      ),
      KotSectionId.footer => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 12,
            children: [
              DesignerControl(
                label: 'Summary alignment',
                child: DesignerSeg<LinePlacement>(
                  options: const [
                    (LinePlacement.split, 'Split L/R'),
                    (LinePlacement.left, 'Left'),
                    (LinePlacement.center, 'Center'),
                    (LinePlacement.right, 'Right'),
                  ],
                  value: k.summaryAlign,
                  onChanged: (s) => _updateKot(k.copyWith(summaryAlign: s)),
                ),
              ),
              DesignerControl(
                label: 'Station line align',
                child: DesignerAlignSeg(
                  value: k.stationAlign,
                  onChanged: (a) => _updateKot(k.copyWith(stationAlign: a)),
                ),
              ),
              DesignerControl(
                label: 'Bottom tear margin',
                child: DesignerSeg<int>(
                  options: const [(0, '0'), (1, '1 line'), (2, '2 lines')],
                  value: k.feedLines,
                  onChanged: (fl) => _updateKot(k.copyWith(feedLines: fl)),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Show total items & total qty',
            value: k.showSummary,
            onChanged: (v) => _updateKot(k.copyWith(showSummary: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Show kitchen station & part (e.g. Kitchen · 1 of 2)',
            value: k.showStation,
            onChanged: (v) => _updateKot(k.copyWith(showStation: v)),
          ),
          const SizedBox(height: 10),
          AdminTextField(
            label: 'Custom kitchen footer note',
            hint: 'Optional instruction (e.g. Serve hot)',
            controller: _noteCtrl,
            compact: true,
            onChanged: (v) => _updateKot(k.copyWith(customNote: v)),
          ),
        ],
      ),
    };
  }
}
