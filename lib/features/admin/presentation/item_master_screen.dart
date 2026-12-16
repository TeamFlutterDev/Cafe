import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uuid/uuid.dart';
import '../../../core/theme/app_colors.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../models/master_lists.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../admin/presentation/item_variant_screen.dart';
import 'widgets/admin_ui.dart';
import 'widgets/hsn_form_dialog.dart';
import '../../../core/access/access_guard.dart';
import '../../../core/widgets/app_image.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Item Group management.
///
/// This screen manages ONLY Item Groups (e.g. "Dosa", "Idly", "Rice"). The
/// actual selling items live under each group as variants and are managed in
/// [ItemVariantScreen]. Groups are never sold directly.
class ItemMasterScreen extends ConsumerStatefulWidget {
  const ItemMasterScreen({super.key});

  @override
  ConsumerState<ItemMasterScreen> createState() => _ItemMasterScreenState();
}

class _ItemMasterScreenState extends ConsumerState<ItemMasterScreen> {
  bool _isLoading = false;
  List<Item> _items = [];
  List<Map<String, dynamic>> _hsns = [];

  /// Category pick-list. Empty until the Step 2 SQL is run — the form then
  /// keeps the old free-text "Section" field.
  List<ItemCategory> _categories = const [];

  /// Menu timings and which groups belong to them. No timings (or the Step 6
  /// SQL not run) = no "Available" choice on the form.
  MenuTimingData _timing = MenuTimingData.empty;
  Set<String> _selectedSessionIds = {};
  bool _isEditing = false;

  // List search
  final _searchController = TextEditingController();
  String _searchQuery = '';

  // Editor State
  Item? _selectedItem;
  final _formKey = GlobalKey<FormState>();

  // Controllers
  final _nameController = TextEditingController();
  final _codeController = TextEditingController();
  final _descController = TextEditingController();
  final _rateController = TextEditingController();
  final _orderController = TextEditingController();
  final _sectionController = TextEditingController();
  final _colorTagController = TextEditingController();

  bool _isActive = true;
  bool _isTaxable = true;
  String? _selectedHsnId;
  XFile? _pickedImage;
  Uint8List? _pickedImageBytes;
  String? _imageUrl;
  String? _draftItemId;
  bool _createdDefaultVariant = false;

  @override
  void initState() {
    super.initState();
    _loadData();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _codeController.dispose();
    _descController.dispose();
    _rateController.dispose();
    _orderController.dispose();
    _sectionController.dispose();
    _colorTagController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _loadData() async {
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authStateProvider).value;
      if (user != null) {
        final results = await Future.wait([
          Backend.getItemGroups(user.companyId),
          Backend.getCompanyHsns(user.companyId),
        ]);
        final categories = await _loadCategories(user.companyId);
        final timing = await _loadTiming(user.companyId);
        setState(() {
          _items = (results[0]).map((e) => Item.fromJson(e)).toList()
            ..sort((a, b) {
              final byOrder = a.displayOrder.compareTo(b.displayOrder);
              return byOrder != 0
                  ? byOrder
                  : a.itemName.toLowerCase().compareTo(
                      b.itemName.toLowerCase(),
                    );
            });
          _hsns = results[1];
          _categories = categories;
          _timing = timing;
        });
      }
    } catch (e) {
      _showSnackBar('Error loading data: $e', AppColors.error);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  /// HSN / GST fields are offered only to a GST registered company.
  bool get _gstRegistered {
    final user = ref.read(authStateProvider).value;
    if (user == null) return false;
    return ref.watch(companyProvider(user.companyId)).value?.hasGst ?? false;
  }

  Future<void> _addHsn() async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final row = await showHsnDialog(
      context,
      companyId: user.companyId,
      others: _hsns,
    );
    if (row == null || !mounted) return;
    setState(() {
      _hsns = [..._hsns, row];
      _selectedHsnId = row['id'] as String;
    });
  }

  Widget _hsnPicker(AdminTokens t) {
    // Switched-off codes are hidden unless this item already uses one.
    final choices = [
      for (final h in _hsns)
        if ((h['is_active'] as bool? ?? true) || h['id'] == _selectedHsnId) h,
    ];
    return AdminField(
      label: 'Default HSN / GST',
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: DropdownButtonFormField<String?>(
              key: ValueKey(_selectedHsnId),
              isExpanded: true,
              initialValue: choices.any((h) => h['id'] == _selectedHsnId)
                  ? _selectedHsnId
                  : null,
              style: GoogleFonts.inter(fontSize: 14, color: t.text),
              decoration: adminInputDecoration(
                t,
                helper: 'Selling items inherit this unless they override it',
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('No HSN / tax'),
                ),
                for (final h in choices)
                  DropdownMenuItem<String?>(
                    value: h['id'] as String,
                    child: Text(
                      '${h['hsn_code']} · ${h['gst_rate'] ?? 0}% GST',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (v) => setState(() => _selectedHsnId = v),
            ),
          ),
          const SizedBox(width: 8),
          AdminButton(label: 'New HSN', icon: Icons.add_rounded, onPressed: _addHsn),
        ],
      ),
    );
  }

  /// Loads the category pick-list; an empty list (old free-text field) when
  /// the categories table doesn't exist yet.
  Future<List<ItemCategory>> _loadCategories(String companyId) async {
    try {
      final rows = await Backend.getItemCategories(companyId);
      return sortedCategories(rows.map(ItemCategory.fromJson));
    } on Exception catch (e) {
      if (isMissingTableError(e)) return const [];
      rethrow;
    }
  }

  Future<MenuTimingData> _loadTiming(String companyId) async {
    try {
      final results = await Future.wait([
        Backend.getMenuSessions(companyId),
        Backend.getItemMenuSessions(companyId),
      ]);
      final links = <String, Set<String>>{};
      for (final r in results[1]) {
        (links[r['item_id'] as String] ??= {}).add(
          r['menu_session_id'] as String,
        );
      }
      return MenuTimingData(
        sessions: results[0].map(MenuSession.fromJson),
        itemSessions: links,
      );
    } on Exception catch (e) {
      if (isMissingTableError(e)) return MenuTimingData.empty;
      rethrow;
    }
  }

  /// The category whose name matches the section text, if any.
  ItemCategory? get _matchedCategory {
    final key = _sectionController.text.trim().toLowerCase();
    if (key.isEmpty) return null;
    for (final c in _categories) {
      if (c.name.trim().toLowerCase() == key) return c;
    }
    return null;
  }

  void _showSnackBar(String message, Color color) {
    if (!mounted) return;
    AppFeedback.toast(context, message, isError: color == AppColors.error);
  }

  void _startCreateItem() {
    setState(() {
      _isEditing = true;
      _selectedItem = null;
      _draftItemId = const Uuid().v4();
      _createdDefaultVariant = false;
      _clearForm();
    });
  }

  void _startEditItem(Item item) {
    setState(() {
      _isEditing = true;
      _selectedItem = item;
      _draftItemId = null;
      _createdDefaultVariant = false;
      _nameController.text = item.itemName;
      _codeController.text = item.itemCode;
      _descController.text = item.description ?? '';
      _rateController.text = item.baseRate.toStringAsFixed(
        item.baseRate.truncateToDouble() == item.baseRate ? 0 : 2,
      );
      _orderController.text = item.displayOrder.toString();
      _sectionController.text = item.sectionLabel ?? '';
      _colorTagController.text = item.colorTag ?? '';
      _isActive = item.isActive;
      _isTaxable = item.isTaxable;
      _selectedHsnId = item.hsnId;
      _imageUrl = item.imageUrl;
      _pickedImage = null;
      _pickedImageBytes = null;
      _selectedSessionIds = {...?_timing.itemSessions[item.id]};
    });
  }

  void _clearForm() {
    _nameController.clear();
    _codeController.clear();
    _descController.clear();
    _rateController.clear();
    _orderController.text = '0';
    _sectionController.clear();
    _colorTagController.clear();
    _isActive = true;
    _isTaxable = true;
    _selectedHsnId = null;
    _imageUrl = null;
    _pickedImage = null;
    _pickedImageBytes = null;
    _selectedSessionIds = {};
  }

  // ─── VALIDATION ─────────────────────────────────────────
  String? _validateName(String? v) =>
      (v == null || v.trim().isEmpty) ? 'Item Group name is required' : null;

  String? _validateCode(String? v) {
    final code = (v ?? '').trim();
    if (code.isEmpty) return 'Item code is required';
    final duplicate = _items.any(
      (i) =>
          i.id != _selectedItem?.id &&
          i.itemCode.trim().toLowerCase() == code.toLowerCase(),
    );
    return duplicate ? 'This code is already used by another group' : null;
  }

  String? _validateRate(String? v) {
    final raw = (v ?? '').trim();
    if (raw.isEmpty) return 'Base rate is required';
    final parsed = double.tryParse(raw);
    if (parsed == null) return 'Enter a valid number';
    if (parsed < 0) return 'Base rate must be ≥ 0';
    return null;
  }

  String? _validateOrder(String? v) {
    final raw = (v ?? '').trim();
    if (raw.isEmpty) return null;
    final parsed = int.tryParse(raw);
    if (parsed == null) return 'Enter a whole number';
    if (parsed < 0) return 'Display order must be ≥ 0';
    return null;
  }

  Future<void> _pickImage() async {
    final picker = ImagePicker();
    final image = await picker.pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      maxHeight: 600,
      imageQuality: 75,
    );
    if (image == null) return;
    final bytes = await image.readAsBytes();
    if (!mounted) return;
    setState(() {
      _pickedImage = image;
      _pickedImageBytes = bytes;
    });
  }

  Future<void> _save() async {
    if (_isLoading) return; // guard against double-taps
    if (!_formKey.currentState!.validate()) return;
    setState(() => _isLoading = true);

    try {
      if (!await ensureAccess(context, 'itm.edit') || !mounted) return;
      final newRate = double.tryParse(_rateController.text.trim()) ?? 0;
      if (newRate != (_selectedItem?.baseRate ?? 0)) {
        if (!await ensureAccess(context, 'itm.price') || !mounted) return;
      }

      final user = ref.read(authStateProvider).value!;
      final id = _selectedItem?.id ?? (_draftItemId ??= const Uuid().v4());

      String? currentImageUrl = _imageUrl;
      if (_pickedImage != null) {
        final bytes = await _pickedImage!.readAsBytes();
        final ext = _pickedImage!.name.split('.').last;
        currentImageUrl = await Backend.uploadItemImage(
          id,
          bytes,
          ext,
        ).timeout(const Duration(seconds: 30));
      }

      final baseRate = double.tryParse(_rateController.text.trim()) ?? 0;

      final itemData = {
        'id': id,
        'company_id': user.companyId,
        'item_code': _codeController.text.trim(),
        'item_name': _nameController.text.trim(),
        'description': _descController.text.trim().isEmpty
            ? null
            : _descController.text.trim(),
        'base_rate': baseRate,
        // A group is a container of selling items.
        'has_variants': true,
        'is_taxable': _isTaxable,
        'is_active': _isActive,
        'display_order': int.tryParse(_orderController.text.trim()) ?? 0,
        'image_url': currentImageUrl,
        'section_label': _sectionController.text.trim().isEmpty
            ? null
            : _sectionController.text.trim(),
        // Link to the category list once it exists (Step 2 SQL run).
        if (_categories.isNotEmpty) 'category_id': _matchedCategory?.id,
        'color_tag': _colorTagController.text.trim().isEmpty
            ? null
            : _colorTagController.text.trim(),
        'hsn_id': _selectedHsnId,
        'updated_by': user.id,
      };

      await safeApiCall(
        () => Backend.saveItemGroup(itemData),
        timeout: const Duration(seconds: 20),
      );

      // Timings are only editable once at least one exists; saving the
      // choice (even "All day" = none) keeps the links in step with the form.
      if (_timing.sessions.isNotEmpty) {
        await safeApiCall(
          () => Backend.setItemMenuSessions(
            companyId: user.companyId,
            itemId: id,
            sessionIds: _selectedSessionIds.toList(),
          ),
          timeout: const Duration(seconds: 20),
        );
        ref.invalidate(menuTimingProvider(user.companyId));
      }

      // Every group needs at least one sellable item. For a brand-new group
      // create an inheriting "Default" selling item so it is immediately
      // usable in the POS (base_rate 0 ⇒ inherits the group rate).
      if (_selectedItem == null && !_createdDefaultVariant) {
        final variantId = const Uuid().v4();
        await safeApiCall(
          () => Backend.upsertVariant({
            'id': variantId,
            'item_id': id,
            'variant_name': 'Default',
            'base_rate': 0,
            'is_active': true,
            'is_available': true,
            'is_default': true,
            'display_order': 0,
          }),
          timeout: const Duration(seconds: 20),
        );
        await safeApiCall(
          () => Backend.setGroupDefaultVariantPointer(
            itemId: id,
            variantId: variantId,
          ),
          timeout: const Duration(seconds: 20),
        );
        _createdDefaultVariant = true;
      }

      _showSnackBar('Item Group saved', AppColors.success);
      ref.invalidate(itemGroupsProvider(user.companyId));
      ref.invalidate(allItemsProvider(user.companyId));
      ref.invalidate(variantsByGroupProvider(id));
      setState(() => _isEditing = false);
      _loadData();
    } catch (e) {
      debugPrint('Error saving item group: $e');
      _showSnackBar('Error saving: ${friendlyApiError(e)}', AppColors.error);
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _confirmDelete(Item item) async {
    if (_isLoading) return;
    if (!await ensureAccess(context, 'itm.delete') || !mounted) return;
    final deleted = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) {
        var deleting = false;
        String? dialogError;
        return StatefulBuilder(
          builder: (ctx, setLocal) => PopScope(
            canPop: !deleting,
            child: AlertDialog(
              title: const Text('Delete Item Group?'),
              content: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Delete "${item.itemName}" and all of its selling items? '
                    'This cannot be undone.',
                  ),
                  if (dialogError != null) ...[
                    const SizedBox(height: 10),
                    Text(
                      dialogError!,
                      style: const TextStyle(color: AppColors.error, fontSize: 13),
                    ),
                  ],
                ],
              ),
              actions: [
                TextButton(
                  onPressed: deleting ? null : () => Navigator.pop(ctx, false),
                  child: const Text('Cancel'),
                ),
                TextButton(
                  onPressed: deleting
                      ? null
                      : () async {
                          setLocal(() {
                            deleting = true;
                            dialogError = null;
                          });
                          try {
                            await safeApiCall(
                              () => Backend.deleteItemMaster(item.id),
                              timeout: const Duration(seconds: 20),
                            );
                            if (ctx.mounted) Navigator.pop(ctx, true);
                          } catch (e) {
                            if (ctx.mounted) {
                              setLocal(() => dialogError = friendlyApiError(e));
                            }
                          } finally {
                            if (ctx.mounted) setLocal(() => deleting = false);
                          }
                        },
                  child: deleting
                      ? const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text(
                          'Delete',
                          style: TextStyle(color: AppColors.error),
                        ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (deleted == true && mounted) {
      final user = ref.read(authStateProvider).value;
      if (user != null) {
        ref.invalidate(itemGroupsProvider(user.companyId));
        ref.invalidate(allItemsProvider(user.companyId));
      }
      _showSnackBar('Item Group deleted', AppColors.success);
      _loadData();
    }
  }

  void _openVariants(Item group) {
    showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (dialogContext) {
        final size = MediaQuery.sizeOf(dialogContext);
        final isCompact = size.width < 600;
        final t = AdminTokens.of(dialogContext);
        return Dialog(
          backgroundColor: t.bg,
          surfaceTintColor: Colors.transparent,
          insetPadding: EdgeInsets.symmetric(
            horizontal: isCompact ? 12 : 28,
            vertical: isCompact ? 16 : 24,
          ),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
          clipBehavior: Clip.antiAlias,
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: 960,
              maxHeight: (size.height * 0.88).clamp(480.0, 780.0),
            ),
            child: ItemVariantScreen(
              item: group,
              onClose: () => Navigator.of(dialogContext).pop(),
            ),
          ),
        );
      },
    ).then((_) {
      // Refresh after returning so variant counts / default stay in sync.
      final user = ref.read(authStateProvider).value;
      if (user != null) {
        ref.invalidate(itemGroupsProvider(user.companyId));
        ref.invalidate(variantsByGroupProvider(group.id));
      }
      _loadData();
    });
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  /// Section chip filter; null = all sections.
  String? _sectionFilter;
  bool _mobileFiltersExpanded = false;

  static const _wideBreakpoint = 1100.0;

  List<Item> get _visibleItems {
    final q = _searchQuery.trim().toLowerCase();
    return _items.where((i) {
      if (_sectionFilter != null &&
          (i.sectionLabel ?? 'No section') != _sectionFilter) {
        return false;
      }
      if (q.isEmpty) return true;
      return '${i.itemName} ${i.itemCode} ${i.sectionLabel ?? ''}'
          .toLowerCase()
          .contains(q);
    }).toList();
  }

  void _closeEditor() => setState(() => _isEditing = false);

  @override
  Widget build(BuildContext context) {
    final user = ref.watch(authStateProvider).value;
    if (user == null) return const SizedBox.shrink();
    final t = AdminTokens.of(context);

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final wide = c.maxWidth >= _wideBreakpoint;
            if (!wide && _isEditing) {
              return Container(color: t.surface, child: _editorPanel());
            }
            final isMobile = c.maxWidth < 600;
            final list = _listArea(isMobile ? 12 : (c.maxWidth >= 600 ? 36 : 16), wide);
            if (!wide) return list;
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: list),
                Padding(
                  padding: const EdgeInsets.fromLTRB(0, 24, 36, 24),
                  child: SizedBox(
                    width: 420,
                    child: Container(
                      decoration: BoxDecoration(
                        color: t.surface,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: t.border),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: _isEditing ? _editorPanel() : _emptyPanel(),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  // ─── List ──────────────────────────────────────────────────────────────────

  Widget _listArea(double pad, bool wide) {
    final items = _visibleItems;
    final isMobile = MediaQuery.sizeOf(context).width < 600;
    return RefreshIndicator(
      onRefresh: _loadData,
      child: ListView(
        padding: EdgeInsets.fromLTRB(
          pad,
          isMobile ? 12 : 24,
          wide ? 22 : pad,
          32 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          AdminPageHeader(
            title: 'Item Group',
            subtitle: 'Menu groups. Selling items live inside each group.',
            actions: [
              AdminButton(
                label: 'Refresh',
                icon: Icons.refresh_rounded,
                onPressed: _isLoading ? null : _loadData,
              ),
              AdminButton(
                label: 'New group',
                icon: Icons.add_rounded,
                primary: true,
                onPressed: _startCreateItem,
              ),
            ],
          ),
          SizedBox(height: isMobile ? 12 : 20),
          if (_isLoading && _items.isEmpty)
            const Padding(
              padding: EdgeInsets.only(top: 80),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (_items.isEmpty)
            _emptyList()
          else ...[
            isMobile ? _mobileFilters() : _filters(),
            SizedBox(height: isMobile ? 12 : 16),
            LayoutBuilder(
              builder: (context, c) => c.maxWidth >= 720
                  ? _groupTable(items)
                  : Column(children: [for (final i in items) _groupCard(i)]),
            ),
            if (items.isEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 24),
                child: Center(
                  child: Text(
                    'No groups match this filter.',
                    style: GoogleFonts.inter(
                      color: AdminTokens.of(context).muted,
                    ),
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _mobileFilters() {
    final t = AdminTokens.of(context);
    Widget chip(String label, String? value) {
      final selected = _sectionFilter == value;
      return ChoiceChip(
        label: Text(label),
        selected: selected,
        showCheckmark: false,
        visualDensity: VisualDensity.compact,
        onSelected: (_) => setState(() => _sectionFilter = value),
        labelStyle: GoogleFonts.inter(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: selected ? Colors.white : t.text,
        ),
        selectedColor: const Color(0xFF1C1C1E),
        backgroundColor: t.surface,
        side: BorderSide(color: selected ? Colors.transparent : t.inputBorder),
        shape: const StadiumBorder(),
      );
    }

    final counts = <String, int>{};
    for (final i in _items) {
      counts.update(
        i.sectionLabel ?? 'No section',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    final activeFilterCount = _sectionFilter != null ? 1 : 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _searchController,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                onChanged: (v) => setState(() => _searchQuery = v),
                style: GoogleFonts.inter(fontSize: 13.5, color: t.text),
                decoration: adminInputDecoration(
                  t,
                  hint: 'Search name, code or section',
                  compact: true,
                ).copyWith(
                  prefixIcon: Icon(Icons.search_rounded, color: t.muted, size: 18),
                  suffixIcon: _searchQuery.isNotEmpty
                      ? IconButton(
                          icon: Icon(Icons.close_rounded, size: 16, color: t.muted),
                          onPressed: () {
                            _searchController.clear();
                            setState(() => _searchQuery = '');
                          },
                        )
                      : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            InkWell(
              onTap: () => setState(
                () => _mobileFiltersExpanded = !_mobileFiltersExpanded,
              ),
              borderRadius: BorderRadius.circular(10),
              child: Container(
                height: 40,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: _mobileFiltersExpanded || activeFilterCount > 0
                      ? t.accentTint
                      : t.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: _mobileFiltersExpanded || activeFilterCount > 0
                        ? AdminTokens.primary
                        : t.inputBorder,
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.tune_rounded,
                      size: 16,
                      color: _mobileFiltersExpanded || activeFilterCount > 0
                          ? AdminTokens.primary
                          : t.text,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      activeFilterCount > 0
                          ? 'Sections ($activeFilterCount)'
                          : 'Sections',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: _mobileFiltersExpanded || activeFilterCount > 0
                            ? AdminTokens.primary
                            : t.text,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (_mobileFiltersExpanded) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              chip('All · ${_items.length}', null),
              for (final e in counts.entries) chip('${e.key} · ${e.value}', e.key),
            ],
          ),
        ],
      ],
    );
  }

  Widget _filters() {
    final t = AdminTokens.of(context);
    Widget chip(String label, String? value) {
      final selected = _sectionFilter == value;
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

    final counts = <String, int>{};
    for (final i in _items) {
      counts.update(
        i.sectionLabel ?? 'No section',
        (n) => n + 1,
        ifAbsent: () => 1,
      );
    }
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        chip('All · ${_items.length}', null),
        for (final e in counts.entries) chip('${e.key} · ${e.value}', e.key),
        SizedBox(
          width: 260,
          child: TextField(
            controller: _searchController,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: const [FirstLetterCapsFormatter()],
            onChanged: (v) => setState(() => _searchQuery = v),
            style: GoogleFonts.inter(fontSize: 14, color: t.text),
            decoration: adminInputDecoration(
              t,
              hint: 'Search name, code or section',
            ).copyWith(prefixIcon: Icon(Icons.search_rounded, color: t.muted)),
          ),
        ),
      ],
    );
  }

  Widget _groupTable(List<Item> items) {
    final t = AdminTokens.of(context);
    final head = adminLabelStyle(t);
    Widget headCell(String s, {int flex = 2, TextAlign? align}) => Expanded(
      flex: flex,
      child: Text(s.toUpperCase(), style: head, textAlign: align),
    );
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          Container(
            color: t.isDark ? AppColors.darkCard : const Color(0xFFFBF9F6),
            padding: const EdgeInsets.fromLTRB(20, 14, 12, 14),
            child: Row(
              children: [
                headCell('Group', flex: 4),
                headCell('Code'),
                headCell('Section'),
                headCell('Rate', align: TextAlign.right),
                const SizedBox(width: 16),
                headCell('Items'),
                headCell('Status'),
                const SizedBox(width: 40),
              ],
            ),
          ),
          for (final i in items) _groupRow(i),
        ],
      ),
    );
  }

  Widget _groupRow(Item i) {
    final t = AdminTokens.of(context);
    final selected = _isEditing && _selectedItem?.id == i.id;
    final body = GoogleFonts.inter(fontSize: 14, color: t.muted);
    return Material(
      color: selected ? t.selectedTint : Colors.transparent,
      child: InkWell(
        onTap: () => _startEditItem(i),
        child: Opacity(
          opacity: i.isActive ? 1 : 0.6,
          child: Container(
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: t.border),
                left: BorderSide(
                  color: selected ? AdminTokens.primary : Colors.transparent,
                  width: 3,
                ),
              ),
            ),
            padding: const EdgeInsets.fromLTRB(17, 10, 12, 10),
            child: Row(
              children: [
                Expanded(
                  flex: 4,
                  child: Row(
                    children: [
                      _thumb(i.imageUrl, i.colorTag, size: 40),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i.itemName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: GoogleFonts.inter(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: t.text,
                              ),
                            ),
                            if ((i.description ?? '').isNotEmpty)
                              Text(
                                i.description!,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 12.5,
                                  color: t.muted,
                                ),
                              ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    i.itemCode,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 14,
                      color: t.muted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Text(
                    i.sectionLabel ?? '—',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: body,
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: MoneyText(
                    _money(i.baseRate),
                    textAlign: TextAlign.right,
                    style: GoogleFonts.spaceGrotesk(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: t.text,
                    ),
                  ),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: _itemsPill(i),
                  ),
                ),
                Expanded(flex: 2, child: _statusDot(i.isActive)),
                _rowMenu(i),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _groupCard(Item i) {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: t.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: t.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _startEditItem(i),
          child: Opacity(
            opacity: i.isActive ? 1 : 0.6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              child: Row(
                children: [
                  _thumb(i.imageUrl, i.colorTag, size: 48),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                i.itemName,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: GoogleFonts.inter(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w600,
                                  color: t.text,
                                ),
                              ),
                            ),
                            MoneyText(
                              _money(i.baseRate),
                              style: GoogleFonts.spaceGrotesk(
                                fontSize: 15,
                                fontWeight: FontWeight.w700,
                                color: t.text,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          '${i.itemCode} · ${i.sectionLabel ?? 'No section'}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: t.muted,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            _itemsPill(i),
                            const SizedBox(width: 10),
                            _statusDot(i.isActive),
                          ],
                        ),
                      ],
                    ),
                  ),
                  _rowMenu(i),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _rowMenu(Item i) {
    final t = AdminTokens.of(context);
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert_rounded, color: t.muted, size: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (v) {
        if (v == 'items') _openVariants(i);
        if (v == 'edit') _startEditItem(i);
        if (v == 'delete') _confirmDelete(i);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'items',
          child: Text(
            'Manage selling items',
            style: GoogleFonts.inter(fontSize: 13),
          ),
        ),
        PopupMenuItem(
          value: 'edit',
          child: Text('Edit group', style: GoogleFonts.inter(fontSize: 13)),
        ),
        PopupMenuItem(
          value: 'delete',
          child: Text(
            'Delete',
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AdminTokens.danger,
            ),
          ),
        ),
      ],
    );
  }

  Widget _emptyList() {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 60),
      child: Column(
        children: [
          Icon(Icons.inventory_2_outlined, size: 48, color: t.muted),
          const SizedBox(height: 14),
          Text('No item groups yet', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          AdminButton(
            label: 'Add first group',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: _startCreateItem,
          ),
        ],
      ),
    );
  }

  Widget _emptyPanel() {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.all(28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.category_outlined, size: 40, color: t.muted),
          const SizedBox(height: 12),
          Text('No group selected', style: adminHeadingStyle(t, size: 16)),
          const SizedBox(height: 6),
          Text(
            'Pick a group on the left to edit it, or add a new one.',
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 16),
          AdminButton(
            label: 'New group',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: _startCreateItem,
          ),
        ],
      ),
    );
  }

  // ─── Small pieces ──────────────────────────────────────────────────────────

  static String _money(double v) =>
      '₹${v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 2)}';

  /// Parses "#RRGGBB" / "RRGGBB" into a colour; null when not a valid hex.
  static Color? _parseHex(String? raw) {
    final hex = (raw ?? '').trim().replaceFirst('#', '');
    if (hex.length != 6) return null;
    final v = int.tryParse(hex, radix: 16);
    return v == null ? null : Color(0xFF000000 | v);
  }

  Widget _thumb(String? url, String? colorTag, {double size = 40}) {
    final t = AdminTokens.of(context);
    final tag = _parseHex(colorTag);
    final provider = appImageProvider(url);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tag?.withValues(alpha: 0.15) ?? t.accentTint,
        borderRadius: BorderRadius.circular(10),
        border: tag != null ? Border.all(color: tag, width: 1.5) : null,
        image: provider != null
            ? DecorationImage(image: provider, fit: BoxFit.cover)
            : null,
      ),
      child: provider == null
          ? Icon(
              Icons.restaurant_menu_rounded,
              size: size * 0.45,
              color: tag ?? t.accentText,
            )
          : null,
    );
  }

  Widget _itemsPill(Item i) {
    final t = AdminTokens.of(context);
    final n = i.sellableVariants.length;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: t.accentTint,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        '$n item${n == 1 ? '' : 's'}',
        style: GoogleFonts.inter(
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
          color: t.accentText,
        ),
      ),
    );
  }

  Widget _statusDot(bool active) {
    final t = AdminTokens.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(
            color: active ? AdminTokens.success : const Color(0xFF9E948A),
            shape: BoxShape.circle,
          ),
        ),
        const SizedBox(width: 7),
        Text(
          active ? 'Active' : 'Inactive',
          style: GoogleFonts.inter(fontSize: 13, color: t.muted),
        ),
      ],
    );
  }

  // ─── Editor panel ──────────────────────────────────────────────────────────

  Widget _editorPanel() {
    final t = AdminTokens.of(context);
    return Form(
      key: _formKey,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
            child: _editorHeader(),
          ),
          Divider(height: 1, color: t.border),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
              child: _editorFields(),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(
              20,
              12,
              20,
              12 + MediaQuery.paddingOf(context).bottom,
            ),
            decoration: BoxDecoration(
              border: Border(top: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                AdminButton(label: 'Cancel', onPressed: _closeEditor),
                const SizedBox(width: 10),
                Expanded(
                  child: AdminButton(
                    label: _selectedItem == null
                        ? 'Create group'
                        : 'Save group',
                    primary: true,
                    loading: _isLoading,
                    onPressed: _save,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _editorHeader() {
    final t = AdminTokens.of(context);
    final tag = _parseHex(_colorTagController.text);
    final ImageProvider? image = _pickedImageBytes != null
        ? MemoryImage(_pickedImageBytes!)
        : appImageProvider(_imageUrl);
    final name = _nameController.text.trim();
    return Row(
      children: [
        Tooltip(
          message: 'Change image',
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _isLoading ? null : _pickImage,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Container(
                  width: 60,
                  height: 60,
                  decoration: BoxDecoration(
                    color: tag?.withValues(alpha: 0.15) ?? t.accentTint,
                    borderRadius: BorderRadius.circular(14),
                    border: tag != null
                        ? Border.all(color: tag, width: 1.5)
                        : null,
                    image: image != null
                        ? DecorationImage(image: image, fit: BoxFit.cover)
                        : null,
                  ),
                  child: image == null
                      ? Icon(
                          Icons.add_photo_alternate_outlined,
                          color: tag ?? t.accentText,
                        )
                      : null,
                ),
                Positioned(
                  right: -4,
                  bottom: -4,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: AdminTokens.primary,
                      shape: BoxShape.circle,
                      border: Border.all(color: t.surface, width: 2),
                    ),
                    child: const Icon(
                      Icons.camera_alt_rounded,
                      size: 11,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _selectedItem == null ? 'NEW GROUP' : 'EDITING',
                style: adminLabelStyle(t),
              ),
              Text(
                name.isEmpty
                    ? (_selectedItem == null ? 'New group' : 'Edit group')
                    : name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: adminHeadingStyle(t, size: 18),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: _closeEditor,
          icon: Icon(Icons.close_rounded, color: t.muted),
        ),
      ],
    );
  }

  Widget _editorFields() {
    final t = AdminTokens.of(context);
    Widget pair(Widget a, Widget b) => Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: a),
        const SizedBox(width: 12),
        Expanded(child: b),
      ],
    );
    final sections =
        _items
            .map((i) => i.sectionLabel)
            .whereType<String>()
            .where((s) => s.trim().isNotEmpty)
            .toSet()
            .toList()
          ..sort();
    final tag = _parseHex(_colorTagController.text);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminTextField(
          label: 'Group name',
          controller: _nameController,
          hint: 'e.g. Dosa',
          validator: _validateName,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 14),
        pair(
          AdminTextField(
            label: 'Item code',
            controller: _codeController,
            validator: _validateCode,
          ),
          AdminTextField(
            label: 'Base rate (₹)',
            controller: _rateController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            formatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
            ],
            validator: _validateRate,
          ),
        ),
        if (_gstRegistered) ...[
          const SizedBox(height: 14),
          _hsnPicker(t),
        ],
        const SizedBox(height: 14),
        pair(
          _categories.isNotEmpty
              ? _categoryPicker()
              : AdminTextField(
                  label: 'Section',
                  controller: _sectionController,
                  hint: 'e.g. Breakfast',
                  onChanged: (_) => setState(() {}),
                ),
          AdminTextField(
            label: 'Display order',
            controller: _orderController,
            keyboardType: TextInputType.number,
            formatters: [FilteringTextInputFormatter.digitsOnly],
            validator: _validateOrder,
          ),
        ),
        if (_categories.isEmpty && sections.isNotEmpty) ...[
          const SizedBox(height: 8),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final s in sections)
                _pill(
                  s,
                  selected: _sectionController.text.trim() == s,
                  onTap: () => setState(() => _sectionController.text = s),
                ),
            ],
          ),
        ],
        if (_timing.sessions.any((s) => s.isActive)) ...[
          const SizedBox(height: 14),
          _timingPicker(),
        ],
        const SizedBox(height: 14),
        AdminTextField(
          label: 'Colour tag',
          controller: _colorTagController,
          hint: '#C44500',
          helper: 'Optional hex colour shown on POS tiles',
          capitalizeFirst: false,
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final hex in const [
              '#C44500',
              '#2E7D32',
              '#1565C0',
              '#6A1B9A',
              '#00838F',
              '#AD1457',
              '#5D4037',
            ])
              _swatch(hex, selected: tag == _parseHex(hex)),
            _pill(
              'None',
              selected: _colorTagController.text.trim().isEmpty,
              onTap: () => setState(() => _colorTagController.clear()),
            ),
          ],
        ),
        const SizedBox(height: 14),
        AdminTextField(
          label: 'Description',
          controller: _descController,
          maxLines: 2,
        ),
        const SizedBox(height: 16),
        AdminSwitchTile(
          title: 'Active',
          subtitle: 'Visible in the POS',
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
        ),
        const SizedBox(height: 8),
        AdminSwitchTile(
          title: 'Taxable',
          subtitle: 'Apply GST to this group',
          value: _isTaxable,
          onChanged: (v) => setState(() => _isTaxable = v),
        ),
        const SizedBox(height: 16),
        _sellingItemsCard(),
      ],
    );
  }

  Widget _sellingItemsCard() {
    final t = AdminTokens.of(context);
    final group = _selectedItem;
    final n = group?.sellableVariants.length ?? 0;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.accentTint,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          Icon(Icons.layers_rounded, color: t.accentText),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Selling items',
                  style: GoogleFonts.inter(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                Text(
                  group == null
                      ? 'Save the group first. A "Default" item is created '
                            'for you.'
                      : '$n item${n == 1 ? '' : 's'} in this group',
                  style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                ),
              ],
            ),
          ),
          if (group != null)
            AdminButton(
              label: 'Manage',
              foreground: t.accentText,
              onPressed: () => _openVariants(group),
            ),
        ],
      ),
    );
  }

  /// "Available: All day / Morning / Afternoon / Night". No choice = sold all
  /// day; otherwise the group shows in the POS grid only while one of the
  /// ticked timings runs (search still finds it and it can still be added).
  Widget _timingPicker() {
    final t = AdminTokens.of(context);
    final active = _timing.sessions.where((s) => s.isActive).toList();
    final ticked = active.where((s) => _selectedSessionIds.contains(s.id));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('AVAILABLE', style: adminLabelStyle(t)),
        const SizedBox(height: 6),
        Wrap(
          spacing: 6,
          runSpacing: 6,
          children: [
            _pill(
              'All day',
              selected: ticked.isEmpty,
              onTap: () => setState(() => _selectedSessionIds = {}),
            ),
            for (final s in active)
              _pill(
                '${s.name} · ${formatTimeOfDay12h(s.startMinute)}–'
                '${formatTimeOfDay12h(s.endMinute)}',
                selected: _selectedSessionIds.contains(s.id),
                onTap: () => setState(() {
                  final next = {..._selectedSessionIds};
                  next.contains(s.id) ? next.remove(s.id) : next.add(s.id);
                  _selectedSessionIds = next;
                }),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          ticked.isEmpty
              ? 'Sold all day.'
              : 'Shown in the POS during ${ticked.map((s) => s.name).join(', ')}. '
                    'Search still finds it at any time.',
          style: GoogleFonts.inter(fontSize: 12, color: t.muted),
        ),
      ],
    );
  }

  static const _noCategory = 'No category';

  /// Category drop-down (replaces the typed "Section" once categories exist).
  /// Hidden categories aren't offered, but a group already using one keeps
  /// showing it.
  Widget _categoryPicker() {
    final current = _sectionController.text.trim();
    final names = [
      _noCategory,
      for (final c in _categories)
        if (c.isActive || c.name == current) c.name,
    ];
    if (current.isNotEmpty && !names.contains(current)) names.add(current);
    return AdminDropdown(
      label: 'Category',
      value: current.isEmpty ? _noCategory : current,
      items: names,
      onChanged: (v) => setState(
        () => _sectionController.text = (v == null || v == _noCategory)
            ? ''
            : v,
      ),
    );
  }

  Widget _pill(
    String label, {
    required bool selected,
    required VoidCallback onTap,
  }) {
    final t = AdminTokens.of(context);
    // Click-only: Tab goes field to field, not through every pill.
    return ExcludeFocus(
      child: InkWell(
        borderRadius: BorderRadius.circular(999),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: selected ? t.accentTint : t.surface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
              color: selected ? AdminTokens.primary : t.inputBorder,
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: selected ? t.accentText : t.text,
            ),
          ),
        ),
      ),
    );
  }

  Widget _swatch(String hex, {required bool selected}) {
    final t = AdminTokens.of(context);
    final c = _parseHex(hex)!;
    return Tooltip(
      message: hex,
      child: ExcludeFocus(
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: () => setState(() => _colorTagController.text = hex),
          child: Container(
            width: 30,
            height: 30,
            decoration: BoxDecoration(
              color: c,
              shape: BoxShape.circle,
              border: Border.all(
                color: selected ? t.text : Colors.transparent,
                width: 2,
              ),
            ),
            child: selected
                ? const Icon(Icons.check_rounded, size: 16, color: Colors.white)
                : null,
          ),
        ),
      ),
    );
  }
}
