/// Decides at startup which server this device talks to and prepares it.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../backend/app_config.dart';
import '../backend/backend.dart';
import '../backend/local/local_mysql_backend.dart';
import '../backend/local/synced_local_backend.dart';
import '../backend/rest/rest_backend.dart';
import '../backend/supabase_backend.dart';
import '../services/device_settings_service.dart';
import 'app_mode.dart';
import 'local_db.dart';
import 'local_setup.dart';
import 'offline_db.dart';
import 'offline_store.dart';
import 'sync_engine.dart';

/// The running Local database (null in Cloud mode).
LocalDb? activeLocalDb;

/// The running offline SQLite mirror (null in Cloud mode).
OfflineDb? activeOfflineDb;

/// The active push/pull sync engine (null in Cloud mode).
SyncEngine? activeSyncEngine;

class AppBootstrap {
  AppBootstrap._();

  static bool _supabaseInitialized = false;

  /// Incremented when an admin chooses "Change server" so [AppRoot] re-opens
  /// the setup wizard immediately.
  static final ValueNotifier<int> setupRequested = ValueNotifier<int>(0);

  /// Emits the active [SyncEngine] in Local mode (null in Cloud mode).
  static final ValueNotifier<SyncEngine?> syncEngineNotifier =
      ValueNotifier<SyncEngine?>(null);

  static bool get isLocalMode => activeLocalDb != null;

  static Future<void> _closeLocalResources() async {
    activeSyncEngine?.dispose();
    activeSyncEngine = null;
    syncEngineNotifier.value = null;
    await activeOfflineDb?.close();
    activeOfflineDb = null;
    await activeLocalDb?.close();
    activeLocalDb = null;
  }

  /// Returns true when the app can open its normal screens, false when this
  /// device still needs the first-launch setup.
  static Future<bool> start() async {
    var mode = await AppModeStore.loadMode();
    if (mode == null && await AppModeStore.looksLikeExistingCloudInstall()) {
      // Signed in to Cloud before this feature existed: never ask.
      mode = AppMode.cloud;
      await AppModeStore.saveMode(mode);
    }
    switch (mode) {
      case null:
        return false;
      case AppMode.cloud:
        await _closeLocalResources();
        Backend.use(AppConfig.useSupabase ? SupabaseBackend() : RestBackend());
        if (!AppConfig.useSupabase || !_supabaseInitialized) {
          await Backend.init();
          if (AppConfig.useSupabase) _supabaseInitialized = true;
        }
        return true;
      case AppMode.local:
        final config = await AppModeStore.loadLocalConfig();
        if (config == null) return false;
        await _closeLocalResources();

        final db = LocalDb(config);
        activeLocalDb = db;
        final offlineDb = await OfflineDb.open();
        activeOfflineDb = offlineDb;

        final companyId = (await AppModeStore.loadCompanyId()) ?? '';
        final deviceId = (await AppModeStore.loadDeviceId()) ?? '';
        final devSettings = await DeviceSettingsService.load();

        final store = OfflineStore(
          offlineDb,
          companyId: companyId,
          deviceId: deviceId,
          deviceCode: devSettings.deviceCode,
        );
        final engine = SyncEngine(
          store: store,
          remote: MysqlSyncRemote(db),
        );
        activeSyncEngine = engine;
        syncEngineNotifier.value = engine;

        Backend.use(
          SyncedLocalBackend(
            remote: LocalMySqlBackend(db),
            store: store,
            sync: engine,
          ),
        );
        await Backend.init();
        engine.startPeriodic();

        var serverReachable = true;
        if (deviceId.isNotEmpty) {
          // Best effort: a server that is down is handled offline gracefully.
          try {
            await LocalSetup.touchDevice(db, deviceId);
          } on Object catch (e) {
            serverReachable = false;
            debugPrint('Could not reach the local server at startup: $e');
          }
        }
        if (serverReachable) {
          unawaited(
            Future<void>(() async {
              if (db.isClosed) return;
              await LocalSetup.inspectSchema(db);
            }).catchError((Object e) {
              debugPrint('Could not inspect local schema at startup: $e');
            }),
          );
        }
        return true;
    }
  }

  /// Remembers a finished Cloud choice.
  static Future<void> chooseCloud() async {
    await _forgetSignIn();
    await AppModeStore.saveMode(AppMode.cloud);
  }

  /// Remembers a finished Local setup, including this device's bill prefix.
  static Future<void> finishLocalSetup({
    required LocalDbConfig config,
    required String companyId,
    required RegisteredDevice device,
  }) async {
    await _forgetSignIn();
    await AppModeStore.saveLocalConfig(
      config,
      companyId: companyId,
      deviceId: device.id,
    );
    final current = await DeviceSettingsService.load();
    await DeviceSettingsService.save(current.copyWith(deviceCode: device.code));
    await AppModeStore.saveMode(AppMode.local);
  }

  /// Asks [AppRoot] to show [SetupFlow] again. Nothing is erased here: the
  /// current server stays saved until another setup is finished, so the
  /// change can be cancelled. Caller should verify [SetupPin] first.
  static void requestServerChange() => setupRequested.value++;

  /// A sign-in belongs to one server.
  static Future<void> _forgetSignIn() async {
    final prefs = await SharedPreferences.getInstance();
    for (final k in ['user_session', 'session_last_login', 'user_permissions']) {
      await prefs.remove(k);
    }
  }
}
