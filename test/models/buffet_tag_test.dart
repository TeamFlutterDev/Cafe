import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('saved buffet lines (no item id) are buffet; normal items are not', () {
    expect(const CoverLine('Breakfast', 2, 449, billItemId: 'b1').isBuffet, true);
    expect(
      const CoverLine('Tea', 1, 30, billItemId: 'b2', itemId: 'i1').isBuffet,
      false,
    );
  });

  test('enriched table rows flag only sessions with a buffet order', () {
    List<Map<String, dynamic>> rows(Set<String> buffet) => buildEnrichedTableRows(
      tables: [
        {'id': 't1', 'company_id': 'c', 'table_number': 'T1'},
        {'id': 't2', 'company_id': 'c', 'table_number': 'T2'},
      ],
      openSessions: [
        {'id': 's1', 'table_id': 't1'},
        {'id': 's2', 'table_id': 't2'},
      ],
      totals: const {},
      openBills: const {},
      printed: const {},
      covers: const {},
      paxTotals: const {},
      buffetSessions: buffet,
    );
    final r = rows({'s1'});
    expect(CafeTable.fromJson(r[0]).isBuffet, true);
    expect(CafeTable.fromJson(r[1]).isBuffet, false);
    expect(CafeTable.fromJson(rows(const {})[0]).isBuffet, false);
  });
}
