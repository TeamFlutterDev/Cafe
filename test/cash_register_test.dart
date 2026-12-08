import 'package:cafe/features/register/cash_register_screen.dart';
import 'package:cafe/features/reports/sales_reports_screen.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/cash_register.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/cash_register_provider.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

Bill _bill(
  String id, {
  required double total,
  String mode = 'CASH',
  bool cancelled = false,
  DateTime? at,
}) => Bill(
  id: id,
  companyId: 'c1',
  billNumber: 'B-$id',
  subtotal: total,
  totalAmount: total,
  paymentMode: mode,
  status: cancelled ? 'cancelled' : 'paid',
  isVoided: cancelled,
  createdAt: at ?? DateTime(2026, 12, 8, 11, 0),
);

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('resolveInitialOpening', () {
    final now = DateTime(2026, 12, 8, 9, 0);

    test('returns dayOne when no prior sessions and no bills exist', () {
      final res = resolveInitialOpening(
        sessions: const [],
        todayBills: const [],
        now: now,
      );
      expect(res.caseKind, InitialOpeningCase.dayOne);
      expect(res.suggestedAmount, 2500);
    });

    test('returns midDayRollout when bills already exist before first opening', () {
      final res = resolveInitialOpening(
        sessions: const [],
        todayBills: [
          _bill('1', total: 1200, mode: 'CASH', at: DateTime(2026, 12, 8, 8, 15)),
          _bill('2', total: 800, mode: 'UPI', at: DateTime(2026, 12, 8, 8, 30)),
        ],
        now: now,
      );
      expect(res.caseKind, InitialOpeningCase.midDayRollout);
      expect(res.existingTodayCash, 1200);
      expect(res.existingTodayBills, 2);
      expect(res.suggestedAmount, 0);
    });

    test('carries forward retainedNext from last closed session', () {
      final res = resolveInitialOpening(
        sessions: [
          CashRegisterSession(
            id: 's1',
            registerNo: 'REG-001',
            companyId: 'c1',
            shiftLabel: 'Full Day',
            status: RegisterSessionStatus.closed,
            openingFloat: 2000,
            openedBy: 'Ramesh',
            openedAt: DateTime(2026, 12, 7, 8, 30),
            closedBy: 'Suresh',
            closedAt: DateTime(2026, 12, 7, 22, 30),
            actualClosing: 9500,
            retainedNext: 2750,
          ),
        ],
        todayBills: const [],
        now: now,
      );
      expect(res.caseKind, InitialOpeningCase.carryForward);
      expect(res.suggestedAmount, 2750);
    });

    test('detects unclosedPrevious when prior day session is still open', () {
      final res = resolveInitialOpening(
        sessions: [
          CashRegisterSession(
            id: 's1',
            registerNo: 'REG-001',
            companyId: 'c1',
            shiftLabel: 'Full Day',
            status: RegisterSessionStatus.open,
            openingFloat: 2500,
            openedBy: 'Ramesh',
            openedAt: DateTime(2026, 12, 7, 8, 30),
          ),
        ],
        todayBills: const [],
        now: now,
      );
      expect(res.caseKind, InitialOpeningCase.unclosedPrevious);
      expect(res.staleOpen?.id, 's1');
    });
  });

  group('CashRegisterSession math & denominations', () {
    test('calculates expected drawer cash, variance, and handover', () {
      final session = CashRegisterSession(
        id: 's1',
        registerNo: 'REG-010',
        companyId: 'c1',
        shiftLabel: 'Full Day',
        status: RegisterSessionStatus.closed,
        openingFloat: 2500,
        openedBy: 'Ramesh',
        openedAt: DateTime(2026, 12, 8, 8, 30),
        cashSales: 6420,
        upiSales: 9850,
        cardSales: 4320,
        actualClosing: 7400,
        retainedNext: 2500,
        movements: [
          CashMovement(
            id: 'm1',
            sessionId: 's1',
            kind: CashMovementKind.cashIn,
            amount: 1000,
            note: 'Change',
            createdBy: 'Admin',
            createdAt: DateTime(2026, 12, 8, 10, 0),
          ),
          CashMovement(
            id: 'm2',
            sessionId: 's1',
            kind: CashMovementKind.pettyOut,
            amount: 480,
            note: 'Milk',
            createdBy: 'Ramesh',
            createdAt: DateTime(2026, 12, 8, 11, 0),
          ),
          CashMovement(
            id: 'm3',
            sessionId: 's1',
            kind: CashMovementKind.safeDrop,
            amount: 2000,
            note: 'Drop',
            createdBy: 'Suresh',
            createdAt: DateTime(2026, 12, 8, 15, 0),
          ),
        ],
      );

      // 2500 + 6420 + 1000 - 480 - 2000 = 7440
      expect(session.expectedDrawerCash, 7440);
      expect(session.variance, -40);
      expect(session.handoverAmount, 4900);
      expect(session.totalSales, 20590);
    });

    test('denomination breakdown sums back to exact amount', () {
      final denoms = breakdownToDenominations(7440);
      expect(sumDenominationCounts(denoms), 7440);
    });
  });

  group('CashRegisterScreen & Reports UI', () {
    Future<void> pumpRegister(
      WidgetTester tester, {
      Size size = const Size(1280, 860),
      List<Bill>? bills,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      final now = DateTime.now();
      final testBills = bills ??
          [
            _bill('1', total: 6420, mode: 'CASH', at: now),
            _bill('2', total: 9850, mode: 'UPI', at: now),
            _bill('3', total: 4320, mode: 'CARD', at: now),
            _bill('4', total: 500, mode: 'CASH', cancelled: true, at: now),
          ];

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashRegisterBillsFetcherProvider.overrideWithValue(
              (_, _, _) async => testBills,
            ),
            companyProvider.overrideWith((ref, id) async => null),
            tablesProvider.overrideWith((ref, id) async => const []),
            currentAccessProvider.overrideWithValue(Access.admin),
          ],
          child: const MaterialApp(home: CashRegisterScreen(companyId: 'c1')),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('opens register, logs cash movement, and closes into reports', (
      tester,
    ) async {
      await pumpRegister(tester);

      // Initially unopened, detects mid-day rollout cash ₹6,420
      expect(find.textContaining('Register Not Opened'), findsOneWidget);
      expect(find.textContaining('₹6,420'), findsWidgets);

      // Open register with ₹2,500 preset
      final presetChip = find.text('₹2,500 (Recommended)');
      await tester.ensureVisible(presetChip);
      await tester.tap(presetChip);
      await tester.pump();
      final openBtn = find.text('Confirm Opening & Start Shift');
      await tester.ensureVisible(openBtn);
      await tester.tap(openBtn);
      await tester.pumpAndSettle();

      expect(find.textContaining('Register Open • #REG-001'), findsOneWidget);

      // Log petty expense of ₹480
      await tester.tap(find.text('− Petty Expense'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount (₹)'),
        '480',
      );
      await tester.enterText(
        find.widgetWithText(TextField, 'Reason / Voucher Note'),
        'Milk & ice',
      );
      await tester.tap(find.text('Save Entry'));
      await tester.pumpAndSettle();

      // 2500 + 6420 - 480 = 8440
      expect(find.text('₹8,440'), findsWidgets);

      // Switch to Closing & Handover and close shift
      await tester.tap(find.text('Closing & Handover'));
      await tester.pumpAndSettle();
      expect(find.textContaining('DAY CLOSE / Z-REPORT #REG-001'), findsOneWidget);

      final closeBtn = find.text('Lock & Close Register');
      await tester.ensureVisible(closeBtn);
      await tester.tap(closeBtn);
      await tester.pumpAndSettle();

      // Automatically lands on Opening / Closing Reports with REG-001 matched
      expect(find.text('Opening, Closing & Balance Ledger'), findsOneWidget);
      expect(find.text('Matched'), findsOneWidget);
    });

    testWidgets('renders cleanly on 390px mobile without overflow', (
      tester,
    ) async {
      await pumpRegister(tester, size: const Size(390, 844));
      expect(tester.takeException(), isNull);
    });

    testWidgets('SalesReportsScreen switches to Opening & Closing tab', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1280, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            cashRegisterBillsFetcherProvider.overrideWithValue(
              (_, _, _) async => const [],
            ),
            companyProvider.overrideWith((ref, id) async => null),
            tablesProvider.overrideWith((ref, id) async => const []),
            companyUsersProvider.overrideWith((ref, id) async => const []),
            currentAccessProvider.overrideWithValue(Access.admin),
          ],
          child: const MaterialApp(home: SalesReportsScreen(companyId: 'c1')),
        ),
      );
      await tester.pumpAndSettle();

      await tester.tap(find.text('Opening & Closing'));
      await tester.pumpAndSettle();
      expect(find.text('No Opening or Closing records yet.'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
