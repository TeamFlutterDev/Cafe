import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'admin_ui.dart';

/// Shared building blocks for the Settings screen tabs.
class SettingsCard extends StatelessWidget {
  const SettingsCard({
    super.key,
    required this.title,
    required this.children,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(title, style: adminHeadingStyle(t)),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              style: GoogleFonts.inter(
                fontSize: 13,
                height: 1.45,
                color: t.muted,
              ),
            ),
          ],
          const SizedBox(height: 14),
          ...children,
        ],
      ),
    );
  }
}

/// Horizontal label + control row with optional muted subtitle and bottom divider.
/// Stacks title above [control] on narrow screens unless [stackOnNarrow] is false.
class SettingsRow extends StatelessWidget {
  const SettingsRow({
    super.key,
    required this.title,
    required this.control,
    this.subtitle,
    this.showDivider = true,
    this.stackOnNarrow = true,
    this.onTap,
  });

  final String title;
  final String? subtitle;
  final Widget control;
  final bool showDivider;
  final bool stackOnNarrow;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final label = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: GoogleFonts.inter(
            fontSize: 13.5,
            fontWeight: FontWeight.w600,
            color: t.text,
          ),
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 2),
          Text(
            subtitle!,
            style: GoogleFonts.inter(
              fontSize: 12,
              height: 1.35,
              color: t.muted,
            ),
          ),
        ],
      ],
    );

    final body = LayoutBuilder(
      builder: (context, c) {
        final narrow = stackOnNarrow && c.maxWidth < 420;
        if (narrow) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              label,
              const SizedBox(height: 8),
              Align(alignment: Alignment.centerLeft, child: control),
            ],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.center,
          children: [
            Expanded(
              child: Padding(
                padding: const EdgeInsets.only(right: 12),
                child: label,
              ),
            ),
            Flexible(
              flex: 0,
              child: Align(alignment: Alignment.centerRight, child: control),
            ),
          ],
        );
      },
    );

    return Container(
      decoration: showDivider
          ? BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            )
          : null,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: body,
        ),
      ),
    );
  }
}

/// Segmented pill picker matching `settings_config_preview.html`.
class SettingsSegmented<T> extends StatelessWidget {
  const SettingsSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<({T value, String label})> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final opt in options)
            _SegmentButton(
              label: opt.label,
              selected: opt.value == value,
              onTap: () => onChanged(opt.value),
            ),
        ],
      ),
    );
  }
}

class _SegmentButton extends StatelessWidget {
  const _SegmentButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Material(
      color: selected ? t.surface : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      elevation: selected ? 0.5 : 0,
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: selected ? t.text : t.muted,
            ),
          ),
        ),
      ),
    );
  }
}

/// Selectable chip matching `settings_config_preview.html` chips.
class SettingsToggleChip extends StatelessWidget {
  const SettingsToggleChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final selectedBg = t.isDark ? Colors.white : const Color(0xFF1C1917);
    final selectedFg = t.isDark ? const Color(0xFF1C1917) : Colors.white;
    return Material(
      color: selected ? selectedBg : t.surface,
      shape: StadiumBorder(
        side: BorderSide(color: selected ? selectedBg : t.inputBorder),
      ),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? selectedFg : t.text,
            ),
          ),
        ),
      ),
    );
  }
}

/// Compact bordered input used inline inside [SettingsRow].
class SettingsInlineInput extends StatelessWidget {
  const SettingsInlineInput({
    super.key,
    required this.controller,
    this.width = 120,
    this.mono = true,
    this.prefixText,
    this.suffixText,
    this.hint,
    this.maxLength,
    this.keyboardType,
    this.formatters,
    this.validator,
    this.onChanged,
  });

  final TextEditingController controller;
  final double width;
  final bool mono;
  final String? prefixText;
  final String? suffixText;
  final String? hint;
  final int? maxLength;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? formatters;
  final String? Function(String?)? validator;
  final ValueChanged<String>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (prefixText != null) ...[
          Text(
            prefixText!,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(width: 6),
        ],
        SizedBox(
          width: width,
          child: TextFormField(
            controller: controller,
            maxLength: maxLength,
            keyboardType: keyboardType,
            inputFormatters: formatters,
            validator: validator,
            onChanged: onChanged,
            style: (mono ? GoogleFonts.jetBrainsMono : GoogleFonts.inter)(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: t.text,
            ),
            decoration: adminInputDecoration(t, hint: hint, compact: true),
          ),
        ),
        if (suffixText != null) ...[
          const SizedBox(width: 6),
          Text(
            suffixText!,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
        ],
      ],
    );
  }
}

/// Compact inline dropdown inside [SettingsRow].
class SettingsInlineDropdown<T> extends StatelessWidget {
  const SettingsInlineDropdown({
    super.key,
    required this.value,
    required this.items,
    required this.onChanged,
    this.width = 180,
  });

  final T value;
  final List<({T value, String label})> items;
  final ValueChanged<T> onChanged;
  final double width;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<T>(
        key: ValueKey('$value-${items.length}'),
        initialValue: items.any((i) => i.value == value) ? value : items.first.value,
        isExpanded: true,
        borderRadius: BorderRadius.circular(12),
        style: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w500,
          color: t.text,
        ),
        decoration: adminInputDecoration(t, compact: true),
        items: [
          for (final item in items)
            DropdownMenuItem<T>(
              value: item.value,
              child: Text(item.label, overflow: TextOverflow.ellipsis),
            ),
        ],
        onChanged: (v) {
          if (v != null) onChanged(v);
        },
      ),
    );
  }
}

/// Forces uppercase A-Z0-9 input for prefixes and device codes.
class PrefixTextFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final clean = newValue.text.toUpperCase().replaceAll(
      RegExp(r'[^A-Z0-9]'),
      '',
    );
    return TextEditingValue(
      text: clean,
      selection: TextSelection.collapsed(offset: clean.length),
    );
  }
}
