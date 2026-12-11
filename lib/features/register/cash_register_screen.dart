import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/theme/app_colors.dart';
import '../../core/utils/api_helper.dart';
import '../../core/utils/first_letter_caps_formatter.dart';
import '../../core/widgets/shell_menu_button.dart';
import '../../models/cash_register.dart';
import '../../models/models.dart';
import '../../providers/cash_register_provider.dart';
import '../../providers/providers.dart';
import '../reports/widgets/bills_style.dart';
import '../reports/widgets/opening_closing_report_view.dart';
import '../sync/sync_widgets.dart';
import 'widgets/denomination_counter.dart';
import 'widgets/register_print_helper.dart';
import 'widgets/z_report_slip_card.dart';

enum _RegisterTab {
  opening('Opening & Mid-Shift', Icons.lock_open_rounded),
  closing('Closing & Handover', Icons.lock_clock_rounded),
  reports('Opening / Closing Reports', Icons.assessment_rounded),
  flow('Flow & Rollout', Icons.account_tree_rounded);

  const _RegisterTab(this.label, this.icon);
  final String label;
  final IconData icon;
}

const List<String> _kShiftOptions = [
  'Full Day • Main Counter',
  'Morning Shift • Main Counter',
  'Evening Shift • Main Counter',
];

class CashRegisterScreen extends ConsumerStatefulWidget {
  const CashRegisterScreen({super.key, required this.companyId});

  final String companyId;

  @override
  ConsumerState<CashRegisterScreen> createState() => _CashRegisterScreenState();
}

class _CashRegisterScreenState extends ConsumerState<CashRegisterScreen> {
  _RegisterTab _tab = _RegisterTab.opening;

  // Opening form state
  bool _openingPrefilled = false;
  String _shiftLabel = _kShiftOptions.first;
  final _openingCtrl = TextEditingController(text: '2500');
  final _openNoteCtrl = TextEditingController();
  Map<int, int> _openDenoms = {500: 2, 200: 4, 100: 5, 50: 4};

  // Closing form state
  Map<int, int> _closeDenoms = {};
  bool _closePrefilled = false;
  final _retainCtrl = TextEditingController(text: '2500');
  final _closeNoteCtrl = TextEditingController();

  bool _openingBusy = false;
  bool _closingPrevBusy = false;
  bool _closingBusy = false;
  bool _printingZReport = false;

  @override
  void dispose() {
    _openingCtrl.dispose();
    _openNoteCtrl.dispose();
    _retainCtrl.dispose();
    _closeNoteCtrl.dispose();
    super.dispose();
  }

  double get _openingFloatInput =>
      double.tryParse(_openingCtrl.text.trim()) ?? 0.0;

  double get _retainInput => double.tryParse(_retainCtrl.text.trim()) ?? 0.0;

  void _syncPrefills(CashRegisterState regState) {
    if (regState.isLoading) return;
    if (!_openingPrefilled && regState.openSession == null) {
      _openingPrefilled = true;
      final sug = regState.initialSuggestion.suggestedAmount;
      _openingCtrl.text = sug.round().toString();
      _openDenoms = breakdownToDenominations(sug);
    }
    final live = regState.liveOpenSession;
    if (live != null && !_closePrefilled) {
      _closePrefilled = true;
      _closeDenoms = breakdownToDenominations(live.expectedDrawerCash);
      final defaultRetain = math.min(
        live.openingFloat > 0 ? live.openingFloat : 2500.0,
        math.max(0.0, live.expectedDrawerCash),
      );
      _retainCtrl.text = defaultRetain.round().toString();
    }
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(msg),
        backgroundColor: error ? AppColors.error : null,
      ),
    );
  }

  Future<void> _openCashMovementDialog(CashMovementKind initialKind) async {
    final regState = ref.read(cashRegisterProvider(widget.companyId));
    if (regState.openSession == null) {
      _snack('Open a register shift first to log cash in/out.', error: true);
      setState(() => _tab = _RegisterTab.opening);
      return;
    }

    final result = await showDialog<({CashMovementKind kind, double amount})>(
      context: context,
      builder: (ctx) => _CashMovementDialog(
        initialKind: initialKind,
        onSave: (kind, amount, note) {
          final user = ref.read(authStateProvider).value;
          return safeApiCall(
            () => ref
                .read(cashRegisterProvider(widget.companyId).notifier)
                .addMovement(
                  kind: kind,
                  amount: amount,
                  note: note,
                  staffName: user?.fullName ?? 'Staff',
                ),
            timeout: const Duration(seconds: 20),
          );
        },
        inputDecorationBuilder: (label, {hint}) =>
            _inputDec(BillsTokens.of(context), label, hint: hint),
      ),
    );

    if (result != null && mounted) {
      _closePrefilled = false;
      _snack('${result.kind.label} of ${formatInr(result.amount)} logged!');
    }
  }

  Future<void> _confirmOpenRegister() async {
    if (_openingBusy) return;
    setState(() => _openingBusy = true);
    try {
      final user = ref.read(authStateProvider).value;
      final amount = _openingFloatInput;
      await safeApiCall(
        () => ref
            .read(cashRegisterProvider(widget.companyId).notifier)
            .openRegister(
              openingFloat: amount,
              shiftLabel: _shiftLabel,
              denoms: _openDenoms,
              staffName: user?.fullName ?? 'Staff',
              note: _openNoteCtrl.text,
            ),
        timeout: const Duration(seconds: 20),
      );
      if (!mounted) return;
      _closePrefilled = false;
      _snack('Register opened with ${formatInr(amount)} float!');
    } catch (e) {
      if (mounted) _snack(friendlyApiError(e), error: true);
    } finally {
      if (mounted) setState(() => _openingBusy = false);
    }
  }

  Future<void> _closePreviousDaySession(CashRegisterSession stale) async {
    if (_closingPrevBusy) return;
    setState(() => _closingPrevBusy = true);
    try {
      final user = ref.read(authStateProvider).value;
      await safeApiCall(
        () => ref
            .read(cashRegisterProvider(widget.companyId).notifier)
            .closeRegister(
              actualCounted: stale.expectedDrawerCash,
              retainedNext: stale.openingFloat,
              denoms: breakdownToDenominations(stale.expectedDrawerCash),
              staffName: user?.fullName ?? 'Staff',
              note: 'Auto-closed previous day register before today\'s opening',
              targetSessionId: stale.id,
            ),
        timeout: const Duration(seconds: 20),
      );
      if (!mounted) return;
      _openingPrefilled = false;
      _snack('Closed ${stale.registerNo} cleanly. Ready to open today!');
    } catch (e) {
      if (mounted) _snack(friendlyApiError(e), error: true);
    } finally {
      if (mounted) setState(() => _closingPrevBusy = false);
    }
  }

  Future<void> _completeDayClose(CashRegisterSession live) async {
    if (_closingBusy) return;
    final actual = sumDenominationCounts(_closeDenoms);
    final variance = actual - live.expectedDrawerCash;
    if (variance.abs() >= 0.01 && _closeNoteCtrl.text.trim().isEmpty) {
      _snack(
        'Please add a brief closing remark explaining the ${formatInr(variance)} variance.',
        error: true,
      );
      return;
    }

    setState(() => _closingBusy = true);
    try {
      final user = ref.read(authStateProvider).value;
      final retain = math.max(0.0, _retainInput);
      final closed = await safeApiCall(
        () => ref
            .read(cashRegisterProvider(widget.companyId).notifier)
            .closeRegister(
              actualCounted: actual,
              retainedNext: retain,
              denoms: _closeDenoms,
              staffName: user?.fullName ?? 'Staff',
              note: _closeNoteCtrl.text,
            ),
        timeout: const Duration(seconds: 20),
      );
      if (closed == null || !mounted) return;
      _openingPrefilled = false;
      _closePrefilled = false;
      _closeNoteCtrl.clear();
      setState(() => _tab = _RegisterTab.reports);
      _snack(
        '${closed.registerNo} closed! Next shift carries forward ${formatInr(retain)}.',
      );
    } catch (e) {
      if (mounted) _snack(friendlyApiError(e), error: true);
    } finally {
      if (mounted) setState(() => _closingBusy = false);
    }
  }

  Future<void> _printZReport({
    required CashRegisterSession session,
    required String companyName,
    double? overrideActual,
    double? overrideRetain,
  }) async {
    if (_printingZReport) return;
    setState(() => _printingZReport = true);
    try {
      await printOrShareZReport(
        session: session,
        companyName: companyName,
        overrideActual: overrideActual,
        overrideRetain: overrideRetain,
      ).timeout(const Duration(seconds: 30));
    } catch (e) {
      if (mounted) {
        _snack('Could not print Z-Report: ${friendlyApiError(e)}', error: true);
      }
    } finally {
      if (mounted) setState(() => _printingZReport = false);
    }
  }

  InputDecoration _inputDec(BillsTokens t, String label, {String? hint}) =>
      InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: t.surface,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: t.borderStrong),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: t.borderStrong),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: BorderSide(color: t.brand, width: 1.5),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final regState = ref.watch(cashRegisterProvider(widget.companyId));
    _syncPrefills(regState);

    final company = ref.watch(companyProvider(widget.companyId)).value;
    final companyName = company?.companyName ?? 'RasaBhojan Cafe';
    final tables =
        ref.watch(tablesProvider(widget.companyId)).value ?? const <CafeTable>[];

    final openSession = regState.liveOpenSession;
    final liveTotals = regState.liveTotals;
    final effectiveOpening = openSession?.openingFloat ?? _openingFloatInput;
    final effectiveCashSales = openSession?.cashSales ?? liveTotals.cashSales;
    final effectiveExpected = openSession != null
        ? openSession.expectedDrawerCash
        : effectiveOpening + effectiveCashSales;

    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.surface,
        surfaceTintColor: Colors.transparent,
        leading: ShellMenuButton(color: t.ink),
        title: Text(
          MediaQuery.sizeOf(context).width < 600
              ? 'Cash Register'
              : 'Cash Register & Shifts',
          overflow: TextOverflow.ellipsis,
          style: t.heading(18, weight: FontWeight.w800),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: OutlinedButton.icon(
              onPressed: () async {
                try {
                  await safeApiCall(
                    () => ref
                        .read(cashRegisterProvider(widget.companyId).notifier)
                        .toggleStrictMode(),
                    timeout: const Duration(seconds: 10),
                  );
                  if (!mounted) return;
                  _snack(
                    !regState.strictMode
                        ? 'Strict Mode enabled: requires register open before first bill.'
                        : 'Soft Mode enabled: billing is never blocked.',
                  );
                } catch (e) {
                  if (mounted) _snack(friendlyApiError(e), error: true);
                }
              },
              icon: Icon(
                regState.strictMode
                    ? Icons.verified_user_rounded
                    : Icons.shield_outlined,
                size: 16,
              ),
              label: Text(
                MediaQuery.sizeOf(context).width < 600
                    ? (regState.strictMode ? 'Strict' : 'Soft')
                    : (regState.strictMode
                        ? 'Mode: Strict'
                        : 'Mode: Soft (Non-blocking)'),
              ),
              style: OutlinedButton.styleFrom(
                foregroundColor: t.ink,
                side: BorderSide(color: t.borderStrong),
                visualDensity: VisualDensity.compact,
              ),
            ),
          ),
          IconButton(
            tooltip: 'Refresh live sales',
            onPressed: () => ref
                .read(cashRegisterProvider(widget.companyId).notifier)
                .refreshBills(),
            icon: const Icon(Icons.refresh_rounded),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: LayoutBuilder(
        builder: (context, constraints) {
          final isMobile = constraints.maxWidth < 600;
          final tabContent = switch (_tab) {
            _RegisterTab.opening => _buildOpeningTab(
              t,
              regState,
              openSession,
              liveTotals,
            ),
            _RegisterTab.closing => _buildClosingTab(
              t,
              openSession,
              tables,
              companyName,
            ),
            _RegisterTab.reports => OpeningClosingReportView(
              companyId: widget.companyId,
              onOpenRegisterTap: () =>
                  setState(() => _tab = _RegisterTab.opening),
            ),
            _RegisterTab.flow => _buildFlowTab(t),
          };

          if (isMobile) {
            return Column(
              children: [
                _buildTabBar(t, compact: true),
                Expanded(
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(12, 10, 12, 28),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        const LocalOfflineBanner(
                          kind: OfflineBannerKind.info,
                          message:
                              'Register state is saved locally on this device so Opening & Closing work seamlessly offline and online.',
                        ),
                        _buildMobileLiveHeroCard(
                          t,
                          openSession: openSession,
                          opening: effectiveOpening,
                          cashSales: effectiveCashSales,
                          expectedDrawer: effectiveExpected,
                        ),
                        const SizedBox(height: 12),
                        tabContent,
                      ],
                    ),
                  ),
                ),
              ],
            );
          }

          return Column(
            children: [
              const LocalOfflineBanner(
                kind: OfflineBannerKind.info,
                message:
                    'Register state is saved locally on this device so Opening & Closing work seamlessly offline and online.',
              ),
              _buildLiveStatusStrip(
                t,
                openSession: openSession,
                opening: effectiveOpening,
                cashSales: effectiveCashSales,
                expectedDrawer: effectiveExpected,
              ),
              _buildTabBar(t),
              Expanded(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 18, 20, 36),
                  child: tabContent,
                ),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _buildMobileLiveHeroCard(
    BillsTokens t, {
    required CashRegisterSession? openSession,
    required double opening,
    required double cashSales,
    required double expectedDrawer,
  }) {
    final isOpen = openSession != null;
    final todayLabel = DateFormat('dd MMM').format(DateTime.now());
    final statusBg = isOpen
        ? const Color(0xFF14532D)
        : const Color(0xFF78350F);
    final statusFg = isOpen ? const Color(0xFF86EFAC) : const Color(0xFFFDE68A);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: t.isDark
              ? const [Color(0xFF1E2130), Color(0xFF151722)]
              : const [Color(0xFF1E1B18), Color(0xFF2E241E)],
        ),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: AppColors.primaryAmber.withValues(alpha: 0.32),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: statusFg,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 5),
                      Flexible(
                        child: Text(
                          isOpen
                              ? 'Register Open • #${openSession.registerNo}'
                              : 'Not Opened ($todayLabel)',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body(
                            11,
                            weight: FontWeight.w700,
                            color: statusFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    'Expected Drawer',
                    style: t.body(10.5, color: const Color(0xFFD6D3D1)),
                  ),
                  Text(
                    formatInr(expectedDrawer),
                    style: t.mono(
                      18,
                      weight: FontWeight.w800,
                      color: AppColors.accentGold,
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'OPENING',
                        style: t.body(9.5, weight: FontWeight.w700, color: const Color(0xFFD6D3D1)),
                      ),
                      Text(
                        formatInr(opening),
                        style: t.mono(12.5, weight: FontWeight.w700, color: Colors.white),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'CASH SALES',
                        style: t.body(9.5, weight: FontWeight.w700, color: const Color(0xFFD6D3D1)),
                      ),
                      Text(
                        '+${formatInr(cashSales)}',
                        style: t.mono(
                          12.5,
                          weight: FontWeight.w700,
                          color: const Color(0xFF4ADE80),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      _openCashMovementDialog(CashMovementKind.cashIn),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '+ Cash In',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: OutlinedButton(
                  onPressed: () =>
                      _openCashMovementDialog(CashMovementKind.pettyOut),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text(
                    '− Petty Expense',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Expanded(
                child: ElevatedButton(
                  onPressed: () => setState(
                    () => _tab =
                        isOpen ? _RegisterTab.closing : _RegisterTab.opening,
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: t.brand,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: Text(
                    isOpen ? 'Close Shift' : 'Open Register',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLiveStatusStrip(
    BillsTokens t, {
    required CashRegisterSession? openSession,
    required double opening,
    required double cashSales,
    required double expectedDrawer,
  }) {
    final isOpen = openSession != null;
    final statusBg = isOpen ? t.successBg : t.warningBg;
    final statusFg = isOpen ? t.success : t.warning;
    final todayLabel = DateFormat('dd MMM').format(DateTime.now());

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 14,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 7,
                      height: 7,
                      decoration: BoxDecoration(
                        color: statusFg,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: Text(
                        isOpen
                            ? 'Register Open • #${openSession.registerNo}'
                            : 'Register Not Opened ($todayLabel)',
                        overflow: TextOverflow.ellipsis,
                        style: t.body(12, weight: FontWeight.w700, color: statusFg),
                      ),
                    ),
                  ],
                ),
              ),
              _metricInline(t, 'Opening', formatInr(opening)),
              _metricInline(t, 'Cash Sales', formatInr(cashSales)),
              _metricInline(t, 'Expected Drawer', formatInr(expectedDrawer)),
            ],
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () =>
                    _openCashMovementDialog(CashMovementKind.cashIn),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('+ Cash In'),
              ),
              OutlinedButton(
                onPressed: () =>
                    _openCashMovementDialog(CashMovementKind.pettyOut),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('− Petty Expense'),
              ),
              ElevatedButton(
                onPressed: () => setState(
                  () => _tab =
                      isOpen ? _RegisterTab.closing : _RegisterTab.opening,
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: t.brand,
                  foregroundColor: Colors.white,
                  visualDensity: VisualDensity.compact,
                ),
                child: Text(isOpen ? 'Close Shift' : 'Open Register'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _metricInline(BillsTokens t, String label, String value) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Text('$label: ', style: t.body(12.5, color: t.muted)),
      Text(value, style: t.mono(12.5, weight: FontWeight.w700)),
    ],
  );

  Widget _buildTabBar(BillsTokens t, {bool compact = false}) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(compact ? 12 : 20, compact ? 4 : 6, compact ? 12 : 20, 0),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(
          children: [
            for (final tab in _RegisterTab.values)
              InkWell(
                onTap: () => setState(() => _tab = tab),
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 11 : 14,
                    vertical: compact ? 9 : 11,
                  ),
                  decoration: BoxDecoration(
                    border: Border(
                      bottom: BorderSide(
                        color: _tab == tab ? t.brand : Colors.transparent,
                        width: 3,
                      ),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        tab.icon,
                        size: 16,
                        color: _tab == tab ? t.brand : t.muted,
                      ),
                      const SizedBox(width: 7),
                      Text(
                        tab.label,
                        style: t.body(
                          13,
                          weight: FontWeight.w700,
                          color: _tab == tab ? t.brand : t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  // ─── TAB 1: OPENING & MID-SHIFT ───────────────────────────────────────────
  Widget _buildOpeningTab(
    BillsTokens t,
    CashRegisterState regState,
    CashRegisterSession? openSession,
    WindowBillTotals liveTotals,
  ) {
    final sug = regState.initialSuggestion;
    final banner = _buildInitialScenarioBanner(t, sug, openSession);

    final leftCard = _buildOpeningFloatCard(t, openSession, sug);
    final rightColumn = Column(
      children: [
        _buildLiveBalanceCard(t, openSession, liveTotals),
        const SizedBox(height: 16),
        _buildMovementsCard(t, openSession),
      ],
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        banner,
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 920) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 11, child: leftCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 10, child: rightColumn),
                ],
              );
            }
            return Column(
              children: [leftCard, const SizedBox(height: 16), rightColumn],
            );
          },
        ),
      ],
    );
  }

  Widget _buildInitialScenarioBanner(
    BillsTokens t,
    InitialOpeningSuggestion sug,
    CashRegisterSession? openSession,
  ) {
    if (openSession != null) {
      return _BannerBox(
        t: t,
        bg: t.successBg,
        icon: Icons.check_circle_rounded,
        iconColor: t.success,
        title: 'Active Register #${openSession.registerNo} Open',
        body:
            'Opened by ${openSession.openedBy} at ${DateFormat('hh:mm a').format(openSession.openedAt.toLocal())} with ${formatInr(openSession.openingFloat)} float. All POS & Table cash bills auto-tally below.',
      );
    }

    switch (sug.caseKind) {
      case InitialOpeningCase.unclosedPrevious:
        final stale = sug.staleOpen!;
        return _BannerBox(
          t: t,
          bg: t.warningBg,
          icon: Icons.warning_amber_rounded,
          iconColor: t.warning,
          title: 'Previous Day Register Still Open (${stale.registerNo})',
          body:
              '${DateFormat('dd MMM').format(stale.openedAt.toLocal())} shift opened by ${stale.openedBy} was not closed. Close it first so yesterday and today\'s cash never mix.',
          action: ElevatedButton.icon(
            onPressed: _closingPrevBusy ? null : () => _closePreviousDaySession(stale),
            icon: _closingPrevBusy
                ? const SizedBox(
                    width: 14,
                    height: 14,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const SizedBox.shrink(),
            style: ElevatedButton.styleFrom(
              backgroundColor: t.warning,
              foregroundColor: Colors.white,
              visualDensity: VisualDensity.compact,
            ),
            label: Text(_closingPrevBusy ? 'Closing...' : 'Close Previous Day'),
          ),
        );
      case InitialOpeningCase.carryForward:
        final prev = sug.previousClosed!;
        return _BannerBox(
          t: t,
          bg: t.successBg,
          icon: Icons.autorenew_rounded,
          iconColor: t.success,
          title: 'Auto Carry-Forward Active',
          body:
              'Pre-filled ${formatInr(sug.suggestedAmount)} retained from ${prev.registerNo} (${DateFormat('dd MMM').format(prev.openedAt.toLocal())}). Confirm in 1 tap or recount below.',
        );
      case InitialOpeningCase.midDayRollout:
        return _BannerBox(
          t: t,
          bg: t.infoBg,
          icon: Icons.wb_sunny_outlined,
          iconColor: t.info,
          title: 'Mid-Day Rollout Detected (${sug.existingTodayBills} Bills Today)',
          body:
              'Existing today cash sales (${formatInr(sug.existingTodayCash)}) will automatically stay included once you confirm your starting float.',
        );
      case InitialOpeningCase.dayOne:
        return _BannerBox(
          t: t,
          bg: t.infoBg,
          icon: Icons.auto_awesome_rounded,
          iconColor: t.info,
          title: 'First-Time Setup (Day 1)',
          body:
              'No prior register found. Pick a quick float preset, start with ₹0 (Skip), or count physical notes below without affecting POS billing.',
        );
    }
  }

  Widget _buildOpeningFloatCard(
    BillsTokens t,
    CashRegisterSession? openSession,
    InitialOpeningSuggestion sug,
  ) {
    final isOpen = openSession != null;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '1. Opening Cash Float',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: isOpen ? t.successBg : t.warningBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  isOpen ? 'Open & Active' : 'Ready to Open',
                  style: t.body(
                    11,
                    weight: FontWeight.w700,
                    color: isOpen ? t.success : t.warning,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            isOpen
                ? 'Active session started with ${formatInr(openSession.openingFloat)} float. Log mid-shift cash movements on the right or close shift when done.'
                : 'Choose a quick preset, enter float manually, or count notes below.',
            style: t.body(12.5, color: t.muted),
          ),
          const SizedBox(height: 12),
          if (!isOpen) ...[
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final p in [
                  (0, 'Start ₹0 (Skip)'),
                  (1000, '₹1,000'),
                  (2500, '₹2,500 (Recommended)'),
                  (5000, '₹5,000'),
                ])
                  ActionChip(
                    label: Text(p.$2),
                    backgroundColor:
                        _openingFloatInput.round() == p.$1 ? t.brandSoft : t.soft,
                    labelStyle: t.body(
                      12,
                      weight: FontWeight.w700,
                      color: _openingFloatInput.round() == p.$1
                          ? t.brandInk
                          : t.ink,
                    ),
                    side: BorderSide(
                      color: _openingFloatInput.round() == p.$1
                          ? t.brand
                          : t.border,
                    ),
                    onPressed: () => setState(() {
                      _openingCtrl.text = '${p.$1}';
                      _openDenoms = breakdownToDenominations(p.$1.toDouble());
                    }),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            LayoutBuilder(
              builder: (context, c) {
                final amountField = TextField(
                  controller: _openingCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  style: t.mono(14, weight: FontWeight.w700),
                  decoration: _inputDec(t, 'Opening Float (₹)'),
                  onChanged: (_) => setState(() {}),
                );
                final shiftField = DropdownButtonFormField<String>(
                  initialValue: _shiftLabel,
                  isExpanded: true,
                  decoration: _inputDec(t, 'Shift / Counter'),
                  items: [
                    for (final s in _kShiftOptions)
                      DropdownMenuItem(
                        value: s,
                        child: Text(s, overflow: TextOverflow.ellipsis),
                      ),
                  ],
                  onChanged: (v) {
                    if (v != null) setState(() => _shiftLabel = v);
                  },
                );
                if (c.maxWidth < 460) {
                  return Column(
                    children: [
                      amountField,
                      const SizedBox(height: 12),
                      shiftField,
                    ],
                  );
                }
                return Row(
                  children: [
                    Expanded(child: amountField),
                    const SizedBox(width: 12),
                    Expanded(child: shiftField),
                  ],
                );
              },
            ),
            const SizedBox(height: 14),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text(
                  'OPTIONAL DENOMINATION COUNTER',
                  style: t.body(11, weight: FontWeight.w700, color: t.muted),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _openDenoms = {};
                    _openingCtrl.text = '0';
                  }),
                  child: const Text('Reset Counts'),
                ),
              ],
            ),
            DenominationCounter(
              counts: _openDenoms,
              onChanged: (next) => setState(() {
                _openDenoms = next;
                _openingCtrl.text = sumDenominationCounts(next).round().toString();
              }),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _openNoteCtrl,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: const [FirstLetterCapsFormatter()],
              decoration: _inputDec(
                t,
                'Opening Note (Optional)',
                hint: 'e.g. Standard float with ₹100 change',
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: ElevatedButton.icon(
                    onPressed: _openingBusy ? null : _confirmOpenRegister,
                    icon: _openingBusy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.check_rounded, size: 18),
                    label: Text(
                      _openingBusy
                          ? 'Opening Shift...'
                          : 'Confirm Opening & Start Shift',
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: t.brand,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                    ),
                  ),
                ),
              ],
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: t.tint,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: t.border),
              ),
              child: Column(
                children: [
                  _sumLine(t, 'Register Number', openSession.registerNo),
                  _sumLine(t, 'Shift', openSession.shiftLabel),
                  _sumLine(t, 'Opened By', openSession.openedBy),
                  _sumLine(
                    t,
                    'Opening Float',
                    formatInr(openSession.openingFloat),
                    bold: true,
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton.icon(
                onPressed: () => setState(() => _tab = _RegisterTab.closing),
                icon: const Icon(Icons.lock_clock_rounded, size: 18),
                label: const Text('Proceed to Day Closing & Handover'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: t.brand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(vertical: 13),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildLiveBalanceCard(
    BillsTokens t,
    CashRegisterSession? openSession,
    WindowBillTotals liveTotals,
  ) {
    final openAmt = openSession?.openingFloat ?? _openingFloatInput;
    final cashSales = openSession?.cashSales ?? liveTotals.cashSales;
    final cashIn = openSession?.totalCashIn ?? 0.0;
    final pettyOut = openSession?.totalPettyOut ?? 0.0;
    final safeDrop = openSession?.totalSafeDrop ?? 0.0;
    final expected = openSession != null
        ? openSession.expectedDrawerCash
        : openAmt + cashSales;
    final upi = openSession?.upiSales ?? liveTotals.upiSales;
    final card = openSession?.cardSales ?? (liveTotals.cardSales + liveTotals.splitSales);
    final billCount = openSession?.billCount ?? liveTotals.billCount;

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '2. Live Register Balance',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: t.successBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  'Auto-Calculated',
                  style: t.body(11, weight: FontWeight.w700, color: t.success),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Combines opening float, $billCount settled bill${billCount == 1 ? '' : 's'}, and petty cash logs.',
            style: t.body(12.5, color: t.muted),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.tint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border),
            ),
            child: Column(
              children: [
                _sumLine(t, 'Opening Float', formatInr(openAmt)),
                _sumLine(
                  t,
                  '+ Cash Sales',
                  '+${formatInr(cashSales)}',
                  valColor: t.success,
                ),
                _sumLine(
                  t,
                  '+ Cash In (Top-ups)',
                  '+${formatInr(cashIn)}',
                  valColor: t.success,
                ),
                _sumLine(
                  t,
                  '− Petty Cash Expenses',
                  '−${formatInr(pettyOut)}',
                  valColor: t.danger,
                ),
                _sumLine(
                  t,
                  '− Safe Drops',
                  '−${formatInr(safeDrop)}',
                  valColor: t.danger,
                ),
                Divider(color: t.borderStrong, height: 18),
                _sumLine(
                  t,
                  'Expected Cash in Drawer',
                  formatInr(expected),
                  bold: true,
                  valColor: t.brand,
                  fontSize: 15.5,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _nonDrawerBox(t, 'UPI SALES (NON-DRAWER)', formatInr(upi)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _nonDrawerBox(t, 'CARD / SPLIT', formatInr(card)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _nonDrawerBox(BillsTokens t, String label, String value) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: t.soft,
      borderRadius: BorderRadius.circular(11),
      border: Border.all(color: t.border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: t.body(10.5, weight: FontWeight.w700, color: t.muted)),
        const SizedBox(height: 3),
        Text(value, style: t.mono(16, weight: FontWeight.w700)),
      ],
    ),
  );

  Widget _buildMovementsCard(BillsTokens t, CashRegisterSession? openSession) {
    final movements = openSession?.movements ?? const <CashMovement>[];
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '3. Mid-Shift Cash Movements',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  OutlinedButton(
                    onPressed: () =>
                        _openCashMovementDialog(CashMovementKind.cashIn),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: t.ink,
                      side: BorderSide(color: t.borderStrong),
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('+ In'),
                  ),
                  const SizedBox(width: 6),
                  FilledButton(
                    onPressed: () =>
                        _openCashMovementDialog(CashMovementKind.pettyOut),
                    style: FilledButton.styleFrom(
                      backgroundColor: t.dangerBg,
                      foregroundColor: t.danger,
                      visualDensity: VisualDensity.compact,
                    ),
                    child: const Text('− Out'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Track milk/supplies petty cash, change top-ups, or safe drops.',
            style: t.body(12.5, color: t.muted),
          ),
          const SizedBox(height: 12),
          if (movements.isEmpty)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: t.soft,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: t.border),
              ),
              child: Text(
                openSession == null
                    ? 'Open the register to log mid-shift cash top-ups, petty expenses, or safe drops.'
                    : 'No petty cash or safe drops logged in this shift yet.',
                style: t.body(12.5, color: t.muted),
              ),
            )
          else
            for (final m in movements)
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: t.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '${m.kind.label} • ${m.note}',
                            style: t.body(12.5, weight: FontWeight.w700),
                          ),
                          Text(
                            '${DateFormat('hh:mm a').format(m.createdAt.toLocal())} • ${m.createdBy}',
                            style: t.body(11, color: t.muted),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      '${m.kind.isInflow ? '+' : '−'}${formatInr(m.amount)}',
                      style: t.mono(
                        13,
                        weight: FontWeight.w700,
                        color: m.kind.isInflow ? t.success : t.danger,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  // ─── TAB 2: CLOSING & HANDOVER ────────────────────────────────────────────
  Widget _buildClosingTab(
    BillsTokens t,
    CashRegisterSession? openSession,
    List<CafeTable> tables,
    String companyName,
  ) {
    if (openSession == null) {
      return Container(
        padding: const EdgeInsets.all(36),
        decoration: t.cardDecoration(),
        child: Column(
          children: [
            Icon(Icons.lock_open_rounded, size: 42, color: t.subtle),
            const SizedBox(height: 10),
            Text('No Open Register Shift', style: t.heading(16)),
            const SizedBox(height: 4),
            Text(
              'Open today\'s register first before counting physical cash and closing the shift.',
              textAlign: TextAlign.center,
              style: t.body(13, color: t.muted),
            ),
            const SizedBox(height: 14),
            ElevatedButton(
              onPressed: () => setState(() => _tab = _RegisterTab.opening),
              style: ElevatedButton.styleFrom(
                backgroundColor: t.brand,
                foregroundColor: Colors.white,
              ),
              child: const Text('Go to Opening'),
            ),
          ],
        ),
      );
    }

    final occupied = tables.where((tb) => tb.isOccupied).toList();
    final actualCounted = sumDenominationCounts(_closeDenoms);
    final variance = actualCounted - openSession.expectedDrawerCash;
    final retain = math.max(0.0, _retainInput);
    final handover = math.max(0.0, actualCounted - retain);

    final leftCard = Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '1. Count Physical Cash Drawer',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              OutlinedButton(
                onPressed: () => setState(() {
                  _closeDenoms = breakdownToDenominations(
                    openSession.expectedDrawerCash,
                  );
                }),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.borderStrong),
                  visualDensity: VisualDensity.compact,
                ),
                child: const Text('Match Expected'),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'Count notes & coins in the drawer. System computes variance & tomorrow\'s opening float automatically.',
            style: t.body(12.5, color: t.muted),
          ),
          const SizedBox(height: 12),
          DenominationCounter(
            counts: _closeDenoms,
            onChanged: (next) => setState(() => _closeDenoms = next),
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: t.tint,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: t.border),
            ),
            child: Column(
              children: [
                _sumLine(
                  t,
                  'Expected Drawer Cash',
                  formatInr(openSession.expectedDrawerCash),
                ),
                _sumLine(t, 'Actual Counted Cash', formatInr(actualCounted)),
                Divider(color: t.borderStrong, height: 18),
                Wrap(
                  alignment: WrapAlignment.spaceBetween,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    Text(
                      'Variance (Actual − Expected)',
                      style: t.body(13.5, weight: FontWeight.w800),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: variance.abs() < 0.01
                            ? t.successBg
                            : (variance < 0 ? t.dangerBg : t.warningBg),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        variance.abs() < 0.01
                            ? '₹0 • Exact Match'
                            : variance < 0
                                ? '${formatInr(variance)} • Short'
                                : '+${formatInr(variance)} • Excess',
                        style: t.mono(
                          12,
                          weight: FontWeight.w700,
                          color: variance.abs() < 0.01
                              ? t.success
                              : (variance < 0 ? t.danger : t.warning),
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _retainCtrl,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  style: t.mono(14, weight: FontWeight.w700),
                  decoration: _inputDec(t, 'Retain for Tomorrow (₹)'),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: InputDecorator(
                  decoration: _inputDec(t, 'Handover / Deposit (₹)'),
                  child: Text(
                    formatInr(handover),
                    style: t.mono(14, weight: FontWeight.w700, color: t.brand),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _closeNoteCtrl,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: const [FirstLetterCapsFormatter()],
            decoration: _inputDec(
              t,
              'Closing / Variance Remark',
              hint: 'Optional note (required if variance ≠ ₹0)',
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              ElevatedButton.icon(
                onPressed: _closingBusy ? null : () => _completeDayClose(openSession),
                icon: _closingBusy
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.lock_rounded, size: 18),
                label: Text(
                  _closingBusy ? 'Closing...' : 'Lock & Close Register',
                ),
                style: ElevatedButton.styleFrom(
                  backgroundColor: t.brand,
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 18,
                    vertical: 13,
                  ),
                ),
              ),
              OutlinedButton.icon(
                onPressed: _printingZReport
                    ? null
                    : () => _printZReport(
                          session: openSession,
                          companyName: companyName,
                          overrideActual: actualCounted,
                          overrideRetain: retain,
                        ),
                icon: _printingZReport
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: t.ink,
                        ),
                      )
                    : const Icon(Icons.print_rounded, size: 18),
                label: Text(_printingZReport ? 'Preparing...' : 'Print Z-Report'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: t.ink,
                  side: BorderSide(color: t.borderStrong),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 13,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    final rightCard = Container(
      padding: const EdgeInsets.all(18),
      decoration: t.cardDecoration(radius: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 6,
            children: [
              Text(
                '2. Z-Report / Day-End Slip Preview',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: t.soft,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '80mm Thermal Ready',
                  style: t.body(11, weight: FontWeight.w700, color: t.muted),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Updates live as you count cash and saves directly to Opening/Closing Reports.',
            style: t.body(12.5, color: t.muted),
          ),
          const SizedBox(height: 14),
          ZReportSlipCard(
            session: openSession,
            companyName: companyName,
            liveActualCounted: actualCounted,
            liveRetainedNext: retain,
          ),
        ],
      ),
    );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (occupied.isNotEmpty) ...[
          _BannerBox(
            t: t,
            bg: t.warningBg,
            icon: Icons.table_restaurant_rounded,
            iconColor: t.warning,
            title:
                'Soft Pre-Close Check: ${occupied.length} table${occupied.length == 1 ? '' : 's'} currently occupied',
            body:
                '${occupied.map((e) => e.tableNumber).join(', ')} still active. You can settle them first or close the register now and carry them into the next shift.',
          ),
          const SizedBox(height: 16),
        ],
        LayoutBuilder(
          builder: (context, c) {
            if (c.maxWidth >= 920) {
              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 11, child: leftCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 9, child: rightCard),
                ],
              );
            }
            return Column(
              children: [leftCard, const SizedBox(height: 16), rightCard],
            );
          },
        ),
      ],
    );
  }

  // ─── TAB 4: FLOW & ROLLOUT GUIDE ──────────────────────────────────────────
  Widget _buildFlowTab(BillsTokens t) {
    final steps = [
      (
        '1',
        'Morning Opening',
        'Auto-fills yesterday\'s retained cash (or Day-1 setup). Cashier confirms in 1 tap or counts notes.',
        true,
      ),
      (
        '2',
        'Normal POS & Tables',
        'POS Terminal, Quick Bill & Tables/KOT run identically. Cash, UPI & Card bills auto-sum into the shift.',
        false,
      ),
      (
        '3',
        'Mid-Shift Cash In / Out',
        'Record petty expenses (milk, ice), change top-ups, or safe drops without touching billing or GST totals.',
        false,
      ),
      (
        '4',
        'Closing & Next-Day Bal',
        'Count drawer cash, view variance, split Retained vs. Handover, and print 80mm Z-Report.',
        false,
      ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BannerBox(
          t: t,
          bg: t.infoBg,
          icon: Icons.lightbulb_outline_rounded,
          iconColor: t.info,
          title: 'Zero-Disruption Architecture',
          body:
              'Cash Register wraps around existing bills by date/time window. POS Terminal, Tables & KOT, Bills & History, and Raw Material Stock continue working untouched.',
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: t.cardDecoration(radius: 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'End-to-End Daily Cafe Flow',
                style: t.heading(15.5, weight: FontWeight.w800),
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, c) {
                  final cols = c.maxWidth >= 900
                      ? 4
                      : c.maxWidth >= 560
                          ? 2
                          : 1;
                  final w = (c.maxWidth - 12 * (cols - 1)) / cols;
                  return Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    children: [
                      for (final s in steps)
                        Container(
                          width: w,
                          padding: const EdgeInsets.all(14),
                          decoration: BoxDecoration(
                            color: s.$4 ? t.tint : t.soft,
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(
                              color: s.$4 ? t.brand : t.border,
                              width: s.$4 ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                width: 24,
                                height: 24,
                                alignment: Alignment.center,
                                decoration: BoxDecoration(
                                  color: t.brand,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  s.$1,
                                  style: t.body(
                                    12,
                                    weight: FontWeight.w800,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                s.$2,
                                style: t.body(13.5, weight: FontWeight.w800),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                s.$3,
                                style: t.body(12, color: t.muted),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _sumLine(
    BillsTokens t,
    String left,
    String right, {
    bool bold = false,
    Color? valColor,
    double fontSize = 13,
  }) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 3),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Expanded(
          child: Text(
            left,
            style: t.body(
              fontSize,
              weight: bold ? FontWeight.w800 : FontWeight.w500,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          right,
          style: t.mono(
            fontSize,
            weight: bold ? FontWeight.w700 : FontWeight.w600,
            color: valColor ?? t.ink,
          ),
        ),
      ],
    ),
  );
}

class _BannerBox extends StatelessWidget {
  const _BannerBox({
    required this.t,
    required this.bg,
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.body,
    this.action,
  });

  final BillsTokens t;
  final Color bg;
  final IconData icon;
  final Color iconColor;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: t.body(13.5, weight: FontWeight.w800)),
                const SizedBox(height: 2),
                Text(body, style: t.body(12.5)),
              ],
            ),
          ),
          if (action != null) ...[
            const SizedBox(width: 12),
            action!,
          ],
        ],
      ),
    );
  }
}

class _CashMovementDialog extends StatefulWidget {
  const _CashMovementDialog({
    required this.initialKind,
    required this.onSave,
    required this.inputDecorationBuilder,
  });

  final CashMovementKind initialKind;
  final Future<void> Function(CashMovementKind kind, double amount, String note)
  onSave;
  final InputDecoration Function(String label, {String? hint})
  inputDecorationBuilder;

  @override
  State<_CashMovementDialog> createState() => _CashMovementDialogState();
}

class _CashMovementDialogState extends State<_CashMovementDialog> {
  late CashMovementKind _kind = widget.initialKind;
  final _amtCtrl = TextEditingController();
  final _noteCtrl = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _amtCtrl.dispose();
    _noteCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    final amt = double.tryParse(_amtCtrl.text.trim()) ?? 0;
    if (amt <= 0) {
      setState(() => _error = 'Enter a valid amount greater than ₹0.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.onSave(_kind, amt, _noteCtrl.text);
      if (mounted) Navigator.pop(context, (kind: _kind, amount: amt));
    } catch (e) {
      if (mounted) {
        setState(() => _error = friendlyApiError(e));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return PopScope(
      canPop: !_saving,
      child: AlertDialog(
        backgroundColor: t.surface,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        title: Text(
          _kind == CashMovementKind.cashIn
              ? 'Add Cash In (Float Top-Up)'
              : 'Add Petty Expense / Safe Drop',
          style: t.heading(17, weight: FontWeight.w800),
        ),
        content: SizedBox(
          width: 380,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Updates Expected Drawer Cash without affecting Sales or GST reports.',
                style: t.body(12.5, color: t.muted),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<CashMovementKind>(
                initialValue: _kind,
                decoration: widget.inputDecorationBuilder('Movement Type'),
                items: [
                  for (final k in CashMovementKind.values)
                    DropdownMenuItem(value: k, child: Text(k.label)),
                ],
                onChanged: _saving
                    ? null
                    : (v) {
                        if (v != null) setState(() => _kind = v);
                      },
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amtCtrl,
                enabled: !_saving,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: widget.inputDecorationBuilder(
                  'Amount (₹)',
                  hint: 'e.g. 250',
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _noteCtrl,
                enabled: !_saving,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                decoration: widget.inputDecorationBuilder(
                  'Reason / Voucher Note',
                  hint: 'e.g. Milk & ice cubes purchase',
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: t.body(
                    12.5,
                    weight: FontWeight.w600,
                    color: AppColors.error,
                  ),
                ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: _saving ? null : () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: _saving ? null : _submit,
            style: ElevatedButton.styleFrom(
              backgroundColor: t.brand,
              foregroundColor: Colors.white,
            ),
            child: _saving
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Text('Save Entry'),
          ),
        ],
      ),
    );
  }
}
