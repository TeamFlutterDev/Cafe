import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../admin/presentation/widgets/admin_ui.dart';
import '../kot_routing.dart';
import '../print_models.dart';
import '../printing_providers.dart';
import '../receipt_layouts.dart';
import '../../../core/access/access_guard.dart';

/// Tab ③ — where KOTs print (locked preview: settings_config ③).
class RoutingTab extends ConsumerStatefulWidget {
  const RoutingTab({super.key, required this.companyId});

  final String companyId;

  @override
  ConsumerState<RoutingTab> createState() => _RoutingTabState();
}

class _RoutingTabState extends ConsumerState<RoutingTab> {
  KotRouting? _routing;
  bool _dirty = false;
  bool _saving = false;
  final Map<String, int> _sample = {};

  KotRouting get _r => _routing ?? const KotRouting();

  void _update(KotRouting next) => setState(() {
    _routing = next;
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
          'kot_route_mode': _r.mode.wire,
          'default_kot_printer_id': _r.defaultPrinterId,
        }),
        timeout: const Duration(seconds: 20),
      );
      await safeApiCall(
        () => Backend.replacePrinterRoutes(
          companyId: widget.companyId,
          routes: _r.categoryPrinters,
        ),
        timeout: const Duration(seconds: 20),
      );
      ref.invalidate(printSetupProvider(widget.companyId));
      if (mounted) {
        setState(() => _dirty = false);
        AppFeedback.success(context, 'KOT routing saved');
      }
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final printersAsync = ref.watch(printersProvider(widget.companyId));
    final setupAsync = ref.watch(printSetupProvider(widget.companyId));
    final items =
        ref.watch(allItemsProvider(widget.companyId)).value ?? const <Item>[];

    if (printersAsync.isLoading || setupAsync.isLoading) {
      return const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (printersAsync.hasError || setupAsync.hasError) {
      return AdminCard(
        child: Text(
          'Couldn’t load printing settings. Check the connection and refresh.',
          style: GoogleFonts.inter(color: t.muted),
        ),
      );
    }
    _routing ??= setupAsync.value!.routing;
    final printers = printersAsync.value!.where((p) => p.isActive).toList();
    // Thermal / installed printers take KOTs; the A4/A5 dialog doesn't.
    final kotPrinters = printers
        .where((p) => p.connection != PrinterConnection.system)
        .toList();
    final usable = {for (final p in kotPrinters) p.id};
    final nameOf = {for (final p in printers) p.id: p.name};

    final categories = <String, String>{}; // key → display name
    for (final i in items) {
      final key = categoryRouteKey(i.sectionLabel);
      if (key != null) categories.putIfAbsent(key, () => i.sectionLabel!.trim());
    }
    for (final k in _r.categoryPrinters.keys) {
      categories.putIfAbsent(k, () => k);
    }
    final sortedCats = categories.entries.toList()
      ..sort((a, b) => a.value.toLowerCase().compareTo(b.value.toLowerCase()));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Where KOTs print', style: adminHeadingStyle(t)),
              const SizedBox(height: 4),
              Text(
                'Choose how the kitchen gets orders.',
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
              const SizedBox(height: 14),
              Align(
                alignment: Alignment.centerLeft,
                child: SegmentedButton<KotRouteMode>(
                  segments: const [
                    ButtonSegment(
                      value: KotRouteMode.one,
                      icon: Icon(Icons.print_rounded),
                      label: Text('One printer for all KOTs'),
                    ),
                    ButtonSegment(
                      value: KotRouteMode.category,
                      icon: Icon(Icons.call_split_rounded),
                      label: Text('Different printer by category'),
                    ),
                  ],
                  selected: {_r.mode},
                  onSelectionChanged: (s) => _update(
                    KotRouting(
                      mode: s.first,
                      defaultPrinterId: _r.defaultPrinterId,
                      categoryPrinters: _r.categoryPrinters,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (kotPrinters.isEmpty)
                Text(
                  'Add a thermal or installed printer under Printers first.',
                  style: GoogleFonts.inter(fontSize: 13, color: t.accentText),
                )
              else ...[
                SizedBox(
                  width: 380,
                  child: AdminField(
                    label: 'Default KOT printer',
                    child: DropdownButtonFormField<String?>(
                      key: ValueKey('default-${_r.defaultPrinterId}-${kotPrinters.length}'),
                      initialValue: usable.contains(_r.defaultPrinterId)
                          ? _r.defaultPrinterId
                          : null,
                      isExpanded: true,
                      decoration: adminInputDecoration(
                        t,
                        hint: 'Choose a printer',
                      ),
                      items: [
                        for (final p in kotPrinters)
                          DropdownMenuItem<String?>(
                            value: p.id,
                            child: Text(p.name),
                          ),
                      ],
                      onChanged: (v) => _update(
                        KotRouting(
                          mode: _r.mode,
                          defaultPrinterId: v,
                          categoryPrinters: _r.categoryPrinters,
                        ),
                      ),
                    ),
                  ),
                ),
                if (_r.mode == KotRouteMode.category) ...[
                  const SizedBox(height: 18),
                  Text('CATEGORY → PRINTER', style: adminLabelStyle(t)),
                  const SizedBox(height: 8),
                  if (sortedCats.isEmpty)
                    Text(
                      'No categories yet. Items with a category appear here.',
                      style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                    ),
                  for (final c in sortedCats)
                    _categoryRow(t, c.key, c.value, kotPrinters, nameOf),
                ],
              ],
              const SizedBox(height: 16),
              Align(
                alignment: Alignment.centerRight,
                child: AdminButton(
                  label: 'Save routing',
                  primary: true,
                  loading: _saving,
                  onPressed: (_dirty && !_saving) ? _save : null,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _tryIt(t, items, usable, nameOf),
      ],
    );
  }

  Widget _categoryRow(
    AdminTokens t,
    String key,
    String label,
    List<PrinterConfig> kotPrinters,
    Map<String, String> nameOf,
  ) {
    final routed = _r.categoryPrinters[key];
    final valid = kotPrinters.any((p) => p.id == routed) ? routed : null;
    final defaultName = nameOf[_r.defaultPrinterId] ?? '—';
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        children: [
          Expanded(
            flex: 2,
            child: Text(
              label,
              style: GoogleFonts.inter(fontWeight: FontWeight.w700, color: t.text),
            ),
          ),
          Expanded(
            flex: 3,
            child: DropdownButtonFormField<String?>(
              key: ValueKey('route-$key-$valid-${kotPrinters.length}'),
              initialValue: valid,
              isExpanded: true,
              decoration: adminInputDecoration(t, compact: true),
              items: [
                DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Default ($defaultName)'),
                ),
                for (final p in kotPrinters)
                  DropdownMenuItem<String?>(value: p.id, child: Text(p.name)),
              ],
              onChanged: (v) {
                final next = {..._r.categoryPrinters};
                if (v == null) {
                  next.remove(key);
                } else {
                  next[key] = v;
                }
                _update(
                  KotRouting(
                    mode: _r.mode,
                    defaultPrinterId: _r.defaultPrinterId,
                    categoryPrinters: next,
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Tap menu items to see which slip each one would print on.
  Widget _tryIt(
    AdminTokens t,
    List<Item> items,
    Set<String> usable,
    Map<String, String> nameOf,
  ) {
    // A handful of real items, spread across categories.
    final picks = <Item>[];
    final seen = <String>{};
    for (final i in items.where((i) => i.isActive)) {
      if (picks.length >= 10) break;
      final k = categoryRouteKey(i.sectionLabel) ?? '';
      if (seen.add(k) || picks.length < 6) picks.add(i);
    }
    final lines = [
      for (final i in picks)
        if ((_sample[i.id] ?? 0) > 0)
          KotPrintItem(
            name: i.itemName,
            kitchenName: i.kitchenName,
            qty: _sample[i.id]!,
            categoryKey: categoryRouteKey(i.sectionLabel),
          ),
    ];
    final parts = splitKotByPrinter(lines, _r, usablePrinterIds: usable);

    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Try it: what prints where', style: adminHeadingStyle(t)),
          const SizedBox(height: 4),
          Text(
            'Tap items to add them to a sample order. The slips update '
            'instantly (nothing is printed).',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 12),
          if (picks.isEmpty)
            Text(
              'Add menu items to try this.',
              style: GoogleFonts.inter(fontSize: 13, color: t.muted),
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final i in picks)
                FilterChip(
                  selected: (_sample[i.id] ?? 0) > 0,
                  showCheckmark: false,
                  label: Text(
                    (_sample[i.id] ?? 0) > 0
                        ? '${i.itemName} × ${_sample[i.id]}'
                        : i.itemName,
                  ),
                  onSelected: (_) => setState(() {
                    final q = _sample[i.id] ?? 0;
                    if (q >= 3) {
                      _sample.remove(i.id);
                    } else {
                      _sample[i.id] = q + 1;
                    }
                  }),
                ),
            ],
          ),
          const SizedBox(height: 14),
          if (lines.isNotEmpty && parts.isEmpty)
            Text(
              'No printer is chosen for these items — set a default KOT '
              'printer above.',
              style: GoogleFonts.inter(fontSize: 13, color: t.accentText),
            ),
          for (final part in parts)
            Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.subtle,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${nameOf[part.printerId] ?? '?'}'
                    '${part.total > 1 ? ' · ${part.index} of ${part.total}' : ''}',
                    style: GoogleFonts.inter(
                      fontWeight: FontWeight.w800,
                      color: t.text,
                    ),
                  ),
                  const SizedBox(height: 6),
                  for (final item in part.items)
                    Text(
                      '${item.qty} x ${item.kitchenName?.isNotEmpty == true ? item.kitchenName : item.name}',
                      style: GoogleFonts.jetBrainsMono(fontSize: 12.5, color: t.text),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
