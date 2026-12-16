import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Colours and text shared by the Tables & KOT screens.
class TablesStyle {
  TablesStyle(BuildContext context)
    : dark = Theme.of(context).brightness == Brightness.dark;

  final bool dark;

  static const brand = Color(0xFFEA580C);

  Color get bg => dark ? const Color(0xFF141210) : const Color(0xFFF7F5F2);
  Color get panel => dark ? const Color(0xFF1D1A17) : Colors.white;
  Color get soft => dark ? const Color(0xFF26221E) : const Color(0xFFF1EDE8);
  Color get line => dark ? const Color(0xFF332E29) : const Color(0xFFE8E2DA);
  Color get ink => dark ? const Color(0xFFF3EFE9) : const Color(0xFF1C1917);
  Color get mute => dark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);
  Color get brandSoft =>
      dark ? const Color(0xFF3A2214) : const Color(0xFFFFF1E8);
  Color get occupied =>
      dark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get free => dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);

  TextStyle text(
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
    FontWeight weight = FontWeight.w700,
    Color? color,
  }) => GoogleFonts.spaceGrotesk(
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

  /// One colour per cover, in cover-number order.
  static const _covers = [
    Color(0xFF2563EB),
    Color(0xFFEA580C),
    Color(0xFFCA8A04),
    Color(0xFFDB2777),
    Color(0xFF0D9488),
    Color(0xFF7C3AED),
  ];

  static Color cover(int number) => _covers[(number - 1) % _covers.length];

  Color tint(Color c, [double amount = 0.07]) =>
      Color.alphaBlend(c.withValues(alpha: amount), panel);
}

String rupees(num value) => '₹${value.toStringAsFixed(0)}';

/// Small square-cornered button used across the panel and order page.
class TablesButton extends StatelessWidget {
  const TablesButton({
    super.key,
    required this.label,
    required this.onPressed,
    required this.background,
    required this.foreground,
    this.border,
    this.height = 44,
    this.busy = false,
  });

  final String label;
  final VoidCallback? onPressed;
  final Color background;
  final Color foreground;
  final Color? border;
  final double height;
  final bool busy;

  @override
  Widget build(BuildContext context) {
    final style = TablesStyle(context);
    return Opacity(
      opacity: onPressed == null && !busy ? 0.45 : 1,
      child: Material(
        color: background,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: border == null ? BorderSide.none : BorderSide(color: border!),
        ),
        child: InkWell(
          onTap: busy ? null : onPressed,
          borderRadius: BorderRadius.circular(12),
          child: Container(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            alignment: Alignment.center,
            child: busy
                ? SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: foreground,
                    ),
                  )
                : MoneyText(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: style.text(
                      14,
                      weight: FontWeight.w700,
                      color: foreground,
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

/// Violet "B" tag on a table that holds a buffet order.
class BuffetTag extends StatelessWidget {
  const BuffetTag({super.key, this.size = 20});

  static const Color color = Color(0xFF7C3AED);
  final double size;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: 'Buffet table',
    child: Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(size * 0.3),
      ),
      child: MoneyText(
        'B',
        style: TextStyle(
          color: Colors.white,
          fontSize: size * 0.58,
          fontWeight: FontWeight.w800,
          height: 1,
        ),
      ),
    ),
  );
}
