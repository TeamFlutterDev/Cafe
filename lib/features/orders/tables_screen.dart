import 'dart:async';
import 'package:cafe/core/widgets/saved_dialog.dart';
import 'dart:math' show min;

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/core/widgets/network_error_view.dart';
import 'package:cafe/core/widgets/window_class.dart';
import 'package:cafe/features/orders/order_composer_screen.dart';
import 'package:cafe/features/orders/widgets/payment_dialog.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

/// Tables management screen
class TablesScreen extends ConsumerStatefulWidget {
  final String companyId;
  const TablesScreen({super.key, required this.companyId});

  @override
  ConsumerState<TablesScreen> createState() => _TablesScreenState();
}

class _TablesScreenState extends ConsumerState<TablesScreen> {
  /// How long a paid cover stays visible in the table panel.
  static const _billedVisibleFor = Duration(minutes: 10);

  TableFilter _filter = TableFilter.all;
  CafeTable? _table;
  String? _sessionId;

  bool _loading = false;
  bool _busy = false;
  List<TableCover> _covers = [];
  Map<String, double> _totals = {};
  List<Map<String, dynamic>> _items = [];
  Set<String> _recentlyPaid = {};

  /// Drops expired paid covers and keeps the "seated" times current.
  late final Timer _ticker;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!mounted) return;
      setState(() {});
      final sid = _sessionId;
      if (sid != null && !_busy && _covers.any((c) => c.isBilled)) {
        _load(sid, quiet: true);
      }
    });
  }

  @override
  void dispose() {
    _ticker.cancel();
    super.dispose();
  }

  void _select(CafeTable table) {
    setState(() {
      _table = table;
      _sessionId = table.isOccupied ? table.activeSessionId : null;
      _covers = [];
      _totals = {};
      _items = [];
      _recentlyPaid = {};
      _loading = false;
    });
    final sid = _sessionId;
    if (sid != null) _load(sid);
  }

  void _close() => setState(() {
    _table = null;
    _sessionId = null;
  });

  Future<void> _load(String sessionId, {bool quiet = false}) async {
    if (!quiet) setState(() => _loading = true);
    try {
      final results = await Future.wait([
        Backend.getCoversForSession(sessionId),
        Backend.getCoverTotals(sessionId),
        Backend.getDetailedItemsForSession(sessionId),
      ]);
      final covers = (results[0] as List<Map<String, dynamic>>)
          .map(TableCover.fromJson)
          .toList();

      // bill_date is stamped at payment time, so "bills dated in the last ten
      // minutes" are the covers that should still be shown as paid.
      var recent = <String>{};
      if (covers.any((c) => c.isBilled)) {
        final bills = await Backend.getBills(
          widget.companyId,
          startDate: DateTime.now().subtract(_billedVisibleFor),
        );
        recent = {
          for (final b in bills)
            if (b['status'] == 'paid' && b['cover_id'] != null)
              b['cover_id'] as String,
        };
      }

      if (!mounted || _sessionId != sessionId) return;
      setState(() {
        _covers = covers;
        _totals = results[1] as Map<String, double>;
        _items = results[2] as List<Map<String, dynamic>>;
        _recentlyPaid = recent;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || _sessionId != sessionId) return;
      setState(() => _loading = false);
      if (!quiet) AppFeedback.error(context, e);
    }
  }

  List<CoverLine> _linesFor(String coverId) {
    final merged = <String, CoverLine>{};
    for (final item in _items.where((i) => i['cover_id'] == coverId)) {
      final name = item['item_name'] as String? ?? '—';
      final qty = (item['qty'] as num?)?.toInt() ?? 1;
      final rate = (item['rate'] as num?)?.toDouble() ?? 0;
      final key = '$name|$rate';
      merged[key] = CoverLine(name, (merged[key]?.qty ?? 0) + qty, rate);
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
      if (cover.isActive) {
        open.add(
          CoverSummary(
            cover: cover,
            lines: lines,
            total: _totals[cover.id] ?? 0,
            paid: false,
          ),
        );
      } else if (cover.isBilled && _recentlyPaid.contains(cover.id)) {
        paid.add(
          CoverSummary(
            cover: cover,
            lines: lines,
            total: lines.fold(0, (a, l) => a + l.amount),
            paid: true,
          ),
        );
      }
    }
    return [...open, ...paid];
  }

  Future<void> _openOrder({CoverSummary? existing}) async {
    final table = _table;
    if (table == null) return;
    final sid = _sessionId;
    final number =
        existing?.cover.coverNumber ??
        _covers.fold<int>(0, (a, c) => c.coverNumber > a ? c.coverNumber : a) +
            1;

    ref.read(cartProvider(table.id).notifier).clear();
    final result = await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<OrderResult>(
        builder: (_) => OrderComposerScreen(
          companyId: widget.companyId,
          table: table,
          coverNumber: number,
          coverLabel: existing?.cover.displayName ?? 'Cover $number',
          coverId: existing?.cover.id,
          newCoverSessionId: existing == null ? sid : null,
          sessionId: sid,
          sent: existing?.lines ?? const [],
          sentTotal: existing?.total ?? 0,
        ),
      ),
    );
    if (!mounted || _table?.id != table.id) return;
    if (result == null) {
      if (sid != null) await _load(sid, quiet: true);
      return;
    }

    ref.invalidate(tablesProvider(widget.companyId));
    setState(() {
      _sessionId = result.sessionId;
      // A free table is now occupied; patch it until the provider refreshes.
      if (!table.isOccupied) {
        _table = CafeTable(
          id: table.id,
          companyId: table.companyId,
          tableNumber: table.tableNumber,
          section: table.section,
          seatingCapacity: table.seatingCapacity,
          isActive: table.isActive,
          isOccupied: true,
          activeSessionId: result.sessionId,
          occupiedSince: DateTime.now(),
        );
      }
    });
    await _load(result.sessionId);
    if (!mounted) return;
    if (!result.bill) {
      final coverName = existing?.cover.displayName ?? 'Cover $number';
      showSavedDialog(
        context,
        message: 'KOT sent to kitchen.',
        slipTitle: 'Kitchen order (KOT)',
        table: [
          ['Item', 'Qty'],
          for (final (name, qty) in result.sent) [name, '$qty'],
        ],
        total: ('Items', '${result.sent.fold(0, (a, l) => a + l.$2)}'),
        details: [('Table', table.tableName), ('Cover', coverName)],
      );
      return;
    }
    for (final c in _summaries) {
      if (c.cover.id == result.coverId && !c.paid) {
        await _billCover(c);
        return;
      }
    }
  }

  Future<void> _billCover(CoverSummary c) =>
      _pay([c], c.cover.displayName, c.total);

  Future<void> _billTable(List<CoverSummary> open, double total) =>
      _pay(open, 'Table ${_table?.tableName ?? ''}', total);

  Future<void> _pay(
    List<CoverSummary> covers,
    String title,
    double total,
  ) async {
    final sessionId = _sessionId;
    if (sessionId == null || total <= 0 || _busy) return;
    final mode = await showDialog<String>(
      context: context,
      builder: (_) => PaymentDialog(total: total, coverName: title),
    );
    if (mode == null || !mounted) return;

    setState(() => _busy = true);
    try {
      // The backend closes the table once no cover is active, so covers that
      // never ordered must go when the last real bill is being paid.
      final paying = covers.map((c) => c.cover.id).toSet();
      final lastBill = _totals.keys.every(paying.contains);
      if (lastBill) {
        for (final cover in _covers) {
          if (cover.isActive &&
              !_totals.containsKey(cover.id) &&
              _linesFor(cover.id).isEmpty) {
            await Backend.deleteCover(cover.id);
          }
        }
      }
      for (final c in covers) {
        await Backend.checkoutCover(
          coverId: c.cover.id,
          sessionId: sessionId,
          paymentMode: mode,
        );
      }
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
      showSavedDialog(
        context,
        message: '$title paid.',
        slipTitle: 'Bill',
        table: slipTable,
        summary: [
          ('Subtotal', rupees(subtotal)),
          if (tax >= 0.01) ('Tax', rupees(tax)),
        ],
        total: ('TOTAL', rupees(total)),
        details: [('For', title), ('Payment', mode)],
      );
    } catch (e) {
      if (!mounted) return;
      AppFeedback.error(context, e);
      ref.invalidate(tablesProvider(widget.companyId));
      await _load(sessionId, quiet: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Compares table numbers so "T2" sorts before "T10" (numeric-aware).
  int _naturalTableCompare(String a, String b) {
    final na = int.tryParse(a.replaceAll(RegExp(r'[^0-9]'), ''));
    final nb = int.tryParse(b.replaceAll(RegExp(r'[^0-9]'), ''));
    if (na != null && nb != null && na != nb) return na.compareTo(nb);
    return a.toLowerCase().compareTo(b.toLowerCase());
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final tablesAsync = ref.watch(tablesProvider(widget.companyId));
    final selected = _table;
    // Prefer the freshly fetched row so seated time and status stay current.
    final table = selected == null
        ? null
        : tablesAsync.value
                  ?.where((t) => t.id == selected.id && t.isOccupied)
                  .firstOrNull ??
              selected;

    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
              decoration: BoxDecoration(
                color: s.panel,
                border: Border(bottom: BorderSide(color: s.line)),
              ),
              child: Row(
                children: [
                  if (!context.isWideWindow)
                    IconButton(
                      icon: const Icon(Icons.menu_rounded),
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
                    style: s.text(20, weight: FontWeight.w800),
                  ),
                  const Spacer(),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded),
                    tooltip: 'Refresh',
                    onPressed: () {
                      ref.invalidate(tablesProvider(widget.companyId));
                      final sid = _sessionId;
                      if (sid != null) _load(sid, quiet: true);
                    },
                  ),
                ],
              ),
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
                            return _naturalTableCompare(
                              a.tableNumber,
                              b.tableNumber,
                            );
                          });
                        return TablesFloor(
                          tables: sorted,
                          filter: _filter,
                          onFilter: (f) => setState(() => _filter = f),
                          selectedId: _table?.id,
                          onTap: _select,
                        );
                      },
                      loading: () =>
                          const Center(child: CircularProgressIndicator()),
                      error: (e, _) => NetworkErrorView(
                        error: e,
                        onRetry: () =>
                            ref.invalidate(tablesProvider(widget.companyId)),
                      ),
                    ),
                  ),
                  if (table != null) ..._panel(table),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  List<Widget> _panel(CafeTable table) {
    final covers = _summaries;
    final open = covers.where((c) => !c.paid && c.total > 0).toList();
    final total = open.fold<double>(0, (a, c) => a + c.total);
    return [
      Positioned.fill(
        child: GestureDetector(
          onTap: _close,
          child: const ColoredBox(color: Colors.black26),
        ),
      ),
      Positioned(
        top: 0,
        bottom: 0,
        right: 0,
        width: min(420, MediaQuery.sizeOf(context).width),
        child: TablePanel(
          key: ValueKey(table.id),
          table: table,
          covers: covers,
          total: total,
          loading: _loading,
          busy: _busy,
          onClose: _close,
          onAddItems: (c) => _openOrder(existing: c),
          onBillCover: _billCover,
          onNewCover: _openOrder,
          onBillTable: () => _billTable(open, total),
        ),
      ),
    ];
  }
}
