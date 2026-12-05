import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/network_check.dart' as net;
import '../../../models/master_lists.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';

/// Table Master — create and edit dining tables (table layout management).
///
/// Occupied tables (those with an open session) are locked from editing so a
/// table can't be renamed/resized mid-service. Follows the app's standard
/// network → loading → error-with-retry pattern.
class TableMasterScreen extends ConsumerStatefulWidget {
  const TableMasterScreen({super.key});

  @override
  ConsumerState<TableMasterScreen> createState() => _TableMasterScreenState();
}

class _TableMasterScreenState extends ConsumerState<TableMasterScreen> {
  bool _isLoading = false;
  List<CafeTable> _tables = [];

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

  Future<bool> _hasNetwork() => net.hasNetwork();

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
      final data = await Backend.getTables(
        user.companyId,
      ).timeout(const Duration(seconds: 15));
      final sections = await _loadSections(
        user.companyId,
      ).timeout(const Duration(seconds: 15));
      if (!mounted) return;
      setState(() {
        _tables = data.map((e) => CafeTable.fromJson(e)).toList()
          ..sort(_compareTables);
        _sections = sections;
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

  /// Numeric-aware sort within a section so Table 2 comes before Table 10.
  int _compareTables(CafeTable a, CafeTable b) {
    final secA = (a.section ?? 'Main').toLowerCase();
    final secB = (b.section ?? 'Main').toLowerCase();
    final bySection = secA.compareTo(secB);
    if (bySection != 0) return bySection;
    final na = int.tryParse(a.tableNumber.replaceAll(RegExp(r'[^0-9]'), ''));
    final nb = int.tryParse(b.tableNumber.replaceAll(RegExp(r'[^0-9]'), ''));
    if (na != null && nb != null) return na.compareTo(nb);
    return a.tableNumber.toLowerCase().compareTo(b.tableNumber.toLowerCase());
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
    required bool isActive,
  }) async {
    if (!await _checkNetworkAndWarn()) return false;

    final user = ref.read(authStateProvider).value;
    if (user == null) return false;

    setState(() => _isLoading = true);
    try {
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
        await Backend.updateTable(
          id: existing.id,
          tableNumber: tableNumber,
          section: section,
          sectionId: _sectionIdFor(section),
          seatingCapacity: capacity,
          isActive: isActive,
        ).timeout(const Duration(seconds: 15));
      } else {
        await Backend.createTable(
          companyId: user.companyId,
          tableNumber: tableNumber,
          section: section,
          sectionId: _sectionIdFor(section),
          seatingCapacity: capacity,
          isActive: isActive,
        ).timeout(const Duration(seconds: 15));
      }

      if (mounted) {
        _showSuccess(
          existing == null
              ? 'Table "$tableNumber" added.'
              : 'Table "$tableNumber" updated.',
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
      _showError('Failed to save: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
    return false;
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
    return [
      _sectionChips(sections),
      const SizedBox(height: 18),
      for (final s in visible) ...[
        _sectionCard(s, sections[s]!),
        const SizedBox(height: 18),
      ],
    ];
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
                ' · $seats seats',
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
                  for (final table in tables)
                    SizedBox(width: w, child: _tableTile(table)),
                  SizedBox(width: w, child: _addTile(section)),
                ],
              );
            },
          ),
        ],
      ),
    );
  }

  Widget _tableTile(CafeTable table) {
    final t = AdminTokens.of(context);
    final selected = _panelOpen && _editing?.id == table.id;
    final (Color dot, String state) = table.isOccupied
        ? (AppColors.tableOccupied, 'Occupied')
        : !table.isActive
        ? (const Color(0xFF9E948A), 'Inactive')
        : (AdminTokens.success, 'Available');
    return Opacity(
      opacity: table.isActive ? 1 : 0.55,
      child: Material(
        color: selected ? t.selectedTint : t.subtle,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
            color: selected ? AdminTokens.primary : t.border,
            width: selected ? 2 : 1,
          ),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: () => _onEditTap(table),
          child: Container(
            constraints: const BoxConstraints(minHeight: 104),
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
              ],
            ),
          ),
        ),
      ),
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
      existingNumbers: _tables
          .where((x) => x.id != table?.id)
          .map((x) => x.tableNumber.toLowerCase())
          .toSet(),
      onCancel: onDone,
      onSave:
          ({
            required tableNumber,
            required section,
            required capacity,
            required isActive,
          }) async {
            final ok = await _saveTable(
              existing: table,
              tableNumber: tableNumber,
              section: section,
              capacity: capacity,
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
    required this.existingNumbers,
    required this.onSave,
    required this.onCancel,
  });

  final CafeTable? existing;
  final String? initialSection;
  final List<String> sectionPresets;

  /// True when sections come from the master list: pick a chip, no typing.
  final bool pickOnly;
  final Set<String> existingNumbers;
  final Future<bool> Function({
    required String tableNumber,
    required String section,
    required int capacity,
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
  late int _capacity;
  late bool _isActive;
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
    _capacity = e?.seatingCapacity ?? 4;
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    _numberController.dispose();
    _sectionController.dispose();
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
      isActive: _isActive,
    );
    // On success the parent closes/replaces this editor; on failure it stays
    // open so the user can fix and retry.
    if (mounted) setState(() => _saving = false);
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
          AdminField(
            label: 'Table name',
            child: TextFormField(
              controller: _numberController,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [
                FilteringTextInputFormatter.deny(RegExp(r'\s')),
                LengthLimitingTextInputFormatter(10),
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
          const SizedBox(height: 14),
          AdminField(
            label: 'Section',
            child: TextFormField(
              controller: _sectionController,
              readOnly: widget.pickOnly,
              textCapitalization: TextCapitalization.words,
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

  Widget _pill(String label, {required bool selected, VoidCallback? onTap}) {
    final t = AdminTokens.of(context);
    return InkWell(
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
    );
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
