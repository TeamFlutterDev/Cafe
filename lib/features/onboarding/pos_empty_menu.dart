import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/providers.dart';
import 'onboarding_banner.dart';
import 'onboarding_style.dart';

/// Shows the preview's "menu is empty" card instead of the POS screen while
/// the cafe has no menu items. With a menu (or while it is still loading or
/// failed to load) the POS screen is shown as it is.
class PosMenuGate extends ConsumerWidget {
  const PosMenuGate({
    super.key,
    required this.companyId,
    required this.isAdmin,
    required this.onNavigateToSection,
    required this.onSignOut,
    required this.child,
  });

  final String companyId;
  final bool isAdmin;
  final GuideNavigate onNavigateToSection;
  final VoidCallback onSignOut;
  final Widget child;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = ref.watch(allItemsProvider(companyId)).value;
    if (items == null || items.isNotEmpty) return child;

    final style = GuideStyle.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(22, 20, 22, 36),
        child: Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: CustomPaint(
              foregroundPainter: _DashedBorderPainter(style.cardBorder),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 24,
                  vertical: 40,
                ),
                decoration: BoxDecoration(
                  color: style.cardBg,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: isAdmin ? _adminCard(style) : _staffCard(style),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _heading(GuideStyle style, String title) => Column(
    children: [
      const Text('☕', style: TextStyle(fontSize: 40)),
      const SizedBox(height: 10),
      Text(
        title,
        textAlign: TextAlign.center,
        style: style.text(20, weight: FontWeight.w800),
      ),
      const SizedBox(height: 6),
    ],
  );

  Widget _body(GuideStyle style, List<InlineSpan> spans) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: 460),
    child: Text.rich(
      TextSpan(children: spans),
      textAlign: TextAlign.center,
      style: style.text(13.5, color: style.muted),
    ),
  );

  Widget _adminCard(GuideStyle style) => Column(
    children: [
      _heading(style, 'Your POS Menu is Empty'),
      _body(style, const [
        TextSpan(
          text:
              'This is a fresh local installation. Add your first categories '
              '& menu items in ',
        ),
        TextSpan(
          text: 'Item Master',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: ' so cashiers can tap and create bills here.'),
      ]),
      const SizedBox(height: 18),
      Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          GuidePrimaryButton(
            label: '+ Add Menu Items First',
            onPressed: () =>
                onNavigateToSection('items', groupId: 'menu-stock'),
          ),
          GuideSecondaryButton(
            label: 'Complete Company Master',
            onPressed: () =>
                onNavigateToSection('company', groupId: 'store-admin'),
          ),
        ],
      ),
    ],
  );

  Widget _staffCard(GuideStyle style) => Column(
    children: [
      _heading(style, 'No Menu Items Added Yet'),
      _body(style, const [
        TextSpan(
          text:
              "The Admin hasn't added menu items yet. Please ask your Admin "
              'to sign in and register items in ',
        ),
        TextSpan(
          text: 'Item Master',
          style: TextStyle(fontWeight: FontWeight.w700),
        ),
        TextSpan(text: '.'),
      ]),
      const SizedBox(height: 18),
      GuideSecondaryButton(
        label: 'Sign Out for Admin Login',
        onPressed: onSignOut,
      ),
    ],
  );
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final outline = Path()
      ..addRRect(
        RRect.fromRectAndRadius(Offset.zero & size, const Radius.circular(20)),
      );
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5;
    for (final metric in outline.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 9) {
        canvas.drawPath(metric.extractPath(d, d + 5), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) => old.color != color;
}
