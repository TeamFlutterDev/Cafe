/// Direct connection from the app to the restaurant's own MySQL server
/// (Local mode). No backend server in between: every query is SQL sent over
/// the restaurant network, over TLS.
///
/// - A small pool of connections, so several screens can query at once.
/// - Values come back in the shapes the app's models already read from
///   Supabase: TINYINT(1) → bool, DECIMAL → double, DATETIME → UTC ISO text,
///   JSON → decoded.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:mysql_client/exception.dart';
import 'package:mysql_client/mysql_client.dart';

class LocalDbConfig {
  const LocalDbConfig({
    required this.host,
    required this.database,
    required this.user,
    required this.password,
    this.port = 3306,
    this.secure = true,
  });

  final String host;
  final int port;
  final String database;
  final String user;
  final String password;

  /// TLS. MySQL 8 signs in with `caching_sha2_password`, which this driver
  /// only supports over TLS — so this stays on.
  final bool secure;

  LocalDbConfig copyWith({
    String? host,
    int? port,
    String? database,
    String? user,
    String? password,
  }) => LocalDbConfig(
    host: host ?? this.host,
    port: port ?? this.port,
    database: database ?? this.database,
    user: user ?? this.user,
    password: password ?? this.password,
    secure: secure,
  );

  @override
  String toString() => '$user@$host:$port/$database';
}

/// A database problem in words a person can act on.
class LocalDbException implements Exception {
  const LocalDbException(this.message, {this.cause, this.errorCode});
  final String message;
  final Object? cause;
  final int? errorCode;

  @override
  String toString() => message;
}

/// Something that can run SQL: the pool itself, or one open transaction.
abstract interface class SqlRunner {
  Future<List<Map<String, dynamic>>> rows(String sql, [Map<String, dynamic>? params]);
  Future<Map<String, dynamic>?> one(String sql, [Map<String, dynamic>? params]);

  /// Runs INSERT / UPDATE / DELETE; returns the rows changed.
  Future<int> exec(String sql, [Map<String, dynamic>? params]);
}

// MySQL column type codes (see the protocol docs).
const _tTiny = 1;
const _tDecimalTypes = {0, 246, 4, 5};
const _tIntTypes = {2, 3, 8, 9, 13};
const _tDateTimeTypes = {7, 12, 17, 18};
const _tJson = 245;

/// Converts a parameter into something safe to send.
dynamic normalizeParam(dynamic v) {
  if (v == null) return null;
  if (v is bool) return v ? 1 : 0;
  if (v is DateTime) return _mysqlDateTime(v);
  if (v is Map || v is List) return jsonEncode(v);
  return v;
}

String _mysqlDateTime(DateTime d) {
  final u = d.toUtc();
  String p(int n, [int w = 2]) => n.toString().padLeft(w, '0');
  return '${p(u.year, 4)}-${p(u.month)}-${p(u.day)} '
      '${p(u.hour)}:${p(u.minute)}:${p(u.second)}.${p(u.millisecond, 3)}';
}

/// Converts one column value into the Dart shape the models expect.
dynamic convertValue(int typeCode, int length, String? raw) {
  if (raw == null) return null;
  if (typeCode == _tTiny) {
    // TINYINT(1) is the app's boolean.
    final n = int.tryParse(raw) ?? 0;
    return length == 1 ? n != 0 : n;
  }
  if (_tIntTypes.contains(typeCode)) return int.tryParse(raw) ?? raw;
  if (_tDecimalTypes.contains(typeCode)) return double.tryParse(raw) ?? raw;
  if (_tDateTimeTypes.contains(typeCode)) {
    // The session runs in UTC, so a plain DATETIME is a UTC instant.
    final iso = raw.replaceFirst(' ', 'T');
    return iso.endsWith('Z') ? iso : '${iso}Z';
  }
  if (typeCode == _tJson) {
    try {
      return jsonDecode(raw);
    } on FormatException {
      return raw;
    }
  }
  return raw;
}

List<Map<String, dynamic>> _toMaps(IResultSet result) {
  final cols = result.cols.toList();
  return [
    for (final row in result.rows)
      () {
        final raw = row.assoc();
        final map = <String, dynamic>{};
        for (final c in cols) {
          map[c.name] = convertValue(c.type.intVal, c.length, raw[c.name]);
        }
        return map;
      }(),
  ];
}

Future<List<Map<String, dynamic>>> _run(
  MySQLConnection c,
  String sql,
  Map<String, dynamic>? params,
  Duration timeout,
) async {
  final p = params == null
      ? null
      : {for (final e in params.entries) e.key: normalizeParam(e.value)};
  final result = await c.execute(sql, p).timeout(timeout);
  return _toMaps(result);
}

Future<int> _runExec(
  MySQLConnection c,
  String sql,
  Map<String, dynamic>? params,
  Duration timeout,
) async {
  final p = params == null
      ? null
      : {for (final e in params.entries) e.key: normalizeParam(e.value)};
  final result = await c.execute(sql, p).timeout(timeout);
  return result.affectedRows.toInt();
}

class _TxRunner implements SqlRunner {
  _TxRunner(this._c, this._timeout);
  final MySQLConnection _c;
  final Duration _timeout;

  @override
  Future<List<Map<String, dynamic>>> rows(String sql, [Map<String, dynamic>? params]) =>
      _run(_c, sql, params, _timeout);

  @override
  Future<Map<String, dynamic>?> one(String sql, [Map<String, dynamic>? params]) async {
    final r = await _run(_c, sql, params, _timeout);
    return r.isEmpty ? null : r.first;
  }

  @override
  Future<int> exec(String sql, [Map<String, dynamic>? params]) =>
      _runExec(_c, sql, params, _timeout);
}

class LocalDb implements SqlRunner {
  LocalDb(
    this.config, {
    this.poolSize = 6,
    this.connectTimeout = const Duration(seconds: 8),
    this.queryTimeout = const Duration(seconds: 15),
  });

  final LocalDbConfig config;
  final int poolSize;
  final Duration connectTimeout;
  final Duration queryTimeout;

  final List<MySQLConnection> _idle = [];
  final Queue<Completer<MySQLConnection>> _waiters = Queue();
  int _open = 0;
  bool _closed = false;

  bool get isClosed => _closed;

  Future<MySQLConnection> _connect() async {
    MySQLConnection? c;
    try {
      c = await MySQLConnection.createConnection(
        host: config.host,
        port: config.port,
        userName: config.user,
        password: config.password,
        databaseName: config.database.trim().isEmpty ? null : config.database.trim(),
        secure: config.secure,
      );
      await c.connect(timeoutMs: connectTimeout.inMilliseconds);
      // All times are stored and read as UTC.
      await c.execute("SET time_zone = '+00:00'").timeout(connectTimeout);
      await c.execute('SET NAMES utf8mb4').timeout(connectTimeout);
      return c;
    } on MySQLServerException catch (e) {
      if (c != null) unawaited(c.close().catchError((Object _) {}));
      throw LocalDbException(_serverMessage(e), cause: e, errorCode: e.errorCode);
    } on Object catch (e) {
      if (c != null) unawaited(c.close().catchError((Object _) {}));
      throw LocalDbException(_friendly(e), cause: e);
    }
  }

  Future<MySQLConnection> _acquire() async {
    if (_closed) throw const LocalDbException('The database connection is closed.');
    while (_idle.isNotEmpty) {
      final c = _idle.removeLast();
      if (c.connected) return c;
      _open--;
    }
    if (_open < poolSize) {
      _open++;
      try {
        return await _connect();
      } on Object {
        _open--;
        rethrow;
      }
    }
    final waiter = Completer<MySQLConnection>();
    _waiters.add(waiter);
    try {
      return await waiter.future.timeout(queryTimeout);
    } on TimeoutException catch (e) {
      _waiters.remove(waiter);
      throw LocalDbException(_friendly(e), cause: e);
    }
  }

  Completer<MySQLConnection>? _nextActiveWaiter() {
    while (_waiters.isNotEmpty) {
      final w = _waiters.removeFirst();
      if (!w.isCompleted) return w;
    }
    return null;
  }

  void _release(MySQLConnection c, {bool broken = false}) {
    if (broken || !c.connected) {
      _open--;
      unawaited(c.close().catchError((Object _) {}));
      // Let a waiter try again with a fresh connection.
      final w = _nextActiveWaiter();
      if (w != null) {
        _open++;
        _connect().then((fresh) {
          if (w.isCompleted) {
            // Waiter timed out while connecting; keep or discard cleanly.
            if (!_closed && fresh.connected && _idle.length < poolSize) {
              _idle.add(fresh);
            } else {
              _open--;
              unawaited(fresh.close().catchError((Object _) {}));
            }
          } else {
            w.complete(fresh);
          }
        }, onError: (Object e) {
          _open--;
          if (!w.isCompleted) w.completeError(e);
        });
      }
      return;
    }
    final w = _nextActiveWaiter();
    if (w != null) {
      w.complete(c);
    } else {
      _idle.add(c);
    }
  }

  Future<T> _with<T>(Future<T> Function(MySQLConnection c) fn) async {
    final c = await _acquire();
    var broken = false;
    try {
      return await fn(c);
    } on MySQLServerException catch (e) {
      throw LocalDbException(_serverMessage(e), cause: e);
    } on LocalDbException {
      rethrow;
    } on MySQLException catch (e) {
      broken = _isConnectionLoss(e);
      throw LocalDbException(_friendly(e), cause: e);
    } on SocketException catch (e) {
      broken = true;
      throw LocalDbException(_friendly(e), cause: e);
    } on TimeoutException catch (e) {
      broken = true;
      throw LocalDbException(_friendly(e), cause: e);
    } finally {
      // Anything else was thrown by the caller's own code inside a
      // transaction: it passes through untouched (after the rollback).
      _release(c, broken: broken);
    }
  }

  @override
  Future<List<Map<String, dynamic>>> rows(String sql, [Map<String, dynamic>? params]) =>
      _with((c) => _run(c, sql, params, queryTimeout));

  @override
  Future<Map<String, dynamic>?> one(String sql, [Map<String, dynamic>? params]) async {
    final r = await rows(sql, params);
    return r.isEmpty ? null : r.first;
  }

  @override
  Future<int> exec(String sql, [Map<String, dynamic>? params]) =>
      _with((c) => _runExec(c, sql, params, queryTimeout));

  /// Runs [action] as one transaction: everything inside is saved together,
  /// or — if anything throws — none of it is.
  ///
  /// When devices save at the same moment MySQL may abort one of them to
  /// break a deadlock. That one was fully undone, so [action] is simply run
  /// again: it must not change anything outside the database.
  Future<T> transaction<T>(Future<T> Function(SqlRunner tx) action) async {
    final txTimeout = queryTimeout * 2;
    final elapsed = Stopwatch()..start();
    for (var attempt = 1; ; attempt++) {
      try {
        return await _with(
          (c) => c
              .transactional((conn) => action(_TxRunner(conn, queryTimeout)))
              .timeout(txTimeout),
        );
      } on LocalDbException catch (e) {
        if (attempt >= _maxAttempts ||
            elapsed.elapsed >= _maxRetryWindow ||
            !_isLockConflict(e.cause)) {
          rethrow;
        }
        // Wait a little, differently each time, so they don't collide again.
        await Future<void>.delayed(
          Duration(milliseconds: 20 * attempt + _jitter.nextInt(30)),
        );
      }
    }
  }

  static const _maxAttempts = 8;
  static const _maxRetryWindow = Duration(seconds: 20);
  static final _jitter = Random();

  /// 1213 = deadlock, 1205 = waited too long for a lock.
  static bool _isLockConflict(Object? cause) =>
      cause is MySQLServerException &&
      (cause.errorCode == 1213 || cause.errorCode == 1205);

  Future<void> close() async {
    _closed = true;
    for (final c in _idle) {
      await c.close().catchError((Object _) {});
    }
    _idle.clear();
    for (final w in _waiters) {
      w.completeError(const LocalDbException('The database connection is closed.'));
    }
    _waiters.clear();
  }

  // ─── Writing rows from the app's maps ─────────────────────────────────────

  static final _ident = RegExp(r'^[a-z][a-z0-9_]*$');

  /// Inserts (or, with [upsert], inserts-or-updates by PRIMARY KEY) one row
  /// from [data]. Only columns that exist are written; the rest are reported
  /// through [unknownColumns]. Generated columns are never written.
  ///
  /// Upsert only matches the primary key: a clash on any other unique key
  /// (say a duplicate name) is an error, never a silent overwrite of a
  /// different row.
  Future<void> save(
    String table,
    Map<String, dynamic> data, {
    SqlRunner? via,
    bool upsert = false,
  }) async {
    assert(_ident.hasMatch(table), 'bad table name $table');
    final runner = via ?? this;
    final cols = await writableColumns(table, via: runner);
    final known = <String, dynamic>{};
    final unknown = <String>[];
    data.forEach((k, v) => cols.contains(k) ? known[k] = v : unknown.add(k));
    if (unknown.isNotEmpty) noteUnknown(table, unknown);
    if (known.isEmpty) return;

    final keys = known.keys.toList();
    final colsSql = keys.map((k) => '`$k`').join(', ');
    final valsSql = keys.map((k) => ':$k').join(', ');

    if (upsert) {
      final pk = await primaryKey(table, via: runner);
      if (pk.isNotEmpty && pk.every(known.containsKey)) {
        final changing = keys.where((k) => !pk.contains(k)).toList();
        if (changing.isEmpty) {
          await runner.exec(
            'INSERT IGNORE INTO `$table` ($colsSql) VALUES ($valsSql)',
            known,
          );
          return;
        }
        final updates = changing.map((k) => '`$k` = VALUES(`$k`)').join(', ');
        await runner.exec(
          'INSERT INTO `$table` ($colsSql) VALUES ($valsSql) '
          'ON DUPLICATE KEY UPDATE $updates',
          known,
        );
        return;
      }
    }
    await runner.exec(
      'INSERT INTO `$table` ($colsSql) VALUES ($valsSql)',
      known,
    );
  }

  final Map<String, List<String>> _primaryKeys = {};

  /// The PRIMARY KEY columns of [table], in order.
  Future<List<String>> primaryKey(String table, {SqlRunner? via}) async {
    final cached = _primaryKeys[table];
    if (cached != null) return cached;
    final rows = await (via ?? this).rows(
      'SELECT COLUMN_NAME AS name FROM information_schema.KEY_COLUMN_USAGE '
      "WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = :t AND CONSTRAINT_NAME = 'PRIMARY' "
      'ORDER BY ORDINAL_POSITION',
      {'t': table},
    );
    return _primaryKeys[table] = [for (final r in rows) r['name'] as String];
  }

  /// `UPDATE table SET ... WHERE [where]` from a map; same column rules as
  /// [save]. [where] uses its own named parameters in [whereParams].
  Future<int> updateWhere(
    String table,
    Map<String, dynamic> data,
    String where,
    Map<String, dynamic> whereParams, {
    SqlRunner? via,
  }) async {
    assert(_ident.hasMatch(table), 'bad table name $table');
    final runner = via ?? this;
    final cols = await writableColumns(table, via: runner);
    final known = <String, dynamic>{};
    final unknown = <String>[];
    data.forEach((k, v) => cols.contains(k) ? known[k] = v : unknown.add(k));
    if (unknown.isNotEmpty) noteUnknown(table, unknown);
    if (known.isEmpty) return 0;
    final sets = known.keys.map((k) => '`$k` = :set_$k').join(', ');
    return runner.exec(
      'UPDATE `$table` SET $sets WHERE $where',
      {for (final e in known.entries) 'set_${e.key}': e.value, ...whereParams},
    );
  }

  // ─── Column helper (used to write only columns that exist) ────────────────

  final Map<String, Set<String>> _columns = {};

  /// True when MySQL's `information_schema.COLUMNS.EXTRA` marks a computed
  /// generated column (`VIRTUAL GENERATED` / `STORED GENERATED`). Must not
  /// match `DEFAULT_GENERATED`, which MySQL 8 emits for `DEFAULT CURRENT_TIMESTAMP`.
  @visibleForTesting
  static bool isGeneratedExtra(String? extra) {
    final upper = (extra ?? '').toUpperCase();
    return upper.contains('VIRTUAL GENERATED') ||
        upper.contains('STORED GENERATED');
  }

  /// Writable columns of [table] (generated columns excluded).
  Future<Set<String>> writableColumns(String table, {SqlRunner? via}) async {
    final cached = _columns[table];
    if (cached != null) return cached;
    final rows = await (via ?? this).rows(
      'SELECT COLUMN_NAME AS name, EXTRA AS extra FROM information_schema.COLUMNS '
      'WHERE TABLE_SCHEMA = DATABASE() AND TABLE_NAME = :t',
      {'t': table},
    );
    final cols = {
      for (final r in rows)
        if (!isGeneratedExtra(r['extra'] as String?)) r['name'] as String,
    };
    return _columns[table] = cols;
  }

  /// Fields the app sent that the database has no column for (the database
  /// is older than the app). They are not saved; Settings shows a notice.
  final ValueNotifier<Set<String>> unknownColumns = ValueNotifier(const {});

  /// True when the connected local database reports a `schema_version` older
  /// than the app expects. Updated by [LocalSetup.inspectSchema].
  final ValueNotifier<bool> schemaOutdated = ValueNotifier(false);

  /// Tables (`table`) and columns (`table.column`) the app needs that this
  /// database does not have. Updated by [LocalSetup.inspectSchema].
  final ValueNotifier<Set<String>> missingSchema = ValueNotifier(const {});

  void noteUnknown(String table, Iterable<String> keys) {
    final merged = {...unknownColumns.value, for (final k in keys) '$table.$k'};
    if (merged.length != unknownColumns.value.length) {
      unknownColumns.value = Set.unmodifiable(merged);
    }
  }

  /// Drops cached column lists and clears pending unknown-column warnings
  /// (used after upgrading the local MySQL schema in place).
  void clearSchemaCache() {
    _columns.clear();
    if (unknownColumns.value.isNotEmpty) {
      unknownColumns.value = const {};
    }
  }
}

bool _isConnectionLoss(Object e) {
  final t = e.toString().toLowerCase();
  return t.contains('socket') ||
      t.contains('connection closed') ||
      t.contains('broken pipe') ||
      t.contains('connection reset') ||
      t.contains('not connected');
}

String _serverMessage(MySQLServerException e) {
  switch (e.errorCode) {
    case 1045:
      return 'The database refused the user name or password.';
    case 1049:
      return 'The database name was not found on the server.';
    case 1062:
      return 'That already exists. (${e.message})';
    case 1451:
    case 1452:
      return 'That is still in use, or refers to something that does not '
          'exist. (${e.message})';
    default:
      return e.message;
  }
}

String _friendly(Object e) {
  final t = e.toString();
  final lower = t.toLowerCase();
  // For an unknown user MySQL asks the client to switch to `sha256_password`,
  // which this driver can't do: it really means "wrong user or password".
  if (lower.contains('sha256_password') ||
      lower.contains('unsupported generic packet')) {
    return 'The database refused the user name or password.';
  }
  if (lower.contains('timeout') || lower.contains('timed out')) {
    return 'The database server did not answer in time. Check that it is on '
        'and on the same Wi-Fi.';
  }
  if (lower.contains('refused') ||
      lower.contains('unreachable') ||
      lower.contains('no route') ||
      lower.contains('failed host lookup')) {
    return 'Can’t reach the database server. Check the IP address, that '
        'MySQL is running, and that port 3306 is allowed in the firewall.';
  }
  if (lower.contains('handshake') || lower.contains('tls') || lower.contains('ssl')) {
    return 'Could not make a secure connection to the database. ($t)';
  }
  if (lower.contains('caching_sha2')) {
    return 'The database needs a secure (TLS) connection for this user.';
  }
  return t;
}
