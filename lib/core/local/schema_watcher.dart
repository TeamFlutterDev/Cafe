import 'dart:async';

import 'package:flutter/foundation.dart';

import 'offline_sync_models.dart';

/// Runs [check] when the app opens and again each time the server comes back,
/// so a missing database update is noticed without anyone saving first.
class SchemaWatcher {
  SchemaWatcher({
    required Future<void> Function() check,
    Listenable? reconnected,
    ValueListenable<SyncSnapshot>? syncStatus,
  }) : _check = check,
       _reconnected = reconnected,
       _syncStatus = syncStatus;

  final Future<void> Function() _check;

  /// Fires on reconnect (devices that use the server over the network).
  final Listenable? _reconnected;

  /// Online/offline state (the main server PC, which works offline).
  final ValueListenable<SyncSnapshot>? _syncStatus;

  bool _due = false;
  bool _running = false;
  bool _runAgain = false;
  bool _disposed = false;

  void start() {
    _reconnected?.addListener(_onReconnected);
    _syncStatus?.addListener(_onSyncStatus);
    unawaited(_run());
  }

  void _onReconnected() => unawaited(_run());

  void _onSyncStatus() {
    if (_syncStatus?.value.isOffline ?? false) {
      _due = true;
    } else if (_due) {
      unawaited(_run());
    }
  }

  Future<void> _run() async {
    if (_disposed) return;
    if (_running) {
      _runAgain = true;
      return;
    }
    _running = true;
    do {
      _runAgain = false;
      _due = false;
      try {
        await _check();
      } on Object catch (e) {
        _due = true;
        debugPrint('Could not check the local database tables: $e');
      }
    } while (_runAgain && !_disposed);
    _running = false;
  }

  void dispose() {
    _disposed = true;
    _reconnected?.removeListener(_onReconnected);
    _syncStatus?.removeListener(_onSyncStatus);
  }
}
