import 'package:cafe/core/local/password_hasher.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/master_lists.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'backend_env.dart';
import 'mysql_env.dart';

void main() {
  group('Local backend: people, settings, menu, tables', skip: mysqlSkipReason, () {
    late Env e;
    setUp(() async => e = await Env.create());
    tearDown(() async => e.dispose());

    group('roles and access', () {
      test('a role is saved once per restaurant and read back', () async {
        Map<String, dynamic> role(String name) => {
          'company_id': e.companyId,
          'role_key': 'captain',
          'role_name': name,
          'note': '',
          'base_role': 'waiter',
          'permissions': {'tab.view': 'allow'},
        };
        await e.be.saveAccessRole(role('Captain'));
        await e.be.saveAccessRole(role('Head captain'));
        final rows = await e.be.getAccessRoles(e.companyId);
        expect(rows, hasLength(1));
        expect(rows.single['role_name'], 'Head captain');
        expect(AccessRole.fromRow(rows.single).levels, {'tab.view': AccessLevel.allow});
      });

      test('a user\'s role and own settings are saved and replaced', () async {
        expect(await e.be.getUserAccess(e.adminId), isNull);
        await e.be.saveUserAccess(userId: e.adminId, roleKey: 'captain', overrides: {'rep.view': 'deny'});
        await e.be.saveUserAccess(userId: e.adminId, roleKey: null, overrides: {});
        final row = await e.be.getUserAccess(e.adminId);
        expect(row!['role_key'], isNull);
        expect(levelsFrom(row['overrides']), isEmpty);
        final rows = await e.be.getUserAccessRows([e.adminId, 'nobody']);
        expect(rows.single['user_id'], e.adminId);
        expect(await e.be.getUserAccessRows([]), isEmpty);
      });

      test('a password check approves without signing anyone in', () async {
        final ok = await e.be.verifyPassword(companyId: e.companyId, username: 'AARAV', password: 'secret123');
        expect(ok!['id'], e.adminId);
        expect(ok.containsKey('password_hash'), isFalse);
        expect(await e.be.verifyPassword(companyId: e.companyId, username: 'aarav', password: 'no'), isNull);
        expect(await e.be.verifyPassword(companyId: 'other', username: 'aarav', password: 'secret123'), isNull);
        final status = await e.be.getUserSessionStatus(e.adminId);
        expect(status!['is_login'], isFalse);
      });
    });

    // ─── Sign-in ───────────────────────────────────────────────────────────

    group('sign-in', () {
      test('the right password signs in and returns a profile the app can read', () async {
        final row = await e.be.signInWithUserMaster(input: 'aarav', password: 'secret123');
        final user = UserProfile.fromJson(row);
        expect(user.username, 'aarav');
        expect(user.companyId, e.companyId);
        expect(user.role, 'admin');
        expect(row.containsKey('password_hash'), isFalse);
        expect(row['is_login'], isTrue);
      });

      test('an email address works too, and case does not matter', () async {
        await e.db.exec("UPDATE user_profiles SET user_email = 'a@b.in' WHERE id = :i", {'i': e.adminId});
        final byEmail = await e.be.signInWithUserMaster(input: 'A@B.IN', password: 'secret123', forceLogin: true);
        expect(byEmail['id'], e.adminId);
        final byName = await e.be.signInWithUserMaster(input: 'AARAV', password: 'secret123', forceLogin: true);
        expect(byName['id'], e.adminId);
      });

      test('a wrong password is refused with the Cloud wording', () async {
        await expectLater(
          e.be.signInWithUserMaster(input: 'aarav', password: 'nope'),
          throwsA('Incorrect password. Please try again.'),
        );
      });

      test('an unknown user is refused', () async {
        await expectLater(
          e.be.signInWithUserMaster(input: 'ghost', password: 'x'),
          throwsA(contains('No account found for "ghost"')),
        );
      });

      test('a deactivated user is refused', () async {
        await e.be.forceLogoutUser(e.adminId);
        await expectLater(
          e.be.signInWithUserMaster(input: 'aarav', password: 'secret123'),
          throwsA(contains('deactivated')),
        );
      });

      test('a second sign-in is stopped unless forced', () async {
        await e.be.signInWithUserMaster(input: 'aarav', password: 'secret123');
        await expectLater(
          e.be.signInWithUserMaster(input: 'aarav', password: 'secret123'),
          throwsA('ALREADY_LOGGED_IN'),
        );
        final again = await e.be.signInWithUserMaster(
          input: 'aarav',
          password: 'secret123',
          forceLogin: true,
        );
        expect(again['id'], e.adminId);
      });

      test('signing out is recorded and the session status is readable', () async {
        await e.be.signInWithUserMaster(input: 'aarav', password: 'secret123');
        expect((await e.be.getUserSessionStatus(e.adminId))!['is_login'], isTrue);
        await e.be.setLoginStatus(e.adminId, false);
        final s = (await e.be.getUserSessionStatus(e.adminId))!;
        expect(s['is_login'], isFalse);
        expect(s['user_active'], isTrue);
        expect(s['last_login'], isNotNull);
      });

      test('the password can be changed only with the current one', () async {
        expect(
          await e.be.changePassword(userId: e.adminId, currentPassword: 'wrong', newPassword: 'newpass1'),
          isFalse,
        );
        expect(
          await e.be.changePassword(userId: e.adminId, currentPassword: 'secret123', newPassword: 'newpass1'),
          isTrue,
        );
        await expectLater(
          e.be.signInWithUserMaster(input: 'aarav', password: 'secret123'),
          throwsA(contains('Incorrect')),
        );
        final ok = await e.be.signInWithUserMaster(input: 'aarav', password: 'newpass1');
        expect(ok['id'], e.adminId);
      });
    });

    // ─── Users ─────────────────────────────────────────────────────────────

    group('users', () {
      test('the list never includes password hashes', () async {
        final users = await e.be.getUsersForCompany(e.companyId);
        expect(users, hasLength(1));
        expect(users.single.containsKey('password_hash'), isFalse);
        expect(users.single.containsKey('password'), isFalse);
      });

      test('a new waiter is saved with a hashed password and can sign in', () async {
        final id = e.be.newId();
        await e.be.upsertUserWithPermissions(
          userData: {
            'id': id,
            'company_id': e.companyId,
            'employee_code': 'W01',
            'user_name': 'Priya',
            'username': 'priya',
            'user_role': 'waiter',
            'is_waiter': true,
            'color_slot': 3,
            'password': 'waiter123',
          },
          permissionData: {'can_create_bill': true, 'can_change_waiter': false},
          isNew: true,
        );
        final stored = (await e.db.one('SELECT password_hash FROM user_profiles WHERE id = :i', {'i': id}))!;
        expect(stored['password_hash'], isNot('waiter123'));
        expect(PasswordHasher.verify('waiter123', stored['password_hash'] as String), isTrue);

        final profile = UserProfile.fromJson((await e.be.getUsersForCompany(e.companyId))
            .firstWhere((u) => u['id'] == id));
        expect(profile.isWaiter, isTrue);
        expect(profile.colorSlot, 3);

        final perm = UserPermission.fromJson((await e.be.getUserPermissions(id))!);
        expect(perm.canCreateBill, isTrue);
        expect(perm.canChangeWaiter, isFalse);
        expect(perm.canManageUsers, isFalse);

        final login = await e.be.signInWithUserMaster(input: 'priya', password: 'waiter123');
        expect(login['id'], id);
      });

      test('editing a user without a password keeps the old password', () async {
        await e.be.upsertUserWithPermissions(
          userData: {'id': e.adminId, 'user_name': 'Aarav M'},
          permissionData: {'can_manage_users': true},
          isNew: false,
        );
        final row = (await e.be.getUsersForCompany(e.companyId)).single;
        expect(row['user_name'], 'Aarav M');
        await e.be.signInWithUserMaster(input: 'aarav', password: 'secret123');
      });

      test('editing with a new password replaces it, and permissions update in place', () async {
        await e.be.upsertUserWithPermissions(
          userData: {'id': e.adminId, 'password': 'brandnew1'},
          permissionData: {'can_manage_users': false},
          isNew: false,
        );
        expect(
          UserPermission.fromJson((await e.be.getUserPermissions(e.adminId))!).canManageUsers,
          isFalse,
        );
        final count = await e.db.one('SELECT COUNT(*) AS n FROM user_permission WHERE user_id = :u', {'u': e.adminId});
        expect(count!['n'], 1);
        await e.be.signInWithUserMaster(input: 'aarav', password: 'brandnew1');
      });

      test('a new user needs a password', () async {
        await expectLater(
          e.be.upsertUserWithPermissions(
            userData: {
              'id': e.be.newId(),
              'company_id': e.companyId,
              'employee_code': 'X1',
              'user_name': 'No Pass',
              'username': 'nopass',
              'user_role': 'cashier',
            },
            permissionData: {},
            isNew: true,
          ),
          throwsA(contains('password')),
        );
      });

      test('a failed save leaves no half-created user', () async {
        await expectLater(
          e.be.upsertUserWithPermissions(
            userData: {
              'id': e.be.newId(),
              'company_id': e.companyId,
              'employee_code': 'X2',
              'user_name': 'Dup',
              'username': 'aarav', // already taken
              'user_role': 'cashier',
              'password': 'abcdef',
            },
            permissionData: {},
            isNew: true,
          ),
          throwsA(isA<Object>()),
        );
        expect(await e.be.getUsersForCompany(e.companyId), hasLength(1));
      });

      test('own profile can be updated', () async {
        await e.be.updateOwnProfile(userId: e.adminId, userName: 'Boss', phone: '99999', email: 'x@y.z');
        final r = (await e.be.getUsersForCompany(e.companyId)).single;
        expect([r['user_name'], r['mob_number'], r['user_email']], ['Boss', '99999', 'x@y.z']);
      });

      test('pictures and company sign-up are Cloud features and say so', () async {
        await expectLater(e.be.uploadAvatar(e.adminId, [1], 'png'), throwsA(isA<UnsupportedError>()));
        await expectLater(e.be.uploadItemImage(e.dosa.id, [1], 'png'), throwsA(isA<UnsupportedError>()));
        await expectLater(
          e.be.requestCompanyRegistration(company: {}, owner: {}),
          throwsA(isA<UnsupportedError>()),
        );
      });
    });

    // ─── Company and settings ──────────────────────────────────────────────

    group('company and settings', () {
      test('the company reads into the app model', () async {
        final c = Company.fromJson((await e.be.getCompany(e.companyId))!);
        expect(c.companyName, 'Rasabhojan Cafe');
        expect(c.companyCode, 'CAFE');
        expect(c.hasGst, isTrue);
      });

      test('the company can be updated', () async {
        await e.be.updateCompany(e.companyId, {'phone': '98430', 'gstin': '33AAAAA0000A1Z5', 'city': 'Coimbatore'});
        final c = (await e.be.getCompany(e.companyId))!;
        expect([c['phone'], c['gstin'], c['city']], ['98430', '33AAAAA0000A1Z5', 'Coimbatore']);
      });

      test('HSN codes list in order', () async {
        final rows = await e.be.getCompanyHsns(e.companyId);
        expect(rows.single['hsn_code'], '996331');
        expect(rows.single['gst_rate'], 5.0);
      });

      test('settings read into the app model with the defaults from setup', () async {
        final s = CompanySettings.fromJson((await e.be.getCompanySettings(e.companyId))!);
        expect(s.billPrefix, 'CAFE');
        expect(s.billNumberMode, NumberingMode.common);
        expect(s.discountPresets, [5, 10, 15]);
        expect(s.gstType, GstType.regular);
        expect(s.waiterMode, WaiterMode.ownDevice);
      });

      test('saved settings round-trip, and saving twice keeps one row', () async {
        final s = CompanySettings.fromJson((await e.be.getCompanySettings(e.companyId))!);
        final changed = s.copyWith(
          waiterMode: WaiterMode.mainSystem,
          billNumberMode: NumberingMode.device,
          maxDiscountPercent: 20,
          upiId: 'cafe@upi',
          kotLateMinutes: 12,
        );
        await e.be.saveCompanySettings(changed.toJson());
        await e.be.saveCompanySettings(changed.toJson());
        final back = CompanySettings.fromJson((await e.be.getCompanySettings(e.companyId))!);
        expect(back.waiterMode, WaiterMode.mainSystem);
        expect(back.billNumberMode, NumberingMode.device);
        expect(back.maxDiscountPercent, 20);
        expect(back.upiId, 'cafe@upi');
        expect(back.kotLateMinutes, 12);
        final n = await e.db.one('SELECT COUNT(*) AS n FROM company_settings WHERE company_id = :c', {'c': e.companyId});
        expect(n!['n'], 1);
      });

      test('a restaurant with no settings row still reads as null', () async {
        await e.db.exec('DELETE FROM company_settings');
        expect(await e.be.getCompanySettings(e.companyId), isNull);
        // Saving creates it.
        await e.be.saveCompanySettings(CompanySettings.defaultsFor(e.companyId).toJson());
        expect(await e.be.getCompanySettings(e.companyId), isNotNull);
      });
    });

    // ─── Numbers ───────────────────────────────────────────────────────────

    group('number series', () {
      test('hands out 1, 2, 3 and never repeats, even when asked at once', () async {
        final all = await Future.wait([
          for (var i = 0; i < 12; i++)
            e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: '', periodKey: '2026-27'),
        ]);
        expect(all.toSet().length, 12);
        expect(all.reduce((a, b) => a < b ? a : b), 1);
        expect(all.reduce((a, b) => a > b ? a : b), 12);
        final series = await e.be.getNumberSeries(e.companyId);
        expect(series.single['next_value'], 13);
      });

      test('different series and periods count separately', () async {
        int n(String key, String period, [String dev = '']) => 0;
        expect(n('a', 'b'), 0);
        final a = await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: '', periodKey: '2026-27');
        final b = await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: '', periodKey: '2027-28');
        final c = await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'kot', deviceCode: '', periodKey: '2026-27');
        final d = await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: 'P2', periodKey: '2026-27');
        expect([a, b, c, d], [1, 1, 1, 1]);
        expect(await e.be.getNumberSeries(e.companyId), hasLength(4));
      });

      test('a rolled-back transaction gives its number back', () async {
        await expectLater(
          e.db.transaction((tx) async {
            await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: '', periodKey: 'p', via: tx);
            throw StateError('save failed');
          }),
          throwsA(isA<StateError>()),
        );
        final next = await e.be.nextSeriesNumber(companyId: e.companyId, seriesKey: 'bill', deviceCode: '', periodKey: 'p');
        expect(next, 1);
      });
    });

    // ─── Master lists ──────────────────────────────────────────────────────

    group('categories, sections and timings', () {
      test('a category reads into the model and renaming updates the item labels', () async {
        final catId = e.be.newId();
        await e.be.saveItemCategory({'id': catId, 'company_id': e.companyId, 'name': 'Tiffin', 'color': '#EA580C', 'sort_order': 1});
        await e.be.saveItemGroup({
          'id': e.dosa.id,
          'company_id': e.companyId,
          'item_code': 'DOS',
          'item_name': 'Dosa',
          'category_id': catId,
          'section_label': 'Tiffin',
        });
        final c = ItemCategory.fromJson((await e.be.getItemCategories(e.companyId)).single);
        expect(c.name, 'Tiffin');
        expect(c.color, '#EA580C');
        expect(c.isActive, isTrue);

        await e.be.saveItemCategory({'id': catId, 'company_id': e.companyId, 'name': 'Breakfast'});
        await e.refreshMenu();
        expect(e.dosa.sectionLabel, 'Breakfast');
      });

      test('a section works the same for tables', () async {
        final id = e.be.newId();
        await e.be.saveTableSection({'id': id, 'company_id': e.companyId, 'name': 'AC Hall', 'sort_order': 1});
        await e.be.updateTable(id: e.tableId, tableNumber: 'T1', section: 'AC Hall', sectionId: id, seatingCapacity: 4, isActive: true);
        await e.be.saveTableSection({'id': id, 'company_id': e.companyId, 'name': 'Air-con'});
        final t = (await e.be.getTables(e.companyId)).firstWhere((t) => t['id'] == e.tableId);
        expect(t['section'], 'Air-con');
        expect(CafeTable.fromJson(t).sectionId, id);
        expect(TableSection.fromJson((await e.be.getTableSections(e.companyId)).single).name, 'Air-con');
      });

      test('duplicate category names are refused', () async {
        await e.be.saveItemCategory({'id': e.be.newId(), 'company_id': e.companyId, 'name': 'Tiffin'});
        await expectLater(
          e.be.saveItemCategory({'id': e.be.newId(), 'company_id': e.companyId, 'name': 'Tiffin'}),
          throwsA(isA<Object>()),
        );
      });

      test('timings save, read into the model and link to items', () async {
        final m = e.be.newId();
        final n = e.be.newId();
        await e.be.saveMenuSession({'id': m, 'company_id': e.companyId, 'name': 'Morning', 'start_time': '07:00', 'end_time': '11:30', 'days_mask': 127, 'sort_order': 1});
        await e.be.saveMenuSession({'id': n, 'company_id': e.companyId, 'name': 'Night', 'start_time': '22:00', 'end_time': '02:00', 'days_mask': 31, 'sort_order': 2});
        final sessions = [for (final r in await e.be.getMenuSessions(e.companyId)) MenuSession.fromJson(r)];
        expect(sessions.map((s) => s.name), ['Morning', 'Night']);
        expect(sessions[0].startMinute, 420);
        expect(sessions[1].crossesMidnight, isTrue);
        expect(sessions[1].daysMask, 31);

        await e.be.setItemMenuSessions(companyId: e.companyId, itemId: e.dosa.id, sessionIds: [m, n]);
        expect((await e.be.getItemMenuSessions(e.companyId)).length, 2);
        await e.be.setItemMenuSessions(companyId: e.companyId, itemId: e.dosa.id, sessionIds: [n]);
        final links = await e.be.getItemMenuSessions(e.companyId);
        expect(links.single['menu_session_id'], n);
        await e.be.setItemMenuSessions(companyId: e.companyId, itemId: e.dosa.id, sessionIds: const []);
        expect(await e.be.getItemMenuSessions(e.companyId), isEmpty);
      });

      test('a timing cannot start and end at the same minute', () async {
        await expectLater(
          e.be.saveMenuSession({'id': e.be.newId(), 'company_id': e.companyId, 'name': 'Bad', 'start_time': '07:00', 'end_time': '07:00'}),
          throwsA(isA<Object>()),
        );
      });
    });

    group('printing settings', () {
      test('printers save, list in order and delete (taking their routes with them)', () async {
        final k = e.be.newId();
        final j = e.be.newId();
        await e.be.savePrinter({'id': k, 'company_id': e.companyId, 'name': 'Kitchen', 'connection': 'lan', 'address': '192.168.1.51', 'port': 9100, 'paper': '80', 'sort_order': 1});
        await e.be.savePrinter({'id': j, 'company_id': e.companyId, 'name': 'Juice', 'connection': 'bluetooth', 'address': 'AA:BB', 'paper': '58', 'sort_order': 2});
        final printers = await e.be.getPrinters(e.companyId);
        expect(printers.map((p) => p['name']), ['Kitchen', 'Juice']);
        expect(printers.first['cut_paper'], isTrue);
        expect(printers.first['port'], 9100);

        await e.be.replacePrinterRoutes(companyId: e.companyId, routes: {'beverages': j, 'tiffin': k});
        expect((await e.be.getPrinterRoutes(e.companyId)).length, 2);
        await e.be.replacePrinterRoutes(companyId: e.companyId, routes: {'beverages': j});
        expect((await e.be.getPrinterRoutes(e.companyId)).single['category_key'], 'beverages');

        await e.be.deletePrinter(j);
        expect(await e.be.getPrinterRoutes(e.companyId), isEmpty);
        expect((await e.be.getPrinters(e.companyId)).single['name'], 'Kitchen');
      });

      test('print settings save and read back, creating the row on first save', () async {
        expect(await e.be.getPrintConfig(e.companyId), isNull);
        await e.be.savePrintConfig({'company_id': e.companyId, 'show_fssai': false, 'footer_text': 'Thanks!', 'copies_kot': 2});
        await e.be.savePrintConfig({'company_id': e.companyId, 'kot_route_mode': 'category'});
        final row = (await e.be.getPrintConfig(e.companyId))!;
        expect(row['show_fssai'], isFalse);
        expect(row['footer_text'], 'Thanks!');
        expect(row['copies_kot'], 2);
        expect(row['kot_route_mode'], 'category');
        final n = await e.db.one('SELECT COUNT(*) AS n FROM company_print_config');
        expect(n!['n'], 1);
      });
    });

    // ─── Menu ──────────────────────────────────────────────────────────────

    group('menu', () {
      test('item groups read into the app model with HSN and selling items', () async {
        expect(e.dosa.itemName, 'Dosa');
        expect(e.dosa.hsnCode, '996331');
        expect(e.dosa.gstRate, 5.0);
        expect(e.dosa.variants.map((v) => v.variantName), ['Masala Dosa', 'Plain Dosa']);
        expect(e.masala.isDefault, isTrue);
        expect(e.masala.baseRate, 100.0);
        expect(e.masala.kitchenName, 'M DOSA');
      });

      test('a selling item with no price inherits the group rate', () async {
        expect(e.dosa.effectiveRateFor(e.plain), 80.0);
        expect(e.dosa.effectiveRateFor(e.masala), 100.0);
      });

      test('groups come in display order, all items by name', () async {
        final byOrder = await e.be.getItemGroups(e.companyId);
        expect(byOrder.map((g) => g['item_name']), ['Dosa', 'Filter Coffee']);
        await e.be.saveItemGroup({'id': e.coffee.id, 'company_id': e.companyId, 'item_code': 'COF', 'item_name': 'Filter Coffee', 'display_order': 0});
        expect((await e.be.getItemGroups(e.companyId)).first['item_name'], 'Filter Coffee');
        expect((await e.be.getAllItems(e.companyId)).map((g) => g['item_name']), ['Dosa', 'Filter Coffee']);
      });

      test('only sellable selling items are offered when asked', () async {
        await e.be.upsertVariant({'id': e.plain.id, 'item_id': e.dosa.id, 'variant_name': 'Plain Dosa', 'is_available': false});
        final all = await e.be.getVariantsByGroup(e.dosa.id);
        final sellable = await e.be.getVariantsByGroup(e.dosa.id, onlySellable: true);
        expect(all, hasLength(2));
        expect(sellable.single['variant_name'], 'Masala Dosa');
        expect((sellable.single['company_hsn'] as Map)['hsn_code'], '996331');
      });

      test('only one selling item can be the default', () async {
        await e.be.setDefaultVariant(itemId: e.dosa.id, variantId: e.plain.id);
        await e.refreshMenu();
        expect(e.plain.isDefault, isTrue);
        expect(e.masala.isDefault, isFalse);
        expect(e.dosa.defaultVariantId, e.plain.id);
      });

      test('deleting a selling item or a group removes it', () async {
        await e.be.deleteVariant(e.plain.id);
        expect(await e.be.getVariantsByGroup(e.dosa.id), hasLength(1));
        await e.be.deleteItemMaster(e.dosa.id);
        expect((await e.be.getItemGroups(e.companyId)).map((g) => g['item_name']), ['Filter Coffee']);
      });

      test('fields the database does not have are reported, not lost silently', () async {
        await e.be.saveItemGroup({'id': e.coffee.id, 'company_id': e.companyId, 'item_code': 'COF', 'item_name': 'Filter Coffee', 'brand_new_field': 'x'});
        expect(e.db.unknownColumns.value, contains('item_master.brand_new_field'));
      });
    });

    // ─── Tables ────────────────────────────────────────────────────────────

    group('tables', () {
      test('free tables read into the app model', () async {
        final tables = [for (final r in await e.be.getTables(e.companyId)) CafeTable.fromJson(r)];
        expect(tables.map((t) => t.tableNumber), ['T1', 'T2']);
        expect(tables.every((t) => !t.isOccupied && t.activeOrderTotal == 0), isTrue);
        expect(tables.first.seatingCapacity, 4);
        expect(tables.first.section, 'Main');
      });

      test('a table can be edited and deactivated', () async {
        await e.be.updateTable(id: e.tableId, tableNumber: 'T1A', section: 'Garden', seatingCapacity: 6, isActive: false, sortOrder: 5);
        final t = CafeTable.fromJson((await e.be.getTables(e.companyId)).firstWhere((t) => t['id'] == e.tableId));
        expect([t.tableNumber, t.section, t.seatingCapacity, t.isActive, t.sortOrder], ['T1A', 'Garden', 6, false, 5]);
      });

      test('table numbers are unique', () async {
        await expectLater(
          e.be.createTable(companyId: e.companyId, tableNumber: 'T1', seatingCapacity: 2),
          throwsA(isA<Object>()),
        );
      });

      test('a waiter can be allocated to a table and removed again', () async {
        await e.be.updateTable(id: e.tableId, tableNumber: 'T1', seatingCapacity: 4, isActive: true, allocatedWaiterId: e.adminId, setAllocatedWaiter: true);
        expect(CafeTable.fromJson((await e.be.getTables(e.companyId)).first).allocatedWaiterId, e.adminId);
        await e.be.updateTable(id: e.tableId, tableNumber: 'T1', seatingCapacity: 4, isActive: true, allocatedWaiterId: null, setAllocatedWaiter: true);
        expect(CafeTable.fromJson((await e.be.getTables(e.companyId)).first).allocatedWaiterId, isNull);
      });

      test('a table is occupied only while it has an open sitting', () async {
        expect(await e.be.isTableOccupied(e.tableId), isFalse);
        await e.be.createOrder(companyId: e.companyId, tableId: e.tableId, openedBy: e.adminId);
        expect(await e.be.isTableOccupied(e.tableId), isTrue);
        expect(await e.be.isTableOccupied(e.table2Id), isFalse);
      });

      test('two open sittings on one table are impossible', () async {
        await e.be.createOrder(companyId: e.companyId, tableId: e.tableId, openedBy: e.adminId);
        await expectLater(
          e.be.createOrder(companyId: e.companyId, tableId: e.tableId, openedBy: e.adminId),
          throwsA(isA<Object>()),
        );
      });

      test('an order cannot be opened without a table', () async {
        await expectLater(
          e.be.createOrder(companyId: e.companyId, openedBy: e.adminId),
          throwsA(isA<Exception>()),
        );
      });
    });
  });
}
