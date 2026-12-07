import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../models/company_settings.dart';
import 'admin_ui.dart';
import 'settings_widgets.dart';

/// Tab ① of Settings: Bill numbering, KOT numbering, device code, and rules.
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

  @override
  Widget build(BuildContext context) {
    final mainColumn = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _billCard(context),
        const SizedBox(height: 16),
        _kotCard(context),
        const SizedBox(height: 16),
        _devicesCard(context),
      ],
    );
    final rulesCard = _rulesCard(context);

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: mainColumn),
          const SizedBox(width: 20),
          SizedBox(width: 340, child: rulesCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [mainColumn, const SizedBox(height: 16), rulesCard],
    );
  }

  Widget _billCard(BuildContext context) {
    final t = AdminTokens.of(context);
    final nowDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final common = settings.billNumberMode == NumberingMode.common;
    final cleanDev = sanitizePrefix(deviceCode, maxLength: 6);
    final effectiveDev = cleanDev.isEmpty ? 'D1' : cleanDev;
    final sampleBill = formatBillNumber(
      settings.copyWith(
        billPrefix: billPrefixController.text.trim().isEmpty
            ? 'CAFE'
            : billPrefixController.text.trim(),
      ),
      sequence: 1,
      businessDate: nowDate,
      deviceCode: effectiveDev,
    );
    final sampleTakeaway = formatBillNumber(
      settings.copyWith(
        takeawayPrefix: takeawayPrefixController.text.trim().isEmpty
            ? 'TA'
            : takeawayPrefixController.text.trim(),
      ),
      sequence: 1,
      businessDate: nowDate,
      deviceCode: effectiveDev,
      billType: 'takeaway',
    );
    final offlineExample = formatBillNumber(
      settings.copyWith(
        billPrefix: billPrefixController.text.trim().isEmpty
            ? 'CAFE'
            : billPrefixController.text.trim(),
      ),
      sequence: 1,
      businessDate: nowDate,
      deviceCode: effectiveDev,
      forceDeviceCode: true,
    );

    return SettingsCard(
      title: 'Bill number',
      subtitle:
          'How bill numbers look. Every new restaurant starts from 1, and '
          'numbers are never typed by hand, so duplicates can’t happen.',
      children: [
        SettingsRow(
          title: 'Numbering',
          subtitle: common
              ? 'All devices share one running number'
              : 'Each device has its own running number',
          showDivider: false,
          control: SettingsSegmented<NumberingMode>(
            value: settings.billNumberMode,
            options: const [
              (value: NumberingMode.common, label: 'Common (one series)'),
              (value: NumberingMode.device, label: 'Device-wise'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(billNumberMode: v)),
          ),
        ),
        const SizedBox(height: 6),
        _SampleBanner(
          items: [
            (
              number: sampleBill,
              label: common
                  ? 'first bill (any device)'
                  : 'first bill on $effectiveDev',
            ),
            if (settings.takeawaySeparateSeries)
              (number: sampleTakeaway, label: 'first takeaway bill'),
          ],
        ),
        if (common) ...[
          const SizedBox(height: 10),
          _WarningHint(
            text:
                'Common mode: all devices share one running number. In Local '
                'mode an offline phone falls back to its device series '
                '(e.g. $offlineExample) until it reconnects.',
          ),
        ],
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final rowFields = [
              AdminTextField(
                label: 'Prefix',
                controller: billPrefixController,
                maxLength: 8,
                compact: true,
                hint: 'CAFE',
                formatters: [PrefixTextFormatter()],
                onChanged: (v) => onSettingsChanged(
                  settings.copyWith(billPrefix: sanitizePrefix(v)),
                ),
              ),
              AdminField(
                label: 'Digits',
                compact: true,
                child: DropdownButtonFormField<int>(
                  key: ValueKey('bill-digits-${settings.billDigits}'),
                  initialValue: settings.billDigits,
                  isExpanded: true,
                  decoration: adminInputDecoration(t, compact: true),
                  items: const [
                    DropdownMenuItem(value: 4, child: Text('4')),
                    DropdownMenuItem(value: 5, child: Text('5')),
                    DropdownMenuItem(value: 6, child: Text('6')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      onSettingsChanged(settings.copyWith(billDigits: v));
                    }
                  },
                ),
              ),
              AdminField(
                label: 'Separator',
                compact: true,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('bill-sep-${settings.billSeparator}'),
                  initialValue: settings.billSeparator,
                  isExpanded: true,
                  decoration: adminInputDecoration(t, compact: true),
                  items: const [
                    DropdownMenuItem(value: '/', child: Text('/  (slash)')),
                    DropdownMenuItem(value: '-', child: Text('-  (dash)')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      onSettingsChanged(settings.copyWith(billSeparator: v));
                    }
                  },
                ),
              ),
            ];
            if (c.maxWidth >= 460) {
              return Row(
                children: [
                  Expanded(child: rowFields[0]),
                  const SizedBox(width: 12),
                  Expanded(child: rowFields[1]),
                  const SizedBox(width: 12),
                  Expanded(child: rowFields[2]),
                ],
              );
            }
            return Column(
              children: [
                rowFields[0],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: rowFields[1]),
                    const SizedBox(width: 12),
                    Expanded(child: rowFields[2]),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        SettingsRow(
          title: 'Include financial year',
          subtitle: 'Resets to 1 every 1 April · e.g. ${financialYearFor(nowDate)}',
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
          subtitle: 'Takeaway bills get their own numbers',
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
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(takeawaySeparateSeries: v)),
          ),
        ),
        if (settings.takeawaySeparateSeries) ...[
          const SizedBox(height: 12),
          SizedBox(
            width: 180,
            child: AdminTextField(
              label: 'Takeaway prefix',
              controller: takeawayPrefixController,
              maxLength: 8,
              compact: true,
              hint: 'TA',
              formatters: [PrefixTextFormatter()],
              onChanged: (v) => onSettingsChanged(
                settings.copyWith(takeawayPrefix: sanitizePrefix(v)),
              ),
            ),
          ),
          const SizedBox(height: 6),
        ],
        SettingsRow(
          title: 'Starting number',
          subtitle: 'Always 1 for a new restaurant / new financial year',
          showDivider: false,
          stackOnNarrow: false,
          control: Container(
            width: 72,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: t.subtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.border),
            ),
            child: Text(
              '1',
              textAlign: TextAlign.center,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: t.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _kotCard(BuildContext context) {
    final t = AdminTokens.of(context);
    final common = settings.kotNumberMode == NumberingMode.common;
    final cleanDev = sanitizePrefix(deviceCode, maxLength: 6);
    final effectiveDev = cleanDev.isEmpty ? 'D1' : cleanDev;
    final sampleKot = formatKotNumber(
      settings.copyWith(kotPrefix: kotPrefixController.text.trim()),
      sequence: 42,
      deviceCode: effectiveDev,
    );
    final resetLabel = settings.kotReset == KotResetMode.daily
        ? 'today’s 42nd KOT'
        : '42nd KOT';

    return SettingsCard(
      title: 'KOT number',
      subtitle: 'Set up the same way as the bill number.',
      children: [
        SettingsRow(
          title: 'Numbering',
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
        const SizedBox(height: 6),
        _SampleBanner(
          items: [
            (
              number: sampleKot,
              label: common ? resetLabel : '$resetLabel on $effectiveDev',
            ),
          ],
        ),
        const SizedBox(height: 16),
        LayoutBuilder(
          builder: (context, c) {
            final rowFields = [
              AdminTextField(
                label: 'Prefix',
                controller: kotPrefixController,
                maxLength: 6,
                compact: true,
                hint: 'K',
                formatters: [PrefixTextFormatter()],
                onChanged: (v) => onSettingsChanged(
                  settings.copyWith(
                    kotPrefix: sanitizePrefix(v, maxLength: 6),
                  ),
                ),
              ),
              AdminField(
                label: 'Digits',
                compact: true,
                child: DropdownButtonFormField<int>(
                  key: ValueKey('kot-digits-${settings.kotDigits}'),
                  initialValue: settings.kotDigits,
                  isExpanded: true,
                  decoration: adminInputDecoration(t, compact: true),
                  items: const [
                    DropdownMenuItem(value: 3, child: Text('3')),
                    DropdownMenuItem(value: 4, child: Text('4')),
                    DropdownMenuItem(value: 5, child: Text('5')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      onSettingsChanged(settings.copyWith(kotDigits: v));
                    }
                  },
                ),
              ),
              AdminField(
                label: 'Separator',
                compact: true,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('kot-sep-${settings.kotSeparator}'),
                  initialValue: settings.kotSeparator,
                  isExpanded: true,
                  decoration: adminInputDecoration(t, compact: true),
                  items: const [
                    DropdownMenuItem(value: '-', child: Text('-  (dash)')),
                    DropdownMenuItem(value: '/', child: Text('/  (slash)')),
                    DropdownMenuItem(value: '', child: Text('none')),
                  ],
                  onChanged: (v) {
                    if (v != null) {
                      onSettingsChanged(settings.copyWith(kotSeparator: v));
                    }
                  },
                ),
              ),
            ];
            if (c.maxWidth >= 460) {
              return Row(
                children: [
                  Expanded(child: rowFields[0]),
                  const SizedBox(width: 12),
                  Expanded(child: rowFields[1]),
                  const SizedBox(width: 12),
                  Expanded(child: rowFields[2]),
                ],
              );
            }
            return Column(
              children: [
                rowFields[0],
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(child: rowFields[1]),
                    const SizedBox(width: 12),
                    Expanded(child: rowFields[2]),
                  ],
                ),
              ],
            );
          },
        ),
        const SizedBox(height: 10),
        SettingsRow(
          title: 'Reset KOT numbers',
          subtitle: 'When the KOT count starts again from 1',
          control: SettingsSegmented<KotResetMode>(
            value: settings.kotReset,
            options: const [
              (value: KotResetMode.daily, label: 'Every day'),
              (value: KotResetMode.fy, label: 'Every financial year'),
              (value: KotResetMode.never, label: 'Never'),
            ],
            onChanged: (v) =>
                onSettingsChanged(settings.copyWith(kotReset: v)),
          ),
        ),
        SettingsRow(
          title: 'Starting number',
          subtitle: 'Always 1',
          showDivider: false,
          stackOnNarrow: false,
          control: Container(
            width: 72,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: t.subtle,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: t.border),
            ),
            child: Text(
              '1',
              textAlign: TextAlign.center,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: t.muted,
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _devicesCard(BuildContext context) {
    final t = AdminTokens.of(context);
    final nowDate = businessDateFor(
      DateTime.now(),
      cutoffTime: settings.businessDayCutoff,
    );
    final dev = sanitizePrefix(deviceCode, maxLength: 6);
    final effectiveDev = dev.isEmpty ? 'D1' : dev;
    final nextBill = formatBillNumber(
      settings,
      sequence: 1,
      businessDate: nowDate,
      deviceCode: effectiveDev,
    );
    final nextKot = formatKotNumber(
      settings,
      sequence: 1,
      deviceCode: effectiveDev,
    );

    return SettingsCard(
      title: 'This device & active series',
      subtitle:
          'Device code is saved on this device (e.g. D1 for Counter PC, P1 for '
          'Waiter Phone) and used whenever numbering is set to Device-wise.',
      children: [
        SettingsRow(
          title: 'This device code',
          subtitle: 'Saved locally on this device',
          showDivider: numberSeries.isNotEmpty,
          stackOnNarrow: false,
          control: SettingsInlineInput(
            controller: deviceCodeController,
            width: 110,
            maxLength: 6,
            hint: 'D1',
            formatters: [PrefixTextFormatter()],
            onChanged: (v) =>
                onDeviceCodeChanged(sanitizePrefix(v, maxLength: 6)),
          ),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: t.subtle,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Next bill (${settings.billNumberMode == NumberingMode.common ? 'Common' : effectiveDev})',
                      style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nextBill,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.text,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Next KOT (${settings.kotNumberMode == NumberingMode.common ? 'Common' : effectiveDev})',
                      style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      nextKot,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.text,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        if (numberSeries.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('ACTIVE COUNTERS IN DATABASE', style: adminLabelStyle(t)),
          const SizedBox(height: 6),
          for (final s in numberSeries)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s['series_key']} · ${(s['device_code'] as String?)?.isNotEmpty == true ? s['device_code'] : 'Common'} · ${s['period_key']}',
                      style: GoogleFonts.inter(fontSize: 12.5, color: t.text),
                    ),
                  ),
                  Text(
                    'Next: ${s['next_value']}',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: t.muted,
                    ),
                  ),
                ],
              ),
            ),
        ],
      ],
    );
  }

  Widget _rulesCard(BuildContext context) {
    final t = AdminTokens.of(context);
    const rules = [
      'New restaurants always start at 1. The starting number can’t be edited.',
      'With financial year on, numbering restarts at 1 every 1 April.',
      'Changing the prefix affects new bills only. Old bills keep their numbers.',
      'Common (default): one running number for all devices.',
      'Device-wise: each device (P1, P2, D1…) has its own running number.',
      'KOT numbers have the same options: prefix, digits, common / device-wise, reset daily / every FY / never.',
      'Bill numbers on a printed bill are never reused, even if the bill is cancelled.',
    ];
    return SettingsCard(
      title: 'Rules',
      children: [
        for (var i = 0; i < rules.length; i++) ...[
          if (i > 0) const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '• ',
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  color: t.muted,
                ),
              ),
              Expanded(
                child: Text(
                  rules[i],
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    height: 1.45,
                    color: t.muted,
                  ),
                ),
              ),
            ],
          ),
        ],
      ],
    );
  }
}

class _SampleBanner extends StatelessWidget {
  const _SampleBanner({required this.items});

  final List<({String number, String label})> items;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF1C1917),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Wrap(
        spacing: 14,
        runSpacing: 8,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (var i = 0; i < items.length; i++) ...[
            if (i > 0)
              Text(
                '·',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 22,
                  color: Colors.white54,
                ),
              ),
            Wrap(
              spacing: 10,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  items[i].number,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
                Text(
                  items[i].label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFD6D3D1),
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

class _WarningHint extends StatelessWidget {
  const _WarningHint({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF3A2910) : const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Text(
        text,
        style: GoogleFonts.inter(
          fontSize: 12.5,
          height: 1.45,
          color: isDark ? const Color(0xFFFDE68A) : const Color(0xFF78350F),
        ),
      ),
    );
  }
}
