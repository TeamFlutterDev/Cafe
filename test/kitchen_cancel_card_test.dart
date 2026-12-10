import 'package:cafe/features/kitchen/widgets/kds_style.dart';
import 'package:cafe/features/kitchen/widgets/kds_ticket_card.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

KotMaster cancelKot({String status = KotStatus.pending}) => KotMaster(
  id: 'k1',
  companyId: 'c',
  billId: 'b',
  kotNumber: 'K0045',
  tableName: 'T5',
  status: status,
  createdBy: 'u',
  kind: 'cancel',
  cancelReason: 'Customer cancelled',
  createdAt: DateTime.now(),
  items: [
    KotItem(
      id: 'i1',
      kotId: 'k1',
      billItemId: 'bi1',
      itemNameSnapshot: 'Masala Dosa',
      qty: 2,
    ),
  ],
);

KotMaster orderKot({required int minutesAgo}) => KotMaster(
  id: 'k2',
  companyId: 'c',
  billId: 'b',
  kotNumber: 'K0046',
  createdBy: 'u',
  createdAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
  items: [
    KotItem(
      id: 'i2',
      kotId: 'k2',
      billItemId: 'bi2',
      itemNameSnapshot: 'Idli',
      qty: 1,
    ),
  ],
);

Widget card(
  KotMaster kot, {
  ValueChanged<String>? onAdvance,
  VoidCallback? onSeen,
  VoidCallback? onBump,
  int lateMinutes = 10,
}) => MaterialApp(
  home: Scaffold(
    body: SingleChildScrollView(
      child: Builder(
        builder: (context) => KdsTicketCard(
          kot: kot,
          t: KdsTokens.of(context),
          clockListenable: ValueNotifier(DateTime.now()),
          compact: false,
          highlightedDish: null,
          onAdvanceKot: onAdvance ?? (_) {},
          onStepBackKot: () {},
          onBumpKot: onBump ?? () {},
          onCycleItem: (_) {},
          lateMinutes: lateMinutes,
          onSeen: onSeen,
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('a CANCEL slip shows the reason and what to stop making', (
    t,
  ) async {
    await t.pumpWidget(card(cancelKot()));
    expect(find.text('✖ CANCEL'), findsOneWidget);
    expect(find.text('Customer cancelled'), findsOneWidget);
    expect(find.text('Masala Dosa'), findsOneWidget);
    expect(find.text('− 2'), findsOneWidget);
    // No cooking progress or normal start button on a cancel slip.
    expect(find.text('Start Preparing'), findsNothing);
    expect(find.textContaining('ready'), findsNothing);
  });

  testWidgets('"Got it" acknowledges the slip', (t) async {
    String? advanced;
    await t.pumpWidget(card(cancelKot(), onAdvance: (s) => advanced = s));
    await t.tap(find.text('Got it — stop making this'));
    expect(advanced, KotStatus.done);
  });

  testWidgets('an acknowledged slip can be cleared', (t) async {
    var bumped = false;
    await t.pumpWidget(
      card(cancelKot(status: KotStatus.done), onBump: () => bumped = true),
    );
    expect(find.text('ACKNOWLEDGED'), findsOneWidget);
    final clearText = t.widget<Text>(find.text('Clear'));
    expect(clearText.style?.color, Colors.white);
    await t.tap(find.text('Clear'));
    expect(bumped, isTrue);
  });

  testWidgets('tapping a ticket marks it seen', (t) async {
    var seen = 0;
    await t.pumpWidget(card(orderKot(minutesAgo: 1), onSeen: () => seen++));
    // The header isn't an action of its own, so the tap reaches the ticket.
    await t.tap(find.text('K0046'));
    expect(seen, 1);
  });

  testWidgets('a normal order is unchanged', (t) async {
    await t.pumpWidget(card(orderKot(minutesAgo: 1)));
    expect(find.text('QUEUED'), findsOneWidget);
    expect(find.text('Start Preparing'), findsOneWidget);
    expect(find.text('✖ CANCEL'), findsNothing);
  });

  testWidgets('the late-after setting decides when the timer goes red', (
    t,
  ) async {
    // 12 minutes waiting: late with the old 10-minute rule, not yet with 15.
    await t.pumpWidget(card(orderKot(minutesAgo: 12), lateMinutes: 10));
    expect(find.textContaining('▲'), findsOneWidget);

    await t.pumpWidget(card(orderKot(minutesAgo: 12), lateMinutes: 15));
    expect(find.textContaining('▲'), findsNothing);
  });
}
