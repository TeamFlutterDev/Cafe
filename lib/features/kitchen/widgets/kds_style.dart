import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../models/models.dart';

/// Minimum and maximum configurable columns in Compact KDS mode.
const int kKdsMinCompactCols = 4;
const int kKdsMaxCompactCols = 10;
const int kKdsDefaultCompactCols = 7;

/// Minimum readable card width enforced in Compact mode on narrower screens.
const double kKdsMinCompactCardWidth = 150.0;

/// Card width threshold below which ultra-dense overrides apply (hiding pills).
const double kKdsUltraCompactCardWidth = 185.0;

/// Computed grid metrics for the KDS ticket floor.
class KdsGridLayout {
  const KdsGridLayout({
    required this.cols,
    required this.gap,
    required this.cardWidth,
  });

  final int cols;
  final double gap;
  final double cardWidth;

  bool get isUltra => cardWidth <= kKdsUltraCompactCardWidth;
}

/// Computes effective columns, inter-card gap, and card width for [contentWidth].
///
/// In normal mode, renders 1–5 columns with a 305px minimum card width.
/// In compact mode, honors [targetCols] within `4..10` while clamping down if
/// needed so every card stays at least [kKdsMinCompactCardWidth] (150px) wide.
KdsGridLayout computeKdsGridLayout({
  required double contentWidth,
  required bool compact,
  required int targetCols,
}) {
  final safeWidth = math.max(120.0, contentWidth);
  if (!compact) {
    const gap = 14.0;
    final cols = (safeWidth / 305.0).floor().clamp(1, 5);
    final cardWidth = (safeWidth - gap * (cols - 1)) / cols;
    return KdsGridLayout(cols: cols, gap: gap, cardWidth: cardWidth);
  }

  const gap = 8.0;
  final clampedTarget = targetCols.clamp(kKdsMinCompactCols, kKdsMaxCompactCols);
  final maxReadableCols = math.max(
    1,
    ((safeWidth + gap) / (kKdsMinCompactCardWidth + gap)).floor(),
  );
  final cols = math.min(clampedTarget, maxReadableCols).clamp(1, kKdsMaxCompactCols);
  final cardWidth = (safeWidth - gap * (cols - 1)) / cols;
  return KdsGridLayout(cols: cols, gap: gap, cardWidth: cardWidth);
}

/// SLA urgency tier based on how long a KOT has been waiting.
enum SlaTier { fresh, warn, urgent }

/// Design tokens for the Kitchen Display System (follows the app theme).
class KdsTokens {
  const KdsTokens._(this.isDark);

  factory KdsTokens.of(BuildContext context) =>
      KdsTokens._(Theme.of(context).brightness == Brightness.dark);

  final bool isDark;

  Color get bg => isDark ? const Color(0xFF0B0D12) : const Color(0xFFF3F0EB);
  Color get surface => isDark ? const Color(0xFF131722) : Colors.white;
  Color get surface2 =>
      isDark ? const Color(0xFF1A202E) : const Color(0xFFF7F4EE);
  Color get surface3 =>
      isDark ? const Color(0xFF22293B) : const Color(0xFFECE7DF);
  Color get border =>
      isDark ? const Color(0xFF262E42) : const Color(0xFFE4DDD2);
  Color get borderStrong =>
      isDark ? const Color(0xFF37415C) : const Color(0xFFCFC5B6);

  Color get ink => isDark ? const Color(0xFFF8FAFC) : const Color(0xFF18181B);
  Color get muted =>
      isDark ? const Color(0xFF94A3B8) : const Color(0xFF64605A);
  Color get subtle =>
      isDark ? const Color(0xFF64748B) : const Color(0xFF9A938A);

  Color get brand => isDark ? const Color(0xFFF97316) : const Color(0xFFEA580C);
  Color get brandSoft =>
      isDark ? const Color(0xFFF97316).withValues(alpha: 0.16) : const Color(0xFFFFF1E8);
  Color get brandInk =>
      isDark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412);

  Color get pending =>
      isDark ? const Color(0xFFF59E0B) : const Color(0xFFD97706);
  Color get pendingBtn => const Color(0xFFD97706);
  Color get pendingBg =>
      isDark ? const Color(0xFFF59E0B).withValues(alpha: 0.14) : const Color(0xFFFEF3C7);
  Color get pendingHead =>
      isDark ? const Color(0xFF271E0E) : const Color(0xFFFFFBEB);

  Color get fire => isDark ? const Color(0xFF38BDF8) : const Color(0xFF0284C7);
  Color get fireBtn => const Color(0xFF0284C7);
  Color get fireBg =>
      isDark ? const Color(0xFF38BDF8).withValues(alpha: 0.14) : const Color(0xFFE0F2FE);
  Color get fireHead =>
      isDark ? const Color(0xFF0E2233) : const Color(0xFFF0F9FF);

  Color get ready => isDark ? const Color(0xFF22C55E) : const Color(0xFF15803D);
  Color get readyBtn =>
      isDark ? const Color(0xFF16A34A) : const Color(0xFF15803D);
  Color get readyBg =>
      isDark ? const Color(0xFF22C55E).withValues(alpha: 0.15) : const Color(0xFFDCFCE7);
  Color get readyHead =>
      isDark ? const Color(0xFF0E291A) : const Color(0xFFF0FDF4);

  Color get urgent =>
      isDark ? const Color(0xFFEF4444) : const Color(0xFFDC2626);
  Color get urgentBg =>
      isDark ? const Color(0xFFEF4444).withValues(alpha: 0.16) : const Color(0xFFFEE2E2);
  Color get urgentHead =>
      isDark ? const Color(0xFF2D1116) : const Color(0xFFFEF2F2);

  Color get dineIn =>
      isDark ? const Color(0xFF818CF8) : const Color(0xFF4F46E5);
  Color get dineInBg =>
      isDark ? const Color(0xFF818CF8).withValues(alpha: 0.15) : const Color(0xFFEEF2FF);

  Color get takeaway =>
      isDark ? const Color(0xFFFB923C) : const Color(0xFFC2410C);
  Color get takeawayBg =>
      isDark ? const Color(0xFFFB923C).withValues(alpha: 0.15) : const Color(0xFFFFEDD5);

  TextStyle heading(double size, {Color? color}) => GoogleFonts.spaceGrotesk(
    fontSize: size,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: color ?? ink,
  );

  TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
    bool tabular = false,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
    fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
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

/// Computes the SLA aging tier for [kot] at [now].
///
/// A ticket turns red ("late") after [lateMinutes] — the restaurant's
/// "Mark KOT late after" setting — and amber from half of that. The default
/// keeps the original 5 / 10 minute behaviour. Cancel slips are never "late":
/// they have their own red style.
SlaTier computeSlaTier(KotMaster kot, DateTime now, {int lateMinutes = 10}) {
  if (kot.status == KotStatus.done ||
      kot.isCancel ||
      kot.createdAt == null) {
    return SlaTier.fresh;
  }
  final mins = now.difference(kot.createdAt!).inSeconds / 60.0;
  if (mins >= lateMinutes) return SlaTier.urgent;
  if (mins >= lateMinutes / 2) return SlaTier.warn;
  return SlaTier.fresh;
}

/// Formats elapsed duration since [createdAt] as `MM:SS` (or `HH:MM:SS`).
String formatElapsedMmSs(DateTime? createdAt, DateTime now) {
  if (createdAt == null) return '00:00';
  final secs = now.difference(createdAt).inSeconds.clamp(0, 86400 * 7);
  final hours = secs ~/ 3600;
  final mins = (secs % 3600) ~/ 60;
  final rem = secs % 60;
  if (hours > 0) {
    return '${hours.toString().padLeft(2, '0')}:${mins.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
  }
  return '${mins.toString().padLeft(2, '0')}:${rem.toString().padLeft(2, '0')}';
}
