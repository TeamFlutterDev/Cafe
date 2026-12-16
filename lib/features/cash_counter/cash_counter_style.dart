import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

/// Visual tokens matching `docs/web-view/cash_counter_flow_preview.html`.
class CashCounterStyle {
  CashCounterStyle(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark;

  final bool dark;

  static const Color brand = Color(0xFFEA580C);
  static const Color brandHover = Color(0xFFC2410C);
  static const Color teal = Color(0xFF0D9488);
  static const Color purple = Color(0xFF7C3AED);

  Color get bg => dark ? const Color(0xFF12100E) : const Color(0xFFF7F5F2);
  Color get surface => dark ? const Color(0xFF1B1816) : const Color(0xFFFFFFFF);
  Color get soft => dark ? const Color(0xFF25211D) : const Color(0xFFF1EDE8);
  Color get tint => dark ? const Color(0xFF281E17) : const Color(0xFFFFF8F0);
  Color get card => dark ? const Color(0xFF211D1A) : const Color(0xFFFFFDF9);
  Color get border => dark ? const Color(0xFF332D28) : const Color(0xFFE8E2DA);
  Color get borderStrong =>
      dark ? const Color(0xFF473F38) : const Color(0xFFD5C9BA);

  Color get ink => dark ? const Color(0xFFF5F2EE) : const Color(0xFF1C1917);
  Color get muted => dark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);
  Color get subtle => dark ? const Color(0xFF78716C) : const Color(0xFFA8A29E);

  Color get brandSoft =>
      dark ? const Color(0x29F97316) : const Color(0xFFFFF1E8);
  Color get brandInk =>
      dark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412);

  Color get tealBg => dark ? const Color(0x262DD4BF) : const Color(0xFFCCFBF1);
  Color get tealInk => dark ? const Color(0xFF5EEAD4) : const Color(0xFF115E59);

  Color get purpleBg =>
      dark ? const Color(0x26A78BFA) : const Color(0xFFEDE9FE);
  Color get purpleInk =>
      dark ? const Color(0xFFA78BFA) : const Color(0xFF7C3AED);

  Color get success => dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
  Color get successBg =>
      dark ? const Color(0x244ADE80) : const Color(0xFFDCFCE7);

  Color get info => dark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
  Color get infoBg => dark ? const Color(0x2660A5FA) : const Color(0xFFDBEAFE);

  Color get warning => dark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  Color get warningBg =>
      dark ? const Color(0x26FBBF24) : const Color(0xFFFEF3C7);

  Color get danger => dark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get dangerBg =>
      dark ? const Color(0x26F87171) : const Color(0xFFFEE2E2);

  Color get paper => dark ? const Color(0xFF221E1A) : const Color(0xFFFFFCF7);
  Color get paperEdge =>
      dark ? const Color(0xFF3D352D) : const Color(0xFFE5DCCE);

  TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
  );

  TextStyle head(
    double size, {
    FontWeight weight = FontWeight.w800,
    Color? color,
  }) => GoogleFonts.plusJakartaSans(
    fontSize: size,
    fontWeight: weight,
    letterSpacing: -0.3,
    color: color ?? ink,
  );

  TextStyle mono(
    double size, {
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

String formatCounterRs(num v) => '₹${v.round()}';

String formatCounterClock(DateTime dt) {
  final l = dt.toLocal();
  final h = l.hour % 12 == 0 ? 12 : l.hour % 12;
  final m = l.minute.toString().padLeft(2, '0');
  final ampm = l.hour >= 12 ? 'PM' : 'AM';
  return '${h.toString().padLeft(2, '0')}:$m $ampm';
}

class CounterPillBadge extends StatelessWidget {
  const CounterPillBadge({
    super.key,
    required this.label,
    required this.bg,
    required this.fg,
    this.dotColor,
    this.icon,
    this.fontSize = 10.5,
  });

  final String label;
  final Color bg;
  final Color fg;
  final Color? dotColor;
  final IconData? icon;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 6,
              height: 6,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 4),
          ],
          if (icon != null) ...[
            Icon(icon, size: fontSize + 1, color: fg),
            const SizedBox(width: 3),
          ],
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.body(fontSize, weight: FontWeight.w700, color: fg),
            ),
          ),
        ],
      ),
    );
  }
}
