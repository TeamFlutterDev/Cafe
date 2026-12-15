import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../../core/local/app_bootstrap.dart';
import '../../../../core/widgets/window_class.dart';
import 'admin_ui.dart';

/// Shows a "Database update" button in its own row above [child] while the
/// restaurant's server is missing tables or columns this app needs.
class DatabaseUpdateBar extends StatelessWidget {
  const DatabaseUpdateBar({
    super.key,
    required this.onPressed,
    required this.child,
  });

  final VoidCallback onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final db = activeLocalDb;
    return ListenableBuilder(
      listenable: Listenable.merge([db?.missingSchema, db?.schemaOutdated]),
      builder: (context, _) {
        final show =
            db != null &&
            (db.missingSchema.value.isNotEmpty || db.schemaOutdated.value);
        return Column(
          children: [
            if (show)
              SafeArea(
                bottom: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 20, 0),
                  child: Align(
                    alignment: Alignment.centerRight,
                    heightFactor: 1,
                    child: _UpdateButton(onPressed: onPressed),
                  ),
                ),
              ),
            Expanded(
              // The row above already cleared the status bar.
              child: MediaQuery.removePadding(
                context: context,
                removeTop: show,
                child: child,
              ),
            ),
          ],
        );
      },
    );
  }
}

class _UpdateButton extends StatelessWidget {
  const _UpdateButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        backgroundColor: t.accentTint,
        foregroundColor: t.accentText,
        side: BorderSide(color: t.accentText.withValues(alpha: 0.35)),
        minimumSize: Size(0, context.isWideWindow ? 36 : 44),
        padding: const EdgeInsets.symmetric(horizontal: 14),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        textStyle: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w700),
      ),
      icon: const Badge(
        smallSize: 8,
        backgroundColor: AdminTokens.primary,
        child: Icon(Icons.system_update_alt_rounded, size: 18),
      ),
      label: const Text('Database update'),
    );
  }
}
