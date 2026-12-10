import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/local/onboarding_store.dart';
import '../../core/theme/app_colors.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import '../printing/printing_providers.dart';

/// Post-login Quick Launch Guide shown at the top of `AuthenticatedShell`
/// when a newly set up cafe still has 0 menu items (or an incomplete Company
/// profile). Automatically stays hidden for existing cafes that already have
/// items in their database.
class WorkspaceOnboardingBanner extends ConsumerStatefulWidget {
  const WorkspaceOnboardingBanner({
    super.key,
    required this.companyId,
    required this.onNavigateToSection,
    required this.onWatchPromo,
  });

  final String companyId;
  final void Function(String navItemId, {String? groupId}) onNavigateToSection;
  final VoidCallback onWatchPromo;

  @override
  ConsumerState<WorkspaceOnboardingBanner> createState() =>
      _WorkspaceOnboardingBannerState();
}

class _WorkspaceOnboardingBannerState
    extends ConsumerState<WorkspaceOnboardingBanner> {
  bool _loaded = false;
  bool _dismissed = false;
  bool _collapsed = false;
  bool _companyProfileDone = false;
  bool _freshEligible = false;

  @override
  void initState() {
    super.initState();
    unawaited(_loadFlags());
  }

  Future<void> _loadFlags() async {
    final dismissed = await OnboardingStore.isGuideDismissed(widget.companyId);
    final companyDone =
        await OnboardingStore.isCompanyProfileCompleted(widget.companyId);
    final fresh = await OnboardingStore.isFreshGuideEligible(widget.companyId);
    if (!mounted) return;
    setState(() {
      _dismissed = dismissed;
      _companyProfileDone = companyDone;
      _freshEligible = fresh;
      _loaded = true;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded || _dismissed) return const SizedBox.shrink();

    final itemsAsync = ref.watch(allItemsProvider(widget.companyId));
    if (!itemsAsync.hasValue) return const SizedBox.shrink();

    final items = itemsAsync.value ?? const <Item>[];
    final tables = ref.watch(tablesProvider(widget.companyId)).value ?? const [];
    final users =
        ref.watch(companyUsersProvider(widget.companyId)).value ?? const [];
    final printers =
        ref.watch(printersProvider(widget.companyId)).value ?? const [];

    final step1Done = _companyProfileDone;
    final step2Done = items.isNotEmpty;
    final step3Done = tables.isNotEmpty;
    final step4Done = users.length > 1 || printers.isNotEmpty;

    // Existing restaurants that already have menu items (without having just
    // completed fresh setup) stay 100% untouched.
    if ((!_freshEligible && step2Done) || (step1Done && step2Done)) {
      return const SizedBox.shrink();
    }

    final completedCount = [
      step1Done,
      step2Done,
      step3Done,
      step4Done,
    ].where((b) => b).length;
    if (completedCount == 4) return const SizedBox.shrink();

    if (_collapsed) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: AppColors.primaryOrange.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: AppColors.primaryOrange.withValues(alpha: 0.35),
            ),
          ),
          child: Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                color: AppColors.primaryOrange,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Setup Checklist (${((completedCount / 4) * 100).round()}%) — Finish Company Master & Menu Items to start billing',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              FilledButton(
                onPressed: () => setState(() => _collapsed = false),
                child: const Text('Show Setup Guide'),
              ),
            ],
          ),
        ),
      );
    }

    final cs = Theme.of(context).colorScheme;
    final isWide = MediaQuery.sizeOf(context).width >= 960;

    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(18),
          gradient: LinearGradient(
            colors: [
              AppColors.primaryOrange.withValues(alpha: 0.12),
              cs.surface,
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border: Border.all(color: AppColors.primaryOrange.withValues(alpha: 0.32)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              runSpacing: 8,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'QUICK LAUNCH GUIDE · FIRST-TIME SETUP',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.6,
                        color: AppColors.primaryOrange,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      'Welcome to RasaBhojan! Get your first bill ready in 3 minutes.',
                      style: GoogleFonts.outfit(
                        fontSize: 17,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Register your Company Details and Menu Items below so your staff can start billing.',
                      style: TextStyle(
                        fontSize: 12.5,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                SizedBox(
                  width: 190,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        '$completedCount of 4 Completed (${((completedCount / 4) * 100).round()}%)',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 5),
                      LinearProgressIndicator(
                        value: (completedCount / 4).clamp(0.12, 1.0),
                        minHeight: 7,
                        borderRadius: BorderRadius.circular(999),
                        valueColor: const AlwaysStoppedAnimation(
                          AppColors.primaryOrange,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GridView.count(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisCount: isWide ? 4 : 1,
              mainAxisSpacing: 10,
              crossAxisSpacing: 10,
              childAspectRatio: isWide ? 1.5 : 3.2,
              children: [
                _GuideStepCard(
                  icon: Icons.business_rounded,
                  title: '1. Company Master',
                  desc: 'Add cafe address, phone & GSTIN for printed bills.',
                  tag: step1Done ? 'Done ✓' : 'Step 1 · Recommended',
                  done: step1Done,
                  ctaLabel: step1Done ? 'Review Company' : 'Complete Company Profile →',
                  onTap: () => widget.onNavigateToSection(
                    'company',
                    groupId: 'store-admin',
                  ),
                ),
                _GuideStepCard(
                  icon: Icons.restaurant_menu_rounded,
                  title: '2. Categories & Items',
                  desc: 'Create menu groups & item prices so POS unlocks.',
                  tag: step2Done
                      ? '${items.length} Items Added ✓'
                      : 'Step 2 · Required to Bill',
                  done: step2Done,
                  ctaLabel: step2Done ? 'Add More Items' : 'Add Menu Items →',
                  onTap: () => widget.onNavigateToSection(
                    'items',
                    groupId: 'menu-stock',
                  ),
                ),
                _GuideStepCard(
                  icon: Icons.table_restaurant_rounded,
                  title: '3. Dining Tables',
                  desc: 'Optional for takeaway, or add floor tables (T1, T2).',
                  tag: step3Done
                      ? '${tables.length} Tables ✓'
                      : 'Step 3 · Dine-In',
                  done: step3Done,
                  ctaLabel: 'Configure Tables →',
                  onTap: () => widget.onNavigateToSection(
                    'table-master',
                    groupId: 'store-admin',
                  ),
                ),
                _GuideStepCard(
                  icon: Icons.print_rounded,
                  title: '4. Staff & Printer',
                  desc: 'Add cashier logins & link your 80mm thermal printer.',
                  tag: step4Done ? 'Ready ✓' : 'Step 4 · Team & Print',
                  done: step4Done,
                  ctaLabel: 'Staff & Printing →',
                  onTap: () => widget.onNavigateToSection(
                    users.length <= 1 ? 'users' : 'printing',
                    groupId: 'store-admin',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  'Existing restaurants with menu items never see this banner.',
                  style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
                ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextButton.icon(
                      onPressed: widget.onWatchPromo,
                      icon: const Icon(Icons.play_circle_outline_rounded, size: 16),
                      label: const Text('Watch 15s Promo'),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _collapsed = true),
                      child: const Text('Minimize'),
                    ),
                    TextButton(
                      onPressed: () async {
                        await OnboardingStore.setGuideDismissed(
                          widget.companyId,
                          true,
                        );
                        if (mounted) setState(() => _dismissed = true);
                      },
                      child: const Text('Skip guide for now'),
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideStepCard extends StatelessWidget {
  const _GuideStepCard({
    required this.icon,
    required this.title,
    required this.desc,
    required this.tag,
    required this.done,
    required this.ctaLabel,
    required this.onTap,
  });

  final IconData icon;
  final String title;
  final String desc;
  final String tag;
  final bool done;
  final String ctaLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tagColor = done ? AppColors.success : AppColors.primaryOrange;
    return Container(
      padding: const EdgeInsets.all(11),
      decoration: BoxDecoration(
        color: cs.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: done
              ? AppColors.success.withValues(alpha: 0.45)
              : cs.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            children: [
              Icon(icon, size: 17, color: tagColor),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  tag,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                    color: tagColor,
                  ),
                ),
              ),
            ],
          ),
          Text(
            title,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
          ),
          Text(
            desc,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 11.5, color: cs.onSurfaceVariant),
          ),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton(
              onPressed: onTap,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
              ),
              child: Text(
                ctaLabel,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 11.5),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
