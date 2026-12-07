import 'package:cafe/core/backend/local/local_mysql_backend.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/local/password_hasher.dart';
import 'package:cafe/models/models.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'mysql_env.dart';

/// A fresh restaurant on a real MySQL: company, admin, a table and a small
/// menu, all created through the backend itself.
class Env {
  Env._(this.db, this.be);

  final LocalDb db;
  final LocalMySqlBackend be;

  late String companyId;
  late String adminId;
  late String tableId;
  late String table2Id;

  /// Item group "Dosa" with variants.
  late Item dosa;
  late ItemVariant masala;
  late ItemVariant plain;
  late Item coffee;

  static Future<Env> create({bool menu = true}) async {
    SharedPreferences.setMockInitialValues({});
    PasswordHasher.defaultRounds = 4;
    final db = await freshDatabase();
    final be = LocalMySqlBackend(db);
    final e = Env._(db, be);
    e.companyId = await LocalSetup.createRestaurant(
      db,
      companyName: 'Rasabhojan Cafe',
      companyCode: 'CAFE',
      hasGst: true,
      adminName: 'Aarav',
      adminUsername: 'aarav',
      adminPassword: 'secret123',
    );
    e.adminId =
        (await db.one("SELECT id FROM user_profiles WHERE username = 'aarav'"))!['id'] as String;
    await be.createTable(companyId: e.companyId, tableNumber: 'T1', seatingCapacity: 4);
    await be.createTable(companyId: e.companyId, tableNumber: 'T2', seatingCapacity: 2);
    final tables = await be.getTables(e.companyId);
    e.tableId = tables.firstWhere((t) => t['table_number'] == 'T1')['id'] as String;
    e.table2Id = tables.firstWhere((t) => t['table_number'] == 'T2')['id'] as String;
    if (menu) await e._seedMenu();
    return e;
  }

  Future<void> _seedMenu() async {
    final hsnId = be.newId();
    await db.save('company_hsn', {
      'id': hsnId,
      'company_id': companyId,
      'hsn_code': '996331',
      'gst_rate': 5,
      'cgst_rate': 2.5,
      'sgst_rate': 2.5,
    });
    final dosaId = be.newId();
    await be.saveItemGroup({
      'id': dosaId,
      'company_id': companyId,
      'item_code': 'DOS',
      'item_name': 'Dosa',
      'base_rate': 80,
      'has_variants': true,
      'is_taxable': true,
      'hsn_id': hsnId,
      'section_label': 'Tiffin',
      'display_order': 1,
    });
    final masalaId = be.newId();
    final plainId = be.newId();
    await be.upsertVariant({
      'id': masalaId,
      'item_id': dosaId,
      'variant_name': 'Masala Dosa',
      'base_rate': 100,
      'is_default': true,
      'kitchen_name': 'M DOSA',
      'hsn_id': hsnId,
    });
    await be.upsertVariant({
      'id': plainId,
      'item_id': dosaId,
      'variant_name': 'Plain Dosa',
      'base_rate': 0, // inherits the group rate (80)
      'display_order': 1,
      'hsn_id': hsnId,
    });
    final coffeeId = be.newId();
    await be.saveItemGroup({
      'id': coffeeId,
      'company_id': companyId,
      'item_code': 'COF',
      'item_name': 'Filter Coffee',
      'base_rate': 30,
      'is_taxable': false,
      'section_label': 'Beverages',
      'display_order': 2,
    });
    await be.upsertVariant({
      'id': be.newId(),
      'item_id': coffeeId,
      'variant_name': 'Default',
      'base_rate': 0,
      'is_default': true,
    });
    await refreshMenu();
  }

  /// Re-reads the menu through the backend and the app's own models.
  Future<void> refreshMenu() async {
    final groups = [
      for (final r in await be.getItemGroups(companyId)) Item.fromJson(r),
    ];
    dosa = groups.firstWhere((g) => g.itemName == 'Dosa');
    coffee = groups.firstWhere((g) => g.itemName == 'Filter Coffee');
    masala = dosa.variants.firstWhere((v) => v.variantName == 'Masala Dosa');
    plain = dosa.variants.firstWhere((v) => v.variantName == 'Plain Dosa');
  }

  CartItem cart(Item item, ItemVariant? variant, int qty, {String? notes}) =>
      CartItem(item: item, variant: variant, qty: qty, notes: notes);

  Future<void> dispose() => db.close();
}
