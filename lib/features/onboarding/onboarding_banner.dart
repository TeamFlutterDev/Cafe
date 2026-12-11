import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'onboarding_guide_provider.dart';
import 'onboarding_style.dart';

typedef GuideNavigate = void Function(String navItemId, {String? groupId});

/// Post-login Quick Launch Guide shown above the signed-in screens while a
/// newly set up cafe finishes its masters. Takes no space once there is no
/// guide to show, so a finished cafe sees the usual screens.
class WorkspaceOnboardingBanner extends ConsumerWidget {
  const WorkspaceOnboardingBanner({
    super.key,
    required this.companyId,
    required this.onNavigateToSection,
    required this.onWatchPromo,
  });

  final String companyId;
  final GuideNavigate onNavigateToSection;
  final VoidCallback onWatchPromo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guide = ref.watch(onboardingGuideProvider(companyId));
    if (guide == null) return const SizedBox.shrink();
    final session = ref.read(onboardingSessionProvider(companyId).notifier);

    if (guide.minimized) {
      return _MiniBar(
        percent: guide.percent,
        onExpand: () => session.setMinimized(false),
      );
    }
    return _GuidePanel(
      guide: guide,
      onNavigate: onNavigateToSection,
      onWatchPromo: onWatchPromo,
      onMinimize: () => session.setMinimized(true),
      onSkip: session.dismiss,
    );
  }
}

class _GuidePanel extends StatelessWidget {
  const _GuidePanel({
    required this.guide,
    required this.onNavigate,
    required this.onWatchPromo,
    required this.onMinimize,
    required this.onSkip,
  });

  final OnboardingGuide guide;
  final GuideNavigate onNavigate;
  final VoidCallback onWatchPromo;
  final VoidCallback onMinimize;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    final narrow = MediaQuery.sizeOf(context).width < 600;
    final ready = guide.ready;
    return Container(
      margin: EdgeInsets.fromLTRB(narrow ? 12 : 22, 18, narrow ? 12 : 22, 0),
      padding: EdgeInsets.symmetric(horizontal: narrow ? 14 : 22, vertical: 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.08),
            blurRadius: 30,
            offset: const Offset(0, 12),
            // The tint is see-through; keep the shadow outside the panel.
            blurStyle: BlurStyle.outer,
          ),
        ],
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          stops: ready ? null : const [0, 0.55, 1],
          colors: ready
              ? [
                  GuideStyle.success.withValues(alpha: 0.16),
                  const Color(0xFFFF8F00).withValues(alpha: 0.08),
                ]
              : [
                  const Color(0xFFFF8F00).withValues(alpha: 0.16),
                  const Color(0xFFEA580C).withValues(alpha: 0.08),
                  GuideStyle.success.withValues(alpha: 0.08),
                ],
        ),
        border: Border.all(
          width: 1.5,
          color: ready
              ? GuideStyle.success.withValues(alpha: 0.45)
              : const Color(0xFFFFAB00).withValues(alpha: 0.38),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _Header(guide: guide),
          const SizedBox(height: 16),
          _StepGrid(steps: _steps(), onNavigate: onNavigate),
          const SizedBox(height: 12),
          _DashedLine(color: style.cardBorder),
          const SizedBox(height: 10),
          _Footer(
            onWatchPromo: onWatchPromo,
            onMinimize: onMinimize,
            onSkip: onSkip,
          ),
        ],
      ),
    );
  }

  List<_Step> _steps() => [
    _Step(
      emoji: '🏢',
      title: '1. Complete Company Master',
      description:
          'Add your cafe address, phone, GSTIN & bill header so printed '
          'customer receipts look polished and tax-compliant.',
      done: guide.companyDone,
      required: true,
      todoTag: 'Step 1 • Recommended',
      doneTag: 'Completed ✓',
      todoAction: 'Complete Company Profile →',
      doneAction: 'Edit Company Master',
      navId: 'company',
      groupId: 'store-admin',
    ),
    _Step(
      emoji: '☕',
      title: '2. Add Categories & Menu Items',
      description:
          'Create your menu groups (Coffee, Snacks, Combos) and item prices '
          'so your POS terminal lights up and cashiers can start billing.',
      done: guide.itemsDone,
      required: true,
      todoTag: 'Step 2 • Required to Bill',
      doneTag: '${guide.itemCount} Items Ready ✓',
      todoAction: 'Add Your First Menu Items →',
      doneAction: 'Manage Menu Items',
      navId: 'items',
      groupId: 'menu-stock',
    ),
    _Step(
      emoji: '🪑',
      title: '3. Set Up Dining Tables',
      description:
          'Skip if you only do quick counter takeaway, or add your floor '
          'tables (T1, T2...) to enable table orders & KOT.',
      done: guide.tablesDone,
      required: false,
      todoTag: 'Step 3 • Dine-In',
      doneTag: '${guide.tableCount} Tables Ready ✓',
      todoAction: 'Configure Tables →',
      doneAction: 'Manage Tables',
      navId: 'table-master',
      groupId: 'store-admin',
    ),
    _Step(
      emoji: '🖨️',
      title: '4. Add Cashiers & Printer',
      description:
          'Create staff logins for your counter/waiters and link your 80mm '
          'thermal printer for instant bill & KOT printing.',
      done: guide.teamDone,
      required: false,
      todoTag: 'Step 4 • Team & Print',
      doneTag: 'Team Ready ✓',
      todoAction: 'Add Staff / Printer →',
      doneAction: 'Manage Staff & Printer',
      // Once the staff exist, what is left to do is the printer.
      navId: guide.hasStaff ? 'printing' : 'users',
      groupId: 'store-admin',
    ),
  ];
}

class _Header extends StatelessWidget {
  const _Header({required this.guide});

  final OnboardingGuide guide;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    final ready = guide.ready;
    final accent = ready ? GuideStyle.success : style.gold;
    const bold = TextStyle(fontWeight: FontWeight.w700);

    final intro = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: ready
                ? GuideStyle.success.withValues(alpha: 0.14)
                : const Color(0xFFFF8F00).withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(999),
          ),
          child: Text(
            ready
                ? '🎉 READY TO TAKE ORDERS!'
                : '✨ QUICK LAUNCH GUIDE • FIRST-TIME SETUP',
            style: style.text(
              11,
              weight: FontWeight.w800,
              color: accent,
              spacing: 0.7,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          ready
              ? '${guide.companyName} is ready for your first customer bill!'
              : "Welcome to RasaBhojan! Let's get your first bill ready in "
                    '3 minutes.',
          style: style.text(20, weight: FontWeight.w800, spacing: -0.3),
        ),
        const SizedBox(height: 3),
        ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 700),
          child: ready
              ? Text(
                  'Your Company Master and Menu Items are registered. Open '
                  'POS Terminal to start billing, or finish optional Table & '
                  'Staff setup anytime.',
                  style: style.text(13.5, color: style.muted),
                )
              : Text.rich(
                  const TextSpan(
                    children: [
                      TextSpan(
                        text:
                            'Your local database and admin login are ready. '
                            'Before your staff can take orders on the POS '
                            'screen, register your ',
                      ),
                      TextSpan(text: 'Company Details', style: bold),
                      TextSpan(text: ' and '),
                      TextSpan(text: 'Menu Items', style: bold),
                      TextSpan(text: " below — we'll guide you step by step."),
                    ],
                  ),
                  style: style.text(13.5, color: style.muted),
                ),
        ),
      ],
    );

    final progress = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Text(
          '${guide.completed} of ${OnboardingGuide.totalSteps} Completed '
          '(${guide.percent}%)',
          style: style.text(13, weight: FontWeight.w800, color: accent),
        ),
        const SizedBox(height: 6),
        _ProgressTrack(value: guide.percent / 100),
      ],
    );

    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth < 720) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [intro, const SizedBox(height: 12), progress],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: intro),
            const SizedBox(width: 16),
            progress,
          ],
        );
      },
    );
  }
}

class _ProgressTrack extends StatelessWidget {
  const _ProgressTrack({required this.value});

  final double value;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    return Container(
      width: 220,
      height: 9,
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        color: style.track,
        borderRadius: BorderRadius.circular(999),
      ),
      child: FractionallySizedBox(
        // A sliver stays filled at 0% so the bar reads as a progress bar.
        widthFactor: value.clamp(0.12, 1.0),
        heightFactor: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: LinearGradient(colors: [style.brand, GuideStyle.success]),
          ),
        ),
      ),
    );
  }
}

@immutable
class _Step {
  const _Step({
    required this.emoji,
    required this.title,
    required this.description,
    required this.done,
    required this.required,
    required this.todoTag,
    required this.doneTag,
    required this.todoAction,
    required this.doneAction,
    required this.navId,
    required this.groupId,
  });

  final String emoji;
  final String title;
  final String description;
  final bool done;
  final bool required;
  final String todoTag;
  final String doneTag;
  final String todoAction;
  final String doneAction;
  final String navId;
  final String groupId;
}

class _StepGrid extends StatelessWidget {
  const _StepGrid({required this.steps, required this.onNavigate});

  static const _minCardWidth = 215.0;
  static const _gap = 12.0;

  final List<_Step> steps;
  final GuideNavigate onNavigate;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final fit = ((box.maxWidth + _gap) / (_minCardWidth + _gap)).floor();
        // Three columns would leave one card alone on the second row.
        final columns = fit >= 4 ? 4 : (fit >= 2 ? 2 : 1);
        return Column(
          children: [
            for (var start = 0; start < steps.length; start += columns) ...[
              if (start > 0) const SizedBox(height: _gap),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = start; i < start + columns; i++) ...[
                      if (i > start) const SizedBox(width: _gap),
                      Expanded(
                        child: _StepCard(
                          step: steps[i],
                          onTap: () => onNavigate(
                            steps[i].navId,
                            groupId: steps[i].groupId,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ],
        );
      },
    );
  }
}

class _StepCard extends StatefulWidget {
  const _StepCard({required this.step, required this.onTap});

  final _Step step;
  final VoidCallback onTap;

  @override
  State<_StepCard> createState() => _StepCardState();
}

class _StepCardState extends State<_StepCard> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    final step = widget.step;
    final tagColor = step.done
        ? GuideStyle.success
        : (step.required ? GuideStyle.warning : GuideStyle.info);
    final border = _hover
        ? style.brand
        : (step.done
              ? GuideStyle.success.withValues(alpha: 0.45)
              : style.cardBorder);

    return MouseRegion(
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 160),
        transform: Matrix4.translationValues(0, _hover ? -2 : 0, 0),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: style.cardBg,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: border),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(step.emoji, style: const TextStyle(fontSize: 20)),
                const SizedBox(width: 8),
                Expanded(
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tagColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        step.done ? step.doneTag : step.todoTag,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: style.text(
                          11,
                          weight: FontWeight.w700,
                          color: tagColor,
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(step.title, style: style.text(14, weight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(
              step.description,
              style: style.text(12, color: style.muted, height: 1.45),
            ),
            const Spacer(),
            const SizedBox(height: 10),
            TextButton(
              onPressed: widget.onTap,
              style: TextButton.styleFrom(
                backgroundColor: step.done
                    ? GuideStyle.success.withValues(alpha: 0.14)
                    : style.brandSoft,
                foregroundColor: step.done ? GuideStyle.success : style.brand,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 10,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                  side: step.done
                      ? BorderSide.none
                      : BorderSide(color: style.cardBorder),
                ),
              ),
              child: Text(
                step.done ? step.doneAction : step.todoAction,
                textAlign: TextAlign.center,
                style: style.text(
                  12.5,
                  weight: FontWeight.w700,
                  color: step.done ? GuideStyle.success : style.brand,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => CustomPaint(
    size: const Size(double.infinity, 1),
    painter: _DashPainter(color),
  );
}

class _DashPainter extends CustomPainter {
  const _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, 0), Offset(x + 4, 0), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

class _Footer extends StatelessWidget {
  const _Footer({
    required this.onWatchPromo,
    required this.onMinimize,
    required this.onSkip,
  });

  final VoidCallback onWatchPromo;
  final VoidCallback onMinimize;
  final VoidCallback onSkip;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    Widget link(String label, VoidCallback onPressed) => TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(foregroundColor: style.muted),
      child: Text(
        label,
        style: style.text(12.5, weight: FontWeight.w600, color: style.muted),
      ),
    );

    return Wrap(
      alignment: WrapAlignment.spaceBetween,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 10,
      runSpacing: 10,
      children: [
        Text.rich(
          const TextSpan(
            children: [
              TextSpan(text: '💡 '),
              TextSpan(
                text: 'Flow Note: ',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              TextSpan(
                text:
                    'Existing restaurants that already have menu items never '
                    'see this banner — previous workflows stay 100% untouched.',
              ),
            ],
          ),
          style: style.text(12, color: style.muted),
        ),
        Wrap(
          spacing: 8,
          children: [
            link('▶ Watch 15s Promo', onWatchPromo),
            link('Minimize', onMinimize),
            link('Skip guide for now', onSkip),
          ],
        ),
      ],
    );
  }
}

class _MiniBar extends StatelessWidget {
  const _MiniBar({required this.percent, required this.onExpand});

  final int percent;
  final VoidCallback onExpand;

  @override
  Widget build(BuildContext context) {
    final style = GuideStyle.of(context);
    return Container(
      margin: const EdgeInsets.fromLTRB(22, 14, 22, 0),
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: BoxDecoration(
        color: style.brandSoft,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: const Color(0xFFFF8F00).withValues(alpha: 0.35),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              '✨ Setup Checklist ($percent%) — Finish Company Master & Menu '
              'Items to start billing',
              style: style.text(13, weight: FontWeight.w700),
            ),
          ),
          const SizedBox(width: 10),
          GuidePrimaryButton(
            label: 'Show Setup Guide',
            onPressed: onExpand,
            compact: true,
          ),
        ],
      ),
    );
  }
}

/// "What next" button under the master screens while the guide is shown.
class GuideNextStep extends ConsumerWidget {
  const GuideNextStep({
    super.key,
    required this.companyId,
    required this.section,
    required this.onNavigateToSection,
  });

  final String companyId;
  final String section;
  final GuideNavigate onNavigateToSection;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guide = ref.watch(onboardingGuideProvider(companyId));
    if (guide == null) return const SizedBox.shrink();

    const toPos = ('Back to POS', 'pos', 'pos-service');
    final next = switch (section) {
      'company' => ('Next: Add Menu Items →', 'items', 'menu-stock'),
      'items' when guide.itemsDone => (
        'Open POS Terminal →',
        'pos',
        'pos-service',
      ),
      'table-master' || 'users' || 'printing' => toPos,
      _ => null,
    };
    if (next == null) return const SizedBox.shrink();

    final (label, id, groupId) = next;
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 8, 22, 12),
        child: Align(
          alignment: Alignment.centerRight,
          child: GuidePrimaryButton(
            label: label,
            onPressed: () => onNavigateToSection(id, groupId: groupId),
          ),
        ),
      ),
    );
  }
}
