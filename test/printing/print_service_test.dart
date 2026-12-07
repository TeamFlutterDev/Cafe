import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/print_queue.dart';
import 'package:cafe/features/printing/print_service.dart';
import 'package:cafe/features/printing/printer_transports.dart';
import 'package:cafe/features/printing/receipt_doc.dart';
import 'package:cafe/features/printing/receipt_pdf.dart';
import 'package:cafe/features/printing/receipt_render.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

PrinterConfig printer({
  PrinterConnection connection = PrinterConnection.lan,
  String paper = '80',
  bool drawer = false,
  bool cut = true,
}) => PrinterConfig(
  id: 'p1',
  companyId: 'c',
  name: 'Kitchen',
  connection: connection,
  address: '192.168.1.50',
  paper: paper,
  openDrawer: drawer,
  cutPaper: cut,
);

const doc = ReceiptDoc([TextLine('Hello')]);

class FakeTransport implements PrinterTransport {
  FakeTransport({this.failWith});
  String? failWith;
  final sent = <Uint8List>[];

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    if (failWith != null) throw PrintException(failWith!);
    sent.add(payload);
  }
}

Future<PrintService> service(
  FakeTransport lan, {
  DateTime Function()? clock,
}) async {
  SharedPreferences.setMockInitialValues({});
  final s = PrintService(
    transports: {
      PrinterConnection.lan: lan,
      PrinterConnection.system: FakeTransport(),
    },
    queue: PrintQueue(),
    renderPdf: (d, p) async => Uint8List.fromList([1, 2, 3]),
    clock: clock,
  );
  await s.init();
  return s;
}

void main() {
  group('PrintService', () {
    test('delivers a job to the printer', () async {
      final lan = FakeTransport();
      final s = await service(lan);
      final r = await s.printDoc(printer(), doc, label: 'KOT K1');
      expect(r.sent, isTrue);
      expect(lan.sent, hasLength(1));
      expect(s.pending.value, isEmpty);
    });

    test('a printer that is off keeps the job instead of losing it', () async {
      final lan = FakeTransport(failWith: 'Can’t reach Kitchen');
      final s = await service(lan);
      final r = await s.printDoc(printer(), doc, label: 'KOT K1');
      expect(r.sent, isFalse);
      expect(r.queued, isTrue);
      expect(r.error, contains('Can’t reach'));
      expect(s.pending.value, hasLength(1));
      expect(s.pending.value.single.label, 'KOT K1');
      expect(s.pending.value.single.attempts, 1);
    });

    test('waiting jobs are sent once the printer is back', () async {
      final lan = FakeTransport(failWith: 'off');
      final s = await service(lan);
      await s.printDoc(printer(), doc, label: 'KOT K1');
      await s.printDoc(printer(), doc, label: 'KOT K2');
      expect(s.pending.value, hasLength(2));

      lan.failWith = null;
      final sent = await s.retryPending();
      expect(sent, 2);
      expect(s.pending.value, isEmpty);
      expect(lan.sent, hasLength(2));
    });

    test('a retry that fails again keeps the job and counts the attempt',
        () async {
      final lan = FakeTransport(failWith: 'off');
      final s = await service(lan);
      await s.printDoc(printer(), doc, label: 'KOT K1');
      await s.retryPending();
      expect(s.pending.value.single.attempts, 2);
    });

    test('waiting jobs survive an app restart', () async {
      final lan = FakeTransport(failWith: 'off');
      final s = await service(lan);
      await s.printDoc(printer(), doc, label: 'KOT K1');

      // A new service reading the same storage.
      final reopened = PrintService(
        transports: {PrinterConnection.lan: FakeTransport()},
        queue: PrintQueue(),
      );
      await reopened.init();
      expect(reopened.pending.value, hasLength(1));
      expect(reopened.pending.value.single.label, 'KOT K1');
      expect(reopened.pending.value.single.printer.name, 'Kitchen');
    });

    test('a job older than the limit is dropped, not printed', () async {
      var now = DateTime(2026, 12, 7, 9);
      final lan = FakeTransport(failWith: 'off');
      final s = await service(lan, clock: () => now);
      await s.printDoc(printer(), doc, label: 'old KOT');
      now = now.add(const Duration(hours: 13));
      lan.failWith = null;
      expect(await s.retryPending(), 0);
      expect(lan.sent, isEmpty);
      expect(s.pending.value, isEmpty);
    });

    test('the print dialog is never queued', () async {
      final s = await service(FakeTransport());
      final sys = PrintService(
        transports: {PrinterConnection.system: FakeTransport(failWith: 'no')},
        queue: PrintQueue(),
        renderPdf: (d, p) async => Uint8List(0),
      );
      await sys.init();
      final r = await sys.printDoc(
        printer(connection: PrinterConnection.system, paper: 'A4'),
        doc,
        label: 'Report',
      );
      expect(r.queued, isFalse);
      expect(r.error, 'no');
      expect(sys.pending.value, isEmpty);
      expect(s.pending.value, isEmpty);
    });

    test('copies are sent back to back in one go for thermal printers',
        () async {
      final lan = FakeTransport();
      final s = await service(lan);
      await s.printDoc(printer(cut: false), doc, label: 'Bill', copies: 2);
      final once = FakeTransport();
      final s2 = await service(once);
      await s2.printDoc(printer(cut: false), doc, label: 'Bill');
      expect(lan.sent.single.length, once.sent.single.length * 2);
    });

    test('the cash drawer opens only for a cash bill on a drawer printer',
        () async {
      bool opens(Uint8List b) {
        for (var i = 0; i < b.length - 2; i++) {
          if (b[i] == 0x1B && b[i + 1] == 0x70 && b[i + 2] == 0x00) return true;
        }
        return false;
      }

      final lan = FakeTransport();
      final s = await service(lan);
      await s.printDoc(printer(drawer: true), doc, label: 'KOT');
      await s.printDoc(printer(drawer: true), doc,
          label: 'Bill', isCashBill: true);
      await s.printDoc(printer(drawer: false), doc,
          label: 'Bill', isCashBill: true);
      expect([for (final b in lan.sent) opens(b)], [false, true, false]);
    });

    test('a person can discard a waiting job', () async {
      final s = await service(FakeTransport(failWith: 'off'));
      await s.printDoc(printer(), doc, label: 'KOT K1');
      await s.discard(s.pending.value.single.id);
      expect(s.pending.value, isEmpty);
      final reopened = PrintService(
        transports: {PrinterConnection.lan: FakeTransport()},
        queue: PrintQueue(),
      );
      await reopened.init();
      expect(reopened.pending.value, isEmpty);
    });

    test('a connection with no transport is reported, not crashed', () async {
      SharedPreferences.setMockInitialValues({});
      final s = PrintService(transports: {}, queue: PrintQueue());
      await s.init();
      final r = await s.printDoc(printer(), doc, label: 'KOT');
      expect(r.queued, isTrue);
      expect(r.error, contains('No way to print'));
    });
  });

  group('PrintQueue', () {
    test('an unreadable entry is skipped, the rest are kept', () async {
      SharedPreferences.setMockInitialValues({
        'print_queue_v1':
            '[{"nonsense":true},{"id":"a","printer":${_printerJson()},'
            '"label":"ok","kind":"raw","payload":"AQID",'
            '"created_at":"${DateTime.now().toIso8601String()}","attempts":0}]',
      });
      final jobs = await PrintQueue().load();
      expect(jobs, hasLength(1));
      expect(jobs.single.label, 'ok');
      expect(jobs.single.payload, [1, 2, 3]);
    });

    test('corrupt storage gives an empty queue', () async {
      SharedPreferences.setMockInitialValues({'print_queue_v1': '{{{{'});
      expect(await PrintQueue().load(), isEmpty);
    });

    test('keeps only the newest jobs when over the limit', () async {
      SharedPreferences.setMockInitialValues({});
      final q = PrintQueue(maxJobs: 2);
      PrintJob job(String id) => PrintJob(
        id: id,
        printer: printer(),
        label: id,
        kind: PrintPayloadKind.raw,
        payload: Uint8List(1),
        createdAt: DateTime.now(),
      );
      await q.save([job('a'), job('b'), job('c')]);
      expect((await q.load()).map((j) => j.id), ['b', 'c']);
    });
  });

  group('LanTransport (real socket)', () {
    test('sends the bytes to a listening printer', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final received = <int>[];
      final done = Completer<void>();
      server.listen((client) {
        client.listen(received.addAll, onDone: () {
          client.destroy();
          done.complete();
        });
      });
      final p = printer().copyWith(
        address: '127.0.0.1',
        port: server.port,
      );
      await const LanTransport().send(p, Uint8List.fromList([1, 2, 3, 4]));
      await done.future.timeout(const Duration(seconds: 3));
      expect(received, [1, 2, 3, 4]);
      await server.close();
    });

    test('an unreachable printer gives a plain-language error', () async {
      final server = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = server.port;
      await server.close(); // nothing listens on this port any more
      final p = printer().copyWith(address: '127.0.0.1', port: port);
      expect(
        () => const LanTransport().send(p, Uint8List(1)),
        throwsA(
          isA<PrintException>().having(
            (e) => e.message,
            'message',
            contains('Can’t reach Kitchen'),
          ),
        ),
      );
    });

    test('a printer with no address is reported', () async {
      final p = printer().copyWith(address: '  ');
      expect(
        () => const LanTransport().send(p, Uint8List(1)),
        throwsA(isA<PrintException>()),
      );
    });
  });

  group('PDF and on-screen rendering', () {
    test('renders a valid PDF for roll and A4 paper', () async {
      for (final paper in ['58', '80', 'A5', 'A4']) {
        final bytes = await renderReceiptPdf(
          const ReceiptDoc([
            TextLine('RASABHOJAN', align: ReceiptAlign.center, bold: true, size: 2),
            PairLine('Total', '₹252.00', bold: true),
            RuleLine(),
            QrLine('upi://pay?pa=a@b'),
            TextLine('NOT PAID', invert: true),
          ]),
          paper: paper,
        );
        expect(String.fromCharCodes(bytes.sublist(0, 5)), '%PDF-');
      }
    });

    test('layoutReceipt wraps, pads and numbers rows like the printer', () {
      final rows = layoutReceipt(
        const ReceiptDoc([
          PairLine('Total', '10.00'),
          TextLine('₹ 5', align: ReceiptAlign.center),
          QrLine('x'),
        ]),
        20,
      );
      expect(rows[0].text, 'Total${' ' * 10}10.00');
      expect(rows[1].text, '₹ 5');
      expect(rows[2].qr, 'x');

      final ascii = layoutReceipt(
        const ReceiptDoc([TextLine('₹ 5')]),
        20,
        asciiOnly: true,
      );
      expect(ascii.single.text, 'Rs 5');
    });
  });

  group('model json', () {
    test('PrinterConfig round-trips', () {
      final p = printer(connection: PrinterConnection.bluetooth, paper: '58');
      final back = PrinterConfig.fromJson(p.toJson());
      expect(back.connection, PrinterConnection.bluetooth);
      expect(back.paperMm, 58);
      expect(back.name, 'Kitchen');
      expect(back.connection.isRaw, isTrue);
      expect(PrinterConnection.usb.isRaw, isFalse);
    });

    test('PrintFlags reads the live column names and tolerates a missing row',
        () {
      expect(PrintFlags.fromJson(null).showFssai, isTrue);
      final f = PrintFlags.fromJson({
        'print_gstin': false,
        'print_qr_code': false,
        'footer_text': 'Bye',
        'kot_big_table': false,
        'copies_bill': 9,
      });
      expect(f.showGstin, isFalse);
      expect(f.showUpiQr, isFalse);
      expect(f.footerText, 'Bye');
      expect(f.kotBigTable, isFalse);
      expect(f.copiesBill, 5); // clamped
      expect(PrintFlags.fromJson(f.toJson()).footerText, 'Bye');
    });
  });
}

String _printerJson() =>
    '{"id":"p1","company_id":"c","name":"Kitchen","connection":"lan",'
    '"address":"1.2.3.4","port":9100,"paper":"80"}';
