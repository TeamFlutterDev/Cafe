/// Strict online-only [PosBackend] wrapper over [LocalMySqlBackend] for
/// remote IP devices (mobiles / secondary terminals) in Local mode.
///
/// Unlike [SyncedLocalBackend], this never reads from or writes to `OfflineDb`
/// or `sync_outbox`. Every operation verifies live reachability to the main
/// MySQL server via [LocalServerMonitor] and writes directly to MySQL so no
/// order, KOT, bill, or status change is ever trapped locally on a remote
/// device.
library;

import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/split_payment.dart';
import '../../local/local_connectivity.dart';
import '../../local/local_db.dart';
import '../../local/offline_sync_models.dart';
import '../pos_backend.dart';
import 'local_mysql_backend.dart';

class StrictRemoteLocalBackend implements PosBackend {
  StrictRemoteLocalBackend({
    required this.remote,
    required this.monitor,
  });

  final LocalMySqlBackend remote;
  final LocalServerMonitor monitor;

  Future<T> _online<T>(Future<T> Function() fn) async {
    await monitor.ensureConnected();
    try {
      final result = await fn();
      monitor.noteServerActivity();
      return result;
    } on Object catch (e) {
      if (isOfflineError(e)) {
        monitor.markDisconnected(e.toString());
        throw LocalDbException(monitor.disconnectedMessage, cause: e);
      }
      rethrow;
    }
  }

  @override
  Future<void> init() => remote.init();

  // ─── AUTH ──────────────────────────────────────────────────────────────────

  @override
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) => _online(
    () => remote.signInWithUserMaster(
      input: input,
      password: password,
      forceLogin: forceLogin,
    ),
  );

  @override
  Future<void> setLoginStatus(String userId, bool isLogin) =>
      _online(() => remote.setLoginStatus(userId, isLogin));

  @override
  Future<Map<String, dynamic>?> getUserSessionStatus(String userId) =>
      _online(() => remote.getUserSessionStatus(userId));

  @override
  Future<void> signOut() => remote.signOut();

  @override
  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) => _online(
    () => remote.changePassword(
      userId: userId,
      currentPassword: currentPassword,
      newPassword: newPassword,
    ),
  );

  // ─── USERS & ROLES ─────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getRoles(String companyId) =>
      _online(() => remote.getRoles(companyId));

  @override
  Future<Map<String, dynamic>?> getRoleByName(
    String companyId,
    String roleName,
  ) => _online(() => remote.getRoleByName(companyId, roleName));

  @override
  Future<void> upsertRole(Map<String, dynamic> data) =>
      _online(() => remote.upsertRole(data));

  @override
  Future<void> deleteRole(String roleId) =>
      _online(() => remote.deleteRole(roleId));

  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId) =>
      _online(() => remote.getUsersForCompany(companyId));

  @override
  Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      _online(() => remote.getUserPermissions(userId));

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) =>
      _online(() => remote.getAccessRoles(companyId));

  @override
  Future<void> saveAccessRole(Map<String, dynamic> role) =>
      _online(() => remote.saveAccessRole(role));

  @override
  Future<Map<String, dynamic>?> getUserAccess(String userId) =>
      _online(() => remote.getUserAccess(userId));

  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(List<String> userIds) =>
      _online(() => remote.getUserAccessRows(userIds));

  @override
  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) => _online(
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
  }) => _online(
    () => remote.verifyPassword(
      companyId: companyId,
      username: username,
      password: password,
    ),
  );

  @override
  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) => _online(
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
  ) => _online(() => remote.uploadAvatar(userId, bytes, extension));

  @override
  Future<void> forceLogoutUser(String userId) =>
      _online(() => remote.forceLogoutUser(userId));

  @override
  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) => _online(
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
  Future<Map<String, dynamic>?> getCompany(String companyId) =>
      _online(() => remote.getCompany(companyId));

  @override
  Future<void> updateCompany(String companyId, Map<String, dynamic> data) =>
      _online(() => remote.updateCompany(companyId, data));

  @override
  Future<void> saveCompanyHsn(Map<String, dynamic> data) =>
      _online(() => remote.saveCompanyHsn(data));

  @override
  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) =>
      _online(() => remote.getCompanyHsns(companyId));

  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) =>
      _online(() => remote.getCompanySettings(companyId));

  @override
  Future<void> saveCompanySettings(Map<String, dynamic> data) =>
      _online(() => remote.saveCompanySettings(data));

  @override
  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) =>
      _online(() => remote.getNumberSeries(companyId));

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
      _online(() => remote.getItemGroups(companyId));

  @override
  Future<List<Map<String, dynamic>>> getAllItems(String companyId) =>
      _online(() => remote.getAllItems(companyId));

  @override
  Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) => _online(
    () => remote.getVariantsByGroup(itemId, onlySellable: onlySellable),
  );

  @override
  Future<void> deleteItemMaster(String id) =>
      _online(() => remote.deleteItemMaster(id));

  @override
  Future<void> upsertVariant(Map<String, dynamic> data) =>
      _online(() => remote.upsertVariant(data));

  @override
  Future<void> deleteVariant(String variantId) =>
      _online(() => remote.deleteVariant(variantId));

  @override
  Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) => _online(
    () => remote.setDefaultVariant(itemId: itemId, variantId: variantId),
  );

  @override
  Future<String> uploadItemImage(
    String id,
    List<int> bytes,
    String extension,
  ) => _online(() => remote.uploadItemImage(id, bytes, extension));

  @override
  Future<void> saveItemGroup(Map<String, dynamic> itemData) =>
      _online(() => remote.saveItemGroup(itemData));

  @override
  Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) => _online(
    () => remote.setGroupDefaultVariantPointer(
      itemId: itemId,
      variantId: variantId,
    ),
  );

  // ─── TABLES ────────────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) =>
      _online(() => remote.getTables(companyId));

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
  }) => _online(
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
  }) => _online(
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
  }) => _online(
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
  }) => _online(
    () => remote.mergeTables(
      companyId: companyId,
      tableIds: tableIds,
      openedBy: openedBy,
      waiterId: waiterId,
      waiterName: waiterName,
      pax: pax,
    ),
  );

  @override
  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) => _online(
    () => remote.unmergeTables(
      sessionId: sessionId,
      removeTableId: removeTableId,
    ),
  );

  @override
  Future<bool> isTableOccupied(String tableId) =>
      _online(() => remote.isTableOccupied(tableId));

  // ─── PRINTING, TIMINGS, CATEGORIES & SECTIONS ──────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getPrinters(String companyId) =>
      _online(() => remote.getPrinters(companyId));

  @override
  Future<void> savePrinter(Map<String, dynamic> data) =>
      _online(() => remote.savePrinter(data));

  @override
  Future<void> deletePrinter(String printerId) =>
      _online(() => remote.deletePrinter(printerId));

  @override
  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId) =>
      _online(() => remote.getPrinterRoutes(companyId));

  @override
  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) => _online(
    () => remote.replacePrinterRoutes(companyId: companyId, routes: routes),
  );

  @override
  Future<Map<String, dynamic>?> getPrintConfig(String companyId) =>
      _online(() => remote.getPrintConfig(companyId));

  @override
  Future<void> savePrintConfig(Map<String, dynamic> data) =>
      _online(() => remote.savePrintConfig(data));

  @override
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) =>
      _online(() => remote.getMenuSessions(companyId));

  @override
  Future<void> saveMenuSession(Map<String, dynamic> data) =>
      _online(() => remote.saveMenuSession(data));

  @override
  Future<List<Map<String, dynamic>>> getItemMenuSessions(String companyId) =>
      _online(() => remote.getItemMenuSessions(companyId));

  @override
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) => _online(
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
  }) => _online(
    () => remote.getSessionItemClosures(companyId, businessDate: businessDate),
  );

  @override
  Future<void> saveSessionItemClosure(Map<String, dynamic> data) =>
      _online(() => remote.saveSessionItemClosure(data));

  @override
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) => _online(
    () => remote.reopenAllSessionItems(
      companyId: companyId,
      menuSessionId: menuSessionId,
      businessDate: businessDate,
      reopenedByName: reopenedByName,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId) =>
      _online(() => remote.getBuffetSessions(companyId));

  @override
  Future<void> saveBuffetSession(Map<String, dynamic> data) =>
      _online(() => remote.saveBuffetSession(data));

  @override
  Future<void> deleteBuffetSession(String sessionId) =>
      _online(() => remote.deleteBuffetSession(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getItemCategories(String companyId) =>
      _online(() => remote.getItemCategories(companyId));

  @override
  Future<void> saveItemCategory(Map<String, dynamic> data) =>
      _online(() => remote.saveItemCategory(data));

  @override
  Future<List<Map<String, dynamic>>> getTableSections(String companyId) =>
      _online(() => remote.getTableSections(companyId));

  @override
  Future<void> saveTableSection(Map<String, dynamic> data) =>
      _online(() => remote.saveTableSection(data));

  // ─── COVERS, ORDERS, BILLS & KOT (LIVE MYSQL ONLY) ─────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) =>
      _online(() => remote.getCoversForSession(sessionId));

  @override
  Future<Map<String, double>> getCoverTotals(String sessionId) =>
      _online(() => remote.getCoverTotals(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(
    String sessionId,
  ) => _online(() => remote.getDetailedItemsForSession(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) =>
      _online(() => remote.getSessionBills(sessionId));

  @override
  Future<void> updateCoverPax(String coverId, int pax) =>
      _online(() => remote.updateCoverPax(coverId, pax));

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
  }) => _online(
    () => remote.saveSentItemEdits(
      companyId: companyId,
      sessionId: sessionId,
      coverId: coverId,
      editedBy: editedBy,
      originalRawLines: originalRawLines,
      targetQtyByMergeKey: targetQtyByMergeKey,
      cancelReason: cancelReason,
      waiterId: waiterId,
    ),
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
  }) => _online(
    () => remote.settleOrPreBillCovers(
      companyId: companyId,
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
    ),
  );

  @override
  Future<void> reprintBill(String billId) =>
      _online(() => remote.reprintBill(billId));

  @override
  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) => _online(
    () => remote.createCover(
      sessionId: sessionId,
      companyId: companyId,
      coverNumber: coverNumber,
      label: label,
      pax: pax,
    ),
  );

  @override
  Future<void> deleteCover(String coverId) =>
      _online(() => remote.deleteCover(coverId));

  @override
  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) => _online(
    () => remote.checkoutCover(
      coverId: coverId,
      sessionId: sessionId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
    ),
  );

  @override
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) => _online(
    () => remote.createOrder(
      companyId: companyId,
      tableId: tableId,
      openedBy: openedBy,
      orderType: orderType,
    ),
  );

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
  }) => _online(
    () => remote.createBill(
      companyId: companyId,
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
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) => _online(
    () => remote.getBills(companyId, startDate: startDate, endDate: endDate),
  );

  @override
  Future<void> cancelBill({required String billId, String? reason}) =>
      _online(() => remote.cancelBill(billId: billId, reason: reason));

  @override
  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) => _online(
    () => remote.updateBill(
      billId: billId,
      items: items,
      removedItemIds: removedItemIds,
      discountAmount: discountAmount,
    ),
  );

  @override
  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) =>
      _online(() => remote.getOrderSummaryForTable(tableId));

  @override
  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) => _online(
    () => remote.checkoutTable(
      tableId: tableId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
    ),
  );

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
  }) => _online(
    () => remote.saveOrderWithKot(
      companyId: companyId,
      tableId: tableId,
      openedBy: openedBy,
      cart: cart,
      coverId: coverId,
      waiterId: waiterId,
      waiterName: waiterName,
      enteredBy: enteredBy,
      pax: pax,
      tableName: tableName,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) =>
      _online(() => remote.getActiveKots(companyId));

  @override
  Future<void> updateKotStatus(String kotId, String status) =>
      _online(() => remote.updateKotStatus(kotId, status));

  @override
  Future<void> updateKotItemStatus(String kotItemId, String status) =>
      _online(() => remote.updateKotItemStatus(kotItemId, status));

  @override
  Future<void> markKotSeen(String kotId) =>
      _online(() => remote.markKotSeen(kotId));

  // ─── INVENTORY ─────────────────────────────────────────────────────────────

  @override
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) =>
      _online(() => remote.getRawMaterials(companyId));

  @override
  Future<void> upsertRawMaterial(Map<String, dynamic> data) =>
      _online(() => remote.upsertRawMaterial(data));

  @override
  Future<void> deleteRawMaterial(String id) =>
      _online(() => remote.deleteRawMaterial(id));

  @override
  Future<List<Map<String, dynamic>>> getRecipeForVariant(
    String itemVariantId,
  ) => _online(() => remote.getRecipeForVariant(itemVariantId));

  @override
  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) => _online(
    () => remote.getAllRecipesForCompany(companyId, variantIds: variantIds),
  );

  @override
  Future<void> upsertRecipeLine(Map<String, dynamic> data) =>
      _online(() => remote.upsertRecipeLine(data));

  @override
  Future<void> deleteRecipeLine(String id) =>
      _online(() => remote.deleteRecipeLine(id));

  @override
  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) =>
      _online(() => remote.countRecipeLinesUsingMaterial(rawMaterialId));

  @override
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) =>
      _online(() => remote.getCurrentStock(companyId));

  @override
  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => _online(
    () => remote.getStockLedger(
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
  }) => _online(
    () => remote.getStaffConsumption(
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
  }) => _online(
    () => remote.submitStockAdjustment(
      companyId: companyId,
      rawMaterialId: rawMaterialId,
      qty: qty,
      movementType: movementType,
      unitCost: unitCost,
      note: note,
      shiftLabel: shiftLabel,
      staffId: staffId,
    ),
  );

  @override
  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) => _online(() => remote.getDashboardSummary(companyId, since: since));
}
