import 'package:flutter_test/flutter_test.dart';
import 'package:cafe/models/master_lists.dart';

void main() {
  group('ItemCategory', () {
    test('reads a database row', () {
      final c = ItemCategory.fromJson({
        'id': 'c1',
        'company_id': 'co',
        'name': 'Tiffin',
        'color': '#EA580C',
        'sort_order': 2,
        'is_active': false,
      });
      expect(c.id, 'c1');
      expect(c.name, 'Tiffin');
      expect(c.color, '#EA580C');
      expect(c.sortOrder, 2);
      expect(c.isActive, isFalse);
    });

    test('defaults missing optional fields', () {
      final c = ItemCategory.fromJson({
        'id': 'c1',
        'company_id': 'co',
        'name': 'Meals',
      });
      expect(c.color, isNull);
      expect(c.sortOrder, 0);
      expect(c.isActive, isTrue);
    });

    test('toJson trims the name and keeps every column', () {
      const c = ItemCategory(
        id: 'c1',
        companyId: 'co',
        name: '  Sweets ',
        color: '#DB2777',
        sortOrder: 3,
      );
      expect(c.toJson(), {
        'id': 'c1',
        'company_id': 'co',
        'name': 'Sweets',
        'color': '#DB2777',
        'sort_order': 3,
        'is_active': true,
      });
    });

    test('copyWith returns a new object', () {
      const c = ItemCategory(id: 'c1', companyId: 'co', name: 'A');
      final d = c.copyWith(name: 'B', isActive: false);
      expect(c.name, 'A');
      expect(d.name, 'B');
      expect(d.isActive, isFalse);
      expect(d.id, 'c1');
    });
  });

  group('TableSection', () {
    test('round-trips through json', () {
      final s = TableSection.fromJson({
        'id': 's1',
        'company_id': 'co',
        'name': 'AC Hall',
        'sort_order': 1,
        'is_active': true,
      });
      expect(s.toJson(), {
        'id': 's1',
        'company_id': 'co',
        'name': 'AC Hall',
        'sort_order': 1,
        'is_active': true,
      });
    });
  });

  group('validateMasterName', () {
    const existing = ['Tiffin', 'Meals'];

    test('rejects an empty name', () {
      expect(validateMasterName('   ', existing), 'Enter a name');
    });

    test('rejects a duplicate, ignoring case and spaces', () {
      expect(
        validateMasterName(' tiffin ', existing),
        '“Tiffin” already exists',
      );
    });

    test('allows keeping the same name when editing', () {
      expect(
        validateMasterName('Tiffin', existing, currentName: 'Tiffin'),
        isNull,
      );
    });

    test('rejects names longer than 40 characters', () {
      expect(validateMasterName('x' * 41, existing), 'Keep it under 40 letters');
    });

    test('accepts a new name', () {
      expect(validateMasterName('Beverages', existing), isNull);
    });
  });

  group('sortedMasters', () {
    test('orders by sort order, then name', () {
      const list = [
        TableSection(id: '1', companyId: 'c', name: 'Garden', sortOrder: 2),
        TableSection(id: '2', companyId: 'c', name: 'AC Hall', sortOrder: 1),
        TableSection(id: '3', companyId: 'c', name: 'Bar', sortOrder: 1),
      ];
      expect(sortedSections(list).map((s) => s.name), [
        'AC Hall',
        'Bar',
        'Garden',
      ]);
    });
  });

  group('isMissingTableError', () {
    test('detects a missing table message from Supabase', () {
      expect(
        isMissingTableError(
          'PostgrestException(message: Could not find the table '
          "'public.item_category' in the schema cache, code: PGRST205)",
        ),
        isTrue,
      );
      expect(
        isMissingTableError('relation "item_category" does not exist'),
        isTrue,
      );
    });

    test('ignores other errors', () {
      expect(isMissingTableError('SocketException: Failed host'), isFalse);
    });
  });
}
