import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../../core/access/access_guard.dart';
import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/first_letter_caps_formatter.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/buffet_session.dart';
import '../../../models/menu_timing.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';
import 'package:cafe/core/widgets/money_text.dart';

const _buffetColors = [
  '#D97706',
  '#0D9488',
  '#DB2777',
  '#4338CA',
  '#15803D',
  '#2563EB',
  '#7C3AED',
  '#57534E',
];

const _buffetPresets = [
  (
    name: 'Morning Breakfast Buffet',
    dietMode: BuffetDietModes.veg,
    start: 450,
    end: 660,
    vegAdult: 249.0,
    wkndVegAdult: 299.0,
    vegChild: 149.0,
    wkndVegChild: 179.0,
    nvAdult: 0.0,
    wkndNvAdult: 0.0,
    nvChild: 0.0,
    wkndNvChild: 0.0,
  ),
  (
    name: 'Afternoon Lunch Buffet',
    dietMode: BuffetDietModes.both,
    start: 720,
    end: 930,
    vegAdult: 399.0,
    wkndVegAdult: 499.0,
    vegChild: 249.0,
    wkndVegChild: 299.0,
    nvAdult: 549.0,
    wkndNvAdult: 649.0,
    nvChild: 349.0,
    wkndNvChild: 399.0,
  ),
  (
    name: 'Night Dinner Buffet',
    dietMode: BuffetDietModes.both,
    start: 1140,
    end: 1380,
    vegAdult: 549.0,
    wkndVegAdult: 649.0,
    vegChild: 349.0,
    wkndVegChild: 399.0,
    nvAdult: 699.0,
    wkndNvAdult: 799.0,
    nvChild: 449.0,
    wkndNvChild: 499.0,
  ),
];

/// Admin Master screen for Session-Wise Buffet pricing (Veg & Non-Veg categories,
/// Adult/Child tiers, weekday/weekend rates, Kids <5 Free, and N+1 Group Offers).
///
/// Mirrors `docs/web-view/buffet_master_preview.html`:
/// - When `company.hasBuffetMaster` is disabled, all add/edit/toggle controls
///   are disabled and an info banner lets authorized admins enable it.
/// - When enabled, sessions configured here drive the Buffet option in the
///   POS and Table Order item-add screens.
class BuffetMasterScreen extends ConsumerStatefulWidget {
  const BuffetMasterScreen({super.key});

  @override
  ConsumerState<BuffetMasterScreen> createState() => _BuffetMasterScreenState();
}

class _BuffetMasterScreenState extends ConsumerState<BuffetMasterScreen> {
  bool _saving = false;

  Future<void> _enableForCompany(String companyId) async {
    if (_saving) return;
    if (!await ensureAccess(context, 'com.edit') || !mounted) return;
    setState(() => _saving = true);
    try {
      await safeApiCall(
        () => Backend.updateCompany(companyId, {'has_buffet_master': true}),
        timeout: const Duration(seconds: 15),
      );
      ref.invalidate(companyProvider(companyId));
      if (mounted) {
        AppFeedback.success(context, 'Buffet Master enabled for company');
      }
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<bool> _save(BuffetSession session, {bool skipLock = false}) async {
    if (!skipLock && _saving) return false;
    if (!skipLock) setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'buf.edit') || !mounted) return false;
      await safeApiCall(
        () => Backend.saveBuffetSession(session.toJson()),
        timeout: const Duration(seconds: 20),
      );
      ref.invalidate(buffetSessionsProvider(session.companyId));
      if (mounted) {
        AppFeedback.success(context, 'Buffet "${session.name}" saved');
      }
      return true;
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
      return false;
    } finally {
      if (!skipLock && mounted) setState(() => _saving = false);
    }
  }

  Future<void> _toggleActive(BuffetSession session) async {
    if (_saving) return;
    await _save(session.copyWith(isActive: !session.isActive));
  }

  Future<void> _deleteSession(BuffetSession session) async {
    if (_saving) return;
    if (!await ensureAccess(context, 'buf.edit') || !mounted) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete buffet session?'),
        content: Text(
          'Remove "${session.name}" from Buffet Master? Past bills keep their saved snapshots.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: AdminTokens.danger),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _saving = true);
    try {
      await safeApiCall(
        () => Backend.deleteBuffetSession(session.id),
        timeout: const Duration(seconds: 15),
      );
      ref.invalidate(buffetSessionsProvider(session.companyId));
      if (mounted) AppFeedback.success(context, 'Deleted "${session.name}"');
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(
    String companyId,
    List<BuffetSession> existingList,
    BuffetSession? existing,
  ) async {
    if (_saving) return;
    if (!await ensureAccess(context, 'buf.edit') || !mounted) return;
    final result = await showDialog<BuffetSession>(
      context: context,
      builder: (_) => _BuffetSessionDialog(
        companyId: companyId,
        existing: existing,
        others: existingList,
        defaultColor:
            _buffetColors[existingList.length % _buffetColors.length],
        nextOrder: existingList.length + 1,
      ),
    );
    if (result == null) return;
    await _save(result);
  }

  Future<void> _addPresets(String companyId) async {
    if (_saving) return;
    if (!await ensureAccess(context, 'buf.edit') || !mounted) return;
    setState(() => _saving = true);
    try {
      var ok = true;
      for (var i = 0; i < _buffetPresets.length && ok; i++) {
        final p = _buffetPresets[i];
        ok = await _save(
          BuffetSession(
            id: const Uuid().v4(),
            companyId: companyId,
            name: p.name,
            dietMode: p.dietMode,
            startMinute: p.start,
            endMinute: p.end,
            ratePerPerson: p.vegAdult,
            weekendAdultRate: p.wkndVegAdult,
            childRate: p.vegChild,
            weekendChildRate: p.wkndVegChild,
            nonVegAdultRate: p.nvAdult,
            weekendNonVegAdultRate: p.wkndNvAdult,
            nonVegChildRate: p.nvChild,
            weekendNonVegChildRate: p.wkndNvChild,
            kidsUnder5Free: true,
            groupBuyPaid: 5,
            groupFreeCount: 1,
            gstRate: 5,
            color: _buffetColors[i % _buffetColors.length],
            sortOrder: i + 1,
          ),
          skipLock: true,
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final user = ref.watch(authStateProvider).value;
    if (user == null) return const SizedBox.shrink();

    final companyAsync = ref.watch(companyProvider(user.companyId));
    final sessionsAsync = ref.watch(buffetSessionsProvider(user.companyId));
    final now = ref.watch(menuClockProvider).value ?? DateTime.now();
    final canEdit = ref.watch(currentAccessProvider).can('buf.edit');
    final canEditCompany = ref.watch(currentAccessProvider).can('com.edit');

    final company = companyAsync.value;
    final companyEnabled = company?.hasBuffetMaster ?? false;
    final sessions = sessionsAsync.value ?? const <BuffetSession>[];
    final loading =
        (companyAsync.isLoading && company == null) ||
        (sessionsAsync.isLoading && sessionsAsync.value == null);

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              AdminPageHeader(
                title: 'Buffet Master',
                subtitle:
                    'Session-wise flat amount collected per person in POS & Order screens',
                statusBadge: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: companyEnabled
                        ? AdminTokens.success.withValues(alpha: 0.14)
                        : AdminTokens.danger.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    companyEnabled ? 'Company Enabled' : 'Company Disabled',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w700,
                      color: companyEnabled
                          ? AdminTokens.success
                          : AdminTokens.danger,
                    ),
                  ),
                ),
                actions: [
                  AdminButton(
                    label: 'Refresh',
                    icon: Icons.refresh_rounded,
                    onPressed: _saving
                        ? null
                        : () {
                            ref.invalidate(companyProvider(user.companyId));
                            ref.invalidate(
                              buffetSessionsProvider(user.companyId),
                            );
                          },
                  ),
                  if (canEdit)
                    AdminButton(
                      label: 'Add Session',
                      icon: Icons.add_rounded,
                      primary: true,
                      onPressed: (!companyEnabled || _saving)
                          ? null
                          : () => _edit(user.companyId, sessions, null),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              if (!loading && !companyEnabled)
                Padding(
                  padding: const EdgeInsets.only(bottom: 14),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: AdminTokens.danger.withValues(alpha: 0.10),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: AdminTokens.danger.withValues(alpha: 0.30),
                      ),
                    ),
                    child: Row(
                      children: [
                        const Icon(
                          Icons.block_rounded,
                          color: AdminTokens.danger,
                          size: 20,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Buffet Master is currently disabled in Company Master. '
                            'Session editing and POS buffet options are locked until enabled.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                              color: AdminTokens.danger,
                            ),
                          ),
                        ),
                        if (canEditCompany) ...[
                          const SizedBox(width: 12),
                          AdminButton(
                            label: 'Enable Now',
                            icon: Icons.check_circle_outline_rounded,
                            primary: true,
                            loading: _saving,
                            onPressed: () => _enableForCompany(user.companyId),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              Expanded(
                child: loading
                    ? const Center(child: CircularProgressIndicator())
                    : sessionsAsync.hasError
                    ? _errorState(t, sessionsAsync.error, user.companyId)
                    : sessions.isEmpty
                    ? _emptyState(
                        t,
                        companyEnabled: companyEnabled,
                        canEdit: canEdit,
                        companyId: user.companyId,
                        sessions: sessions,
                      )
                    : LayoutBuilder(
                        builder: (context, box) {
                          final cols = box.maxWidth >= 980
                              ? 3
                              : box.maxWidth >= 620
                              ? 2
                              : 1;
                          return GridView.builder(
                            gridDelegate:
                                SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: cols,
                                  mainAxisSpacing: 12,
                                  crossAxisSpacing: 12,
                                  mainAxisExtent: 316,
                                ),
                            itemCount: sessions.length,
                            itemBuilder: (context, index) => _SessionCard(
                              session: sessions[index],
                              now: now,
                              companyEnabled: companyEnabled,
                              canEdit: canEdit,
                              isLiveNow:
                                  companyEnabled &&
                                  sessions[index].isActiveAt(now),
                              saving: _saving,
                              onEdit: () =>
                                  _edit(user.companyId, sessions, sessions[index]),
                              onToggleActive: () =>
                                  _toggleActive(sessions[index]),
                              onDelete: () => _deleteSession(sessions[index]),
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

  Widget _errorState(AdminTokens t, Object? err, String companyId) {
    return Center(
      child: AdminCard(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.error_outline_rounded,
              size: 32,
              color: AdminTokens.danger,
            ),
            const SizedBox(height: 10),
            Text('Could not load buffet sessions', style: adminHeadingStyle(t)),
            const SizedBox(height: 6),
            Text(
              '$err',
              textAlign: TextAlign.center,
              style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
            ),
            const SizedBox(height: 14),
            AdminButton(
              label: 'Retry',
              icon: Icons.refresh_rounded,
              onPressed: () => ref.invalidate(buffetSessionsProvider(companyId)),
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyState(
    AdminTokens t, {
    required bool companyEnabled,
    required bool canEdit,
    required String companyId,
    required List<BuffetSession> sessions,
  }) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460),
        child: AdminCard(
          padding: const EdgeInsets.all(26),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 56,
                height: 56,
                decoration: BoxDecoration(
                  color: t.accentTint,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(
                  Icons.restaurant_menu_rounded,
                  size: 28,
                  color: t.accentText,
                ),
              ),
              const SizedBox(height: 14),
              Text('No buffet sessions yet', style: adminHeadingStyle(t)),
              const SizedBox(height: 6),
              Text(
                'Add session-wise per-person buffet rates (Morning, Afternoon, Night) '
                'so staff can add guests directly in the Item Add screen.',
                textAlign: TextAlign.center,
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
              if (canEdit) ...[
                const SizedBox(height: 18),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    AdminButton(
                      label: 'Add Morning / Lunch / Dinner',
                      icon: Icons.auto_awesome_rounded,
                      loading: _saving,
                      onPressed: companyEnabled
                          ? () => _addPresets(companyId)
                          : null,
                    ),
                    AdminButton(
                      label: 'Add Custom Session',
                      icon: Icons.add_rounded,
                      primary: true,
                      onPressed: companyEnabled
                          ? () => _edit(companyId, sessions, null)
                          : null,
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  const _SessionCard({
    required this.session,
    required this.now,
    required this.companyEnabled,
    required this.canEdit,
    required this.isLiveNow,
    required this.saving,
    required this.onEdit,
    required this.onToggleActive,
    required this.onDelete,
  });

  final BuffetSession session;
  final DateTime now;
  final bool companyEnabled;
  final bool canEdit;
  final bool isLiveNow;
  final bool saving;
  final VoidCallback onEdit;
  final VoidCallback onToggleActive;
  final VoidCallback onDelete;

  static String _fmtPrice(double v) =>
      '₹${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final dotColor = hexColor(session.color) ?? AdminTokens.primary;
    final locked = !companyEnabled || saving || !canEdit;
    final isWeekend = BuffetSession.isWeekendDate(now);
    final vegAdultRate = session.effectiveAdultRate(now: now, isWeekend: isWeekend);
    final vegChildRate = session.effectiveChildRate(now: now, isWeekend: isWeekend);
    final nvAdultRate = session.effectiveNonVegAdultRate(now: now, isWeekend: isWeekend);
    final nvChildRate = session.effectiveNonVegChildRate(now: now, isWeekend: isWeekend);
    final showSplitDiet = session.showsSplitDiet;
    final dietMode = session.normalizedDietMode;
    final dietLabel = dietMode == BuffetDietModes.veg
        ? 'VEG'
        : dietMode == BuffetDietModes.nonVeg
        ? 'NON-VEG'
        : 'VEG + NON-VEG';
    final dietColor = dietMode == BuffetDietModes.nonVeg
        ? AdminTokens.danger
        : dietMode == BuffetDietModes.veg
        ? AdminTokens.success
        : AdminTokens.primary;
    final cardOpacity = !companyEnabled
        ? 0.56
        : session.isActive
        ? 1.0
        : 0.65;

    return Opacity(
      opacity: cardOpacity,
      child: Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: isLiveNow ? t.selectedTint : t.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: isLiveNow ? AdminTokens.primary : t.border,
            width: isLiveNow ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 10,
                  height: 10,
                  margin: const EdgeInsets.only(top: 5),
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        session.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w800,
                          color: t.text,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${formatTimeOfDay12h(session.startMinute)} – '
                        '${formatTimeOfDay12h(session.endMinute)} · '
                        'GST ${session.gstRate.toStringAsFixed(session.gstRate % 1 == 0 ? 0 : 1)}%',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: isLiveNow
                            ? AdminTokens.success.withValues(alpha: 0.14)
                            : session.isActive
                            ? t.accentTint
                            : t.subtle,
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        isLiveNow
                            ? 'LIVE NOW'
                            : (session.isActive ? 'ACTIVE' : 'INACTIVE'),
                        style: GoogleFonts.inter(
                          fontSize: 10,
                          fontWeight: FontWeight.w800,
                          color: isLiveNow
                              ? AdminTokens.success
                              : session.isActive
                              ? t.accentText
                              : t.muted,
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: dietColor.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        dietLabel,
                        style: GoogleFonts.inter(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w800,
                          color: dietColor,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (showSplitDiet)
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AdminTokens.success.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: AdminTokens.success.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'VEG (13+ / CHILD)',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AdminTokens.success,
                            ),
                          ),
                          const SizedBox(height: 2),
                          MoneyText(
                            _fmtPrice(vegAdultRate),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: t.text,
                            ),
                          ),
                          MoneyText(
                            vegChildRate > 0
                                ? 'Child: ${_fmtPrice(vegChildRate)}'
                                : (session.kidsUnder5Free ? '<5y Free' : 'No child'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: AdminTokens.danger.withValues(alpha: 0.06),
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(
                          color: AdminTokens.danger.withValues(alpha: 0.35),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'NON-VEG (13+ / CHILD)',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              color: AdminTokens.danger,
                            ),
                          ),
                          const SizedBox(height: 2),
                          MoneyText(
                            _fmtPrice(nvAdultRate),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: t.text,
                            ),
                          ),
                          MoneyText(
                            nvChildRate > 0
                                ? 'Child: ${_fmtPrice(nvChildRate)}'
                                : (session.kidsUnder5Free ? '<5y Free' : 'No child'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              )
            else
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: t.subtle,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: t.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            dietMode == BuffetDietModes.nonVeg
                                ? 'NON-VEG ADULT (13+)'
                                : dietMode == BuffetDietModes.veg
                                ? 'VEG ADULT (13+)'
                                : 'ADULT (13+)',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: dietMode == BuffetDietModes.nonVeg
                                  ? AdminTokens.danger
                                  : dietMode == BuffetDietModes.veg
                                  ? AdminTokens.success
                                  : t.muted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          MoneyText(
                            _fmtPrice(vegAdultRate),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: AdminTokens.primary,
                            ),
                          ),
                          MoneyText(
                            session.weekendAdultRate > 0
                                ? (isWeekend
                                    ? 'Wkday: ${_fmtPrice(session.ratePerPerson)}'
                                    : 'Wkend: ${_fmtPrice(session.weekendAdultRate)}')
                                : 'All days',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 8,
                      ),
                      decoration: BoxDecoration(
                        color: t.subtle,
                        borderRadius: BorderRadius.circular(11),
                        border: Border.all(color: t.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'CHILD (5–12Y)',
                            style: GoogleFonts.inter(
                              fontSize: 9.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: 0.4,
                              color: t.muted,
                            ),
                          ),
                          const SizedBox(height: 2),
                          MoneyText(
                            vegChildRate > 0 ? _fmtPrice(vegChildRate) : 'Same',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 17,
                              fontWeight: FontWeight.w800,
                              color: vegChildRate > 0
                                  ? const Color(0xFF2563EB)
                                  : t.muted,
                            ),
                          ),
                          Text(
                            session.kidsUnder5Free
                                ? 'Under 5y: Free'
                                : 'No infant free',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: 10.5,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: session.hasGroupOffer
                    ? AdminTokens.success.withValues(alpha: 0.12)
                    : t.subtle,
                borderRadius: BorderRadius.circular(9),
              ),
              child: Row(
                children: [
                  Icon(
                    session.hasGroupOffer
                        ? Icons.card_giftcard_rounded
                        : Icons.group_outlined,
                    size: 14,
                    color: session.hasGroupOffer ? AdminTokens.success : t.muted,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      session.hasGroupOffer
                          ? 'Group Offer: ${session.groupOfferLabel} '
                              '(${session.groupBuyPaid + session.groupFreeCount} Guests = Pay ${session.groupBuyPaid})'
                          : 'No group free offer',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: session.hasGroupOffer
                            ? AdminTokens.success
                            : t.muted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                for (var i = 0; i < 7; i++) ...[
                  if (i > 0) const SizedBox(width: 4),
                  _DayBadge(
                    letter: kDayLetters[i],
                    on: (session.daysMask >> i) & 1 == 1,
                  ),
                ],
              ],
            ),
            const Spacer(),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: locked ? null : onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 14),
                    label: const Text('Edit'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                      visualDensity: VisualDensity.compact,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: locked ? null : onToggleActive,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: session.isActive
                        ? AdminTokens.danger
                        : AdminTokens.success,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    visualDensity: VisualDensity.compact,
                  ),
                  child: Text(session.isActive ? 'Disable' : 'Enable'),
                ),
                const SizedBox(width: 4),
                IconButton(
                  tooltip: 'Delete session',
                  onPressed: locked ? null : onDelete,
                  icon: const Icon(Icons.delete_outline_rounded, size: 18),
                  color: AdminTokens.danger,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DayBadge extends StatelessWidget {
  const _DayBadge({required this.letter, required this.on});

  final String letter;
  final bool on;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      width: 22,
      height: 22,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: on ? t.text : t.subtle,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: on ? t.text : t.border),
      ),
      child: Text(
        letter,
        style: GoogleFonts.inter(
          fontSize: 10.5,
          fontWeight: FontWeight.w800,
          color: on ? t.surface : t.muted,
        ),
      ),
    );
  }
}

class _BuffetSessionDialog extends StatefulWidget {
  const _BuffetSessionDialog({
    required this.companyId,
    required this.existing,
    required this.others,
    required this.defaultColor,
    required this.nextOrder,
  });

  final String companyId;
  final BuffetSession? existing;
  final List<BuffetSession> others;
  final String defaultColor;
  final int nextOrder;

  @override
  State<_BuffetSessionDialog> createState() => _BuffetSessionDialogState();
}

class _BuffetSessionDialogState extends State<_BuffetSessionDialog> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _rateCtrl;
  late final TextEditingController _weekendAdultCtrl;
  late final TextEditingController _childRateCtrl;
  late final TextEditingController _weekendChildCtrl;
  late final TextEditingController _nvRateCtrl;
  late final TextEditingController _nvWeekendAdultCtrl;
  late final TextEditingController _nvChildRateCtrl;
  late final TextEditingController _nvWeekendChildCtrl;
  late final TextEditingController _groupPaidCtrl;
  late final TextEditingController _groupFreeCtrl;
  late final TextEditingController _gstCtrl;
  late String _dietMode;
  late int _startMinute;
  late int _endMinute;
  late int _daysMask;
  late String _color;
  late bool _kidsUnder5Free;
  late bool _isActive;
  String? _error;

  static String _numText(double v) =>
      v == 0 ? '0' : (v % 1 == 0 ? v.toStringAsFixed(0) : v.toStringAsFixed(2));

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _dietMode = e?.normalizedDietMode ?? BuffetDietModes.both;
    _nameCtrl = TextEditingController(text: e?.name ?? '');
    _rateCtrl = TextEditingController(
      text: e != null ? _numText(e.ratePerPerson) : '399',
    );
    _weekendAdultCtrl = TextEditingController(
      text: e != null ? _numText(e.weekendAdultRate) : '499',
    );
    _childRateCtrl = TextEditingController(
      text: e != null ? _numText(e.childRate) : '249',
    );
    _weekendChildCtrl = TextEditingController(
      text: e != null ? _numText(e.weekendChildRate) : '299',
    );
    _nvRateCtrl = TextEditingController(
      text: e != null ? _numText(e.nonVegAdultRate) : '549',
    );
    _nvWeekendAdultCtrl = TextEditingController(
      text: e != null ? _numText(e.weekendNonVegAdultRate) : '649',
    );
    _nvChildRateCtrl = TextEditingController(
      text: e != null ? _numText(e.nonVegChildRate) : '349',
    );
    _nvWeekendChildCtrl = TextEditingController(
      text: e != null ? _numText(e.weekendNonVegChildRate) : '399',
    );
    _groupPaidCtrl = TextEditingController(
      text: e != null ? '${e.groupBuyPaid}' : '5',
    );
    _groupFreeCtrl = TextEditingController(
      text: e != null ? '${e.groupFreeCount}' : '1',
    );
    _gstCtrl = TextEditingController(
      text: e != null
          ? (e.gstRate % 1 == 0
                ? e.gstRate.toStringAsFixed(0)
                : e.gstRate.toStringAsFixed(1))
          : '5',
    );
    _startMinute = e?.startMinute ?? 12 * 60;
    _endMinute = e?.endMinute ?? 15 * 60 + 30;
    _daysMask = e?.daysMask ?? kAllDays;
    _color = e?.color ?? widget.defaultColor;
    _kidsUnder5Free = e?.kidsUnder5Free ?? true;
    _isActive = e?.isActive ?? true;
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _rateCtrl.dispose();
    _weekendAdultCtrl.dispose();
    _childRateCtrl.dispose();
    _weekendChildCtrl.dispose();
    _nvRateCtrl.dispose();
    _nvWeekendAdultCtrl.dispose();
    _nvChildRateCtrl.dispose();
    _nvWeekendChildCtrl.dispose();
    _groupPaidCtrl.dispose();
    _groupFreeCtrl.dispose();
    _gstCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTime({required bool isStart}) async {
    final init = isStart ? _startMinute : _endMinute;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: init ~/ 60, minute: init % 60),
    );
    if (picked == null || !mounted) return;
    setState(() {
      final mins = picked.hour * 60 + picked.minute;
      if (isStart) {
        _startMinute = mins;
      } else {
        _endMinute = mins;
      }
      _error = null;
    });
  }

  void _applyGroupPreset(int paid, int free) {
    setState(() {
      _groupPaidCtrl.text = '$paid';
      _groupFreeCtrl.text = '$free';
      _error = null;
    });
  }

  void _submit() {
    final name = _nameCtrl.text.trim();
    final rate = double.tryParse(_rateCtrl.text.trim()) ?? 0;
    final weekendAdult = double.tryParse(_weekendAdultCtrl.text.trim()) ?? 0;
    final child = double.tryParse(_childRateCtrl.text.trim()) ?? 0;
    final weekendChild = double.tryParse(_weekendChildCtrl.text.trim()) ?? 0;
    final nvRate = double.tryParse(_nvRateCtrl.text.trim()) ?? 0;
    final nvWeekendAdult = double.tryParse(_nvWeekendAdultCtrl.text.trim()) ?? 0;
    final nvChild = double.tryParse(_nvChildRateCtrl.text.trim()) ?? 0;
    final nvWeekendChild = double.tryParse(_nvWeekendChildCtrl.text.trim()) ?? 0;
    final groupPaid = int.tryParse(_groupPaidCtrl.text.trim()) ?? 0;
    final groupFree = int.tryParse(_groupFreeCtrl.text.trim()) ?? 0;
    final gst = double.tryParse(_gstCtrl.text.trim()) ?? -1;
    final effectiveBase = _dietMode == BuffetDietModes.nonVeg && rate <= 0
        ? nvRate
        : rate;
    var err = validateBuffetSession(
      name: name,
      dietMode: _dietMode,
      ratePerPerson: effectiveBase,
      weekendAdultRate: weekendAdult,
      childRate: child,
      weekendChildRate: weekendChild,
      nonVegAdultRate: nvRate,
      weekendNonVegAdultRate: nvWeekendAdult,
      nonVegChildRate: nvChild,
      weekendNonVegChildRate: nvWeekendChild,
      groupBuyPaid: groupPaid,
      groupFreeCount: groupFree,
      gstRate: gst,
      startMinute: _startMinute,
      endMinute: _endMinute,
      daysMask: _daysMask,
    );
    if (err == null) {
      final duplicate = widget.others.any(
        (s) =>
            s.id != widget.existing?.id &&
            s.name.trim().toLowerCase() == name.toLowerCase(),
      );
      if (duplicate) err = 'A buffet session with this name already exists';
    }
    if (err != null) {
      setState(() => _error = err);
      return;
    }

    final session = BuffetSession(
      id: widget.existing?.id ?? const Uuid().v4(),
      companyId: widget.companyId,
      name: name,
      dietMode: _dietMode,
      startMinute: _startMinute,
      endMinute: _endMinute,
      ratePerPerson: effectiveBase,
      weekendAdultRate: weekendAdult,
      childRate: child,
      weekendChildRate: weekendChild,
      nonVegAdultRate: _dietMode == BuffetDietModes.veg ? 0 : nvRate,
      weekendNonVegAdultRate:
          _dietMode == BuffetDietModes.veg ? 0 : nvWeekendAdult,
      nonVegChildRate: _dietMode == BuffetDietModes.veg ? 0 : nvChild,
      weekendNonVegChildRate:
          _dietMode == BuffetDietModes.veg ? 0 : nvWeekendChild,
      kidsUnder5Free: _kidsUnder5Free,
      groupBuyPaid: groupPaid,
      groupFreeCount: groupFree,
      gstRate: gst,
      daysMask: _daysMask,
      color: _color,
      sortOrder: widget.existing?.sortOrder ?? widget.nextOrder,
      isActive: _isActive,
    );
    Navigator.of(context).pop(session);
  }

  Widget _numField(TextEditingController ctrl, String label, {String? prefix, String? suffix, bool integer = false}) {
    return TextField(
      controller: ctrl,
      keyboardType: TextInputType.numberWithOptions(decimal: !integer),
      inputFormatters: [
        FilteringTextInputFormatter.allow(RegExp(integer ? r'\d' : r'[\d.]')),
      ],
      decoration: InputDecoration(
        labelText: label,
        prefixText: prefix,
        suffixText: suffix,
        border: const OutlineInputBorder(),
        isDense: true,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final curPaid = int.tryParse(_groupPaidCtrl.text.trim()) ?? 0;
    final curFree = int.tryParse(_groupFreeCtrl.text.trim()) ?? 0;
    return AlertDialog(
      title: Text(
        widget.existing == null ? 'New Buffet Session' : 'Edit Buffet Session',
        style: adminHeadingStyle(t),
      ),
      content: SizedBox(
        width: 500,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _nameCtrl,
                textCapitalization: TextCapitalization.words,
                inputFormatters: const [FirstLetterCapsFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Session Name',
                  hintText: 'e.g. Afternoon Lunch Buffet',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              Text('DIETARY CATEGORY', style: adminLabelStyle(t)),
              const SizedBox(height: 6),
              SegmentedButton<String>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: BuffetDietModes.both,
                    label: Text('Veg + Non-Veg'),
                  ),
                  ButtonSegment(
                    value: BuffetDietModes.veg,
                    label: Text('Pure Veg'),
                  ),
                  ButtonSegment(
                    value: BuffetDietModes.nonVeg,
                    label: Text('Non-Veg Only'),
                  ),
                ],
                selected: {_dietMode},
                onSelectionChanged: (s) => setState(() {
                  _dietMode = s.first;
                  _error = null;
                }),
              ),
              if (_dietMode != BuffetDietModes.nonVeg) ...[
                const SizedBox(height: 12),
                Text(
                  _dietMode == BuffetDietModes.both
                      ? 'VEG RATES (13+ ADULT & 5–12Y CHILD)'
                      : 'PURE VEG RATES (13+ ADULT & 5–12Y CHILD)',
                  style: adminLabelStyle(t).copyWith(color: AdminTokens.success),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _numField(_rateCtrl, 'Veg Adult (13+) ₹', prefix: '₹ '),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _numField(
                        _weekendAdultCtrl,
                        'Wknd Veg Adult ₹',
                        prefix: '₹ ',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _numField(
                        _childRateCtrl,
                        'Veg Child (5–12y) ₹',
                        prefix: '₹ ',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _numField(
                        _weekendChildCtrl,
                        'Wknd Veg Child ₹',
                        prefix: '₹ ',
                      ),
                    ),
                  ],
                ),
              ],
              if (_dietMode != BuffetDietModes.veg) ...[
                const SizedBox(height: 12),
                Text(
                  'NON-VEG RATES (13+ ADULT & 5–12Y CHILD)',
                  style: adminLabelStyle(t).copyWith(color: AdminTokens.danger),
                ),
                const SizedBox(height: 6),
                Row(
                  children: [
                    Expanded(
                      child: _numField(
                        _nvRateCtrl,
                        'Non-Veg Adult ₹',
                        prefix: '₹ ',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _numField(
                        _nvWeekendAdultCtrl,
                        'Wknd Non-Veg Adult ₹',
                        prefix: '₹ ',
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: _numField(
                        _nvChildRateCtrl,
                        'Non-Veg Child ₹',
                        prefix: '₹ ',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _numField(
                        _nvWeekendChildCtrl,
                        'Wknd Non-Veg Child ₹',
                        prefix: '₹ ',
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 10),
              Text('GROUP FREE OFFER (E.G. 5+1 FREE)', style: adminLabelStyle(t)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in const [
                    ('None', 0, 0),
                    ('5+1 Free', 5, 1),
                    ('9+1 Free', 9, 1),
                    ('10+1 Free', 10, 1),
                  ])
                    ExcludeFocus(child: ChoiceChip(
                      label: Text(preset.$1),
                      selected: curPaid == preset.$2 && curFree == preset.$3,
                      onSelected: (_) => _applyGroupPreset(preset.$2, preset.$3),
                      visualDensity: VisualDensity.compact,
                    )),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: _numField(
                      _groupPaidCtrl,
                      'Buy Paid Adults',
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _numField(
                      _groupFreeCtrl,
                      'Free Guests',
                      integer: true,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _numField(_gstCtrl, 'GST %', suffix: '%'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickTime(isStart: true),
                      icon: const Icon(Icons.schedule_rounded, size: 16),
                      label: Text(
                        'Start: ${formatTimeOfDay12h(_startMinute)}',
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _pickTime(isStart: false),
                      icon: const Icon(Icons.schedule_rounded, size: 16),
                      label: Text('End: ${formatTimeOfDay12h(_endMinute)}'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Kids Under 5 yrs Free (Cover Tracked)'),
                value: _kidsUnder5Free,
                onChanged: (v) => setState(() => _kidsUnder5Free = v),
              ),
              const SizedBox(height: 6),
              Text('ACTIVE DAYS', style: adminLabelStyle(t)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (var i = 0; i < 7; i++)
                    ExcludeFocus(child: FilterChip(
                      label: Text(kDayNames[i]),
                      selected: (_daysMask >> i) & 1 == 1,
                      onSelected: (sel) {
                        setState(() {
                          if (sel) {
                            _daysMask |= (1 << i);
                          } else {
                            _daysMask &= ~(1 << i);
                          }
                          _error = null;
                        });
                      },
                    )),
                ],
              ),
              const SizedBox(height: 14),
              Text('TAG COLOUR', style: adminLabelStyle(t)),
              const SizedBox(height: 6),
              Wrap(
                spacing: 8,
                children: [
                  for (final hex in _buffetColors)
                    ExcludeFocus(child: InkWell(
                      onTap: () => setState(() => _color = hex),
                      borderRadius: BorderRadius.circular(999),
                      child: Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: hexColor(hex) ?? AdminTokens.primary,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _color == hex ? t.text : Colors.transparent,
                            width: 2.5,
                          ),
                        ),
                      ),
                    )),
                ],
              ),
              const SizedBox(height: 10),
              SwitchListTile.adaptive(
                contentPadding: EdgeInsets.zero,
                title: const Text('Active Session'),
                value: _isActive,
                onChanged: (v) => setState(() => _isActive = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 6),
                Text(
                  _error!,
                  style: GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AdminTokens.danger,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: _submit,
          child: const Text('Save Session'),
        ),
      ],
    );
  }
}
