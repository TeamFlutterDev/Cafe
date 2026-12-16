import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../admin/presentation/widgets/admin_ui.dart';
import '../print_layout_design.dart';
import '../receipt_doc.dart';

/// Compact labelled control block inside a designer section card.
class DesignerControl extends StatelessWidget {
  const DesignerControl({
    super.key,
    required this.label,
    required this.child,
  });

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label.toUpperCase(),
          style: adminLabelStyle(t).copyWith(fontSize: 10.5),
        ),
        const SizedBox(height: 5),
        child,
      ],
    );
  }
}

/// Segmented option strip matching the admin surface palette.
class DesignerSeg<T> extends StatelessWidget {
  const DesignerSeg({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
  });

  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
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
          for (final (v, label) in options)
            InkWell(
              onTap: () => onChanged(v),
              borderRadius: BorderRadius.circular(7),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                decoration: BoxDecoration(
                  color: v == value ? t.surface : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  boxShadow: v == value
                      ? [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.06),
                            blurRadius: 3,
                            offset: const Offset(0, 1),
                          ),
                        ]
                      : null,
                ),
                child: Text(
                  label,
                  style: GoogleFonts.inter(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    color: v == value ? t.text : t.muted,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// Left / Center / Right alignment selector.
class DesignerAlignSeg extends StatelessWidget {
  const DesignerAlignSeg({
    super.key,
    required this.value,
    required this.onChanged,
    this.compact = false,
  });

  final ReceiptAlign value;
  final ValueChanged<ReceiptAlign> onChanged;
  final bool compact;

  @override
  Widget build(BuildContext context) => DesignerSeg<ReceiptAlign>(
    options: compact
        ? const [
            (ReceiptAlign.left, 'L'),
            (ReceiptAlign.center, 'C'),
            (ReceiptAlign.right, 'R'),
          ]
        : const [
            (ReceiptAlign.left, 'Left'),
            (ReceiptAlign.center, 'Center'),
            (ReceiptAlign.right, 'Right'),
          ],
    value: value,
    onChanged: onChanged,
  );
}

/// Expandable, reorderable section card for Bill & Kitchen KOT layouts.
class DesignerSectionCard extends StatelessWidget {
  const DesignerSectionCard({
    super.key,
    required this.title,
    required this.subtitle,
    required this.enabled,
    required this.expanded,
    required this.canMoveUp,
    required this.canMoveDown,
    required this.onToggleExpand,
    required this.onToggleEnabled,
    required this.onMoveUp,
    required this.onMoveDown,
    required this.child,
    this.badge,
  });

  final String title;
  final String subtitle;
  final bool enabled;
  final bool expanded;
  final bool canMoveUp;
  final bool canMoveDown;
  final VoidCallback onToggleExpand;
  final ValueChanged<bool> onToggleEnabled;
  final VoidCallback onMoveUp;
  final VoidCallback onMoveDown;
  final Widget child;
  final String? badge;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AnimatedOpacity(
      duration: const Duration(milliseconds: 140),
      opacity: enabled ? 1.0 : 0.65,
      child: Container(
        decoration: BoxDecoration(
          color: t.surface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(
            color: expanded ? AdminTokens.primary.withValues(alpha: 0.45) : t.border,
            width: expanded ? 1.5 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              onTap: onToggleExpand,
              borderRadius: BorderRadius.vertical(
                top: const Radius.circular(15),
                bottom: Radius.circular(expanded ? 0 : 15),
              ),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: t.subtle,
                  borderRadius: BorderRadius.vertical(
                    top: const Radius.circular(15),
                    bottom: Radius.circular(expanded ? 0 : 15),
                  ),
                ),
                child: Row(
                  children: [
                    IconButton(
                      onPressed: canMoveUp ? onMoveUp : null,
                      icon: const Icon(Icons.arrow_upward_rounded, size: 16),
                      tooltip: 'Move section up',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    ),
                    IconButton(
                      onPressed: canMoveDown ? onMoveDown : null,
                      icon: const Icon(Icons.arrow_downward_rounded, size: 16),
                      tooltip: 'Move section down',
                      visualDensity: VisualDensity.compact,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: 8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text(
                                title,
                                style: GoogleFonts.inter(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: t.text,
                                ),
                              ),
                              if (badge != null)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: t.accentTint,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    badge!,
                                    style: GoogleFonts.inter(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w800,
                                      color: t.accentText,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 1),
                          Text(
                            subtitle,
                            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                          ),
                        ],
                      ),
                    ),
                    Switch(
                      value: enabled,
                      onChanged: onToggleEnabled,
                    ),
                    Icon(
                      expanded
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: t.muted,
                    ),
                  ],
                ),
              ),
            ),
            if (expanded) ...[
              Divider(height: 1, color: t.border),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
                child: child,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Row definition for [DesignerColumnTable].
class DesignerColumnRow {
  const DesignerColumnRow({
    required this.keyId,
    required this.title,
    required this.config,
    required this.onChanged,
    this.toggleable = true,
  });

  final String keyId;
  final String title;
  final PrintColumnConfig config;
  final ValueChanged<PrintColumnConfig> onChanged;
  final bool toggleable;
}

/// Editable table of item columns: header label, header+value alignment, show switch.
class DesignerColumnTable extends StatelessWidget {
  const DesignerColumnTable({super.key, required this.rows});

  final List<DesignerColumnRow> rows;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return LayoutBuilder(
      builder: (context, c) {
        final wide = c.maxWidth >= 520;
        return Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: t.border),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            children: [
              if (wide)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 8,
                  ),
                  color: t.subtle,
                  child: Row(
                    children: [
                      Expanded(
                        flex: 2,
                        child: Text(
                          'COLUMN',
                          style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 3,
                        child: Text(
                          'HEADER LABEL',
                          style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        flex: 4,
                        child: Text(
                          'ALIGN (HEADER & VALUES)',
                          style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                        ),
                      ),
                      const SizedBox(width: 8),
                      SizedBox(
                        width: 56,
                        child: Text(
                          'SHOW',
                          style: adminLabelStyle(t).copyWith(fontSize: 10.5),
                          textAlign: TextAlign.end,
                        ),
                      ),
                    ],
                  ),
                ),
              for (var i = 0; i < rows.length; i++) ...[
                if (wide || i > 0) Divider(height: 1, color: t.border),
                _ColumnRowTile(row: rows[i], wide: wide),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _ColumnRowTile extends StatefulWidget {
  const _ColumnRowTile({required this.row, required this.wide});

  final DesignerColumnRow row;
  final bool wide;

  @override
  State<_ColumnRowTile> createState() => _ColumnRowTileState();
}

class _ColumnRowTileState extends State<_ColumnRowTile> {
  late final TextEditingController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = TextEditingController(text: widget.row.config.label);
  }

  @override
  void didUpdateWidget(covariant _ColumnRowTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.row.config.label != _ctrl.text) {
      _ctrl.text = widget.row.config.label;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final row = widget.row;
    final c = row.config;
    final title = Text(
      row.title,
      style: GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w700,
        color: t.text,
      ),
    );
    final labelField = TextField(
      controller: _ctrl,
      maxLength: 10,
      style: GoogleFonts.jetBrainsMono(
        fontSize: 12.5,
        fontWeight: FontWeight.w600,
        color: t.text,
      ),
      decoration: adminInputDecoration(t, compact: true),
      onChanged: (v) => row.onChanged(c.copyWith(label: v)),
    );
    final alignSeg = Align(
      alignment: Alignment.centerLeft,
      child: DesignerAlignSeg(
        value: c.align,
        compact: true,
        onChanged: (a) => row.onChanged(c.copyWith(align: a)),
      ),
    );
    final showCtrl = row.toggleable
        ? Switch(
            value: c.enabled,
            onChanged: (v) => row.onChanged(c.copyWith(enabled: v)),
          )
        : Text(
            'Always',
            style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
          );

    if (!widget.wide) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(child: title),
                const SizedBox(width: 8),
                SizedBox(width: 110, child: labelField),
              ],
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(child: alignSeg),
                showCtrl,
              ],
            ),
          ],
        ),
      );
    }

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      child: Row(
        children: [
          Expanded(flex: 2, child: title),
          const SizedBox(width: 8),
          Expanded(flex: 3, child: labelField),
          const SizedBox(width: 8),
          Expanded(flex: 4, child: alignSeg),
          const SizedBox(width: 8),
          SizedBox(
            width: 56,
            child: Align(alignment: Alignment.centerRight, child: showCtrl),
          ),
        ],
      ),
    );
  }
}
