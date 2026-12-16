import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/buffet_session.dart';
import '../../../models/company_settings.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';
import 'package:cafe/core/widgets/money_text.dart';

String _fmtRs(double v) => '₹${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';

/// Banner shown in Item Add screens (`ModernPosScreen` and `OrderComposerScreen`)
/// only when the company has enabled Buffet Master (`has_buffet_master == true`).
class BuffetOptionBanner extends StatelessWidget {
  const BuffetOptionBanner({
    super.key,
    required this.sessions,
    required this.now,
    required this.cart,
    required this.onTap,
    this.compact = false,
  });

  final List<BuffetSession> sessions;
  final DateTime now;
  final List<CartItem> cart;
  final VoidCallback onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final active = sessions.where((s) => s.isActive).toList();
    final live = pickDefaultBuffetSession(active, now);

    final buffetCartLines = cart.where((c) => c.isBuffet).toList();
    final cartCovers = buffetCartLines.fold<int>(
      0,
      (s, c) => s + c.buffetTotalCovers,
    );
    final cartAmount = buffetCartLines.fold<double>(0, (s, c) => s + c.total);

    final hasActive = live != null;
    final isLiveNow = live != null && live.isActiveAt(now);
    final adultRate = live?.effectiveAdultRate(now: now) ?? 0;
    final nvAdultRate = live?.effectiveNonVegAdultRate(now: now) ?? 0;
    final childRate = live?.effectiveChildRate(now: now) ?? 0;
    final splitDiet = live?.showsSplitDiet ?? false;
    final dietMode = live?.normalizedDietMode ?? BuffetDietModes.both;

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: hasActive ? onTap : null,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 11 : 14,
            vertical: compact ? 8 : 10,
          ),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                accent.withValues(alpha: isDark ? 0.18 : 0.12),
                AppColors.primaryAmber.withValues(alpha: isDark ? 0.08 : 0.06),
              ],
            ),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: accent.withValues(alpha: hasActive ? 0.45 : 0.2),
              width: 1.3,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: compact ? 34 : 38,
                height: compact ? 34 : 38,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [AppColors.primaryAmber, AppColors.primaryOrange],
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: const Icon(
                  Icons.brunch_dining_rounded,
                  color: Colors.white,
                  size: 19,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            hasActive
                                ? 'Buffet · ${live.name}'
                                : 'Buffet Master Enabled',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: GoogleFonts.inter(
                              fontSize: compact ? 12.5 : 13.5,
                              fontWeight: FontWeight.w800,
                              color: isDark ? Colors.white : AppColors.textDark,
                            ),
                          ),
                        ),
                        if (isLiveNow) ...[
                          const SizedBox(width: 6),
                          _pill('LIVE', AppColors.success),
                        ],
                        if (hasActive &&
                            (splitDiet ||
                                dietMode != BuffetDietModes.both)) ...[
                          const SizedBox(width: 5),
                          _pill(
                            dietMode == BuffetDietModes.veg
                                ? 'PURE VEG'
                                : dietMode == BuffetDietModes.nonVeg
                                ? 'NON-VEG'
                                : 'VEG + NON-VEG',
                            dietMode == BuffetDietModes.nonVeg
                                ? AppColors.error
                                : dietMode == BuffetDietModes.veg
                                ? AppColors.success
                                : accent,
                          ),
                        ],
                        if (hasActive && live.hasGroupOffer) ...[
                          const SizedBox(width: 5),
                          _pill(live.groupOfferLabel.toUpperCase(), accent),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1.5),
                    MoneyText(
                      !hasActive
                          ? 'No active buffet sessions configured yet'
                          : cartCovers > 0
                          ? '$cartCovers cover${cartCovers == 1 ? '' : 's'} added · ${_fmtRs(cartAmount)}'
                          : splitDiet
                          ? 'Veg ${_fmtRs(adultRate)} · Non-Veg ${_fmtRs(nvAdultRate)}'
                                '${live.kidsUnder5Free ? ' · <5y Free' : ''}'
                                ' · ${formatTimeOfDay12h(live.startMinute)}–${formatTimeOfDay12h(live.endMinute)}'
                          : '${dietMode == BuffetDietModes.nonVeg ? 'Non-Veg ' : (dietMode == BuffetDietModes.veg ? 'Veg ' : 'Adult ')}${_fmtRs(adultRate)}'
                                '${childRate > 0 ? ' · Child ${_fmtRs(childRate)}' : ''}'
                                '${live.kidsUnder5Free ? ' · <5y Free' : ''}'
                                ' · ${formatTimeOfDay12h(live.startMinute)}–${formatTimeOfDay12h(live.endMinute)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: isDark
                            ? AppColors.textWhiteMuted
                            : AppColors.textDarkMuted,
                      ),
                    ),
                  ],
                ),
              ),
              if (hasActive) ...[
                const SizedBox(width: 8),
                Container(
                  padding: EdgeInsets.symmetric(
                    horizontal: compact ? 10 : 12,
                    vertical: compact ? 6 : 7,
                  ),
                  decoration: BoxDecoration(
                    color: accent,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    cartCovers > 0 ? 'Covers ($cartCovers)' : '+ Add Guest',
                    style: GoogleFonts.inter(
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  static Widget _pill(String label, Color color) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.16),
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      label,
      style: GoogleFonts.inter(
        fontSize: 9.5,
        fontWeight: FontWeight.w800,
        color: color,
      ),
    ),
  );
}

/// Opens the tiered Buffet Session & Guest Cover picker dialog (Adult, Child,
/// Kids <5 Free, Manager Comp, and N+1 Group Free Offers).
Future<BuffetCoverSelection?> showBuffetGuestPicker(
  BuildContext context, {
  required List<BuffetSession> sessions,
  required DateTime now,
  required CompanySettings settings,
  List<CartItem> currentCart = const [],
  int initialGuests = 2,
}) {
  final active = sessions.where((s) => s.isActive).toList();
  if (active.isEmpty) return Future.value(null);

  return showDialog<BuffetCoverSelection>(
    context: context,
    builder: (_) => _BuffetGuestPickerDialog(
      sessions: active,
      now: now,
      settings: settings,
      currentCart: currentCart,
      initialGuests: initialGuests,
    ),
  );
}

/// Wide enough for an adult and a child card, with all their quick chips on
/// one line, to sit side by side.
const double _kPickerWidth = 860;

class _BuffetGuestPickerDialog extends StatefulWidget {
  const _BuffetGuestPickerDialog({
    required this.sessions,
    required this.now,
    required this.settings,
    required this.currentCart,
    required this.initialGuests,
  });

  final List<BuffetSession> sessions;
  final DateTime now;
  final CompanySettings settings;
  final List<CartItem> currentCart;
  final int initialGuests;

  @override
  State<_BuffetGuestPickerDialog> createState() =>
      _BuffetGuestPickerDialogState();
}

class _BuffetGuestPickerDialogState extends State<_BuffetGuestPickerDialog> {
  late BuffetSession _selected;
  late int _vegAdults;
  late int _vegChildren;
  late int _nvAdults;
  late int _nvChildren;
  late int _infants;
  late int _comp;
  late String _compReason;
  late bool _isWeekend;

  int get _totalAdults => _vegAdults + _nvAdults;

  @override
  void initState() {
    super.initState();
    final existingCartBuffet = widget.currentCart
        .where((c) => c.isBuffet)
        .firstOrNull;
    if (existingCartBuffet != null) {
      _selected =
          widget.sessions
              .where((s) => s.id == existingCartBuffet.buffetSessionId)
              .firstOrNull ??
          pickDefaultBuffetSession(widget.sessions, widget.now) ??
          widget.sessions.first;
      final sel = existingCartBuffet.buffetSelection;
      if (sel != null) {
        _vegAdults = sel.adults;
        _vegChildren = sel.children;
        _nvAdults = sel.nonVegAdults;
        _nvChildren = sel.nonVegChildren;
        _infants = sel.infants;
        _comp = sel.comp;
        _compReason = sel.compReason ?? kBuffetCompReasons.first;
        _isWeekend = sel.isWeekend;
      } else {
        _vegAdults = _selected.allowsVeg ? existingCartBuffet.qty : 0;
        _nvAdults = _selected.allowsVeg ? 0 : existingCartBuffet.qty;
        _vegChildren = 0;
        _nvChildren = 0;
        _infants = 0;
        _comp = 0;
        _compReason = kBuffetCompReasons.first;
        _isWeekend = BuffetSession.isWeekendDate(widget.now);
      }
    } else {
      _selected =
          pickDefaultBuffetSession(widget.sessions, widget.now) ??
          widget.sessions.first;
      final defaultPax = widget.initialGuests < 1 ? 2 : widget.initialGuests;
      if (_selected.normalizedDietMode == BuffetDietModes.nonVeg) {
        _vegAdults = 0;
        _nvAdults = defaultPax;
      } else {
        _vegAdults = defaultPax;
        _nvAdults = 0;
      }
      _vegChildren = 0;
      _nvChildren = 0;
      _infants = 0;
      _comp = 0;
      _compReason = kBuffetCompReasons.first;
      _isWeekend = BuffetSession.isWeekendDate(widget.now);
    }
  }

  void _selectSession(BuffetSession s) {
    final match = widget.currentCart
        .where((c) => c.buffetSessionId == s.id)
        .firstOrNull;
    setState(() {
      _selected = s;
      if (match?.buffetSelection != null) {
        final sel = match!.buffetSelection!;
        _vegAdults = sel.adults;
        _vegChildren = sel.children;
        _nvAdults = sel.nonVegAdults;
        _nvChildren = sel.nonVegChildren;
        _infants = sel.infants;
        _comp = sel.comp;
        _compReason = sel.compReason ?? kBuffetCompReasons.first;
        _isWeekend = sel.isWeekend;
      } else if (match != null) {
        _vegAdults = s.allowsVeg ? match.qty : 0;
        _nvAdults = s.allowsVeg ? 0 : match.qty;
      } else {
        if (s.normalizedDietMode == BuffetDietModes.veg && _vegAdults == 0) {
          _vegAdults = _nvAdults > 0 ? _nvAdults : 2;
          _nvAdults = 0;
          _nvChildren = 0;
        } else if (s.normalizedDietMode == BuffetDietModes.nonVeg &&
            _nvAdults == 0) {
          _nvAdults = _vegAdults > 0 ? _vegAdults : 2;
          _vegAdults = 0;
          _vegChildren = 0;
        }
      }
      if (!s.allowsVeg) {
        _vegAdults = 0;
        _vegChildren = 0;
      }
      if (!s.allowsNonVeg) {
        _nvAdults = 0;
        _nvChildren = 0;
      }
      if (!_selected.kidsUnder5Free) _infants = 0;
      _comp = _comp.clamp(0, _totalAdults);
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final accent = isDark ? AppColors.primaryAmber : AppColors.primaryOrange;
    final surface = isDark ? AppColors.darkSurface : Colors.white;
    final soft = isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8);
    final border = isDark ? AppColors.darkBorder : const Color(0xFFE5DDD2);
    final muted = isDark ? AppColors.textWhiteMuted : AppColors.textDarkMuted;

    final existingInCart = widget.currentCart.any(
      (c) => c.buffetSessionId == _selected.id,
    );

    final bd = _selected.calculateBreakdown(
      adults: _vegAdults,
      children: _vegChildren,
      nonVegAdults: _nvAdults,
      nonVegChildren: _nvChildren,
      infants: _infants,
      comp: _comp,
      isWeekend: _isWeekend,
    );

    final gstRate = widget.settings.gstType == GstType.regular
        ? _selected.gstRate
        : 0.0;
    final gstAmt = gstRate <= 0
        ? 0.0
        : widget.settings.pricesIncludeGst
        ? bd.netBuffetTotal - (bd.netBuffetTotal / (1 + gstRate / 100))
        : bd.netBuffetTotal * (gstRate / 100);
    final totalWithTax = widget.settings.pricesIncludeGst
        ? bd.netBuffetTotal
        : bd.netBuffetTotal + gstAmt;

    final hasWeekendRates =
        _selected.weekendAdultRate > 0 ||
        _selected.weekendChildRate > 0 ||
        _selected.weekendNonVegAdultRate > 0 ||
        _selected.weekendNonVegChildRate > 0;
    final showSplitDiet = _selected.showsSplitDiet;
    final isNonVegOnly = _selected.normalizedDietMode == BuffetDietModes.nonVeg;
    final isPureVegOnly = _selected.normalizedDietMode == BuffetDietModes.veg;

    // Dialog width plus AlertDialog's default 40px inset on each side.
    final isWide = MediaQuery.sizeOf(context).width >= _kPickerWidth + 80;

    return AlertDialog(
      backgroundColor: surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsets.fromLTRB(20, 18, 12, 8),
      contentPadding: const EdgeInsets.fromLTRB(20, 4, 20, 14),
      title: Row(
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [AppColors.primaryAmber, AppColors.primaryOrange],
              ),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.brunch_dining_rounded,
              color: Colors.white,
              size: 18,
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              'Buffet — Select Session & Guests',
              style: GoogleFonts.outfit(
                fontSize: 17,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          if (hasWeekendRates)
            SegmentedButton<bool>(
              showSelectedIcon: false,
              style: ButtonStyle(
                visualDensity: VisualDensity.compact,
                textStyle: WidgetStatePropertyAll(
                  GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('Weekday')),
                ButtonSegment(value: true, label: Text('Weekend')),
              ],
              selected: {_isWeekend},
              onSelectionChanged: (s) => setState(() => _isWeekend = s.first),
            ),
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
      content: SizedBox(
        width: _kPickerWidth,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '1. CHOOSE SESSION',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.5,
                  color: muted,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final s in widget.sessions)
                    _SessionChoiceCard(
                      session: s,
                      isWeekend: _isWeekend,
                      selected: s.id == _selected.id,
                      isLiveNow: s.isActiveAt(widget.now),
                      isDark: isDark,
                      accent: accent,
                      border: border,
                      onTap: () => _selectSession(s),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '2. GUEST COVERS BY CATEGORY',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.5,
                            color: muted,
                          ),
                        ),
                        Text(
                          'Total: ${bd.totalCovers} Cover${bd.totalCovers == 1 ? '' : 's'}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w800,
                            color: accent,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    // Veg / Default Adult & Child OR Split Veg + Non-Veg Panels
                    if (!isNonVegOnly) ...[
                      if (showSplitDiet)
                        _DietHeaderStrip(
                          label: 'VEG BUFFET',
                          isVeg: true,
                          covers: bd.totalVegCovers,
                        ),
                      _TierPair(
                        sideBySide: isWide,
                        first: _TierCounterCard(
                          title: isPureVegOnly || showSplitDiet
                              ? 'Veg Adults (13+ yrs)'
                              : 'Adults (13+ yrs)',
                          subtitle: _selected.hasGroupOffer
                              ? 'Offer: ${_selected.groupOfferLabel}'
                              : 'Standard per-person rate',
                          rateText: _fmtRs(
                            _selected.effectiveAdultRate(isWeekend: _isWeekend),
                          ),
                          rateColor: (isPureVegOnly || showSplitDiet)
                              ? AppColors.success
                              : accent,
                          count: _vegAdults,
                          minCount: 0,
                          highlightSuccess: bd.freeVegAdults > 0,
                          quickPaxs: const [1, 2, 4, 6, 8],
                          quickLabelFn: (p) => p == 4 ? '4 Guests' : '$p',
                          surface: surface,
                          border: border,
                          muted: muted,
                          onChanged: (v) => setState(() {
                            _vegAdults = v.clamp(0, 99);
                            _comp = _comp.clamp(0, _totalAdults);
                          }),
                        ),
                        second: _TierCounterCard(
                          title: isPureVegOnly || showSplitDiet
                              ? 'Veg Children (5–12 yrs)'
                              : 'Children (5–12 yrs)',
                          subtitle:
                              _selected.effectiveChildRate(
                                    isWeekend: _isWeekend,
                                  ) >
                                  0
                              ? 'Separate child rate'
                              : 'Same / No child rate set',
                          rateText:
                              _selected.effectiveChildRate(
                                    isWeekend: _isWeekend,
                                  ) >
                                  0
                              ? _fmtRs(
                                  _selected.effectiveChildRate(
                                    isWeekend: _isWeekend,
                                  ),
                                )
                              : 'Free',
                          rateColor: AppColors.info,
                          count: _vegChildren,
                          minCount: 0,
                          quickPaxs: const [0, 1, 2, 3],
                          quickLabelFn: (p) => '$p',
                          surface: surface,
                          border: border,
                          muted: muted,
                          onChanged: (v) =>
                              setState(() => _vegChildren = v.clamp(0, 99)),
                        ),
                      ),
                    ],
                    if (showSplitDiet || isNonVegOnly) ...[
                      if (showSplitDiet) const SizedBox(height: 10),
                      _DietHeaderStrip(
                        label: 'NON-VEG BUFFET',
                        isVeg: false,
                        covers: bd.totalNonVegCovers,
                      ),
                      _TierPair(
                        sideBySide: isWide,
                        first: _TierCounterCard(
                          title: 'Non-Veg Adults (13+ yrs)',
                          subtitle: _selected.hasGroupOffer
                              ? 'Offer: ${_selected.groupOfferLabel}'
                              : 'Non-Veg per-person rate',
                          rateText: _fmtRs(bd.nonVegAdultRate),
                          rateColor: AppColors.error,
                          count: _nvAdults,
                          minCount: 0,
                          highlightSuccess: bd.freeNonVegAdults > 0,
                          quickPaxs: const [0, 1, 2, 4, 6],
                          quickLabelFn: (p) => p == 4 ? '4 NV' : '$p',
                          surface: surface,
                          border: border,
                          muted: muted,
                          onChanged: (v) => setState(() {
                            _nvAdults = v.clamp(0, 99);
                            _comp = _comp.clamp(0, _totalAdults);
                          }),
                        ),
                        second: _TierCounterCard(
                          title: 'Non-Veg Children (5–12 yrs)',
                          subtitle: bd.nonVegChildRate > 0
                              ? 'Separate non-veg child rate'
                              : 'Same / No child rate set',
                          rateText: bd.nonVegChildRate > 0
                              ? _fmtRs(bd.nonVegChildRate)
                              : 'Free',
                          rateColor: AppColors.error,
                          count: _nvChildren,
                          minCount: 0,
                          quickPaxs: const [0, 1, 2, 3],
                          quickLabelFn: (p) => '$p',
                          surface: surface,
                          border: border,
                          muted: muted,
                          onChanged: (v) =>
                              setState(() => _nvChildren = v.clamp(0, 99)),
                        ),
                      ),
                    ],
                    if (_selected.kidsUnder5Free || _totalAdults > 0) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (_selected.kidsUnder5Free)
                            Expanded(
                              child: _CompactCoverTile(
                                title: 'Kids <5 yrs',
                                badgeText: '₹0 FREE',
                                badgeColor: AppColors.success,
                                count: _infants,
                                surface: surface,
                                border: border,
                                muted: muted,
                                onChanged: (v) =>
                                    setState(() => _infants = v.clamp(0, 99)),
                              ),
                            ),
                          if (_selected.kidsUnder5Free)
                            const SizedBox(width: 8),
                          Expanded(
                            child: _CompactCoverTile(
                              title: 'Complimentary',
                              badgeText: 'COMP',
                              badgeColor: const Color(0xFF7C3AED),
                              count: _comp,
                              maxCount: _totalAdults,
                              surface: surface,
                              border: border,
                              muted: muted,
                              extra: _comp > 0
                                  ? DropdownButtonHideUnderline(
                                      child: DropdownButton<String>(
                                        value: _compReason,
                                        isDense: true,
                                        style: GoogleFonts.inter(
                                          fontSize: 11,
                                          fontWeight: FontWeight.w600,
                                          color: isDark
                                              ? Colors.white
                                              : AppColors.textDark,
                                        ),
                                        items: [
                                          for (final r in kBuffetCompReasons)
                                            DropdownMenuItem(
                                              value: r,
                                              child: Text(r),
                                            ),
                                        ],
                                        onChanged: (v) {
                                          if (v != null) {
                                            setState(() => _compReason = v);
                                          }
                                        },
                                      ),
                                    )
                                  : null,
                              onChanged: (v) => setState(
                                () => _comp = v.clamp(0, _totalAdults),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    if (_selected.hasGroupOffer) ...[
                      const SizedBox(height: 10),
                      _PromoNudgeBanner(
                        session: _selected,
                        bd: bd,
                        onUnlock:
                            bd.neededForNextFree > 0 &&
                                bd.neededForNextFree <= 2
                            ? () => setState(() {
                                if (!isNonVegOnly &&
                                    (_vegAdults > 0 || !showSplitDiet)) {
                                  _vegAdults += bd.neededForNextFree;
                                } else {
                                  _nvAdults += bd.neededForNextFree;
                                }
                              })
                            : null,
                      ),
                    ],
                    const SizedBox(height: 10),
                    // Live Calculation Summary Box
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (bd.isSimpleAdultOnly)
                                  MoneyText(
                                    '${bd.adults} ${bd.adults == 1 ? 'Guest' : 'Guests'} × ${_fmtRs(bd.adultRate)}',
                                    style: GoogleFonts.jetBrainsMono(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w700,
                                      color: muted,
                                    ),
                                  )
                                else ...[
                                  if (bd.adults > 0)
                                    MoneyText(
                                      '${(isPureVegOnly || showSplitDiet) ? 'Veg Adults' : 'Adults'}: '
                                      '${bd.paidVegAdults} paid × ${_fmtRs(bd.adultRate)} = ${_fmtRs(bd.netVegAdultAmt)}'
                                      '${bd.freeVegAdults > 0 ? ' (+${bd.freeVegAdults} free)' : ''}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  if (bd.children > 0)
                                    MoneyText(
                                      '${(isPureVegOnly || showSplitDiet) ? 'Veg Child' : 'Child 5–12y'}: '
                                      '${bd.children} × ${_fmtRs(bd.childRate)} = ${_fmtRs(bd.vegChildAmt)}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  if (bd.nonVegAdults > 0)
                                    MoneyText(
                                      'Non-Veg Adults: ${bd.paidNonVegAdults} paid × ${_fmtRs(bd.nonVegAdultRate)} = ${_fmtRs(bd.netNonVegAdultAmt)}'
                                      '${bd.freeNonVegAdults > 0 ? ' (+${bd.freeNonVegAdults} free)' : ''}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  if (bd.nonVegChildren > 0)
                                    MoneyText(
                                      'Non-Veg Child: ${bd.nonVegChildren} × ${_fmtRs(bd.nonVegChildRate)} = ${_fmtRs(bd.nonVegChildAmt)}',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: muted,
                                      ),
                                    ),
                                  if (bd.comp > 0)
                                    MoneyText(
                                      'Comp: ${bd.comp} guest (−${_fmtRs(bd.compSavings)})',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w600,
                                        color: const Color(0xFF7C3AED),
                                      ),
                                    ),
                                  if (bd.infants > 0)
                                    MoneyText(
                                      'Kids <5y: ${bd.infants} × ₹0 = FREE',
                                      style: GoogleFonts.jetBrainsMono(
                                        fontSize: 11,
                                        fontWeight: FontWeight.w700,
                                        color: AppColors.success,
                                      ),
                                    ),
                                ],
                                const SizedBox(height: 3),
                                MoneyText(
                                  gstRate <= 0
                                      ? 'No GST'
                                      : widget.settings.pricesIncludeGst
                                      ? 'Incl. ${gstRate.toStringAsFixed(0)}% GST (${_fmtRs(gstAmt)})'
                                      : '+ ${gstRate.toStringAsFixed(0)}% GST (${_fmtRs(gstAmt)}) = ${_fmtRs(totalWithTax)}',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 11,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 10),
                          MoneyText(
                            _fmtRs(bd.netBuffetTotal),
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 22,
                              fontWeight: FontWeight.w800,
                              color: accent,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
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
          style: FilledButton.styleFrom(
            backgroundColor: accent,
            foregroundColor: Colors.white,
          ),
          onPressed: bd.totalCovers <= 0
              ? null
              : () => Navigator.of(context).pop(
                  BuffetCoverSelection(
                    session: _selected,
                    adults: _vegAdults,
                    children: _vegChildren,
                    nonVegAdults: _nvAdults,
                    nonVegChildren: _nvChildren,
                    infants: _infants,
                    comp: _comp,
                    compReason: _comp > 0 ? _compReason : null,
                    isWeekend: _isWeekend,
                  ),
                ),
          child: MoneyText(
            bd.isSimpleAdultOnly
                ? '${existingInCart ? 'Update' : 'Add'} Buffet (${bd.adults} ${bd.adults == 1 ? 'Guest' : 'Guests'} · ${_fmtRs(bd.netBuffetTotal)})'
                : '${existingInCart ? 'Update' : 'Add'} Buffet (${bd.totalCovers} Covers · ${_fmtRs(bd.netBuffetTotal)})',
          ),
        ),
      ],
    );
  }
}

class _DietHeaderStrip extends StatelessWidget {
  const _DietHeaderStrip({
    required this.label,
    required this.isVeg,
    required this.covers,
  });

  final String label;
  final bool isVeg;
  final int covers;

  @override
  Widget build(BuildContext context) {
    final c = isVeg ? AppColors.success : AppColors.error;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Container(
            width: 11,
            height: 11,
            decoration: BoxDecoration(
              border: Border.all(color: c, width: 1.5),
              borderRadius: BorderRadius.circular(3),
            ),
            child: Center(
              child: Container(
                width: 5,
                height: 5,
                decoration: BoxDecoration(color: c, shape: BoxShape.circle),
              ),
            ),
          ),
          const SizedBox(width: 6),
          Text(
            label,
            style: GoogleFonts.inter(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.4,
              color: c,
            ),
          ),
          const Spacer(),
          Text(
            '$covers Cover${covers == 1 ? '' : 's'}',
            style: GoogleFonts.jetBrainsMono(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: c,
            ),
          ),
        ],
      ),
    );
  }
}

/// Adult + child cards: side by side on wide screens, stacked on narrow ones.
class _TierPair extends StatelessWidget {
  const _TierPair({
    required this.sideBySide,
    required this.first,
    required this.second,
  });

  final bool sideBySide;
  final Widget first;
  final Widget second;

  @override
  Widget build(BuildContext context) {
    if (!sideBySide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: 8), second],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: first),
        const SizedBox(width: 8),
        Expanded(child: second),
      ],
    );
  }
}

class _TierCounterCard extends StatelessWidget {
  const _TierCounterCard({
    required this.title,
    required this.subtitle,
    required this.rateText,
    required this.rateColor,
    required this.count,
    required this.minCount,
    required this.quickPaxs,
    required this.quickLabelFn,
    required this.surface,
    required this.border,
    required this.muted,
    required this.onChanged,
    this.highlightSuccess = false,
  });

  final String title;
  final String subtitle;
  final String rateText;
  final Color rateColor;
  final int count;
  final int minCount;
  final List<int> quickPaxs;
  final String Function(int) quickLabelFn;
  final Color surface;
  final Color border;
  final Color muted;
  final ValueChanged<int> onChanged;
  final bool highlightSuccess;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: highlightSuccess
            ? AppColors.success.withValues(alpha: 0.08)
            : surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: highlightSuccess
              ? AppColors.success.withValues(alpha: 0.5)
              : border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(fontSize: 10.5, color: muted),
                    ),
                  ],
                ),
              ),
              MoneyText(
                rateText,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 14,
                  fontWeight: FontWeight.w800,
                  color: rateColor,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _StepperBox(
                count: count,
                minCount: minCount,
                onChanged: onChanged,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Wrap(
                  spacing: 5,
                  runSpacing: 4,
                  children: [
                    for (final pax in quickPaxs)
                      ChoiceChip(
                        label: Text(quickLabelFn(pax)),
                        selected: count == pax,
                        onSelected: (_) => onChanged(pax),
                        visualDensity: VisualDensity.compact,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _CompactCoverTile extends StatelessWidget {
  const _CompactCoverTile({
    required this.title,
    required this.badgeText,
    required this.badgeColor,
    required this.count,
    required this.surface,
    required this.border,
    required this.muted,
    required this.onChanged,
    this.maxCount = 99,
    this.extra,
  });

  final String title;
  final String badgeText;
  final Color badgeColor;
  final int count;
  final int maxCount;
  final Color surface;
  final Color border;
  final Color muted;
  final Widget? extra;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(9),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: GoogleFonts.inter(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 6,
                  vertical: 1.5,
                ),
                decoration: BoxDecoration(
                  color: badgeColor.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: MoneyText(
                  badgeText,
                  style: GoogleFonts.inter(
                    fontSize: 9.5,
                    fontWeight: FontWeight.w800,
                    color: badgeColor,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              _StepperBox(
                count: count,
                minCount: 0,
                maxCount: maxCount,
                onChanged: onChanged,
              ),
              if (extra != null) ...[
                const SizedBox(width: 6),
                Expanded(child: extra!),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

class _StepperBox extends StatelessWidget {
  const _StepperBox({
    required this.count,
    required this.minCount,
    this.maxCount = 99,
    required this.onChanged,
  });

  final int count;
  final int minCount;
  final int maxCount;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final btnBg = isDark ? AppColors.darkElevated : const Color(0xFFF2EEE8);
    return Container(
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(
        color: isDark ? AppColors.darkBg : Colors.white,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(
          color: isDark ? AppColors.darkBorder : const Color(0xFFD4C8B8),
        ),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            onPressed: count > minCount ? () => onChanged(count - 1) : null,
            icon: const Icon(Icons.remove_rounded, size: 16),
            style: IconButton.styleFrom(
              backgroundColor: btnBg,
              minimumSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Text(
              '$count',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 14,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
          IconButton(
            onPressed: count < maxCount ? () => onChanged(count + 1) : null,
            icon: const Icon(Icons.add_rounded, size: 16),
            style: IconButton.styleFrom(
              backgroundColor: btnBg,
              minimumSize: const Size(28, 28),
              padding: EdgeInsets.zero,
            ),
          ),
        ],
      ),
    );
  }
}

class _PromoNudgeBanner extends StatelessWidget {
  const _PromoNudgeBanner({
    required this.session,
    required this.bd,
    this.onUnlock,
  });

  final BuffetSession session;
  final BuffetCoverBreakdown bd;
  final VoidCallback? onUnlock;

  @override
  Widget build(BuildContext context) {
    final unlocked = bd.groupFreeAdults > 0;
    final color = unlocked ? AppColors.success : const Color(0xFFD97706);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(
            unlocked
                ? Icons.celebration_rounded
                : Icons.lightbulb_outline_rounded,
            size: 16,
            color: color,
          ),
          const SizedBox(width: 7),
          Expanded(
            child: MoneyText(
              unlocked
                  ? '${session.groupOfferLabel} Applied: '
                        '${(session.showsSplitDiet || session.normalizedDietMode != BuffetDietModes.both) && bd.freeVegAdults > 0 && bd.freeNonVegAdults == 0 ? '${bd.freeVegAdults} Veg Adult${bd.freeVegAdults > 1 ? 's' : ''}' : ((session.showsSplitDiet || session.normalizedDietMode != BuffetDietModes.both) && bd.freeNonVegAdults > 0 && bd.freeVegAdults == 0 ? '${bd.freeNonVegAdults} Non-Veg Adult${bd.freeNonVegAdults > 1 ? 's' : ''}' : '${bd.groupFreeAdults} Adult${bd.groupFreeAdults > 1 ? 's' : ''}')} '
                        'FREE (Saved ${_fmtRs(bd.groupSavings)})'
                  : 'Add ${bd.neededForNextFree} more Adult${bd.neededForNextFree > 1 ? 's' : ''} to unlock ${session.groupFreeCount} FREE Guest (${session.groupOfferLabel})',
              style: GoogleFonts.inter(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
          if (!unlocked && onUnlock != null) ...[
            const SizedBox(width: 6),
            FilledButton(
              onPressed: onUnlock,
              style: FilledButton.styleFrom(
                backgroundColor: color,
                foregroundColor: Colors.white,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 4,
                ),
                minimumSize: Size.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
              child: Text(
                '+${bd.neededForNextFree} Adult',
                style: GoogleFonts.inter(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _SessionChoiceCard extends StatelessWidget {
  const _SessionChoiceCard({
    required this.session,
    required this.isWeekend,
    required this.selected,
    required this.isLiveNow,
    required this.isDark,
    required this.accent,
    required this.border,
    required this.onTap,
  });

  final BuffetSession session;
  final bool isWeekend;
  final bool selected;
  final bool isLiveNow;
  final bool isDark;
  final Color accent;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dotColor = hexColor(session.color) ?? accent;
    final adultRate = session.effectiveAdultRate(isWeekend: isWeekend);
    final childRate = session.effectiveChildRate(isWeekend: isWeekend);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 245,
        padding: const EdgeInsets.all(11),
        decoration: BoxDecoration(
          color: selected
              ? accent.withValues(alpha: isDark ? 0.16 : 0.10)
              : (isDark ? AppColors.darkCard : const Color(0xFFF8F6F3)),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: selected ? accent : border,
            width: selected ? 1.8 : 1.0,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Container(
                  width: 8,
                  height: 8,
                  decoration: BoxDecoration(
                    color: dotColor,
                    shape: BoxShape.circle,
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    session.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                if (isLiveNow)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 1,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.success.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      'LIVE',
                      style: GoogleFonts.inter(
                        fontSize: 9,
                        fontWeight: FontWeight.w800,
                        color: AppColors.success,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 3),
            Text(
              '${formatTimeOfDay12h(session.startMinute)} – ${formatTimeOfDay12h(session.endMinute)}'
              '${session.hasGroupOffer ? ' · ${session.groupOfferLabel}' : ''}',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
            ),
            const SizedBox(height: 5),
            MoneyText(
              session.showsSplitDiet
                  ? 'Veg ${_fmtRs(session.effectiveAdultRate(isWeekend: isWeekend))} · Non-Veg ${_fmtRs(session.effectiveNonVegAdultRate(isWeekend: isWeekend))}'
                  : '${session.normalizedDietMode == BuffetDietModes.nonVeg ? 'Non-Veg ' : (session.normalizedDietMode == BuffetDietModes.veg ? 'Veg ' : 'Adult ')}${_fmtRs(adultRate)}'
                        '${childRate > 0 ? ' · Child ${_fmtRs(childRate)}' : ''}',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 12.5,
                fontWeight: FontWeight.w800,
                color: accent,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
