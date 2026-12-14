import 'company_settings.dart';

/// The one place that decides how much GST a price carries.
///
/// Only a [GstType.regular] shop collects tax. When [inclusive] is true the
/// menu price already contains the GST, so the customer pays the price as is.
class GstRule {
  const GstRule({this.type = GstType.regular, this.inclusive = false});

  GstRule.of(CompanySettings settings)
    : type = settings.gstType,
      inclusive = settings.pricesIncludeGst;

  final GstType type;
  final bool inclusive;

  /// True when bills carry tax that is already part of the menu price.
  bool get taxIsIncluded => inclusive && type == GstType.regular;

  /// GST inside (inclusive) or on top of (exclusive) [amount] at [ratePercent].
  double taxOn(double amount, double ratePercent, {bool taxable = true}) {
    if (type != GstType.regular || !taxable || ratePercent <= 0) return 0;
    return inclusive
        ? amount - amount / (1 + ratePercent / 100)
        : amount * ratePercent / 100;
  }

  /// What the customer pays for [amount] that carries [tax].
  double payable(double amount, double tax) =>
      taxIsIncluded ? amount : amount + tax;

  /// The value the GST is charged on, with any included tax taken out.
  double taxableValue(double amount, double tax) =>
      taxIsIncluded ? amount - tax : amount;
}
