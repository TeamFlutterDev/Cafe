import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../../models/cover_kot.dart';
import '../../../models/models.dart';
import '../../kitchen/widgets/kds_style.dart';
import 'tables_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// "2 ready · 1 cooking · 2 waiting" chips for one cover.
class CoverKotSummary extends StatelessWidget {
  const CoverKotSummary({super.key, required this.tickets});

  final List<CoverKotTicket> tickets;

  @override
  Widget build(BuildContext context) {
    final k = KdsTokens.of(context);
    final c = countCoverKots(tickets);
    final open = c.waiting + c.cooking + c.untracked;
    return Wrap(
      spacing: 6,
      runSpacing: 4,
      children: [
        if (open == 0 && c.ready > 0)
          _StatusTag('All items ready ✓', k.ready, k.readyBg)
        else ...[
          if (c.ready > 0) _StatusTag('${c.ready} ready', k.ready, k.readyBg),
          if (c.cooking > 0) _StatusTag('${c.cooking} cooking', k.fire, k.fireBg),
          if (c.waiting > 0)
            _StatusTag('${c.waiting} waiting', k.pending, k.pendingBg),
        ],
      ],
    );
  }
}

/// A cover's items grouped by KOT, each with its kitchen status.
class CoverKotList extends StatelessWidget {
  const CoverKotList({super.key, required this.tickets, required this.accent});

  final List<CoverKotTicket> tickets;
  final Color accent;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: s.panel,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final t in tickets) ...[
            _header(s, t),
            for (final i in t.items) _row(context, s, i),
          ],
        ],
      ),
    );
  }

  Widget _header(TablesStyle s, CoverKotTicket t) {
    final sentAt = t.sentAt;
    return Container(
      color: s.soft,
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Row(
        children: [
          Expanded(
            child: Text(
              t.kotNumber == null ? 'Other items' : 'KOT ${t.kotNumber}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: s.mono(12.5),
            ),
          ),
          if (sentAt != null)
            Text(
              '${t.isCancel ? 'Cancelled' : 'Sent'} '
              '${DateFormat('h:mm a').format(sentAt.toLocal())}',
              style: s.text(12, color: s.mute),
            ),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, TablesStyle s, CoverKotItem i) {
    final k = KdsTokens.of(context);
    final cancelled = i.status == KotItemStatus.voided;
    final note = i.note?.trim() ?? '';
    final tag = switch (i.status) {
      KotItemStatus.pending => _StatusTag('Waiting', k.pending, k.pendingBg),
      KotItemStatus.inProgress => _StatusTag('Cooking', k.fire, k.fireBg),
      KotItemStatus.done => _StatusTag('Ready ✓', k.ready, k.readyBg),
      KotItemStatus.voided => _StatusTag(
        'Cancelled',
        s.occupied,
        Colors.transparent,
      ),
      _ => null,
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: s.line))),
      child: Row(
        children: [
          SizedBox(
            width: 32,
            child: Text(
              '${i.qty}×',
              style: s.text(13, weight: FontWeight.w800, color: accent),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  i.name,
                  style: s
                      .text(13, color: cancelled ? s.mute : null)
                      .copyWith(
                        decoration: cancelled
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                ),
                if (note.isNotEmpty)
                  Text(note, style: s.text(12, color: s.mute)),
              ],
            ),
          ),
          if (tag != null) ...[const SizedBox(width: 6), tag],
          if (i.amount case final amount?)
            ConstrainedBox(
              constraints: const BoxConstraints(minWidth: 54),
              child: MoneyText(
                rupees(amount),
                textAlign: TextAlign.right,
                style: s.text(13, weight: FontWeight.w600),
              ),
            ),
        ],
      ),
    );
  }
}

class _StatusTag extends StatelessWidget {
  const _StatusTag(this.label, this.color, this.background);

  final String label;
  final Color color;
  final Color background;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(7),
    ),
    child: Text(
      label,
      style: TablesStyle(
        context,
      ).text(12, weight: FontWeight.w700, color: color),
    ),
  );
}
