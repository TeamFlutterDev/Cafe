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
    final activeSessions = [for (final s in timing.sessions) if (s.isActive) s];
    if (activeSessions.isEmpty) return null;
    if (_selectedSessionId != null) {
      final hit = activeSessions
          .where((s) => s.id == _selectedSessionId)
          .firstOrNull;
      if (hit != null) return hit;
    }
    return timing.activeAt(now).firstOrNull ?? activeSessions.first;
  }

  Future<void> _closeItem(Item item, MenuSession session, DateTime now) async {
    if (_busy) return;
    if (!await ensureAccess(context, widget.permissionKey)) return;
    if (!mounted) return;
    final reason = await _askReason(item, session);
    if (reason == null || !mounted) return;

    final user = ref.read(authStateProvider).value;
    final date = sessionBusinessDate(session, now);
    final payload = {
      'id': _uuid.v4(),
      'company_id': widget.companyId,
      'item_id': item.id,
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
        _snack('${item.itemName} marked CLOSED for ${session.name}');
      }
    } catch (e) {
      if (mounted) _snack('Failed to close item: $e', isError: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reopenItem(
    Item item,
    MenuSession session,
    SessionItemClosure closure,
  ) async {
    if (_busy) return;
    if (!await ensureAccess(context, widget.permissionKey)) return;
    if (!mounted) return;
    final user = ref.read(authStateProvider).value;
    final updated = closure
        .copyWith(
          isClosed: false,
          reopenedAt: DateTime.now().toUtc(),
          reopenedByName: user?.fullName ?? 'Cashier',
          updatedAt: DateTime.now().toUtc(),
        )
        .toJson();

    setState(() => _busy = true);
    try {
      await safeApiCall(() => Backend.saveSessionItemClosure(updated));
      ref.invalidate(sessionItemClosuresProvider(widget.companyId));
      if (mounted) {
        _snack('${item.itemName} reopened for ${session.name}');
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

  Future<String?> _askReason(Item item, MenuSession session) async {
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
                      '${item.itemName} will be locked in POS Terminal and Table Order Take for today\'s ${session.name} session only.',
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
                          label: Text(r, style: s.body(11.5, weight: FontWeight.w600)),
                          selected: selected == r && customCtrl.text.trim().isEmpty,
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
        content: Text(msg),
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

    final activeSessions = [for (final m in timing.sessions) if (m.isActive) m];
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

    // Categories for items belonging to this session (or all-day)
    final sessionItems = [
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

    final catNames = {for (final it in sessionItems) catNameOf(it)}.toList()
      ..sort();
    if (_selectedCategory != null && !catNames.contains(_selectedCategory)) {
      _selectedCategory = null;
    }

    final q = _search.trim().toLowerCase();
    final filtered = [
      for (final it in sessionItems)
        if ((_selectedCategory == null || catNameOf(it) == _selectedCategory) &&
            (q.isEmpty ||
                it.itemName.toLowerCase().contains(q) ||
                catNameOf(it).toLowerCase().contains(q)))
          if (_filter == _ClosureFilter.all ||
              (_filter == _ClosureFilter.closed &&
                  index.closureForItemInSession(it.id, selected) != null) ||
              (_filter == _ClosureFilter.open &&
                  index.closureForItemInSession(it.id, selected) == null))
            it,
    ];

    final closedForSelected = index.activeClosuresForSession(selected);
    final todayStr = sessionBusinessDate(selected, now);
    final logEntries = [
      for (final c in closures)
        if (c.businessDate == todayStr) c,
    ]..sort((a, b) => (b.updatedAt ?? b.closedAt).compareTo(a.updatedAt ?? a.closedAt));
    final itemById = {for (final it in items) it.id: it};
    final sessionById = {for (final m in activeSessions) m.id: m};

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
                          onTap: () => setState(() => _selectedSessionId = m.id),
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
                            prefixIcon: const Icon(Icons.search_rounded, size: 17),
                            suffixIcon: _search.isEmpty
                                ? null
                                : IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 16),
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
                          ButtonSegment(value: _ClosureFilter.all, label: Text('All')),
                          ButtonSegment(value: _ClosureFilter.open, label: Text('Open')),
                          ButtonSegment(value: _ClosureFilter.closed, label: Text('Closed')),
                        ],
                        selected: {_filter},
                        onSelectionChanged: (v) => setState(() => _filter = v.first),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            if (!canEdit)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                color: s.dangerBg,
                child: Text(
                  'Read-only: Your role does not have permission (${widget.permissionKey}) to close or reopen items.',
                  style: s.body(12, weight: FontWeight.w700, color: s.danger),
                ),
              ),
            // Category chips
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                children: [
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ChoiceChip(
                      label: const Text('All Categories'),
                      selected: _selectedCategory == null,
                      onSelected: (_) => setState(() => _selectedCategory = null),
                    ),
                  ),
                  for (final cat in catNames)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(cat),
                        selected: _selectedCategory == cat,
                        onSelected: (_) => setState(() => _selectedCategory = cat),
                      ),
                    ),
                ],
              ),
            ),
            // Item grid
            Expanded(
              child: filtered.isEmpty
                  ? Center(
                      child: Text(
                        'No items match this filter.',
                        style: s.body(13, color: s.muted),
                      ),
                    )
                  : GridView.builder(
                      padding: const EdgeInsets.fromLTRB(16, 6, 16, 18),
                      gridDelegate:
                          const SliverGridDelegateWithMaxCrossAxisExtent(
                            maxCrossAxisExtent: 390,
                            mainAxisExtent: 94,
                            crossAxisSpacing: 10,
                            mainAxisSpacing: 10,
                          ),
                      itemCount: filtered.length,
                      itemBuilder: (context, i) {
                        final item = filtered[i];
                        final closure = index.closureForItemInSession(
                          item.id,
                          selected,
                        );
                        final isClosed = closure != null;
                        final isAllDay = timing.isAllDay(item.id);
                        return Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 10,
                          ),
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
                                    Text(
                                      item.itemName,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: s.body(13, weight: FontWeight.w700),
                                    ),
                                    const SizedBox(height: 3),
                                    Text(
                                      '₹${item.rate.toStringAsFixed(0)} · ${catNameOf(item)}${isAllDay ? ' · All-Day' : ''}',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: s.body(11, color: s.muted),
                                    ),
                                    if (isClosed) ...[
                                      const SizedBox(height: 3),
                                      Text(
                                        '⛔ ${closure.reason ?? 'Closed'} · ${closure.closedByName ?? ''}',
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
                                          ? () => _reopenItem(item, selected, closure)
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
                                        style: s.body(11.5, weight: FontWeight.w700, color: s.success),
                                      ),
                                    )
                                  : OutlinedButton(
                                      onPressed: canEdit && !_busy
                                          ? () => _closeItem(item, selected, now)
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
                                            ? '🔐 Close'
                                            : 'Close (${selected.name})',
                                        style: s.body(11.5, weight: FontWeight.w700, color: s.danger),
                                      ),
                                    ),
                            ],
                          ),
                        );
                      },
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
                      onPressed: canEdit && closedForSelected.isNotEmpty && !_busy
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
                          final name = itemById[c.itemId]?.itemName ?? 'Item';
                          final sName = sessionById[c.menuSessionId]?.name ?? 'Session';
                          final t = (c.isClosed ? c.closedAt : (c.reopenedAt ?? c.closedAt))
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
                                        color: c.isClosed ? s.dangerBg : s.successBg,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        c.isClosed ? 'CLOSED' : 'REOPENED',
                                        style: s.body(
                                          9.5,
                                          weight: FontWeight.w800,
                                          color: c.isClosed ? s.danger : s.success,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Expanded(
                                      child: Text(
                                        name,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: s.body(12, weight: FontWeight.w700),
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
