import 'package:cafe/features/printing/kot_routing.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:flutter_test/flutter_test.dart';

KotPrintItem item(String name, String? category) =>
    KotPrintItem(name: name, qty: 1, categoryKey: category);

void main() {
  const usable = {'kitchen', 'juice'};

  group('splitKotByPrinter', () {
    test('one printer mode sends everything to the default', () {
      final parts = splitKotByPrinter(
        [item('Dosa', 'tiffin'), item('Coffee', 'beverages')],
        const KotRouting(
          mode: KotRouteMode.one,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'juice'},
        ),
        usablePrinterIds: usable,
      );
      expect(parts, hasLength(1));
      expect(parts.single.printerId, 'kitchen');
      expect(parts.single.items, hasLength(2));
      expect(parts.single.total, 1);
    });

    test('by category: each item goes to its category printer', () {
      final parts = splitKotByPrinter(
        [item('Dosa', 'tiffin'), item('Coffee', 'beverages'), item('Idli', 'tiffin')],
        const KotRouting(
          mode: KotRouteMode.category,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'juice'},
        ),
        usablePrinterIds: usable,
      );
      expect(parts, hasLength(2));
      expect(parts[0].printerId, 'kitchen');
      expect(parts[0].items.map((i) => i.name), ['Dosa', 'Idli']);
      expect(parts[1].printerId, 'juice');
      expect(parts[1].items.map((i) => i.name), ['Coffee']);
    });

    test('parts are numbered "1 of 2", "2 of 2"', () {
      final parts = splitKotByPrinter(
        [item('Dosa', 'tiffin'), item('Coffee', 'beverages')],
        const KotRouting(
          mode: KotRouteMode.category,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'juice'},
        ),
        usablePrinterIds: usable,
      );
      expect([for (final p in parts) (p.index, p.total)], [(1, 2), (2, 2)]);
    });

    test('a category with no route uses the default printer', () {
      final parts = splitKotByPrinter(
        [item('Gulab Jamun', 'sweets')],
        const KotRouting(
          mode: KotRouteMode.category,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'juice'},
        ),
        usablePrinterIds: usable,
      );
      expect(parts.single.printerId, 'kitchen');
    });

    test('an item without a category uses the default printer', () {
      final parts = splitKotByPrinter(
        [item('Special', null)],
        const KotRouting(
          mode: KotRouteMode.category,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'juice'},
        ),
        usablePrinterIds: usable,
      );
      expect(parts.single.printerId, 'kitchen');
    });

    test('a removed printer falls back to the default', () {
      final parts = splitKotByPrinter(
        [item('Coffee', 'beverages')],
        const KotRouting(
          mode: KotRouteMode.category,
          defaultPrinterId: 'kitchen',
          categoryPrinters: {'beverages': 'deleted-printer'},
        ),
        usablePrinterIds: usable,
      );
      expect(parts.single.printerId, 'kitchen');
    });

    test('no usable printer at all gives no parts', () {
      final parts = splitKotByPrinter(
        [item('Dosa', 'tiffin')],
        const KotRouting(mode: KotRouteMode.one, defaultPrinterId: 'gone'),
        usablePrinterIds: usable,
      );
      expect(parts, isEmpty);
    });

    test('an empty order gives no parts', () {
      expect(
        splitKotByPrinter(
          const [],
          const KotRouting(mode: KotRouteMode.one, defaultPrinterId: 'kitchen'),
          usablePrinterIds: usable,
        ),
        isEmpty,
      );
    });

    test('category names match ignoring case and spaces', () {
      expect(categoryRouteKey('  Beverages '), 'beverages');
      expect(categoryRouteKey(null), isNull);
      expect(categoryRouteKey('   '), isNull);
    });
  });
}
