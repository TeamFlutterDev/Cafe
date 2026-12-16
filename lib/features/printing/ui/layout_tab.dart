import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/company_settings.dart';
import '../../admin/presentation/widgets/admin_ui.dart';
import '../print_layout_design.dart';
import '../print_models.dart';
import '../print_prefs.dart';
import '../printing_providers.dart';
import '../receipt_doc.dart';
import '../receipt_layouts.dart';
import '../sample_receipts.dart';
import 'layout_designer_widgets.dart';
import 'layout_sections.dart';
import 'receipt_preview.dart';

enum _DesignerMode { bill, kot, rules }

enum _PreviewKind { bill, unpaid, reprint, kot, cancel }

/// Tab ④ — self-aligned Bill & Kitchen KOT layout designer with live preview.
class LayoutTab extends ConsumerStatefulWidget {
  const LayoutTab({super.key, required this.companyId});

  final String companyId;

  @override
  ConsumerState<LayoutTab> createState() => _LayoutTabState();
}

class _LayoutTabState extends ConsumerState<LayoutTab> {
  PrintFlags? _flags;
  final _footer = TextEditingController();
  bool _dirty = false;
  bool _saving = false;
  _DesignerMode _mode = _DesignerMode.bill;
  _PreviewKind _view = _PreviewKind.bill;
  GstType? _gst;
  int _paperMm = 80;
  BillSectionId? _expandedBill = BillSectionId.items;
  KotSectionId? _expandedKot = KotSectionId.items;

  @override
  void dispose() {
    _footer.dispose();
    super.dispose();
  }

  PrintFlags get _f => _flags ?? const PrintFlags();

  void _set(PrintFlags next) => setState(() {
    _flags = next;
    _dirty = true;
  });

  Future<void> _save() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'prn.layout') || !mounted) return;
      await safeApiCall(
        () => Backend.savePrintConfig({
          'company_id': widget.companyId,
          ..._f.toJson(),
        }),
        timeout: const Duration(seconds: 20),
      );
      await Future.wait([
        PrintPrefs.setShowLogo(widget.companyId, _f.showLogo),
        PrintPrefs.setLayoutDesign(widget.companyId, _f.design),
      ]);
      ref.invalidate(printSetupProvider(widget.companyId));
      if (mounted) {
        setState(() => _dirty = false);
        AppFeedback.success(context, 'Print layout saved');
      }
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  void _switchMode(_DesignerMode next) {
    setState(() {
      _mode = next;
      if (next == _DesignerMode.kot &&
          !(_view == _PreviewKind.kot || _view == _PreviewKind.cancel)) {
        _view = _PreviewKind.kot;
      } else if (next == _DesignerMode.bill &&
          (_view == _PreviewKind.kot || _view == _PreviewKind.cancel)) {
        _view = _PreviewKind.bill;
      }
    });
  }

  void _resetDefaults() {
    setState(() {
      _flags = const PrintFlags();
      _footer.text = _flags!.footerText;
      _dirty = true;
    });
  }

  ReceiptDoc _previewDoc(PrintIdentity identity) {
    final gst = _gst ?? identity.gstType;
    return switch (_view) {
      _PreviewKind.bill => buildBillReceipt(
        sampleBill(company: identity.company, gstType: gst),
        _f,
      ),
      _PreviewKind.unpaid => buildBillReceipt(
        sampleBill(company: identity.company, gstType: gst, isPaid: false),
        _f,
      ),
      _PreviewKind.reprint => buildBillReceipt(
        sampleBill(company: identity.company, gstType: gst, isDuplicate: true),
        _f,
      ),
      _PreviewKind.kot => buildKotSlip(sampleKot(), _f),
      _PreviewKind.cancel => buildKotSlip(sampleKot(cancel: true), _f),
    };
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final setupAsync = ref.watch(printSetupProvider(widget.companyId));
    final identityAsync = ref.watch(printIdentityProvider(widget.companyId));
    if (setupAsync.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (setupAsync.hasError) {
      return AdminCard(
        child: Text(
          'Couldn’t load printing settings. Check the connection and refresh.',
          style: GoogleFonts.inter(color: t.muted),
        ),
      );
    }
    if (_flags == null) {
      _flags = setupAsync.value!.flags;
      _footer.text = _flags!.footerText;
    }
    final identity =
        identityAsync.value ??
        const PrintIdentity(company: PrintCompany(), gstType: GstType.regular);

    final designer = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _designerBar(t),
        const SizedBox(height: 16),
        switch (_mode) {
          _DesignerMode.bill => BillSectionsColumn(
            flags: _f,
            identity: identity,
            footerController: _footer,
            expandedSection: _expandedBill,
            onToggleExpand: (id) => setState(
              () => _expandedBill = _expandedBill == id ? null : id,
            ),
            onChange: _set,
          ),
          _DesignerMode.kot => KotSectionsColumn(
            flags: _f,
            expandedSection: _expandedKot,
            onToggleExpand: (id) => setState(
              () => _expandedKot = _expandedKot == id ? null : id,
            ),
            onChange: _set,
          ),
          _DesignerMode.rules => _rulesCard(t),
        },
        const SizedBox(height: 16),
        Row(
          mainAxisAlignment: MainAxisAlignment.end,
          children: [
            AdminButton(
              label: 'Reset defaults',
              icon: Icons.restart_alt_rounded,
              onPressed: _saving ? null : _resetDefaults,
            ),
            const SizedBox(width: 10),
            AdminButton(
              label: 'Save layout',
              primary: true,
              loading: _saving,
              onPressed: (_dirty && !_saving) ? _save : null,
            ),
          ],
        ),
      ],
    );

    final preview = _previewCard(t, identity);
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 1000
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: designer),
                const SizedBox(width: 20),
                SizedBox(width: 420, child: preview),
              ],
            )
          : Column(children: [preview, const SizedBox(height: 16), designer]),
    );
  }

  Widget _designerBar(AdminTokens t) {
    return AdminCard(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      child: Wrap(
        spacing: 12,
        runSpacing: 12,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          DesignerSeg<_DesignerMode>(
            options: const [
              (_DesignerMode.bill, 'Bill Layout'),
              (_DesignerMode.kot, 'Kitchen KOT'),
              (_DesignerMode.rules, 'Print Rules'),
            ],
            value: _mode,
            onChanged: _switchMode,
          ),
          if (_mode == _DesignerMode.bill)
            _presetMenu<BillLayoutPreset>(
              t,
              hint: 'Apply Bill preset…',
              items: const [
                (BillLayoutPreset.tabularGst, 'Tabular GST (Header + columns)'),
                (BillLayoutPreset.classicTwoLine, 'Classic 2-Line (Qty×Rate below)'),
                (BillLayoutPreset.boldHeaderBar, 'Bold Inverted Header + S.No'),
              ],
              onPick: (p) => _set(
                _f.copyWith(
                  design: _f.design.copyWith(bill: _f.design.bill.applyPreset(p)),
                ),
              ),
            )
          else if (_mode == _DesignerMode.kot)
            _presetMenu<KotLayoutPreset>(
              t,
              hint: 'Apply KOT preset…',
              items: const [
                (KotLayoutPreset.kitchenTable, 'Kitchen Table (Item | Qty)'),
                (KotLayoutPreset.passStyle, 'Pass Style (S.No | Dish | Qty)'),
                (KotLayoutPreset.compactLeft, 'Compact Left (58mm friendly)'),
              ],
              onPick: (p) => _set(
                _f.copyWith(
                  design: _f.design.copyWith(kot: _f.design.kot.applyPreset(p)),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _presetMenu<T>(
    AdminTokens t, {
    required String hint,
    required List<(T, String)> items,
    required ValueChanged<T> onPick,
  }) => SizedBox(
    width: 260,
    child: DropdownButtonFormField<T>(
      initialValue: null,
      isExpanded: true,
      decoration: adminInputDecoration(t, hint: hint, compact: true),
      items: [
        for (final (value, label) in items)
          DropdownMenuItem<T>(
            value: value,
            child: Text(label, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (v) {
        if (v != null) onPick(v);
      },
    ),
  );

  Widget _rulesCard(AdminTokens t) {
    final f = _f;
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('When to print & copies', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          AdminSwitchTile(
            title: 'Print KOT automatically on Send',
            subtitle: 'Needs a default KOT printer under KOT routing',
            value: f.autoPrintKot,
            onChanged: (v) => _set(f.copyWith(autoPrintKot: v)),
          ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Print CANCEL slip in the kitchen',
            subtitle: 'When sent items are reduced or removed',
            value: f.printCancelSlip,
            onChanged: (v) => _set(f.copyWith(printCancelSlip: v)),
          ),
          const SizedBox(height: 6),
          const AdminSwitchTile(
            title: 'Mark reprints “DUPLICATE”',
            subtitle: 'Always on — required for audit',
            value: true,
            onChanged: _noop,
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _copies(
                  t,
                  'Bill copies',
                  f.copiesBill,
                  (v) => _set(f.copyWith(copiesBill: v)),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _copies(
                  t,
                  'KOT copies',
                  f.copiesKot,
                  (v) => _set(f.copyWith(copiesKot: v)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static void _noop(bool _) {}

  Widget _copies(AdminTokens t, String label, int value, ValueChanged<int> on) =>
      AdminField(
        label: label,
        child: DropdownButtonFormField<int>(
          key: ValueKey('$label-$value'),
          initialValue: value.clamp(1, 3),
          decoration: adminInputDecoration(t),
          items: [
            for (final n in [1, 2, 3])
              DropdownMenuItem(value: n, child: Text('$n')),
          ],
          onChanged: (v) => on(v ?? 1),
        ),
      );

  Widget _previewCard(AdminTokens t, PrintIdentity identity) {
    final isBill = switch (_view) {
      _PreviewKind.bill || _PreviewKind.unpaid || _PreviewKind.reprint => true,
      _ => false,
    };
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (k, label) in const [
                (_PreviewKind.bill, 'Bill'),
                (_PreviewKind.unpaid, 'Print bill only'),
                (_PreviewKind.reprint, 'Reprint'),
                (_PreviewKind.kot, 'KOT'),
                (_PreviewKind.cancel, 'CANCEL slip'),
              ])
                ChoiceChip(
                  label: Text(label),
                  selected: _view == k,
                  onSelected: (_) => setState(() => _view = k),
                ),
            ],
          ),
          if (isBill) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text('GST type:', style: adminLabelStyle(t)),
                for (final g in GstType.values)
                  ChoiceChip(
                    label: Text(switch (g) {
                      GstType.regular => 'Regular',
                      GstType.composition => 'Composition',
                      GstType.none => 'No GST',
                    }),
                    selected: (_gst ?? identity.gstType) == g,
                    onSelected: (_) => setState(() => _gst = g),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Paper:', style: adminLabelStyle(t)),
              for (final mm in [80, 58])
                ChoiceChip(
                  label: Text('$mm mm'),
                  selected: _paperMm == mm,
                  onSelected: (_) => setState(() => _paperMm = mm),
                ),
              const SizedBox(width: 6),
              Text(
                '${paperColumns(_paperMm)} cols',
                style: GoogleFonts.jetBrainsMono(fontSize: 11.5, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.symmetric(vertical: 20),
            decoration: BoxDecoration(
              color: t.subtle,
              borderRadius: BorderRadius.circular(14),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Center(
                child: ReceiptPreview(
                  doc: _previewDoc(identity),
                  paperMm: _paperMm,
                ),
              ),
            ),
          ),
          const SizedBox(height: 10),
          Text(
            isBill
                ? switch (_gst ?? identity.gstType) {
                    GstType.regular =>
                      'Regular GST: “Tax Invoice” with CGST + SGST.',
                    GstType.composition =>
                      'Composition: “Bill of Supply”, no GST added, the '
                          'required line is printed.',
                    GstType.none => 'No GST: plain bill, no GSTIN or tax.',
                  }
                : 'Kitchen KOT preview with aligned item header and values.',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
          if (isBill && identity.company.upiId == null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'No UPI ID is set, so no QR prints. Add it in Settings → Tax & '
                'other settings.',
                style: GoogleFonts.inter(fontSize: 12, color: t.accentText),
              ),
            ),
        ],
      ),
    );
  }
}
