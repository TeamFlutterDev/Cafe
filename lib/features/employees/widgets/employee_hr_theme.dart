import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Design tokens matching `employee_attendance_payroll_preview.html` in both
/// Light and Dark themes.
class HrPalette {
  const HrPalette._(this.isDark);

  factory HrPalette.of(BuildContext context) =>
      HrPalette._(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  Color get bg => isDark ? const Color(0xFF0E0C0B) : const Color(0xFFF3EFE8);
  Color get panel => isDark ? const Color(0xFF171412) : const Color(0xFFFAF8F4);
  Color get card => isDark ? const Color(0xFF201C19) : const Color(0xFFFFFFFF);
  Color get soft => isDark ? const Color(0xFF2A2521) : const Color(0xFFEFEAE1);
  Color get soft2 => isDark ? const Color(0xFF342E29) : const Color(0xFFE6DFD3);
  Color get line => isDark ? const Color(0xFF362F29) : const Color(0xFFE0D8CC);
  Color get lineStrong =>
      isDark ? const Color(0xFF4A4139) : const Color(0xFFC9BFAE);

  Color get ink => isDark ? const Color(0xFFF7F3ED) : const Color(0xFF1C1917);
  Color get ink2 => isDark ? const Color(0xFFD6CFC6) : const Color(0xFF44403C);
  Color get mute => isDark ? const Color(0xFF9A9086) : const Color(0xFF78716C);

  Color get brand =>
      isDark ? const Color(0xFFF97316) : const Color(0xFFEA580C);
  Color get brand2 =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFF97316);
  Color get brandSoft => isDark
      ? const Color(0xFFF97316).withValues(alpha: 0.16)
      : const Color(0xFFFFF1E6);

  Color get green =>
      isDark ? const Color(0xFF22C55E) : const Color(0xFF16A34A);
  Color get greenSoft => isDark
      ? const Color(0xFF22C55E).withValues(alpha: 0.14)
      : const Color(0xFFE9FAEF);

  Color get red => isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get redSoft => isDark
      ? const Color(0xFFF87171).withValues(alpha: 0.15)
      : const Color(0xFFFEEAEA);

  Color get amber =>
      isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  Color get amberSoft => isDark
      ? const Color(0xFFFBBF24).withValues(alpha: 0.16)
      : const Color(0xFFFEF5DC);

  Color get blue => isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
  Color get blueSoft => isDark
      ? const Color(0xFF60A5FA).withValues(alpha: 0.15)
      : const Color(0xFFEAF1FE);

  Color get purple =>
      isDark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);
  Color get purpleSoft => isDark
      ? const Color(0xFFA78BFA).withValues(alpha: 0.16)
      : const Color(0xFFF2ECFE);

  Color get teal => isDark ? const Color(0xFF2DD4BF) : const Color(0xFF0D9488);
  Color get tealSoft => isDark
      ? const Color(0xFF2DD4BF).withValues(alpha: 0.15)
      : const Color(0xFFE6FAF7);
}

TextStyle hrHeadingStyle(HrPalette p, {double size = 16}) =>
    GoogleFonts.spaceGrotesk(
      fontSize: size,
      fontWeight: FontWeight.w700,
      letterSpacing: -0.3,
      color: p.ink,
    );

TextStyle hrMonoStyle(HrPalette p, {double size = 13, Color? color, FontWeight weight = FontWeight.w700}) =>
    GoogleFonts.jetBrainsMono(
      fontSize: size,
      fontWeight: weight,
      color: color ?? p.ink,
    );

class HrPill extends StatelessWidget {
  const HrPill({
    super.key,
    required this.label,
    required this.fg,
    required this.bg,
    this.fontSize = 11,
  });

  final String label;
  final Color fg;
  final Color bg;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: GoogleFonts.inter(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class HrAvatar extends StatelessWidget {
  const HrAvatar({
    super.key,
    required this.initials,
    required this.accent,
    this.size = 36,
  });

  final String initials;
  final Color accent;
  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: accent.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(size * 0.28),
      ),
      child: Text(
        initials,
        style: GoogleFonts.inter(
          fontSize: size * 0.34,
          fontWeight: FontWeight.w800,
          color: accent,
        ),
      ),
    );
  }
}

class HrCard extends StatelessWidget {
  const HrCard({
    super.key,
    required this.child,
    this.padding,
    this.borderColor,
    this.backgroundColor,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final Color? borderColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: backgroundColor ?? p.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: borderColor ?? p.line),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: p.isDark ? 0.25 : 0.04),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: child,
    );
  }
}

class HrKpiCard extends StatelessWidget {
  const HrKpiCard({
    super.key,
    required this.label,
    required this.value,
    required this.sub,
    this.valueColor,
    this.trailing,
    this.accentBottomColor,
    this.onTap,
    this.mono = true,
  });

  final String label;
  final String value;
  final String sub;
  final Color? valueColor;
  final Widget? trailing;
  final Color? accentBottomColor;
  final VoidCallback? onTap;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final p = HrPalette.of(context);
    return Material(
      color: p.card,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(16),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.line),
            boxShadow: accentBottomColor == null
                ? null
                : [
                    BoxShadow(
                      color: accentBottomColor!.withValues(alpha: 0.22),
                      offset: const Offset(0, 3),
                    ),
                  ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 0.5,
                        color: p.mute,
                      ),
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: 6),
                    trailing!,
                  ],
                ],
              ),
              const SizedBox(height: 6),
              Text(
                value,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: mono
                    ? hrMonoStyle(
                        p,
                        size: 21,
                        color: valueColor ?? p.ink,
                        weight: FontWeight.w800,
                      )
                    : GoogleFonts.inter(
                        fontSize: 18,
                        fontWeight: FontWeight.w800,
                        color: valueColor ?? p.ink,
                      ),
              ),
              const SizedBox(height: 3),
              Text(
                sub,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: p.mute,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
