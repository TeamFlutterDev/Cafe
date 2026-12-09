import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mysql_env.dart';

class _RecordingRunner implements SqlRunner {
  final List<String> log = [];

  @override
  Future<List<Map<String, dynamic>>> rows(String sql, [Map<String, dynamic>? params]) async {
    log.add(sql);
    if (sql.contains('information_schema.COLUMNS')) {
      return [
        {'name': 'id', 'extra': ''},
        {'name': 'name', 'extra': ''},
      ];
    }
    if (sql.contains('information_schema.KEY_COLUMN_USAGE')) {
      return [
        {'name': 'id'},
      ];
    }
    return const [];
  }

  @override
  Future<Map<String, dynamic>?> one(String sql, [Map<String, dynamic>? params]) async {
    log.add(sql);
    return null;
  }

  @override
  Future<int> exec(String sql, [Map<String, dynamic>? params]) async {
    log.add(sql);
    return 1;
  }
}

void main() {
  group('pure helpers (no server needed)', () {
    test('values arrive in the shapes the models read', () {
      expect(convertValue(1, 1, '1'), isTrue);
      expect(convertValue(1, 1, '0'), isFalse);
      expect(convertValue(1, 4, '7'), 7); // TINYINT(4) stays a number
      expect(convertValue(3, 11, '42'), 42);
      expect(convertValue(246, 12, '12.50'), 12.5);
      expect(
        convertValue(12, 23, '2026-12-07 12:07:46.087'),
        '2026-12-07T12:07:46.087Z',
      );
      expect(convertValue(245, 0, '[5, 10]'), [5, 10]);
      expect(convertValue(253, 0, 'text'), 'text');
      expect(convertValue(1, 1, null), isNull);
    });

    test('a converted DATETIME parses as UTC', () {
      final d = DateTime.parse(
        convertValue(12, 23, '2026-12-07 12:07:46.087') as String,
      );
      expect(d.isUtc, isTrue);
      expect(d.hour, 12);
    });

    test('parameters are made safe to send', () {
      expect(normalizeParam(true), 1);
      expect(normalizeParam(false), 0);
      expect(normalizeParam(null), isNull);
      expect(normalizeParam([5, 10]), '[5,10]');
      expect(normalizeParam({'a': 1}), '{"a":1}');
      expect(
        normalizeParam(DateTime.utc(2026, 12, 7, 9, 5, 3, 7)),
        '2026-12-07 09:05:03.007',
      );
    });

    test('the schema script splits into whole statements', () {
      final statements = LocalSchema.split(schemaScript());
      expect(statements.length, greaterThan(25));
      expect(statements.every((s) => !s.contains('\n--')), isTrue);
      expect(statements.first, startsWith('SET NAMES'));
      expect(statements.where((s) => s.startsWith('CREATE TABLE')).length, 33);
    });

    test('save and updateWhere inspect schema through `via` (no pool deadlock)', () async {
      // Unreachable port: if writableColumns/primaryKey hit `this.rows` instead
      // of `via.rows`, this would hang/fail trying to connect.
      final db = LocalDb(
        const LocalDbConfig(host: '127.0.0.1', port: 1, database: 'cafe', user: 'u', password: 'p'),
        poolSize: 1,
      );
      final runner = _RecordingRunner();
      await db.save('company_master', {'id': 'c1', 'name': 'Test'}, via: runner, upsert: true);
      await db.updateWhere('company_master', {'name': 'Test 2'}, 'id = :id', {'id': 'c1'}, via: runner);
      expect(runner.log.any((s) => s.contains('information_schema.COLUMNS')), isTrue);
      expect(runner.log.any((s) => s.contains('information_schema.KEY_COLUMN_USAGE')), isTrue);
      expect(runner.log.any((s) => s.startsWith('INSERT INTO `company_master`')), isTrue);
      expect(runner.log.any((s) => s.startsWith('UPDATE `company_master` SET')), isTrue);
      await db.close();
    });

    test('LocalDb exposes queryTimeout and fails fast on unreachable host', () async {
      final db = LocalDb(
        const LocalDbConfig(host: '127.0.0.1', port: 1, database: 'cafe', user: 'u', password: 'p'),
        poolSize: 1,
        connectTimeout: const Duration(seconds: 1),
        queryTimeout: const Duration(seconds: 2),
      );
      expect(db.queryTimeout, const Duration(seconds: 2));
      await expectLater(
        db.one('SELECT 1').timeout(const Duration(seconds: 3)),
        throwsA(isA<LocalDbException>()),
      );
      await db.close();
    });
  });

  group('against a real MySQL', skip: mysqlSkipReason, () {
    late LocalDb db;

    setUpAll(() async => db = await freshDatabase());
    tearDownAll(() async => db.close());

    test('the schema installs all tables and records its version', () async {
      final tables = await db.rows(
        'SELECT COUNT(*) AS n FROM information_schema.TABLES '
        "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_TYPE = 'BASE TABLE'",
      );
      expect(tables.single['n'], 31);
      expect(await LocalSchema.installedVersion(db), kLocalSchemaVersion);
    });

    test('running the schema again is harmless', () async {
      await LocalSchema.apply(db, script: schemaScript());
      expect(await LocalSchema.installedVersion(db), kLocalSchemaVersion);
    });

    test('a database with no schema reports version 0', () async {
      final empty = LocalDb(testMysqlConfig()!);
      await empty.exec('CREATE DATABASE IF NOT EXISTS cafe_empty');
      final cfg = testMysqlConfig()!.copyWith(database: 'cafe_empty');
      final other = LocalDb(cfg);
      expect(await LocalSchema.installedVersion(other), 0);
      await other.close();
      await empty.exec('DROP DATABASE cafe_empty');
      await empty.close();
    });

    test('values read back as the app expects', () async {
      await db.exec(
        "INSERT INTO company_master (id, company_code, company_name, has_gst) "
        "VALUES ('c1', 'CAFE', 'Rasabhojan', 1)",
      );
      final row = (await db.one(
        'SELECT * FROM company_master WHERE id = :id',
        {'id': 'c1'},
      ))!;
      expect(row['has_gst'], isTrue);
      expect(row['is_active'], isTrue);
      expect(row['company_name'], 'Rasabhojan');
      expect(row['country'], 'India');
      expect(DateTime.parse(row['created_at'] as String).isUtc, isTrue);
    });

    test('decimals, JSON and times come back typed', () async {
      await db.exec(
        "INSERT INTO company_settings (id, company_id, discount_presets, "
        "cancel_reasons, payment_modes, manager_approval) VALUES "
        "('s1', 'c1', '[5,10,15]', '[\"A\"]', '[\"cash\"]', '{\"reprint\": true}')",
      );
      final r = (await db.one(
        'SELECT * FROM company_settings WHERE id = :id',
        {'id': 's1'},
      ))!;
      expect(r['discount_presets'], [5, 10, 15]);
      expect(r['manager_approval'], {'reprint': true});
      expect(r['max_discount_percent'], 15.0);
      expect(r['business_day_cutoff'], '04:00:00');
      expect(r['ask_pax'], isTrue);
    });

    test('unicode survives a round trip', () async {
      await db.exec(
        'UPDATE company_master SET address = :a WHERE id = :id',
        {'a': 'தோசை ₹ café', 'id': 'c1'},
      );
      final r = await db.one(
        'SELECT address FROM company_master WHERE id = :id',
        {'id': 'c1'},
      );
      expect(r!['address'], 'தோசை ₹ café');
    });

    test('quotes in values cannot break the query', () async {
      const tricky = "O'Brien'; DROP TABLE company_master; --";
      await db.exec(
        'UPDATE company_master SET company_name = :n WHERE id = :id',
        {'n': tricky, 'id': 'c1'},
      );
      final r = await db.one(
        'SELECT company_name FROM company_master WHERE id = :id',
        {'id': 'c1'},
      );
      expect(r!['company_name'], tricky);
    });

    test('a transaction commits when it succeeds', () async {
      await db.transaction((tx) async {
        await tx.exec(
          "INSERT INTO company_hsn (id, company_id, hsn_code) VALUES ('h1', 'c1', '9963')",
        );
        await tx.exec(
          "INSERT INTO company_hsn (id, company_id, hsn_code) VALUES ('h2', 'c1', '9964')",
        );
      });
      final n = await db.one('SELECT COUNT(*) AS n FROM company_hsn');
      expect(n!['n'], 2);
    });

    test('a transaction undoes everything when it fails', () async {
      await expectLater(
        db.transaction((tx) async {
          await tx.exec(
            "INSERT INTO company_hsn (id, company_id, hsn_code) VALUES ('h3', 'c1', '9965')",
          );
          throw StateError('boom');
        }),
        throwsA(isA<Object>()),
      );
      final n = await db.one(
        "SELECT COUNT(*) AS n FROM company_hsn WHERE id = 'h3'",
      );
      expect(n!['n'], 0);
    });

    test('a duplicate gives a plain message', () async {
      await expectLater(
        db.exec(
          "INSERT INTO company_hsn (id, company_id, hsn_code) VALUES ('h9', 'c1', '9963')",
        ),
        throwsA(
          isA<LocalDbException>().having(
            (e) => e.message,
            'message',
            contains('already exists'),
          ),
        ),
      );
    });

    test('many queries at once share the pool without mixing up', () async {
      final small = LocalDb(testMysqlConfig()!, poolSize: 2);
      final results = await Future.wait([
        for (var i = 0; i < 20; i++)
          small.one('SELECT :n AS n, SLEEP(0.01) AS s', {'n': i}),
      ]);
      expect([for (final r in results) r!['n']], [for (var i = 0; i < 20; i++) i]);
      await small.close();
    });

    test('a failed query does not poison the connection', () async {
      await expectLater(db.rows('SELECT * FROM no_such_table'), throwsA(isA<LocalDbException>()));
      final r = await db.one('SELECT 1 AS ok');
      expect(r!['ok'], 1);
    });

    test('save() writes only columns that exist and reports the rest', () async {
      await db.save('company_hsn', {
        'id': 'h4',
        'company_id': 'c1',
        'hsn_code': '9966',
        'gst_rate': 5,
        'no_such_column': 'x',
      });
      final r = await db.one("SELECT * FROM company_hsn WHERE id = 'h4'");
      expect(r!['gst_rate'], 5.0);
      expect(db.unknownColumns.value, contains('company_hsn.no_such_column'));
    });

    test('save(upsert) updates the row and leaves other columns alone', () async {
      await db.save('company_hsn', {
        'id': 'h4',
        'company_id': 'c1',
        'hsn_code': '9966',
        'description': 'Restaurant',
      }, upsert: true);
      final r = await db.one("SELECT * FROM company_hsn WHERE id = 'h4'");
      expect(r!['description'], 'Restaurant');
      expect(r['hsn_code'], '9966');
      expect(r['gst_rate'], 5.0);
    });

    test('save never writes a generated column', () async {
      final cols = await db.writableColumns('table_session');
      expect(cols, isNot(contains('open_table_key')));
      expect(await db.writableColumns('item_variant'), isNot(contains('default_key')));
      expect(await db.writableColumns('bill_master'), isNot(contains('open_cover_key')));
    });

    test('updateWhere changes matching rows', () async {
      final n = await db.updateWhere(
        'company_hsn',
        {'is_active': false},
        'company_id = :c',
        {'c': 'c1'},
      );
      expect(n, greaterThanOrEqualTo(1));
      final r = await db.one("SELECT is_active FROM company_hsn WHERE id = 'h1'");
      expect(r!['is_active'], isFalse);
    });

    test('only one table session can be open on a table', () async {
      await db.exec("INSERT INTO user_profiles (id, company_id, employee_code, user_name, username, password_hash, user_role) VALUES ('u1', 'c1', 'E1', 'Admin', 'admin', 'x', 'admin')");
      await db.exec("INSERT INTO table_master (id, company_id, table_number) VALUES ('t1', 'c1', 'T1')");
      await db.exec("INSERT INTO table_session (id, table_id, opened_by, company_id) VALUES ('s1', 't1', 'u1', 'c1')");
      await expectLater(
        db.exec("INSERT INTO table_session (id, table_id, opened_by, company_id) VALUES ('s2', 't1', 'u1', 'c1')"),
        throwsA(isA<LocalDbException>()),
      );
      await db.exec("UPDATE table_session SET status = 'billed' WHERE id = 's1'");
      await db.exec("INSERT INTO table_session (id, table_id, opened_by, company_id) VALUES ('s2', 't1', 'u1', 'c1')");
    });

    test('a wrong password is explained', () async {
      final bad = LocalDb(testMysqlConfig()!.copyWith(user: 'nobody', password: 'wrong'));
      await expectLater(
        bad.one('SELECT 1'),
        throwsA(
          isA<LocalDbException>().having(
            (e) => e.message,
            'message',
            contains('user name or password'),
          ),
        ),
      );
      await bad.close();
    });

    test('an unreachable server is explained', () async {
      final cfg = testMysqlConfig()!.copyWith(port: 1);
      final bad = LocalDb(cfg, connectTimeout: const Duration(seconds: 2));
      await expectLater(
        bad.one('SELECT 1'),
        throwsA(
          isA<LocalDbException>().having(
            (e) => e.message,
            'message',
            anyOf(contains('Can’t reach'), contains('did not answer')),
          ),
        ),
      );
      await bad.close();
    });

    test('save() inside a transaction does not deadlock when poolSize is 1', () async {
      final one = LocalDb(testMysqlConfig()!, poolSize: 1);
      await one.transaction((tx) async {
        await one.save('company_hsn', {
          'id': 'h_pool1',
          'company_id': 'c1',
          'hsn_code': '9977',
          'gst_rate': 5,
        }, via: tx, upsert: true);
        await one.updateWhere('company_hsn', {'gst_rate': 12}, 'id = :id', {'id': 'h_pool1'}, via: tx);
      }).timeout(const Duration(seconds: 5));
      final r = await one.one("SELECT gst_rate FROM company_hsn WHERE id = 'h_pool1'");
      expect(r!['gst_rate'], 12.0);
      await one.close();
    });
  });
}
