/// Reports: Waiter-wise sales and Table-wise covers.
/// Locked preview: `docs/web-view/waiter_table_reports_preview.html`.
library;

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/access/access_guard.dart';
import '../../core/utils/api_helper.dart';
import '../../core/widgets/shell_menu_button.dart';
import '../sync/sync_widgets.dart';
import '../../models/models.dart';
import '../../models/sales_report.dart';
import '../../models/waiter.dart';
import '../../providers/cash_register_provider.dart';
import '../../providers/providers.dart';
import 'report_data.dart';
import 'report_pdf.dart';
import 'widgets/bills_style.dart';
import 'widgets/opening_closing_report_view.dart';
import 'widgets/report_file.dart';
import 'widgets/sales_report_parts.dart';
import 'widgets/table_report_view.dart';
import 'widgets/waiter_report_view.dart';
import 'xlsx_writer.dart';

export 'report_data.dart' show ReportTab, reportBillsProvider;

class SalesReportsScreen extends ConsumerStatefulWidget {
  const SalesReportsScreen({super.key, required this.companyId});

  final String companyId;

  @override
  ConsumerState<SalesReportsScreen> createState() => _SalesReportsScreenState();
}

class _SalesReportsScreenState extends ConsumerState<SalesReportsScreen> {
  ReportTab _tab = ReportTab.waiter;
  bool _showRegisterReport = false;
  ReportPreset _preset = ReportPreset.thisMonth;
  DateTimeRange? _custom;

  /// Null = all sections.
  String? _section;
  final Set<String> _hidden = {};
  bool _printing = false;
  bool _exporting = false;
  bool _mobileFiltersExpanded = false;

  ReportRange get _range => reportRange(
    _preset,
    DateTime.now(),
    from: _custom?.start,
    to: _custom?.end,
  );

  Future<void> _pickPreset(ReportPreset preset) async {
    if (preset == ReportPreset.custom) {
      final now = DateTime.now();
      final picked = await showDateRangePicker(
        context: context,
        firstDate: DateTime(2020),
        lastDate: now,
        initialDateRange: _custom,
      );
      if (picked == null || !mounted) return;
      _custom = picked;
    }
    setState(() => _preset = preset);
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final range = _range;
    final query = (companyId: widget.companyId, range: range);
    final billsAsync = ref.watch(reportBillsProvider(query));
    final tables =
        ref.watch(tablesProvider(widget.companyId)).value ??
        const <CafeTable>[];
    final waiters = activeWaitersFrom(
      ref.watch(companyUsersProvider(widget.companyId)).value ?? const [],
    );
    final company = ref.watch(companyProvider(widget.companyId)).value;

    String sectionOf(CafeTable table) {
      final s = table.section?.trim() ?? '';
      return s.isEmpty ? '—' : s;
    }

    final sections = {
      for (final table in tables)
        if (sectionOf(table) != '—') sectionOf(table),
    }.toList()..sort();
    final section = sections.contains(_section) ? _section : null;
    final shownTables = [
      for (final table in tables)
        if (table.isActive && (section == null || sectionOf(table) == section))
          table,
    ];
    final waiterNames = {for (final w in waiters) w.id: w.fullName};
    final meta = <String, TableMeta>{
      for (final table in tables)
        table.id: (
          section: sectionOf(table),
          waiter: waiterNames[table.allocatedWaiterId] ?? 'No waiter',
        ),
    };

    Color colorOf(String key) {
      for (final w in waiters) {
        if (w.id == key) return effectiveWaiterColor(w, waiters);
      }
      return kNoWaiterColor;
    }

    List<ReportBill> filtered(List<ReportBill> all) {
      final linked = linkTables(all, {
        for (final table in tables) table.tableNumber: table.id,
      });
      if (section == null) return linked;
      final ids = {for (final table in shownTables) table.id};
      return linked.where((b) => ids.contains(b.tableKey)).toList();
    }

    final bills = billsAsync.value == null
        ? null
        : filtered(billsAsync.value!);
    final shown = bills == null ? null : billsForTab(_tab, bills);
    final cancelled = shown == null ? 0 : summarise(shown).cancelled;
    final note =
        '${rangeText(range)} · ${section ?? 'all sections'} · '
        '$cancelled cancelled bill${cancelled == 1 ? '' : 's'} excluded';
    final hasData = shown != null && shown.isNotEmpty;

    ReportPrintData printData() => ReportPrintData(
      tab: _tab,
      companyName: company?.companyName ?? 'Reports',
      logoUrl: company?.logoUrl,
      rangeNote: note,
      range: range,
      bills: shown ?? const [],
      meta: meta,
      colors: {
        for (final b in shown ?? const <ReportBill>[])
          b.waiterKey: colorOf(b.waiterKey).toARGB32(),
      },
      hidden: _hidden,
    );

    void refreshCurrent() {
      if (_showRegisterReport) {
        ref.read(cashRegisterProvider(widget.companyId).notifier).load();
      } else {
        ref.invalidate(reportBillsProvider(query));
      }
    }

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final availWidth = constraints.maxWidth;
            final compact = availWidth < 600;
            final horizPad = compact ? 14.0 : 24.0;

            return RefreshIndicator(
              onRefresh: () async {
                if (_showRegisterReport) {
                  await ref
                      .read(cashRegisterProvider(widget.companyId).notifier)
                      .load();
                } else {
                  ref.invalidate(reportBillsProvider(query));
                  await ref
                      .read(reportBillsProvider(query).future)
                      .catchError((_) => const <ReportBill>[]);
                }
              },
              child: SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(horizPad, 18, horizPad, 36),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _buildPageHeader(
                      context,
                      t,
                      compact: compact,
                      range: range,
                      billCount: shown?.length,
                      isLoading: billsAsync.isLoading,
                      hasData: hasData,
                      onRefresh: refreshCurrent,
                      onPrint: () async {
                        if (_printing) return;
                        setState(() => _printing = true);
                        try {
                          await showReportPrintDialog(
                            context,
                            printData(),
                          ).timeout(const Duration(seconds: 30));
                        } catch (e) {
                          if (mounted) AppFeedback.error(this.context, e);
                        } finally {
                          if (mounted) setState(() => _printing = false);
                        }
                      },
                      onExportExcel: () => _exportExcel(printData()),
                    ),
                    const SizedBox(height: 12),
                    const LocalOfflineBanner(
                      kind: OfflineBannerKind.info,
                      message:
                          'Reports: showing this device only until the server is back.',
                    ),
                    const SizedBox(height: 6),
                    _buildTabBar(t),
                    if (_showRegisterReport) ...[
                      const SizedBox(height: 14),
                      OpeningClosingReportView(companyId: widget.companyId),
                    ] else ...[
                      const SizedBox(height: 14),
                      if (compact) ...[
                        _buildFilterToggle(t, section),
                        const SizedBox(height: 8),
                      ],
                      if (!compact || _mobileFiltersExpanded)
                        _buildFilterCard(
                          context,
                          t,
                          range: range,
                          sections: sections,
                          selectedSection: section,
                          cancelledCount: cancelled,
                        )
                      else
                        Text(note, style: t.body(11.5, color: t.muted)),
                      const SizedBox(height: 14),
                      if (billsAsync.isLoading)
                        const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (billsAsync.hasError)
                        _message(
                          'Could not load the report. '
                          '${friendlyApiError(billsAsync.error!)}',
                          action: TextButton(
                            onPressed: () =>
                                ref.invalidate(reportBillsProvider(query)),
                            child: const Text('Try again'),
                          ),
                        )
                      else if (shown!.isEmpty)
                        _message('No bills in this range.')
                      else ...[
                        SummaryBoxes(totals: summarise(shown)),
                        const SizedBox(height: 16),
                        if (_tab == ReportTab.waiter)
                          WaiterReportView(
                            bills: shown,
                            range: range,
                            colorOf: colorOf,
                            hidden: _hidden,
                            onToggleSeries: (key) => setState(() {
                              if (!_hidden.remove(key)) _hidden.add(key);
                            }),
                          )
                        else
                          TableReportView(
                            bills: shown,
                            tables: shownTables,
                            meta: meta,
                          ),
                        const SizedBox(height: 16),
                        Text(
                          'Sales are after discount and before GST. The waiter is the one '
                          'saved on the bill. Bills not yet settled are not counted.',
                          style: TextStyle(fontSize: 12, color: t.muted),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildPageHeader(
    BuildContext context,
    BillsTokens t, {
    required bool compact,
    required ReportRange range,
    required int? billCount,
    required bool isLoading,
    required bool hasData,
    required VoidCallback onRefresh,
    required Future<void> Function() onPrint,
    required Future<void> Function() onExportExcel,
  }) {
    final badgeText = _showRegisterReport
        ? '● Opening & Closing Ledger'
        : isLoading
        ? '● ${rangeText(range)} · Loading...'
        : '● ${rangeText(range)} · ${billCount ?? 0} Bills';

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
                        'REPORTS & ANALYTICS',
                        style: t
                            .body(11, weight: FontWeight.w700, color: t.muted)
                            .copyWith(letterSpacing: 0.9),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: _showRegisterReport ? t.brandSoft : t.successBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badgeText,
                          style: t.body(
                            10.5,
                            weight: FontWeight.w700,
                            color: _showRegisterReport ? t.brandInk : t.success,
                            tabular: true,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('Sales Reports', style: t.heading(compact ? 23 : 28)),
                  const SizedBox(height: 3),
                  Text(
                    'Analyze waiter performance, table covers, and register opening & closing shifts.',
                    style: t.body(13, color: t.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            SizedBox(
              width: 38,
              height: 38,
              child: OutlinedButton(
                onPressed: onRefresh,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: t.surface,
                  side: BorderSide(color: t.border),
                  foregroundColor: t.ink,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                child: const Tooltip(
                  message: 'Refresh',
                  child: Icon(Icons.refresh_rounded, size: 17),
                ),
              ),
            ),
            if (!_showRegisterReport) ...[
              OutlinedButton.icon(
                onPressed: hasData
                    ? () async {
                        if (!await ensureAccess(context, 'rep.export')) return;
                        if (!mounted) return;
                        await onPrint();
                      }
                    : null,
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: t.surface,
                  side: BorderSide(color: t.border),
                  foregroundColor: t.ink,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                icon: const Icon(Icons.print_rounded, size: 16),
                label: Text('Print', style: t.body(13, weight: FontWeight.w600)),
              ),
              ElevatedButton.icon(
                onPressed: hasData ? onExportExcel : null,
                style: ElevatedButton.styleFrom(
                  minimumSize: const Size(0, 38),
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  backgroundColor: t.brand,
                  foregroundColor: t.isDark ? Colors.black : Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(11),
                  ),
                ),
                icon: const Icon(Icons.file_download_rounded, size: 16),
                label: Text(
                  'Export Excel',
                  style: t.body(
                    13,
                    weight: FontWeight.w700,
                    color: t.isDark ? Colors.black : Colors.white,
                  ),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }

  Widget _buildTabBar(BillsTokens t) {
    return Align(
      alignment: Alignment.centerLeft,
      child: Container(
        padding: const EdgeInsets.all(4),
        decoration: t.cardDecoration(radius: 14),
        child: Wrap(
          spacing: 4,
          runSpacing: 4,
          children: [
            _ReportTabPill(
              icon: Icons.person_outline_rounded,
              label: ReportTab.waiter.title,
              active: !_showRegisterReport && _tab == ReportTab.waiter,
              onTap: () => setState(() {
                _showRegisterReport = false;
                _tab = ReportTab.waiter;
              }),
            ),
            _ReportTabPill(
              icon: Icons.table_restaurant_outlined,
              label: ReportTab.table.title,
              active: !_showRegisterReport && _tab == ReportTab.table,
              onTap: () => setState(() {
                _showRegisterReport = false;
                _tab = ReportTab.table;
              }),
            ),
            _ReportTabPill(
              icon: Icons.point_of_sale_outlined,
              label: 'Opening & Closing',
              active: _showRegisterReport,
              onTap: () => setState(() => _showRegisterReport = true),
            ),
          ],
        ),
      ),
    );
  }

  /// Phones fold the filters away so the report stays above the fold.
  Widget _buildFilterToggle(BillsTokens t, String? section) {
    return InkWell(
      onTap: () =>
          setState(() => _mobileFiltersExpanded = !_mobileFiltersExpanded),
      borderRadius: BorderRadius.circular(14),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: t.cardDecoration(radius: 14),
        child: Row(
          children: [
            Icon(Icons.calendar_today_rounded, size: 14, color: t.brand),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                '${_preset.label} · ${section ?? 'All sections'}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body(12.5, weight: FontWeight.w700),
              ),
            ),
            Text(
              _mobileFiltersExpanded ? 'Hide' : 'Filters',
              style: t.body(11, weight: FontWeight.w700),
            ),
            Icon(
              _mobileFiltersExpanded
                  ? Icons.keyboard_arrow_up_rounded
                  : Icons.keyboard_arrow_down_rounded,
              size: 15,
              color: t.ink,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildFilterCard(
    BuildContext context,
    BillsTokens t, {
    required ReportRange range,
    required List<String> sections,
    required String? selectedSection,
    required int cancelledCount,
  }) {
    final excludedText =
        '$cancelledCount cancelled bill${cancelledCount == 1 ? '' : 's'} excluded';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final preset in ReportPreset.values)
                    _DatePresetPill(
                      label: preset.label,
                      icon: preset == ReportPreset.custom
                          ? Icons.date_range_rounded
                          : null,
                      selected: _preset == preset,
                      onTap: () => _pickPreset(preset),
                    ),
                ],
              ),
              Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  InkWell(
                    onTap: () => _pickPreset(ReportPreset.custom),
                    borderRadius: BorderRadius.circular(9),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      decoration: BoxDecoration(
                        color: t.soft,
                        borderRadius: BorderRadius.circular(9),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 13,
                            color: t.muted,
                          ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              rangeText(range),
                              overflow: TextOverflow.ellipsis,
                              style: t.body(
                                12,
                                weight: FontWeight.w600,
                                color: t.muted,
                                tabular: true,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (sections.isEmpty)
                    Text(
                      excludedText,
                      style: t.body(12, color: t.muted),
                    ),
                ],
              ),
            ],
          ),
          if (sections.isNotEmpty) ...[
            Divider(height: 18, thickness: 1, color: t.border),
            Wrap(
              spacing: 10,
              runSpacing: 8,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 4),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            Icons.layers_outlined,
                            size: 14,
                            color: t.muted,
                          ),
                          const SizedBox(width: 5),
                          Text(
                            'SECTION',
                            style: t
                                .body(
                                  11,
                                  weight: FontWeight.w700,
                                  color: t.muted,
                                )
                                .copyWith(letterSpacing: 0.7),
                          ),
                        ],
                      ),
                    ),
                    _SectionPill(
                      label: 'All sections',
                      selected: selectedSection == null,
                      onTap: () => setState(() => _section = null),
                    ),
                    for (final s in sections)
                      _SectionPill(
                        label: s,
                        selected: selectedSection == s,
                        onTap: () => setState(() => _section = s),
                      ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: t.soft,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(
                    excludedText,
                    style: t.body(11.5, weight: FontWeight.w600, color: t.muted),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _message(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.all(48),
    child: Center(
      child: Column(
        children: [Text(text, textAlign: TextAlign.center), ?action],
      ),
    ),
  );

  /// One sheet matching the on-screen table.
  Future<void> _exportExcel(ReportPrintData data) async {
    if (_exporting) return;
    setState(() => _exporting = true);
    final messenger = ScaffoldMessenger.of(context);
    try {
      if (!await ensureAccess(context, 'rep.export') || !mounted) return;
      final rows = data.tab == ReportTab.waiter
          ? groupByWaiter(data.bills)
          : groupByTable(data.bills);
      final columns = data.tab == ReportTab.waiter
          ? waiterColumns(summarise(data.bills).sales)
          : tableColumns(data.meta);
      final day = DateFormat('yyyy-MM-dd');
      final name =
          '${data.tab.name}-report-${day.format(data.range.from)}'
          '-to-${day.format(data.range.lastDay)}.xlsx';
      final message = await saveReportFile(
        name,
        buildXlsx(data.tab.title, [
          [for (final c in columns) c.label],
          for (final r in [...rows, totalRow(data.bills)])
            [for (final c in columns) c.value(r)],
        ]),
      ).timeout(const Duration(seconds: 25));
      messenger.showSnackBar(SnackBar(content: Text(message)));
    } catch (e) {
      messenger.showSnackBar(
        SnackBar(content: Text('Could not export: ${friendlyApiError(e)}')),
      );
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }
}

class _ReportTabPill extends StatelessWidget {
  const _ReportTabPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final activeFg = t.isDark ? Colors.black : Colors.white;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 150),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
          decoration: BoxDecoration(
            color: active ? t.brand : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 15, color: active ? activeFg : t.muted),
              const SizedBox(width: 6),
              Text(
                label,
                style: t.body(
                  13,
                  weight: FontWeight.w600,
                  color: active ? activeFg : t.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DatePresetPill extends StatelessWidget {
  const _DatePresetPill({
    required this.label,
    required this.selected,
    required this.onTap,
    this.icon,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? t.brandSoft : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: selected
                ? Border.all(color: t.brand.withValues(alpha: 0.3))
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(
                  icon,
                  size: 14,
                  color: selected ? t.brandInk : t.muted,
                ),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: t.body(
                  12.5,
                  weight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: selected ? t.brandInk : t.muted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SectionPill extends StatelessWidget {
  const _SectionPill({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? t.ink : t.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: selected ? t.ink : t.border),
          ),
          child: Text(
            label,
            style: t.body(
              12,
              weight: FontWeight.w600,
              color: selected ? t.surface : t.muted,
            ),
          ),
        ),
      ),
    );
  }
}
