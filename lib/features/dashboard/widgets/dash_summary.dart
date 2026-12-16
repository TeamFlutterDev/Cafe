/// Top bar, summary cards, payment split, low stock, top movers, status strip.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/dashboard.dart';
import '../../reports/widgets/bills_style.dart' show formatInr;
import '../dash_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

class DashTopBar extends StatelessWidget {
  const DashTopBar({
    super.key,
    required this.name,
    required this.search,
    required this.searchFocus,
    required this.onSearch,
    required this.onTheme,
    required this.onRefresh,
    this.onAssign,
  });

  final String name;
  final TextEditingController search;
  final FocusNode searchFocus;
  final ValueChanged<String> onSearch;
  final VoidCallback onTheme;
  final VoidCallback onRefresh;
  final VoidCallback? onAssign;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    Widget button(Widget child, String tip, VoidCallback onTap) => Tooltip(
      message: tip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(
          width: 34,
          child: Raised(
            radius: 10,
            lip: 3.5,
            child: SizedBox(height: 28, child: Center(child: child)),
          ),
        ),
      ),
    );

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: c.panel,
        border: Border(bottom: BorderSide(color: c.line)),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 12,
        runSpacing: 8,
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Row(
              mainAxisSize: MainAxisSize.min,
              spacing: 11,
              children: [
                Container(
                  width: 35,
                  height: 35,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: c.brand,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    name.isEmpty ? 'C' : name.characters.first.toUpperCase(),
                    style: head(16, Colors.white),
                  ),
                ),
                Text(name, style: head(17, c.ink)),
                Pill('● LIVE', c.free),
                const _Clock(),
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: 210,
                height: 34,
                child: TextField(
                  controller: search,
                  focusNode: searchFocus,
                  onChanged: onSearch,
                  style: sans(12, c.ink, FontWeight.w500),
                  decoration: InputDecoration(
                    filled: true,
                    fillColor: c.card,
                    hintText: 'Table / KOT / Bill   /',
                    hintStyle: sans(12, c.mute, FontWeight.w500),
                    prefixIcon: Icon(Icons.search, size: 15, color: c.mute),
                    contentPadding: EdgeInsets.zero,
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: c.line),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: c.brand),
                    ),
                  ),
                ),
              ),
              button(
                Icon(
                  c.dark ? Icons.light_mode : Icons.dark_mode,
                  size: 15,
                  color: c.ink,
                ),
                'Light / Dark',
                onTheme,
              ),
              button(
                Icon(Icons.refresh, size: 16, color: c.ink),
                'Refresh',
                onRefresh,
              ),
              if (onAssign != null)
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.brand,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: onAssign,
                  child: Text(
                    '⇄ Assign / Transfer Waiter',
                    style: sans(12, Colors.white),
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

class _Clock extends StatefulWidget {
  const _Clock();
  @override
  State<_Clock> createState() => _ClockState();
}

class _ClockState extends State<_Clock> {
  late final Timer _tick;

  @override
  void initState() {
    super.initState();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) => setState(() {}));
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Text(
    DateFormat('HH:mm:ss').format(DateTime.now()),
    style: mono(12, context.dash.mute),
  );
}

typedef Kpi = ({String label, String value, Widget below, Widget? side});

/// 5 / 3 / 2 columns, like the preview.
class DashKpis extends StatelessWidget {
  const DashKpis({super.key, required this.cards});
  final List<Kpi> cards;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    return LayoutBuilder(
      builder: (context, box) {
        final columns = math.min(
          cards.length,
          box.maxWidth > 1215 ? 5 : (box.maxWidth > 660 ? 3 : 2),
        );
        const gap = 13.0;
        final width =
            (box.maxWidth - gap * (columns - 1)) / math.max(1, columns);
        return Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final k in cards)
              SizedBox(
                width: width,
                height: 108,
                child: Raised(
                  radius: 16,
                  lip: 4.5,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 15,
                    vertical: 10,
                  ),
                  child: Row(
                    spacing: 10,
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          spacing: 5,
                          children: [
                            Text(
                              k.label.toUpperCase(),
                              style: sans(10.5, c.mute, FontWeight.w800),
                            ),
                            FittedBox(
                              child: MoneyText(
                                k.value,
                                style: mono(22, c.ink, FontWeight.w800),
                              ),
                            ),
                            SizedBox(
                              height: 18,
                              child: FittedBox(
                                fit: BoxFit.scaleDown,
                                child: k.below,
                              ),
                            ),
                          ],
                        ),
                      ),
                      ?k.side,
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class Donut extends StatelessWidget {
  const Donut(this.value, {super.key});
  final double value;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    return SizedBox(
      width: 48,
      height: 48,
      child: Stack(
        alignment: Alignment.center,
        children: [
          SizedBox.square(
            dimension: 42,
            child: CircularProgressIndicator(
              value: value,
              strokeWidth: 5.5,
              backgroundColor: c.line,
              color: c.brand,
            ),
          ),
          Text(
            '${(value * 100).round()}%',
            style: mono(10.5, c.ink, FontWeight.w800),
          ),
        ],
      ),
    );
  }
}

Color payColor(DashColors c, String mode) => switch (mode) {
  'upi' => c.info,
  'cash' => c.free,
  _ => c.purple,
};

/// The coloured bar showing how sales split by payment mode.
class SplitBar extends StatelessWidget {
  const SplitBar({
    super.key,
    required this.summary,
    this.height = 8.5,
    this.width,
  });

  final DashSummary summary;
  final double height;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    return Container(
      width: width,
      height: height,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.soft,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        spacing: 2,
        children: [
          for (final mode in summary.payments.keys)
            if (summary.share(mode) > 0)
              Expanded(
                flex: math.max(1, (summary.share(mode) * 1000).round()),
                child: ColoredBox(
                  color: payColor(c, mode),
                  child: const SizedBox.expand(),
                ),
              ),
        ],
      ),
    );
  }
}

typedef StockLine = ({String name, String left, double level, bool out});

class DashOps extends StatelessWidget {
  const DashOps({
    super.key,
    required this.summary,
    required this.till,
    required this.lowStock,
    required this.lowStockCount,
    required this.connected,
    required this.waiting,
  });

  /// Null when the user may not see money.
  final DashSummary? summary;
  final double? till;
  final List<StockLine> lowStock;
  final int lowStockCount;
  final bool connected;
  final int waiting;

  @override
  Widget build(BuildContext context) {
    final c = context.dash;
    Widget card(List<Widget> children) => Raised(
      radius: 16,
      lip: 4.5,
      color: c.panel,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 9,
        children: children,
      ),
    );
    Widget title(String text, Widget trailing) => Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(child: Text(text, style: head(13.5, c.ink))),
        trailing,
      ],
    );
    Widget bar(String name, String value, double level, Color color) => Column(
      spacing: 4,
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Flexible(
              child: Text(
                name,
                overflow: TextOverflow.ellipsis,
                style: sans(11.5, c.ink),
              ),
            ),
            MoneyText(value, style: mono(11.5, color)),
          ],
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: level.clamp(0, 1),
            minHeight: 8,
            color: color,
            backgroundColor: c.soft,
          ),
        ),
      ],
    );

    final s = summary;
    final modes = {'upi', 'cash', 'card', ...?s?.payments.keys};
    final best = s == null || s.topItems.isEmpty ? 1.0 : s.topItems.first.qty;
    final stock = card([
      title('Low Stock', Pill('$lowStockCount', c.late)),
      for (final l in lowStock)
        bar(l.name, l.left, l.level, l.out ? c.late : c.warn),
      if (lowStock.isEmpty) const EmptyNote('All stocked'),
    ]);
    final movers = card([
      title('Top Movers', Pill('Today', c.brand)),
      for (final t in s?.topItems ?? const <DashTopItem>[])
        bar(
          t.name,
          t.qty.toStringAsFixed(0),
          best == 0 ? 0 : t.qty / best,
          c.brand,
        ),
      if (s?.topItems.isEmpty ?? true) const EmptyNote('No sales yet'),
    ]);

    return Column(
      spacing: 12,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (s != null)
          card([
            title(
              'Payment Split & Till',
              MoneyText(
                till == null ? 'Till closed' : 'Till ${formatInr(till!)}',
                style: mono(13, c.free, FontWeight.w800),
              ),
            ),
            SplitBar(summary: s, height: 11),
            Row(
              spacing: 8,
              children: [
                for (final mode in modes)
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 7,
                      ),
                      decoration: BoxDecoration(
                        color: c.soft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '● ${mode.toUpperCase()} ${(s.share(mode) * 100).round()}%',
                            maxLines: 1,
                            style: sans(10, payColor(c, mode), FontWeight.w800),
                          ),
                          FittedBox(
                            child: MoneyText(
                              formatInr(s.payments[mode] ?? 0),
                              style: mono(13, c.ink, FontWeight.w800),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ]),
        LayoutBuilder(
          builder: (context, box) => box.maxWidth < 360
              ? Column(
                  spacing: 11,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [stock, movers],
                )
              : Row(
                  spacing: 11,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(child: stock),
                    Expanded(child: movers),
                  ],
                ),
        ),
        Raised(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          color: c.panel,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                spacing: 6,
                children: [
                  Dot(connected ? c.free : c.late),
                  Text(
                    connected ? 'Server connected' : 'Server not reached',
                    style: sans(11.5, c.ink),
                  ),
                ],
              ),
              Pill(
                waiting > 0 ? '$waiting waiting to sync' : 'Sync OK',
                waiting > 0 ? c.warn : c.free,
              ),
            ],
          ),
        ),
      ],
    );
  }
}
