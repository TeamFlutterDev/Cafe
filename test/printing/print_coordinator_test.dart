import 'dart:typed_data';

import 'package:cafe/features/printing/kot_routing.dart';
import 'package:cafe/features/printing/print_coordinator.dart';
import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/print_queue.dart';
import 'package:cafe/features/printing/print_service.dart';
import 'package:cafe/features/printing/printer_transports.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/features/printing/receipt_layouts.dart';
import 'package:cafe/features/printing/sample_receipts.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PrinterConfig printer(
  String id,
  String name, {
  PrinterConnection connection = PrinterConnection.lan,
  bool drawer = false,
  bool active = true,
}) => PrinterConfig(
  id: id,
  companyId: 'c',
  name: name,
  connection: connection,
  address: '1.1.1.$id',
  openDrawer: drawer,
  cutPaper: false,
  isActive: active,
);

class Recorder implements PrinterTransport {
  final byPrinter = <String, List<Uint8List>>{};
  final failFor = <String>{};

  @override
  Future<void> send(PrinterConfig p, Uint8List payload) async {
    if (failFor.contains(p.id)) throw const PrintException('not reachable');
    (byPrinter[p.id] ??= []).add(payload);
  }
}

KotPrintRequest request({bool cancel = false}) => KotPrintRequest(
  kotNumber: 'K0042',
  tableLabel: 'T5',
  coverLabel: 'Cover 1',
  waiterName: 'Priya',
  time: DateTime(2026, 12, 7, 12),
  items: const [
    KotPrintItem(name: 'Masala Dosa', qty: 2, categoryKey: 'tiffin'),
    KotPrintItem(name: 'Filter Coffee', qty: 1, categoryKey: 'beverages'),
  ],
  isCancel: cancel,
  cancelReason: cancel ? 'Customer cancelled' : null,
  editedBy: cancel ? 'Counter 1' : null,
);

String text(Uint8List b) => String.fromCharCodes(b.where((x) => x >= 32 && x < 127));

Future<({PrintCoordinator coordinator, Recorder lan})> build({
  List<PrinterConfig>? printers,
  PrintSetup? setup,
  Object? failLoad,
}) async {
  SharedPreferences.setMockInitialValues({});
  final lan = Recorder();
  final service = PrintService(
    transports: {
      PrinterConnection.lan: lan,
      PrinterConnection.usb: lan,
      PrinterConnection.system: lan,
    },
    queue: PrintQueue(),
    renderPdf: (d, p) async => Uint8List.fromList([9]),
  );
  await service.init();
  return (
    coordinator: PrintCoordinator(
      service: service,
      loadPrinters: () async {
        if (failLoad != null) throw failLoad;
        return printers ?? [printer('1', 'Kitchen'), printer('2', 'Juice')];
      },
      loadSetup: () async =>
          setup ??
          const PrintSetup(
            routing: KotRouting(
              mode: KotRouteMode.category,
              defaultPrinterId: '1',
              categoryPrinters: {'beverages': '2'},
            ),
          ),
    ),
    lan: lan,
  );
}

void main() {
  group('printKot', () {
    test('splits by category and numbers the slips', () async {
      final b = await build();
      final s = await b.coordinator.printKot(request());
      expect(s.sentTo, ['Kitchen', 'Juice']);
      expect(s.allSent, isTrue);
      expect(text(b.lan.byPrinter['1']!.single), contains('Kitchen - 1 of 2'));
      expect(text(b.lan.byPrinter['1']!.single), contains('Masala Dosa'));
      expect(text(b.lan.byPrinter['1']!.single), isNot(contains('Filter Coffee')));
      expect(text(b.lan.byPrinter['2']!.single), contains('Juice - 2 of 2'));
      expect(text(b.lan.byPrinter['2']!.single), contains('Filter Coffee'));
    });

    test('one-printer mode sends one slip with everything', () async {
      final b = await build(
        setup: const PrintSetup(
          routing: KotRouting(mode: KotRouteMode.one, defaultPrinterId: '1'),
        ),
      );
      final s = await b.coordinator.printKot(request());
      expect(s.sentTo, ['Kitchen']);
      final t = text(b.lan.byPrinter['1']!.single);
      expect(t, contains('Masala Dosa'));
      expect(t, contains('Filter Coffee'));
      expect(t, isNot(contains('of 2')));
    });

    test('does nothing when no printer is set up (old flow unchanged)', () async {
      final b = await build(printers: const []);
      final s = await b.coordinator.printKot(request());
      expect(s.skipped, isTrue);
      expect(s.hasProblem, isFalse);
      expect(b.lan.byPrinter, isEmpty);
    });

    test('does nothing when auto-print KOT is switched off', () async {
      final b = await build(
        setup: const PrintSetup(
          flags: PrintFlags(autoPrintKot: false),
          routing: KotRouting(defaultPrinterId: '1'),
        ),
      );
      expect((await b.coordinator.printKot(request())).skipped, isTrue);
      expect(b.lan.byPrinter, isEmpty);
    });

    test('a CANCEL slip follows the cancel-slip switch, not auto-print', () async {
      final off = await build(
        setup: const PrintSetup(
          flags: PrintFlags(printCancelSlip: false),
          routing: KotRouting(defaultPrinterId: '1'),
        ),
      );
      expect((await off.coordinator.printKot(request(cancel: true))).skipped, isTrue);

      final on = await build(
        setup: const PrintSetup(
          flags: PrintFlags(autoPrintKot: false),
          routing: KotRouting(defaultPrinterId: '1'),
        ),
      );
      final s = await on.coordinator.printKot(request(cancel: true));
      expect(s.sentTo, ['Kitchen']);
      expect(text(on.lan.byPrinter['1']!.single), contains('CANCEL'));
    });

    test('no default printer chosen is reported, not silently dropped', () async {
      final b = await build(
        setup: const PrintSetup(routing: KotRouting(mode: KotRouteMode.one)),
      );
      final s = await b.coordinator.printKot(request());
      expect(s.skipped, isFalse);
      expect(s.hasProblem, isTrue);
      expect(s.message('KOT K0042'), contains('No KOT printer is chosen'));
    });

    test('a printer that is off keeps its slip and the others still print', () async {
      final b = await build();
      b.lan.failFor.add('2');
      final s = await b.coordinator.printKot(request());
      expect(s.sentTo, ['Kitchen']);
      expect(s.queuedFor, ['Juice']);
      expect(s.hasProblem, isTrue);
      expect(s.message('KOT K0042'), contains('Juice'));
      expect(s.message('KOT K0042'), contains('kept'));
    });

    test('the A4 print dialog printer never receives KOTs', () async {
      final b = await build(
        printers: [
          printer('1', 'Kitchen'),
          printer('9', 'Office', connection: PrinterConnection.system),
        ],
        setup: const PrintSetup(
          routing: KotRouting(
            mode: KotRouteMode.category,
            defaultPrinterId: '1',
            categoryPrinters: {'beverages': '9'},
          ),
        ),
      );
      final s = await b.coordinator.printKot(request());
      expect(s.sentTo, ['Kitchen']);
      expect(b.lan.byPrinter.containsKey('9'), isFalse);
    });

    test('a printer that is switched off is not used', () async {
      final b = await build(
        printers: [
          printer('1', 'Kitchen'),
          printer('2', 'Juice', active: false),
        ],
      );
      final s = await b.coordinator.printKot(request());
      // Coffee falls back to the default printer.
      expect(s.sentTo, ['Kitchen']);
      expect(text(b.lan.byPrinter['1']!.single), contains('Filter Coffee'));
    });

    test('KOT copies are honoured', () async {
      final once = await build();
      await once.coordinator.printKot(request());
      final twice = await build(
        setup: const PrintSetup(
          flags: PrintFlags(copiesKot: 2),
          routing: KotRouting(
            mode: KotRouteMode.category,
            defaultPrinterId: '1',
            categoryPrinters: {'beverages': '2'},
          ),
        ),
      );
      await twice.coordinator.printKot(request());
      expect(
        twice.lan.byPrinter['1']!.single.length,
        once.lan.byPrinter['1']!.single.length * 2,
      );
    });

    test('a failure loading settings never breaks the order', () async {
      final b = await build(failLoad: Exception('offline'));
      final s = await b.coordinator.printKot(request());
      expect(s.skipped, isTrue);
      expect(s.hasProblem, isFalse);
    });
  });

  group('printBill', () {
    final bill = sampleBill();

    test('prints on this device’s bill printer', () async {
      final b = await build();
      final s = await b.coordinator.printBill(bill, billPrinterId: '1');
      expect(s.sentTo, ['Kitchen']);
      expect(text(b.lan.byPrinter['1']!.single), contains('TAX INVOICE'));
    });

    test('skips when this device has no bill printer (use the old PDF path)',
        () async {
      final b = await build();
      expect((await b.coordinator.printBill(bill, billPrinterId: null)).skipped, isTrue);
      expect((await b.coordinator.printBill(bill, billPrinterId: 'gone')).skipped, isTrue);
      expect(b.lan.byPrinter, isEmpty);
    });

    test('a switched-off bill printer is skipped', () async {
      final b = await build(
        printers: [printer('1', 'Counter', active: false)],
      );
      expect((await b.coordinator.printBill(bill, billPrinterId: '1')).skipped, isTrue);
    });

    test('opens the drawer for a cash bill only', () async {
      bool opens(Uint8List x) {
        for (var i = 0; i < x.length - 2; i++) {
          if (x[i] == 0x1B && x[i + 1] == 0x70 && x[i + 2] == 0x00) return true;
        }
        return false;
      }

      final b = await build(printers: [printer('1', 'Counter', drawer: true)]);
      await b.coordinator.printBill(bill, billPrinterId: '1', isCashBill: true);
      await b.coordinator.printBill(bill, billPrinterId: '1', isCashBill: false);
      expect([for (final x in b.lan.byPrinter['1']!) opens(x)], [true, false]);
    });

    test('an offline bill printer keeps the bill for retry', () async {
      final b = await build();
      b.lan.failFor.add('1');
      final s = await b.coordinator.printBill(bill, billPrinterId: '1');
      expect(s.queuedFor, ['Kitchen']);
      expect(s.message('Bill'), contains('kept'));
    });
  });
}
