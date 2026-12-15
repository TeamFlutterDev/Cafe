import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/menu_timing.dart';
import '../../../models/session_item_closure.dart';
import '../../../providers/providers.dart';

/// Sentinel pick value when the user chooses "All" timings on the POS bar.
const String kAllMenuSessionsPick = '__ALL__';

/// Everything the POS needs to decide what to show for the current time:
/// the timings, the clock and any manual menu switch.
class MenuTimingView {
  const MenuTimingView({
    required this.timing,
    required this.now,
    required this.pickedSessionId,
  });

  final MenuTimingData timing;
  final DateTime now;
  final String? pickedSessionId;

  /// False when the restaurant has no timings: the POS then behaves exactly
  /// as before (no chip, no filtering).
  bool get isConfigured => timing.isConfigured;

  bool get isShowingAll => pickedSessionId == kAllMenuSessionsPick;

  /// Listed on the grid while not searching.
  bool showsInGrid(String itemId) =>
      !isConfigured ||
      isShowingAll ||
      timing.visibleInGrid(itemId, now, pickedSessionId: pickedSessionId);

  /// Sold outside its own timing right now (always by the real clock).
  bool isOutOfTime(String itemId) =>
      isConfigured && timing.isOutOfTime(itemId, now);
}

/// Reads the timing providers for [companyId].
MenuTimingView watchMenuTiming(WidgetRef ref, String companyId) {
  return MenuTimingView(
    timing:
        ref.watch(menuTimingProvider(companyId)).value ?? MenuTimingData.empty,
    now: ref.watch(menuClockProvider).value ?? DateTime.now(),
    pickedSessionId: ref.watch(menuTimingPickProvider),
  );
}

/// Reads active session-wise item closures for [companyId].
SessionClosureIndex watchSessionClosures(WidgetRef ref, String companyId) {
  final timing =
      ref.watch(menuTimingProvider(companyId)).value ?? MenuTimingData.empty;
  if (!timing.isConfigured) return SessionClosureIndex.empty;
  final now = ref.watch(menuClockProvider).value ?? DateTime.now();
  final pickedSessionId = ref.watch(menuTimingPickProvider);
  final closures =
      ref.watch(sessionItemClosuresProvider(companyId)).value ??
      const <SessionItemClosure>[];
  return SessionClosureIndex(
    closures: closures,
    timing: timing,
    now: now,
    pickedSessionId: pickedSessionId,
  );
}

/// "Morning menu · till 11:30 am ▾" — shows the running timing; tap to switch
/// to another timing's menu. Hidden when the restaurant has no timings.
class MenuTimingChip extends ConsumerWidget {
  const MenuTimingChip({super.key, required this.companyId});

  final String companyId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = watchMenuTiming(ref, companyId);
    if (!view.isConfigured) return const SizedBox.shrink();

    final active = view.timing.activeAt(view.now);
    final picked = view.pickedSessionId == null
        ? null
        : view.timing.sessions
              .where((s) => s.id == view.pickedSessionId && s.isActive)
              .firstOrNull;
    final shown = picked ?? (active.isEmpty ? null : active.first);
    final color = hexColor(shown?.color) ?? const Color(0xFF57534E);

    final label = shown == null
        ? 'No timing now · all-day items'
        : picked != null
        ? '${shown.name} menu · switched'
        : '${shown.name} menu · till ${formatTimeOfDay12h(shown.endMinute)}';

    return PopupMenuButton<String>(
      tooltip: 'Switch menu',
      position: PopupMenuPosition.under,
      onSelected: (v) =>
          ref.read(menuTimingPickProvider.notifier).pick(v.isEmpty ? null : v),
      itemBuilder: (_) => [
        PopupMenuItem(
          value: '',
          child: Text(
            active.isEmpty
                ? 'Auto (by clock)'
                : 'Auto (by clock) · now: ${active.first.name}',
          ),
        ),
        for (final s in view.timing.sessions.where((s) => s.isActive))
          PopupMenuItem(
            value: s.id,
            child: Row(
              children: [
                Container(
                  width: 10,
                  height: 10,
                  decoration: BoxDecoration(
                    color: hexColor(s.color) ?? Colors.grey,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(child: Text(s.name)),
                const SizedBox(width: 12),
                Text(
                  '${formatTimeOfDay12h(s.startMinute)}–'
                  '${formatTimeOfDay12h(s.endMinute)}',
                  style: const TextStyle(fontSize: 11, color: Colors.grey),
                ),
              ],
            ),
          ),
      ],
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: color,
          borderRadius: BorderRadius.circular(999),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.schedule_rounded, size: 16, color: Colors.white),
            const SizedBox(width: 6),
            Flexible(
              child: Text(
                label,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            const Icon(
              Icons.arrow_drop_down_rounded,
              size: 20,
              color: Colors.white,
            ),
          ],
        ),
      ),
    );
  }
}

/// Compact segmented pill bar for choosing Auto / Morning / Afternoon / Dinner / All
/// right in the Main POS Terminal top bar.
class MenuTimingSegmentedBar extends ConsumerWidget {
  const MenuTimingSegmentedBar({
    super.key,
    required this.companyId,
    this.compact = false,
  });

  final String companyId;
  final bool compact;

  IconData _iconForSession(String name) {
    final lower = name.toLowerCase();
    if (lower.contains('morn') || lower.contains('break')) {
      return Icons.wb_twilight_rounded;
    }
    if (lower.contains('after') || lower.contains('lunch')) {
      return Icons.wb_sunny_rounded;
    }
    if (lower.contains('din') ||
        lower.contains('night') ||
        lower.contains('eve')) {
      return Icons.nights_stay_rounded;
    }
    return Icons.schedule_rounded;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final view = watchMenuTiming(ref, companyId);
    if (!view.isConfigured) return const SizedBox.shrink();

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final activeIds = view.timing.activeAt(view.now).map((s) => s.id).toSet();
    final sessions = view.timing.sessions.where((s) => s.isActive).toList();
    final picked = view.pickedSessionId;
    final isSwitched = picked != null;

    final barBg = isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8);
    final borderCol = isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2);
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Flexible(
          child: Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(
              color: barBg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: borderCol),
            ),
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _TimingPill(
                    label: 'Auto',
                    isSelected: picked == null,
                    isLive: true,
                    selectedBg: isDark ? AppColors.darkSurface : Colors.white,
                    selectedFg: isDark ? Colors.white : AppColors.textDark,
                    borderColor: picked == null ? borderCol : null,
                    compact: compact,
                    tooltip: activeIds.isEmpty
                        ? 'Auto · Off-peak (All-Day items)'
                        : 'Auto · Follows live clock',
                    onTap: () =>
                        ref.read(menuTimingPickProvider.notifier).pick(null),
                  ),
                  for (final s in sessions) ...[
                    const SizedBox(width: 2),
                    _TimingPill(
                      label: s.name,
                      icon: _iconForSession(s.name),
                      isSelected: picked == s.id,
                      isLive: activeIds.contains(s.id),
                      selectedBg: hexColor(s.color) ?? accent,
                      selectedFg: Colors.white,
                      ringColor: (picked == null && activeIds.contains(s.id))
                          ? (hexColor(s.color) ?? accent)
                          : null,
                      compact: compact,
                      tooltip:
                          '${s.name} (${formatTimeOfDay12h(s.startMinute)}–${formatTimeOfDay12h(s.endMinute)})',
                      onTap: () =>
                          ref.read(menuTimingPickProvider.notifier).pick(s.id),
                    ),
                  ],
                  const SizedBox(width: 2),
                  _TimingPill(
                    label: 'All',
                    icon: Icons.auto_awesome_rounded,
                    isSelected: picked == kAllMenuSessionsPick,
                    selectedBg: isDark ? Colors.white : AppColors.textDark,
                    selectedFg: isDark ? AppColors.textDark : Colors.white,
                    compact: compact,
                    tooltip: 'Show all items regardless of timing',
                    onTap: () => ref
                        .read(menuTimingPickProvider.notifier)
                        .pick(kAllMenuSessionsPick),
                  ),
                ],
              ),
            ),
          ),
        ),
        if (isSwitched) ...[
          const SizedBox(width: 6),
          Tooltip(
            message: 'Return to automatic clock schedule',
            child: InkWell(
              onTap: () => ref.read(menuTimingPickProvider.notifier).pick(null),
              borderRadius: BorderRadius.circular(999),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: accent.withValues(alpha: 0.5)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.restart_alt_rounded, size: 13, color: accent),
                    const SizedBox(width: 3),
                    Text(
                      'Auto',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: accent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _TimingPill extends StatelessWidget {
  const _TimingPill({
    required this.label,
    required this.isSelected,
    required this.selectedBg,
    required this.selectedFg,
    required this.onTap,
    required this.tooltip,
    this.icon,
    this.isLive = false,
    this.ringColor,
    this.borderColor,
    this.compact = false,
  });

  final String label;
  final IconData? icon;
  final bool isSelected;
  final bool isLive;
  final Color selectedBg;
  final Color selectedFg;
  final Color? ringColor;
  final Color? borderColor;
  final bool compact;
  final String tooltip;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final fg = isSelected ? selectedFg : (ringColor ?? muted);
    final bg = isSelected
        ? selectedBg
        : (ringColor != null
              ? (isDark ? AppColors.darkSurface : Colors.white)
              : Colors.transparent);

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(999),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 160),
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 8 : 10,
              vertical: compact ? 4 : 5,
            ),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: (ringColor != null || borderColor != null)
                  ? Border.all(color: ringColor ?? borderColor!)
                  : null,
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: compact ? 13 : 14, color: fg),
                  const SizedBox(width: 4),
                ] else if (isLive) ...[
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: isSelected ? AppColors.success : muted,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 5),
                ],
                Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: compact ? 11 : 11.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
                if (icon != null && isLive) ...[
                  const SizedBox(width: 5),
                  Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      color: isSelected ? Colors.white : AppColors.success,
                      shape: BoxShape.circle,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Greys a tile and adds a clock when the item is sold outside its timing.
/// It can still be tapped and added — nothing is ever blocked.
class OutOfTimeMark extends StatelessWidget {
  const OutOfTimeMark({
    super.key,
    required this.outOfTime,
    required this.child,
  });

  final bool outOfTime;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (!outOfTime) return child;
    return Stack(
      children: [
        Opacity(opacity: 0.6, child: child),
        Positioned(
          top: 6,
          right: 6,
          child: Tooltip(
            message: 'Outside its timing — can still be added',
            child: Container(
              padding: const EdgeInsets.all(3),
              decoration: const BoxDecoration(
                color: Color(0xFFFEF3C7),
                shape: BoxShape.circle,
              ),
              child: const Icon(
                Icons.schedule_rounded,
                size: 14,
                color: Color(0xFFB45309),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// Compact amber pill shown on cart/ticket lines added outside their timing
/// ("🕐 out of time" from the approved timing preview).
class OutOfTimeBadge extends StatelessWidget {
  const OutOfTimeBadge({super.key, this.compact = false});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compact ? 5 : 6,
        vertical: compact ? 1.5 : 2,
      ),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF3C7),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: const Color(0xFFFDE68A)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            Icons.schedule_rounded,
            size: compact ? 10.5 : 11.5,
            color: const Color(0xFFB45309),
          ),
          const SizedBox(width: 3),
          Text(
            'out of time',
            style: TextStyle(
              fontSize: compact ? 9.5 : 10,
              fontWeight: FontWeight.w700,
              color: const Color(0xFF92400E),
            ),
          ),
        ],
      ),
    );
  }
}
