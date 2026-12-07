/// How bytes actually reach a printer. Each transport is small and isolated
/// so the print service can be tested with fakes and a hardware problem stays
/// confined to its own connection type.
library;

import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:print_bluetooth_thermal/print_bluetooth_thermal.dart';
import 'package:printing/printing.dart';

import 'print_models.dart';

/// A problem with a printer, in words a cashier can act on.
class PrintException implements Exception {
  const PrintException(this.message);
  final String message;

  @override
  String toString() => message;
}

abstract class PrinterTransport {
  Future<void> send(PrinterConfig printer, Uint8List payload);
}

/// Network printer: raw ESC/POS over TCP (port 9100 by default).
class LanTransport implements PrinterTransport {
  const LanTransport({this.timeout = const Duration(seconds: 4)});

  final Duration timeout;

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    if (kIsWeb) {
      throw const PrintException(
        'Network printers can’t be used from the browser — use the app.',
      );
    }
    final host = printer.address.trim();
    if (host.isEmpty) {
      throw PrintException('No IP address is set for ${printer.name}.');
    }
    Socket? socket;
    try {
      socket = await Socket.connect(host, printer.port, timeout: timeout);
      socket.add(payload);
      await socket.flush();
    } on SocketException {
      throw PrintException(
        'Can’t reach ${printer.name} ($host:${printer.port}). Check that it is '
        'on, on the same Wi-Fi, and the IP address is right.',
      );
    } on TimeoutException {
      throw PrintException('${printer.name} ($host) did not answer in time.');
    } finally {
      await socket?.close();
    }
  }
}

/// Paired Bluetooth printer (raw ESC/POS).
class BluetoothTransport implements PrinterTransport {
  const BluetoothTransport();

  // The plugin keeps one connection; remember which printer it belongs to.
  static String? _connectedMac;

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    if (kIsWeb) {
      throw const PrintException(
        'Bluetooth printers can’t be used from the browser — use the app.',
      );
    }
    final mac = printer.address.trim();
    if (mac.isEmpty) {
      throw PrintException('No Bluetooth printer is chosen for ${printer.name}.');
    }
    if (!await PrintBluetoothThermal.isPermissionBluetoothGranted) {
      throw const PrintException(
        'Bluetooth permission is off. Allow Bluetooth for this app in the '
        'phone settings, then try again.',
      );
    }
    if (!await PrintBluetoothThermal.bluetoothEnabled) {
      throw const PrintException('Bluetooth is switched off. Turn it on.');
    }

    final connected = await PrintBluetoothThermal.connectionStatus;
    if (!connected || _connectedMac != mac) {
      if (connected) await PrintBluetoothThermal.disconnect;
      final ok = await PrintBluetoothThermal.connect(macPrinterAddress: mac);
      if (!ok) {
        _connectedMac = null;
        throw PrintException(
          'Can’t connect to ${printer.name}. Is it on, paired and in range?',
        );
      }
      _connectedMac = mac;
    }
    if (!await PrintBluetoothThermal.writeBytes(payload)) {
      _connectedMac = null;
      throw PrintException('Sending to ${printer.name} failed.');
    }
  }
}

bool get _isDesktop =>
    !kIsWeb &&
    (defaultTargetPlatform == TargetPlatform.windows ||
        defaultTargetPlatform == TargetPlatform.macOS ||
        defaultTargetPlatform == TargetPlatform.linux);

/// A printer installed on this computer (USB with a driver), printed as a PDF
/// without showing a dialog.
class InstalledPrinterTransport implements PrinterTransport {
  const InstalledPrinterTransport();

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    if (!_isDesktop) {
      throw const PrintException(
        'USB / installed printers work on a Windows, Mac or Linux computer.',
      );
    }
    final wanted = printer.address.trim();
    final printers = await Printing.listPrinters();
    final match = printers.where((p) => p.name == wanted).firstOrNull;
    if (match == null) {
      throw PrintException(
        'The printer “$wanted” is not installed on this computer.',
      );
    }
    final ok = await Printing.directPrintPdf(
      printer: match,
      onLayout: (_) async => payload,
      name: printer.name,
    );
    if (!ok) throw PrintException('${printer.name} did not accept the print.');
  }
}

/// The normal print dialog (A4 / A5, and the fallback anywhere).
class SystemDialogTransport implements PrinterTransport {
  const SystemDialogTransport();

  @override
  Future<void> send(PrinterConfig printer, Uint8List payload) async {
    await Printing.layoutPdf(
      onLayout: (_) async => payload,
      name: printer.name,
    );
  }
}

Map<PrinterConnection, PrinterTransport> defaultTransports() => const {
  PrinterConnection.lan: LanTransport(),
  PrinterConnection.bluetooth: BluetoothTransport(),
  PrinterConnection.usb: InstalledPrinterTransport(),
  PrinterConnection.system: SystemDialogTransport(),
};

/// Printers installed on this computer, for the USB picker.
Future<List<String>> listInstalledPrinters() async {
  if (!_isDesktop) return const [];
  try {
    return [for (final p in await Printing.listPrinters()) p.name];
  } on Object {
    return const [];
  }
}

/// Paired Bluetooth printers as (name, address), for the Bluetooth picker.
Future<List<(String, String)>> listPairedBluetoothPrinters() async {
  if (kIsWeb) return const [];
  try {
    return [
      for (final b in await PrintBluetoothThermal.pairedBluetooths)
        (b.name, b.macAdress),
    ];
  } on Object {
    return const [];
  }
}
