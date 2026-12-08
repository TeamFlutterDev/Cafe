import 'package:cafe/features/orders/widgets/tables_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/waiter.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Shared compact row showing a table's waiter with a "Change" / "Assign" link.
class WaiterBannerRow extends StatelessWidget {
  const WaiterBannerRow({
    super.key,
    required this.waiterName,
    required this.waiterColor,
    this.canChange = true,
    this.onChange,
  });

  final String? waiterName;
  final Color waiterColor;
  final bool canChange;
  final VoidCallback? onChange;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final hasWaiter = waiterName != null && waiterName!.trim().isNotEmpty;
    final initial = hasWaiter ? waiterName!.trim()[0].toUpperCase() : '?';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: s.soft,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 32,
            height: 32,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: hasWaiter ? waiterColor : s.panel,
              shape: BoxShape.circle,
              border: hasWaiter
                  ? null
                  : Border.all(color: s.line, width: 1.5),
            ),
            child: Text(
              initial,
              style: s.text(
                13,
                weight: FontWeight.w800,
                color: hasWaiter ? Colors.white : s.mute,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'WAITER',
                  style: s.text(10, weight: FontWeight.w700, color: s.mute),
                ),
                Text(
                  hasWaiter ? waiterName! : 'No waiter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.text(
                    14,
                    weight: FontWeight.w700,
                    color: hasWaiter ? s.ink : s.mute,
                  ),
                ),
              ],
            ),
          ),
          if (canChange && onChange != null)
            TextButton(
              onPressed: onChange,
              style: TextButton.styleFrom(
                foregroundColor: TablesStyle.brand,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                minimumSize: const Size(0, 32),
              ),
              child: Text(
                hasWaiter ? 'Change' : '＋ Assign',
                style: s.text(13, weight: FontWeight.w700, color: TablesStyle.brand),
              ),
            ),
        ],
      ),
    );
  }
}

/// Result of [WaiterPickerDialog]: [picked] false means cancelled.
typedef WaiterPickResult = ({bool picked, UserProfile? waiter});

/// Modal picker to assign or change a table's waiter permanently.
class WaiterPickerDialog extends StatelessWidget {
  const WaiterPickerDialog({
    super.key,
    required this.tableName,
    required this.waiters,
    this.currentWaiterId,
    this.allowClear = true,
    this.skipLabel,
  });

  final String tableName;
  final List<UserProfile> waiters;
  final String? currentWaiterId;
  final bool allowClear;
  final String? skipLabel;

  static Future<WaiterPickResult?> show(
    BuildContext context, {
    required String tableName,
    required List<UserProfile> waiters,
    String? currentWaiterId,
    bool allowClear = true,
    String? skipLabel,
  }) => showDialog<WaiterPickResult>(
    context: context,
    builder: (_) => WaiterPickerDialog(
      tableName: tableName,
      waiters: waiters,
      currentWaiterId: currentWaiterId,
      allowClear: allowClear,
      skipLabel: skipLabel,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final isNew = currentWaiterId == null;
    void pick(UserProfile? waiter) =>
        Navigator.of(context).pop<WaiterPickResult>((
          picked: true,
          waiter: waiter,
        ));
    final dialog = AlertDialog(
      backgroundColor: s.panel,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isNew ? 'Assign waiter' : 'Change waiter',
            style: s.text(18, weight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            'Table $tableName',
            style: s.text(13, color: s.mute),
          ),
          if (waiters.isNotEmpty)
            Text(
              waiters.length == 1
                  ? 'Key 1 picks a waiter'
                  : 'Keys 1–${waiters.length > 9 ? 9 : waiters.length} pick a waiter',
              style: s.text(12, color: s.mute),
            ),
        ],
      ),
      content: SizedBox(
        width: 460,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (waiters.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No active waiters found. Mark staff as “Is waiter” in User Master.',
                  style: s.text(13.5, color: s.mute),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 300),
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      for (var i = 0; i < waiters.length; i++)
                        _WaiterOptionTile(
                          waiter: waiters[i],
                          keyNumber: i < 9 ? i + 1 : null,
                          color: effectiveWaiterColor(waiters[i], waiters),
                          isCurrent: waiters[i].id == currentWaiterId,
                          onTap: () => Navigator.of(context).pop<WaiterPickResult>((
                            picked: true,
                            waiter: waiters[i],
                          )),
                        ),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: const Color(0xFFFEF3C7),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'This table will stay with the new waiter (permanent). '
                'Any running order on it moves too.',
                style: s.text(
                  12.5,
                  color: const Color(0xFF92400E),
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        if (skipLabel != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop<WaiterPickResult>((
              picked: true,
              waiter: null,
            )),
            child: Text(skipLabel!),
          )
        else if (allowClear && currentWaiterId != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop<WaiterPickResult>((
              picked: true,
              waiter: null,
            )),
            child: Text(
              'Remove waiter',
              style: s.text(13, weight: FontWeight.w600, color: s.occupied),
            ),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop<WaiterPickResult>((
            picked: false,
            waiter: null,
          )),
          child: const Text('Cancel'),
        ),
      ],
    );

    const digits = [
      LogicalKeyboardKey.digit1,
      LogicalKeyboardKey.digit2,
      LogicalKeyboardKey.digit3,
      LogicalKeyboardKey.digit4,
      LogicalKeyboardKey.digit5,
      LogicalKeyboardKey.digit6,
      LogicalKeyboardKey.digit7,
      LogicalKeyboardKey.digit8,
      LogicalKeyboardKey.digit9,
    ];
    return CallbackShortcuts(
      bindings: {
        for (var i = 0; i < waiters.length && i < digits.length; i++)
          SingleActivator(digits[i]): () => pick(waiters[i]),
      },
      child: Focus(autofocus: true, child: dialog),
    );
  }
}

class _WaiterOptionTile extends StatelessWidget {
  const _WaiterOptionTile({
    required this.waiter,
    required this.color,
    required this.isCurrent,
    required this.onTap,
    this.keyNumber,
  });

  /// The keyboard key that picks this waiter.
  final int? keyNumber;

  final UserProfile waiter;
  final Color color;
  final bool isCurrent;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);
    final initial = waiter.fullName.trim().isEmpty
        ? '?'
        : waiter.fullName.trim()[0].toUpperCase();
    return SizedBox(
      width: 140,
      child: Material(
        color: isCurrent ? s.brandSoft : s.panel,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isCurrent ? TablesStyle.brand : s.line,
            width: isCurrent ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: color,
                  child: Text(
                    initial,
                    style: s.text(
                      14,
                      weight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  waiter.fullName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: s.text(13.5, weight: FontWeight.w700),
                ),
                if (keyNumber != null)
                  Text('Key $keyNumber', style: s.text(10, color: s.mute)),
                if (isCurrent) ...[
                  const SizedBox(height: 2),
                  Text(
                    'Current',
                    style: s.text(
                      11,
                      weight: FontWeight.w700,
                      color: TablesStyle.brand,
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
