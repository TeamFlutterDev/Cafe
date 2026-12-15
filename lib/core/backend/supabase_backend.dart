import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/split_payment.dart';
import '../services/supabase_service.dart';
import 'pos_backend.dart';

/// [PosBackend] over the existing, unchanged `SupabaseService`. This is the
/// default backend (`AppConfig.useSupabase == true`) — every call here is a
/// straight pass-through, so Supabase-mode behaviour is byte-for-byte what it
/// was before this facade existed.
class SupabaseBackend implements PosBackend {
  static const _readTimeout = Duration(seconds: 15);
  static const _writeTimeout = Duration(seconds: 25);
  static const _signOutTimeout = Duration(seconds: 6);

  Future<T> _timed<T>(Future<T> future, [Duration d = _readTimeout]) =>
      future.timeout(d);

  Future<T> _timedLong<T>(Future<T> future) => future.timeout(_writeTimeout);

  @override
  Future<void> init() => SupabaseService.init();

  // ─── AUTH ──────────────────────────────────────────────
  @override
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) => _timed(
    SupabaseService.signInWithUserMaster(
      input: input,
      password: password,
      forceLogin: forceLogin,
    ),
  );

  @override
  Future<void> setLoginStatus(String userId, bool isLogin) =>
      _timed(SupabaseService.setLoginStatus(userId, isLogin));

  @override
  Future<Map<String, dynamic>?> getUserSessionStatus(String userId) =>
      _timed(SupabaseService.getUserSessionStatus(userId));

  @override
  Future<void> signOut() =>
      _timed(SupabaseService.signOut(), _signOutTimeout);

  @override
  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) => _timed(
    SupabaseService.changePassword(
      userId: userId,
      currentPassword: currentPassword,
      newPassword: newPassword,
    ),
  );

  // ─── ROLES ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRoles(String companyId) =>
      SupabaseService.getRoles(companyId);

  @override
  Future<Map<String, dynamic>?> getRoleByName(String companyId, String roleName) =>
      SupabaseService.getRoleByName(companyId, roleName);

  @override
  Future<void> upsertRole(Map<String, dynamic> data) =>
      SupabaseService.upsertRole(data);

  @override
  Future<void> deleteRole(String roleId) => SupabaseService.deleteRole(roleId);

  // ─── USERS ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId) =>
      _timed(SupabaseService.getUsersForCompany(companyId));

  @override
  Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      _timed(SupabaseService.getUserPermissions(userId));

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) =>
      _timed(SupabaseService.getAccessRoles(companyId));

  @override
  Future<void> saveAccessRole(Map<String, dynamic> role) =>
      _timed(SupabaseService.saveAccessRole(role));

  @override
  Future<Map<String, dynamic>?> getUserAccess(String userId) =>
      _timed(SupabaseService.getUserAccess(userId));

  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(List<String> userIds) =>
      _timed(SupabaseService.getUserAccessRows(userIds));

  @override
  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) => _timed(
    SupabaseService.saveUserAccess(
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
  }) => _timed(
    SupabaseService.verifyPassword(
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
  }) => _timedLong(
    SupabaseService.upsertUserWithPermissions(
      userData: userData,
      permissionData: permissionData,
      isNew: isNew,
    ),
  );

  @override
  Future<String> uploadAvatar(String userId, List<int> bytes, String extension) =>
      _timedLong(SupabaseService.uploadAvatar(userId, bytes, extension));

  @override
  Future<void> forceLogoutUser(String userId) =>
      _timed(SupabaseService.forceLogoutUser(userId));

  @override
  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) => _timed(
    SupabaseService.updateOwnProfile(
      userId: userId,
      userName: userName,
      phone: phone,
      email: email,
      avatarUrl: avatarUrl,
    ),
  );

  // ─── COMPANY ───────────────────────────────────────────
  @override
  Future<Map<String, dynamic>?> getCompany(String companyId) =>
      _timed(SupabaseService.getCompany(companyId));

  @override
  Future<void> updateCompany(String companyId, Map<String, dynamic> data) =>
      _timed(SupabaseService.updateCompany(companyId, data));

  @override
  Future<void> saveCompanyHsn(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveCompanyHsn(data));

  @override
  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) =>
      _timed(SupabaseService.getCompanyHsns(companyId));

  // ─── COMPANY SETTINGS & NUMBERING ──────────────────────
  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) =>
      _timed(SupabaseService.getCompanySettings(companyId));

  @override
  Future<void> saveCompanySettings(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveCompanySettings(data));

  @override
  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) =>
      _timed(SupabaseService.getNumberSeries(companyId));

  // ─── COMPANY SELF-REGISTRATION ─────────────────────────
  @override
  Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) => _timedLong(
    SupabaseService.requestCompanyRegistration(company: company, owner: owner),
  );

  @override
  Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) => _timedLong(
    SupabaseService.verifyCompanyRegistrationOtp(
      registrationId: registrationId,
      code: code,
    ),
  );

  @override
  Future<void> registerSuperAdminDevice(String token, {String? label}) =>
      _timed(SupabaseService.registerSuperAdminDevice(token, label: label));

  @override
  Future<List<Map<String, dynamic>>> listCompanyRegistrations({int limit = 50}) =>
      _timed(SupabaseService.listCompanyRegistrations(limit: limit));

  @override
  Future<Map<String, dynamic>> approveCompanyRegistration(String registrationId) =>
      _timedLong(SupabaseService.approveCompanyRegistration(registrationId));

  // ─── ITEMS ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getItemGroups(String companyId) =>
      _timed(SupabaseService.getItemGroups(companyId));

  @override
  Future<List<Map<String, dynamic>>> getAllItems(String companyId) =>
      _timed(SupabaseService.getAllItems(companyId));

  @override
  Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) => _timed(
    SupabaseService.getVariantsByGroup(itemId, onlySellable: onlySellable),
  );

  @override
  Future<void> deleteItemMaster(String id) =>
      _timed(SupabaseService.deleteItemMaster(id));

  @override
  Future<void> upsertVariant(Map<String, dynamic> data) =>
      _timed(SupabaseService.upsertVariant(data));

  @override
  Future<void> deleteVariant(String variantId) =>
      _timed(SupabaseService.deleteVariant(variantId));

  @override
  Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) => _timed(
    SupabaseService.setDefaultVariant(itemId: itemId, variantId: variantId),
  );

  @override
  Future<String> uploadItemImage(String id, List<int> bytes, String extension) =>
      _timedLong(SupabaseService.uploadItemImage(id, bytes, extension));

  @override
  Future<void> saveItemGroup(Map<String, dynamic> itemData) =>
      _timed(SupabaseService.saveItemGroup(itemData));

  @override
  Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) => _timed(
    SupabaseService.setGroupDefaultVariantPointer(
      itemId: itemId,
      variantId: variantId,
    ),
  );

  // ─── TABLES ────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) =>
      _timed(SupabaseService.getTables(companyId));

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
  }) => _timed(
    SupabaseService.createTable(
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
  }) => _timed(
    SupabaseService.updateTable(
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
  }) => _timed(
    SupabaseService.assignTableWaiter(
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
  }) => _timed(
    SupabaseService.mergeTables(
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
  }) => _timed(
    SupabaseService.unmergeTables(
      sessionId: sessionId,
      removeTableId: removeTableId,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getItemCategories(String companyId) =>
      _timed(SupabaseService.getItemCategories(companyId));

  @override
  Future<void> saveItemCategory(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveItemCategory(data));

  @override
  Future<List<Map<String, dynamic>>> getTableSections(String companyId) =>
      _timed(SupabaseService.getTableSections(companyId));

  @override
  Future<void> saveTableSection(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveTableSection(data));

  @override
  Future<List<Map<String, dynamic>>> getPrinters(String companyId) =>
      _timed(SupabaseService.getPrinters(companyId));

  @override
  Future<void> savePrinter(Map<String, dynamic> data) =>
      _timed(SupabaseService.savePrinter(data));

  @override
  Future<void> deletePrinter(String printerId) =>
      _timed(SupabaseService.deletePrinter(printerId));

  @override
  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId) =>
      _timed(SupabaseService.getPrinterRoutes(companyId));

  @override
  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) => _timed(
    SupabaseService.replacePrinterRoutes(companyId: companyId, routes: routes),
  );

  @override
  Future<Map<String, dynamic>?> getPrintConfig(String companyId) =>
      _timed(SupabaseService.getPrintConfig(companyId));

  @override
  Future<void> savePrintConfig(Map<String, dynamic> data) =>
      _timed(SupabaseService.savePrintConfig(data));

  @override
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) =>
      _timed(SupabaseService.getMenuSessions(companyId));

  @override
  Future<void> saveMenuSession(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveMenuSession(data));

  @override
  Future<List<Map<String, dynamic>>> getItemMenuSessions(String companyId) =>
      _timed(SupabaseService.getItemMenuSessions(companyId));

  @override
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) => _timed(
    SupabaseService.setItemMenuSessions(
      companyId: companyId,
      itemId: itemId,
      sessionIds: sessionIds,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) => _timed(
    SupabaseService.getSessionItemClosures(
      companyId,
      businessDate: businessDate,
    ),
  );

  @override
  Future<void> saveSessionItemClosure(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveSessionItemClosure(data));

  @override
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) => _timed(
    SupabaseService.reopenAllSessionItems(
      companyId: companyId,
      menuSessionId: menuSessionId,
      businessDate: businessDate,
      reopenedByName: reopenedByName,
    ),
  );

  @override
  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId) =>
      _timed(SupabaseService.getBuffetSessions(companyId));

  @override
  Future<void> saveBuffetSession(Map<String, dynamic> data) =>
      _timed(SupabaseService.saveBuffetSession(data));

  @override
  Future<void> deleteBuffetSession(String sessionId) =>
      _timed(SupabaseService.deleteBuffetSession(sessionId));

  @override
  Future<bool> isTableOccupied(String tableId) =>
      _timed(SupabaseService.isTableOccupied(tableId));

  // ─── TABLE COVERS ──────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) =>
      _timed(SupabaseService.getCoversForSession(sessionId));

  @override
  Future<Map<String, double>> getCoverTotals(String sessionId) =>
      _timed(SupabaseService.getCoverTotals(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(String sessionId) =>
      _timedLong(SupabaseService.getDetailedItemsForSession(sessionId));

  @override
  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) =>
      _timed(SupabaseService.getSessionBills(sessionId));

  @override
  Future<void> updateCoverPax(String coverId, int pax) =>
      _timed(SupabaseService.updateCoverPax(coverId, pax));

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
  }) => _timedLong(
    SupabaseService.saveSentItemEdits(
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
  }) => _timedLong(
    SupabaseService.settleOrPreBillCovers(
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
      _timed(SupabaseService.reprintBill(billId));

  @override
  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) => _timed(
    SupabaseService.createCover(
      sessionId: sessionId,
      companyId: companyId,
      coverNumber: coverNumber,
      label: label,
      pax: pax,
    ),
  );

  @override
  Future<void> deleteCover(String coverId) =>
      _timed(SupabaseService.deleteCover(coverId));

  @override
  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) => _timedLong(
    SupabaseService.checkoutCover(
      coverId: coverId,
      sessionId: sessionId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
    ),
  );

  // ─── ORDERS (TABLE SESSIONS) ───────────────────────────
  @override
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) => _timed(
    SupabaseService.createOrder(
      companyId: companyId,
      tableId: tableId,
      openedBy: openedBy,
      orderType: orderType,
    ),
  );

  // ─── BILLS ─────────────────────────────────────────────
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
  }) => _timedLong(
    SupabaseService.createBill(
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
  }) => _timedLong(
    SupabaseService.getBills(
      companyId,
      startDate: startDate,
      endDate: endDate,
    ),
  );

  @override
  Future<void> cancelBill({required String billId, String? reason}) =>
      _timed(SupabaseService.cancelBill(billId: billId, reason: reason));

  @override
  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) => _timedLong(
    SupabaseService.updateBill(
      billId: billId,
      items: items,
      removedItemIds: removedItemIds,
      discountAmount: discountAmount,
    ),
  );

  // ─── KOT / ORDER-TAKING ────────────────────────────────
  @override
  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) =>
      _timed(SupabaseService.getOrderSummaryForTable(tableId));

  @override
  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) => _timedLong(
    SupabaseService.checkoutTable(
      tableId: tableId,
      paymentMode: paymentMode,
      discountPercent: discountPercent,
    ),
  );

  @override
  Future<({String sessionId, String coverId, String? kotNumber})> saveOrderWithKot({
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
  }) => _timedLong(
    SupabaseService.saveOrderWithKot(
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
      _timed(SupabaseService.getActiveKots(companyId));

  @override
  Future<void> updateKotStatus(String kotId, String status) =>
      _timed(SupabaseService.updateKotStatus(kotId, status));

  @override
  Future<void> updateKotItemStatus(String kotItemId, String status) =>
      _timed(SupabaseService.updateKotItemStatus(kotItemId, status));

  @override
  Future<void> markKotSeen(String kotId) =>
      _timed(SupabaseService.markKotSeen(kotId));

  // ─── INVENTORY: RAW MATERIAL ───────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) =>
      _timed(SupabaseService.getRawMaterials(companyId));

  @override
  Future<void> upsertRawMaterial(Map<String, dynamic> data) =>
      _timed(SupabaseService.upsertRawMaterial(data));

  @override
  Future<void> deleteRawMaterial(String id) =>
      _timed(SupabaseService.deleteRawMaterial(id));

  // ─── INVENTORY: RECIPE ─────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRecipeForVariant(String itemVariantId) =>
      _timed(SupabaseService.getRecipeForVariant(itemVariantId));

  @override
  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) => _timedLong(
    SupabaseService.getAllRecipesForCompany(
      companyId,
      variantIds: variantIds,
    ),
  );

  @override
  Future<void> upsertRecipeLine(Map<String, dynamic> data) =>
      _timed(SupabaseService.upsertRecipeLine(data));

  @override
  Future<void> deleteRecipeLine(String id) =>
      _timed(SupabaseService.deleteRecipeLine(id));

  @override
  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) =>
      _timed(SupabaseService.countRecipeLinesUsingMaterial(rawMaterialId));

  // ─── INVENTORY: STOCK ──────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) =>
      _timed(SupabaseService.getCurrentStock(companyId));

  @override
  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => _timedLong(
    SupabaseService.getStockLedger(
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
  }) => _timedLong(
    SupabaseService.getStaffConsumption(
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
  }) => _timed(
    SupabaseService.submitStockAdjustment(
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
  }) => _timed(SupabaseService.getDashboardSummary(companyId, since: since));
}
