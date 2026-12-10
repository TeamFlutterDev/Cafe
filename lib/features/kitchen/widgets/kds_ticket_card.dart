import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../../models/models.dart';
import 'kds_style.dart';

/// Dynamic-height KDS ticket card with live-ticking SLA timer, preparation bar,
/// one-tap line-item status advance, prominent chef-note callouts, and bump/undo.
class KdsTicketCard extends StatelessWidget {
  const KdsTicketCard({
    super.key,
    required this.kot,
    required this.t,
    required this.clockListenable,
    required this.compact,
    required this.highlightedDish,
    required this.onAdvanceKot,
    required this.onStepBackKot,
    required this.onBumpKot,
    required this.onCycleItem,
    this.isBusy = false,
    this.busyItemIds = const {},
    this.lateMinutes = 10,
    this.onSeen,
    this.itemCap = 0,
    this.isUltra = false,
    this.isExpanded = false,
    this.onToggleExpand,
  });

  final KotMaster kot;
  final KdsTokens t;
  final ValueListenable<DateTime> clockListenable;
  final bool compact;
  final String? highlightedDish;
  final ValueChanged<String> onAdvanceKot;
  final VoidCallback onStepBackKot;
  final VoidCallback onBumpKot;
  final ValueChanged<KotItem> onCycleItem;
  final bool isBusy;
  final Set<String> busyItemIds;

  /// Minutes after which a waiting ticket turns red ("Mark KOT late after").
  final int lateMinutes;

  /// Called when the kitchen taps the ticket (stops a repeating chime).
  final VoidCallback? onSeen;

  /// Maximum items shown in compact mode before "+N more" (0 = show all).
  final int itemCap;

  /// Extra-dense mode when compact card width <= 185px (hides non-critical pills).
  final bool isUltra;

  /// Whether capped items on this card are currently expanded.
  final bool isExpanded;

  /// Called when the "+N more items" / "Show less" pill is tapped.
  final VoidCallback? onToggleExpand;

  @override
  Widget build(BuildContext context) {
    final activeItems = kot.items
        .where((i) => i.status != KotItemStatus.voided)
        .toList();
    final doneLines = activeItems
        .where((i) => i.status == KotItemStatus.done)
        .length;
    final totalLines = activeItems.length;
    final progress = totalLines > 0 ? doneLines / totalLines : 0.0;
    final allDone = totalLines > 0 && doneLines == totalLines;

    final hasMatch = highlightedDish != null &&
        kot.items.any(
          (i) =>
              i.itemNameSnapshot.trim() == highlightedDish &&
              i.status != KotItemStatus.done &&
              i.status != KotItemStatus.voided,
        );
    final dimmed = highlightedDish != null && !hasMatch;

    return ValueListenableBuilder<DateTime>(
      valueListenable: clockListenable,
      builder: (context, now, _) {
        final tier = computeSlaTier(kot, now, lateMinutes: lateMinutes);
        final isUrgent = tier == SlaTier.urgent;
        final isCancel = kot.isCancel;
        final borderColor = hasMatch
            ? t.brand
            : (isUrgent || isCancel)
            ? t.urgent
            : t.border;

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: onSeen,
          child: AnimatedOpacity(
          duration: const Duration(milliseconds: 160),
          opacity: dimmed ? 0.36 : 1.0,
          child: Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: BorderRadius.circular(compact ? 11 : 16),
              border: Border.all(
                color: borderColor,
                width: (hasMatch || isUrgent || isCancel) ? 1.6 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: (isUrgent || isCancel)
                      ? t.urgent.withValues(alpha: t.isDark ? 0.16 : 0.1)
                      : Colors.black.withValues(alpha: t.isDark ? 0.35 : 0.06),
                  blurRadius: compact ? 8 : 14,
                  offset: Offset(0, compact ? 3 : 5),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(now, tier, doneLines, totalLines, allDone),
                if (isCancel) ...[
                  _buildCancelBody(),
                  _buildCancelFooter(),
                ] else ...[
                  _buildProgressStrip(doneLines, totalLines, progress, allDone),
                  _buildItemsList(hasMatch),
                  _buildFooter(allDone),
                ],
              ],
            ),
          ),
          ),
        );
      },
    );
  }

  Widget _buildHeader(
    DateTime now,
    SlaTier tier,
    int doneLines,
    int totalLines,
    bool allDone,
  ) {
    final isUrgent = tier == SlaTier.urgent;
    final isCancel = kot.isCancel;
    final topColor = (isUrgent || isCancel)
        ? t.urgent
        : switch (kot.status) {
            KotStatus.inProgress => t.fire,
            KotStatus.done => t.ready,
            _ => t.pending,
          };
    final headBg = (isUrgent || isCancel)
        ? t.urgentHead
        : switch (kot.status) {
            KotStatus.inProgress => t.fireHead,
            KotStatus.done => t.readyHead,
            _ => t.pendingHead,
          };

    final (statusLabel, pillColor, pillBg) = isCancel
        ? (kot.status == KotStatus.done
              ? ('ACKNOWLEDGED', t.muted, t.surface3)
              : ('✖ CANCEL', Colors.white, t.urgent))
        : switch (kot.status) {
            KotStatus.inProgress => ('ON FIRE', t.fire, t.fireBg),
            KotStatus.done => ('READY ✓', t.ready, t.readyBg),
            _ => ('QUEUED', t.pending, t.pendingBg),
          };

    final timerText = formatElapsedMmSs(kot.createdAt, now);
    final timerBg = switch (tier) {
      SlaTier.urgent => t.urgent,
      SlaTier.warn => t.pendingBg,
      SlaTier.fresh => t.surface,
    };
    final timerFg = switch (tier) {
      SlaTier.urgent => Colors.white,
      SlaTier.warn => t.pending,
      SlaTier.fresh => t.ink,
    };
    final timerBorder = switch (tier) {
      SlaTier.urgent => t.urgent,
      SlaTier.warn => t.pending.withValues(alpha: 0.4),
      SlaTier.fresh => t.border,
    };

    final hasTable = kot.tableName != null && kot.tableName!.isNotEmpty;
    final sourceLabel = hasTable
        ? (compact
            ? 'Table ${kot.tableName}${kot.coverNumber != null ? ' · C${kot.coverNumber}' : ''}'
            : 'Table ${kot.tableName}${kot.coverNumber != null ? ' · Cover ${kot.coverNumber}' : ''}')
        : (compact ? 'Takeaway' : 'Takeaway Counter');
    final showStatusPill = !compact || !isUltra || isCancel;

    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(8, 6, 8, 6)
          : const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: headBg,
        border: Border(
          top: BorderSide(color: topColor, width: compact ? 3 : 4),
          bottom: BorderSide(color: t.border),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Wrap(
                  spacing: compact ? 5 : 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      kot.kotNumber,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.mono(compact ? 12.5 : 16, weight: FontWeight.w800),
                    ),
                    if (showStatusPill)
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 5 : 8,
                          vertical: compact ? 1.5 : 3,
                        ),
                        decoration: BoxDecoration(
                          color: pillBg,
                          borderRadius: BorderRadius.circular(compact ? 5 : 6),
                        ),
                        child: Text(
                          statusLabel,
                          style: t
                              .body(
                                compact ? 8.5 : 11.5,
                                weight: FontWeight.w800,
                                color: pillColor,
                              )
                              .copyWith(letterSpacing: 0.5),
                        ),
                      ),
                  ],
                ),
              ),
              SizedBox(width: compact ? 4 : 8),
              Container(
                padding: EdgeInsets.symmetric(
                  horizontal: compact ? 5 : 9,
                  vertical: compact ? 2 : 4,
                ),
                decoration: BoxDecoration(
                  color: timerBg,
                  borderRadius: BorderRadius.circular(compact ? 5 : 8),
                  border: Border.all(color: timerBorder),
                ),
                child: Text(
                  '${isUrgent ? '▲ ' : ''}$timerText',
                  style: t.mono(
                    compact ? 10.5 : 12.5,
                    weight: FontWeight.w800,
                    color: timerFg,
                  ),
                ),
              ),
            ],
          ),
          SizedBox(height: compact ? 4 : 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 6 : 9,
                    vertical: compact ? 2 : 4,
                  ),
                  decoration: BoxDecoration(
                    color: hasTable ? t.dineInBg : t.takeawayBg,
                    borderRadius: BorderRadius.circular(compact ? 5 : 7),
                  ),
                  child: Text(
                    sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(
                      compact ? 10.5 : 12.5,
                      weight: FontWeight.w700,
                      color: hasTable ? t.dineIn : t.takeaway,
                    ),
                  ),
                ),
              ),
              if (compact && !isCancel) ...[
                const SizedBox(width: 6),
                Text(
                  '$doneLines/$totalLines',
                  style: t.mono(
                    10.5,
                    weight: FontWeight.w700,
                    color: allDone ? t.ready : t.muted,
                  ),
                ),
              ] else if (kot.isPrinted) ...[
                const SizedBox(width: 8),
                Icon(Icons.print_rounded, size: 14, color: t.subtle),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildProgressStrip(
    int doneLines,
    int totalLines,
    double progress,
    bool allDone,
  ) {
    final fillColor = allDone
        ? t.ready
        : kot.status == KotStatus.inProgress
        ? t.fire
        : t.pending;

    if (compact) {
      return LinearProgressIndicator(
        value: progress.clamp(0.0, 1.0),
        minHeight: 3,
        backgroundColor: t.surface3,
        valueColor: AlwaysStoppedAnimation<Color>(fillColor),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 7),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          Expanded(
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: t.surface3,
                valueColor: AlwaysStoppedAnimation<Color>(fillColor),
              ),
            ),
          ),
          const SizedBox(width: 10),
          Text(
            '$doneLines/$totalLines ready',
            style: t.mono(
              11.5,
              weight: FontWeight.w700,
              color: allDone ? t.ready : t.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsList(bool cardMatched) {
    final canCap = compact && itemCap > 0 && kot.items.length > itemCap;
    final visibleItems = (canCap && !isExpanded)
        ? kot.items.take(itemCap).toList()
        : kot.items;
    final hiddenCount = kot.items.length - visibleItems.length;

    return Padding(
      padding: EdgeInsets.all(compact ? 6 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < visibleItems.length; i++) ...[
            _buildItemButton(visibleItems[i]),
            if (i < visibleItems.length - 1 || canCap)
              SizedBox(height: compact ? 3 : 6),
          ],
          if (canCap)
            _buildMoreItemsButton(hiddenCount),
        ],
      ),
    );
  }

  Widget _buildMoreItemsButton(int hiddenCount) {
    final label = isExpanded ? 'Show less ▲' : '+$hiddenCount more items ▼';
    return InkWell(
      onTap: onToggleExpand,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: t.borderStrong),
          color: isExpanded ? t.brandSoft : Colors.transparent,
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: t.body(10.5, weight: FontWeight.w700, color: t.brandInk),
        ),
      ),
    );
  }

  Widget _buildItemButton(KotItem item) {
    final isDone = item.status == KotItemStatus.done;
    final isVoid = item.status == KotItemStatus.voided;
    final isFire = item.status == KotItemStatus.inProgress;
    final itemBusy = isBusy || busyItemIds.contains(item.id);
    final dishMatch = highlightedDish != null &&
        item.itemNameSnapshot.trim() == highlightedDish &&
        !isDone &&
        !isVoid;

    final (stateLabel, stateColor, stateBg) = switch (item.status) {
      KotItemStatus.inProgress => ('FIRE', t.fire, t.fireBg),
      KotItemStatus.done => ('DONE ✓', Colors.white, t.readyBtn),
      KotItemStatus.voided => ('VOID', t.muted, t.surface3),
      _ => ('WAIT', t.pending, t.pendingBg),
    };

    final qtyBorder = isDone
        ? t.ready
        : isFire
        ? t.fire
        : t.borderStrong;
    final qtyColor = isDone
        ? t.ready
        : isFire
        ? t.fire
        : t.ink;

    final itemRadius = compact ? 6.0 : 11.0;
    final hasNote = item.notes != null && item.notes!.trim().isNotEmpty;
    final showItemTag = !compact || !isUltra;

    return Opacity(
      opacity: (isDone || isVoid) ? 0.56 : 1.0,
      child: Material(
        color: dishMatch
            ? t.brandSoft
            : (isDone || isVoid)
            ? Colors.transparent
            : t.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(itemRadius),
          side: BorderSide(
            color: dishMatch
                ? t.brand
                : (isDone || isVoid)
                ? t.border
                : Colors.transparent,
          ),
        ),
        child: InkWell(
          onTap: (isVoid || itemBusy) ? null : () => onCycleItem(item),
          borderRadius: BorderRadius.circular(itemRadius),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 6 : 10,
              vertical: compact ? 4 : 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      constraints: BoxConstraints(minWidth: compact ? 22 : 34),
                      height: compact ? 20 : 30,
                      padding: EdgeInsets.symmetric(horizontal: compact ? 3 : 6),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(compact ? 4 : 8),
                        border: Border.all(
                          color: qtyBorder,
                          width: compact ? 1.2 : 1.0,
                        ),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${item.qty}×',
                        style: t.mono(
                          compact ? 10.5 : 13.5,
                          weight: FontWeight.w800,
                          color: qtyColor,
                        ),
                      ),
                    ),
                    SizedBox(width: compact ? 5 : 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.itemNameSnapshot,
                            maxLines: compact ? 1 : null,
                            overflow: compact ? TextOverflow.ellipsis : null,
                            style: t
                                .body(
                                  compact ? 11.5 : 15,
                                  weight: compact
                                      ? FontWeight.w600
                                      : FontWeight.w700,
                                  color: (isDone || isVoid) ? t.muted : t.ink,
                                )
                                .copyWith(
                                  decoration: (isDone || isVoid)
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                          ),
                          if (compact && hasNote) ...[
                            const SizedBox(height: 1),
                            Text(
                              '⚑ ${item.notes!.trim()}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.body(
                                9.5,
                                weight: FontWeight.w600,
                                color: t.brandInk,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    if (showItemTag) ...[
                      SizedBox(width: compact ? 4 : 8),
                      Container(
                        padding: EdgeInsets.symmetric(
                          horizontal: compact ? 4 : 8,
                          vertical: compact ? 1.5 : 4,
                        ),
                        decoration: BoxDecoration(
                          color: stateBg,
                          borderRadius: BorderRadius.circular(compact ? 5 : 7),
                        ),
                        child: busyItemIds.contains(item.id)
                            ? SizedBox(
                                width: compact ? 10 : 12,
                                height: compact ? 10 : 12,
                                child: CircularProgressIndicator(
                                  strokeWidth: 1.8,
                                  color: stateColor,
                                ),
                              )
                            : Text(
                                stateLabel,
                                style: t
                                    .body(
                                      compact ? 8.5 : 11.5,
                                      weight: FontWeight.w800,
                                      color: stateColor,
                                    )
                                    .copyWith(letterSpacing: 0.4),
                              ),
                      ),
                    ],
                  ],
                ),
                if (!compact && hasNote) ...[
                  const SizedBox(height: 6),
                  Container(
                    margin: const EdgeInsets.only(left: 44),
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: t.pendingBg,
                      borderRadius: BorderRadius.circular(7),
                      border: Border(
                        left: BorderSide(color: t.pending, width: 3),
                      ),
                    ),
                    child: Row(
                      children: [
                        Icon(Icons.warning_amber_rounded, size: 13, color: t.pending),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.notes!,
                            style: t.body(12.5, weight: FontWeight.w700, color: t.pending),
                          ),
                        ),
                      ],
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

  /// CANCEL slip: why, and what to stop making.
  Widget _buildCancelBody() {
    final reason = (kot.cancelReason ?? '').trim();
    return Padding(
      padding: EdgeInsets.all(compact ? 8 : 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: t.urgentBg,
              borderRadius: BorderRadius.circular(9),
              border: Border(left: BorderSide(color: t.urgent, width: 3)),
            ),
            child: Text(
              reason.isEmpty ? 'Cancelled' : reason,
              style: t.body(13, weight: FontWeight.w800, color: t.urgent),
            ),
          ),
          for (final item in kot.items)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                children: [
                  Text(
                    '− ${item.qty}',
                    style: t.mono(16, weight: FontWeight.w800, color: t.urgent),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.itemNameSnapshot,
                      style: t.body(14, weight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCancelFooter() {
    final acknowledged = kot.status == KotStatus.done;
    final btnHeight = compact ? 28.0 : 42.0;
    final btnRadius = compact ? 7.0 : 10.0;
    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(6, 5, 6, 5)
          : const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: SizedBox(
        height: btnHeight,
        child: ElevatedButton(
          onPressed: isBusy
              ? null
              : (acknowledged ? onBumpKot : () => onAdvanceKot(KotStatus.done)),
          style: ElevatedButton.styleFrom(
            backgroundColor: acknowledged ? t.readyBtn : t.urgent,
            foregroundColor: Colors.white,
            elevation: 0,
            padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 12),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(btnRadius),
            ),
          ),
          child: isBusy
              ? SizedBox(
                  width: compact ? 13 : 16,
                  height: compact ? 13 : 16,
                  child: const CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(
                  acknowledged ? 'Clear' : 'Got it — stop making this',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body(
                    compact ? 11 : 14,
                    weight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
        ),
      ),
    );
  }

  Widget _buildFooter(bool allDone) {
    final (ctaLabel, ctaBg, ctaFg, onCta) = switch (kot.status) {
      KotStatus.pending => (
        'Start Preparing',
        t.pendingBtn,
        Colors.white,
        () => onAdvanceKot(KotStatus.inProgress),
      ),
      KotStatus.inProgress => (
        allDone ? 'Bump to Pass ✓' : 'Mark All Ready',
        allDone ? t.readyBtn : t.fireBtn,
        Colors.white,
        () => onAdvanceKot(KotStatus.done),
      ),
      _ => (
        'Bump / Served',
        t.readyBtn,
        Colors.white,
        onBumpKot,
      ),
    };

    final btnHeight = compact ? 28.0 : 42.0;
    final undoSize = compact ? 28.0 : 40.0;
    final btnRadius = compact ? 7.0 : 10.0;

    return Container(
      padding: compact
          ? const EdgeInsets.fromLTRB(6, 5, 6, 5)
          : const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          if (kot.status != KotStatus.pending) ...[
            SizedBox(
              width: undoSize,
              height: undoSize,
              child: OutlinedButton(
                onPressed: isBusy ? null : onStepBackKot,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: t.surface,
                  foregroundColor: t.muted,
                  side: BorderSide(color: t.border),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(btnRadius),
                  ),
                ),
                child: Tooltip(
                  message: 'Step ticket back',
                  child: Icon(Icons.undo_rounded, size: compact ? 14 : 17),
                ),
              ),
            ),
            SizedBox(width: compact ? 4 : 8),
          ],
          Expanded(
            child: SizedBox(
              height: btnHeight,
              child: ElevatedButton(
                onPressed: isBusy ? null : onCta,
                style: ElevatedButton.styleFrom(
                  backgroundColor: ctaBg,
                  foregroundColor: ctaFg,
                  elevation: 0,
                  padding: EdgeInsets.symmetric(horizontal: compact ? 6 : 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(btnRadius),
                  ),
                ),
                child: isBusy
                    ? SizedBox(
                        width: compact ? 13 : 16,
                        height: compact ? 13 : 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: ctaFg,
                        ),
                      )
                    : Text(
                        ctaLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body(
                          compact ? 11 : 14,
                          weight: FontWeight.w800,
                          color: ctaFg,
                        ),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
