/// The Dashboard: floor, active orders, kitchen, bills, waiters and money.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/access/access_guard.dart';
import '../../core/backend/backend.dart';
import '../../core/local/app_bootstrap.dart';
import '../../core/utils/api_helper.dart';
import '../../models/company_settings.dart';
import '../../models/dashboard.dart';
import '../../models/models.dart';
import '../../models/waiter.dart';
import '../../providers/cash_register_provider.dart';
import '../../providers/providers.dart';
import '../reports/widgets/bills_style.dart' show formatInr;
import 'dash_style.dart';
import 'widgets/dash_bills.dart';
import 'widgets/dash_dialogs.dart';
import 'widgets/dash_floor.dart';
import 'widgets/dash_kitchen.dart';
import 'widgets/dash_orders.dart';
import 'widgets/dash_summary.dart';
import 'widgets/dash_waiters.dart';

/// What the screen showed last. The shell destroys the screen on every switch,
/// so this lets it come back at once and refresh behind.
class _DashCache {
  ({
    List<CafeTable> tables,
    List<KotMaster> kots,
    List<UserProfile> waiters,
    List<Map<String, dynamic>> stock,
    DashSummary summary,
  })?
  last;
}

final _dashCacheProvider = Provider.family<_DashCache, String>(
  (ref, companyId) => _DashCache(),
);

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, required this.companyId});
  final String companyId;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  /// Tables and kitchen change quickly; money and stock do not.
  static const _liveEvery = Duration(seconds: 5);
  static const _slowEvery = Duration(seconds: 60);

  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  late final Timer _liveTimer;
  late final Timer _slowTimer;
  late final _DashCache _cache;

  List<CafeTable>? _tables;
  List<KotMaster> _kots = const [];
  List<UserProfile> _waiters = const [];
  List<Map<String, dynamic>> _stock = const [];
  DashSummary _summary = const DashSummary();
  String? _liveError;
  String? _slowError;
  bool _loadingLive = false;
  bool _loadingSlow = false;
  bool? _dark;
  String _query = '';

  String get _id => widget.companyId;

  @override
  void initState() {
    super.initState();
    _cache = ref.read(_dashCacheProvider(_id));
    if (_cache.last case final last?) {
      _tables = last.tables;
      _kots = last.kots;
      _waiters = last.waiters;
      _stock = last.stock;
      _summary = last.summary;
    }
    _liveTimer = Timer.periodic(_liveEvery, (_) => _loadLive());
    _slowTimer = Timer.periodic(_slowEvery, (_) => _loadSlow());
    HardwareKeyboard.instance.addHandler(_slashToSearch);
    _loadLive();
    _loadSlow();
  }

  @override
  void dispose() {
    if (_tables case final tables?) {
      _cache.last = (
        tables: tables,
        kots: _kots,
        waiters: _waiters,
        stock: _stock,
        summary: _summary,
      );
    }
    _liveTimer.cancel();
    _slowTimer.cancel();
    HardwareKeyboard.instance.removeHandler(_slashToSearch);
    _search.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  bool _slashToSearch(KeyEvent e) {
    if (e is! KeyDownEvent ||
        e.character != '/' ||
        _searchFocus.hasFocus ||
        !(ModalRoute.of(context)?.isCurrent ?? false)) {
      return false;
    }
    _searchFocus.requestFocus();
    return true;
  }

  Future<void> _loadLive() async {
    if (_loadingLive) return;
    _loadingLive = true;
    try {
      final results = await Future.wait([
        Backend.getTables(_id),
        Backend.getActiveKots(_id),
      ]).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _tables = results[0].map(CafeTable.fromJson).toList()
          ..sort(compareCafeTablesBySectionAndOrder);
        _kots = results[1].map(KotMaster.fromJson).toList();
        _liveError = null;
      });
    } on Object catch (e) {
      if (mounted) setState(() => _liveError = '$e');
    } finally {
      _loadingLive = false;
    }
  }

  Future<void> _loadSlow() async {
    if (_loadingSlow) return;
    _loadingSlow = true;
    try {
      final settings = await ref.read(companySettingsProvider(_id).future);
      // Each part may fail on its own and the rest still show.
      await Future.wait([
        _part(() async {
          final users = await safeApiCall(
            () => Backend.getUsersForCompany(_id),
          );
          _waiters = activeWaitersFrom(users.map(UserProfile.fromJson));
        }),
        _part(() async {
          final json = await safeApiCall(
            () => Backend.getDashboardSummary(_id, since: _dayStart(settings)),
          );
          _summary = DashSummary.fromJson(json);
        }),
        _part(
          () async =>
              _stock = await safeApiCall(() => Backend.getCurrentStock(_id)),
        ),
        _part(
          () => ref.read(cashRegisterProvider(_id).notifier).refreshBills(),
        ),
      ]);
    } on Object catch (e) {
      if (mounted) setState(() => _slowError = '$e');
    } finally {
      _loadingSlow = false;
    }
  }

  Future<void> _part(Future<void> Function() load) async {
    try {
      await load();
      if (mounted) setState(() => _slowError = null);
    } on Object catch (e) {
      if (mounted) setState(() => _slowError = '$e');
    }
  }

  DateTime _dayStart(CompanySettings s) {
    final day = businessDateFor(
      DateTime.now(),
      cutoffTime: s.businessDayCutoff,
    );
    final at = normalizeCutoffTime(s.businessDayCutoff).split(':');
    return DateTime(
      day.year,
      day.month,
      day.day,
      int.parse(at[0]),
      int.parse(at[1]),
    ).toUtc();
  }

  Future<void> _refresh() async {
    await Future.wait([_loadLive(), _loadSlow()]);
    if (mounted && _liveError == null) {
      AppFeedback.success(context, 'Refreshed');
    }
  }

  // ─── Waiters of tables, orders and tickets ───────────────────────────────

  String? _waiterIdOf(CafeTable t) =>
      t.activeSessionWaiterId ?? t.allocatedWaiterId;

  UserProfile? _userOf(CafeTable t) {
    final id = _waiterIdOf(t);
    return _waiters.where((w) => w.id == id).firstOrNull;
  }

  TableWaiter _waiterOf(CafeTable t) {
    final w = _userOf(t);
    return w == null
        ? (
            name: t.activeSessionWaiterName ?? 'No waiter',
            color: kNoWaiterColor,
          )
        : (name: w.fullName, color: effectiveWaiterColor(w, _waiters));
  }

  // ─── Actions ─────────────────────────────────────────────────────────────

  Future<void> _openTable(DashColors c, CafeTable t) async {
    final lines = [
      for (final k in _kots.where(
        (k) =>
            kotCounts(k) &&
            t.activeSessionId != null &&
            k.tableSessionId == t.activeSessionId,
      ))
        for (final i in k.items) '${i.qty}× ${i.itemNameSnapshot}',
    ];
    final change = await showDashTable(
      context,
      c,
      table: t,
      section: sectionName(t),
      waiterName: _waiterOf(t).name,
      lines: lines,
      minutes: minutesSince(t.occupiedSince, DateTime.now().toUtc()),
    );
    if (change && mounted) await _assign(c, t.id);
  }

  Future<void> _assign(DashColors c, [String? tableId]) async {
    if (!await ensureAccess(context, 'tab.waiter') || !mounted) return;
    final tables = _tables ?? const <CafeTable>[];
    if (tables.isEmpty || _waiters.isEmpty) {
      AppFeedback.warn(context, 'Add tables and waiters first.');
      return;
    }
    final changes = await showDashAssign(
      context,
      c,
      tables: tables,
      waiters: _waiters,
      waiterOf: _userOf,
      tableId: tableId,
    );
    if (changes == null || !mounted) return;
    try {
      for (final change in changes) {
        await safeApiCall(
          () => Backend.assignTableWaiter(
            companyId: _id,
            tableId: change.table.id,
            waiterId: change.waiter?.id,
            waiterName: change.waiter?.fullName,
            sessionId: change.table.isOccupied
                ? change.table.activeSessionId
                : null,
          ),
        );
      }
      ref.invalidate(tablesProvider(_id));
      if (mounted) AppFeedback.success(context, 'Waiter updated');
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    }
    await _loadLive();
  }

  Future<void> _openBill(DashColors c, DashBill b, String company) async {
    if (!await ensureAccess(context, 'bill.view') || !mounted) return;
    await showDashReceipt(context, c, b, company);
  }

  // ─── Layout ──────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    final dark = _dark ?? Theme.of(context).brightness == Brightness.dark;
    final c = dark ? DashColors.night : DashColors.light;
    return DashTheme(
      colors: c,
      child: Theme(
        data: ThemeData(
          brightness: dark ? Brightness.dark : Brightness.light,
          colorSchemeSeed: c.brand,
        ),
        child: Material(color: c.bg, child: _body(c)),
      ),
    );
  }

  Widget _body(DashColors c) {
    final tables = _tables;
    if (tables == null) {
      return Center(
        child: _liveError == null
            ? CircularProgressIndicator(color: c.brand)
            : Column(
                mainAxisSize: MainAxisSize.min,
                spacing: 12,
                children: [
                  Text(
                    'Could not load the dashboard.\n$_liveError',
                    textAlign: TextAlign.center,
                  ),
                  FilledButton(onPressed: _refresh, child: const Text('Retry')),
                ],
              ),
      );
    }

    final access = ref.watch(currentAccessProvider);
    final money = access.can('dash.money');
    final company =
        ref.watch(companyProvider(_id)).value?.companyName ?? 'Dashboard';
    final settings = ref.watch(companySettingsProvider(_id)).value;
    final lateMinutes = settings?.kotLateMinutes ?? 15;
    final till = money
        ? ref
              .watch(cashRegisterProvider(_id))
              .liveOpenSession
              ?.expectedDrawerCash
        : null;

    final now = DateTime.now().toUtc();
    final orders = buildDashOrders(
      tables,
      _kots,
      now: now,
      lateMinutes: lateMinutes,
    );
    final sessions = {
      for (final t in tables)
        if (t.activeSessionId != null) t.activeSessionId!: t,
    };
    final tickets = [
      for (final k in _kots)
        if (kotCounts(k) && sessions.containsKey(k.tableSessionId)) k,
    ];
    final low = _stock.where((s) => s['is_low_stock'] == true).toList();
    final error = _liveError ?? _slowError;
    final bills = money && access.can('bill.view');

    final floor = DashFloor(
      tables: tables,
      waiterOf: _waiterOf,
      query: _query,
      onTable: (t) => _openTable(c, t),
    );
    final orderList = DashOrders(
      orders: orders,
      waiterOf: (o) => _waiterOf(o.table),
      query: _query,
      onOrder: (o) => _openTable(c, o.table),
    );
    final kitchen = DashKitchen(
      tickets: tickets,
      colorOf: (k) => _waiterOf(sessions[k.tableSessionId]!).color,
      lateMinutes: lateMinutes,
      query: _query,
    );
    final waiters = DashWaiters(
      waiters: _waiters,
      tables: tables,
      waiterIdOf: _waiterIdOf,
      sales: money ? _summary.waiterSales : null,
      onTable: (t) => _openTable(c, t),
    );
    final ops = DashOps(
      summary: money ? _summary : null,
      till: till,
      lowStockCount: low.length,
      lowStock: [
        for (final s in low.take(3))
          (
            name: '${s['name']}',
            left: '${_qty(s['current_stock'])} ${s['unit'] ?? ''}',
            level: _level(s),
            out: ((s['current_stock'] as num?) ?? 0) <= 0,
          ),
      ],
      connected: _liveError == null,
      waiting:
          AppBootstrap.syncEngineNotifier.value?.status.value.waitingCount ?? 0,
    );

    return Column(
      children: [
        DashTopBar(
          name: company,
          search: _search,
          searchFocus: _searchFocus,
          onSearch: (v) => setState(() => _query = v),
          onTheme: () => setState(() => _dark = !c.dark),
          onRefresh: _refresh,
          onAssign: access.can('tab.waiter') ? () => _assign(c) : null,
        ),
        if (error != null)
          Container(
            width: double.infinity,
            color: c.tint(c.late),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            child: Text(
              'Some figures could not be refreshed: $error',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: sans(11.5, c.late),
            ),
          ),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(12, 16, 12, 36),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 16,
              children: [
                DashKpis(
                  cards: _kpis(c, tables, tickets, lateMinutes, money, till),
                ),
                _SideRow(
                  ratio: 1.72,
                  main: floor,
                  side: orderList,
                  minHeight: 560,
                ),
                _SideRow(
                  ratio: 1.72,
                  main: kitchen,
                  side: bills
                      ? DashBills(
                          bills: _summary.recent,
                          query: _query,
                          onBill: (b) => _openBill(c, b, company),
                        )
                      : null,
                  minHeight: 320,
                ),
                LayoutBuilder(
                  builder: (context, box) => box.maxWidth <= 1056
                      ? Column(
                          spacing: 16,
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [waiters, ops],
                        )
                      : Row(
                          spacing: 16,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(flex: 138, child: waiters),
                            Expanded(flex: 100, child: ops),
                          ],
                        ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  List<Kpi> _kpis(
    DashColors c,
    List<CafeTable> tables,
    List<KotMaster> tickets,
    int lateMinutes,
    bool money,
    double? till,
  ) {
    final busy = tables.where((t) => t.isOccupied).length;
    final seats = tables.fold(0, (a, t) => a + t.remainingSeats);
    final now = DateTime.now().toUtc();
    final ready = tickets.where(kotReady).length;
    final late = tickets
        .where(
          (k) => !kotReady(k) && minutesSince(k.createdAt, now) >= lateMinutes,
        )
        .length;
    final on = _waiters.where((w) => w.isLogin).length;
    final change = _summary.changePercent;
    Widget pills(List<(String, Color)> list) => Row(
      mainAxisSize: MainAxisSize.min,
      spacing: 5,
      children: [for (final (text, color) in list) Pill(text, color)],
    );

    return [
      if (money)
        (
          label: "Today's Sales",
          value: formatInr(_summary.sales),
          below: SplitBar(summary: _summary, width: 200),
          side: change == null
              ? null
              : Pill(
                  '${change >= 0 ? '+' : ''}$change%',
                  change >= 0 ? c.free : c.late,
                ),
        ),
      (
        label: '3D Floor',
        value: '$busy / ${tables.length}',
        below: pills([('$seats Free Chairs', c.free)]),
        side: Donut(tables.isEmpty ? 0 : busy / tables.length),
      ),
      (
        label: 'Kitchen KOTs',
        value: '${tickets.length} Active',
        below: pills([
          ('$late Late', c.late),
          ('${tickets.length - late - ready} Prep', c.info),
          ('$ready Ready', c.free),
        ]),
        side: null,
      ),
      if (money)
        (
          label: 'Cash Till',
          value: till == null ? '—' : formatInr(till),
          below: pills([
            till == null
                ? ('No open register', c.warn)
                : ('This device', c.free),
          ]),
          side: null,
        ),
      (
        label: 'Waiters',
        value: '$on / ${_waiters.length}',
        below: pills([
          ('$on Floor', c.free),
          ('${_waiters.length - on} Off', c.warn),
        ]),
        side: null,
      ),
    ];
  }
}

String _qty(Object? v) {
  final n = (v as num?)?.toDouble() ?? 0;
  return n.toStringAsFixed(n == n.roundToDouble() ? 0 : 1);
}

/// How full a low item is, against its reorder level.
double _level(Map<String, dynamic> s) {
  final reorder = (s['reorder_level'] as num?)?.toDouble() ?? 0;
  final left = (s['current_stock'] as num?)?.toDouble() ?? 0;
  return reorder <= 0 ? 0 : left / (reorder * 2);
}

/// Main panel with a side list that takes the same height; stacked when narrow.
class _SideRow extends StatelessWidget {
  const _SideRow({
    required this.ratio,
    required this.main,
    required this.side,
    required this.minHeight,
  });

  final double ratio;
  final Widget main;
  final Widget? side;
  final double minHeight;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final list = side;
      if (list == null) return main;
      const gap = 16.0;
      if (box.maxWidth <= 1056) {
        return Column(
          spacing: gap,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            main,
            SizedBox(height: 460, child: list),
          ],
        );
      }
      final width = ((box.maxWidth - gap) / (ratio + 1)).clamp(
        340.0,
        box.maxWidth,
      );
      return Stack(
        children: [
          Padding(
            padding: EdgeInsets.only(right: width + gap),
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: minHeight),
              child: main,
            ),
          ),
          Positioned(top: 0, bottom: 0, right: 0, width: width, child: list),
        ],
      );
    },
  );
}
