/// Offline-first wrapper around [LocalMySqlBackend] for Local mode.
///
/// - **Transactions** (orders, KOTs, cancel slips, covers, bills, stock) save
///   to SQLite + `sync_outbox` first and push immediately when online.
/// - **Master reads** and **reports** serve from MySQL when online and fall
///   back transparently to the SQLite mirror when offline.
/// - **Master edits** (items, prices, users, tables, settings, roles, printers)
///   require the MySQL server connection and refuse cleanly when offline.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';

import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/models.dart';
import '../../../models/split_payment.dart';
import '../../local/local_db.dart';
import '../../local/offline_store.dart';
import '../../local/offline_sync_models.dart';
import '../../local/sync_engine.dart';
import '../pos_backend.dart';
import 'local_mysql_backend.dart';

class SyncedLocalBackend implements PosBackend {
  SyncedLocalBackend({
    required this.remote,
    required this.store,
    required this.sync,
  });

  final LocalMySqlBackend remote;
  final OfflineStore store;
  final SyncEngine sync;

  static const _lanReadTimeout = Duration(seconds: 4);
  static const _lanQuickCheckTimeout = Duration(seconds: 3);
  static const _loginTimeout = Duration(seconds: 6);

  /// SQLite-first master read: serves instantaneously from the local SQLite
  /// mirror once synced (or when already populated), falling back to MySQL
  /// only before the first sync or if SQLite has no data yet.
  Future<T> _masterRead<T>(
    Future<T> Function() online,
    Future<T> Function() offline, {
    bool Function(T value)? isPopulated,
  }) async {
    final local = await offline();
    final hasData = isPopulated != null
        ? isPopulated(local)
        : (local is Iterable
              ? local.isNotEmpty
              : (local is Map ? local.isNotEmpty : local != null));
    if (hasData || await store.lastSuccessfulSyncAt() != null) {
      return local;
    }
    if (sync.isOffline) return local;
    try {
      return await online().timeout(_lanReadTimeout);
    } on Object catch (e) {
      if (!isOfflineError(e)) rethrow;
      sync.markOffline();
      return local;
    }
  }

  Future<T> _txRead<T>(
    Future<T> Function() online,
    Future<T> Function() offline,
  ) async {
    final counts = await store.outboxCounts();
    if (sync.isOffline || counts.pending > 0 || counts.failed > 0) {
      return offline();
    }
    try {
      return await online().timeout(_lanReadTimeout);
    } on Object catch (e) {
      if (!isOfflineError(e)) rethrow;
      sync.markOffline();
      return offline();
    }
  }

  Future<T> _requireOnlineMaster<T>(Future<T> Function() action) async {
    if (sync.isOffline) {
      throw const LocalDbException(
        'Editing items, prices, users or tables needs the server connection.',
      );
    }
    try {
      final res = await action().timeout(const Duration(seconds: 12));
      try {
        await sync.pullMastersNow().timeout(const Duration(seconds: 6));
      } on Object {
        unawaited(sync.syncNow());
      }
      return res;
    } on Object catch (e) {
      if (isOfflineError(e)) {
        sync.markOffline();
        throw const LocalDbException(
          'Editing items, prices, users or tables needs the server connection.',
        );
      }
      rethrow;
    }
  }

  OnlineSeriesAllocator? get _onlineCommon => sync.isOffline
      ? null
      : ({required seriesKey, required periodKey}) async {
          try {
            return await sync.remote
                .allocateCommonSeries(
                  companyId: store.companyId,
                  seriesKey: seriesKey,
                  periodKey: periodKey,
                )
                .timeout(_lanQuickCheckTimeout);
          } on Object catch (e) {
            if (isOfflineError(e)) sync.markOffline();
            rethrow;
          }
        };

  Future<void> _pushAfterWrite() async {
    await sync.refreshSnapshot();
    if (sync.isOffline) return;
    // SQLite + outbox already committed locally; push to LAN MySQL in the
    // background so POS/KOT/Bill buttons never freeze on slow Wi-Fi or sync.
    unawaited(
      sync.pushNow().catchError((Object e) {
        debugPrint('Background push failed: $e');
      }),
    );
  }

  @override
  Future<void> init() async {
    await remote.init();
    await sync.refreshSnapshot();
    unawaited(sync.syncNow());
  }

  // ─── AUTH ──────────────────────────────────────────────────────────────────

  @override
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) async {
    try {
      final profile = await remote
          .signInWithUserMaster(
            input: input,
            password: password,
            forceLogin: forceLogin,
          )
          .timeout(_loginTimeout);
      sync.markOnline();
      // Pull users (including password hashes), roles, settings & menu so
      // offline login and offline POS work right after the first online login,
      // without blocking login indefinitely if sync is slow.
      if (await store.lastSuccessfulSyncAt() == null) {
        await sync.syncNow().timeout(
          const Duration(seconds: 10),
          onTimeout: () {},
        );
      } else {
        unawaited(sync.syncNow());
      }
      return profile;
    } on Object catch (e) {
      if (!isOfflineError(e)) rethrow;
      sync.markOffline();
      return store.signInOffline(input: input, password: password);
    }
  }

  @override
  Future<void> setLoginStatus(String userId, bool isLogin) async {
    if (sync.isOffline) return;
    try {
      await remote.setLoginStatus(userId, isLogin);
    } on Object catch (e) {
      if (!isOfflineError(e)) rethrow;
      sync.markOffline();
    }
  }

  @override
  Future<Map<String, dynamic>?> getUserSessionStatus(String userId) async {
    if (sync.isOffline) {
      throw const LocalDbException('Offline');
    }
    try {
      return await remote.getUserSessionStatus(userId).timeout(_lanReadTimeout);
    } on Object catch (e) {
      if (isOfflineError(e)) sync.markOffline();
      rethrow;
    }
  }

  @override
  Future<void> signOut() => remote.signOut();

  @override
  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) => _requireOnlineMaster(
    () => remote.changePassword(
      userId: userId,
      currentPassword: currentPassword,
      newPassword: newPassword,
    ),
  );

  // ─── USERS & ROLES ─────────────────────────────────────────────────────────

  // Legacy role-master stubs (used when merged with branches that expose them
  // on `PosBackend`; intentionally omit `@override` so both branches compile).
  Future<List<Map<String, dynamic>>> getRoles(String companyId) async =>
      const [];

  Future<Map<String, dynamic>?> getRoleByName(
    String companyId,
    String roleName,
  ) async => null;

  Future<void> upsertRole(Map<String, dynamic> data) =>
      Future.error(UnsupportedError('Role management is not available in Local mode yet.'));

  Future<void> deleteRole(String roleId) =>
      Future.error(UnsupportedError('Role management is not available in Local mode yet.'));

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId) =>
      _masterRead(
        () => remote.getUsersForCompany(companyId),
        () => store.getUsersForCompany(companyId),
      );

  @override
  Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      _masterRead(
        () => remote.getUserPermissions(userId),
        () => store.getUserPermissions(userId),
      );

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) =>
      _masterRead(
        () => remote.getAccessRoles(companyId),
        () => store.getAccessRoles(companyId),
      );

  @override
  Future<void> saveAccessRole(Map<String, dynamic> role) =>
      _requireOnlineMaster(() => remote.saveAccessRole(role));

  @override
  Future<Map<String, dynamic>?> getUserAccess(String userId) => _masterRead(
    () => remote.getUserAccess(userId),
    () => store.getUserAccess(userId),
  );

  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(List<String> userIds) =>
      _masterRead(
        () => remote.getUserAccessRows(userIds),
        () => store.getUserAccessRows(userIds),
      );

  @override
  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) => _requireOnlineMaster(
    () => remote.saveUserAccess(
      userId: userId,
      roleKey: roleKey,
      overrides: overrides,
    ),
  );

  @override
  Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) async {
    if (sync.isOffline) {
      return store.verifyPassword(
        cid: companyId,
        username: username,
        password: password,
      );
    }
    try {
      return await remote
          .verifyPassword(
            companyId: companyId,
            username: username,
            password: password,
          )
          .timeout(_lanReadTimeout);
    } on Object catch (e) {
      if (!isOfflineError(e)) rethrow;
      sync.markOffline();
      return store.verifyPassword(
        cid: companyId,
        username: username,
        password: password,
      );
    }
  }

  @override
  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) => _requireOnlineMaster(
    () => remote.upsertUserWithPermissions(
      userData: userData,
      permissionData: permissionData,
      isNew: isNew,
    ),
  );

  @override
  Future<String> uploadAvatar(
    String userId,
    List<int> bytes,
    String extension,
  ) => _requireOnlineMaster(() => remote.uploadAvatar(userId, bytes, extension));

  @override
  Future<void> forceLogoutUser(String userId) =>
      _requireOnlineMaster(() => remote.forceLogoutUser(userId));

  @override
  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) => _requireOnlineMaster(
    () => remote.updateOwnProfile(
      userId: userId,
      userName: userName,
      phone: phone,
      email: email,
      avatarUrl: avatarUrl,
    ),
  );

  // ─── COMPANY & SETTINGS ────────────────────────────────────────────────────

  @override
  Future<Map<String, dynamic>?> getCompany(String companyId) => _masterRead(
    () => remote.getCompany(companyId),
    () => store.getCompany(companyId),
  );

  @override
  Future<void> updateCompany(String companyId, Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.updateCompany(companyId, data));

  @override
  Future<void> saveCompanyHsn(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveCompanyHsn(data));

  @override
  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) =>
      _masterRead(
        () => remote.getCompanyHsns(companyId),
        () => store.getCompanyHsns(companyId),
      );

  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) =>
      _masterRead(
        () => remote.getCompanySettings(companyId),
        () => store.getCompanySettings(companyId),
      );

  @override
  Future<void> saveCompanySettings(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveCompanySettings(data));

  @override
  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) =>
      _masterRead(
        () => remote.getNumberSeries(companyId),
        () => store.getNumberSeries(companyId),
      );

  @override
  Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) => remote.requestCompanyRegistration(company: company, owner: owner);

  @override
  Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) => remote.verifyCompanyRegistrationOtp(
    registrationId: registrationId,
    code: code,
  );

  @override
  Future<void> registerSuperAdminDevice(String token, {String? label}) =>
      remote.registerSuperAdminDevice(token, label: label);

  @override
  Future<List<Map<String, dynamic>>> listCompanyRegistrations({
    int limit = 50,
  }) => remote.listCompanyRegistrations(limit: limit);

  @override
  Future<Map<String, dynamic>> approveCompanyRegistration(
    String registrationId,
  ) => remote.approveCompanyRegistration(registrationId);

  // ─── ITEMS ─────────────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getItemGroups(String companyId) =>
      _masterRead(
        () => remote.getItemGroups(companyId),
        () => store.getItemGroups(companyId),
      );

  @override
  Future<List<Map<String, dynamic>>> getAllItems(String companyId) =>
      _masterRead(
        () => remote.getAllItems(companyId),
        () => store.getAllItems(companyId),
      );

  @override
  Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) => _masterRead(
    () => remote.getVariantsByGroup(itemId, onlySellable: onlySellable),
    () => store.getVariantsByGroup(itemId, onlySellable: onlySellable),
  );

  @override
  Future<void> deleteItemMaster(String id) =>
      _requireOnlineMaster(() => remote.deleteItemMaster(id));

  @override
  Future<void> upsertVariant(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.upsertVariant(data));

  @override
  Future<void> deleteVariant(String variantId) =>
      _requireOnlineMaster(() => remote.deleteVariant(variantId));

  @override
  Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) => _requireOnlineMaster(
    () => remote.setDefaultVariant(itemId: itemId, variantId: variantId),
  );

  @override
  Future<String> uploadItemImage(
    String id,
    List<int> bytes,
    String extension,
  ) => _requireOnlineMaster(() => remote.uploadItemImage(id, bytes, extension));

  @override
  Future<void> saveItemGroup(Map<String, dynamic> itemData) =>
      _requireOnlineMaster(() => remote.saveItemGroup(itemData));

  @override
  Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) => _requireOnlineMaster(
    () => remote.setGroupDefaultVariantPointer(
      itemId: itemId,
      variantId: variantId,
    ),
  );

  // ─── TABLES ────────────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) => _txRead(
    () => remote.getTables(companyId),
    () => store.getTables(companyId),
  );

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
  }) => _requireOnlineMaster(
    () => remote.createTable(
      companyId: companyId,
      tableNumber: tableNumber,
      section: section,
      sectionId: sectionId,
      allocatedWaiterId: allocatedWaiterId,
      sortOrder: sortOrder,
      seatingCapacity: seatingCapacity,
      isActive: isActive,
    ),
  );

  @override
  Future<void> updateTable({
    required String id,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    bool setAllocatedWaiter = false,
    int? sortOrder,
    required int seatingCapacity,
    required bool isActive,
  }) => _requireOnlineMaster(
    () => remote.updateTable(
      id: id,
      tableNumber: tableNumber,
      section: section,
      sectionId: sectionId,
      allocatedWaiterId: allocatedWaiterId,
      setAllocatedWaiter: setAllocatedWaiter,
      sortOrder: sortOrder,
      seatingCapacity: seatingCapacity,
      isActive: isActive,
    ),
  );

  @override
  Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  }) => _requireOnlineMaster(
    () => remote.assignTableWaiter(
      companyId: companyId,
      tableId: tableId,
      waiterId: waiterId,
      waiterName: waiterName,
      sessionId: sessionId,
    ),
  );

  @override
  Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) async {
    if (!sync.isOffline) {
      for (final tid in tableIds) {
        await sync.ensureOpenTableSynced(companyId, tid);
      }
    }
    final sid = await store.mergeTablesOffline(
      cid: companyId,
      tableIds: tableIds,
      openedBy: openedBy,
      waiterId: waiterId,
      waiterName: waiterName,
      pax: pax,
    );
    await _pushAfterWrite();
    return sid;
  }

  @override
  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) async {
    await store.unmergeTablesOffline(
      sessionId: sessionId,
      removeTableId: removeTableId,
    );
    await _pushAfterWrite();
  }

  @override
  Future<bool> isTableOccupied(String tableId) => _txRead(
    () => remote.isTableOccupied(tableId),
    () async {
      final row = await store.db.one(
        "SELECT 1 AS x FROM table_session WHERE table_id = :t AND status = 'open' LIMIT 1",
        {'t': tableId},
      );
      if (row != null) return true;
      for (final s in await store.db.rows(
        "SELECT merged_table_ids FROM table_session WHERE status = 'open' AND merged_table_ids IS NOT NULL",
      )) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          return true;
        }
      }
      return false;
    },
  );

  // ─── PRINTING, TIMINGS, CATEGORIES & SECTIONS ──────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getPrinters(String companyId) =>
      _masterRead(
        () => remote.getPrinters(companyId),
        () => store.getPrinters(companyId),
      );

  @override
  Future<void> savePrinter(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.savePrinter(data));

  @override
  Future<void> deletePrinter(String printerId) =>
      _requireOnlineMaster(() => remote.deletePrinter(printerId));

  @override
  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId) =>
      _masterRead(
        () => remote.getPrinterRoutes(companyId),
        () => store.getPrinterRoutes(companyId),
      );

  @override
  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) => _requireOnlineMaster(
    () => remote.replacePrinterRoutes(companyId: companyId, routes: routes),
  );

  @override
  Future<Map<String, dynamic>?> getPrintConfig(String companyId) => _masterRead(
    () => remote.getPrintConfig(companyId),
    () => store.getPrintConfig(companyId),
  );

  @override
  Future<void> savePrintConfig(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.savePrintConfig(data));

  @override
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) =>
      _masterRead(
        () => remote.getMenuSessions(companyId),
        () => store.getMenuSessions(companyId),
      );

  @override
  Future<void> saveMenuSession(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveMenuSession(data));

  @override
  Future<List<Map<String, dynamic>>> getItemMenuSessions(String companyId) =>
      _masterRead(
        () => remote.getItemMenuSessions(companyId),
        () => store.getItemMenuSessions(companyId),
      );

  @override
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) => _requireOnlineMaster(
    () => remote.setItemMenuSessions(
      companyId: companyId,
      itemId: itemId,
      sessionIds: sessionIds,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) => _txRead(
    () => remote.getSessionItemClosures(companyId, businessDate: businessDate),
    () => store.getSessionItemClosures(companyId, businessDate: businessDate),
  );

  @override
  Future<void> saveSessionItemClosure(Map<String, dynamic> data) async {
    await store.saveSessionItemClosureOffline(data);
    await _pushAfterWrite();
  }

  @override
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) async {
    await store.reopenAllSessionItemsOffline(
      cid: companyId,
      menuSessionId: menuSessionId,
      businessDate: businessDate,
      reopenedByName: reopenedByName,
    );
    await _pushAfterWrite();
  }

  @override
  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId) =>
      _masterRead(
        () => remote.getBuffetSessions(companyId),
        () => store.getBuffetSessions(companyId),
      );

  @override
  Future<void> saveBuffetSession(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveBuffetSession(data));

  @override
  Future<void> deleteBuffetSession(String sessionId) =>
      _requireOnlineMaster(() => remote.deleteBuffetSession(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getItemCategories(String companyId) =>
      _masterRead(
        () => remote.getItemCategories(companyId),
        () => store.getItemCategories(companyId),
      );

  @override
  Future<void> saveItemCategory(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveItemCategory(data));

  @override
  Future<List<Map<String, dynamic>>> getTableSections(String companyId) =>
      _masterRead(
        () => remote.getTableSections(companyId),
        () => store.getTableSections(companyId),
      );

  @override
  Future<void> saveTableSection(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.saveTableSection(data));

  // ─── COVERS, ORDERS, BILLS & KOT (OFFLINE-FIRST) ───────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) =>
      _txRead(
        () => remote.getCoversForSession(sessionId),
        () => store.getCoversForSession(sessionId),
      );

  @override
  Future<Map<String, double>> getCoverTotals(String sessionId) => _txRead(
    () => remote.getCoverTotals(sessionId),
    () => store.getCoverTotals(sessionId),
  );

  @override
  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(
    String sessionId,
  ) => _txRead(
    () => remote.getDetailedItemsForSession(sessionId),
    () => store.getDetailedItemsForSession(sessionId),
  );

  @override
  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) =>
      _txRead(
        () => remote.getSessionBills(sessionId),
        () => store.getSessionBills(sessionId),
      );

  @override
  Future<void> updateCoverPax(String coverId, int pax) async {
    await store.updateCoverPaxOffline(coverId, pax);
    await _pushAfterWrite();
  }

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
  }) async {
    await sync.ensureCoversOpenFromServer([coverId]);
    final res = await store.saveSentItemEditsOffline(
      cid: companyId,
      sessionId: sessionId,
      coverId: coverId,
      editedBy: editedBy,
      originalRawLines: originalRawLines,
      targetQtyByMergeKey: targetQtyByMergeKey,
      cancelReason: cancelReason,
      waiterId: waiterId,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
    return res;
  }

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
  }) async {
    await sync.ensureCoversOpenFromServer([
      for (final c in covers) c.cover.id,
    ]);
    final res = await store.settleOrPreBillCoversOffline(
      cid: companyId,
      sessionId: sessionId,
      tableId: tableId,
      tableName: tableName,
      billedBy: billedBy,
      covers: covers,
      splitMode: splitMode,
      discountKind: discountKind,
      discountValue: discountValue,
      gstType: gstType,
      roundOffMode: roundOffMode,
      paymentMode: paymentMode,
      printOnly: printOnly,
      serviceChargePercent: serviceChargePercent,
      waiterId: waiterId,
      waiterName: waiterName,
      split: split,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
    return res;
  }

  @override
  Future<void> reprintBill(String billId) async {
    await store.reprintBillOffline(billId);
    await _pushAfterWrite();
  }

  @override
  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) async {
    if (!sync.isOffline) {
      await sync.ensureCoverSynced(sessionId, coverNumber);
    }
    final res = await store.createCoverOffline(
      sessionId: sessionId,
      cid: companyId,
      coverNumber: coverNumber,
      label: label,
      pax: pax,
    );
    await _pushAfterWrite();
    return res;
  }

  @override
  Future<void> deleteCover(String coverId) async {
    await store.deleteCoverOffline(coverId);
    await _pushAfterWrite();
  }

  @override
  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) async {
    await sync.ensureCoversOpenFromServer([coverId]);
    await store.checkoutCoverOffline(
      coverId: coverId,
      sessionId: sessionId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
  }

  @override
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) async {
    if (!sync.isOffline && tableId != null) {
      await sync.ensureOpenTableSynced(companyId, tableId);
    }
    final res = await store.createOrderOffline(
      cid: companyId,
      tableId: tableId,
      openedBy: openedBy,
    );
    await _pushAfterWrite();
    return res;
  }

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
  }) async {
    final res = await store.createBillOffline(
      cid: companyId,
      billedBy: billedBy,
      tableSessionId: tableSessionId,
      waiterId: waiterId,
      waiterName: waiterName,
      subtotal: subtotal,
      taxAmount: taxAmount,
      discountAmount: discountAmount,
      discountType: discountType,
      totalAmount: totalAmount,
      paymentMode: paymentMode,
      billType: billType,
      billItems: billItems,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
    return res;
  }

  @override
  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) => _txRead(
    () => remote.getDashboardSummary(companyId, since: since),
    () => store.getDashboardSummary(companyId, since: since),
  );

  @override
  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) => _txRead(
    () => remote.getBills(companyId, startDate: startDate, endDate: endDate),
    () => store.getBills(companyId, startDate: startDate, endDate: endDate),
  );

  @override
  Future<void> cancelBill({required String billId, String? reason}) async {
    await store.cancelBillOffline(billId: billId, reason: reason);
    await _pushAfterWrite();
  }

  @override
  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) async {
    await store.updateBillOffline(
      billId: billId,
      items: items,
      removedItemIds: removedItemIds,
      discountAmount: discountAmount,
    );
    await _pushAfterWrite();
  }

  @override
  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) =>
      _txRead(
        () => remote.getOrderSummaryForTable(tableId),
        () => store.getOrderSummaryForTable(tableId),
      );

  @override
  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) async {
    final openBill = await store.db.one(
      "SELECT b.cover_id FROM bill_master b "
      "JOIN table_session s ON s.id = b.table_session_id "
      "WHERE s.table_id = :t AND s.status = 'open' AND b.status = 'open' LIMIT 1",
      {'t': tableId},
    );
    final cid = openBill?['cover_id'] as String?;
    if (cid != null) {
      await sync.ensureCoversOpenFromServer([cid]);
    }
    await store.checkoutTableOffline(
      tableId: tableId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
  }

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
  }) async {
    // Spec §1.7: when online, pull any open session + covers + bills for this
    // table directly into SQLite before opening locally so two devices don't
    // open the same table independently.
    if (!sync.isOffline) {
      await sync.ensureOpenTableSynced(companyId, tableId);
    }

    final res = await store.saveOrderWithKotOffline(
      cid: companyId,
      tableId: tableId,
      openedBy: openedBy,
      cart: cart,
      coverId: coverId,
      waiterId: waiterId,
      waiterName: waiterName,
      enteredBy: enteredBy,
      pax: pax,
      tableName: tableName,
      onlineCommon: _onlineCommon,
    );
    await _pushAfterWrite();
    return res;
  }

  @override
  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) => _txRead(
    () => remote.getActiveKots(companyId),
    () => store.getActiveKots(companyId),
  );

  @override
  Future<void> updateKotStatus(String kotId, String status) async {
    await store.updateKotStatusOffline(kotId, status);
    await _pushAfterWrite();
  }

  @override
  Future<void> updateKotItemStatus(String kotItemId, String status) async {
    await store.updateKotItemStatusOffline(kotItemId, status);
    await _pushAfterWrite();
  }

  @override
  Future<void> markKotSeen(String kotId) async {
    await store.markKotSeenOffline(kotId);
    await _pushAfterWrite();
  }

  // ─── INVENTORY ─────────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) =>
      _masterRead(
        () => remote.getRawMaterials(companyId),
        () => store.getRawMaterials(companyId),
      );

  @override
  Future<void> upsertRawMaterial(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.upsertRawMaterial(data));

  @override
  Future<void> deleteRawMaterial(String id) =>
      _requireOnlineMaster(() => remote.deleteRawMaterial(id));

  @override
  Future<List<Map<String, dynamic>>> getRecipeForVariant(
    String itemVariantId,
  ) => _masterRead(
    () => remote.getRecipeForVariant(itemVariantId),
    () => store.getRecipeForVariant(itemVariantId),
  );

  @override
  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) => _masterRead(
    () => remote.getAllRecipesForCompany(companyId, variantIds: variantIds),
    () => store.getAllRecipesForCompany(companyId, variantIds: variantIds),
  );

  @override
  Future<void> upsertRecipeLine(Map<String, dynamic> data) =>
      _requireOnlineMaster(() => remote.upsertRecipeLine(data));

  @override
  Future<void> deleteRecipeLine(String id) =>
      _requireOnlineMaster(() => remote.deleteRecipeLine(id));

  @override
  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) =>
      _masterRead(
        () => remote.countRecipeLinesUsingMaterial(rawMaterialId),
        () => store.countRecipeLinesUsingMaterial(rawMaterialId),
      );

  @override
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) =>
      _txRead(
        () => remote.getCurrentStock(companyId),
        () => store.getCurrentStock(companyId),
      );

  @override
  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => _txRead(
    () => remote.getStockLedger(
      companyId,
      from: from,
      to: to,
      rawMaterialId: rawMaterialId,
      limit: limit,
    ),
    () => store.getStockLedger(
      companyId,
      from: from,
      to: to,
      rawMaterialId: rawMaterialId,
      limit: limit,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) => _txRead(
    () => remote.getStaffConsumption(
      companyId,
      from: from,
      to: to,
      staffId: staffId,
    ),
    () => store.getStaffConsumption(
      companyId,
      from: from,
      to: to,
      staffId: staffId,
    ),
  );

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
  }) async {
    await store.submitStockAdjustmentOffline(
      cid: companyId,
      rawMaterialId: rawMaterialId,
      qty: qty,
      movementType: movementType,
      unitCost: unitCost,
      note: note,
      shiftLabel: shiftLabel,
      staffId: staffId,
    );
    await _pushAfterWrite();
  }
}
