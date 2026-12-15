import 'dart:async';
import 'dart:io' show Directory, SocketException;

import 'package:flutter/services.dart';

import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/local/local_mysql_backend.dart';
import 'package:cafe/core/backend/local/strict_remote_local_backend.dart';
import 'package:cafe/core/local/app_bootstrap.dart';
import 'package:cafe/core/local/app_mode.dart';
import 'package:cafe/core/local/local_connectivity.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/services/cash_register_store.dart';
import 'package:cafe/core/utils/network_check.dart';
import 'package:cafe/features/sync/sync_widgets.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/models/split_payment.dart';
import 'package:cafe/providers/cash_register_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _RecordingRemoteBackend extends LocalMySqlBackend {
  _RecordingRemoteBackend()
    : super(
        LocalDb(
          const LocalDbConfig(
            host: '192.168.1.50',
            database: 'cafe',
            user: 'pos_app',
            password: 'secret',
          ),
        ),
      );

  final List<String> calls = [];
  bool throwSocketOnCall = false;

  T _record<T>(String name, T value) {
    calls.add(name);
    if (throwSocketOnCall) {
      throw const SocketException('Connection lost mid-request');
    }
    return value;
  }

  @override
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) async => _record('signInWithUserMaster', {'id': 'u1'});

  @override
  Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) async => _record('verifyPassword', {'id': 'u1'});

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async =>
      _record('getTables', const []);

  @override
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) async => _record('createOrder', {'id': 's1'});

  @override
  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) async => _record('createCover', {'id': 'c1'});

  @override
  Future<({String sessionId, String coverId, String? kotNumber})>
  saveOrderWithKot({
    required String companyId,
    required String tableId,
    required String openedBy,
    required List<dynamic> cart,
    String? coverId,
    String? waiterId,
    String? waiterName,
    String? enteredBy,
    int pax = 1,
    String? tableName,
  }) async => _record(
    'saveOrderWithKot',
    (sessionId: 's1', coverId: 'c1', kotNumber: 'KOT-1'),
  );

  @override
  Future<({String? cancelKotNumber, String? addKotNumber})> saveSentItemEdits({
    required String companyId,
    required String sessionId,
    required String coverId,
    required String editedBy,
    required List<CoverLine> originalRawLines,
    required Map<String, int> targetQtyByMergeKey,
    String? cancelReason,
    String? waiterId,
  }) async => _record(
    'saveSentItemEdits',
    (cancelKotNumber: 'CK-1', addKotNumber: null),
  );

  @override
  Future<({String billNumber, List<String> billIds})> settleOrPreBillCovers({
    required String companyId,
    required String sessionId,
    required String tableId,
    required String tableName,
    required String billedBy,
    required List<CoverSummary> covers,
    required BillSplitMode splitMode,
    required DiscountKind discountKind,
    required double discountValue,
    required GstType gstType,
    required RoundOffMode roundOffMode,
    required String paymentMode,
    required bool printOnly,
    double serviceChargePercent = 0,
    String? waiterId,
    String? waiterName,
    SplitPayment? split,
  }) async => _record(
    'settleOrPreBillCovers',
    (billNumber: 'B-1', billIds: const ['b1']),
  );

  @override
  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) async => _record('checkoutCover', null);

  @override
  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) async => _record('checkoutTable', null);

  @override
  Future<Map<String, dynamic>> createBill({
    required String companyId,
    required String billedBy,
    String? tableSessionId,
    String? waiterId,
    String? waiterName,
    required double subtotal,
    double taxAmount = 0,
    double discountAmount = 0,
    String? discountType,
    required double totalAmount,
    String paymentMode = 'cash',
    String billType = 'dine_in',
    required List<Map<String, dynamic>> billItems,
  }) async => _record('createBill', {'id': 'b1', 'bill_number': 'B-1'});

  @override
  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async => _record('getBills', const []);

  @override
  Future<void> cancelBill({required String billId, String? reason}) async =>
      _record('cancelBill', null);

  @override
  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) async => _record('updateBill', null);

  @override
  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) async =>
      _record('getActiveKots', const []);

  @override
  Future<void> updateKotStatus(String kotId, String status) async =>
      _record('updateKotStatus', null);

  @override
  Future<void> updateKotItemStatus(String kotItemId, String status) async =>
      _record('updateKotItemStatus', null);

  @override
  Future<void> submitStockAdjustment({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  }) async => _record('submitStockAdjustment', null);

  @override
  Future<void> saveItemGroup(Map<String, dynamic> itemData) async =>
      _record('saveItemGroup', null);

  @override
  Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  }) async => _record('createTable', null);

  @override
  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) async => _record('upsertUserWithPermissions', null);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => GoogleFonts.config.allowRuntimeFetching = false);

  group('LocalServerRole', () {
    test('identifies loopback addresses as Main System', () async {
      for (final h in ['127.0.0.1', 'localhost', '::1', '[::1]', '127.0.1.1']) {
        expect(LocalServerRole.isLoopbackHost(h), isTrue, reason: h);
        expect(
          await LocalServerRole.isMainServerHost(h, isDesktopOverride: false),
          isTrue,
          reason: h,
        );
      }
    });

    test('treats non-loopback host on mobile as remote IP device', () async {
      expect(
        await LocalServerRole.isMainServerHost(
          '192.168.1.10',
          isDesktopOverride: false,
          localAddressesProvider: () async => ['192.168.1.10'],
        ),
        isFalse,
      );
    });

    test('detects desktop own LAN IP as Main System and another IP as remote', () async {
      expect(
        await LocalServerRole.isMainServerHost(
          '192.168.1.10',
          isDesktopOverride: true,
          localAddressesProvider: () async => ['127.0.0.1', '192.168.1.10'],
        ),
        isTrue,
      );
      expect(
        await LocalServerRole.isMainServerHost(
          '192.168.1.50',
          isDesktopOverride: true,
          localAddressesProvider: () async => ['127.0.0.1', '192.168.1.10'],
        ),
        isFalse,
      );
    });
  });

  group('LocalServerMonitor', () {
    test('idle heartbeat detects disconnect without user actions and recovers on reconnect', () async {
      var reachable = true;
      var probeCalls = 0;
      final monitor = LocalServerMonitor(
        host: '192.168.1.50',
        port: 3306,
        connectedInterval: const Duration(milliseconds: 30),
        disconnectedInterval: const Duration(milliseconds: 20),
        probe: (_, __, ___) async {
          probeCalls++;
          return reachable;
        },
      );
      addTearDown(monitor.dispose);

      expect(monitor.isConnected, isTrue);
      monitor.start();

      // Drop server while user performs zero actions.
      reachable = false;
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(monitor.isConnected, isFalse);
      expect(probeCalls, greaterThanOrEqualTo(1));

      // Pause stops background probes; resume triggers immediate re-check.
      monitor.pause();
      final countAtPause = probeCalls;
      await Future<void>.delayed(const Duration(milliseconds: 60));
      expect(probeCalls, countAtPause);

      reachable = true;
      final beforeReconnect = monitor.reconnectVersion.value;
      monitor.resume();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(monitor.isConnected, isTrue);
      expect(monitor.reconnectVersion.value, beforeReconnect + 1);
    });

    test('ensureConnected blocks immediately when disconnected and passes when connected', () async {
      var reachable = false;
      final monitor = LocalServerMonitor(
        host: '192.168.1.50',
        port: 3306,
        probe: (_, __, ___) async => reachable,
      );
      addTearDown(monitor.dispose);

      await expectLater(
        monitor.ensureConnected(),
        throwsA(isA<LocalDbException>()),
      );
      expect(monitor.isConnected, isFalse);

      reachable = true;
      await monitor.ensureConnected();
      expect(monitor.isConnected, isTrue);
    });
  });

  group('StrictRemoteLocalBackend', () {
    test('blocks all module actions when server is unreachable and allows on reconnect', () async {
      var reachable = false;
      final monitor = LocalServerMonitor(
        host: '192.168.1.50',
        port: 3306,
        probe: (_, __, ___) async => reachable,
      );
      addTearDown(monitor.dispose);

      final remote = _RecordingRemoteBackend();
      final backend = StrictRemoteLocalBackend(remote: remote, monitor: monitor);

      Future<void> expectBlocked(Future<Object?> Function() op, String label) async {
        await expectLater(
          op(),
          throwsA(isA<LocalDbException>()),
          reason: '$label must block when server is unreachable',
        );
      }

      await expectBlocked(
        () => backend.signInWithUserMaster(input: 'u', password: 'p'),
        'signInWithUserMaster',
      );
      await expectBlocked(
        () => backend.verifyPassword(companyId: 'c1', username: 'u', password: 'p'),
        'verifyPassword',
      );
      await expectBlocked(() => backend.getTables('c1'), 'getTables');
      await expectBlocked(
        () => backend.createOrder(companyId: 'c1', tableId: 't1', openedBy: 'u1'),
        'createOrder',
      );
      await expectBlocked(
        () => backend.createCover(sessionId: 's1', companyId: 'c1', coverNumber: 1),
        'createCover',
      );
      await expectBlocked(
        () => backend.saveOrderWithKot(
          companyId: 'c1',
          tableId: 't1',
          openedBy: 'u1',
          cart: const [],
        ),
        'saveOrderWithKot',
      );
      await expectBlocked(
        () => backend.saveSentItemEdits(
          companyId: 'c1',
          sessionId: 's1',
          coverId: 'cov1',
          editedBy: 'u1',
          originalRawLines: const [],
          targetQtyByMergeKey: const {},
        ),
        'saveSentItemEdits',
      );
      await expectBlocked(
        () => backend.settleOrPreBillCovers(
          companyId: 'c1',
          sessionId: 's1',
          tableId: 't1',
          tableName: 'T1',
          billedBy: 'u1',
          covers: const [],
          splitMode: BillSplitMode.combined,
          discountKind: DiscountKind.percent,
          discountValue: 0,
          gstType: GstType.regular,
          roundOffMode: RoundOffMode.nearest1,
          paymentMode: 'cash',
          printOnly: false,
        ),
        'settleOrPreBillCovers',
      );
      await expectBlocked(
        () => backend.checkoutCover(coverId: 'cov1', sessionId: 's1'),
        'checkoutCover',
      );
      await expectBlocked(
        () => backend.checkoutTable(tableId: 't1', paymentMode: 'cash'),
        'checkoutTable',
      );
      await expectBlocked(
        () => backend.createBill(
          companyId: 'c1',
          billedBy: 'u1',
          subtotal: 100,
          totalAmount: 100,
          billItems: const [],
        ),
        'createBill',
      );
      await expectBlocked(() => backend.getBills('c1'), 'getBills');
      await expectBlocked(() => backend.cancelBill(billId: 'b1'), 'cancelBill');
      await expectBlocked(
        () => backend.updateBill(billId: 'b1', items: const []),
        'updateBill',
      );
      await expectBlocked(() => backend.getActiveKots('c1'), 'getActiveKots');
      await expectBlocked(
        () => backend.updateKotStatus('k1', 'done'),
        'updateKotStatus',
      );
      await expectBlocked(
        () => backend.updateKotItemStatus('ki1', 'done'),
        'updateKotItemStatus',
      );
      await expectBlocked(
        () => backend.submitStockAdjustment(
          companyId: 'c1',
          rawMaterialId: 'rm1',
          qty: 1,
        ),
        'submitStockAdjustment',
      );
      await expectBlocked(() => backend.saveItemGroup({'id': 'i1'}), 'saveItemGroup');
      await expectBlocked(
        () => backend.createTable(
          companyId: 'c1',
          tableNumber: 'T9',
          seatingCapacity: 4,
        ),
        'createTable',
      );
      await expectBlocked(
        () => backend.upsertUserWithPermissions(
          userData: {'id': 'u2'},
          permissionData: {},
          isNew: true,
        ),
        'upsertUserWithPermissions',
      );

      // Nothing ever reached remote or touched offline storage.
      expect(remote.calls, isEmpty);

      // Restore server connectivity → operations proceed directly against MySQL.
      reachable = true;
      final res = await backend.saveOrderWithKot(
        companyId: 'c1',
        tableId: 't1',
        openedBy: 'u1',
        cart: const [],
      );
      expect(res.kotNumber, 'KOT-1');
      expect(remote.calls, ['saveOrderWithKot']);
      expect(monitor.isConnected, isTrue);
    });

    test('flips monitor to disconnected when a live MySQL call hits SocketException', () async {
      final monitor = LocalServerMonitor(
        host: '192.168.1.50',
        port: 3306,
        probe: (_, __, ___) async => true,
      );
      addTearDown(monitor.dispose);
      monitor.noteServerActivity(); // fresh connection

      final remote = _RecordingRemoteBackend()..throwSocketOnCall = true;
      final backend = StrictRemoteLocalBackend(remote: remote, monitor: monitor);

      await expectLater(
        backend.getTables('c1'),
        throwsA(isA<LocalDbException>()),
      );
      expect(monitor.isConnected, isFalse);
    });
  });

  group('AppBootstrap & CashRegister remote-client enforcement', () {
    test('Remote IP startup skips OfflineDb/SyncEngine, wires monitor, and guards CashRegister + hasNetwork', () async {
      SharedPreferences.setMockInitialValues({});
      await AppModeStore.saveMode(AppMode.local);
      await AppModeStore.saveLocalConfig(
        const LocalDbConfig(
          host: '192.168.1.50',
          database: 'cafe',
          user: 'pos_app',
          password: 'secret',
        ),
        companyId: 'c1',
        deviceId: 'dev-p1',
      );

      var reachable = false;
      final started = await AppBootstrap.start(
        isMainServerOverride: (_) async => false,
        probeOverride: (_, __, ___) async => reachable,
      );
      expect(started, isTrue);
      expect(AppBootstrap.isLocalMode, isTrue);
      expect(AppBootstrap.isRemoteClient, isTrue);
      expect(activeOfflineDb, isNull);
      expect(activeSyncEngine, isNull);
      expect(activeLocalServerMonitor, isNotNull);
      expect(activeLocalServerMonitor!.isConnected, isFalse);
      expect(await hasNetwork(), isFalse);

      // Backend calls must fail without storing locally.
      await expectLater(
        Backend.saveOrderWithKot(
          companyId: 'c1',
          tableId: 't1',
          openedBy: 'u1',
          cart: const [],
        ),
        throwsA(isA<LocalDbException>()),
      );

      // Cash register mutations must block when remote server is disconnected.
      final container = ProviderContainer(
        overrides: [
          cashRegisterBillsFetcherProvider.overrideWithValue(
            (_, __, ___) async => const <Bill>[],
          ),
        ],
      );
      addTearDown(container.dispose);
      final notifier = container.read(cashRegisterProvider('c1').notifier);
      await expectLater(
        notifier.openRegister(
          openingFloat: 500,
          shiftLabel: 'Morning',
          denoms: const {},
          staffName: 'Waiter',
        ),
        throwsA(isA<LocalDbException>()),
      );
      await expectLater(
        notifier.toggleStrictMode(),
        throwsA(isA<LocalDbException>()),
      );
      final saved = await CashRegisterStore.load('c1');
      expect(saved.sessions, isEmpty);

      // Reconnecting flips hasNetwork() and monitor to true.
      reachable = true;
      expect(await hasNetwork(), isTrue);
      expect(activeLocalServerMonitor!.isConnected, isTrue);

      // Clean up global bootstrap state by switching back to cloud in prefs/state.
      activeLocalServerMonitor?.pause();
    });

    test('Main Server startup (127.0.0.1) keeps SyncEngine and OfflineDb unchanged', () async {
      final tempDir = Directory.systemTemp.createTempSync('cafe_main_test_');
      const channel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
            if (call.method == 'getApplicationSupportDirectory') {
              return tempDir.path;
            }
            return null;
          });
      addTearDown(() async {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
        await AppBootstrap.chooseCloud();
        await AppBootstrap.start();
        if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
      });

      SharedPreferences.setMockInitialValues({});
      await AppModeStore.saveMode(AppMode.local);
      await AppModeStore.saveLocalConfig(
        const LocalDbConfig(
          host: '127.0.0.1',
          database: 'cafe',
          user: 'root',
          password: '',
        ),
        companyId: 'c1',
        deviceId: 'dev-d1',
      );

      final started = await AppBootstrap.start(
        isMainServerOverride: (_) async => true,
      );
      expect(started, isTrue);
      expect(AppBootstrap.isLocalMode, isTrue);
      expect(AppBootstrap.isRemoteClient, isFalse);
      expect(activeLocalServerMonitor, isNull);
      expect(activeSyncEngine, isNotNull);
      expect(activeOfflineDb, isNotNull);
      expect(await hasNetwork(), isTrue);
    });
  });

  group('Remote Connectivity Banner & Chip UI', () {
    testWidgets('shows non-blocking persistent banner when disconnected and clears on Retry', (tester) async {
      var reachable = false;
      final monitor = LocalServerMonitor(
        host: '192.168.1.50',
        port: 3306,
        probe: (_, __, ___) async => reachable,
        initialConnected: true,
      );
      addTearDown(monitor.dispose);

      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: LocalSyncShellBar(
              monitorOverride: monitor,
              child: Column(
                children: [
                  LocalSyncStatusChip(monitorOverride: monitor),
                  const Text('POS Screen Remains Visible'),
                ],
              ),
            ),
          ),
        ),
      );

      // Connected initially: banner hidden, screen visible, chip shows Connected.
      expect(find.text('POS Screen Remains Visible'), findsOneWidget);
      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Retry now'), findsNothing);

      // Idle disconnect happens: banner appears without blocking screen content.
      monitor.markDisconnected();
      await tester.pump();

      expect(find.text('Disconnected'), findsOneWidget);
      expect(
        find.textContaining('No connection to main server (192.168.1.50:3306)'),
        findsOneWidget,
      );
      expect(find.text('Retry now'), findsOneWidget);
      expect(find.text('POS Screen Remains Visible'), findsOneWidget);

      // Server comes back and user taps Retry now → banner clears.
      reachable = true;
      await tester.tap(find.text('Retry now'));
      await tester.pumpAndSettle();

      expect(find.text('Connected'), findsOneWidget);
      expect(find.text('Retry now'), findsNothing);
    });
  });

  testWidgets('a probe started during build does not notify listeners mid-build', (
    tester,
  ) async {
    final probe = Completer<bool>();
    final monitor = LocalServerMonitor(
      host: '192.168.1.10',
      port: 3306,
      probe: (_, _, _) => probe.future,
    );
    late StateSetter rebuild;
    var fetch = false;

    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Column(
          children: [
            ValueListenableBuilder<bool>(
              valueListenable: monitor.checking,
              builder: (_, checking, _) => Text(checking ? 'checking' : 'idle'),
            ),
            StatefulBuilder(
              builder: (_, setState) {
                rebuild = setState;
                // What a provider does when it re-fetches while resuming.
                if (fetch) unawaited(monitor.ensureConnected());
                return const SizedBox();
              },
            ),
          ],
        ),
      ),
    );

    rebuild(() => fetch = true);
    await tester.pump();
    expect(tester.takeException(), isNull);

    fetch = false;
    await tester.pump();
    expect(find.text('checking'), findsOneWidget);

    probe.complete(true);
    await tester.pump();
    await tester.pump();
    expect(find.text('idle'), findsOneWidget);

    await tester.pumpWidget(const SizedBox());
    monitor.dispose();
  });
}
