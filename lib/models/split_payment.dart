import 'dart:math' as math;

/// How a Multi ("split") bill was paid: [cash] in cash, the rest by
/// [otherMode]. Saved in `bill_master.payment_ref` as `cash=300.00;other=upi`.
///
/// Only the cash part is stored as an amount, so the two parts still add up
/// to the bill if its total is edited later.
class SplitPayment {
  const SplitPayment({required this.cash, required this.otherMode});

  final double cash;
  final String otherMode; // upi | card

  static final _pattern = RegExp(r'^cash=(\d+(?:\.\d+)?);other=(upi|card)$');

  String toRef() => 'cash=${cash.toStringAsFixed(2)};other=$otherMode';

  static SplitPayment? tryParse(String? ref) {
    final m = _pattern.firstMatch(ref ?? '');
    if (m == null) return null;
    return SplitPayment(cash: double.parse(m[1]!), otherMode: m[2]!);
  }

  /// Shares this payment over several bills: cash fills the first bills, the
  /// other mode covers what is left. The last bill takes any remaining cash,
  /// limited to its own total.
  List<SplitPayment> allocate(List<double> billTotals) {
    var left = cash;
    return [
      for (final total in billTotals)
        () {
          final part = math.min(left, math.max(total, 0.0));
          left -= part;
          return SplitPayment(cash: part, otherMode: otherMode);
        }(),
    ];
  }

  /// Paid amount per lower-case mode for one or more bills. A split bill with
  /// no saved breakdown (older bills) stays under `split`.
  static Map<String, double> amountsByMode({
    required String mode,
    required String? ref,
    required double total,
    int bills = 1,
  }) {
    final key = mode.toLowerCase();
    final split = key == 'split' ? tryParse(ref) : null;
    if (split == null) return {key: total};
    final cashPart = math.min(split.cash * bills, total);
    return {
      if (cashPart > 0) 'cash': cashPart,
      if (total - cashPart > 0) split.otherMode: total - cashPart,
    };
  }
}
