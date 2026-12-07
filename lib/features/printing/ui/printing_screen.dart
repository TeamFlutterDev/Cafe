import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/backend/backend.dart';
import '../../../models/master_lists.dart';
import '../../../providers/providers.dart';
import '../../admin/presentation/widgets/admin_ui.dart';
import '../printing_providers.dart';
import 'layout_tab.dart';
import 'printers_tab.dart';
import 'routing_tab.dart';

/// False when the Step 8 tables don't exist yet.
final _printSqlReadyProvider = FutureProvider.family<bool, String>((
  ref,
  companyId,
) async {
  try {
    await Backend.getPrinters(companyId);
    return true;
  } on Exception catch (e) {
    if (isMissingTableError(e)) return false;
    rethrow;
  }
});

/// Printing — printers, where KOTs print, and the bill / KOT layout (the
/// approved Settings preview's tabs ②–④).
class PrintingScreen extends ConsumerStatefulWidget {
  const PrintingScreen({super.key});

  @override
  ConsumerState<PrintingScreen> createState() => _PrintingScreenState();
}

class _PrintingScreenState extends ConsumerState<PrintingScreen> {
  int _tab = 0;

  static const _tabs = ['Printers', 'KOT routing', 'Bill & KOT layout'];

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final user = ref.watch(authStateProvider).value;
    if (user == null) return const SizedBox.shrink();
    final companyId = user.companyId;
    final ready = ref.watch(_printSqlReadyProvider(companyId)).value ?? true;
    final identity = ref.watch(printIdentityProvider(companyId)).value;

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: LayoutBuilder(
          builder: (context, c) {
            final pad = c.maxWidth >= 600 ? 36.0 : 16.0;
            return ListView(
              padding: EdgeInsets.fromLTRB(
                pad,
                24,
                pad,
                32 + MediaQuery.paddingOf(context).bottom,
              ),
              children: [
                AdminPageHeader(
                  title: 'Printing',
                  subtitle:
                      'Printers, where KOTs print, and what appears on bills '
                      'and KOTs.',
                  actions: [
                    AdminButton(
                      label: 'Refresh',
                      icon: Icons.refresh_rounded,
                      onPressed: () {
                        ref.invalidate(_printSqlReadyProvider(companyId));
                        ref.invalidate(printersProvider(companyId));
                        ref.invalidate(printSetupProvider(companyId));
                        ref.invalidate(printIdentityProvider(companyId));
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                if (!ready) ...[
                  AdminCard(
                    child: Row(
                      children: [
                        Icon(Icons.storage_rounded, color: t.accentText),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Database update needed: run the “Step 8 — Printing” '
                            'SQL in Supabase (docs/superpowers/specs/'
                            '2026-12-05-supabase-additive-changes.md, section 11), '
                            'then tap Refresh. Nothing is printed automatically '
                            'until then.',
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              height: 1.5,
                              color: t.muted,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                ],
                _tabBar(t),
                const SizedBox(height: 18),
                switch (_tab) {
                  0 => PrintersTab(
                    companyId: companyId,
                    companyName: identity?.company.name ?? 'Restaurant',
                  ),
                  1 => RoutingTab(companyId: companyId),
                  _ => LayoutTab(companyId: companyId),
                },
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _tabBar(AdminTokens t) => Container(
    decoration: BoxDecoration(
      border: Border(bottom: BorderSide(color: t.border)),
    ),
    child: Wrap(
      spacing: 6,
      children: [
        for (var i = 0; i < _tabs.length; i++)
          InkWell(
            onTap: () => setState(() => _tab = i),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: _tab == i ? AdminTokens.primary : Colors.transparent,
                    width: 3,
                  ),
                ),
              ),
              child: Text(
                _tabs[i],
                style: GoogleFonts.inter(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: _tab == i ? AdminTokens.primary : t.muted,
                ),
              ),
            ),
          ),
      ],
    ),
  );
}
