import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/local/password_hasher.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mysql_env.dart';

void main() {
  group('PasswordHasher', () {
    test('verifies the right password and rejects the wrong one', () {
      final h = PasswordHasher.hash('s3cret!', rounds: 4);
      expect(h, startsWith(r'$2'));
      expect(PasswordHasher.verify('s3cret!', h), isTrue);
      expect(PasswordHasher.verify('s3cret', h), isFalse);
      expect(PasswordHasher.verify('', h), isFalse);
    });

    test('the same password hashes differently each time', () {
      expect(
        PasswordHasher.hash('same', rounds: 4),
        isNot(PasswordHasher.hash('same', rounds: 4)),
      );
    });

    test('a broken hash never matches (and never throws)', () {
      expect(PasswordHasher.verify('x', ''), isFalse);
      expect(PasswordHasher.verify('x', 'not-a-hash'), isFalse);
      expect(PasswordHasher.verify('plain', 'plain'), isFalse);
    });
  });

  group('device codes', () {
    test('phones are P, computers are D, numbered from 1', () {
      expect(LocalSetup.nextDeviceCode(const [], desktop: false), 'P1');
      expect(LocalSetup.nextDeviceCode(const [], desktop: true), 'D1');
    });

    test('continues after the highest used number', () {
      expect(LocalSetup.nextDeviceCode(['P1', 'P2', 'D1'], desktop: false), 'P3');
      expect(LocalSetup.nextDeviceCode(['P1', 'P5', 'D1'], desktop: false), 'P6');
      expect(LocalSetup.nextDeviceCode(['P1', 'D1', 'D2'], desktop: true), 'D3');
    });
  });

  group('in-app schema privileges & cache', () {
    test('grantsAllowSchemaChanges recognizes ALL PRIVILEGES and CREATE+ALTER', () {
      expect(
        LocalSetup.grantsAllowSchemaChanges([
          "GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION",
        ], 'cafe'),
        isTrue,
      );
      expect(
        LocalSetup.grantsAllowSchemaChanges([
          "GRANT SELECT, INSERT, UPDATE, CREATE, ALTER ON `my\\_cafe`.* TO 'admin'@'%'",
        ], 'my_cafe'),
        isTrue,
      );
      expect(
        LocalSetup.grantsAllowSchemaChanges([
          "GRANT SELECT, INSERT, UPDATE ON `cafe`.* TO 'pos_app'@'%'",
          "GRANT DELETE ON `cafe`.`item_master` TO 'pos_app'@'%'",
        ], 'cafe'),
        isFalse,
      );
      expect(
        LocalSetup.grantsAllowSchemaChanges([
          "GRANT ALL PRIVILEGES ON `other_db`.* TO 'user'@'%'",
        ], 'cafe'),
        isFalse,
      );
    });

    test('isSchemaPrivilegeError detects MySQL DDL permission errors', () {
      expect(
        LocalSetup.isSchemaPrivilegeError(
          const LocalDbException(
            "CREATE command denied to user 'pos_app'@'%' for table 'kot_item'",
          ),
        ),
        isTrue,
      );
      expect(
        LocalSetup.isSchemaPrivilegeError(
          const LocalDbException('Can’t reach the database server.'),
        ),
        isFalse,
      );
    });

    test('LocalDb.clearSchemaCache clears unknownColumns', () {
      final db = LocalDb(
        const LocalDbConfig(host: '127.0.0.1', database: 'cafe', user: 'u', password: 'p'),
      );
      db.noteUnknown('kot_item', ['item_name_snapshot']);
      expect(db.unknownColumns.value, contains('kot_item.item_name_snapshot'));
      db.clearSchemaCache();
      expect(db.unknownColumns.value, isEmpty);
    });
  });

  group('against a real MySQL', skip: mysqlSkipReason, () {
    late LocalDb db;

    setUp(() async {
      db = await freshDatabase();
    });
    tearDown(() async => db.close());

    test('reports an empty database before the tables exist', () async {
      await db.exec('SET FOREIGN_KEY_CHECKS = 0');
      final tables = await db.rows(
        'SELECT TABLE_NAME AS n, TABLE_TYPE AS k FROM information_schema.TABLES WHERE TABLE_SCHEMA = DATABASE()',
      );
      for (final t in tables) {
        await db.exec('DROP ${t['k'] == 'VIEW' ? 'VIEW' : 'TABLE'} `${t['n']}`');
      }
      await db.exec('SET FOREIGN_KEY_CHECKS = 1');

      final report = await LocalSetup.testConnection(testMysqlConfig()!);
      expect(report.schemaInstalled, isFalse);
      expect(report.hasRestaurant, isFalse);
      expect(report.serverVersion, startsWith('8'));
      expect(report.database, 'cafe');
      expect(report.latencyMs, lessThan(2000));

      // Installing from the setup screen fixes that.
      await LocalSetup.installSchema(testMysqlConfig()!, script: schemaScript());
      final after = await LocalSetup.testConnection(testMysqlConfig()!);
      expect(after.schemaVersion, kLocalSchemaVersion);
      expect(after.schemaOutdated, isFalse);
      expect(after.hasRestaurant, isFalse);
    });

    test('a bad connection is explained, not thrown raw', () async {
      await expectLater(
        LocalSetup.testConnection(testMysqlConfig()!.copyWith(password: 'wrong', user: 'nobody')),
        throwsA(isA<LocalDbException>()),
      );
    });

    Future<String> create() => LocalSetup.createRestaurant(
      db,
      companyName: 'Rasabhojan Cafe',
      companyCode: 'cafe',
      hasGst: true,
      adminName: 'Aarav',
      adminUsername: 'aarav',
      adminPassword: 'secret123',
      adminEmail: 'a@b.in',
    );

    test('creating a restaurant makes the company, settings and admin', () async {
      final id = await create();

      final company = await db.one('SELECT * FROM company_master WHERE id = :i', {'i': id});
      expect(company!['company_code'], 'CAFE');
      expect(company['has_gst'], isTrue);

      final settings = await db.one('SELECT * FROM company_settings WHERE company_id = :i', {'i': id});
      expect(settings!['bill_prefix'], 'CAFE');
      expect(settings['gst_type'], 'regular');
      expect(settings['discount_presets'], [5, 10, 15]);
      expect(settings['waiter_mode'], 'own_device');

      final user = await db.one("SELECT * FROM user_profiles WHERE username = 'aarav'");
      expect(user!['user_role'], 'admin');
      expect(user['company_id'], id);
      expect(user['password_hash'], isNot('secret123'));
      expect(PasswordHasher.verify('secret123', user['password_hash'] as String), isTrue);

      final perm = await db.one('SELECT * FROM user_permission WHERE user_id = :u', {'u': user['id']});
      expect(perm!['can_manage_users'], isTrue);
      expect(perm['can_reprint'], isTrue);

      final report = await LocalSetup.testConnection(testMysqlConfig()!);
      expect(report.companyCount, 1);
      expect(report.hasRestaurant, isTrue);
    });

    test('it is all-or-nothing: a bad second step leaves nothing behind', () async {
      await create();
      // Same user name again → the user insert fails → the new company must
      // not be left behind.
      await expectLater(
        LocalSetup.createRestaurant(
          db,
          companyName: 'Second',
          companyCode: 'SEC',
          hasGst: false,
          adminName: 'X',
          adminUsername: 'aarav',
          adminPassword: 'secret123',
        ),
        throwsA(isA<LocalDbException>()),
      );
      final n = await db.one('SELECT COUNT(*) AS n FROM company_master');
      expect(n!['n'], 1);
    });

    test('it checks what the person typed', () async {
      Future<void> bad({String name = 'X', String code = 'X', String user = 'admin', String pass = 'secret123'}) =>
          LocalSetup.createRestaurant(db, companyName: name, companyCode: code, hasGst: true,
              adminName: 'A', adminUsername: user, adminPassword: pass);
      await expectLater(bad(name: ' '), throwsA(isA<LocalDbException>()));
      await expectLater(bad(code: '!!'), throwsA(isA<LocalDbException>()));
      await expectLater(bad(user: 'ab'), throwsA(isA<LocalDbException>()));
      await expectLater(bad(pass: '12345'), throwsA(isA<LocalDbException>()));
    });

    test('a restaurant without GST starts with no GST', () async {
      final id = await LocalSetup.createRestaurant(db, companyName: 'Tea', companyCode: 'TEA',
          hasGst: false, adminName: 'A', adminUsername: 'owner1', adminPassword: 'secret123');
      final s = await db.one('SELECT gst_type FROM company_settings WHERE company_id = :i', {'i': id});
      expect(s!['gst_type'], 'none');
    });

    test('devices get P1, P2, D1 and so on', () async {
      final company = await create();
      final a = await LocalSetup.registerDevice(db, companyId: company, name: 'Counter PC', desktop: true, platform: 'windows');
      final b = await LocalSetup.registerDevice(db, companyId: company, name: 'Waiter 1', desktop: false, platform: 'android');
      final c = await LocalSetup.registerDevice(db, companyId: company, name: 'Waiter 2', desktop: false, platform: 'android');
      expect([a.code, b.code, c.code], ['D1', 'P1', 'P2']);
      final all = await LocalSetup.devices(db, company);
      expect(all.map((d) => d.code), ['D1', 'P1', 'P2']);
      expect(all.map((d) => d.name), containsAll(['Counter PC', 'Waiter 1']));
    });

    test('two devices registering at once get different codes', () async {
      final company = await create();
      final results = await Future.wait([
        for (var i = 0; i < 4; i++)
          LocalSetup.registerDevice(db, companyId: company, name: 'Phone $i', desktop: false),
      ]);
      expect(results.map((d) => d.code).toSet().length, 4);
    });

    test('a device needs a name', () async {
      final company = await create();
      await expectLater(
        LocalSetup.registerDevice(db, companyId: company, name: '  ', desktop: false),
        throwsA(isA<LocalDbException>()),
      );
    });

    test('touching a device records when it was last seen', () async {
      final company = await create();
      final d = await LocalSetup.registerDevice(db, companyId: company, name: 'PC', desktop: true);
      await LocalSetup.touchDevice(db, d.id, appVersion: '2.4.0');
      final r = await db.one('SELECT last_seen_at, app_version FROM devices WHERE id = :i', {'i': d.id});
      expect(r!['app_version'], '2.4.0');
      expect(r['last_seen_at'], isNotNull);
    });
  });
}
