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
import '../../../core/widgets/saved_dialog.dart';
import '../../../models/models.dart';
import '../../../providers/providers.dart';
import '../../../core/widgets/shell_notifications.dart';
import 'stock/stock_dashboard_screen.dart';
import 'widgets/admin_ui.dart';
import '../../../core/access/access_guard.dart';
import '../../../core/widgets/app_image.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// Manages the SELLING ITEMS (variants) that belong to one Item Group.
///
/// Example: open the "Dosa" group → Plain Dosa, Ghee Dosa, Masala Dosa…
/// A selling item with an empty/zero Override Rate inherits the group rate.
class ItemVariantScreen extends ConsumerStatefulWidget {
  final Item? item;
  final VoidCallback? onClose;
  const ItemVariantScreen({super.key, this.item, this.onClose});

  @override
  ConsumerState<ItemVariantScreen> createState() => _ItemVariantScreenState();
}

class _ItemVariantScreenState extends ConsumerState<ItemVariantScreen> {
  bool _isLoading = false;
  List<ItemVariant> _variants = [];
  List<Item> _groups = [];
  List<Map<String, dynamic>> _hsns = [];

  String? _selectedGroupId;
  Item? _selectedGroup;

  // List search
  final _searchController = TextEditingController();
  String _searchQuery = '';
  bool _mobileGroupDetailsOpen = false;

  @override
  void initState() {
    super.initState();
    _selectedGroupId = widget.item?.id;
    _selectedGroup = widget.item;
    _initialLoad();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _initialLoad() async {
    setState(() => _isLoading = true);
    try {
      final user = ref.read(authStateProvider).value;
      if (user == null) return;

      final results = await Future.wait([
        Backend.getItemGroups(user.companyId),
        Backend.getCompanyHsns(user.companyId),
      ]);

      final groups = results[0].map((e) => Item.fromJson(e)).toList()
        ..sort(
          (a, b) =>
              a.itemName.toLowerCase().compareTo(b.itemName.toLowerCase()),
        );

      setState(() {
        _groups = groups;
        _hsns = results[1];
        // Opened without a group: start on the first one in the dropdown.
        _selectedGroupId ??= groups.isEmpty ? null : groups.first.id;
        if (_selectedGroupId != null) {
          _selectedGroup = _groups.firstWhere(
            (g) => g.id == _selectedGroupId,
            orElse: () => _selectedGroup ?? _groups.first,
          );
        }
      });

      if (_selectedGroupId != null) await _loadVariants();
    } catch (e) {
      _showError('Load error: $e');
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  Future<void> _loadVariants() async {
    if (_selectedGroupId == null) return;
    try {
      final rows = await Backend.getVariantsByGroup(_selectedGroupId!);
      setState(() {
        _variants = rows.map((e) => ItemVariant.fromJson(e)).toList();
      });
    } catch (e) {
      _showError('Variant load error: $e');
    }
  }

  void _showError(String msg) {
    if (!mounted) return;
    AppFeedback.toast(context, msg, isError: true);
  }

  double get _groupBaseRate => _selectedGroup?.baseRate ?? 0;

  Future<void> _addOrEditVariant([ItemVariant? variant]) async {
    final group = _selectedGroup;
    if (_selectedGroupId == null || group == null) {
      _showError('Please select an Item Group first');
      return;
    }
    _VariantDraft? created;
    final editor = _VariantEditor(
      variant: variant,
      group: group,
      hsns: _hsns,
      gstRegistered: _gstRegistered,
      defaultByDefault: _variants.isEmpty,
      onSave: (d) async {
        final ok = await _saveVariant(
          existing: variant,
          name: d.name,
          overrideRateRaw: d.overrideRateRaw,
          hsnId: d.hsnId,
          description: d.description,
          displayOrder: d.displayOrder,
          isAvailable: d.isAvailable,
          isActive: d.isActive,
          isDefault: d.isDefault,
          foodType: d.foodType,
          pickedImage: d.pickedImage,
          currentImageUrl: d.currentImageUrl,
        );
        if (ok && variant == null) created = d;
        return ok;
      },
    );

    if (MediaQuery.sizeOf(context).width >= 900) {
      // Wide: a right-hand sheet, matching the other admin masters.
      await showGeneralDialog(
        context: context,
        barrierDismissible: true,
        barrierLabel: 'Close',
        barrierColor: Colors.black26,
        transitionDuration: const Duration(milliseconds: 220),
        pageBuilder: (context, _, _) => Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Material(
              color: Colors.transparent,
              child: SizedBox(width: 460, child: editor),
            ),
          ),
        ),
        transitionBuilder: (context, anim, _, child) => SlideTransition(
          position: Tween(
            begin: const Offset(0.15, 0),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: anim, curve: Curves.easeOut)),
          child: FadeTransition(opacity: anim, child: child),
        ),
      );
    } else {
      await showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (context) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: SizedBox(
            height: MediaQuery.sizeOf(context).height * 0.9,
            child: editor,
          ),
        ),
      );
    }

    final draft = created;
    if (draft == null || !mounted) return;
    final override = double.tryParse(draft.overrideRateRaw) ?? 0;
    final hsn = _hsnLabel(draft.hsnId ?? group.hsnId);
    await showSavedDialog(
      context,
      message: '${draft.name} is saved to your menu.',
      slipTitle: 'Item slip',
      total: (
        draft.name,
        '₹${(override > 0 ? override : group.baseRate).toStringAsFixed(2)}',
      ),
      details: [
        ('Group', group.itemName),
        (
          'Type',
          '${draft.foodType[0].toUpperCase()}${draft.foodType.substring(1)}',
        ),
        if (_gstRegistered && hsn != null) ('HSN', hsn),
        ('Status', draft.isAvailable ? 'Available' : 'Unavailable'),
      ],
    );
  }

  Future<bool> _saveVariant({
    required ItemVariant? existing,
    required String name,
    required String overrideRateRaw,
    required String? hsnId,
    required String description,
    required int displayOrder,
    required bool isAvailable,
    required bool isActive,
    required bool isDefault,
    required String foodType,
    required XFile? pickedImage,
    required String? currentImageUrl,
  }) async {
    if (!await ensureAccess(context, 'itm.edit') || !mounted) return false;
    if ((double.tryParse(overrideRateRaw) ?? 0) != (existing?.baseRate ?? 0)) {
      if (!await ensureAccess(context, 'itm.price') || !mounted) return false;
    }
    try {
      final user = ref.read(authStateProvider).value!;
      final id = existing?.id ?? const Uuid().v4();

      String? finalImageUrl = currentImageUrl;
      if (pickedImage != null) {
        final bytes = await pickedImage.readAsBytes();
        final ext = pickedImage.name.split('.').last;
        finalImageUrl = await Backend.uploadItemImage(
          id,
          bytes,
          ext,
        ).timeout(const Duration(seconds: 30));
      }

      // Empty override => inherit (store 0); otherwise the variant overrides.
      final overrideRate = overrideRateRaw.isEmpty
          ? 0.0
          : (double.tryParse(overrideRateRaw) ?? 0);

      await safeApiCall(
        () => Backend.upsertVariant({
          'id': id,
          'item_id': _selectedGroupId,
          'variant_name': name,
          'base_rate': overrideRate,
          'hsn_id': hsnId,
          'description': description.isEmpty ? null : description,
          'image_url': finalImageUrl,
          'display_order': displayOrder,
          'is_available': isAvailable,
          'is_active': isActive,
          'is_default': isDefault,
          'food_type': foodType,
          'updated_by': user.id,
        }),
        timeout: const Duration(seconds: 20),
      );

      // Enforce a single default per group + sync the group pointer.
      if (isDefault) {
        await safeApiCall(
          () => Backend.setDefaultVariant(
            itemId: _selectedGroupId!,
            variantId: id,
          ),
          timeout: const Duration(seconds: 20),
        );
      }

      await _loadVariants().timeout(const Duration(seconds: 20));
      _invalidateGroup();
      return true;
    } catch (e) {
      _showError('Save failed: ${friendlyApiError(e)}');
      return false;
    }
  }

  void _invalidateGroup() {
    final user = ref.read(authStateProvider).value;
    if (user != null) {
      ref.invalidate(itemGroupsProvider(user.companyId));
      ref.invalidate(allItemsProvider(user.companyId));
    }
    if (_selectedGroupId != null) {
      ref.invalidate(variantsByGroupProvider(_selectedGroupId!));
    }
  }

  // ─── Build ─────────────────────────────────────────────────────────────────

  static String _money(double v) =>
      '₹${v.toStringAsFixed(v.truncateToDouble() == v ? 0 : 2)}';

  /// HSN / GST is shown only for a GST registered company.
  bool get _gstRegistered {
    final user = ref.read(authStateProvider).value;
    if (user == null) return false;
    return ref.watch(companyProvider(user.companyId)).value?.hasGst ?? false;
  }

  String? _hsnLabel(String? hsnId) {
    if (hsnId == null) return null;
    final h = _hsns.where((h) => h['id'] == hsnId).firstOrNull;
    return h == null ? null : '${h['hsn_code']} · ${h['gst_rate'] ?? 0}%';
  }

  List<ItemVariant> get _visibleVariants {
    final q = _searchQuery.trim().toLowerCase();
    if (q.isEmpty) return _variants;
    return _variants
        .where((v) => v.variantName.toLowerCase().contains(q))
        .toList();
  }

  void _selectGroup(String? id) {
    if (id == null) return;
    setState(() {
      _selectedGroupId = id;
      _selectedGroup = _groups.firstWhere((g) => g.id == id);
      _variants = [];
      _searchController.clear();
      _searchQuery = '';
    });
    _loadVariants();
  }

  Future<void> _openRecipe(ItemVariant v) async {
    final access = ref.read(currentAccessProvider);
    if (!access.can('stk.view')) {
      if (!await ensureAccess(context, 'stk.view') || !mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) =>
              StockSectionScreen(initialTabIndex: 2, initialVariantId: v.id),
        ),
      );
      return;
    }

    final notification = OpenStockRecipeNotification(v.id)..dispatch(context);
    if (notification.handled) return;

    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) =>
            StockSectionScreen(initialTabIndex: 2, initialVariantId: v.id),
      ),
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
            final isMobile = c.maxWidth < 600;
            final pad = isMobile ? 12.0 : 36.0;
            return RefreshIndicator(
              onRefresh: _loadVariants,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  isMobile ? 12 : 24,
                  pad,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  AdminPageHeader(
                    title: 'Item Variant',
                    subtitle: 'Selling items inside each group.',
                    showLeading: widget.onClose == null,
                    actions: [
                      AdminButton(
                        label: 'Refresh',
                        icon: Icons.refresh_rounded,
                        onPressed: _isLoading ? null : _initialLoad,
                      ),
                      AdminButton(
                        label: 'New item',
                        icon: Icons.add_rounded,
                        primary: true,
                        onPressed: _selectedGroupId == null
                            ? null
                            : () => _addOrEditVariant(),
                      ),
                      if (widget.onClose != null)
                        IconButton(
                          onPressed: widget.onClose,
                          tooltip: 'Close',
                          icon: const Icon(Icons.close_rounded),
                        ),
                    ],
                  ),
                  SizedBox(height: isMobile ? 12 : 20),
                  isMobile
                      ? _mobileGroupBar()
                      : _groupBar(c.maxWidth >= 720),
                  SizedBox(height: isMobile ? 12 : 16),
                  ..._body(c.maxWidth >= 720, isMobile: isMobile),
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  List<Widget> _body(bool wide, {bool isMobile = false}) {
    final t = AdminTokens.of(context);
    if (_isLoading) {
      return const [
        Padding(
          padding: EdgeInsets.only(top: 60),
          child: Center(child: CircularProgressIndicator()),
        ),
      ];
    }
    if (_selectedGroupId == null) {
      return [
        _placeholder(
          Icons.category_outlined,
          'Pick an item group',
          'Choose a group above to see and manage its selling items.',
        ),
      ];
    }
    if (_variants.isEmpty) {
      return [
        _placeholder(
          Icons.layers_outlined,
          'No selling items yet',
          'Add the first item sold under ${_selectedGroup?.itemName ?? 'this group'}.',
          action: AdminButton(
            label: 'Add selling item',
            icon: Icons.add_rounded,
            primary: true,
            onPressed: () => _addOrEditVariant(),
          ),
        ),
      ];
    }
    final rows = _visibleVariants;
    return [
      Row(
        children: [
          if (!isMobile)
            Expanded(
              child: Text(
                '${_variants.length} selling item${_variants.length == 1 ? '' : 's'}',
                style: adminHeadingStyle(t, size: 16),
              ),
            )
          else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: t.border),
              ),
              child: Text(
                '${_variants.length} items',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: t.text,
                ),
              ),
            ),
            const SizedBox(width: 8),
          ],
          if (isMobile)
            Expanded(
              child: TextField(
                controller: _searchController,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                onChanged: (v) => setState(() => _searchQuery = v),
                style: GoogleFonts.inter(fontSize: 13.5, color: t.text),
                decoration: adminInputDecoration(
                  t,
                  hint: 'Search selling items…',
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
            )
          else
            SizedBox(
              width: 240,
              child: TextField(
                controller: _searchController,
                textCapitalization: TextCapitalization.sentences,
                inputFormatters: const [FirstLetterCapsFormatter()],
                onChanged: (v) => setState(() => _searchQuery = v),
                style: GoogleFonts.inter(fontSize: 14, color: t.text),
                decoration: adminInputDecoration(t, hint: 'Search selling items…')
                    .copyWith(
                      prefixIcon: Icon(Icons.search_rounded, color: t.muted),
                    ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      if (rows.isEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 24),
          child: Center(
            child: Text(
              'No matches for "$_searchQuery"',
              style: GoogleFonts.inter(color: t.muted),
            ),
          ),
        )
      else if (wide)
        _variantTable(rows)
      else
        for (final v in rows) _variantCard(v),
    ];
  }

  Widget _mobileGroupBar() {
    final t = AdminTokens.of(context);
    final g = _selectedGroup;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Expanded(
                child: InkWell(
                  onTap: _openMobileGroupPickerSheet,
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 11,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: t.subtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.inputBorder),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.category_rounded,
                          size: 16,
                          color: AdminTokens.primary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: MoneyText(
                            g == null
                                ? 'Select a group'
                                : '${g.itemName} · ${_money(_groupBaseRate)}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                              color: t.text,
                            ),
                          ),
                        ),
                        Icon(
                          Icons.keyboard_arrow_down_rounded,
                          size: 18,
                          color: t.muted,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (g != null) ...[
                const SizedBox(width: 8),
                InkWell(
                  onTap: () => setState(
                    () => _mobileGroupDetailsOpen = !_mobileGroupDetailsOpen,
                  ),
                  borderRadius: BorderRadius.circular(10),
                  child: Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: _mobileGroupDetailsOpen ? t.accentTint : t.subtle,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: _mobileGroupDetailsOpen
                            ? AdminTokens.primary
                            : t.inputBorder,
                      ),
                    ),
                    child: Icon(
                      Icons.info_outline_rounded,
                      size: 18,
                      color: _mobileGroupDetailsOpen
                          ? AdminTokens.primary
                          : t.text,
                    ),
                  ),
                ),
              ],
            ],
          ),
          if (g != null && _mobileGroupDetailsOpen) ...[
            const SizedBox(height: 10),
            Wrap(
              spacing: 16,
              runSpacing: 6,
              children: [
                MoneyText(
                  'Rate: ${_money(_groupBaseRate)}',
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: t.text,
                  ),
                ),
                Text(
                  'HSN: ${_hsnLabel(g.hsnId) ?? 'None'}',
                  style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                ),
                Text(
                  'Section: ${g.sectionLabel ?? '—'}',
                  style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: t.accentTint,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                'Items without their own rate or HSN inherit the group values.',
                style: GoogleFonts.inter(fontSize: 11.5, color: t.accentText),
              ),
            ),
          ],
        ],
      ),
    );
  }

  void _openMobileGroupPickerSheet() {
    final t = AdminTokens.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('Select Item Group', style: adminHeadingStyle(t, size: 17)),
              const SizedBox(height: 10),
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: _groups.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 6),
                  itemBuilder: (_, i) {
                    final g = _groups[i];
                    final selected = g.id == _selectedGroupId;
                    return InkWell(
                      onTap: () {
                        Navigator.of(sheetCtx).pop();
                        _selectGroup(g.id);
                      },
                      borderRadius: BorderRadius.circular(11),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: selected ? t.accentTint : t.subtle,
                          borderRadius: BorderRadius.circular(11),
                          border: Border.all(
                            color: selected ? AdminTokens.primary : t.border,
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                g.itemCode.isEmpty
                                    ? g.itemName
                                    : '${g.itemName} · ${g.itemCode}',
                                style: GoogleFonts.inter(
                                  fontSize: 13.5,
                                  fontWeight: FontWeight.w700,
                                  color: selected ? t.accentText : t.text,
                                ),
                              ),
                            ),
                            MoneyText(
                              _money(g.baseRate),
                              style: GoogleFonts.spaceGrotesk(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: t.text,
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _groupBar(bool wide) {
    final t = AdminTokens.of(context);
    final g = _selectedGroup;
    final selector = AdminField(
      label: 'Item group',
      child: DropdownButtonFormField<String>(
        key: ValueKey(_selectedGroupId),
        initialValue: _groups.any((x) => x.id == _selectedGroupId)
            ? _selectedGroupId
            : null,
        isExpanded: true,
        hint: const Text('Select a group'),
        style: GoogleFonts.inter(fontSize: 14, color: t.text),
        decoration: adminInputDecoration(t),
        items: [
          for (final x in _groups)
            DropdownMenuItem(
              value: x.id,
              child: Text(
                x.itemCode.isEmpty
                    ? x.itemName
                    : '${x.itemName}  ·  ${x.itemCode}',
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: _selectGroup,
      ),
    );
    if (g == null) return AdminCard(child: selector);

    Widget stat(String label, String value) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label.toUpperCase(), style: adminLabelStyle(t)),
        const SizedBox(height: 4),
        MoneyText(
          value,
          style: GoogleFonts.spaceGrotesk(
            fontSize: 17,
            fontWeight: FontWeight.w600,
            color: t.text,
          ),
        ),
      ],
    );
    final stats = Wrap(
      spacing: 28,
      runSpacing: 12,
      children: [
        stat('Group rate', _money(_groupBaseRate)),
        if (_gstRegistered) stat('Group HSN', _hsnLabel(g.hsnId) ?? 'None'),
        stat('Section', g.sectionLabel ?? '—'),
      ],
    );
    return AdminCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (wide)
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                SizedBox(width: 340, child: selector),
                const SizedBox(width: 28),
                Expanded(child: stats),
              ],
            )
          else ...[
            selector,
            const SizedBox(height: 14),
            stats,
          ],
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
            decoration: BoxDecoration(
              color: t.accentTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              'Items without their own rate or HSN inherit the group values.',
              style: GoogleFonts.inter(fontSize: 12.5, color: t.accentText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _variantTable(List<ItemVariant> rows) {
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
                headCell('Selling item', flex: 4),
                headCell('Rate', align: TextAlign.right),
                const SizedBox(width: 20),
                if (_gstRegistered) headCell('HSN'),
                headCell('Status'),
                const SizedBox(width: 40),
              ],
            ),
          ),
          for (final v in rows) _variantRow(v),
        ],
      ),
    );
  }

  Widget _variantRow(ItemVariant v) {
    final t = AdminTokens.of(context);
    final rate = _selectedGroup?.effectiveRateFor(v) ?? v.baseRate;
    return InkWell(
      onTap: () => _addOrEditVariant(v),
      child: Opacity(
        opacity: v.isActive ? 1 : 0.6,
        child: Container(
          decoration: BoxDecoration(
            border: Border(top: BorderSide(color: t.border)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 10, 12, 10),
          child: Row(
            children: [
              Expanded(flex: 4, child: _nameCell(v)),
              Expanded(
                flex: 2,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    MoneyText(
                      _money(rate),
                      style: GoogleFonts.spaceGrotesk(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: t.text,
                      ),
                    ),
                    if (!v.hasPriceOverride)
                      Text(
                        'inherited',
                        style: GoogleFonts.inter(
                          fontSize: 11.5,
                          color: t.muted,
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              if (_gstRegistered)
                Expanded(
                flex: 2,
                child: Text(
                  _hsnLabel(v.hsnId) ?? 'Inherited',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 13.5, color: t.muted),
                ),
              ),
              Expanded(flex: 2, child: _statusDot(v)),
              _rowMenu(v),
            ],
          ),
        ),
      ),
    );
  }

  Widget _variantCard(ItemVariant v) {
    final t = AdminTokens.of(context);
    final rate = _selectedGroup?.effectiveRateFor(v) ?? v.baseRate;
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
          onTap: () => _addOrEditVariant(v),
          child: Opacity(
            opacity: v.isActive ? 1 : 0.6,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 4, 12),
              child: Row(
                children: [
                  Expanded(child: _nameCell(v)),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      MoneyText(
                        _money(rate),
                        style: GoogleFonts.spaceGrotesk(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: t.text,
                        ),
                      ),
                      const SizedBox(height: 4),
                      _statusDot(v),
                    ],
                  ),
                  _rowMenu(v),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _nameCell(ItemVariant v) {
    final t = AdminTokens.of(context);
    final provider = appImageProvider(v.imageUrl);
    return Row(
      children: [
        Container(
          width: 40,
          height: 40,
          decoration: BoxDecoration(
            color: t.accentTint,
            borderRadius: BorderRadius.circular(10),
            image: provider != null
                ? DecorationImage(
                    image: provider,
                    fit: BoxFit.cover,
                  )
                : null,
          ),
          child: provider == null
              ? Icon(Icons.fastfood_outlined, size: 18, color: t.accentText)
              : null,
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: FoodTypeMark(type: v.foodType),
                  ),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          v.variantName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                            color: t.text,
                          ),
                        ),
                        if (v.isDefault)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 7,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: t.accentTint,
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Default',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                color: t.accentText,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
              if ((v.description ?? '').isNotEmpty)
                Text(
                  v.description!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _statusDot(ItemVariant v) {
    final t = AdminTokens.of(context);
    final (label, color) = !v.isActive
        ? ('Inactive', const Color(0xFF9E948A))
        : !v.isAvailable
        ? ('Unavailable', const Color(0xFFE08A00))
        : ('Available', AdminTokens.success);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 8,
          height: 8,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 7),
        Text(label, style: GoogleFonts.inter(fontSize: 13, color: t.muted)),
      ],
    );
  }

  Widget _rowMenu(ItemVariant v) {
    final t = AdminTokens.of(context);
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert_rounded, color: t.muted, size: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
      onSelected: (a) {
        if (a == 'edit') _addOrEditVariant(v);
        if (a == 'recipe') _openRecipe(v);
        if (a == 'delete') _deleteVariant(v);
      },
      itemBuilder: (_) => [
        PopupMenuItem(
          value: 'edit',
          child: Text('Edit item', style: GoogleFonts.inter(fontSize: 13)),
        ),
        PopupMenuItem(
          value: 'recipe',
          child: Text('Edit recipe', style: GoogleFonts.inter(fontSize: 13)),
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

  Widget _placeholder(
    IconData icon,
    String title,
    String body, {
    Widget? action,
  }) {
    final t = AdminTokens.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 40),
      child: Column(
        children: [
          Icon(icon, size: 44, color: t.muted),
          const SizedBox(height: 12),
          Text(title, style: adminHeadingStyle(t)),
          const SizedBox(height: 6),
          Text(
            body,
            textAlign: TextAlign.center,
            style: GoogleFonts.inter(fontSize: 13.5, color: t.muted),
          ),
          if (action != null) ...[const SizedBox(height: 16), action],
        ],
      ),
    );
  }

  Future<void> _deleteVariant(ItemVariant v) async {
    if (!await ensureAccess(context, 'itm.delete') || !mounted) return;
    final confirm = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete Selling Item?'),
        content: Text('Delete "${v.variantName}"? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Delete',
              style: TextStyle(color: AdminTokens.danger),
            ),
          ),
        ],
      ),
    );

    if (confirm == true) {
      try {
        await safeApiCall(
          () => Backend.deleteVariant(v.id),
          timeout: const Duration(seconds: 20),
        );
        // If we removed the default, promote the next sellable item.
        if (v.isDefault) {
          await _loadVariants().timeout(const Duration(seconds: 20));
          final next = _variants.where((x) => x.isActive).toList();
          if (next.isNotEmpty) {
            await safeApiCall(
              () => Backend.setDefaultVariant(
                itemId: _selectedGroupId!,
                variantId: next.first.id,
              ),
              timeout: const Duration(seconds: 20),
            );
          }
        }
        await _loadVariants().timeout(const Duration(seconds: 20));
        _invalidateGroup();
      } catch (e) {
        _showError('Delete failed: ${friendlyApiError(e)}');
      }
    }
  }
}

// ─── Selling item editor ──────────────────────────────────────────────────────

/// Values collected by [_VariantEditor], handed to the screen's save logic.
class _VariantDraft {
  const _VariantDraft({
    required this.name,
    required this.overrideRateRaw,
    required this.hsnId,
    required this.description,
    required this.displayOrder,
    required this.isAvailable,
    required this.isActive,
    required this.isDefault,
    required this.foodType,
    required this.pickedImage,
    required this.currentImageUrl,
  });

  final String name;
  final String overrideRateRaw;
  final String? hsnId;
  final String description;
  final int displayOrder;
  final bool isAvailable;
  final bool isActive;
  final bool isDefault;
  final String foodType;
  final XFile? pickedImage;
  final String? currentImageUrl;
}

class _VariantEditor extends StatefulWidget {
  const _VariantEditor({
    required this.variant,
    required this.group,
    required this.hsns,
    required this.gstRegistered,
    required this.defaultByDefault,
    required this.onSave,
  });

  final ItemVariant? variant;
  final Item group;
  final List<Map<String, dynamic>> hsns;
  final bool gstRegistered;

  /// New items become the default when the group has none yet.
  final bool defaultByDefault;
  final Future<bool> Function(_VariantDraft draft) onSave;

  @override
  State<_VariantEditor> createState() => _VariantEditorState();
}

class _VariantEditorState extends State<_VariantEditor> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name;
  late final TextEditingController _rate;
  late final TextEditingController _desc;
  late final TextEditingController _order;

  String? _hsnId;
  late String _foodType;
  late bool _isAvailable;
  late bool _isActive;
  late bool _isDefault;
  XFile? _pickedImage;
  Uint8List? _pickedImageBytes;
  String? _imageUrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final v = widget.variant;
    _name = TextEditingController(text: v?.variantName ?? '');
    // Show the override rate only when it actually overrides; otherwise leave
    // blank so the user sees it is inheriting the group rate.
    _rate = TextEditingController(
      text: (v != null && v.hasPriceOverride)
          ? v.baseRate.toStringAsFixed(
              v.baseRate.truncateToDouble() == v.baseRate ? 0 : 2,
            )
          : '',
    );
    _desc = TextEditingController(text: v?.description ?? '');
    _order = TextEditingController(text: v?.displayOrder.toString() ?? '0');
    _hsnId = v?.hsnId ?? widget.group.hsnId;
    _foodType = v?.foodType ?? 'veg';
    _isAvailable = v?.isAvailable ?? true;
    _isActive = v?.isActive ?? true;
    _isDefault = v?.isDefault ?? widget.defaultByDefault;
    _imageUrl = v?.imageUrl;
  }

  @override
  void dispose() {
    _name.dispose();
    _rate.dispose();
    _desc.dispose();
    _order.dispose();
    super.dispose();
  }

  Future<void> _pickImage() async {
    final img = await ImagePicker().pickImage(
      source: ImageSource.gallery,
      maxWidth: 600,
      maxHeight: 600,
      imageQuality: 75,
    );
    if (img == null) return;
    final bytes = await img.readAsBytes();
    if (!mounted) return;
    setState(() {
      _pickedImage = img;
      _pickedImageBytes = bytes;
    });
  }

  Future<void> _submit() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    setState(() => _saving = true);
    final ok = await widget.onSave(
      _VariantDraft(
        name: _name.text.trim(),
        overrideRateRaw: _rate.text.trim(),
        hsnId: _hsnId,
        description: _desc.text.trim(),
        displayOrder: int.tryParse(_order.text.trim()) ?? 0,
        isAvailable: _isAvailable,
        isActive: _isActive,
        isDefault: _isDefault,
        foodType: _foodType,
        pickedImage: _pickedImage,
        currentImageUrl: _imageUrl,
      ),
    );
    if (!mounted) return;
    if (ok) {
      Navigator.pop(context);
    } else {
      setState(() => _saving = false);
    }
  }

  String _groupRateText() {
    final r = widget.group.baseRate;
    return '₹${r.toStringAsFixed(r.truncateToDouble() == r ? 0 : 2)}';
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Form(
        key: _formKey,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 12, 12),
              child: _header(t),
            ),
            Divider(height: 1, color: t.border),
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                child: _fields(t),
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
                  AdminButton(
                    label: 'Cancel',
                    onPressed: _saving ? null : () => Navigator.pop(context),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: AdminButton(
                      label: widget.variant == null
                          ? 'Create item'
                          : 'Save item',
                      primary: true,
                      loading: _saving,
                      onPressed: _submit,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(AdminTokens t) {
    final ImageProvider? image = _pickedImageBytes != null
        ? MemoryImage(_pickedImageBytes!)
        : appImageProvider(_imageUrl);
    return Row(
      children: [
        Tooltip(
          message: 'Change image',
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: _saving ? null : _pickImage,
            child: Container(
              width: 56,
              height: 56,
              decoration: BoxDecoration(
                color: t.accentTint,
                borderRadius: BorderRadius.circular(14),
                image: image != null
                    ? DecorationImage(image: image, fit: BoxFit.cover)
                    : null,
              ),
              child: image == null
                  ? Icon(
                      Icons.add_photo_alternate_outlined,
                      color: t.accentText,
                    )
                  : null,
            ),
          ),
        ),
        const SizedBox(width: 14),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'IN ${widget.group.itemName.toUpperCase()}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: adminLabelStyle(t),
              ),
              Text(
                widget.variant == null
                    ? 'New selling item'
                    : 'Edit selling item',
                style: adminHeadingStyle(t, size: 18),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Close',
          onPressed: _saving ? null : () => Navigator.pop(context),
          icon: Icon(Icons.close_rounded, color: t.muted),
        ),
      ],
    );
  }

  Widget _fields(AdminTokens t) {
    // Switched-off codes are hidden unless this item already uses one.
    final choices = [
      for (final h in widget.hsns)
        if ((h['is_active'] as bool? ?? true) || h['id'] == _hsnId) h,
    ];
    final hsnIds = choices.map((h) => h['id'] as String).toSet();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminTextField(
          label: 'Item name',
          controller: _name,
          hint: 'e.g. Ghee Dosa',
          validator: (v) => (v == null || v.trim().isEmpty)
              ? 'Variant name is required'
              : null,
        ),
        const SizedBox(height: 14),
        Text('FOOD TYPE', style: adminLabelStyle(t)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (final (value, label) in const [
              ('veg', 'Veg'),
              ('egg', 'Egg'),
              ('non-veg', 'Non-veg'),
            ]) ...[
              Expanded(child: _foodOption(t, value, label)),
              if (value != 'non-veg') const SizedBox(width: 8),
            ],
          ],
        ),
        const SizedBox(height: 14),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: AdminTextField(
                label: 'Rate override (₹)',
                controller: _rate,
                hint: _groupRateText(),
                helper: 'Empty = group rate',
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                formatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'^\d*\.?\d{0,2}')),
                ],
                validator: (v) {
                  final raw = (v ?? '').trim();
                  if (raw.isEmpty) return null; // inherits
                  final parsed = double.tryParse(raw);
                  if (parsed == null) return 'Enter a valid number';
                  if (parsed < 0) return 'Override rate must be ≥ 0';
                  return null;
                },
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: AdminTextField(
                label: 'Display order',
                controller: _order,
                keyboardType: TextInputType.number,
                formatters: [FilteringTextInputFormatter.digitsOnly],
                validator: (v) {
                  final raw = (v ?? '').trim();
                  if (raw.isEmpty) return null;
                  final parsed = int.tryParse(raw);
                  if (parsed == null) return 'Enter a whole number';
                  if (parsed < 0) return 'Display order must be ≥ 0';
                  return null;
                },
              ),
            ),
          ],
        ),
        if (widget.gstRegistered) ...[
          const SizedBox(height: 14),
          AdminField(
            label: 'HSN code',
            child: DropdownButtonFormField<String?>(
              initialValue: hsnIds.contains(_hsnId) ? _hsnId : null,
              isExpanded: true,
              style: GoogleFonts.inter(fontSize: 14, color: t.text),
              decoration: adminInputDecoration(t),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('Inherit group HSN'),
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
              onChanged: (v) => setState(() => _hsnId = v),
            ),
          ),
        ],
        const SizedBox(height: 14),
        AdminTextField(label: 'Description', controller: _desc, maxLines: 2),
        const SizedBox(height: 16),
        AdminSwitchTile(
          title: 'Default item',
          subtitle: 'Added when the group is tapped in the POS',
          value: _isDefault,
          onChanged: (v) => setState(() => _isDefault = v),
        ),
        const SizedBox(height: 8),
        AdminSwitchTile(
          title: 'Available',
          subtitle: 'Turn off when sold out for the day',
          value: _isAvailable,
          onChanged: (v) => setState(() => _isAvailable = v),
        ),
        const SizedBox(height: 8),
        AdminSwitchTile(
          title: 'Active',
          subtitle: 'Hidden everywhere when off',
          value: _isActive,
          onChanged: (v) => setState(() => _isActive = v),
        ),
      ],
    );
  }

  Widget _foodOption(AdminTokens t, String value, String label) {
    final selected = _foodType == value;
    // Click-only: Tab goes Item name → Rate override, not through the options.
    return ExcludeFocus(
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: () => setState(() => _foodType = value),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 10),
          decoration: BoxDecoration(
            color: selected ? t.selectedTint : t.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected ? AdminTokens.primary : t.inputBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              FoodTypeMark(type: value),
              const SizedBox(width: 7),
              Text(
                label,
                style: GoogleFonts.inter(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: t.text,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Indian veg / egg / non-veg mark: coloured square with a dot.
class FoodTypeMark extends StatelessWidget {
  const FoodTypeMark({super.key, required this.type});

  final String type;

  @override
  Widget build(BuildContext context) {
    final color = switch (type) {
      'non-veg' => const Color(0xFFB3261E),
      'egg' => const Color(0xFFE08A00),
      _ => const Color(0xFF2E7D32),
    };
    return Container(
      width: 14,
      height: 14,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        border: Border.all(color: color, width: 1.5),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
    );
  }
}
