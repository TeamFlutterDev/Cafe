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

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.surface,
        leading: ShellMenuButton(color: t.ink),
        title: const Text('Reports'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () {
              if (_showRegisterReport) {
                ref
                    .read(cashRegisterProvider(widget.companyId).notifier)
                    .load();
              } else {
                ref.invalidate(reportBillsProvider(query));
              }
            },
          ),
          if (!_showRegisterReport) ...[
            IconButton(
              tooltip: 'Print',
              icon: _printing
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.print_rounded),
              onPressed: (hasData && !_printing)
                  ? () async {
                      setState(() => _printing = true);
                      try {
                        if (!await ensureAccess(this.context, 'rep.export') ||
                            !mounted) {
                          return;
                        }
                        await showReportPrintDialog(
                          this.context,
                          printData(),
                        ).timeout(const Duration(seconds: 30));
                      } catch (e) {
                        if (mounted) {
                          AppFeedback.error(this.context, e);
                        }
                      } finally {
                        if (mounted) setState(() => _printing = false);
                      }
                    }
                  : null,
            ),
            IconButton(
              tooltip: 'Excel',
              icon: _exporting
                  ? const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.file_download_rounded),
              onPressed:
                  (hasData && !_exporting) ? () => _exportExcel(printData()) : null,
            ),
          ],
          const SizedBox(width: 8),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 600 ? 12 : 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const LocalOfflineBanner(
              kind: OfflineBannerKind.info,
              message:
                  'Reports: showing this device only until the server is back.',
            ),
            const SizedBox(height: 8),
            ChipPicker<String>(
              options: {
                for (final v in ReportTab.values) v.name: v.title,
                'register': 'Opening & Closing',
              },
              selected: _showRegisterReport ? 'register' : _tab.name,
              onSelected: (v) => setState(() {
                if (v == 'register') {
                  _showRegisterReport = true;
                } else {
                  _showRegisterReport = false;
                  _tab = ReportTab.values.firstWhere((t) => t.name == v);
                }
              }),
            ),
            if (_showRegisterReport) ...[
              const SizedBox(height: 14),
              OpeningClosingReportView(companyId: widget.companyId),
            ] else ...[
            const SizedBox(height: 10),
            if (MediaQuery.sizeOf(context).width < 600) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: t.cardDecoration(radius: 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    InkWell(
                      onTap: () => setState(
                        () => _mobileFiltersExpanded = !_mobileFiltersExpanded,
                      ),
                      borderRadius: BorderRadius.circular(8),
                      child: Row(
                        children: [
                          Icon(
                            Icons.calendar_today_rounded,
                            size: 14,
                            color: t.brand,
                          ),
                          const SizedBox(width: 7),
                          Expanded(
                            child: Text(
                              '${_preset.label} · ${section ?? 'All sections'}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.body(12.5, weight: FontWeight.w700),
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: t.soft,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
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
                        ],
                      ),
                    ),
                    if (_mobileFiltersExpanded) ...[
                      const SizedBox(height: 8),
                      ChipPicker<ReportPreset>(
                        options: {for (final v in ReportPreset.values) v: v.label},
                        selected: _preset,
                        onSelected: _pickPreset,
                      ),
                      if (sections.isNotEmpty) ...[
                        const SizedBox(height: 8),
                        ChipPicker<String?>(
                          options: {
                            null: 'All sections',
                            for (final s in sections) s: s,
                          },
                          selected: section,
                          onSelected: (v) => setState(() => _section = v),
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 8),
              Text(note, style: TextStyle(fontSize: 11.5, color: t.muted)),
            ] else ...[
              const SizedBox(height: 2),
              ChipPicker<ReportPreset>(
                options: {for (final v in ReportPreset.values) v: v.label},
                selected: _preset,
                onSelected: _pickPreset,
              ),
              if (sections.isNotEmpty) ...[
                const SizedBox(height: 8),
                ChipPicker<String?>(
                  options: {
                    null: 'All sections',
                    for (final s in sections) s: s,
                  },
                  selected: section,
                  onSelected: (v) => setState(() => _section = v),
                ),
              ],
              const SizedBox(height: 10),
              Text(note, style: TextStyle(fontSize: 13, color: t.muted)),
            ],
            const SizedBox(height: 12),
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
                  onPressed: () => ref.invalidate(reportBillsProvider(query)),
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
                TableReportView(bills: shown, tables: shownTables, meta: meta),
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
