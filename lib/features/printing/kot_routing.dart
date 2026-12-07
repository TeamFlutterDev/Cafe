/// Which printer each KOT item goes to.
library;

import 'receipt_layouts.dart';

enum KotRouteMode {
  /// Every KOT goes to the default printer.
  one('one'),

  /// Each item goes to its category's printer.
  category('category');

  const KotRouteMode(this.wire);
  final String wire;

  static KotRouteMode fromWire(String? v) =>
      v == 'category' ? KotRouteMode.category : KotRouteMode.one;
}

class KotRouting {
  const KotRouting({
    this.mode = KotRouteMode.one,
    this.defaultPrinterId,
    this.categoryPrinters = const {},
  });

  final KotRouteMode mode;
  final String? defaultPrinterId;

  /// [categoryRouteKey] → printer id.
  final Map<String, String> categoryPrinters;
}

/// One slip of a (possibly split) KOT: the items one printer prints.
class KotPart {
  const KotPart({
    required this.printerId,
    required this.items,
    required this.index,
    required this.total,
  });

  final String printerId;
  final List<KotPrintItem> items;

  /// 1-based, for "1 of 2".
  final int index;
  final int total;
}

/// Category names are matched ignoring case and surrounding spaces.
String? categoryRouteKey(String? name) {
  final k = name?.trim().toLowerCase();
  return (k == null || k.isEmpty) ? null : k;
}

/// Splits a KOT's [items] into one part per printer.
///
/// An item with no route (or a route to a printer that no longer exists) uses
/// the default printer. When no printer can be used at all the result is
/// empty, so the caller can tell the user instead of printing nowhere.
List<KotPart> splitKotByPrinter(
  List<KotPrintItem> items,
  KotRouting routing, {
  required Set<String> usablePrinterIds,
}) {
  if (items.isEmpty) return const [];
  final fallback = usablePrinterIds.contains(routing.defaultPrinterId)
      ? routing.defaultPrinterId
      : null;

  final byPrinter = <String, List<KotPrintItem>>{};
  for (final item in items) {
    String? target;
    if (routing.mode == KotRouteMode.category) {
      final routed = routing.categoryPrinters[item.categoryKey];
      if (routed != null && usablePrinterIds.contains(routed)) target = routed;
    }
    target ??= fallback;
    if (target == null) continue;
    (byPrinter[target] ??= []).add(item);
  }

  final total = byPrinter.length;
  var i = 0;
  return [
    for (final e in byPrinter.entries)
      KotPart(
        printerId: e.key,
        items: List.unmodifiable(e.value),
        index: ++i,
        total: total,
      ),
  ];
}
