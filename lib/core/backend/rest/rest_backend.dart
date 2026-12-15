import '../../../models/dashboard.dart';
import 'package:uuid/uuid.dart';
import '../../../models/company_settings.dart';
import '../../../models/counter_billing.dart';
import '../../../models/split_payment.dart';
import '../../utils/api_helper.dart';
import '../pos_backend.dart';
import 'api_client.dart';
import 'token_store.dart';

List<Map<String, dynamic>> _list(dynamic res) =>
    (res as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();

Map<String, dynamic>? _map(dynamic res) => res == null ? null : Map<String, dynamic>.from(res as Map);

/// The Node + MySQL backend (docs/backend-migration/PLAN.md Phase 6). Every
/// method mirrors the exact endpoint it was designed against in that plan and
/// verified against in `backend/scripts/smoke.mjs` (auth, tenant isolation,
/// the order/KOT transaction, idempotency replay, etc. — 85/85 there as of
/// writing). Returns the same JSON shapes PostgREST did, so the existing
/// `fromJson` model constructors are untouched.
class RestBackend implements PosBackend {
  final _api = ApiClient.instance;
  final _uuid = const Uuid();

  /// Registration id + token received from [verifyCompanyRegistrationOtp],
  /// keyed by company id — [upsertUserWithPermissions] needs both to create
  /// the first admin (that call happens before any login exists, and
  /// `RegisterAdminScreen` is only ever given a `companyId`, never the
  /// registration id — see register_admin_screen.dart's constructor). See
  /// docs/backend-migration/PLAN.md §4.2's endpoint map: "requires the
  /// single-use registration token ... RestBackend keeps it in memory."
  final Map<String, ({String registrationId, String token})> _registrations = {};

  // ─── AUTH ──────────────────────────────────────────────
  @override
  Future<void> init() async {
    // No network call here on purpose: ApiClient transparently refreshes on
    // the first 401 it hits, so a cold start with a stored refresh token
    // "just works" the moment the app makes its first authenticated request
    // (e.g. AuthNotifier's post-frame `validateSession()` call).
  }

  @override
  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) async {
    try {
      final res = await _api.post(
        '/auth/login',
        auth: false,
        body: {'input': input, 'password': password, 'forceLogin': forceLogin},
      );
      final body = Map<String, dynamic>.from(res as Map);
      TokenStore.instance.setAccessToken(body['access_token'] as String);
      // Absent on web — the backend hands it back as an httpOnly cookie
      // instead (see api_client.dart's X-Client-Platform header).
      final refreshToken = body['refresh_token'] as String?;
      if (refreshToken != null) await TokenStore.instance.saveRefreshToken(refreshToken);
      return Map<String, dynamic>.from(body['profile'] as Map);
    } on ApiException catch (e) {
      // Exact parity with SupabaseService.signInWithUserMaster: it `throw`s a
      // raw String, and AuthNotifier.signIn stores `e.toString()` as the
      // AsyncError — login_screen.dart's `err == 'ALREADY_LOGGED_IN'` equality
      // check only works if that raw string round-trips exactly like this.
      if (e.code == 'ALREADY_LOGGED_IN') throw 'ALREADY_LOGGED_IN';
      throw e.message;
    }
  }

  @override
  Future<void> setLoginStatus(String userId, bool isLogin) async {
    await _api.post('/auth/login-status', body: {'is_login': isLogin});
  }

  @override
  Future<Map<String, dynamic>?> getUserSessionStatus(String userId) async {
    return _map(await _api.get('/auth/session'));
  }

  @override
  Future<void> signOut() async {
    final refreshToken = await TokenStore.instance.readRefreshToken();
    try {
      // On web there's nothing stored (the cookie itself carries it); on
      // native, omit the key entirely when null rather than send it as JSON
      // `null`.
      await _api.post('/auth/logout', auth: false, body: {if (refreshToken != null) 'refresh_token': refreshToken});
    } catch (_) {
      // best-effort — the local sign-out below must always proceed
    }
    await TokenStore.instance.clear();
  }

  @override
  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final res = await _api.post('/auth/change-password', body: {
      'currentPassword': currentPassword,
      'newPassword': newPassword,
    });
    return (res as Map)['ok'] == true;
  }

  // ─── ROLES ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRoles(String companyId) async {
    return _list(await _api.get('/roles', query: {'company_id': companyId}));
  }

  @override
  Future<Map<String, dynamic>?> getRoleByName(
    String companyId,
    String roleName,
  ) async {
    return _map(await _api.get('/roles/by-name', query: {
      'company_id': companyId,
      'role_name': roleName,
    }));
  }

  @override
  Future<void> upsertRole(Map<String, dynamic> data) async {
    await _api.post('/roles', body: data);
  }

  @override
  Future<void> deleteRole(String roleId) async {
    await _api.delete('/roles/$roleId');
  }

  // ─── USERS ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getUsersForCompany(String companyId) async {
    return _list(await _api.get('/users', query: {'company_id': companyId}));
  }

  @override
  Future<Map<String, dynamic>?> getUserPermissions(String userId) async {
    return _map(await _api.get('/users/$userId/permissions'));
  }

  @override
  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) async {
    return _list(await _api.get('/access-roles'));
  }

  @override
  Future<void> saveAccessRole(Map<String, dynamic> role) async {
    await _api.put('/access-roles/${role['role_key']}', body: role);
  }

  @override
  Future<Map<String, dynamic>?> getUserAccess(String userId) async {
    return _map(await _api.get('/users/$userId/access'));
  }

  // The server has no list endpoint for this.
  @override
  Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) async {
    final rows = await Future.wait(userIds.map(getUserAccess));
    return [
      for (var i = 0; i < userIds.length; i++)
        if (rows[i] case final row?) {...row, 'user_id': userIds[i]},
    ];
  }

  @override
  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) async {
    await _api.put(
      '/users/$userId/access',
      body: {'role_key': roleKey, 'overrides': overrides},
    );
  }

  /// No server endpoint yet, so nobody can be approved this way.
  @override
  Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) async => null;

  @override
  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) async {
    final companyId = userData['company_id'] as String?;
    final pending = isNew && companyId != null ? _registrations[companyId] : null;

    if (pending != null) {
      // First admin of a just-verified registration — no session exists yet.
      await _api.post(
        '/public/registrations/${pending.registrationId}/admin',
        auth: false,
        body: {
          'registration_token': pending.token,
          'user': {
            'user_name': userData['user_name'],
            'employee_code': userData['employee_code'],
            'username': userData['username'],
            'password': userData['password'],
            'mob_number': userData['mob_number'],
            'user_email': userData['user_email'],
          },
        },
      );
      _registrations.remove(companyId);
      return;
    }

    final body = {'user': userData, 'permissions': permissionData};
    if (isNew) {
      await _api.post('/users', body: body);
    } else {
      await _api.put('/users/${userData['id']}', body: body);
    }
  }

  @override
  Future<String> uploadAvatar(String userId, List<int> bytes, String extension) async {
    final res = await _api.uploadFile('/uploads/avatar', bytes: bytes, filename: 'avatar.$extension');
    return (res as Map)['url'] as String;
  }

  @override
  Future<void> forceLogoutUser(String userId) async {
    await _api.post('/users/$userId/force-logout');
  }

  @override
  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) async {
    await _api.patch('/users/me', body: {
      'user_name': userName,
      'mob_number': phone,
      'user_email': email,
      'avatar_url': avatarUrl,
    });
  }

  // ─── COMPANY ───────────────────────────────────────────
  @override
  Future<Map<String, dynamic>?> getCompany(String companyId) async {
    return _map(await _api.get('/company'));
  }

  @override
  Future<void> updateCompany(String companyId, Map<String, dynamic> data) async {
    await _api.patch('/company', body: data);
  }

  @override
  Future<void> saveCompanyHsn(Map<String, dynamic> data) async {
    await _api.put('/company/hsn/${data['id']}', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getCompanyHsns(String companyId) async {
    return _list(await _api.get('/company/hsn'));
  }

  // ─── COMPANY SETTINGS & NUMBERING ──────────────────────
  @override
  Future<Map<String, dynamic>?> getCompanySettings(String companyId) async {
    return _map(await _api.get('/company/settings'));
  }

  @override
  Future<void> saveCompanySettings(Map<String, dynamic> data) async {
    await _api.put('/company/settings', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getNumberSeries(String companyId) async {
    return _list(await _api.get('/company/number-series'));
  }

  // ─── COMPANY SELF-REGISTRATION ─────────────────────────
  @override
  Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) async {
    final res = await _api.post('/public/registrations', auth: false, body: {'company': company, 'owner': owner});
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) async {
    final res = await _api.post('/public/registrations/$registrationId/verify', auth: false, body: {'code': code});
    final body = Map<String, dynamic>.from(res as Map);
    if (body['ok'] == true && body['registration_token'] != null && body['company_id'] != null) {
      _registrations[body['company_id'] as String] =
          (registrationId: registrationId, token: body['registration_token'] as String);
    }
    return body;
  }

  @override
  Future<void> registerSuperAdminDevice(String token, {String? label}) async {
    await _api.put('/owner/devices', body: {'token': token, 'label': label});
  }

  @override
  Future<List<Map<String, dynamic>>> listCompanyRegistrations({int limit = 50}) async {
    return _list(await _api.get('/owner/registrations', query: {'limit': '$limit'}));
  }

  @override
  Future<Map<String, dynamic>> approveCompanyRegistration(String registrationId) async {
    final res = await _api.post('/owner/registrations/$registrationId/approve');
    return Map<String, dynamic>.from(res as Map);
  }

  // ─── ITEMS ─────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getItemGroups(String companyId) async {
    return _list(await _api.get('/items', query: {'order': 'display'}));
  }

  @override
  Future<List<Map<String, dynamic>>> getAllItems(String companyId) async {
    return _list(await _api.get('/items', query: {'order': 'name'}));
  }

  @override
  Future<List<Map<String, dynamic>>> getVariantsByGroup(String itemId, {bool onlySellable = false}) async {
    return _list(await _api.get('/items/$itemId/variants', query: {'sellable': '$onlySellable'}));
  }

  @override
  Future<void> deleteItemMaster(String id) async {
    await _api.delete('/items/$id');
  }

  @override
  Future<void> upsertVariant(Map<String, dynamic> data) async {
    await _api.put('/variants/${data['id']}', body: data);
  }

  @override
  Future<void> deleteVariant(String variantId) async {
    await _api.delete('/variants/$variantId');
  }

  @override
  Future<void> setDefaultVariant({required String itemId, required String variantId}) async {
    await _api.post('/items/$itemId/default-variant', body: {'variant_id': variantId});
  }

  @override
  Future<String> uploadItemImage(String id, List<int> bytes, String extension) async {
    final res = await _api.uploadFile('/uploads/item-image', bytes: bytes, filename: 'item.$extension', query: {'id': id});
    return (res as Map)['url'] as String;
  }

  @override
  Future<void> saveItemGroup(Map<String, dynamic> itemData) async {
    await _api.put('/items/${itemData['id']}', body: {'data': itemData});
  }

  @override
  Future<void> setGroupDefaultVariantPointer({required String itemId, required String variantId}) async {
    await _api.post('/items/$itemId/default-variant-pointer', body: {'variant_id': variantId});
  }

  // ─── TABLES ────────────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getTables(String companyId) async {
    return _list(await _api.get('/tables'));
  }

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
  }) async {
    await _api.post('/tables', body: {
      'table_number': tableNumber,
      'section': section,
      'section_id': sectionId,
      if (allocatedWaiterId != null) 'allocated_waiter_id': allocatedWaiterId,
      'sort_order': sortOrder,
      'seating_capacity': seatingCapacity,
      'is_active': isActive,
    });
  }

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
  }) async {
    await _api.patch('/tables/$id', body: {
      'table_number': tableNumber,
      'section': section,
      'section_id': sectionId,
      if (setAllocatedWaiter) 'allocated_waiter_id': allocatedWaiterId,
      if (sortOrder != null) 'sort_order': sortOrder,
      'seating_capacity': seatingCapacity,
      'is_active': isActive,
    });
  }

  @override
  Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  }) async {
    await _api.patch('/tables/$tableId/waiter', body: {
      'waiter_id': waiterId,
      'waiter_name': waiterName,
      if (sessionId != null) 'session_id': sessionId,
    });
  }

  @override
  Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) async {
    final res = await _api.post('/tables/merge', body: {
      'company_id': companyId,
      'table_ids': tableIds,
      'opened_by': openedBy,
      if (waiterId != null) 'waiter_id': waiterId,
      if (waiterName != null) 'waiter_name': waiterName,
      'pax': pax,
    });
    return (res as Map<String, dynamic>)['session_id'] as String;
  }

  @override
  Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) async {
    await _api.post('/tables/unmerge', body: {
      'session_id': sessionId,
      if (removeTableId != null) 'remove_table_id': removeTableId,
    });
  }

  @override
  Future<List<Map<String, dynamic>>> getItemCategories(
    String companyId,
  ) async {
    return _list(await _api.get('/item-categories'));
  }

  @override
  Future<void> saveItemCategory(Map<String, dynamic> data) async {
    await _api.put('/item-categories/${data['id']}', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getTableSections(
    String companyId,
  ) async {
    return _list(await _api.get('/table-sections'));
  }

  @override
  Future<void> saveTableSection(Map<String, dynamic> data) async {
    await _api.put('/table-sections/${data['id']}', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getPrinters(String companyId) async {
    return _list(await _api.get('/printers'));
  }

  @override
  Future<void> savePrinter(Map<String, dynamic> data) async {
    await _api.put('/printers/${data['id']}', body: data);
  }

  @override
  Future<void> deletePrinter(String printerId) async {
    await _api.delete('/printers/$printerId');
  }

  @override
  Future<List<Map<String, dynamic>>> getPrinterRoutes(String companyId) async {
    return _list(await _api.get('/printer-routes'));
  }

  @override
  Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) async {
    await _api.put('/printer-routes', body: {'routes': routes});
  }

  @override
  Future<Map<String, dynamic>?> getPrintConfig(String companyId) async {
    final res = await _api.get('/print-config');
    return res is Map<String, dynamic> ? res : null;
  }

  @override
  Future<void> savePrintConfig(Map<String, dynamic> data) async {
    await _api.put('/print-config', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getMenuSessions(String companyId) async {
    return _list(await _api.get('/menu-sessions'));
  }

  @override
  Future<void> saveMenuSession(Map<String, dynamic> data) async {
    await _api.put('/menu-sessions/${data['id']}', body: data);
  }

  @override
  Future<List<Map<String, dynamic>>> getItemMenuSessions(
    String companyId,
  ) async {
    return _list(await _api.get('/item-menu-sessions'));
  }

  @override
  Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) async {
    await _api.put(
      '/item-menu-sessions/$itemId',
      body: {'session_ids': sessionIds},
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) async {
    final query = businessDate == null
        ? ''
        : '?business_date=${Uri.encodeQueryComponent(businessDate)}';
    return _list(await _api.get('/session-item-closures$query'));
  }

  @override
  Future<void> saveSessionItemClosure(Map<String, dynamic> data) async {
    await _api.put('/session-item-closures/${data['id']}', body: data);
  }

  @override
  Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) async {
    await _api.post(
      '/session-item-closures/reopen-all',
      body: {
        'menu_session_id': menuSessionId,
        'business_date': businessDate,
        'reopened_by_name': reopenedByName,
      },
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getBuffetSessions(String companyId) async {
    return _list(await _api.get('/buffet-sessions'));
  }

  @override
  Future<void> saveBuffetSession(Map<String, dynamic> data) async {
    await _api.put('/buffet-sessions/${data['id']}', body: data);
  }

  @override
  Future<void> deleteBuffetSession(String sessionId) async {
    await _api.delete('/buffet-sessions/$sessionId');
  }

  @override
  Future<bool> isTableOccupied(String tableId) async {
    final res = await _api.get('/tables/$tableId/occupied');
    return (res as Map)['occupied'] == true;
  }

  // ─── TABLE COVERS ──────────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getCoversForSession(String sessionId) async {
    return _list(await _api.get('/sessions/$sessionId/covers'));
  }

  @override
  Future<Map<String, double>> getCoverTotals(String sessionId) async {
    final res = Map<String, dynamic>.from(await _api.get('/sessions/$sessionId/cover-totals') as Map);
    return res.map((k, v) => MapEntry(k, (v as num).toDouble()));
  }

  @override
  Future<List<Map<String, dynamic>>> getDetailedItemsForSession(String sessionId) async {
    return _list(await _api.get('/sessions/$sessionId/items'));
  }

  @override
  Future<List<Map<String, dynamic>>> getSessionBills(String sessionId) async {
    return _list(await _api.get('/sessions/$sessionId/bills'));
  }

  @override
  Future<void> updateCoverPax(String coverId, int pax) async {
    await _api.patch('/covers/$coverId/pax', body: {'pax': pax});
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
    final res = await _api.post(
      '/covers/$coverId/sent-edits',
      idempotencyKey: _uuid.v4(),
      body: {
        'session_id': sessionId,
        'edited_by': editedBy,
        'target_qty_by_key': targetQtyByMergeKey,
        if (cancelReason != null) 'cancel_reason': cancelReason,
        if (waiterId != null) 'waiter_id': waiterId,
      },
    );
    final body = Map<String, dynamic>.from(res as Map);
    return (
      cancelKotNumber: body['cancelKotNumber'] as String?,
      addKotNumber: body['addKotNumber'] as String?,
    );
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
    final res = await _api.post(
      '/sessions/$sessionId/counter-bill',
      idempotencyKey: _uuid.v4(),
      body: {
        'table_id': tableId,
        'table_name': tableName,
        'billed_by': billedBy,
        'cover_ids': covers.map((c) => c.cover.id).toList(),
        'split_mode': splitMode.name,
        'discount_kind': discountKind.wire,
        'discount_value': discountValue,
        'gst_type': gstType.wire,
        'round_off': roundOffMode.wire,
        'payment_mode': paymentMode,
        if (split != null) 'payment_ref': split.toRef(),
        'print_only': printOnly,
        'service_charge_percent': serviceChargePercent,
        if (waiterId != null) 'waiter_id': waiterId,
        if (waiterName != null) 'waiter_name': waiterName,
      },
    );
    final body = Map<String, dynamic>.from(res as Map);
    return (
      billNumber: body['billNumber'] as String? ?? '',
      billIds: List<String>.from(body['billIds'] as List? ?? const []),
    );
  }

  @override
  Future<void> reprintBill(String billId) async {
    await _api.post('/bills/$billId/reprint', body: const {});
  }

  @override
  Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) async {
    final res = await _api.post('/sessions/$sessionId/covers', body: {
      'cover_number': coverNumber,
      'label': label,
      'pax': pax,
    });
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<void> deleteCover(String coverId) async {
    await _api.delete('/covers/$coverId');
  }

  @override
  Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) async {
    await _api.post('/covers/$coverId/checkout', body: {
      'session_id': sessionId,
      'payment_mode': paymentMode,
      'discount_percent': discountPercent,
    });
  }

  // ─── ORDERS (TABLE SESSIONS) ───────────────────────────
  @override
  Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) async {
    final res = await _api.post('/sessions', body: {'table_id': tableId, 'order_type': orderType});
    return Map<String, dynamic>.from(res as Map);
  }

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
  }) async {
    final res = await _api.post(
      '/bills',
      idempotencyKey: _uuid.v4(),
      body: {
        'table_session_id': tableSessionId,
        if (waiterId != null) 'waiter_id': waiterId,
        if (waiterName != null) 'waiter_name': waiterName,
        'subtotal': subtotal,
        'discount_amount': discountAmount,
        'discount_type': discountType,
        'total_amount': totalAmount,
        'payment_mode': paymentMode,
        'bill_type': billType,
        'bill_items': billItems,
      },
    );
    return Map<String, dynamic>.from(res as Map);
  }

  @override
  Future<List<Map<String, dynamic>>> getBills(String companyId, {DateTime? startDate, DateTime? endDate}) async {
    return _list(await _api.get('/bills', query: {
      if (startDate != null) 'from': startDate.toUtc().toIso8601String(),
      if (endDate != null) 'to': endDate.toUtc().toIso8601String(),
    }));
  }

  /// No dashboard endpoint on the server, so it is worked out from the bills of
  /// the last two business days.
  @override
  Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) async {
    const day = Duration(days: 1);
    final bills = await getBills(companyId, startDate: since.subtract(day));
    final cutoff = DateTime.now().subtract(day);
    DateTime at(Map<String, dynamic> b) =>
        DateTime.tryParse('${b['bill_date']}') ?? DateTime(0);
    return summaryFromBills(
      today: [for (final b in bills) if (!at(b).isBefore(since)) b],
      yesterdayTotal: bills
          .where((b) => b['status'] == 'paid' && at(b).isBefore(since) && at(b).isBefore(cutoff))
          .fold(0, (a, b) => a + ((b['total_amount'] as num?)?.toDouble() ?? 0)),
      recent: bills.take(10).toList(),
    );
  }

  @override
  Future<void> cancelBill({required String billId, String? reason}) async {
    await _api.post('/bills/$billId/cancel', body: {'reason': reason});
  }

  @override
  Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) async {
    await _api.patch('/bills/$billId', body: {
      'items': items,
      'removed_item_ids': removedItemIds,
      'discount_amount': discountAmount,
    });
  }

  // ─── KOT / ORDER-TAKING ────────────────────────────────
  @override
  Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) async {
    return _map(await _api.get('/tables/$tableId/order-summary'));
  }

  @override
  Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) async {
    await _api.post(
      '/tables/$tableId/checkout',
      idempotencyKey: _uuid.v4(),
      body: {'payment_mode': paymentMode, 'discount_percent': discountPercent},
    );
  }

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
  }) async {
    final cartJson = cart.map((ci) {
      final c = ci as dynamic;
      final qty = (c.qty as num).toDouble();
      final rate = c.rate as double;
      final gstRate = (c.variant?.gstRate ?? c.item.gstRate) as double;
      final isTaxable = c.item.isTaxable as bool;
      final hsnCode = (c.variant?.hsnCode ?? c.item.hsnCode) as String?;
      return {
        'item_id': c.item.id as String,
        'variant_id': c.variant?.id as String?,
        'item_name': c.itemName as String,
        'rate': rate,
        'qty': qty,
        'gst_rate': gstRate,
        'is_taxable': isTaxable,
        'hsn_code': hsnCode,
        'notes': c.notes as String?,
      };
    }).toList();

    final res = await _api.post(
      '/orders/kot',
      idempotencyKey: _uuid.v4(),
      body: {
        'table_id': tableId,
        'cover_id': coverId,
        if (waiterId != null) 'waiter_id': waiterId,
        if (waiterName != null) 'waiter_name': waiterName,
        if (enteredBy != null) 'entered_by': enteredBy,
        'pax': pax,
        if (tableName != null) 'table_name': tableName,
        'cart': cartJson,
      },
    );
    final body = Map<String, dynamic>.from(res as Map);
    return (
      sessionId: body['sessionId'] as String,
      coverId: body['coverId'] as String,
      kotNumber: body['kotNumber'] as String?,
    );
  }

  @override
  Future<List<Map<String, dynamic>>> getActiveKots(String companyId) async {
    return _list(await _api.get('/kots'));
  }

  @override
  Future<void> updateKotStatus(String kotId, String status) async {
    await _api.patch('/kots/$kotId', body: {'status': status});
  }

  @override
  Future<void> updateKotItemStatus(String kotItemId, String status) async {
    await _api.patch('/kot-items/$kotItemId', body: {'status': status});
  }

  @override
  Future<void> markKotSeen(String kotId) async {
    await _api.patch('/kots/$kotId/seen');
  }

  // ─── INVENTORY: RAW MATERIAL ───────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRawMaterials(String companyId) async {
    return _list(await _api.get('/inventory/materials'));
  }

  @override
  Future<void> upsertRawMaterial(Map<String, dynamic> data) async {
    final id = data['id'] ?? _uuid.v4();
    await _api.put('/inventory/materials/$id', body: data);
  }

  @override
  Future<void> deleteRawMaterial(String id) async {
    await _api.delete('/inventory/materials/$id');
  }

  // ─── INVENTORY: RECIPE ─────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getRecipeForVariant(String itemVariantId) async {
    return _list(await _api.get('/inventory/recipes', query: {'variant_id': itemVariantId}));
  }

  @override
  Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) async {
    if (variantIds.isEmpty) {
      try {
        return _list(await _api.get('/inventory/recipes'));
      } catch (_) {
        return [];
      }
    }
    try {
      return _list(await _api.get('/inventory/recipes'));
    } catch (_) {
      final out = <Map<String, dynamic>>[];
      for (final vid in variantIds) {
        try {
          out.addAll(await getRecipeForVariant(vid));
        } catch (_) {}
      }
      return out;
    }
  }

  @override
  Future<void> upsertRecipeLine(Map<String, dynamic> data) async {
    final id = data['id'] ?? _uuid.v4();
    await _api.put('/inventory/recipes/$id', body: data);
  }

  @override
  Future<void> deleteRecipeLine(String id) async {
    await _api.delete('/inventory/recipes/$id');
  }

  @override
  Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) async {
    final res = await _api.get('/inventory/materials/$rawMaterialId/recipe-usage');
    return ((res as Map)['count'] as num).toInt();
  }

  // ─── INVENTORY: STOCK ──────────────────────────────────
  @override
  Future<List<Map<String, dynamic>>> getCurrentStock(String companyId) async {
    return _list(await _api.get('/inventory/stock'));
  }

  @override
  Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) async {
    try {
      return _list(await _api.get('/inventory/ledger', query: {
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
        if (rawMaterialId != null) 'raw_material_id': rawMaterialId,
        'limit': '$limit',
      }));
    } catch (_) {
      return [];
    }
  }

  @override
  Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) async {
    return _list(await _api.get('/inventory/staff-consumption', query: {
      if (from != null) 'from': from.toUtc().toIso8601String(),
      if (to != null) 'to': to.toUtc().toIso8601String(),
      if (staffId != null) 'staff_id': staffId,
    }));
  }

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
    await _api.post('/inventory/adjustments', body: {
      'raw_material_id': rawMaterialId,
      'qty': qty,
      'movement_type': movementType,
      if (unitCost != null) 'unit_cost': unitCost,
      'note': note,
      'shift_label': shiftLabel,
      'staff_id': staffId,
    });
  }
}
