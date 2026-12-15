import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../features/admin/presentation/widgets/admin_ui.dart';
import '../../providers/providers.dart';
import '../widgets/shell_menu_button.dart';

/// Shown in place of a screen when the signed-in user may open none.
class NoAccessView extends ConsumerWidget {
  const NoAccessView({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = AdminTokens.of(context);
    // Saved access is still being read; this lasts a moment at start-up.
    final loading = ref.watch(accessProvider) == null;
    final missing = ref.watch(currentAccessProvider).roleMissing;
    return Scaffold(
      backgroundColor: t.bg,
      appBar: AppBar(
        backgroundColor: t.bg,
        elevation: 0,
        automaticallyImplyLeading: false,
        leading: ShellMenuButton(color: t.text),
      ),
      body: Center(
        child: loading
            ? const CircularProgressIndicator()
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline_rounded, size: 36, color: t.muted),
                    const SizedBox(height: 12),
                    Text(
                      'No screens to open',
                      style: adminHeadingStyle(t, size: 18),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      missing
                          ? 'Your role could not be loaded. Check the '
                                'connection or ask an admin.'
                          : 'Your role has no access yet. Ask an admin to set '
                                'it up.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.inter(fontSize: 14, color: t.muted),
                    ),
                  ],
                ),
              ),
      ),
    );
  }
}
