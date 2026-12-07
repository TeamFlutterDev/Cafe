/// Decides what to print where when a KOT is sent or a bill is printed:
/// loads the restaurant's printers and layout, routes the KOT by category,
/// builds the slips and hands them to the [PrintService].
///
/// Nothing here may break taking an order: if no printer is set up, settings
/// can't be loaded, or a printer is off, the result says so and the order
/// goes ahead (slips for an unreachable printer are kept and retried).
library;

import 'kot_routing.dart';
import 'print_models.dart';
import 'print_service.dart';
import 'printing_providers.dart';
import 'receipt_layouts.dart';

class KotPrintRequest {
  const KotPrintRequest({
    required this.kotNumber,
    required this.time,
    required this.items,
    this.tableLabel,
    this.coverLabel,
    this.waiterName,
    this.isCancel = false,
    this.cancelReason,
    this.editedBy,
    this.refKot,
  });

  final String kotNumber;
  final DateTime time;
  final List<KotPrintItem> items;
  final String? tableLabel;
  final String? coverLabel;
  final String? waiterName;
  final bool isCancel;
  final String? cancelReason;
  final String? editedBy;
  final String? refKot;
}

class PrintSummary {
  const PrintSummary({
    this.skipped = false,
    this.sentTo = const [],
    this.queuedFor = const [],
    this.failed = const [],
    this.problem,
  });

  /// Printing isn't set up (or switched off) — nothing was attempted and
  /// nothing is wrong. The caller keeps its old behaviour.
  final bool skipped;
  final List<String> sentTo;

  /// Printers that couldn't be reached; their slips are kept and retried.
  final List<String> queuedFor;
  final List<String> failed;
  final String? problem;

  bool get allSent =>
      !skipped && problem == null && queuedFor.isEmpty && failed.isEmpty;
  bool get hasProblem =>
      problem != null || queuedFor.isNotEmpty || failed.isNotEmpty;

  /// One line for a toast, e.g. "KOT K0042 printed on Kitchen, Juice".
  String message(String what) {
    if (skipped) return '';
    final parts = <String>[];
    if (sentTo.isNotEmpty) parts.add('$what printed on ${sentTo.join(', ')}');
    if (queuedFor.isNotEmpty) {
      parts.add(
        '${queuedFor.join(', ')} not reachable — $what is kept and will '
        'print when it is back',
      );
    }
    if (failed.isNotEmpty) {
      parts.add('Could not print $what on ${failed.join(', ')}');
    }
    if (problem != null) parts.add(problem!);
    return parts.join('. ');
  }
}

class PrintCoordinator {
  PrintCoordinator({
    required PrintService service,
    required Future<List<PrinterConfig>> Function() loadPrinters,
    required Future<PrintSetup> Function() loadSetup,
  }) : _service = service,
       _loadPrinters = loadPrinters,
       _loadSetup = loadSetup;

  final PrintService _service;
  final Future<List<PrinterConfig>> Function() _loadPrinters;
  final Future<PrintSetup> Function() _loadSetup;

  Future<({List<PrinterConfig> printers, PrintSetup setup})?> _load() async {
    try {
      final printers = (await _loadPrinters()).where((p) => p.isActive).toList();
      if (printers.isEmpty) return null;
      return (printers: printers, setup: await _loadSetup());
    } on Object {
      return null; // never block an order on printing settings
    }
  }

  /// Prints a KOT (or CANCEL slip), split across kitchens by category.
  Future<PrintSummary> printKot(KotPrintRequest r) async {
    final loaded = await _load();
    if (loaded == null) return const PrintSummary(skipped: true);
    final flags = loaded.setup.flags;
    if (r.isCancel ? !flags.printCancelSlip : !flags.autoPrintKot) {
      return const PrintSummary(skipped: true);
    }

    // KOTs go to receipt / installed printers, never the A4 print dialog.
    final candidates = loaded.printers
        .where((p) => p.connection != PrinterConnection.system)
        .toList();
    if (candidates.isEmpty) return const PrintSummary(skipped: true);
    final byId = {for (final p in candidates) p.id: p};

    final parts = splitKotByPrinter(
      r.items,
      loaded.setup.routing,
      usablePrinterIds: byId.keys.toSet(),
    );
    if (parts.isEmpty) {
      return const PrintSummary(
        problem:
            'No KOT printer is chosen. Set a default under Admin → Printing → '
            'KOT routing.',
      );
    }

    final sent = <String>[];
    final queued = <String>[];
    final failed = <String>[];
    for (final part in parts) {
      final printer = byId[part.printerId]!;
      final doc = buildKotSlip(
        KotPrintData(
          kotNumber: r.kotNumber,
          time: r.time,
          items: part.items,
          tableLabel: r.tableLabel,
          coverLabel: r.coverLabel,
          waiterName: r.waiterName,
          printerName: printer.name,
          partIndex: part.index,
          partTotal: part.total,
          isCancel: r.isCancel,
          cancelReason: r.cancelReason,
          editedBy: r.editedBy,
          refKot: r.refKot,
        ),
        flags,
      );
      final result = await _service.printDoc(
        printer,
        doc,
        label: '${r.isCancel ? 'CANCEL' : 'KOT'} ${r.kotNumber} · ${printer.name}',
        copies: flags.copiesKot,
      );
      if (result.sent) {
        sent.add(printer.name);
      } else if (result.queued) {
        queued.add(printer.name);
      } else {
        failed.add(printer.name);
      }
    }
    return PrintSummary(sentTo: sent, queuedFor: queued, failed: failed);
  }

  /// Prints a bill on this device's bill printer. [PrintSummary.skipped] means
  /// this device has no bill printer, so the caller uses the print dialog.
  Future<PrintSummary> printBill(
    BillPrintData data, {
    required String? billPrinterId,
    bool isCashBill = false,
  }) async {
    if (billPrinterId == null) return const PrintSummary(skipped: true);
    final loaded = await _load();
    if (loaded == null) return const PrintSummary(skipped: true);
    final printer = loaded.printers
        .where((p) => p.id == billPrinterId)
        .firstOrNull;
    if (printer == null) return const PrintSummary(skipped: true);

    final flags = loaded.setup.flags;
    final result = await _service.printDoc(
      printer,
      buildBillReceipt(data, flags),
      label: 'Bill ${data.billNo}',
      copies: flags.copiesBill,
      isCashBill: isCashBill,
    );
    return result.sent
        ? PrintSummary(sentTo: [printer.name])
        : result.queued
        ? PrintSummary(queuedFor: [printer.name])
        : PrintSummary(failed: [printer.name], problem: result.error);
  }
}
