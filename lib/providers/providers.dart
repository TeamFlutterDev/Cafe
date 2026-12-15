import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/access.dart';
import '../models/buffet_session.dart';
import '../models/models.dart';
import '../models/company_settings.dart';
import '../models/master_lists.dart';
import '../models/menu_timing.dart';
import '../models/session_item_closure.dart';
import '../models/waiter.dart';
import '../features/pos/models/pos_terminal_state.dart';
import '../core/backend/backend.dart';
import '../core/access/access_store.dart' show isRolesNotSetUp;
import '../core/constants/app_constants.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';

// ─── ROLES (RBAC) ────────────────────────────────────────
/// All roles for a company from `role_master`. Drives the role dropdown in
/// User Master and supplies defaults for the permission sync.
final rolesProvider = FutureProvider.family<List<AppRole>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getRoles(companyId);
  return res.map((e) => AppRole.fromJson(e)).toList();
});

// ─── AUTH STATE ──────────────────────────────────────────
final authStateProvider =
    NotifierProvider<AuthNotifier, AsyncValue<UserProfile?>>(AuthNotifier.new);

class AuthNotifier extends Notifier<AsyncValue<UserProfile?>> {
  static const _sessionKey = 'user_session';
  // The last_login this device recorded at sign-in. If the server's last_login
  // later differs, someone signed in elsewhere and this device is stale.
  static const _lastLoginKey = 'session_last_login';
  DateTime? _lastPermissionSyncAt;
  static const _permissionSyncInterval = Duration(minutes: 2);

  @override
  AsyncValue<UserProfile?> build() {
    // Attempt to load current user on start
    _loadInitialSession();
    return const AsyncValue.loading();
  }

  /// Refreshes what the signed-in user may do. If the server can't be asked,
  /// the last known access is kept (so being offline changes nothing). With
  /// none known, the role can't be told, so nothing is allowed until it can.
  Future<void> _syncPermissions(UserProfile profile) async {
    final notifier = ref.read(accessProvider.notifier);
    try {
      await notifier.set(await loadAccess(profile));
    } catch (_) {
      if (ref.read(accessProvider) == null) {
        await notifier.set(Access.unavailable);
      }
    }
  }

  Future<void> _loadInitialSession() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final sessionJson = prefs.getString(_sessionKey);
      if (sessionJson != null) {
        state = AsyncValue.data(UserProfile.fromJson(jsonDecode(sessionJson)));
      } else {
        state = const AsyncValue.data(null);
      }
    } catch (e, st) {
      state = AsyncValue.error(e, st);
    }
  }

  Future<void> signIn(String input, String password, {bool force = false}) async {
    state = const AsyncValue.loading();
    try {
      final profileJson = await Backend.signInWithUserMaster(
        input: input,
        password: password,
        forceLogin: force,
      );

      final profile = UserProfile.fromJson(profileJson);

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_sessionKey, jsonEncode(profileJson));
      await prefs.setString(
        _lastLoginKey,
        profileJson['last_login']?.toString() ?? '',
      );

      await ref.read(accessProvider.notifier).clear();
      await _syncPermissions(profile);
      _lastPermissionSyncAt = DateTime.now();
      state = AsyncValue.data(profile);
    } catch (e, st) {
      state = AsyncValue.error(e.toString(), st);
    }
  }

  Future<void> loadCurrentUser() async {
    // This is now handled by _loadInitialSession, but we can re-sync if needed
    await _loadInitialSession();
  }

  /// Signs the user out. [clearRemote] clears the DB is_login flag; pass false
  /// when another device has taken over the session (it now owns is_login, so
  /// we must not reset it and log that device out too).
  Future<void> signOut({bool clearRemote = true}) async {
    final currentUser = state.value;
    if (clearRemote && currentUser != null) {
      try {
        await Backend.setLoginStatus(
          currentUser.id,
          false,
        ).timeout(const Duration(seconds: 4));
      } catch (_) {}
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_sessionKey);
    await prefs.remove(_lastLoginKey);
    await ref.read(accessProvider.notifier).clear();
    try {
      await Backend.signOut().timeout(const Duration(seconds: 4));
    } catch (_) {}
    state = const AsyncValue.data(null);
  }

  /// Verifies the live session against the server. If the account was
  /// deactivated, force-logged-out, or signed in on another device, this signs
  /// out locally and publishes a reason via [sessionKickProvider] so the login
  /// screen can show a toast. Network errors are ignored (no false kicks).
  Future<void> validateSession() async {
    final user = state.value;
    if (user == null) return;

    Map<String, dynamic>? status;
    try {
      status = await Backend.getUserSessionStatus(
        user.id,
      ).timeout(const Duration(seconds: 8));
    } catch (_) {
      return; // offline / transient — don't kick the user out
    }
    if (status == null) return;

    final active = status['user_active'] as bool? ?? true;
    final isLogin = status['is_login'] as bool? ?? true;
    final serverLast = status['last_login']?.toString();

    final prefs = await SharedPreferences.getInstance();
    final localLast = prefs.getString(_lastLoginKey);

    String? reason;
    bool clearRemote = true;
    if (!active) {
      reason = 'Your account is inactive. Contact your administrator.';
    } else if (serverLast != null &&
        localLast != null &&
        localLast.isNotEmpty &&
        !_sameInstant(serverLast, localLast)) {
      // A newer login exists elsewhere — that device owns the session now.
      // Compare as instants, not raw strings: this device records Dart's ISO
      // form ("…Z") at sign-in while the server re-reads PostgREST's form
      // ("…+00:00"), which represent the same moment in different text.
      reason = 'You have been logged in on another device.';
      clearRemote = false;
    } else if (!isLogin) {
      reason = 'Your session has ended. Please sign in again.';
    }

    if (reason != null) {
      await signOut(clearRemote: clearRemote);
      ref.read(sessionKickProvider.notifier).set(reason);
    } else {
      // Role or access changes made by an admin apply without a new sign-in,
      // throttled so we don't re-fetch roles + overrides every 20 seconds.
      final now = DateTime.now();
      // Someone without a readable role can do nothing, so keep trying.
      if (_lastPermissionSyncAt == null ||
          (ref.read(accessProvider)?.roleMissing ?? true) ||
          now.difference(_lastPermissionSyncAt!) >= _permissionSyncInterval) {
        _lastPermissionSyncAt = now;
        await _syncPermissions(user);
      }
    }
  }

  /// True when two timestamp strings refer to the same moment, tolerating
  /// representation differences (e.g. "…Z" vs "…+00:00", trimmed fractional
  /// zeros, or MySQL DATETIME(3) millisecond truncation vs Dart microseconds).
  /// Falls back to exact string equality if either fails to parse.
  @visibleForTesting
  static bool sameInstant(String a, String b) => _sameInstant(a, b);

  static bool _sameInstant(String a, String b) {
    final da = DateTime.tryParse(a);
    final db = DateTime.tryParse(b);
    if (da == null || db == null) return a == b;
    return da.toUtc().difference(db.toUtc()).abs() <=
        const Duration(milliseconds: 2);
  }
}

// ─── SESSION KICK MESSAGE ────────────────────────────────
// Set when the session guard logs the user out (inactive / another device).
// The login screen shows it as a toast then clears it.
final sessionKickProvider =
    NotifierProvider<SessionKickNotifier, String?>(SessionKickNotifier.new);

class SessionKickNotifier extends Notifier<String?> {
  @override
  String? build() => null;
  void set(String? message) => state = message;
  void clear() => state = null;
}

// ─── CURRENT USER ACCESS ─────────────────────────────────
/// Loads [user]'s access from their role and own settings. Before the roles SQL
/// is run, everyone gets the built-in access of their role.
Future<Access> loadAccess(UserProfile user) async {
  if (user.isAdmin) return Access.admin;
  if (user.isOwner) return const Access({});
  try {
    final roles = await Backend.getAccessRoles(
      user.companyId,
    ).timeout(const Duration(seconds: 12));
    final row = await Backend.getUserAccess(
      user.id,
    ).timeout(const Duration(seconds: 12));
    return resolveAccess(
      userRole: user.role,
      roleKey: row?['role_key'] as String?,
      overrides: levelsFrom(row?['overrides']),
      roles: roles.map(AccessRole.fromRow),
    );
  } catch (e) {
    if (isRolesNotSetUp(e)) {
      return resolveAccess(userRole: user.role);
    }
    rethrow;
  }
}

// Cached to SharedPreferences so screen gating is instant and works offline.
final accessProvider = NotifierProvider<AccessNotifier, Access?>(
  AccessNotifier.new,
);

/// What the signed-in user may do right now.
final currentAccessProvider = Provider<Access>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return const Access({});
  if (user.isAdmin) return Access.admin;
  // Null only until the saved access is read. The stored role is not used in
  // the meantime: it may be a custom role's placeholder.
  return ref.watch(accessProvider) ?? const Access({});
});

class AccessNotifier extends Notifier<Access?> {
  // The older permission cache used the same key; startup code also reads it.
  static const _key = 'user_permissions';

  @override
  Access? build() {
    _load();
    return null;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    if (!ref.mounted || state != null) return;
    state = _fromCache(prefs.getString(_key)) ?? Access.unavailable;
  }

  static Access? _fromCache(String? stored) {
    if (stored == null) return null;
    try {
      final json = jsonDecode(stored) as Map<String, dynamic>;
      // An old-format cache has no `levels`; ignore it.
      return json['levels'] == null ? null : Access.fromJson(json);
    } catch (_) {
      return null;
    }
  }

  Future<void> set(Access access) async {
    state = access;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, jsonEncode(access.toJson()));
  }

  Future<void> clear() async {
    state = null;
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_key);
  }
}

// ─── COMPANY ─────────────────────────────────────────────
final companyProvider = FutureProvider.family<Company?, String>((
  ref,
  companyId,
) async {
  final json = await Backend.getCompany(
    companyId,
  ).timeout(const Duration(seconds: 20));
  return json != null ? Company.fromJson(json) : null;
});

// ─── COMPANY SETTINGS ────────────────────────────────────
final companySettingsProvider = FutureProvider.family<CompanySettings, String>((
  ref,
  companyId,
) async {
  final company = await ref.watch(companyProvider(companyId).future);
  try {
    final row = await Backend.getCompanySettings(
      companyId,
    ).timeout(const Duration(seconds: 20));
    if (row == null) {
      return CompanySettings.defaultsFor(
        companyId,
        companyCode: company?.companyCode,
        hasGst: company?.hasGst ?? true,
      );
    }
    return CompanySettings.fromJson(
      row,
      fallbackCompanyCode: company?.companyCode,
      fallbackHasGst: company?.hasGst ?? true,
    );
  } catch (e) {
    if (isMissingTableError(e)) {
      return CompanySettings.defaultsFor(
        companyId,
        companyCode: company?.companyCode,
        hasGst: company?.hasGst ?? true,
      );
    }
    rethrow;
  }
});

// ─── ITEM GROUPS ─────────────────────────────────────────
final itemCategoriesProvider = FutureProvider.family<List<ItemCategory>, String>(
  (ref, companyId) async {
    try {
      final rows = await Backend.getItemCategories(
        companyId,
      ).timeout(const Duration(seconds: 20));
      return sortedCategories(rows.map(ItemCategory.fromJson));
    } on Exception catch (e) {
      if (isMissingTableError(e)) return const [];
      rethrow;
    }
  },
);

final itemGroupsProvider = FutureProvider.family<List<Item>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getItemGroups(
    companyId,
  ).timeout(const Duration(seconds: 20));
  return res.map((e) => Item.fromJson(e)).toList();
});

// ─── ALL ITEMS (derived from itemGroupsProvider) ─────────
// Shares the single catalog fetch from [itemGroupsProvider] so POS, Tables,
// Bills, Inventory and Voice AI never download the 400+ item catalog twice.
final allItemsProvider = FutureProvider.family<List<Item>, String>((
  ref,
  companyId,
) async {
  final groups = await ref.watch(itemGroupsProvider(companyId).future);
  final sorted = [...groups]
    ..sort((a, b) => a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase()));
  return sorted;
});

// ─── MENU TIMINGS (Morning / Afternoon / Night) ──────────
/// Timings and which item groups belong to them. Empty (= no filtering, no
/// chip) until the Step 6 SQL is run and a timing is added.
final menuTimingProvider = FutureProvider.family<MenuTimingData, String>((
  ref,
  companyId,
) async {
  try {
    final results = await Future.wait([
      Backend.getMenuSessions(companyId),
      Backend.getItemMenuSessions(companyId),
    ]).timeout(const Duration(seconds: 20));
    final links = <String, Set<String>>{};
    for (final r in results[1]) {
      (links[r['item_id'] as String] ??= {}).add(r['menu_session_id'] as String);
    }
    return MenuTimingData(
      sessions: results[0].map(MenuSession.fromJson),
      itemSessions: links,
    );
  } on Exception catch (e) {
    if (isMissingTableError(e)) return MenuTimingData.empty;
    rethrow;
  }
});

/// The menu the cashier switched to by hand ("show the Night menu"); null =
/// follow the clock.
final menuTimingPickProvider =
    NotifierProvider<MenuTimingPickNotifier, String?>(
      MenuTimingPickNotifier.new,
    );

class MenuTimingPickNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void pick(String? sessionId) => state = sessionId;
}

/// Current time, refreshed every 30 seconds so the running timing (and the
/// POS grid) changes by itself when a timing starts or ends.
final menuClockProvider = StreamProvider<DateTime>((ref) async* {
  yield DateTime.now();
  yield* Stream.periodic(const Duration(seconds: 30), (_) => DateTime.now());
});

// ─── SESSION-WISE ITEM CLOSURES ──────────────────────────
/// Items closed by Cash Counter / managers for a specific session today.
final sessionItemClosuresProvider =
    FutureProvider.family<List<SessionItemClosure>, String>((
      ref,
      companyId,
    ) async {
      try {
        final rows = await Backend.getSessionItemClosures(
          companyId,
        ).timeout(const Duration(seconds: 20));
        return rows.map(SessionItemClosure.fromJson).toList();
      } on Exception catch (e) {
        if (isMissingTableError(e)) return const [];
        rethrow;
      } on NoSuchMethodError {
        return const [];
      }
    });

// ─── BUFFET MASTER SESSIONS ──────────────────────────────
final buffetSessionsProvider =
    FutureProvider.family<List<BuffetSession>, String>((ref, companyId) async {
      try {
        final rows = await Backend.getBuffetSessions(
          companyId,
        ).timeout(const Duration(seconds: 20));
        return rows.map(BuffetSession.fromJson).toList();
      } on Exception catch (e) {
        if (isMissingTableError(e)) return const [];
        rethrow;
      }
    });

// ─── SELECTED POS ITEM GROUP (session memory) ────────────
// Remembers which Item Group is selected in the POS for the session so the
// grid does not reset when the widget rebuilds.
final selectedPosGroupProvider =
    NotifierProvider<SelectedPosGroupNotifier, String?>(
      SelectedPosGroupNotifier.new,
    );

class SelectedPosGroupNotifier extends Notifier<String?> {
  @override
  String? build() => null;

  void select(String? groupId) => state = groupId;
}

// ─── POS GRID DENSITY (device preference) ────────────────
// Remembers the user's Photo / Dense / Text choice across module switches
// and app restarts so switching away from the POS terminal never resets it.
final posGridDensityProvider =
    NotifierProvider<PosGridDensityNotifier, PosGridDensity>(
      PosGridDensityNotifier.new,
    );

class PosGridDensityNotifier extends Notifier<PosGridDensity> {
  static const _key = 'pos_grid_density';
  bool _changedLocally = false;

  @override
  PosGridDensity build() {
    _load();
    return PosGridDensity.photo;
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key);
    if (!ref.mounted || _changedLocally || raw == null) return;
    final parsed = PosGridDensity.values
        .where((e) => e.name == raw)
        .firstOrNull;
    if (parsed != null && parsed != state) {
      state = parsed;
    }
  }

  Future<void> setDensity(PosGridDensity density) async {
    _changedLocally = true;
    state = density;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, density.name);
  }
}

// ─── VARIANTS BY GROUP (lazy, POS-sellable only) ─────────
// Lazy-loads the active+available selling items for a single group. Groups
// already embed their variants via [itemGroupsProvider]; this is the
// pagination-ready entry point for very large menus where embedding is
// undesirable.
final variantsByGroupProvider =
    FutureProvider.family<List<ItemVariant>, String>((ref, itemId) async {
  final res = await Backend.getVariantsByGroup(
    itemId,
    onlySellable: true,
  ).timeout(const Duration(seconds: 20));
  return res.map((e) => ItemVariant.fromJson(e)).toList();
});

// ─── TABLES ──────────────────────────────────────────────
final tablesProvider = FutureProvider.family<List<CafeTable>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getTables(
    companyId,
  ).timeout(const Duration(seconds: 20));
  return res.map((e) => CafeTable.fromJson(e)).toList()
    ..sort(compareCafeTablesBySectionAndOrder);
});

// ─── COMPANY USERS ───────────────────────────────────────
// Staff of a company, used by the Stock module (staff filters, shift handover).
final companyUsersProvider = FutureProvider.family<List<UserProfile>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getUsersForCompany(
    companyId,
  ).timeout(const Duration(seconds: 20));
  return res.map((e) => UserProfile.fromJson(e)).toList();
});

/// Active users marked as waiters (or with role `waiter`), in consistent order.
final companyWaitersProvider =
    Provider.family<AsyncValue<List<UserProfile>>, String>((ref, companyId) {
      return ref
          .watch(companyUsersProvider(companyId))
          .whenData(activeWaitersFrom);
    });

// ─── CART ────────────────────────────────────────────────
final cartProvider =
    NotifierProvider.family<CartNotifier, List<CartItem>, String?>(
      CartNotifier.new,
    );

class CartNotifier extends Notifier<List<CartItem>> {
  final String? tableId;
  CartNotifier(this.tableId);

  @override
  List<CartItem> build() => [];

  void addItem(Item item, [ItemVariant? variant]) {
    final existingIndex = state.indexWhere(
      (ci) => ci.item.id == item.id && ci.variant?.id == variant?.id,
    );
    if (existingIndex >= 0) {
      state = [
        for (int i = 0; i < state.length; i++)
          if (i == existingIndex)
            state[i].copyWith(qty: state[i].qty + 1)
          else
            state[i],
      ];
    } else {
      state = [...state, CartItem(item: item, variant: variant)];
    }
  }

  /// Adds or updates a buffet session line from a tiered [selection] or flat [guests].
  void setBuffetSelection(BuffetCoverSelection selection) {
    final bd = selection.breakdown;
    if (bd.totalCovers <= 0) {
      state = state
          .where((ci) => ci.buffetSessionId != selection.session.id)
          .toList();
      return;
    }
    final entry = selection.toCartItem();
    final idx = state.indexWhere(
      (ci) => ci.buffetSessionId == selection.session.id,
    );
    if (idx >= 0) {
      state = [
        for (int i = 0; i < state.length; i++)
          if (i == idx)
            entry.copyWith(notes: state[i].notes)
          else
            state[i],
      ];
    } else {
      state = [entry, ...state];
    }
  }

  /// Adds or updates a buffet session line with flat [guests] adults or mixed Veg/Non-Veg.
  void setBuffetSession(
    BuffetSession session,
    int guests, {
    int children = 0,
    int nonVegAdults = 0,
    int nonVegChildren = 0,
    int infants = 0,
    int comp = 0,
    String? compReason,
    DateTime? now,
    bool? isWeekend,
  }) {
    final total = guests + children + nonVegAdults + nonVegChildren + infants;
    final safeGuests = total <= 0 && session.allowsVeg ? 1 : guests;
    final safeNv =
        total <= 0 && !session.allowsVeg ? 1 : nonVegAdults;
    setBuffetSelection(
      BuffetCoverSelection(
        session: session,
        adults: safeGuests,
        children: children,
        nonVegAdults: safeNv,
        nonVegChildren: nonVegChildren,
        infants: infants,
        comp: comp,
        compReason: compReason,
        isWeekend: isWeekend ?? BuffetSession.isWeekendDate(now ?? DateTime.now()),
      ),
    );
  }

  /// Adjusts one cover tier on an existing buffet line inside the cart and
  /// removes it when total covers drop to 0.
  void adjustBuffetCovers(
    String sessionId, {
    int? adults,
    int? children,
    int? nonVegAdults,
    int? nonVegChildren,
    int? infants,
    int? comp,
    String? compReason,
  }) {
    final idx = state.indexWhere((ci) => ci.buffetSessionId == sessionId);
    if (idx < 0) return;
    final ci = state[idx];
    final sel = ci.buffetSelection;
    if (sel == null) return;
    final nextAdults = (adults ?? sel.adults).clamp(0, 99);
    final nextChildren = (children ?? sel.children).clamp(0, 99);
    final nextNvAdults = (nonVegAdults ?? sel.nonVegAdults).clamp(0, 99);
    final nextNvChildren = (nonVegChildren ?? sel.nonVegChildren).clamp(0, 99);
    final nextInfants = sel.session.kidsUnder5Free
        ? (infants ?? sel.infants).clamp(0, 99)
        : 0;
    final nextComp = (comp ?? sel.comp).clamp(0, nextAdults + nextNvAdults);
    if (nextAdults + nextChildren + nextNvAdults + nextNvChildren + nextInfants <=
        0) {
      removeItem(ci.item.id, ci.variant?.id);
      return;
    }
    final nextSel = sel.copyWith(
      adults: nextAdults,
      children: nextChildren,
      nonVegAdults: nextNvAdults,
      nonVegChildren: nextNvChildren,
      infants: nextInfants,
      comp: nextComp,
      compReason: compReason ?? sel.compReason,
    );
    state = [
      for (int i = 0; i < state.length; i++)
        if (i == idx)
          nextSel.toCartItem(notes: ci.notes)
        else
          state[i],
    ];
  }

  void removeItem(String itemId, [String? variantId]) {
    state = state
        .where((ci) => !(ci.item.id == itemId && ci.variant?.id == variantId))
        .toList();
  }

  BuffetCoverSelection _stepPrimaryAdultTier(
    BuffetCoverSelection sel,
    int nextQty,
  ) {
    final useNonVeg =
        sel.session.normalizedDietMode == BuffetDietModes.nonVeg ||
        (sel.adults == 0 && sel.nonVegAdults > 0);
    return useNonVeg
        ? sel.copyWith(nonVegAdults: nextQty.clamp(0, 99))
        : sel.copyWith(adults: nextQty.clamp(0, 99));
  }

  void updateQty(String itemId, int qty, [String? variantId]) {
    if (qty <= 0) {
      final ci = state
          .where((c) => c.item.id == itemId && c.variant?.id == variantId)
          .firstOrNull;
      if (ci?.buffetSelection != null) {
        final sel = ci!.buffetSelection!;
        final useNonVeg =
            sel.session.normalizedDietMode == BuffetDietModes.nonVeg ||
            (sel.adults == 0 && sel.nonVegAdults > 0);
        adjustBuffetCovers(
          sel.session.id,
          adults: useNonVeg ? null : 0,
          nonVegAdults: useNonVeg ? 0 : null,
        );
        return;
      }
      removeItem(itemId, variantId);
      return;
    }
    state = [
      for (final ci in state)
        if (ci.item.id == itemId && ci.variant?.id == variantId)
          (ci.buffetSelection != null
              ? _stepPrimaryAdultTier(ci.buffetSelection!, qty).toCartItem(
                  notes: ci.notes,
                )
              : ci.copyWith(qty: qty))
        else
          ci,
    ];
  }

  void incrementQty(String itemId, [String? variantId]) {
    state = [
      for (final ci in state)
        if (ci.item.id == itemId && ci.variant?.id == variantId)
          (ci.buffetSelection != null
              ? _stepPrimaryAdultTier(
                  ci.buffetSelection!,
                  (ci.buffetSelection!.session.normalizedDietMode ==
                              BuffetDietModes.nonVeg ||
                          (ci.buffetSelection!.adults == 0 &&
                              ci.buffetSelection!.nonVegAdults > 0)
                      ? ci.buffetSelection!.nonVegAdults + 1
                      : ci.buffetSelection!.adults + 1),
                ).toCartItem(notes: ci.notes)
              : ci.copyWith(qty: ci.qty + 1))
        else
          ci,
    ];
  }

  void decrementQty(String itemId, [String? variantId]) {
    final ci = state.firstWhere(
      (c) => c.item.id == itemId && c.variant?.id == variantId,
    );
    if (ci.buffetSelection != null) {
      final sel = ci.buffetSelection!;
      final useNonVeg =
          sel.session.normalizedDietMode == BuffetDietModes.nonVeg ||
          (sel.adults == 0 && sel.nonVegAdults > 0);
      adjustBuffetCovers(
        sel.session.id,
        adults: useNonVeg ? null : sel.adults - 1,
        nonVegAdults: useNonVeg ? sel.nonVegAdults - 1 : null,
      );
      return;
    }
    if (ci.qty <= 1) {
      removeItem(itemId, variantId);
    } else {
      updateQty(itemId, ci.qty - 1, variantId);
    }
  }

  void clear() {
    state = [];
  }

  void updateNotes(String itemId, String? notes, [String? variantId]) {
    final trimmed = notes?.trim();
    state = [
      for (final ci in state)
        if (ci.item.id == itemId && ci.variant?.id == variantId)
          ci.copyWith(
            notes: (trimmed == null || trimmed.isEmpty) ? null : trimmed,
            clearNotes: trimmed == null || trimmed.isEmpty,
          )
        else
          ci,
    ];
  }

  void replaceAll(List<CartItem> items) {
    state = [for (final ci in items) ci.copyWith()];
  }

  double get subtotal => state.fold(0, (sum, ci) => sum + ci.total);
}

// ─── HELD QUICK ORDERS & TOKEN COUNTER ───────────────────
final heldOrdersProvider =
    NotifierProvider<HeldOrdersNotifier, List<HeldPosOrder>>(
      HeldOrdersNotifier.new,
    );

class HeldOrdersNotifier extends Notifier<List<HeldPosOrder>> {
  @override
  List<HeldPosOrder> build() => const [];

  void add(HeldPosOrder order) => state = [order, ...state];

  void remove(String id) =>
      state = state.where((o) => o.id != id).toList();
}

final quickOrderTokenProvider =
    NotifierProvider<QuickOrderTokenNotifier, int>(
      QuickOrderTokenNotifier.new,
    );

class QuickOrderTokenNotifier extends Notifier<int> {
  @override
  int build() => 101;

  int consumeNext() {
    final current = state;
    state = current + 1;
    return current;
  }
}

// ─── SELECTED UI THEME ───────────────────────────────────
final selectedUiThemeProvider =
    NotifierProvider<SelectedUiThemeNotifier, String>(
      SelectedUiThemeNotifier.new,
    );

class SelectedUiThemeNotifier extends Notifier<String> {
  @override
  String build() => AppConstants.uiModern;

  void setTheme(String theme) => state = theme;
}

// ─── DARK MODE TOGGLE ────────────────────────────────────
final isDarkModeProvider = NotifierProvider<IsDarkModeNotifier, bool>(
  IsDarkModeNotifier.new,
);

class IsDarkModeNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void toggle() => state = !state;
  void set(bool value) => state = value;
}

// ─── DISCOUNT ────────────────────────────────────────────
final discountProvider = NotifierProvider<DiscountNotifier, double>(
  DiscountNotifier.new,
);

class DiscountNotifier extends Notifier<double> {
  @override
  double build() => 0;

  void setDiscount(double value) => state = value;
  void reset() => state = 0;
}

// ─── SELECTED TABLE ──────────────────────────────────────
final selectedTableProvider =
    NotifierProvider<SelectedTableNotifier, CafeTable?>(
      SelectedTableNotifier.new,
    );

class SelectedTableNotifier extends Notifier<CafeTable?> {
  @override
  CafeTable? build() => null;

  void select(CafeTable? table) => state = table;
}

// ─── ACTIVE KOTS ─────────────────────────────────────────
final activeKotsProvider = FutureProvider.family<List<KotMaster>, String>((
  ref,
  companyId,
) async {
  final res = await Backend.getActiveKots(
    companyId,
  ).timeout(const Duration(seconds: 20));
  return res.map((e) => KotMaster.fromJson(e)).toList();
});

// ─── BILLS ───────────────────────────────────────────────
final billsProvider = FutureProvider.family<List<Bill>, String>((
  ref,
  companyId,
) async {
  // Bounded window: an unfiltered call returns up to 5,000 bills with items.
  final res = await Backend.getBills(
    companyId,
    startDate: DateTime.now().subtract(const Duration(days: 30)),
    endDate: DateTime.now(),
  ).timeout(const Duration(seconds: 25));
  return res.map((e) => Bill.fromJson(e)).toList();
});
