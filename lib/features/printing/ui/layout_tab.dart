import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/company_settings.dart';
import '../../admin/presentation/widgets/admin_ui.dart';
import '../print_models.dart';
import '../print_prefs.dart';
import '../printing_providers.dart';
import '../receipt_doc.dart';
import '../receipt_layouts.dart';
import '../sample_receipts.dart';
import 'receipt_preview.dart';
import '../../../core/access/access_guard.dart';

enum _PreviewKind { bill, unpaid, reprint, kot, cancel }

/// Tab ④ — what is printed on bills and KOTs, with a live preview (locked
/// preview: settings_config ④).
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
  _PreviewKind _view = _PreviewKind.bill;
  GstType? _gst;
  int _paperMm = 80;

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
      await PrintPrefs.setShowLogo(widget.companyId, _f.showLogo);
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

    final controls = _controls(t, identity);
    final preview = _previewCard(t, identity);
    return LayoutBuilder(
      builder: (context, c) => c.maxWidth >= 1000
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: controls),
                const SizedBox(width: 20),
                SizedBox(width: 420, child: preview),
              ],
            )
          : Column(children: [preview, const SizedBox(height: 16), controls]),
    );
  }

  Widget _controls(AdminTokens t, PrintIdentity identity) {
    final f = _f;
    Widget sw(String title, bool value, ValueChanged<bool> on, {String? sub}) =>
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: AdminSwitchTile(
            title: title,
            subtitle: sub,
            value: value,
            onChanged: on,
          ),
        );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Bill print', style: adminHeadingStyle(t)),
              const SizedBox(height: 4),
              Text(
                'Turn lines on or off — the sample on the right updates.',
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
              const SizedBox(height: 12),
              sw('Logo', f.showLogo, (v) => _set(f.copyWith(showLogo: v)),
                  sub: 'Prints the restaurant mark at the top of bills'),
              sw('GSTIN', f.showGstin, (v) => _set(f.copyWith(showGstin: v)),
                  sub: 'Hidden automatically when the GST type is “No GST”'),
              sw('FSSAI licence no.', f.showFssai, (v) => _set(f.copyWith(showFssai: v)),
                  sub: 'Required on food bills in India'),
              sw('HSN code per item', f.showHsn, (v) => _set(f.copyWith(showHsn: v))),
              sw('Table & covers', f.showTable, (v) => _set(f.copyWith(showTable: v))),
              sw('Waiter name', f.showWaiter, (v) => _set(f.copyWith(showWaiter: v))),
              sw('Guests (pax)', f.showPax, (v) => _set(f.copyWith(showPax: v))),
              sw('Tax breakup (CGST / SGST)', f.showTaxBreakup,
                  (v) => _set(f.copyWith(showTaxBreakup: v))),
              sw('UPI QR with bill amount', f.showUpiQr,
                  (v) => _set(f.copyWith(showUpiQr: v)),
                  sub: 'Customer scans and pays the exact amount'),
              const SizedBox(height: 6),
              AdminTextField(
                label: 'Footer text',
                controller: _footer,
                onChanged: (v) => _set(f.copyWith(footerText: v)),
              ),
              const SizedBox(height: 10),
              Text(
                'FSSAI: ${identity.company.fssai ?? 'not set'}  ·  '
                'UPI: ${identity.company.upiId ?? 'not set'}\n'
                'Change these in Settings → Tax & other settings.',
                style: GoogleFonts.inter(fontSize: 12, color: t.muted, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AdminCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('KOT print', style: adminHeadingStyle(t)),
              const SizedBox(height: 12),
              sw('Big table number', f.kotBigTable, (v) => _set(f.copyWith(kotBigTable: v))),
              sw('Waiter name & time', f.kotShowWaiter, (v) => _set(f.copyWith(kotShowWaiter: v))),
              sw('Item notes in bold', f.kotNotesBold, (v) => _set(f.copyWith(kotNotesBold: v)),
                  sub: '“less spicy”, “no onion”'),
              sw('Use short kitchen names', f.kotUseKitchenName,
                  (v) => _set(f.copyWith(kotUseKitchenName: v)),
                  sub: 'e.g. “M DOSA” instead of “Masala Dosa”'),
            ],
          ),
        ),
        const SizedBox(height: 16),
        AdminCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('When to print', style: adminHeadingStyle(t)),
              const SizedBox(height: 12),
              sw('Print KOT automatically on Send', f.autoPrintKot,
                  (v) => _set(f.copyWith(autoPrintKot: v)),
                  sub: 'Needs a default KOT printer under KOT routing'),
              sw('Print CANCEL slip in the kitchen', f.printCancelSlip,
                  (v) => _set(f.copyWith(printCancelSlip: v)),
                  sub: 'When sent items are reduced or removed'),
              const Padding(
                padding: EdgeInsets.only(bottom: 6),
                child: AdminSwitchTile(
                  title: 'Mark reprints “DUPLICATE”',
                  subtitle: 'Always on — required for audit',
                  value: true,
                  onChanged: _noop,
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(child: _copies(t, 'Bill copies', f.copiesBill,
                      (v) => _set(f.copyWith(copiesBill: v)))),
                  const SizedBox(width: 12),
                  Expanded(child: _copies(t, 'KOT copies', f.copiesKot,
                      (v) => _set(f.copyWith(copiesKot: v)))),
                ],
              ),
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: AdminButton(
                  label: 'Save layout',
                  primary: true,
                  loading: _saving,
                  onPressed: (_dirty && !_saving) ? _save : null,
                ),
              ),
            ],
          ),
        ),
      ],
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
            children: [
              Text('Paper:', style: adminLabelStyle(t)),
              for (final mm in [80, 58])
                ChoiceChip(
                  label: Text('$mm mm'),
                  selected: _paperMm == mm,
                  onSelected: (_) => setState(() => _paperMm = mm),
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
                : 'Shown like the kitchen sees it. Sample items only.',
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
