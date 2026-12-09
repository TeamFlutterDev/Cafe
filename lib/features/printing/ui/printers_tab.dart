import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../../core/backend/backend.dart';
import '../../../core/services/device_settings_service.dart';
import '../../../core/utils/api_helper.dart';
import '../../admin/presentation/widgets/admin_ui.dart';
import '../print_models.dart';
import '../print_prefs.dart';
import '../printer_transports.dart';
import '../printing_providers.dart';
import '../sample_receipts.dart';
import '../../../core/access/access_guard.dart';

String connectionLabel(PrinterConnection c) => switch (c) {
  PrinterConnection.lan => 'LAN / Wi-Fi',
  PrinterConnection.usb => 'USB (installed)',
  PrinterConnection.bluetooth => 'Bluetooth',
  PrinterConnection.system => 'System dialog',
};

IconData connectionIcon(PrinterConnection c) => switch (c) {
  PrinterConnection.lan => Icons.wifi_rounded,
  PrinterConnection.usb => Icons.usb_rounded,
  PrinterConnection.bluetooth => Icons.bluetooth_rounded,
  PrinterConnection.system => Icons.print_rounded,
};

String _summary(PrinterConfig p) {
  final where = switch (p.connection) {
    PrinterConnection.lan => '${p.address}:${p.port}',
    PrinterConnection.system => 'Print dialog',
    _ => p.address.isEmpty ? 'not chosen' : p.address,
  };
  final paper = p.isRoll ? '${p.paper} mm' : p.paper;
  return '$where · $paper';
}

/// Tab ② — the restaurant's printers (locked preview: settings_config ②).
class PrintersTab extends ConsumerStatefulWidget {
  const PrintersTab({
    super.key,
    required this.companyId,
    required this.companyName,
  });

  final String companyId;
  final String companyName;

  @override
  ConsumerState<PrintersTab> createState() => _PrintersTabState();
}

class _PrintersTabState extends ConsumerState<PrintersTab> {
  String? _selectedId;
  PrinterConfig? _newDraft;
  DeviceSettings _device = const DeviceSettings();

  @override
  void initState() {
    super.initState();
    _loadDevice();
  }

  Future<void> _loadDevice() async {
    try {
      final d = await DeviceSettingsService.load();
      if (mounted) setState(() => _device = d);
    } on Object {
      // Keep defaults.
    }
  }

  Future<void> _setBillPrinter(String? id) async {
    final next = id == null
        ? _device.copyWith(clearBillPrinter: true)
        : _device.copyWith(billPrinterId: id);
    setState(() => _device = next);
    await DeviceSettingsService.save(next);
  }

  void _add() {
    setState(() {
      _newDraft = PrinterConfig(
        id: const Uuid().v4(),
        companyId: widget.companyId,
        name: 'New printer',
      );
      _selectedId = _newDraft!.id;
    });
  }

  Future<bool> _save(PrinterConfig p) async {
    try {
      if (!await ensureAccess(context, 'prn.printer') || !mounted) return false;
      await safeApiCall(
        () => Backend.savePrinter(p.toJson()),
        timeout: const Duration(seconds: 20),
      );
      await PrintPrefs.setPrintLocalLanguage(p.id, p.printLocalLanguage);
      ref.invalidate(printersProvider(widget.companyId));
      if (mounted) AppFeedback.success(context, 'Printer “${p.name}” saved');
      setState(() => _newDraft = null);
      return true;
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
      return false;
    }
  }

  bool _deleting = false;

  Future<void> _delete(PrinterConfig p) async {
    if (_deleting) return;
    setState(() => _deleting = true);
    try {
      if (!await ensureAccess(context, 'prn.printer') || !mounted) return;
      await safeApiCall(
        () => Backend.deletePrinter(p.id),
        timeout: const Duration(seconds: 20),
      );
      ref.invalidate(printersProvider(widget.companyId));
      ref.invalidate(printSetupProvider(widget.companyId));
      if (_device.billPrinterId == p.id) await _setBillPrinter(null);
      if (mounted) {
        setState(() {
          _selectedId = null;
          _newDraft = null;
        });
        AppFeedback.success(context, 'Printer removed');
      }
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Future<void> _test(PrinterConfig p) async {
    final result = await ref
        .read(printServiceProvider)
        .printDoc(
          p,
          buildTestPrint(
            companyName: widget.companyName,
            printerName: p.name,
            connection: connectionLabel(p.connection),
          ),
          label: 'Test print · ${p.name}',
        );
    if (!mounted) return;
    if (result.sent) {
      AppFeedback.success(context, 'Test page sent to ${p.name}');
    } else if (result.queued) {
      AppFeedback.warn(
        context,
        '${result.error} The test page is kept and will print when the '
        'printer is back.',
      );
    } else {
      AppFeedback.warn(context, result.error ?? 'Could not print');
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final async = ref.watch(printersProvider(widget.companyId));
    return async.when(
      loading: () => const Padding(
        padding: EdgeInsets.all(40),
        child: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => AdminCard(
        child: Text(
          'Couldn’t load printers. Check the connection and refresh.',
          style: GoogleFonts.inter(color: t.muted),
        ),
      ),
      data: (saved) {
        final printers = [...saved, if (_newDraft != null) _newDraft!];
        final selected = printers
            .where((p) => p.id == _selectedId)
            .firstOrNull;
        final isNew = selected != null && selected.id == _newDraft?.id;

        final left = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _listCard(t, printers),
            if (selected != null) ...[
              const SizedBox(height: 16),
              AdminCard(
                child: PrinterEditor(
                  key: ValueKey(selected.id),
                  printer: selected,
                  isNew: isNew,
                  deleting: _deleting,
                  onSave: _save,
                  onDelete: () => _delete(selected),
                  onTest: _test,
                  onCancel: () => setState(() {
                    _selectedId = null;
                    _newDraft = null;
                  }),
                ),
              ),
            ],
          ],
        );
        final right = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [_deviceCard(t, saved), const SizedBox(height: 16), _helpCard(t)],
        );
        return LayoutBuilder(
          builder: (context, c) => c.maxWidth >= 900
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: left),
                    const SizedBox(width: 20),
                    SizedBox(width: 340, child: right),
                  ],
                )
              : Column(children: [left, const SizedBox(height: 16), right]),
        );
      },
    );
  }

  Widget _listCard(AdminTokens t, List<PrinterConfig> printers) {
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text('Printers', style: adminHeadingStyle(t))),
              AdminButton(
                label: 'Add printer',
                icon: Icons.add_rounded,
                primary: true,
                onPressed: _add,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Every printer in the restaurant. Thermal printers print '
            'directly — no print dialog.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 12),
          if (printers.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 20),
              child: Text(
                'No printers yet. Tap “Add printer”. Until one is added, '
                'bills use the print dialog and KOTs are not printed.',
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
            ),
          for (final p in printers)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: p.id == _selectedId ? t.accentTint : t.surface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: p.id == _selectedId ? AdminTokens.primary : t.border,
                    width: p.id == _selectedId ? 1.6 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(12),
                  onTap: () => setState(() {
                    _selectedId = p.id;
                    if (p.id != _newDraft?.id) _newDraft = null;
                  }),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        Container(
                          width: 40,
                          height: 40,
                          decoration: BoxDecoration(
                            color: t.subtle,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(connectionIcon(p.connection), color: t.muted),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                p.name,
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 14,
                                  color: t.text,
                                ),
                              ),
                              Text(
                                _summary(p),
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 12,
                                  color: t.muted,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (!p.isActive)
                          Text(
                            'Off',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: t.accentText,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _deviceCard(AdminTokens t, List<PrinterConfig> saved) {
    final usable = saved.where((p) => p.isActive).toList();
    final current = usable.any((p) => p.id == _device.billPrinterId)
        ? _device.billPrinterId
        : null;
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('This device', style: adminHeadingStyle(t)),
          const SizedBox(height: 4),
          Text(
            'Saved on this device only.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 14),
          AdminField(
            label: 'Print bills on',
            child: DropdownButtonFormField<String?>(
              key: ValueKey('bill-printer-$current-${usable.length}'),
              initialValue: current,
              isExpanded: true,
              decoration: adminInputDecoration(t),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Print dialog (no printer chosen)'),
                ),
                for (final p in usable)
                  DropdownMenuItem<String?>(
                    value: p.id,
                    child: Text('${p.name} (${connectionLabel(p.connection)})'),
                  ),
              ],
              onChanged: _setBillPrinter,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'KOTs go to the printers set under KOT routing, on any device.',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ],
      ),
    );
  }

  Widget _helpCard(AdminTokens t) {
    Widget line(IconData i, String b, String rest) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(i, size: 16, color: t.muted),
          const SizedBox(width: 8),
          Expanded(
            child: Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: '$b — ',
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(text: rest),
                ],
              ),
              style: GoogleFonts.inter(fontSize: 12.5, color: t.muted, height: 1.4),
            ),
          ),
        ],
      ),
    );
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Connections', style: adminHeadingStyle(t)),
          const SizedBox(height: 10),
          line(Icons.wifi_rounded, 'LAN / Wi-Fi', 'the printer has an IP address; any phone or PC can use it. Best for kitchen and counter.'),
          line(Icons.usb_rounded, 'USB (installed)', 'a printer installed on this Windows / Mac / Linux computer.'),
          line(Icons.bluetooth_rounded, 'Bluetooth', 'a printer paired with this phone or tablet.'),
          line(Icons.print_rounded, 'System dialog', 'normal printers, A4 / A5.'),
          line(Icons.update_rounded, 'If a printer is off', 'the slip is kept and retried automatically, with a banner — never lost.'),
        ],
      ),
    );
  }
}

/// Edit form for one printer.
class PrinterEditor extends StatefulWidget {
  const PrinterEditor({
    super.key,
    required this.printer,
    required this.isNew,
    this.deleting = false,
    required this.onSave,
    required this.onDelete,
    required this.onTest,
    required this.onCancel,
  });

  final PrinterConfig printer;
  final bool isNew;
  final bool deleting;
  final Future<bool> Function(PrinterConfig) onSave;
  final VoidCallback onDelete;
  final Future<void> Function(PrinterConfig) onTest;
  final VoidCallback onCancel;

  @override
  State<PrinterEditor> createState() => _PrinterEditorState();
}

class _PrinterEditorState extends State<PrinterEditor> {
  late final _name = TextEditingController(text: widget.printer.name);
  late final _address = TextEditingController(text: widget.printer.address);
  late final _port = TextEditingController(text: '${widget.printer.port}');
  late PrinterConnection _connection = widget.printer.connection;
  late String _paper = widget.printer.paper;
  late bool _cut = widget.printer.cutPaper;
  late bool _drawer = widget.printer.openDrawer;
  late bool _beep = widget.printer.beep;
  late bool _localLang = widget.printer.printLocalLanguage;
  late bool _active = widget.printer.isActive;
  List<(String, String)> _found = const [];
  bool _searching = false;
  bool _busy = false;
  bool _busyTest = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _address.dispose();
    _port.dispose();
    super.dispose();
  }

  PrinterConfig get _current => widget.printer.copyWith(
    name: _name.text.trim(),
    connection: _connection,
    address: _address.text.trim(),
    port: int.tryParse(_port.text.trim()) ?? 9100,
    paper: _paper,
    cutPaper: _cut,
    openDrawer: _drawer,
    beep: _beep,
    isActive: _active,
    printLocalLanguage: _localLang,
  );

  String? _validate() {
    if (_name.text.trim().isEmpty) return 'Enter a name for the printer';
    switch (_connection) {
      case PrinterConnection.lan:
        if (_address.text.trim().isEmpty) return 'Enter the printer’s IP address';
        final port = int.tryParse(_port.text.trim());
        if (port == null || port < 1 || port > 65535) {
          return 'Port must be a number between 1 and 65535';
        }
      case PrinterConnection.bluetooth:
        if (_address.text.trim().isEmpty) return 'Choose a Bluetooth printer';
      case PrinterConnection.usb:
        if (_address.text.trim().isEmpty) return 'Choose the installed printer';
      case PrinterConnection.system:
        break;
    }
    return null;
  }

  void _setConnection(PrinterConnection c) {
    setState(() {
      _connection = c;
      _found = const [];
      _error = null;
      if (c == PrinterConnection.system && (_paper == '80' || _paper == '58')) {
        _paper = 'A4';
      } else if (c != PrinterConnection.system &&
          (_paper == 'A4' || _paper == 'A5')) {
        _paper = '80';
      }
    });
  }

  Future<void> _find() async {
    if (_searching) return;
    setState(() => _searching = true);
    try {
      final found = _connection == PrinterConnection.bluetooth
          ? await listPairedBluetoothPrinters().timeout(const Duration(seconds: 15))
          : [
              for (final n
                  in await listInstalledPrinters().timeout(const Duration(seconds: 15)))
                (n, n),
            ];
      if (!mounted) return;
      setState(() => _found = found);
      if (found.isEmpty) {
        AppFeedback.warn(
          context,
          _connection == PrinterConnection.bluetooth
              ? 'No paired Bluetooth printers found. Pair it in the phone’s '
                    'Bluetooth settings first.'
              : 'No installed printers found. This works on Windows, Mac or '
                    'Linux computers.',
        );
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _searching = false);
    }
  }

  Future<void> _submit({bool test = false}) async {
    if (_busy || widget.deleting) return;
    final error = _validate();
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    setState(() {
      _error = null;
      _busy = true;
      _busyTest = test;
    });
    try {
      final p = _current;
      final ok = await widget.onSave(p);
      if (ok && test) await widget.onTest(p).timeout(const Duration(seconds: 20));
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyTest = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final roll = _connection != PrinterConnection.system;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.isNew ? 'New printer' : 'Edit “${widget.printer.name}”',
          style: adminHeadingStyle(t),
        ),
        const SizedBox(height: 14),
        AdminTextField(
          label: 'Printer name',
          controller: _name,
          hint: 'e.g. Kitchen, Counter, Juice bar',
          onChanged: (_) => setState(() => _error = null),
        ),
        const SizedBox(height: 12),
        Text('CONNECTION', style: adminLabelStyle(t)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in PrinterConnection.values)
              ChoiceChip(
                avatar: Icon(connectionIcon(c), size: 16),
                label: Text(connectionLabel(c)),
                selected: _connection == c,
                onSelected: (_) => _setConnection(c),
              ),
          ],
        ),
        const SizedBox(height: 14),
        ..._addressFields(t),
        const SizedBox(height: 12),
        Text('PAPER', style: adminLabelStyle(t)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final p in roll ? const ['80', '58'] : const ['A4', 'A5'])
              ChoiceChip(
                label: Text(roll ? '$p mm' : p),
                selected: _paper == p,
                onSelected: (_) => setState(() => _paper = p),
              ),
          ],
        ),
        if (roll) ...[
          const SizedBox(height: 10),
          if (_connection.isRaw) ...[
            AdminSwitchTile(
              title: 'Cut paper after printing',
              value: _cut,
              onChanged: (v) => setState(() => _cut = v),
            ),
            const SizedBox(height: 6),
            AdminSwitchTile(
              title: 'Open cash drawer',
              subtitle: 'Cash bills only',
              value: _drawer,
              onChanged: (v) => setState(() => _drawer = v),
            ),
            const SizedBox(height: 6),
            AdminSwitchTile(
              title: 'Beep when printing',
              subtitle: 'Useful in a noisy kitchen',
              value: _beep,
              onChanged: (v) => setState(() => _beep = v),
            ),
          ] else
            Text(
              'Installed printers print through their driver, so cut, drawer '
              'and beep follow the driver settings.',
              style: GoogleFonts.inter(fontSize: 12, color: t.muted),
            ),
          const SizedBox(height: 6),
          AdminSwitchTile(
            title: 'Print Tamil / local-language names',
            subtitle: _connection.isRaw
                ? 'Printed as an image — slightly slower, works on all thermal printers'
                : 'Uses the system font on installed printers',
            value: _localLang,
            onChanged: (v) => setState(() => _localLang = v),
          ),
        ],
        const SizedBox(height: 6),
        AdminSwitchTile(
          title: 'In use',
          subtitle: 'Switch off to stop using this printer without deleting it',
          value: _active,
          onChanged: (v) => setState(() => _active = v),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Text(
              _error!,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AdminTokens.danger,
              ),
            ),
          ),
        const SizedBox(height: 16),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (!widget.isNew)
              AdminButton(
                label: 'Remove',
                foreground: AdminTokens.danger,
                loading: widget.deleting,
                onPressed: (_busy || widget.deleting) ? null : widget.onDelete,
              ),
            AdminButton(
              label: 'Close',
              onPressed: (_busy || widget.deleting) ? null : widget.onCancel,
            ),
            AdminButton(
              label: 'Save & test print',
              icon: Icons.science_rounded,
              loading: _busy && _busyTest,
              onPressed: (_busy || widget.deleting) ? null : () => _submit(test: true),
            ),
            AdminButton(
              label: 'Save',
              primary: true,
              loading: _busy && !_busyTest,
              onPressed: (_busy || widget.deleting) ? null : _submit,
            ),
          ],
        ),
      ],
    );
  }

  List<Widget> _addressFields(AdminTokens t) {
    switch (_connection) {
      case PrinterConnection.lan:
        return [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: AdminTextField(
                  label: 'Printer IP address',
                  controller: _address,
                  hint: '192.168.1.50',
                  capitalizeFirst: false,
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AdminTextField(
                  label: 'Port',
                  controller: _port,
                  hint: '9100',
                  keyboardType: TextInputType.number,
                  onChanged: (_) => setState(() => _error = null),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'Tip: give the printer a fixed IP in the Wi-Fi router so it never '
            'changes.',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ];
      case PrinterConnection.bluetooth:
      case PrinterConnection.usb:
        final bt = _connection == PrinterConnection.bluetooth;
        return [
          AdminTextField(
            label: bt ? 'Bluetooth address' : 'Installed printer name',
            controller: _address,
            hint: bt ? '66:02:BD:06:18:7B' : 'EPSON TM-T82',
            capitalizeFirst: !bt,
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: AdminButton(
              label: bt ? 'Find paired printers' : 'Find installed printers',
              icon: Icons.search_rounded,
              loading: _searching,
              onPressed: _searching ? null : _find,
            ),
          ),
          if (_found.isNotEmpty) ...[
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (name, addr) in _found)
                  ActionChip(
                    avatar: Icon(connectionIcon(_connection), size: 16),
                    label: Text(bt ? '$name · $addr' : name),
                    onPressed: () => setState(() {
                      _address.text = addr;
                      if (_name.text.trim().isEmpty ||
                          _name.text == 'New printer') {
                        _name.text = name;
                      }
                      _error = null;
                    }),
                  ),
              ],
            ),
          ],
        ];
      case PrinterConnection.system:
        return [
          Text(
            'Uses the normal print dialog. Good for A4 / A5 pages and reports.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
        ];
    }
  }
}
