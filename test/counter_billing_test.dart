import 'package:cafe/features/orders/widgets/cancel_reason_dialog.dart';
import 'package:cafe/features/orders/widgets/cart_pane.dart';
import 'package:cafe/features/orders/widgets/counter_bill_dialog.dart';
import 'package:cafe/features/orders/widgets/table_panel.dart';
import 'package:cafe/features/orders/widgets/tables_floor.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

CafeTable _table({
  required String id,
  required String number,
  bool isOccupied = false,
  bool hasPrintedBill = false,
  double total = 0,
}) => CafeTable(
  id: id,
  companyId: 'c1',
  tableNumber: number,
  section: 'Hall',
  seatingCapacity: 4,
  isOccupied: isOccupied,
  activeSessionId: isOccupied ? 's-$id' : null,
  activeCoverCount: isOccupied ? 2 : 0,
  activeOrderTotal: total,
  hasPrintedBill: hasPrintedBill,
);

CoverSummary _cover({
  required String id,
  required int number,
  required List<CoverLine> lines,
  bool paid = false,
  bool isPrinted = false,
  String? paymentMode,
  int pax = 2,
}) {
  final sub = lines.fold<double>(0, (s, l) => s + l.lineTotal);
  return CoverSummary(
    cover: TableCover(
      id: id,
      tableSessionId: 's1',
      companyId: 'c1',
      coverNumber: number,
      pax: pax,
      status: paid ? 'billed' : 'active',
    ),
    lines: lines,
    total: sub,
    subtotal: sub,
    paid: paid,
    isPrinted: isPrinted,
    billId: 'b-$id',
    billNumber: 'INV-10$number',
    paymentMode: paymentMode,
  );
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  group('counter_billing calculations', () {
    test('combined bill calculates % discount, Regular 5% GST and cover shares', () {
      final c1 = _cover(
        id: 'cov1',
        number: 1,
        lines: const [CoverLine('Paneer Tikka', 2, 200, gstRate: 5)],
      );
      final c2 = _cover(
        id: 'cov2',
        number: 2,
        lines: const [CoverLine('Butter Naan', 6, 100, gstRate: 5)],
      );

      final groups = computeBillGroups(
        selectedCovers: [c1, c2],
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.percent,
        discountValue: 10,
        gstType: GstType.regular,
        roundOffMode: RoundOffMode.nearest1,
      );

      expect(groups, hasLength(1));
      final g = groups.first;
      expect(g.subtotal, 1000);
      expect(g.discountAmount, 100);
      expect(g.netSales, 900);
      expect(g.cgst, 22.5);
      expect(g.sgst, 22.5);
      expect(g.taxTotal, 45);
      expect(g.total, 945);
      expect(g.isCombined, isTrue);

      // Individual shares sum cleanly to the combined total.
      final shareSum = g.coverShares.fold<double>(0, (s, v) => s + v.total);
      expect(shareSum, closeTo(g.total, 0.01));
      expect(g.coverShares[0].discountAmount, 40);
      expect(g.coverShares[1].discountAmount, 60);
    });

    test('separate bills share flat ₹ discount proportionally by subtotal', () {
      final c1 = _cover(
        id: 'cov1',
        number: 1,
        lines: const [CoverLine('Dosa', 2, 200)], // 400 (40%)
      );
      final c2 = _cover(
        id: 'cov2',
        number: 2,
        lines: const [CoverLine('Thali', 2, 300)], // 600 (60%)
      );

      final groups = computeBillGroups(
        selectedCovers: [c1, c2],
        splitMode: BillSplitMode.separate,
        discountKind: DiscountKind.flat,
        discountValue: 100,
        gstType: GstType.none,
        roundOffMode: RoundOffMode.nearest1,
      );

      expect(groups, hasLength(2));
      expect(groups[0].discountAmount, 40);
      expect(groups[0].total, 360);
      expect(groups[1].discountAmount, 60);
      expect(groups[1].total, 540);
    });

    test('composition and none GST types charge ₹0 tax and respect round-off', () {
      final c1 = _cover(
        id: 'cov1',
        number: 1,
        lines: const [CoverLine('Coffee', 1, 105.4, gstRate: 18)],
      );

      final compRounded = computeBillGroups(
        selectedCovers: [c1],
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.percent,
        discountValue: 0,
        gstType: GstType.composition,
        roundOffMode: RoundOffMode.nearest1,
      ).first;
      expect(compRounded.taxTotal, 0);
      expect(compRounded.total, 105);
      expect(compRounded.roundOff, closeTo(-0.4, 0.001));

      final exact = computeBillGroups(
        selectedCovers: [c1],
        splitMode: BillSplitMode.combined,
        discountKind: DiscountKind.percent,
        discountValue: 0,
        gstType: GstType.none,
        roundOffMode: RoundOffMode.none,
      ).first;
      expect(exact.taxTotal, 0);
      expect(exact.roundOff, 0);
      expect(exact.total, 105.4);
    });

    test('quickCashSuggestions returns clean upward Indian note amounts', () {
      final chips = quickCashSuggestions(432);
      expect(chips, contains(432));
      expect(chips.every((c) => c >= 432), isTrue);
      expect(chips.length <= 4, isTrue);
    });

    test('diffSentLines identifies cancellations vs additions cleanly', () {
      const orig = [
        CoverLine('Tea', 3, 40),
        CoverLine('Samosa', 2, 30),
        CoverLine('Coffee', 1, 60),
      ];
      final diff = diffSentLines(orig, {
        orig[0].mergeKey: 1, // -2 cancelled
        orig[1].mergeKey: 0, // full remove
        orig[2].mergeKey: 2, // +1 increased
      });

      expect(diff.hasChanges, isTrue);
      expect(diff.requiresCancelReason, isTrue);
      expect(diff.cancelledLines, hasLength(2));
      expect(diff.cancelledLines[0].cancelledQty, 2);
      expect(diff.cancelledLines[1].cancelledQty, 2);
      expect(diff.addedLines, hasLength(1));
      expect(diff.addedLines.first.addedQty, 1);
    });
  });

  group('TablesFloor counter enhancements', () {
    testWidgets('shows jump input in main_system mode and Bill printed badge', (
      tester,
    ) async {
      String? jumped;
      final tables = [
        _table(id: 't1', number: 'T1'),
        _table(
          id: 't2',
          number: 'T2',
          isOccupied: true,
          hasPrintedBill: true,
          total: 520,
        ),
      ];

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: TablesFloor(
              tables: tables,
              filter: TableFilter.all,
              onFilter: (_) {},
              selectedId: null,
              onTap: (_) {},
              isMainSystem: true,
              onJumpToTable: (q) => jumped = q,
            ),
          ),
        ),
      );

      expect(find.text('🖨 Bill printed'), findsOneWidget);
      final jumpField = find.byType(TextField);
      expect(jumpField, findsOneWidget);
      await tester.enterText(jumpField, 'T2');
      await tester.testTextInput.receiveAction(TextInputAction.go);
      await tester.pump();
      expect(jumped, 'T2');
    });
  });

  group('TablePanel cover actions', () {
    testWidgets('renders Edit button on open covers and Reprint on paid covers', (
      tester,
    ) async {
      CoverSummary? edited;
      CoverSummary? reprinted;
      final openCover = _cover(
        id: 'c1',
        number: 1,
        isPrinted: true,
        lines: const [CoverLine('Masala Dosa', 2, 120)],
      );
      final paidCover = _cover(
        id: 'c2',
        number: 2,
        paid: true,
        paymentMode: 'upi',
        lines: const [CoverLine('Idli', 2, 60)],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 400,
              height: 700,
              child: TablePanel(
                table: _table(id: 't1', number: 'T5', isOccupied: true, total: 240),
                covers: [openCover, paidCover],
                total: 240,
                loading: false,
                busy: false,
                onClose: () {},
                onAddItems: (_) {},
                onEditSent: (c) => edited = c,
                onReprintCover: (c) => reprinted = c,
                onBillCover: (_) {},
                onNewCover: () {},
                onBillTable: () {},
              ),
            ),
          ),
        ),
      );

      expect(find.text('Bill printed'), findsOneWidget);
      expect(find.text('✎ Edit'), findsOneWidget);
      expect(find.text('Reprint'), findsOneWidget);
      expect(find.textContaining('Paid · UPI'), findsOneWidget);

      await tester.tap(find.text('✎ Edit'));
      await tester.ensureVisible(find.text('Reprint'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reprint'));
      expect(edited?.cover.id, 'c1');
      expect(reprinted?.cover.id, 'c2');
    });
  });

  group('CartPane sent-item editing & pax stepper', () {
    testWidgets('allows adjusting Guests and sent-item quantities', (
      tester,
    ) async {
      var pax = 2;
      final line = const CoverLine('Paneer Butter Masala', 2, 260);
      final editedQty = <String, int>{line.mergeKey: 1};

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 380,
              height: 680,
              child: StatefulBuilder(
                builder: (context, setState) {
                  final diff = diffSentLines([line], editedQty);
                  return CartPane(
                    title: 'Table T1 · Cover 1',
                    cart: const [],
                    sent: [line],
                    sentTotal: 520,
                    saving: false,
                    onChangeQty: (_, __) {},
                    onClear: () {},
                    onSend: () {},
                    onSendAndBill: () {},
                    showPaxControl: true,
                    pax: pax,
                    onChangePax: (v) => setState(() => pax = v),
                    editingSent: true,
                    canEditSent: true,
                    onToggleEditSent: () {},
                    editedSentQty: editedQty,
                    onChangeSentQty: (l, q) =>
                        setState(() => editedQty[l.mergeKey] = q),
                    sentDiff: diff,
                  );
                },
              ),
            ),
          ),
        ),
      );

      expect(find.text('Guests'), findsOneWidget);
      expect(find.text('Send Cancel KOT & update'), findsOneWidget);
      expect(find.text('Was 2 → 1'), findsOneWidget);

      await tester.tap(find.byTooltip('Reduce qty'));
      await tester.pump();
      expect(find.text('Removed (−2)'), findsOneWidget);
    });
  });

  group('CancelReasonDialog', () {
    testWidgets('1-tap preset selection and digit shortcut return reason', (
      tester,
    ) async {
      String? picked;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () async {
                  picked = await CancelReasonDialog.show(
                    ctx,
                    cancelledLines: const [
                      (line: CoverLine('Chai', 2, 40), cancelledQty: 1),
                    ],
                    reasons: const ['Guest changed mind', 'Wrong item punched'],
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(find.text('Send Cancel KOT'), findsOneWidget);
      expect(find.textContaining('− 1 × Chai'), findsOneWidget);

      // Digit 2 picks second reason cleanly
      await tester.sendKeyEvent(LogicalKeyboardKey.digit2);
      await tester.pumpAndSettle();
      expect(picked, 'Wrong item punched');
    });
  });

  group('CounterBillDialog', () {
    testWidgets(
      'supports combined vs separate toggle, discount, cash change, and Print bill only',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 900);
        tester.view.devicePixelRatio = 1.0;
        addTearDown(() => tester.view.resetPhysicalSize());

        CounterBillSubmission? submitted;
        final c1 = _cover(
          id: 'c1',
          number: 1,
          lines: const [CoverLine('Butter Chicken', 1, 400, gstRate: 5)],
        );
        final c2 = _cover(
          id: 'c2',
          number: 2,
          lines: const [CoverLine('Garlic Naan', 4, 150, gstRate: 5)],
        );

        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (ctx) => TextButton(
                  onPressed: () => CounterBillDialog.show(
                    ctx,
                    table: _table(
                      id: 't5',
                      number: 'T5',
                      isOccupied: true,
                      total: 1000,
                    ),
                    openCovers: [c1, c2],
                    initialSelectedCovers: [c1, c2],
                    settings: const CompanySettings(
                      companyId: 'co1',
                      gstType: GstType.regular,
                      discountPresets: [5, 10],
                      maxDiscountPercent: 15,
                    ),
                    access: Access.admin,
                    companyName: 'RasaBhojan',
                    waiterName: 'Arjun',
                    onSubmit: (sub) async {
                      submitted = sub;
                      return (billNumber: 'INV-214', billIds: ['b1', 'b2']);
                    },
                    onPrintPreview: (_, __) async {},
                  ),
                  child: const Text('Open bill'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open bill'));
        await tester.pumpAndSettle();
        expect(find.text('Bill — Table T5'), findsOneWidget);
        expect(find.text('Total to pay'), findsOneWidget);
        expect(find.text('key C'), findsOneWidget);
        expect(find.text('key U'), findsOneWidget);
        expect(find.text('key K'), findsOneWidget);
        expect(find.text('Exact'), findsOneWidget);
        expect(find.text('One combined bill'), findsOneWidget);
        expect(find.text('Separate bill per cover'), findsOneWidget);

        // Apply 10% preset discount: 1000 - 100 = 900 + 45 GST = 945
        await tester.tap(find.text('10%'));
        await tester.pump();
        expect(find.textContaining('Settle & Print · ₹945'), findsOneWidget);

        // Enter cash received ₹1000 -> Change return ₹55
        await tester.tap(find.text('₹1000'));
        await tester.pump();
        expect(find.text('CHANGE RETURN'), findsOneWidget);
        expect(find.text('₹55'), findsOneWidget);

        // Toggle Separate bill per cover
        await tester.tap(find.text('Separate bill per cover'));
        await tester.pump();
        expect(find.text('Bill 1 of 2'), findsOneWidget);
        expect(find.text('Bill 2 of 2'), findsOneWidget);

        // Print bill only submits cleanly
        await tester.tap(find.text('Print bill only'));
        await tester.pumpAndSettle();
        expect(submitted, isNotNull);
        expect(submitted!.printOnly, isTrue);
        expect(submitted!.splitMode, BillSplitMode.separate);
        expect(submitted!.groups, hasLength(2));
      },
    );

    testWidgets('blocks non-manager discount above maxDiscountPercent', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1100, 860);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      final c1 = _cover(
        id: 'c1',
        number: 1,
        lines: const [CoverLine('Thali', 1, 500)],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: CounterBillDialog(
              table: _table(id: 't1', number: 'T1', isOccupied: true, total: 500),
              openCovers: [c1],
              initialSelectedCovers: [c1],
              settings: const CompanySettings(
                companyId: 'co1',
                discountPresets: [5, 10],
                allowCustomDiscount: true,
                maxDiscountPercent: 15,
              ),
              access: resolveAccess(userRole: 'cashier'),
              companyName: 'RasaBhojan',
              onSubmit: (_) async => (billNumber: 'INV-1', billIds: ['b1']),
              onPrintPreview: (_, __) async {},
            ),
          ),
        ),
      );

      await tester.tap(find.text('✎ Custom'));
      await tester.pump();
      await tester.enterText(
        find.widgetWithText(TextField, 'Discount % (e.g. 12)'),
        '25',
      );
      await tester.pump();

      expect(
        find.textContaining('exceeds 15% limit'),
        findsOneWidget,
      );
    });

    testWidgets('renders cleanly on narrow phone width and toggles preview', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 780);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() => tester.view.resetPhysicalSize());

      CounterBillSubmission? submitted;
      final c1 = _cover(
        id: 'c1',
        number: 1,
        lines: const [CoverLine('Filter Coffee', 2, 60)],
      );

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (ctx) => TextButton(
                onPressed: () => CounterBillDialog.show(
                  ctx,
                  table: _table(id: 't2', number: 'T2', isOccupied: true, total: 120),
                  openCovers: [c1],
                  initialSelectedCovers: [c1],
                  settings: const CompanySettings(companyId: 'co1'),
                  access: Access.admin,
                  companyName: 'RasaBhojan',
                  onSubmit: (sub) async {
                    submitted = sub;
                    return (billNumber: 'INV-99', billIds: ['b1']);
                  },
                  onPrintPreview: (_, __) async {},
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Preview'), findsOneWidget);
      await tester.tap(find.text('Preview'));
      await tester.pump();
      expect(find.text('Hide preview'), findsOneWidget);

      await tester.ensureVisible(find.text('UPI'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('UPI'));
      await tester.pump();
      await tester.tap(find.text('Settle & Print · ₹120'));
      await tester.pumpAndSettle();

      expect(submitted?.printOnly, isFalse);
      expect(submitted?.paymentMode, 'upi');
    });
  });
}
