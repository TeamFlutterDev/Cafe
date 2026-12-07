/// Master lists that replace free-text labels:
/// - [ItemCategory] replaces the typed `item_master.section_label`.
/// - [TableSection] replaces the typed `table_master.section`.
///
/// The old text columns are still written (with the chosen name) so screens
/// that read them keep working.
library;

const int kMasterNameMaxLength = 40;

class ItemCategory {
  const ItemCategory({
    required this.id,
    required this.companyId,
    required this.name,
    this.color,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String companyId;
  final String name;

  /// Hex colour like `#EA580C`, or null.
  final String? color;
  final int sortOrder;
  final bool isActive;

  factory ItemCategory.fromJson(Map<String, dynamic> json) => ItemCategory(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    color: json['color'] as String?,
    sortOrder: json['sort_order'] as int? ?? 0,
    isActive: json['is_active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'color': color,
    'sort_order': sortOrder,
    'is_active': isActive,
  };

  ItemCategory copyWith({
    String? name,
    String? color,
    int? sortOrder,
    bool? isActive,
  }) => ItemCategory(
    id: id,
    companyId: companyId,
    name: name ?? this.name,
    color: color ?? this.color,
    sortOrder: sortOrder ?? this.sortOrder,
    isActive: isActive ?? this.isActive,
  );
}

class TableSection {
  const TableSection({
    required this.id,
    required this.companyId,
    required this.name,
    this.sortOrder = 0,
    this.isActive = true,
  });

  final String id;
  final String companyId;
  final String name;
  final int sortOrder;
  final bool isActive;

  factory TableSection.fromJson(Map<String, dynamic> json) => TableSection(
    id: json['id'] as String,
    companyId: json['company_id'] as String,
    name: json['name'] as String,
    sortOrder: json['sort_order'] as int? ?? 0,
    isActive: json['is_active'] as bool? ?? true,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'company_id': companyId,
    'name': name.trim(),
    'sort_order': sortOrder,
    'is_active': isActive,
  };

  TableSection copyWith({String? name, int? sortOrder, bool? isActive}) =>
      TableSection(
        id: id,
        companyId: companyId,
        name: name ?? this.name,
        sortOrder: sortOrder ?? this.sortOrder,
        isActive: isActive ?? this.isActive,
      );
}

/// Returns an error message, or null when [name] is acceptable.
/// Duplicates are matched ignoring case and surrounding spaces; when editing,
/// pass [currentName] so keeping the same name is allowed.
String? validateMasterName(
  String name,
  Iterable<String> existing, {
  String? currentName,
}) {
  final clean = name.trim();
  if (clean.isEmpty) return 'Enter a name';
  if (clean.length > kMasterNameMaxLength) return 'Keep it under 40 letters';
  final key = clean.toLowerCase();
  if (currentName != null && currentName.trim().toLowerCase() == key) {
    return null;
  }
  for (final e in existing) {
    if (e.trim().toLowerCase() == key) return '“${e.trim()}” already exists';
  }
  return null;
}

int _byOrderThenName(int ao, String an, int bo, String bn) {
  final byOrder = ao.compareTo(bo);
  return byOrder != 0 ? byOrder : an.toLowerCase().compareTo(bn.toLowerCase());
}

List<ItemCategory> sortedCategories(Iterable<ItemCategory> list) =>
    List.unmodifiable(
      [...list]..sort(
        (a, b) => _byOrderThenName(a.sortOrder, a.name, b.sortOrder, b.name),
      ),
    );

List<TableSection> sortedSections(Iterable<TableSection> list) =>
    List.unmodifiable(
      [...list]..sort(
        (a, b) => _byOrderThenName(a.sortOrder, a.name, b.sortOrder, b.name),
      ),
    );

/// True when an error means the Step 2 SQL hasn't been run yet (the new
/// table doesn't exist), so the UI can fall back to the old typed fields.
bool isMissingTableError(Object error) {
  final text = error.toString();
  return text.contains('PGRST205') ||
      text.contains('42P01') ||
      text.contains('does not exist') ||
      text.contains('Could not find the table');
}
