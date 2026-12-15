import 'dart:convert';

import 'buffet_session.dart';
import 'split_payment.dart';

/// Shown when someone tries to split a merged order after a KOT was sent.
const kMergedSplitLockedMessage =
    'KOT already sent — merged tables can\'t be split. Settle the bill first.';

/// Parses `table_session.merged_table_ids` from a JSON string, List, or null.
List<String> parseMergedTableIds(dynamic raw) {
  if (raw == null) return const [];
  if (raw is List) {
    return [
      for (final e in raw)
        if (e != null && e.toString().trim().isNotEmpty) e.toString().trim(),
    ];
  }
  if (raw is String) {
    final s = raw.trim();
    if (s.isEmpty) return const [];
    if (s.startsWith('[')) {
      try {
        final decoded = jsonDecode(s);
        if (decoded is List) {
          return [
            for (final e in decoded)
              if (e != null && e.toString().trim().isNotEmpty)
                e.toString().trim(),
          ];
        }
      } catch (_) {}
    }
    return [
      for (final part in s.split(','))
        if (part.trim().isNotEmpty) part.trim(),
    ];
  }
  return const [];
}

/// Encodes a merged table ID list for `table_session.merged_table_ids`
/// (`null` when 0 or 1 table so unmerged sessions store no extra payload).
String? encodeMergedTableIds(Iterable<String> ids) {
  final unique = <String>[];
  for (final id in ids) {
    final trimmed = id.trim();
    if (trimmed.isNotEmpty && !unique.contains(trimmed)) unique.add(trimmed);
  }
  return unique.length > 1 ? jsonEncode(unique) : null;
}

/// Enriches raw `table_master` rows with occupancy, merge-group metadata,
/// open bill totals, active covers/pax, and waiter info from [openSessions].
List<Map<String, dynamic>> buildEnrichedTableRows({
  required List<Map<String, dynamic>> tables,
  required List<Map<String, dynamic>> openSessions,
  required Map<String, double> totals,
  required Map<String, int> openBills,
  required Map<String, int> printed,
  required Map<String, int> covers,
  required Map<String, int> paxTotals,
  String? Function(Map<String, dynamic> session)? resolveOpenedSince,
  Set<String> buffetSessions = const {},
}) {
  final tableById = {
    for (final t in tables)
      if (t['id'] is String) t['id'] as String: t,
  };
  final byTable = <String, ({
    Map<String, dynamic> session,
    List<String> groupIds,
    List<String> groupNames,
    int groupCap,
  })>{};
  for (final s in openSessions) {
    final hostId = s['table_id'] as String?;
    if (hostId == null || hostId.isEmpty) continue;
    final raw = parseMergedTableIds(s['merged_table_ids']);
    final groupIds = raw.length > 1
        ? [if (!raw.contains(hostId)) hostId, ...raw]
        : [hostId];
    final groupNames = [
      for (final id in groupIds)
        if (tableById[id]?['table_number'] case final String n) n,
    ];
    final groupCap = groupIds.fold<int>(
      0,
      (sum, id) =>
          sum + ((tableById[id]?['seating_capacity'] as num?)?.toInt() ?? 0),
    );
    final info = (
      session: s,
      groupIds: groupIds,
      groupNames: groupNames,
      groupCap: groupCap,
    );
    for (final id in groupIds) {
      byTable.putIfAbsent(id, () => info);
    }
  }

  return [
    for (final t in tables)
      () {
        final info = byTable[t['id']];
        final s = info?.session;
        final sid = s?['id'] as String?;
        final open = sid == null ? 0 : (openBills[sid] ?? 0);
        final isMerged = info != null && info.groupIds.length > 1;
        return {
          ...t,
          'is_occupied': sid != null,
          'active_session_id': sid,
          'occupied_since': s == null
              ? null
              : (resolveOpenedSince != null
                    ? resolveOpenedSince(s)
                    : s['opened_at']),
          'active_order_total': sid == null ? 0.0 : (totals[sid] ?? 0.0),
          'active_cover_count': sid == null ? 0 : (covers[sid] ?? 0),
          'active_pax': sid == null ? 0 : (paxTotals[sid] ?? 0),
          'active_session_waiter_id': s?['waiter_id'],
          'active_session_waiter_name': s?['waiter_name'],
          'has_printed_bill': open > 0 && (printed[sid] ?? 0) == open,
          'is_buffet': sid != null && buffetSessions.contains(sid),
          'primary_table_id': s?['table_id'],
          'merged_table_ids': isMerged ? info.groupIds : const <String>[],
          'merged_table_names': isMerged ? info.groupNames : const <String>[],
          'merged_seating_capacity': isMerged ? info.groupCap : 0,
        };
      }(),
  ];
}

/// Resolves `sessionId -> display table name` (e.g. `"T4 + T5"` when merged).
Map<String, String> resolveSessionTableLabels({
  required List<Map<String, dynamic>> sessionRows,
  required Map<String, String> tableNumberById,
}) {
  final out = <String, String>{};
  for (final r in sessionRows) {
    final sid = r['id'] as String?;
    if (sid == null) continue;
    final hostId = r['table_id'] as String?;
    final baseName = r['table_number'] as String?;
    final raw = parseMergedTableIds(r['merged_table_ids']);
    if (raw.length > 1) {
      final ids = [
        if (hostId != null && !raw.contains(hostId)) hostId,
        ...raw,
      ];
      final names = [
        for (final id in ids)
          if (tableNumberById[id] case final String n when n.isNotEmpty) n,
      ];
      if (names.isNotEmpty) {
        out[sid] = names.join(' + ');
        continue;
      }
    }
    if (baseName != null && baseName.isNotEmpty) {
      out[sid] = baseName;
    }
  }
  return out;
}

/// Data model for a Company/Café
// 1. COMPANY_MASTER
class Company {
  final String id;
  final String companyCode;
  final String companyName;
  final bool hasGst;
  final bool hasTableManagement;
  final bool hasItemVariants;
  final bool showItemImages;
  final bool hasBuffetMaster;
  final String? logoUrl;
  final bool isActive;
  final DateTime? createdAt;

  Company({
    required this.id,
    required this.companyCode,
    required this.companyName,
    this.hasGst = false,
    this.hasTableManagement = true,
    this.hasItemVariants = false,
    this.showItemImages = true,
    this.hasBuffetMaster = false,
    this.logoUrl,
    this.isActive = true,
    this.createdAt,
  });

  factory Company.fromJson(Map<String, dynamic> json) => Company(
    id: json['id'] as String,
    companyCode: json['company_code'] as String,
    companyName: json['company_name'] as String,
    hasGst: json['has_gst'] as bool? ?? false,
    hasTableManagement: json['has_table_management'] as bool? ?? true,
    hasItemVariants: json['has_item_variants'] as bool? ?? false,
    showItemImages: json['show_item_images'] as bool? ?? true,
    hasBuffetMaster:
        json['has_buffet_master'] == true || json['has_buffet_master'] == 1,
    logoUrl: json['logo_url'] as String?,
    isActive: json['is_active'] as bool? ?? true,
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'] as String)
        : null,
  );

  Map<String, dynamic> toJson() => {
    'company_code': companyCode,
    'company_name': companyName,
    'has_gst': hasGst,
    'has_table_management': hasTableManagement,
    'has_item_variants': hasItemVariants,
    'show_item_images': showItemImages,
    'has_buffet_master': hasBuffetMaster,
    'is_active': isActive,
  };
}

/// User profile linked to Supabase Auth
// 2. USER_MASTER
class UserProfile {
  final String id;
  final String companyId;
  final String role;
  final String fullName;
  final String employeeCode;
  final String? username;
  final String? phone;
  final String? email;
  final String? avatarUrl;
  final bool isActive;
  final bool isLogin;
  final bool isWaiterEligible;
  final int? colorSlot;
  final int sortOrder;
  final DateTime? lastLogin;
  final DateTime? createdAt;

  UserProfile({
    required this.id,
    required this.companyId,
    required this.role,
    required this.fullName,
    required this.employeeCode,
    this.username,
    this.phone,
    this.email,
    this.avatarUrl,
    this.isActive = true,
    this.isLogin = false,
    this.isWaiterEligible = false,
    this.colorSlot,
    this.sortOrder = 0,
    this.lastLogin,
    this.createdAt,
  });

  bool get isAdmin => role.toLowerCase() == 'admin';
  /// Platform/app owner — not tied to any company. Approves new-company
  /// registrations from a dedicated dashboard.
  bool get isOwner => role.toLowerCase() == 'owner';
  bool get isManager => role.toLowerCase() == 'manager';
  // Legacy roles kept for backward compat with existing DB rows.
  bool get isCashier => role.toLowerCase() == 'cashier';
  bool get isWaiter => role.toLowerCase() == 'waiter';
  bool get isKitchen => role.toLowerCase() == 'kitchen';
  // New RBAC roles.
  bool get isStaff => role.toLowerCase() == 'staff' || isCashier || isWaiter;
  bool get isKitchenMaster => role.toLowerCase() == 'kitchen_master' || isKitchen;
  bool get canBeAllocatedAsWaiter => isWaiterEligible || isWaiter;

  factory UserProfile.fromJson(Map<String, dynamic> json) {
    final role = json['user_role'] as String? ?? 'cashier';
    return UserProfile(
      id: json['id'] as String,
      // The app owner has no company, so this can be null in the DB.
      companyId: json['company_id'] as String? ?? '',
      role: role,
      fullName: json['user_name'] as String? ?? '',
      employeeCode: json['employee_code'] as String? ?? '',
      username: json['username'] as String?,
      phone: json['mob_number'] as String?,
      email: json['user_email'] as String?,
      avatarUrl: json['avatar_url'] as String?,
      isActive: json['user_active'] as bool? ?? true,
      isLogin: json['is_login'] as bool? ?? false,
      isWaiterEligible:
          json['is_waiter'] as bool? ?? (role.toLowerCase() == 'waiter'),
      colorSlot: (json['color_slot'] as num?)?.toInt(),
      sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
      lastLogin: json['last_login'] != null
          ? DateTime.parse(json['last_login'] as String)
          : null,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'user_role': role.toLowerCase(),
    'user_name': fullName,
    'employee_code': employeeCode,
    'username': username,
    'mob_number': phone,
    'user_email': email,
    'avatar_url': avatarUrl,
    'user_active': isActive,
    'is_login': isLogin,
    'is_waiter': isWaiterEligible,
    if (colorSlot != null) 'color_slot': colorSlot,
    'sort_order': sortOrder,
  };
}

/// Permissions for a User
// 2b. USER_PERMISSION
class UserPermission {
  final String userId;
  final bool canViewDashboard;
  final bool canCreateBill;
  final bool canEditBill;
  final bool canCancelBill;
  final bool canApplyDiscount;
  final bool canManageItems;
  final bool canManageTables;
  final bool canViewReports;
  final bool canManageUsers;
  final bool canManageSettings;
  final bool canVoidItems;
  final bool canManageStock; // Inventory / Stock module (future-ready)
  final bool canChangeWaiter;
  final bool canGiveDiscount;
  final bool canCancelItems;
  final bool canReprint;

  final bool canManageRoles;

  UserPermission({
    required this.userId,
    this.canViewDashboard = false,
    this.canCreateBill = true,
    this.canEditBill = false,
    this.canCancelBill = false,
    this.canApplyDiscount = false,
    this.canManageItems = false,
    this.canManageTables = false,
    this.canViewReports = false,
    this.canManageUsers = false,
    this.canManageSettings = false,
    this.canVoidItems = false,
    this.canManageStock = false,
    this.canManageRoles = false,
    this.canChangeWaiter = true,
    this.canGiveDiscount = true,
    this.canCancelItems = true,
    this.canReprint = true,
  });

  factory UserPermission.fromJson(Map<String, dynamic> json) => UserPermission(
    userId: json['user_id'] as String,
    canViewDashboard: json['can_view_dashboard'] as bool? ?? false,
    canCreateBill: json['can_create_bill'] as bool? ?? true,
    canEditBill: json['can_edit_bill'] as bool? ?? false,
    canCancelBill: json['can_cancel_bill'] as bool? ?? false,
    canApplyDiscount: json['can_apply_discount'] as bool? ?? false,
    canManageItems: json['can_manage_items'] as bool? ?? false,
    canManageTables: json['can_manage_tables'] as bool? ?? false,
    canViewReports: json['can_view_reports'] as bool? ?? false,
    canManageUsers: json['can_manage_users'] as bool? ?? false,
    canManageSettings: json['can_manage_settings'] as bool? ?? false,
    canVoidItems: json['can_void_items'] as bool? ?? false,
    canManageStock: json['can_manage_stock'] as bool? ?? false,
    canManageRoles: json['can_manage_roles'] as bool? ?? false,
    canChangeWaiter: json['can_change_waiter'] as bool? ?? true,
    canGiveDiscount: json['can_give_discount'] as bool? ?? true,
    canCancelItems: json['can_cancel_items'] as bool? ?? true,
    canReprint: json['can_reprint'] as bool? ?? true,
  );

  /// Builds a UserPermission from a `role_master` row (RBAC defaults).
  factory UserPermission.fromRoleJson(String userId, Map<String, dynamic> json) =>
      UserPermission(
        userId: userId,
        canViewDashboard: json['can_view_dashboard'] as bool? ?? false,
        canCreateBill: json['can_create_bill'] as bool? ?? false,
        canEditBill: json['can_edit_bill'] as bool? ?? false,
        canCancelBill: json['can_cancel_bill'] as bool? ?? false,
        canApplyDiscount: json['can_apply_discount'] as bool? ?? false,
        canManageItems: json['can_manage_items'] as bool? ?? false,
        canManageTables: json['can_manage_tables'] as bool? ?? false,
        canViewReports: json['can_view_reports'] as bool? ?? false,
        canManageUsers: json['can_manage_users'] as bool? ?? false,
        canManageSettings: json['can_manage_settings'] as bool? ?? false,
        canVoidItems: json['can_void_items'] as bool? ?? false,
        canManageStock: json['can_manage_stock'] as bool? ?? false,
        canManageRoles: json['can_manage_roles'] as bool? ?? false,
      );

  Map<String, dynamic> toJson() => {
    'user_id': userId,
    'can_view_dashboard': canViewDashboard,
    'can_create_bill': canCreateBill,
    'can_edit_bill': canEditBill,
    'can_cancel_bill': canCancelBill,
    'can_apply_discount': canApplyDiscount,
    'can_manage_items': canManageItems,
    'can_manage_tables': canManageTables,
    'can_view_reports': canViewReports,
    'can_manage_users': canManageUsers,
    'can_manage_settings': canManageSettings,
    'can_void_items': canVoidItems,
    'can_manage_stock': canManageStock,
    'can_manage_roles': canManageRoles,
    'can_change_waiter': canChangeWaiter,
    'can_give_discount': canGiveDiscount,
    'can_cancel_items': canCancelItems,
    'can_reprint': canReprint,
  };

  /// Full access — used for admins, who bypass per-module gating.
  factory UserPermission.all(String userId) => UserPermission(
    userId: userId,
    canViewDashboard: true,
    canCreateBill: true,
    canEditBill: true,
    canCancelBill: true,
    canApplyDiscount: true,
    canManageItems: true,
    canManageTables: true,
    canViewReports: true,
    canManageUsers: true,
    canManageSettings: true,
    canVoidItems: true,
    canManageStock: true,
    canManageRoles: true,
    canChangeWaiter: true,
    canGiveDiscount: true,
    canCancelItems: true,
    canReprint: true,
  );

  /// Hardcoded fallback defaults for a role slug — used only when the
  /// `role_master` DB row is unreachable. New roles take precedence.
  factory UserPermission.forRole(String userId, String role) {
    switch (role.toLowerCase()) {
      case 'admin':
        return UserPermission.all(userId);
      case 'manager':
        return UserPermission(
          userId: userId,
          canViewDashboard: true,
          canCreateBill: true,
          canEditBill: true,
          canCancelBill: true,
          canApplyDiscount: true,
          canManageItems: true,
          canManageTables: true,
          canViewReports: true,
          canVoidItems: true,
          canManageStock: true,
          canChangeWaiter: true,
          canGiveDiscount: true,
          canCancelItems: true,
          canReprint: true,
        );
      case 'staff':
        return UserPermission(
          userId: userId,
          canCreateBill: true,
          canManageTables: true,
          canViewReports: true,
          canApplyDiscount: true,
        );
      case 'kitchen_master':
        return UserPermission(
          userId: userId,
          canManageTables: true,
          canViewReports: true,
        );
      // Legacy roles — mapped for backward compat with old DB rows.
      case 'cashier':
        return UserPermission(
          userId: userId,
          canCreateBill: true,
          canApplyDiscount: true,
          canManageTables: true,
          canViewReports: true,
          canChangeWaiter: true,
          canGiveDiscount: true,
          canCancelItems: false,
          canReprint: true,
        );
      case 'waiter':
        return UserPermission(
          userId: userId,
          canCreateBill: true,
          canManageTables: true,
          canChangeWaiter: false,
          canGiveDiscount: false,
          canCancelItems: false,
          canReprint: false,
        );
      case 'kitchen':
        return UserPermission(
          userId: userId,
          canManageTables: true,
          canChangeWaiter: false,
          canGiveDiscount: false,
          canCancelItems: false,
          canReprint: false,
        );
      default:
        return UserPermission(
          userId: userId,
          canCreateBill: true,
          canChangeWaiter: false,
          canGiveDiscount: false,
          canCancelItems: false,
          canReprint: false,
        );
    }
  }
}

/// Item Group model (table: item_master).
///
/// In the enterprise model an Item Group (e.g. "Dosa", "Rice") is never sold
/// directly — only its [variants] (the actual selling items) can be billed.
/// The group carries a [baseRate] which variants inherit when they do not
/// override it. See [effectiveRateFor] for the single source of pricing truth.
// 4. ITEM_MASTER  (= ITEM GROUP)
class Item {
  final String id;
  final String companyId;
  final String? hsnId;
  final String itemCode;
  final String itemName;
  final String? description;
  final String unitOfMeasure;
  final double baseRate;
  final bool hasVariants;
  final bool isTaxable;
  final bool isActive;
  final String? imageUrl;
  final int displayOrder;
  final double inclusiveRate;
  final bool isRateInclusive;
  final String? categoryId;
  final String? sectionLabel;
  final String? colorTag;
  final String foodType; // 'veg', 'egg', 'non-veg'
  final String? defaultVariantId;
  final DateTime? createdAt;
  final List<ItemVariant> variants;
  final String? hsnCode;
  final double gstRate;
  final double cgstRate;
  final double sgstRate;
  final double igstRate;

  // ─── Future-ready columns (mapped, not yet surfaced in UI) ─────────────
  final String? shortName;
  final String? localName;
  final String? searchKeywords;
  final String? printName;
  final String? kitchenName;
  final String? badge;
  final bool isFeatured;
  final bool isRecommended;
  final int? preparationTime;
  final String? barcode;
  final String? sku;
  final bool stockEnabled;
  final bool unlimitedStock;
  final double packingCharge;
  final double serviceCharge;
  final bool onlineVisible;
  final bool qrVisible;
  final bool selfOrderVisible;
  final bool dineInAvailable;
  final bool takeawayAvailable;
  final bool deliveryAvailable;
  final DateTime? updatedAt;
  final String? updatedBy;
  final int syncVersion;

  Item({
    required this.id,
    required this.companyId,
    this.hsnId,
    required this.itemCode,
    required this.itemName,
    this.description,
    this.unitOfMeasure = 'PCS',
    required this.baseRate,
    this.hasVariants = false,
    this.isTaxable = true,
    this.isActive = true,
    this.imageUrl,
    this.displayOrder = 0,
    this.inclusiveRate = 0,
    this.isRateInclusive = false,
    this.categoryId,
    this.sectionLabel,
    this.colorTag,
    this.foodType = 'veg',
    this.defaultVariantId,
    this.createdAt,
    this.variants = const [],
    this.hsnCode,
    this.gstRate = 0,
    this.cgstRate = 0,
    this.sgstRate = 0,
    this.igstRate = 0,
    this.shortName,
    this.localName,
    this.searchKeywords,
    this.printName,
    this.kitchenName,
    this.badge,
    this.isFeatured = false,
    this.isRecommended = false,
    this.preparationTime,
    this.barcode,
    this.sku,
    this.stockEnabled = false,
    this.unlimitedStock = true,
    this.packingCharge = 0,
    this.serviceCharge = 0,
    this.onlineVisible = true,
    this.qrVisible = true,
    this.selfOrderVisible = true,
    this.dineInAvailable = true,
    this.takeawayAvailable = true,
    this.deliveryAvailable = true,
    this.updatedAt,
    this.updatedBy,
    this.syncVersion = 0,
  });

  // Compatibility getters
  double get rate => baseRate;
  bool get taxable => isTaxable;
  bool get isAvailable => isActive;

  /// Selling items belonging to this group that are sellable in the POS:
  /// active AND available, sorted by display order then name.
  List<ItemVariant> get sellableVariants {
    final list = variants.where((v) => v.isActive && v.isAvailable).toList()
      ..sort((a, b) {
        final byOrder = a.displayOrder.compareTo(b.displayOrder);
        return byOrder != 0
            ? byOrder
            : a.variantName.toLowerCase().compareTo(b.variantName.toLowerCase());
      });
    return list;
  }

  /// The default selling item for this group (explicit flag → group pointer →
  /// first sellable variant → first variant). Never returns null when the
  /// group has at least one variant.
  ItemVariant? get defaultVariant {
    if (variants.isEmpty) return null;
    for (final v in variants) {
      if (v.isDefault) return v;
    }
    if (defaultVariantId != null) {
      for (final v in variants) {
        if (v.id == defaultVariantId) return v;
      }
    }
    final sellable = sellableVariants;
    return sellable.isNotEmpty ? sellable.first : variants.first;
  }

  /// SINGLE SOURCE OF PRICING TRUTH.
  /// A variant inherits the group [baseRate] when it has no override
  /// (override rate is null or 0); otherwise the variant rate wins.
  double effectiveRateFor(ItemVariant? variant) {
    if (variant == null) return baseRate;
    return variant.hasPriceOverride ? variant.baseRate : baseRate;
  }

  factory Item.fromJson(Map<String, dynamic> json) => Item(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    hsnId: json['hsn_id'] as String?,
    itemCode: json['item_code'] as String? ?? '',
    itemName: json['item_name'] as String,
    description: json['description'] as String?,
    unitOfMeasure: json['unit_of_measure'] as String? ?? 'PCS',
    baseRate: (json['base_rate'] as num?)?.toDouble() ?? 0,
    hasVariants: json['has_variants'] as bool? ?? false,
    isTaxable: json['is_taxable'] as bool? ?? true,
    isActive: json['is_active'] as bool? ?? true,
    imageUrl: json['image_url'] as String?,
    displayOrder: json['display_order'] as int? ?? 0,
    inclusiveRate: (json['inclusive_rate'] as num?)?.toDouble() ?? 0,
    isRateInclusive: json['is_rate_inclusive'] as bool? ?? false,
    categoryId: json['category_id'] as String?,
    sectionLabel: json['section_label'] as String?,
    colorTag: json['color_tag'] as String?,
    foodType: json['food_type'] as String? ?? 'veg',
    defaultVariantId: json['default_variant_id'] as String?,
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'] as String)
        : null,
    variants:
        (json['item_variant'] as List<dynamic>?)
            ?.map((e) => ItemVariant.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [],
    hsnCode: json['company_hsn'] != null
        ? json['company_hsn']['hsn_code'] as String?
        : null,
    gstRate: json['company_hsn'] != null
        ? (json['company_hsn']['gst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    cgstRate: json['company_hsn'] != null
        ? (json['company_hsn']['cgst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    sgstRate: json['company_hsn'] != null
        ? (json['company_hsn']['sgst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    igstRate: json['company_hsn'] != null
        ? (json['company_hsn']['igst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    shortName: json['short_name'] as String?,
    localName: json['local_name'] as String?,
    searchKeywords: json['search_keywords'] as String?,
    printName: json['print_name'] as String?,
    kitchenName: json['kitchen_name'] as String?,
    badge: json['badge'] as String?,
    isFeatured: json['is_featured'] as bool? ?? false,
    isRecommended: json['is_recommended'] as bool? ?? false,
    preparationTime: json['preparation_time'] as int?,
    barcode: json['barcode'] as String?,
    sku: json['sku'] as String?,
    stockEnabled: json['stock_enabled'] as bool? ?? false,
    unlimitedStock: json['unlimited_stock'] as bool? ?? true,
    packingCharge: (json['packing_charge'] as num?)?.toDouble() ?? 0,
    serviceCharge: (json['service_charge'] as num?)?.toDouble() ?? 0,
    onlineVisible: json['online_visible'] as bool? ?? true,
    qrVisible: json['qr_visible'] as bool? ?? true,
    selfOrderVisible: json['self_order_visible'] as bool? ?? true,
    dineInAvailable: json['dine_in_available'] as bool? ?? true,
    takeawayAvailable: json['takeaway_available'] as bool? ?? true,
    deliveryAvailable: json['delivery_available'] as bool? ?? true,
    updatedAt: json['updated_at'] != null
        ? DateTime.tryParse(json['updated_at'] as String)
        : null,
    updatedBy: json['updated_by'] as String?,
    syncVersion: json['sync_version'] as int? ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'hsn_id': hsnId,
    'item_code': itemCode,
    'item_name': itemName,
    'description': description,
    'unit_of_measure': unitOfMeasure,
    'base_rate': baseRate,
    'has_variants': hasVariants,
    'is_taxable': isTaxable,
    'is_active': isActive,
    'image_url': imageUrl,
    'display_order': displayOrder,
    'inclusive_rate': inclusiveRate,
    'is_rate_inclusive': isRateInclusive,
    'category_id': categoryId,
    'section_label': sectionLabel,
    'color_tag': colorTag,
    'food_type': foodType,
    'default_variant_id': defaultVariantId,
  };

  Item copyWith({
    String? id,
    String? companyId,
    String? hsnId,
    String? itemCode,
    String? itemName,
    String? description,
    String? unitOfMeasure,
    double? baseRate,
    bool? hasVariants,
    bool? isTaxable,
    bool? isActive,
    String? imageUrl,
    int? displayOrder,
    double? inclusiveRate,
    bool? isRateInclusive,
    String? categoryId,
    String? sectionLabel,
    String? colorTag,
    String? foodType,
    String? defaultVariantId,
    DateTime? createdAt,
    List<ItemVariant>? variants,
    String? hsnCode,
    double? gstRate,
    double? cgstRate,
    double? sgstRate,
    double? igstRate,
  }) => Item(
    id: id ?? this.id,
    companyId: companyId ?? this.companyId,
    hsnId: hsnId ?? this.hsnId,
    itemCode: itemCode ?? this.itemCode,
    itemName: itemName ?? this.itemName,
    description: description ?? this.description,
    unitOfMeasure: unitOfMeasure ?? this.unitOfMeasure,
    baseRate: baseRate ?? this.baseRate,
    hasVariants: hasVariants ?? this.hasVariants,
    isTaxable: isTaxable ?? this.isTaxable,
    isActive: isActive ?? this.isActive,
    imageUrl: imageUrl ?? this.imageUrl,
    displayOrder: displayOrder ?? this.displayOrder,
    inclusiveRate: inclusiveRate ?? this.inclusiveRate,
    isRateInclusive: isRateInclusive ?? this.isRateInclusive,
    categoryId: categoryId ?? this.categoryId,
    sectionLabel: sectionLabel ?? this.sectionLabel,
    colorTag: colorTag ?? this.colorTag,
    foodType: foodType ?? this.foodType,
    defaultVariantId: defaultVariantId ?? this.defaultVariantId,
    createdAt: createdAt ?? this.createdAt,
    variants: variants ?? this.variants,
    hsnCode: hsnCode ?? this.hsnCode,
    gstRate: gstRate ?? this.gstRate,
    cgstRate: cgstRate ?? this.cgstRate,
    sgstRate: sgstRate ?? this.sgstRate,
    igstRate: igstRate ?? this.igstRate,
    shortName: shortName,
    localName: localName,
    searchKeywords: searchKeywords,
    printName: printName,
    kitchenName: kitchenName,
    badge: badge,
    isFeatured: isFeatured,
    isRecommended: isRecommended,
    preparationTime: preparationTime,
    barcode: barcode,
    sku: sku,
    stockEnabled: stockEnabled,
    unlimitedStock: unlimitedStock,
    packingCharge: packingCharge,
    serviceCharge: serviceCharge,
    onlineVisible: onlineVisible,
    qrVisible: qrVisible,
    selfOrderVisible: selfOrderVisible,
    dineInAvailable: dineInAvailable,
    takeawayAvailable: takeawayAvailable,
    deliveryAvailable: deliveryAvailable,
    updatedAt: updatedAt,
    updatedBy: updatedBy,
    syncVersion: syncVersion,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Item &&
          other.id == id &&
          other.itemName == itemName &&
          other.baseRate == baseRate &&
          other.isActive == isActive &&
          other.displayOrder == displayOrder &&
          other.updatedAt == updatedAt &&
          other.syncVersion == syncVersion &&
          other.variants.length == variants.length);

  @override
  int get hashCode => Object.hash(id, itemName, baseRate, isActive,
      displayOrder, updatedAt, syncVersion, variants.length);
}

/// Selling item belonging to an [Item] group (table: item_variant).
///
/// This is the only sellable entity. [baseRate] is an OPTIONAL override of the
/// group rate — a value of 0 means "inherit the group base rate" (resolved by
/// [Item.effectiveRateFor]).
class ItemVariant {
  final String id;
  final String itemId;
  final String variantName;
  final double baseRate;
  final bool isActive;
  final String? imageUrl;
  final String? hsnId;
  final double inclusiveRate;
  final bool isRateInclusive;
  final String? description;
  final int displayOrder;
  final bool isAvailable;
  final bool isDefault;
  final String foodType; // 'veg', 'egg', 'non-veg' — per selling item
  final String? hsnCode;
  final double gstRate;
  final double cgstRate;
  final double sgstRate;
  final double igstRate;

  // ─── Future-ready columns (mapped, not yet surfaced in UI) ─────────────
  final String? shortName;
  final String? localName;
  final String? searchKeywords;
  final String? printName;
  final String? kitchenName;
  final String? badge;
  final bool isFeatured;
  final bool isRecommended;
  final int? preparationTime;
  final String? barcode;
  final String? sku;
  final bool stockEnabled;
  final bool unlimitedStock;
  final double packingCharge;
  final double serviceCharge;
  final bool onlineVisible;
  final bool qrVisible;
  final bool selfOrderVisible;
  final bool dineInAvailable;
  final bool takeawayAvailable;
  final bool deliveryAvailable;
  final DateTime? updatedAt;
  final String? updatedBy;
  final int syncVersion;

  ItemVariant({
    required this.id,
    required this.itemId,
    required this.variantName,
    required this.baseRate,
    this.isActive = true,
    this.imageUrl,
    this.hsnId,
    this.inclusiveRate = 0,
    this.isRateInclusive = false,
    this.description,
    this.displayOrder = 0,
    this.isAvailable = true,
    this.isDefault = false,
    this.foodType = 'veg',
    this.hsnCode,
    this.gstRate = 0,
    this.cgstRate = 0,
    this.sgstRate = 0,
    this.igstRate = 0,
    this.shortName,
    this.localName,
    this.searchKeywords,
    this.printName,
    this.kitchenName,
    this.badge,
    this.isFeatured = false,
    this.isRecommended = false,
    this.preparationTime,
    this.barcode,
    this.sku,
    this.stockEnabled = false,
    this.unlimitedStock = true,
    this.packingCharge = 0,
    this.serviceCharge = 0,
    this.onlineVisible = true,
    this.qrVisible = true,
    this.selfOrderVisible = true,
    this.dineInAvailable = true,
    this.takeawayAvailable = true,
    this.deliveryAvailable = true,
    this.updatedAt,
    this.updatedBy,
    this.syncVersion = 0,
  });

  double get rate => baseRate;

  /// True when this variant defines its own price (overrides the group rate).
  /// A null/0 stored value means "inherit the group base rate".
  bool get hasPriceOverride => baseRate > 0;

  /// Whether the variant name is the implicit single "Default" selling item,
  /// which the POS renders using the group name instead of the variant name.
  bool get isDefaultName => variantName.trim().toLowerCase() == 'default';

  factory ItemVariant.fromJson(Map<String, dynamic> json) => ItemVariant(
    id: json['id'] as String,
    itemId: json['item_id'] as String,
    variantName: json['variant_name'] as String,
    baseRate: (json['base_rate'] as num?)?.toDouble() ?? 0,
    isActive: json['is_active'] as bool? ?? true,
    imageUrl: json['image_url'] as String?,
    hsnId: json['hsn_id'] as String?,
    inclusiveRate: (json['inclusive_rate'] as num?)?.toDouble() ?? 0,
    isRateInclusive: json['is_rate_inclusive'] as bool? ?? false,
    description: json['description'] as String?,
    displayOrder: json['display_order'] as int? ?? 0,
    isAvailable: json['is_available'] as bool? ?? true,
    isDefault: json['is_default'] as bool? ?? false,
    foodType: json['food_type'] as String? ?? 'veg',
    hsnCode: json['company_hsn'] != null
        ? json['company_hsn']['hsn_code'] as String?
        : null,
    gstRate: json['company_hsn'] != null
        ? (json['company_hsn']['gst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    cgstRate: json['company_hsn'] != null
        ? (json['company_hsn']['cgst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    sgstRate: json['company_hsn'] != null
        ? (json['company_hsn']['sgst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    igstRate: json['company_hsn'] != null
        ? (json['company_hsn']['igst_rate'] as num?)?.toDouble() ?? 0
        : 0,
    shortName: json['short_name'] as String?,
    localName: json['local_name'] as String?,
    searchKeywords: json['search_keywords'] as String?,
    printName: json['print_name'] as String?,
    kitchenName: json['kitchen_name'] as String?,
    badge: json['badge'] as String?,
    isFeatured: json['is_featured'] as bool? ?? false,
    isRecommended: json['is_recommended'] as bool? ?? false,
    preparationTime: json['preparation_time'] as int?,
    barcode: json['barcode'] as String?,
    sku: json['sku'] as String?,
    stockEnabled: json['stock_enabled'] as bool? ?? false,
    unlimitedStock: json['unlimited_stock'] as bool? ?? true,
    packingCharge: (json['packing_charge'] as num?)?.toDouble() ?? 0,
    serviceCharge: (json['service_charge'] as num?)?.toDouble() ?? 0,
    onlineVisible: json['online_visible'] as bool? ?? true,
    qrVisible: json['qr_visible'] as bool? ?? true,
    selfOrderVisible: json['self_order_visible'] as bool? ?? true,
    dineInAvailable: json['dine_in_available'] as bool? ?? true,
    takeawayAvailable: json['takeaway_available'] as bool? ?? true,
    deliveryAvailable: json['delivery_available'] as bool? ?? true,
    updatedAt: json['updated_at'] != null
        ? DateTime.tryParse(json['updated_at'] as String)
        : null,
    updatedBy: json['updated_by'] as String?,
    syncVersion: json['sync_version'] as int? ?? 0,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'item_id': itemId,
    'variant_name': variantName,
    'base_rate': baseRate,
    'is_active': isActive,
    'image_url': imageUrl,
    'hsn_id': hsnId,
    'inclusive_rate': inclusiveRate,
    'is_rate_inclusive': isRateInclusive,
    'description': description,
    'display_order': displayOrder,
    'is_available': isAvailable,
    'is_default': isDefault,
    'food_type': foodType,
  };

  ItemVariant copyWith({
    String? id,
    String? itemId,
    String? variantName,
    double? baseRate,
    bool? isActive,
    String? imageUrl,
    String? hsnId,
    double? inclusiveRate,
    bool? isRateInclusive,
    String? description,
    int? displayOrder,
    bool? isAvailable,
    bool? isDefault,
    String? foodType,
    String? hsnCode,
    double? gstRate,
    double? cgstRate,
    double? sgstRate,
    double? igstRate,
  }) => ItemVariant(
    id: id ?? this.id,
    itemId: itemId ?? this.itemId,
    variantName: variantName ?? this.variantName,
    baseRate: baseRate ?? this.baseRate,
    isActive: isActive ?? this.isActive,
    imageUrl: imageUrl ?? this.imageUrl,
    hsnId: hsnId ?? this.hsnId,
    inclusiveRate: inclusiveRate ?? this.inclusiveRate,
    isRateInclusive: isRateInclusive ?? this.isRateInclusive,
    description: description ?? this.description,
    displayOrder: displayOrder ?? this.displayOrder,
    isAvailable: isAvailable ?? this.isAvailable,
    isDefault: isDefault ?? this.isDefault,
    foodType: foodType ?? this.foodType,
    hsnCode: hsnCode ?? this.hsnCode,
    gstRate: gstRate ?? this.gstRate,
    cgstRate: cgstRate ?? this.cgstRate,
    sgstRate: sgstRate ?? this.sgstRate,
    igstRate: igstRate ?? this.igstRate,
    shortName: shortName,
    localName: localName,
    searchKeywords: searchKeywords,
    printName: printName,
    kitchenName: kitchenName,
    badge: badge,
    isFeatured: isFeatured,
    isRecommended: isRecommended,
    preparationTime: preparationTime,
    barcode: barcode,
    sku: sku,
    stockEnabled: stockEnabled,
    unlimitedStock: unlimitedStock,
    packingCharge: packingCharge,
    serviceCharge: serviceCharge,
    onlineVisible: onlineVisible,
    qrVisible: qrVisible,
    selfOrderVisible: selfOrderVisible,
    dineInAvailable: dineInAvailable,
    takeawayAvailable: takeawayAvailable,
    deliveryAvailable: deliveryAvailable,
    updatedAt: updatedAt,
    updatedBy: updatedBy,
    syncVersion: syncVersion,
  );

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ItemVariant &&
          other.id == id &&
          other.variantName == variantName &&
          other.baseRate == baseRate &&
          other.isActive == isActive &&
          other.isAvailable == isAvailable &&
          other.isDefault == isDefault &&
          other.displayOrder == displayOrder &&
          other.updatedAt == updatedAt &&
          other.syncVersion == syncVersion);

  @override
  int get hashCode => Object.hash(id, variantName, baseRate, isActive,
      isAvailable, isDefault, displayOrder, updatedAt, syncVersion);
}

/// Cafe table model
// 4. TABLE_MASTER
class CafeTable {
  final String id;
  final String companyId;
  final String tableNumber;
  final String? section;
  final String? sectionId;
  final String? allocatedWaiterId;
  final int sortOrder;
  final int seatingCapacity;
  final bool isActive;
  final bool isOccupied;
  final double activeOrderTotal;
  final String? activeSessionId;
  final int activeCoverCount;
  final int activePax;
  final String? activeSessionWaiterId;
  final String? activeSessionWaiterName;
  final bool hasPrintedBill;

  /// The open session holds a buffet order (shows the B tag).
  final bool isBuffet;
  final String? primaryTableId;
  final List<String> mergedTableIds;
  final List<String> mergedTableNames;
  final int mergedSeatingCapacity;

  /// When the active session was opened (used to sort/show how long the table
  /// has been occupied). Null when the table is free.
  final DateTime? occupiedSince;

  CafeTable({
    required this.id,
    required this.companyId,
    required this.tableNumber,
    this.section,
    this.sectionId,
    this.allocatedWaiterId,
    this.sortOrder = 0,
    this.seatingCapacity = 2,
    this.isActive = true,
    this.isOccupied = false,
    this.activeOrderTotal = 0.0,
    this.activeSessionId,
    this.activeCoverCount = 0,
    this.activePax = 0,
    this.activeSessionWaiterId,
    this.activeSessionWaiterName,
    this.hasPrintedBill = false,
    this.isBuffet = false,
    this.primaryTableId,
    this.mergedTableIds = const [],
    this.mergedTableNames = const [],
    this.mergedSeatingCapacity = 0,
    this.occupiedSince,
  });

  String get tableName => tableNumber;
  bool get isMerged => mergedTableIds.length > 1;
  bool get isPrimaryInMerge =>
      !isMerged || primaryTableId == null || primaryTableId == id;
  String get displayTableName => isMerged && mergedTableNames.isNotEmpty
      ? mergedTableNames.join(' + ')
      : tableNumber;
  int get effectiveSeatingCapacity =>
      isMerged && mergedSeatingCapacity > 0
      ? mergedSeatingCapacity
      : seatingCapacity;
  String get sessionHostTableId =>
      isMerged && primaryTableId != null ? primaryTableId! : id;
  String get status => isOccupied ? 'OCCUPIED' : 'FREE';
  bool get isFree => !isOccupied;

  /// Active guest count on the table (falls back to [activeCoverCount] if
  /// `active_pax` wasn't populated).
  int get effectiveActivePax => activePax > 0 ? activePax : activeCoverCount;

  /// Remaining unseated seats on this table (0 when full or over capacity).
  int get remainingSeats => isOccupied
      ? (effectiveSeatingCapacity - effectiveActivePax).clamp(
          0,
          effectiveSeatingCapacity,
        )
      : seatingCapacity;

  /// Whether at least one seat is still free on this table.
  bool get hasFreeSeats => remainingSeats > 0;

  /// Extra guests seated beyond [effectiveSeatingCapacity], if any.
  int get overCapacityGuests =>
      isOccupied && effectiveActivePax > effectiveSeatingCapacity
      ? effectiveActivePax - effectiveSeatingCapacity
      : 0;

  factory CafeTable.fromJson(Map<String, dynamic> json) => CafeTable(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    tableNumber: json['table_number'] as String,
    section: json['section'] as String?,
    sectionId: json['section_id'] as String?,
    allocatedWaiterId: json['allocated_waiter_id'] as String?,
    sortOrder: (json['sort_order'] as num?)?.toInt() ?? 0,
    seatingCapacity: json['seating_capacity'] as int? ?? 2,
    isActive: json['is_active'] as bool? ?? true,
    isOccupied: json['is_occupied'] as bool? ?? false,
    activeOrderTotal: (json['active_order_total'] as num?)?.toDouble() ?? 0.0,
    activeSessionId: json['active_session_id'] as String?,
    activeCoverCount: json['active_cover_count'] as int? ?? 0,
    activePax: (json['active_pax'] as num?)?.toInt() ?? 0,
    activeSessionWaiterId: json['active_session_waiter_id'] as String?,
    activeSessionWaiterName: json['active_session_waiter_name'] as String?,
    hasPrintedBill: json['has_printed_bill'] as bool? ?? false,
    isBuffet: json['is_buffet'] as bool? ?? false,
    primaryTableId: json['primary_table_id'] as String?,
    mergedTableIds: parseMergedTableIds(json['merged_table_ids']),
    mergedTableNames: parseMergedTableIds(json['merged_table_names']),
    mergedSeatingCapacity:
        (json['merged_seating_capacity'] as num?)?.toInt() ?? 0,
    occupiedSince: json['occupied_since'] != null
        ? DateTime.tryParse(json['occupied_since'] as String)
        : null,
  );

  CafeTable copyWith({
    String? tableNumber,
    String? section,
    String? sectionId,
    String? allocatedWaiterId,
    bool clearAllocatedWaiter = false,
    int? sortOrder,
    int? seatingCapacity,
    bool? isActive,
    bool? isOccupied,
    double? activeOrderTotal,
    String? activeSessionId,
    int? activeCoverCount,
    int? activePax,
    String? activeSessionWaiterId,
    bool clearSessionWaiter = false,
    String? activeSessionWaiterName,
    bool? hasPrintedBill,
    bool? isBuffet,
    String? primaryTableId,
    List<String>? mergedTableIds,
    List<String>? mergedTableNames,
    int? mergedSeatingCapacity,
    DateTime? occupiedSince,
  }) => CafeTable(
    id: id,
    companyId: companyId,
    tableNumber: tableNumber ?? this.tableNumber,
    section: section ?? this.section,
    sectionId: sectionId ?? this.sectionId,
    allocatedWaiterId: clearAllocatedWaiter
        ? null
        : (allocatedWaiterId ?? this.allocatedWaiterId),
    sortOrder: sortOrder ?? this.sortOrder,
    seatingCapacity: seatingCapacity ?? this.seatingCapacity,
    isActive: isActive ?? this.isActive,
    isOccupied: isOccupied ?? this.isOccupied,
    activeOrderTotal: activeOrderTotal ?? this.activeOrderTotal,
    activeSessionId: activeSessionId ?? this.activeSessionId,
    activeCoverCount: activeCoverCount ?? this.activeCoverCount,
    activePax: activePax ?? this.activePax,
    activeSessionWaiterId: clearSessionWaiter
        ? null
        : (activeSessionWaiterId ?? this.activeSessionWaiterId),
    activeSessionWaiterName: clearSessionWaiter
        ? null
        : (activeSessionWaiterName ?? this.activeSessionWaiterName),
    hasPrintedBill: hasPrintedBill ?? this.hasPrintedBill,
    isBuffet: isBuffet ?? this.isBuffet,
    primaryTableId: primaryTableId ?? this.primaryTableId,
    mergedTableIds: mergedTableIds ?? this.mergedTableIds,
    mergedTableNames: mergedTableNames ?? this.mergedTableNames,
    mergedSeatingCapacity: mergedSeatingCapacity ?? this.mergedSeatingCapacity,
    occupiedSince: occupiedSince ?? this.occupiedSince,
  );
}

/// Compares tables by explicit [CafeTable.sortOrder] (`> 0` first), then
/// numeric-aware table number (`T2` before `T10`).
int compareCafeTablesByOrder(CafeTable a, CafeTable b) {
  final oa = a.sortOrder > 0 ? a.sortOrder : 999999;
  final ob = b.sortOrder > 0 ? b.sortOrder : 999999;
  if (oa != ob) return oa.compareTo(ob);
  final na = int.tryParse(a.tableNumber.replaceAll(RegExp(r'[^0-9]'), ''));
  final nb = int.tryParse(b.tableNumber.replaceAll(RegExp(r'[^0-9]'), ''));
  if (na != null && nb != null && na != nb) return na.compareTo(nb);
  return a.tableNumber.toLowerCase().compareTo(b.tableNumber.toLowerCase());
}

/// Compares tables by normalized section name, then [compareCafeTablesByOrder].
int compareCafeTablesBySectionAndOrder(CafeTable a, CafeTable b) {
  final secA =
      ((a.section?.trim().isEmpty ?? true) ? 'Main' : a.section!.trim())
          .toLowerCase();
  final secB =
      ((b.section?.trim().isEmpty ?? true) ? 'Main' : b.section!.trim())
          .toLowerCase();
  final bySection = secA.compareTo(secB);
  if (bySection != 0) return bySection;
  return compareCafeTablesByOrder(a, b);
}

/// Order model
class Order {
  final String id;
  final String companyId;
  final String? tableId;
  final String orderType;
  final String status;
  final List<OrderItem> items;
  final DateTime? createdAt;

  Order({
    required this.id,
    required this.companyId,
    this.tableId,
    this.orderType = 'DINE_IN',
    this.status = 'OPEN',
    this.items = const [],
    this.createdAt,
  });

  double get subtotal => items.fold(0, (sum, oi) => sum + (oi.rate * oi.qty));

  factory Order.fromJson(Map<String, dynamic> json) => Order(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    tableId: json['table_id'] as String?,
    orderType: json['order_type'] as String? ?? 'DINE_IN',
    status: json['status'] as String? ?? 'OPEN',
    items:
        (json['order_items'] as List<dynamic>?)
            ?.map((e) => OrderItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [],
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'] as String)
        : null,
  );
}

/// Order item (line item inside an order)
class OrderItem {
  final String id;
  final String orderId;
  final String itemId;
  final String itemName;
  final double rate;
  int qty;
  final String? notes;

  OrderItem({
    required this.id,
    required this.orderId,
    required this.itemId,
    required this.itemName,
    required this.rate,
    this.qty = 1,
    this.notes,
  });

  double get total => rate * qty;

  factory OrderItem.fromJson(Map<String, dynamic> json) => OrderItem(
    id: json['id'] as String,
    orderId: json['order_id'] as String,
    itemId: json['item_id'] as String,
    itemName:
        json['item_name'] ??
        (json['items'] != null ? json['items']['item_name'] : '') as String,
    rate:
        (json['rate'] ??
                (json['items'] != null ? json['items']['rate'] : 0) as num)
            .toDouble(),
    qty: json['qty'] as int? ?? 1,
    notes: json['notes'] as String?,
  );
}

/// Bill model (immutable after finalization)
class Bill {
  final String id;
  final String companyId;
  final String? orderId;
  final String? billNumber;
  final double subtotal;
  final double taxAmount;
  final double discountAmount;
  final double totalAmount;
  final String paymentMode;

  /// Breakdown of a Multi payment, see [SplitPayment].
  final String? paymentRef;
  final bool isVoided;
  final String status;
  final String? tableName;
  final int? coverNumber;
  final String? coverLabel;
  final List<BillItem> items;
  final DateTime? createdAt;

  Bill({
    required this.id,
    required this.companyId,
    this.orderId,
    this.billNumber,
    this.tableName,
    this.coverNumber,
    this.coverLabel,
    required this.subtotal,
    this.taxAmount = 0,
    this.discountAmount = 0,
    required this.totalAmount,
    this.paymentMode = 'CASH',
    this.paymentRef,
    this.isVoided = false,
    this.status = 'paid',
    this.items = const [],
    this.createdAt,
  });

  /// True when the bill has been cancelled/voided. Such bills stay in the
  /// ledger for audit but are excluded from revenue totals.
  bool get isCancelled {
    final s = status.toLowerCase();
    return isVoided || s == 'cancelled' || s == 'void' || s == 'cancel';
  }

  /// Paid amount per lower-case mode; a Multi bill counts under each part.
  Map<String, double> get amountsByMode => SplitPayment.amountsByMode(
    mode: paymentMode,
    ref: paymentRef,
    total: totalAmount,
  );

  double paidBy(String mode) => amountsByMode[mode] ?? 0;

  String get coverDisplayName {
    if (coverNumber == null) return '';
    if (coverLabel != null && coverLabel!.isNotEmpty) return coverLabel!;
    return 'Cover $coverNumber';
  }

  factory Bill.fromJson(Map<String, dynamic> json) {
    final rawNo = json['bill_number']?.toString();
    final settleNo = json['settlement_no']?.toString();
    final isDraft =
        rawNo == null ||
        rawNo.isEmpty ||
        rawNo.startsWith('OPEN-') ||
        rawNo.startsWith('CMB-');
    final displayNo =
        (isDraft && settleNo != null && settleNo.isNotEmpty) ? settleNo : rawNo;
    return Bill(
      id: json['id'] as String? ?? '',
      companyId: json['company_id'] as String? ?? '',
      orderId: json['order_id'] as String?,
      billNumber: displayNo,
      subtotal: (json['subtotal'] as num?)?.toDouble() ?? 0,
      taxAmount: (json['tax_amount'] as num?)?.toDouble() ?? 0,
      discountAmount: (json['discount_amount'] as num?)?.toDouble() ?? 0,
      totalAmount: (json['total_amount'] as num?)?.toDouble() ?? 0,
      paymentMode: json['payment_mode'] as String? ?? 'CASH',
      paymentRef: json['payment_ref'] as String?,
      status: json['status'] as String? ?? 'paid',
      tableName:
          json['table_session'] != null &&
                  json['table_session']['table_master'] != null
              ? json['table_session']['table_master']['table_number']
                  ?.toString()
              : null,
      coverNumber: json['table_cover'] != null
          ? json['table_cover']['cover_number'] as int?
          : null,
      coverLabel: json['table_cover'] != null
          ? json['table_cover']['label'] as String?
          : null,
      isVoided: json['is_voided'] as bool? ?? false,
      items:
          (json['bill_item'] as List<dynamic>?)
              ?.map((e) => BillItem.fromJson(e as Map<String, dynamic>))
              .toList() ??
          [],
      createdAt: json['bill_date'] != null
          ? DateTime.parse(json['bill_date'] as String)
          : null,
    );
  }
}

/// Bill line item (snapshot of item at time of billing)
class BillItem {
  final String id;
  final String billId;
  final String itemId;
  final String? itemName;
  final double qty;
  final double rate;
  final double taxPercentage;
  final double cgstAmount;
  final double sgstAmount;
  final double igstAmount;
  final String? menuSessionId;
  final bool outOfTime;

  BillItem({
    required this.id,
    required this.billId,
    required this.itemId,
    this.itemName,
    required this.qty,
    required this.rate,
    this.taxPercentage = 0,
    this.cgstAmount = 0,
    this.sgstAmount = 0,
    this.igstAmount = 0,
    this.menuSessionId,
    this.outOfTime = false,
  });

  double get total => rate * qty;
  double get taxAmount => total * (taxPercentage / 100);

  factory BillItem.fromJson(Map<String, dynamic> json) => BillItem(
    id: json['id'] as String? ?? '',
    billId: json['bill_id'] as String? ?? '',
    // item_id can be null for bills whose menu item was later deleted.
    itemId: json['item_id'] as String? ?? '',
    itemName: json['item_name_snapshot'] as String?,
    qty: (json['qty'] as num?)?.toDouble() ?? 1.0,
    rate: (json['rate_snapshot'] as num?)?.toDouble() ?? 0,
    taxPercentage: (json['gst_rate_snapshot'] as num?)?.toDouble() ?? 0,
    cgstAmount: (json['cgst_amount'] as num?)?.toDouble() ?? 0,
    sgstAmount: (json['sgst_amount'] as num?)?.toDouble() ?? 0,
    igstAmount: (json['igst_amount'] as num?)?.toDouble() ?? 0,
    menuSessionId: json['menu_session_id'] as String?,
    outOfTime: json['out_of_time'] == true || json['out_of_time'] == 1,
  );
}

// ─── KOT ─────────────────────────────────────────────────

class KotStatus {
  static const String pending   = 'pending';
  static const String inProgress = 'in_progress';
  static const String done      = 'done';
  static const String cancelled = 'cancelled';
}

class KotItemStatus {
  static const String pending    = 'pending';
  static const String inProgress = 'in_progress';
  static const String done       = 'done';
  static const String voided     = 'void';
}

class KotMaster {
  final String id;
  final String companyId;
  final String billId;
  final String? tableSessionId;
  final String? tableName;
  final String? coverId;
  final int? coverNumber;
  final String kotNumber;
  String status;
  final String createdBy;
  final bool isPrinted;
  final List<KotItem> items;
  final DateTime? createdAt;

  /// `order` (normal ticket) or `cancel` (a slip telling the kitchen to stop
  /// making items). Rows from before the Step 5 SQL are always `order`.
  final String kind;
  final String? cancelReason;

  /// When the kitchen first acknowledged the ticket (null = not yet).
  final DateTime? seenAt;
  final String? waiterId;

  KotMaster({
    required this.id,
    required this.companyId,
    required this.billId,
    this.tableSessionId,
    this.tableName,
    this.coverId,
    this.coverNumber,
    required this.kotNumber,
    this.status = KotStatus.pending,
    required this.createdBy,
    this.isPrinted = false,
    this.items = const [],
    this.createdAt,
    this.kind = 'order',
    this.cancelReason,
    this.seenAt,
    this.waiterId,
  });

  bool get isCancel => kind == 'cancel';

  bool get allDone =>
      items.isNotEmpty &&
      items.every((i) => i.status == KotItemStatus.done || i.status == KotItemStatus.voided);

  factory KotMaster.fromJson(Map<String, dynamic> json) => KotMaster(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    billId: json['bill_id'] as String,
    tableSessionId: json['table_session_id'] as String?,
    tableName: json['table_session'] != null &&
            json['table_session']['table_master'] != null
        ? json['table_session']['table_master']['table_number'] as String?
        : null,
    coverId: json['cover_id'] as String?,
    coverNumber: json['table_cover'] != null
        ? json['table_cover']['cover_number'] as int?
        : null,
    kotNumber: json['kot_number'] as String? ?? '',
    status: json['status'] as String? ?? KotStatus.pending,
    createdBy: json['created_by'] as String? ?? '',
    isPrinted: json['is_printed'] as bool? ?? false,
    items: (json['kot_item'] as List<dynamic>?)
            ?.map((e) => KotItem.fromJson(e as Map<String, dynamic>))
            .toList() ??
        [],
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'] as String)
        : null,
    kind: json['kind'] as String? ?? 'order',
    cancelReason: json['cancel_reason'] as String?,
    seenAt: json['seen_at'] != null
        ? DateTime.tryParse(json['seen_at'] as String)
        : null,
    waiterId: json['waiter_id'] as String?,
  );
}

class KotItem {
  final String id;
  final String kotId;
  final String? billItemId;
  final String itemNameSnapshot; // from kot_item snapshot or bill_item join
  final int qty;
  final String? notes;
  String status;

  KotItem({
    required this.id,
    required this.kotId,
    this.billItemId,
    required this.itemNameSnapshot,
    this.qty = 1,
    this.notes,
    this.status = KotItemStatus.pending,
  });

  factory KotItem.fromJson(Map<String, dynamic> json) {
    final snap = json['item_name_snapshot'] as String?;
    final joined = json['bill_item'] != null
        ? (json['bill_item']['item_name_snapshot'] as String? ?? '')
        : '';
    return KotItem(
      id: json['id'] as String,
      kotId: json['kot_id'] as String,
      billItemId: json['bill_item_id'] as String?,
      itemNameSnapshot: (snap != null && snap.isNotEmpty) ? snap : joined,
      qty: (json['qty'] as num?)?.toInt() ?? 1,
      notes: json['notes'] as String?,
      status: json['status'] as String? ?? KotItemStatus.pending,
    );
  }
}

/// Represents one customer group at a table (a "cover")
class TableCover {
  final String id;
  final String tableSessionId;
  final String companyId;
  final int coverNumber;
  final String? label;
  final int pax;
  final String status; // 'active' | 'billed' | 'merged'
  final DateTime? createdAt;

  TableCover({
    required this.id,
    required this.tableSessionId,
    required this.companyId,
    required this.coverNumber,
    this.label,
    this.pax = 1,
    this.status = 'active',
    this.createdAt,
  });

  String get displayName =>
      (label != null && label!.isNotEmpty) ? label! : 'Cover $coverNumber';
  bool get isActive => status == 'active';
  bool get isBilled => status == 'billed';

  factory TableCover.fromJson(Map<String, dynamic> json) => TableCover(
    id: json['id'] as String,
    tableSessionId: json['table_session_id'] as String,
    companyId: json['company_id'] as String,
    coverNumber: json['cover_number'] as int,
    label: json['label'] as String?,
    pax: json['pax'] as int? ?? 1,
    status: json['status'] as String? ?? 'active',
    createdAt: json['created_at'] != null
        ? DateTime.parse(json['created_at'] as String)
        : null,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'table_session_id': tableSessionId,
    'company_id': companyId,
    'cover_number': coverNumber,
    'label': label,
    'pax': pax,
    'status': status,
  };
}

/// Cart item for the POS (local state before billing)
class CartItem {
  final Item item;
  final ItemVariant? variant;
  int qty;
  String? notes;
  final String? buffetSessionId;
  final BuffetCoverSelection? buffetSelection;

  CartItem({
    required this.item,
    this.variant,
    this.qty = 1,
    this.notes,
    this.buffetSessionId,
    this.buffetSelection,
  });

  bool get isBuffet => buffetSessionId != null;

  int get buffetTotalCovers =>
      buffetSelection?.breakdown.totalCovers ?? (isBuffet ? qty : 0);

  double get total => rate * qty;
  String get itemName =>
      (variant != null && !variant!.isDefaultName)
      ? variant!.variantName
      : item.itemName;

  /// Effective selling rate — delegates to the group so the variant's
  /// price-inheritance rule (override vs. group base rate) is applied in
  /// exactly one place.
  double get rate => item.effectiveRateFor(variant);

  CartItem copyWith({
    int? qty,
    String? notes,
    bool clearNotes = false,
  }) => CartItem(
    item: item,
    variant: variant,
    qty: qty ?? this.qty,
    notes: clearNotes ? null : (notes ?? this.notes),
    buffetSessionId: buffetSessionId,
    buffetSelection: buffetSelection,
  );

  Map<String, dynamic> toBillItemJson({String? fallbackNotes}) {
    String? effectiveNotes = notes;
    if (isBuffet &&
        buffetSelection != null &&
        !buffetSelection!.breakdown.isSimpleAdultOnly) {
      final bd = buffetSelection!.breakdown;
      final summary = bd.receiptSummary(
        session: buffetSelection!.session,
        compReason: buffetSelection!.compReason,
      );
      effectiveNotes = (notes != null && notes!.trim().isNotEmpty)
          ? '$summary | ${notes!.trim()}'
          : summary;
    } else {
      effectiveNotes = notes ?? fallbackNotes;
    }
    return {
      'item_id': isBuffet ? null : item.id,
      'variant_id': isBuffet ? null : variant?.id,
      'qty': qty,
      'rate': rate,
      'item_name': itemName,
      'hsn_code': variant?.hsnCode ?? item.hsnCode,
      'gst_rate': variant?.gstRate ?? item.gstRate,
      'is_taxable': item.isTaxable,
      'discount_item': 0,
      'notes': effectiveNotes,
    };
  }
}

// ─── ROLE MASTER ──────────────────────────────────────────────────────────────

/// A role definition stored in `role_master` table (RBAC layer).
/// Each company has its own role records. System roles (admin, owner) cannot
/// be deleted. The permissions here are the DEFAULT for every user assigned
/// this role — admins can override them per-user (UBAC via user_permission).
class AppRole {
  final String id;
  final String companyId;
  final String roleName;    // slug: 'admin', 'staff', 'manager', 'kitchen_master'
  final String displayName; // 'Admin', 'Staff', 'Manager', 'Kitchen Master'
  final String? description;
  final bool isSystem;      // system roles cannot be deleted
  final bool isActive;
  final DateTime? createdAt;

  // RBAC default permissions for this role
  final bool canViewDashboard;
  final bool canCreateBill;
  final bool canEditBill;
  final bool canCancelBill;
  final bool canApplyDiscount;
  final bool canManageItems;
  final bool canManageTables;
  final bool canViewReports;
  final bool canManageUsers;
  final bool canManageSettings;
  final bool canVoidItems;
  final bool canManageStock;
  final bool canManageRoles;

  const AppRole({
    required this.id,
    required this.companyId,
    required this.roleName,
    required this.displayName,
    this.description,
    this.isSystem = false,
    this.isActive = true,
    this.createdAt,
    this.canViewDashboard = false,
    this.canCreateBill = false,
    this.canEditBill = false,
    this.canCancelBill = false,
    this.canApplyDiscount = false,
    this.canManageItems = false,
    this.canManageTables = false,
    this.canViewReports = false,
    this.canManageUsers = false,
    this.canManageSettings = false,
    this.canVoidItems = false,
    this.canManageStock = false,
    this.canManageRoles = false,
  });

  factory AppRole.fromJson(Map<String, dynamic> json) => AppRole(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    roleName: json['role_name'] as String,
    displayName: json['display_name'] as String,
    description: json['description'] as String?,
    isSystem: json['is_system'] as bool? ?? false,
    isActive: json['is_active'] as bool? ?? true,
    createdAt: json['created_at'] != null
        ? DateTime.tryParse(json['created_at'] as String)
        : null,
    canViewDashboard: json['can_view_dashboard'] as bool? ?? false,
    canCreateBill: json['can_create_bill'] as bool? ?? false,
    canEditBill: json['can_edit_bill'] as bool? ?? false,
    canCancelBill: json['can_cancel_bill'] as bool? ?? false,
    canApplyDiscount: json['can_apply_discount'] as bool? ?? false,
    canManageItems: json['can_manage_items'] as bool? ?? false,
    canManageTables: json['can_manage_tables'] as bool? ?? false,
    canViewReports: json['can_view_reports'] as bool? ?? false,
    canManageUsers: json['can_manage_users'] as bool? ?? false,
    canManageSettings: json['can_manage_settings'] as bool? ?? false,
    canVoidItems: json['can_void_items'] as bool? ?? false,
    canManageStock: json['can_manage_stock'] as bool? ?? false,
    canManageRoles: json['can_manage_roles'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'company_id': companyId,
    'role_name': roleName,
    'display_name': displayName,
    'description': description,
    'is_system': isSystem,
    'is_active': isActive,
    'can_view_dashboard': canViewDashboard,
    'can_create_bill': canCreateBill,
    'can_edit_bill': canEditBill,
    'can_cancel_bill': canCancelBill,
    'can_apply_discount': canApplyDiscount,
    'can_manage_items': canManageItems,
    'can_manage_tables': canManageTables,
    'can_view_reports': canViewReports,
    'can_manage_users': canManageUsers,
    'can_manage_settings': canManageSettings,
    'can_void_items': canVoidItems,
    'can_manage_stock': canManageStock,
    'can_manage_roles': canManageRoles,
  };

  AppRole copyWith({
    String? id,
    String? companyId,
    String? roleName,
    String? displayName,
    String? description,
    bool? isSystem,
    bool? isActive,
    bool? canViewDashboard,
    bool? canCreateBill,
    bool? canEditBill,
    bool? canCancelBill,
    bool? canApplyDiscount,
    bool? canManageItems,
    bool? canManageTables,
    bool? canViewReports,
    bool? canManageUsers,
    bool? canManageSettings,
    bool? canVoidItems,
    bool? canManageStock,
    bool? canManageRoles,
  }) => AppRole(
    id: id ?? this.id,
    companyId: companyId ?? this.companyId,
    roleName: roleName ?? this.roleName,
    displayName: displayName ?? this.displayName,
    description: description ?? this.description,
    isSystem: isSystem ?? this.isSystem,
    isActive: isActive ?? this.isActive,
    createdAt: createdAt,
    canViewDashboard: canViewDashboard ?? this.canViewDashboard,
    canCreateBill: canCreateBill ?? this.canCreateBill,
    canEditBill: canEditBill ?? this.canEditBill,
    canCancelBill: canCancelBill ?? this.canCancelBill,
    canApplyDiscount: canApplyDiscount ?? this.canApplyDiscount,
    canManageItems: canManageItems ?? this.canManageItems,
    canManageTables: canManageTables ?? this.canManageTables,
    canViewReports: canViewReports ?? this.canViewReports,
    canManageUsers: canManageUsers ?? this.canManageUsers,
    canManageSettings: canManageSettings ?? this.canManageSettings,
    canVoidItems: canVoidItems ?? this.canVoidItems,
    canManageStock: canManageStock ?? this.canManageStock,
    canManageRoles: canManageRoles ?? this.canManageRoles,
  );

  /// Convert this role's defaults into a UserPermission for a specific user.
  UserPermission toUserPermission(String userId) => UserPermission(
    userId: userId,
    canViewDashboard: canViewDashboard,
    canCreateBill: canCreateBill,
    canEditBill: canEditBill,
    canCancelBill: canCancelBill,
    canApplyDiscount: canApplyDiscount,
    canManageItems: canManageItems,
    canManageTables: canManageTables,
    canViewReports: canViewReports,
    canManageUsers: canManageUsers,
    canManageSettings: canManageSettings,
    canVoidItems: canVoidItems,
    canManageStock: canManageStock,
    canManageRoles: canManageRoles,
  );
}
