/// Models for Step 11 offline outbox, sync status, and device tracking.
library;

import 'dart:convert';
import 'dart:io' show SocketException;
import 'dart:async' show TimeoutException;

import 'package:mysql_client/exception.dart';

import 'local_db.dart';

enum SyncConnectionState { synced, waiting, offline }

enum SyncMutationKind { upsert, deleteById }

/// One atomic row mutation inside a queued outbox batch.
class SyncMutation {
  const SyncMutation.upsert({
    required this.table,
    required this.data,
  }) : kind = SyncMutationKind.upsert,
       id = null;

  const SyncMutation.deleteById({
    required this.table,
    required String this.id,
  }) : kind = SyncMutationKind.deleteById,
       data = const {};

  final SyncMutationKind kind;
  final String table;
  final Map<String, dynamic> data;
  final String? id;

  Map<String, dynamic> toJson() => switch (kind) {
    SyncMutationKind.upsert => {'op': 'upsert', 'table': table, 'data': data},
    SyncMutationKind.deleteById => {'op': 'delete', 'table': table, 'id': id},
  };

  factory SyncMutation.fromJson(Map<String, dynamic> json) {
    final op = json['op'] as String? ?? 'upsert';
    final table = json['table'] as String;
    if (op == 'delete') {
      return SyncMutation.deleteById(table: table, id: json['id'] as String);
    }
    return SyncMutation.upsert(
      table: table,
      data: Map<String, dynamic>.from(json['data'] as Map),
    );
  }
}

/// One queued transaction (Bill, KOT, Edit, Stock, etc.) waiting to push.
class SyncOutboxItem {
  const SyncOutboxItem({
    required this.id,
    required this.companyId,
    required this.entityType,
    required this.displayNumber,
    required this.details,
    required this.operations,
    required this.status,
    required this.attempts,
    required this.createdAt,
    this.lastError,
    this.syncedAt,
  });

  final String id;
  final String companyId;
  final String entityType;
  final String displayNumber;
  final String details;
  final List<SyncMutation> operations;

  /// `'pending'`, `'failed'`, or `'synced'`.
  final String status;
  final int attempts;
  final String? lastError;
  final DateTime createdAt;
  final DateTime? syncedAt;

  bool get isFailed => status == 'failed';
  bool get isSynced => status == 'synced';

  factory SyncOutboxItem.fromRow(Map<String, dynamic> row) {
    final rawOps = jsonDecode(row['payload_json'] as String) as List<dynamic>;
    final rawSyncedAt = row['synced_at'] as String?;
    return SyncOutboxItem(
      id: row['id'] as String,
      companyId: row['company_id'] as String,
      entityType: row['entity_type'] as String,
      displayNumber: row['display_number'] as String,
      details: row['details'] as String,
      operations: [
        for (final op in rawOps)
          SyncMutation.fromJson(Map<String, dynamic>.from(op as Map)),
      ],
      status: row['status'] as String? ?? 'pending',
      attempts: (row['attempts'] as num?)?.toInt() ?? 0,
      lastError: row['last_error'] as String?,
      createdAt: DateTime.parse(row['created_at'] as String).toUtc(),
      syncedAt: rawSyncedAt == null || rawSyncedAt.isEmpty
          ? null
          : DateTime.parse(rawSyncedAt).toUtc(),
    );
  }
}

/// One device registered for the restaurant, with its latest sync health.
class DeviceInfo {
  const DeviceInfo({
    required this.id,
    required this.name,
    required this.deviceCode,
    required this.platform,
    this.appVersion,
    this.lastSeenAt,
    this.waitingCount = 0,
    this.failedCount = 0,
    this.lastPushAt,
    this.lastPullAt,
    this.isCurrentDevice = false,
  });

  final String id;
  final String name;
  final String deviceCode;
  final String platform;
  final String? appVersion;
  final DateTime? lastSeenAt;
  final int waitingCount;
  final int failedCount;
  final DateTime? lastPushAt;
  final DateTime? lastPullAt;
  final bool isCurrentDevice;
}

class SyncSnapshot {
  const SyncSnapshot({
    required this.state,
    this.lastPushAt,
    this.lastPullAt,
    this.pendingItems = const [],
    this.failedItems = const [],
    this.recentSyncedItems = const [],
    this.devices = const [],
    this.syncing = false,
    this.schemaMismatch = false,
    this.serverSchemaVersion,
  });

  final SyncConnectionState state;
  final DateTime? lastPushAt;
  final DateTime? lastPullAt;
  final List<SyncOutboxItem> pendingItems;
  final List<SyncOutboxItem> failedItems;
  final List<SyncOutboxItem> recentSyncedItems;
  final List<DeviceInfo> devices;
  final bool syncing;
  final bool schemaMismatch;
  final int? serverSchemaVersion;

  int get waitingCount => pendingItems.length;
  int get failedCount => failedItems.length;
  int get recentSyncedCount => recentSyncedItems.length;
  bool get isOffline => state == SyncConnectionState.offline;
}

/// True when [error] indicates the MySQL server could not be reached (as
/// opposed to a SQL data/constraint rejection from a reachable server).
bool isOfflineError(Object error) {
  if (error is SocketException || error is TimeoutException) return true;
  if (error is LocalDbException) {
    final cause = error.cause;
    if (cause is MySQLServerException) {
      // 1053 = server shutdown in progress; other MySQLServerExceptions mean
      // the server received and rejected the query.
      return cause.errorCode == 1053;
    }
    if (cause is SocketException || cause is TimeoutException) return true;
    final msg = '${error.message} ${cause ?? ''}'.toLowerCase();
    return msg.contains('socket') ||
        msg.contains('timeout') ||
        msg.contains('timed out') ||
        msg.contains('refused') ||
        msg.contains('unreachable') ||
        msg.contains('no route') ||
        msg.contains('failed host lookup') ||
        msg.contains('connection closed') ||
        msg.contains('broken pipe') ||
        msg.contains('connection reset') ||
        msg.contains('not connected') ||
        msg.contains('can’t reach') ||
        msg.contains("can't reach");
  }
  final msg = error.toString().toLowerCase();
  return msg.contains('socketexception') ||
      msg.contains('timed out') ||
      msg.contains('connection refused') ||
      msg.contains('connection closed');
}

/// MySQL server error code when [error] wraps a [MySQLServerException].
int? mysqlErrorCode(Object error) {
  if (error is MySQLServerException) return error.errorCode;
  if (error is LocalDbException && error.cause is MySQLServerException) {
    return (error.cause as MySQLServerException).errorCode;
  }
  return null;
}

/// True when MySQL reports `ER_NO_SUCH_TABLE` (1146) or equivalent message.
bool isMissingMysqlTableError(Object error) {
  if (isOfflineError(error)) return false;
  if (mysqlErrorCode(error) == 1146) return true;
  final msg = error.toString().toLowerCase();
  return msg.contains("doesn't exist") || msg.contains('no such table');
}

/// True when MySQL reports `ER_BAD_FIELD_ERROR` (1054).
bool isUnknownMysqlColumnError(Object error) =>
    !isOfflineError(error) && mysqlErrorCode(error) == 1054;

/// True when MySQL reports `ER_DUP_ENTRY` (1062).
bool isDuplicateMysqlKeyError(Object error) =>
    !isOfflineError(error) && mysqlErrorCode(error) == 1062;
