import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/utils/network_check.dart' as net;
import '../../../models/master_lists.dart';
import '../../../models/models.dart';
import '../../../models/waiter.dart';
import '../../../providers/providers.dart';
import 'table_order_logic.dart';
import 'widgets/admin_ui.dart';
import '../../../core/access/access_guard.dart';

/// Table Master — create and edit dining tables (table layout management).
///
/// Occupied tables (those with an open session) are locked from editing so a
/// table can't be renamed/resized mid-service. Follows the app's standard
/// network → loading → error-with-retry pattern.
class TableMasterScreen extends ConsumerStatefulWidget {
  const TableMasterScreen({super.key, this.hasNetworkCheck});

  final Future<bool> Function()? hasNetworkCheck;

  @override
  ConsumerState<TableMasterScreen> createState() => _TableMasterScreenState();
}

class _TableMasterScreenState extends ConsumerState<TableMasterScreen> {
  bool _isLoading = false;
  bool _reordering = false;
  List<CafeTable> _tables = [];
  List<UserProfile> _waiters = [];

  /// Section pick-list. Empty until the Step 2 SQL is run — the editor then
  /// keeps the old typed field with preset chips.
  List<TableSection> _sections = const [];
  Object? _loadError;

  // Common section presets surfaced as quick-pick chips in the editor.
  static const _sectionPresets = [
    'Main',
    'AC',
    'Non-AC',
    'Family',
    'Garden',
    'Rooftop',
    'Balcony',
  ];

  @override
  void initState() {
    super.initState();
    _loadTables();
  }

  // ─── Network ───────────────────────────────────────────────────────────────

  Future<bool> _hasNetwork() =>
      (widget.hasNetworkCheck ?? net.hasNetwork)();

  Future<bool> _checkNetworkAndWarn() async {
    if (!await _hasNetwork()) {
      _showError('No internet connection. Check your network and retry.');
      return false;
    }
    return true;
  }

  // ─── Data ──────────────────────────────────────────────────────────────────

  // No `_isLoading` guard: _saveTable reloads while it is still true.
  Future<void> _loadTables() async {
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      if (!await _hasNetwork()) throw const SocketException('offline');
      final user = ref.read(authStateProvider).value;
      if (user == null) return;
      final results = await Future.wait<dynamic>([
        Backend.getTables(user.companyId).timeout(const Duration(seconds: 15)),
        _loadSections(user.companyId).timeout(const Duration(seconds: 15)),
        Backend.getUsersForCompany(
          user.companyId,
        ).timeout(const Duration(seconds: 15)),
      ]);
      if (!mounted) return;
      final data = results[0] as List<Map<String, dynamic>>;
      final sections = results[1] as List<TableSection>;
      final usersRaw = results[2] as List<Map<String, dynamic>>;
      setState(() {
        _tables = data.map((e) => CafeTable.fromJson(e)).toList()
          ..sort(_compareTables);
        _sections = sections;
        _waiters = activeWaitersFrom(usersRaw.map(UserProfile.fromJson));
      });
    } on TimeoutException {
      if (mounted) setState(() => _loadError = 'timeout');
    } on SocketException {
      if (mounted) setState(() => _loadError = 'network');
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// Sort order first (when set), then numeric-aware so Table 2 comes before Table 10.
  int _compareTables(CafeTable a, CafeTable b) =>
      compareCafeTablesBySectionAndOrder(a, b);

  bool _isDuplicateTableError(Object e) {
    final msg = '$e'.toLowerCase();
    return msg.contains('duplicate') ||
        msg.contains('uq_table_company_number') ||
        msg.contains('23505') ||
        msg.contains('unique');
  }

  Future<void> _persistSortOrderUpdates(List<TableOrderShift> shifts) async {
    if (shifts.isEmpty) return;
    await Future.wait(
      shifts.map(
        (s) => Backend.updateTable(
          id: s.table.id,
          tableNumber: s.table.tableNumber,
          section: normalizeTableSection(s.table.section),
          sectionId:
              s.table.sectionId ?? _sectionIdFor(normalizeTableSection(s.table.section)),
          sortOrder: s.newOrder,
          seatingCapacity: s.table.seatingCapacity,
          isActive: s.table.isActive,
        ).timeout(const Duration(seconds: 15)),
      ),
    );
  }

  String? _sectionIdFor(String name) {
    final key = name.trim().toLowerCase();
    for (final s in _sections) {
      if (s.name.trim().toLowerCase() == key) return s.id;
    }
    return null;
  }

  /// Loads the section pick-list; empty (old typed field) when the sections
  /// table doesn't exist yet.
  Future<List<TableSection>> _loadSections(String companyId) async {
    try {
      final rows = await Backend.getTableSections(companyId);
      return sortedSections(rows.map(TableSection.fromJson));
    } on Exception catch (e) {
      if (isMissingTableError(e)) return const [];
      rethrow;
    }
  }

  /// Returns true when the table was saved, false on any failure (network,
  /// occupancy conflict, server error) so the editor can stay open.
  Future<bool> _saveTable({
    CafeTable? existing,
    required String tableNumber,
    required String section,
    required int capacity,
    required int sortOrder,
    required String? allocatedWaiterId,
    required bool isActive,
  }) async {
    if (_isLoading) return false;
    setState(() => _isLoading = true);
    try {
      if (!await ensureAccess(context, 'tm.edit') || !mounted) return false;
      if (allocatedWaiterId != existing?.allocatedWaiterId) {
        if (!await ensureAccess(context, 'tm.alloc') || !mounted) return false;
      }
      if (!await _checkNetworkAndWarn()) return false;

      final user = ref.read(authStateProvider).value;
      if (user == null) return false;

      // Refresh latest tables so concurrent duplicate numbers & order shifts
      // from other terminals are accounted for accurately.
      final latestRows = await Backend.getTables(
        user.companyId,
      ).timeout(const Duration(seconds: 15));
      final latestTables = latestRows.map(CafeTable.fromJson).toList()
        ..sort(_compareTables);

      final normalizedNumber = tableNumber.trim().toLowerCase();
      final duplicate = latestTables.any(
        (t) =>
            t.id != existing?.id &&
            t.tableNumber.trim().toLowerCase() == normalizedNumber,
      );
      if (duplicate) {
        _showError('Table "$tableNumber" already exists.');
        await _loadTables();
        return false;
      }

      // Re-verify occupancy server-side before editing — the table may have
      // been seated since the list was loaded.
      if (existing != null) {
        final occupied = await Backend.isTableOccupied(
          existing.id,
        ).timeout(const Duration(seconds: 10));
        if (occupied) {
          _showError(
            '${existing.tableName} is occupied — finish the order '
            'before editing.',
          );
          await _loadTables(); // reflect the new occupancy in the list
          return false;
        }
      }

      final normalizedSection = normalizeTableSection(section);
      var effectiveOrder = sortOrder;
      if (existing == null && effectiveOrder <= 0) {
        final secKey = normalizedSection.toLowerCase();
        var maxOrder = 0;
        for (final t in latestTables) {
          if (normalizeTableSection(t.section).toLowerCase() == secKey &&
              t.sortOrder > maxOrder) {
            maxOrder = t.sortOrder;
          }
        }
        if (maxOrder > 0) effectiveOrder = maxOrder + 1;
      }

      final shifts = computeTableOrderUpdates(
        allTables: latestTables,
        section: normalizedSection,
        targetOrder: effectiveOrder,
        existing: existing,
      );
      await _persistSortOrderUpdates(shifts);

      if (existing != null) {
        await Backend.updateTable(
          id: existing.id,
          tableNumber: tableNumber,
          section: normalizedSection,
          sectionId: _sectionIdFor(normalizedSection),
          allocatedWaiterId: allocatedWaiterId,
          setAllocatedWaiter: true,
          sortOrder: effectiveOrder,
          seatingCapacity: capacity,
          isActive: isActive,
        ).timeout(const Duration(seconds: 15));
      } else {
        await Backend.createTable(
          companyId: user.companyId,
          tableNumber: tableNumber,
          section: normalizedSection,
          sectionId: _sectionIdFor(normalizedSection),
          allocatedWaiterId: allocatedWaiterId,
          sortOrder: effectiveOrder,
          seatingCapacity: capacity,
          isActive: isActive,
        ).timeout(const Duration(seconds: 15));
      }

      if (mounted) {
        final shiftSuffix = shifts.isEmpty
            ? ''
            : ' Shifted ${shifts.length} ${shifts.length == 1 ? 'table' : 'tables'}.';
        _showSuccess(
          existing == null
              ? 'Table "$tableNumber" added.$shiftSuffix'
              : 'Table "$tableNumber" updated.$shiftSuffix',
        );
      }
      // Refresh both this screen and the live Tables screen.
      ref.invalidate(tablesProvider(user.companyId));
      await _loadTables();
      return true;
    } on TimeoutException {
      _showError('Request timed out. Check your connection.');
    } on SocketException {
      _showError('Network error. Check your connection.');
    } catch (e) {
      if (_isDuplicateTableError(e)) {
        _showError('Table "$tableNumber" already exists.');
      } else {
        _showError('Failed to save: $e');
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
    return false;
  }

  Future<void> _reorderSectionTable(
    List<CafeTable> sectionTables,
    CafeTable dragged,
    int toIndex,
  ) async {
    if (_reordering || _isLoading) return;
    final fromIndex = sectionTables.indexWhere((t) => t.id == dragged.id);
    if (fromIndex < 0 || fromIndex == toIndex) return;

    final shifts = computeSectionDragUpdates(
      sectionTables: sectionTables,
      fromIndex: fromIndex,
      toIndex: toIndex,
    );
    if (shifts.isEmpty) return;

    setState(() => _reordering = true);
    final before = _tables;
    try {
      if (!await ensureAccess(context, 'tm.edit') || !mounted) return;
      if (!await _checkNetworkAndWarn()) return;
      final user = ref.read(authStateProvider).value;
      if (user == null) return;

      final byId = {for (final s in shifts) s.table.id: s.newOrder};
      setState(() {
        _tables = [
          for (final t in before)
            byId.containsKey(t.id) ? t.copyWith(sortOrder: byId[t.id]) : t,
        ]..sort(_compareTables);
      });

      await _persistSortOrderUpdates(shifts);
      ref.invalidate(tablesProvider(user.companyId));
      if (mounted) {
        _showSuccess(
          '${dragged.tableNumber} moved to Order #${toIndex + 1}.',
        );
      }
    } on TimeoutException {
      if (mounted) setState(() => _tables = before);
      _showError('Request timed out while saving table order.');
    } on SocketException {
      if (mounted) setState(() => _tables = before);
      _showError('Network error while saving table order.');
    } catch (e) {
      if (mounted) setState(() => _tables = before);
      _showError('Failed to save order: $e');
    } finally {
      if (mounted) setState(() => _reordering = false);
    }
  }

  // ─── Feedback ──────────────────────────────────────────────────────────────

  void _showSuccess(String msg) {
    if (!mounted) return;
    AppFeedback.success(context, msg);
  }

  void _showError(String msg, {VoidCallback? onRetry}) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: true, onRetry: onRetry);
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  /// Section chip filter; null = all sections.
  String? _sectionFilter;

  /// Wide-layout side panel state: the table being edited (null = new), the
  /// section a new table should default to, and whether the panel shows an
  /// editor at all.
  CafeTable? _editing;
  String? _newSection;
  bool _panelOpen = false;
  int _editorSeq = 0;

  static const _wideBreakpoint = 1000.0;

  Map<String, List<CafeTable>> get _bySection {
    final map = <String, List<CafeTable>>{};
    for (final t in _tables) {
      map.putIfAbsent(t.section ?? 'Main', () => []).add(t);
    }
    return Map.fromEntries(
      map.entries.toList()..sort((a, b) => a.key.compareTo(b.key)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= _wideBreakpoint;
            final pad = c.maxWidth >= 600 ? 36.0 : 16.0;
            final list = RefreshIndicator(
              onRefresh: _loadTables,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  24,
                  wide ? 22 : pad,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  _header(),
                  const SizedBox(height: 20),
                  ..._content(wide),
                ],
              ),
            );
            if (!wide) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: list),
                SizedBox(
                  width: 360,
                  child: SingleChildScrollView(
                    padding: const EdgeInsets.fromLTRB(0, 24, 36, 32),
                    child: _sidePanel(),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _header() {
    return AdminPageHeader(
      title: 'Table Master',
      subtitle: 'Lay out your floor. Tables here appear in Tables & KOT.',
      actions: [
        if (_tables.isNotEmpty)
          AdminButton(
            label: 'Allocate waiters',
            icon: Icons.badge_outlined,
            onPressed: _isLoading ? null : _openBulkAllocation,
          ),
        AdminButton(
          label: 'Refresh',
          icon: Icons.refresh_rounded,
          onPressed: _isLoading ? null : _loadTables,
        ),
        AdminButton(
          label: 'Add table',
          icon: Icons.add_rounded,
          primary: true,
          onPressed: () => _openEditor(),
        ),
      ],
    );
  }

  Future<void> _openBulkAllocation() async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _BulkAllocationDialog(
        companyId: user.companyId,
        tables: _tables,
        waiters: _waiters,
      ),
    );
    if (saved == true && mounted) {
      ref.invalidate(tablesProvider(user.companyId));
      _showSuccess('Waiter allocations saved.');
      await _loadTables();
    }
  }

  List<Widget> _content(bool wide) {
    if (_isLoading && _tables.isEmpty) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 80),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_loadError != null && _tables.isEmpty) return [_buildErrorState()];
    if (_tables.isEmpty) return [_buildEmptyState()];

    final sections = _bySection;
    final visible = _sectionFilter == null
        ? sections.keys.toList()
        : sections.keys.where((s) => s == _sectionFilter).toList();
    final hasReorderableSection = sections.values.any((l) => l.length > 1);
    return [
      if (hasReorderableSection) ...[
        _dragHintBanner(),
        const SizedBox(height: 14),
      ],
      _sectionChips(sections),
      const SizedBox(height: 18),
      for (final s in visible) ...[
        _sectionCard(s, sections[s]!),
        const SizedBox(height: 18),
      ],
    ];
  }

  Widget _dragHintBanner() {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: t.accentTint,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: AdminTokens.primary.withValues(alpha: 0.30),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.drag_indicator_rounded, size: 18, color: t.accentText),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'Drag to reorder: Drag any table card to the 1st spot (or any position in its section) — orders #1, #2, #3… update automatically.',
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w500,
                color: t.accentText,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _sectionChips(Map<String, List<CafeTable>> sections) {
    Widget chip(String label, String? value) {
      final selected = _sectionFilter == value;
      final t = AdminTokens.of(context);
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        onSelected: (_) => setState(() => _sectionFilter = value),
        labelStyle: GoogleFonts.inter(
          fontSize: 13,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : t.text,
        ),
        selectedColor: const Color(0xFF1C1C1E),
        backgroundColor: t.surface,
        side: BorderSide(color: selected ? Colors.transparent : t.inputBorder),
        shape: const StadiumBorder(),
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
      );
    }

    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        chip('All · ${_tables.length}', null),
        for (final e in sections.entries)
          chip('${e.key} · ${e.value.length}', e.key),
      ],
    );
  }

  Widget _sectionCard(String section, List<CafeTable> tables) {
    final t = AdminTokens.of(context);
    final seats = tables.fold<int>(0, (s, x) => s + x.seatingCapacity);
    return AdminCard(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(section, style: adminHeadingStyle(t, size: 16)),
              ),
              Text(
                '${tables.length} ${tables.length == 1 ? 'table' : 'tables'}'
                ' · $seats seats'
                '${tables.length > 1 ? ' · Drag to reorder' : ''}',
                style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, c) {
              const gap = 12.0;
              final cols = ((c.maxWidth + gap) / (132 + gap)).floor().clamp(
                1,
                12,
              );
              final w = (c.maxWidth - gap * (cols - 1)) / cols;
              return Wrap(
                spacing: gap,
                runSpacing: gap,
                children: [
                  for (var i = 0; i < tables.length; i++)
                    SizedBox(
                      width: w,
                      child: _draggableTableTile(
                        tables[i],
                        index: i,
                        tileWidth: w,
                        sectionTables: tables,
                      ),
                    ),
                  SizedBox(width: w, child: _addTile(section)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _draggableTableTile(
    CafeTable table, {
    required int index,
    required double tileWidth,
    required List<CafeTable> sectionTables,
  }) {
    final canDrag = !_reordering && !_isLoading && sectionTables.length > 1;
    return DragTarget<CafeTable>(
      onWillAcceptWithDetails: (details) =>
          details.data.id != table.id &&
          normalizeTableSection(details.data.section).toLowerCase() ==
              normalizeTableSection(table.section).toLowerCase(),
      onAcceptWithDetails: (details) =>
          _reorderSectionTable(sectionTables, details.data, index),
      builder: (context, candidateData, _) {
        final dropTarget = candidateData.isNotEmpty;
        final tile = _tableTile(
          table,
          index: index,
          isDropTarget: dropTarget,
        );
        if (!canDrag) return tile;
        return MouseRegion(
          cursor: SystemMouseCursors.grab,
          child: Draggable<CafeTable>(
            data: table,
            maxSimultaneousDrags: 1,
            feedback: Material(
              color: Colors.transparent,
              elevation: 10,
              borderRadius: BorderRadius.circular(14),
              child: SizedBox(
                width: tileWidth,
                child: Opacity(
                  opacity: 0.94,
                  child: _tableTile(table, index: index, interactive: false),
                ),
              ),
            ),
            childWhenDragging: Opacity(
              opacity: 0.28,
              child: _tableTile(table, index: index, interactive: false),
            ),
            child: tile,
          ),
        );
      },
    );
  }

  Widget _tableTile(
    CafeTable table, {
    required int index,
    bool isDropTarget = false,
    bool interactive = true,
  }) {
    final t = AdminTokens.of(context);
    final selected = _panelOpen && _editing?.id == table.id;
    final displayOrder = table.sortOrder > 0 ? table.sortOrder : index + 1;
    final (Color dot, String state) = table.isOccupied
        ? (AppColors.tableOccupied, 'Occupied')
        : !table.isActive
        ? (const Color(0xFF9E948A), 'Inactive')
        : (AdminTokens.success, 'Available');
    return Opacity(
      opacity: table.isActive ? 1 : 0.55,
      child: Material(
        color: isDropTarget
            ? t.accentTint
            : (selected ? t.selectedTint : t.subtle),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: isDropTarget || selected ? AdminTokens.primary : t.border,
            width: isDropTarget || selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: interactive ? () => _onEditTap(table) : null,
          child: Container(
            constraints: const BoxConstraints(minHeight: 112),
            padding: const EdgeInsets.fromLTRB(13, 10, 13, 13),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: table.sortOrder > 0 ? t.accentTint : t.surface,
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: table.sortOrder > 0
                              ? AdminTokens.primary.withValues(alpha: 0.35)
                              : t.border,
                        ),
                      ),
                      child: Text(
                        '#$displayOrder',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: table.sortOrder > 0 ? t.accentText : t.muted,
                        ),
                      ),
                    ),
                    const Spacer(),
                    Tooltip(
                      message: 'Drag to reorder',
                      child: Icon(
                        Icons.drag_indicator_rounded,
                        size: 16,
                        color: t.muted,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        table.tableNumber,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 22,
                          fontWeight: FontWeight.w700,
                          color: t.text,
                        ),
                      ),
                    ),
                    if (table.isOccupied)
                      const Icon(
                        Icons.lock_rounded,
                        size: 14,
                        color: AppColors.tableOccupied,
                      )
                    else
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: dot,
                          shape: BoxShape.circle,
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 4,
                  runSpacing: 4,
                  children: List.generate(
                    table.seatingCapacity.clamp(0, 16),
                    (_) => Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        color: t.isDark
                            ? AppColors.darkBorder
                            : const Color(0xFFE8DCCF),
                        borderRadius: BorderRadius.circular(3),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '${table.seatingCapacity} seats · $state',
                  style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                ),
                if (table.allocatedWaiterId != null) ...[
                  const SizedBox(height: 6),
                  _waiterChipInfo(t, table),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _waiterChipInfo(AdminTokens t, CafeTable table) {
    final resolved = resolveTableWaiter(table, _waiters);
    final name = resolved.name;
    if (name == null) return const SizedBox.shrink();
    return Row(
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: resolved.color,
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: t.text,
            ),
          ),
        ),
      ],
    );
  }

  Widget _addTile(String section) {
    final t = AdminTokens.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () => _openEditor(section: section),
      child: CustomPaint(
        painter: _DashedBorderPainter(color: t.inputBorder),
        child: Container(
          constraints: const BoxConstraints(minHeight: 104),
          alignment: Alignment.center,
          padding: const EdgeInsets.all(8),
          child: Text(
            '+ Add to $section',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: t.accentText,
            ),
          ),
        ),
      ),
    );
  }

  void _onEditTap(CafeTable table) {
    if (table.isOccupied) {
      _showError(
        'Table ${table.tableNumber} is occupied — finish the order before '
        'editing.',
      );
      return;
    }
    _openEditor(table: table);
  }

  /// Wide windows edit in the side panel; narrow ones in a bottom sheet.
  void _openEditor({CafeTable? table, String? section}) {
    if (MediaQuery.sizeOf(context).width >= _wideBreakpoint) {
      setState(() {
        _editing = table;
        _newSection = section;
        _panelOpen = true;
        _editorSeq++;
      });
      return;
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (sheetContext) {
        final t = AdminTokens.of(sheetContext);
        final mq = MediaQuery.of(sheetContext);
        return Padding(
          padding: EdgeInsets.only(bottom: mq.viewInsets.bottom),
          child: Container(
            decoration: BoxDecoration(
              color: t.surface,
              borderRadius: const BorderRadius.vertical(
                top: Radius.circular(24),
              ),
            ),
            padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + mq.padding.bottom),
            child: SingleChildScrollView(
              child: _editor(
                table: table,
                section: section,
                onDone: () => Navigator.of(sheetContext).pop(),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _editor({
    CafeTable? table,
    String? section,
    required VoidCallback onDone,
  }) {
    return _TableEditor(
      key: ValueKey('editor-${table?.id ?? 'new'}-$_editorSeq'),
      existing: table,
      initialSection: section,
      sectionPresets: _sections.isEmpty
          ? _sectionPresets
          : [
              for (final s in _sections)
                if (s.isActive || s.name == table?.section) s.name,
            ],
      pickOnly: _sections.isNotEmpty,
      waiters: _waiters,
      allTables: _tables,
      existingNumbers: _tables
          .where((x) => x.id != table?.id)
          .map((x) => x.tableNumber.trim().toLowerCase())
          .toSet(),
      onCancel: onDone,
      onSave:
          ({
            required tableNumber,
            required section,
            required capacity,
            required sortOrder,
            required allocatedWaiterId,
            required isActive,
          }) async {
            final ok = await _saveTable(
              existing: table,
              tableNumber: tableNumber,
              section: section,
              capacity: capacity,
              sortOrder: sortOrder,
              allocatedWaiterId: allocatedWaiterId,
              isActive: isActive,
            );
            if (ok) onDone();
            return ok;
          },
    );
  }

  Widget _sidePanel() {
    final t = AdminTokens.of(context);
    if (_panelOpen) {
      return AdminCard(
        padding: const EdgeInsets.all(22),
        child: _editor(
          table: _editing,
          section: _newSection,
          onDone: () => setState(() => _panelOpen = false),
        ),
      );
    }
    return AdminCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        children: [
          Icon(Icons.table_restaurant_rounded, size: 40, color: t.muted),
          const SizedBox(height: 12),
          Text('No table selected', style: adminHeadingStyle(t, size: 16)),
          const SizedBox(height: 6),
          Text(
            'Pick a table on the left to edit it, or add a new one.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 16),
          AdminButton(
            label: 'Add table',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: () => _openEditor(),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyState() {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        children: [
          Icon(Icons.table_restaurant_rounded, size: 48, color: t.muted),
          const SizedBox(height: 14),
          Text('No tables yet', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          AdminButton(
            label: 'Add your first table',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: () => _openEditor(),
          ),
        ],
      ),
    );
  }

  Widget _buildErrorState() {
    final t = AdminTokens.of(context);
    final isNetwork = _loadError == 'network' || _loadError == 'timeout';
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        children: [
          Icon(
            isNetwork ? Icons.wifi_off_rounded : Icons.error_outline_rounded,
            size: 44,
            color: AppColors.primaryOrange,
          ),
          const SizedBox(height: 14),
          Text(
            isNetwork ? 'No internet connection' : 'Failed to load tables',
            style: adminHeadingStyle(t),
          ),
          const SizedBox(height: 6),
          Text(
            isNetwork
                ? 'Check your network and retry.'
                : 'Something went wrong. Please try again.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 18),
          AdminButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            primary: true,
            onPressed: _loadTables,
          ),
        ],
      ),
    );
  }
}

// ─── Dashed "add" tile border ─────────────────────────────────────────────────

class _DashedBorderPainter extends CustomPainter {
  _DashedBorderPainter({required this.color});

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    final path = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(14)),
      );
    for (final metric in path.computeMetrics()) {
      var d = 0.0;
      while (d < metric.length) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
        d += 11;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}

// ─── Editor (side panel on wide, bottom sheet on narrow) ─────────────────────

class _TableEditor extends StatefulWidget {
  const _TableEditor({
    super.key,
    required this.existing,
    required this.initialSection,
    required this.sectionPresets,
    required this.pickOnly,
    required this.waiters,
    required this.allTables,
    required this.existingNumbers,
    required this.onSave,
    required this.onCancel,
  });

  final CafeTable? existing;
  final String? initialSection;
  final List<String> sectionPresets;
  final List<UserProfile> waiters;
  final List<CafeTable> allTables;

  /// True when sections come from the master list: pick a chip, no typing.
  final bool pickOnly;
  final Set<String> existingNumbers;
  final Future<bool> Function({
    required String tableNumber,
    required String section,
    required int capacity,
    required int sortOrder,
    required String? allocatedWaiterId,
    required bool isActive,
  })
  onSave;
  final VoidCallback onCancel;

  @override
  State<_TableEditor> createState() => _TableEditorState();
}

class _TableEditorState extends State<_TableEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _numberController;
  late final TextEditingController _sectionController;
  late final TextEditingController _orderController;
  late int _capacity;
  late bool _isActive;
  String? _allocatedWaiterId;
  bool _saving = false;

  static const _quickCapacities = [2, 4, 6, 8];

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _numberController = TextEditingController(text: e?.tableNumber ?? '');
    _sectionController = TextEditingController(
      text:
          e?.section ??
          widget.initialSection ??
          (widget.pickOnly && widget.sectionPresets.isNotEmpty
              ? widget.sectionPresets.first
              : 'Main'),
    );
    _orderController = TextEditingController(
      text: (e?.sortOrder ?? 0) > 0 ? '${e!.sortOrder}' : '',
    );
    _capacity = e?.seatingCapacity ?? 4;
    _isActive = e?.isActive ?? true;
    _allocatedWaiterId = e?.allocatedWaiterId;
  }

  @override
  void dispose() {
    _numberController.dispose();
    _sectionController.dispose();
    _orderController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_saving) return;
    if (!_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    await widget.onSave(
      tableNumber: _numberController.text.trim(),
      section: _sectionController.text.trim(),
      capacity: _capacity,
      sortOrder: int.tryParse(_orderController.text.trim()) ?? 0,
      allocatedWaiterId: _allocatedWaiterId,
      isActive: _isActive,
    );
    // On success the parent closes/replaces this editor; on failure it stays
    // open so the user can fix and retry.
    if (mounted) setState(() => _saving = false);
  }

  List<Widget> _buildOrderShiftPreview(AdminTokens t) {
    final targetOrder = int.tryParse(_orderController.text.trim()) ?? 0;
    if (targetOrder <= 0) return const [];
    final shifts = computeTableOrderUpdates(
      allTables: widget.allTables,
      section: _sectionController.text,
      targetOrder: targetOrder,
      existing: widget.existing,
    );
    if (shifts.isEmpty) return const [];
    final summary = shifts
        .map((s) => '${s.table.tableNumber} (${s.table.sortOrder} → ${s.newOrder})')
        .join(', ');
    return [
      const SizedBox(height: 10),
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
        decoration: BoxDecoration(
          color: t.accentTint,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: AdminTokens.primary.withValues(alpha: 0.35),
          ),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.swap_vert_rounded, size: 16, color: t.accentText),
            const SizedBox(width: 7),
            Expanded(
              child: Text(
                'Order $targetOrder is in use — will shift: $summary',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                  color: t.accentText,
                ),
              ),
            ),
          ],
        ),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final isEdit = widget.existing != null;
    final badge = _numberController.text.trim().isEmpty
        ? '+'
        : _numberController.text.trim();
    return Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 52,
                height: 52,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: t.accentTint,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  badge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                    color: t.accentText,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      isEdit ? 'EDITING' : 'NEW TABLE',
                      style: adminLabelStyle(t),
                    ),
                    Text(
                      isEdit
                          ? 'Table ${widget.existing!.tableNumber}'
                          : 'Add table',
                      style: adminHeadingStyle(t, size: 18),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: widget.onCancel,
                icon: Icon(Icons.close_rounded, color: t.muted),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: AdminField(
                  label: 'Table name',
                  child: TextFormField(
                    controller: _numberController,
                    autovalidateMode: AutovalidateMode.onUserInteraction,
                    textCapitalization: TextCapitalization.sentences,
                    inputFormatters: [
                      FilteringTextInputFormatter.deny(RegExp(r'\s')),
                      LengthLimitingTextInputFormatter(10),
                      const FirstLetterCapsFormatter(),
                    ],
                    onChanged: (_) => setState(() {}),
                    style: GoogleFonts.inter(fontSize: 14, color: t.text),
                    decoration: adminInputDecoration(t, hint: 'e.g. T4'),
                    validator: (v) {
                      final s = v?.trim() ?? '';
                      if (s.isEmpty) return 'Required';
                      if (widget.existingNumbers.contains(s.toLowerCase())) {
                        return 'Table "$s" already exists';
                      }
                      return null;
                    },
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: AdminTextField(
                  label: 'Order',
                  controller: _orderController,
                  hint: 'Auto',
                  maxLength: 3,
                  keyboardType: TextInputType.number,
                  formatters: [FilteringTextInputFormatter.digitsOnly],
                  onChanged: (_) => setState(() {}),
                  validator: (v) {
                    final raw = (v ?? '').trim();
                    if (raw.isEmpty) return null;
                    final parsed = int.tryParse(raw);
                    if (parsed == null || parsed < 1) return 'Min 1';
                    return null;
                  },
                ),
              ),
            ],
          ),
          ..._buildOrderShiftPreview(t),
          const SizedBox(height: 14),
          AdminField(
            label: 'Section',
            child: TextFormField(
              controller: _sectionController,
              readOnly: widget.pickOnly,
              textCapitalization: TextCapitalization.words,
              inputFormatters: const [FirstLetterCapsFormatter()],
              onChanged: (_) => setState(() {}),
              style: GoogleFonts.inter(fontSize: 14, color: t.text),
              decoration: adminInputDecoration(t),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in widget.sectionPresets)
                _pill(
                  s,
                  selected:
                      _sectionController.text.trim().toLowerCase() ==
                      s.toLowerCase(),
                  onTap: () => setState(() => _sectionController.text = s),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text('CAPACITY', style: adminLabelStyle(t)),
          const SizedBox(height: 6),
          Row(
            children: [
              _stepButton(
                Icons.remove_rounded,
                _capacity > 1 ? () => setState(() => _capacity--) : null,
              ),
              Expanded(
                child: Text(
                  '$_capacity',
                  textAlign: TextAlign.center,
                  style: GoogleFonts.spaceGrotesk(
                    fontSize: 24,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
              ),
              _stepButton(
                Icons.add_rounded,
                _capacity < 50 ? () => setState(() => _capacity++) : null,
              ),
            ],
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            children: [
              for (final n in _quickCapacities)
                _pill(
                  '$n',
                  selected: _capacity == n,
                  onTap: () => setState(() => _capacity = n),
                ),
            ],
          ),
          const SizedBox(height: 18),
          Text('ALLOCATED WAITER', style: adminLabelStyle(t)),
          const SizedBox(height: 4),
          Text(
            'Used in “One main system” mode. Stays until changed.',
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              _waiterChip(
                label: 'No waiter',
                selected: _allocatedWaiterId == null,
                dotColor: kNoWaiterColor,
                onTap: () => setState(() => _allocatedWaiterId = null),
              ),
              for (final w in widget.waiters)
                _waiterChip(
                  label: w.fullName,
                  selected: _allocatedWaiterId == w.id,
                  dotColor: effectiveWaiterColor(w, widget.waiters),
                  onTap: () => setState(() => _allocatedWaiterId = w.id),
                ),
            ],
          ),
          if (widget.waiters.isEmpty) ...[
            const SizedBox(height: 6),
            Text(
              'Mark staff as “Is waiter” in User Master to assign tables here.',
              style: GoogleFonts.inter(fontSize: 12, color: t.muted),
            ),
          ],
          const SizedBox(height: 18),
          AdminSwitchTile(
            title: 'Active',
            subtitle: 'Inactive tables are hidden from billing',
            value: _isActive,
            onChanged: (v) => setState(() => _isActive = v),
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              AdminButton(label: 'Cancel', onPressed: widget.onCancel),
              const SizedBox(width: 10),
              Expanded(
                child: AdminButton(
                  label: isEdit ? 'Save table' : 'Add table',
                  primary: true,
                  loading: _saving,
                  onPressed: _submit,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _waiterChip({
    required String label,
    required bool selected,
    required Color dotColor,
    required VoidCallback onTap,
  }) {
    final t = AdminTokens.of(context);
    return ExcludeFocus(child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(999),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? t.selectedTint : t.surface,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(
            color: selected ? AdminTokens.primary : t.inputBorder,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle),
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: selected ? t.accentText : t.text,
              ),
            ),
          ],
        ),
      ),
    ));
  }

  Widget _pill(String label, {required bool selected, VoidCallback? onTap}) {
    final t = AdminTokens.of(context);
    return ExcludeFocus(child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Container(
        constraints: const BoxConstraints(minWidth: 36),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? t.selectedTint : t.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: selected ? AdminTokens.primary : t.inputBorder,
          ),
        ),
        child: Text(
          label,
          textAlign: TextAlign.center,
          style: GoogleFonts.inter(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: selected ? t.accentText : t.text,
          ),
        ),
      ),
    ));
  }

  Widget _stepButton(IconData icon, VoidCallback? onTap) {
    final t = AdminTokens.of(context);
    return SizedBox(
      width: 44,
      height: 44,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          padding: EdgeInsets.zero,
          backgroundColor: t.surface,
          side: BorderSide(color: t.inputBorder),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(10),
          ),
        ),
        child: Icon(icon, size: 20, color: onTap == null ? t.muted : t.text),
      ),
    );
  }
}

// ─── Bulk table → waiter allocation dialog ───────────────────────────────────

class _BulkAllocationDialog extends StatefulWidget {
  const _BulkAllocationDialog({
    required this.companyId,
    required this.tables,
    required this.waiters,
  });

  final String companyId;
  final List<CafeTable> tables;
  final List<UserProfile> waiters;

  @override
  State<_BulkAllocationDialog> createState() => _BulkAllocationDialogState();
}

class _BulkAllocationDialogState extends State<_BulkAllocationDialog> {
  late final Map<String, String?> _selected = {
    for (final t in widget.tables) t.id: t.allocatedWaiterId,
  };
  bool _saving = false;

  Future<void> _save() async {
    if (_saving) return;
    final changed = [
      for (final t in widget.tables)
        if (_selected[t.id] != t.allocatedWaiterId) t,
    ];
    if (changed.isEmpty) {
      Navigator.of(context).pop(false);
      return;
    }
    setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'tm.alloc') || !mounted) return;
      for (final table in changed) {
        final wid = _selected[table.id];
        final waiter = wid == null
            ? null
            : widget.waiters.where((w) => w.id == wid).firstOrNull;
        await Backend.assignTableWaiter(
          companyId: widget.companyId,
          tableId: table.id,
          waiterId: wid,
          waiterName: waiter?.fullName,
          sessionId: table.activeSessionId,
        ).timeout(const Duration(seconds: 15));
      }
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        AppFeedback.error(context, e);
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AlertDialog(
      backgroundColor: t.surface,
      title: Text('Table allocation', style: adminHeadingStyle(t)),
      content: SizedBox(
        width: 560,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Assign a waiter to each table (stays until changed). '
              'Changing an occupied table moves its running order too.',
              style: GoogleFonts.inter(fontSize: 13, color: t.muted),
            ),
            const SizedBox(height: 12),
            if (widget.waiters.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text(
                  'No waiters yet. Mark staff as “Is waiter” in User Master first.',
                  style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                ),
              )
            else
              ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 420),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: widget.tables.length,
                  separatorBuilder: (_, __) => Divider(height: 1, color: t.border),
                  itemBuilder: (_, i) {
                    final table = widget.tables[i];
                    final val = _selected[table.id];
                    final validVal = widget.waiters.any((w) => w.id == val)
                        ? val
                        : null;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 90,
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  table.tableNumber,
                                  style: GoogleFonts.inter(
                                    fontSize: 14,
                                    fontWeight: FontWeight.w700,
                                    color: t.text,
                                  ),
                                ),
                                Text(
                                  table.section ?? 'Main',
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: t.muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: DropdownButtonFormField<String?>(
                              key: ValueKey('alloc-${table.id}-$validVal'),
                              initialValue: validVal,
                              isExpanded: true,
                              decoration: adminInputDecoration(t, compact: true),
                              items: [
                                const DropdownMenuItem<String?>(
                                  value: null,
                                  child: Text('— No waiter —'),
                                ),
                                for (final w in widget.waiters)
                                  DropdownMenuItem<String?>(
                                    value: w.id,
                                    child: Row(
                                      children: [
                                        Container(
                                          width: 9,
                                          height: 9,
                                          decoration: BoxDecoration(
                                            color: effectiveWaiterColor(
                                              w,
                                              widget.waiters,
                                            ),
                                            shape: BoxShape.circle,
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        Expanded(
                                          child: Text(
                                            w.fullName,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                              ],
                              onChanged: (v) =>
                                  setState(() => _selected[table.id] = v),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
              ),
          ],
        ),
      ),
      actions: [
        AdminButton(
          label: 'Cancel',
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
        ),
        AdminButton(
          label: 'Save allocations',
          primary: true,
          loading: _saving,
          onPressed: widget.waiters.isEmpty ? null : _save,
        ),
      ],
    );
  }
}
