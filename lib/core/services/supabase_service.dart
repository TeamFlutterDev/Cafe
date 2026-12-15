import '../../models/dashboard.dart';
import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';
import '../../models/company_settings.dart';
import '../../models/counter_billing.dart';
import '../../models/gst_rule.dart';
import '../../models/master_lists.dart';
import '../../models/menu_timing.dart';
import '../../models/models.dart';
import '../../models/split_payment.dart';
import '../constants/app_constants.dart';
import 'device_settings_service.dart';

/// Central service to interact with Supabase
class SupabaseService {
  static SupabaseClient get client => Supabase.instance.client;

  /// Initialize Supabase (call in main)
  static Future<void> init() async {
    await Supabase.initialize(
      url: AppConstants.supabaseUrl,
      anonKey: AppConstants.supabaseAnonKey,
    );
  }

  // ─── AUTH ──────────────────────────────────────────────
  static Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) async {
    final trimmed = input.trim();

    // Step 1 — find user by username OR email (no password in query to get
    // a precise error message when only the password is wrong)
    final List<dynamic> rows = await client
        .from('user_profiles')
        .select()
        .or('username.ilike.$trimmed,user_email.ilike.$trimmed')
        .limit(1);

    if (rows.isEmpty) {
      throw 'No account found for "$trimmed". Check your username or email.';
    }

    final userRow = Map<String, dynamic>.from(rows.first as Map);

    // Step 2 — active check
    if (!(userRow['user_active'] as bool? ?? true)) {
      throw 'This account is deactivated. Contact your administrator.';
    }

    // Step 3 — password check (plain-text comparison, same as before)
    final stored = userRow['password'] as String? ?? '';
    if (stored != password) {
      throw 'Incorrect password. Please try again.';
    }

    // Step 4 — concurrent session check
    if ((userRow['is_login'] as bool? ?? false) && !forceLogin) {
      throw 'ALREADY_LOGGED_IN';
    }

    // Step 5 — stamp is_login + last_login (best-effort; never blocks login)
    try {
      final now = DateTime.now().toUtc().toIso8601String();
      await client
          .from('user_profiles')
          .update({'is_login': true, 'last_login': now})
          .eq('id', userRow['id'] as String);
      return {...userRow, 'is_login': true, 'last_login': now};
    } catch (_) {
      // Update failed (RLS / trigger issue) — login still succeeds
      return userRow;
    }
  }

  static Future<void> setLoginStatus(String userId, bool isLogin) async {
    await client
        .from('user_profiles')
        .update({'is_login': isLogin})
        .eq('id', userId);
  }

  /// Live session status for the signed-in user — used by the app's session
  /// guard to detect deactivation, admin force-logout, or a login from another
  /// device (a newer last_login than the one this device recorded).
  static Future<Map<String, dynamic>?> getUserSessionStatus(
    String userId,
  ) async {
    return await client
        .from('user_profiles')
        .select('user_active, is_login, last_login')
        .eq('id', userId)
        .maybeSingle();
  }

  static Future<void> signOut() async {
    await client.auth.signOut();
  }

  static User? get currentUser => client.auth.currentUser;
  static String? get currentUserId => currentUser?.id;

  // ─── PROFILE ───────────────────────────────────────────
  static Future<Map<String, dynamic>?> getProfile(String userId) async {
    final res = await client
        .from('user_profiles')
        .select()
        .eq('id', userId)
        .maybeSingle();
    return res;
  }

  static Future<List<Map<String, dynamic>>> getUsersForCompany(
    String companyId,
  ) async {
    final res = await client
        .from('user_profiles')
        .select()
        .eq('company_id', companyId)
        .order('user_name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<Map<String, dynamic>?> getUserPermissions(String userId) async {
    final res = await client
        .from('user_permission')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
    return res;
  }

  static Future<List<Map<String, dynamic>>> getAccessRoles(
    String companyId,
  ) async {
    final res = await client
        .from('access_role')
        .select()
        .eq('company_id', companyId)
        .order('role_name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> saveAccessRole(Map<String, dynamic> role) async {
    await client.from('access_role').upsert({
      ...role,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'company_id,role_key');
  }

  static Future<Map<String, dynamic>?> getUserAccess(String userId) =>
      client.from('user_access').select().eq('user_id', userId).maybeSingle();

  static Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) async {
    if (userIds.isEmpty) return const [];
    final res = await client
        .from('user_access')
        .select()
        .inFilter('user_id', userIds);
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) async {
    await client.from('user_access').upsert({
      'user_id': userId,
      'role_key': roleKey,
      'overrides': overrides,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'user_id');
  }

  static Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) async {
    final rows = await client
        .from('user_profiles')
        .select()
        .eq('company_id', companyId);
    // Matched here, ignoring case like sign-in, so typed text never becomes
    // part of a database filter.
    final wanted = username.trim().toLowerCase();
    for (final row in rows) {
      if ((row['username'] as String?)?.toLowerCase() == wanted &&
          (row['user_active'] as bool? ?? true) &&
          row['password'] == password) {
        return Map<String, dynamic>.from(row)..remove('password');
      }
    }
    return null;
  }

  /// Columns the app had to leave out because the database doesn't have them
  /// yet (the latest SQL hasn't been run). The shell shows a warning banner
  /// while this is not empty, so nothing is lost silently.
  static final ValueNotifier<Set<String>> schemaWarnings =
      ValueNotifier<Set<String>>(const {});

  static void _noteMissing(Iterable<String> columns) {
    final merged = {...schemaWarnings.value, ...columns};
    if (merged.length != schemaWarnings.value.length) {
      schemaWarnings.value = Set.unmodifiable(merged);
    }
  }

  /// True when a database function (RPC) has not been created yet.
  static bool _isMissingFunctionError(Object error) {
    if (error is PostgrestException) {
      return error.code == 'PGRST202' || error.code == '42883';
    }
    final text = error.toString();
    return text.contains('PGRST202') || text.contains('42883');
  }

  /// True when the latest SQL has not been run (table, column or function).
  static bool _isMissingSchemaError(Object error) =>
      _isMissingColumnError(error) ||
      _isMissingFunctionError(error) ||
      isMissingTableError(error);

  static Exception _needsSql(String what) => Exception(
    'Database update needed: run the latest SQL in Supabase '
    '($what) — see docs/superpowers/specs/2026-12-05-supabase-additive-changes.md §11.',
  );

  static bool _isUniqueViolationError(Object error) {
    if (error is PostgrestException) return error.code == '23505';
    return error.toString().contains('23505');
  }

  static bool _isMissingColumnError(Object error) {
    if (error is PostgrestException) {
      return error.code == 'PGRST204' || error.code == '42703';
    }
    final text = error.toString();
    return text.contains('PGRST204') || text.contains('42703');
  }

  static Future<T> _retryWithoutColumns<T>(
    Map<String, dynamic> payload,
    List<String> optionalKeys,
    Future<T> Function(Map<String, dynamic> data) run,
  ) async {
    try {
      return await run(payload);
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e) ||
          !optionalKeys.any(payload.containsKey)) {
        rethrow;
      }
      final clean = Map<String, dynamic>.from(payload);
      final dropped = optionalKeys.where(payload.containsKey).toList();
      for (final k in optionalKeys) {
        clean.remove(k);
      }
      _noteMissing(dropped);
      return await run(clean);
    }
  }

  static Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) async {
    const optionalUserCols = ['is_waiter', 'color_slot', 'sort_order'];
    const optionalPermCols = [
      'can_change_waiter',
      'can_give_discount',
      'can_cancel_items',
      'can_reprint',
    ];

    permissionData['user_id'] = userData['id'];
    if (isNew) {
      // 1. Insert User
      await _retryWithoutColumns(
        userData,
        optionalUserCols,
        (d) => client.from('user_profiles').insert(d),
      );
    } else {
      // 1. Update User
      await _retryWithoutColumns(
        userData,
        optionalUserCols,
        (d) => client.from('user_profiles').update(d).eq('id', d['id']),
      );
    }

    // 2. Upsert Permissions — idempotent on user_id so it works whether the
    // row was just created, already seeded by a DB trigger, or left over from a
    // previous partial save. A plain insert here throws a duplicate-key error
    // when a permission row for this user already exists.
    await _retryWithoutColumns(
      permissionData,
      optionalPermCols,
      (d) => client.from('user_permission').upsert(d, onConflict: 'user_id'),
    );
  }

  static Future<String> uploadAvatar(
    String userId,
    List<int> bytes,
    String extension,
  ) async {
    final path = 'avatars/$userId.$extension';
    final contentType = 'image/$extension' == 'image/jpg'
        ? 'image/jpeg'
        : 'image/$extension';

    await client.storage
        .from('profiles')
        .uploadBinary(
          path,
          bytes as Uint8List,
          fileOptions: FileOptions(upsert: true, contentType: contentType),
        );

    return client.storage.from('profiles').getPublicUrl(path);
  }

  /// Deactivates and force-logs-out a user (admin action from User Master).
  /// Added for the [Backend] facade — was previously a direct
  /// `SupabaseService.client` call inline in user_master_screen.dart.
  static Future<void> forceLogoutUser(String userId) async {
    await client
        .from('user_profiles')
        .update({'user_active': false, 'is_login': false})
        .eq('id', userId);
  }

  /// Updates the signed-in user's own editable profile fields.
  /// Added for the [Backend] facade — was previously a direct
  /// `SupabaseService.client` call inline in my_profile_screen.dart.
  static Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) async {
    await client
        .from('user_profiles')
        .update({
          'user_name': userName,
          'mob_number': phone,
          'user_email': email,
          'avatar_url': avatarUrl,
        })
        .eq('id', userId);
  }

  // ─── ROLES ─────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getRoles(String companyId) async {
    final res = await client
        .from('role_master')
        .select()
        .eq('company_id', companyId)
        .order('created_at');
    return List<Map<String, dynamic>>.from(res as List);
  }

  static Future<Map<String, dynamic>?> getRoleByName(
    String companyId,
    String roleName,
  ) async {
    return await client
        .from('role_master')
        .select()
        .eq('company_id', companyId)
        .eq('role_name', roleName)
        .maybeSingle();
  }

  static Future<void> upsertRole(Map<String, dynamic> data) async {
    await client
        .from('role_master')
        .upsert(data, onConflict: 'id');
  }

  static Future<void> deleteRole(String roleId) async {
    await client.from('role_master').delete().eq('id', roleId);
  }

  // ─── COMPANY ───────────────────────────────────────────
  static Future<Map<String, dynamic>?> getCompany(String companyId) async {
    final res = await client
        .from('company_master')
        .select()
        .eq('id', companyId)
        .maybeSingle();
    return res;
  }

  static Future<void> updateCompany(
    String companyId,
    Map<String, dynamic> data,
  ) async {
    await _retryWithoutColumns(
      data,
      const ['has_buffet_master'],
      (clean) => client.from('company_master').update(clean).eq('id', companyId),
    );
  }

  // ─── COMPANY SETTINGS & NUMBERING ──────────────────────
  static Future<Map<String, dynamic>?> getCompanySettings(
    String companyId,
  ) async {
    return await client
        .from('company_settings')
        .select()
        .eq('company_id', companyId)
        .maybeSingle();
  }

  static Future<void> saveCompanySettings(Map<String, dynamic> data) async {
    await client.from('company_settings').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'company_id');
  }

  static Future<List<Map<String, dynamic>>> getNumberSeries(
    String companyId,
  ) async {
    final res = await client
        .from('number_series')
        .select()
        .eq('company_id', companyId)
        .order('series_key')
        .order('device_code');
    return List<Map<String, dynamic>>.from(res);
  }

  // ─── COMPANY SELF-REGISTRATION ─────────────────────────
  /// Creates an unverified/inactive company + a registration request carrying a
  /// fresh OTP. A DB webhook pushes that OTP to super-admin devices via FCM.
  /// Returns { registration_id, company_id }.
  static Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) async {
    final res = await client.rpc(
      'request_company_registration',
      params: {'p_company': company, 'p_owner': owner},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  /// Verifies the OTP for a registration. On success the company is flipped to
  /// verified + active. Returns { ok, company_id?, reason? }.
  static Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) async {
    final res = await client.rpc(
      'verify_company_registration_otp',
      params: {'p_registration_id': registrationId, 'p_code': code},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  /// Registers this device's FCM token as an owner/super-admin recipient for
  /// new-company registration OTPs.
  static Future<void> registerSuperAdminDevice(String token, {String? label}) async {
    await client.rpc(
      'register_super_admin_device',
      params: {'p_token': token, 'p_label': label},
    );
  }

  /// App-owner dashboard: recent company-registration requests.
  static Future<List<Map<String, dynamic>>> listCompanyRegistrations({
    int limit = 50,
  }) async {
    final res = await client.rpc(
      'list_company_registrations',
      params: {'p_limit': limit},
    );
    return List<Map<String, dynamic>>.from(res as List);
  }

  /// App-owner override: approve a registration without the OTP step (activates
  /// the company directly). Returns { ok, company_id? }.
  static Future<Map<String, dynamic>> approveCompanyRegistration(
    String registrationId,
  ) async {
    final res = await client.rpc(
      'approve_company_registration',
      params: {'p_registration_id': registrationId},
    );
    return Map<String, dynamic>.from(res as Map);
  }

  /// Changes a user's password, but only if [currentPassword] matches the stored
  /// one (enforced in the WHERE clause). Returns true on success, false when the
  /// current password is wrong.
  static Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final rows = await client
        .from('user_profiles')
        .update({'password': newPassword})
        .eq('id', userId)
        .eq('password', currentPassword)
        .select('id');
    return (rows as List).isNotEmpty;
  }

  // ─── ITEMS ─────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getItemGroups(
    String companyId,
  ) async {
    final res = await client
        .from('item_master')
        .select(
          '*, company_hsn(*), item_variant!item_variant_item_id_fkey(*, company_hsn(*))',
        )
        .eq('company_id', companyId)
        .order('display_order');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<List<Map<String, dynamic>>> getMasterItemsForVariants(
    String companyId,
  ) async {
    final res = await client
        .from('item_master')
        .select()
        .eq('company_id', companyId)
        .eq('has_variants', true)
        .order('item_name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> saveCompanyHsn(Map<String, dynamic> data) async {
    await client.from('company_hsn').upsert(data);
  }

  static Future<List<Map<String, dynamic>>> getCompanyHsns(
    String companyId,
  ) async {
    final res = await client
        .from('company_hsn')
        .select()
        .eq('company_id', companyId)
        .order('hsn_code');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> deleteItemMaster(String id) async {
    await client.from('item_master').delete().eq('id', id);
  }

  /// Upserts an item group row. Added for the [Backend] facade — was
  /// previously a direct `SupabaseService.client` call inline in
  /// item_master_screen.dart.
  static Future<void> saveItemGroup(Map<String, dynamic> itemData) async {
    await client.from('item_master').upsert(itemData);
  }

  /// Points a group's `default_variant_id` at [variantId]. Only used right
  /// after creating a brand-new group's auto-generated "Default" variant —
  /// [setDefaultVariant] is the general-purpose version used everywhere else.
  /// Added for the [Backend] facade — was previously a direct
  /// `SupabaseService.client` call inline in item_master_screen.dart.
  static Future<void> setGroupDefaultVariantPointer({
    required String itemId,
    required String variantId,
  }) async {
    await client
        .from('item_master')
        .update({'default_variant_id': variantId})
        .eq('id', itemId);
  }

  /// Returns the selling items (variants) for a single group, sorted by
  /// display_order then name. Pass [onlySellable] for the POS (active +
  /// available only). Lazy-load entry point — used when variants are not
  /// already embedded in the group payload.
  static Future<List<Map<String, dynamic>>> getVariantsByGroup(
    String itemId, {
    bool onlySellable = false,
  }) async {
    var query = client
        .from('item_variant')
        .select('*, company_hsn(*)')
        .eq('item_id', itemId);
    if (onlySellable) {
      query = query.eq('is_active', true).eq('is_available', true);
    }
    final res = await query
        .order('display_order', ascending: true)
        .order('variant_name', ascending: true);
    return List<Map<String, dynamic>>.from(res);
  }

  /// Returns the default selling item for a group, or null if none.
  static Future<Map<String, dynamic>?> getDefaultVariant(String itemId) async {
    final flagged = await client
        .from('item_variant')
        .select('*, company_hsn(*)')
        .eq('item_id', itemId)
        .eq('is_default', true)
        .limit(1);
    if ((flagged as List).isNotEmpty) {
      return Map<String, dynamic>.from(flagged.first as Map);
    }
    final first = await client
        .from('item_variant')
        .select('*, company_hsn(*)')
        .eq('item_id', itemId)
        .order('display_order', ascending: true)
        .order('variant_name', ascending: true)
        .limit(1);
    return (first as List).isNotEmpty
        ? Map<String, dynamic>.from(first.first as Map)
        : null;
  }

  /// Pricing rule, server-friendly form: a variant's override rate
  /// (null/0) inherits the group base rate; otherwise it overrides.
  /// UI must call this (or [Item.effectiveRateFor]) — never recompute.
  static double getEffectiveRate({
    required double groupBaseRate,
    double? variantOverrideRate,
  }) {
    final override = variantOverrideRate ?? 0;
    return override > 0 ? override : groupBaseRate;
  }

  /// Marks [variantId] as the single default selling item for its group and
  /// syncs the group's default_variant_id pointer. Atomic-ish: clears the
  /// flag on siblings first.
  static Future<void> setDefaultVariant({
    required String itemId,
    required String variantId,
  }) async {
    await client
        .from('item_variant')
        .update({'is_default': false})
        .eq('item_id', itemId);
    await client
        .from('item_variant')
        .update({'is_default': true})
        .eq('id', variantId);
    await client
        .from('item_master')
        .update({'default_variant_id': variantId})
        .eq('id', itemId);
  }

  static Future<List<Map<String, dynamic>>> getAllItems(
    String companyId,
  ) async {
    final res = await client
        .from('item_master')
        .select(
          '*, company_hsn(*), item_variant!item_variant_item_id_fkey(*, company_hsn(*))',
        )
        .eq('company_id', companyId)
        .order('item_name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> saveItemWithVariants({
    required Map<String, dynamic> itemData,
    required List<Map<String, dynamic>> variants,
  }) async {
    // 1. Save Item Master
    await client.from('item_master').upsert(itemData);

    // 2. Clear old variants and save new ones
    await client.from('item_variant').delete().eq('item_id', itemData['id']);

    if (variants.isNotEmpty) {
      final variantsToSave = variants
          .map((v) => {...v, 'item_id': itemData['id']})
          .toList();
      await client.from('item_variant').insert(variantsToSave);
    }
  }

  static Future<void> upsertVariant(Map<String, dynamic> data) async {
    await client.from('item_variant').upsert(data);
  }

  static Future<void> deleteVariant(String variantId) async {
    await client.from('item_variant').delete().eq('id', variantId);
  }

  static Future<void> deleteItem(String itemId) async {
    await client.from('item_master').delete().eq('id', itemId);
  }

  static Future<String> uploadItemImage(
    String id,
    List<int> bytes,
    String extension,
  ) async {
    final path = 'items/$id.$extension';
    final contentType = 'image/$extension' == 'image/jpg'
        ? 'image/jpeg'
        : 'image/$extension';

    await client.storage
        .from('items')
        .uploadBinary(
          path,
          bytes as Uint8List,
          fileOptions: FileOptions(upsert: true, contentType: contentType),
        );
    return client.storage.from('items').getPublicUrl(path);
  }

  /// Current time from the database (UTC). Used to anchor elapsed-time displays
  /// to the server clock so a wrong device/emulator clock can't skew them.
  static Future<DateTime?> getServerNow() async {
    try {
      final res = await client.rpc('server_now');
      if (res == null) return null;
      return DateTime.parse(res as String).toUtc();
    } catch (_) {
      return null;
    }
  }

  // ─── TABLES ────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getTables(String companyId) async {
    final tables = await client
        .from('table_master')
        .select()
        .eq('company_id', companyId)
        .order('table_number');

    // Fetch open sessions to determine occupancy and map tableId -> sessionId
    List<dynamic> openSessions;
    try {
      openSessions = await client
          .from('table_session')
          .select('table_id, id, opened_at, waiter_id, waiter_name, merged_table_ids')
          .eq('company_id', companyId)
          .eq('status', 'open');
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      try {
        openSessions = await client
            .from('table_session')
            .select('table_id, id, opened_at, waiter_id, waiter_name')
            .eq('company_id', companyId)
            .eq('status', 'open');
      } on PostgrestException catch (e2) {
        if (!_isMissingColumnError(e2)) rethrow;
        openSessions = await client
            .from('table_session')
            .select('table_id, id, opened_at')
            .eq('company_id', companyId)
            .eq('status', 'open');
      }
    }

    final sessionIds = <String>[
      for (final s in openSessions) s['id'] as String,
    ];

    // Server clock, fetched once, so occupancy elapsed-time is anchored to the
    // database — not the (possibly wrong) device/emulator clock.
    final serverNow = sessionIds.isNotEmpty ? await getServerNow() : null;

    // Fetch open bill totals + pre-bill state + cover counts for all occupied sessions
    final Map<String, double> sessionTotals = {};
    final Map<String, int> coverCounts = {};
    final Map<String, int> paxCounts = {};
    final Map<String, int> openBillCounts = {};
    final Map<String, int> printedBillCounts = {};
    if (sessionIds.isNotEmpty) {
      Future<List<dynamic>> loadOpenBills() async {
        try {
          return await client
              .from('bill_master')
              .select(
                'table_session_id, total_amount, subtotal, cgst_amount, sgst_amount, is_printed',
              )
              .inFilter('table_session_id', sessionIds)
              .eq('status', 'open');
        } on PostgrestException catch (e) {
          if (!_isMissingColumnError(e)) rethrow;
          return await client
              .from('bill_master')
              .select(
                'table_session_id, total_amount, subtotal, cgst_amount, sgst_amount',
              )
              .inFilter('table_session_id', sessionIds)
              .eq('status', 'open');
        }
      }

      final results = await Future.wait([
        loadOpenBills(),
        client
            .from('table_cover')
            .select('table_session_id, pax')
            .inFilter('table_session_id', sessionIds)
            .eq('status', 'active'),
      ]);
      for (final bill in results[0]) {
        final sid = bill['table_session_id'] as String;
        final total = (bill['total_amount'] as num?)?.toDouble() ??
            ((bill['subtotal'] as num?)?.toDouble() ?? 0.0) +
                ((bill['cgst_amount'] as num?)?.toDouble() ?? 0.0) +
                ((bill['sgst_amount'] as num?)?.toDouble() ?? 0.0);
        sessionTotals[sid] = (sessionTotals[sid] ?? 0.0) + total;
        openBillCounts[sid] = (openBillCounts[sid] ?? 0) + 1;
        if (bill['is_printed'] as bool? ?? false) {
          printedBillCounts[sid] = (printedBillCounts[sid] ?? 0) + 1;
        }
      }
      for (final cover in results[1]) {
        final sid = cover['table_session_id'] as String;
        coverCounts[sid] = (coverCounts[sid] ?? 0) + 1;
        final p = (cover['pax'] as num?)?.toInt() ?? 1;
        paxCounts[sid] = (paxCounts[sid] ?? 0) + (p < 1 ? 1 : p);
      }
    }

    return buildEnrichedTableRows(
      tables: [
        for (final t in tables as List) Map<String, dynamic>.from(t as Map),
      ],
      openSessions: [
        for (final s in openSessions) Map<String, dynamic>.from(s as Map),
      ],
      totals: sessionTotals,
      openBills: openBillCounts,
      printed: printedBillCounts,
      covers: coverCounts,
      paxTotals: paxCounts,
      resolveOpenedSince: (s) {
        final openedStr = s['opened_at'] as String?;
        if (openedStr != null && serverNow != null) {
          final opened = DateTime.tryParse(openedStr)?.toUtc();
          if (opened != null) {
            final elapsed = serverNow.difference(opened);
            return DateTime.now()
                .toUtc()
                .subtract(elapsed.isNegative ? Duration.zero : elapsed)
                .toIso8601String();
          }
        }
        return openedStr;
      },
    );
  }

  static Future<String> mergeTables({
    required String companyId,
    required List<String> tableIds,
    required String openedBy,
    String? waiterId,
    String? waiterName,
    int pax = 1,
  }) async {
    final orderedIds = <String>[];
    for (final id in tableIds) {
      final t = id.trim();
      if (t.isNotEmpty && !orderedIds.contains(t)) orderedIds.add(t);
    }
    if (orderedIds.length < 2) {
      throw Exception('Select at least 2 tables to merge.');
    }

    final openSessions = List<Map<String, dynamic>>.from(
      await client
          .from('table_session')
          .select()
          .eq('company_id', companyId)
          .eq('status', 'open'),
    );
    final involved = <Map<String, dynamic>>[];
    final seen = <String>{};
    for (final tid in orderedIds) {
      for (final s in openSessions) {
        final sid = s['id'] as String;
        if (seen.contains(sid)) continue;
        if (s['table_id'] == tid ||
            parseMergedTableIds(s['merged_table_ids']).contains(tid)) {
          seen.add(sid);
          involved.add(s);
        }
      }
    }

    final combinedIds = <String>[];
    void addIds(Iterable<String> src) {
      for (final id in src) {
        if (!combinedIds.contains(id)) combinedIds.add(id);
      }
    }

    if (involved.isEmpty) {
      addIds(orderedIds);
      final effectivePax = pax < 1 ? 1 : pax;
      final session = await _retryWithoutColumns(
        {
          'company_id': companyId,
          'table_id': combinedIds.first,
          'opened_by': openedBy,
          'status': 'open',
          'total_pax': effectivePax,
          if (waiterId != null) 'waiter_id': waiterId,
          if (waiterName != null) 'waiter_name': waiterName,
          'merged_table_ids': encodeMergedTableIds(combinedIds),
        },
        const ['waiter_id', 'waiter_name', 'merged_table_ids'],
        (d) => client.from('table_session').insert(d).select().single(),
      );
      final sid = session['id'] as String;
      await client.from('table_cover').insert({
        'table_session_id': sid,
        'company_id': companyId,
        'cover_number': 1,
        'pax': effectivePax,
        'status': 'active',
      });
      return sid;
    }

    final host = involved.first;
    final hostSid = host['id'] as String;
    addIds([
      host['table_id'] as String,
      ...parseMergedTableIds(host['merged_table_ids']),
    ]);
    for (final s in involved.skip(1)) {
      addIds([
        s['table_id'] as String,
        ...parseMergedTableIds(s['merged_table_ids']),
      ]);
    }
    addIds(orderedIds);

    final hostCovers = List<Map<String, dynamic>>.from(
      await client
          .from('table_cover')
          .select('cover_number')
          .eq('table_session_id', hostSid),
    );
    var maxNum = hostCovers.fold<int>(
      0,
      (m, r) =>
          ((r['cover_number'] as num?)?.toInt() ?? 0) > m
              ? (r['cover_number'] as num).toInt()
              : m,
    );

    final now = DateTime.now().toUtc().toIso8601String();
    for (final sec in involved.skip(1)) {
      final secId = sec['id'] as String;
      await client
          .from('table_session')
          .update({
            'status': 'closed',
            'closed_at': now,
            'merged_table_ids': null,
          })
          .eq('id', secId);
      final secCovers = List<Map<String, dynamic>>.from(
        await client
            .from('table_cover')
            .select('id')
            .eq('table_session_id', secId)
            .order('cover_number'),
      );
      for (final c in secCovers) {
        maxNum++;
        await client
            .from('table_cover')
            .update({'table_session_id': hostSid, 'cover_number': maxNum})
            .eq('id', c['id']);
      }
      await client
          .from('bill_master')
          .update({'table_session_id': hostSid})
          .eq('table_session_id', secId);
      await client
          .from('kot_master')
          .update({'table_session_id': hostSid})
          .eq('table_session_id', secId);
    }

    await client
        .from('table_session')
        .update({'merged_table_ids': encodeMergedTableIds(combinedIds)})
        .eq('id', hostSid);
    return hostSid;
  }

  static Future<void> unmergeTables({
    required String sessionId,
    String? removeTableId,
  }) async {
    final session = await client
        .from('table_session')
        .select()
        .eq('id', sessionId)
        .eq('status', 'open')
        .maybeSingle();
    if (session == null) return;
    final hostId = session['table_id'] as String;
    final current = parseMergedTableIds(session['merged_table_ids']);
    final groupIds = current.length > 1
        ? [if (!current.contains(hostId)) hostId, ...current]
        : [hostId];
    if (groupIds.length <= 1) return;

    if (removeTableId == null) {
      final kots = await client
          .from('kot_master')
          .select('id')
          .eq('table_session_id', sessionId)
          .limit(1);
      final bills = await client
          .from('bill_master')
          .select('id')
          .eq('table_session_id', sessionId)
          .limit(1);
      if ((kots as List).isEmpty && (bills as List).isEmpty) {
        await client
            .from('table_cover')
            .delete()
            .eq('table_session_id', sessionId);
        await client
            .from('table_session')
            .update({
              'status': 'closed',
              'closed_at': DateTime.now().toUtc().toIso8601String(),
              'merged_table_ids': null,
            })
            .eq('id', sessionId);
      } else {
        await client
            .from('table_session')
            .update({'merged_table_ids': null})
            .eq('id', sessionId);
      }
      return;
    }

    final remaining = [
      for (final id in groupIds)
        if (id != removeTableId) id,
    ];
    if (remaining.isEmpty) return;
    await client
        .from('table_session')
        .update({
          'table_id': remaining.first,
          'merged_table_ids': encodeMergedTableIds(remaining),
        })
        .eq('id', sessionId);
  }

  // ─── TABLE MASTER (CRUD) ───────────────────────────────
  /// Creates a new dining table. [tableNumber] should be unique per company.
  static Future<void> createTable({
    required String companyId,
    required String tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    int sortOrder = 0,
    required int seatingCapacity,
    bool isActive = true,
  }) async {
    await _retryWithoutColumns(
      {
        'company_id': companyId,
        'table_number': tableNumber,
        'section': (section == null || section.trim().isEmpty)
            ? 'Main'
            : section.trim(),
        // Only sent once the Step 2 / Step 4 SQL has added the columns.
        'section_id': ?sectionId,
        'allocated_waiter_id': ?allocatedWaiterId,
        'sort_order': sortOrder,
        'seating_capacity': seatingCapacity,
        'is_active': isActive,
      },
      const ['section_id', 'allocated_waiter_id', 'sort_order'],
      (d) => client.from('table_master').insert(d),
    );
  }

  /// Updates an existing dining table's layout fields.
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
  }) async {
    await _retryWithoutColumns(
      {
        'table_number': tableNumber,
        'section': (section == null || section.trim().isEmpty)
            ? 'Main'
            : section.trim(),
        'section_id': ?sectionId,
        if (setAllocatedWaiter) 'allocated_waiter_id': allocatedWaiterId,
        'sort_order': ?sortOrder,
        'seating_capacity': seatingCapacity,
        'is_active': isActive,
      },
      const ['section_id', 'allocated_waiter_id', 'sort_order'],
      (d) => client.from('table_master').update(d).eq('id', id),
    );
  }

  /// Permanently assigns (or clears when [waiterId] is null) a table's
  /// allocated waiter, and moves any currently open session / KOTs / open
  /// bills on that table to the new waiter.
  static Future<void> assignTableWaiter({
    required String companyId,
    required String tableId,
    String? waiterId,
    String? waiterName,
    String? sessionId,
  }) async {
    try {
      await client
          .from('table_master')
          .update({'allocated_waiter_id': waiterId})
          .eq('id', tableId)
          .eq('company_id', companyId);
    } on PostgrestException catch (e) {
      if (_isMissingColumnError(e)) {
        throw Exception(
          'Run the Step 4 SQL first to save waiter allocations.',
        );
      }
      rethrow;
    }

    var activeSessionId = sessionId;
    if (activeSessionId == null) {
      final openSessions = await client
          .from('table_session')
          .select('id')
          .eq('company_id', companyId)
          .eq('table_id', tableId)
          .eq('status', 'open')
          .limit(1);
      if ((openSessions as List).isNotEmpty) {
        activeSessionId = openSessions[0]['id'] as String;
      }
    }

    if (activeSessionId != null) {
      await Future.wait([
        _retryWithoutColumns(
          {'waiter_id': waiterId, 'waiter_name': waiterName},
          const ['waiter_id', 'waiter_name'],
          (d) => d.isEmpty
              ? Future<void>.value()
              : client
                  .from('table_session')
                  .update(d)
                  .eq('id', activeSessionId!),
        ),
        _retryWithoutColumns(
          {'waiter_id': waiterId, 'waiter_name': waiterName},
          const ['waiter_id', 'waiter_name'],
          (d) => d.isEmpty
              ? Future<void>.value()
              : client
                  .from('bill_master')
                  .update(d)
                  .eq('table_session_id', activeSessionId!)
                  .eq('status', 'open'),
        ),
        _retryWithoutColumns(
          {'waiter_id': waiterId},
          const ['waiter_id'],
          (d) => d.isEmpty
              ? Future<void>.value()
              : client
                  .from('kot_master')
                  .update(d)
                  .eq('table_session_id', activeSessionId!)
                  .neq('status', 'cancelled'),
        ),
      ]);
    }
  }

  // ─── CATEGORIES & SECTIONS (master lists) ──────────────
  static Future<List<Map<String, dynamic>>> getItemCategories(
    String companyId,
  ) async {
    final res = await client
        .from('item_category')
        .select()
        .eq('company_id', companyId)
        .order('sort_order')
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  /// Upserts the category, then keeps the old `section_label` text of linked
  /// items in step with the (possibly renamed) category name.
  static Future<void> saveItemCategory(Map<String, dynamic> data) async {
    await client.from('item_category').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await client
        .from('item_master')
        .update({'section_label': data['name']})
        .eq('category_id', data['id'] as String);
  }

  static Future<List<Map<String, dynamic>>> getTableSections(
    String companyId,
  ) async {
    final res = await client
        .from('table_section')
        .select()
        .eq('company_id', companyId)
        .order('sort_order')
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  /// Upserts the section, then keeps the old `section` text of linked tables
  /// in step with the (possibly renamed) section name.
  static Future<void> saveTableSection(Map<String, dynamic> data) async {
    await client.from('table_section').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    await client
        .from('table_master')
        .update({'section': data['name']})
        .eq('section_id', data['id'] as String);
  }

  // ─── PRINTING ──────────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getPrinters(
    String companyId,
  ) async {
    final res = await client
        .from('printer')
        .select()
        .eq('company_id', companyId)
        .order('sort_order')
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> savePrinter(Map<String, dynamic> data) async {
    await client.from('printer').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  /// Routes and default-printer links to a deleted printer are cleared by the
  /// database; the app also falls back to the default printer for them.
  static Future<void> deletePrinter(String printerId) async {
    await client.from('printer').delete().eq('id', printerId);
  }

  static Future<List<Map<String, dynamic>>> getPrinterRoutes(
    String companyId,
  ) async {
    final res = await client
        .from('printer_route')
        .select('category_key, printer_id')
        .eq('company_id', companyId);
    return List<Map<String, dynamic>>.from(res);
  }

  /// Adds/updates the routes first, then removes the ones no longer set, so a
  /// failure half-way never leaves a category with no route at all.
  static Future<void> replacePrinterRoutes({
    required String companyId,
    required Map<String, String> routes,
  }) async {
    if (routes.isNotEmpty) {
      await client.from('printer_route').upsert([
        for (final e in routes.entries)
          {
            'company_id': companyId,
            'category_key': e.key,
            'printer_id': e.value,
          },
      ], onConflict: 'company_id,category_key');
    }
    final existing = await getPrinterRoutes(companyId);
    for (final row in existing) {
      final key = row['category_key'] as String;
      if (!routes.containsKey(key)) {
        await client
            .from('printer_route')
            .delete()
            .eq('company_id', companyId)
            .eq('category_key', key);
      }
    }
  }

  static Future<Map<String, dynamic>?> getPrintConfig(String companyId) =>
      getPrintSettings(companyId);

  static Future<void> savePrintConfig(Map<String, dynamic> data) async {
    await client.from('company_print_config').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    }, onConflict: 'company_id');
  }

  // ─── MENU TIMINGS ──────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getMenuSessions(
    String companyId,
  ) async {
    final res = await client
        .from('menu_session')
        .select()
        .eq('company_id', companyId)
        .order('sort_order')
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> saveMenuSession(Map<String, dynamic> data) async {
    await client.from('menu_session').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
    _menuTimingCache.remove(data['company_id']);
  }

  // ─── BUFFET MASTER ─────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getBuffetSessions(
    String companyId,
  ) async {
    try {
      final res = await client
          .from('buffet_session')
          .select()
          .eq('company_id', companyId)
          .order('sort_order')
          .order('name');
      return List<Map<String, dynamic>>.from(res);
    } on Exception catch (e) {
      if (isMissingTableError(e)) return const [];
      rethrow;
    }
  }

  static Future<void> saveBuffetSession(Map<String, dynamic> data) async {
    await client.from('buffet_session').upsert({
      ...data,
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });
  }

  static Future<void> deleteBuffetSession(String sessionId) async {
    await client.from('buffet_session').delete().eq('id', sessionId);
  }

  static Future<List<Map<String, dynamic>>> getItemMenuSessions(
    String companyId,
  ) async {
    final res = await client
        .from('item_menu_session')
        .select('item_id, menu_session_id')
        .eq('company_id', companyId);
    return List<Map<String, dynamic>>.from(res);
  }

  /// Adds the new links first, then removes the ones no longer ticked, so a
  /// failure half-way leaves the item in more timings, never fewer.
  static Future<void> setItemMenuSessions({
    required String companyId,
    required String itemId,
    required List<String> sessionIds,
  }) async {
    if (sessionIds.isNotEmpty) {
      await client.from('item_menu_session').upsert([
        for (final id in sessionIds)
          {'item_id': itemId, 'menu_session_id': id, 'company_id': companyId},
      ], onConflict: 'item_id,menu_session_id');
    }
    final remove = client
        .from('item_menu_session')
        .delete()
        .eq('item_id', itemId);
    if (sessionIds.isEmpty) {
      await remove;
    } else {
      await remove.not('menu_session_id', 'in', '(${sessionIds.join(',')})');
    }
    _menuTimingCache.remove(companyId);
  }

  // ─── SESSION-WISE ITEM CLOSURES ────────────────────────
  static Future<List<Map<String, dynamic>>> getSessionItemClosures(
    String companyId, {
    String? businessDate,
  }) async {
    try {
      var q = client
          .from('item_session_closure')
          .select()
          .eq('company_id', companyId);
      if (businessDate != null) {
        q = q.eq('business_date', businessDate);
      }
      final res = await q.order('updated_at', ascending: false);
      return List<Map<String, dynamic>>.from(res);
    } on Exception catch (e) {
      if (isMissingTableError(e)) return const [];
      rethrow;
    }
  }

  static Future<void> saveSessionItemClosure(Map<String, dynamic> data) async {
    final nowIso = DateTime.now().toUtc().toIso8601String();
    final rawVar = (data['variant_id'] as String?)?.trim();
    final variantId = (rawVar == null || rawVar.isEmpty) ? null : rawVar;
    final payload = <String, dynamic>{
      ...data,
      'variant_id': variantId,
      'updated_at': nowIso,
    };

    try {
      var q = client
          .from('item_session_closure')
          .select('id')
          .eq('company_id', data['company_id'])
          .eq('item_id', data['item_id'])
          .eq('menu_session_id', data['menu_session_id'])
          .eq('business_date', data['business_date']);
      q = variantId == null
          ? q.isFilter('variant_id', null)
          : q.eq('variant_id', variantId);
      final existing = await q.maybeSingle();
      if (existing != null) {
        final updatePayload = Map<String, dynamic>.from(payload)..remove('id');
        await client
            .from('item_session_closure')
            .update(updatePayload)
            .eq('id', existing['id']);
      } else {
        await client.from('item_session_closure').insert(payload);
      }
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      if (variantId != null) {
        throw _needsSql(
          'item_session_closure.variant_id (re-run supabase_session_item_closure.sql)',
        );
      }
      final fallback = Map<String, dynamic>.from(payload)..remove('variant_id');
      await client.from('item_session_closure').upsert(
        fallback,
        onConflict: 'company_id,item_id,menu_session_id,business_date',
      );
    }
  }

  static Future<void> reopenAllSessionItems({
    required String companyId,
    required String menuSessionId,
    required String businessDate,
    String? reopenedByName,
  }) async {
    final now = DateTime.now().toUtc().toIso8601String();
    await client
        .from('item_session_closure')
        .update({
          'is_closed': false,
          'reopened_at': now,
          'reopened_by_name': reopenedByName,
          'updated_at': now,
        })
        .eq('company_id', companyId)
        .eq('menu_session_id', menuSessionId)
        .eq('business_date', businessDate)
        .eq('is_closed', true);
  }

  // Timings rarely change, so a sale looks them up at most once a minute.
  static final Map<Object?, ({DateTime at, MenuTimingData data})>
  _menuTimingCache = {};

  static Future<MenuTimingData> _menuTimingFor(String companyId) async {
    final cached = _menuTimingCache[companyId];
    if (cached != null &&
        DateTime.now().difference(cached.at) < const Duration(minutes: 1)) {
      return cached.data;
    }
    MenuTimingData data;
    try {
      final results = await Future.wait([
        getMenuSessions(companyId),
        getItemMenuSessions(companyId),
      ]);
      final links = <String, Set<String>>{};
      for (final r in results[1]) {
        (links[r['item_id'] as String] ??= {}).add(
          r['menu_session_id'] as String,
        );
      }
      data = MenuTimingData(
        sessions: results[0].map(MenuSession.fromJson),
        itemSessions: links,
      );
    } on Exception catch (e) {
      // Step 6 SQL not run yet: behave as "no timings" and don't ask again
      // for a minute. Any other failure must not block a sale either.
      if (!isMissingTableError(e)) rethrow;
      data = MenuTimingData.empty;
    }
    _menuTimingCache[companyId] = (at: DateTime.now(), data: data);
    return data;
  }

  /// Adds the running timing and the "sold outside its timing" flag to each
  /// sold line. Does nothing when the restaurant has no timings, and never
  /// blocks a sale if the lookup fails.
  static Future<void> _stampMenuTimings(
    String companyId,
    List<Map<String, dynamic>> rows,
  ) async {
    try {
      final data = await _menuTimingFor(companyId);
      if (!data.isConfigured) return;
      final now = DateTime.now();
      for (final row in rows) {
        final itemId = row['item_id'] as String?;
        if (itemId == null) continue;
        final stamp = data.stampFor(itemId, now);
        if (stamp.sessionId != null) row['menu_session_id'] = stamp.sessionId;
        row['out_of_time'] = stamp.outOfTime;
      }
    } on Exception catch (_) {
      // Timing is a record-keeping extra; the sale goes ahead without it.
    }
  }

  static const _timingBillItemColumns = ['menu_session_id', 'out_of_time'];

  /// Inserts sold lines; if the timing columns don't exist yet (Step 6 SQL
  /// not run) it saves without them and raises the "database update" banner.
  static Future<List<dynamic>> _insertBillItems(
    List<Map<String, dynamic>> rows, {
    String? select,
  }) async {
    Future<List<dynamic>> run(List<Map<String, dynamic>> data) async {
      if (select == null) {
        await client.from('bill_item').insert(data);
        return const [];
      }
      return await client.from('bill_item').insert(data).select(select);
    }

    try {
      return await run(rows);
    } on PostgrestException catch (e) {
      final stamped = rows.any(
        (r) => r.keys.any(_timingBillItemColumns.contains),
      );
      if (!_isMissingColumnError(e) || !stamped) rethrow;
      _noteMissing(_timingBillItemColumns);
      return run([
        for (final r in rows)
          {...r}..removeWhere((k, _) => _timingBillItemColumns.contains(k)),
      ]);
    }
  }

  /// Whether a table currently has an open session (is occupied right now).
  /// Used to block edits on tables that are mid-service.
  static Future<bool> isTableOccupied(String tableId) async {
    final res = await client
        .from('table_session')
        .select('id')
        .eq('table_id', tableId)
        .eq('status', 'open')
        .limit(1);
    if ((res as List).isNotEmpty) return true;
    try {
      final merged = await client
          .from('table_session')
          .select('merged_table_ids')
          .eq('status', 'open')
          .not('merged_table_ids', 'is', null);
      for (final s in merged as List) {
        if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
          return true;
        }
      }
    } catch (_) {}
    return false;
  }

  // ─── TABLE COVERS ──────────────────────────────────────
  static Future<List<Map<String, dynamic>>> getCoversForSession(
    String sessionId,
  ) async {
    final res = await client
        .from('table_cover')
        .select()
        .eq('table_session_id', sessionId)
        .order('cover_number');
    return List<Map<String, dynamic>>.from(res);
  }

  /// Returns a `Map<coverId, total>` for all open bills under a session
  static Future<Map<String, double>> getCoverTotals(String sessionId) async {
    final bills = await client
        .from('bill_master')
        .select('cover_id, total_amount, subtotal, cgst_amount, sgst_amount')
        .eq('table_session_id', sessionId)
        .eq('status', 'open');
    final Map<String, double> totals = {};
    for (final b in bills as List) {
      final cid = b['cover_id'] as String?;
      if (cid == null) continue;
      final total = (b['total_amount'] as num?)?.toDouble() ??
          ((b['subtotal'] as num?)?.toDouble() ?? 0.0) +
              ((b['cgst_amount'] as num?)?.toDouble() ?? 0.0) +
              ((b['sgst_amount'] as num?)?.toDouble() ?? 0.0);
      totals[cid] = (totals[cid] ?? 0.0) + total;
    }
    return totals;
  }

  /// Returns all bill items for a session, each tagged with cover_number/cover_label.
  static Future<List<Map<String, dynamic>>> getDetailedItemsForSession(
      String sessionId) async {
    final bills = await client
        .from('bill_master')
        .select('id, cover_id')
        .eq('table_session_id', sessionId);
    if ((bills as List).isEmpty) return [];

    final billIds = bills.map<String>((b) => b['id'] as String).toList();
    final coverIdByBill = <String, String?>{
      for (final b in bills) b['id'] as String: b['cover_id'] as String?,
    };

    final itemRows = await client
        .from('bill_item')
        .select(
          'id, item_id, variant_id, item_name_snapshot, qty, rate_snapshot, '
          'gst_rate_snapshot, hsn_code_snapshot, bill_id',
        )
        .inFilter('bill_id', billIds);

    final coverIds =
        coverIdByBill.values.whereType<String>().toSet().toList();
    final coverDetails = <String, Map<String, dynamic>>{};
    if (coverIds.isNotEmpty) {
      final covers = await client
          .from('table_cover')
          .select('id, cover_number, label')
          .inFilter('id', coverIds);
      for (final c in covers as List) {
        coverDetails[c['id'] as String] = c as Map<String, dynamic>;
      }
    }

    return (itemRows as List<dynamic>)
        .where((raw) => ((raw['qty'] as num?)?.toInt() ?? 1) > 0)
        .map<Map<String, dynamic>>((raw) {
      final item = raw as Map<String, dynamic>;
      final billId = item['bill_id'] as String?;
      final coverId = billId != null ? coverIdByBill[billId] : null;
      final cover = coverId != null ? coverDetails[coverId] : null;
      return {
        'bill_item_id': item['id'] as String?,
        'bill_id': billId,
        'item_id': item['item_id'] as String?,
        'variant_id': item['variant_id'] as String?,
        'item_name': (item['item_name_snapshot'] as String?) ?? '—',
        'qty': (item['qty'] as num?)?.toInt() ?? 1,
        'rate': (item['rate_snapshot'] as num?)?.toDouble() ?? 0.0,
        'gst_rate': (item['gst_rate_snapshot'] as num?)?.toDouble() ?? 0.0,
        'hsn_code': item['hsn_code_snapshot'] as String?,
        'is_taxable':
            ((item['gst_rate_snapshot'] as num?)?.toDouble() ?? 0.0) > 0,
        'cover_id': coverId,
        'cover_number': cover?['cover_number'] as int?,
        'cover_label': cover?['label'] as String?,
      };
    }).toList();
  }

  /// Fetches per-cover bill metadata (`bill_master`) for an active or recently
  /// billed table session. Gracefully drops Step 5 columns until SQL is applied.
  static Future<List<Map<String, dynamic>>> getSessionBills(
    String sessionId,
  ) async {
    try {
      final res = await client
          .from('bill_master')
          .select(
            'id, cover_id, bill_number, status, payment_mode, subtotal, '
            'discount_type, discount_amount, discount_value, cgst_amount, '
            'sgst_amount, round_off, total_amount, is_printed, printed_at, '
            'print_count, settlement_no, bill_date, created_at',
          )
          .eq('table_session_id', sessionId);
      return List<Map<String, dynamic>>.from(res);
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      final res = await client
          .from('bill_master')
          .select(
            'id, cover_id, bill_number, status, payment_mode, subtotal, '
            'discount_type, discount_amount, cgst_amount, sgst_amount, '
            'total_amount, bill_date, created_at',
          )
          .eq('table_session_id', sessionId);
      return List<Map<String, dynamic>>.from(res);
    }
  }

  static Future<void> updateCoverPax(String coverId, int pax) async {
    final safePax = pax < 1 ? 1 : pax;
    await client
        .from('table_cover')
        .update({'pax': safePax})
        .eq('id', coverId);
  }

  static Future<Map<String, dynamic>> createCover({
    required String sessionId,
    required String companyId,
    required int coverNumber,
    String? label,
    int pax = 1,
  }) async {
    final existing = await client
        .from('table_cover')
        .select()
        .eq('table_session_id', sessionId)
        .eq('cover_number', coverNumber)
        .limit(1);
    if ((existing as List).isNotEmpty) {
      return Map<String, dynamic>.from(existing[0] as Map);
    }
    try {
      final res = await client
          .from('table_cover')
          .insert({
            'table_session_id': sessionId,
            'company_id': companyId,
            'cover_number': coverNumber,
            'label': label,
            'pax': pax,
            'status': 'active',
          })
          .select()
          .single();
      return res;
    } on PostgrestException catch (e) {
      if (!_isUniqueViolationError(e)) rethrow;
      final raced = await client
          .from('table_cover')
          .select()
          .eq('table_session_id', sessionId)
          .eq('cover_number', coverNumber)
          .single();
      return raced;
    }
  }

  static Future<void> updateCoverStatus(String coverId, String status) async {
    await client
        .from('table_cover')
        .update({'status': status})
        .eq('id', coverId);
  }

  static Future<void> deleteCover(String coverId) async {
    await client.from('table_cover').delete().eq('id', coverId);
  }

  /// Pays a specific cover's bill and closes the session if all covers are done
  static Future<void> checkoutCover({
    required String coverId,
    required String sessionId,
    String paymentMode = 'cash',
    double discountPercent = 0,
  }) async {
    final bills = await client
        .from('bill_master')
        .select('id, company_id, bill_number, total_amount')
        .eq('cover_id', coverId)
        .eq('status', 'open')
        .limit(1);
    if ((bills as List).isEmpty) throw Exception('No open bill for this cover');

    final billId = bills[0]['id'] as String;
    final companyId = bills[0]['company_id'] as String?;
    final currentBillNo = bills[0]['bill_number']?.toString();
    final rawTotal = (bills[0]['total_amount'] as num?)?.toDouble() ?? 0.0;
    final discountAmount = rawTotal * (discountPercent / 100);
    final finalTotal = rawTotal - discountAmount;
    final now = DateTime.now();

    final billMeta = (isDraftBillNumber(currentBillNo) && companyId != null)
        ? await _generateBillNumberMeta(companyId)
        : null;

    final claimed = await _retryWithoutColumns(
      {
        'status': 'paid',
        'payment_mode': paymentMode.toLowerCase(),
        'discount_amount': discountAmount,
        'total_amount': finalTotal,
        'bill_date': now.toIso8601String(),
        if (billMeta != null) 'bill_number': billMeta.billNumber,
        if (billMeta?.fy != null) 'fy': billMeta!.fy,
        if (billMeta?.businessDate != null)
          'business_date': billMeta!.businessDate,
      },
      _optionalBillColumns,
      (d) => client
          .from('bill_master')
          .update(d)
          .eq('id', billId)
          .eq('status', 'open')
          .select('id'),
    );
    if ((claimed as List).isEmpty) {
      throw Exception('Bill already settled for this cover');
    }
    await updateCoverStatus(coverId, 'billed');

    // Close session if no more active covers remain
    final activeCovers = await client
        .from('table_cover')
        .select('id')
        .eq('table_session_id', sessionId)
        .eq('status', 'active');
    if ((activeCovers as List).isEmpty) {
      await client.from('table_session').update({
        'status': 'billed',
        'closed_at': now.toIso8601String(),
      }).eq('id', sessionId);
    }
  }

  static Future<void> updateTableStatus(String tableId, String status) async {
    // In V2 status is typically handled via table_session,
    // but for compatibility we might update a session or just log.
    // Fixed table status update logic for V2 would go here.
  }

  // ─── ORDERS (TABLE SESSIONS) ──────────────────────────
  static Future<Map<String, dynamic>> createOrder({
    required String companyId,
    String? tableId,
    String? openedBy,
    String orderType = 'DINING',
  }) async {
    if (tableId != null) {
      final existing = await client
          .from('table_session')
          .select()
          .eq('company_id', companyId)
          .eq('table_id', tableId)
          .eq('status', 'open')
          .limit(1);
      if ((existing as List).isNotEmpty) {
        return Map<String, dynamic>.from(existing[0] as Map);
      }
    }
    try {
      final res = await client
          .from('table_session')
          .insert({
            'company_id': companyId,
            'table_id': tableId,
            'opened_by': openedBy,
            'status': 'open',
          })
          .select()
          .single();
      return res;
    } on PostgrestException catch (e) {
      if (!_isUniqueViolationError(e) || tableId == null) rethrow;
      return client
          .from('table_session')
          .select()
          .eq('company_id', companyId)
          .eq('table_id', tableId)
          .eq('status', 'open')
          .single();
    }
  }

  static Future<void> addOrderItems(
    String sessionId,
    List<Map<String, dynamic>> items,
  ) async {
    // Note: In V2, items are added to bill_item linked via bill_master
    // which references table_session.
    // This part requires more refactoring of the internal logic.
  }

  static Future<List<Map<String, dynamic>>> getOpenOrders(
    String companyId,
  ) async {
    final res = await client
        .from('orders')
        .select('*, order_items(*, items(item_name, rate))')
        .eq('company_id', companyId)
        .eq('status', 'OPEN')
        .order('created_at');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> closeOrder(String orderId) async {
    await client.from('orders').update({'status': 'CLOSED'}).eq('id', orderId);
  }

  static Future<({CompanySettings settings, DeviceSettings device})?>
  _tryLoadNumberingContext(String companyId) async {
    try {
      final row = await getCompanySettings(companyId);
      final company = await client
          .from('company_master')
          .select('company_code, has_gst')
          .eq('id', companyId)
          .maybeSingle();
      final fallbackCode = company?['company_code'] as String?;
      final fallbackGst = company?['has_gst'] as bool? ?? true;
      final settings = row != null
          ? CompanySettings.fromJson(
              row,
              fallbackCompanyCode: fallbackCode,
              fallbackHasGst: fallbackGst,
            )
          : CompanySettings.defaultsFor(
              companyId,
              companyCode: fallbackCode,
              hasGst: fallbackGst,
            );
      DeviceSettings device;
      try {
        device = await DeviceSettingsService.load();
      } catch (_) {
        device = const DeviceSettings();
      }
      return (settings: settings, device: device);
    } catch (e) {
      if (isMissingTableError(e)) return null;
      return null;
    }
  }

  static Future<GstRule> _gstRule(String companyId) async => GstRule.of(
    (await _tryLoadNumberingContext(companyId))?.settings ??
        CompanySettings(companyId: companyId),
  );

  static Future<String> _allocateUniqueSeriesNumber({
    required String companyId,
    required String seriesKey,
    required String deviceCode,
    required String periodKey,
    required String tableName,
    required String numberColumn,
    required String Function(int seq) format,
  }) async {
    for (var attempt = 0; attempt < 10; attempt++) {
      final raw = await client.rpc(
        'next_series_number',
        params: {
          'p_company_id': companyId,
          'p_series_key': seriesKey,
          'p_device_code': deviceCode,
          'p_period_key': periodKey,
        },
      );
      final seq = (raw as num).toInt();
      final formatted = format(seq);
      final existing = await client
          .from(tableName)
          .select('id')
          .eq('company_id', companyId)
          .eq(numberColumn, formatted)
          .maybeSingle();
      if (existing == null) return formatted;
    }
    final raw = await client.rpc(
      'next_series_number',
      params: {
        'p_company_id': companyId,
        'p_series_key': seriesKey,
        'p_device_code': deviceCode,
        'p_period_key': periodKey,
      },
    );
    return format((raw as num).toInt());
  }

  static const _optionalBillColumns = [
    'fy',
    'business_date',
    'waiter_id',
    'waiter_name',
    'table_id',
    'table_name',
    'pax',
    'cover_count',
    'discount_value',
    'net_sales',
    'print_count',
    'settlement_no',
    'is_printed',
    'printed_at',
    'round_off',
  ];

  static const _optionalKotColumns = [
    'waiter_id',
    'entered_by',
    'kind',
    'cancel_reason',
    'seen_at',
  ];

  static Future<Map<String, dynamic>> _insertBillMasterRow(
    Map<String, dynamic> payload,
  ) => _retryWithoutColumns(
    payload,
    _optionalBillColumns,
    (d) => client.from('bill_master').insert(d).select().single(),
  );

  static Future<void> _updateBillMasterRow(
    String billId,
    Map<String, dynamic> payload,
  ) => _retryWithoutColumns(
    payload,
    _optionalBillColumns,
    (d) async {
      if (d.isEmpty) return;
      await client.from('bill_master').update(d).eq('id', billId);
    },
  );

  static Future<Map<String, dynamic>> _insertKotMasterRow(
    Map<String, dynamic> payload,
  ) => _retryWithoutColumns(
    payload,
    _optionalKotColumns,
    (d) => client.from('kot_master').insert(d).select('id').single(),
  );

  static Future<({String billNumber, String? fy, String? businessDate})>
  _generateBillNumberMeta(
    String companyId, {
    String billType = 'dine_in',
  }) async {
    final now = DateTime.now();
    final ctx = await _tryLoadNumberingContext(companyId);
    if (ctx != null) {
      try {
        final bizDate = businessDateFor(
          now,
          cutoffTime: ctx.settings.businessDayCutoff,
        );
        final fy = financialYearFor(bizDate);
        final devCode = ctx.settings.billNumberMode == NumberingMode.device
            ? ctx.device.deviceCode
            : '';
        final number = await _allocateUniqueSeriesNumber(
          companyId: companyId,
          seriesKey: billSeriesKey(ctx.settings, billType: billType),
          deviceCode: devCode,
          periodKey: billPeriodKey(ctx.settings, bizDate),
          tableName: 'bill_master',
          numberColumn: 'bill_number',
          format: (seq) => formatBillNumber(
            ctx.settings,
            sequence: seq,
            businessDate: bizDate,
            deviceCode: devCode,
            billType: billType,
          ),
        );
        return (
          billNumber: number,
          fy: fy,
          businessDate: formatBusinessDate(bizDate),
        );
      } catch (e) {
        // Only fall back when the Step 3 SQL is missing. Any other error
        // (network, database) must not silently switch number formats.
        if (!_isMissingSchemaError(e)) rethrow;
      }
    }

    final fy = now.month >= 4
        ? "${now.year}-${(now.year + 1) % 100}"
        : "${now.year - 1}-${now.year % 100}";

    try {
      final companyRes = await client
          .from('company_master')
          .select('company_code')
          .eq('id', companyId)
          .maybeSingle();

      String prefix = (companyRes?['company_code'] as String?) ?? 'POS';
      if (prefix.isEmpty) prefix = 'POS';

      // Find the highest existing sequence by matching the bill_number pattern
      // for this FY — NOT by bill_date. Legacy bills can have a null bill_date,
      // and ordering by it would miss them and regenerate an already-used number
      // (a duplicate-key error on save). bill_number itself is always present.
      final latestBills = await client
          .from('bill_master')
          .select('bill_number')
          .eq('company_id', companyId)
          .ilike('bill_number', '$prefix/$fy/%')
          .order('bill_number', ascending: false)
          .limit(1);

      int sequence = 1;
      if ((latestBills as List).isNotEmpty) {
        final parts = (latestBills[0]['bill_number'] as String).split('/');
        if (parts.length == 3) sequence = (int.tryParse(parts[2]) ?? 0) + 1;
      }

      return (
        billNumber: '$prefix/$fy/${sequence.toString().padLeft(3, '0')}',
        fy: null,
        businessDate: null,
      );
    } catch (_) {
      final ts = now.millisecondsSinceEpoch.toString();
      return (
        billNumber:
            'BILL/${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}/${ts.substring(ts.length - 4)}',
        fy: null,
        businessDate: null,
      );
    }
  }

  // ─── BILLS (BILL_MASTER) ─────────────────────────────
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
  }) async {
    // Generate GST compliant bill number
    final billMeta = await _generateBillNumberMeta(
      companyId,
      billType: billType,
    );
    final now = DateTime.now();
    final gst = await _gstRule(companyId);

    double totalCgst = 0;
    double totalSgst = 0;
    double totalIgst = 0;

    // Prepare bill items and calculate taxes
    final itemsToInsert = billItems.map((bi) {
      final qty = (bi['qty'] as num).toDouble();
      final rate = (bi['rate'] as num).toDouble();
      final gstRate = (bi['gst_rate'] as num?)?.toDouble() ?? 0;
      final isTaxable = bi['is_taxable'] as bool? ?? true;

      // Dine-in and counter sales are local supplies: CGST + SGST, no IGST.
      final itemTax = gst.taxOn(qty * rate, gstRate, taxable: isTaxable);
      final cgst = itemTax / 2, sgst = itemTax / 2;
      const igst = 0.0;
      totalCgst += cgst;
      totalSgst += sgst;

      return {
        'item_id': bi['item_id'],
        'variant_id': bi['variant_id'],
        'item_name_snapshot': bi['item_name'] ?? '',
        'rate_snapshot': rate,
        'qty': qty,
        'gross_amount': qty * rate,
        'discount_amount': bi['discount_item'] ?? 0,
        'hsn_code_snapshot': bi['hsn_code'],
        'gst_rate_snapshot': gstRate,
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'igst_amount': igst,
        'net_amount': gst.payable(qty * rate, itemTax),
        'notes': bi['notes'],
      };
    }).toList();

    // A bill discount lowers the taxed value, so the tax shrinks with it.
    final netSales = subtotal - discountAmount;
    final paidShare = subtotal > 0 ? (netSales / subtotal).clamp(0, 1) : 0;
    totalCgst *= paidShare;
    totalSgst *= paidShare;

    // Create bill master
    final bill = await _insertBillMasterRow({
      'company_id': companyId,
      'billed_by': billedBy,
      'table_session_id': tableSessionId,
      'bill_number': billMeta.billNumber,
      'bill_type': billType,
      'subtotal': subtotal,
      'discount_amount': discountAmount,
      'discount_type': discountType,
      'taxable_amount': gst.taxableValue(netSales, totalCgst + totalSgst),
      'cgst_amount': totalCgst,
      'sgst_amount': totalSgst,
      'igst_amount': totalIgst,
      'total_amount': totalAmount,
      'payment_mode': paymentMode.toLowerCase(),
      'status': 'paid', // Defaulting to paid for POS checkout
      // Stamp the billing date explicitly — reports filter/sort on
      // bill_date, so a null here hides the bill from every report.
      'bill_date': now.toIso8601String(),
      if (billMeta.fy != null) 'fy': billMeta.fy,
      if (billMeta.businessDate != null) 'business_date': billMeta.businessDate,
      if (waiterId != null) 'waiter_id': waiterId,
      if (waiterName != null) 'waiter_name': waiterName,
    });

    // Insert bill items
    final billId = bill['id'];
    for (var item in itemsToInsert) {
      item['bill_id'] = billId;
    }

    await _stampMenuTimings(companyId, itemsToInsert);
    await _insertBillItems(itemsToInsert);

    // Close table session and free the table
    if (tableSessionId != null) {
      await client
          .from('table_session')
          .update({'status': 'billed', 'closed_at': now.toIso8601String()})
          .eq('id', tableSessionId);
    }
    return bill;
  }

  static Future<Map<String, dynamic>> getDashboardSummary(
    String companyId, {
    required DateTime since,
  }) async {
    const day = Duration(days: 1);
    final today = client
        .from('bill_master')
        .select('*, bill_item(item_name_snapshot, qty)')
        .eq('company_id', companyId)
        .eq('status', 'paid')
        .gte('bill_date', since.toUtc().toIso8601String());
    final yesterday = client
        .from('bill_master')
        .select('total_amount')
        .eq('company_id', companyId)
        .eq('status', 'paid')
        .gte('bill_date', since.subtract(day).toUtc().toIso8601String())
        .lt('bill_date', DateTime.now().subtract(day).toUtc().toIso8601String());
    final recent = client
        .from('bill_master')
        .select(
          '*, bill_item(item_name_snapshot, qty, gross_amount), '
          'table_session(table_master(table_number))',
        )
        .eq('company_id', companyId)
        .inFilter('status', ['paid', 'cancelled'])
        .order('bill_date', ascending: false)
        .limit(10);

    final results = await Future.wait<dynamic>([today, yesterday, recent]);
    List<Map<String, dynamic>> rows(int i) =>
        List<Map<String, dynamic>>.from(results[i] as List);
    return summaryFromBills(
      today: rows(0),
      yesterdayTotal: rows(1).fold(
        0,
        (a, b) => a + ((b['total_amount'] as num?)?.toDouble() ?? 0),
      ),
      recent: [
        for (final b in rows(2))
          {
            ...b,
            'table_name':
                b['table_name'] ?? b['table_session']?['table_master']?['table_number'],
          },
      ],
    );
  }

  static Future<List<Map<String, dynamic>>> getBills(
    String companyId, {
    DateTime? startDate,
    DateTime? endDate,
  }) async {
    var query = client
        .from('bill_master')
        .select('*, bill_item(*), table_session(id, table_id, merged_table_ids, table_master(table_number)), table_cover(cover_number, label)')
        .eq('company_id', companyId);

    if (startDate != null) {
      query = query.gte('bill_date', startDate.toIso8601String());
    }
    if (endDate != null) {
      query = query.lte('bill_date', endDate.toIso8601String());
    }

    List<dynamic> res;
    try {
      res = await query.order('bill_date', ascending: false);
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      var fb = client
          .from('bill_master')
          .select('*, bill_item(*), table_session(table_master(table_number)), table_cover(cover_number, label)')
          .eq('company_id', companyId);
      if (startDate != null) fb = fb.gte('bill_date', startDate.toIso8601String());
      if (endDate != null) fb = fb.lte('bill_date', endDate.toIso8601String());
      res = await fb.order('bill_date', ascending: false);
    }
    return _attachMergedSessionLabels(companyId, List<Map<String, dynamic>>.from(res));
  }

  static Future<List<Map<String, dynamic>>> _attachMergedSessionLabels(
    String companyId,
    List<Map<String, dynamic>> rows,
  ) async {
    final neededIds = <String>{};
    for (final r in rows) {
      final ts = r['table_session'];
      if (ts is Map) {
        neededIds.addAll(parseMergedTableIds(ts['merged_table_ids']));
      }
    }
    if (neededIds.length <= 1) return rows;
    final tableRows = await client
        .from('table_master')
        .select('id, table_number')
        .eq('company_id', companyId);
    final byId = {
      for (final t in tableRows as List)
        t['id'] as String: t['table_number'] as String,
    };
    return [
      for (final r in rows)
        () {
          final ts = r['table_session'];
          if (ts is! Map) return r;
          final raw = parseMergedTableIds(ts['merged_table_ids']);
          if (raw.length <= 1) return r;
          final hostId = ts['table_id'] as String?;
          final ids = [
            if (hostId != null && !raw.contains(hostId)) hostId,
            ...raw,
          ];
          final names = [
            for (final id in ids)
              if (byId[id] case final String n when n.isNotEmpty) n,
          ];
          if (names.length <= 1) return r;
          return {
            ...r,
            'table_session': {
              ...ts,
              'table_master': {'table_number': names.join(' + ')},
            },
          };
        }(),
    ];
  }

  /// Cancels (voids) a finalized bill. The row is kept for audit — it is
  /// marked cancelled/voided rather than deleted, so reports can still show it
  /// while excluding it from revenue totals.
  static Future<void> cancelBill({
    required String billId,
    String? reason,
  }) async {
    // Only the `status` column is touched — it definitely exists and is already
    // written across the codebase. Optional [reason] is appended to `notes`.
    final data = <String, dynamic>{'status': 'cancelled'};
    if (reason != null && reason.isNotEmpty) {
      data['notes'] = 'Cancelled: $reason';
    }
    await client.from('bill_master').update(data).eq('id', billId);
  }

  /// Edits a finalized bill's line items: deletes [removedItemIds], updates the
  /// quantities of [items], then recomputes and writes back the bill totals.
  /// Each entry in [items] must contain: id, qty, rate, gst_rate.
  static Future<void> updateBill({
    required String billId,
    required List<Map<String, dynamic>> items,
    List<String> removedItemIds = const [],
    double discountAmount = 0,
  }) async {
    if (removedItemIds.isNotEmpty) {
      await client.from('bill_item').delete().inFilter('id', removedItemIds);
    }

    final owner = await client
        .from('bill_master')
        .select('company_id')
        .eq('id', billId)
        .maybeSingle();
    final rule = await _gstRule(owner?['company_id'] as String? ?? '');

    double subtotal = 0;
    double totalCgst = 0;
    double totalSgst = 0;

    for (final it in items) {
      final qty = (it['qty'] as num).toDouble();
      final rate = (it['rate'] as num).toDouble();
      final gstRate = (it['gst_rate'] as num?)?.toDouble() ?? 0;
      final line = qty * rate;
      final tax = rule.taxOn(line, gstRate);
      final cgst = tax / 2;
      final sgst = tax / 2;

      subtotal += line;
      totalCgst += cgst;
      totalSgst += sgst;

      await client
          .from('bill_item')
          .update({
            'qty': qty,
            'gross_amount': line,
            'cgst_amount': cgst,
            'sgst_amount': sgst,
            'net_amount': rule.payable(line, tax),
          })
          .eq('id', it['id']);
    }

    final netSales = subtotal - discountAmount;
    final paidShare = subtotal > 0 ? (netSales / subtotal).clamp(0, 1) : 0;
    totalCgst *= paidShare;
    totalSgst *= paidShare;
    final total = rule.payable(netSales, totalCgst + totalSgst);
    await client
        .from('bill_master')
        .update({
          'subtotal': subtotal,
          'taxable_amount': rule.taxableValue(netSales, totalCgst + totalSgst),
          'cgst_amount': totalCgst,
          'sgst_amount': totalSgst,
          'discount_amount': discountAmount,
          'total_amount': total < 0 ? 0 : total,
        })
        .eq('id', billId);
  }

  // ─── KOT ────────────────────────────────────────────────
  static Future<String> _generateKotNumber(String companyId) async {
    final now = DateTime.now();
    final ctx = await _tryLoadNumberingContext(companyId);
    if (ctx != null) {
      try {
        final bizDate = businessDateFor(
          now,
          cutoffTime: ctx.settings.businessDayCutoff,
        );
        final devCode = ctx.settings.kotNumberMode == NumberingMode.device
            ? ctx.device.deviceCode
            : '';
        // KOT numbers reset daily/FY by design while keeping the short `K0042`
        // display format, so allocate straight from the period counter without
        // probing older dates' rows.
        final raw = await client.rpc(
          'next_series_number',
          params: {
            'p_company_id': companyId,
            'p_series_key': 'kot',
            'p_device_code': devCode,
            'p_period_key': kotPeriodKey(ctx.settings, bizDate),
          },
        );
        return formatKotNumber(
          ctx.settings,
          sequence: (raw as num).toInt(),
          deviceCode: devCode,
        );
      } catch (e) {
        if (!_isMissingSchemaError(e)) rethrow;
      }
    }

    final dateStr =
        '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
    final latest = await client
        .from('kot_master')
        .select('kot_number')
        .eq('company_id', companyId)
        .ilike('kot_number', 'KOT/$dateStr/%')
        .order('created_at', ascending: false)
        .limit(1);
    int seq = 1;
    if ((latest as List).isNotEmpty) {
      final parts = (latest[0]['kot_number'] as String).split('/');
      if (parts.length == 3) seq = (int.tryParse(parts[2]) ?? 0) + 1;
    }
    return 'KOT/$dateStr/${seq.toString().padLeft(3, '0')}';
  }

  /// Returns open bill info for a table (session_id, bill_id, total_amount, subtotal)
  static Future<Map<String, dynamic>?> getOpenBillForTable(String tableId) async {
    final sessions = await client
        .from('table_session')
        .select('id')
        .eq('table_id', tableId)
        .eq('status', 'open')
        .limit(1);
    if ((sessions as List).isEmpty) return null;
    final sessionId = sessions[0]['id'] as String;

    final bills = await client
        .from('bill_master')
        .select('id, subtotal, total_amount, cgst_amount, sgst_amount')
        .eq('table_session_id', sessionId)
        .eq('status', 'open')
        .limit(1);
    if ((bills as List).isEmpty) return {'session_id': sessionId, 'total_amount': 0.0};
    final bill = Map<String, dynamic>.from(bills[0]);
    bill['session_id'] = sessionId;
    return bill;
  }

  /// Returns full order summary with ordered items list for the active-order checkout panel
  static Future<Map<String, dynamic>?> getOrderSummaryForTable(String tableId) async {
    final sessions = await client
        .from('table_session')
        .select('id')
        .eq('table_id', tableId)
        .eq('status', 'open')
        .limit(1);
    if ((sessions as List).isEmpty) return null;
    final sessionId = sessions[0]['id'] as String;

    final bills = await client
        .from('bill_master')
        .select('id, subtotal, total_amount, cgst_amount, sgst_amount')
        .eq('table_session_id', sessionId)
        .eq('status', 'open')
        .limit(1);
    if ((bills as List).isEmpty) {
      return {'session_id': sessionId, 'ordered_items': <Map<String, dynamic>>[]};
    }
    final bill = Map<String, dynamic>.from(bills[0] as Map);
    bill['session_id'] = sessionId;

    final items = await client
        .from('bill_item')
        .select('item_name_snapshot, qty, rate_snapshot')
        .eq('bill_id', bill['id'] as String);
    bill['ordered_items'] = List<Map<String, dynamic>>.from(items as List);
    return bill;
  }

  /// Finalizes an open bill and closes the session (checkout)
  static Future<void> checkoutTable({
    required String tableId,
    required String paymentMode,
    double discountPercent = 0,
  }) async {
    final billData = await getOpenBillForTable(tableId);
    if (billData == null) throw Exception('No open order found for this table');
    final sessionId = billData['session_id'] as String;
    final billId = billData['id'] as String?;
    if (billId == null) throw Exception('No open bill found for this table');

    final companyId = billData['company_id'] as String?;
    final currentBillNo = billData['bill_number']?.toString();
    final rawTotal = (billData['total_amount'] as num?)?.toDouble() ?? 0.0;
    final discountAmount = rawTotal * (discountPercent / 100);
    final finalTotal = rawTotal - discountAmount;
    final now = DateTime.now();

    final billMeta = (isDraftBillNumber(currentBillNo) && companyId != null)
        ? await _generateBillNumberMeta(companyId)
        : null;

    await _updateBillMasterRow(billId, {
      'status': 'paid',
      'payment_mode': paymentMode.toLowerCase(),
      'discount_amount': discountAmount,
      'total_amount': finalTotal,
      'bill_date': now.toIso8601String(),
      if (billMeta != null) 'bill_number': billMeta.billNumber,
      if (billMeta?.fy != null) 'fy': billMeta!.fy,
      if (billMeta?.businessDate != null)
        'business_date': billMeta!.businessDate,
    });

    await client.from('table_session').update({
      'status': 'billed',
      'closed_at': now.toIso8601String(),
    }).eq('id', sessionId);
  }

  /// Creates (or reuses) table_session → cover → open bill_master + bill_items → kot_master + kot_items.
  /// If [coverId] is null the order is placed under Cover 1 (created if it doesn't exist yet).
  /// Returns the session ID and the cover ID actually used.
  static Future<({String sessionId, String coverId, String? kotNumber})> saveOrderWithKot({
    required String companyId,
    required String tableId,
    required String openedBy,
    required List<dynamic> cart, // List<CartItem>
    String? coverId,
    String? waiterId,
    String? waiterName,
    String? enteredBy,
    int pax = 1,
    String? tableName,
  }) async {
    // Kick off the KOT-number lookup immediately (only needs companyId) so it
    // resolves in the background while we build the session/cover/bill chain,
    // keeping it off the critical path.
    final kotNumberFuture = _generateKotNumber(companyId);

    // 1. Reuse existing open session, or create a new one
    final existingSessions = await client
        .from('table_session')
        .select('id')
        .eq('company_id', companyId)
        .eq('table_id', tableId)
        .eq('status', 'open')
        .limit(1);

    String? foundSessionId;
    if ((existingSessions as List).isNotEmpty) {
      foundSessionId = existingSessions[0]['id'] as String;
    } else {
      try {
        final mergedSessions = await client
            .from('table_session')
            .select('id, merged_table_ids')
            .eq('company_id', companyId)
            .eq('status', 'open')
            .not('merged_table_ids', 'is', null);
        for (final s in mergedSessions as List) {
          if (parseMergedTableIds(s['merged_table_ids']).contains(tableId)) {
            foundSessionId = s['id'] as String;
            break;
          }
        }
      } catch (_) {}
    }

    String sessionId;
    if (foundSessionId != null) {
      sessionId = foundSessionId;
    } else {
      try {
        final session = await _retryWithoutColumns(
          {
            'company_id': companyId,
            'table_id': tableId,
            'opened_by': openedBy,
            'status': 'open',
            if (waiterId != null) 'waiter_id': waiterId,
            if (waiterName != null) 'waiter_name': waiterName,
          },
          const ['waiter_id', 'waiter_name'],
          (d) => client.from('table_session').insert(d).select().single(),
        );
        sessionId = session['id'] as String;
      } on PostgrestException catch (e) {
        if (!_isUniqueViolationError(e)) rethrow;
        final raced = await client
            .from('table_session')
            .select('id')
            .eq('company_id', companyId)
            .eq('table_id', tableId)
            .eq('status', 'open')
            .single();
        sessionId = raced['id'] as String;
      }
    }

    // 1b. Resolve cover — always use an explicit cover so overview works correctly.
    //     If none supplied, create (or reuse) Cover 1 for this session.
    String effectiveCoverId;
    if (coverId != null) {
      effectiveCoverId = coverId;
    } else {
      final existing = await client
          .from('table_cover')
          .select('id')
          .eq('table_session_id', sessionId)
          .eq('cover_number', 1)
          .eq('status', 'active')
          .limit(1);
      if ((existing as List).isNotEmpty) {
        effectiveCoverId = existing[0]['id'] as String;
      } else {
        try {
          final cover = await client
              .from('table_cover')
              .insert({
                'table_session_id': sessionId,
                'company_id': companyId,
                'cover_number': 1,
                'pax': pax < 1 ? 1 : pax,
                'status': 'active',
              })
              .select()
              .single();
          effectiveCoverId = cover['id'] as String;
        } on PostgrestException catch (e) {
          if (!_isUniqueViolationError(e)) rethrow;
          final raced = await client
              .from('table_cover')
              .select('id')
              .eq('table_session_id', sessionId)
              .eq('cover_number', 1)
              .single();
          effectiveCoverId = raced['id'] as String;
        }
      }
    }

    // 2. Calculate taxes and build bill_items payload
    final gst = await _gstRule(companyId);
    double subtotal = 0, totalCgst = 0, totalSgst = 0;
    final billItemsData = cart.map((ci) {
      final cartItem = ci as dynamic;
      final qty = (cartItem.qty as int).toDouble();
      final rate = (cartItem.rate as double);
      final gstRate = (cartItem.variant?.gstRate ?? cartItem.item.gstRate) as double;
      final isTaxable = cartItem.item.isTaxable as bool;
      final tax = gst.taxOn(qty * rate, gstRate, taxable: isTaxable);
      final cgst = tax / 2, sgst = tax / 2;
      totalCgst += cgst;
      totalSgst += sgst;
      subtotal += qty * rate;
      final isBuffet = cartItem.isBuffet == true;
      return {
        'item_id': isBuffet ? null : cartItem.item.id as String,
        'variant_id': isBuffet ? null : cartItem.variant?.id as String?,
        'item_name_snapshot': cartItem.itemName as String,
        'rate_snapshot': rate,
        'qty': qty,
        'gross_amount': qty * rate,
        'discount_amount': 0.0,
        'hsn_code_snapshot': (cartItem.variant?.hsnCode ?? cartItem.item.hsnCode) as String?,
        'gst_rate_snapshot': gstRate,
        'cgst_amount': cgst,
        'sgst_amount': sgst,
        'igst_amount': 0.0,
        'net_amount': gst.payable(qty * rate, tax),
        'notes': cartItem.notes as String?,
      };
    }).toList();

    // 3. Reuse existing open bill for this cover, or create new one
    final existingBills = await client
        .from('bill_master')
        .select('id')
        .eq('table_session_id', sessionId)
        .eq('cover_id', effectiveCoverId)
        .eq('status', 'open')
        .limit(1);

    String billId;
    if ((existingBills as List).isNotEmpty) {
      billId = existingBills[0]['id'] as String;
      // Recompute pre-discount totals from existing bill lines + new items so
      // any earlier discounted pre-bill does not leave stale totals or taxes.
      final existingLines = await client
          .from('bill_item')
          .select('gross_amount, cgst_amount, sgst_amount')
          .eq('bill_id', billId);
      var prevSub = 0.0, prevCgst = 0.0, prevSgst = 0.0;
      for (final r in existingLines as List) {
        prevSub += (r['gross_amount'] as num?)?.toDouble() ?? 0.0;
        prevCgst += (r['cgst_amount'] as num?)?.toDouble() ?? 0.0;
        prevSgst += (r['sgst_amount'] as num?)?.toDouble() ?? 0.0;
      }
      final newSub = prevSub + subtotal;
      final newCgst = prevCgst + totalCgst;
      final newSgst = prevSgst + totalSgst;
      await _updateBillMasterRow(billId, {
        'subtotal': newSub,
        'taxable_amount': gst.taxableValue(newSub, newCgst + newSgst),
        'cgst_amount': newCgst,
        'sgst_amount': newSgst,
        'discount_amount': 0,
        'discount_type': null,
        'discount_value': null,
        'net_sales': null,
        'round_off': 0,
        'total_amount': gst.payable(newSub, newCgst + newSgst),
        'is_printed': false,
      });
    } else {
      final placeholderNo = draftBillNumber(const Uuid().v4());
      try {
        final bill = await _insertBillMasterRow({
          'company_id': companyId,
          'billed_by': openedBy,
          'table_session_id': sessionId,
          'cover_id': effectiveCoverId,
          'table_id': tableId,
          if (tableName != null) 'table_name': tableName,
          'pax': pax < 1 ? 1 : pax,
          'bill_number': placeholderNo,
          'bill_type': 'dine_in',
          'subtotal': subtotal,
          'discount_amount': 0,
          'taxable_amount': gst.taxableValue(subtotal, totalCgst + totalSgst),
          'cgst_amount': totalCgst,
          'sgst_amount': totalSgst,
          'igst_amount': 0,
          'total_amount': gst.payable(subtotal, totalCgst + totalSgst),
          'payment_mode': 'cash',
          'status': 'open',
          // Stamp at creation so the bill is never invisible to reports
          // (which filter/sort on bill_date); refined to the payment time
          // on checkout below.
          'bill_date': DateTime.now().toIso8601String(),
          if (waiterId != null) 'waiter_id': waiterId,
          if (waiterName != null) 'waiter_name': waiterName,
        });
        billId = bill['id'] as String;
      } on PostgrestException catch (e) {
        if (!_isUniqueViolationError(e)) rethrow;
        final raced = await client
            .from('bill_master')
            .select('id')
            .eq('cover_id', effectiveCoverId)
            .eq('status', 'open')
            .single();
        billId = raced['id'] as String;
        final existingLines = await client
            .from('bill_item')
            .select('gross_amount, cgst_amount, sgst_amount')
            .eq('bill_id', billId);
        var prevSub = 0.0, prevCgst = 0.0, prevSgst = 0.0;
        for (final r in existingLines as List) {
          prevSub += (r['gross_amount'] as num?)?.toDouble() ?? 0.0;
          prevCgst += (r['cgst_amount'] as num?)?.toDouble() ?? 0.0;
          prevSgst += (r['sgst_amount'] as num?)?.toDouble() ?? 0.0;
        }
        final newSub = prevSub + subtotal;
        final newCgst = prevCgst + totalCgst;
        final newSgst = prevSgst + totalSgst;
        await _updateBillMasterRow(billId, {
          'subtotal': newSub,
          'taxable_amount': gst.taxableValue(newSub, newCgst + newSgst),
          'cgst_amount': newCgst,
          'sgst_amount': newSgst,
          'discount_amount': 0,
          'discount_type': null,
          'discount_value': null,
          'net_sales': null,
          'round_off': 0,
          'total_amount': gst.payable(newSub, newCgst + newSgst),
          'is_printed': false,
        });
      }
    }

    // 4 + 5. The bill_items and the kot_master only depend on billId, so insert
    // them in parallel instead of sequentially (the KOT number is already
    // resolving from the start of the method).
    for (final item in billItemsData) {
      item['bill_id'] = billId;
    }
    await _stampMenuTimings(companyId, billItemsData);
    final kotNumber = await kotNumberFuture;
    final step45 = await Future.wait<dynamic>([
      _insertBillItems(
        billItemsData,
        select: 'id, item_id, variant_id, item_name_snapshot',
      ),
      _insertKotMasterRow({
        'company_id': companyId,
        'bill_id': billId,
        'table_session_id': sessionId,
        'cover_id': effectiveCoverId,
        'kot_number': kotNumber,
        'status': 'pending',
        'kind': 'order',
        'created_by': openedBy,
        if (waiterId != null) 'waiter_id': waiterId,
        'entered_by': enteredBy ?? openedBy,
      }),
    ]);
    final insertedItems = step45[0] as List;
    final kotId = (step45[1] as Map)['id'] as String;

    // 6. Create kot_items linked to bill_items
    final cartList = cart;
    final kotItems = insertedItems.map((bi) {
      final idx = cartList.indexWhere((ci) {
        final c = ci as dynamic;
        if (bi['item_id'] == null) {
          return c.isBuffet == true && c.itemName == bi['item_name_snapshot'];
        }
        return c.item.id == bi['item_id'] && c.variant?.id == bi['variant_id'];
      });
      final cartItem = idx >= 0 ? cartList[idx] as dynamic : null;
      return {
        'kot_id': kotId,
        'bill_item_id': bi['id'],
        'qty': cartItem != null ? (cartItem.qty as num).toDouble() : 1.0,
        'notes': cartItem?.notes,
        'status': 'pending',
      };
    }).toList();
    await client.from('kot_item').insert(kotItems);

    return (
      sessionId: sessionId,
      coverId: effectiveCoverId,
      kotNumber: kotNumber,
    );
  }

  /// Applies "edit already-sent items" for one cover as ONE database
  /// transaction (`apply_sent_item_edits`): bill lines, CANCEL / ORDER kitchen
  /// slips, stock returned for cancelled items and the bill totals all
  /// succeed or fail together.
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
  }) async {
    final rule = await _gstRule(companyId);
    final plan = planSentItemEdits(
      originalRawLines: originalRawLines,
      targetQtyByMergeKey: targetQtyByMergeKey,
      gst: rule,
    );
    if (plan.isEmpty) return (cancelKotNumber: null, addKotNumber: null);

    // The cover's open bill.
    String? billId;
    for (final l in originalRawLines) {
      if (l.billId != null && l.billId!.isNotEmpty) {
        billId = l.billId;
        break;
      }
    }
    if (billId == null) {
      final openBills = await client
          .from('bill_master')
          .select('id')
          .eq('cover_id', coverId)
          .eq('status', 'open')
          .limit(1);
      if ((openBills as List).isEmpty) {
        throw Exception('No open bill found for this cover.');
      }
      billId = openBills[0]['id'] as String;
    }

    final cancelKotNo = plan.hasCancel
        ? await _generateKotNumber(companyId)
        : null;
    final addKotNo = plan.hasAdd ? await _generateKotNumber(companyId) : null;

    final cleanReason = (cancelReason ?? '').trim().isEmpty
        ? 'Cancelled'
        : cancelReason!.trim();

    double r2(double v) => double.parse(v.toStringAsFixed(2));

    try {
      await client.rpc(
        'apply_sent_item_edits',
        params: {
          'p_company_id': companyId,
          'p_bill_id': billId,
          'p_session_id': sessionId,
          'p_cover_id': coverId,
          'p_edited_by': editedBy,
          'p_waiter_id': ?waiterId,
          'p_lines': [
            for (final u in plan.updates)
              {
                'id': u.id,
                'qty': u.qty,
                'gross_amount': r2(u.qty * u.sample.rate),
                'cgst_amount': r2(_lineTax(rule, u.sample, u.qty) / 2),
                'sgst_amount': r2(_lineTax(rule, u.sample, u.qty) / 2),
                'net_amount': r2(
                  rule.payable(
                    u.qty * u.sample.rate,
                    _lineTax(rule, u.sample, u.qty),
                  ),
                ),
              },
          ],
          'p_delete_ids': plan.deleteIds,
          if (plan.hasCancel)
            'p_cancel_kot': {
              'kot_number': cancelKotNo,
              'cancel_reason': cleanReason,
              'items': [
                for (final i in plan.cancelItems)
                  {
                    'bill_item_id': i.billItemId ?? '',
                    'item_name_snapshot': i.itemName,
                    'qty': i.qty,
                    'notes': cleanReason,
                  },
              ],
            },
          if (plan.hasAdd)
            'p_add_kot': {
              'kot_number': addKotNo,
              'items': [
                for (final i in plan.addItems)
                  {
                    'bill_item_id': i.billItemId ?? '',
                    'item_name_snapshot': i.itemName,
                    'qty': i.qty,
                  },
              ],
            },
          'p_bill': {
            'subtotal': plan.subtotal,
            'taxable_amount': plan.taxableAmount,
            'cgst_amount': plan.cgst,
            'sgst_amount': plan.sgst,
            'total_amount': r2(plan.total),
          },
        },
      );
    } on PostgrestException catch (e) {
      if (_isMissingFunctionError(e)) {
        throw _needsSql('Step 5: apply_sent_item_edits');
      }
      rethrow;
    }
    return (cancelKotNumber: cancelKotNo, addKotNumber: addKotNo);
  }

  static double _lineTax(GstRule rule, CoverLine l, int qty) =>
      rule.taxOn(qty * l.rate, l.gstRate, taxable: l.isTaxable);

  /// Pre-bills (`printOnly = true`) or settles (`printOnly = false`) one or more
  /// covers of a table, supporting Combined vs Separate bills, `%`/`₹` discounts,
  /// GST rules, and round-off.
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
  }) async {
    final rule = await _gstRule(companyId);
    final groups = computeBillGroups(
      selectedCovers: covers,
      splitMode: splitMode,
      discountKind: discountKind,
      discountValue: discountValue,
      gstType: gstType,
      roundOffMode: roundOffMode,
      serviceChargePercent: serviceChargePercent,
      pricesIncludeGst: rule.inclusive,
    );
    if (groups.isEmpty) {
      throw Exception('Select at least one cover with items.');
    }

    final coverIds = covers.map((c) => c.cover.id).toList();
    final openBillRows = await client
        .from('bill_master')
        .select('id, cover_id, bill_number')
        .inFilter('cover_id', coverIds)
        .eq('status', 'open');

    final billByCover = <String, Map<String, dynamic>>{
      for (final r in openBillRows)
        if (r['cover_id'] != null)
          r['cover_id'] as String: Map<String, dynamic>.from(r as Map),
    };

    final now = DateTime.now();
    final nowIso = now.toIso8601String();
    final ctx = await _tryLoadNumberingContext(companyId);
    final bizDate = ctx != null
        ? businessDateFor(now, cutoffTime: ctx.settings.businessDayCutoff)
        : now;
    final fy = financialYearFor(bizDate);
    final businessDateStr = formatBusinessDate(bizDate);

    final splitByCover = <String, SplitPayment>{};
    if (split != null && !printOnly) {
      final shares = [for (final g in groups) ...g.coverShares];
      final parts = split.allocate([for (final s in shares) s.total]);
      for (var i = 0; i < shares.length; i++) {
        splitByCover[shares[i].cover.cover.id] = parts[i];
      }
    }
    final splitRefByBill = <String, String>{};
    final updates = <Map<String, dynamic>>[];
    final billCovers = <Map<String, dynamic>>[];
    final affectedBillIds = <String>[];
    String? displayBillNumber;

    for (final group in groups) {
      // Reuse an already-printed bill number in the group if one exists,
      // otherwise generate exactly ONE real bill number for this group.
      Map<String, dynamic>? numberedRow;
      for (final c in group.covers) {
        final row = billByCover[c.cover.id];
        if (row == null) {
          throw Exception('No open bill found for ${c.displayName}');
        }
        if (!isDraftBillNumber(row['bill_number']?.toString())) {
          numberedRow = row;
          break;
        }
      }
      final firstRow = billByCover[group.covers.first.cover.id]!;
      final String primaryBillNo;
      final String primaryBillId;
      if (numberedRow != null) {
        primaryBillNo = (numberedRow['bill_number'] as String).trim();
        primaryBillId = numberedRow['id'] as String;
      } else {
        final meta = await _generateBillNumberMeta(companyId);
        primaryBillNo = meta.billNumber;
        primaryBillId = firstRow['id'] as String;
      }
      displayBillNumber ??= primaryBillNo;
      final settlementNo = group.isCombined && primaryBillNo.isNotEmpty
          ? primaryBillNo
          : null;

      for (final share in group.coverShares) {
        final row = billByCover[share.cover.cover.id];
        if (row == null) {
          throw Exception('No open bill found for ${share.cover.displayName}');
        }
        final billId = row['id'] as String;
        affectedBillIds.add(billId);
        final part = splitByCover[share.cover.cover.id];
        if (part != null) splitRefByBill[billId] = part.toRef();
        final isPrimary = billId == primaryBillId;
        final existingNo = row['bill_number']?.toString();
        final assignedBillNo = isPrimary
            ? primaryBillNo
            : (isDraftBillNumber(existingNo)
                ? draftBillNumber(billId, combined: true)
                : existingNo!);

        updates.add({
          'id': billId,
          'bill_number': assignedBillNo,
          if (!printOnly) 'status': 'paid',
          if (!printOnly) 'payment_mode': paymentMode.toLowerCase(),
          if (!printOnly) 'billed_by': billedBy,
          if (!printOnly) 'bill_date': nowIso,
          'subtotal': share.subtotal,
          'discount_type': discountKind.wire,
          'discount_amount': share.discountAmount,
          'discount_value': discountValue,
          'net_sales': share.netSales,
          'taxable_amount': share.taxableAmount,
          'cgst_amount': share.cgst,
          'sgst_amount': share.sgst,
          'round_off': share.roundOff,
          'total_amount': share.total,
          'is_printed': true,
          'printed_at': nowIso,
          'table_id': tableId,
          'table_name': tableName,
          'pax': group.isCombined ? group.pax : share.cover.cover.pax,
          'cover_count': group.isCombined ? group.covers.length : 1,
          'settlement_no': ?settlementNo,
          'waiter_id': ?waiterId,
          'waiter_name': ?waiterName,
          'fy': fy,
          'business_date': businessDateStr,
        });

        if (!printOnly && group.isCombined) {
          billCovers.add({
            'bill_id': primaryBillId,
            'cover_id': share.cover.cover.id,
            'cover_number': share.cover.cover.coverNumber,
            'pax': share.cover.cover.pax < 1 ? 1 : share.cover.cover.pax,
            'cover_subtotal': share.subtotal,
          });
        }
      }
    }

    // One transaction: every cover's bill, the combined-bill links, the cover
    // status and closing the table session succeed or fail together.
    try {
      await client.rpc(
        'apply_bill_settlement',
        params: {
          'p_session_id': sessionId,
          'p_updates': updates,
          'p_bill_covers': billCovers,
          'p_cover_ids': printOnly ? <String>[] : coverIds,
          'p_print_only': printOnly,
        },
      );
    } on PostgrestException catch (e) {
      if (_isMissingFunctionError(e)) {
        throw _needsSql('Step 5: apply_bill_settlement');
      }
      rethrow;
    }

    // apply_bill_settlement doesn't write payment_ref. The bills are already
    // paid here, so a failure must not be reported as a failed settlement.
    try {
      for (final e in splitRefByBill.entries) {
        await client
            .from('bill_master')
            .update({'payment_ref': e.value})
            .eq('id', e.key);
      }
    } catch (e) {
      debugPrint('Saving the Multi payment breakdown failed: $e');
    }

    return (billNumber: displayBillNumber ?? '', billIds: affectedBillIds);
  }

  /// Marks a bill as reprinted (increments `print_count` and stamps `printed_at`)
  /// with safe fallback if extended columns aren't created yet.
  static Future<void> reprintBill(String billId) async {
    int prevPrints = 0;
    try {
      final row = await client
          .from('bill_master')
          .select('print_count')
          .eq('id', billId)
          .maybeSingle();
      prevPrints = (row?['print_count'] as num?)?.toInt() ?? 0;
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
    }

    await _updateBillMasterRow(billId, {
      'is_printed': true,
      'printed_at': DateTime.now().toIso8601String(),
      'print_count': prevPrints + 1,
    });
  }

  static Future<List<Map<String, dynamic>>> getActiveKots(
    String companyId,
  ) async {
    // Show pending/in_progress always; include done KOTs from today only
    final todayStart = DateTime.now().toUtc().copyWith(
      hour: 0, minute: 0, second: 0, millisecond: 0, microsecond: 0,
    );
    List<dynamic> res;
    try {
      res = await client
          .from('kot_master')
          .select(
            '*, table_session(id, table_id, merged_table_ids, table_master(table_number)), '
            'kot_item(*, bill_item(item_name_snapshot))',
          )
          .eq('company_id', companyId)
          .neq('status', 'cancelled')
          .gte('created_at', todayStart.toIso8601String())
          .order('created_at');
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      res = await client
          .from('kot_master')
          .select(
            '*, table_session(table_master(table_number)), '
            'kot_item(*, bill_item(item_name_snapshot))',
          )
          .eq('company_id', companyId)
          .neq('status', 'cancelled')
          .gte('created_at', todayStart.toIso8601String())
          .order('created_at');
    }
    return _attachMergedSessionLabels(companyId, List<Map<String, dynamic>>.from(res));
  }

  static Future<void> updateKotStatus(String kotId, String status) async {
    await client.from('kot_master').update({'status': status}).eq('id', kotId);
  }

  /// Stamps `seen_at` the first time a kitchen screen acknowledges a ticket.
  /// Best effort: before the Step 5 SQL the column doesn't exist, and a
  /// missed stamp only means another screen may keep chiming.
  static Future<void> markKotSeen(String kotId) async {
    try {
      await client
          .from('kot_master')
          .update({'seen_at': DateTime.now().toUtc().toIso8601String()})
          .eq('id', kotId)
          .isFilter('seen_at', null);
    } on PostgrestException catch (e) {
      if (!_isMissingColumnError(e)) rethrow;
      _noteMissing(const ['seen_at']);
    }
  }

  static Future<void> updateKotItemStatus(
    String kotItemId,
    String status,
  ) async {
    await client.from('kot_item').update({'status': status}).eq('id', kotItemId);
  }

  // ─── UI SETTINGS ───────────────────────────────────────
  static Future<Map<String, dynamic>?> getCompanyUiSettings(
    String companyId,
  ) async {
    return await client
        .from('company_ui_settings')
        .select()
        .eq('company_id', companyId)
        .maybeSingle();
  }

  static Future<Map<String, dynamic>?> getUserUiPreference(
    String userId,
  ) async {
    return await client
        .from('user_preference')
        .select()
        .eq('user_id', userId)
        .maybeSingle();
  }

  static Future<void> setUserUiPreference(String userId, String theme) async {
    await client.from('user_preference').upsert({
      'user_id': userId,
      'ui_theme_type': theme,
    });
  }

  // ─── PRINT SETTINGS ───────────────────────────────────
  static Future<Map<String, dynamic>?> getPrintSettings(
    String companyId,
  ) async {
    return await client
        .from('company_print_config')
        .select()
        .eq('company_id', companyId)
        .maybeSingle();
  }

  // ─── INVENTORY: RAW MATERIAL ───────────────────────────
  /// Active raw materials for a company, ordered by name. Returns raw rows;
  /// callers map to [RawMaterial].
  static Future<List<Map<String, dynamic>>> getRawMaterials(
    String companyId,
  ) async {
    final res = await client
        .from('raw_material')
        .select()
        .eq('company_id', companyId)
        .eq('is_active', true)
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> upsertRawMaterial(Map<String, dynamic> data) async {
    try {
      await client.from('raw_material').upsert(data, onConflict: 'id');
    } on PostgrestException catch (e) {
      // Fall back to core columns if extended migration hasn't been applied yet.
      if (e.code == 'PGRST204' || e.code == '42703') {
        final core = <String, dynamic>{
          if (data.containsKey('id')) 'id': data['id'],
          'company_id': data['company_id'],
          'name': data['name'],
          'unit': data['unit'],
          'opening_stock': data['opening_stock'],
          'reorder_level': data['reorder_level'],
          'cost_per_unit': data['cost_per_unit'],
          'is_active': data['is_active'] ?? true,
        };
        await client.from('raw_material').upsert(core, onConflict: 'id');
      } else {
        rethrow;
      }
    }
  }

  /// Soft delete — keeps the row (and any recipe history) but hides it from
  /// the active list.
  static Future<void> deleteRawMaterial(String id) async {
    await client.from('raw_material').update({'is_active': false}).eq('id', id);
  }

  // ─── INVENTORY: RECIPE ─────────────────────────────────
  static Future<List<Map<String, dynamic>>> getRecipeForVariant(
    String itemVariantId,
  ) async {
    final res = await client
        .from('variant_recipe')
        .select()
        .eq('item_variant_id', itemVariantId);
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<List<Map<String, dynamic>>> getAllRecipesForCompany(
    String companyId, {
    List<String> variantIds = const [],
  }) async {
    if (variantIds.isEmpty) return [];
    final res = await client
        .from('variant_recipe')
        .select()
        .inFilter('item_variant_id', variantIds);
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<void> upsertRecipeLine(Map<String, dynamic> data) async {
    await client.from('variant_recipe').upsert(data, onConflict: 'id');
  }

  static Future<void> deleteRecipeLine(String id) async {
    await client.from('variant_recipe').delete().eq('id', id);
  }

  /// Count how many recipe lines reference a raw material — used to warn before
  /// deactivating a material that is still part of recipes.
  static Future<int> countRecipeLinesUsingMaterial(String rawMaterialId) async {
    final res = await client
        .from('variant_recipe')
        .select('id')
        .eq('raw_material_id', rawMaterialId);
    return List<Map<String, dynamic>>.from(res).length;
  }

  // ─── INVENTORY: STOCK VIEWS ────────────────────────────
  static Future<List<Map<String, dynamic>>> getCurrentStock(
    String companyId,
  ) async {
    final res = await client
        .from('v_current_stock')
        .select()
        .eq('company_id', companyId)
        .order('name');
    return List<Map<String, dynamic>>.from(res);
  }

  static Future<List<Map<String, dynamic>>> getStockLedger(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? rawMaterialId,
    int limit = 250,
  }) async {
    var query = client
        .from('stock_ledger')
        .select()
        .eq('company_id', companyId);
    if (rawMaterialId != null) {
      query = query.eq('raw_material_id', rawMaterialId);
    }
    if (from != null) {
      query = query.gte('created_at', from.toUtc().toIso8601String());
    }
    if (to != null) {
      query = query.lte('created_at', to.toUtc().toIso8601String());
    }
    final res = await query.order('created_at', ascending: false).limit(limit);
    return List<Map<String, dynamic>>.from(res);
  }

  /// Per-staff, per-material consumption.
  ///
  /// Without a date range we read the all-time `v_staff_consumption` view
  /// directly. With a range we aggregate `stock_ledger` consumed rows in Dart
  /// (the Supabase client can't GROUP BY), resolving material + staff names
  /// from lookup maps so we don't depend on view/FK names. Returns rows shaped
  /// for [StaffConsumptionRow].
  static Future<List<Map<String, dynamic>>> getStaffConsumption(
    String companyId, {
    DateTime? from,
    DateTime? to,
    String? staffId,
  }) async {
    if (from == null && to == null) {
      final base = client
          .from('v_staff_consumption')
          .select()
          .eq('company_id', companyId);
      final res = await (staffId != null
          ? base.eq('staff_id', staffId)
          : base);
      return List<Map<String, dynamic>>.from(res);
    }

    // Date-filtered: pull consumed ledger rows in range.
    var query = client
        .from('stock_ledger')
        .select('staff_id, raw_material_id, qty')
        .eq('company_id', companyId)
        .eq('movement_type', 'consumed');
    if (from != null) {
      query = query.gte('created_at', from.toUtc().toIso8601String());
    }
    if (to != null) {
      query = query.lte('created_at', to.toUtc().toIso8601String());
    }
    if (staffId != null) {
      query = query.eq('staff_id', staffId);
    }
    final rows = List<Map<String, dynamic>>.from(await query);

    // Lookups for labelling (names + units).
    final materials = await client
        .from('raw_material')
        .select('id, name, unit')
        .eq('company_id', companyId);
    final matById = {
      for (final m in List<Map<String, dynamic>>.from(materials))
        m['id'] as String: m,
    };
    final users = await client
        .from('user_profiles')
        .select('id, user_name')
        .eq('company_id', companyId);
    final userById = {
      for (final u in List<Map<String, dynamic>>.from(users))
        u['id'] as String: u['user_name'] as String?,
    };

    // Aggregate by (staff, material). Consumed qty is stored negative, so the
    // consumed total is the negated sum.
    final grouped = <String, Map<String, dynamic>>{};
    for (final r in rows) {
      final sId = r['staff_id'] as String?;
      final mId = r['raw_material_id'] as String? ?? '';
      final key = '${sId ?? 'unknown'}|$mId';
      final qty = (r['qty'] as num?)?.toDouble() ?? 0;
      final mat = matById[mId];
      final agg = grouped.putIfAbsent(
        key,
        () => {
          'staff_id': sId,
          'staff_name': userById[sId],
          'raw_material_id': mId,
          'raw_material_name': mat?['name'] ?? '',
          'unit': mat?['unit'] ?? 'unit',
          'total_consumed': 0.0,
        },
      );
      agg['total_consumed'] = (agg['total_consumed'] as double) - qty;
    }
    return grouped.values.toList();
  }

  // ─── INVENTORY: STOCK ADJUSTMENT ───────────────────────
  /// Inserts a manual stock movement (day-end count, shift handover, etc.).
  /// Positive [qty] adds stock; negative records consumption / variance loss.
  static Future<void> submitStockAdjustment({
    required String companyId,
    required String rawMaterialId,
    required double qty,
    String movementType = 'adjustment',
    double? unitCost,
    String? note,
    String? shiftLabel,
    String? staffId,
  }) async {
    final payload = <String, dynamic>{
      'company_id': companyId,
      'raw_material_id': rawMaterialId,
      'movement_type': movementType,
      'qty': qty,
      if (unitCost != null) 'unit_cost': unitCost,
      'note': note,
      'shift_label': shiftLabel,
      'staff_id': staffId,
    };
    try {
      await client.from('stock_ledger').insert(payload);
    } on PostgrestException catch (e) {
      if ((e.code == 'PGRST204' || e.code == '42703') &&
          payload.containsKey('unit_cost')) {
        payload.remove('unit_cost');
        await client.from('stock_ledger').insert(payload);
      } else {
        rethrow;
      }
    }
  }
}
