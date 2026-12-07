import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../models/models.dart';

/// Shared visual tokens and formatting helpers for the Bills & History module.
class BillsTokens {
  BillsTokens._(this.isDark);

  factory BillsTokens.of(BuildContext context) =>
      BillsTokens._(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  Color get bg => isDark ? AppColors.darkBg : const Color(0xFFF7F5F2);
  Color get surface => isDark ? AppColors.darkSurface : Colors.white;
  Color get soft => isDark ? AppColors.darkCard : const Color(0xFFF1EDE8);
  Color get tint => isDark ? const Color(0xFF28211C) : const Color(0xFFFFF8F0);
  Color get border => isDark ? const Color(0xFF2E2E42) : const Color(0xFFE2D9CE);
  Color get borderStrong =>
      isDark ? const Color(0xFF3E3E58) : const Color(0xFFD0C4B4);

  /// Standard elevated card decoration used consistently across Bills & History.
  BoxDecoration cardDecoration({double radius = 18, Color? color}) => BoxDecoration(
    color: color ?? surface,
    borderRadius: BorderRadius.circular(radius),
    border: Border.all(color: border),
    boxShadow: [
      BoxShadow(
        color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.045),
        blurRadius: 10,
        offset: const Offset(0, 3),
      ),
    ],
  );

  Color get ink => isDark ? AppColors.textWhite : const Color(0xFF1C1917);
  Color get muted => isDark ? const Color(0xFFA6A6BA) : const Color(0xFF78716C);
  Color get subtle => isDark ? const Color(0xFF74748C) : const Color(0xFFA8A29E);

  Color get brand => isDark ? AppColors.primaryAmber : const Color(0xFFEA580C);
  Color get brandHover =>
      isDark ? const Color(0xFFFFA726) : const Color(0xFFC44500);
  Color get brandSoft =>
      isDark ? AppColors.primaryAmber.withValues(alpha: 0.14) : const Color(0xFFFFF1E8);
  Color get brandInk =>
      isDark ? const Color(0xFFFFB74D) : const Color(0xFF9A3412);

  Color get success => isDark ? const Color(0xFF4ADE80) : const Color(0xFF15803D);
  Color get successBg =>
      isDark ? const Color(0xFF4ADE80).withValues(alpha: 0.14) : const Color(0xFFDCFCE7);

  Color get info => isDark ? const Color(0xFF60A5FA) : const Color(0xFF2563EB);
  Color get infoBg =>
      isDark ? const Color(0xFF60A5FA).withValues(alpha: 0.15) : const Color(0xFFDBEAFE);

  Color get warning => isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
  Color get warningBg =>
      isDark ? const Color(0xFFFBBF24).withValues(alpha: 0.15) : const Color(0xFFFEF3C7);

  Color get danger => isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
  Color get dangerBg =>
      isDark ? const Color(0xFFF87171).withValues(alpha: 0.14) : const Color(0xFFFEE2E2);

  Color get receiptPaper =>
      isDark ? const Color(0xFF20202D) : const Color(0xFFFFFCF7);
  Color get receiptEdge =>
      isDark ? const Color(0xFF35354A) : const Color(0xFFE8E0D4);

  TextStyle heading(double size, {FontWeight weight = FontWeight.w700, Color? color}) =>
      GoogleFonts.spaceGrotesk(
        fontSize: size,
        fontWeight: weight,
        letterSpacing: -0.4,
        color: color ?? ink,
      );

  TextStyle body(double size, {FontWeight weight = FontWeight.w500, Color? color, bool tabular = false}) =>
      GoogleFonts.inter(
        fontSize: size,
        fontWeight: weight,
        color: color ?? ink,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  TextStyle mono(double size, {FontWeight weight = FontWeight.w600, Color? color}) =>
      GoogleFonts.jetBrainsMono(
        fontSize: size,
        fontWeight: weight,
        color: color ?? ink,
        fontFeatures: const [FontFeature.tabularFigures()],
      );

  Color paymentColor(String mode) {
    switch (mode.toUpperCase()) {
      case 'CASH':
        return success;
      case 'UPI':
        return info;
      case 'CARD':
        return warning;
      default:
        return brand;
    }
  }

  Color paymentBg(String mode) {
    switch (mode.toUpperCase()) {
      case 'CASH':
        return successBg;
      case 'UPI':
        return infoBg;
      case 'CARD':
        return warningBg;
      default:
        return brandSoft;
    }
  }
}

/// Formats Indian Rupee amounts cleanly with grouping separators.
String formatInr(num value, {int decimals = 0}) {
  final absVal = value.abs();
  final fixed = absVal.toStringAsFixed(decimals);
  final parts = fixed.split('.');
  final intPart = parts[0];
  final formattedInt = _groupIndianDigits(intPart);
  final sign = value < 0 ? '-' : '';
  if (decimals > 0 && parts.length > 1) {
    return '$sign₹$formattedInt.${parts[1]}';
  }
  return '$sign₹$formattedInt';
}

String _groupIndianDigits(String digits) {
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (rest.length > 2) {
    groups.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) groups.insert(0, rest);
  return '${groups.join(',')},$last3';
}

/// Computes a display label for a bill's dining source.
String billSourceLabel(Bill bill, {bool verbose = false}) {
  if (bill.tableName == null || bill.tableName!.isEmpty) {
    return verbose ? 'Takeaway Counter' : 'Takeaway';
  }
  final cover = bill.coverDisplayName;
  if (verbose) {
    return cover.isEmpty ? 'Table ${bill.tableName}' : 'Table ${bill.tableName} ($cover)';
  }
  return cover.isEmpty ? bill.tableName! : '${bill.tableName} · $cover';
}

/// Payment mode pill badge used across ledger rows and receipt inspector.
class PaymentModePill extends StatelessWidget {
  const PaymentModePill({super.key, required this.mode});

  final String mode;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final upper = mode.toUpperCase();
    final fg = t.paymentColor(upper);
    final bg = t.paymentBg(upper);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        upper,
        style: t.body(11, weight: FontWeight.w700, color: fg),
      ),
    );
  }
}

/// Paid / Cancelled status pill badge.
class BillStatusPill extends StatelessWidget {
  const BillStatusPill({super.key, required this.bill});

  final Bill bill;

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    final isVoid = bill.isCancelled;
    final fg = isVoid ? t.danger : t.success;
    final bg = isVoid ? t.dangerBg : t.successBg;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        isVoid ? 'CANCELLED' : bill.status.toUpperCase(),
        style: t.body(10.5, weight: FontWeight.w800, color: fg),
      ),
    );
  }
}
