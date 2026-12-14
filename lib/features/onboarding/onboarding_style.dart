import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/theme/app_colors.dart';

/// Colours and shapes of the approved setup-guide preview
/// (`login_local_setup_preview.html`).
class GuideStyle {
  const GuideStyle._({
    required this.ink,
    required this.muted,
    required this.cardBg,
    required this.cardBorder,
    required this.brand,
    required this.brandSoft,
    required this.gold,
    required this.track,
  });

  factory GuideStyle.of(BuildContext context) =>
      Theme.of(context).brightness == Brightness.dark ? _dark : _light;

  static final _light = GuideStyle._(
    ink: const Color(0xFF231812),
    muted: const Color(0xFF6E5F55),
    cardBg: Colors.white.withValues(alpha: 0.94),
    cardBorder: const Color(0xFFD6C7B6).withValues(alpha: 0.85),
    brand: const Color(0xFFEA580C),
    brandSoft: const Color(0xFFEA580C).withValues(alpha: 0.10),
    gold: const Color(0xFFD97706),
    track: Colors.black.withValues(alpha: 0.05),
  );

  static final _dark = GuideStyle._(
    ink: const Color(0xFFF7F3EE),
    muted: const Color(0xFFB2A69C),
    cardBg: const Color(0xFF181310).withValues(alpha: 0.88),
    cardBorder: const Color(0xFFFFB74D).withValues(alpha: 0.18),
    brand: AppColors.primaryAmber,
    brandSoft: AppColors.primaryAmber.withValues(alpha: 0.14),
    gold: const Color(0xFFFFD180),
    track: Colors.white.withValues(alpha: 0.12),
  );

  static const success = Color(0xFF34C759);
  static const warning = Color(0xFFFF9500);
  static const info = Color(0xFF38BDF8);

  final Color ink;
  final Color muted;
  final Color cardBg;
  final Color cardBorder;
  final Color brand;
  final Color brandSoft;
  final Color gold;
  final Color track;

  TextStyle text(
    double size, {
    FontWeight weight = FontWeight.w400,
    Color? color,
    double? height,
    double? spacing,
  }) => GoogleFonts.outfit(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    height: height,
    letterSpacing: spacing,
  );
}

/// The preview's orange gradient button.
class GuidePrimaryButton extends StatelessWidget {
  const GuidePrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.compact = false,
  });

  final String label;
  final VoidCallback onPressed;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        gradient: const LinearGradient(
          colors: [Color(0xFFEA580C), AppColors.primaryAmber],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFEA580C).withValues(alpha: 0.24),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: TextButton(
        onPressed: onPressed,
        style: TextButton.styleFrom(
          foregroundColor: Colors.white,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 12 : 18,
            vertical: compact ? 8 : 14,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Text(
          label,
          style: style.text(
            compact ? 12 : 13.5,
            weight: FontWeight.w700,
            color: Colors.white,
          ),
        ),
      ),
    );
  }
}

/// The preview's outlined button.
class GuideSecondaryButton extends StatelessWidget {
  const GuideSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    return OutlinedButton(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: style.cardBg,
        foregroundColor: style.ink,
        side: BorderSide(color: style.cardBorder),
        padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      ),
      child: Text(label, style: style.text(13, weight: FontWeight.w600)),
    );
  }
}
