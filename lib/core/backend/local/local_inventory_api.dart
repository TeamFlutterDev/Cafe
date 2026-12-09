import 'local_backend_base.dart';

/// Raw materials, recipes and stock.
mixin LocalInventoryApi on LocalBackendBase {
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) => db.rows(
    'SELECT * FROM raw_material WHERE company_id = :c AND is_active = 1 ORDER BY name',
    {'c': companyId},
  );

  Future<void> upsertRawMaterial(Map<String, dynamic> data) =>
      db.save('raw_material', data, upsert: true);

  /// Soft delete: keeps the row and its history, hides it from the list.
  Future<void> deleteRawMaterial(String id) async {
    await db.exec('UPDATE raw_material SET is_active = 0 WHERE id = :id', {'id': id});
  }

  Future<List<Map<String, dynamic>>> getRecipeForVariant(String itemVariantId) => db.rows(
    'SELECT * FROM variant_recipe WHERE item_variant_id = :v',
    {'v': itemVariantId},
  );

  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) {
    if (variantIds.isNotEmpty) {
      return rowsIn('SELECT * FROM variant_recipe WHERE item_variant_id IN ({in})', variantIds);
    }
    return db.rows(
      'SELECT vr.* FROM variant_recipe vr '
      'JOIN raw_material rm ON rm.id = vr.raw_material_id '
      'WHERE rm.company_id = :c',
      {'c': companyId},
    );
  }

  Future<void> upsertRecipeLine(Map<String, dynamic> data) =>
      db.transaction((tx) async {
        final row = Map<String, dynamic>.of(data);
        final variantId = row['item_variant_id'] as String?;
        final materialId = row['raw_material_id'] as String?;
        if (variantId != null && materialId != null) {
          final existing = await tx.one(
            'SELECT id FROM variant_recipe '
            'WHERE item_variant_id = :v AND raw_material_id = :m LIMIT 1 FOR UPDATE',
            {'v': variantId, 'm': materialId},
          );
          if (existing != null) {
            row['id'] = existing['id'];
          }
        }
        await db.save('variant_recipe', row, via: tx, upsert: true);
      });

  Future<void> deleteRecipeLine(String id) async {
    await db.exec('DELETE FROM variant_recipe WHERE id = :id', {'id': id});
  }

  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) async {
    final row = await db.one(
      'SELECT COUNT(*) AS n FROM variant_recipe WHERE raw_material_id = :m',
      {'m': rawMaterialId},
    );
    return (row?['n'] as num?)?.toInt() ?? 0;
  }

  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) async {
    final rows = await db.rows(
      'SELECT * FROM v_current_stock WHERE company_id = :c ORDER BY name',
      {'c': companyId},
    );
    // The view's comparison comes back as 0/1; the app reads a boolean.
    return [
      for (final r in rows) {...r, 'is_low_stock': (r['is_low_stock'] as num?) == 1},
    ];
  }

  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => db.rows(
    'SELECT * FROM stock_ledger WHERE company_id = :c '
    '${rawMaterialId != null ? 'AND raw_material_id = :m ' : ''}'
    '${from != null ? 'AND created_at >= :f ' : ''}'
    '${to != null ? 'AND created_at <= :t ' : ''}'
    'ORDER BY created_at DESC LIMIT ${limit.clamp(1, 5000)}',
    {'c': companyId, 'm': ?rawMaterialId, 'f': ?from, 't': ?to},
  );

  Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) => db.rows(
    'SELECT sl.staff_id, up.user_name AS staff_name, rm.id AS raw_material_id, '
    'rm.name AS raw_material_name, rm.unit, SUM(-sl.qty) AS total_consumed '
    'FROM stock_ledger sl JOIN raw_material rm ON rm.id = sl.raw_material_id '
    'LEFT JOIN user_profiles up ON up.id = sl.staff_id '
    "WHERE sl.company_id = :c AND sl.movement_type = 'consumed' "
    '${staffId != null ? 'AND sl.staff_id = :s ' : ''}'
    '${from != null ? 'AND sl.created_at >= :f ' : ''}'
    '${to != null ? 'AND sl.created_at <= :t ' : ''}'
    'GROUP BY sl.staff_id, up.user_name, rm.id, rm.name, rm.unit',
    {'c': companyId, 's': ?staffId, 'f': ?from, 't': ?to},
  );

  Future<void> submitStockAdjustment({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  }) => db.save('stock_ledger', {
    'id': newId(),
    'company_id': companyId,
    'raw_material_id': rawMaterialId,
    'movement_type': movementType,
    'qty': qty,
    'unit_cost': unitCost,
    'note': note,
    'shift_label': shiftLabel,
    'staff_id': staffId,
  });
}
