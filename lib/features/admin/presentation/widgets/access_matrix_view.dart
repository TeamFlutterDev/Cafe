import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../models/access.dart';
import 'access_editor.dart';
import 'admin_ui.dart';

enum MatrixGranularity {
  screens,
  actions;

  String get label {
    switch (this) {
      case MatrixGranularity.screens:
        return '${kAccessScreens.length} Screens (Zero Scroll)';
      case MatrixGranularity.actions:
        final actionCount = kAccessScreens.fold<int>(
          0,
          (sum, screen) => sum + screen.actions.length,
        );
        return 'All $actionCount Actions (Audit)';
    }
  }
}

/// Executive side-by-side role capability matrix.
class AccessMatrixView extends StatefulWidget {
  const AccessMatrixView({
    super.key,
    required this.roles,
    required this.searchQuery,
    required this.onJumpToRoleScreen,
    required this.onCycleAction,
  });

  final List<AccessRole> roles;
  final String searchQuery;
  final void Function(String roleKey, AccessScreen screen) onJumpToRoleScreen;
  final void Function(String roleKey, AccessAction action) onCycleAction;

  @override
  State<AccessMatrixView> createState() => _AccessMatrixViewState();
}

class _AccessMatrixViewState extends State<AccessMatrixView> {
  MatrixGranularity _granularity = MatrixGranularity.screens;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final p = AccessPalette.of(context);

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        children: [
          _buildToolbar(t, p),
          Expanded(
            child: LayoutBuilder(
              builder: (context, c) {
                final minWidth = 260.0 + widget.roles.length * 116.0;
                final tableWidth = c.maxWidth > minWidth ? c.maxWidth : minWidth;
                return SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: tableWidth,
                    child: Column(
                      children: [
                        _buildHeaderRow(t),
                        Expanded(
                          child: ListView(
                            padding: EdgeInsets.zero,
                            children: _granularity == MatrixGranularity.screens
                                ? _buildScreenRows(t, p)
                                : _buildActionRows(t, p),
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
    );
  }

  Widget _buildToolbar(AdminTokens t, AccessPalette p) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: t.border)),
    ),
    child: Wrap(
      spacing: 12,
      runSpacing: 8,
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Wrap(
          spacing: 10,
          runSpacing: 6,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              'ROLE CAPABILITY COMPARISON',
              style: adminLabelStyle(t).copyWith(fontSize: 10.5),
            ),
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: t.subtle,
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: t.border),
              ),
              child: Wrap(
                spacing: 2,
                runSpacing: 2,
                children: [
                  for (final g in MatrixGranularity.values)
                    InkWell(
                      borderRadius: BorderRadius.circular(7),
                      onTap: () => setState(() => _granularity = g),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: _granularity == g
                              ? t.surface
                              : Colors.transparent,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          g.label,
                          style: GoogleFonts.inter(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: _granularity == g
                                ? AdminTokens.primary
                                : t.muted,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              _granularity == MatrixGranularity.screens
                  ? 'Click any cell to edit'
                  : 'Click cell to cycle',
              style: GoogleFonts.inter(fontSize: 11, color: t.muted),
            ),
            _legendChip('Allow', p.allowFg, p.allowBg),
            _legendChip('Partial / Ask PIN', p.askFg, p.askBg),
            _legendChip('No access', t.muted, t.subtle),
          ],
        ),
      ],
    ),
  );

  Widget _legendChip(String text, Color fg, Color bg) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(999),
    ),
    child: Text(
      text,
      style: GoogleFonts.inter(
        fontSize: 10.5,
        fontWeight: FontWeight.w700,
        color: fg,
      ),
    ),
  );

  Widget _buildHeaderRow(AdminTokens t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: t.subtle,
      border: Border(bottom: BorderSide(color: t.border)),
    ),
    child: Row(
      children: [
        Expanded(
          flex: 2,
          child: Text(
            _granularity == MatrixGranularity.screens
                ? 'SCREEN / MODULE'
                : 'ACTION',
            style: adminLabelStyle(t).copyWith(fontSize: 10.5),
          ),
        ),
        for (final r in widget.roles)
          SizedBox(
            width: 114,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Flexible(
                  child: Text(
                    r.name,
                    overflow: TextOverflow.ellipsis,
                    style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                  ),
                ),
                if (r.isAdmin) ...[
                  const SizedBox(width: 3),
                  Icon(Icons.lock_outline_rounded, size: 12, color: t.muted),
                ],
              ],
            ),
          ),
      ],
    ),
  );

  List<Widget> _buildScreenRows(AdminTokens t, AccessPalette p) {
    final q = widget.searchQuery.trim().toLowerCase();
    final rows = <Widget>[];
    for (final grp in const ['BILLING', 'ADMIN']) {
      final screens = kAccessScreens
          .where(
            (s) =>
                s.group == grp &&
                (q.isEmpty || s.name.toLowerCase().contains(q)),
          )
          .toList();
      if (screens.isEmpty) continue;
      rows.add(_groupHeader('$grp MODULES (${screens.length})', t));
      for (final s in screens) {
        rows.add(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Row(
                    children: [
                      Flexible(
                        child: Text(
                          s.name,
                          overflow: TextOverflow.ellipsis,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: t.text,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Text(
                        '${s.actions.length} actions',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final r in widget.roles)
                  _screenCell(r, s, t, p),
              ],
            ),
          ),
        );
      }
    }
    if (rows.isEmpty) {
      rows.add(
        Padding(
          padding: const EdgeInsets.all(24),
          child: Center(
            child: Text(
              'No screens match "$q".',
              style: GoogleFonts.inter(fontSize: 13, color: t.muted),
            ),
          ),
        ),
      );
    }
    return rows;
  }

  Widget _screenCell(
    AccessRole role,
    AccessScreen screen,
    AdminTokens t,
    AccessPalette p,
  ) {
    final st = AccessScreenStats.compute(
      screen,
      (k) => role.isAdmin ? AccessLevel.allow : role.levels[k] ?? AccessLevel.deny,
    );
    final (Color fg, Color bg, Color border, String label) = switch (st.status) {
      AccessScreenStatus.full => (
        p.allowFg,
        p.allowBg,
        p.allowBorder,
        'Full (${st.allow}/${st.total})',
      ),
      AccessScreenStatus.partial => (
        p.askFg,
        p.askBg,
        p.askBorder,
        st.ask > 0 ? '${st.allow}/${st.total} · ${st.ask} PIN' : '${st.allow}/${st.total}',
      ),
      AccessScreenStatus.off => (t.muted, t.subtle, Colors.transparent, '—'),
    };
    return SizedBox(
      width: 114,
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: () => widget.onJumpToRoleScreen(role.key, screen),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
            ),
            child: Text(
              label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _buildActionRows(AdminTokens t, AccessPalette p) {
    final q = widget.searchQuery.trim().toLowerCase();
    final rows = <Widget>[];
    for (final s in kAccessScreens) {
      final actions = s.actions
          .where(
            (a) =>
                q.isEmpty ||
                a.label.toLowerCase().contains(q) ||
                a.key.toLowerCase().contains(q) ||
                s.name.toLowerCase().contains(q),
          )
          .toList();
      if (actions.isEmpty) continue;
      rows.add(_groupHeader('${s.group} · ${s.name}', t));
      for (final a in actions) {
        rows.add(
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 2,
                  child: Wrap(
                    spacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        a.label,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: t.text,
                        ),
                      ),
                      Text(
                        a.key,
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 10,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ),
                for (final r in widget.roles) _actionCell(r, a, t, p),
              ],
            ),
          ),
        );
      }
    }
    return rows;
  }

  Widget _actionCell(
    AccessRole role,
    AccessAction action,
    AdminTokens t,
    AccessPalette p,
  ) {
    final level = role.isAdmin
        ? AccessLevel.allow
        : role.levels[action.key] ?? AccessLevel.deny;
    final (fg, bg, border) = p.colorsFor(level);
    return SizedBox(
      width: 114,
      child: Center(
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: role.isAdmin ? null : () => widget.onCycleAction(role.key, action),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(color: border),
            ),
            child: Text(
              level.label,
              style: GoogleFonts.inter(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: fg,
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _groupHeader(String title, AdminTokens t) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
    color: t.subtle,
    child: Text(
      title,
      style: adminLabelStyle(t).copyWith(fontSize: 10, letterSpacing: 0.75),
    ),
  );
}
