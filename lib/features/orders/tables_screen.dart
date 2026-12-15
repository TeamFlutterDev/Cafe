import 'dart:async';
import 'dart:math' show min;
import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/local/app_bootstrap.dart';
import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/features/sync/sync_widgets.dart';
import 'package:cafe/core/widgets/network_error_view.dart';
import 'package:cafe/core/widgets/saved_dialog.dart';
import 'package:cafe/core/widgets/window_class.dart';
import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/orders/widgets/counter_bill_dialog.dart';
import 'package:cafe/features/orders/widgets/payment_dialog.dart';
import 'package:cafe/features/orders/widgets/table_merge_widgets.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/features/orders/widgets/waiter_picker_dialog.dart';
import 'package:cafe/features/printing/bill_printing.dart';
import 'package:cafe/features/printing/print_coordinator.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/cover_kot.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../core/access/access_guard.dart';
import 'widgets/counter_floor.dart';
import 'widgets/counter_style.dart';
import 'widgets/counter_table_panel.dart';
import '../../models/gst_rule.dart';

/// Tables management screen
class TablesScreen extends ConsumerStatefulWidget {
  final String companyId;
  const TablesScreen({super.key, required this.companyId});

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> {
  TableFilter _filter = TableFilter.all;
  String? _waiterFilter;
  CafeTable? _table;
  String? _sessionId;

  bool _loading = false;
  bool _busy = false;
  bool _openingOrder = false;
  bool _payingDialogOpen = false;
  bool _mergeMode = false;
  final Set<String> _mergeSelectedIds = {};
  int _mergePax = 2;
  List<TableCover> _covers = [];
  Map<String, double> _totals = {};
  List<Map<String, dynamic>> _items = [];
  Map<String, Map<String, dynamic>> _sessionBills = {};
  Set<String> _recentlyPaid = {};

  final _jumpCtrl = TextEditingController();
  final _jumpFocus = FocusNode();
  DeviceSettings _device = const DeviceSettings();

  /// Holds focus on this screen so "/" and Esc keep working.
  final _keys = FocusNode(debugLabel: 'tables-keys');
  int _panelFocusTrigger = 0;

  /// Drops expired paid covers and keeps the "seated" times current.
  late final Timer _ticker;
  Timer? _localPollTimer;

  /// Keeps the kitchen status in the open table panel current.
  late final Timer _kotTimer;

  @override
  void initState() {
    super.initState();
    _loadDeviceSettings();
    // So "/" works as soon as the screen opens, without a click first.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _keys.requestFocus();
    });
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      final sid = _sessionId;
      if (sid != null && !_busy && _covers.any((c) => c.isBilled)) {
        _load(sid, quiet: true);
      }
    });
    _kotTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (mounted && _sessionId != null) {
        ref.invalidate(activeKotsProvider(widget.companyId));
      }
    });
    if (AppBootstrap.isLocalMode) {
      _localPollTimer = Timer.periodic(const Duration(seconds: 4), (_) {
        if (!mounted || _busy) return;
        final engine = activeSyncEngine;
        if (engine != null && engine.isOffline) return;
        final monitor = activeLocalServerMonitor;
        if (monitor != null && !monitor.isConnected) return;
        ref.invalidate(tablesProvider(widget.companyId));
      });
    }
  }

  Future<void> _loadDeviceSettings() async {
    try {
      final d = await DeviceSettingsService.load();
      if (mounted) setState(() => _device = d);
    } catch (_) {}
  }

  void _updateTableCardWidth(double width) {
    final next = _device.copyWith(tableCardWidth: width.round());
    if (next.tableCardWidth == _device.tableCardWidth) return;
    setState(() => _device = next);
    DeviceSettingsService.save(next).catchError((_) {});
  }

  @override
  void dispose() {
    _ticker.cancel();
    _localPollTimer?.cancel();
    _kotTimer.cancel();
    _jumpCtrl.dispose();
    _jumpFocus.dispose();
    _keys.dispose();
    super.dispose();
  }

  void _select(CafeTable table) {
    if (_mergeMode) {
      _toggleMergePick(table);
      return;
    }
    final settings = ref.read(companySettingsProvider(widget.companyId)).value;
    final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;
    if (isMainSystem && table.isFree) {
      // Counter mode: tapping a free table goes straight to the menu as Cover 1.
      _openOrder(forTable: table);
      return;
    }

    final allTables =
        ref.read(tablesProvider(widget.companyId)).value ?? const <CafeTable>[];
    final target = table.isMerged
        ? (allTables
                  .where((t) => t.id == table.sessionHostTableId)
                  .firstOrNull ??
              table)
        : table;

    setState(() {
      _table = target;
      _sessionId = target.isOccupied ? target.activeSessionId : null;
      _covers = [];
      _totals = {};
      _items = [];
      _sessionBills = {};
      _recentlyPaid = {};
      _loading = false;
    });
    final sid = _sessionId;
    if (sid != null) _load(sid);
  }

  void _toggleMergeMode() async {
    if (_busy) return;
    if (!_mergeMode && !await ensureAccess(context, 'tab.merge')) return;
    if (!mounted) return;
    setState(() {
      _mergeMode = !_mergeMode;
      _mergeSelectedIds.clear();
      _mergePax = 2;
      if (_mergeMode) {
        _table = null;
        _sessionId = null;
      }
    });
  }

  void _toggleMergePick(CafeTable table) {
    final key = table.sessionHostTableId;
    final allTables =
        ref.read(tablesProvider(widget.companyId)).value ?? const <CafeTable>[];
    setState(() {
      if (_mergeSelectedIds.contains(key)) {
        _mergeSelectedIds.remove(key);
      } else {
        _mergeSelectedIds.add(key);
      }
      final pickedSeats = allTables
          .where((t) => _mergeSelectedIds.contains(t.id))
          .fold<int>(0, (sum, t) => sum + t.effectiveSeatingCapacity);
      if (pickedSeats > 0) _mergePax = pickedSeats;
    });
  }

  Future<void> _confirmFloorMerge({required bool openOrder}) async {
    if (_busy || _mergeSelectedIds.length < 2) return;
    if (!await ensureAccess(context, 'tab.merge') || !mounted) return;
    final allTables =
        ref.read(tablesProvider(widget.companyId)).value ?? const <CafeTable>[];
    final selectedTables = [
      for (final t in allTables)
        if (_mergeSelectedIds.contains(t.id)) t,
    ];
    final rawIds = <String>[
      for (final t in selectedTables)
        if (t.isMerged) ...t.mergedTableIds else t.id,
    ];
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final settings = ref.read(companySettingsProvider(widget.companyId)).value;
    final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;
    final waiters =
        ref.read(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final first = selectedTables.firstOrNull;
    final resolved = first == null ? null : resolveTableWaiter(first, waiters);

    setState(() => _busy = true);
    try {
      final sid = await safeApiCall(
        () => Backend.mergeTables(
          companyId: widget.companyId,
          tableIds: rawIds,
          openedBy: user.id,
          waiterId: isMainSystem ? resolved?.id : user.id,
          waiterName: isMainSystem ? resolved?.name : user.fullName,
          pax: _mergePax,
        ),
        timeout: const Duration(seconds: 20),
      );
      final refreshed = await ref.refresh(
        tablesProvider(widget.companyId).future,
      );
      if (!mounted) return;
      final mergedPrimary =
          refreshed
              .where((t) => t.activeSessionId == sid && t.isPrimaryInMerge)
              .firstOrNull ??
          refreshed.where((t) => t.activeSessionId == sid).firstOrNull;
      setState(() {
        _mergeMode = false;
        _mergeSelectedIds.clear();
        _table = mergedPrimary;
        _sessionId = sid;
        _busy = false;
      });
      await _load(sid);
      if (!mounted) return;
      if (mergedPrimary != null) {
        AppFeedback.success(
          context,
          'Merged ${mergedPrimary.displayTableName} (${mergedPrimary.effectiveSeatingCapacity} seats) into 1 order & 1 bill',
        );
      }
      if (openOrder) {
        // A fresh merge has no ordered cover yet, so this opens the item
        // screen as the merged table's Cover 1.
        await _openOrder(
          existing: _summaries.firstOrNull ?? _freshMergeCover(),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.error(context, e);
      }
    }
  }

  /// The empty Cover 1 created by a fresh merge (carrying the guest count picked
  /// on the merge bar). Reused so the item screen opens as that cover instead of
  /// a new 1-guest Cover 2. Null unless the session holds exactly one active,
  /// order-less cover.
  CoverSummary? _freshMergeCover() {
    final active = _covers.where((c) => c.isActive).toList();
    if (active.length != 1) return null;
    return CoverSummary(
      cover: active.first,
      lines: const [],
      total: 0,
      paid: false,
    );
  }

  Future<void> _mergeFromPanel(
    CafeTable hostTable,
    List<CafeTable> allTables,
  ) async {
    if (_busy) return;
    if (!await ensureAccess(context, 'tab.merge') || !mounted) return;
    final pickedIds = await showTableMergePickerDialog(
      context,
      hostTable: hostTable,
      allTables: allTables,
    );
    if (pickedIds == null || pickedIds.isEmpty || !mounted) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final settings = ref.read(companySettingsProvider(widget.companyId)).value;
    final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;
    final waiters =
        ref.read(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final resolved = resolveTableWaiter(hostTable, waiters);
    final rawIds = <String>[
      if (hostTable.isMerged) ...hostTable.mergedTableIds else hostTable.id,
      for (final pid in pickedIds)
        for (final t in allTables)
          if (t.id == pid) ...(t.isMerged ? t.mergedTableIds : [t.id]),
    ];

    setState(() => _busy = true);
    try {
      final sid = await safeApiCall(
        () => Backend.mergeTables(
          companyId: widget.companyId,
          tableIds: rawIds,
          openedBy: user.id,
          waiterId: isMainSystem ? resolved.id : user.id,
          waiterName: isMainSystem ? resolved.name : user.fullName,
          pax: hostTable.effectiveSeatingCapacity,
        ),
        timeout: const Duration(seconds: 20),
      );
      final refreshed = await ref.refresh(
        tablesProvider(widget.companyId).future,
      );
      if (!mounted) return;
      final mergedPrimary =
          refreshed
              .where((t) => t.activeSessionId == sid && t.isPrimaryInMerge)
              .firstOrNull ??
          refreshed.where((t) => t.activeSessionId == sid).firstOrNull;
      setState(() {
        _table = mergedPrimary ?? _table;
        _sessionId = sid;
        _busy = false;
      });
      await _load(sid);
      if (mounted && mergedPrimary != null) {
        AppFeedback.success(
          context,
          'Merged ${mergedPrimary.displayTableName} (${mergedPrimary.effectiveSeatingCapacity} seats)',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.error(context, e);
      }
    }
  }

  Future<void> _unmerge(String sessionId, {String? removeTableId}) async {
    if (_busy) return;
    if (_summaries.isNotEmpty) {
      AppFeedback.warn(context, kMergedSplitLockedMessage);
      return;
    }
    if (!await ensureAccess(context, 'tab.merge') || !mounted) return;
    setState(() => _busy = true);
    try {
      await safeApiCall(
        () => Backend.unmergeTables(
          sessionId: sessionId,
          removeTableId: removeTableId,
        ),
        timeout: const Duration(seconds: 15),
      );
      final refreshed = await ref.refresh(
        tablesProvider(widget.companyId).future,
      );
      if (!mounted) return;
      final stillOpen = refreshed
          .where((t) => t.activeSessionId == sessionId)
          .firstOrNull;
      if (stillOpen == null) {
        setState(() => _busy = false);
        _close();
        AppFeedback.success(context, 'Tables split back to Available');
        return;
      }
      setState(() {
        _table = stillOpen;
        _busy = false;
      });
      await _load(sessionId, quiet: true);
      if (mounted) {
        AppFeedback.success(
          context,
          removeTableId == null
              ? 'Split merged tables'
              : 'Removed table from merge (${stillOpen.displayTableName})',
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        AppFeedback.error(context, e);
      }
    }
  }

  void _jumpToTable(String rawQuery, List<CafeTable> tables) {
    if (rawQuery.trim().isEmpty) return;
    final match = matchTable(rawQuery, tables);
    if (match == null) {
      AppFeedback.warn(context, 'No table matching "$rawQuery"');
      return;
    }
    _select(match);
  }

  void _close() {
    setState(() {
      _table = null;
      _sessionId = null;
    });
    _keys.requestFocus();
  }

  void _refresh() {
    ref.invalidate(tablesProvider(widget.companyId));
    final sid = _sessionId;
    if (sid != null) _load(sid, quiet: false);
  }

  /// Prints the kitchen slips of an order (KOT, CANCEL, extra items) and
  /// tells the cashier how it went. Never blocks or fails the order: with no
  /// printer set up nothing happens at all.
  Future<void> _printSlips(List<KotPrintRequest> prints) async {
    if (prints.isEmpty) return;
    final coordinator = ref.read(printCoordinatorProvider(widget.companyId));
    for (final r in prints) {
      final summary = await coordinator.printKot(r);
      if (!mounted || summary.skipped) continue;
      final what = '${r.isCancel ? 'CANCEL' : 'KOT'} ${r.kotNumber}';
      final message = summary.message(what);
      if (summary.allSent) {
        AppFeedback.success(context, message);
      } else {
        AppFeedback.warn(context, message);
      }
    }
  }

  Future<void> _load(String sessionId, {bool quiet = false}) async {
    if (!quiet) setState(() => _loading = true);
    ref.invalidate(activeKotsProvider(widget.companyId));
    try {
      final results = await safeApiCall(
        () => Future.wait([
          Backend.getCoversForSession(sessionId),
          Backend.getCoverTotals(sessionId),
          Backend.getDetailedItemsForSession(sessionId),
          Backend.getSessionBills(sessionId),
        ]),
        timeout: const Duration(seconds: 15),
      );
      final covers = (results[0] as List<Map<String, dynamic>>)
          .map(TableCover.fromJson)
          .toList();
      final sessionBillsRaw = results[3] as List<Map<String, dynamic>>;
      final billByCover = <String, Map<String, dynamic>>{};
      for (final b in sessionBillsRaw) {
        final cid = b['cover_id'] as String?;
        if (cid == null) continue;
        // Prefer open bill if present, otherwise keep paid bill metadata.
        if (!billByCover.containsKey(cid) || b['status'] == 'open') {
          billByCover[cid] = b;
        }
      }

      final settings = ref
          .read(companySettingsProvider(widget.companyId))
          .value;
      final paidMins = settings?.paidTableVisibleMinutes ?? 3;
      final visibleWindow = Duration(minutes: paidMins < 1 ? 1 : paidMins);

      // bill_date is stamped at payment time, so "bills dated within
      // visibleWindow" are the covers that should still be shown as paid.
      // Use the session's own bills already fetched in `results[3]` instead of
      // scanning all company bills + bill_items.
      var recent = <String>{};
      if (covers.any((c) => c.isBilled)) {
        final cutoffUtc = DateTime.now().toUtc().subtract(visibleWindow);
        recent = {
          for (final b in sessionBillsRaw)
            if (b['status'] == 'paid' && b['cover_id'] != null)
              if (() {
                final rawDate = b['bill_date']?.toString();
                final parsed = rawDate == null
                    ? null
                    : DateTime.tryParse(rawDate);
                return parsed != null && !parsed.toUtc().isBefore(cutoffUtc);
              }())
                b['cover_id'] as String,
        };
      }

      if (!mounted || _sessionId != sessionId) return;
      setState(() {
        _covers = covers;
        _totals = results[1] as Map<String, double>;
        _items = results[2] as List<Map<String, dynamic>>;
        _sessionBills = billByCover;
        _recentlyPaid = recent;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || _sessionId != sessionId) return;
      setState(() => _loading = false);
      if (!quiet) AppFeedback.error(context, e);
    }
  }

  List<CoverLine> _rawLinesFor(String coverId) => [
    for (final item in _items.where((i) => i['cover_id'] == coverId))
      CoverLine(
        item['item_name'] as String? ?? '—',
        (item['qty'] as num?)?.toInt() ?? 1,
        (item['rate'] as num?)?.toDouble() ?? 0,
        billItemId: item['bill_item_id'] as String?,
        billId: item['bill_id'] as String?,
        itemId: item['item_id'] as String?,
        variantId: item['variant_id'] as String?,
        gstRate: (item['gst_rate'] as num?)?.toDouble() ?? 0,
        hsnCode: item['hsn_code'] as String?,
        isTaxable: item['is_taxable'] as bool? ?? false,
      ),
  ];

  List<CoverLine> _linesFor(String coverId) {
    final merged = <String, CoverLine>{};
    for (final line in _rawLinesFor(coverId)) {
      final existing = merged[line.mergeKey];
      merged[line.mergeKey] = existing == null
          ? line
          : existing.copyWith(qty: existing.qty + line.qty);
    }
    return merged.values.toList();
  }

  /// Covers with orders only: open ones first, then recently paid ones.
  List<CoverSummary> get _summaries {
    final open = <CoverSummary>[];
    final paid = <CoverSummary>[];
    for (final cover in _covers) {
      final lines = _linesFor(cover.id);
      if (lines.isEmpty) continue;
      final rawLines = _rawLinesFor(cover.id);
      final bill = _sessionBills[cover.id];
      final billNo = bill?['bill_number']?.toString();
      final settlementNo = bill?['settlement_no']?.toString();
      final subtotal = (bill?['subtotal'] as num?)?.toDouble();
      final tax =
          ((bill?['cgst_amount'] as num?)?.toDouble() ?? 0) +
          ((bill?['sgst_amount'] as num?)?.toDouble() ?? 0);
      final discount = (bill?['discount_amount'] as num?)?.toDouble() ?? 0;
      final isPrinted = bill?['is_printed'] as bool? ?? false;
      final printCount = (bill?['print_count'] as num?)?.toInt() ?? 0;
      final payMode = bill?['payment_mode']?.toString();
      final paidAtStr = bill?['bill_date']?.toString();
      final paidAt = paidAtStr != null ? DateTime.tryParse(paidAtStr) : null;
      final billId = bill?['id'] as String?;

      if (cover.isActive) {
        open.add(
          CoverSummary(
            cover: cover,
            lines: lines,
            rawLines: rawLines,
            total: _totals[cover.id] ?? 0,
            paid: false,
            subtotal: subtotal,
            taxAmount: tax,
            discountAmount: discount,
            isPrinted: isPrinted,
            billId: billId,
            billNumber: billNo,
            settlementNo: settlementNo,
            printCount: printCount,
          ),
        );
      } else if (cover.isBilled && _recentlyPaid.contains(cover.id)) {
        final billedTotal =
            (bill?['total_amount'] as num?)?.toDouble() ??
            lines.fold<double>(0, (a, l) => a + l.amount);
        paid.add(
          CoverSummary(
            cover: cover,
            lines: lines,
            rawLines: rawLines,
            total: billedTotal,
            paid: true,
            subtotal: subtotal,
            taxAmount: tax,
            discountAmount: discount,
            isPrinted: isPrinted,
            billId: billId,
            billNumber: billNo,
            settlementNo: settlementNo,
            paymentMode: payMode,
            paidAt: paidAt,
            printCount: printCount,
          ),
        );
      }
    }
    return [...open, ...paid];
  }

  Future<({bool proceed, UserProfile? waiter})> _pickAndAssignWaiter(
    CafeTable table, {
    required List<UserProfile> waiters,
    String? currentWaiterId,
    String? skipLabel,
  }) async {
    if (_busy) return (proceed: false, waiter: null);
    final res = await WaiterPickerDialog.show(
      context,
      tableName: table.displayTableName,
      waiters: waiters,
      currentWaiterId: currentWaiterId,
      skipLabel: skipLabel,
    );
    if (res == null || !res.picked || !mounted) {
      if (mounted && _table != null) {
        setState(() => _panelFocusTrigger++);
      }
      return (proceed: false, waiter: null);
    }
    final picked = res.waiter;
    if (skipLabel != null && picked == null) {
      return (proceed: true, waiter: null);
    }

    setState(() => _busy = true);
    try {
      await safeApiCall(
        () => Backend.assignTableWaiter(
          companyId: widget.companyId,
          tableId: table.id,
          waiterId: picked?.id,
          waiterName: picked?.fullName,
          sessionId: table.isOccupied ? table.activeSessionId : null,
        ),
        timeout: const Duration(seconds: 15),
      );
      ref.invalidate(tablesProvider(widget.companyId));
      if (!mounted) return (proceed: true, waiter: picked);
      setState(() {
        if (_table?.id == table.id) {
          _table = _table!.copyWith(
            allocatedWaiterId: picked?.id,
            clearAllocatedWaiter: picked == null,
            activeSessionWaiterId: table.isOccupied ? picked?.id : null,
            activeSessionWaiterName: table.isOccupied ? picked?.fullName : null,
            clearSessionWaiter: picked == null,
          );
        }
      });
      AppFeedback.success(
        context,
        picked == null
            ? 'Table ${table.displayTableName} set to No waiter'
            : 'Table ${table.displayTableName} assigned to ${picked.fullName}',
      );
      return (proceed: true, waiter: picked);
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
      return (proceed: false, waiter: null);
    } finally {
      _payingDialogOpen = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openOrder({
    CafeTable? forTable,
    CoverSummary? existing,
    bool editSent = false,
  }) async {
    if (_openingOrder) return;
    final table = forTable ?? _table;
    if (table == null) return;
    // Merged but not ordered yet ("Merge Only"): start on the merge's own empty
    // Cover 1 (with the guests picked at merge time), not a new 1-guest cover.
    if (existing == null &&
        forTable == null &&
        table.isMerged &&
        _summaries.isEmpty) {
      existing = _freshMergeCover();
    }
    _openingOrder = true;
    OrderResult? result;
    final sid = forTable != null ? null : _sessionId;
    final settings = ref.read(companySettingsProvider(widget.companyId)).value;
    final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;
    final waiters =
        ref.read(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final UserProfile? user;
    final UserProfile? activeWaiter;
    final int number;
    try {
      if (!await ensureAccess(context, 'tab.kot') || !mounted) return;
      // Another cover on a table that already has one.
      if (existing == null && forTable == null) {
        if (!await ensureAccess(context, 'tab.cover') || !mounted) return;
      }
      user = ref.read(authStateProvider).value;
      final access = ref.read(currentAccessProvider);
      final canChange = access.can('tab.waiter');
      final canEditSent =
          access.can('tab.cancelItem') || access.can('tab.cancelPrinted');

      final resolved = resolveTableWaiter(table, waiters);
      activeWaiter = resolved.waiter;

      if (!mounted) return;
      number =
          existing?.cover.coverNumber ??
          (forTable != null
              ? 1
              : _covers.fold<int>(
                      0,
                      (a, c) => c.coverNumber > a ? c.coverNumber : a,
                    ) +
                    1);

      final resolvedTable = (forTable ?? _table) ?? table;
      final otherSeatedGuests = forTable != null
          ? 0
          : _summaries.isNotEmpty
          ? _summaries
                .where((c) => !c.paid && c.cover.id != existing?.cover.id)
                .fold<int>(0, (a, c) => a + (c.cover.pax < 1 ? 1 : c.cover.pax))
          : (existing == null && resolvedTable.isOccupied
                ? resolvedTable.effectiveActivePax
                : 0);

      ref.read(cartProvider(table.sessionHostTableId).notifier).clear();
      result = await Navigator.of(context, rootNavigator: true).push(
        MaterialPageRoute<OrderResult>(
          builder: (_) => OrderComposerScreen(
            companyId: widget.companyId,
            table: resolvedTable,
            coverNumber: number,
            coverLabel: existing?.cover.displayName ?? 'Cover $number',
            coverId: existing?.cover.id,
            newCoverSessionId: existing == null ? sid : null,
            sessionId: sid,
            sent: existing?.lines ?? const [],
            rawSent: existing?.editableSourceLines ?? const [],
            sentTotal: existing?.total ?? 0,
            isMainSystem: isMainSystem,
            initialWaiter: activeWaiter,
            waiters: waiters,
            canChangeWaiter: canChange,
            initialPax: existing?.cover.pax ?? 1,
            otherSeatedGuests: otherSeatedGuests,
            startInEditSent: editSent,
            canEditSent: canEditSent,
            canBill: access.canBillTable(mainSystem: isMainSystem),
            billPrintsOnly: !access.can('tab.settle'),
            askPax: settings?.askPax ?? true,
            cancelReasons: settings?.cancelReasons ?? kDefaultCancelReasons,
            gst: settings == null ? const GstRule() : GstRule.of(settings),
          ),
        ),
      );
    } finally {
      _openingOrder = false;
    }
    if (!mounted) return;
    if (isMainSystem) {
      if (_table == null) {
        _keys.requestFocus();
      } else {
        setState(() => _panelFocusTrigger++);
      }
    }
    if (forTable == null && _table?.id != table.id) return;
    final orderResult = result;
    if (orderResult == null) {
      if (sid != null) await _load(sid, quiet: true);
      return;
    }

    // Kitchen slips print in the background; the toast says how it went.
    unawaited(_printSlips(orderResult.prints));
    ref.invalidate(tablesProvider(widget.companyId));
    setState(() {
      _sessionId = orderResult.sessionId;
      final base = _table?.id == table.id ? _table! : table;
      _table = base.copyWith(
        isOccupied: true,
        activeSessionId: orderResult.sessionId,
        occupiedSince: base.occupiedSince ?? DateTime.now(),
        hasPrintedBill: false,
        activeSessionWaiterId: isMainSystem
            ? (activeWaiter?.id ?? base.activeSessionWaiterId)
            : (user?.id ?? base.activeSessionWaiterId),
        activeSessionWaiterName: isMainSystem
            ? (activeWaiter?.fullName ?? base.activeSessionWaiterName)
            : (user?.fullName ?? base.activeSessionWaiterName),
      );
    });
    await _load(orderResult.sessionId);
    if (!mounted) return;
    if (_summaries.isEmpty && _table != null) {
      _close();
    }
    if (!orderResult.bill) {
      final coverName = existing?.cover.displayName ?? 'Cover $number';
      if (isMainSystem) {
        if (orderResult.buffetOnly) {
          AppFeedback.success(
            context,
            'Buffet order saved · Table ${table.displayTableName} · $coverName',
          );
        } else if (orderResult.cancelKotNumber != null &&
            orderResult.sent.isEmpty) {
          AppFeedback.success(
            context,
            'Cancel KOT ${orderResult.cancelKotNumber} sent for Table ${table.tableName}',
          );
        } else {
          final count = orderResult.sent.fold<int>(0, (a, l) => a + l.$2);
          final msg = count > 0
              ? 'KOT sent ($count item${count == 1 ? '' : 's'}) · Table ${table.displayTableName} · $coverName'
              : 'Order updated · Table ${table.displayTableName}';
          AppFeedback.success(context, msg);
        }
        return;
      }
      showSavedDialog(
        context,
        message: orderResult.buffetOnly
            ? 'Buffet order saved.'
            : 'KOT sent to kitchen.',
        slipTitle: orderResult.buffetOnly
            ? 'Buffet order'
            : 'Kitchen order (KOT)',
        table: [
          ['Item', 'Qty'],
          for (final (name, qty) in orderResult.sent) [name, '$qty'],
        ],
        total: ('Items', '${orderResult.sent.fold(0, (a, l) => a + l.$2)}'),
        details: [('Table', table.displayTableName), ('Cover', coverName)],
      );
      return;
    }
    for (final c in _summaries) {
      if (c.cover.id == orderResult.coverId && !c.paid) {
        await _billCover(c);
        return;
      }
    }
  }

  Future<void> _billCover(CoverSummary c) =>
      _pay([c], c.cover.displayName, c.total);

  Future<void> _billTable(List<CoverSummary> open, double total) =>
      _pay(open, 'Table ${_table?.displayTableName ?? ''}', total);

  Future<void> _pay(
    List<CoverSummary> covers,
    String title,
    double total,
  ) async {
    final sessionId = _sessionId;
    final table = _table;
    if (sessionId == null ||
        table == null ||
        total <= 0 ||
        _busy ||
        _payingDialogOpen) {
      return;
    }
    _payingDialogOpen = true;
    try {
      final settings = ref
          .read(companySettingsProvider(widget.companyId))
          .value;
      final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;

      if (isMainSystem) {
        await _openCounterBillDialog(
          table: table,
          sessionId: sessionId,
          initialSelectedCovers: covers,
          settings: settings ?? CompanySettings(companyId: widget.companyId),
        );
        return;
      }

      if (!await ensureAccess(context, 'tab.settle') || !mounted) return;
      final mode = await showDialog<String>(
        context: context,
        builder: (_) => PaymentDialog(
          total: total,
          coverName: title,
          modes: (settings ?? CompanySettings(companyId: widget.companyId))
              .enabledPaymentModes,
        ),
      );
      if (mode == null || !mounted) return;

      setState(() => _busy = true);

      // The backend closes the table once no cover is active, so covers that
      // never ordered must go when the last real bill is being paid.
      final paying = covers.map((c) => c.cover.id).toSet();
      final lastBill = _totals.keys.every(paying.contains);
      if (lastBill) {
        for (final cover in _covers) {
          if (cover.isActive &&
              !_totals.containsKey(cover.id) &&
              _linesFor(cover.id).isEmpty) {
            await safeApiCall(
              () => Backend.deleteCover(cover.id),
              timeout: const Duration(seconds: 10),
            );
          }
        }
      }
      for (final c in covers) {
        await safeApiCall(
          () => Backend.checkoutCover(
            coverId: c.cover.id,
            sessionId: sessionId,
            paymentMode: mode,
          ),
          timeout: const Duration(seconds: 25),
        );
      }
      var billNo =
          covers
              .map(
                (c) =>
                    c.billNumber ??
                    _sessionBills[c.cover.id]?['bill_number'] as String?,
              )
              .whereType<String>()
              .firstOrNull ??
          '';
      if (billNo.isEmpty) {
        final latestBills = await safeApiCall(
          () => Backend.getSessionBills(sessionId),
          timeout: const Duration(seconds: 15),
        );
        for (final b in latestBills) {
          if (paying.contains(b['cover_id']) && b['bill_number'] != null) {
            billNo = b['bill_number'] as String;
            break;
          }
        }
      }
      final effectiveSettings =
          settings ?? CompanySettings(companyId: widget.companyId);
      final groups = computeBillGroups(
        selectedCovers: covers,
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.flat,
        discountValue: 0,
        gstType: effectiveSettings.gstType,
        roundOffMode: effectiveSettings.roundOff,
        serviceChargePercent: effectiveSettings.serviceChargePercent,
        pricesIncludeGst: effectiveSettings.pricesIncludeGst,
      );
      if (!mounted) return;
      final thermal = await printCounterBillsThermal(
        context,
        companyId: widget.companyId,
        groups: groups,
        billNumber: billNo,
        settings: effectiveSettings,
        printOnly: false,
        paymentMode: mode,
        tableName: table.displayTableName,
        discountKind: DiscountKind.flat,
        discountValue: 0,
        waiterName: table.activeSessionWaiterName,
      );
      if (!mounted) return;
      final slipTable = [
        ['Item', 'Qty', 'Rate', 'Amt'],
        for (final c in covers)
          for (final l in c.lines)
            [
              l.name,
              '${l.qty}',
              l.rate.toStringAsFixed(2),
              l.amount.toStringAsFixed(2),
            ],
      ];
      final subtotal = covers
          .expand((c) => c.lines)
          .fold(0.0, (a, l) => a + l.amount);
      final tax = total - subtotal;
      ref.invalidate(tablesProvider(widget.companyId));
      if (lastBill) {
        _close();
      } else {
        await _load(sessionId, quiet: true);
      }
      if (!mounted) return;
      if (!thermal.skipped) {
        final msg = thermal.message(billNo.isNotEmpty ? 'Bill $billNo' : title);
        if (thermal.allSent) {
          AppFeedback.success(context, msg);
        } else {
          AppFeedback.warn(context, msg);
        }
      } else {
        showSavedDialog(
          context,
          message: '$title paid.',
          slipTitle: 'Bill',
          headerDetails: [if (billNo.isNotEmpty) ('Bill #', billNo)],
          table: slipTable,
          summary: [
            ('Subtotal', rupees(subtotal)),
            if (tax >= 0.01) ('Tax', rupees(tax)),
          ],
          total: ('TOTAL', rupees(total)),
          details: [('For', title), ('Payment', mode)],
        );
      }
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, e);
      ref.invalidate(tablesProvider(widget.companyId));
      await _load(sessionId, quiet: true);
    } finally {
      _payingDialogOpen = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openCounterBillDialog({
    required CafeTable table,
    required String sessionId,
    required List<CoverSummary> initialSelectedCovers,
    required CompanySettings settings,
  }) async {
    final user = ref.read(authStateProvider).value;
    final access = ref.read(currentAccessProvider);
    final companyName =
        ref.read(companyProvider(widget.companyId)).value?.companyName ??
        'Restaurant';
    final waiters =
        ref.read(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final resolved = resolveTableWaiter(table, waiters);
    final openCovers = _summaries
        .where((c) => !c.paid && c.lines.isNotEmpty)
        .toList();
    if (openCovers.isEmpty) return;

    CounterBillSubmission? submitted;
    String savedBillNo = '';
    bool settledAll = false;

    await CounterBillDialog.show(
      context,
      table: table,
      openCovers: openCovers,
      initialSelectedCovers: initialSelectedCovers,
      settings: settings,
      access: access,
      companyName: companyName,
      waiterName: resolved.name,
      onSubmit: (sub) async {
        submitted = sub;
        if (!sub.printOnly) {
          final payingIds = sub.selectedCovers.map((c) => c.cover.id).toSet();
          settledAll = openCovers.every((c) => payingIds.contains(c.cover.id));
          if (settledAll) {
            for (final cover in _covers) {
              if (cover.isActive && _linesFor(cover.id).isEmpty) {
                await safeApiCall(
                  () => Backend.deleteCover(cover.id),
                  timeout: const Duration(seconds: 10),
                );
              }
            }
          }
        }
        final res = await safeApiCall(
          () => Backend.settleOrPreBillCovers(
            companyId: widget.companyId,
            sessionId: sessionId,
            tableId: table.sessionHostTableId,
            tableName: table.displayTableName,
            billedBy: user?.id ?? '',
            covers: sub.selectedCovers,
            splitMode: sub.splitMode,
            discountKind: sub.discountKind,
            discountValue: sub.discountValue,
            gstType: settings.gstType,
            roundOffMode: settings.roundOff,
            paymentMode: sub.paymentMode,
            printOnly: sub.printOnly,
            serviceChargePercent: settings.serviceChargePercent,
            waiterId: resolved.id,
            waiterName: resolved.name,
          ),
          timeout: const Duration(seconds: 25),
        );
        savedBillNo = res.billNumber;
        return res;
      },
    );

    if (!mounted) return;
    if (submitted == null) {
      if (_table != null) {
        setState(() => _panelFocusTrigger++);
      } else {
        _keys.requestFocus();
      }
      return;
    }
    ref.invalidate(tablesProvider(widget.companyId));
    if (submitted!.printOnly) {
      await _load(sessionId, quiet: true);
      if (!mounted) return;
      setState(() {
        if (_table?.id == table.id) {
          _table = _table!.copyWith(hasPrintedBill: true);
        }
        _panelFocusTrigger++;
      });
      AppFeedback.success(
        context,
        'Bill printed for Table ${table.displayTableName}',
      );
    } else {
      if (settledAll) {
        _close();
      } else {
        await _load(sessionId, quiet: true);
        if (mounted && _table != null) {
          setState(() => _panelFocusTrigger++);
        }
      }
      if (!mounted) return;
      final label = savedBillNo.isEmpty ? '' : '#$savedBillNo ';
      AppFeedback.success(
        context,
        'Bill ${label}settled via ${submitted!.paymentMode.toUpperCase()}',
      );
    }
  }

  Future<void> _reprintPaidCover(CoverSummary cover) async {
    if (!await ensureAccess(context, 'tab.reprint') || !mounted) return;
    final table = _table;
    if (table == null || _busy) return;
    final settings =
        ref.read(companySettingsProvider(widget.companyId)).value ??
        CompanySettings(companyId: widget.companyId);
    final companyName =
        ref.read(companyProvider(widget.companyId)).value?.companyName ??
        'Restaurant';
    final waiters =
        ref.read(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final resolved = resolveTableWaiter(table, waiters);

    setState(() => _busy = true);
    try {
      if (cover.billId != null) {
        await safeApiCall(
          () => Backend.reprintBill(cover.billId!),
          timeout: const Duration(seconds: 15),
        );
      }
      if (!mounted) return;
      final group = computeBillGroups(
        selectedCovers: [cover],
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.flat,
        discountValue: cover.discountAmount,
        gstType: settings.gstType,
        roundOffMode: settings.roundOff,
        serviceChargePercent: settings.serviceChargePercent,
        pricesIncludeGst: settings.pricesIncludeGst,
      );
      await printCounterBillsPdf(
        context,
        companyName: companyName,
        tableName: table.displayTableName,
        groups: group,
        billNumber: cover.settlementNo ?? cover.billNumber ?? '',
        settings: settings,
        printOnly: false,
        paymentMode: cover.paymentMode ?? 'cash',
        waiterName: resolved.name,
        isReprint: true,
      );
      if (!mounted) return;
      final sid = _sessionId;
      if (sid != null) await _load(sid, quiet: true);
      if (mounted) {
        AppFeedback.success(context, 'Reprinted ${cover.displayName}');
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      _payingDialogOpen = false;
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Compares table numbers so "T2" sorts before "T10" (numeric-aware),
  /// respecting explicit [CafeTable.sortOrder] first.
  int _tableDisplayCompare(CafeTable a, CafeTable b) =>
      compareCafeTablesByOrder(a, b);

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final tablesAsync = ref.watch(tablesProvider(widget.companyId));
    final settings = ref.watch(companySettingsProvider(widget.companyId)).value;
    final isMainSystem = settings?.waiterMode == WaiterMode.mainSystem;
    final waiters =
        ref.watch(companyWaitersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final user = ref.watch(authStateProvider).value;
    final access = ref.watch(currentAccessProvider);
    final canChangeWaiter = access.can('tab.waiter');
    final canEditSent =
        access.can('tab.cancelItem') || access.can('tab.cancelPrinted');
    final canReprint = access.can('tab.reprint');
    final canBill = access.canBillTable(mainSystem: isMainSystem);
    final canMerge = access.can('tab.merge');

    final selected = _table;
    // Prefer the freshly fetched row so seated time and status stay current.
    final table = selected == null
        ? null
        : tablesAsync.value
                  ?.where((t) => t.id == selected.id && t.isOccupied)
                  .firstOrNull ??
              selected;

    final counter = isMainSystem && context.isWideWindow;
    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash):
            _jumpFocus.requestFocus,
        if (_mergeMode)
          const SingleActivator(LogicalKeyboardKey.escape): _toggleMergeMode
        else if (table != null)
          const SingleActivator(LogicalKeyboardKey.escape): _close,
      },
      child: Focus(
        focusNode: _keys,
        autofocus: true,
        child: Scaffold(
          body: SafeArea(
            child: Column(
              children: [
                if (counter)
                  CounterAppBar(
                    userName: user?.fullName ?? '',
                    onRefresh: _refresh,
                  )
                else
                  Container(
                    padding: EdgeInsets.symmetric(
                      horizontal: context.isCompactWindow ? 10 : 20,
                      vertical: context.isCompactWindow ? 6 : 12,
                    ),
                    decoration: BoxDecoration(
                      color: s.panel,
                      border: Border(bottom: BorderSide(color: s.line)),
                    ),
                    child: Row(
                      children: [
                        if (!context.isWideWindow)
                          IconButton(
                            icon: const Icon(Icons.menu_rounded),
                            visualDensity: context.isCompactWindow
                                ? VisualDensity.compact
                                : VisualDensity.standard,
                            onPressed: () => Scaffold.of(context).openDrawer(),
                          ),
                        const SizedBox(width: 4),
                        const Icon(
                          Icons.table_restaurant_rounded,
                          color: TablesStyle.brand,
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Tables & KOT',
                          style: s.head(context.isCompactWindow ? 18 : 22),
                        ),
                        const Spacer(),
                        IconButton(
                          icon: const Icon(Icons.refresh_rounded),
                          tooltip: 'Refresh',
                          visualDensity: context.isCompactWindow
                              ? VisualDensity.compact
                              : VisualDensity.standard,
                          onPressed: _refresh,
                        ),
                      ],
                    ),
                  ),
                const LocalOfflineBanner(
                  kind: OfflineBannerKind.error,
                  message:
                      'Offline — orders and bills still work and are saved on this device. Table status may be out of date.',
                ),
                Expanded(
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: tablesAsync.when(
                          data: (tables) {
                            if (tables.isEmpty) {
                              return Center(
                                child: Text(
                                  'No tables configured\n'
                                  'Enable "Tables" in company settings',
                                  textAlign: TextAlign.center,
                                  style: s.text(14, color: s.mute),
                                ),
                              );
                            }
                            // Free tables first, then longest-seated first.
                            final sorted = [...tables]
                              ..sort((a, b) {
                                if (a.isOccupied != b.isOccupied) {
                                  return a.isOccupied ? 1 : -1;
                                }
                                final ta = a.occupiedSince;
                                final tb = b.occupiedSince;
                                if (a.isOccupied && ta != null && tb != null) {
                                  return ta.compareTo(tb);
                                }
                                return _tableDisplayCompare(a, b);
                              });
                            if (counter) {
                              return CounterFloor(
                                tables: [...tables]..sort(_tableDisplayCompare),
                                waiters: waiters,
                                waiterFilter: _waiterFilter,
                                onWaiterFilter: (w) =>
                                    setState(() => _waiterFilter = w),
                                selectedId: _table?.id,
                                onTap: _select,
                                onJump: (q) => _jumpToTable(q, sorted),
                                jumpController: _jumpCtrl,
                                jumpFocusNode: _jumpFocus,
                                adminExtras: user?.isAdmin ?? false,
                                filter: _filter,
                                onFilter: (f) => setState(() => _filter = f),
                                cardMinWidth: _device.tableCardWidth.toDouble(),
                                onCardMinWidthChanged: _updateTableCardWidth,
                                canMerge: canMerge,
                                mergeMode: _mergeMode,
                                mergeSelectedIds: _mergeSelectedIds,
                                onToggleMergeMode: _toggleMergeMode,
                              );
                            }
                            return TablesFloor(
                              tables: sorted,
                              filter: _filter,
                              onFilter: (f) => setState(() => _filter = f),
                              selectedId: _table?.id,
                              onTap: _select,
                              showWaiterControls: isMainSystem,
                              waiters: waiters,
                              waiterFilter: _waiterFilter,
                              onWaiterFilter: (w) =>
                                  setState(() => _waiterFilter = w),
                              showRunningTotal: user?.isAdmin ?? false,
                              cardMinWidth: _device.tableCardWidth.toDouble(),
                              onCardMinWidthChanged: _updateTableCardWidth,
                              onJumpToTable: (q) => _jumpToTable(q, sorted),
                              jumpController: _jumpCtrl,
                              jumpFocusNode: _jumpFocus,
                              canMerge: canMerge,
                              mergeMode: _mergeMode,
                              mergeSelectedIds: _mergeSelectedIds,
                              onToggleMergeMode: _toggleMergeMode,
                            );
                          },
                          loading: () =>
                              const Center(child: CircularProgressIndicator()),
                          error: (e, _) => NetworkErrorView(
                            error: e,
                            onRetry: () => ref.invalidate(
                              tablesProvider(widget.companyId),
                            ),
                          ),
                        ),
                      ),
                      if (_mergeMode)
                        Positioned(
                          left: 16,
                          right: 16,
                          bottom: 16,
                          child: Center(
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(maxWidth: 820),
                              child: MergeFloorActionBar(
                                selectedTables: [
                                  for (final t
                                      in tablesAsync.value ??
                                          const <CafeTable>[])
                                    if (_mergeSelectedIds.contains(t.id)) t,
                                ],
                                pax: _mergePax,
                                busy: _busy,
                                onPaxChanged: (v) =>
                                    setState(() => _mergePax = v),
                                onMergeOnly: () =>
                                    _confirmFloorMerge(openOrder: false),
                                onMergeAndOrder: () =>
                                    _confirmFloorMerge(openOrder: true),
                                onCancel: _toggleMergeMode,
                              ),
                            ),
                          ),
                        ),
                      if (table != null)
                        ..._panel(
                          table,
                          allTables: tablesAsync.value ?? const <CafeTable>[],
                          isMainSystem: isMainSystem,
                          waiters: waiters,
                          canChangeWaiter: canChangeWaiter,
                          canEditSent: canEditSent,
                          canReprint: canReprint,
                          canBill: canBill,
                          canMerge: canMerge,
                          billPrintsOnly: !access.can('tab.settle'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _panel(
    CafeTable table, {
    required List<CafeTable> allTables,
    required bool isMainSystem,
    required List<UserProfile> waiters,
    required bool canChangeWaiter,
    required bool canEditSent,
    required bool canReprint,
    required bool canBill,
    required bool canMerge,
    required bool billPrintsOnly,
  }) {
    final covers = _summaries;
    final open = covers.where((c) => c.isBillable).toList();
    final total = open.fold<double>(0, (a, c) => a + c.total);
    // Without kitchen tickets (still loading, or failed) the panel falls back
    // to the plain item list.
    final kots =
        ref.watch(activeKotsProvider(widget.companyId)).value ??
        const <KotMaster>[];
    final kotsByCover = {
      for (final c in covers)
        c.cover.id: buildCoverKots(
          coverId: c.cover.id,
          kots: kots,
          lines: c.editableSourceLines,
        ),
    };
    final resolved = resolveTableWaiter(table, waiters);
    final mergedMembers = table.isMerged
        ? [
            for (final id in table.mergedTableIds)
              ?allTables.where((t) => t.id == id).firstOrNull,
          ]
        : const <CafeTable>[];
    final sid = _sessionId;
    void changeWaiter() => _pickAndAssignWaiter(
      table,
      waiters: waiters,
      currentWaiterId: resolved.id,
    );
    final counter = isMainSystem && context.isWideWindow;
    final isMobileSheet = context.isCompactWindow;
    final panelBody = counter
        ? CounterTablePanel(
            key: ValueKey(table.id),
            table: table,
            covers: covers,
            kotsByCover: kotsByCover,
            total: total,
            loading: _loading,
            busy: _busy,
            onClose: _close,
            onAddItems: (c) => _openOrder(existing: c),
            onEditSent: (c) => _openOrder(existing: c, editSent: true),
            onReprintCover: _reprintPaidCover,
            canEditSent: canEditSent,
            canReprint: canReprint,
            canBill: canBill,
            billPrintsOnly: billPrintsOnly,
            onBillCover: _billCover,
            onNewCover: _openOrder,
            onBillTable: () => _billTable(open, total),
            waiterName: resolved.name,
            waiterColor: resolved.color,
            canChangeWaiter: canChangeWaiter,
            onChangeWaiter: changeWaiter,
            focusTrigger: _panelFocusTrigger,
            canMerge: canMerge,
            mergedTables: mergedMembers,
            onMergeWithOther: () => _mergeFromPanel(table, allTables),
            onUnmergeTable: sid == null
                ? null
                : (tid) => _unmerge(sid, removeTableId: tid),
            onSplitAll: sid == null ? null : () => _unmerge(sid),
            splitLocked: covers.isNotEmpty,
          )
        : TablePanel(
            key: ValueKey(table.id),
            table: table,
            covers: covers,
            kotsByCover: kotsByCover,
            total: total,
            loading: _loading,
            busy: _busy,
            onClose: _close,
            onAddItems: (c) => _openOrder(existing: c),
            onEditSent: (c) => _openOrder(existing: c, editSent: true),
            onReprintCover: _reprintPaidCover,
            canEditSent: canEditSent,
            canReprint: canReprint,
            canBill: canBill,
            billPrintsOnly: billPrintsOnly,
            onBillCover: _billCover,
            onNewCover: _openOrder,
            onBillTable: () => _billTable(open, total),
            showWaiterControls: isMainSystem,
            waiterName: resolved.name,
            waiterColor: resolved.color,
            canChangeWaiter: canChangeWaiter,
            onChangeWaiter: () => _pickAndAssignWaiter(
              table,
              waiters: waiters,
              currentWaiterId: resolved.id,
            ),
            canMerge: canMerge,
            mergedTables: mergedMembers,
            onMergeWithOther: () => _mergeFromPanel(table, allTables),
            onUnmergeTable: sid == null
                ? null
                : (tid) => _unmerge(sid, removeTableId: tid),
            onSplitAll: sid == null ? null : () => _unmerge(sid),
            splitLocked: covers.isNotEmpty,
          );

    return [
      Positioned.fill(
        child: GestureDetector(
          onTap: _close,
          child: const ColoredBox(color: Colors.black26),
        ),
      ),
      if (isMobileSheet)
        Positioned(
          left: 0,
          right: 0,
          bottom: 0,
          height: MediaQuery.sizeOf(context).height * 0.84,
          child: ClipRRect(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            child: panelBody,
          ),
        )
      else
        Positioned(
          top: 0,
          bottom: 0,
          right: 0,
          width: min(420, MediaQuery.sizeOf(context).width),
          child: panelBody,
        ),
    ];
  }
}
