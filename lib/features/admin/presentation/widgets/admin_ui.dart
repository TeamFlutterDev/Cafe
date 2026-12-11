import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../core/widgets/shell_menu_button.dart';

/// Colours shared by the admin master screens (light + dark).
class AdminTokens {
  const AdminTokens._(this.isDark);

  factory AdminTokens.of(BuildContext context) =>
      AdminTokens._(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  /// Primary action colour — darker than brand orange so white text on it
  /// stays readable (≥4.5:1).
  static const primary = Color(0xFFC44500);
  static const success = Color(0xFF2E7D32);
  static const danger = Color(0xFFB3261E);

  Color get bg => isDark ? AppColors.darkBg : const Color(0xFFF8F6F3);
  Color get surface => isDark ? AppColors.darkSurface : Colors.white;
  Color get subtle => isDark ? AppColors.darkCard : const Color(0xFFF8F6F3);
  Color get border => isDark ? AppColors.darkBorder : const Color(0xFFEAE2D8);
  Color get inputBorder =>
      isDark ? AppColors.darkBorder : const Color(0xFFE0D5C8);
  Color get text => isDark ? AppColors.textWhite : AppColors.textDark;
  Color get muted =>
      isDark ? AppColors.textWhiteMuted : const Color(0xFF6B635B);
  Color get accentText =>
      isDark ? const Color(0xFFFFB74D) : const Color(0xFF8A3000);
  Color get accentTint =>
      isDark ? const Color(0xFF3A2410) : const Color(0xFFFFF3E0);
  Color get selectedTint =>
      isDark ? const Color(0xFF2A2018) : const Color(0xFFFFF8F0);
}

TextStyle adminLabelStyle(AdminTokens t) => GoogleFonts.inter(
  fontSize: 11.5,
  fontWeight: FontWeight.w700,
  letterSpacing: 0.7,
  color: t.muted,
);

TextStyle adminHeadingStyle(AdminTokens t, {double size = 17}) =>
    GoogleFonts.spaceGrotesk(
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.25,
      color: t.text,
    );

/// "ADMIN MASTERS / Title / subtitle" header with optional actions on the
/// right. Shows the shell menu button (narrow windows) on the left.
class AdminPageHeader extends StatelessWidget {
  const AdminPageHeader({
    super.key,
    required this.title,
    required this.subtitle,
    this.eyebrow = 'ADMIN MASTERS',
    this.statusBadge,
    this.actions = const [],
    this.showLeading = true,
  });

  final String title;
  final String subtitle;
  final String eyebrow;
  final Widget? statusBadge;
  final List<Widget> actions;
  final bool showLeading;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    if (isMobile) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              ShellMenuButton(color: t.text),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                        letterSpacing: -0.3,
                        color: t.text,
                      ),
                    ),
                    if (statusBadge != null) ...[
                      const SizedBox(height: 2),
                      statusBadge!,
                    ],
                  ],
                ),
              ),
              if (actions.isNotEmpty) ...[
                const SizedBox(width: 8),
                Flexible(
                  flex: 0,
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    alignment: WrapAlignment.end,
                    children: actions,
                  ),
                ),
              ],
            ],
          ),
        ],
      );
    }

    return Wrap(
      spacing: 16,
      runSpacing: 12,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.end,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (showLeading) ShellMenuButton(color: t.text),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(eyebrow, style: adminLabelStyle(t)),
                      if (statusBadge != null) statusBadge!,
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    title,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 22,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.35,
                      color: t.text,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    style: GoogleFonts.inter(fontSize: 14, color: t.muted),
                  ),
                ],
              ),
            ),
          ],
        ),
        if (actions.isNotEmpty)
          Wrap(spacing: 10, runSpacing: 10, children: actions),
      ],
    );
  }
}

/// White rounded card with a hairline border.
class AdminCard extends StatelessWidget {
  const AdminCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.fromLTRB(24, 22, 24, 22),
  });

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      child: child,
    );
  }
}

/// Small uppercase label above an input.
class AdminField extends StatelessWidget {
  const AdminField({
    super.key,
    required this.label,
    required this.child,
    this.compact = false,
  });

  final String label;
  final Widget child;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: adminLabelStyle(AdminTokens.of(context)),
        ),
        SizedBox(height: compact ? 4 : 6),
        child,
      ],
    );
  }
}

InputDecoration adminInputDecoration(
  AdminTokens t, {
  String? hint,
  String? helper,
  bool highlight = false,
  bool compact = false,
}) {
  OutlineInputBorder border(Color c, [double w = 1]) => OutlineInputBorder(
    borderRadius: BorderRadius.circular(10),
    borderSide: BorderSide(color: c, width: w),
  );
  return InputDecoration(
    hintText: hint,
    hintStyle: GoogleFonts.inter(fontSize: compact ? 13.5 : 14, color: t.muted),
    helperText: helper,
    helperStyle: GoogleFonts.inter(
      fontSize: 12,
      color: highlight ? t.accentText : t.muted,
    ),
    counterText: '',
    isDense: true,
    filled: true,
    fillColor: highlight
        ? t.selectedTint
        : (t.isDark ? AppColors.darkBg : Colors.white),
    contentPadding: EdgeInsets.symmetric(
      horizontal: 12,
      vertical: compact ? 8.5 : 13,
    ),
    border: border(t.inputBorder),
    enabledBorder: border(highlight ? const Color(0xFFE8A15C) : t.inputBorder),
    focusedBorder: border(AdminTokens.primary, 1.5),
    errorBorder: border(AppColors.error),
    focusedErrorBorder: border(AppColors.error, 1.5),
  );
}

/// Labelled text input in the admin style.
class AdminTextField extends StatelessWidget {
  const AdminTextField({
    super.key,
    required this.label,
    required this.controller,
    this.focusNode,
    this.nextFocus,
    this.hint,
    this.helper,
    this.highlight = false,
    this.compact = false,
    this.validator,
    this.keyboardType,
    this.formatters,
    this.maxLength,
    this.minLines,
    this.maxLines = 1,
    this.onChanged,
    this.textCapitalization,
    this.capitalizeFirst = true,
  });

  final String label;
  final TextEditingController controller;
  final FocusNode? focusNode;
  final FocusNode? nextFocus;
  final String? hint;
  final String? helper;
  final bool highlight;
  final bool compact;
  final String? Function(String?)? validator;
  final TextInputType? keyboardType;
  final List<TextInputFormatter>? formatters;
  final int? maxLength;
  final int? minLines;
  final int maxLines;
  final ValueChanged<String>? onChanged;
  final TextCapitalization? textCapitalization;
  final bool capitalizeFirst;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final caps = capitalizeFirst && shouldCapitalizeFirstForKeyboard(keyboardType);
    return AdminField(
      label: label,
      compact: compact,
      child: TextFormField(
        controller: controller,
        focusNode: focusNode,
        validator: validator,
        keyboardType: keyboardType,
        textCapitalization:
            textCapitalization ??
            (caps ? TextCapitalization.sentences : TextCapitalization.none),
        inputFormatters: withFirstLetterCaps(formatters, enabled: caps),
        maxLength: maxLength,
        minLines: minLines,
        maxLines: maxLines,
        onChanged: onChanged,
        textInputAction: maxLines > 1
            ? TextInputAction.newline
            : (nextFocus != null ? TextInputAction.next : TextInputAction.done),
        onFieldSubmitted: (_) => nextFocus != null
            ? FocusScope.of(context).requestFocus(nextFocus)
            : FocusScope.of(context).unfocus(),
        style: GoogleFonts.inter(
          fontSize: compact ? 13.5 : 14,
          fontWeight: FontWeight.w500,
          color: t.text,
        ),
        decoration: adminInputDecoration(
          t,
          hint: hint,
          helper: helper,
          highlight: highlight,
          compact: compact,
        ),
      ),
    );
  }
}

/// Labelled dropdown in the admin style.
class AdminDropdown extends StatelessWidget {
  const AdminDropdown({
    super.key,
    required this.label,
    required this.value,
    required this.items,
    required this.onChanged,
    this.hint,
    this.compact = false,
  });

  final String label;
  final String? value;
  final List<String> items;
  final ValueChanged<String?> onChanged;
  final String? hint;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminField(
      label: label,
      compact: compact,
      child: DropdownButtonFormField<String>(
        // Keyed on the value so an externally-changed selection (e.g. data
        // reload or the state picker clearing the district) is reflected.
        key: ValueKey('$label-$value-${items.length}'),
        initialValue: items.contains(value) ? value : null,
        isExpanded: true,
        menuMaxHeight: 300,
        borderRadius: BorderRadius.circular(12),
        style: GoogleFonts.inter(
          fontSize: compact ? 13.5 : 14,
          fontWeight: FontWeight.w500,
          color: t.text,
        ),
        items: [
          for (final s in items)
            DropdownMenuItem(
              value: s,
              child: Text(s, overflow: TextOverflow.ellipsis, maxLines: 1),
            ),
        ],
        onChanged: onChanged,
        decoration: adminInputDecoration(t, hint: hint, compact: compact),
      ),
    );
  }
}

/// Title + subtitle + switch on a subtle tile.
class AdminSwitchTile extends StatelessWidget {
  const AdminSwitchTile({
    super.key,
    required this.title,
    required this.value,
    required this.onChanged,
    this.subtitle,
  });

  final String title;
  final String? subtitle;
  final bool value;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 10, 8, 10),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                  ),
              ],
            ),
          ),
          Switch(
            value: value,
            onChanged: onChanged,
            activeThumbColor: Colors.white,
            activeTrackColor: AdminTokens.success,
          ),
        ],
      ),
    );
  }
}

/// Primary (filled) and secondary (outlined) admin buttons.
class AdminButton extends StatelessWidget {
  const AdminButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.primary = false,
    this.icon,
    this.loading = false,
    this.foreground,
  });

  final String label;
  final VoidCallback? onPressed;
  final bool primary;
  final IconData? icon;
  final bool loading;
  final Color? foreground;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final fg = primary ? Colors.white : (foreground ?? t.text);
    final child = loading
        ? SizedBox(
            width: 18,
            height: 18,
            child: CircularProgressIndicator(strokeWidth: 2, color: fg),
          )
        : Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                Icon(icon, size: 18),
                const SizedBox(width: 8),
              ],
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          );
    final style = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 44)),
      padding: const WidgetStatePropertyAll(
        EdgeInsets.symmetric(horizontal: 16),
      ),
      shape: WidgetStatePropertyAll(
        RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      textStyle: WidgetStatePropertyAll(
        GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      foregroundColor: WidgetStatePropertyAll(fg),
      elevation: const WidgetStatePropertyAll(0),
    );
    if (primary) {
      return FilledButton(
        onPressed: loading ? null : onPressed,
        style: style.copyWith(
          backgroundColor: WidgetStateProperty.resolveWith(
            (s) => s.contains(WidgetState.disabled)
                ? AdminTokens.primary.withValues(alpha: 0.5)
                : s.contains(WidgetState.hovered)
                ? const Color(0xFFA33A00)
                : AdminTokens.primary,
          ),
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: loading ? null : onPressed,
      style: style.copyWith(
        backgroundColor: WidgetStatePropertyAll(t.surface),
        side: WidgetStatePropertyAll(BorderSide(color: t.inputBorder)),
      ),
      child: child,
    );
  }
}

/// Sticky bottom bar: unsaved-changes notice + Discard / Save.
class AdminSaveBar extends StatelessWidget {
  const AdminSaveBar({
    super.key,
    required this.dirty,
    required this.saving,
    required this.onDiscard,
    required this.onSave,
    this.saveLabel = 'Save changes',
  });

  final bool dirty;
  final bool saving;
  final VoidCallback onDiscard;
  final VoidCallback onSave;
  final String saveLabel;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: EdgeInsets.fromLTRB(
        24,
        12,
        24,
        12 + MediaQuery.paddingOf(context).bottom,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          if (dirty) ...[
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: AppColors.primaryOrange,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: Text(
              dirty ? 'You have unsaved changes' : 'All changes saved',
              style: GoogleFonts.inter(fontSize: 13.5, color: t.muted),
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (dirty) ...[
            AdminButton(label: 'Discard', onPressed: saving ? null : onDiscard),
            const SizedBox(width: 10),
          ],
          AdminButton(
            label: saveLabel,
            primary: true,
            loading: saving,
            onPressed: onSave,
          ),
        ],
      ),
    );
  }
}
