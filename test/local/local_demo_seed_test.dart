import 'dart:io';

import 'package:cafe/core/backend/local/local_mysql_backend.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/password_hasher.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:flutter_test/flutter_test.dart';

import 'mysql_env.dart';

void main() {
  final seedSql = File('assets/sql/local_demo_seed.sql').readAsStringSync();

  group('Local demo seed script validation', () {
    test('splits cleanly into executable SQL statements without stray semicolons', () {
      final statements = LocalSchema.split(seedSql);
      expect(statements.length, greaterThanOrEqualTo(25));
      for (final s in statements) {
        expect(s.trim(), isNotEmpty);
        expect(s.toUpperCase(), anyOf(startsWith('SET '), startsWith('INSERT '), startsWith('UPDATE ')));
      }
    });

    test('contains 10 tables, 5 users, 3 timings, 10 groups, 27 variants', () {
      final tableIds = RegExp(r"'33333333-3333-4333-8333-3333333310\d\d'")
          .allMatches(seedSql)
          .map((m) => m.group(0))
          .toSet();
      expect(tableIds, hasLength(10));

      final userIds = RegExp(r"'22222222-2222-4222-8222-2222222220\d\d'")
          .allMatches(seedSql)
          .map((m) => m.group(0))
          .toSet();
      expect(userIds, hasLength(5));

      expect(seedSql, contains("'Morning'"));
      expect(seedSql, contains("'Afternoon'"));
      expect(seedSql, contains("'Dinner'"));

      final groupIds = RegExp(r"'55555555-5555-4555-8555-5555555500\d\d'")
          .allMatches(seedSql)
          .map((m) => m.group(0))
          .toSet();
      expect(groupIds, hasLength(10));

      final variantIds = RegExp(r"'66666666-6666-4666-8666-66666666\d{4}'")
          .allMatches(seedSql)
          .map((m) => m.group(0))
          .toSet();
      expect(variantIds, hasLength(27));
    });

    test('all referenced menu and logo assets exist on disk', () {
      final paths = RegExp(r"'(assets/[^']+\.(?:jpg|png))'")
          .allMatches(seedSql)
          .map((m) => m.group(1)!)
          .toSet();
      expect(paths.length, greaterThanOrEqualTo(37));
      for (final p in paths) {
        final file = File(p);
        expect(file.existsSync(), isTrue, reason: 'Missing asset: $p');
        expect(file.lengthSync(), greaterThan(1000), reason: 'Empty asset: $p');
      }
    });

    test('seeded bcrypt password hashes verify cleanly with PasswordHasher', () {
      const credentials = {
        'admin': 'Admin@123',
        'manager': 'Manager@123',
        'cashier': 'Cashier@123',
        'ravi': 'Waiter@123',
        'priya': 'Waiter@123',
      };
      for (final entry in credentials.entries) {
        final pattern = RegExp(
          "'${entry.key}',\\s*'(\\\$2[ab]\\\$\\d+\\\$[^']+)'",
        );
        final match = pattern.firstMatch(seedSql);
        expect(match, isNotNull, reason: 'Hash missing for ${entry.key}');
        final hash = match!.group(1)!;
        expect(
          PasswordHasher.verify(entry.value, hash),
          isTrue,
          reason: 'Hash verification failed for ${entry.key}',
        );
      }
    });
  });

  group('Local demo seed on real MySQL', skip: mysqlSkipReason, () {
    test('installs schema + demo seed and serves every module via LocalMySqlBackend', () async {
      final db = await freshDatabase();
      try {
        await LocalSchema.apply(db, script: seedSql);
        // Re-running must be idempotent.
        await LocalSchema.apply(db, script: seedSql);

        final be = LocalMySqlBackend(db);
        const companyId = '11111111-1111-4111-8111-111111111101';

        final company = await be.getCompany(companyId);
        expect(company?['company_code'], 'DEMO');

        final users = await be.getUsersForCompany(companyId);
        expect(users, hasLength(5));

        final login = await be.signInWithUserMaster(
          input: 'admin',
          password: 'Admin@123',
        );
        expect(login['username'], 'admin');

        final tables = await be.getTables(companyId);
        expect(tables, hasLength(10));
        expect(
          tables.where((t) => t['is_occupied'] == true).length,
          3,
        );
        expect(
          tables.where((t) => t['has_printed_bill'] == true).length,
          1,
        );

        final groups = [
          for (final r in await be.getItemGroups(companyId)) Item.fromJson(r),
        ];
        expect(groups, hasLength(10));
        expect(groups.every((g) => (g.imageUrl ?? '').startsWith('assets/')), isTrue);
        final allVariants = groups.expand((g) => g.variants).toList();
        expect(allVariants, hasLength(27));
        expect(
          allVariants.every((v) => (v.imageUrl ?? '').startsWith('assets/')),
          isTrue,
        );

        final sessions = [
          for (final r in await be.getMenuSessions(companyId))
            MenuSession.fromJson(r),
        ];
        expect(sessions.map((s) => s.name), ['Morning', 'Afternoon', 'Dinner']);

        final kots = await be.getActiveKots(companyId);
        expect(kots.length, greaterThanOrEqualTo(4));

        final bills = await be.getBills(companyId);
        expect(bills.length, greaterThanOrEqualTo(15));

        final printers = await be.getPrinters(companyId);
        expect(printers, hasLength(3));

        final stock = await be.getCurrentStock(companyId);
        expect(stock, hasLength(12));
      } finally {
        await db.close();
      }
    });
  });
}
