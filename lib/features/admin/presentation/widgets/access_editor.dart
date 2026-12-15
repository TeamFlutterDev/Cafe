import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/utils/first_letter_caps_formatter.dart';
import '../../../../models/access.dart';
import 'admin_ui.dart';

/// Semantic colors for access states and role badges across light & dark themes.
class AccessPalette {
  const AccessPalette._({
    required this.isDark,
    required this.allowFg,
    required this.allowBg,
    required this.allowBorder,
    required this.askFg,
    required this.askBg,
    required this.askBorder,
    required this.denyFg,
    required this.denyBg,
    required this.denyBorder,
    required this.infoFg,
    required this.infoBg,
  });

  factory AccessPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    if (isDark) {
      return const AccessPalette._(
        isDark: true,
        allowFg: Color(0xFF4ADE80),
        allowBg: Color(0x244ADE80),
        allowBorder: Color(0x594ADE80),
        askFg: Color(0xFFFBBF24),
        askBg: Color(0x26FBBF24),
        askBorder: Color(0x61FBBF24),
        denyFg: Color(0xFFF87171),
        denyBg: Color(0x24F87171),
        denyBorder: Color(0x59F87171),
        infoFg: Color(0xFF60A5FA),
        infoBg: Color(0x2660A5FA),
      );
    }
    return const AccessPalette._(
      isDark: false,
      allowFg: Color(0xFF15803D),
      allowBg: Color(0xFFDCFCE7),
      allowBorder: Color(0xFF86EFAC),
      askFg: Color(0xFFB45309),
      askBg: Color(0xFFFEF3C7),
      askBorder: Color(0xFFFCD34D),
      denyFg: Color(0xFFDC2626),
      denyBg: Color(0xFFFEE2E2),
      denyBorder: Color(0xFFFCA5A5),
      infoFg: Color(0xFF2563EB),
      infoBg: Color(0xFFDBEAFE),
    );
  }

  final bool isDark;
  final Color allowFg;
  final Color allowBg;
  final Color allowBorder;
  final Color askFg;
  final Color askBg;
  final Color askBorder;
  final Color denyFg;
  final Color denyBg;
  final Color denyBorder;
  final Color infoFg;
  final Color infoBg;

  (Color fg, Color bg, Color border) colorsFor(AccessLevel level) => switch (level) {
    AccessLevel.allow => (allowFg, allowBg, allowBorder),
    AccessLevel.ask => (askFg, askBg, askBorder),
    AccessLevel.deny => (denyFg, denyBg, denyBorder),
  };

  /// Colours for the role with this key; custom roles share one.
  static (Color fg, Color bg) roleBadge(String roleKey, bool isDark) {
    final (Color light, Color dark) = switch (roleKey.toLowerCase()) {
      'admin' => (const Color(0xFF4527A0), const Color(0xFFB39DDB)),
      'manager' => (const Color(0xFF283593), const Color(0xFF9FA8DA)),
      'cashier' => (const Color(0xFF0D47A1), const Color(0xFF90CAF9)),
      'waiter' => (const Color(0xFF00695C), const Color(0xFF80CBC4)),
      'kitchen' => (const Color(0xFF8A3000), const Color(0xFFFFCC80)),
      _ => (const Color(0xFF6D28D9), const Color(0xFFC4B5FD)),
    };
    return isDark
        ? (dark, dark.withValues(alpha: 0.16))
        : (light, light.withValues(alpha: 0.11));
  }
}

enum AccessScreenStatus { full, partial, off }

class AccessScreenStats {
  const AccessScreenStats({
    required this.allow,
    required this.ask,
    required this.total,
    required this.viewOpen,
  });

  factory AccessScreenStats.compute(
    AccessScreen screen,
    AccessLevel Function(String key) levelOf,
  ) {
    var allow = 0;
    var ask = 0;
    for (final a in screen.actions) {
      final l = levelOf(a.key);
      if (l == AccessLevel.allow) {
        allow++;
      } else if (l == AccessLevel.ask) {
        ask++;
      }
    }
    return AccessScreenStats(
      allow: allow,
      ask: ask,
      total: screen.actions.length,
      viewOpen: levelOf(screen.viewKey) != AccessLevel.deny,
    );
  }

  final int allow;
  final int ask;
  final int total;
  final bool viewOpen;

  int get active => allow + ask;

  AccessScreenStatus get status {
    if (active == 0) return AccessScreenStatus.off;
    if (allow == total && ask == 0) return AccessScreenStatus.full;
    return AccessScreenStatus.partial;
  }

  String get badgeText {
    if (active == 0) return 'OFF';
    if (ask > 0) return '$allow·${ask}A';
    return '$allow/$total';
  }
}

class AccessActionRowItem {
  const AccessActionRowItem({
    required this.screen,
    required this.action,
    required this.isView,
  });

  final AccessScreen screen;
  final AccessAction action;
  final bool isView;
}

enum AccessBannerTone { info, warning, lock }

/// Compact status banner with optional trailing action button.
class AccessBanner extends StatelessWidget {
  const AccessBanner({
    super.key,
    required this.text,
    this.tone = AccessBannerTone.info,
    this.actionLabel,
    this.onAction,
  });

  final String text;
  final AccessBannerTone tone;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);
    final (Color fg, Color bg, Color border, IconData icon) = switch (tone) {
      AccessBannerTone.warning => (
        p.askFg,
        p.askBg,
        p.askBorder,
        Icons.warning_amber_rounded,
      ),
      AccessBannerTone.lock => (
        t.muted,
        t.subtle,
        t.border,
        Icons.lock_outline_rounded,
      ),
      AccessBannerTone.info => (
        t.text,
        t.selectedTint,
        t.border,
        Icons.info_outline_rounded,
      ),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: fg),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              text,
              style: GoogleFonts.inter(
                fontSize: 12,
                fontWeight: FontWeight.w500,
                color: fg,
              ),
            ),
          ),
          if (actionLabel != null && onAction != null) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              onPressed: onAction,
              style: OutlinedButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                side: BorderSide(color: border),
                backgroundColor: t.surface,
                foregroundColor: fg,
                textStyle: GoogleFonts.inter(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              child: Text(actionLabel!),
            ),
          ],
        ],
      ),
    );
  }
}

/// Compact pill-shaped segmented selector built with [ChoiceChip]s.
class AccessSegmentedControl extends StatelessWidget {
  const AccessSegmentedControl({
    super.key,
    required this.selected,
    required this.canAsk,
    required this.followsRole,
    required this.onChanged,
  });

  /// Current choice (`null` means "follow role" when [followsRole] is true).
  final AccessLevel? selected;
  final bool canAsk;
  final bool followsRole;
  final ValueChanged<AccessLevel?>? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);

    Widget buildChip(AccessLevel? value, String label) {
      final isSelected = selected == value;
      final Color activeBg;
      final Color activeFg;
      if (value == null) {
        activeBg = t.surface;
        activeFg = t.text;
      } else {
        final (fg, bg, _) = p.colorsFor(value);
        activeBg = bg;
        activeFg = fg;
      }
      return ChoiceChip(
        label: Text(label),
        selected: isSelected,
        showCheckmark: false,
        visualDensity: const VisualDensity(horizontal: -3, vertical: -3),
        materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        labelPadding: const EdgeInsets.symmetric(horizontal: 2),
        backgroundColor: Colors.transparent,
        disabledColor: Colors.transparent,
        selectedColor: activeBg,
        side: BorderSide(
          color: isSelected && value == null
              ? t.border
              : Colors.transparent,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(999)),
        labelStyle: GoogleFonts.inter(
          fontSize: 11.5,
          fontWeight: isSelected ? FontWeight.w700 : FontWeight.w600,
          color: onChanged == null
              ? t.muted.withValues(alpha: 0.7)
              : isSelected
              ? activeFg
              : t.muted,
        ),
        onSelected: onChanged == null ? null : (_) => onChanged!(value),
      );
    }

    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: t.border),
      ),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          if (followsRole) buildChip(null, 'Role'),
          buildChip(AccessLevel.allow, AccessLevel.allow.label),
          if (canAsk) buildChip(AccessLevel.ask, AccessLevel.ask.label),
          buildChip(AccessLevel.deny, AccessLevel.deny.label),
        ],
      ),
    );
  }
}

/// Compact action table used in both Roles and User Access desktop panes.
class AccessActionTable extends StatelessWidget {
  const AccessActionTable({
    super.key,
    required this.items,
    required this.levelOf,
    required this.onChanged,
    this.ownOf,
    this.followsRole = false,
    this.showScreenBadge = false,
    this.compactCards = false,
    this.emptyMessage = 'No actions match this filter.',
  });

  final List<AccessActionRowItem> items;
  final AccessLevel Function(String key) levelOf;
  final void Function(String key, AccessLevel? level)? onChanged;
  final AccessLevel? Function(String key)? ownOf;
  final bool followsRole;
  final bool showScreenBadge;
  final bool compactCards;
  final String emptyMessage;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    if (items.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            emptyMessage,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
            textAlign: TextAlign.center,
          ),
        ),
      );
    }

    if (compactCards) {
      return ListView.separated(
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.all(10),
        itemCount: items.length,
        separatorBuilder: (_, _) => const SizedBox(height: 8),
        itemBuilder: (context, i) => _CompactActionCard(
          item: items[i],
          levelOf: levelOf,
          ownOf: ownOf,
          followsRole: followsRole,
          showScreenBadge: showScreenBadge,
          onChanged: onChanged,
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final showThirdCol = c.maxWidth >= 600;
        return Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
              decoration: BoxDecoration(
                color: t.subtle,
                border: Border(bottom: BorderSide(color: t.border)),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'ACTION',
                      style: adminLabelStyle(t).copyWith(fontSize: 10),
                    ),
                  ),
                  Text(
                    followsRole ? 'RULE (ROLE VS OVERRIDE)' : 'PERMISSION',
                    style: adminLabelStyle(t).copyWith(fontSize: 10),
                  ),
                  if (showThirdCol) ...[
                    const SizedBox(width: 12),
                    SizedBox(
                      width: 126,
                      child: Text(
                        'EFFECTIVE RESULT',
                        textAlign: TextAlign.end,
                        style: adminLabelStyle(t).copyWith(fontSize: 10),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: EdgeInsets.zero,
                itemCount: items.length,
                separatorBuilder: (_, _) => Divider(height: 1, color: t.border),
                itemBuilder: (context, i) => _DesktopActionRow(
                  item: items[i],
                  levelOf: levelOf,
                  ownOf: ownOf,
                  followsRole: followsRole,
                  showScreenBadge: showScreenBadge,
                  showThirdCol: showThirdCol,
                  onChanged: onChanged,
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

class _DesktopActionRow extends StatelessWidget {
  const _DesktopActionRow({
    required this.item,
    required this.levelOf,
    required this.ownOf,
    required this.followsRole,
    required this.showScreenBadge,
    required this.showThirdCol,
    required this.onChanged,
  });

  final AccessActionRowItem item;
  final AccessLevel Function(String key) levelOf;
  final AccessLevel? Function(String key)? ownOf;
  final bool followsRole;
  final bool showScreenBadge;
  final bool showThirdCol;
  final void Function(String key, AccessLevel? level)? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);
    final action = item.action;
    final own = followsRole ? ownOf?.call(action.key) : levelOf(action.key);
    final eff = levelOf(action.key);
    final isOverride = followsRole && own != null;
    final (effFg, effBg, _) = p.colorsFor(eff);

    final effectText = switch (eff) {
      AccessLevel.allow => item.isView ? 'Shown in menu' : 'Direct access',
      AccessLevel.ask => 'Prompts Manager PIN',
      AccessLevel.deny => item.isView ? 'Hidden from menu' : 'Blocked',
    };

    return Container(
      key: ValueKey('row-${action.key}'),
      color: isOverride ? t.selectedTint : Colors.transparent,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      child: Row(
        children: [
          Expanded(
            child: Wrap(
              spacing: 6,
              runSpacing: 3,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  action.label,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                Text(
                  action.key,
                  style: GoogleFonts.jetBrainsMono(fontSize: 10, color: t.muted),
                ),
                if (item.isView)
                  _MiniTag('SCREEN ENTRY', p.infoFg, p.infoBg),
                if (action.canAsk)
                  _MiniTag('SUPPORTS PIN', p.askFg, p.askBg),
                if (showScreenBadge)
                  _MiniTag(item.screen.name, t.muted, t.subtle),
                if (isOverride)
                  _MiniTag('USER OVERRIDE', t.accentText, t.accentTint),
                if (!showThirdCol)
                  _MiniTag(
                    followsRole ? '→ $effectText' : effectText,
                    effFg,
                    effBg,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          AccessSegmentedControl(
            selected: own,
            canAsk: action.canAsk,
            followsRole: followsRole,
            onChanged: onChanged == null ? null : (v) => onChanged!(action.key, v),
          ),
          if (showThirdCol) ...[
            const SizedBox(width: 10),
            SizedBox(
              width: 126,
              child: Align(
                alignment: Alignment.centerRight,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: effBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    followsRole ? '→ $effectText' : effectText,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: effFg,
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CompactActionCard extends StatelessWidget {
  const _CompactActionCard({
    required this.item,
    required this.levelOf,
    required this.ownOf,
    required this.followsRole,
    required this.showScreenBadge,
    required this.onChanged,
  });

  final AccessActionRowItem item;
  final AccessLevel Function(String key) levelOf;
  final AccessLevel? Function(String key)? ownOf;
  final bool followsRole;
  final bool showScreenBadge;
  final void Function(String key, AccessLevel? level)? onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);
    final action = item.action;
    final own = followsRole ? ownOf?.call(action.key) : levelOf(action.key);
    final eff = levelOf(action.key);
    final isOverride = followsRole && own != null;
    final (effFg, effBg, _) = p.colorsFor(eff);

    return Container(
      key: ValueKey('row-${action.key}'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: isOverride ? t.selectedTint : t.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  action.label,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: effBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  eff.label,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    color: effFg,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 4,
            children: [
              Text(
                action.key,
                style: GoogleFonts.jetBrainsMono(fontSize: 10.5, color: t.muted),
              ),
              if (item.isView) _MiniTag('SCREEN ENTRY', p.infoFg, p.infoBg),
              if (showScreenBadge) _MiniTag(item.screen.name, t.muted, t.subtle),
              if (isOverride) _MiniTag('OVERRIDE', t.accentText, t.accentTint),
            ],
          ),
          const SizedBox(height: 8),
          AccessSegmentedControl(
            selected: own,
            canAsk: action.canAsk,
            followsRole: followsRole,
            onChanged: onChanged == null ? null : (v) => onChanged!(action.key, v),
          ),
        ],
      ),
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag(this.label, this.fg, this.bg);
  final String label;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 9.5,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.3,
        color: fg,
      ),
    ),
  );
}

/// Live "What They See" simulator showing sidebar menu items & screen actions.
class AccessLivePreviewPanel extends StatefulWidget {
  const AccessLivePreviewPanel({
    super.key,
    required this.name,
    required this.access,
    required this.focusedScreen,
    this.embedInPane = true,
  });

  final String name;
  final Access access;
  final AccessScreen focusedScreen;
  final bool embedInPane;

  @override
  State<AccessLivePreviewPanel> createState() => _AccessLivePreviewPanelState();
}

class _AccessLivePreviewPanelState extends State<AccessLivePreviewPanel> {
  bool _showHidden = true;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);
    final visibleCount = kAccessScreens
        .where((s) => widget.access.can(s.viewKey))
        .length;

    final menuBody = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'SIDEBAR MENU',
                  style: adminLabelStyle(t).copyWith(fontSize: 10),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: () => setState(() => _showHidden = !_showHidden),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _showHidden
                            ? Icons.check_box_rounded
                            : Icons.check_box_outline_blank_rounded,
                        size: 14,
                        color: AdminTokens.primary,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        'Show hidden',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: LayoutBuilder(
            builder: (context, c) {
              final tileW = (c.maxWidth - 4) / 2;
              return Wrap(
                spacing: 4,
                runSpacing: 4,
                children: [
                  for (final s in kAccessScreens)
                    if (widget.access.can(s.viewKey) || _showHidden)
                      _menuTile(s, widget.access.can(s.viewKey), tileW, t, p),
                  SizedBox(
                    width: c.maxWidth,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 5,
                      ),
                      decoration: BoxDecoration(
                        color: t.selectedTint,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(color: t.border),
                      ),
                      child: Text(
                        'My Profile (always visible)',
                        textAlign: TextAlign.center,
                        style: GoogleFonts.inter(
                          fontSize: 10.5,
                          fontWeight: FontWeight.w600,
                          color: t.muted,
                        ),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
        const SizedBox(height: 10),
        Divider(height: 1, color: t.border),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  '${widget.focusedScreen.name.toUpperCase()} BUTTONS',
                  style: adminLabelStyle(t).copyWith(fontSize: 10),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'Effective',
                style: GoogleFonts.jetBrainsMono(fontSize: 10, color: t.muted),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            children: [
              for (final a in widget.focusedScreen.actions)
                _buttonPreviewRow(a, widget.access.level(a.key), t, p),
            ],
          ),
        ),
      ],
    );

    if (!widget.embedInPane) {
      return Card(child: menuBody);
    }

    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: t.border)),
          ),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'WHAT ${widget.name.toUpperCase()} SEES',
                  style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: t.subtle,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$visibleCount/${kAccessScreens.length} screens',
                  style: GoogleFonts.inter(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w700,
                    color: t.muted,
                  ),
                ),
              ),
            ],
          ),
        ),
        Expanded(child: SingleChildScrollView(child: menuBody)),
      ],
    );
  }

  Widget _menuTile(
    AccessScreen screen,
    bool allowed,
    double width,
    AdminTokens t,
    AccessPalette p,
  ) {
    final shortName = screen.name
        .replaceAll(' & Item Variant', '')
        .replaceAll('Categories & Sections', 'Categories');
    return SizedBox(
      width: width,
      child: Container(
        key: allowed ? ValueKey('menu-${screen.name}') : null,
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 5),
        decoration: BoxDecoration(
          color: allowed ? p.allowBg : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          border: Border.all(color: allowed ? p.allowBorder : t.border),
        ),
        child: Row(
          children: [
            Icon(
              allowed ? Icons.check_rounded : Icons.close_rounded,
              size: 12,
              color: allowed ? p.allowFg : t.muted.withValues(alpha: 0.5),
            ),
            const SizedBox(width: 4),
            Expanded(
              child: Text(
                shortName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: GoogleFonts.inter(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w600,
                  decoration: allowed ? null : TextDecoration.lineThrough,
                  color: allowed ? p.allowFg : t.muted.withValues(alpha: 0.55),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buttonPreviewRow(
    AccessAction action,
    AccessLevel level,
    AdminTokens t,
    AccessPalette p,
  ) {
    final (String text, Color color) = switch (level) {
      AccessLevel.allow => ('Button shown', p.allowFg),
      AccessLevel.ask => ('Asks Manager PIN', p.askFg),
      AccessLevel.deny => ('Hidden', t.muted.withValues(alpha: 0.6)),
    };
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 4.5),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border.withValues(alpha: 0.6))),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              action.label,
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w500,
                color: level == AccessLevel.deny
                    ? t.muted.withValues(alpha: 0.65)
                    : t.text,
              ),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            text,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

/// [sourceKey] is the role to copy switches from; null starts with no access.
typedef NewRoleResult = ({String name, String? sourceKey, String note});

class NewRoleDialog extends StatefulWidget {
  const NewRoleDialog({
    super.key,
    required this.roles,
    required this.initialSourceKey,
    this.startWithCopy = false,
  });

  final List<AccessRole> roles;
  final String initialSourceKey;
  final bool startWithCopy;

  @override
  State<NewRoleDialog> createState() => _NewRoleDialogState();
}

class _NewRoleDialogState extends State<NewRoleDialog> {
  final _name = TextEditingController();
  final _note = TextEditingController();
  late String _sourceKey;
  late bool _copy;

  @override
  void initState() {
    super.initState();
    _sourceKey = widget.initialSourceKey;
    _copy = widget.startWithCopy;
  }

  @override
  void dispose() {
    _name.dispose();
    _note.dispose();
    super.dispose();
  }

  void _submit() {
    final name = _name.text.trim();
    if (name.isEmpty) return;
    Navigator.of(context).pop<NewRoleResult>((
      name: name,
      sourceKey: _copy ? _sourceKey : null,
      note: _note.text.trim(),
    ));
  }

  Widget _startOption(
    AdminTokens t, {
    required bool copy,
    required String title,
    required String detail,
  }) {
    final selected = _copy == copy;
    return Semantics(
      inMutuallyExclusiveGroup: true,
      checked: selected,
      child: InkWell(
        key: ValueKey(copy ? 'start-copy' : 'start-blank'),
        borderRadius: BorderRadius.circular(11),
        onTap: () => setState(() => _copy = copy),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? t.selectedTint : t.surface,
            borderRadius: BorderRadius.circular(11),
            border: Border.all(
              color: selected ? AdminTokens.primary : t.inputBorder,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_off_rounded,
                size: 18,
                color: selected ? AdminTokens.primary : t.muted,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: t.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AlertDialog(
      title: Text('Create new role', style: adminHeadingStyle(t, size: 18)),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 390,
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AdminField(
              label: 'Role name',
              compact: true,
              child: TextFormField(
                key: const ValueKey('role-name'),
                controller: _name,
                autofocus: true,
                maxLength: 40,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                textInputAction: TextInputAction.next,
                onFieldSubmitted: (_) => _submit(),
                style: GoogleFonts.inter(
                  fontSize: 13.5,
                  fontWeight: FontWeight.w500,
                  color: t.text,
                ),
                decoration: adminInputDecoration(
                  t,
                  hint: 'e.g. Floor Captain, Shift Supervisor',
                  compact: true,
                ),
              ),
            ),
            const SizedBox(height: 12),
            AdminTextField(
              label: 'Short description (optional)',
              controller: _note,
              hint: 'e.g. Senior waiter with discount & reprint access',
              maxLength: 60,
            ),
            const SizedBox(height: 12),
            AdminField(
              label: 'Start with',
              child: Column(
                children: [
                  _startOption(
                    t,
                    copy: false,
                    title: 'No access',
                    detail: 'Everything is No. You turn on what is needed.',
                  ),
                  const SizedBox(height: 6),
                  _startOption(
                    t,
                    copy: true,
                    title: 'Copy switches from a role',
                    detail: 'Copied once. The two roles are not linked.',
                  ),
                  if (_copy) ...[
                    const SizedBox(height: 6),
                    DropdownButtonFormField<String>(
                      initialValue: _sourceKey,
                      isExpanded: true,
                      decoration: adminInputDecoration(t, compact: true),
                      items: [
                        for (final r in widget.roles)
                          DropdownMenuItem(
                            value: r.key,
                            child: Text(
                              r.note.isEmpty ? r.name : '${r.name} (${r.note})',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                      ],
                      onChanged: (v) {
                        if (v != null) setState(() => _sourceKey = v);
                      },
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Create role')),
      ],
    );
  }
}
