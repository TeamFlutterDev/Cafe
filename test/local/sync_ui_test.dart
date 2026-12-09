import 'dart:async';

import 'package:cafe/core/local/offline_db.dart';
import 'package:cafe/core/local/offline_store.dart';
import 'package:cafe/core/local/offline_sync_models.dart';
import 'package:cafe/core/local/sync_engine.dart';
import 'package:cafe/core/widgets/shell_notifications.dart';
import 'package:cafe/features/sync/sync_screen.dart';
import 'package:cafe/features/sync/sync_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'offline_sync_test.dart';

void main() {
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('Sync UI (Step 11)', () {
    testWidgets('SyncStatusPill renders Synced, N waiting, Offline and Update app', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SyncStatusPill(
                  snapshot: SyncSnapshot(state: SyncConnectionState.synced),
                ),
                SyncStatusPill(
                  snapshot: SyncSnapshot(
                    state: SyncConnectionState.waiting,
                    pendingItems: [
                      SyncOutboxItem(
                        id: '1',
                        companyId: 'c1',
                        entityType: 'Bill',
                        displayNumber: 'P1/2026-27/000001',
                        details: 'T1 · ₹200',
                        operations: const [],
                        status: 'pending',
                        attempts: 0,
                        createdAt: DateTime.now().toUtc(),
                      ),
                    ],
                  ),
                ),
                const SyncStatusPill(
                  snapshot: SyncSnapshot(state: SyncConnectionState.offline),
                ),
                const SyncStatusPill(
                  snapshot: SyncSnapshot(
                    state: SyncConnectionState.synced,
                    schemaMismatch: true,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Synced'), findsOneWidget);
      expect(find.text('1 waiting'), findsOneWidget);
      expect(find.text('Offline'), findsOneWidget);
      expect(find.text('Update app'), findsOneWidget);
    });

    testWidgets('SyncScreen displays waiting items, failed items + Retry, devices, and Sync now', (tester) async {
      late OfflineDb db;
      late SyncEngine engine;
      await tester.runAsync(() async {
        db = await OfflineDb.openInMemory();
        await db.save('devices', {
          'id': 'dev-p1',
          'company_id': 'comp-1',
          'name': 'Waiter Phone 1',
          'platform': 'android',
          'device_code': 'P1',
          'app_version': '1.0.0',
          'last_seen_at': DateTime.now().toUtc().toIso8601String(),
        });

        final store = OfflineStore(
          db,
          companyId: 'comp-1',
          deviceId: 'dev-p1',
          deviceCode: 'P1',
        );
        await store.submitStockAdjustmentOffline(
          cid: 'comp-1',
          rawMaterialId: 'rm-1',
          qty: 5,
        );
        await db.save('sync_outbox', {
          'id': 'ob-fail',
          'company_id': 'comp-1',
          'entity_type': 'Bill',
          'display_number': 'P2/2026-27/000011',
          'details': 'T2 · ₹420',
          'payload_json': '[]',
          'status': 'failed',
          'attempts': 3,
          'last_error': 'Bill number already used',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });

        final remote = FakeSyncRemote();
        engine = SyncEngine(store: store, remote: remote);
        await engine.refreshSnapshot();
      });

      await runZonedGuarded(
        () async {
          await tester.pumpWidget(
            MaterialApp(home: SyncScreen(engine: engine)),
          );
          await tester.pump();

          expect(find.text('Waiting to send'), findsOneWidget);
          expect(find.text('Failed'), findsWidgets);
          expect(find.text('P2/2026-27/000011'), findsOneWidget);
          expect(find.text('Bill number already used'), findsOneWidget);
          expect(find.text('Retry'), findsOneWidget);
          expect(find.text('Waiter Phone 1 (this)'), findsOneWidget);
          expect(find.text('Sync now'), findsOneWidget);

          await tester.runAsync(() => engine.syncNow());
          await tester.pump();

          expect(engine.status.value.waitingCount, 0);
          expect(
            find.text('Nothing waiting — everything is on the server.'),
            findsOneWidget,
          );
        },
        (error, stack) {
          // OfflineDb uses tester.runAsync, which flushes google_fonts's
          // unawaited asset-lookup future when no font files are bundled in tests.
          if (error.toString().contains(
                'GoogleFonts.config.allowRuntimeFetching is false',
              )) {
            return;
          }
          Zone.current.parent?.handleUncaughtError(error, stack);
        },
      );

      engine.dispose();
      await tester.runAsync(() => db.close());
    });

    testWidgets('SyncScreen renders cleanly on 390x844 phone viewport without overflow', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late OfflineDb db;
      late SyncEngine engine;
      await tester.runAsync(() async {
        db = await OfflineDb.openInMemory();
        final store = OfflineStore(
          db,
          companyId: 'comp-1',
          deviceId: 'dev-p1',
          deviceCode: 'P1',
        );
        final remote = FakeSyncRemote();
        engine = SyncEngine(store: store, remote: remote);
        engine.markOffline();
        await engine.refreshSnapshot();
      });

      await tester.pumpWidget(MaterialApp(home: SyncScreen(engine: engine)));
      await tester.pump();

      expect(find.textContaining('Offline — orders and bills still work'), findsOneWidget);
      expect(tester.takeException(), isNull);

      engine.dispose();
      await tester.runAsync(() => db.close());
    });

    testWidgets('LocalSyncShellBar omits extra top bar and shows Update app banner on schema mismatch', (tester) async {
      late OfflineDb db;
      late SyncEngine engine;
      await tester.runAsync(() async {
        db = await OfflineDb.openInMemory();
        final store = OfflineStore(
          db,
          companyId: 'comp-1',
          deviceId: 'dev-p1',
          deviceCode: 'P1',
        );
        final remote = FakeSyncRemote(schemaVersion: 99);
        engine = SyncEngine(store: store, remote: remote);
        await engine.syncNow();
      });

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalSyncShellBar(
              engineOverride: engine,
              child: Column(
                children: [
                  LocalOfflineBanner(
                    kind: OfflineBannerKind.error,
                    message: 'Offline banner test',
                    engineOverride: engine,
                  ),
                  const Text('Body content'),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('Local · P1'), findsNothing);
      expect(find.textContaining('Update app — the restaurant database'), findsOneWidget);
      expect(find.text('Body content'), findsOneWidget);

      engine.dispose();
      await tester.runAsync(() => db.close());
    });

    testWidgets('LocalSyncStatusChip shows failed count and dispatches OpenSyncNotification', (tester) async {
      late OfflineDb db;
      late SyncEngine engine;
      await tester.runAsync(() async {
        db = await OfflineDb.openInMemory();
        final store = OfflineStore(
          db,
          companyId: 'comp-1',
          deviceId: 'dev-p1',
          deviceCode: 'D1',
        );
        await db.save('sync_outbox', {
          'id': 'ob-fail-1',
          'company_id': 'comp-1',
          'entity_type': 'Bill',
          'display_number': 'D1/2026-27/000011',
          'details': 'T2 · ₹420',
          'payload_json': '[]',
          'status': 'failed',
          'attempts': 3,
          'last_error': 'Duplicate bill_no',
          'created_at': DateTime.now().toUtc().toIso8601String(),
        });
        engine = SyncEngine(store: store, remote: FakeSyncRemote());
        await engine.refreshSnapshot();
      });

      var openedInShell = false;
      await tester.pumpWidget(
        MaterialApp(
          home: NotificationListener<OpenSyncNotification>(
            onNotification: (_) {
              openedInShell = true;
              return true;
            },
            child: Scaffold(
              body: LocalSyncStatusChip(engineOverride: engine),
            ),
          ),
        ),
      );
      await tester.pump();

      expect(find.text('1 failed'), findsOneWidget);
      await tester.tap(find.text('1 failed'));
      await tester.pump();

      expect(openedInShell, isTrue);

      engine.dispose();
      await tester.runAsync(() => db.close());
    });

    testWidgets('SyncScreen uses AdminPageHeader and groups repeated KOT updates by default', (tester) async {
      tester.view.physicalSize = const Size(1280, 960);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      late OfflineDb db;
      late SyncEngine engine;
      await tester.runAsync(() async {
        db = await OfflineDb.openInMemory();
        final store = OfflineStore(
          db,
          companyId: 'comp-1',
          deviceId: 'dev-d1',
          deviceCode: 'D1',
        );
        final now = DateTime.now().toUtc().toIso8601String();
        for (var i = 1; i <= 3; i++) {
          await db.save('sync_outbox', {
            'id': 'ob-kot-$i',
            'company_id': 'comp-1',
            'entity_type': 'KOT',
            'display_number': 'K0002',
            'details': 'Kitchen item $i → done',
            'payload_json': '[]',
            'status': 'pending',
            'attempts': 0,
            'created_at': now,
          });
        }
        engine = SyncEngine(store: store, remote: FakeSyncRemote());
        await engine.refreshSnapshot();
      });

      await tester.pumpWidget(MaterialApp(home: SyncScreen(engine: engine)));
      await tester.pump();

      expect(find.text('STORE & ADMIN • LOCAL SYNC'), findsOneWidget);
      expect(find.text('Sync & Offline'), findsOneWidget);
      expect(find.text('K0002'), findsOneWidget);
      expect(find.text('3 updates'), findsOneWidget);
      expect(find.text('Details ▼'), findsOneWidget);

      await tester.tap(find.text('Details ▼'));
      await tester.pump();
      expect(find.text('Hide ▲'), findsOneWidget);
      expect(find.text('Kitchen item 2 → done'), findsOneWidget);

      engine.dispose();
      await tester.runAsync(() => db.close());
    });
  });
}
