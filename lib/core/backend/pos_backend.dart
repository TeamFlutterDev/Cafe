import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/split_payment.dart';

/// The app's whole data-access surface, as an interface.
///
/// [SupabaseBackend] and [RestBackend] are the two implementations; [Backend]
/// (backend.dart) picks one at compile time via [AppConfig.useSupabase] and
/// exposes it as static methods, so call sites read exactly like the old
/// `SupabaseService.xxx(...)` calls did.
///
/// Signatures are a 1:1 copy of the methods `SupabaseService` already has
/// that the UI actually calls (see docs/backend-migration/PLAN.md §1.1 for the
/// dead ones this deliberately leaves out), plus 4 new methods
/// ([forceLogoutUser], [updateOwnProfile], [saveItemGroup],
/// [setGroupDefaultVariantPointer]) that replace the 3 screens that used to
/// reach past the service and call `SupabaseService.client` directly — those
/// can't survive a backend swap, since a REST API has no Postgrest client.
///
/// Every method keeps returning the same raw `Map<String, dynamic>` /
/// `List<Map<String, dynamic>>` shapes PostgREST returns today, so the
/// existing `fromJson` model constructors don't change either.
abstract interface class PosBackend {
  /// One-time setup; called once from `main()`.
  Future<void> init();

  // ─── AUTH ──────────────────────────────────────────────
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  });

  Future<void> setLoginStatus(String userId, bool isLogin);

  Future<Map<String, dynamic>?> getUserSessionStatus(String userId);

  Future<void> signOut();

  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  });

  // ─── ROLES ─────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> getRoles(String companyId);
  Future<Map<String, dynamic>?> getRoleByName(String companyId, String roleName);
  Future<void> upsertRole(Map<String, dynamic> data);
  Future<void> deleteRole(String roleId);

  // ─── USERS ─────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId);

  Future<Map<String, dynamic>?> getUserPermissions(String userId);

  // ─── ROLES & ACCESS ────────────────────────────────────
  /// Saved roles (`access_role` rows). Built-in roles that were never changed
  /// have no row.
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId);

  Future<void> saveAccessRole(Map<String, dynamic> role);

  /// The user's `user_access` row: custom role and own Allow/No settings.
  Future<Map<String, dynamic>?> getUserAccess(String userId);

  /// The `user_access` rows of several users at once.
  Future<List<Map<String, dynamic>>> getUserAccessRows(List<String> userIds);

  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  });

  /// The active user of this restaurant with this username and password, or
  /// null. Used for manager approval: it does NOT sign anyone in or out.
  Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  });

  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  });

  Future<String> uploadAvatar(String userId, List<int> bytes, String extension);

  /// Deactivates + force-logs-out a user. Lifted from the direct
  /// `SupabaseService.client` call in user_master_screen.dart.
  Future<void> forceLogoutUser(String userId);

  /// Updates the signed-in user's own name/phone/email/avatar. Lifted from
  /// the direct `SupabaseService.client` call in my_profile_screen.dart.
  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  });

  // ─── COMPANY ───────────────────────────────────────────
  Future<Map<String, dynamic>?> getCompany(String companyId);

  Future<void> updateCompany(String companyId, Map<String, dynamic> data);

  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId);

  /// Adds or updates one HSN / GST code (matched on `id`).
  Future<void> saveCompanyHsn(Map<String, dynamic> data);

  // ─── COMPANY SETTINGS & NUMBERING ──────────────────────
  /// Restaurant-wide settings (`company_settings`), or null if none saved yet.
  Future<Map<String, dynamic>?> getCompanySettings(String companyId);

  /// Upserts the restaurant's `company_settings` row.
  Future<void> saveCompanySettings(Map<String, dynamic> data);

  /// Current active bill/KOT counters (`number_series`) for this company.
  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId);

  // ─── COMPANY SELF-REGISTRATION ─────────────────────────
  Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  });

  Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  });

  Future<void> registerSuperAdminDevice(String token, {String? label});

  Future<List<Map<String, dynamic>>> listCompanyRegistrations({int limit = 50});

  Future<Map<String, dynamic>> approveCompanyRegistration(String registrationId);

  // ─── ITEMS ─────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> getItemGroups(String companyId);

  Future<List<Map<String, dynamic>>> getAllItems(String companyId);

  Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  });

  Future<void> deleteItemMaster(String id);

  Future<void> upsertVariant(Map<String, dynamic> data);

  Future<void> deleteVariant(String variantId);

  Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  });

  Future<String> uploadItemImage(String id, List<int> bytes, String extension);

  /// Upserts an item group row. Lifted from the direct `SupabaseService.client`
  /// call in item_master_screen.dart (its `_save`).
  Future<void> saveItemGroup(Map<String, dynamic> itemData);

  /// Points a group's `default_variant_id` at [variantId]. Only used right
  /// after creating a brand-new group's auto-generated "Default" variant —
  /// [setDefaultVariant] is the general-purpose version used everywhere else.
  Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  });

  // ─── TABLES ────────────────────────────────────────────
  Future<List<Map<String, dynamic>>> getTables(String companyId);

  Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  });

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
  });

  /// Permanently assigns (or clears when [waiterId] is null) a table's
  /// allocated waiter and moves any currently open session/KOTs/open bills
  /// on that table to the new waiter.
  Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  });

  /// Merges 2+ tables ([tableIds]) into one shared open [table_session].
  /// Works for free+free, occupied+free, and occupied+occupied tables.
  /// Returns the merged `sessionId`.
  Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  });

  /// Removes [removeTableId] from a merged [sessionId], or splits all
  /// secondary tables back to Available when [removeTableId] is null.
  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  });

  // ─── PRINTING (printers, KOT routing, layout flags) ────
  Future<List<Map<String, dynamic>>> getPrinters(String companyId);
  Future<void> savePrinter(Map<String, dynamic> data);
  Future<void> deletePrinter(String printerId);

  /// KOT routing rows: `category_key` → `printer_id`.
  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId);

  /// Makes [routes] (`category_key` → `printer_id`) the company's routing.
  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  });

  /// The company's layout switches and routing mode (null = never saved).
  Future<Map<String, dynamic>?> getPrintConfig(String companyId);
  Future<void> savePrintConfig(Map<String, dynamic> data);

  // ─── MENU TIMINGS (Morning / Afternoon / Night) ────────
  /// All timings of the company (active and hidden).
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId);

  /// Insert or update a timing.
  Future<void> saveMenuSession(Map<String, dynamic> data);

  /// Item group → timing links (`item_id`, `menu_session_id`) of the company.
  /// An item group with no links is sold all day.
  Future<List<Map<String, dynamic>>> getItemMenuSessions(String companyId);

  /// Replaces the timings an item group is limited to ([sessionIds] empty =
  /// all day).
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  });

  // ─── SESSION-WISE ITEM CLOSURES ────────────────────────
  /// Per-session item closures (Morning / Afternoon / Dinner) for [companyId].
  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  });

  /// Marks an item closed or reopened for a single session + business date.
  Future<void> saveSessionItemClosure(Map<String, dynamic> data);

  /// Reopens every closed item for [menuSessionId] on [businessDate].
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  });

  // ─── BUFFET MASTER (session-wise per-person rates) ─────
  /// All buffet sessions of the company (active and inactive).
  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId);

  /// Insert or update a buffet session.
  Future<void> saveBuffetSession(Map<String, dynamic> data);

  /// Delete a buffet session by ID.
  Future<void> deleteBuffetSession(String sessionId);

  Future<bool> isTableOccupied(String tableId);

  // ─── CATEGORIES & SECTIONS (master lists) ──────────────
  /// All item categories of the company (active and hidden).
  Future<List<Map<String, dynamic>>> getItemCategories(String companyId);

  /// Insert or update a category. Renaming also updates the old
  /// `item_master.section_label` text of items linked to it.
  Future<void> saveItemCategory(Map<String, dynamic> data);

  /// All table sections of the company (active and hidden).
  Future<List<Map<String, dynamic>>> getTableSections(String companyId);

  /// Insert or update a section. Renaming also updates the old
  /// `table_master.section` text of tables linked to it.
  Future<void> saveTableSection(Map<String, dynamic> data);

  // ─── TABLE COVERS ──────────────────────────────────────
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId);

  Future<Map<String, double>> getCoverTotals(String sessionId);

  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(String sessionId);

  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId);

  Future<void> updateCoverPax(String coverId, int pax);

  Future<({String? cancelKotNumber, String? addKotNumber})> saveSentItemEdits({
    required String companyId,
    required String sessionId,
    required String coverId,
    required String editedBy,
    required List<CoverLine> originalRawLines,
    required Map<String, int> targetQtyByMergeKey,
    String? cancelReason,
    String? waiterId,
  });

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
  });

  Future<void> reprintBill(String billId);

  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  });

  Future<void> deleteCover(String coverId);

  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  });

  // ─── ORDERS (TABLE SESSIONS) ───────────────────────────
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  });

  // ─── BILLS ─────────────────────────────────────────────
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
  });

  Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  });

  Future<void> cancelBill({required String billId, String? reason});

  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  });

  // ─── KOT / ORDER-TAKING ────────────────────────────────
  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId);

  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  });

  /// [cart] is `List<CartItem>` in practice; kept as `dynamic` here — same as
  /// `SupabaseService` — so this file doesn't depend on `models.dart`.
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
  });

  Future<List<Map<String, dynamic>>> getActiveKots(String companyId);

  /// Money figures for the Dashboard; [since] is the start of the business day.
  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  });

  Future<void> updateKotStatus(String kotId, String status);

  Future<void> updateKotItemStatus(String kotItemId, String status);

  /// Records that the kitchen acknowledged a ticket (first time only), so a
  /// repeating chime can stop on every kitchen screen. Best effort.
  Future<void> markKotSeen(String kotId);

  // ─── INVENTORY: RAW MATERIAL ───────────────────────────
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId);

  Future<void> upsertRawMaterial(Map<String, dynamic> data);

  Future<void> deleteRawMaterial(String id);

  // ─── INVENTORY: RECIPE ─────────────────────────────────
  Future<List<Map<String, dynamic>>> getRecipeForVariant(String itemVariantId);

  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  });

  Future<void> upsertRecipeLine(Map<String, dynamic> data);

  Future<void> deleteRecipeLine(String id);

  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId);

  // ─── INVENTORY: STOCK ──────────────────────────────────
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId);

  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  });

  Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  });

  Future<void> submitStockAdjustment({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  });
}
