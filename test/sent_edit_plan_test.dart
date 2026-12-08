import 'package:cafe/models/counter_billing.dart';
import 'package:flutter_test/flutter_test.dart';

CoverLine line(
  String id,
  int qty, {
  String name = 'Masala Dosa',
  double rate = 100,
  double gst = 5,
}) => CoverLine(name, qty, rate, billItemId: id, gstRate: gst);

void main() {
  group('planSentItemEdits', () {
    test('no change produces an empty plan', () {
      final plan = planSentItemEdits(
        originalRawLines: [line('a', 2)],
        targetQtyByMergeKey: {line('a', 2).mergeKey: 2},
      );
      expect(plan.isEmpty, isTrue);
      expect(plan.updates, isEmpty);
      expect(plan.deleteIds, isEmpty);
    });

    test('partial reduce updates the row and cancels the difference', () {
      final plan = planSentItemEdits(
        originalRawLines: [line('a', 3)],
        targetQtyByMergeKey: {line('a', 3).mergeKey: 1},
      );
      expect(plan.hasCancel, isTrue);
      expect(plan.updates.single.id, 'a');
      expect(plan.updates.single.qty, 1);
      expect(plan.cancelItems.single.billItemId, 'a');
      expect(plan.cancelItems.single.qty, 2);
      expect(plan.deleteIds, isEmpty);
      expect(plan.subtotal, 100);
      expect(plan.cgst, 2.5);
      expect(plan.sgst, 2.5);
    });

    test('removing everything deletes the row and keeps a named cancel item', () {
      final plan = planSentItemEdits(
        originalRawLines: [line('a', 2)],
        targetQtyByMergeKey: {line('a', 2).mergeKey: 0},
      );
      expect(plan.deleteIds, ['a']);
      expect(plan.updates, isEmpty);
      expect(plan.cancelItems.single.billItemId, isNull);
      expect(plan.cancelItems.single.itemName, 'Masala Dosa');
      expect(plan.cancelItems.single.qty, 2);
      expect(plan.removedDescriptions, ['2x Masala Dosa']);
      expect(plan.subtotal, 0);
    });

    test('rows left untouched by a reduction still count in the total', () {
      // Same item sent in two KOTs (3 + 2). Reduce 5 -> 3: the newest row (2)
      // is removed, the older row (3) is untouched but must stay billed.
      final rows = [line('old', 3), line('new', 2)];
      final plan = planSentItemEdits(
        originalRawLines: rows,
        targetQtyByMergeKey: {rows.first.mergeKey: 3},
      );
      expect(plan.deleteIds, ['new']);
      expect(plan.updates, isEmpty);
      expect(plan.subtotal, 300);
      expect(plan.cgst, 7.5);
      expect(plan.cancelItems.single.billItemId, 'old');
      expect(plan.cancelItems.single.qty, 2);
    });

    test('increase updates the newest row and adds a kitchen item', () {
      final rows = [line('old', 1), line('new', 1)];
      final plan = planSentItemEdits(
        originalRawLines: rows,
        targetQtyByMergeKey: {rows.first.mergeKey: 4},
      );
      expect(plan.hasAdd, isTrue);
      expect(plan.hasCancel, isFalse);
      expect(plan.updates.single.id, 'new');
      expect(plan.updates.single.qty, 3);
      expect(plan.addItems.single.qty, 2);
      expect(plan.subtotal, 400);
    });

    test('other items in the bill are kept in the total', () {
      final dosa = line('d', 2);
      final tea = line('t', 1, name: 'Tea', rate: 20, gst: 0);
      final plan = planSentItemEdits(
        originalRawLines: [dosa, tea],
        targetQtyByMergeKey: {dosa.mergeKey: 1},
      );
      expect(plan.subtotal, 120);
      expect(plan.cgst, 2.5);
    });

    test('quantities are clamped to 0..999', () {
      final plan = planSentItemEdits(
        originalRawLines: [line('a', 2)],
        targetQtyByMergeKey: {line('a', 2).mergeKey: -5},
      );
      expect(plan.deleteIds, ['a']);
    });
  });
}
