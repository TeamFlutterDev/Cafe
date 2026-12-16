/// Look of the main-system counter screens, copied from the locked preview
/// `counter_order_flow_preview.html`.
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../sync/sync_widgets.dart';

import 'tables_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class CounterStyle {
  CounterStyle(BuildContext context) : base = TablesStyle(context);

  final TablesStyle base;

  bool get dark => base.dark;
  static const brand = TablesStyle.brand;

  Color get bg => base.bg;
  Color get surface => base.panel;
  Color get soft => base.soft;
  Color get border => base.line;
  Color get borderStrong =>
      dark ? const Color(0xFF474039) : const Color(0xFFD9CFC2);
  Color get ink => base.ink;
  Color get muted => base.mute;
  Color get subtle => const Color(0xFFA8A29E);
  Color get brandSoft => base.brandSoft;
  Color get brandInk =>
      dark ? const Color(0xFFFDBA74) : const Color(0xFF9A3412);
  Color get tint => dark ? const Color(0xFF28201A) : const Color(0xFFFFF8F0);
  Color get busyBorder =>
      dark ? const Color(0xFF6B3A1F) : const Color(0xFFFBD5BA);
  Color get printedBg =>
      dark ? const Color(0xFF2B2410) : const Color(0xFFFFFBEB);
  Color get printedBorder => const Color(0xFFFCD34D);
  Color get success => base.free;
  Color get successBg =>
      dark ? const Color(0xFF12351F) : const Color(0xFFDCFCE7);
  Color get warning => const Color(0xFFD97706);
  Color get warningBg =>
      dark ? const Color(0xFF3A2C0A) : const Color(0xFFFEF3C7);
  Color get info => dark ? const Color(0xFF93C5FD) : const Color(0xFF2563EB);
  Color get infoBg => dark ? const Color(0xFF16294D) : const Color(0xFFDBEAFE);
  Color get danger => base.occupied;
  Color get paper => dark ? const Color(0xFF26221E) : const Color(0xFFFFFCF7);
  Color get paperEdge =>
      dark ? const Color(0xFF474039) : const Color(0xFFE8E0D4);

  TextStyle body(
    double size, {
    FontWeight weight = FontWeight.w500,
    Color? color,
  }) => GoogleFonts.inter(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
  );

  TextStyle head(double size, {Color? color}) => GoogleFonts.spaceGrotesk(
    fontSize: size,
    fontWeight: FontWeight.w700,
    letterSpacing: -0.3,
    color: color ?? ink,
  );

  TextStyle mono(
    double size, {
    FontWeight weight = FontWeight.w600,
    Color? color,
  }) => GoogleFonts.jetBrainsMono(
    fontSize: size,
    fontWeight: weight,
    color: color ?? ink,
  );
}

/// A keyboard key label (`Esc`, `Enter`).
class KeyCap extends StatelessWidget {
  const KeyCap(this.label, {super.key, this.onColor = false});

  final String label;

  /// Drawn on a coloured button.
  final bool onColor;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final line = onColor ? Colors.white54 : s.borderStrong;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: onColor ? Colors.transparent : s.surface,
        borderRadius: BorderRadius.circular(5),
        border: Border.all(color: line),
      ),
      child: Text(
        label,
        style: s.mono(11, color: onColor ? Colors.white : s.muted),
      ),
    );
  }
}

class CounterBadge extends StatelessWidget {
  const CounterBadge(
    this.label, {
    super.key,
    required this.background,
    required this.color,
  });

  final String label;
  final Color background;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: CounterStyle(
        context,
      ).body(12, weight: FontWeight.w700, color: color),
    ),
  );
}

/// The preview's chip: dark when selected.
class CounterChip extends StatelessWidget {
  const CounterChip({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.leading,
    this.count,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;
  final Widget? leading;
  final int? count;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final fg = selected ? s.surface : s.ink;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? s.ink : s.surface,
        shape: StadiumBorder(
          side: BorderSide(color: selected ? s.ink : s.border, width: 1.5),
        ),
        child: InkWell(
          customBorder: const StadiumBorder(),
          // Chips are clicked with the mouse; typing stays where it was.
          canRequestFocus: false,
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 7),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 7)],
                MoneyText(
                  label,
                  style: s.body(13, weight: FontWeight.w600, color: fg),
                ),
                if (count != null) ...[
                  const SizedBox(width: 7),
                  Text(
                    '$count',
                    style: s.body(11, color: fg.withValues(alpha: 0.7)),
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

class WaiterDot extends StatelessWidget {
  const WaiterDot(this.color, {super.key, this.hollow = false});
  final Color color;
  final bool hollow;

  @override
  Widget build(BuildContext context) => Container(
    width: 9,
    height: 9,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      color: hollow ? Colors.transparent : color,
      border: hollow
          ? Border.all(color: const Color(0xFFA8A29E), width: 1.5)
          : null,
    ),
  );
}

/// "R · Tables · Main system ........ Logged in: name"
class CounterAppBar extends StatelessWidget {
  const CounterAppBar({
    super.key,
    required this.userName,
    this.onRefresh,
    this.trailing,
  });

  final String userName;
  final VoidCallback? onRefresh;

  /// Shown on the right, before the connection status (e.g. the menu-timing
  /// switcher).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final s = CounterStyle(context);
    final initial = userName.trim().isEmpty
        ? '?'
        : userName.trim()[0].toUpperCase();
    return Container(
      height: 58,
      padding: const EdgeInsets.symmetric(horizontal: 18),
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(bottom: BorderSide(color: s.border)),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: CounterStyle.brand,
              borderRadius: BorderRadius.circular(9),
            ),
            child: Text('R', style: s.head(15, color: Colors.white)),
          ),
          const SizedBox(width: 14),
          Text('Tables', style: s.head(17)),
          const SizedBox(width: 14),
          CounterBadge(
            'Main system',
            background: s.brandSoft,
            color: s.brandInk,
          ),
          const Spacer(),
          if (trailing != null) ...[trailing!, const SizedBox(width: 12)],
          const LocalSyncStatusChip(margin: EdgeInsets.only(right: 8)),
          if (onRefresh != null)
            IconButton(
              onPressed: onRefresh,
              tooltip: 'Refresh',
              icon: Icon(Icons.refresh_rounded, size: 19, color: s.muted),
            ),
          const SizedBox(width: 8),
          Text('Logged in:', style: s.body(13, color: s.muted)),
          const SizedBox(width: 6),
          Text(userName, style: s.body(13, weight: FontWeight.w700)),
          const SizedBox(width: 10),
          CircleAvatar(
            radius: 15,
            backgroundColor: const Color(0xFF57534E),
            child: Text(initial, style: s.head(12, color: Colors.white)),
          ),
        ],
      ),
    );
  }
}
