import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/local/local_setup.dart';
import '../../../../core/services/device_settings_service.dart';
import '../../../../models/company_settings.dart';
import 'admin_ui.dart';
import 'settings_widgets.dart';

final _gstinRegex = RegExp(
  r'^[0-9]{2}[A-Z]{5}[0-9]{4}[A-Z]{1}[1-9A-Z]{1}Z[0-9A-Z]{1}$',
);

/// Tab ⑤ of Settings: Tax & charges, Ordering & billing, Payments,
/// Kitchen (per-device chime + late time), Business day & region, Security.
class SettingsOtherTab extends StatelessWidget {
  const SettingsOtherTab({
    super.key,
    required this.settings,
    required this.deviceSettings,
    required this.gstinController,
    required this.fssaiController,
    required this.serviceChargeController,
    required this.packingChargeController,
    required this.maxDiscountController,
    required this.paidTableMinutesController,
    required this.upiIdController,
    required this.kotLateMinutesController,
    required this.offlineLoginDaysController,
    required this.onSettingsChanged,
    required this.onDeviceSettingsChanged,
    required this.onGstinChanged,
    required this.isWide,
    this.serverSummary,
    this.onChangeServer,
    this.localSchemaStatus,
    this.checkingLocalSchema = false,
    this.onCheckLocalSchema,
    this.onUpdateLocalSchema,
  });

  final CompanySettings settings;
  final DeviceSettings deviceSettings;
  final TextEditingController gstinController;
  final TextEditingController fssaiController;
  final TextEditingController serviceChargeController;
  final TextEditingController packingChargeController;
  final TextEditingController maxDiscountController;
  final TextEditingController paidTableMinutesController;
  final TextEditingController upiIdController;
  final TextEditingController kotLateMinutesController;
  final TextEditingController offlineLoginDaysController;
  final ValueChanged<CompanySettings> onSettingsChanged;
  final ValueChanged<DeviceSettings> onDeviceSettingsChanged;
  final VoidCallback onGstinChanged;
  final bool isWide;
  final String? serverSummary;
  final VoidCallback? onChangeServer;
  final LocalSchemaStatus? localSchemaStatus;
  final bool checkingLocalSchema;
  final VoidCallback? onCheckLocalSchema;
  final VoidCallback? onUpdateLocalSchema;

  @override
  Widget build(BuildContext context) {
    final leftStack = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _taxCard(context),
        const SizedBox(height: 16),
        _orderingCard(context),
        const SizedBox(height: 16),
        _paymentsCard(context),
      ],
    );
    final rightStack = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _kitchenCard(context),
        const SizedBox(height: 16),
        _businessDayCard(context),
        const SizedBox(height: 16),
        _securityCard(context),
        const SizedBox(height: 16),
        _serverCard(context),
      ],
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: leftStack),
          const SizedBox(width: 20),
          Expanded(child: rightStack),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [leftStack, const SizedBox(height: 16), rightStack],
    );
  }

  Widget _taxCard(BuildContext context) {
    final t = AdminTokens.of(context);
    final gstNote = switch (settings.gstType) {
      GstType.regular => 'Bills add CGST + SGST. Heading “Tax Invoice”.',
      GstType.composition =>
        'Small restaurants under the composition scheme. Bills add no GST; '
            'heading “Bill of Supply” with the required line.',
      GstType.none => 'Not GST registered. Plain bill.',
    };

    return SettingsCard(
      title: 'Tax & charges',
      children: [
        SettingsRow(
          title: 'GST type',
          showDivider: false,
          control: SettingsSegmented<GstType>(
            value: settings.gstType,
            options: const [
              (value: GstType.regular, label: 'Regular'),
              (value: GstType.composition, label: 'Composition'),
              (value: GstType.none, label: 'No GST'),
            ],
            onChanged: (v) => onSettingsChanged(settings.copyWith(gstType: v)),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            gstNote,
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ),
        Divider(height: 1, color: t.border),
        SettingsRow(
          title: 'GSTIN',
          control: SettingsInlineInput(
            controller: gstinController,
            width: 190,
            maxLength: 15,
            hint: 'e.g. 33ABCDE1234F1Z5',
            formatters: [PrefixTextFormatter()],
            onChanged: (_) => onGstinChanged(),
            validator: (v) {
              final clean = (v ?? '').trim();
              if (clean.isEmpty) return null;
              if (!_gstinRegex.hasMatch(clean)) return 'Invalid GSTIN';
              return null;
            },
          ),
        ),
        SettingsRow(
          title: 'FSSAI licence no.',
          subtitle: 'Required on food bills in India (14 digits)',
          control: SettingsInlineInput(
            controller: fssaiController,
            width: 170,
            maxLength: 14,
            hint: 'e.g. 12422999000123',
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) => onSettingsChanged(
              settings.copyWith(
                fssaiNo: v.trim().isEmpty ? null : v.trim(),
                clearFssaiNo: v.trim().isEmpty,
              ),
            ),
          ),
        ),
        SettingsRow(
          title: 'Prices include GST',
          subtitle: 'Default for new items; each item can override',
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(
            settings.copyWith(pricesIncludeGst: !settings.pricesIncludeGst),
          ),
          control: Switch(
            value: settings.pricesIncludeGst,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(pricesIncludeGst: v)),
          ),
        ),
        SettingsRow(
          title: 'Round off total',
          control: SettingsInlineDropdown<RoundOffMode>(
            value: settings.roundOff,
            width: 150,
            items: const [
              (value: RoundOffMode.nearest1, label: 'Nearest ₹1'),
              (value: RoundOffMode.none, label: 'No rounding'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(roundOff: v)),
          ),
        ),
        SettingsRow(
          title: 'Service charge',
          subtitle: 'Optional only — off by default',
          control: SettingsInlineInput(
            controller: serviceChargeController,
            width: 78,
            suffixText: '%',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) {
              final parsed = double.tryParse(v) ?? 0;
              onSettingsChanged(
                settings.copyWith(serviceChargePercent: parsed.clamp(0, 100)),
              );
            },
          ),
        ),
        SettingsRow(
          title: 'Packing charge',
          subtitle: 'Takeaway / delivery only',
          showDivider: false,
          control: SettingsInlineInput(
            controller: packingChargeController,
            width: 82,
            prefixText: '₹',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) {
              final parsed = double.tryParse(v) ?? 0;
              onSettingsChanged(
                settings.copyWith(packingCharge: parsed < 0 ? 0 : parsed),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _orderingCard(BuildContext context) {
    final t = AdminTokens.of(context);
    return SettingsCard(
      title: 'Ordering & billing',
      children: [
        SettingsRow(
          title: 'Waiter mode',
          subtitle: 'Each device or one main counter PC',
          control: SettingsInlineDropdown<WaiterMode>(
            value: settings.waiterMode,
            width: 220,
            items: const [
              (
                value: WaiterMode.ownDevice,
                label: 'Each waiter on own device',
              ),
              (
                value: WaiterMode.mainSystem,
                label: 'One main system (counter)',
              ),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(waiterMode: v)),
          ),
        ),
        SettingsRow(
          title: 'Ask guests (pax) when opening a table',
          subtitle: 'Default 1',
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(settings.copyWith(askPax: !settings.askPax)),
          control: Switch(
            value: settings.askPax,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) => onSettingsChanged(settings.copyWith(askPax: v)),
          ),
        ),
        SettingsRow(
          title: 'Discount presets',
          subtitle: 'Tap a preset to remove, or ＋ to add',
          control: Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: [
              for (final pct in settings.discountPresets)
                SettingsToggleChip(
                  label: '$pct%',
                  selected: true,
                  onTap: () {
                    if (settings.discountPresets.length <= 1) return;
                    final next = [...settings.discountPresets]..remove(pct);
                    onSettingsChanged(settings.copyWith(discountPresets: next));
                  },
                ),
              SettingsToggleChip(
                label: '＋',
                selected: false,
                onTap: () => _addDiscountPreset(context),
              ),
            ],
          ),
        ),
        SettingsRow(
          title: 'Custom discount (% or ₹)',
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(
            settings.copyWith(
              allowCustomDiscount: !settings.allowCustomDiscount,
            ),
          ),
          control: Switch(
            value: settings.allowCustomDiscount,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(allowCustomDiscount: v)),
          ),
        ),
        SettingsRow(
          title: 'Max discount without manager',
          control: SettingsInlineInput(
            controller: maxDiscountController,
            width: 78,
            suffixText: '%',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (v) {
              final parsed = double.tryParse(v) ?? 0;
              onSettingsChanged(
                settings.copyWith(maxDiscountPercent: parsed.clamp(0, 100)),
              );
            },
          ),
        ),
        SettingsRow(
          title: 'Cancel reasons',
          subtitle: settings.cancelReasons.join(' · '),
          control: OutlinedButton(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 36),
              side: BorderSide(color: t.inputBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => _editCancelReasons(context),
            child: Text(
              'Edit list',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: t.text,
              ),
            ),
          ),
        ),
        SettingsRow(
          title: 'Paid tables stay visible for',
          control: SettingsInlineInput(
            controller: paidTableMinutesController,
            width: 72,
            suffixText: 'min',
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) {
              final parsed = int.tryParse(v) ?? 3;
              onSettingsChanged(
                settings.copyWith(
                  paidTableVisibleMinutes: parsed.clamp(0, 60),
                ),
              );
            },
          ),
        ),
        SettingsRow(
          title: 'Item timings (Morning / Afternoon / Night)',
          subtitle: 'Uses Menu Timings',
          showDivider: false,
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(
            settings.copyWith(itemTimingsEnabled: !settings.itemTimingsEnabled),
          ),
          control: Switch(
            value: settings.itemTimingsEnabled,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(itemTimingsEnabled: v)),
          ),
        ),
      ],
    );
  }

  Widget _paymentsCard(BuildContext context) {
    const modeLabels = {'cash': 'Cash', 'upi': 'UPI', 'card': 'Card'};
    return SettingsCard(
      title: 'Payments',
      children: [
        SettingsRow(
          title: 'Payment modes',
          control: Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: [
              for (final mode in kAllPaymentModes)
                SettingsToggleChip(
                  label: modeLabels[mode]!,
                  selected: settings.paymentModes.contains(mode),
                  onTap: () {
                    final next = [...settings.paymentModes];
                    if (next.contains(mode)) {
                      if (next.length <= 1) return;
                      next.remove(mode);
                    } else {
                      next.add(mode);
                    }
                    final nextDefault = next.contains(settings.defaultPaymentMode)
                        ? settings.defaultPaymentMode
                        : next.first;
                    onSettingsChanged(
                      settings.copyWith(
                        paymentModes: next,
                        defaultPaymentMode: nextDefault,
                      ),
                    );
                  },
                ),
            ],
          ),
        ),
        SettingsRow(
          title: 'Default mode',
          control: SettingsInlineDropdown<String>(
            value: settings.defaultPaymentMode,
            width: 130,
            items: [
              for (final m in settings.paymentModes)
                (value: m, label: modeLabels[m] ?? m),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(defaultPaymentMode: v)),
          ),
        ),
        SettingsRow(
          title: 'UPI ID',
          subtitle: 'Used for the QR on bills',
          showDivider: false,
          control: SettingsInlineInput(
            controller: upiIdController,
            width: 210,
            hint: 'cafe@okicici',
            onChanged: (v) => onSettingsChanged(
              settings.copyWith(
                upiId: v.trim().isEmpty ? null : v.trim(),
                clearUpiId: v.trim().isEmpty,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kitchenCard(BuildContext context) {
    return SettingsCard(
      title: 'Kitchen',
      subtitle:
          'Chime settings are saved per device (each kitchen screen remembers '
          'its own).',
      children: [
        SettingsRow(
          title: 'New KOT chime',
          subtitle: 'This device',
          stackOnNarrow: false,
          onTap: () => onDeviceSettingsChanged(
            deviceSettings.copyWith(
              kitchenChimeEnabled: !deviceSettings.kitchenChimeEnabled,
            ),
          ),
          control: Switch(
            value: deviceSettings.kitchenChimeEnabled,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) => onDeviceSettingsChanged(
              deviceSettings.copyWith(kitchenChimeEnabled: v),
            ),
          ),
        ),
        SettingsRow(
          title: 'Chime sound',
          control: SettingsInlineDropdown<String>(
            value: deviceSettings.kitchenChimeSound,
            width: 150,
            items: [
              for (final s in kKitchenChimeSounds) (value: s, label: s),
            ],
            onChanged: (v) => onDeviceSettingsChanged(
              deviceSettings.copyWith(kitchenChimeSound: v),
            ),
          ),
        ),
        SettingsRow(
          title: 'CANCEL alert sound',
          subtitle: 'Different sound so the kitchen notices',
          control: SettingsInlineDropdown<String>(
            value: deviceSettings.kitchenCancelSound,
            width: 165,
            items: [
              for (final s in kKitchenCancelSounds) (value: s, label: s),
            ],
            onChanged: (v) => onDeviceSettingsChanged(
              deviceSettings.copyWith(kitchenCancelSound: v),
            ),
          ),
        ),
        SettingsRow(
          title: 'Repeat chime until the KOT is opened',
          stackOnNarrow: false,
          onTap: () => onDeviceSettingsChanged(
            deviceSettings.copyWith(
              repeatChimeUntilSeen: !deviceSettings.repeatChimeUntilSeen,
            ),
          ),
          control: Switch(
            value: deviceSettings.repeatChimeUntilSeen,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) => onDeviceSettingsChanged(
              deviceSettings.copyWith(repeatChimeUntilSeen: v),
            ),
          ),
        ),
        SettingsRow(
          title: 'Mark KOT late after',
          subtitle: 'Turns red on the kitchen screen',
          showDivider: false,
          control: SettingsInlineInput(
            controller: kotLateMinutesController,
            width: 72,
            suffixText: 'min',
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) {
              final parsed = int.tryParse(v) ?? 15;
              onSettingsChanged(
                settings.copyWith(kotLateMinutes: parsed.clamp(1, 120)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _businessDayCard(BuildContext context) {
    final t = AdminTokens.of(context);
    return SettingsCard(
      title: 'Business day & region',
      children: [
        SettingsRow(
          title: 'Day ends at',
          subtitle:
              'Bills after midnight count for the previous day until this time',
          control: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              minimumSize: const Size(0, 38),
              side: BorderSide(color: t.inputBorder),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
            onPressed: () => _pickCutoffTime(context),
            icon: Icon(Icons.schedule_rounded, size: 16, color: t.muted),
            label: Text(
              settings.businessDayCutoff,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: t.text,
              ),
            ),
          ),
        ),
        SettingsRow(
          title: 'Financial year starts',
          control: SettingsInlineDropdown<String>(
            value: '1 April',
            width: 130,
            items: const [(value: '1 April', label: '1 April')],
            onChanged: (_) {},
          ),
        ),
        SettingsRow(
          title: 'Timezone',
          control: SettingsInlineDropdown<String>(
            value: settings.timezone,
            width: 190,
            items: const [
              (value: 'Asia/Kolkata', label: 'Asia/Kolkata (IST)'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(timezone: v)),
          ),
        ),
        SettingsRow(
          title: 'Report paper',
          showDivider: false,
          control: SettingsInlineDropdown<String>(
            value: settings.reportPaper,
            width: 100,
            items: const [
              (value: 'A4', label: 'A4'),
              (value: 'A5', label: 'A5'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(reportPaper: v)),
          ),
        ),
      ],
    );
  }

  Widget _securityCard(BuildContext context) {
    final rules = settings.managerApproval;
    return SettingsCard(
      title: 'Security',
      children: [
        SettingsRow(
          title: 'Lock screen when idle',
          subtitle: 'Counter devices',
          control: SettingsInlineDropdown<int>(
            value: settings.autoLockMinutes,
            width: 120,
            items: const [
              (value: 5, label: '5 min'),
              (value: 10, label: '10 min'),
              (value: 30, label: '30 min'),
              (value: 0, label: 'Never'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(autoLockMinutes: v)),
          ),
        ),
        SettingsRow(
          title: 'Manager approval for',
          control: Wrap(
            spacing: 6,
            runSpacing: 6,
            alignment: WrapAlignment.end,
            children: [
              SettingsToggleChip(
                label: 'Big discount',
                selected: rules.discountOverMax,
                onTap: () => onSettingsChanged(
                  settings.copyWith(
                    managerApproval: rules.copyWith(
                      discountOverMax: !rules.discountOverMax,
                    ),
                  ),
                ),
              ),
              SettingsToggleChip(
                label: 'Cancel after print',
                selected: rules.cancelAfterPrint,
                onTap: () => onSettingsChanged(
                  settings.copyWith(
                    managerApproval: rules.copyWith(
                      cancelAfterPrint: !rules.cancelAfterPrint,
                    ),
                  ),
                ),
              ),
              SettingsToggleChip(
                label: 'Reprint',
                selected: rules.reprint,
                onTap: () => onSettingsChanged(
                  settings.copyWith(
                    managerApproval: rules.copyWith(reprint: !rules.reprint),
                  ),
                ),
              ),
            ],
          ),
        ),
        SettingsRow(
          title: 'Offline login valid for',
          showDivider: false,
          control: SettingsInlineInput(
            controller: offlineLoginDaysController,
            width: 72,
            suffixText: 'days',
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            onChanged: (v) {
              final parsed = int.tryParse(v) ?? 7;
              onSettingsChanged(
                settings.copyWith(offlineLoginDays: parsed.clamp(1, 30)),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _serverCard(BuildContext context) {
    final t = AdminTokens.of(context);
    final schema = localSchemaStatus;
    final hasChangeServer = !kIsWeb && onChangeServer != null;
    return SettingsCard(
      title: 'Server',
      subtitle: 'Where this device stores and reads restaurant data.',
      children: [
        SettingsRow(
          title: 'Active server',
          subtitle: serverSummary ?? 'Cloud (Supabase)',
          showDivider: schema != null || hasChangeServer,
          control: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            decoration: BoxDecoration(
              color: t.accentTint,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              deviceSettings.deviceCode,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: t.accentText,
              ),
            ),
          ),
        ),
        if (schema != null) ...[
          if (schema.needsUpdate)
            _schemaWarningBox(t, schema),
          SettingsRow(
            title: 'Database schema',
            subtitle: _schemaSubtitle(schema),
            showDivider: hasChangeServer,
            control: schema.needsUpdate
                ? AdminButton(
                    label: 'Update database',
                    icon: Icons.system_update_alt_rounded,
                    primary: true,
                    onPressed: onUpdateLocalSchema,
                  )
                : AdminButton(
                    label: 'Check status',
                    icon: Icons.refresh_rounded,
                    loading: checkingLocalSchema,
                    onPressed: onCheckLocalSchema,
                  ),
          ),
        ],
        if (hasChangeServer)
          SettingsRow(
            title: 'Cloud / Local server',
            subtitle:
                'Only needed when switching to another MySQL server or Cloud.',
            showDivider: false,
            control: AdminButton(
              label: 'Change server',
              icon: Icons.swap_horiz_rounded,
              onPressed: onChangeServer,
            ),
          ),
      ],
    );
  }

  String _schemaSubtitle(LocalSchemaStatus schema) {
    if (schema.error != null) {
      return 'Could not inspect schema (${schema.error}).';
    }
    if (schema.needsUpdate &&
        schema.installedVersion >= schema.requiredVersion) {
      return 'Some tables or fields this app needs are missing. Update tables '
          'in place without signing out.';
    }
    if (schema.needsUpdate) {
      return 'Installed v${schema.installedVersion} · App needs '
          'v${schema.requiredVersion}. Update tables in place without signing out.';
    }
    return 'Up to date (v${schema.installedVersion}). All tables and columns '
        'match this app.';
  }

  Widget _schemaWarningBox(AdminTokens t, LocalSchemaStatus schema) {
    final missing = (schema.unknownColumns.toList()..sort());
    final detail = missing.isNotEmpty
        ? 'Missing fields: ${missing.join(', ')}'
        : 'Tables are on v${schema.installedVersion}; update to v${schema.requiredVersion} in place.';
    return Container(
      margin: const EdgeInsets.only(top: 10, bottom: 2),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: t.accentTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.accentText.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.storage_rounded, size: 20, color: t.accentText),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              detail,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: t.accentText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _pickCutoffTime(BuildContext context) async {
    final parts = settings.businessDayCutoff.split(':');
    final initial = TimeOfDay(
      hour: int.tryParse(parts[0]) ?? 4,
      minute: int.tryParse(parts[1]) ?? 0,
    );
    final picked = await showTimePicker(
      context: context,
      initialTime: initial,
    );
    if (picked == null) return;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    onSettingsChanged(settings.copyWith(businessDayCutoff: '$hh:$mm'));
  }

  Future<void> _addDiscountPreset(BuildContext context) async {
    final controller = TextEditingController();
    final t = AdminTokens.of(context);
    final added = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: t.surface,
        title: Text('Add discount preset', style: adminHeadingStyle(t)),
        content: SizedBox(
          width: 280,
          child: AdminTextField(
            label: 'Percentage (%)',
            controller: controller,
            hint: '20',
            maxLength: 3,
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
          ),
        ),
        actions: [
          AdminButton(
            label: 'Cancel',
            onPressed: () => Navigator.of(ctx).pop(),
          ),
          AdminButton(
            label: 'Add',
            primary: true,
            onPressed: () {
              final val = int.tryParse(controller.text.trim());
              if (val != null && val > 0 && val <= 100) {
                Navigator.of(ctx).pop(val);
              }
            },
          ),
        ],
      ),
    );
    controller.dispose();
    if (added == null) return;
    final next = {...settings.discountPresets, added}.toList()..sort();
    onSettingsChanged(settings.copyWith(discountPresets: next));
  }

  Future<void> _editCancelReasons(BuildContext context) async {
    final t = AdminTokens.of(context);
    final reasons = [...settings.cancelReasons];
    final controller = TextEditingController();

    final updated = await showDialog<List<String>>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setModalState) => AlertDialog(
          backgroundColor: t.surface,
          title: Text('Cancel reasons', style: adminHeadingStyle(t)),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < reasons.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            reasons[i],
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w500,
                              color: t.text,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Remove',
                          icon: Icon(
                            Icons.close_rounded,
                            size: 18,
                            color: reasons.length > 1 ? t.muted : t.border,
                          ),
                          onPressed: reasons.length <= 1
                              ? null
                              : () => setModalState(() => reasons.removeAt(i)),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: AdminTextField(
                        label: 'Add reason',
                        controller: controller,
                        compact: true,
                        maxLength: 40,
                        hint: 'e.g. Guest changed mind',
                      ),
                    ),
                    const SizedBox(width: 8),
                    Padding(
                      padding: const EdgeInsets.only(top: 18),
                      child: AdminButton(
                        label: 'Add',
                        onPressed: () {
                          final clean = controller.text.trim();
                          if (clean.isEmpty) return;
                          if (reasons.any(
                            (r) => r.toLowerCase() == clean.toLowerCase(),
                          )) {
                            return;
                          }
                          setModalState(() {
                            reasons.add(clean);
                            controller.clear();
                          });
                        },
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            AdminButton(
              label: 'Cancel',
              onPressed: () => Navigator.of(ctx).pop(),
            ),
            AdminButton(
              label: 'Apply',
              primary: true,
              onPressed: () => Navigator.of(ctx).pop(reasons),
            ),
          ],
        ),
      ),
    );
    controller.dispose();
    if (updated != null && updated.isNotEmpty) {
      onSettingsChanged(settings.copyWith(cancelReasons: updated));
    }
  }
}
