import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../models/company_settings.dart';
import 'admin_ui.dart';
import 'settings_widgets.dart';

/// Tab ① of Settings: Bill numbering, KOT numbering, device code, and live print preview.
class SettingsNumberingTab extends StatelessWidget {
  const SettingsNumberingTab({
    super.key,
    required this.settings,
    required this.deviceCode,
    required this.numberSeries,
    required this.billPrefixController,
    required this.takeawayPrefixController,
    required this.kotPrefixController,
    required this.deviceCodeController,
    required this.onSettingsChanged,
    required this.onDeviceCodeChanged,
    required this.isWide,
  });

  final CompanySettings settings;
  final String deviceCode;
  final List<Map<String, dynamic>> numberSeries;
  final TextEditingController billPrefixController;
  final TextEditingController takeawayPrefixController;
  final TextEditingController kotPrefixController;
  final TextEditingController deviceCodeController;
  final ValueChanged<CompanySettings> onSettingsChanged;
  final ValueChanged<String> onDeviceCodeChanged;
  final bool isWide;

  String get _effectiveDevice {
    final clean = sanitizePrefix(deviceCode, maxLength: 6);
    return clean.isEmpty ? 'D1' : clean;
  }

  CompanySettings get _effectiveSettings => settings.copyWith(
    billPrefix: billPrefixController.text.trim().isEmpty
        ? 'CAFE'
        : billPrefixController.text.trim(),
    takeawayPrefix: takeawayPrefixController.text.trim().isEmpty
        ? 'TA'
        : takeawayPrefixController.text.trim(),
    kotPrefix: kotPrefixController.text.trim(),
  );

  @override
  Widget build(BuildContext context) {
    final nowDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final dev = _effectiveDevice;
    final eff = _effectiveSettings;
    final sampleBill = formatBillNumber(
      eff,
      sequence: 1,
      businessDate: nowDate,
      deviceCode: dev,
    );
    final sampleTakeaway = formatBillNumber(
      eff,
      sequence: 1,
      businessDate: nowDate,
      deviceCode: dev,
      billType: 'takeaway',
    );
    final offlineExample = formatBillNumber(
      eff,
      sequence: 1,
      businessDate: nowDate,
      deviceCode: dev,
      forceDeviceCode: true,
    );
    final sampleKotNext = formatKotNumber(eff, sequence: 1, deviceCode: dev);
    final sampleKot42 = formatKotNumber(eff, sequence: 42, deviceCode: dev);

    final mainColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _billPanel(
          context,
          nowDate: nowDate,
          dev: dev,
          sampleBill: sampleBill,
          sampleTakeaway: sampleTakeaway,
          offlineExample: offlineExample,
        ),
        const SizedBox(height: 16),
        _kotPanel(context, dev: dev, sampleKotNext: sampleKotNext),
        const SizedBox(height: 16),
        _terminalPanel(context, nowDate: nowDate, dev: dev, eff: eff),
      ],
    );

    final sideColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _LivePrintPreviewCard(
          settings: settings,
          deviceCode: dev,
          sampleBill: sampleBill,
          sampleTakeaway: sampleTakeaway,
          sampleKot: sampleKot42,
        ),
        const SizedBox(height: 14),
        const _PolicyCard(),
      ],
    );

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: mainColumn),
          const SizedBox(width: 20),
          SizedBox(width: 340, child: sideColumn),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [mainColumn, const SizedBox(height: 16), sideColumn],
    );
  }

  Widget _billPanel(
    BuildContext context, {
    required DateTime nowDate,
    required String dev,
    required String sampleBill,
    required String sampleTakeaway,
    required String offlineExample,
  }) {
    final t = AdminTokens.of(context);
    final common = settings.billNumberMode == NumberingMode.common;
    final fy = financialYearFor(nowDate);
    final billPrefixText = sanitizePrefix(
      billPrefixController.text.trim().isEmpty
          ? 'CAFE'
          : billPrefixController.text.trim(),
    );

    return _SectionPanel(
      title: 'Bill numbering',
      tag: 'Invoices & receipts',
      trailing: _NextChip(label: 'Next', value: sampleBill),
      children: [
        SettingsRow(
          title: 'Numbering series',
          subtitle: common
              ? 'Single shared sequence across all terminals'
              : 'Separate sequence per terminal (this device: $dev)',
          showDivider: false,
          control: SettingsSegmented<NumberingMode>(
            value: settings.billNumberMode,
            options: const [
              (value: NumberingMode.common, label: 'Common'),
              (value: NumberingMode.device, label: 'Device-wise'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(billNumberMode: v)),
          ),
        ),
        const SizedBox(height: 10),
        _responsiveFields(
          prefixField: AdminTextField(
            label: 'Prefix',
            controller: billPrefixController,
            maxLength: 8,
            compact: true,
            hint: 'CAFE',
            formatters: [PrefixTextFormatter()],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(billPrefix: sanitizePrefix(v))),
          ),
          digitsField: AdminField(
            label: 'Digits',
            compact: true,
            child: DropdownButtonFormField<int>(
              key: ValueKey('bill-digits-${settings.billDigits}'),
              initialValue: settings.billDigits,
              isExpanded: true,
              decoration: adminInputDecoration(t, compact: true),
              items: const [
                DropdownMenuItem(value: 4, child: Text('4 digits')),
                DropdownMenuItem(value: 5, child: Text('5 digits')),
                DropdownMenuItem(value: 6, child: Text('6 digits')),
              ],
              onChanged: (v) {
                if (v != null) {
                  onSettingsChanged(settings.copyWith(billDigits: v));
                }
              },
            ),
          ),
          separatorField: AdminField(
            label: 'Separator',
            compact: true,
            child: DropdownButtonFormField<String>(
              key: ValueKey('bill-sep-${settings.billSeparator}'),
              initialValue: settings.billSeparator,
              isExpanded: true,
              decoration: adminInputDecoration(t, compact: true),
              items: const [
                DropdownMenuItem(value: '/', child: Text('/ (slash)')),
                DropdownMenuItem(value: '-', child: Text('- (dash)')),
              ],
              onChanged: (v) {
                if (v != null) {
                  onSettingsChanged(settings.copyWith(billSeparator: v));
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 12),
        _AnatomyStrip(
          separator: settings.billSeparator,
          tokens: [
            (
              value: billPrefixText.isEmpty ? 'CAFE' : billPrefixText,
              label: 'Prefix',
              isDevice: false,
            ),
            if (!common) (value: dev, label: 'Device', isDevice: true),
            if (settings.billIncludeFy) (value: fy, label: 'FY', isDevice: false),
            (
              value: '1'.padLeft(settings.billDigits, '0'),
              label: 'Sequence',
              isDevice: false,
            ),
          ],
        ),
        if (common) ...[
          const SizedBox(height: 10),
          _InlineHint(
            text:
                'Offline fallback in Local mode uses this device’s series '
                '($offlineExample) until reconnected.',
          ),
        ],
        const SizedBox(height: 8),
        SettingsRow(
          title: 'Include financial year',
          subtitle: 'Adds $fy and resets counter every 1 April',
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(
            settings.copyWith(billIncludeFy: !settings.billIncludeFy),
          ),
          control: Switch(
            value: settings.billIncludeFy,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(billIncludeFy: v)),
          ),
        ),
        SettingsRow(
          title: 'Separate series for Takeaway / Delivery',
          subtitle: 'Use an independent running sequence for parcel orders',
          showDivider: false,
          stackOnNarrow: false,
          onTap: () => onSettingsChanged(
            settings.copyWith(
              takeawaySeparateSeries: !settings.takeawaySeparateSeries,
            ),
          ),
          control: Switch(
            value: settings.takeawaySeparateSeries,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
            onChanged: (v) => onSettingsChanged(
              settings.copyWith(takeawaySeparateSeries: v),
            ),
          ),
        ),
        if (settings.takeawaySeparateSeries) ...[
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(
              color: t.subtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.border),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('TAKEAWAY PREFIX', style: adminLabelStyle(t)),
                    const SizedBox(width: 10),
                    SettingsInlineInput(
                      controller: takeawayPrefixController,
                      width: 110,
                      maxLength: 8,
                      hint: 'TA',
                      formatters: [PrefixTextFormatter()],
                      onChanged: (v) => onSettingsChanged(
                        settings.copyWith(takeawayPrefix: sanitizePrefix(v)),
                      ),
                    ),
                  ],
                ),
                _NextChip(label: 'Takeaway next', value: sampleTakeaway),
              ],
            ),
          ),
        ],
      ],
    );
  }

  Widget _kotPanel(
    BuildContext context, {
    required String dev,
    required String sampleKotNext,
  }) {
    final t = AdminTokens.of(context);
    final common = settings.kotNumberMode == NumberingMode.common;

    return _SectionPanel(
      title: 'KOT numbering',
      tag: 'Kitchen tickets',
      trailing: _NextChip(label: 'Next', value: sampleKotNext),
      children: [
        SettingsRow(
          title: 'Numbering series',
          subtitle: common
              ? 'Single shared kitchen ticket sequence'
              : 'Separate KOT sequence per terminal (this device: $dev)',
          showDivider: false,
          control: SettingsSegmented<NumberingMode>(
            value: settings.kotNumberMode,
            options: const [
              (value: NumberingMode.common, label: 'Common'),
              (value: NumberingMode.device, label: 'Device-wise'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(kotNumberMode: v)),
          ),
        ),
        const SizedBox(height: 10),
        _responsiveFields(
          prefixField: AdminTextField(
            label: 'Prefix',
            controller: kotPrefixController,
            maxLength: 6,
            compact: true,
            hint: 'K',
            formatters: [PrefixTextFormatter()],
            onChanged: (v) => onSettingsChanged(
              settings.copyWith(kotPrefix: sanitizePrefix(v, maxLength: 6)),
            ),
          ),
          digitsField: AdminField(
            label: 'Digits',
            compact: true,
            child: DropdownButtonFormField<int>(
              key: ValueKey('kot-digits-${settings.kotDigits}'),
              initialValue: settings.kotDigits,
              isExpanded: true,
              decoration: adminInputDecoration(t, compact: true),
              items: const [
                DropdownMenuItem(value: 3, child: Text('3 digits')),
                DropdownMenuItem(value: 4, child: Text('4 digits')),
                DropdownMenuItem(value: 5, child: Text('5 digits')),
              ],
              onChanged: (v) {
                if (v != null) {
                  onSettingsChanged(settings.copyWith(kotDigits: v));
                }
              },
            ),
          ),
          separatorField: AdminField(
            label: 'Device separator',
            compact: true,
            child: DropdownButtonFormField<String>(
              key: ValueKey('kot-sep-${settings.kotSeparator}'),
              initialValue: settings.kotSeparator,
              isExpanded: true,
              decoration: adminInputDecoration(t, compact: true),
              items: const [
                DropdownMenuItem(value: '-', child: Text('- (dash)')),
                DropdownMenuItem(value: '/', child: Text('/ (slash)')),
                DropdownMenuItem(value: '', child: Text('None')),
              ],
              onChanged: (v) {
                if (v != null) {
                  onSettingsChanged(settings.copyWith(kotSeparator: v));
                }
              },
            ),
          ),
        ),
        const SizedBox(height: 10),
        SettingsRow(
          title: 'Reset KOT sequence',
          subtitle: 'When the kitchen ticket counter restarts at 1',
          showDivider: false,
          control: SettingsSegmented<KotResetMode>(
            value: settings.kotReset,
            options: const [
              (value: KotResetMode.daily, label: 'Every day'),
              (value: KotResetMode.fy, label: 'Every FY'),
              (value: KotResetMode.never, label: 'Never'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(kotReset: v)),
          ),
        ),
      ],
    );
  }

  Widget _terminalPanel(
    BuildContext context, {
    required DateTime nowDate,
    required String dev,
    required CompanySettings eff,
  }) {
    final rows = _buildCounterRows(nowDate: nowDate, dev: dev, eff: eff);

    return _SectionPanel(
      title: 'This terminal & active counters',
      tag: 'Saved on this device',
      children: [
        SettingsRow(
          title: 'Device code',
          subtitle: 'Used in Device-wise mode and offline fallback (e.g. D1, P1)',
          showDivider: false,
          stackOnNarrow: false,
          control: SettingsInlineInput(
            controller: deviceCodeController,
            width: 100,
            maxLength: 6,
            hint: 'D1',
            formatters: [PrefixTextFormatter()],
            onChanged: (v) =>
                onDeviceCodeChanged(sanitizePrefix(v, maxLength: 6)),
          ),
        ),
        const SizedBox(height: 12),
        _CountersTable(rows: rows),
      ],
    );
  }

  List<_CounterRowData> _buildCounterRows({
    required DateTime nowDate,
    required String dev,
    required CompanySettings eff,
  }) {
    if (numberSeries.isNotEmpty) {
      return [
        for (final s in numberSeries) _mapDbSeriesRow(s, nowDate, dev, eff),
      ];
    }

    final fy = financialYearFor(nowDate);
    final billPeriod = settings.billIncludeFy ? fy : 'All-time';
    final kotPeriod = switch (settings.kotReset) {
      KotResetMode.daily => formatBusinessDate(nowDate),
      KotResetMode.fy => fy,
      KotResetMode.never => 'All-time',
    };

    return [
      _CounterRowData(
        label: 'Dine-in Bill',
        scopeLabel: settings.billNumberMode == NumberingMode.device
            ? 'Device $dev'
            : 'Common',
        isDeviceScope: settings.billNumberMode == NumberingMode.device,
        period: billPeriod,
        nextValue: 1,
        preview: formatBillNumber(
          eff,
          sequence: 1,
          businessDate: nowDate,
          deviceCode: dev,
        ),
      ),
      if (settings.takeawaySeparateSeries)
        _CounterRowData(
          label: 'Takeaway Bill',
          scopeLabel: settings.billNumberMode == NumberingMode.device
              ? 'Device $dev'
              : 'Common',
          isDeviceScope: settings.billNumberMode == NumberingMode.device,
          period: billPeriod,
          nextValue: 1,
          preview: formatBillNumber(
            eff,
            sequence: 1,
            businessDate: nowDate,
            deviceCode: dev,
            billType: 'takeaway',
          ),
        ),
      _CounterRowData(
        label: 'Kitchen Ticket (KOT)',
        scopeLabel: settings.kotNumberMode == NumberingMode.device
            ? 'Device $dev'
            : 'Common',
        isDeviceScope: settings.kotNumberMode == NumberingMode.device,
        period: kotPeriod,
        nextValue: 1,
        preview: formatKotNumber(eff, sequence: 1, deviceCode: dev),
      ),
    ];
  }

  _CounterRowData _mapDbSeriesRow(
    Map<String, dynamic> row,
    DateTime nowDate,
    String fallbackDev,
    CompanySettings eff,
  ) {
    final seriesKey = (row['series_key'] as String? ?? 'bill').trim();
    final rawDev = (row['device_code'] as String? ?? '').trim();
    final rawPeriod = (row['period_key'] as String? ?? 'all').trim();
    final nextVal = (row['next_value'] as num?)?.toInt() ?? 1;

    final label = switch (seriesKey) {
      'bill' => 'Dine-in Bill',
      'bill_takeaway' => 'Takeaway Bill',
      'kot' => 'Kitchen Ticket (KOT)',
      _ => seriesKey,
    };

    final isDev = rawDev.isNotEmpty;
    final scopeLabel = isDev ? 'Device $rawDev' : 'Common';
    final period = rawPeriod == 'all' ? 'All-time' : rawPeriod;
    final usedDev = isDev ? rawDev : fallbackDev;

    final preview = seriesKey == 'kot'
        ? formatKotNumber(
            eff,
            sequence: nextVal,
            deviceCode: usedDev,
            forceDeviceCode: isDev,
          )
        : formatBillNumber(
            eff,
            sequence: nextVal,
            businessDate: nowDate,
            deviceCode: usedDev,
            billType: seriesKey == 'bill_takeaway' ? 'takeaway' : 'dine_in',
            forceDeviceCode: isDev,
          );

    return _CounterRowData(
      label: label,
      scopeLabel: scopeLabel,
      isDeviceScope: isDev,
      period: period,
      nextValue: nextVal,
      preview: preview,
    );
  }

  Widget _responsiveFields({
    required Widget prefixField,
    required Widget digitsField,
    required Widget separatorField,
  }) {
    return LayoutBuilder(
      builder: (context, c) {
        if (c.maxWidth >= 460) {
          return Row(
            children: [
              Expanded(flex: 12, child: prefixField),
              const SizedBox(width: 10),
              Expanded(flex: 9, child: digitsField),
              const SizedBox(width: 10),
              Expanded(flex: 11, child: separatorField),
            ],
          );
        }
        return Column(
          children: [
            prefixField,
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(child: digitsField),
                const SizedBox(width: 10),
                Expanded(child: separatorField),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _SectionPanel extends StatelessWidget {
  const _SectionPanel({
    required this.title,
    required this.tag,
    required this.children,
    this.trailing,
  });

  final String title;
  final String tag;
  final Widget? trailing;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: LayoutBuilder(
              builder: (context, c) => Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 2,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        title,
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 15.5,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -0.2,
                          color: t.text,
                        ),
                      ),
                      Text(
                        tag,
                        style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                      ),
                    ],
                  ),
                  if (trailing != null) trailing!,
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class _NextChip extends StatelessWidget {
  const _NextChip({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(7),
        border: Border.all(color: t.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(label, style: GoogleFonts.inter(fontSize: 12, color: t.muted)),
          const SizedBox(width: 7),
          Flexible(
            child: Text(
              value,
              overflow: TextOverflow.ellipsis,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: t.text,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnatomyStrip extends StatelessWidget {
  const _AnatomyStrip({required this.tokens, required this.separator});

  final List<({String value, String label, bool isDevice})> tokens;
  final String separator;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: t.border),
      ),
      child: Wrap(
        spacing: 10,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 5,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              for (var i = 0; i < tokens.length; i++) ...[
                if (i > 0)
                  Text(
                    separator,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: t.muted,
                    ),
                  ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: tokens[i].isDevice ? t.selectedTint : t.surface,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(
                      color: tokens[i].isDevice
                          ? AdminTokens.primary
                          : t.border,
                    ),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        tokens[i].value,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 12.5,
                          fontWeight: FontWeight.w700,
                          color: t.text,
                        ),
                      ),
                      Text(
                        tokens[i].label.toUpperCase(),
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: tokens[i].isDevice
                              ? (t.isDark
                                    ? const Color(0xFFFFB74D)
                                    : AdminTokens.primary)
                              : t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
          Text(
            'Starts at 1 · New bills only',
            style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _InlineHint extends StatelessWidget {
  const _InlineHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: t.inputBorder, width: 2.5)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(Icons.info_outline_rounded, size: 15, color: t.muted),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                fontSize: 12,
                height: 1.4,
                color: t.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CounterRowData {
  const _CounterRowData({
    required this.label,
    required this.scopeLabel,
    required this.isDeviceScope,
    required this.period,
    required this.nextValue,
    required this.preview,
  });

  final String label;
  final String scopeLabel;
  final bool isDeviceScope;
  final String period;
  final int nextValue;
  final String preview;
}

class _CountersTable extends StatelessWidget {
  const _CountersTable({required this.rows});

  final List<_CounterRowData> rows;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: LayoutBuilder(
        builder: (context, c) {
          if (c.maxWidth < 480) {
            return Column(
              children: [
                for (var i = 0; i < rows.length; i++) ...[
                  if (i > 0) Divider(height: 1, color: t.border),
                  Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 10,
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                rows[i].label,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  fontWeight: FontWeight.w600,
                                  color: t.text,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 6,
                                runSpacing: 4,
                                crossAxisAlignment: WrapCrossAlignment.center,
                                children: [
                                  _ScopePill(
                                    label: rows[i].scopeLabel,
                                    isDevice: rows[i].isDeviceScope,
                                  ),
                                  Text(
                                    rows[i].period,
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 11,
                                      color: t.muted,
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 8),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              rows[i].preview,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: t.text,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Next #${rows[i].nextValue}',
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                color: t.muted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            );
          }

          return Column(
            children: [
              Container(
                color: t.subtle,
                padding: const EdgeInsets.symmetric(
                  horizontal: 12,
                  vertical: 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: Text('SERIES', style: _thStyle(t)),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text('SCOPE', style: _thStyle(t)),
                    ),
                    Expanded(
                      flex: 2,
                      child: Text('PERIOD', style: _thStyle(t)),
                    ),
                    SizedBox(
                      width: 60,
                      child: Text(
                        'NEXT #',
                        textAlign: TextAlign.right,
                        style: _thStyle(t),
                      ),
                    ),
                    Expanded(
                      flex: 3,
                      child: Text(
                        'PREVIEW',
                        textAlign: TextAlign.right,
                        style: _thStyle(t),
                      ),
                    ),
                  ],
                ),
              ),
              for (final r in rows) ...[
                Divider(height: 1, color: t.border),
                Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 9,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          r.label,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600,
                            color: t.text,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: _ScopePill(
                            label: r.scopeLabel,
                            isDevice: r.isDeviceScope,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Text(
                          r.period,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 12,
                            color: t.muted,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 60,
                        child: Text(
                          '${r.nextValue}',
                          textAlign: TextAlign.right,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 12.5,
                            color: t.text,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          r.preview,
                          textAlign: TextAlign.right,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.text,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          );
        },
      ),
    );
  }

  TextStyle _thStyle(AdminTokens t) => GoogleFonts.inter(
    fontSize: 10.5,
    fontWeight: FontWeight.w700,
    letterSpacing: 0.55,
    color: t.muted,
  );
}

class _ScopePill extends StatelessWidget {
  const _ScopePill({required this.label, required this.isDevice});

  final String label;
  final bool isDevice;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: isDevice ? t.selectedTint : t.subtle,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(
          color: isDevice ? AdminTokens.primary.withValues(alpha: 0.4) : t.border,
        ),
      ),
      child: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: FontWeight.w600,
          color: isDevice
              ? (t.isDark ? const Color(0xFFFFB74D) : AdminTokens.primary)
              : t.muted,
        ),
      ),
    );
  }
}

class _LivePrintPreviewCard extends StatelessWidget {
  const _LivePrintPreviewCard({
    required this.settings,
    required this.deviceCode,
    required this.sampleBill,
    required this.sampleTakeaway,
    required this.sampleKot,
  });

  final CompanySettings settings;
  final String deviceCode;
  final String sampleBill;
  final String sampleTakeaway;
  final String sampleKot;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final billScope = settings.billNumberMode == NumberingMode.common
        ? 'Common'
        : 'Device $deviceCode';
    final resetLabel = switch (settings.kotReset) {
      KotResetMode.daily => 'Daily reset',
      KotResetMode.fy => 'FY reset',
      KotResetMode.never => 'Continuous',
    };
    final kotScope = settings.kotNumberMode == NumberingMode.device
        ? '$deviceCode · $resetLabel'
        : resetLabel;

    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'LIVE PRINT HEADER',
                  overflow: TextOverflow.ellipsis,
                  style: adminLabelStyle(t),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                flex: 0,
                child: Text(
                  'Device $deviceCode',
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: t.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _SlipHeaderPreview(
            kind: 'Tax Invoice',
            badge: billScope,
            number: sampleBill,
            leftMeta: 'Table T5 · Dine-in',
            rightMeta: 'Sample #1',
            takeawayNumber: settings.takeawaySeparateSeries
                ? sampleTakeaway
                : null,
          ),
          const SizedBox(height: 10),
          _SlipHeaderPreview(
            kind: 'Kitchen Ticket',
            badge: kotScope,
            number: sampleKot,
            leftMeta: 'Table T5 · 3 items',
            rightMeta: 'Sample #42',
          ),
        ],
      ),
    );
  }
}

class _SlipHeaderPreview extends StatelessWidget {
  const _SlipHeaderPreview({
    required this.kind,
    required this.badge,
    required this.number,
    required this.leftMeta,
    required this.rightMeta,
    this.takeawayNumber,
  });

  final String kind;
  final String badge;
  final String number;
  final String leftMeta;
  final String rightMeta;
  final String? takeawayNumber;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final paperBg = t.isDark ? const Color(0xFF161620) : const Color(0xFFFCFBF9);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: paperBg,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  kind.toUpperCase(),
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.5,
                    color: t.muted,
                  ),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                flex: 0,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 2,
                  ),
                  decoration: BoxDecoration(
                    color: t.subtle,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    badge,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: t.muted,
                    ),
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 7),
            child: Divider(height: 1, color: t.border),
          ),
          Text(
            number,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              letterSpacing: -0.2,
              color: t.text,
            ),
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: Text(
                  leftMeta,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.jetBrainsMono(fontSize: 11, color: t.muted),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                rightMeta,
                style: GoogleFonts.jetBrainsMono(fontSize: 11, color: t.muted),
              ),
            ],
          ),
          if (takeawayNumber != null) ...[
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Divider(height: 1, color: t.border),
            ),
            Row(
              children: [
                Text(
                  'Takeaway',
                  style: GoogleFonts.inter(fontSize: 11, color: t.muted),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    takeawayNumber!,
                    textAlign: TextAlign.right,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: t.text,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _PolicyCard extends StatelessWidget {
  const _PolicyCard();

  static const _facts = [
    (k: 'Starting number', v: 'Always 1'),
    (k: 'Prefix edits', v: 'New bills only'),
    (k: 'Cancelled bills', v: 'Never reused'),
    (k: 'FY rollover', v: '1 April'),
  ];

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('NUMBERING POLICY', style: adminLabelStyle(t)),
          const SizedBox(height: 8),
          for (var i = 0; i < _facts.length; i++) ...[
            if (i > 0) Divider(height: 1, color: t.border),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 7),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _facts[i].k,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    _facts[i].v,
                    textAlign: TextAlign.right,
                    style: GoogleFonts.inter(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: t.text,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
