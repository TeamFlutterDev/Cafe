import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../models/cash_register.dart';
import '../../reports/widgets/bills_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Interactive INR note & coin counter used in both Opening and Closing flows.
class DenominationCounter extends StatelessWidget {
  const DenominationCounter({
    super.key,
    required this.counts,
    required this.onChanged,
  });

  final Map<int, int> counts;
  final ValueChanged<Map<int, int>> onChanged;

  void _update(int denom, int nextVal) {
    final safe = nextVal < 0 ? 0 : nextVal;
    final next = Map<int, int>.from(counts);
    if (safe == 0) {
      next.remove(denom);
    } else {
      next[denom] = safe;
    }
    onChanged(next);
  }

  @override
  Widget build(BuildContext context) {
    final t = BillsTokens.of(context);
    return Column(
      children: [
        for (final denom in kInrDenominations)
          _DenomRow(
            denom: denom,
            count: counts[denom] ?? 0,
            tokens: t,
            onDelta: (d) => _update(denom, (counts[denom] ?? 0) + d),
            onTyped: (v) => _update(denom, v),
          ),
      ],
    );
  }
}

class _DenomRow extends StatefulWidget {
  const _DenomRow({
    required this.denom,
    required this.count,
    required this.tokens,
    required this.onDelta,
    required this.onTyped,
  });

  final int denom;
  final int count;
  final BillsTokens tokens;
  final ValueChanged<int> onDelta;
  final ValueChanged<int> onTyped;

  @override
  State<_DenomRow> createState() => _DenomRowState();
}

class _DenomRowState extends State<_DenomRow> {
  late final TextEditingController _ctrl;
  final _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: '${widget.count}');
  }

  @override
  void didUpdateWidget(covariant _DenomRow oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!_focus.hasFocus && oldWidget.count != widget.count) {
      _ctrl.text = '${widget.count}';
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.tokens;
    final label = widget.denom == 1 ? 'Coins' : '₹${widget.denom}';
    final subtotal = widget.denom * widget.count;

    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: t.soft,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 52,
            child: MoneyText(
              label,
              style: t.mono(13, weight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Center(
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _StepButton(
                    icon: Icons.remove_rounded,
                    tokens: t,
                    onTap: () => widget.onDelta(-1),
                  ),
                  const SizedBox(width: 5),
                  SizedBox(
                    width: 48,
                    height: 30,
                    child: TextField(
                      controller: _ctrl,
                      focusNode: _focus,
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                      style: t.mono(13, weight: FontWeight.w700),
                      decoration: InputDecoration(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 4,
                          vertical: 4,
                        ),
                        filled: true,
                        fillColor: t.surface,
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: t.borderStrong),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: t.borderStrong),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(8),
                          borderSide: BorderSide(color: t.brand, width: 1.5),
                        ),
                      ),
                      onChanged: (raw) =>
                          widget.onTyped(int.tryParse(raw.trim()) ?? 0),
                    ),
                  ),
                  const SizedBox(width: 5),
                  _StepButton(
                    icon: Icons.add_rounded,
                    tokens: t,
                    onTap: () => widget.onDelta(1),
                  ),
                ],
              ),
            ),
          ),
          SizedBox(
            width: 74,
            child: MoneyText(
              formatInr(subtotal),
              textAlign: TextAlign.right,
              style: t.mono(13, weight: FontWeight.w700),
            ),
          ),
        ],
      ),
    );
  }
}

class _StepButton extends StatelessWidget {
  const _StepButton({
    required this.icon,
    required this.tokens,
    required this.onTap,
  });

  final IconData icon;
  final BillsTokens tokens;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        width: 28,
        height: 28,
        decoration: BoxDecoration(
          color: tokens.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: tokens.borderStrong),
        ),
        child: Icon(icon, size: 16, color: tokens.ink),
      ),
    );
  }
}
