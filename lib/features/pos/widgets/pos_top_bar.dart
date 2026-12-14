import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/widgets/window_class.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import '../../sync/sync_widgets.dart';
import '../models/pos_terminal_state.dart';
import 'menu_timing_chip.dart';

/// Single-row (responsive) top command bar for the Main POS Terminal:
/// Store clock + Morning/Afternoon/Dinner chooser + Held / Groups / Controls / Order toggle.
class PosTopBar extends StatelessWidget {
  const PosTopBar({
    super.key,
    required this.companyId,
    required this.storeName,
    required this.isDark,
    required this.timing,
    required this.heldCount,
    required this.groupView,
    required this.showFilterPopover,
    required this.cartCount,
    required this.cartTotal,
    required this.onOpenNav,
    required this.onOpenHeldOrders,
    required this.onToggleGroupView,
    required this.onToggleFilters,
    required this.onToggleDrawer,
    this.hasActiveControls = false,
  });

  final String companyId;
  final String storeName;
  final bool isDark;
  final MenuTimingView timing;
  final int heldCount;
  final bool groupView;
  final bool showFilterPopover;
  final int cartCount;
  final double cartTotal;
  final VoidCallback? onOpenNav;
  final VoidCallback onOpenHeldOrders;
  final VoidCallback onToggleGroupView;
  final VoidCallback onToggleFilters;
  final VoidCallback onToggleDrawer;
  final bool hasActiveControls;

  @override
  Widget build(BuildContext context) {
    final surface = isDark ? AppColors.darkSurface : Colors.white;
    final border = isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2);
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final isWideNav = context.isWideWindow;

    return LayoutBuilder(
      builder: (context, box) {
        final w = box.maxWidth;
        final isMobile = w < 600;
        final isCompact = w < 680;
        final showGroupText = w >= 840;
        final compactTiming = w < 860;

        final storeCluster = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (!isWideNav && onOpenNav != null) ...[
              InkWell(
                onTap: onOpenNav,
                borderRadius: BorderRadius.circular(9),
                child: Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: isDark
                        ? AppColors.darkElevated
                        : const Color(0xFFF2EEE8),
                    borderRadius: BorderRadius.circular(9),
                    border: Border.all(color: border),
                  ),
                  child: Icon(
                    Icons.menu_rounded,
                    size: 17,
                    color: isDark ? Colors.white : AppColors.textDark,
                  ),
                ),
              ),
              const SizedBox(width: 8),
            ],
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [AppColors.primaryAmber, AppColors.primaryOrange],
                ),
                borderRadius: BorderRadius.circular(9),
                boxShadow: [
                  BoxShadow(
                    color: AppColors.primaryOrange.withValues(alpha: 0.28),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: const Icon(
                Icons.restaurant_rounded,
                color: Colors.white,
                size: 15,
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    storeName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: isCompact ? 17 : 20,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.35,
                      height: 1.1,
                      color: isDark ? Colors.white : AppColors.textDark,
                    ),
                  ),
                  const SizedBox(height: 2),
                  _LiveClockBadge(
                    timing: timing,
                    mutedColor: muted,
                  ),
                ],
              ),
            ),
          ],
        );

        final actionsCluster = Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const LocalSyncStatusChip(margin: EdgeInsets.only(right: 5)),
            if (heldCount > 0) ...[
              _TopActionPill(
                isDark: isDark,
                icon: Icons.pause_circle_outline_rounded,
                label: '$heldCount',
                tint: AppColors.warning,
                tooltip: 'Held quick orders ($heldCount)',
                onTap: onOpenHeldOrders,
              ),
              const SizedBox(width: 5),
            ],
            if (!isMobile) ...[
              _TopActionPill(
                isDark: isDark,
                icon: Icons.category_rounded,
                label: showGroupText ? 'Groups' : null,
                isActive: groupView,
                tooltip: 'Toggle category groups vs all items',
                onTap: onToggleGroupView,
              ),
              const SizedBox(width: 5),
            ],
            _TopActionPill(
              isDark: isDark,
              icon: Icons.tune_rounded,
              isActive: showFilterPopover || (isMobile && hasActiveControls),
              tooltip: 'Quick controls (Timing, Voice AI, Grid density, Theme)',
              onTap: onToggleFilters,
            ),
            const SizedBox(width: 5),
            _TopActionPill(
              isDark: isDark,
              icon: Icons.shopping_bag_outlined,
              label: cartCount > 0
                  ? '$cartCount · ₹${cartTotal.toStringAsFixed(0)}'
                  : '0',
              isActive: cartCount > 0,
              tint: cartCount > 0 ? null : accent,
              tooltip: 'Open / toggle order drawer',
              onTap: onToggleDrawer,
            ),
          ],
        );

        return Container(
          margin: EdgeInsets.fromLTRB(
            isMobile ? 8 : (isCompact ? 10 : 14),
            isMobile ? 6 : 10,
            isMobile ? 8 : (isCompact ? 10 : 14),
            0,
          ),
          padding: EdgeInsets.symmetric(
            horizontal: isCompact ? 10 : 12,
            vertical: isMobile ? 6 : 7,
          ),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(isMobile ? 14 : 16),
            border: Border.all(color: border),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: isMobile
              ? Row(
                  children: [
                    Expanded(child: storeCluster),
                    const SizedBox(width: 6),
                    actionsCluster,
                  ],
                )
              : isCompact
              ? Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(child: storeCluster),
                        actionsCluster,
                      ],
                    ),
                    if (timing.isConfigured) ...[
                      const SizedBox(height: 7),
                      MenuTimingSegmentedBar(
                        companyId: companyId,
                        compact: true,
                      ),
                    ],
                  ],
                )
              : Row(
                  children: [
                    storeCluster,
                    if (timing.isConfigured) ...[
                      const SizedBox(width: 10),
                      Expanded(
                        child: Center(
                          child: MenuTimingSegmentedBar(
                            companyId: companyId,
                            compact: compactTiming,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                    ] else
                      const Spacer(),
                    actionsCluster,
                  ],
                ),
        );
      },
    );
  }
}

class _LiveClockBadge extends StatelessWidget {
  const _LiveClockBadge({required this.timing, required this.mutedColor});

  final MenuTimingView timing;
  final Color mutedColor;

  @override
  Widget build(BuildContext context) {
    final active = timing.isConfigured
        ? timing.timing.activeAt(timing.now)
        : const <MenuSession>[];
    final suffix = !timing.isConfigured
        ? ''
        : (active.isEmpty ? ' · Off-peak' : ' · ${active.first.name}');

    final now = timing.now;
    final h = now.hour % 12 == 0 ? 12 : now.hour % 12;
    final m = now.minute.toString().padLeft(2, '0');
    final ampm = now.hour < 12 ? 'AM' : 'PM';
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 6,
          height: 6,
          decoration: const BoxDecoration(
            color: AppColors.success,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            '$h:$m $ampm$suffix',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: mutedColor,
            ),
          ),
        ),
      ],
    );
  }
}

class _TopActionPill extends StatelessWidget {
  const _TopActionPill({
    required this.isDark,
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.label,
    this.isActive = false,
    this.tint,
  });

  final bool isDark;
  final IconData icon;
  final String? label;
  final String tooltip;
  final bool isActive;
  final Color? tint;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final bg = isActive
        ? accent
        : (tint != null
              ? tint!.withValues(alpha: 0.13)
              : (isDark ? AppColors.darkCard : const Color(0xFFFFFDF9)));
    final fg = isActive
        ? Colors.white
        : (tint ?? (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted));
    final borderCol = isActive
        ? accent
        : (tint != null
              ? tint!.withValues(alpha: 0.35)
              : (isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2)));

    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(9),
          child: Container(
            height: 33,
            padding: EdgeInsets.symmetric(horizontal: label == null ? 8 : 9),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: borderCol),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 15, color: fg),
                if (label != null) ...[
                  const SizedBox(width: 4),
                  Text(
                    label!,
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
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

/// Group chips + search pill (`/` focus, `Enter` adds first match) + dietary filters.
class PosMenuToolbar extends StatelessWidget {
  const PosMenuToolbar({
    super.key,
    required this.isDark,
    required this.groupView,
    required this.groups,
    required this.selectedGroupId,
    required this.groupItemCounts,
    required this.totalItemCount,
    required this.timing,
    required this.searchController,
    required this.searchFocusNode,
    required this.searchQuery,
    required this.dietFilter,
    required this.isVoiceEnabled,
    required this.isListening,
    required this.onSelectGroup,
    required this.onSearchChanged,
    required this.onSearchSubmitted,
    required this.onClearSearch,
    required this.onToggleMic,
    required this.onSelectDiet,
    this.groupColors = const {},
  });

  final bool isDark;
  final bool groupView;
  final List<Item> groups;
  final String? selectedGroupId; // null = All Items
  final Map<String, int> groupItemCounts;
  final int totalItemCount;
  final MenuTimingView timing;
  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final String searchQuery;
  final PosDietFilter dietFilter;
  final bool isVoiceEnabled;
  final bool isListening;
  final ValueChanged<String?> onSelectGroup;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onSearchSubmitted;
  final VoidCallback onClearSearch;
  final VoidCallback onToggleMic;
  final ValueChanged<PosDietFilter> onSelectDiet;
  final Map<String, Color> groupColors;

  @override
  Widget build(BuildContext context) {
    final searching = searchQuery.trim().isNotEmpty;
    final showGroups = groupView && !searching;

    return LayoutBuilder(
      builder: (context, box) {
        final isMobile = box.maxWidth < 600;
        final wideInline = box.maxWidth >= 740;
        final hp = isMobile ? 8.0 : 14.0;

        final groupStrip = showGroups
            ? SizedBox(
                height: isMobile ? 32 : 36,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.only(right: 12),
                  children: [
                    _GroupPill(
                      isDark: isDark,
                      label: 'All Items',
                      count: totalItemCount,
                      isSelected: selectedGroupId == null,
                      onTap: () => onSelectGroup(null),
                    ),
                    for (final g in groups) ...[
                      const SizedBox(width: 6),
                      _GroupPill(
                        isDark: isDark,
                        label: g.itemName,
                        count: groupItemCounts[g.id] ?? 0,
                        swatchColor: groupColors[g.id],
                        isAllDay: timing.isConfigured &&
                            timing.timing.isAllDay(g.id),
                        isSelected: selectedGroupId == g.id,
                        onTap: () => onSelectGroup(g.id),
                      ),
                    ],
                  ],
                ),
              )
            : const SizedBox.shrink();

        final searchCluster = Row(
          mainAxisSize: wideInline ? MainAxisSize.min : MainAxisSize.max,
          children: [
            Flexible(
              flex: wideInline ? 0 : 1,
              child: ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: wideInline ? 236 : double.infinity,
                  minWidth: wideInline ? 200 : 0,
                ),
                child: _SearchPill(
                  isDark: isDark,
                  controller: searchController,
                  focusNode: searchFocusNode,
                  hasQuery: searching,
                  isVoiceEnabled: isVoiceEnabled,
                  isListening: isListening,
                  onChanged: onSearchChanged,
                  onSubmitted: onSearchSubmitted,
                  onClear: onClearSearch,
                  onToggleMic: onToggleMic,
                ),
              ),
            ),
            const SizedBox(width: 6),
            if (isMobile)
              _MobileDietCyclePill(
                isDark: isDark,
                selected: dietFilter,
                onSelect: onSelectDiet,
              )
            else
              _DietPills(
                isDark: isDark,
                selected: dietFilter,
                onSelect: onSelectDiet,
              ),
          ],
        );

        return Padding(
          padding: EdgeInsets.fromLTRB(hp, isMobile ? 6 : 9, hp, 2),
          child: wideInline
              ? Row(
                  children: [
                    if (showGroups) ...[
                      Expanded(child: groupStrip),
                      const SizedBox(width: 10),
                    ],
                    searchCluster,
                  ],
                )
              : isMobile
              ? Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    searchCluster,
                    if (showGroups) ...[
                      const SizedBox(height: 5),
                      groupStrip,
                    ],
                  ],
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (showGroups) ...[
                      groupStrip,
                      const SizedBox(height: 7),
                    ],
                    searchCluster,
                  ],
                ),
        );
      },
    );
  }
}

class _GroupPill extends StatelessWidget {
  const _GroupPill({
    required this.isDark,
    required this.label,
    required this.count,
    required this.isSelected,
    required this.onTap,
    this.isAllDay = false,
    this.swatchColor,
  });

  final bool isDark;
  final String label;
  final int count;
  final bool isSelected;
  final bool isAllDay;
  final Color? swatchColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final bg = isSelected
        ? accent
        : (isDark ? AppColors.darkSurface : Colors.white);
    final border = isSelected
        ? accent
        : (isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2));
    final fg = isSelected
        ? Colors.white
        : (isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted);

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 140),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (swatchColor != null) ...[
                Container(
                  width: 7,
                  height: 7,
                  decoration: BoxDecoration(
                    color: isSelected ? Colors.white : swatchColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 5),
              ],
              if (isAllDay) ...[
                Icon(
                  Icons.wb_sunny_outlined,
                  size: 12,
                  color: isSelected ? Colors.white : accent,
                ),
                const SizedBox(width: 4),
              ],
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
                  color: fg,
                ),
              ),
              const SizedBox(width: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                decoration: BoxDecoration(
                  color: isSelected
                      ? Colors.white.withValues(alpha: 0.24)
                      : (isDark
                            ? Colors.white.withValues(alpha: 0.08)
                            : Colors.black.withValues(alpha: 0.06)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SearchPill extends StatelessWidget {
  const _SearchPill({
    required this.isDark,
    required this.controller,
    required this.focusNode,
    required this.hasQuery,
    required this.isVoiceEnabled,
    required this.isListening,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
    required this.onToggleMic,
  });

  final bool isDark;
  final TextEditingController controller;
  final FocusNode focusNode;
  final bool hasQuery;
  final bool isVoiceEnabled;
  final bool isListening;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onClear;
  final VoidCallback onToggleMic;

  @override
  Widget build(BuildContext context) {
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;

    return Container(
      height: 36,
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkSurface : Colors.white,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: focusNode.hasFocus
              ? accent
              : (isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2)),
        ),
      ),
      child: Row(
        children: [
          const SizedBox(width: 11),
          Icon(Icons.search_rounded, size: 17, color: muted),
          const SizedBox(width: 6),
          Expanded(
            child: TextField(
              controller: controller,
              focusNode: focusNode,
              textCapitalization: TextCapitalization.sentences,
              inputFormatters: const [FirstLetterCapsFormatter()],
              onChanged: onChanged,
              onSubmitted: (_) => onSubmitted(),
              textInputAction: TextInputAction.done,
              style: GoogleFonts.inter(
                fontSize: 13.5,
                fontWeight: FontWeight.w500,
                color: isDark ? Colors.white : AppColors.textDark,
              ),
              decoration: InputDecoration(
                hintText: 'Search ( / ) · Enter = add',
                hintStyle: GoogleFonts.inter(fontSize: 13, color: muted),
                isDense: true,
                border: InputBorder.none,
                enabledBorder: InputBorder.none,
                focusedBorder: InputBorder.none,
                filled: false,
                contentPadding: const EdgeInsets.symmetric(vertical: 8),
              ),
            ),
          ),
          if (hasQuery)
            IconButton(
              icon: Icon(Icons.close_rounded, size: 16, color: muted),
              padding: EdgeInsets.zero,
              constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
              onPressed: onClear,
            )
          else if (context.isWideWindow)
            Container(
              margin: const EdgeInsets.only(right: 6),
              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 2),
              decoration: BoxDecoration(
                color: isDark
                    ? AppColors.darkElevated
                    : const Color(0xFFF2EEE8),
                borderRadius: BorderRadius.circular(5),
                border: Border.all(
                  color: isDark
                      ? AppColors.darkBorder
                      : const Color(0xFFE5DDD2),
                ),
              ),
              child: Text(
                '/ · ↵',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: muted,
                ),
              ),
            ),
          if (isVoiceEnabled)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: InkWell(
                onTap: onToggleMic,
                borderRadius: BorderRadius.circular(999),
                child: Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    color: (isListening ? AppColors.error : accent)
                        .withValues(alpha: 0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isListening ? Icons.stop_rounded : Icons.mic_rounded,
                    size: 14,
                    color: isListening ? AppColors.error : accent,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _MobileDietCyclePill extends StatelessWidget {
  const _MobileDietCyclePill({
    required this.isDark,
    required this.selected,
    required this.onSelect,
  });

  final bool isDark;
  final PosDietFilter selected;
  final ValueChanged<PosDietFilter> onSelect;

  static const _order = [
    PosDietFilter.all,
    PosDietFilter.veg,
    PosDietFilter.egg,
    PosDietFilter.nonVeg,
  ];

  @override
  Widget build(BuildContext context) {
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final active = selected != PosDietFilter.all;
    final (label, dotColor) = switch (selected) {
      PosDietFilter.all => ('Diet', null),
      PosDietFilter.veg => ('Veg', const Color(0xFF1B873F)),
      PosDietFilter.egg => ('Egg', const Color(0xFFB7791F)),
      PosDietFilter.nonVeg => ('Non-Veg', const Color(0xFFC62828)),
    };

    return InkWell(
      onTap: () {
        final next = _order[(_order.indexOf(selected) + 1) % _order.length];
        onSelect(next);
      },
      borderRadius: BorderRadius.circular(999),
      child: Container(
        height: 36,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
          color: active
              ? accent.withValues(alpha: isDark ? 0.2 : 0.12)
              : (isDark ? AppColors.darkSurface : Colors.white),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: active
                ? accent
                : (isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2)),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (dotColor != null) ...[
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: dotColor,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 5),
            ] else ...[
              Icon(
                Icons.filter_alt_outlined,
                size: 14,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
              const SizedBox(width: 4),
            ],
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: active
                    ? accent
                    : (isDark
                          ? AppColors.textWhiteMuted
                          : AppColors.textDarkMuted),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DietPills extends StatelessWidget {
  const _DietPills({
    required this.isDark,
    required this.selected,
    required this.onSelect,
  });

  final bool isDark;
  final PosDietFilter selected;
  final ValueChanged<PosDietFilter> onSelect;

  @override
  Widget build(BuildContext context) {
    final bg = isDark ? AppColors.darkSurface : Colors.white;
    final border = isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2);

    Widget btn(PosDietFilter val, {String? text, Color? dot}) {
      final active = selected == val;
      return InkWell(
        onTap: () => onSelect(val),
        borderRadius: BorderRadius.circular(999),
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: active
                ? (isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8))
                : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: text != null
              ? Text(
                  text,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: active
                        ? (isDark ? Colors.white : AppColors.textDark)
                        : (isDark
                              ? AppColors.textWhiteMuted
                              : AppColors.textDarkMuted),
                  ),
                )
              : Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
                ),
        ),
      );
    }

    return Container(
      height: 36,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          btn(PosDietFilter.all, text: 'All'),
          btn(PosDietFilter.veg, dot: const Color(0xFF1B873F)),
          btn(PosDietFilter.egg, dot: const Color(0xFFB7791F)),
          btn(PosDietFilter.nonVeg, dot: const Color(0xFFC62828)),
        ],
      ),
    );
  }
}

/// Quick controls popover opened by the `⚙` icon in [PosTopBar].
class PosQuickControlsPopover extends ConsumerWidget {
  const PosQuickControlsPopover({
    super.key,
    required this.isDark,
    required this.voiceAiEnabled,
    required this.gridDensity,
    required this.pinDrawer,
    required this.companyAllowsImages,
    required this.onToggleVoiceAi,
    required this.onSelectDensity,
    required this.onTogglePinDrawer,
    required this.onToggleDark,
    required this.onClose,
  });

  final bool isDark;
  final bool voiceAiEnabled;
  final PosGridDensity gridDensity;
  final bool pinDrawer;
  final bool companyAllowsImages;
  final ValueChanged<bool> onToggleVoiceAi;
  final ValueChanged<PosGridDensity> onSelectDensity;
  final ValueChanged<bool> onTogglePinDrawer;
  final VoidCallback onToggleDark;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final surface = isDark ? AppColors.darkSurface : Colors.white;
    final border = isDark ? AppColors.darkBorder : const Color(0xFFD4C8B8);
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;

    return Container(
      width: 268,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.5 : 0.14),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'POS Quick Controls',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.outfit(
                    fontSize: 14.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                onTap: onClose,
                borderRadius: BorderRadius.circular(8),
                child: const Padding(
                  padding: EdgeInsets.all(2),
                  child: Icon(Icons.close_rounded, size: 17),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          if (companyAllowsImages) ...[
            Text(
              'GRID DENSITY',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.6,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                for (final entry in const [
                  (PosGridDensity.photo, 'Photo'),
                  (PosGridDensity.densePhoto, 'Dense'),
                  (PosGridDensity.textOnly, 'Text'),
                ])
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: InkWell(
                        onTap: () => onSelectDensity(entry.$1),
                        borderRadius: BorderRadius.circular(8),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 6),
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: gridDensity == entry.$1
                                ? accent
                                : (isDark
                                      ? AppColors.darkElevated
                                      : const Color(0xFFF2EEE8)),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            entry.$2,
                            style: GoogleFonts.inter(
                              fontSize: 11.5,
                              fontWeight: FontWeight.w700,
                              color: gridDensity == entry.$1
                                  ? Colors.white
                                  : null,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
          _SwitchRow(
            icon: Icons.mic_rounded,
            label: 'Voice AI Order',
            value: voiceAiEnabled,
            accent: accent,
            onChanged: onToggleVoiceAi,
          ),
          _SwitchRow(
            icon: Icons.push_pin_outlined,
            label: 'Keep Drawer Pinned',
            value: pinDrawer,
            accent: accent,
            onChanged: onTogglePinDrawer,
          ),
          const Divider(height: 16),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Appearance',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  color: isDark
                      ? AppColors.textWhiteMuted
                      : AppColors.textDarkMuted,
                ),
              ),
              OutlinedButton.icon(
                onPressed: onToggleDark,
                icon: Icon(
                  isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                  size: 15,
                ),
                label: Text(isDark ? 'Light' : 'Dark'),
                style: OutlinedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 6,
                  ),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SwitchRow extends StatelessWidget {
  const _SwitchRow({
    required this.icon,
    required this.label,
    required this.value,
    required this.accent,
    required this.onChanged,
  });

  final IconData icon;
  final String label;
  final bool value;
  final Color accent;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: accent),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            label,
            style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
        Switch(
          value: value,
          onChanged: onChanged,
          activeThumbColor: accent,
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        ),
      ],
    );
  }
}
