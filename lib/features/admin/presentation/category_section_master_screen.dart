import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/master_lists.dart';
import '../../../models/menu_timing.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';
import 'widgets/menu_timings_section.dart';
import '../../../core/access/access_guard.dart';

/// Categories, Sections & Menu Timings — the master lists that replace typing
/// a section name on every item group / table, plus Morning/Afternoon/Night
/// menu timings (locked preview: local_mode_setup ③).
///
/// Renaming a category or section also renames the old text label on every
/// linked item / table (done in the backend), so older screens stay correct.
class CategorySectionMasterScreen extends ConsumerStatefulWidget {
  const CategorySectionMasterScreen({super.key});

  @override
  ConsumerState<CategorySectionMasterScreen> createState() =>
      _CategorySectionMasterScreenState();
}

/// Swatches offered for categories (same set as the approved preview).
const _categoryColors = [
  '#EA580C',
  '#15803D',
  '#2563EB',
  '#DB2777',
  '#7C3AED',
  '#0D9488',
  '#CA8A04',
  '#57534E',
];

Color? _hex(String? hex) {
  if (hex == null) return null;
  final clean = hex.replaceFirst('#', '');
  if (clean.length != 6) return null;
  final v = int.tryParse(clean, radix: 16);
  return v == null ? null : Color(0xFF000000 | v);
}

/// One row as the shared list card needs it.
class _Row {
  const _Row({
    required this.id,
    required this.name,
    required this.isActive,
    required this.usage,
    this.color,
  });
  final String id;
  final String name;
  final bool isActive;
  final int usage;
  final String? color;
}

class _CategorySectionMasterScreenState
    extends ConsumerState<CategorySectionMasterScreen> {
  bool _loadingMaster = false;
  bool _sqlMissing = false;
  Object? _loadError;
  List<ItemCategory> _categories = const [];
  List<TableSection> _sections = const [];
  List<Map<String, dynamic>> _items = const [];
  List<Map<String, dynamic>> _tables = const [];

  bool _loadingTimings = false;
  bool _timingSqlMissing = false;
  Object? _timingLoadError;
  List<MenuSession> _sessions = const [];
  Map<String, Set<String>> _timingLinks = const {};

  bool _catFormOpen = false;
  ItemCategory? _editingCategory;
  bool _secFormOpen = false;
  TableSection? _editingSection;
  bool _savingCategory = false;
  bool _savingSection = false;
  int _mobileTab = 0; // 0: Categories, 1: Sections, 2: Menu Timings

  bool get _loading => _loadingMaster || _loadingTimings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? get _companyId => ref.read(authStateProvider).value?.companyId;

  Future<void> _load() async {
    final access = ref.read(currentAccessProvider);
    await Future.wait([
      if (access.can('cat.view')) _loadMasterLists(),
      if (access.can('mt.view')) _loadTimings(),
    ]);
  }

  Future<void> _loadMasterLists() async {
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() {
      _loadingMaster = true;
      _loadError = null;
    });
    try {
      final results = await Future.wait([
        Backend.getItemCategories(companyId),
        Backend.getTableSections(companyId),
        Backend.getItemGroups(companyId),
        Backend.getTables(companyId),
      ]).timeout(const Duration(seconds: 20));
      if (!mounted) return;
      setState(() {
        _sqlMissing = false;
        _categories = sortedCategories(results[0].map(ItemCategory.fromJson));
        _sections = sortedSections(results[1].map(TableSection.fromJson));
        _items = results[2];
        _tables = results[3];
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        if (isMissingTableError(e)) {
          _sqlMissing = true;
        } else {
          _loadError = e;
        }
      });
    } finally {
      if (mounted) setState(() => _loadingMaster = false);
    }
  }

  Future<void> _loadTimings() async {
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() {
      _loadingTimings = true;
      _timingLoadError = null;
    });
    try {
      final results = await Future.wait([
        Backend.getMenuSessions(companyId),
        Backend.getItemMenuSessions(companyId),
      ]).timeout(const Duration(seconds: 20));
      final links = <String, Set<String>>{};
      for (final r in results[1]) {
        (links[r['item_id'] as String] ??= {}).add(
          r['menu_session_id'] as String,
        );
      }
      if (!mounted) return;
      setState(() {
        _timingSqlMissing = false;
        _sessions = MenuTimingData(
          sessions: results[0].map(MenuSession.fromJson),
          itemSessions: const {},
        ).sessions;
        _timingLinks = links;
      });
    } on Object catch (e) {
      if (!mounted) return;
      setState(() {
        if (isMissingTableError(e)) {
          _timingSqlMissing = true;
        } else {
          _timingLoadError = e;
        }
      });
    } finally {
      if (mounted) setState(() => _loadingTimings = false);
    }
  }

  // ─── usage counts (linked by id, or by the old text for unlinked rows) ───

  int _usage(
    List<Map<String, dynamic>> rows, {
    required String id,
    required String name,
    required String idKey,
    required String textKey,
  }) {
    final key = name.trim().toLowerCase();
    return rows.where((r) {
      final linked = r[idKey] as String?;
      if (linked != null) return linked == id;
      return ((r[textKey] as String?) ?? '').trim().toLowerCase() == key;
    }).length;
  }

  List<_Row> get _categoryRows => [
    for (final c in _categories)
      _Row(
        id: c.id,
        name: c.name,
        isActive: c.isActive,
        color: c.color,
        usage: _usage(
          _items,
          id: c.id,
          name: c.name,
          idKey: 'category_id',
          textKey: 'section_label',
        ),
      ),
  ];

  List<_Row> get _sectionRows => [
    for (final s in _sections)
      _Row(
        id: s.id,
        name: s.name,
        isActive: s.isActive,
        usage: _usage(
          _tables,
          id: s.id,
          name: s.name,
          idKey: 'section_id',
          textKey: 'section',
        ),
      ),
  ];

  // ─── saving ───

  Future<bool> _run(Future<void> Function() action, String done) async {
    try {
      await safeApiCall(action, timeout: const Duration(seconds: 20));
      if (mounted) AppFeedback.success(context, done);
      return true;
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
      return false;
    }
  }

  Future<void> _openCategoryForm(ItemCategory? existing) async {
    if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
    setState(() {
      _catFormOpen = true;
      _editingCategory = existing;
    });
  }

  Future<void> _saveCategory(_EditResult result) async {
    if (_savingCategory) return;
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() => _savingCategory = true);
    try {
      if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
      final existing = _editingCategory;
      final saved =
          existing?.copyWith(
            name: result.name,
            color: result.color,
            isActive: result.isActive,
          ) ??
          ItemCategory(
            id: const Uuid().v4(),
            companyId: companyId,
            name: result.name,
            color: result.color,
            isActive: result.isActive,
            sortOrder: _categories.length + 1,
          );
      final ok = await _run(
        () => Backend.saveItemCategory(saved.toJson()),
        'Category “${saved.name}” saved',
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _catFormOpen = false;
          _editingCategory = null;
        });
        ref.invalidate(itemCategoriesProvider(companyId));
        await _load();
      }
    } finally {
      if (mounted) setState(() => _savingCategory = false);
    }
  }

  Future<void> _openSectionForm(TableSection? existing) async {
    if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
    setState(() {
      _secFormOpen = true;
      _editingSection = existing;
    });
  }

  Future<void> _saveSection(_EditResult result) async {
    if (_savingSection) return;
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() => _savingSection = true);
    try {
      if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
      final existing = _editingSection;
      final saved =
          existing?.copyWith(name: result.name, isActive: result.isActive) ??
          TableSection(
            id: const Uuid().v4(),
            companyId: companyId,
            name: result.name,
            isActive: result.isActive,
            sortOrder: _sections.length + 1,
          );
      final ok = await _run(
        () => Backend.saveTableSection(saved.toJson()),
        'Section “${saved.name}” saved',
      );
      if (!mounted) return;
      if (ok) {
        setState(() {
          _secFormOpen = false;
          _editingSection = null;
        });
        await _load();
      }
    } finally {
      if (mounted) setState(() => _savingSection = false);
    }
  }

  /// Moves a row ([to] is already adjusted for the removed row) and saves the
  /// new order of every row whose position changed.
  Future<void> _reorderCategories(int from, int to) async {
    if (_savingCategory) return;
    setState(() => _savingCategory = true);
    try {
      if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
      final before = _categories;
      final list = [...before];
      final moved = list.removeAt(from);
      list.insert(to, moved);
      final renumbered = [
        for (var i = 0; i < list.length; i++) list[i].copyWith(sortOrder: i + 1),
      ];
      setState(() => _categories = List.unmodifiable(renumbered));
      final changed = renumbered.where(
        (c) => before.firstWhere((b) => b.id == c.id).sortOrder != c.sortOrder,
      );
      final ok = await _run(
        () =>
            Future.wait(changed.map((c) => Backend.saveItemCategory(c.toJson()))),
        'Order saved',
      );
      if (!ok && mounted) setState(() => _categories = before);
    } finally {
      if (mounted) setState(() => _savingCategory = false);
    }
  }

  Future<void> _reorderSections(int from, int to) async {
    if (_savingSection) return;
    setState(() => _savingSection = true);
    try {
      if (!await ensureAccess(context, 'cat.edit') || !mounted) return;
      final before = _sections;
      final list = [...before];
      final moved = list.removeAt(from);
      list.insert(to, moved);
      final renumbered = [
        for (var i = 0; i < list.length; i++) list[i].copyWith(sortOrder: i + 1),
      ];
      setState(() => _sections = List.unmodifiable(renumbered));
      final changed = renumbered.where(
        (s) => before.firstWhere((b) => b.id == s.id).sortOrder != s.sortOrder,
      );
      final ok = await _run(
        () =>
            Future.wait(changed.map((s) => Backend.saveTableSection(s.toJson()))),
        'Order saved',
      );
      if (!ok && mounted) setState(() => _sections = before);
    } finally {
      if (mounted) setState(() => _savingSection = false);
    }
  }

  // ─── UI ───

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final access = ref.watch(currentAccessProvider);
    final canView = access.can('cat.view');
    final showCategories = canView;
    final showSections = canView;
    final showTimings = access.can('mt.view');

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= 1000;
            final isMobile = c.maxWidth < 600;
            final pad = isMobile ? 12.0 : 36.0;
            final categories = _MasterListCard(
              title: 'Categories',
              subtitle:
                  'Groups items on the menu. Replaces typing a “Section” '
                  'on each item group.',
              unit: 'items',
              rows: _categoryRows,
              editingId: _catFormOpen ? _editingCategory?.id : null,
              onAdd: () => _openCategoryForm(null),
              onEdit: (id) =>
                  _openCategoryForm(_categories.firstWhere((x) => x.id == id)),
              onReorder: _reorderCategories,
              inlineForm: _catFormOpen
                  ? _InlineMasterForm(
                      key: ValueKey('cat-${_editingCategory?.id ?? 'new'}'),
                      title: _editingCategory == null
                          ? 'New category'
                          : 'Edit category',
                      nameLabel: 'Category name',
                      initialName: _editingCategory?.name ?? '',
                      initialActive: _editingCategory?.isActive ?? true,
                      initialColor:
                          _editingCategory?.color ?? _categoryColors.first,
                      colors: _categoryColors,
                      existingNames: _categories.map((c) => c.name),
                      saving: _savingCategory,
                      onCancel: () => setState(() {
                        _catFormOpen = false;
                        _editingCategory = null;
                      }),
                      onSave: _saveCategory,
                    )
                  : null,
            );
            final sections = _MasterListCard(
              title: 'Sections',
              subtitle:
                  'Floor areas like AC Hall or Garden. Used by tables, the '
                  'floor view and reports.',
              unit: 'tables',
              rows: _sectionRows,
              editingId: _secFormOpen ? _editingSection?.id : null,
              onAdd: () => _openSectionForm(null),
              onEdit: (id) =>
                  _openSectionForm(_sections.firstWhere((x) => x.id == id)),
              onReorder: _reorderSections,
              inlineForm: _secFormOpen
                  ? _InlineMasterForm(
                      key: ValueKey('sec-${_editingSection?.id ?? 'new'}'),
                      title: _editingSection == null
                          ? 'New section'
                          : 'Edit section',
                      nameLabel: 'Section name',
                      initialName: _editingSection?.name ?? '',
                      initialActive: _editingSection?.isActive ?? true,
                      existingNames: _sections.map((s) => s.name),
                      saving: _savingSection,
                      onCancel: () => setState(() {
                        _secFormOpen = false;
                        _editingSection = null;
                      }),
                      onSave: _saveSection,
                    )
                  : null,
            );
            final cards = [
              if (showCategories) categories,
              if (showSections) sections,
            ];
            final mobileTabs = <(String, Widget)>[
              if (showCategories)
                (
                  'Categories (${_categories.length})',
                  (_loadingMaster && _categories.isEmpty)
                      ? const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _sqlMissing
                      ? const _SqlMissingCard()
                      : _loadError != null
                      ? _ErrorCard(error: _loadError!, onRetry: _loadMasterLists)
                      : categories,
                ),
              if (showSections)
                (
                  'Sections (${_sections.length})',
                  (_loadingMaster && _sections.isEmpty)
                      ? const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : _sqlMissing
                      ? const _SqlMissingCard()
                      : _loadError != null
                      ? _ErrorCard(error: _loadError!, onRetry: _loadMasterLists)
                      : sections,
                ),
              if (showTimings)
                (
                  'Menu Timings (${_sessions.length})',
                  MenuTimingsSection(
                    companyId: _companyId,
                    sessions: _sessions,
                    links: _timingLinks,
                    loading: _loadingTimings,
                    sqlMissing: _timingSqlMissing,
                    loadError: _timingLoadError,
                    onReload: _loadTimings,
                  ),
                ),
            ];
            final activeMobileTab = mobileTabs.isEmpty
                ? 0
                : _mobileTab.clamp(0, mobileTabs.length - 1);

            return RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  isMobile ? 12 : 24,
                  pad,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  AdminPageHeader(
                    title: 'Categories & Sections',
                    subtitle:
                        'Pick-lists for item groups and tables, plus menu '
                        'timings.',
                    actions: [
                      AdminButton(
                        label: 'Refresh',
                        icon: Icons.refresh_rounded,
                        onPressed: _loading ? null : _load,
                      ),
                    ],
                  ),
                  SizedBox(height: isMobile ? 12 : 20),
                  if (isMobile && mobileTabs.isNotEmpty) ...[
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: t.border),
                      ),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            for (var i = 0; i < mobileTabs.length; i++) ...[
                              InkWell(
                                onTap: () => setState(() => _mobileTab = i),
                                borderRadius: BorderRadius.circular(9),
                                child: Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  decoration: BoxDecoration(
                                    color: activeMobileTab == i
                                        ? AdminTokens.primary
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(9),
                                  ),
                                  child: Text(
                                    mobileTabs[i].$1,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: activeMobileTab == i
                                          ? Colors.white
                                          : t.muted,
                                    ),
                                  ),
                                ),
                              ),
                              if (i < mobileTabs.length - 1)
                                const SizedBox(width: 4),
                            ],
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    mobileTabs[activeMobileTab].$2,
                  ] else ...[
                    if (showCategories || showSections) ...[
                      if (_loadingMaster &&
                          _categories.isEmpty &&
                          _sections.isEmpty)
                        const Padding(
                          padding: EdgeInsets.all(40),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      else if (_sqlMissing)
                        const _SqlMissingCard()
                      else if (_loadError != null)
                        _ErrorCard(
                          error: _loadError!,
                          onRetry: _loadMasterLists,
                        )
                      else if (wide && cards.length == 2)
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: cards[0]),
                            const SizedBox(width: 20),
                            Expanded(child: cards[1]),
                          ],
                        )
                      else
                        for (var i = 0; i < cards.length; i++) ...[
                          if (i > 0) const SizedBox(height: 20),
                          cards[i],
                        ],
                      if (showTimings) const SizedBox(height: 20),
                    ],
                    if (showTimings)
                      MenuTimingsSection(
                        companyId: _companyId,
                        sessions: _sessions,
                        links: _timingLinks,
                        loading: _loadingTimings,
                        sqlMissing: _timingSqlMissing,
                        loadError: _timingLoadError,
                        onReload: _loadTimings,
                      ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

// ─── Shared list card ────────────────────────────────────────────────────────

class _MasterListCard extends StatelessWidget {
  const _MasterListCard({
    required this.title,
    required this.subtitle,
    required this.unit,
    required this.rows,
    required this.onAdd,
    required this.onEdit,
    required this.onReorder,
    this.editingId,
    this.inlineForm,
  });

  final String title;
  final String subtitle;
  final String unit;
  final List<_Row> rows;
  final VoidCallback onAdd;
  final ValueChanged<String> onEdit;
  final void Function(int from, int to) onReorder;
  final String? editingId;
  final Widget? inlineForm;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: Text(title, style: adminHeadingStyle(t))),
              AdminButton(
                label: 'Add',
                icon: Icons.add_rounded,
                primary: true,
                onPressed: onAdd,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 14),
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 24),
              child: Text(
                'Nothing yet. Tap Add to create the first one.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
            )
          else
            ReorderableListView(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              buildDefaultDragHandles: false,
              onReorderItem: onReorder,
              children: [
                for (var i = 0; i < rows.length; i++)
                  _rowTile(context, t, rows[i], i),
              ],
            ),
          if (inlineForm != null) ...[
            const SizedBox(height: 14),
            inlineForm!,
          ],
        ],
      ),
    );
  }

  Widget _rowTile(BuildContext context, AdminTokens t, _Row r, int index) {
    final swatch = _hex(r.color);
    final selected = editingId == r.id;
    return Padding(
      key: ValueKey(r.id),
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: selected
            ? t.accentTint
            : (r.isActive ? t.surface : t.subtle),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: selected ? t.accentText : t.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onEdit(r.id),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(6, 8, 12, 8),
            child: Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Tooltip(
                    message: 'Drag to reorder',
                    child: Padding(
                      padding: const EdgeInsets.all(6),
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: 18,
                        color: t.muted,
                      ),
                    ),
                  ),
                ),
                if (swatch != null) ...[
                  Container(
                    width: 20,
                    height: 20,
                    decoration: BoxDecoration(
                      color: swatch,
                      borderRadius: BorderRadius.circular(6),
                    ),
                  ),
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Text(
                    r.name,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: r.isActive ? t.text : t.muted,
                    ),
                  ),
                ),
                if (!r.isActive)
                  Container(
                    margin: const EdgeInsets.only(right: 8),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color: t.accentTint,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'Hidden',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: t.accentText,
                      ),
                    ),
                  ),
                Text(
                  '${r.usage} $unit',
                  style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                ),
                const SizedBox(width: 6),
                Icon(Icons.edit_rounded, size: 16, color: t.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Add / edit dialog ───────────────────────────────────────────────────────

class _EditResult {
  const _EditResult(this.name, this.isActive, this.color);
  final String name;
  final bool isActive;
  final String? color;
}

class _InlineMasterForm extends StatefulWidget {
  const _InlineMasterForm({
    super.key,
    required this.title,
    required this.nameLabel,
    required this.initialName,
    required this.initialActive,
    required this.existingNames,
    required this.saving,
    required this.onCancel,
    required this.onSave,
    this.initialColor,
    this.colors,
  });

  final String title;
  final String nameLabel;
  final String initialName;
  final bool initialActive;
  final Iterable<String> existingNames;
  final bool saving;
  final VoidCallback onCancel;
  final ValueChanged<_EditResult> onSave;
  final String? initialColor;
  final List<String>? colors;

  @override
  State<_InlineMasterForm> createState() => _InlineMasterFormState();
}

class _InlineMasterFormState extends State<_InlineMasterForm> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initialName);
  late bool _active = widget.initialActive;
  late String? _color = widget.initialColor;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _submit() {
    if (widget.saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    widget.onSave(_EditResult(_name.text.trim(), _active, _color));
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final colors = widget.colors;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: t.subtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Form(
        key: _formKey,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.title, style: adminHeadingStyle(t)),
            const SizedBox(height: 12),
            AdminTextField(
              label: widget.nameLabel,
              controller: _name,
              maxLength: kMasterNameMaxLength,
              validator: (v) => validateMasterName(
                v ?? '',
                widget.existingNames,
                currentName: widget.initialName.isEmpty
                    ? null
                    : widget.initialName,
              ),
            ),
            if (colors != null) ...[
              const SizedBox(height: 8),
              Text('COLOUR', style: adminLabelStyle(t)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final hex in colors)
                    Semantics(
                      label: 'Colour $hex',
                      selected: _color == hex,
                      button: true,
                      child: ExcludeFocus(child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () => setState(() => _color = hex),
                        child: Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: _hex(hex),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: _color == hex
                                  ? t.text
                                  : Colors.transparent,
                              width: 2.5,
                            ),
                          ),
                        ),
                      )),
                    ),
                ],
              ),
            ],
            const SizedBox(height: 14),
            AdminSwitchTile(
              title: 'Active',
              subtitle:
                  'Hidden entries stay on old records but can’t be '
                  'picked for new ones',
              value: _active,
              onChanged: (v) => setState(() => _active = v),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                AdminButton(
                  label: 'Cancel',
                  onPressed: widget.saving ? null : widget.onCancel,
                ),
                const SizedBox(width: 8),
                AdminButton(
                  label: 'Save',
                  primary: true,
                  loading: widget.saving,
                  onPressed: widget.saving ? null : _submit,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

// ─── States ──────────────────────────────────────────────────────────────────

class _SqlMissingCard extends StatelessWidget {
  const _SqlMissingCard();

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.storage_rounded, size: 32, color: t.accentText),
          const SizedBox(height: 12),
          Text('Database update needed', style: adminHeadingStyle(t)),
          const SizedBox(height: 6),
          Text(
            'Run the “Step 2 — Categories & Sections” SQL in Supabase → '
            'SQL Editor, then tap Refresh.\n'
            'It is in docs/superpowers/specs/'
            '2026-12-05-supabase-additive-changes.md, section 11.\n\n'
            'Until then, item groups and tables keep using the typed '
            'section field as before.',
            style: GoogleFonts.inter(fontSize: 13, height: 1.5, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.error, required this.onRetry});
  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Couldn’t load the lists', style: adminHeadingStyle(t)),
          const SizedBox(height: 6),
          Text(
            'Check the internet connection and try again.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 14),
          AdminButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
