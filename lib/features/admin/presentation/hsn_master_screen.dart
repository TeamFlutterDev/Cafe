import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/backend/backend.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';
import 'widgets/hsn_form_dialog.dart';

/// Codes most cafes start with. Rates should be confirmed by an accountant.
const _starterCodes = [
  ('996331', 'Restaurant food service', 5.0),
  ('996332', 'Cafe hot beverages and bakery', 5.0),
  ('210690', 'Specialty cold beverages', 18.0),
];

typedef HsnRows = Future<List<Map<String, dynamic>>> Function(String companyId);

/// HSN / GST codes that item groups and variants use for tax.
class HsnMasterScreen extends ConsumerStatefulWidget {
  const HsnMasterScreen({
    super.key,
    required this.companyId,
    this.loadHsns,
    this.loadItems,
    this.saveHsn,
  });

  final String companyId;

  /// Test seams; the app uses [Backend].
  final HsnRows? loadHsns;
  final HsnRows? loadItems;
  final HsnSaver? saveHsn;

  @override
  ConsumerState<HsnMasterScreen> createState() => _HsnMasterScreenState();
}

class _HsnMasterScreenState extends ConsumerState<HsnMasterScreen> {
  List<Map<String, dynamic>> _hsns = const [];
  Map<String, int> _usage = const {};
  String _query = '';
  bool _loading = true;
  bool _adding = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        (widget.loadHsns ?? Backend.getCompanyHsns)(widget.companyId),
        (widget.loadItems ?? Backend.getItemGroups)(widget.companyId),
      ]).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        _hsns = results[0];
        _usage = _countUsage(results[1]);
        _loading = false;
      });
    } on Exception catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$e';
      });
    }
  }

  /// How many item groups and selling items point at each code.
  Map<String, int> _countUsage(List<Map<String, dynamic>> items) {
    final counts = <String, int>{};
    void count(Object? id) {
      if (id is String) counts[id] = (counts[id] ?? 0) + 1;
    }

    for (final item in items) {
      count(item['hsn_id']);
      for (final variant in (item['item_variant'] as List? ?? const [])) {
        if (variant is Map) count(variant['hsn_id']);
      }
    }
    return counts;
  }

  Future<void> _openForm([Map<String, dynamic>? existing]) async {
    final saved = await showHsnDialog(
      context,
      companyId: widget.companyId,
      others: _hsns,
      existing: existing,
      save: widget.saveHsn,
    );
    if (saved != null && mounted) await _load();
  }

  Future<void> _addStarterCodes() async {
    setState(() => _adding = true);
    try {
      for (final (code, description, rate) in _starterCodes) {
        await (widget.saveHsn ?? Backend.saveCompanyHsn)(
          buildHsnRow(
            companyId: widget.companyId,
            code: code,
            description: description,
            rate: rate,
          ),
        ).timeout(const Duration(seconds: 15));
      }
    } on Exception catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not save: $e')));
      }
    }
    if (!mounted) return;
    setState(() => _adding = false);
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final canEdit = ref.watch(currentAccessProvider).can('itm.edit');
    final query = _query.trim().toLowerCase();
    final rows = [
      for (final h in _hsns)
        if ('${h['hsn_code']} ${h['description'] ?? ''}'.toLowerCase().contains(
          query,
        ))
          h,
    ];

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          AdminPageHeader(
            title: 'HSN / GST',
            subtitle: 'Tax codes that item groups and variants use.',
            actions: [
              if (canEdit)
                AdminButton(
                  label: 'Add HSN code',
                  icon: Icons.add_rounded,
                  primary: true,
                  onPressed: _loading || _error != null ? null : _openForm,
                ),
            ],
          ),
          const SizedBox(height: 20),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(40),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_error case final error?)
            AdminCard(
              child: Column(
                children: [
                  Text('Could not load HSN codes: $error'),
                  const SizedBox(height: 12),
                  AdminButton(label: 'Retry', onPressed: _load),
                ],
              ),
            )
          else if (_hsns.isEmpty)
            _emptyCard(t, canEdit)
          else
            AdminCard(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  TextField(
                    onChanged: (v) => setState(() => _query = v),
                    decoration: adminInputDecoration(
                      t,
                      hint: 'Search code or description',
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (rows.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(
                        'No HSN codes match your search',
                        style: GoogleFonts.inter(color: t.muted),
                      ),
                    ),
                  for (final h in rows) _row(t, h, canEdit),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _emptyCard(AdminTokens t, bool canEdit) => AdminCard(
    child: Column(
      children: [
        Text('No HSN codes yet', style: adminHeadingStyle(t)),
        const SizedBox(height: 6),
        Text(
          'Items are billed without GST until you add one.',
          style: GoogleFonts.inter(fontSize: 13, color: t.muted),
        ),
        if (canEdit) ...[
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              AdminButton(
                label: 'Add common cafe codes',
                primary: true,
                loading: _adding,
                onPressed: _addStarterCodes,
              ),
              AdminButton(label: 'Add manually', onPressed: _openForm),
            ],
          ),
        ],
      ],
    ),
  );

  Widget _row(AdminTokens t, Map<String, dynamic> h, bool canEdit) {
    final rate = h['gst_rate'] as num? ?? 0;
    final active = h['is_active'] as bool? ?? true;
    final description = (h['description'] as String? ?? '').trim();
    final used = _usage[h['id']] ?? 0;
    // Its own Material, so the tap ripple is not hidden by the card colour.
    return Material(
      type: MaterialType.transparency,
      child: ListTile(
        onTap: canEdit ? () => _openForm(h) : null,
        contentPadding: const EdgeInsets.symmetric(horizontal: 8),
        title: Text(
          '${h['hsn_code']}${description.isEmpty ? '' : '  ·  $description'}',
          style: GoogleFonts.inter(
            fontSize: 14,
            fontWeight: FontWeight.w600,
            color: active ? t.text : t.muted,
          ),
        ),
        subtitle: Text(
          'CGST ${formatRate(rate / 2)}% + SGST ${formatRate(rate / 2)}%  ·  '
          '$used ${used == 1 ? 'item' : 'items'}${active ? '' : '  ·  Off'}',
          style: GoogleFonts.inter(fontSize: 12, color: t.muted),
        ),
        trailing: Text(
          '${formatRate(rate)}% GST',
          style: GoogleFonts.spaceGrotesk(
            fontSize: 15,
            fontWeight: FontWeight.w700,
            color: active ? t.text : t.muted,
          ),
        ),
      ),
    );
  }
}
