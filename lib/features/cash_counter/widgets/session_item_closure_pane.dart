import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/access.dart';
import '../../../models/master_lists.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import '../../../models/session_item_closure.dart';
import '../../../providers/providers.dart';
import '../cash_counter_style.dart';
import 'package:cafe/core/widgets/money_text.dart';

const List<String> kDefaultSessionCloseReasons = [
  'Sold out / Finished',
  'Raw material over',
  'Chef stopped batch',
  'Equipment issue',
];

enum _ClosureFilter { all, open, closed }

/// Cash Counter & POS workspace for marking menu items closed/reopened for a
/// specific meal session (Morning / Afternoon / Dinner) today only.
class SessionItemClosurePane extends ConsumerStatefulWidget {
  const SessionItemClosurePane({
    super.key,
    required this.companyId,
    this.permissionKey = 'cc.itemClose',
    this.initialSessionId,
  });

  final String companyId;
  final String permissionKey;
  final String? initialSessionId;

  /// Opens this manager in a modal dialog (e.g. from POS Terminal).
  static Future<void> showModal(
    BuildContext context, {
    required String companyId,
    String permissionKey = 'pos.itemClose',
    String? initialSessionId,
  }) => showDialog<void>(
    context: context,
    builder: (ctx) {
      final sz = MediaQuery.sizeOf(ctx);
      return Dialog(
        insetPadding: const EdgeInsets.all(16),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: SizedBox(
          width: (sz.width * 0.92).clamp(340, 1080),
          height: (sz.height * 0.86).clamp(440, 760),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18, 12, 12, 12),
                decoration: BoxDecoration(
                  color: CashCounterStyle(ctx).surface,
                  border: Border(
                    bottom: BorderSide(color: CashCounterStyle(ctx).border),
                  ),
                ),
                child: Row(
                  children: [
                    const Icon(
                      Icons.block_rounded,
                      color: CashCounterStyle.brand,
                      size: 20,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Session-Wise Item Close',
                        style: CashCounterStyle(ctx).head(16),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close',
                      onPressed: () => Navigator.of(ctx).pop(),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: SessionItemClosurePane(
                  companyId: companyId,
                  permissionKey: permissionKey,
                  initialSessionId: initialSessionId,
                ),
              ),
            ],
          ),
        ),
      );
    },
  );

  @override
  ConsumerState<SessionItemClosurePane> createState() =>
      _SessionItemClosurePaneState();
}

class _SessionItemClosurePaneState
    extends ConsumerState<SessionItemClosurePane> {
  static const _uuid = Uuid();

  String? _selectedSessionId;
  _ClosureFilter _filter = _ClosureFilter.all;
  String? _selectedCategory;
  String? _selectedGroupId;
  String _search = '';
  bool _busy = false;
  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _selectedSessionId = widget.initialSessionId;
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  MenuSession? _resolveSession(MenuTimingData timing, DateTime now) {
    final activeSessions = [
      for (final s in timing.sessions)
        if (s.isActive) s,
    ];
    if (activeSessions.isEmpty) return null;
    if (_selectedSessionId != null) {
      final hit = activeSessions
          .where((s) => s.id == _selectedSessionId)
          .firstOrNull;
      if (hit != null) return hit;
    }
    return timing.activeAt(now).firstOrNull ?? activeSessions.first;
  }

  List<ItemVariant> _activeVariantsOf(
    Item group, {
    List<ItemVariant>? fallback,
  }) {
    final raw = group.variants.isNotEmpty
        ? group.variants
        : (fallback ?? const <ItemVariant>[]);
    final active =
        [
          for (final v in raw)
            if (v.isActive) v,
        ]..sort((a, b) {
          final byOrder = a.displayOrder.compareTo(b.displayOrder);
          return byOrder != 0
              ? byOrder
              : a.variantName.toLowerCase().compareTo(
                  b.variantName.toLowerCase(),
                );
        });
    return active;
  }

  bool _hasNamedVariants(Item group, List<ItemVariant> activeVariants) {
    if (activeVariants.length > 1) return true;
    if (activeVariants.length == 1 && !activeVariants.first.isDefaultName) {
      return true;
    }
    return group.hasVariants && activeVariants.isEmpty;
  }

  String _entryLabel(Item group, ItemVariant? variant) {
    if (variant == null || variant.isDefaultName) return group.itemName;
    return '${variant.variantName} (${group.itemName})';
  }

  Future<void> _closeEntry(
    Item group,
    MenuSession session,
    DateTime now, {
    ItemVariant? variant,
    int groupVariantCount = 0,
  }) async {
    if (_busy) return;
    if (!await ensureAccess(context, widget.permissionKey)) return;
    if (!mounted) return;
    final label = _entryLabel(group, variant);
    final reason = await _askReason(
      displayName: label,
      session: session,
      isGroupWithVariants: variant == null && groupVariantCount > 1,
      variantCount: groupVariantCount,
    );
    if (reason == null || !mounted) return;

    final user = ref.read(authStateProvider).value;
    final date = sessionBusinessDate(session, now);
    final payload = {
      'id': _uuid.v4(),
      'company_id': widget.companyId,
      'item_id': group.id,
      'variant_id': variant?.id,
      'menu_session_id': session.id,
      'business_date': date,
      'is_closed': true,
      'reason': reason,
      'closed_by': user?.id,
      'closed_by_name': user?.fullName ?? 'Cashier',
      'closed_at': DateTime.now().toUtc().toIso8601String(),
      'reopened_at': null,
      'reopened_by_name': null,
    };

    setState(() => _busy = true);
    try {
      await safeApiCall(() => Backend.saveSessionItemClosure(payload));
      ref.invalidate(sessionItemClosuresProvider(widget.companyId));
      if (mounted) {
        _snack('$label marked CLOSED for ${session.name}');
      }
    } catch (e) {
      if (mounted) _snack('Failed to close item: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopenEntry(
    Item group,
    MenuSession session,
    SessionItemClosure closure,
    SessionClosureIndex index,
    DateTime now, {
    ItemVariant? variant,
    List<ItemVariant> groupVariants = const [],
  }) async {
    if (_busy) return;
    if (!await ensureAccess(context, widget.permissionKey)) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    final reopenedBy = user?.fullName ?? 'Cashier';
    final reopenedAt = DateTime.now().toUtc();
    final label = _entryLabel(group, variant);

    setState(() => _busy = true);
    try {
      if (variant == null) {
        // Reopen the entire group (group-level row + any variant-level rows).
        final activeInGroup = index.activeClosuresForGroupInSession(
          group.id,
          session,
        );
        final targets = activeInGroup.isNotEmpty ? activeInGroup : [closure];
        for (final c in targets) {
          await safeApiCall(
            () => Backend.saveSessionItemClosure(
              c
                  .copyWith(
                    isClosed: false,
                    reopenedAt: reopenedAt,
                    reopenedByName: reopenedBy,
                    updatedAt: reopenedAt,
                  )
                  .toJson(),
            ),
          );
        }
      } else if (closure.isGroupClosure) {
        // Group was closed as a whole, and user reopened a single variant:
        // reopen the group row and preserve closure on the other variants.
        await safeApiCall(
          () => Backend.saveSessionItemClosure(
            closure
                .copyWith(
                  isClosed: false,
                  reopenedAt: reopenedAt,
                  reopenedByName: reopenedBy,
                  updatedAt: reopenedAt,
                )
                .toJson(),
          ),
        );
        final date = sessionBusinessDate(session, now);
        for (final other in groupVariants) {
          if (other.id == variant.id) continue;
          if (index.exactClosureInSession(
                group.id,
                session,
                variantId: other.id,
              ) !=
              null) {
            continue;
          }
          await safeApiCall(
            () => Backend.saveSessionItemClosure({
              'id': _uuid.v4(),
              'company_id': widget.companyId,
              'item_id': group.id,
              'variant_id': other.id,
              'menu_session_id': session.id,
              'business_date': date,
              'is_closed': true,
              'reason': closure.reason,
              'closed_by': closure.closedBy ?? user?.id,
              'closed_by_name': closure.closedByName ?? reopenedBy,
              'closed_at': closure.closedAt.toUtc().toIso8601String(),
              'reopened_at': null,
              'reopened_by_name': null,
            }),
          );
        }
      } else {
        await safeApiCall(
          () => Backend.saveSessionItemClosure(
            closure
                .copyWith(
                  isClosed: false,
                  reopenedAt: reopenedAt,
                  reopenedByName: reopenedBy,
                  updatedAt: reopenedAt,
                )
                .toJson(),
          ),
        );
      }

      ref.invalidate(sessionItemClosuresProvider(widget.companyId));
      if (mounted) {
        _snack('$label reopened for ${session.name}');
      }
    } catch (e) {
      if (mounted) _snack('Failed to reopen item: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopenAll(MenuSession session, DateTime now) async {
    if (_busy) return;
    if (!await ensureAccess(context, widget.permissionKey)) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    final date = sessionBusinessDate(session, now);

    setState(() => _busy = true);
    try {
      await safeApiCall(
        () => Backend.reopenAllSessionItems(
          companyId: widget.companyId,
          menuSessionId: session.id,
          businessDate: date,
          reopenedByName: user?.fullName ?? 'Cashier',
        ),
      );
      ref.invalidate(sessionItemClosuresProvider(widget.companyId));
      if (mounted) {
        _snack('Reopened all items for ${session.name}');
      }
    } catch (e) {
      if (mounted) _snack('Failed to reopen items: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<String?> _askReason({
    required String displayName,
    required MenuSession session,
    bool isGroupWithVariants = false,
    int variantCount = 0,
  }) async {
    var selected = kDefaultSessionCloseReasons.first;
    final customCtrl = TextEditingController();
    return showDialog<String>(
      context: context,
      builder: (ctx) {
        final s = CashCounterStyle(ctx);
        return StatefulBuilder(
          builder: (ctx, setModalState) => AlertDialog(
            backgroundColor: s.surface,
            title: Text('Close Item for ${session.name}', style: s.head(15)),
            content: SizedBox(
              width: 380,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: s.soft,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isGroupWithVariants
                          ? 'All $variantCount variants of $displayName will be locked in POS Terminal and Table Order Take for today\'s ${session.name} session only.'
                          : '$displayName will be locked in POS Terminal and Table Order Take for today\'s ${session.name} session only.',
                      style: s.body(12, color: s.muted),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final r in kDefaultSessionCloseReasons)
                        ChoiceChip(
                          label: Text(
                            r,
                            style: s.body(11.5, weight: FontWeight.w600),
                          ),
                          selected:
                              selected == r && customCtrl.text.trim().isEmpty,
                          onSelected: (_) => setModalState(() {
                            selected = r;
                            customCtrl.clear();
                          }),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    controller: customCtrl,
                    onChanged: (_) => setModalState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Custom reason (optional)',
                      hintText: 'e.g. Handi finished early',
                      border: OutlineInputBorder(),
                      isDense: true,
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Cancel'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: s.danger),
                onPressed: () {
                  final custom = customCtrl.text.trim();
                  Navigator.of(ctx).pop(custom.isNotEmpty ? custom : selected);
                },
                child: const Text('Mark Closed'),
              ),
            ],
          ),
        );
      },
    );
  }

  void _snack(String msg, {bool isError = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: MoneyText(msg),
        backgroundColor: isError ? Colors.red.shade700 : null,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = CashCounterStyle(context);
    final access = ref.watch(currentAccessProvider);
    final timing =
        ref.watch(menuTimingProvider(widget.companyId)).value ??
        MenuTimingData.empty;
    final now = ref.watch(menuClockProvider).value ?? DateTime.now();
    final closures =
        ref.watch(sessionItemClosuresProvider(widget.companyId)).value ??
        const <SessionItemClosure>[];
    final items =
        ref.watch(allItemsProvider(widget.companyId)).value ?? const <Item>[];
    final categories =
        ref.watch(itemCategoriesProvider(widget.companyId)).value ??
        const <ItemCategory>[];

    final activeSessions = [
      for (final m in timing.sessions)
        if (m.isActive) m,
    ];
    final selected = _resolveSession(timing, now);

    if (selected == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.schedule_rounded, size: 42, color: s.subtle),
              const SizedBox(height: 10),
              Text('No Menu Timings Configured', style: s.head(16)),
              const SizedBox(height: 6),
              Text(
                'Add Morning / Afternoon / Dinner sessions in Menu Timings to close items per session.',
                textAlign: TextAlign.center,
                style: s.body(13, color: s.muted),
              ),
            ],
          ),
        ),
      );
    }

    final index = SessionClosureIndex(
      closures: closures,
      timing: timing,
      now: now,
    );
    final liveIds = {for (final m in timing.activeAt(now)) m.id};
    final canEdit = access.can(widget.permissionKey);
    final needsManager = access.level(widget.permissionKey) == AccessLevel.ask;

    // Groups belonging to this session (or all-day)
    final sessionGroups = [
      for (final it in items)
        if (it.isActive &&
            (timing.isAllDay(it.id) ||
                timing.effectiveSessionIds(it.id).contains(selected.id)))
          it,
    ];
    final catMap = {for (final c in categories) c.id: c.name};
    String catNameOf(Item it) =>
        (it.categoryId != null ? catMap[it.categoryId!] : null) ??
        (it.sectionLabel?.trim().isNotEmpty == true
            ? it.sectionLabel!.trim()
            : 'Other');

    final catNames = {for (final it in sessionGroups) catNameOf(it)}.toList()
      ..sort();
    if (_selectedCategory != null && !catNames.contains(_selectedCategory)) {
      _selectedCategory = null;
    }

    final selectedGroup = _selectedGroupId == null
        ? null
        : sessionGroups.where((g) => g.id == _selectedGroupId).firstOrNull;
    if (_selectedGroupId != null && selectedGroup == null) {
      _selectedGroupId = null;
    }

    // Lazy fallback only if a group marks hasVariants but didn't embed variants.
    final fallbackVariants =
        selectedGroup != null &&
            selectedGroup.hasVariants &&
            selectedGroup.variants.isEmpty
        ? ref.watch(variantsByGroupProvider(selectedGroup.id)).value
        : null;

    final q = _search.trim().toLowerCase();
    final showFlatVariants =
        selectedGroup == null &&
        (q.isNotEmpty || _filter == _ClosureFilter.closed);

    final List<({Item group, ItemVariant? variant})> flatEntries = [];
    if (selectedGroup != null) {
      final variants = _activeVariantsOf(
        selectedGroup,
        fallback: fallbackVariants,
      );
      if (variants.isEmpty) {
        final closure = index.closureForItemInSession(
          selectedGroup.id,
          selected,
        );
        final matchesFilter =
            _filter == _ClosureFilter.all ||
            (_filter == _ClosureFilter.closed && closure != null) ||
            (_filter == _ClosureFilter.open && closure == null);
        if (matchesFilter) {
          flatEntries.add((group: selectedGroup, variant: null));
        }
      } else {
        for (final v in variants) {
          final closure = index.closureForItemInSession(
            selectedGroup.id,
            selected,
            variantId: v.id,
          );
          final matchesSearch =
              q.isEmpty ||
              v.variantName.toLowerCase().contains(q) ||
              selectedGroup.itemName.toLowerCase().contains(q);
          final matchesFilter =
              _filter == _ClosureFilter.all ||
              (_filter == _ClosureFilter.closed && closure != null) ||
              (_filter == _ClosureFilter.open && closure == null);
          if (matchesSearch && matchesFilter) {
            flatEntries.add((group: selectedGroup, variant: v));
          }
        }
      }
    } else if (showFlatVariants) {
      for (final g in sessionGroups) {
        if (_selectedCategory != null && catNameOf(g) != _selectedCategory) {
          continue;
        }
        final variants = _activeVariantsOf(g);
        if (variants.isEmpty) {
          final closure = index.closureForItemInSession(g.id, selected);
          final matchesSearch =
              q.isEmpty ||
              g.itemName.toLowerCase().contains(q) ||
              catNameOf(g).toLowerCase().contains(q);
          final matchesFilter =
              _filter == _ClosureFilter.all ||
              (_filter == _ClosureFilter.closed && closure != null) ||
              (_filter == _ClosureFilter.open && closure == null);
          if (matchesSearch && matchesFilter) {
            flatEntries.add((group: g, variant: null));
          }
        } else {
          for (final v in variants) {
            final closure = index.closureForItemInSession(
              g.id,
              selected,
              variantId: v.id,
            );
            final matchesSearch =
                q.isEmpty ||
                v.variantName.toLowerCase().contains(q) ||
                g.itemName.toLowerCase().contains(q) ||
                catNameOf(g).toLowerCase().contains(q);
            final matchesFilter =
                _filter == _ClosureFilter.all ||
                (_filter == _ClosureFilter.closed && closure != null) ||
                (_filter == _ClosureFilter.open && closure == null);
            if (matchesSearch && matchesFilter) {
              flatEntries.add((group: g, variant: v));
            }
          }
        }
      }
    }

    final filteredGroups = [
      for (final it in sessionGroups)
        if (_selectedCategory == null || catNameOf(it) == _selectedCategory)
          if (_filter == _ClosureFilter.all ||
              (_filter == _ClosureFilter.open &&
                  !index.isGroupFullyClosedInSession(it, selected)))
            it,
    ];

    final closedForSelected = index.activeClosuresForSession(selected);
    final todayStr = sessionBusinessDate(selected, now);
    final logEntries =
        [
          for (final c in closures)
            if (c.businessDate == todayStr) c,
        ]..sort(
          (a, b) =>
              (b.updatedAt ?? b.closedAt).compareTo(a.updatedAt ?? a.closedAt),
        );
    final itemById = {for (final it in items) it.id: it};
    final sessionById = {for (final m in activeSessions) m.id: m};

    String logItemLabel(SessionItemClosure c) {
      final group = itemById[c.itemId];
      if (group == null) return 'Item';
      if (c.variantId != null) {
        final variant = group.variants
            .where((v) => v.id == c.variantId)
            .firstOrNull;
        if (variant != null && !variant.isDefaultName) {
          return '${variant.variantName} (${group.itemName})';
        }
      }
      final activeVars = _activeVariantsOf(group);
      if (_hasNamedVariants(group, activeVars) && c.variantId == null) {
        return '${group.itemName} (All variants)';
      }
      return group.itemName;
    }

    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 820;
        final mainCol = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Session tabs + filters
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                color: s.tint,
                border: Border(bottom: BorderSide(color: s.border)),
              ),
              child: Wrap(
                spacing: 10,
                runSpacing: 8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final m in activeSessions)
                        _SessionChipButton(
                          s: s,
                          session: m,
                          isSelected: m.id == selected.id,
                          isLive: liveIds.contains(m.id),
                          closedCount: index.activeClosuresForSession(m).length,
                          onTap: () =>
                              setState(() => _selectedSessionId = m.id),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      SizedBox(
                        width: 210,
                        child: TextField(
                          controller: _searchCtrl,
                          onChanged: (v) => setState(() => _search = v),
                          style: s.body(12.5),
                          decoration: InputDecoration(
                            hintText: 'Filter dishes…',
                            prefixIcon: const Icon(
                              Icons.search_rounded,
                              size: 17,
                            ),
                            suffixIcon: _search.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(
                                      Icons.clear_rounded,
                                      size: 16,
                                    ),
                                    onPressed: () {
                                      _searchCtrl.clear();
                                      setState(() => _search = '');
                                    },
                                  ),
                            filled: true,
                            fillColor: s.surface,
                            isDense: true,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 8,
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: s.border),
                            ),
                          ),
                        ),
                      ),
                      SegmentedButton<_ClosureFilter>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: _ClosureFilter.all,
                            label: Text('All'),
                          ),
                          ButtonSegment(
                            value: _ClosureFilter.open,
                            label: Text('Open'),
                          ),
                          ButtonSegment(
                            value: _ClosureFilter.closed,
                            label: Text('Closed'),
                          ),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (v) =>
                            setState(() => _filter = v.first),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (!canEdit)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                color: s.dangerBg,
                child: Text(
                  'Read-only: Your role does not have permission (${widget.permissionKey}) to close or reopen items.',
                  style: s.body(12, weight: FontWeight.w700, color: s.danger),
                ),
              ),
            // Category chips or Group drill-down header
            if (selectedGroup != null)
              _buildGroupDrillHeader(
                s,
                group: selectedGroup,
                categoryName: catNameOf(selectedGroup),
                variants: _activeVariantsOf(
                  selectedGroup,
                  fallback: fallbackVariants,
                ),
                session: selected,
                index: index,
                now: now,
                canEdit: canEdit,
                needsManager: needsManager,
              )
            else
              SizedBox(
                height: 44,
                child: ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 7,
                  ),
                  children: [
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: const Text('All Categories'),
                        selected: _selectedCategory == null,
                        onSelected: (_) =>
                            setState(() => _selectedCategory = null),
                      ),
                    ),
                    for (final cat in catNames)
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: ChoiceChip(
                          label: Text(cat),
                          selected: _selectedCategory == cat,
                          onSelected: (_) =>
                              setState(() => _selectedCategory = cat),
                        ),
                      ),
                  ],
                ),
              ),
            // Item / Variant grid
            Expanded(
              child: (selectedGroup != null || showFlatVariants)
                  ? _buildVariantGrid(
                      s,
                      entries: flatEntries,
                      session: selected,
                      index: index,
                      timing: timing,
                      now: now,
                      catNameOf: catNameOf,
                      canEdit: canEdit,
                      needsManager: needsManager,
                      fallbackVariants: fallbackVariants,
                      emptyMessage: selectedGroup != null
                          ? 'No variants match this filter in ${selectedGroup.itemName}.'
                          : (_filter == _ClosureFilter.closed
                                ? 'No closed items or variants in ${selected.name}.'
                                : 'No dishes match "$q".'),
                    )
                  : _buildGroupGrid(
                      s,
                      groups: filteredGroups,
                      session: selected,
                      index: index,
                      timing: timing,
                      now: now,
                      catNameOf: catNameOf,
                      canEdit: canEdit,
                      needsManager: needsManager,
                    ),
            ),
          ],
        );

        final logPanel = Container(
          width: wide ? 320 : double.infinity,
          decoration: BoxDecoration(
            color: s.surface,
            border: wide
                ? Border(left: BorderSide(color: s.border))
                : Border(top: BorderSide(color: s.border)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 12, 10),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Session Closure Log', style: s.head(14)),
                          Text(
                            'Applies to ${selected.name} today only',
                            style: s.body(11, color: s.muted),
                          ),
                        ],
                      ),
                    ),
                    TextButton(
                      onPressed:
                          canEdit && closedForSelected.isNotEmpty && !_busy
                          ? () => _reopenAll(selected, now)
                          : null,
                      child: const Text('Reopen All'),
                    ),
                  ],
                ),
              ),
              Divider(height: 1, color: s.border),
              Expanded(
                child: logEntries.isEmpty
                    ? Center(
                        child: Text(
                          'No closures logged today.',
                          style: s.body(12, color: s.muted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: logEntries.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (context, i) {
                          final c = logEntries[i];
                          final name = logItemLabel(c);
                          final sName =
                              sessionById[c.menuSessionId]?.name ?? 'Session';
                          final t =
                              (c.isClosed
                                      ? c.closedAt
                                      : (c.reopenedAt ?? c.closedAt))
                                  .toLocal();
                          final hh = t.hour % 12 == 0 ? 12 : t.hour % 12;
                          final mm = t.minute.toString().padLeft(2, '0');
                          final ampm = t.hour < 12 ? 'am' : 'pm';
                          return Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: s.soft,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: s.border),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 6,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: c.isClosed
                                            ? s.dangerBg
                                            : s.successBg,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        c.isClosed ? 'CLOSED' : 'REOPENED',
                                        style: s.body(
                                          9.5,
                                          weight: FontWeight.w800,
                                          color: c.isClosed
                                              ? s.danger
                                              : s.success,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: s.body(
                                          12,
                                          weight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Text(
                                      '$hh:$mm $ampm',
                                      style: s.mono(10.5, color: s.muted),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 4),
                                Text(
                                  '$sName · ${c.isClosed ? (c.reason ?? 'Closed') : 'Restored'} · by ${c.isClosed ? (c.closedByName ?? 'Counter') : (c.reopenedByName ?? 'Counter')}',
                                  style: s.body(11, color: s.muted),
                                ),
                              ],
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );

        if (wide) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: mainCol),
              logPanel,
            ],
          );
        }
        return Column(
          children: [
            Expanded(flex: 3, child: mainCol),
            Expanded(flex: 2, child: logPanel),
          ],
        );
      },
    );
  }

  Widget _buildGroupDrillHeader(
    CashCounterStyle s, {
    required Item group,
    required String categoryName,
    required List<ItemVariant> variants,
    required MenuSession session,
    required SessionClosureIndex index,
    required DateTime now,
    required bool canEdit,
    required bool needsManager,
  }) {
    final closedCount = index.closedVariantCountForGroup(group, session);
    final anyClosed = index
        .activeClosuresForGroupInSession(group.id, session)
        .isNotEmpty;
    final fullyClosed = index.isGroupFullyClosedInSession(group, session);
    final groupClosure = index.exactClosureInSession(group.id, session);

    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 16, 8),
      decoration: BoxDecoration(
        color: s.surface,
        border: Border(bottom: BorderSide(color: s.border)),
      ),
      child: Row(
        children: [
          OutlinedButton.icon(
            onPressed: () => setState(() => _selectedGroupId = null),
            icon: const Icon(Icons.arrow_back_rounded, size: 16),
            label: const Text('All Groups'),
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              visualDensity: VisualDensity.compact,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  group.itemName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.head(14),
                ),
                Text(
                  '$categoryName · ${variants.length} variant${variants.length == 1 ? '' : 's'}'
                  '${closedCount > 0 ? ' · $closedCount closed' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: s.body(
                    11,
                    color: closedCount > 0 ? s.danger : s.muted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          if (anyClosed)
            FilledButton.tonal(
              onPressed: canEdit && !_busy
                  ? () => _reopenEntry(
                      group,
                      session,
                      groupClosure ??
                          index
                              .activeClosuresForGroupInSession(
                                group.id,
                                session,
                              )
                              .first,
                      index,
                      now,
                      groupVariants: variants,
                    )
                  : null,
              style: FilledButton.styleFrom(
                backgroundColor: s.successBg,
                foregroundColor: s.success,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              child: Text(
                needsManager ? '🔐 Reopen Group' : 'Reopen Group',
                style: s.body(11.5, weight: FontWeight.w700, color: s.success),
              ),
            ),
          if (!fullyClosed) ...[
            if (anyClosed) const SizedBox(width: 6),
            OutlinedButton(
              onPressed: canEdit && !_busy
                  ? () => _closeEntry(
                      group,
                      session,
                      now,
                      groupVariantCount: variants.length,
                    )
                  : null,
              style: OutlinedButton.styleFrom(
                foregroundColor: s.danger,
                side: BorderSide(color: s.danger.withValues(alpha: 0.45)),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
              ),
              child: Text(
                needsManager
                    ? '🔐 Close Group'
                    : 'Close Group (${session.name})',
                style: s.body(11.5, weight: FontWeight.w700, color: s.danger),
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildGroupGrid(
    CashCounterStyle s, {
    required List<Item> groups,
    required MenuSession session,
    required SessionClosureIndex index,
    required MenuTimingData timing,
    required DateTime now,
    required String Function(Item) catNameOf,
    required bool canEdit,
    required bool needsManager,
  }) {
    if (groups.isEmpty) {
      return Center(
        child: Text(
          'No items match this filter.',
          style: s.body(13, color: s.muted),
        ),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 430,
        mainAxisExtent: 102,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: groups.length,
      itemBuilder: (context, i) {
        final group = groups[i];
        final activeVariants = _activeVariantsOf(group);
        final hasNamed = _hasNamedVariants(group, activeVariants);
        final groupClosure = index.exactClosureInSession(group.id, session);
        final anyGroupClosure = index.activeClosuresForGroupInSession(
          group.id,
          session,
        );
        final closedCount = index.closedVariantCountForGroup(group, session);
        final fullyClosed = index.isGroupFullyClosedInSession(group, session);
        final partiallyClosed = !fullyClosed && closedCount > 0;
        final isAllDay = timing.isAllDay(group.id);

        final cardBg = fullyClosed
            ? s.dangerBg.withValues(alpha: 0.45)
            : partiallyClosed
            ? CashCounterStyle.brand.withValues(alpha: 0.06)
            : s.surface;
        final cardBorder = fullyClosed
            ? s.danger
            : partiallyClosed
            ? CashCounterStyle.brand.withValues(alpha: 0.55)
            : s.border;

        return Material(
          color: cardBg,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            onTap: hasNamed
                ? () => setState(() => _selectedGroupId = group.id)
                : null,
            borderRadius: BorderRadius.circular(14),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                  color: cardBorder,
                  width: (fullyClosed || partiallyClosed) ? 1.4 : 1,
                ),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Text(
                          group.itemName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: s.body(13, weight: FontWeight.w700),
                        ),
                        const SizedBox(height: 3),
                        MoneyText(
                          '₹${group.rate.toStringAsFixed(0)} · ${catNameOf(group)}'
                          '${hasNamed ? ' · ${activeVariants.isNotEmpty ? '${activeVariants.length} variants' : 'Variants'}' : ''}'
                          '${isAllDay ? ' · All-Day' : ''}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: s.body(11, color: s.muted),
                        ),
                        if (fullyClosed) ...[
                          const SizedBox(height: 3),
                          Text(
                            groupClosure != null
                                ? '⛔ ${groupClosure.reason ?? 'Closed'} · ${groupClosure.closedByName ?? ''}'
                                : '⛔ All ${activeVariants.length} variants closed',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(
                              11,
                              weight: FontWeight.w700,
                              color: s.danger,
                            ),
                          ),
                        ] else if (partiallyClosed) ...[
                          const SizedBox(height: 3),
                          Text(
                            '⛔ $closedCount of ${activeVariants.length} variants closed · Tap to view',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(
                              11,
                              weight: FontWeight.w700,
                              color: CashCounterStyle.brand,
                            ),
                          ),
                        ] else if (hasNamed) ...[
                          const SizedBox(height: 3),
                          Text(
                            'Tap card to select variants',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(10.5, color: s.subtle),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (fullyClosed)
                    FilledButton.tonal(
                      onPressed: canEdit && !_busy
                          ? () => _reopenEntry(
                              group,
                              session,
                              groupClosure ?? anyGroupClosure.first,
                              index,
                              now,
                              groupVariants: activeVariants,
                            )
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: s.successBg,
                        foregroundColor: s.success,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        needsManager ? '🔐 Reopen' : 'Reopen',
                        style: s.body(
                          11.5,
                          weight: FontWeight.w700,
                          color: s.success,
                        ),
                      ),
                    )
                  else
                    OutlinedButton(
                      onPressed: canEdit && !_busy
                          ? () => _closeEntry(
                              group,
                              session,
                              now,
                              groupVariantCount: activeVariants.length,
                            )
                          : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: s.danger,
                        side: BorderSide(
                          color: s.danger.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        needsManager ? '🔐 Close' : 'Close (${session.name})',
                        style: s.body(
                          11.5,
                          weight: FontWeight.w700,
                          color: s.danger,
                        ),
                      ),
                    ),
                  if (hasNamed) ...[
                    const SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18, color: s.muted),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVariantGrid(
    CashCounterStyle s, {
    required List<({Item group, ItemVariant? variant})> entries,
    required MenuSession session,
    required SessionClosureIndex index,
    required MenuTimingData timing,
    required DateTime now,
    required String Function(Item) catNameOf,
    required bool canEdit,
    required bool needsManager,
    List<ItemVariant>? fallbackVariants,
    required String emptyMessage,
  }) {
    if (entries.isEmpty) {
      return Center(
        child: Text(emptyMessage, style: s.body(13, color: s.muted)),
      );
    }
    return GridView.builder(
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 430,
        mainAxisExtent: 102,
        crossAxisSpacing: 10,
        mainAxisSpacing: 10,
      ),
      itemCount: entries.length,
      itemBuilder: (context, i) {
        final entry = entries[i];
        final group = entry.group;
        final variant = entry.variant;
        final closure = index.closureForItemInSession(
          group.id,
          session,
          variantId: variant?.id,
        );
        final isClosed = closure != null;
        final isAllDay = timing.isAllDay(group.id);
        final title = (variant == null || variant.isDefaultName)
            ? group.itemName
            : variant.variantName;
        final price = group.effectiveRateFor(variant);
        final subtitle = (variant == null || variant.isDefaultName)
            ? '₹${price.toStringAsFixed(0)} · ${catNameOf(group)}${isAllDay ? ' · All-Day' : ''}'
            : '₹${price.toStringAsFixed(0)} · ${group.itemName} · ${catNameOf(group)}${isAllDay ? ' · All-Day' : ''}';
        final foodType = variant?.foodType ?? group.foodType;
        final foodColor = switch (foodType) {
          'egg' => s.warning,
          'non-veg' => s.danger,
          _ => s.success,
        };
        final groupVariants = _activeVariantsOf(
          group,
          fallback: fallbackVariants,
        );

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: isClosed ? s.dangerBg.withValues(alpha: 0.45) : s.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isClosed ? s.danger : s.border,
              width: isClosed ? 1.4 : 1,
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Row(
                      children: [
                        Container(
                          width: 8,
                          height: 8,
                          decoration: BoxDecoration(
                            color: foodColor,
                            shape: BoxShape.circle,
                          ),
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: s.body(13, weight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    MoneyText(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: s.body(11, color: s.muted),
                    ),
                    if (isClosed) ...[
                      const SizedBox(height: 3),
                      Text(
                        '⛔ ${closure.reason ?? 'Closed'}${closure.isGroupClosure && variant != null && !variant.isDefaultName ? ' (Group closed)' : ''} · ${closure.closedByName ?? ''}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: s.body(
                          11,
                          weight: FontWeight.w700,
                          color: s.danger,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 8),
              isClosed
                  ? FilledButton.tonal(
                      onPressed: canEdit && !_busy
                          ? () => _reopenEntry(
                              group,
                              session,
                              closure,
                              index,
                              now,
                              variant: variant,
                              groupVariants: groupVariants,
                            )
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: s.successBg,
                        foregroundColor: s.success,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        needsManager ? '🔐 Reopen' : 'Reopen',
                        style: s.body(
                          11.5,
                          weight: FontWeight.w700,
                          color: s.success,
                        ),
                      ),
                    )
                  : OutlinedButton(
                      onPressed: canEdit && !_busy
                          ? () => _closeEntry(
                              group,
                              session,
                              now,
                              variant: variant,
                            )
                          : null,
                      style: OutlinedButton.styleFrom(
                        foregroundColor: s.danger,
                        side: BorderSide(
                          color: s.danger.withValues(alpha: 0.45),
                        ),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 8,
                        ),
                      ),
                      child: Text(
                        needsManager ? '🔐 Close' : 'Close (${session.name})',
                        style: s.body(
                          11.5,
                          weight: FontWeight.w700,
                          color: s.danger,
                        ),
                      ),
                    ),
            ],
          ),
        );
      },
    );
  }
}

class _SessionChipButton extends StatelessWidget {
  const _SessionChipButton({
    required this.s,
    required this.session,
    required this.isSelected,
    required this.isLive,
    required this.closedCount,
    required this.onTap,
  });

  final CashCounterStyle s;
  final MenuSession session;
  final bool isSelected;
  final bool isLive;
  final int closedCount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final accent = hexColor(session.color) ?? CashCounterStyle.brand;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
        decoration: BoxDecoration(
          color: isSelected ? accent.withValues(alpha: 0.14) : s.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? accent : s.border,
            width: isSelected ? 1.5 : 1,
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (isLive) ...[
              Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(
                  color: s.success,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 6),
            ],
            Text(
              session.name,
              style: s.body(
                12,
                weight: FontWeight.w800,
                color: isSelected ? accent : s.ink,
              ),
            ),
            if (closedCount > 0) ...[
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: s.dangerBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$closedCount',
                  style: s.body(10.5, weight: FontWeight.w800, color: s.danger),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
