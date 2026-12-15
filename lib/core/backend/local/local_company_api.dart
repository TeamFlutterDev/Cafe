import '../../local/local_db.dart';
import 'local_backend_base.dart';

/// Company, settings, numbering and the small master lists.
mixin LocalCompanyApi on LocalBackendBase {
  // ─── Company ───────────────────────────────────────────────────────────────

  Future<Map<String, dynamic>?> getCompany(String companyId) =>
      db.one('SELECT * FROM company_master WHERE id = :id', {'id': companyId});

  Future<void> updateCompany(String companyId, Map<String, dynamic> data) async {
    await db.updateWhere('company_master', data, 'id = :id', {'id': companyId});
  }

  Future<void> saveCompanyHsn(Map<String, dynamic> data) =>
      db.save('company_hsn', data, upsert: true);

  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) => db.rows(
    'SELECT * FROM company_hsn WHERE company_id = :c ORDER BY hsn_code',
    {'c': companyId},
  );

  // ─── Settings and numbering ────────────────────────────────────────────────

  Future<Map<String, dynamic>?> getCompanySettings(String companyId) => db.one(
    'SELECT * FROM company_settings WHERE company_id = :c',
    {'c': companyId},
  );

  Future<void> saveCompanySettings(Map<String, dynamic> data) async {
    final companyId = data['company_id'] as String;
    final existing = await db.one(
      'SELECT id FROM company_settings WHERE company_id = :c',
      {'c': companyId},
    );
    await db.save(
      'company_settings',
      {...data, 'id': (existing?['id'] as String?) ?? newId()},
      upsert: true,
    );
  }

  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) => db.rows(
    'SELECT * FROM number_series WHERE company_id = :c '
    'ORDER BY series_key, device_code',
    {'c': companyId},
  );

  /// Hands out the next number of a series, one at a time, even when several
  /// devices ask at once (the row is locked until the transaction ends).
  ///
  /// Pass [via] to take the number inside the caller's transaction: then a
  /// failed save also gives the number back, so bills never skip a number.
  Future<int> nextSeriesNumber({
    required String companyId,
    required String seriesKey,
    required String deviceCode,
    required String periodKey,
    SqlRunner? via,
  }) {
    Future<int> run(SqlRunner tx) async {
      final p = {'c': companyId, 'k': seriesKey, 'd': deviceCode, 'p': periodKey};
      await tx.exec(
        // Creates the counter, or locks the existing one for writing at once.
        // INSERT IGNORE would only share-lock it, and two devices upgrading
        // that lock deadlock each other.
        'INSERT INTO number_series (company_id, series_key, device_code, period_key, next_value) '
        'VALUES (:c, :k, :d, :p, 1) ON DUPLICATE KEY UPDATE next_value = next_value',
        p,
      );
      final row = await tx.one(
        'SELECT next_value FROM number_series '
        'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p FOR UPDATE',
        p,
      );
      final value = row!['next_value'] as int;
      await tx.exec(
        'UPDATE number_series SET next_value = :n '
        'WHERE company_id = :c AND series_key = :k AND device_code = :d AND period_key = :p',
        {...p, 'n': value + 1},
      );
      return value;
    }

    return via != null ? run(via) : db.transaction(run);
  }

  // ─── Categories and sections ───────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getItemCategories(String companyId) => db.rows(
    'SELECT * FROM item_category WHERE company_id = :c ORDER BY sort_order, name',
    {'c': companyId},
  );

  /// Saves the category, then keeps the old `section_label` text of its
  /// items in step with the (possibly renamed) name.
  Future<void> saveItemCategory(Map<String, dynamic> data) => db.transaction((tx) async {
    await db.save('item_category', data, via: tx, upsert: true);
    await tx.exec(
      'UPDATE item_master SET section_label = :n WHERE category_id = :id',
      {'n': data['name'], 'id': data['id']},
    );
  });

  Future<List<Map<String, dynamic>>> getTableSections(String companyId) => db.rows(
    'SELECT * FROM table_section WHERE company_id = :c ORDER BY sort_order, name',
    {'c': companyId},
  );

  Future<void> saveTableSection(Map<String, dynamic> data) => db.transaction((tx) async {
    await db.save('table_section', data, via: tx, upsert: true);
    await tx.exec(
      'UPDATE table_master SET section = :n WHERE section_id = :id',
      {'n': data['name'], 'id': data['id']},
    );
  });

  // ─── Menu timings ──────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) => db.rows(
    'SELECT * FROM menu_session WHERE company_id = :c ORDER BY sort_order, name',
    {'c': companyId},
  );

  Future<void> saveMenuSession(Map<String, dynamic> data) =>
      db.save('menu_session', data, upsert: true);

  Future<List<Map<String, dynamic>>> getItemMenuSessions(String companyId) => db.rows(
    'SELECT item_id, menu_session_id FROM item_menu_session WHERE company_id = :c',
    {'c': companyId},
  );

  /// Adds the ticked timings, then removes the ones no longer ticked.
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) => db.transaction((tx) async {
    for (final id in sessionIds) {
      await tx.exec(
        'INSERT IGNORE INTO item_menu_session (item_id, menu_session_id, company_id) '
        'VALUES (:i, :s, :c)',
        {'i': itemId, 's': id, 'c': companyId},
      );
    }
    if (sessionIds.isEmpty) {
      await tx.exec('DELETE FROM item_menu_session WHERE item_id = :i', {'i': itemId});
    } else {
      final names = [for (var i = 0; i < sessionIds.length; i++) ':s$i'];
      await tx.exec(
        'DELETE FROM item_menu_session WHERE item_id = :i AND menu_session_id NOT IN (${names.join(', ')})',
        {'i': itemId, for (var i = 0; i < sessionIds.length; i++) 's$i': sessionIds[i]},
      );
    }
  });

  // ─── Buffet Master ─────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId) =>
      db.rows(
        'SELECT * FROM buffet_session WHERE company_id = :c ORDER BY sort_order, name',
        {'c': companyId},
      );

  Future<void> saveBuffetSession(Map<String, dynamic> data) =>
      db.save('buffet_session', data, upsert: true);

  Future<void> deleteBuffetSession(String sessionId) => db.exec(
    'DELETE FROM buffet_session WHERE id = :id',
    {'id': sessionId},
  );

  // ─── Session-Wise Item Closures ────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) => db.rows(
    businessDate == null
        ? 'SELECT * FROM item_session_closure WHERE company_id = :c ORDER BY updated_at DESC'
        : 'SELECT * FROM item_session_closure WHERE company_id = :c AND business_date = :d ORDER BY updated_at DESC',
    {'c': companyId, if (businessDate != null) 'd': businessDate},
  );

  Future<void> saveSessionItemClosure(Map<String, dynamic> data) =>
      db.transaction((tx) async {
        final rawVar = (data['variant_id'] as String?)?.trim();
        final variantId = (rawVar == null || rawVar.isEmpty) ? null : rawVar;
        final existing = await tx.one(
          variantId == null
              ? 'SELECT id FROM item_session_closure '
                    'WHERE company_id = :c AND item_id = :i '
                    "AND (variant_id IS NULL OR variant_id = '') "
                    'AND menu_session_id = :s AND business_date = :d '
                    'LIMIT 1'
              : 'SELECT id FROM item_session_closure '
                    'WHERE company_id = :c AND item_id = :i AND variant_id = :v '
                    'AND menu_session_id = :s AND business_date = :d '
                    'LIMIT 1',
          {
            'c': data['company_id'],
            'i': data['item_id'],
            if (variantId != null) 'v': variantId,
            's': data['menu_session_id'],
            'd': data['business_date'],
          },
        );
        DateTime? dt(Object? v) => v is DateTime
            ? v.toUtc()
            : (v is String && v.isNotEmpty ? DateTime.tryParse(v)?.toUtc() : null);

        final row = <String, dynamic>{
          ...data,
          if (existing != null) 'id': existing['id'],
          'variant_id': variantId,
          'is_closed': (data['is_closed'] == true || data['is_closed'] == 1)
              ? 1
              : 0,
          'closed_at': dt(data['closed_at']) ?? DateTime.now().toUtc(),
          'reopened_at': dt(data['reopened_at']),
          'updated_at': DateTime.now().toUtc(),
        };
        await db.save('item_session_closure', row, via: tx, upsert: true);
      });

  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) async {
    final now = DateTime.now().toUtc();
    await db.exec(
      'UPDATE item_session_closure '
      'SET is_closed = 0, reopened_at = :now, reopened_by_name = :by, updated_at = :now '
      'WHERE company_id = :c AND menu_session_id = :s AND business_date = :d AND is_closed = 1',
      {
        'now': now,
        'by': reopenedByName,
        'c': companyId,
        's': menuSessionId,
        'd': businessDate,
      },
    );
  }

  // ─── Printing ──────────────────────────────────────────────────────────────

  Future<List<Map<String, dynamic>>> getPrinters(String companyId) => db.rows(
    'SELECT * FROM printer WHERE company_id = :c ORDER BY sort_order, name',
    {'c': companyId},
  );

  Future<void> savePrinter(Map<String, dynamic> data) =>
      db.save('printer', data, upsert: true);

  Future<void> deletePrinter(String printerId) async {
    await db.exec('DELETE FROM printer WHERE id = :id', {'id': printerId});
  }

  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId) => db.rows(
    'SELECT category_key, printer_id FROM printer_route WHERE company_id = :c',
    {'c': companyId},
  );

  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) => db.transaction((tx) async {
    for (final e in routes.entries) {
      await tx.exec(
        'INSERT INTO printer_route (company_id, category_key, printer_id) VALUES (:c, :k, :p) '
        'ON DUPLICATE KEY UPDATE printer_id = VALUES(printer_id)',
        {'c': companyId, 'k': e.key, 'p': e.value},
      );
    }
    final existing = await tx.rows(
      'SELECT category_key FROM printer_route WHERE company_id = :c',
      {'c': companyId},
    );
    for (final r in existing) {
      final key = r['category_key'] as String;
      if (!routes.containsKey(key)) {
        await tx.exec(
          'DELETE FROM printer_route WHERE company_id = :c AND category_key = :k',
          {'c': companyId, 'k': key},
        );
      }
    }
  });

  Future<Map<String, dynamic>?> getPrintConfig(String companyId) => db.one(
    'SELECT * FROM company_print_config WHERE company_id = :c',
    {'c': companyId},
  );

  Future<void> savePrintConfig(Map<String, dynamic> data) =>
      db.transaction((tx) async {
        final companyId = data['company_id'] as String;
        final existing = await tx.one(
          'SELECT id FROM company_print_config WHERE company_id = :c LIMIT 1 FOR UPDATE',
          {'c': companyId},
        );
        if (existing == null) {
          await db.save(
            'company_print_config',
            {...data, 'id': newId()},
            via: tx,
          );
        } else {
          await db.updateWhere(
            'company_print_config',
            data,
            'company_id = :c',
            {'c': companyId},
            via: tx,
          );
        }
      });
}
