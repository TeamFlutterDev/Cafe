import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/access/access_guard.dart';
import '../../core/backend/backend.dart';
import '../../core/utils/api_helper.dart';
import '../../models/access.dart';
import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/models.dart';
import '../../models/split_payment.dart';
import '../../providers/cash_register_provider.dart';
import '../../providers/providers.dart';
import '../pos/widgets/menu_timing_chip.dart';
import '../printing/bill_printing.dart';
import '../printing/print_coordinator.dart';
import '../printing/print_models.dart';
import '../printing/printing_providers.dart';
import '../printing/receipt_layouts.dart';
import 'cash_counter_models.dart';
import 'cash_counter_store.dart';
import 'cash_counter_style.dart';
import 'widgets/cash_counter_dialogs.dart';
import 'widgets/session_item_closure_pane.dart';
import 'widgets/settled_ledger_pane.dart';
import 'widgets/settlement_inspector_pane.dart';
import 'widgets/table_bills_pane.dart';
import 'widgets/takeaway_board_pane.dart';
import 'package:cafe/core/widgets/money_text.dart';

class CashCounterScreen extends ConsumerStatefulWidget {
  const CashCounterScreen({super.key, required this.companyId});

  final String companyId;

  @override
  ConsumerState<CashCounterScreen> createState() => _CashCounterScreenState();
}

class _CashCounterScreenState extends ConsumerState<CashCounterScreen> {
  CounterMainTab _mainTab = CounterMainTab.tables;
  CounterTableFilter _tableFilter = CounterTableFilter.all;
  CounterTableSort _tableSort = CounterTableSort.oldest;
  String _waiterFilter = 'all';
  String _searchQuery = '';

  String? _selectedBillKey;
  String? _selectedSingleCoverId;
  final Set<String> _mergeKeys = {};

  bool _cozyCards = true;
  bool _discEnabled = false;
  DiscountKind _discKind = DiscountKind.percent;
  double _discValue = 0;

  /// Picked by the cashier for [_payModeTarget] only; never preselected, so a
  /// mode chosen for one bill can't carry over to the next.
  String? _payMode;
  String? _payModeTarget;

  String _targetKey(List<CounterTargetCover> targets) =>
      targets.map((t) => t.mergeKey).join(',');

  String? _payModeFor(List<CounterTargetCover> targets) =>
      _payModeTarget == _targetKey(targets) ? _payMode : null;

  TakeawayViewMode _takeawayViewMode = TakeawayViewMode.grouped;
  TakeawaySort _takeawaySort = TakeawaySort.oldest;
  SettledFilterKind _settledFilter = SettledFilterKind.all;
  SettledTimeFilter _settledTimeFilter = SettledTimeFilter.today;

  CashCounterLocalState _localState = const CashCounterLocalState();
  final Map<String, _SessionData> _sessionCache = {};
  bool _loadingSessions = false;
  bool _busy = false;
  String _lastSessionSignature = '';

  DateTime _now = DateTime.now();
  Timer? _clockTimer;
  Timer? _pollTimer;

  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  static const _waiterPalette = [
    Color(0xFFEA580C),
    Color(0xFF0D9488),
    Color(0xFF7C3AED),
    Color(0xFF2563EB),
    Color(0xFFD97706),
    Color(0xFFDB2777),
  ];

  @override
  void initState() {
    super.initState();
    _loadLocalState();
    _clockTimer = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted) setState(() => _now = DateTime.now());
    });
    _pollTimer = Timer.periodic(const Duration(seconds: 8), (_) {
      _refreshLive(silent: true);
    });
  }

  @override
  void didUpdateWidget(covariant CashCounterScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.companyId != widget.companyId) {
      _sessionCache.clear();
      _mergeKeys.clear();
      _selectedBillKey = null;
      _selectedSingleCoverId = null;
      _loadLocalState();
    }
  }

  @override
  void dispose() {
    _clockTimer?.cancel();
    _pollTimer?.cancel();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  Future<void> _loadLocalState() async {
    final st = await CashCounterStore.load(widget.companyId);
    if (!mounted) return;
    setState(() => _localState = st);
  }

  Future<void> _saveLocalState(CashCounterLocalState next) async {
    setState(() => _localState = next);
    await CashCounterStore.save(widget.companyId, next);
  }

  Future<void> _refreshLive({bool silent = false}) async {
    ref.invalidate(tablesProvider(widget.companyId));
    ref.invalidate(activeKotsProvider(widget.companyId));
    ref.invalidate(billsProvider(widget.companyId));
    ref.invalidate(sessionItemClosuresProvider(widget.companyId));
    await ref
        .read(cashRegisterProvider(widget.companyId).notifier)
        .refreshBills();
    final tables = ref.read(tablesProvider(widget.companyId)).value;
    if (tables != null) {
      await _syncSessions(tables, force: !silent);
    }
  }

  Future<void> _syncSessions(
    List<CafeTable> tables, {
    bool force = false,
  }) async {
    final occupied = tables
        .where((t) => t.isOccupied && t.activeSessionId != null)
        .toList();
    final sig = occupied.map((t) => '${t.id}:${t.activeSessionId}').join(',');
    if (!force && sig == _lastSessionSignature && _sessionCache.isNotEmpty) {
      return;
    }
    _lastSessionSignature = sig;
    if (_loadingSessions) return;
    _loadingSessions = true;

    try {
      final loaded = <String, _SessionData>{};
      await Future.wait([
        for (final t in occupied)
          _fetchOneSession(t.activeSessionId!).then((data) {
            if (data != null) loaded[t.activeSessionId!] = data;
          }),
      ]);
      if (!mounted) return;
      setState(() {
        _sessionCache
          ..clear()
          ..addAll(loaded);
      });
    } finally {
      _loadingSessions = false;
    }
  }

  Future<_SessionData?> _fetchOneSession(String sessionId) async {
    try {
      final results = await Future.wait([
        Backend.getCoversForSession(sessionId),
        Backend.getCoverTotals(sessionId),
        Backend.getDetailedItemsForSession(sessionId),
        Backend.getSessionBills(sessionId),
      ]).timeout(const Duration(seconds: 12));

      final covers = (results[0] as List<Map<String, dynamic>>)
          .map(TableCover.fromJson)
          .toList();
      final coverTotals = results[1] as Map<String, double>;
      final detailedRows = results[2] as List<Map<String, dynamic>>;
      final sessionBills = results[3] as List<Map<String, dynamic>>;
      return _SessionData(
        sessionId: sessionId,
        covers: covers,
        coverTotals: coverTotals,
        detailedRows: detailedRows,
        sessionBills: sessionBills,
      );
    } catch (_) {
      return _sessionCache[sessionId];
    }
  }

  ({List<CounterTableBill> waiting, List<CounterTableBill> running})
  _buildTableBills({
    required List<CafeTable> tables,
    required List<KotMaster> kots,
    required List<UserProfile> users,
    required CompanySettings settings,
  }) {
    final userNames = {for (final u in users) u.id: u.fullName};
    final kotsBySession = <String, List<KotMaster>>{};
    for (final k in kots) {
      if (k.tableSessionId != null) {
        (kotsBySession[k.tableSessionId!] ??= []).add(k);
      }
    }

    final waiting = <CounterTableBill>[];
    final running = <CounterTableBill>[];
    final seenSessions = <String>{};
    final orderedTables = [
      ...tables.where((t) => !t.isMerged || t.isPrimaryInMerge),
      ...tables.where((t) => t.isMerged && !t.isPrimaryInMerge),
    ];

    for (final t in orderedTables) {
      final sid = t.activeSessionId;
      if (!t.isOccupied || sid == null) continue;
      if (!seenSessions.add(sid)) continue;
      final sdata = _sessionCache[sid];
      if (sdata == null) continue;

      final sessionKots = kotsBySession[sid] ?? const <KotMaster>[];
      final waiterId =
          t.activeSessionWaiterId ??
          sessionKots.map((k) => k.waiterId).whereType<String>().firstOrNull;
      final waiterName =
          (t.activeSessionWaiterName?.trim().isNotEmpty == true
              ? t.activeSessionWaiterName!.trim()
              : null) ??
          (waiterId != null ? userNames[waiterId] : null) ??
          'Staff';
      final waiterColor =
          _waiterPalette[waiterName.hashCode.abs() % _waiterPalette.length];

      final billByCover = <String, Map<String, dynamic>>{};
      for (final b in sdata.sessionBills) {
        final cid = b['cover_id'] as String?;
        if (cid == null) continue;
        if (!billByCover.containsKey(cid) || b['status'] == 'open') {
          billByCover[cid] = b;
        }
      }

      final linesByCover = <String, List<CoverLine>>{};
      for (final row in sdata.detailedRows) {
        final cid = row['cover_id'] as String?;
        if (cid == null) continue;
        final rate = (row['rate'] as num?)?.toDouble() ?? 0.0;
        final qty = (row['qty'] as num?)?.toInt() ?? 1;
        final gstRate = (row['gst_rate'] as num?)?.toDouble() ?? 0.0;
        final isTaxable = (row['is_taxable'] as bool?) ?? (gstRate > 0);
        (linesByCover[cid] ??= []).add(
          CoverLine(
            (row['item_name'] as String?) ?? '—',
            qty,
            rate,
            billItemId: row['bill_item_id'] as String?,
            billId: row['bill_id'] as String?,
            itemId: row['item_id'] as String?,
            variantId: row['variant_id'] as String?,
            gstRate: gstRate,
            hsnCode: row['hsn_code'] as String?,
            isTaxable: isTaxable,
          ),
        );
      }

      final allCoverEntries = <CounterCoverEntry>[];
      for (final c in sdata.covers) {
        if (c.isBilled) continue;
        final rawLines = linesByCover[c.id] ?? const <CoverLine>[];
        if (rawLines.isEmpty) continue;
        final mergedLines = _mergeIdenticalCoverLines(rawLines);
        final bmeta = billByCover[c.id];
        final isPrinted =
            (bmeta?['is_printed'] as bool?) == true ||
            ((bmeta?['print_count'] as num?)?.toInt() ?? 0) > 0 ||
            _localState.pulledCoverIds.contains(c.id);
        final printCount =
            (bmeta?['print_count'] as num?)?.toInt() ?? (isPrinted ? 1 : 0);
        final sub = rawLines.fold<double>(0, (s, l) => s + l.amount);
        final total = sdata.coverTotals[c.id] ?? sub;
        final taxAmt = (total - sub).clamp(0.0, double.infinity);

        allCoverEntries.add(
          CounterCoverEntry(
            cover: c,
            lines: mergedLines,
            rawLines: rawLines,
            subtotal: sub,
            taxAmount: taxAmt,
            total: total,
            isPrinted: isPrinted,
            printCount: printCount,
            billId: bmeta?['id'] as String?,
            billNumber: bmeta?['bill_number'] as String?,
            startedAt: c.createdAt ?? t.occupiedSince ?? _now,
          ),
        );
      }

      if (allCoverEntries.isEmpty) continue;

      final waitingCovers = allCoverEntries
          .where(
            (c) =>
                c.isPrinted || _localState.pulledCoverIds.contains(c.cover.id),
          )
          .toList();
      final runningCovers = allCoverEntries
          .where(
            (c) =>
                !c.isPrinted &&
                !_localState.pulledCoverIds.contains(c.cover.id),
          )
          .toList();

      final kotDates = sessionKots
          .map((k) => k.createdAt)
          .whereType<DateTime>()
          .toList();
      final sessionStart = kotDates.isNotEmpty
          ? kotDates.reduce((a, b) => a.isBefore(b) ? a : b)
          : (allCoverEntries.first.startedAt ?? t.occupiedSince ?? _now);

      if (waitingCovers.isNotEmpty) {
        final partial = runningCovers.isNotEmpty;
        final printCount = waitingCovers.fold<int>(
          0,
          (maxP, c) => c.printCount > maxP ? c.printCount : maxP,
        );
        final firstBillNo = waitingCovers
            .map((c) => c.billNumber)
            .where((n) => n != null && n.isNotEmpty)
            .firstOrNull;
        waiting.add(
          CounterTableBill(
            key: partial ? '$sid:waiting' : sid,
            table: t,
            sessionId: sid,
            billNo: firstBillNo ?? 'PRE-${t.displayTableName}',
            waiterName: waiterName,
            waiterId: waiterId,
            waiterColor: waiterColor,
            startedAt: sessionStart,
            isRunning: false,
            isHeld: _localState.heldSessionKeys.contains(sid),
            isPartialCover: partial,
            preBillPrintCount: printCount,
            covers: waitingCovers,
            kots: sessionKots,
          ),
        );
      }

      if (runningCovers.isNotEmpty) {
        final partial = waitingCovers.isNotEmpty;
        running.add(
          CounterTableBill(
            key: '$sid:running',
            table: t,
            sessionId: sid,
            billNo: 'RUN-${t.displayTableName}',
            waiterName: waiterName,
            waiterId: waiterId,
            waiterColor: waiterColor,
            startedAt: sessionStart,
            isRunning: true,
            isHeld: false,
            isPartialCover: partial,
            preBillPrintCount: 0,
            covers: runningCovers,
            kots: sessionKots,
          ),
        );
      }
    }

    return (waiting: waiting, running: running);
  }

  List<CoverLine> _mergeIdenticalCoverLines(List<CoverLine> raw) {
    final map = <String, CoverLine>{};
    for (final l in raw) {
      final k = '${l.itemId ?? l.name}|${l.variantId ?? ''}|${l.rate}';
      final cur = map[k];
      if (cur == null) {
        map[k] = l;
      } else {
        map[k] = CoverLine(
          cur.name,
          cur.qty + l.qty,
          cur.rate,
          billItemId: cur.billItemId,
          billId: cur.billId,
          itemId: cur.itemId,
          variantId: cur.variantId,
          gstRate: cur.gstRate,
          hsnCode: cur.hsnCode,
          isTaxable: cur.isTaxable,
        );
      }
    }
    return map.values.toList();
  }

  List<CounterTargetCover> _resolveTargets({
    required List<CounterTableBill> waiting,
    required List<CounterTableBill> running,
  }) {
    final allBills = [...waiting, ...running];
    if (_mergeKeys.length >= 2) {
      final merged = <CounterTargetCover>[];
      for (final b in waiting) {
        for (final c in b.covers) {
          if (_mergeKeys.contains('${b.sessionId}:${c.cover.id}')) {
            merged.add(CounterTargetCover(bill: b, cover: c));
          }
        }
      }
      if (merged.length >= 2) return merged;
    }

    var selected = allBills.where((b) => b.key == _selectedBillKey).firstOrNull;
    if (selected == null && waiting.isNotEmpty) {
      selected = waiting.first;
    }
    if (selected == null) return const [];

    if (_selectedSingleCoverId != null) {
      final match = selected.covers
          .where((c) => c.cover.id == _selectedSingleCoverId)
          .firstOrNull;
      if (match != null) {
        return [CounterTargetCover(bill: selected, cover: match)];
      }
    }

    return [
      for (final c in selected.covers)
        CounterTargetCover(bill: selected, cover: c),
    ];
  }

  void _toggleCoverMerge(CounterTableBill bill, CounterCoverEntry cover) {
    final mk = '${bill.sessionId}:${cover.cover.id}';
    setState(() {
      if (_mergeKeys.contains(mk)) {
        _mergeKeys.remove(mk);
      } else {
        _mergeKeys.add(mk);
      }
      if (_mergeKeys.isNotEmpty) {
        _selectedBillKey = null;
        _selectedSingleCoverId = null;
      }
    });
  }

  void _toggleWholeTableMerge(CounterTableBill bill) {
    final keys = [
      for (final c in bill.covers) '${bill.sessionId}:${c.cover.id}',
    ];
    final allIn = keys.every(_mergeKeys.contains);
    setState(() {
      if (allIn) {
        _mergeKeys.removeAll(keys);
      } else {
        _mergeKeys.addAll(keys);
        _selectedBillKey = null;
        _selectedSingleCoverId = null;
      }
    });
  }

  Future<void> _pullRunning(
    CounterTableBill runningBill, {
    required bool printPreBill,
    required CompanySettings settings,
  }) async {
    if (!await ensureAccess(context, 'cc.pullRunning')) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    // Cover-aware: if cashier clicked a single cover chip on the running table
    // (e.g. C1), print/move ONLY C1 and keep remaining covers (C2) running.
    final bool pullSingle =
        _selectedBillKey == runningBill.key &&
        _selectedSingleCoverId != null &&
        runningBill.covers.any((c) => c.cover.id == _selectedSingleCoverId);

    final targetCovers = pullSingle
        ? runningBill.covers
              .where((c) => c.cover.id == _selectedSingleCoverId)
              .toList()
        : runningBill.covers;
    if (targetCovers.isEmpty) return;

    setState(() => _busy = true);
    try {
      String billNumber = 'PRE-${runningBill.table.displayTableName}';
      if (printPreBill) {
        final summaries = [for (final c in targetCovers) c.toCoverSummary()];
        final res = await Backend.settleOrPreBillCovers(
          companyId: widget.companyId,
          sessionId: runningBill.sessionId,
          tableId: runningBill.table.sessionHostTableId,
          tableName: runningBill.table.displayTableName,
          billedBy: user.id,
          covers: summaries,
          splitMode: BillSplitMode.combined,
          discountKind: DiscountKind.percent,
          discountValue: 0,
          gstType: settings.gstType,
          roundOffMode: settings.roundOff,
          paymentMode: 'cash',
          printOnly: true,
          waiterId: runningBill.waiterId,
          waiterName: runningBill.waiterName,
        );
        billNumber = res.billNumber;

        final groups = computeBillGroups(
          selectedCovers: summaries,
          splitMode: BillSplitMode.combined,
          discountKind: DiscountKind.percent,
          discountValue: 0,
          gstType: settings.gstType,
          roundOffMode: settings.roundOff,
        );
        if (mounted) {
          await printCounterBillsThermal(
            context,
            companyId: widget.companyId,
            groups: groups,
            billNumber: billNumber,
            settings: settings,
            printOnly: true,
            paymentMode: 'cash',
            tableName: pullSingle
                ? '${runningBill.table.displayTableName} (${targetCovers.first.shortLabel})'
                : runningBill.table.displayTableName,
            discountKind: DiscountKind.percent,
            discountValue: 0,
            waiterName: runningBill.waiterName,
          );
        }
      }

      final nextPulled = Set<String>.from(_localState.pulledCoverIds)
        ..addAll(targetCovers.map((c) => c.cover.id));
      await _saveLocalState(
        CashCounterLocalState(
          heldSessionKeys: _localState.heldSessionKeys,
          pulledCoverIds: nextPulled,
          takeaways: _localState.takeaways,
          nextTokenSeq: _localState.nextTokenSeq,
          mergedBillTags: _localState.mergedBillTags,
          compOrVoidTags: _localState.compOrVoidTags,
        ),
      );

      final stillRunning = runningBill.covers.length > targetCovers.length;
      final waitingKey = stillRunning
          ? '${runningBill.sessionId}:waiting'
          : runningBill.sessionId;

      if (mounted) {
        setState(() {
          if (_tableFilter == CounterTableFilter.running && !stillRunning) {
            _tableFilter = CounterTableFilter.all;
          } else if (printPreBill && stillRunning) {
            _tableFilter = CounterTableFilter.all;
          }
          _selectedBillKey = waitingKey;
          _selectedSingleCoverId = pullSingle
              ? targetCovers.first.cover.id
              : null;
        });
      }

      await _refreshLive(silent: false);
      if (mounted) {
        final label = pullSingle
            ? '${runningBill.table.displayTableName} · ${targetCovers.first.shortLabel}'
            : runningBill.table.displayTableName;
        _showSnack(
          printPreBill
              ? 'Printed $label ($billNumber) & moved to Waiting Bills'
              : 'Opened $label in Waiting Bills',
        );
      }
    } catch (e) {
      if (mounted) _showSnack('Failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _markPaid({
    required List<CounterTargetCover> targets,
    required ComputedTargetTotals totals,
    required CompanySettings settings,
    double? cashTendered,
    SplitPayment? split,
  }) async {
    final payMode = _payModeFor(targets);
    if (targets.isEmpty || payMode == null) return;
    if (!await ensureAccess(context, 'cc.settle')) return;
    if (!mounted) return;
    if (_discEnabled && _discValue > 0) {
      if (!await ensureAccess(context, 'cc.discount')) return;
      if (!mounted) return;
    }
    final isCrossTableOrMultiCoverMerge = _mergeKeys.length >= 2;
    if (isCrossTableOrMultiCoverMerge) {
      if (!await ensureAccess(context, 'cc.merge')) return;
      if (!mounted) return;
    }
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    setState(() => _busy = true);
    try {
      final bySession = <String, List<CounterTargetCover>>{};
      for (final t in targets) {
        (bySession[t.bill.sessionId] ??= []).add(t);
      }

      final createdBillIds = <String>[];
      final createdNumbers = <String>[];
      final mergeLabel = isCrossTableOrMultiCoverMerge
          ? targets.map((t) => t.displayTag).toSet().join(' + ')
          : null;

      final wirePayMode = switch (payMode) {
        'UPI' => 'upi',
        'CARD' => 'card',
        'SPLIT' => 'split',
        _ => 'cash',
      };

      final totalRawSub = targets.fold<double>(
        0,
        (s, t) => s + t.cover.subtotal,
      );

      var splitLeft = split;
      for (final entry in bySession.entries) {
        final sessionTargets = entry.value;
        final bill = sessionTargets.first.bill;
        final summaries = [
          for (final t in sessionTargets) t.cover.toCoverSummary(),
        ];

        // Compute session-level discount when multiple tables are merged.
        DiscountKind effKind = _discEnabled ? _discKind : DiscountKind.percent;
        double effVal = _discEnabled ? _discValue : 0;
        if (bySession.length > 1 &&
            effVal > 0 &&
            effKind == DiscountKind.flat) {
          final sessSub = sessionTargets.fold<double>(
            0,
            (s, t) => s + t.cover.subtotal,
          );
          final share = totalRawSub > 0 ? (sessSub / totalRawSub) : 0.0;
          effVal = (effVal * share * 100).round() / 100.0;
        }

        // Each table settles on its own: give it its part of the Multi cash.
        final sessionSplit = splitLeft?.allocate([
          for (final g in computeBillGroups(
            selectedCovers: summaries,
            splitMode: BillSplitMode.combined,
            discountKind: effKind,
            discountValue: effVal,
            gstType: settings.gstType,
            roundOffMode: settings.roundOff,
            pricesIncludeGst: settings.pricesIncludeGst,
          ))
            g.total,
        ]).first;
        if (splitLeft != null && sessionSplit != null) {
          splitLeft = SplitPayment(
            cash: splitLeft.cash - sessionSplit.cash,
            otherMode: splitLeft.otherMode,
          );
        }

        final res = await Backend.settleOrPreBillCovers(
          companyId: widget.companyId,
          sessionId: bill.sessionId,
          tableId: bill.table.sessionHostTableId,
          tableName: bill.table.displayTableName,
          billedBy: user.id,
          split: sessionSplit,
          covers: summaries,
          splitMode: BillSplitMode.combined,
          discountKind: effKind,
          discountValue: effVal,
          gstType: settings.gstType,
          roundOffMode: settings.roundOff,
          paymentMode: wirePayMode,
          printOnly: false,
          waiterId: bill.waiterId,
          waiterName: bill.waiterName,
        );
        createdBillIds.addAll(res.billIds);
        createdNumbers.add(res.billNumber);
      }

      // Thermal print single combined receipt
      if (mounted) {
        final combinedSummaries = [
          for (final t in targets) t.cover.toCoverSummary(),
        ];
        final groups = computeBillGroups(
          selectedCovers: combinedSummaries,
          splitMode: BillSplitMode.combined,
          discountKind: _discEnabled ? _discKind : DiscountKind.percent,
          discountValue: _discEnabled ? _discValue : 0,
          gstType: settings.gstType,
          roundOffMode: settings.roundOff,
        );
        await printCounterBillsThermal(
          context,
          companyId: widget.companyId,
          groups: groups,
          billNumber: createdNumbers.join('/'),
          settings: settings,
          printOnly: false,
          paymentMode: wirePayMode,
          tableName:
              mergeLabel ??
              (targets.length == 1
                  ? targets.first.displayTag
                  : targets.first.bill.table.displayTableName),
          discountKind: _discEnabled ? _discKind : DiscountKind.percent,
          discountValue: _discEnabled ? _discValue : 0,
          waiterName: targets.first.bill.waiterName,
          cashReceived: cashTendered,
        );
      }

      // Update CashCounterStore tags & cleanup pulled/held markers
      final nextMerged = Map<String, String>.from(_localState.mergedBillTags);
      if (mergeLabel != null) {
        for (final id in createdBillIds) {
          nextMerged[id] = mergeLabel;
        }
      }
      final nextPulled = Set<String>.from(_localState.pulledCoverIds)
        ..removeAll(targets.map((t) => t.cover.cover.id));
      final nextHeld = Set<String>.from(_localState.heldSessionKeys)
        ..removeAll(bySession.keys);

      await _saveLocalState(
        CashCounterLocalState(
          heldSessionKeys: nextHeld,
          pulledCoverIds: nextPulled,
          takeaways: _localState.takeaways,
          nextTokenSeq: _localState.nextTokenSeq,
          mergedBillTags: nextMerged,
          compOrVoidTags: _localState.compOrVoidTags,
        ),
      );

      setState(() {
        _mergeKeys.clear();
        _selectedBillKey = null;
        _selectedSingleCoverId = null;
        _discEnabled = false;
        _discValue = 0;
        _payMode = null;
        _payModeTarget = null;
      });

      await _refreshLive(silent: false);
      if (mounted) {
        _showSnack(
          'Settled ${mergeLabel ?? targets.first.displayTag} · ${formatCounterRs(totals.total)} ($wirePayMode)',
        );
      }
    } catch (e) {
      if (mounted) _showSnack('Settlement failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _toggleHold(CounterTableBill bill) async {
    if (!await ensureAccess(context, 'cc.hold')) return;
    final nextHeld = Set<String>.from(_localState.heldSessionKeys);
    final nowHeld = !nextHeld.contains(bill.sessionId);
    if (nowHeld) {
      nextHeld.add(bill.sessionId);
    } else {
      nextHeld.remove(bill.sessionId);
    }
    await _saveLocalState(
      CashCounterLocalState(
        heldSessionKeys: nextHeld,
        pulledCoverIds: _localState.pulledCoverIds,
        takeaways: _localState.takeaways,
        nextTokenSeq: _localState.nextTokenSeq,
        mergedBillTags: _localState.mergedBillTags,
        compOrVoidTags: _localState.compOrVoidTags,
      ),
    );
    if (mounted) {
      _showSnack(
        nowHeld
            ? '${bill.table.displayTableName} put on Hold'
            : '${bill.table.displayTableName} resumed from Hold',
      );
    }
  }

  Future<void> _markComp(
    CounterTableBill bill,
    CompanySettings settings,
  ) async {
    if (!await ensureAccess(context, 'cc.compVoid')) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final confirmed = await _confirmReason(
      title: 'Mark ${bill.table.displayTableName} Complimentary (100% Off)?',
      actionLabel: 'Mark Complimentary',
      hint: 'e.g. Owner Guest / Service recovery',
    );
    if (confirmed == null) return;

    setState(() => _busy = true);
    try {
      final summaries = [for (final c in bill.covers) c.toCoverSummary()];
      final res = await Backend.settleOrPreBillCovers(
        companyId: widget.companyId,
        sessionId: bill.sessionId,
        tableId: bill.table.sessionHostTableId,
        tableName: bill.table.displayTableName,
        billedBy: user.id,
        covers: summaries,
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.percent,
        discountValue: 100,
        gstType: settings.gstType,
        roundOffMode: settings.roundOff,
        paymentMode: 'cash',
        printOnly: false,
        waiterId: bill.waiterId,
        waiterName: bill.waiterName,
      );

      final nextTags = Map<String, String>.from(_localState.compOrVoidTags);
      for (final id in res.billIds) {
        nextTags[id] = 'COMP';
      }
      final nextHeld = Set<String>.from(_localState.heldSessionKeys)
        ..remove(bill.sessionId);
      await _saveLocalState(
        CashCounterLocalState(
          heldSessionKeys: nextHeld,
          pulledCoverIds: _localState.pulledCoverIds,
          takeaways: _localState.takeaways,
          nextTokenSeq: _localState.nextTokenSeq,
          mergedBillTags: _localState.mergedBillTags,
          compOrVoidTags: nextTags,
        ),
      );
      await _refreshLive(silent: false);
      if (mounted)
        _showSnack('${bill.table.displayTableName} settled as COMPLIMENTARY');
    } catch (e) {
      if (mounted) _showSnack('Failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _voidBill(CounterTableBill bill) async {
    if (!await ensureAccess(context, 'cc.compVoid')) return;
    if (!mounted) return;

    final reason = await _confirmReason(
      title: 'Void / Cancel ${bill.table.displayTableName}?',
      actionLabel: 'Void Bill',
      hint: 'Reason for voiding open bills',
      isDestructive: true,
    );
    if (reason == null) return;

    setState(() => _busy = true);
    try {
      final billIds = bill.covers
          .map((c) => c.billId)
          .whereType<String>()
          .toSet();
      final nextTags = Map<String, String>.from(_localState.compOrVoidTags);
      for (final id in billIds) {
        await Backend.cancelBill(billId: id, reason: reason);
        nextTags[id] = 'VOID';
      }
      final nextHeld = Set<String>.from(_localState.heldSessionKeys)
        ..remove(bill.sessionId);
      await _saveLocalState(
        CashCounterLocalState(
          heldSessionKeys: nextHeld,
          pulledCoverIds: _localState.pulledCoverIds,
          takeaways: _localState.takeaways,
          nextTokenSeq: _localState.nextTokenSeq,
          mergedBillTags: _localState.mergedBillTags,
          compOrVoidTags: nextTags,
        ),
      );
      await _refreshLive(silent: false);
      if (mounted) _showSnack('${bill.table.displayTableName} voided');
    } catch (e) {
      if (mounted) _showSnack('Void failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _openNewTakeaway(CompanySettings settings) async {
    if (!await ensureAccess(context, 'cc.takeaway')) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final tokenStr =
        '#TW-${_localState.nextTokenSeq.toString().padLeft(2, '0')}';
    final result = await showDialog<TakeawayCollectResult>(
      context: context,
      barrierDismissible: false,
      builder: (_) => TakeawayCollectDialog(
        companyId: widget.companyId,
        settings: settings,
        nextToken: tokenStr,
      ),
    );
    if (result == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final billItems = <Map<String, dynamic>>[
        for (final line in result.lines)
          {
            'item_id': line.item.id,
            'variant_id': line.variant?.id,
            'qty': line.qty,
            'rate': line.rate,
            'item_name': line.displayName,
            'hsn_code': line.variant?.hsnCode ?? line.item.hsnCode,
            'gst_rate': line.gstRate,
            'is_taxable': line.item.isTaxable,
            'discount_item': 0,
            'notes': result.note.isEmpty ? null : result.note,
          },
      ];
      if (result.packingCharge > 0) {
        billItems.add({
          'item_id': null,
          'variant_id': null,
          'qty': 1,
          'rate': result.packingCharge,
          'item_name': 'Parcel Packing Charge',
          'hsn_code': null,
          'gst_rate': 0.0,
          'is_taxable': false,
          'discount_item': 0,
          'notes': null,
        });
      }

      final created = await Backend.createBill(
        companyId: widget.companyId,
        billedBy: user.id,
        subtotal: result.subtotal + result.packingCharge,
        taxAmount: result.taxAmount,
        discountAmount: 0,
        totalAmount: result.total,
        paymentMode: result.paymentMode,
        billType: 'takeaway',
        billItems: billItems,
      );

      final billId =
          (created['id'] as String?) ??
          '${DateTime.now().millisecondsSinceEpoch}';
      final billNumber = (created['bill_number'] as String?) ?? tokenStr;
      final kotNo =
          'K-TW-${_localState.nextTokenSeq.toString().padLeft(2, '0')}';

      final ticket = TakeawayOrderTicket(
        id: billId,
        billId: billId,
        token: tokenStr,
        billNumber: billNumber,
        customerName: result.customerName.isEmpty
            ? 'Walk-in'
            : result.customerName,
        customerPhone: result.customerPhone,
        note: result.note,
        paymentMode: result.paymentMode,
        subtotal: result.subtotal,
        taxAmount: result.taxAmount,
        packingCharge: result.packingCharge,
        total: result.total,
        createdAt: DateTime.now(),
        stage: TakeawayPackStage.pending,
        kotNumber: kotNo,
        items: [
          for (final line in result.lines)
            TakeawayTicketItem(
              name: line.displayName,
              qty: line.qty,
              rate: line.rate,
              itemId: line.item.id,
              variantId: line.variant?.id,
              gstRate: line.gstRate,
              isTaxable: line.item.isTaxable,
            ),
        ],
      );

      // Fire KOT + print takeaway bill slip
      if (mounted) {
        final coordinator = ref.read(
          printCoordinatorProvider(widget.companyId),
        );
        unawaited(
          coordinator.printKot(
            KotPrintRequest(
              kotNumber: kotNo,
              time: DateTime.now(),
              tableLabel: 'TAKEAWAY $tokenStr',
              waiterName: user.fullName,
              items: [
                for (final l in result.lines)
                  KotPrintItem(
                    name: l.displayName,
                    qty: l.qty,
                    kitchenName: l.variant?.kitchenName ?? l.item.kitchenName,
                    notes: result.note.isEmpty ? null : result.note,
                  ),
              ],
            ),
          ),
        );
        final cartForPrint = [
          for (final l in result.lines)
            CartItem(item: l.item, variant: l.variant, qty: l.qty),
        ];
        unawaited(
          printCartBillThermal(
            context,
            companyId: widget.companyId,
            billNumber: billNumber,
            cart: cartForPrint,
            subtotal: result.subtotal + result.packingCharge,
            total: result.total,
            paymentMode: result.paymentMode,
            settings: settings,
            cgst: result.taxAmount / 2,
            sgst: result.taxAmount / 2,
            cashReceived: result.cashReceived,
          ),
        );
      }

      await _saveLocalState(
        CashCounterLocalState(
          heldSessionKeys: _localState.heldSessionKeys,
          pulledCoverIds: _localState.pulledCoverIds,
          takeaways: [ticket, ..._localState.takeaways],
          nextTokenSeq: _localState.nextTokenSeq + 1,
          mergedBillTags: _localState.mergedBillTags,
          compOrVoidTags: _localState.compOrVoidTags,
        ),
      );

      setState(() => _mainTab = CounterMainTab.takeaway);
      await _refreshLive(silent: false);
      if (mounted) {
        _showSnack(
          'Collected ${formatCounterRs(result.total)} · Token $tokenStr & KOT $kotNo fired',
        );
      }
    } catch (e) {
      if (mounted) _showSnack('Takeaway failed: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _advanceTakeawayStage(
    TakeawayOrderTicket ticket,
    TakeawayPackStage nextStage,
  ) async {
    if (!await ensureAccess(context, 'cc.packHandover')) return;
    final updated = [
      for (final t in _localState.takeaways)
        if (t.id == ticket.id) t.copyWith(stage: nextStage) else t,
    ];
    await _saveLocalState(
      CashCounterLocalState(
        heldSessionKeys: _localState.heldSessionKeys,
        pulledCoverIds: _localState.pulledCoverIds,
        takeaways: updated,
        nextTokenSeq: _localState.nextTokenSeq,
        mergedBillTags: _localState.mergedBillTags,
        compOrVoidTags: _localState.compOrVoidTags,
      ),
    );
    if (mounted) {
      final verb = switch (nextStage) {
        TakeawayPackStage.readyToPack => 'ready to pack',
        TakeawayPackStage.packed => 'packed for pickup',
        TakeawayPackStage.handedOver => 'handed over to customer',
        TakeawayPackStage.pending => 'moved to cooking',
      };
      _showSnack('${ticket.token} marked $verb');
    }
  }

  Future<void> _previewTableTargets({
    required List<CounterTargetCover> targets,
    required ComputedTargetTotals totals,
    required CompanySettings settings,
  }) async {
    if (targets.isEmpty) return;
    if (!await ensureAccess(context, 'cc.reprint')) return;
    if (!mounted) return;

    final identity = await ref.read(
      printIdentityProvider(widget.companyId).future,
    );
    if (!mounted) return;

    final first = targets.first.bill;
    final label = targets.map((t) => t.displayTag).toSet().join(' + ');
    final billNo = first.isRunning
        ? 'EST-${first.table.displayTableName}'
        : first.billNo;

    final printData = BillPrintData(
      companyName: identity.company.name,
      address: identity.company.address,
      phone: identity.company.phone,
      gstin: identity.company.gstin,
      fssai: identity.company.fssai,
      upiId: identity.company.upiId,
      gstType: settings.gstType,
      billNo: billNo,
      dateTime: DateTime.now(),
      tableLabel: label,
      waiterName: first.waiterName,
      lines: [
        for (final entry in totals.lines)
          BillPrintLine(
            name: totals.lines.any((l) => l.tag != entry.tag)
                ? '${entry.line.name} [${entry.tag}]'
                : entry.line.name,
            qty: entry.line.qty,
            rate: entry.line.rate,
            hsn: entry.line.hsnCode,
          ),
      ],
      subtotal: totals.subtotal,
      discountLabel: _discEnabled && _discValue > 0 ? 'Discount' : null,
      discountAmount: totals.discountAmount,
      cgst: totals.cgst,
      sgst: totals.sgst,
      serviceCharge: totals.serviceCharge,
      roundOff: totals.roundOff,
      total: totals.total,
      isPaid: false,
    );

    await showDialog<void>(
      context: context,
      builder: (_) => CounterReceiptPreviewDialog(
        title: 'Preview · $label',
        billData: printData,
        flags: const PrintFlags(),
        onSendToPrinter: () async {
          final summaries = [for (final t in targets) t.cover.toCoverSummary()];
          final groups = computeBillGroups(
            selectedCovers: summaries,
            splitMode: BillSplitMode.combined,
            discountKind: _discEnabled ? _discKind : DiscountKind.percent,
            discountValue: _discEnabled ? _discValue : 0,
            gstType: settings.gstType,
            roundOffMode: settings.roundOff,
          );
          await printCounterBillsThermal(
            context,
            companyId: widget.companyId,
            groups: groups,
            billNumber: billNo,
            settings: settings,
            printOnly: true,
            paymentMode:
                (_payModeFor(targets) ?? settings.effectiveDefaultPaymentMode)
                    .toLowerCase(),
            tableName: label,
            discountKind: _discEnabled ? _discKind : DiscountKind.percent,
            discountValue: _discEnabled ? _discValue : 0,
            waiterName: first.waiterName,
            isDuplicate: true,
          );
        },
      ),
    );
  }

  Future<void> _previewTakeawaySlip(
    TakeawayOrderTicket ticket,
    CompanySettings settings,
  ) async {
    if (!await ensureAccess(context, 'cc.reprint')) return;
    if (!mounted) return;
    final identity = await ref.read(
      printIdentityProvider(widget.companyId).future,
    );
    if (!mounted) return;

    final billData = BillPrintData(
      companyName: identity.company.name,
      address: identity.company.address,
      phone: identity.company.phone,
      gstin: identity.company.gstin,
      fssai: identity.company.fssai,
      upiId: identity.company.upiId,
      gstType: settings.gstType,
      billNo: ticket.billNumber,
      dateTime: ticket.createdAt,
      tableLabel: 'TAKEAWAY ${ticket.token}',
      waiterName: ticket.customerName,
      lines: [
        for (final i in ticket.items)
          BillPrintLine(name: i.name, qty: i.qty, rate: i.rate),
        if (ticket.packingCharge > 0)
          BillPrintLine(
            name: 'Packing Charge',
            qty: 1,
            rate: ticket.packingCharge,
          ),
      ],
      subtotal: ticket.subtotal + ticket.packingCharge,
      cgst: ticket.taxAmount / 2,
      sgst: ticket.taxAmount / 2,
      total: ticket.total,
      paymentMode: ticket.paymentMode.toUpperCase(),
      isPaid: true,
    );

    await showDialog<void>(
      context: context,
      builder: (_) => CounterReceiptPreviewDialog(
        title: 'Takeaway Slip · ${ticket.token}',
        billData: billData,
        flags: const PrintFlags(),
      ),
    );
  }

  Future<void> _reprintSettledBill(Bill bill, CompanySettings settings) async {
    if (!await ensureAccess(context, 'cc.reprint')) return;
    if (!mounted) return;
    final identity = await ref.read(
      printIdentityProvider(widget.companyId).future,
    );
    if (!mounted) return;

    final tw = _localState.takeaways
        .where((t) => t.billId == bill.id)
        .firstOrNull;

    final lines = bill.items.isNotEmpty
        ? [
            for (final i in bill.items)
              BillPrintLine(name: i.itemName ?? '—', qty: i.qty, rate: i.rate),
          ]
        : [
            for (final i in (tw?.items ?? const <TakeawayTicketItem>[]))
              BillPrintLine(name: i.name, qty: i.qty, rate: i.rate),
          ];

    final billNo = bill.billNumber ?? bill.id.substring(0, 6);
    final billData = BillPrintData(
      companyName: identity.company.name,
      address: identity.company.address,
      phone: identity.company.phone,
      gstin: identity.company.gstin,
      fssai: identity.company.fssai,
      upiId: identity.company.upiId,
      gstType: settings.gstType,
      billNo: billNo,
      dateTime: bill.createdAt ?? _now,
      tableLabel:
          _localState.mergedBillTags[bill.id] ??
          bill.tableName ??
          (tw != null ? 'TAKEAWAY ${tw.token}' : null),
      lines: lines,
      subtotal: bill.subtotal,
      discountAmount: bill.discountAmount,
      cgst: bill.taxAmount / 2,
      sgst: bill.taxAmount / 2,
      total: bill.totalAmount,
      paymentMode: bill.paymentMode.toUpperCase(),
      isPaid: true,
      isDuplicate: true,
    );

    await showDialog<void>(
      context: context,
      builder: (_) => CounterReceiptPreviewDialog(
        title: 'Reprint · $billNo',
        billData: billData,
        flags: const PrintFlags(),
        onSendToPrinter: () => Backend.reprintBill(bill.id),
      ),
    );
  }

  Future<void> _showUpiQr(double amount, String title) async {
    final identity = await ref.read(
      printIdentityProvider(widget.companyId).future,
    );
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (_) => CounterUpiQrDialog(
        title: title,
        amount: amount,
        companyName: identity.company.name,
        upiId: identity.company.upiId,
      ),
    );
  }

  Future<String?> _confirmReason({
    required String title,
    required String actionLabel,
    required String hint,
    bool isDestructive = false,
  }) async {
    final ctrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) {
        final s = CashCounterStyle(ctx);
        return AlertDialog(
          backgroundColor: s.surface,
          title: Text(title, style: s.head(15)),
          content: TextField(
            controller: ctrl,
            decoration: InputDecoration(
              labelText: 'Reason / Note',
              hintText: hint,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: isDestructive
                    ? s.danger
                    : CashCounterStyle.brand,
              ),
              onPressed: () => Navigator.of(
                ctx,
              ).pop(ctrl.text.trim().isEmpty ? actionLabel : ctrl.text.trim()),
              child: Text(actionLabel),
            ),
          ],
        );
      },
    );
  }

  void _showSnack(String msg, {bool isError = false}) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: isError);
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final access = ref.watch(currentAccessProvider);
    final user = ref.watch(authStateProvider).value;
    final settings =
        ref.watch(companySettingsProvider(widget.companyId)).value ??
        CompanySettings.defaultsFor(widget.companyId);

    final tablesAsync = ref.watch(tablesProvider(widget.companyId));
    final kotsAsync = ref.watch(activeKotsProvider(widget.companyId));
    final billsAsync = ref.watch(billsProvider(widget.companyId));
    final users =
        ref.watch(companyUsersProvider(widget.companyId)).value ??
        const <UserProfile>[];
    final regState = ref.watch(cashRegisterProvider(widget.companyId));

    final tables = tablesAsync.value ?? const <CafeTable>[];
    final kots = kotsAsync.value ?? const <KotMaster>[];
    final bills = billsAsync.value ?? const <Bill>[];

    if (tablesAsync.hasValue) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _syncSessions(tables);
      });
    }

    final built = _buildTableBills(
      tables: tables,
      kots: kots,
      users: users,
      settings: settings,
    );

    final targets = _resolveTargets(
      waiting: built.waiting,
      running: built.running,
    );
    final isMerged = _mergeKeys.length >= 2 && targets.length >= 2;
    final computedTotals = computeTargetsTotals(
      targets: targets,
      discountKind: _discEnabled ? _discKind : DiscountKind.percent,
      discountValue: _discEnabled ? _discValue : 0,
      gstType: settings.gstType,
      roundOffMode: settings.roundOff,
      serviceChargePercent: settings.serviceChargePercent,
    );

    final kotsByNumber = {for (final k in kots) k.kotNumber: k};
    final activeTakeawayCount = _localState.takeaways.where((t) {
      if (t.stage == TakeawayPackStage.handedOver) return false;
      return true;
    }).length;
    final settledCount = bills
        .where((b) => b.status == 'paid' || b.status == 'cancelled')
        .length;
    final sessionClosedCount = watchSessionClosures(
      ref,
      widget.companyId,
    ).liveClosedCount;

    final openReg = regState.liveOpenSession;
    final todayPaid = bills.where((b) => b.status == 'paid').toList();
    final cashTotal =
        openReg?.cashSales ??
        todayPaid.fold<double>(0, (sum, b) => sum + b.paidBy('cash'));
    final upiTotal =
        openReg?.upiSales ??
        todayPaid.fold<double>(0, (sum, b) => sum + b.paidBy('upi'));
    final cardTotal =
        openReg?.cardSales ??
        todayPaid.fold<double>(
          0,
          (sum, b) => sum + b.paidBy('card') + b.paidBy('split'),
        );
    final drawerTotal = openReg?.expectedDrawerCash ?? cashTotal;

    final takeawaysByBillId = {
      for (final t in _localState.takeaways) t.billId: t,
    };

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.f2): () =>
            _openNewTakeaway(settings),
        const SingleActivator(LogicalKeyboardKey.slash): () =>
            _searchFocus.requestFocus(),
      },
      child: Focus(
        autofocus: true,
        child: Scaffold(
          backgroundColor: s.bg,
          body: Column(
            children: [
              _buildHeader(
                s,
                access: access,
                openRegLabel: openReg != null
                    ? '${openReg.registerNo} · ${openReg.shiftLabel}'
                    : 'No Shift Open',
                hasOpenReg: openReg != null,
                drawerTotal: drawerTotal,
                cashTotal: cashTotal,
                upiTotal: upiTotal,
                cardTotal: cardTotal,
                waitingCount: built.waiting.length,
                takeawayCount: activeTakeawayCount,
                settledCount: settledCount,
                sessionClosedCount: sessionClosedCount,
                settings: settings,
                staffName: user?.fullName ?? 'Cashier',
                todayBills: bills,
              ),
              Expanded(
                child: switch (_mainTab) {
                  CounterMainTab.tables => _buildTablesSplitBody(
                    s,
                    waiting: built.waiting,
                    running: built.running,
                    targets: targets,
                    isMerged: isMerged,
                    totals: computedTotals,
                    settings: settings,
                    access: access,
                  ),
                  CounterMainTab.takeaway => TakeawayBoardPane(
                    tickets: _localState.takeaways,
                    kotsByNumber: kotsByNumber,
                    viewMode: _takeawayViewMode,
                    sort: _takeawaySort,
                    searchQuery: _searchQuery,
                    canCreate: access.can('cc.takeaway'),
                    canPackHandover: access.can('cc.packHandover'),
                    canReprint: access.can('cc.reprint'),
                    now: _now,
                    onViewModeChanged: (m) =>
                        setState(() => _takeawayViewMode = m),
                    onSortChanged: (so) => setState(() => _takeawaySort = so),
                    onNewTakeaway: () => _openNewTakeaway(settings),
                    onAdvanceStage: _advanceTakeawayStage,
                    onViewSlip: (t) => _previewTakeawaySlip(t, settings),
                  ),
                  CounterMainTab.settled => SettledLedgerPane(
                    bills: bills,
                    mergedTags: _localState.mergedBillTags,
                    compVoidTags: _localState.compOrVoidTags,
                    takeawaysByBillId: takeawaysByBillId,
                    filterKind: _settledFilter,
                    timeFilter: _settledTimeFilter,
                    searchQuery: _searchQuery,
                    canReprint: access.can('cc.reprint'),
                    now: _now,
                    onFilterKindChanged: (k) =>
                        setState(() => _settledFilter = k),
                    onTimeFilterChanged: (tf) =>
                        setState(() => _settledTimeFilter = tf),
                    onReprintBill: (b) => _reprintSettledBill(b, settings),
                  ),
                  CounterMainTab.sessionClose => SessionItemClosurePane(
                    companyId: widget.companyId,
                    permissionKey: 'cc.itemClose',
                  ),
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    CashCounterStyle s, {
    required Access access,
    required String openRegLabel,
    required bool hasOpenReg,
    required double drawerTotal,
    required double cashTotal,
    required double upiTotal,
    required double cardTotal,
    required int waitingCount,
    required int takeawayCount,
    required int settledCount,
    required int sessionClosedCount,
    required CompanySettings settings,
    required String staffName,
    required List<Bill> todayBills,
  }) {
    return Container(
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(bottom: BorderSide(color: s.border)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  minWidth: MediaQuery.of(context).size.width - 32,
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: s.brandSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.countertops_rounded,
                        color: CashCounterStyle.brand,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Cash Counter', style: s.head(16)),
                        Text(
                          'Table Settlement & Prepaid Takeaway',
                          style: s.body(11, color: s.muted),
                        ),
                      ],
                    ),
                    const SizedBox(width: 12),
                    CounterPillBadge(
                      label: openRegLabel,
                      dotColor: hasOpenReg ? s.success : s.warning,
                      bg: hasOpenReg ? s.successBg : s.warningBg,
                      fg: hasOpenReg ? s.success : s.warning,
                      fontSize: 11,
                    ),
                    const SizedBox(width: 12),
                    _kpiPill(s, 'Drawer', drawerTotal, s.brandSoft, s.brandInk),
                    const SizedBox(width: 6),
                    _kpiPill(s, 'Cash', cashTotal, s.successBg, s.success),
                    const SizedBox(width: 6),
                    _kpiPill(s, 'UPI', upiTotal, s.infoBg, s.info),
                    const SizedBox(width: 6),
                    _kpiPill(s, 'Card', cardTotal, s.purpleBg, s.purpleInk),
                    const SizedBox(width: 14),
                    if (access.can('cc.cashMovement'))
                      OutlinedButton.icon(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => CounterCashMovementDialog(
                            companyId: widget.companyId,
                            staffName: staffName,
                          ),
                        ),
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          side: BorderSide(color: s.border),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        icon: const Icon(Icons.swap_vert_rounded, size: 15),
                        label: Text(
                          '± Cash In/Out',
                          style: s.body(11.5, weight: FontWeight.w700),
                        ),
                      ),
                    const SizedBox(width: 6),
                    OutlinedButton.icon(
                      onPressed: () => showDialog<void>(
                        context: context,
                        builder: (_) => CounterShiftSummaryDialog(
                          companyId: widget.companyId,
                          todayBills: todayBills,
                        ),
                      ),
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                        side: BorderSide(color: s.border),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(9),
                        ),
                      ),
                      icon: const Icon(Icons.summarize_outlined, size: 15),
                      label: Text(
                        'Z-Report',
                        style: s.body(11.5, weight: FontWeight.w700),
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (access.can('cc.takeaway'))
                      FilledButton.icon(
                        onPressed: () => _openNewTakeaway(settings),
                        style: FilledButton.styleFrom(
                          backgroundColor: CashCounterStyle.brand,
                          foregroundColor: Colors.white,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 9,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                        icon: const Icon(Icons.add_rounded, size: 16),
                        label: Text(
                          'New Takeaway (F2)',
                          style: s.body(
                            11.5,
                            weight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
          // Nav strip: 3 main tabs + live clock + cozy/compact card size toggle + search (/)
          Container(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            decoration: BoxDecoration(
              color: s.tint,
              border: Border(top: BorderSide(color: s.border)),
            ),
            child: Row(
              children: [
                _mainNavTab(
                  s,
                  tab: CounterMainTab.tables,
                  label: '🍽️ Table Bills',
                  count: waitingCount,
                ),
                const SizedBox(width: 8),
                _mainNavTab(
                  s,
                  tab: CounterMainTab.takeaway,
                  label: '🛍️ Takeaway Bills',
                  count: takeawayCount,
                ),
                const SizedBox(width: 8),
                _mainNavTab(
                  s,
                  tab: CounterMainTab.settled,
                  label: '✅ Settled',
                  count: settledCount,
                ),
                if (access.can('cc.itemClose') || sessionClosedCount > 0) ...[
                  const SizedBox(width: 8),
                  _mainNavTab(
                    s,
                    tab: CounterMainTab.sessionClose,
                    label: '🚫 Session Close',
                    count: sessionClosedCount,
                  ),
                ],
                const Spacer(),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: s.surface,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: s.border),
                  ),
                  child: Text(
                    '🕒 ${formatCounterClock(_now)}',
                    style: s.mono(11.5, weight: FontWeight.w800),
                  ),
                ),
                const SizedBox(width: 8),
                if (_mainTab == CounterMainTab.tables)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: InkWell(
                      onTap: () => setState(() => _cozyCards = !_cozyCards),
                      borderRadius: BorderRadius.circular(8),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: _cozyCards ? s.brandSoft : s.surface,
                          borderRadius: BorderRadius.circular(8),
                          border: Border.all(color: s.border),
                        ),
                        child: Text(
                          _cozyCards ? 'Cozy Cards' : 'Dense Grid',
                          style: s.body(11, weight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                SizedBox(
                  width: 240,
                  height: 32,
                  child: TextField(
                    controller: _searchCtrl,
                    focusNode: _searchFocus,
                    onChanged: (v) => setState(() => _searchQuery = v),
                    style: s.body(12),
                    decoration: InputDecoration(
                      hintText: 'Search table, cover, bill, token ( / )',
                      hintStyle: s.body(11.5, color: s.muted),
                      prefixIcon: const Icon(Icons.search_rounded, size: 16),
                      suffixIcon: _searchQuery.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close_rounded, size: 15),
                              onPressed: () {
                                _searchCtrl.clear();
                                setState(() => _searchQuery = '');
                              },
                            ),
                      filled: true,
                      fillColor: s.surface,
                      contentPadding: const EdgeInsets.symmetric(vertical: 0),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(9),
                        borderSide: BorderSide(color: s.border),
                      ),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Refresh Live Data',
                  onPressed: () => _refreshLive(silent: false),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _kpiPill(
    CashCounterStyle s,
    String label,
    double amount,
    Color bg,
    Color fg,
  ) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        children: [
          MoneyText(
            '$label ',
            style: s.body(10.5, weight: FontWeight.w700, color: fg),
          ),
          MoneyText(
            formatCounterRs(amount),
            style: s.mono(11.5, weight: FontWeight.w800, color: fg),
          ),
        ],
      ),
    );
  }

  Widget _mainNavTab(
    CashCounterStyle s, {
    required CounterMainTab tab,
    required String label,
    required int count,
  }) {
    final active = _mainTab == tab;
    return InkWell(
      onTap: () => setState(() => _mainTab = tab),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: active ? s.ink : s.surface,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: active ? s.ink : s.border),
        ),
        child: Row(
          children: [
            MoneyText(
              label,
              style: s.body(
                12,
                weight: FontWeight.w800,
                color: active ? s.surface : s.ink,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: active ? Colors.white.withValues(alpha: 0.2) : s.soft,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: s.mono(
                  10.5,
                  weight: FontWeight.w800,
                  color: active ? s.surface : s.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildTablesSplitBody(
    CashCounterStyle s, {
    required List<CounterTableBill> waiting,
    required List<CounterTableBill> running,
    required List<CounterTargetCover> targets,
    required bool isMerged,
    required ComputedTargetTotals totals,
    required CompanySettings settings,
    required Access access,
  }) {
    final rightWidth = MediaQuery.of(context).size.width >= 1180
        ? 410.0
        : 370.0;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(
          child: TableBillsPane(
            waitingBills: waiting,
            runningBills: running,
            filter: _tableFilter,
            sort: _tableSort,
            waiterFilter: _waiterFilter,
            searchQuery: _searchQuery,
            selectedBillKey: targets.isNotEmpty && !isMerged
                ? targets.first.bill.key
                : null,
            selectedSingleCoverId: _selectedSingleCoverId,
            mergeKeys: _mergeKeys,
            cozyCards: _cozyCards,
            canMerge: access.can('cc.merge'),
            canPullRunning: access.can('cc.pullRunning'),
            now: _now,
            onFilterChanged: (f) => setState(() => _tableFilter = f),
            onSortChanged: (so) => setState(() => _tableSort = so),
            onWaiterFilterChanged: (w) => setState(() => _waiterFilter = w),
            onSelectBill: (b) => setState(() {
              _mergeKeys.clear();
              _selectedBillKey = b.key;
              _selectedSingleCoverId = null;
            }),
            onSelectRunningCover: (b, c) => setState(() {
              _mergeKeys.clear();
              _selectedBillKey = b.key;
              _selectedSingleCoverId = c.cover.id;
            }),
            onToggleCoverMerge: _toggleCoverMerge,
            onToggleWholeTableMerge: _toggleWholeTableMerge,
            onClearMerge: () => setState(() => _mergeKeys.clear()),
            onPullRunning: (b, {required printPreBill}) =>
                _pullRunning(b, printPreBill: printPreBill, settings: settings),
            onOpenRunningInPanel: (b) => setState(() {
              _mergeKeys.clear();
              _selectedBillKey = b.key;
              _selectedSingleCoverId = null;
            }),
          ),
        ),
        SizedBox(
          width: rightWidth,
          child: SettlementInspectorPane(
            targets: targets,
            isMerged: isMerged,
            totals: totals,
            settings: settings,
            selectedSingleCoverId: _selectedSingleCoverId,
            discEnabled: _discEnabled,
            discKind: _discKind,
            discValue: _discValue,
            payMode: _payModeFor(targets),
            canDiscount: access.can('cc.discount'),
            canSettle: access.can('cc.settle'),
            canHold: access.can('cc.hold'),
            canCompVoid: access.can('cc.compVoid'),
            canReprint: access.can('cc.reprint'),
            canPullRunning: access.can('cc.pullRunning'),
            busy: _busy,
            now: _now,
            onSelectCover: (cid) =>
                setState(() => _selectedSingleCoverId = cid),
            onToggleDiscount: () async {
              if (!_discEnabled) {
                if (!await ensureAccess(context, 'cc.discount')) return;
              }
              if (!mounted) return;
              setState(() {
                _discEnabled = !_discEnabled;
                if (!_discEnabled) _discValue = 0;
              });
            },
            onDiscKindChanged: (k) => setState(() => _discKind = k),
            onDiscValueChanged: (v) => setState(() => _discValue = v),
            onPayModeChanged: (m) => setState(() {
              _payMode = m;
              _payModeTarget = _targetKey(targets);
            }),
            onClearMerge: () => setState(() => _mergeKeys.clear()),
            onToggleHold: _toggleHold,
            onMarkComp: (b) => _markComp(b, settings),
            onVoidBill: _voidBill,
            onShowQr: _showUpiQr,
            onPreviewPrint: () => _previewTableTargets(
              targets: targets,
              totals: totals,
              settings: settings,
            ),
            onPrintAndMoveToWaiting: (b) =>
                _pullRunning(b, printPreBill: true, settings: settings),
            onMarkPaid: (cashTendered, split) => _markPaid(
              targets: targets,
              totals: totals,
              settings: settings,
              cashTendered: cashTendered,
              split: split,
            ),
          ),
        ),
      ],
    );
  }
}

class _SessionData {
  const _SessionData({
    required this.sessionId,
    required this.covers,
    required this.coverTotals,
    required this.detailedRows,
    required this.sessionBills,
  });

  final String sessionId;
  final List<TableCover> covers;
  final Map<String, double> coverTotals;
  final List<Map<String, dynamic>> detailedRows;
  final List<Map<String, dynamic>> sessionBills;
}
