import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/split_payment.dart';
import 'app_config.dart';
import 'pos_backend.dart';
import 'rest/rest_backend.dart';
import 'supabase_backend.dart';

/// Drop-in replacement for `SupabaseService.xxx(...)` calls: same method
/// names, same signatures, same return shapes — just `Backend.` instead of
/// `SupabaseService.`. Which implementation actually runs is decided once, at
/// compile time, by [AppConfig.useSupabase]; screens never see the switch.
/// Local mode (the restaurant's own MySQL) replaces it once at startup with
/// [use], before any screen is shown.
class Backend {
  Backend._();

  static PosBackend _i = AppConfig.useSupabase
      ? SupabaseBackend()
      : RestBackend();

  /// Switches to another backend. Called only during startup.
  static void use(PosBackend backend) => _i = backend;

  // ─── AUTH ──────────────────────────────────────────────
  static Future<void> init() => _i.init();

  static Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) => _i.signInWithUserMaster(
    input: input,
    password: password,
    forceLogin: forceLogin,
  );

  static Future<void> setLoginStatus(String userId, bool isLogin) =>
      _i.setLoginStatus(userId, isLogin);

  static Future<Map<String, dynamic>?> getUserSessionStatus(String userId) =>
      _i.getUserSessionStatus(userId);

  static Future<void> signOut() => _i.signOut();

  static Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) => _i.changePassword(
    userId: userId,
    currentPassword: currentPassword,
    newPassword: newPassword,
  );

  // ─── ROLES ─────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getRoles(String companyId) =>
      _i.getRoles(companyId);

  static Future<Map<String, dynamic>?> getRoleByName(String companyId, String roleName) =>
      _i.getRoleByName(companyId, roleName);

  static Future<void> upsertRole(Map<String, dynamic> data) => _i.upsertRole(data);

  static Future<void> deleteRole(String roleId) => _i.deleteRole(roleId);

  // ─── USERS ─────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId) =>
      _i.getUsersForCompany(companyId);

  static Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      _i.getUserPermissions(userId);

  static Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) =>
      _i.getAccessRoles(companyId);

  static Future<void> saveAccessRole(Map<String, dynamic> role) =>
      _i.saveAccessRole(role);

  static Future<Map<String, dynamic>?> getUserAccess(String userId) =>
      _i.getUserAccess(userId);

  static Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) => _i.getUserAccessRows(userIds);

  static Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) => _i.saveUserAccess(
    userId: userId,
    roleKey: roleKey,
    overrides: overrides,
  );

  static Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) => _i.verifyPassword(
    companyId: companyId,
    username: username,
    password: password,
  );

  static Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) => _i.upsertUserWithPermissions(
    userData: userData,
    permissionData: permissionData,
    isNew: isNew,
  );

  static Future<String> uploadAvatar(String userId, List<int> bytes, String extension) =>
      _i.uploadAvatar(userId, bytes, extension);

  static Future<void> forceLogoutUser(String userId) => _i.forceLogoutUser(userId);

  static Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) => _i.updateOwnProfile(
    userId: userId,
    userName: userName,
    phone: phone,
    email: email,
    avatarUrl: avatarUrl,
  );

  // ─── COMPANY ───────────────────────────────────────────
  static Future<Map<String, dynamic>?> getCompany(String companyId) =>
      _i.getCompany(companyId);

  static Future<void> updateCompany(String companyId, Map<String, dynamic> data) =>
      _i.updateCompany(companyId, data);

  static Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) =>
      _i.getCompanyHsns(companyId);

  /// Adds or updates one HSN / GST code (matched on `id`).
  static Future<void> saveCompanyHsn(Map<String, dynamic> data) =>
      _i.saveCompanyHsn(data);

  // ─── COMPANY SETTINGS & NUMBERING ──────────────────────
  static Future<Map<String, dynamic>?> getCompanySettings(String companyId) =>
      _i.getCompanySettings(companyId);

  static Future<void> saveCompanySettings(Map<String, dynamic> data) =>
      _i.saveCompanySettings(data);

  static Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) =>
      _i.getNumberSeries(companyId);

  // ─── COMPANY SELF-REGISTRATION ─────────────────────────
  static Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) => _i.requestCompanyRegistration(company: company, owner: owner);

  static Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) => _i.verifyCompanyRegistrationOtp(registrationId: registrationId, code: code);

  static Future<void> registerSuperAdminDevice(String token, {String? label}) =>
      _i.registerSuperAdminDevice(token, label: label);

  static Future<List<Map<String, dynamic>>> listCompanyRegistrations({int limit = 50}) =>
      _i.listCompanyRegistrations(limit: limit);

  static Future<Map<String, dynamic>> approveCompanyRegistration(String registrationId) =>
      _i.approveCompanyRegistration(registrationId);

  // ─── ITEMS ─────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getItemGroups(String companyId) =>
      _i.getItemGroups(companyId);

  static Future<List<Map<String, dynamic>>> getAllItems(String companyId) =>
      _i.getAllItems(companyId);

  static Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) => _i.getVariantsByGroup(itemId, onlySellable: onlySellable);

  static Future<void> deleteItemMaster(String id) => _i.deleteItemMaster(id);

  static Future<void> upsertVariant(Map<String, dynamic> data) => _i.upsertVariant(data);

  static Future<void> deleteVariant(String variantId) => _i.deleteVariant(variantId);

  static Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) => _i.setDefaultVariant(itemId: itemId, variantId: variantId);

  static Future<String> uploadItemImage(String id, List<int> bytes, String extension) =>
      _i.uploadItemImage(id, bytes, extension);

  static Future<void> saveItemGroup(Map<String, dynamic> itemData) =>
      _i.saveItemGroup(itemData);

  static Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) => _i.setGroupDefaultVariantPointer(itemId: itemId, variantId: variantId);

  // ─── TABLES ────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getTables(String companyId) =>
      _i.getTables(companyId);

  static Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  }) => _i.createTable(
    companyId: companyId,
    tableNumber: tableNumber,
    section: section,
    sectionId: sectionId,
    allocatedWaiterId: allocatedWaiterId,
    sortOrder: sortOrder,
    seatingCapacity: seatingCapacity,
    isActive: isActive,
  );

  static Future<void> updateTable({
    required String id,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    bool setAllocatedWaiter = false,
    int? sortOrder,
    required int seatingCapacity,
    required bool isActive,
  }) => _i.updateTable(
    id: id,
    tableNumber: tableNumber,
    section: section,
    sectionId: sectionId,
    allocatedWaiterId: allocatedWaiterId,
    setAllocatedWaiter: setAllocatedWaiter,
    sortOrder: sortOrder,
    seatingCapacity: seatingCapacity,
    isActive: isActive,
  );

  static Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  }) => _i.assignTableWaiter(
    companyId: companyId,
    tableId: tableId,
    waiterId: waiterId,
    waiterName: waiterName,
    sessionId: sessionId,
  );

  static Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) => _i.mergeTables(
    companyId: companyId,
    tableIds: tableIds,
    openedBy: openedBy,
    waiterId: waiterId,
    waiterName: waiterName,
    pax: pax,
  );

  static Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) => _i.unmergeTables(
    sessionId: sessionId,
    removeTableId: removeTableId,
  );

  static Future<List<Map<String, dynamic>>> getPrinters(String companyId) =>
      _i.getPrinters(companyId);

  static Future<void> savePrinter(Map<String, dynamic> data) =>
      _i.savePrinter(data);

  static Future<void> deletePrinter(String printerId) =>
      _i.deletePrinter(printerId);

  static Future<List<Map<String, dynamic>>> getPrinterRoutes(
    String companyId,
  ) => _i.getPrinterRoutes(companyId);

  static Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) => _i.replacePrinterRoutes(companyId: companyId, routes: routes);

  static Future<Map<String, dynamic>?> getPrintConfig(String companyId) =>
      _i.getPrintConfig(companyId);

  static Future<void> savePrintConfig(Map<String, dynamic> data) =>
      _i.savePrintConfig(data);

  static Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) =>
      _i.getMenuSessions(companyId);

  static Future<void> saveMenuSession(Map<String, dynamic> data) =>
      _i.saveMenuSession(data);

  static Future<List<Map<String, dynamic>>> getItemMenuSessions(
    String companyId,
  ) => _i.getItemMenuSessions(companyId);

  static Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) => _i.setItemMenuSessions(
    companyId: companyId,
    itemId: itemId,
    sessionIds: sessionIds,
  );

  static Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) => _i.getSessionItemClosures(companyId, businessDate: businessDate);

  static Future<void> saveSessionItemClosure(Map<String, dynamic> data) =>
      _i.saveSessionItemClosure(data);

  static Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) => _i.reopenAllSessionItems(
    companyId: companyId,
    menuSessionId: menuSessionId,
    businessDate: businessDate,
    reopenedByName: reopenedByName,
  );

  static Future<List<Map<String, dynamic>>> getBuffetSessions(
    String companyId,
  ) => _i.getBuffetSessions(companyId);

  static Future<void> saveBuffetSession(Map<String, dynamic> data) =>
      _i.saveBuffetSession(data);

  static Future<void> deleteBuffetSession(String sessionId) =>
      _i.deleteBuffetSession(sessionId);

  static Future<bool> isTableOccupied(String tableId) => _i.isTableOccupied(tableId);

  static Future<List<Map<String, dynamic>>> getItemCategories(
    String companyId,
  ) => _i.getItemCategories(companyId);

  static Future<void> saveItemCategory(Map<String, dynamic> data) =>
      _i.saveItemCategory(data);

  static Future<List<Map<String, dynamic>>> getTableSections(
    String companyId,
  ) => _i.getTableSections(companyId);

  static Future<void> saveTableSection(Map<String, dynamic> data) =>
      _i.saveTableSection(data);

  // ─── TABLE COVERS ──────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) =>
      _i.getCoversForSession(sessionId);

  static Future<Map<String, double>> getCoverTotals(String sessionId) =>
      _i.getCoverTotals(sessionId);

  static Future<List<Map<String, dynamic>>> getDetailedItemsForSession(String sessionId) =>
      _i.getDetailedItemsForSession(sessionId);

  static Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) =>
      _i.getSessionBills(sessionId);

  static Future<void> updateCoverPax(String coverId, int pax) =>
      _i.updateCoverPax(coverId, pax);

  static Future<({String? cancelKotNumber, String? addKotNumber})>
  saveSentItemEdits({
    required String companyId,
    required String sessionId,
    required String coverId,
    required String editedBy,
    required List<CoverLine> originalRawLines,
    required Map<String, int> targetQtyByMergeKey,
    String? cancelReason,
    String? waiterId,
  }) => _i.saveSentItemEdits(
    companyId: companyId,
    sessionId: sessionId,
    coverId: coverId,
    editedBy: editedBy,
    originalRawLines: originalRawLines,
    targetQtyByMergeKey: targetQtyByMergeKey,
    cancelReason: cancelReason,
    waiterId: waiterId,
  );

  static Future<({String billNumber, List<String> billIds})>
  settleOrPreBillCovers({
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
  }) => _i.settleOrPreBillCovers(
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
  );

  static Future<void> reprintBill(String billId) => _i.reprintBill(billId);

  static Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) => _i.createCover(
    sessionId: sessionId,
    companyId: companyId,
    coverNumber: coverNumber,
    label: label,
    pax: pax,
  );

  static Future<void> deleteCover(String coverId) => _i.deleteCover(coverId);

  static Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) => _i.checkoutCover(
    coverId: coverId,
    sessionId: sessionId,
    paymentMode: paymentMode,
    discountPercent: discountPercent,
  );

  // ─── ORDERS (TABLE SESSIONS) ───────────────────────────
  static Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) => _i.createOrder(
    companyId: companyId,
    tableId: tableId,
    openedBy: openedBy,
    orderType: orderType,
  );

  // ─── BILLS ─────────────────────────────────────────────
  static Future<Map<String, dynamic>> createBill({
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
  }) => _i.createBill(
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
  );

  static Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) => _i.getBills(companyId, startDate: startDate, endDate: endDate);

  static Future<void> cancelBill({required String billId, String? reason}) =>
      _i.cancelBill(billId: billId, reason: reason);

  static Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) => _i.updateBill(
    billId: billId,
    items: items,
    removedItemIds: removedItemIds,
    discountAmount: discountAmount,
  );

  // ─── KOT / ORDER-TAKING ────────────────────────────────
  static Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) =>
      _i.getOrderSummaryForTable(tableId);

  static Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) => _i.checkoutTable(
    tableId: tableId,
    paymentMode: paymentMode,
    discountPercent: discountPercent,
  );

  static Future<({String sessionId, String coverId, String? kotNumber})> saveOrderWithKot({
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
  }) => _i.saveOrderWithKot(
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
  );

  static Future<List<Map<String, dynamic>>> getActiveKots(String companyId) =>
      _i.getActiveKots(companyId);

  static Future<void> updateKotStatus(String kotId, String status) =>
      _i.updateKotStatus(kotId, status);

  static Future<void> updateKotItemStatus(String kotItemId, String status) =>
      _i.updateKotItemStatus(kotItemId, status);

  static Future<void> markKotSeen(String kotId) => _i.markKotSeen(kotId);

  // ─── INVENTORY: RAW MATERIAL ───────────────────────────
  static Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) =>
      _i.getRawMaterials(companyId);

  static Future<void> upsertRawMaterial(Map<String, dynamic> data) =>
      _i.upsertRawMaterial(data);

  static Future<void> deleteRawMaterial(String id) => _i.deleteRawMaterial(id);

  // ─── INVENTORY: RECIPE ─────────────────────────────────
  static Future<List<Map<String, dynamic>>> getRecipeForVariant(String itemVariantId) =>
      _i.getRecipeForVariant(itemVariantId);

  static Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) => _i.getAllRecipesForCompany(companyId, variantIds: variantIds);

  static Future<void> upsertRecipeLine(Map<String, dynamic> data) =>
      _i.upsertRecipeLine(data);

  static Future<void> deleteRecipeLine(String id) => _i.deleteRecipeLine(id);

  static Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) =>
      _i.countRecipeLinesUsingMaterial(rawMaterialId);

  // ─── INVENTORY: STOCK ──────────────────────────────────
  static Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) =>
      _i.getCurrentStock(companyId);

  static Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) => _i.getStockLedger(
    companyId,
    from: from,
    to: to,
    rawMaterialId: rawMaterialId,
    limit: limit,
  );

  static Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) => _i.getStaffConsumption(companyId, from: from, to: to, staffId: staffId);

  static Future<void> submitStockAdjustment({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  }) => _i.submitStockAdjustment(
    companyId: companyId,
    rawMaterialId: rawMaterialId,
    qty: qty,
    movementType: movementType,
    unitCost: unitCost,
    note: note,
    shiftLabel: shiftLabel,
    staffId: staffId,
  );

  static Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) => _i.getDashboardSummary(companyId, since: since);
}
