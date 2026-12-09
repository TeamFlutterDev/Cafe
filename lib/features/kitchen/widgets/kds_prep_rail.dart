import 'package:flutter/material.dart';
import '../../../models/models.dart';
import 'kds_style.dart';

/// Aggregated dish entry in the All-Day Prep queue.
class PrepDishSummary {
  PrepDishSummary({required this.name});

  final String name;
  int totalQty = 0;
  final Set<String> kotIds = {};
}

/// Computes sorted active dish totals across queued and cooking KOTs.
List<PrepDishSummary> aggregateActivePrep(List<KotMaster> kots) {
  final map = <String, PrepDishSummary>{};
  for (final kot in kots) {
    // Cancel slips tell the kitchen to STOP — they are not work to prepare.
    if (kot.status == KotStatus.done ||
        kot.status == KotStatus.cancelled ||
        kot.isCancel) {
      continue;
    }
    for (final item in kot.items) {
      if (item.status == KotItemStatus.done ||
          item.status == KotItemStatus.voided) {
        continue;
      }
      final name = item.itemNameSnapshot.trim();
      if (name.isEmpty) continue;
      final entry = map.putIfAbsent(name, () => PrepDishSummary(name: name));
      entry.totalQty += item.qty;
      entry.kotIds.add(kot.id);
    }
  }
  return map.values.toList()..sort((a, b) => b.totalQty.compareTo(a.totalQty));
}

/// "All-Day Prep" batch summary rail.
///
/// Renders as a 270px left sidebar on wide screens ([vertical] = true) or as
/// a horizontal strip on tablets/phones ([vertical] = false). Tapping a dish
/// toggles [highlightedDish] to spotlight every ticket waiting on that item.
class KdsPrepRail extends StatelessWidget {
  const KdsPrepRail({
    super.key,
    required this.t,
    required this.items,
    required this.highlightedDish,
    required this.onToggleDish,
    this.onClose,
    this.vertical = true,
  });

  final KdsTokens t;
  final List<PrepDishSummary> items;
  final String? highlightedDish;
  final ValueChanged<String?> onToggleDish;
  final VoidCallback? onClose;
  final bool vertical;

  @override
  Widget build(BuildContext context) {
    if (vertical) {
      return Container(
        width: 268,
        decoration: BoxDecoration(
          color: t.surface,
          border: Border(right: BorderSide(color: t.border)),
        ),
        padding: const EdgeInsets.fromLTRB(14, 16, 14, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _header(),
            const SizedBox(height: 12),
            Expanded(
              child: items.isEmpty
                  ? _emptyMsg()
                  : ListView.separated(
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 6),
                      itemBuilder: (_, i) => _prepButton(items[i], wide: true),
                    ),
            ),
            const SizedBox(height: 12),
            Divider(height: 1, color: t.border),
            const SizedBox(height: 12),
            _slaLegend(),
          ],
        ),
      );
    }

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          _header(),
          const SizedBox(height: 8),
          if (items.isEmpty)
            _emptyMsg()
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < items.length; i++) ...[
                    _prepButton(items[i], wide: false),
                    if (i < items.length - 1) const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _header() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'ALL-DAY PREP',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.body(11.5, weight: FontWeight.w800, color: t.muted)
                    .copyWith(letterSpacing: 0.8),
              ),
            ),
            if (onClose != null)
              Tooltip(
                message: 'Close All-Day Prep',
                child: InkWell(
                  onTap: onClose,
                  borderRadius: BorderRadius.circular(6),
                  child: Container(
                    width: 24,
                    height: 24,
                    decoration: BoxDecoration(
                      color: t.surface2,
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(color: t.border),
                    ),
                    child: Icon(
                      vertical ? Icons.chevron_left_rounded : Icons.close_rounded,
                      size: 16,
                      color: t.muted,
                    ),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        if (highlightedDish != null)
          Align(
            alignment: Alignment.centerLeft,
            child: InkWell(
              onTap: () => onToggleDish(null),
              borderRadius: BorderRadius.circular(6),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
                child: Text(
                  'Clear dish filter ✕',
                  style: t.body(11.5, weight: FontWeight.w700, color: t.brand),
                ),
              ),
            ),
          )
        else
          Text(
            'Tap dish to highlight',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: t.body(11.5, color: t.subtle),
          ),
      ],
    );
  }

  Widget _emptyMsg() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 10),
      child: Text(
        'All items cooked!',
        style: t.body(12.5, color: t.muted),
      ),
    );
  }

  Widget _prepButton(PrepDishSummary item, {required bool wide}) {
    final selected = highlightedDish == item.name;
    final kotCount = item.kotIds.length;

    final content = Row(
      mainAxisSize: wide ? MainAxisSize.max : MainAxisSize.min,
      children: [
        Container(
          constraints: const BoxConstraints(minWidth: 34),
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 7),
          decoration: BoxDecoration(
            color: selected ? t.brand : t.surface,
            borderRadius: BorderRadius.circular(8),
            border: Border.all(color: selected ? t.brand : t.border),
          ),
          alignment: Alignment.center,
          child: Text(
            '${item.totalQty}×',
            style: t.mono(
              12.5,
              weight: FontWeight.w800,
              color: selected ? Colors.white : t.brand,
            ),
          ),
        ),
        const SizedBox(width: 9),
        if (wide)
          Expanded(
            child: Text(
              item.name,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: t.body(13.5, weight: FontWeight.w600),
            ),
          )
        else
          Text(
            item.name,
            style: t.body(13.5, weight: FontWeight.w600),
          ),
        const SizedBox(width: 8),
        Text(
          '$kotCount KOT${kotCount > 1 ? 's' : ''}',
          style: t.mono(11.5, weight: FontWeight.w600, color: t.muted),
        ),
      ],
    );

    return InkWell(
      onTap: () => onToggleDish(selected ? null : item.name),
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: selected ? t.brandSoft : t.surface2,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: selected ? t.brand : t.border),
        ),
        child: content,
      ),
    );
  }

  Widget _slaLegend() {
    Widget row(Color dot, String label, String range) => Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body(11.5, color: t.muted),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 6),
        Text(range, style: t.mono(11.5, weight: FontWeight.w600, color: t.muted)),
      ],
    );

    return Column(
      children: [
        row(t.ready, 'Fresh', '0 – 5 min'),
        const SizedBox(height: 6),
        row(t.pending, 'Watch', '5 – 10 min'),
        const SizedBox(height: 6),
        row(t.urgent, 'Overdue / Rush', '10+ min'),
      ],
    );
  }
}
