import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:uuid/uuid.dart';

import '../../../core/backend/backend.dart';
import '../../../core/utils/api_helper.dart';
import '../../../core/utils/hex_color.dart';
import '../../../models/master_lists.dart';
import '../../../models/menu_timing.dart';
import '../../../providers/providers.dart';
import 'widgets/admin_ui.dart';
import '../../../core/access/access_guard.dart';

/// Menu Timings — "Morning", "Afternoon", "Night" menus (locked preview:
/// local_mode_setup ③). Item groups are linked to timings on the Item Group
/// form; a group with no timing is sold all day.
class MenuTimingScreen extends ConsumerStatefulWidget {
  const MenuTimingScreen({super.key});

  @override
  ConsumerState<MenuTimingScreen> createState() => _MenuTimingScreenState();
}

const _timingColors = [
  '#D97706',
  '#0D9488',
  '#4338CA',
  '#DB2777',
  '#7C3AED',
  '#15803D',
  '#2563EB',
  '#57534E',
];

/// The usual three, offered when no timing exists yet.
const _presets = [
  ('Morning', 420, 690),
  ('Afternoon', 720, 960),
  ('Night', 1140, 1410),
];

class _MenuTimingScreenState extends ConsumerState<MenuTimingScreen> {
  bool _loading = false;
  bool _saving = false;
  bool _sqlMissing = false;
  Object? _loadError;
  List<MenuSession> _sessions = const [];
  Map<String, Set<String>> _links = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  String? get _companyId => ref.read(authStateProvider).value?.companyId;

  Future<void> _load() async {
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() {
      _loading = true;
      _loadError = null;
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
        _sqlMissing = false;
        _sessions = MenuTimingData(
          sessions: results[0].map(MenuSession.fromJson),
          itemSessions: const {},
        ).sessions;
        _links = links;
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
      if (mounted) setState(() => _loading = false);
    }
  }

  int _itemCount(String sessionId) =>
      _links.values.where((s) => s.contains(sessionId)).length;

  Future<bool> _save(MenuSession s, {bool skipLock = false}) async {
    if (!skipLock && _saving) return false;
    if (!skipLock) setState(() => _saving = true);
    try {
      if (!await ensureAccess(context, 'mt.edit') || !mounted) return false;
      final companyId = _companyId;
      if (companyId == null) return false;
      await safeApiCall(
        () => Backend.saveMenuSession(s.toJson()),
        timeout: const Duration(seconds: 20),
      );
      ref.invalidate(menuTimingProvider(companyId));
      if (mounted) AppFeedback.success(context, 'Timing “${s.name}” saved');
      return true;
    } on Object catch (e) {
      if (mounted) AppFeedback.error(context, e);
      return false;
    } finally {
      if (!skipLock && mounted) setState(() => _saving = false);
    }
  }

  Future<void> _edit(MenuSession? existing) async {
    if (_saving) return;
    final companyId = _companyId;
    if (companyId == null) return;
    final result = await showDialog<MenuSession>(
      context: context,
      builder: (_) => _TimingDialog(
        existing: existing,
        companyId: companyId,
        others: _sessions,
        defaultColor: _timingColors[_sessions.length % _timingColors.length],
        nextOrder: _sessions.length + 1,
      ),
    );
    if (result == null) return;
    if (await _save(result)) await _load();
  }

  Future<void> _addPresets() async {
    if (_saving) return;
    final companyId = _companyId;
    if (companyId == null) return;
    setState(() => _saving = true);
    try {
      var ok = true;
      for (var i = 0; i < _presets.length && ok; i++) {
        final (name, start, end) = _presets[i];
        ok = await _save(
          MenuSession(
            id: const Uuid().v4(),
            companyId: companyId,
            name: name,
            startMinute: start,
            endMinute: end,
            color: _timingColors[i],
            sortOrder: i + 1,
          ),
          skipLock: true,
        );
      }
      await _load();
    } finally {
      if (mounted) setState(() => _saving = false);
    }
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
            final pad = c.maxWidth >= 600 ? 36.0 : 16.0;
            return RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(
                  pad,
                  24,
                  pad,
                  32 + MediaQuery.paddingOf(context).bottom,
                ),
                children: [
                  AdminPageHeader(
                    title: 'Menu Timings',
                    subtitle:
                        'Morning, afternoon and night menus. Item groups with '
                        'no timing are sold all day.',
                    actions: [
                      AdminButton(
                        label: 'Refresh',
                        icon: Icons.refresh_rounded,
                        onPressed: _loading ? null : _load,
                      ),
                      if (!_sqlMissing && _loadError == null)
                        AdminButton(
                          label: 'Add timing',
                          icon: Icons.add_rounded,
                          primary: true,
                          onPressed: _saving ? null : () => _edit(null),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  if (_loading && _sessions.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(40),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (_sqlMissing)
                    const _InfoCard(
                      icon: Icons.storage_rounded,
                      title: 'Database update needed',
                      body:
                          'Run the “Step 6 — Item timings” SQL in Supabase → '
                          'SQL Editor, then tap Refresh.\n'
                          'It is in docs/superpowers/specs/'
                          '2026-12-05-supabase-additive-changes.md, section 11.',
                    )
                  else if (_loadError != null)
                    _InfoCard(
                      icon: Icons.error_outline_rounded,
                      title: 'Couldn’t load the timings',
                      body: 'Check the internet connection and try again.',
                      action: AdminButton(
                        label: 'Retry',
                        icon: Icons.refresh_rounded,
                        onPressed: _load,
                      ),
                    )
                  else ...[
                    _timelineCard(t),
                    const SizedBox(height: 16),
                    _listCard(t),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _timelineCard(AdminTokens t) {
    return AdminCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('A day at a glance', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          _Timeline(sessions: _sessions),
        ],
      ),
    );
  }

  Widget _listCard(AdminTokens t) {
    return AdminCard(
      padding: const EdgeInsets.all(20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Timings', style: adminHeadingStyle(t)),
          const SizedBox(height: 12),
          if (_sessions.isEmpty) ...[
            Text(
              'No timings yet — every item group is sold all day. Add the '
              'usual three, or tap “Add timing”.',
              style: GoogleFonts.inter(fontSize: 13, color: t.muted),
            ),
            const SizedBox(height: 14),
            Align(
              alignment: Alignment.centerLeft,
              child: AdminButton(
                label: 'Add Morning, Afternoon, Night',
                icon: Icons.schedule_rounded,
                loading: _saving,
                onPressed: _addPresets,
              ),
            ),
          ] else
            for (final s in _sessions) _row(t, s),
        ],
      ),
    );
  }

  Widget _row(AdminTokens t, MenuSession s) {
    final days = s.daysMask == kAllDays
        ? 'every day'
        : [
            for (var i = 0; i < 7; i++)
              if ((s.daysMask >> i) & 1 == 1) kDayNames[i],
          ].join(' ');
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: s.isActive ? t.surface : t.subtle,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: t.border),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _edit(s),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
            child: Row(
              children: [
                Container(
                  width: 20,
                  height: 20,
                  decoration: BoxDecoration(
                    color: hexColor(s.color) ?? t.muted,
                    borderRadius: BorderRadius.circular(6),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.name,
                        overflow: TextOverflow.ellipsis,
                        style: GoogleFonts.inter(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: s.isActive ? t.text : t.muted,
                        ),
                      ),
                      Text(
                        '${formatTimeOfDay12h(s.startMinute)} – '
                        '${formatTimeOfDay12h(s.endMinute)} · $days',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!s.isActive)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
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
                  '${_itemCount(s.id)} groups',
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

// ─── 24-hour bar ─────────────────────────────────────────────────────────────

class _Timeline extends StatelessWidget {
  const _Timeline({required this.sessions});
  final List<MenuSession> sessions;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Column(
      children: [
        LayoutBuilder(
          builder: (context, c) {
            final w = c.maxWidth;
            final segments = <Widget>[];
            for (final s in sessions.where((s) => s.isActive)) {
              final parts = s.crossesMidnight
                  ? [(s.startMinute, 1440), (0, s.endMinute)]
                  : [(s.startMinute, s.endMinute)];
              for (final (from, to) in parts) {
                segments.add(
                  Positioned(
                    left: w * from / 1440,
                    width: w * (to - from) / 1440,
                    top: 6,
                    bottom: 6,
                    child: Tooltip(
                      message: s.name,
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        alignment: Alignment.centerLeft,
                        decoration: BoxDecoration(
                          color: hexColor(s.color) ?? t.muted,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Text(
                          s.name,
                          maxLines: 1,
                          overflow: TextOverflow.clip,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white,
                          ),
                        ),
                      ),
                    ),
                  ),
                );
              }
            }
            return Container(
              height: 48,
              decoration: BoxDecoration(
                color: t.subtle,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Stack(children: segments),
            );
          },
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            for (final label in ['12 am', '4 am', '8 am', '12 pm', '4 pm', '8 pm'])
              Text(
                label,
                style: GoogleFonts.jetBrainsMono(fontSize: 10, color: t.muted),
              ),
            Text(
              '12 am',
              style: GoogleFonts.jetBrainsMono(fontSize: 10, color: t.muted),
            ),
          ],
        ),
      ],
    );
  }
}

// ─── Add / edit dialog ───────────────────────────────────────────────────────

class _TimingDialog extends StatefulWidget {
  const _TimingDialog({
    required this.existing,
    required this.companyId,
    required this.others,
    required this.defaultColor,
    required this.nextOrder,
  });

  final MenuSession? existing;
  final String companyId;
  final List<MenuSession> others;
  final String defaultColor;
  final int nextOrder;

  @override
  State<_TimingDialog> createState() => _TimingDialogState();
}

class _TimingDialogState extends State<_TimingDialog> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.existing?.name ?? '');
  late int _start = widget.existing?.startMinute ?? 420;
  late int _end = widget.existing?.endMinute ?? 690;
  late int _days = widget.existing?.daysMask ?? kAllDays;
  late String _color = widget.existing?.color ?? widget.defaultColor;
  late bool _active = widget.existing?.isActive ?? true;
  bool _submitted = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  MenuSession get _candidate => MenuSession(
    id: widget.existing?.id ?? 'new',
    companyId: widget.companyId,
    name: _name.text.trim(),
    startMinute: _start,
    endMinute: _end,
    daysMask: _days,
    color: _color,
    sortOrder: widget.existing?.sortOrder ?? widget.nextOrder,
    isActive: _active,
  );

  Future<void> _pickTime(bool isStart) async {
    final current = isStart ? _start : _end;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: current ~/ 60, minute: current % 60),
    );
    if (picked == null) return;
    setState(() {
      final m = picked.hour * 60 + picked.minute;
      if (isStart) {
        _start = m;
      } else {
        _end = m;
      }
      _error = null;
    });
  }

  void _submit() {
    if (_submitted) return;
    final nameError = validateMasterName(
      _name.text,
      widget.others.map((s) => s.name),
      currentName: widget.existing?.name,
    );
    final error =
        nameError ??
        validateMenuSession(_name.text, _start, _end, _days);
    if (error != null) {
      setState(() => _error = error);
      return;
    }
    _submitted = true;
    final base = _candidate;
    Navigator.of(context).pop(
      widget.existing == null
          ? MenuSession(
              id: const Uuid().v4(),
              companyId: base.companyId,
              name: base.name,
              startMinute: base.startMinute,
              endMinute: base.endMinute,
              daysMask: base.daysMask,
              color: base.color,
              sortOrder: base.sortOrder,
              isActive: base.isActive,
            )
          : base,
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final overlaps = overlappingSessions(
      candidate: _candidate,
      others: widget.others,
    );
    return AlertDialog(
      backgroundColor: t.surface,
      title: Text(
        widget.existing == null ? 'New timing' : 'Edit timing',
        style: adminHeadingStyle(t),
      ),
      content: SizedBox(
        width: 400,
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminTextField(
                  label: 'Name',
                  controller: _name,
                  maxLength: kMasterNameMaxLength,
                  onChanged: (_) => setState(() => _error = null),
                ),
                Row(
                  children: [
                    Expanded(
                      child: _timeButton(t, 'From', _start, () => _pickTime(true)),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: _timeButton(t, 'To', _end, () => _pickTime(false)),
                    ),
                  ],
                ),
                if (_end < _start)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Crosses midnight — that’s fine (e.g. 10 pm – 2 am).',
                      style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                    ),
                  ),
                const SizedBox(height: 14),
                Text('DAYS', style: adminLabelStyle(t)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  children: [
                    for (var i = 0; i < 7; i++)
                      Semantics(
                        label: kDayNames[i],
                        selected: (_days >> i) & 1 == 1,
                        button: true,
                        child: ChoiceChip(
                          label: Text(kDayLetters[i]),
                          selected: (_days >> i) & 1 == 1,
                          showCheckmark: false,
                          onSelected: (_) => setState(() {
                            _days ^= 1 << i;
                            _error = null;
                          }),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                Text('COLOUR', style: adminLabelStyle(t)),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final hex in _timingColors)
                      Semantics(
                        label: 'Colour $hex',
                        selected: _color == hex,
                        button: true,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(8),
                          onTap: () => setState(() => _color = hex),
                          child: Container(
                            width: 30,
                            height: 30,
                            decoration: BoxDecoration(
                              color: hexColor(hex),
                              borderRadius: BorderRadius.circular(8),
                              border: Border.all(
                                color: _color == hex ? t.text : Colors.transparent,
                                width: 2.5,
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 14),
                AdminSwitchTile(
                  title: 'Active',
                  subtitle: 'Hidden timings are ignored: their items sell all day',
                  value: _active,
                  onChanged: (v) => setState(() => _active = v),
                ),
                if (overlaps.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      'Overlaps with ${overlaps.map((s) => s.name).join(', ')} — '
                      'items of both show during the overlap. That’s allowed.',
                      style: GoogleFonts.inter(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: t.accentText,
                      ),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      _error!,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: AdminTokens.danger,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        AdminButton(
          label: 'Cancel',
          onPressed: () => Navigator.of(context).pop(),
        ),
        AdminButton(label: 'Save', primary: true, onPressed: _submit),
      ],
    );
  }

  Widget _timeButton(
    AdminTokens t,
    String label,
    int minutes,
    VoidCallback onTap,
  ) {
    return AdminField(
      label: label,
      child: OutlinedButton(
        onPressed: onTap,
        style: OutlinedButton.styleFrom(
          alignment: Alignment.centerLeft,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
          side: BorderSide(color: t.inputBorder),
        ),
        child: Text(
          formatTimeOfDay12h(minutes),
          style: GoogleFonts.jetBrainsMono(fontSize: 14, color: t.text),
        ),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({
    required this.icon,
    required this.title,
    required this.body,
    this.action,
  });

  final IconData icon;
  final String title;
  final String body;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 32, color: t.accentText),
          const SizedBox(height: 12),
          Text(title, style: adminHeadingStyle(t)),
          const SizedBox(height: 6),
          Text(
            body,
            style: GoogleFonts.inter(fontSize: 13, height: 1.5, color: t.muted),
          ),
          if (action != null) ...[const SizedBox(height: 14), action!],
        ],
      ),
    );
  }
}
