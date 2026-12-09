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
              borderRadius: BorderRadius.circular(16),
              border: Border.all(
                color: borderColor,
                width: (hasMatch || isUrgent || isCancel) ? 1.6 : 1.0,
              ),
              boxShadow: [
                BoxShadow(
                  color: (isUrgent || isCancel)
                      ? t.urgent.withValues(alpha: t.isDark ? 0.16 : 0.1)
                      : Colors.black.withValues(alpha: t.isDark ? 0.35 : 0.06),
                  blurRadius: 14,
                  offset: const Offset(0, 5),
                ),
              ],
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                _buildHeader(now, tier),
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

  Widget _buildHeader(DateTime now, SlaTier tier) {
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
        ? 'Table ${kot.tableName}${kot.coverNumber != null ? ' · Cover ${kot.coverNumber}' : ''}'
        : 'Takeaway Counter';

    return Container(
      padding: EdgeInsets.fromLTRB(14, compact ? 10 : 12, 14, compact ? 10 : 12),
      decoration: BoxDecoration(
        color: headBg,
        border: Border(
          top: BorderSide(color: topColor, width: 4),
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
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      kot.kotNumber,
                      style: t.mono(compact ? 14.5 : 16, weight: FontWeight.w800),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: pillBg,
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        statusLabel,
                        style: t.body(10, weight: FontWeight.w800, color: pillColor)
                            .copyWith(letterSpacing: 0.5),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: timerBg,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: timerBorder),
                ),
                child: Text(
                  '${isUrgent ? '▲ ' : ''}$timerText',
                  style: t.mono(12.5, weight: FontWeight.w800, color: timerFg),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                  decoration: BoxDecoration(
                    color: hasTable ? t.dineInBg : t.takeawayBg,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Text(
                    sourceLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.body(
                      12,
                      weight: FontWeight.w700,
                      color: hasTable ? t.dineIn : t.takeaway,
                    ),
                  ),
                ),
              ),
              if (kot.isPrinted) ...[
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
              11,
              weight: FontWeight.w700,
              color: allDone ? t.ready : t.muted,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildItemsList(bool cardMatched) {
    return Padding(
      padding: EdgeInsets.all(compact ? 8 : 10),
      child: Column(
        children: [
          for (var i = 0; i < kot.items.length; i++) ...[
            _buildItemButton(kot.items[i]),
            if (i < kot.items.length - 1) SizedBox(height: compact ? 4 : 6),
          ],
        ],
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
      KotItemStatus.done => ('DONE ✓', Colors.white, t.ready),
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

    return Opacity(
      opacity: (isDone || isVoid) ? 0.56 : 1.0,
      child: Material(
        color: dishMatch
            ? t.brandSoft
            : (isDone || isVoid)
            ? Colors.transparent
            : t.surface2,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(11),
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
          borderRadius: BorderRadius.circular(11),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: 10,
              vertical: compact ? 7 : 10,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      constraints: const BoxConstraints(minWidth: 34),
                      height: 30,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: qtyBorder),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        '${item.qty}×',
                        style: t.mono(13.5, weight: FontWeight.w800, color: qtyColor),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        item.itemNameSnapshot,
                        style: t
                            .body(
                              compact ? 13 : 14,
                              weight: FontWeight.w700,
                              color: (isDone || isVoid) ? t.muted : t.ink,
                            )
                            .copyWith(
                              decoration: (isDone || isVoid)
                                  ? TextDecoration.lineThrough
                                  : null,
                            ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      decoration: BoxDecoration(
                        color: stateBg,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: busyItemIds.contains(item.id)
                          ? SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: stateColor,
                              ),
                            )
                          : Text(
                              stateLabel,
                              style: t.body(10.5, weight: FontWeight.w800, color: stateColor)
                                  .copyWith(letterSpacing: 0.4),
                            ),
                    ),
                  ],
                ),
                if (item.notes != null && item.notes!.trim().isNotEmpty) ...[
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
                            style: t.body(12, weight: FontWeight.w700, color: t.pending),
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
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: SizedBox(
        height: 40,
        child: ElevatedButton(
          onPressed: isBusy
              ? null
              : (acknowledged ? onBumpKot : () => onAdvanceKot(KotStatus.done)),
          style: ElevatedButton.styleFrom(
            backgroundColor: acknowledged ? t.ready : t.urgent,
            foregroundColor: acknowledged ? const Color(0xFF052E16) : Colors.white,
            elevation: 0,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
          child: isBusy
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: acknowledged ? const Color(0xFF052E16) : Colors.white,
                  ),
                )
              : Text(
                  acknowledged ? 'Clear' : 'Got it — stop making this',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: t.body(
                    13,
                    weight: FontWeight.w800,
                    color: acknowledged ? const Color(0xFF052E16) : Colors.white,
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
        t.pending,
        const Color(0xFF111827),
        () => onAdvanceKot(KotStatus.inProgress),
      ),
      KotStatus.inProgress => (
        allDone ? 'Bump to Pass ✓' : 'Mark All Ready',
        allDone ? t.ready : t.fire,
        allDone ? const Color(0xFF052E16) : const Color(0xFF082F49),
        () => onAdvanceKot(KotStatus.done),
      ),
      _ => (
        'Bump / Served',
        t.ready,
        const Color(0xFF052E16),
        onBumpKot,
      ),
    };

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(top: BorderSide(color: t.border)),
      ),
      child: Row(
        children: [
          if (kot.status != KotStatus.pending) ...[
            SizedBox(
              width: 40,
              height: 40,
              child: OutlinedButton(
                onPressed: isBusy ? null : onStepBackKot,
                style: OutlinedButton.styleFrom(
                  padding: EdgeInsets.zero,
                  backgroundColor: t.surface,
                  foregroundColor: t.muted,
                  side: BorderSide(color: t.border),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: const Tooltip(
                  message: 'Step ticket back',
                  child: Icon(Icons.undo_rounded, size: 17),
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          Expanded(
            child: SizedBox(
              height: 40,
              child: ElevatedButton(
                onPressed: isBusy ? null : onCta,
                style: ElevatedButton.styleFrom(
                  backgroundColor: ctaBg,
                  foregroundColor: ctaFg,
                  elevation: 0,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                child: isBusy
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2, color: ctaFg),
                      )
                    : Text(
                        ctaLabel,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.body(13, weight: FontWeight.w800, color: ctaFg),
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
