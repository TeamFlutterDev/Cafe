import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../models/counter_billing.dart';
import 'tables_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// 1-tap Cancel KOT reason prompt shown whenever an already-sent item's
/// quantity is reduced or removed.
///
/// Supports quick number keys (`1`–`9`) when the custom note input isn't
/// focused, and `Esc` to abort.
class CancelReasonDialog extends StatefulWidget {
  const CancelReasonDialog({
    super.key,
    required this.cancelledLines,
    required this.reasons,
  });

  final List<({CoverLine line, int cancelledQty})> cancelledLines;
  final List<String> reasons;

  static Future<String?> show(
    BuildContext context, {
    required List<({CoverLine line, int cancelledQty})> cancelledLines,
    required List<String> reasons,
  }) => showDialog<String>(
    context: context,
    barrierDismissible: false,
    builder: (_) => CancelReasonDialog(
      cancelledLines: cancelledLines,
      reasons: reasons.isEmpty
          ? const ['Guest changed mind', 'Wrong item punched']
          : reasons,
    ),
  );

  @override
  State<CancelReasonDialog> createState() => _CancelReasonDialogState();
}

class _CancelReasonDialogState extends State<CancelReasonDialog> {
  final _customCtrl = TextEditingController();
  final _customFocus = FocusNode();
  final _rootFocus = FocusNode();

  static const _digitKeys = [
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

  @override
  void dispose() {
    _customCtrl.dispose();
    _customFocus.dispose();
    _rootFocus.dispose();
    super.dispose();
  }

  void _pick(String reason) {
    final trimmed = reason.trim();
    if (trimmed.isEmpty) return;
    Navigator.of(context).pop(trimmed);
  }

  KeyEventResult _handleKey(FocusNode _, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;
    if (event.logicalKey == LogicalKeyboardKey.escape) {
      Navigator.of(context).pop();
      return KeyEventResult.handled;
    }
    if (_customFocus.hasFocus) {
      if (event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter) {
        if (_customCtrl.text.trim().isNotEmpty) {
          _pick(_customCtrl.text);
          return KeyEventResult.handled;
        }
      }
      return KeyEventResult.ignored;
    }
    final digitIdx = _digitKeys.indexOf(event.logicalKey);
    if (digitIdx >= 0 && digitIdx < widget.reasons.length) {
      _pick(widget.reasons[digitIdx]);
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final s = TablesStyle(context);

    return Focus(
      focusNode: _rootFocus,
      autofocus: true,
      onKeyEvent: _handleKey,
      child: Dialog(
        backgroundColor: s.panel,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: s.occupied.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        Icons.receipt_long_rounded,
                        color: s.occupied,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Send Cancel KOT',
                            style: s.text(16, weight: FontWeight.w800),
                          ),
                          Text(
                            'Pick a reason (or press 1–${widget.reasons.length.clamp(1, 9)})',
                            style: s.text(12,
                              color: s.mute,
                              weight: FontWeight.w500,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.close, color: s.mute),
                      tooltip: 'Cancel (Esc)',
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  decoration: BoxDecoration(
                    color: s.occupied.withValues(alpha: 0.06),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(
                      color: s.occupied.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      for (final c in widget.cancelledLines)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            children: [
                              Expanded(
                                child: Text(
                                  '− ${c.cancelledQty} × ${c.line.name}',
                                  style: s.text(13,
                                    weight: FontWeight.w600,
                                    color: s.occupied,
                                  ),
                                ),
                              ),
                              MoneyText(
                                '₹${(c.cancelledQty * c.line.rate).toStringAsFixed(0)}',
                                style: s.text(12,
                                  color: s.occupied,
                                  weight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(height: 14),
                Flexible(
                  child: SingleChildScrollView(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        for (var i = 0; i < widget.reasons.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: InkWell(
                              onTap: () => _pick(widget.reasons[i]),
                              borderRadius: BorderRadius.circular(11),
                              child: Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 11,
                                ),
                                decoration: BoxDecoration(
                                  color: s.soft,
                                  borderRadius: BorderRadius.circular(11),
                                  border: Border.all(color: s.line),
                                ),
                                child: Row(
                                  children: [
                                    if (i < 9) ...[
                                      Container(
                                        width: 24,
                                        height: 24,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          color: s.panel,
                                          borderRadius:
                                              BorderRadius.circular(6),
                                          border: Border.all(color: s.line),
                                        ),
                                        child: Text(
                                          '${i + 1}',
                                          style: s.text(11,
                                            weight: FontWeight.w800,
                                            color: s.mute,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                    ],
                                    Expanded(
                                      child: Text(
                                        widget.reasons[i],
                                        style: s.text(13,
                                          weight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      Icons.chevron_right_rounded,
                                      size: 18,
                                      color: s.mute,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _customCtrl,
                                focusNode: _customFocus,
                                textCapitalization: TextCapitalization.sentences,
                                inputFormatters: const [
                                  FirstLetterCapsFormatter(),
                                ],
                                style: s.text(13),
                                decoration: InputDecoration(
                                  hintText: 'Other reason...',
                                  isDense: true,
                                  filled: true,
                                  fillColor: s.bg,
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                    vertical: 10,
                                  ),
                                  border: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: s.line),
                                  ),
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(10),
                                    borderSide: BorderSide(color: s.line),
                                  ),
                                ),
                                onChanged: (_) => setState(() {}),
                                onSubmitted: (v) {
                                  if (v.trim().isNotEmpty) _pick(v);
                                },
                              ),
                            ),
                            const SizedBox(width: 8),
                            FilledButton(
                              onPressed: _customCtrl.text.trim().isEmpty
                                  ? null
                                  : () => _pick(_customCtrl.text),
                              style: FilledButton.styleFrom(
                                backgroundColor: s.occupied,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 14,
                                  vertical: 12,
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                              child: const Text('Confirm'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
