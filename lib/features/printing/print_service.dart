/// Sends receipts to printers and keeps anything that fails to send.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'escpos_encoder.dart';
import 'print_models.dart';
import 'print_queue.dart';
import 'printer_transports.dart';
import 'receipt_doc.dart';
import 'receipt_pdf.dart';
import 'receipt_rasterizer.dart';

class PrintResult {
  const PrintResult.sent() : sent = true, queued = false, error = null;
  const PrintResult.queued(this.error) : sent = false, queued = true;
  const PrintResult.failed(this.error) : sent = false, queued = false;

  /// Delivered to the printer.
  final bool sent;

  /// Couldn't be delivered, but kept and will be retried.
  final bool queued;
  final String? error;
}

class PrintService {
  PrintService({
    Map<PrinterConnection, PrinterTransport>? transports,
    PrintQueue? queue,
    Future<Uint8List> Function(ReceiptDoc doc, String paper)? renderPdf,
    Future<ReceiptDoc> Function(PrinterConfig printer, ReceiptDoc doc)?
        prepareDoc,
    DateTime Function()? clock,
  }) : _transports = transports ?? defaultTransports(),
       _queue = queue ?? PrintQueue(),
       _renderPdf =
           renderPdf ?? ((doc, paper) => renderReceiptPdf(doc, paper: paper)),
       _prepareDoc = prepareDoc ?? prepareReceiptDoc,
       _clock = clock ?? DateTime.now;

  final Map<PrinterConnection, PrinterTransport> _transports;
  final PrintQueue _queue;
  final Future<Uint8List> Function(ReceiptDoc doc, String paper) _renderPdf;
  final Future<ReceiptDoc> Function(PrinterConfig printer, ReceiptDoc doc)
      _prepareDoc;
  final DateTime Function() _clock;

  /// Jobs waiting for a printer. The shell shows a banner while not empty.
  final ValueNotifier<List<PrintJob>> pending = ValueNotifier(const []);

  Timer? _timer;
  bool _retrying = false;

  Future<void> init() async {
    pending.value = await _queue.load(now: _clock());
  }

  /// Retries waiting jobs every [every] while the app is open.
  void startRetrying({Duration every = const Duration(seconds: 30)}) {
    _timer?.cancel();
    _timer = Timer.periodic(every, (_) => unawaited(retryPending()));
  }

  void dispose() {
    _timer?.cancel();
    pending.dispose();
  }

  static bool _needsPrepare(PrinterConfig printer, ReceiptDoc doc) {
    final checkLocal = printer.connection.isRaw && printer.printLocalLanguage;
    for (final line in doc.lines) {
      if (line is LogoLine) return true;
      if (checkLocal) {
        if (line is TextLine && containsNonLatinScript(line.text)) return true;
        if (line is PairLine &&
            (containsNonLatinScript(line.left) ||
                containsNonLatinScript(line.right))) {
          return true;
        }
        if (line is ColumnsLine &&
            line.cols.any((c) => containsNonLatinScript(c.text))) {
          return true;
        }
      }
    }
    return false;
  }

  /// Prints [doc] on [printer] ([copies] times). A cash drawer only opens when
  /// [isCashBill] and the printer has that option on. If the printer can't be
  /// reached the job is kept for retry (not for the print dialog, where the
  /// user can simply try again).
  Future<PrintResult> printDoc(
    PrinterConfig printer,
    ReceiptDoc doc, {
    required String label,
    int copies = 1,
    bool isCashBill = false,
  }) async {
    final prepared = _needsPrepare(printer, doc)
        ? await _prepareDoc(printer, doc)
        : doc;
    final kind = printer.connection.isRaw
        ? PrintPayloadKind.raw
        : PrintPayloadKind.pdf;
    final Uint8List payload;
    if (kind == PrintPayloadKind.raw) {
      final one = encodeEscPos(
        prepared,
        paperMm: printer.paperMm,
        cut: printer.cutPaper,
        openDrawer: printer.openDrawer && isCashBill,
        beep: printer.beep,
      );
      payload = copies <= 1
          ? one
          : Uint8List.fromList([for (var i = 0; i < copies; i++) ...one]);
    } else {
      payload = await _renderPdf(prepared, printer.paper);
    }

    final job = PrintJob(
      id: const Uuid().v4(),
      printer: printer,
      label: label,
      kind: kind,
      payload: payload,
      createdAt: _clock(),
    );
    final copiesToSend = kind == PrintPayloadKind.pdf ? copies : 1;
    try {
      for (var i = 0; i < copiesToSend; i++) {
        await _send(job);
      }
      return const PrintResult.sent();
    } on PrintException catch (e) {
      if (printer.connection == PrinterConnection.system) {
        return PrintResult.failed(e.message);
      }
      await _enqueue(job.failedAgain(e.message));
      return PrintResult.queued(e.message);
    }
  }

  Future<void> _send(PrintJob job) {
    final transport = _transports[job.printer.connection];
    if (transport == null) {
      throw PrintException(
        'No way to print to ${job.printer.connection.wire} printers here.',
      );
    }
    return transport.send(job.printer, job.payload);
  }

  Future<void> _enqueue(PrintJob job) async {
    final next = [...pending.value, job];
    pending.value = List.unmodifiable(next);
    await _queue.save(next);
  }

  /// Tries every waiting job once; returns how many were delivered.
  Future<int> retryPending() async {
    if (_retrying || pending.value.isEmpty) return 0;
    _retrying = true;
    try {
      var sent = 0;
      final remaining = <PrintJob>[];
      for (final job in pending.value) {
        if (!job.createdAt.isAfter(_clock().subtract(_queue.maxAge))) {
          continue; // too old to be useful
        }
        try {
          await _send(job);
          sent++;
        } on PrintException catch (e) {
          remaining.add(job.failedAgain(e.message));
        }
      }
      pending.value = List.unmodifiable(remaining);
      await _queue.save(remaining);
      return sent;
    } finally {
      _retrying = false;
    }
  }

  /// Gives up on a waiting job (the cashier chose not to print it).
  Future<void> discard(String jobId) async {
    final next = [
      for (final j in pending.value)
        if (j.id != jobId) j,
    ];
    pending.value = List.unmodifiable(next);
    await _queue.save(next);
  }

  Future<void> discardAll() async {
    pending.value = const [];
    await _queue.save(const []);
  }
}
