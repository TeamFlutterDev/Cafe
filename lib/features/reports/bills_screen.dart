import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/widgets/shell_menu_button.dart';
import '../../core/utils/api_helper.dart';
import '../../models/models.dart';
import '../../providers/providers.dart'
    show
        allItemsProvider,
        companyProvider,
        currentAccessProvider,
        itemCategoriesProvider;
import '../../providers/report_provider.dart';
import 'widgets/bill_receipt_inspector.dart';
import 'widgets/bills_analytics_views.dart';
import 'widgets/bills_kpi_strip.dart';
import 'widgets/bills_ledger_pane.dart';
import 'widgets/bills_style.dart';
import 'widgets/csv_exporter.dart';
import 'widgets/sales_report_pdf.dart';
import '../../core/access/access_guard.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Bills & History dashboard: searchable/sortable ledger with sticky receipt
/// inspector, KPI overview, sales trend charts, and item/table insights.
class BillsScreen extends ConsumerStatefulWidget {
  final String companyId;
  const BillsScreen({super.key, required this.companyId});

  @override
  ConsumerState<BillsScreen> createState() => _BillsScreenState();
}

class _BillsScreenState extends ConsumerState<BillsScreen> {
  int _selectedTab = 0; // 0: Bill History, 1: Sales Overview, 2: Item & Table Insights
  String? _selectedBillId;

  final _searchCtrl = TextEditingController();
  final _searchFocus = FocusNode();
  String _searchQuery = '';
  String _statusFilter = 'ALL'; // ALL, PAID, CANCELLED
  String _paymentFilter = 'ALL'; // ALL, CASH, UPI, CARD
  String _orderTypeFilter = 'ALL'; // ALL, DINE_IN, TAKEAWAY
  BillSortColumn _sortCol = BillSortColumn.time;
  bool _sortAsc = false;
  int _page = 1;
  int _pageSize = 8;
  bool _exportingCsv = false;
  bool _exportingPdf = false;
  bool _mobileDateExpanded = false;

  @override
  void initState() {
    super.initState();
    // The report is cached; reload it if bills may have been made since.
    // A first visit already fetches when the provider is created.
    final report = reportProvider(widget.companyId);
    if (ref.exists(report)) {
      Future.microtask(() {
        if (mounted) ref.read(report.notifier).fetchReport();
      });
    }
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  List<Bill> _filterAndSort(List<Bill> bills) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = bills.where((b) {
      if (_statusFilter == 'PAID' && b.isCancelled) return false;
      if (_statusFilter == 'CANCELLED' && !b.isCancelled) return false;
      if (_paymentFilter != 'ALL' && b.paymentMode.toUpperCase() != _paymentFilter) {
        return false;
      }
      final hasTable = b.tableName != null && b.tableName!.isNotEmpty;
      if (_orderTypeFilter == 'DINE_IN' && !hasTable) return false;
      if (_orderTypeFilter == 'TAKEAWAY' && hasTable) return false;

      if (q.isNotEmpty) {
        final itemNames = b.items.map((i) => i.itemName ?? '').join(' ');
        final haystack =
            '${b.billNumber ?? ''} ${b.tableName ?? 'takeaway'} ${b.coverDisplayName} ${b.paymentMode} $itemNames'
                .toLowerCase();
        if (!haystack.contains(q)) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final cmp = switch (_sortCol) {
        BillSortColumn.time =>
          (a.createdAt ?? DateTime(0)).compareTo(b.createdAt ?? DateTime(0)),
        BillSortColumn.billNo =>
          (a.billNumber ?? a.id).compareTo(b.billNumber ?? b.id),
        BillSortColumn.amount => a.totalAmount.compareTo(b.totalAmount),
      };
      return _sortAsc ? cmp : -cmp;
    });
    return filtered;
  }

  Bill? _resolveSelectedBill(List<Bill> filtered, List<Bill> allBills) {
    if (_selectedBillId != null) {
      for (final b in allBills) {
        if (b.id == _selectedBillId) return b;
      }
    }
    if (filtered.isNotEmpty) return filtered.first;
    if (allBills.isNotEmpty) return allBills.first;
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final reportState = ref.watch(reportProvider(widget.companyId));
    final reportNotifier = ref.read(reportProvider(widget.companyId).notifier);
    final itemsAsync = ref.watch(allItemsProvider(widget.companyId));
    final company = ref.watch(companyProvider(widget.companyId)).value;
    final companyName = company?.companyName ?? 'RasaBhojan';
    final access = ref.watch(currentAccessProvider);
    final canEdit = access.can('bill.edit');
    final canCancel = access.can('bill.cancel');

    final categories =
        ref.watch(itemCategoriesProvider(widget.companyId)).value ?? const [];
    final catById = {for (final c in categories) c.id: c.name};
    final Map<String, String> itemToCategory = {
      if (itemsAsync.hasValue)
        for (final item in itemsAsync.value!)
          item.id:
              (item.categoryId != null ? catById[item.categoryId!] : null) ??
              item.sectionLabel ??
              'Uncategorized',
    };

    final validBills = reportState.validBills;
    final Map<String, double> categorySales = {};
    final Map<String, int> itemQuantities = {};
    final Map<String, double> itemRevenues = {};
    final Map<int, double> hourlySales = {};

    for (final bill in validBills) {
      if (bill.createdAt != null) {
        final h = bill.createdAt!.toLocal().hour;
        hourlySales[h] = (hourlySales[h] ?? 0) + bill.totalAmount;
      }
      for (final item in bill.items) {
        final cat = itemToCategory[item.itemId] ?? 'Uncategorized';
        categorySales[cat] = (categorySales[cat] ?? 0.0) + item.total;
        final name = item.itemName ?? 'Unknown Item';
        itemQuantities[name] = (itemQuantities[name] ?? 0) + item.qty.toInt();
        itemRevenues[name] = (itemRevenues[name] ?? 0.0) + item.total;
      }
    }

    final totalTax = validBills.fold<double>(0.0, (s, b) => s + b.taxAmount);
    final totalDiscount = validBills.fold<double>(0.0, (s, b) => s + b.discountAmount);
    final aov = reportState.totalOrders > 0
        ? reportState.totalRevenue / reportState.totalOrders
        : 0.0;

    final filteredBills = _filterAndSort(reportState.bills);
    final selectedBill = _resolveSelectedBill(filteredBills, reportState.bills);

    final paymentInsight = _buildPaymentInsight(reportState);
    final hourlyInsight = _buildHourlyInsight(hourlySales);

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): () {
          final ancestor = FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>();
          if (ancestor == null && _selectedTab == 0) {
            _searchFocus.requestFocus();
          }
        },
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availWidth = constraints.maxWidth;
              final isMobile = availWidth < 600;
              final isWideKpi = availWidth >= 880;
              final showSplitInspector = availWidth >= 1020;
              final showInlineTax = availWidth >= 900;
              final horizPad = isMobile ? 12.0 : 24.0;

              return RefreshIndicator(
                onRefresh: reportNotifier.fetchReport,
                child: SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: EdgeInsets.fromLTRB(
                    horizPad,
                    isMobile ? 10 : 18,
                    horizPad,
                    isMobile ? 28 : 36,
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _buildPageHeader(
                        context,
                        t,
                        reportState,
                        reportNotifier,
                        filteredBills,
                        companyName,
                        itemToCategory,
                        logoUrl: company?.logoUrl,
                      ),
                      if (reportState.isLoading) ...[
                        const SizedBox(height: 10),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            minHeight: 2.5,
                            color: t.brand,
                            backgroundColor: t.soft,
                          ),
                        ),
                      ],
                      if (!reportState.isLoading && reportState.error != null) ...[
                        const SizedBox(height: 12),
                        _buildErrorBanner(t, reportState.error!, reportNotifier),
                      ],
                      SizedBox(height: isMobile ? 10 : 14),
                      _buildDateStrip(context, t, reportState, reportNotifier),
                      SizedBox(height: isMobile ? 10 : 14),
                      BillsKpiStrip(state: reportState, isWide: isWideKpi),
                      SizedBox(height: isMobile ? 12 : 16),
                      _buildWorkspaceBar(
                        t,
                        reportState,
                        totalTax,
                        totalDiscount,
                        aov,
                        showInlineTax: showInlineTax,
                      ),
                      SizedBox(height: isMobile ? 10 : 14),
                      if (_selectedTab == 0)
                        _buildLedgerTab(
                          context,
                          filteredBills,
                          selectedBill,
                          companyName,
                          canEdit,
                          canCancel,
                          showSplitInspector,
                        )
                      else if (_selectedTab == 1)
                        BillsOverviewTab(
                          state: reportState,
                          paymentInsight: paymentInsight,
                          hourlyInsight: hourlyInsight,
                        )
                      else
                        BillsInsightsTab(
                          state: reportState,
                          categorySales: categorySales,
                          itemQuantities: itemQuantities,
                          itemRevenues: itemRevenues,
                          hourlyInsight: hourlyInsight,
                        ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildPageHeader(
    BuildContext context,
    BillsTokens t,
    ReportState state,
    ReportNotifier notifier,
    List<Bill> filteredBills,
    String companyName,
    Map<String, String> itemToCategory, {
    String? logoUrl,
  }) {
    final periodTitle = _periodLabel(state.filter);
    final compact = MediaQuery.sizeOf(context).width < 600;

    Future<void> exportPdf() async {
      if (_exportingPdf) return;
      setState(() => _exportingPdf = true);
      try {
        if (!await ensureAccess(this.context, 'bill.print') || !mounted) {
          return;
        }
        await exportSalesReportPdf(
          this.context,
          reportState: state,
          companyName: companyName,
          itemToCategory: itemToCategory,
          logoUrl: logoUrl,
        ).timeout(const Duration(seconds: 30));
      } catch (e) {
        if (mounted) {
          AppFeedback.toast(
            this.context,
            'Failed to export PDF: ${friendlyApiError(e)}',
            isError: true,
          );
        }
      } finally {
        if (mounted) setState(() => _exportingPdf = false);
      }
    }

    if (compact) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          ShellMenuButton(color: t.ink),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  '● $periodTitle · ${state.bills.length} Bills',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body(
                    10.5,
                    weight: FontWeight.w700,
                    color: t.success,
                    tabular: true,
                  ),
                ),
                Text(
                  'Bills & History',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.heading(18),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          SizedBox(
            width: 34,
            height: 34,
            child: OutlinedButton(
              onPressed: notifier.fetchReport,
              style: OutlinedButton.styleFrom(
                padding: EdgeInsets.zero,
                backgroundColor: t.surface,
                side: BorderSide(color: t.border),
                foregroundColor: t.ink,
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              child: const Tooltip(
                message: 'Refresh',
                child: Icon(Icons.refresh_rounded, size: 16),
              ),
            ),
          ),
          const SizedBox(width: 5),
          OutlinedButton.icon(
            onPressed: _exportingCsv ? null : () => _exportCsv(filteredBills),
            style: OutlinedButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 9),
              backgroundColor: t.surface,
              side: BorderSide(color: t.border),
              foregroundColor: t.ink,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: _exportingCsv
                ? SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(strokeWidth: 2, color: t.ink),
                  )
                : const Icon(Icons.download_rounded, size: 14),
            label: Text('CSV', style: t.body(11.5, weight: FontWeight.w700)),
          ),
          const SizedBox(width: 5),
          ElevatedButton.icon(
            onPressed: _exportingPdf ? null : exportPdf,
            style: ElevatedButton.styleFrom(
              minimumSize: const Size(0, 34),
              padding: const EdgeInsets.symmetric(horizontal: 10),
              backgroundColor: t.brand,
              foregroundColor: t.isDark ? Colors.black : Colors.white,
              elevation: 0,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            icon: _exportingPdf
                ? SizedBox(
                    width: 12,
                    height: 12,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: t.isDark ? Colors.black : Colors.white,
                    ),
                  )
                : const Icon(Icons.picture_as_pdf_outlined, size: 14),
            label: Text(
              'PDF',
              style: t.body(
                11.5,
                weight: FontWeight.w700,
                color: t.isDark ? Colors.black : Colors.white,
              ),
            ),
          ),
        ],
      );
    }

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
                        'REPORTS & LEDGER',
                        style: t.body(11, weight: FontWeight.w700, color: t.muted)
                            .copyWith(letterSpacing: 0.9),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: t.successBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          '● $periodTitle · ${state.bills.length} Bills',
                          style: t.body(11.5, weight: FontWeight.w700, color: t.success, tabular: true),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 3),
                  Text('Bills & History', style: t.heading(compact ? 20 : 22)),
                  const SizedBox(height: 3),
                  Text(
                    'Inspect receipts, edit or void invoices, track GST, and analyze sales performance.',
                    style: t.body(14, color: t.muted),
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
                onPressed: notifier.fetchReport,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: t.surface,
                  side: BorderSide(color: t.border),
                  foregroundColor: t.ink,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
                ),
                child: const Tooltip(
                  message: 'Refresh',
                  child: Icon(Icons.refresh_rounded, size: 17),
                ),
              ),
            ),
            OutlinedButton.icon(
              onPressed: _exportingCsv ? null : () => _exportCsv(filteredBills),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: t.surface,
                side: BorderSide(color: t.border),
                foregroundColor: t.ink,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              ),
              icon: _exportingCsv
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2, color: t.ink),
                    )
                  : const Icon(Icons.download_rounded, size: 16),
              label: Text('Export CSV', style: t.body(13, weight: FontWeight.w600)),
            ),
            ElevatedButton.icon(
              onPressed: _exportingPdf
                  ? null
                  : () async {
                      if (_exportingPdf) return;
                      setState(() => _exportingPdf = true);
                      try {
                        if (!await ensureAccess(this.context, 'bill.print') ||
                            !mounted) {
                          return;
                        }
                        await exportSalesReportPdf(
                          this.context,
                          reportState: state,
                          companyName: companyName,
                          itemToCategory: itemToCategory,
                          logoUrl: logoUrl,
                        ).timeout(const Duration(seconds: 30));
                      } catch (e) {
                        if (mounted) {
                          AppFeedback.toast(
                            this.context,
                            'Failed to export PDF: ${friendlyApiError(e)}',
                            isError: true,
                          );
                        }
                      } finally {
                        if (mounted) setState(() => _exportingPdf = false);
                      }
                    },
              style: ElevatedButton.styleFrom(
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                backgroundColor: t.brand,
                foregroundColor: t.isDark ? Colors.black : Colors.white,
                elevation: 0,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11)),
              ),
              icon: _exportingPdf
                  ? SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: t.isDark ? Colors.black : Colors.white,
                      ),
                    )
                  : const Icon(Icons.picture_as_pdf_outlined, size: 16),
              label: Text(
                'Export PDF',
                style: t.body(
                  13,
                  weight: FontWeight.w700,
                  color: t.isDark ? Colors.black : Colors.white,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildDateStrip(
    BuildContext context,
    BillsTokens t,
    ReportState state,
    ReportNotifier notifier,
  ) {
    final filters = [
      (ReportDateFilter.today, 'Today'),
      (ReportDateFilter.yesterday, 'Yesterday'),
      (ReportDateFilter.thisWeek, 'This Week'),
      (ReportDateFilter.thisMonth, 'This Month'),
      (ReportDateFilter.weekComparison, 'Week vs Week'),
      (ReportDateFilter.yearComparison, 'Year vs Year'),
      (ReportDateFilter.custom, 'Custom Range'),
    ];
    final isMobile = MediaQuery.sizeOf(context).width < 600;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: t.cardDecoration(radius: 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: () =>
                  setState(() => _mobileDateExpanded = !_mobileDateExpanded),
              borderRadius: BorderRadius.circular(9),
              child: Row(
                children: [
                  Icon(Icons.calendar_today_rounded, size: 14, color: t.brand),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(
                      '${_periodLabel(state.filter)} · ${_dateRangeText(state)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body(
                        12,
                        weight: FontWeight.w700,
                        color: t.ink,
                        tabular: true,
                      ),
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
                          _mobileDateExpanded ? 'Hide' : 'Period',
                          style: t.body(11, weight: FontWeight.w700, color: t.ink),
                        ),
                        const SizedBox(width: 2),
                        Icon(
                          _mobileDateExpanded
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
            if (_mobileDateExpanded) ...[
              const SizedBox(height: 8),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    for (final (filter, label) in filters) ...[
                      _DatePill(
                        label: label,
                        selected: state.filter == filter,
                        onTap: () {
                          if (filter == ReportDateFilter.custom) {
                            _selectCustomDateRange(context, state, notifier);
                          } else {
                            notifier.setFilter(filter);
                          }
                        },
                      ),
                      const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: t.cardDecoration(radius: 16),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (filter, label) in filters) ...[
                  _DatePill(
                    label: label,
                    selected: state.filter == filter,
                    onTap: () {
                      if (filter == ReportDateFilter.custom) {
                        _selectCustomDateRange(context, state, notifier);
                      } else {
                        notifier.setFilter(filter);
                      }
                    },
                  ),
                  const SizedBox(width: 4),
                ],
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: t.soft,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.calendar_today_rounded, size: 13, color: t.muted),
                const SizedBox(width: 6),
                Text(
                  _dateRangeText(state),
                  style: t.body(12, weight: FontWeight.w600, color: t.muted, tabular: true),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildWorkspaceBar(
    BillsTokens t,
    ReportState state,
    double totalTax,
    double totalDiscount,
    double aov, {
    required bool showInlineTax,
  }) {
    return Wrap(
      spacing: 12,
      runSpacing: 10,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: t.cardDecoration(radius: 14),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _TabPill(
                  icon: Icons.receipt_long_outlined,
                  label: 'Bill History',
                  badgeCount: state.bills.length,
                  active: _selectedTab == 0,
                  onTap: () => setState(() => _selectedTab = 0),
                ),
                _TabPill(
                  icon: Icons.bar_chart_rounded,
                  label: 'Sales Overview',
                  active: _selectedTab == 1,
                  onTap: () => setState(() => _selectedTab = 1),
                ),
                _TabPill(
                  icon: Icons.pie_chart_outline_rounded,
                  label: 'Item & Table Insights',
                  active: _selectedTab == 2,
                  onTap: () => setState(() => _selectedTab = 2),
                ),
              ],
            ),
          ),
        ),
        if (showInlineTax)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: t.cardDecoration(radius: 12),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _inlineStat(t, 'Subtotal: ', formatInr(state.totalGrossAmount)),
                const SizedBox(width: 14),
                _inlineStat(t, 'GST: ', formatInr(totalTax)),
                const SizedBox(width: 14),
                _inlineStat(
                  t,
                  'Discounts: ',
                  '-${formatInr(totalDiscount)}',
                  valueColor: t.danger,
                ),
                const SizedBox(width: 14),
                _inlineStat(t, 'AOV: ', formatInr(aov)),
              ],
            ),
          )
        else
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: t.cardDecoration(radius: 12),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  _inlineStat(t, 'Subtotal: ', formatInr(state.totalGrossAmount)),
                  const SizedBox(width: 12),
                  _inlineStat(t, 'GST: ', formatInr(totalTax)),
                  const SizedBox(width: 12),
                  _inlineStat(
                    t,
                    'Discounts: ',
                    '-${formatInr(totalDiscount)}',
                    valueColor: t.danger,
                  ),
                  const SizedBox(width: 12),
                  _inlineStat(t, 'AOV: ', formatInr(aov)),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _inlineStat(
    BillsTokens t,
    String prefix,
    String value, {
    Color? valueColor,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(prefix, style: t.body(12, color: t.muted)),
        MoneyText(
          value,
          style: t.body(12, weight: FontWeight.w700, color: valueColor ?? t.ink, tabular: true),
        ),
      ],
    );
  }

  Widget _buildLedgerTab(
    BuildContext context,
    List<Bill> filteredBills,
    Bill? selectedBill,
    String companyName,
    bool canEdit,
    bool canCancel,
    bool showSplitInspector,
  ) {
    Future<void> openEdit(Bill b) async {
      if (!await ensureAccess(context, 'bill.edit') || !context.mounted) return;
      showBillEditModal(
        context,
        bill: b,
        onSaved: () => ref.read(reportProvider(widget.companyId).notifier).fetchReport(),
      );
    }

    Future<void> openCancel(Bill b) async {
      if (!await ensureAccess(context, 'bill.cancel') || !context.mounted) return;
      await confirmAndCancelBill(
        context,
        bill: b,
        onSuccess: () => ref.read(reportProvider(widget.companyId).notifier).fetchReport(),
      );
    }

    final ledger = BillsLedgerPane(
      bills: filteredBills,
      selectedBillId: selectedBill?.id,
      searchController: _searchCtrl,
      searchFocusNode: _searchFocus,
      statusFilter: _statusFilter,
      paymentFilter: _paymentFilter,
      orderTypeFilter: _orderTypeFilter,
      sortColumn: _sortCol,
      sortAsc: _sortAsc,
      page: _page,
      pageSize: _pageSize,
      canEdit: canEdit,
      canCancel: canCancel,
      onSearchChanged: (v) => setState(() {
        _searchQuery = v;
        _page = 1;
      }),
      onStatusChanged: (v) => setState(() {
        _statusFilter = v;
        _page = 1;
      }),
      onPaymentChanged: (v) => setState(() {
        _paymentFilter = v;
        _page = 1;
      }),
      onOrderTypeChanged: (v) => setState(() {
        _orderTypeFilter = v;
        _page = 1;
      }),
      onSort: (col) => setState(() {
        if (_sortCol == col) {
          _sortAsc = !_sortAsc;
        } else {
          _sortCol = col;
          _sortAsc = false;
        }
      }),
      onSelectBill: (b) {
        setState(() => _selectedBillId = b.id);
        if (!showSplitInspector) {
          showBillInspectorModal(
            context,
            bill: b,
            companyName: companyName,
            canEdit: canEdit,
            canCancel: canCancel,
            onEdit: () => openEdit(b),
            onCancel: () => openCancel(b),
          );
        }
      },
      onPrintBill: (b) => showThermalReceiptPreview(context, b, companyName),
      onEditBill: openEdit,
      onCancelBill: openCancel,
      onPageChanged: (p) => setState(() => _page = p),
      onPageSizeChanged: (sz) => setState(() {
        _pageSize = sz;
        _page = 1;
      }),
    );

    if (!showSplitInspector) return ledger;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: ledger),
        const SizedBox(width: 16),
        SizedBox(
          width: 390,
          child: BillReceiptInspector(
            bill: selectedBill,
            companyName: companyName,
            canEdit: canEdit,
            canCancel: canCancel,
            onEdit: selectedBill == null ? () {} : () => openEdit(selectedBill),
            onCancel: selectedBill == null ? () {} : () => openCancel(selectedBill),
          ),
        ),
      ],
    );
  }

  Widget _buildErrorBanner(
    BillsTokens t,
    String error,
    ReportNotifier notifier,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: t.dangerBg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.danger.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Icon(Icons.wifi_off_rounded, color: t.danger, size: 18),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              error,
              style: t.body(12.5, weight: FontWeight.w500, color: t.danger),
            ),
          ),
          TextButton(
            onPressed: notifier.fetchReport,
            child: Text('Retry', style: t.body(13, weight: FontWeight.w700, color: t.danger)),
          ),
        ],
      ),
    );
  }

  Future<void> _selectCustomDateRange(
    BuildContext context,
    ReportState state,
    ReportNotifier notifier,
  ) async {
    final t = BillsTokens.of(context);
    final picked = await showDateRangePicker(
      context: context,
      initialDateRange: state.startDate != null && state.endDate != null
          ? DateTimeRange(start: state.startDate!, end: state.endDate!)
          : DateTimeRange(
              start: DateTime.now().subtract(const Duration(days: 7)),
              end: DateTime.now(),
            ),
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 1)),
      builder: (context, child) => Theme(
        data: Theme.of(context).copyWith(
          colorScheme: t.isDark
              ? ColorScheme.dark(
                  primary: t.brand,
                  onPrimary: Colors.black,
                  surface: t.surface,
                  onSurface: t.ink,
                )
              : ColorScheme.light(
                  primary: t.brand,
                  onPrimary: Colors.white,
                  surface: t.surface,
                  onSurface: t.ink,
                ),
        ),
        child: child!,
      ),
    );

    if (picked != null) {
      unawaited(
        notifier.setFilter(
          ReportDateFilter.custom,
          start: picked.start,
          end: DateTime(
            picked.end.year,
            picked.end.month,
            picked.end.day,
            23,
            59,
            59,
          ),
        ),
      );
    }
  }

  Future<void> _exportCsv(List<Bill> bills) async {
    if (_exportingCsv) return;
    setState(() => _exportingCsv = true);
    try {
      if (!await ensureAccess(context, 'bill.print') || !mounted) return;
      String q(String v) => '"${v.replaceAll('"', '""')}"';
      final dateFmt = DateFormat('yyyy-MM-dd HH:mm');
      final buf = StringBuffer()
        ..writeln('Bill #,Date & Time,Source,Items,Payment Mode,Status,Subtotal,Tax,Discount,Total');
      for (final b in bills) {
        final itemCount = b.items.fold<int>(0, (s, i) => s + i.qty.round());
        final dt = b.createdAt != null ? dateFmt.format(b.createdAt!.toLocal()) : '';
        buf.writeln([
          q(b.billNumber ?? b.id),
          q(dt),
          q(billSourceLabel(b)),
          itemCount.toString(),
          q(b.paymentMode.toUpperCase()),
          q(b.isCancelled ? 'CANCELLED' : b.status.toUpperCase()),
          b.subtotal.toStringAsFixed(2),
          b.taxAmount.toStringAsFixed(2),
          b.discountAmount.toStringAsFixed(2),
          b.totalAmount.toStringAsFixed(2),
        ].join(','));
      }

      final filename =
          'RasaBhojan_Bills_${DateFormat('yyyyMMdd_HHmm').format(DateTime.now())}.csv';
      final downloaded = await exportCsvText(
        filename,
        buf.toString(),
      ).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      AppFeedback.success(
        context,
        downloaded
            ? 'Exported ${bills.length} bills to $filename'
            : 'Copied ${bills.length} bills CSV to clipboard',
      );
    } catch (e) {
      if (mounted) {
        AppFeedback.toast(
          context,
          'Failed to export CSV: ${friendlyApiError(e)}',
          isError: true,
        );
      }
    } finally {
      if (mounted) setState(() => _exportingCsv = false);
    }
  }

  String _periodLabel(ReportDateFilter filter) => switch (filter) {
    ReportDateFilter.today => 'Today',
    ReportDateFilter.yesterday => 'Yesterday',
    ReportDateFilter.last7Days => 'Last 7 Days',
    ReportDateFilter.thisWeek => 'This Week',
    ReportDateFilter.weekComparison => 'Week vs Week',
    ReportDateFilter.yearComparison => 'Year vs Year',
    ReportDateFilter.thisMonth => 'This Month',
    ReportDateFilter.custom => 'Custom Range',
  };

  String _dateRangeText(ReportState state) {
    final fmt = DateFormat('dd MMM yyyy');
    final now = DateTime.now();
    return switch (state.filter) {
      ReportDateFilter.today => fmt.format(now),
      ReportDateFilter.yesterday =>
        fmt.format(now.subtract(const Duration(days: 1))),
      ReportDateFilter.last7Days || ReportDateFilter.thisWeek =>
        '${DateFormat('dd MMM').format(now.subtract(const Duration(days: 7)))} – ${fmt.format(now)}',
      ReportDateFilter.thisMonth =>
        '${DateFormat('01 MMM').format(now)} – ${fmt.format(now)}',
      ReportDateFilter.weekComparison => 'This Week vs Last Week',
      ReportDateFilter.yearComparison => '${now.year} vs ${now.year - 1}',
      ReportDateFilter.custom =>
        state.startDate != null && state.endDate != null
            ? '${DateFormat('dd MMM').format(state.startDate!)} – ${fmt.format(state.endDate!)}'
            : 'Select range',
    };
  }

  String _buildPaymentInsight(ReportState state) {
    if (state.totalRevenue <= 0) {
      return 'No settled transactions recorded yet for this period.';
    }
    final cashShare = (state.cashTotal / state.totalRevenue) * 100;
    final upiShare = (state.upiTotal / state.totalRevenue) * 100;
    final cardShare = (state.cardTotal / state.totalRevenue) * 100;

    if (upiShare >= cashShare && upiShare >= cardShare) {
      return 'UPI leads your counter, contributing ${upiShare.toStringAsFixed(0)}% of net revenue.';
    }
    if (cashShare >= upiShare && cashShare >= cardShare) {
      return 'Cash transactions lead, accounting for ${cashShare.toStringAsFixed(0)}% of net sales.';
    }
    return 'Card payments lead, making up ${cardShare.toStringAsFixed(0)}% of net sales.';
  }

  String _buildHourlyInsight(Map<int, double> hourlySales) {
    if (hourlySales.isEmpty) {
      return 'Operating hours metrics will load once sales occur.';
    }
    final sorted = hourlySales.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final h = sorted.first.key;
    final hourLabel = h == 0
        ? '12 AM'
        : h == 12
        ? '12 PM'
        : h > 12
        ? '${h - 12} PM'
        : '$h AM';
    return 'Peak sales hour is $hourLabel (${formatInr(sorted.first.value)}).';
  }
}

class _DatePill extends StatelessWidget {
  const _DatePill({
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
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? t.brandSoft : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(
          label,
          style: t.body(
            12.5,
            weight: selected ? FontWeight.w700 : FontWeight.w600,
            color: selected ? t.brandInk : t.muted,
          ),
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
    this.badgeCount,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;
  final int? badgeCount;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final activeFg = t.isDark ? Colors.black : Colors.white;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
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
            if (badgeCount != null) ...[
              const SizedBox(width: 7),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: active ? activeFg.withValues(alpha: 0.2) : t.soft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$badgeCount',
                  style: t.body(
                    11,
                    weight: FontWeight.w700,
                    color: active ? activeFg : t.muted,
                    tabular: true,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
