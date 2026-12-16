/// Colours, type and building blocks of the Dashboard, taken from
/// `dashboard_preview.html`.
library;

import 'dart:ui' show PointerDeviceKind;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cafe/core/widgets/money_text.dart';

class DashColors {
  const DashColors({
    required this.dark,
    required this.bg,
    required this.panel,
    required this.card,
    required this.floor,
    required this.soft,
    required this.line,
    required this.lip,
    required this.ink,
    required this.ink2,
    required this.mute,
    required this.brand,
    required this.brandSoft,
    required this.free,
    required this.occ,
    required this.late,
    required this.warn,
    required this.info,
    required this.purple,
  });

  final bool dark;
  final Color bg, panel, card, floor, soft, line, lip, ink, ink2, mute;
  final Color brand, brandSoft, free, occ, late, warn, info, purple;

  /// The tinted background behind a status colour.
  Color tint(Color c) =>
      Color.alphaBlend(c.withValues(alpha: dark ? .16 : .10), card);

  static const light = DashColors(
    dark: false,
    bg: Color(0xFFECE6DC),
    panel: Color(0xFFFAF8F4),
    card: Color(0xFFFFFFFF),
    floor: Color(0xFFF3EFE7),
    soft: Color(0xFFEFEAE1),
    line: Color(0xFFE0D8CC),
    lip: Color(0xFFC6BCB0),
    ink: Color(0xFF1A1715),
    ink2: Color(0xFF4A443E),
    mute: Color(0xFF7A7168),
    brand: Color(0xFFEA580C),
    brandSoft: Color(0xFFFFF1E6),
    free: Color(0xFF16A34A),
    occ: Color(0xFFE0533C),
    late: Color(0xFFDC2626),
    warn: Color(0xFFD97706),
    info: Color(0xFF2563EB),
    purple: Color(0xFF7C3AED),
  );

  static const night = DashColors(
    dark: true,
    bg: Color(0xFF0E0C0B),
    panel: Color(0xFF171412),
    card: Color(0xFF201C19),
    floor: Color(0xFF14110F),
    soft: Color(0xFF28231F),
    line: Color(0xFF352E28),
    lip: Color(0xFF060504),
    ink: Color(0xFFF7F3ED),
    ink2: Color(0xFFD4CCC2),
    mute: Color(0xFF978E84),
    brand: Color(0xFFF97316),
    brandSoft: Color(0xFF3A2314),
    free: Color(0xFF22C55E),
    occ: Color(0xFFF87171),
    late: Color(0xFFEF4444),
    warn: Color(0xFFF59E0B),
    info: Color(0xFF60A5FA),
    purple: Color(0xFFA78BFA),
  );
}

class DashTheme extends InheritedWidget {
  const DashTheme({super.key, required this.colors, required super.child});

  final DashColors colors;

  static DashColors of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<DashTheme>()!.colors;

  @override
  bool updateShouldNotify(DashTheme old) => old.colors != colors;
}

extension DashContext on BuildContext {
  DashColors get dash => DashTheme.of(this);
}

TextStyle sans(
  double size,
  Color color, [
  FontWeight weight = FontWeight.w700,
]) => GoogleFonts.inter(
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: 1.25,
);

TextStyle mono(
  double size,
  Color color, [
  FontWeight weight = FontWeight.w700,
]) => GoogleFonts.jetBrainsMono(
  fontSize: size,
  color: color,
  fontWeight: weight,
  height: 1.25,
);

TextStyle head(double size, Color color) => GoogleFonts.spaceGrotesk(
  fontSize: size,
  color: color,
  fontWeight: FontWeight.w700,
  letterSpacing: -.3,
  height: 1.25,
);

/// A card with the preview's raised bottom edge.
class Raised extends StatelessWidget {
  const Raised({
    super.key,
    required this.child,
    this.radius = 14,
    this.lip = 4,
    this.lipColor,
    this.color,
    this.border,
    this.padding = EdgeInsets.zero,
  });

  final Widget child;
  final double radius;
  final double lip;
  final Color? lipColor;
  final Color? color;
  final Color? border;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    return Container(
      decoration: BoxDecoration(
        color: lipColor ?? c.lip,
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: c.dark ? .45 : .08),
            blurRadius: 18,
            offset: const Offset(0, 8),
            spreadRadius: -6,
          ),
        ],
      ),
      padding: EdgeInsets.only(bottom: lip),
      child: Container(
        clipBehavior: Clip.antiAlias,
        padding: padding,
        decoration: BoxDecoration(
          color: color ?? c.card,
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: border ?? c.line),
        ),
        child: child,
      ),
    );
  }
}

class Pill extends StatelessWidget {
  const Pill(this.text, this.color, {super.key, this.size = 10.5});

  final String text;
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
    decoration: BoxDecoration(
      color: context.dash.tint(color),
      borderRadius: BorderRadius.circular(99),
    ),
    child: MoneyText(text, style: sans(size, color, FontWeight.w800)),
  );
}

class Dot extends StatelessWidget {
  const Dot(this.color, {super.key, this.size = 7.5});
  final Color color;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
  );
}

/// A rounded filter chip (`.tab-3d`).
class Chip3d extends StatelessWidget {
  const Chip3d({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
    this.brand = false,
    this.swatch,
  });

  final String label;
  final bool selected;
  final bool brand;
  final Color? swatch;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    final bg = !selected ? c.card : (brand ? c.brand : c.ink);
    final fg = !selected ? c.ink2 : (brand ? Colors.white : c.card);
    return Material(
      color: bg,
      shape: StadiumBorder(side: BorderSide(color: selected ? bg : c.lip)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (swatch != null) ...[Dot(swatch!), const SizedBox(width: 5)],
              MoneyText(label, style: sans(11.5, fg)),
            ],
          ),
        ),
      ),
    );
  }
}

/// Segmented S / M / L style switch.
class Segments<T> extends StatelessWidget {
  const Segments({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final Map<T, String> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: c.soft,
        border: Border.all(color: c.line),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final e in options.entries)
            GestureDetector(
              onTap: () => onChanged(e.key),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: e.key == value ? c.card : Colors.transparent,
                  borderRadius: BorderRadius.circular(6),
                ),
                child: MoneyText(
                  e.value,
                  style: sans(
                    11,
                    e.key == value ? c.brand : c.mute,
                    FontWeight.w800,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// A panel with the preview's gradient header and optional toolbar.
class DashPanel extends StatelessWidget {
  const DashPanel({
    super.key,
    required this.title,
    required this.child,
    this.pills = const [],
    this.trailing,
    this.toolbar,
    this.fill = false,
  });

  final String title;
  final List<Widget> pills;
  final Widget? trailing;
  final Widget? toolbar;
  final Widget child;

  /// The body takes the remaining height (side lists).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    Widget bar(Widget w, Color color, EdgeInsets padding) => Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: w,
    );
    return Raised(
      radius: 18,
      lip: 5,
      color: c.panel,
      child: Column(
        mainAxisSize: fill ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          bar(
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 10,
              runSpacing: 8,
              children: [
                Wrap(
                  spacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(title, style: head(15, c.ink)),
                    ...pills,
                  ],
                ),
                ?trailing,
              ],
            ),
            c.card,
            const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          ),
          if (toolbar != null)
            bar(
              toolbar!,
              c.soft,
              const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            ),
          if (fill) Expanded(child: child) else child,
        ],
      ),
    );
  }
}

class EmptyNote extends StatelessWidget {
  const EmptyNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(20),
    child: Center(
      child: Text(text, style: sans(12, context.dash.mute, FontWeight.w500)),
    ),
  );
}

/// Sideways scroller with a visible bar that a mouse can drag.
class HScroll extends StatefulWidget {
  const HScroll({super.key, required this.child});
  final Widget child;

  @override
  State<HScroll> createState() => _HScrollState();
}

class _HScrollState extends State<HScroll> {
  final _controller = ScrollController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => ScrollConfiguration(
    behavior: ScrollConfiguration.of(context).copyWith(
      scrollbars: false,
      dragDevices: PointerDeviceKind.values.toSet(),
    ),
    child: Scrollbar(
      controller: _controller,
      thumbVisibility: true,
      thickness: 8,
      radius: const Radius.circular(99),
      child: SingleChildScrollView(
        controller: _controller,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.only(top: 3, bottom: 12),
        child: widget.child,
      ),
    ),
  );
}

/// Items in two rows that scroll sideways together.
class TwoRowStrip extends StatelessWidget {
  const TwoRowStrip({super.key, required this.width, required this.children});

  final double width;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => HScroll(
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < children.length; i += 2)
          Padding(
            padding: const EdgeInsets.only(right: 10),
            child: SizedBox(
              width: width,
              child: Column(
                spacing: 10,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: children.sublist(
                  i,
                  i + 2 > children.length ? i + 1 : i + 2,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
