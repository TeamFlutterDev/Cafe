import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/hex_color.dart';
import '../../../models/menu_timing.dart';
import '../../../providers/providers.dart';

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

  /// Listed on the grid while not searching.
  bool showsInGrid(String itemId) =>
      !isConfigured ||
      timing.visibleInGrid(itemId, now, pickedSessionId: pickedSessionId);

  /// Sold outside its own timing right now (always by the real clock).
  bool isOutOfTime(String itemId) =>
      isConfigured && timing.isOutOfTime(itemId, now);
}

/// Reads the timing providers for [companyId].
MenuTimingView watchMenuTiming(WidgetRef ref, String companyId) {
  return MenuTimingView(
    timing: ref.watch(menuTimingProvider(companyId)).value ?? MenuTimingData.empty,
    now: ref.watch(menuClockProvider).value ?? DateTime.now(),
    pickedSessionId: ref.watch(menuTimingPickProvider),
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

/// Greys a tile and adds a clock when the item is sold outside its timing.
/// It can still be tapped and added — nothing is ever blocked.
class OutOfTimeMark extends StatelessWidget {
  const OutOfTimeMark({super.key, required this.outOfTime, required this.child});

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
