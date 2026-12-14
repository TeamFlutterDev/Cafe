import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/theme/app_colors.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/buffet_session.dart';
import '../../../models/company_settings.dart';
import '../../../models/menu_timing.dart';
import '../../../models/models.dart';

String _fmtRs(double v) =>
    '₹${v.toStringAsFixed(v % 1 == 0 ? 0 : 2)}';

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
    final cartGuests = buffetCartLines.fold<int>(0, (s, c) => s + c.qty);
    final cartAmount = buffetCartLines.fold<double>(0, (s, c) => s + c.total);

    final hasActive = live != null;
    final isLiveNow = live != null && live.isActiveAt(now);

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
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: AppColors.success.withValues(alpha: 0.16),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'LIVE',
                              style: GoogleFonts.inter(
                                fontSize: 9.5,
                                fontWeight: FontWeight.w800,
                                color: AppColors.success,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 1.5),
                    Text(
                      !hasActive
                          ? 'No active buffet sessions configured yet'
                          : cartGuests > 0
                          ? '$cartGuests guest${cartGuests == 1 ? '' : 's'} added · ${_fmtRs(cartAmount)} (${_fmtRs(live.ratePerPerson)}/person)'
                          : '${_fmtRs(live.ratePerPerson)} / person · ${formatTimeOfDay12h(live.startMinute)}–${formatTimeOfDay12h(live.endMinute)}',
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
                    cartGuests > 0 ? 'Guests ($cartGuests)' : '+ Add Guest',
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
}

/// Opens the Buffet Session & Add Guest picker dialog and returns the chosen
/// session and guest count, or null if dismissed.
Future<({BuffetSession session, int guests})?> showBuffetGuestPicker(
  BuildContext context, {
  required List<BuffetSession> sessions,
  required DateTime now,
  required CompanySettings settings,
  List<CartItem> currentCart = const [],
  int initialGuests = 2,
}) {
  final active = sessions.where((s) => s.isActive).toList();
  if (active.isEmpty) return Future.value(null);

  return showDialog<({BuffetSession session, int guests})>(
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
  late int _guests;
  late final TextEditingController _guestCtrl;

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
      _guests = existingCartBuffet.qty;
    } else {
      _selected =
          pickDefaultBuffetSession(widget.sessions, widget.now) ??
          widget.sessions.first;
      _guests = widget.initialGuests < 1 ? 1 : widget.initialGuests;
    }
    _guestCtrl = TextEditingController(text: '$_guests');
  }

  @override
  void dispose() {
    _guestCtrl.dispose();
    super.dispose();
  }

  void _setGuests(int next) {
    final safe = next.clamp(1, 99);
    setState(() {
      _guests = safe;
      _guestCtrl.text = '$safe';
      _guestCtrl.selection = TextSelection.collapsed(
        offset: _guestCtrl.text.length,
      );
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

    final subtotal = _guests * _selected.ratePerPerson;
    final gstRate = widget.settings.gstType == GstType.regular
        ? _selected.gstRate
        : 0.0;
    final gstAmt = gstRate <= 0
        ? 0.0
        : widget.settings.pricesIncludeGst
        ? subtotal - (subtotal / (1 + gstRate / 100))
        : subtotal * (gstRate / 100);
    final totalWithTax = widget.settings.pricesIncludeGst
        ? subtotal
        : subtotal + gstAmt;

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
          IconButton(
            onPressed: () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded, size: 20),
          ),
        ],
      ),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '1. CHOOSE SESSION (PER PERSON RATE)',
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
                      selected: s.id == _selected.id,
                      isLiveNow: s.isActiveAt(widget.now),
                      isDark: isDark,
                      accent: accent,
                      border: border,
                      onTap: () {
                        final match = widget.currentCart
                            .where((c) => c.buffetSessionId == s.id)
                            .firstOrNull;
                        setState(() => _selected = s);
                        if (match != null) _setGuests(match.qty);
                      },
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: soft,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      '2. ADD GUESTS (NUMBER OF PERSONS)',
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.5,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: surface,
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: border),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                onPressed: _guests > 1
                                    ? () => _setGuests(_guests - 1)
                                    : null,
                                icon: const Icon(Icons.remove_rounded),
                                style: IconButton.styleFrom(
                                  backgroundColor: soft,
                                  minimumSize: const Size(36, 36),
                                ),
                              ),
                              SizedBox(
                                width: 52,
                                child: TextField(
                                  controller: _guestCtrl,
                                  textAlign: TextAlign.center,
                                  keyboardType: TextInputType.number,
                                  inputFormatters: [
                                    FilteringTextInputFormatter.digitsOnly,
                                  ],
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 18,
                                    fontWeight: FontWeight.w800,
                                  ),
                                  decoration: const InputDecoration(
                                    border: InputBorder.none,
                                    isDense: true,
                                    contentPadding: EdgeInsets.zero,
                                  ),
                                  onChanged: (v) {
                                    final parsed = int.tryParse(v);
                                    if (parsed != null && parsed >= 1) {
                                      setState(
                                        () => _guests = parsed.clamp(1, 99),
                                      );
                                    }
                                  },
                                ),
                              ),
                              IconButton(
                                onPressed: () => _setGuests(_guests + 1),
                                icon: const Icon(Icons.add_rounded),
                                style: IconButton.styleFrom(
                                  backgroundColor: soft,
                                  minimumSize: const Size(36, 36),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 10),
                        FilledButton.icon(
                          onPressed: () => _setGuests(_guests + 1),
                          icon: const Icon(Icons.person_add_alt_1_rounded, size: 16),
                          label: const Text('+1 Guest'),
                          style: FilledButton.styleFrom(
                            backgroundColor: accent,
                            foregroundColor: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      children: [
                        for (final pax in const [1, 2, 3, 4, 6, 8])
                          ChoiceChip(
                            label: Text('$pax ${pax == 1 ? 'Guest' : 'Guests'}'),
                            selected: _guests == pax,
                            onSelected: (_) => _setGuests(pax),
                            visualDensity: VisualDensity.compact,
                          ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: border),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '$_guests ${_guests == 1 ? 'Guest' : 'Guests'} × ${_fmtRs(_selected.ratePerPerson)}',
                                  style: GoogleFonts.jetBrainsMono(
                                    fontSize: 12,
                                    fontWeight: FontWeight.w600,
                                    color: muted,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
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
                          Text(
                            _fmtRs(subtotal),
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
          onPressed: () => Navigator.of(
            context,
          ).pop((session: _selected, guests: _guests)),
          child: Text(
            existingInCart
                ? 'Update Buffet ($_guests Guests · ${_fmtRs(subtotal)})'
                : 'Add Buffet ($_guests Guests · ${_fmtRs(subtotal)})',
          ),
        ),
      ],
    );
  }
}

class _SessionChoiceCard extends StatelessWidget {
  const _SessionChoiceCard({
    required this.session,
    required this.selected,
    required this.isLiveNow,
    required this.isDark,
    required this.accent,
    required this.border,
    required this.onTap,
  });

  final BuffetSession session;
  final bool selected;
  final bool isLiveNow;
  final bool isDark;
  final Color accent;
  final Color border;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dotColor = hexColor(session.color) ?? accent;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        width: 220,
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
              '${formatTimeOfDay12h(session.startMinute)} – ${formatTimeOfDay12h(session.endMinute)}',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 10.5,
                color: isDark
                    ? AppColors.textWhiteMuted
                    : AppColors.textDarkMuted,
              ),
            ),
            const SizedBox(height: 5),
            Text(
              '${_fmtRs(session.ratePerPerson)} / person',
              style: GoogleFonts.jetBrainsMono(
                fontSize: 14,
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
