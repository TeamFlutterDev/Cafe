import 'dart:typed_data';

import 'package:cafe/features/printing/print_models.dart';
import 'package:cafe/features/printing/print_queue.dart';
import 'package:cafe/features/printing/print_service.dart';
import 'package:cafe/features/printing/printer_transports.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/features/printing/receipt_doc.dart';
import 'package:cafe/features/printing/ui/print_queue_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _Down implements PrinterTransport {
  bool up = false;
  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    if (!up) throw const PrintException('off');
  }
}

const _printer = PrinterConfig(
  id: 'k',
  companyId: 'c',
  name: 'Kitchen',
  address: '1.2.3.4',
);

void main() {
  testWidgets('shows waiting slips, retries, and clears when printed', (
    t,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final down = _Down();
    final service = PrintService(
      transports: {PrinterConnection.lan: down},
      queue: PrintQueue(),
    );
    await service.init();

    await t.pumpWidget(
      ProviderScope(
        overrides: [printServiceProvider.overrideWithValue(service)],
        child: const MaterialApp(
          home: Scaffold(body: PrintQueueBanner(child: Text('content'))),
        ),
      ),
    );
    expect(find.text('content'), findsOneWidget);
    expect(find.textContaining('waiting'), findsNothing);

    await t.runAsync(
      () => service.printDoc(
        _printer,
        const ReceiptDoc([TextLine('x')]),
        label: 'KOT K1',
      ),
    );
    await t.pump();
    expect(find.textContaining('1 slip waiting'), findsOneWidget);
    expect(find.textContaining('Kitchen'), findsOneWidget);

    // Still off: Retry keeps the slip.
    await t.tap(find.text('Retry now'));
    await t.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('1 slip waiting'), findsOneWidget);

    down.up = true;
    await t.tap(find.text('Retry now'));
    await t.pump(const Duration(milliseconds: 50));
    await t.pump(const Duration(milliseconds: 50));
    expect(service.pending.value, isEmpty);
    expect(find.textContaining('slip waiting'), findsNothing); // banner gone
    expect(find.textContaining('printed'), findsOneWidget); // confirmation
  });

  testWidgets('discarding asks first', (t) async {
    SharedPreferences.setMockInitialValues({});
    final service = PrintService(
      transports: {PrinterConnection.lan: _Down()},
      queue: PrintQueue(),
    );
    await service.init();
    await t.pumpWidget(
      ProviderScope(
        overrides: [printServiceProvider.overrideWithValue(service)],
        child: const MaterialApp(
          home: Scaffold(body: PrintQueueBanner(child: Text('content'))),
        ),
      ),
    );
    await t.runAsync(
      () => service.printDoc(
        _printer,
        const ReceiptDoc([TextLine('x')]),
        label: 'KOT K1',
      ),
    );
    await t.pump();

    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(find.text('Discard waiting slips?'), findsOneWidget);
    await t.tap(find.text('Keep'));
    await t.pumpAndSettle();
    expect(service.pending.value, hasLength(1));

    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    await t.runAsync(() async {
      await t.tap(find.widgetWithText(FilledButton, 'Discard'));
    });
    await t.pumpAndSettle();
    expect(service.pending.value, isEmpty);
  });
}
