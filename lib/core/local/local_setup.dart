/// One-time setup of a restaurant's local database and of each device:
/// check the connection, install the tables, create the restaurant and its
/// first admin, and register the device. Used by the setup screens; all of it
/// runs directly against the restaurant's MySQL.
library;

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../../models/company_settings.dart';
import 'local_db.dart';
import 'local_schema.dart';
import 'password_hasher.dart';

enum DatabaseDiscoveryOutcome {
  /// Scenario 2: 1 RasaBhojan database with an active restaurant found.
  singleRestaurant,

  /// Scenario 3: 2+ RasaBhojan databases found on this MySQL server.
  multipleRestaurants,

  /// Schema installed (`schema_version > 0`), 0 companies registered yet.
  schemaInstalledNoCompany,

  /// Scenario 1B: One or more user databases exist with 0 tables.
  emptyDatabase,

  /// Scenario 1A / Error 1049: No RasaBhojan database or empty DB found yet.
  noDatabaseFound,
}

/// One restaurant (company) stored in a RasaBhojan database.
class CompanyOption {
  const CompanyOption({required this.id, this.name, this.code});

  final String id;
  final String? name;
  final String? code;
}

class DiscoveredDatabase {
  const DiscoveredDatabase({
    required this.name,
    required this.tableCount,
    this.schemaVersion = 0,
    this.companyCount = 0,
    this.companyId,
    this.companyName,
    this.companyCode,
    this.itemCount = 0,
    this.tableMasterCount = 0,
    this.companies = const [],
  });

  final String name;
  final int tableCount;
  final int schemaVersion;
  final int companyCount;
  final String? companyId;
  final String? companyName;
  final String? companyCode;
  final int itemCount;
  final int tableMasterCount;

  /// Every restaurant in this database, oldest first. Two or more means the
  /// user must choose which one this device uses.
  final List<CompanyOption> companies;

  bool get isEmptySchema => tableCount == 0;
  bool get isRasaBhojan => schemaVersion > 0;
  bool get schemaOutdated =>
      isRasaBhojan && schemaVersion < kLocalSchemaVersion;
  bool get hasRestaurant => companyCount > 0;
}

class ServerDiscoveryReport {
  const ServerDiscoveryReport({
    required this.serverVersion,
    required this.latencyMs,
    this.rasaBhojanDbs = const [],
    this.emptyDbs = const [],
    this.ignoredOtherDbs = const [],
    this.requestedManualDatabase,
    this.manualDatabaseMissing = false,
  });

  final String serverVersion;
  final int latencyMs;
  final List<DiscoveredDatabase> rasaBhojanDbs;
  final List<DiscoveredDatabase> emptyDbs;
  final List<String> ignoredOtherDbs;
  final String? requestedManualDatabase;
  final bool manualDatabaseMissing;

  DatabaseDiscoveryOutcome get outcome {
    if (manualDatabaseMissing) return DatabaseDiscoveryOutcome.noDatabaseFound;
    if (rasaBhojanDbs.length > 1) {
      return DatabaseDiscoveryOutcome.multipleRestaurants;
    }
    if (rasaBhojanDbs.length == 1) {
      final only = rasaBhojanDbs.first;
      return only.hasRestaurant
          ? DatabaseDiscoveryOutcome.singleRestaurant
          : DatabaseDiscoveryOutcome.schemaInstalledNoCompany;
    }
    if (emptyDbs.isNotEmpty) return DatabaseDiscoveryOutcome.emptyDatabase;
    return DatabaseDiscoveryOutcome.noDatabaseFound;
  }

  DiscoveredDatabase? get primaryDb =>
      rasaBhojanDbs.isNotEmpty ? rasaBhojanDbs.first : null;
}

class ConnectionReport {
  const ConnectionReport({
    required this.serverVersion,
    required this.database,
    required this.latencyMs,
    required this.schemaVersion,
    required this.companyCount,
    this.existingCompanyName,
    this.existingCompanyCode,
  });

  final String serverVersion;
  final String database;
  final int latencyMs;

  /// 0 = the tables have not been installed yet.
  final int schemaVersion;
  final int companyCount;
  final String? existingCompanyName;
  final String? existingCompanyCode;

  bool get schemaInstalled => schemaVersion > 0;
  bool get schemaOutdated =>
      schemaInstalled && schemaVersion < kLocalSchemaVersion;
  bool get hasRestaurant => companyCount > 0;
}

/// Current local MySQL schema version and privilege status relative to
/// [kLocalSchemaVersion].
class LocalSchemaStatus {
  const LocalSchemaStatus({
    required this.installedVersion,
    required this.requiredVersion,
    required this.canAlterInPlace,
    this.unknownColumns = const {},
    this.error,
  });

  final int installedVersion;
  final int requiredVersion;
  final bool canAlterInPlace;
  final Set<String> unknownColumns;
  final String? error;

  bool get needsUpdate =>
      error == null &&
      (installedVersion < requiredVersion || unknownColumns.isNotEmpty);
}

class RegisteredDevice {
  const RegisteredDevice({
    required this.id,
    required this.code,
    required this.name,
  });

  final String id;

  /// Bill prefix of this device: `P3` for a phone/tablet, `D2` for a PC.
  final String code;
  final String name;
}

class LocalSetup {
  LocalSetup._();

  static const _uuid = Uuid();

  /// Connects and reports what is on the server. Throws a [LocalDbException]
  /// with a plain-language message when it can't.
  static Future<ConnectionReport> testConnection(LocalDbConfig config) async {
    final db = LocalDb(config, poolSize: 1);
    try {
      final watch = Stopwatch()..start();
      final info = await db.one('SELECT VERSION() AS v, DATABASE() AS d');
      watch.stop();
      final schema = await LocalSchema.installedVersion(db);
      var companies = 0;
      String? existingName;
      String? existingCode;
      if (schema > 0) {
        final row = await db.one('SELECT COUNT(*) AS n FROM company_master');
        companies = (row?['n'] as int?) ?? 0;
        if (companies > 0) {
          final first = await db.one(
            'SELECT company_name, company_code FROM company_master ORDER BY created_at LIMIT 1',
          );
          existingName = first?['company_name'] as String?;
          existingCode = first?['company_code'] as String?;
        }
      }
      return ConnectionReport(
        serverVersion: '${info?['v']}',
        database: '${info?['d']}',
        latencyMs: watch.elapsedMilliseconds,
        schemaVersion: schema,
        companyCount: companies,
        existingCompanyName: existingName,
        existingCompanyCode: existingCode,
      );
    } finally {
      await db.close();
    }
  }

  /// Installs (or upgrades) the tables. Needs a user that may CREATE tables.
  static Future<void> installSchema(
    LocalDbConfig config, {
    String? script,
  }) async {
    final db = LocalDb(config, poolSize: 1);
    try {
      await LocalSchema.apply(db, script: script);
    } finally {
      await db.close();
    }
  }

  /// Creates the restaurant, its default settings and the first admin user.
  /// Returns the new company id.
  static Future<String> createRestaurant(
    LocalDb db, {
    required String companyName,
    required String companyCode,
    required bool hasGst,
    required String adminName,
    required String adminUsername,
    required String adminPassword,
    String? adminEmail,
  }) async {
    final name = companyName.trim();
    final code = sanitizePrefix(companyCode);
    final username = adminUsername.trim();
    if (name.isEmpty)
      throw const LocalDbException('Enter the restaurant name.');
    if (code.isEmpty) {
      throw const LocalDbException(
        'Enter a short restaurant code (letters and numbers).',
      );
    }
    if (username.length < 3) {
      throw const LocalDbException(
        'The admin user name needs at least 3 characters.',
      );
    }
    if (adminPassword.length < 6) {
      throw const LocalDbException(
        'The admin password needs at least 6 characters.',
      );
    }

    final companyId = _uuid.v4();
    final userId = _uuid.v4();
    final hash = PasswordHasher.hash(adminPassword);

    await db.transaction((tx) async {
      await db.save('company_master', {
        'id': companyId,
        'company_code': code,
        'company_name': name,
        'has_gst': hasGst,
        'is_verified': true,
      }, via: tx);
      await db.save('company_settings', {
        'id': _uuid.v4(),
        ...CompanySettings.defaultsFor(
          companyId,
          companyCode: code,
          hasGst: hasGst,
        ).toJson(),
      }, via: tx);
      await db.save('user_profiles', {
        'id': userId,
        'company_id': companyId,
        'employee_code': 'ADMIN01',
        'user_name': adminName.trim().isEmpty
            ? 'Administrator'
            : adminName.trim(),
        'username': username,
        'password_hash': hash,
        'user_role': 'admin',
        'user_email': (adminEmail ?? '').trim().isEmpty
            ? null
            : adminEmail!.trim(),
        'user_active': true,
      }, via: tx);
      await db.save('user_permission', {
        'id': _uuid.v4(),
        'user_id': userId,
        'can_view_dashboard': true,
        'can_create_bill': true,
        'can_edit_bill': true,
        'can_cancel_bill': true,
        'can_apply_discount': true,
        'can_manage_items': true,
        'can_manage_tables': true,
        'can_view_reports': true,
        'can_manage_users': true,
        'can_manage_settings': true,
        'can_void_items': true,
        'can_manage_stock': true,
        'can_change_waiter': true,
        'can_give_discount': true,
        'can_cancel_items': true,
        'can_reprint': true,
      }, via: tx);
    });
    return companyId;
  }

  /// The device codes already used by this restaurant.
  static Future<List<RegisteredDevice>> devices(
    LocalDb db,
    String companyId,
  ) async {
    final rows = await db.rows(
      'SELECT id, device_code, name FROM devices WHERE company_id = :c '
      'ORDER BY device_code',
      {'c': companyId},
    );
    return [
      for (final r in rows)
        RegisteredDevice(
          id: r['id'] as String,
          code: r['device_code'] as String,
          name: r['name'] as String,
        ),
    ];
  }

  /// `P` + next number for phones/tablets, `D` + next number for computers.
  static String nextDeviceCode(
    Iterable<String> existing, {
    required bool desktop,
  }) {
    final prefix = desktop ? 'D' : 'P';
    var max = 0;
    for (final c in existing) {
      if (c.startsWith(prefix)) {
        final n = int.tryParse(c.substring(1)) ?? 0;
        if (n > max) max = n;
      }
    }
    return '$prefix${max + 1}';
  }

  /// Registers this device and gives it its bill prefix. Safe if two devices
  /// register at the same moment (the unique code makes one of them retry).
  static Future<RegisteredDevice> registerDevice(
    LocalDb db, {
    required String companyId,
    required String name,
    required bool desktop,
    String platform = 'unknown',
    String? appVersion,
  }) async {
    final label = name.trim();
    if (label.isEmpty) throw const LocalDbException('Give this device a name.');
    for (var attempt = 0; attempt < 6; attempt++) {
      final existing = await devices(db, companyId);
      final code = nextDeviceCode([
        for (final d in existing) d.code,
      ], desktop: desktop);
      final id = _uuid.v4();
      try {
        await db.save('devices', {
          'id': id,
          'company_id': companyId,
          'name': label,
          'platform': platform,
          'device_code': code,
          'app_version': appVersion,
          'last_seen_at': DateTime.now().toUtc(),
        });
        return RegisteredDevice(id: id, code: code, name: label);
      } on LocalDbException catch (e) {
        if (!e.message.contains('already exists'))
          rethrow; // someone took the code
      }
    }
    throw const LocalDbException('Could not get a device code. Try again.');
  }

  /// Reuses an existing device row when re-running setup on the same PC/phone
  /// so its bill prefix (`D1` / `P1`) stays unchanged.
  static Future<RegisteredDevice> reuseDevice(
    LocalDb db, {
    required String deviceId,
    required String name,
    String platform = 'unknown',
    String? appVersion,
  }) async {
    final label = name.trim();
    if (label.isEmpty) throw const LocalDbException('Give this device a name.');
    final existing = await db.one(
      'SELECT id, device_code FROM devices WHERE id = :id',
      {'id': deviceId},
    );
    if (existing == null) {
      throw const LocalDbException('That device is no longer registered.');
    }
    await db.updateWhere(
      'devices',
      {
        'name': label,
        'platform': platform,
        'last_seen_at': DateTime.now().toUtc(),
        if (appVersion != null) 'app_version': appVersion,
      },
      'id = :id',
      {'id': deviceId},
    );
    return RegisteredDevice(
      id: deviceId,
      code: existing['device_code'] as String,
      name: label,
    );
  }

  /// Creates or updates the restricted daily MySQL user (e.g. `pos_app`) with
  /// `SELECT`, `INSERT`, `UPDATE` on the restaurant database and `DELETE` only
  /// on editable non-ledger tables (no `DROP`/`ALTER`/`CREATE` or deleting
  /// finalized bills/KOTs/stock ledger). Returns the restricted [LocalDbConfig].
  static Future<LocalDbConfig> provisionAppUser(
    LocalDb db, {
    required LocalDbConfig adminConfig,
    String appUser = 'pos_app',
    required String appPassword,
  }) async {
    final user = appUser.trim();
    final database = adminConfig.database.trim();
    final ident = RegExp(r'^[a-zA-Z0-9_]+$');
    if (!ident.hasMatch(user)) {
      throw const LocalDbException(
        'App MySQL user name may contain only letters, numbers, and underscores.',
      );
    }
    if (!ident.hasMatch(database)) {
      throw const LocalDbException('Invalid database name.');
    }
    if (appPassword.length < 6) {
      throw const LocalDbException(
        'The restricted app MySQL password needs at least 6 characters.',
      );
    }
    final escapedPw = appPassword
        .replaceAll(r'\', r'\\')
        .replaceAll("'", r"\'");

    const deletableTables = [
      'bill_item',
      'table_cover',
      'item_menu_session',
      'printer',
      'printer_route',
      'variant_recipe',
      'item_master',
      'item_variant',
    ];

    for (final host in const ['localhost', '%']) {
      await db.exec(
        "CREATE USER IF NOT EXISTS '$user'@'$host' IDENTIFIED BY '$escapedPw'",
      );
      await db.exec("ALTER USER '$user'@'$host' IDENTIFIED BY '$escapedPw'");
      await db.exec(
        "GRANT SELECT, INSERT, UPDATE ON `$database`.* TO '$user'@'$host'",
      );
      for (final table in deletableTables) {
        await db.exec(
          "GRANT DELETE ON `$database`.`$table` TO '$user'@'$host'",
        );
      }
    }
    await db.exec('FLUSH PRIVILEGES');

    final restrictedConfig = adminConfig.copyWith(
      user: user,
      password: appPassword,
    );
    // Verify the new restricted login works immediately before saving it.
    final verifyDb = LocalDb(restrictedConfig, poolSize: 1);
    try {
      await verifyDb.one('SELECT 1 AS ok');
    } finally {
      await verifyDb.close();
    }
    return restrictedConfig;
  }

  /// Updates this device's [deviceCode] in MySQL after verifying no other
  /// registered device in the same restaurant already uses it.
  static Future<void> updateDeviceCodeIfUnique(
    LocalDb db, {
    required String companyId,
    required String deviceId,
    required String deviceCode,
  }) async {
    final code = sanitizePrefix(deviceCode, maxLength: 6);
    if (code.isEmpty) {
      throw const LocalDbException('Enter a valid device code (e.g. D1, P1).');
    }
    final clash = await db.one(
      'SELECT id, name FROM devices '
      'WHERE company_id = :c AND device_code = :d AND id <> :id LIMIT 1',
      {'c': companyId, 'd': code, 'id': deviceId},
    );
    if (clash != null) {
      throw LocalDbException(
        'Device code "$code" is already used by "${clash['name']}". Choose another code.',
      );
    }
    await db.updateWhere(
      'devices',
      {'device_code': code},
      'id = :id',
      {'id': deviceId},
    );
  }

  /// Marks the device as seen (shown on the devices list).
  static Future<void> touchDevice(
    LocalDb db,
    String deviceId, {
    String? appVersion,
  }) => db
      .updateWhere(
        'devices',
        {'last_seen_at': DateTime.now().toUtc(), 'app_version': appVersion},
        'id = :id',
        {'id': deviceId},
      )
      .then((_) {});

  /// Checks the active database's installed schema version and whether the
  /// current MySQL user can alter tables in place. Updates [db.schemaOutdated]
  /// and [db.missingSchema].
  static Future<LocalSchemaStatus> inspectSchema(LocalDb db) async {
    // First, because it throws when the server can't be reached, while
    // installedVersion() would report 0 and look like an outdated database.
    final missing = await LocalSchema.missingIn(db);
    final installed = await LocalSchema.installedVersion(db);
    var canAlter = false;
    try {
      final grantRows = await db.rows('SHOW GRANTS FOR CURRENT_USER()');
      final lines = [
        for (final row in grantRows)
          for (final v in row.values)
            if (v is String) v,
      ];
      canAlter = grantsAllowSchemaChanges(lines, db.config.database);
    } on Object {
      canAlter = false;
    }
    db.schemaOutdated.value = installed < kLocalSchemaVersion;
    if (!setEquals(db.missingSchema.value, missing)) {
      db.missingSchema.value = Set.unmodifiable(missing);
    }
    return LocalSchemaStatus(
      installedVersion: installed,
      requiredVersion: kLocalSchemaVersion,
      canAlterInPlace: canAlter,
      unknownColumns: {...db.unknownColumns.value, ...missing},
    );
  }

  /// Parses `SHOW GRANTS FOR CURRENT_USER()` lines and returns true when the
  /// user holds both `CREATE` and `ALTER` (or `ALL PRIVILEGES`) on `*.*` or
  /// [database].
  static bool grantsAllowSchemaChanges(
    Iterable<String> grantLines,
    String database,
  ) {
    final targetDb = database.trim().toLowerCase();
    var hasCreate = false;
    var hasAlter = false;

    for (final raw in grantLines) {
      final upper = raw.toUpperCase();
      final onIdx = upper.indexOf(' ON ');
      final toIdx = upper.indexOf(' TO ', onIdx == -1 ? 0 : onIdx + 4);
      if (onIdx == -1 || toIdx == -1 || !upper.startsWith('GRANT ')) continue;

      final privsPart = upper.substring(6, onIdx);
      final scopePart = raw.substring(onIdx + 4, toIdx).trim();
      final dotIdx = scopePart.indexOf('.');
      if (dotIdx == -1) continue;

      var scopeDb = scopePart.substring(0, dotIdx).trim();
      if (scopeDb.startsWith('`') &&
          scopeDb.endsWith('`') &&
          scopeDb.length >= 2) {
        scopeDb = scopeDb.substring(1, scopeDb.length - 1);
      }
      scopeDb = scopeDb
          .replaceAll(r'\_', '_')
          .replaceAll(r'\%', '%')
          .toLowerCase();
      if (scopeDb != '*' && scopeDb != targetDb) continue;

      if (privsPart.contains('ALL PRIVILEGES')) {
        return true;
      }
      final privs = privsPart
          .split(',')
          .map((p) => p.trim())
          .where((p) => p.isNotEmpty)
          .toSet();
      if (privs.contains('CREATE')) hasCreate = true;
      if (privs.contains('ALTER')) hasAlter = true;
      if (hasCreate && hasAlter) return true;
    }
    return false;
  }

  /// True when [error] looks like MySQL rejecting DDL (`CREATE`/`ALTER`)
  /// because the current user has restricted privileges.
  static bool isSchemaPrivilegeError(Object error) {
    final parts = <String>[error.toString().toLowerCase()];
    if (error is LocalDbException && error.cause != null) {
      parts.add(error.cause.toString().toLowerCase());
    }
    final text = parts.join(' ');
    return text.contains('command denied') ||
        text.contains('1142') ||
        text.contains('1044') ||
        text.contains('access denied');
  }

  static const _systemSchemas = {
    'mysql',
    'information_schema',
    'performance_schema',
    'sys',
  };

  /// Connects using [config] (without requiring a database name unless supplied)
  /// and classifies the MySQL server into one of the preview scenarios
  /// (`noDatabaseFound`, `emptyDatabase`, `singleRestaurant`, `multipleRestaurants`,
  /// or `schemaInstalledNoCompany`).
  static Future<ServerDiscoveryReport> discoverServer(
    LocalDbConfig config,
  ) async {
    final manualDb = config.database.trim();
    if (manualDb.isNotEmpty) {
      try {
        final report = await testConnection(config);
        String? coId;
        var companies = const <CompanyOption>[];
        var itemCount = 0;
        var tableCount = 0;
        if (report.schemaInstalled) {
          final db = LocalDb(config, poolSize: 1);
          try {
            if (report.hasRestaurant) {
              final coRow = await db.one(
                'SELECT id FROM company_master ORDER BY created_at LIMIT 1',
              );
              coId = coRow?['id'] as String?;
              companies = await _listCompanies(db, '`company_master`');
            }
            itemCount = await _safeCount(db, 'item_master');
            tableCount = await _safeCount(db, 'table_master');
          } finally {
            await db.close();
          }
          return ServerDiscoveryReport(
            serverVersion: report.serverVersion,
            latencyMs: report.latencyMs,
            rasaBhojanDbs: [
              DiscoveredDatabase(
                name: report.database,
                tableCount: 1,
                schemaVersion: report.schemaVersion,
                companyCount: report.companyCount,
                companyId: coId,
                companyName: report.existingCompanyName,
                companyCode: report.existingCompanyCode,
                itemCount: itemCount,
                tableMasterCount: tableCount,
                companies: companies,
              ),
            ],
            requestedManualDatabase: manualDb,
          );
        }
        return ServerDiscoveryReport(
          serverVersion: report.serverVersion,
          latencyMs: report.latencyMs,
          emptyDbs: [DiscoveredDatabase(name: report.database, tableCount: 0)],
          requestedManualDatabase: manualDb,
        );
      } on LocalDbException catch (e) {
        if (e.errorCode != 1049) rethrow;
        final probeDb = LocalDb(config.copyWith(database: ''), poolSize: 1);
        try {
          final watch = Stopwatch()..start();
          final info = await probeDb.one('SELECT VERSION() AS v');
          watch.stop();
          return ServerDiscoveryReport(
            serverVersion: '${info?['v'] ?? ''}',
            latencyMs: watch.elapsedMilliseconds,
            requestedManualDatabase: manualDb,
            manualDatabaseMissing: true,
          );
        } finally {
          await probeDb.close();
        }
      }
    }

    final db = LocalDb(config.copyWith(database: ''), poolSize: 1);
    try {
      final watch = Stopwatch()..start();
      final info = await db.one('SELECT VERSION() AS v');
      watch.stop();

      final schemaRows = await db.rows(
        'SELECT s.SCHEMA_NAME AS name, '
        '  COALESCE(t.cnt, 0) AS table_count '
        'FROM information_schema.SCHEMATA s '
        'LEFT JOIN ('
        '  SELECT TABLE_SCHEMA, COUNT(*) AS cnt '
        '  FROM information_schema.TABLES '
        '  GROUP BY TABLE_SCHEMA'
        ') t ON t.TABLE_SCHEMA = s.SCHEMA_NAME '
        'ORDER BY s.SCHEMA_NAME',
      );

      final markerRows = await db.rows(
        'SELECT TABLE_SCHEMA AS db_name, TABLE_NAME AS tbl '
        'FROM information_schema.TABLES '
        "WHERE TABLE_NAME IN ('schema_version', 'company_master')",
      );
      final markers = <String, Set<String>>{};
      for (final r in markerRows) {
        final s = '${r['db_name']}';
        markers.putIfAbsent(s, () => <String>{}).add('${r['tbl']}');
      }

      final rasaBhojan = <DiscoveredDatabase>[];
      final emptyDbs = <DiscoveredDatabase>[];
      final ignored = <String>[];

      for (final row in schemaRows) {
        final name = '${row['name']}';
        if (_systemSchemas.contains(name.toLowerCase())) continue;
        final tableCount = (row['table_count'] as num?)?.toInt() ?? 0;
        if (tableCount == 0) {
          emptyDbs.add(DiscoveredDatabase(name: name, tableCount: 0));
          continue;
        }
        final dbMarkers = markers[name] ?? const {};
        if (!dbMarkers.contains('schema_version') ||
            !dbMarkers.contains('company_master')) {
          ignored.add(name);
          continue;
        }
        final inspected = await _inspectCandidateDatabase(
          db,
          schemaName: name,
          tableCount: tableCount,
        );
        if (inspected != null) {
          rasaBhojan.add(inspected);
        } else {
          ignored.add(name);
        }
      }

      return ServerDiscoveryReport(
        serverVersion: '${info?['v'] ?? ''}',
        latencyMs: watch.elapsedMilliseconds,
        rasaBhojanDbs: rasaBhojan,
        emptyDbs: emptyDbs,
        ignoredOtherDbs: ignored,
      );
    } finally {
      await db.close();
    }
  }

  static Future<DiscoveredDatabase?> _inspectCandidateDatabase(
    LocalDb serverDb, {
    required String schemaName,
    required int tableCount,
  }) async {
    final qName = _quoteIdent(schemaName);
    try {
      final versionRow = await serverDb.one(
        'SELECT MAX(version) AS v FROM $qName.`schema_version`',
      );
      final schemaVer = (versionRow?['v'] as num?)?.toInt() ?? 0;
      if (schemaVer <= 0) return null;

      final cntRow = await serverDb.one(
        'SELECT COUNT(*) AS n FROM $qName.`company_master`',
      );
      final coCount = (cntRow?['n'] as num?)?.toInt() ?? 0;
      String? coId;
      String? coName;
      String? coCode;
      if (coCount > 0) {
        final first = await serverDb.one(
          'SELECT id, company_name, company_code '
          'FROM $qName.`company_master` ORDER BY created_at LIMIT 1',
        );
        coId = first?['id'] as String?;
        coName = first?['company_name'] as String?;
        coCode = first?['company_code'] as String?;
      }
      final companies = coCount > 0
          ? await _listCompanies(serverDb, '$qName.`company_master`')
          : const <CompanyOption>[];
      final items = await _safeCountQualified(serverDb, qName, 'item_master');
      final tables = await _safeCountQualified(serverDb, qName, 'table_master');
      return DiscoveredDatabase(
        name: schemaName,
        tableCount: tableCount,
        schemaVersion: schemaVer,
        companyCount: coCount,
        companyId: coId,
        companyName: coName,
        companyCode: coCode,
        itemCount: items,
        tableMasterCount: tables,
        companies: companies,
      );
    } on Object {
      return null;
    }
  }

  /// Every company in [qualifiedTable] (already quoted), oldest first.
  static Future<List<CompanyOption>> _listCompanies(
    LocalDb db,
    String qualifiedTable,
  ) async {
    final rows = await db.rows(
      'SELECT id, company_name, company_code FROM $qualifiedTable '
      'ORDER BY created_at',
    );
    return [
      for (final r in rows)
        CompanyOption(
          id: '${r['id']}',
          name: r['company_name'] as String?,
          code: r['company_code'] as String?,
        ),
    ];
  }

  static Future<int> _safeCount(LocalDb db, String table) async {
    try {
      final row = await db.one('SELECT COUNT(*) AS n FROM `$table`');
      return (row?['n'] as num?)?.toInt() ?? 0;
    } on Object {
      return 0;
    }
  }

  static Future<int> _safeCountQualified(
    LocalDb db,
    String quotedDb,
    String table,
  ) async {
    try {
      final row = await db.one('SELECT COUNT(*) AS n FROM $quotedDb.`$table`');
      return (row?['n'] as num?)?.toInt() ?? 0;
    } on Object {
      return 0;
    }
  }

  static String _quoteIdent(String ident) => '`${ident.replaceAll('`', '``')}`';

  /// Validates and creates [databaseName] on [serverConfig] (if missing) and
  /// installs the bundled [LocalSchema] tables inside it in one operation.
  static Future<LocalDbConfig> createDatabaseAndInstallTables(
    LocalDbConfig serverConfig, {
    required String databaseName,
    String? script,
  }) async {
    final clean = databaseName.trim();
    if (!RegExp(r'^[a-zA-Z0-9_]{1,64}$').hasMatch(clean)) {
      throw const LocalDbException(
        'Database name may contain only letters, numbers, and underscores (1–64 chars).',
      );
    }
    final rootDb = LocalDb(serverConfig.copyWith(database: ''), poolSize: 1);
    try {
      await rootDb.exec(
        'CREATE DATABASE IF NOT EXISTS `$clean` '
        'CHARACTER SET utf8mb4 COLLATE utf8mb4_unicode_ci',
      );
    } finally {
      await rootDb.close();
    }
    final targetConfig = serverConfig.copyWith(database: clean);
    await installSchema(targetConfig, script: script);
    return targetConfig;
  }

  /// Automatically assigns (or reuses if this device already registered under
  /// [companyId]) the sequential device code (`D1`/`D2` for desktops, `P1`/`P2`
  /// for phones/tablets) silently in the background.
  static Future<RegisteredDevice> autoAssignDevice(
    LocalDb db, {
    required String companyId,
    required bool desktop,
    required String platform,
    String? savedCompanyId,
    String? savedDeviceId,
    String? appVersion,
  }) async {
    final existing = await devices(db, companyId);
    if (savedCompanyId == companyId &&
        savedDeviceId != null &&
        savedDeviceId.isNotEmpty) {
      final match = existing.where((d) => d.id == savedDeviceId).firstOrNull;
      if (match != null) {
        return reuseDevice(
          db,
          deviceId: match.id,
          name: match.name,
          platform: platform,
          appVersion: appVersion,
        );
      }
    }
    final prefix = desktop ? 'D' : 'P';
    var sameTypeCount = 0;
    for (final d in existing) {
      if (d.code.startsWith(prefix)) sameTypeCount++;
    }
    final autoName = desktop
        ? 'Counter ${sameTypeCount + 1}'
        : 'Waiter Phone ${sameTypeCount + 1}';
    return registerDevice(
      db,
      companyId: companyId,
      name: autoName,
      desktop: desktop,
      platform: platform,
      appVersion: appVersion,
    );
  }

  /// Applies [LocalSchema] to the active local database without resetting app
  /// config or signing out. When [adminOverride] is provided, runs the DDL
  /// through a short-lived admin connection and closes it immediately.
  static Future<LocalSchemaStatus> applySchemaInPlace(
    LocalDb activeDb, {
    LocalDbConfig? adminOverride,
    String? script,
  }) async {
    if (adminOverride != null) {
      final adminDb = LocalDb(adminOverride, poolSize: 1);
      try {
        await LocalSchema.apply(adminDb, script: script);
      } finally {
        await adminDb.close();
      }
    } else {
      await LocalSchema.apply(activeDb, script: script);
    }
    activeDb.clearSchemaCache();
    return inspectSchema(activeDb);
  }
}
