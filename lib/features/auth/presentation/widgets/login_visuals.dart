import 'dart:math';
import 'dart:ui';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/first_letter_caps_formatter.dart';

/// Theme-adaptive color tokens shared across the login and onboarding screens.
class LoginPalette {
  LoginPalette._({
    required this.isDark,
    required this.bgTop,
    required this.bgBase,
    required this.bgBottom,
    required this.stageBg,
    required this.stageBorder,
    required this.cardBg,
    required this.cardBorder,
    required this.chipBg,
    required this.chipBorder,
    required this.inputBg,
    required this.inputFocusBg,
    required this.inputBorder,
    required this.ink,
    required this.inkMuted,
    required this.inkSubtle,
    required this.brand,
    required this.brandSecondary,
    required this.brandGold,
    required this.brandSoft,
    required this.brandGlow,
  });

  factory LoginPalette.of(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return LoginPalette.fromBrightness(isDark);
  }

  factory LoginPalette.fromBrightness(bool isDark) {
    if (isDark) {
      return LoginPalette._(
        isDark: true,
        bgTop: const Color(0xFF16100D),
        bgBase: const Color(0xFF0C0908),
        bgBottom: const Color(0xFF090706),
        stageBg: const Color(0xFF18110D).withValues(alpha: 0.62),
        stageBorder: const Color(0xFFFFAB40).withValues(alpha: 0.16),
        cardBg: const Color(0xFF161210).withValues(alpha: 0.78),
        cardBorder: const Color(0xFFFFB74D).withValues(alpha: 0.18),
        chipBg: const Color(0xFF1C1613).withValues(alpha: 0.84),
        chipBorder: const Color(0xFFFFAB40).withValues(alpha: 0.18),
        inputBg: const Color(0xFF0F0C0B).withValues(alpha: 0.72),
        inputFocusBg: const Color(0xFF181310).withValues(alpha: 0.96),
        inputBorder: Colors.white.withValues(alpha: 0.11),
        ink: const Color(0xFFF7F3EE),
        inkMuted: const Color(0xFFB2A69C),
        inkSubtle: const Color(0xFF786D64),
        brand: AppColors.primaryAmber,
        brandSecondary: const Color(0xFFEA580C),
        brandGold: const Color(0xFFFFD180),
        brandSoft: AppColors.primaryAmber.withValues(alpha: 0.14),
        brandGlow: AppColors.primaryAmber.withValues(alpha: 0.28),
      );
    }
    return LoginPalette._(
      isDark: false,
      bgTop: const Color(0xFFFFFAF3),
      bgBase: const Color(0xFFF7F3ED),
      bgBottom: const Color(0xFFEFE6DA),
      stageBg: const Color(0xFFFFFBF5).withValues(alpha: 0.72),
      stageBorder: const Color(0xFFEA580C).withValues(alpha: 0.14),
      cardBg: Colors.white.withValues(alpha: 0.90),
      cardBorder: const Color(0xFFD6C7B6).withValues(alpha: 0.70),
      chipBg: Colors.white.withValues(alpha: 0.88),
      chipBorder: const Color(0xFFEA580C).withValues(alpha: 0.16),
      inputBg: const Color(0xFFF9F6F1).withValues(alpha: 0.92),
      inputFocusBg: Colors.white,
      inputBorder: const Color(0xFFD1C3B2).withValues(alpha: 0.85),
      ink: const Color(0xFF231812),
      inkMuted: const Color(0xFF6E5F55),
      inkSubtle: const Color(0xFF9A8B80),
      brand: const Color(0xFFEA580C),
      brandSecondary: AppColors.primaryAmber,
      brandGold: const Color(0xFFFFB74D),
      brandSoft: const Color(0xFFEA580C).withValues(alpha: 0.10),
      brandGlow: const Color(0xFFEA580C).withValues(alpha: 0.22),
    );
  }

  final bool isDark;
  final Color bgTop;
  final Color bgBase;
  final Color bgBottom;
  final Color stageBg;
  final Color stageBorder;
  final Color cardBg;
  final Color cardBorder;
  final Color chipBg;
  final Color chipBorder;
  final Color inputBg;
  final Color inputFocusBg;
  final Color inputBorder;
  final Color ink;
  final Color inkMuted;
  final Color inkSubtle;
  final Color brand;
  final Color brandSecondary;
  final Color brandGold;
  final Color brandSoft;
  final Color brandGlow;
}

// ─── AMBIENT SILK-RIBBON & EMBER BACKDROP ────────────────────────────────────

/// Full-bleed atmospheric backdrop with flowing aroma silk ribbons, soft warm
/// glow orbs, and subtle rising ember motes. Shared by login and onboarding.
class AmbientBackground extends StatefulWidget {
  final Widget child;
  const AmbientBackground({super.key, required this.child});

  @override
  State<AmbientBackground> createState() => _AmbientBackgroundState();
}

class _AmbientBackgroundState extends State<AmbientBackground>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 24),
    )..repeat();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    return Stack(
      fit: StackFit.expand,
      children: [
        // Isolate background canvas repaints from child form interactions.
        Positioned.fill(
          child: RepaintBoundary(
            child: AnimatedBuilder(
              animation: _controller,
              builder: (context, _) => CustomPaint(
                painter: _AmbientSilkPainter(
                  progress: _controller.value,
                  palette: p,
                ),
              ),
            ),
          ),
        ),
        widget.child,
      ],
    );
  }
}

class _AmbientSilkPainter extends CustomPainter {
  const _AmbientSilkPainter({required this.progress, required this.palette});

  final double progress;
  final LoginPalette palette;

  static final List<({double x, double phase, double radius, double speed})>
      _embers = List.generate(
    18,
    (i) => (
      x: ((i * 73 + 19) % 100) / 100.0,
      phase: i * 0.65,
      radius: 1.1 + (i % 3) * 0.6,
      speed: 0.7 + (i % 4) * 0.25,
    ),
  );

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final rect = Offset.zero & size;
    final t = progress * 2 * pi;

    // 1. Warm radial studio base
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-0.55, -0.55),
          radius: 1.35,
          colors: [palette.bgTop, palette.bgBase, palette.bgBottom],
          stops: const [0.0, 0.55, 1.0],
        ).createShader(rect),
    );

    // 2. Soft blurred luminous orbs
    final orbPaint = Paint()
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 110);
    final minDim = min(size.width, size.height);

    orbPaint.color = palette.brand.withValues(
      alpha: palette.isDark ? 0.16 : 0.19,
    );
    canvas.drawCircle(
      Offset(
        size.width * (0.24 + 0.09 * sin(t)),
        size.height * (0.32 + 0.08 * cos(t)),
      ),
      minDim * 0.36,
      orbPaint,
    );

    orbPaint.color = palette.brandSecondary.withValues(
      alpha: palette.isDark ? 0.13 : 0.13,
    );
    canvas.drawCircle(
      Offset(
        size.width * (0.76 + 0.08 * cos(t + pi * 0.5)),
        size.height * (0.70 + 0.09 * sin(t + pi * 0.5)),
      ),
      minDim * 0.38,
      orbPaint,
    );

    // 3. Layered translucent silk aroma ribbons
    _drawRibbon(
      canvas,
      size,
      t: t,
      yBase: size.height * 0.58,
      amp: 58,
      freq: 0.0032,
      phase: 0,
      strokeWidth: 42,
      alphaA: palette.isDark ? 0.12 : 0.10,
      alphaB: palette.isDark ? 0.20 : 0.20,
    );
    _drawRibbon(
      canvas,
      size,
      t: t,
      yBase: size.height * 0.47,
      amp: 46,
      freq: 0.0026,
      phase: 2.1,
      strokeWidth: 22,
      alphaA: palette.isDark ? 0.08 : 0.07,
      alphaB: palette.isDark ? 0.15 : 0.15,
    );
    _drawRibbon(
      canvas,
      size,
      t: t,
      yBase: size.height * 0.69,
      amp: 38,
      freq: 0.0038,
      phase: 4.1,
      strokeWidth: 12,
      alphaA: 0.0,
      alphaB: palette.isDark ? 0.12 : 0.13,
    );

    // 4. Subtle rising warm embers
    final motePaint = Paint()..style = PaintingStyle.fill;
    for (final e in _embers) {
      final yNorm = (1.05 - ((progress * e.speed + e.phase * 0.12) % 1.10));
      final mx = e.x * size.width + sin(t + e.phase) * 14;
      final my = yNorm * size.height;
      motePaint.color = palette.brandGold.withValues(
        alpha: palette.isDark ? 0.22 : 0.28,
      );
      canvas.drawCircle(Offset(mx, my), e.radius, motePaint);
    }
  }

  void _drawRibbon(
    Canvas canvas,
    Size size, {
    required double t,
    required double yBase,
    required double amp,
    required double freq,
    required double phase,
    required double strokeWidth,
    required double alphaA,
    required double alphaB,
  }) {
    final path = Path();
    const step = 32.0;
    for (double x = -32; x <= size.width + 32; x += step) {
      final y =
          yBase +
          sin(x * freq + t + phase) * amp +
          cos(x * freq * 0.6 - t * 0.7) * (amp * 0.42);
      if (x == -32) {
        path.moveTo(x, y);
      } else {
        path.lineTo(x, y);
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(
        colors: [
          palette.brandSecondary.withValues(alpha: alphaA),
          palette.brandGold.withValues(alpha: alphaB),
          Colors.transparent,
        ],
      ).createShader(Rect.fromLTWH(0, yBase - amp, size.width, amp * 2));
    canvas.drawPath(path, paint);
  }

  @override
  bool shouldRepaint(_AmbientSilkPainter old) =>
      old.progress != progress || old.palette.isDark != palette.isDark;
}

// ─── BRAND CREST & WORDMARK ──────────────────────────────────────────────────

/// Artisanal RasaBhojan copper-amber hospitality emblem (spice bowl + aroma).
class RasaBhojanCrest extends StatelessWidget {
  const RasaBhojanCrest({
    super.key,
    this.size = 46,
    this.circular = false,
    this.lightBackdrop = false,
  });

  final double size;
  final bool circular;
  final bool lightBackdrop;

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    final radius = BorderRadius.circular(circular ? size / 2 : size * 0.30);

    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: lightBackdrop
              ? [const Color(0xFFFFF8EF), const Color(0xFFFFE5CC)]
              : [
                  p.brand.withValues(alpha: p.isDark ? 0.24 : 0.16),
                  p.brandSecondary.withValues(alpha: p.isDark ? 0.10 : 0.06),
                ],
        ),
        border: Border.all(
          color: lightBackdrop
              ? const Color(0xFFE65100).withValues(alpha: 0.28)
              : p.brandGold.withValues(alpha: p.isDark ? 0.36 : 0.42),
          width: 1.3,
        ),
        boxShadow: [
          BoxShadow(
            color: p.brandGlow,
            blurRadius: size * 0.42,
            offset: Offset(0, size * 0.14),
          ),
        ],
      ),
      child: CustomPaint(
        painter: _HospitalityCrestPainter(
          primary: lightBackdrop ? const Color(0xFFC2410C) : p.brand,
          highlight: lightBackdrop ? const Color(0xFFEA580C) : p.brandGold,
        ),
      ),
    );
  }
}

class _HospitalityCrestPainter extends CustomPainter {
  const _HospitalityCrestPainter({
    required this.primary,
    required this.highlight,
  });

  final Color primary;
  final Color highlight;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width;
    final stroke = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..strokeWidth = (s * 0.044).clamp(1.6, 3.2)
      ..shader = LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [highlight, primary],
      ).createShader(Offset.zero & size);

    // Serving cloche / spice arch
    final arch = Path()
      ..moveTo(s * 0.27, s * 0.46)
      ..arcToPoint(
        Offset(s * 0.73, s * 0.46),
        radius: Radius.circular(s * 0.24),
      );
    canvas.drawPath(arch, stroke);

    // Bowl rim & curved base
    final bowl = Path()
      ..moveTo(s * 0.22, s * 0.52)
      ..lineTo(s * 0.78, s * 0.52)
      ..quadraticBezierTo(s * 0.74, s * 0.77, s * 0.50, s * 0.77)
      ..quadraticBezierTo(s * 0.26, s * 0.77, s * 0.22, s * 0.52)
      ..close();

    canvas.drawPath(
      bowl,
      Paint()
        ..style = PaintingStyle.fill
        ..color = primary.withValues(alpha: 0.20),
    );
    canvas.drawPath(bowl, stroke);

    // Base stand + subtle rising aroma threads
    canvas.drawLine(
      Offset(s * 0.36, s * 0.84),
      Offset(s * 0.64, s * 0.84),
      stroke,
    );
    final aromaPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = (s * 0.036).clamp(1.3, 2.4)
      ..color = highlight;
    for (final dx in [0.41, 0.50, 0.59]) {
      final topY = dx == 0.50 ? 0.23 : 0.26;
      final ribbon = Path()
        ..moveTo(s * dx, s * 0.39)
        ..quadraticBezierTo(s * (dx + 0.03), s * 0.32, s * dx, s * topY);
      canvas.drawPath(ribbon, aromaPaint);
    }
  }

  @override
  bool shouldRepaint(_HospitalityCrestPainter old) =>
      old.primary != primary || old.highlight != highlight;
}

class RasaBhojanWordmark extends StatelessWidget {
  const RasaBhojanWordmark({
    super.key,
    this.fontSize = 25,
    this.onDark = false,
    this.lightBackdrop = false,
  });

  final double fontSize;
  final bool onDark;
  final bool lightBackdrop;

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    final baseInk = lightBackdrop
        ? const Color(0xFF231812)
        : (onDark ? Colors.white : p.ink);
    final accent = lightBackdrop
        ? const Color(0xFFEA580C)
        : (onDark ? const Color(0xFFFFD180) : p.brand);

    return Text.rich(
      TextSpan(
        style: GoogleFonts.playfairDisplay(
          fontSize: fontSize,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.2,
          color: baseInk,
        ),
        children: [
          const TextSpan(text: 'Rasa'),
          TextSpan(
            text: 'Bhojan',
            style: TextStyle(color: accent),
          ),
        ],
      ),
    );
  }
}

// ─── THEME TOGGLE PILL ───────────────────────────────────────────────────────

/// Sleek frosted pill allowing users to switch Light / Dark theme from login.
class ThemeModePill extends StatelessWidget {
  const ThemeModePill({
    super.key,
    required this.isDark,
    required this.onToggle,
  });

  final bool isDark;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onToggle,
        borderRadius: BorderRadius.circular(999),
        child: Ink(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: p.chipBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: p.cardBorder),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: isDark ? 0.35 : 0.08),
                blurRadius: 16,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _ThemeOptionDot(
                icon: Icons.wb_sunny_rounded,
                active: !isDark,
                palette: p,
              ),
              const SizedBox(width: 2),
              _ThemeOptionDot(
                icon: Icons.nightlight_round,
                active: isDark,
                palette: p,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeOptionDot extends StatelessWidget {
  const _ThemeOptionDot({
    required this.icon,
    required this.active,
    required this.palette,
  });

  final IconData icon;
  final bool active;
  final LoginPalette palette;

  @override
  Widget build(BuildContext context) {
    return AnimatedContainer(
      duration: const Duration(milliseconds: 240),
      curve: Curves.easeOutBack,
      width: 32,
      height: 28,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        gradient: active
            ? LinearGradient(
                colors: [palette.brand, palette.brandSecondary],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              )
            : null,
      ),
      child: Icon(
        icon,
        size: 15,
        color: active ? Colors.white : palette.inkMuted,
      ),
    );
  }
}

// ─── CUSTOM GLOWING TEXTFIELD ────────────────────────────────────────────────

/// Focus-aware input with smooth amber halo, lift, and optional error rim.
class FocusableTextField extends StatefulWidget {
  final TextEditingController controller;
  final String label;
  final IconData prefixIcon;
  final Widget? suffixIcon;
  final bool obscureText;
  final TextInputType? keyboardType;
  final TextInputAction? textInputAction;
  final ValueChanged<String>? onSubmitted;
  final bool hasError;
  final TextCapitalization? textCapitalization;
  final List<TextInputFormatter>? inputFormatters;
  final bool capitalizeFirst;

  const FocusableTextField({
    super.key,
    required this.controller,
    required this.label,
    required this.prefixIcon,
    this.suffixIcon,
    this.obscureText = false,
    this.keyboardType,
    this.textInputAction,
    this.onSubmitted,
    this.hasError = false,
    this.textCapitalization,
    this.inputFormatters,
    this.capitalizeFirst = true,
  });

  @override
  State<FocusableTextField> createState() => _FocusableTextFieldState();
}

class _FocusableTextFieldState extends State<FocusableTextField> {
  final FocusNode _focusNode = FocusNode();
  bool _hasFocus = false;

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChanged);
    widget.controller.addListener(_onTextChanged);
  }

  void _onFocusChanged() {
    if (mounted) setState(() => _hasFocus = _focusNode.hasFocus);
  }

  void _onTextChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChanged);
    widget.controller.removeListener(_onTextChanged);
    _focusNode.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    final accent = widget.hasError ? AppColors.error : p.brand;

    return AnimatedContainer(
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOutCubic,
      transform: Matrix4.translationValues(0, _hasFocus ? -1.5 : 0, 0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        boxShadow: _hasFocus || widget.hasError
            ? [
                BoxShadow(
                  color: accent.withValues(alpha: widget.hasError ? 0.24 : 0.18),
                  blurRadius: 16,
                  spreadRadius: 1,
                  offset: const Offset(0, 4),
                ),
              ]
            : const [],
      ),
      child: TextField(
        controller: widget.controller,
        focusNode: _focusNode,
        obscureText: widget.obscureText,
        keyboardType: widget.keyboardType,
        textInputAction: widget.textInputAction,
        onSubmitted: widget.onSubmitted,
        textCapitalization:
            widget.textCapitalization ??
            (widget.capitalizeFirst &&
                    shouldCapitalizeFirstForKeyboard(
                      widget.keyboardType,
                      obscureText: widget.obscureText,
                    )
                ? TextCapitalization.sentences
                : TextCapitalization.none),
        inputFormatters: withFirstLetterCaps(
          widget.inputFormatters,
          enabled:
              widget.capitalizeFirst &&
              shouldCapitalizeFirstForKeyboard(
                widget.keyboardType,
                obscureText: widget.obscureText,
              ),
        ),
        style: GoogleFonts.outfit(
          fontSize: 15,
          fontWeight: FontWeight.w500,
          color: p.ink,
        ),
        decoration: InputDecoration(
          labelText: widget.label,
          labelStyle: GoogleFonts.outfit(
            color: widget.hasError
                ? AppColors.error
                : (_hasFocus ? p.brand : p.inkMuted),
            fontWeight: _hasFocus ? FontWeight.w600 : FontWeight.w500,
          ),
          prefixIcon: AnimatedScale(
            scale: _hasFocus ? 1.08 : 1.0,
            duration: const Duration(milliseconds: 180),
            child: Icon(
              widget.prefixIcon,
              color: widget.hasError
                  ? AppColors.error
                  : (_hasFocus ? p.brand : p.inkSubtle),
            ),
          ),
          suffixIcon: widget.suffixIcon,
          filled: true,
          fillColor: _hasFocus ? p.inputFocusBg : p.inputBg,
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(
              color: widget.hasError ? AppColors.error : p.inputBorder,
              width: widget.hasError ? 1.5 : 1.2,
            ),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(16),
            borderSide: BorderSide(color: accent, width: 2),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 18,
            vertical: 17,
          ),
        ),
      ),
    );
  }
}

// ─── SHIMMERING TACTILE CTA BUTTON ───────────────────────────────────────────

/// Interactive gradient button with spring compression, subtle periodic light
/// sweep shimmer, and smooth spinner state.
class ScaleButton extends StatefulWidget {
  final VoidCallback? onTap;
  final bool isLoading;
  final String loadingText;
  final Widget child;

  const ScaleButton({
    super.key,
    required this.onTap,
    required this.isLoading,
    this.loadingText = 'Signing in...',
    required this.child,
  });

  @override
  State<ScaleButton> createState() => _ScaleButtonState();
}

class _ScaleButtonState extends State<ScaleButton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shimmerController;
  bool _pressed = false;
  bool _hovered = false;

  @override
  void initState() {
    super.initState();
    _shimmerController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 4200),
    )..repeat();
  }

  @override
  void dispose() {
    _shimmerController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);
    final scale = _pressed ? 0.97 : (_hovered && !widget.isLoading ? 1.01 : 1.0);

    return MouseRegion(
      cursor: widget.isLoading
          ? SystemMouseCursors.progress
          : SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTapDown: (_) {
          if (!widget.isLoading) setState(() => _pressed = true);
        },
        onTapUp: (_) {
          if (!widget.isLoading) setState(() => _pressed = false);
        },
        onTapCancel: () {
          if (!widget.isLoading) setState(() => _pressed = false);
        },
        onTap: widget.isLoading ? null : widget.onTap,
        child: AnimatedScale(
          scale: scale,
          duration: const Duration(milliseconds: 140),
          curve: Curves.easeOutCubic,
          child: Container(
            height: 56,
            clipBehavior: Clip.antiAlias,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: [
                  const Color(0xFFFF9D1C),
                  p.brand,
                  p.brandSecondary,
                ],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(16),
              boxShadow: [
                BoxShadow(
                  color: p.brandGlow,
                  blurRadius: _hovered ? 24 : 16,
                  offset: Offset(0, _hovered ? 9 : 6),
                ),
              ],
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                if (!widget.isLoading)
                  Positioned.fill(
                    child: IgnorePointer(
                      child: AnimatedBuilder(
                        animation: _shimmerController,
                        builder: (context, _) {
                          // Sweep across in the first 35% of the cycle, pause smoothly.
                          final v = _shimmerController.value;
                          if (v > 0.36) return const SizedBox.shrink();
                          final t = (v / 0.36) * 2.4 - 1.2;
                          return FractionalTranslation(
                            translation: Offset(t, 0),
                            child: Transform.rotate(
                              angle: 0.32,
                              child: Container(
                                width: 90,
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Colors.transparent,
                                      Colors.white.withValues(alpha: 0.24),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                  ),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 220),
                  child: widget.isLoading
                      ? Row(
                          key: const ValueKey('loading'),
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.3,
                                color: Colors.white,
                              ),
                            ),
                            const SizedBox(width: 12),
                            Text(
                              widget.loadingText,
                              style: GoogleFonts.outfit(
                                fontSize: 15,
                                fontWeight: FontWeight.w600,
                                color: Colors.white,
                              ),
                            ),
                          ],
                        )
                      : KeyedSubtree(
                          key: const ValueKey('idle'),
                          child: widget.child,
                        ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ─── DESKTOP EDITORIAL BRAND STAGE ───────────────────────────────────────────

/// Left desktop hospitality showcase with frosted glass surface, subtle cursor
/// parallax, counter-rotating orbital crest, and floating POS micro-cards.
class BrandIntroductionPanel extends StatefulWidget {
  final String greeting;
  const BrandIntroductionPanel({super.key, required this.greeting});

  @override
  State<BrandIntroductionPanel> createState() => _BrandIntroductionPanelState();
}

class _BrandIntroductionPanelState extends State<BrandIntroductionPanel>
    with SingleTickerProviderStateMixin {
  late final AnimationController _orbitController;
  final ValueNotifier<Offset> _tilt = ValueNotifier(Offset.zero);

  @override
  void initState() {
    super.initState();
    _orbitController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 20),
    )..repeat();
  }

  @override
  void dispose() {
    _orbitController.dispose();
    _tilt.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = LoginPalette.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(28, 24, 12, 24),
      child: MouseRegion(
        onHover: (event) {
          final box = context.findRenderObject() as RenderBox?;
          if (box == null || !box.hasSize) return;
          final local = box.globalToLocal(event.position);
          final nx = ((local.dx / box.size.width) - 0.5).clamp(-0.5, 0.5);
          final ny = ((local.dy / box.size.height) - 0.5).clamp(-0.5, 0.5);
          _tilt.value = Offset(nx, ny);
        },
        onExit: (_) => _tilt.value = Offset.zero,
        child: ValueListenableBuilder<Offset>(
          valueListenable: _tilt,
          builder: (context, offset, child) {
            return TweenAnimationBuilder<Offset>(
              tween: Tween(begin: Offset.zero, end: offset),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              builder: (context, smooth, _) {
                final matrix = Matrix4.identity()
                  ..setEntry(3, 2, 0.0007)
                  ..rotateY(smooth.dx * 0.045)
                  ..rotateX(-smooth.dy * 0.040);
                return Transform(
                  alignment: Alignment.center,
                  transform: matrix,
                  child: child,
                );
              },
            );
          },
          child: ClipRRect(
            borderRadius: BorderRadius.circular(32),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
              child: Container(
                padding: const EdgeInsets.fromLTRB(36, 32, 36, 32),
                decoration: BoxDecoration(
                  color: p.stageBg,
                  borderRadius: BorderRadius.circular(32),
                  border: Border.all(color: p.stageBorder),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(
                        alpha: p.isDark ? 0.35 : 0.06,
                      ),
                      blurRadius: 40,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _buildTopBar(p),
                    const SizedBox(height: 24),
                    Text(
                      '${widget.greeting},',
                      style: GoogleFonts.outfit(
                        fontSize: 44,
                        fontWeight: FontWeight.w800,
                        height: 1.06,
                        letterSpacing: -0.9,
                        color: p.ink,
                      ),
                    )
                        .animate()
                        .fadeIn(delay: 120.ms, duration: 420.ms)
                        .moveX(begin: -14, end: 0, curve: Curves.easeOutCubic),
                    const SizedBox(height: 10),
                    Text(
                      'Your counter, dining floor & kitchen — moving in one seamless rhythm.',
                      style: GoogleFonts.outfit(
                        fontSize: 18,
                        fontWeight: FontWeight.w400,
                        height: 1.38,
                        color: p.inkMuted,
                      ),
                    )
                        .animate()
                        .fadeIn(delay: 220.ms, duration: 420.ms)
                        .moveX(begin: -14, end: 0, curve: Curves.easeOutCubic),
                    const SizedBox(height: 24),
                    Expanded(
                      child: _OrbitalShowcase(
                        controller: _orbitController,
                        palette: p,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(LoginPalette p) {
    return Row(
      children: [
        const RasaBhojanCrest(size: 44),
        const SizedBox(width: 12),
        const RasaBhojanWordmark(fontSize: 25),
        const Spacer(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          decoration: BoxDecoration(
            color: p.chipBg,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: p.chipBorder),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              _PulseDot(color: AppColors.success, controller: _orbitController),
              const SizedBox(width: 7),
              Text(
                'POS • KDS • Dining',
                style: GoogleFonts.outfit(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.4,
                  color: p.inkMuted,
                ),
              ),
            ],
          ),
        ),
      ],
    ).animate().fadeIn(duration: 380.ms);
  }
}

class _OrbitalShowcase extends StatelessWidget {
  const _OrbitalShowcase({required this.controller, required this.palette});

  final AnimationController controller;
  final LoginPalette palette;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        border: Border.all(color: palette.stageBorder),
        gradient: RadialGradient(
          center: Alignment.center,
          radius: 0.85,
          colors: [
            palette.brand.withValues(alpha: palette.isDark ? 0.14 : 0.10),
            palette.isDark
                ? Colors.black.withValues(alpha: 0.18)
                : Colors.white.withValues(alpha: 0.35),
          ],
        ),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          if (constraints.maxHeight < 210) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Wrap(
                  spacing: 12,
                  runSpacing: 12,
                  alignment: WrapAlignment.center,
                  children: [
                    _FloatingModuleChip(
                      controller: controller,
                      phaseOffset: 0.0,
                      palette: palette,
                      icon: Icons.table_restaurant_rounded,
                      title: 'Floor & Tables',
                      subtitle: 'Live Seating View',
                      dotColor: AppColors.success,
                      delay: 340.ms,
                    ),
                    _FloatingModuleChip(
                      controller: controller,
                      phaseOffset: 2.1,
                      palette: palette,
                      icon: Icons.soup_kitchen_rounded,
                      title: 'Kitchen Sync',
                      subtitle: 'Real-Time KOT',
                      dotColor: palette.brand,
                      delay: 440.ms,
                    ),
                    _FloatingModuleChip(
                      controller: controller,
                      phaseOffset: 4.2,
                      palette: palette,
                      icon: Icons.point_of_sale_rounded,
                      title: 'Instant Billing',
                      subtitle: 'UPI • Card • Cash',
                      delay: 540.ms,
                    ),
                  ],
                ),
              ),
            );
          }

          final compactOrbit =
              constraints.maxWidth < 460 || constraints.maxHeight < 270;
          final coreSize = compactOrbit ? 86.0 : 112.0;

          return Stack(
            alignment: Alignment.center,
            children: [
              // Outer rotating orbital ring + comet dot
              RepaintBoundary(
                child: AnimatedBuilder(
                  animation: controller,
                  builder: (context, _) {
                    final angle = controller.value * 2 * pi;
                    return Stack(
                      alignment: Alignment.center,
                      children: [
                        Transform.rotate(
                          angle: angle,
                          child: _OrbitRing(
                            diameter: compactOrbit ? 186 : 244,
                            color: palette.brand.withValues(alpha: 0.25),
                            showComet: true,
                            cometColor: palette.brand,
                          ),
                        ),
                        Transform.rotate(
                          angle: -angle * 1.4,
                          child: CustomPaint(
                            size: Size.square(compactOrbit ? 140 : 184),
                            painter: _DashedOrbitPainter(
                              color: palette.brandGold.withValues(alpha: 0.36),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),

              // Breathing centerpiece crest
              AnimatedBuilder(
                animation: controller,
                builder: (context, child) {
                  final scale = 1.0 + 0.035 * sin(controller.value * 4 * pi);
                  return Transform.scale(scale: scale, child: child);
                },
                child: RasaBhojanCrest(size: coreSize, circular: true),
              )
                  .animate()
                  .fadeIn(delay: 200.ms, duration: 450.ms)
                  .scale(begin: const Offset(0.84, 0.84), curve: Curves.easeOutBack),

              // Floating Glass Module Chips
              Positioned(
                left: compactOrbit ? 12 : 22,
                child: _FloatingModuleChip(
                  controller: controller,
                  phaseOffset: 0.0,
                  palette: palette,
                  icon: Icons.table_restaurant_rounded,
                  title: 'Floor & Tables',
                  subtitle: 'Live Seating View',
                  dotColor: AppColors.success,
                  delay: 340.ms,
                ),
              ),
              Positioned(
                right: compactOrbit ? 12 : 22,
                top: compactOrbit ? 14 : 22,
                child: _FloatingModuleChip(
                  controller: controller,
                  phaseOffset: 2.1,
                  palette: palette,
                  icon: Icons.soup_kitchen_rounded,
                  title: 'Kitchen Sync',
                  subtitle: 'Real-Time KOT',
                  dotColor: palette.brand,
                  delay: 440.ms,
                ),
              ),
              Positioned(
                right: compactOrbit ? 12 : 22,
                bottom: compactOrbit ? 14 : 22,
                child: _FloatingModuleChip(
                  controller: controller,
                  phaseOffset: 4.2,
                  palette: palette,
                  icon: Icons.point_of_sale_rounded,
                  title: 'Instant Billing',
                  subtitle: 'UPI • Card • Cash',
                  delay: 540.ms,
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FloatingModuleChip extends StatefulWidget {
  const _FloatingModuleChip({
    required this.controller,
    required this.phaseOffset,
    required this.palette,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.delay,
    this.dotColor,
  });

  final AnimationController controller;
  final double phaseOffset;
  final LoginPalette palette;
  final IconData icon;
  final String title;
  final String subtitle;
  final Duration delay;
  final Color? dotColor;

  @override
  State<_FloatingModuleChip> createState() => _FloatingModuleChipState();
}

class _FloatingModuleChipState extends State<_FloatingModuleChip> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = widget.palette;
    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedBuilder(
        animation: widget.controller,
        builder: (context, child) {
          final dy = 6.0 * sin(widget.controller.value * 4 * pi + widget.phaseOffset);
          return Transform.translate(offset: Offset(0, dy), child: child);
        },
        child: AnimatedScale(
          scale: _hovered ? 1.04 : 1.0,
          duration: const Duration(milliseconds: 180),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(16),
            child: BackdropFilter(
              filter: ImageFilter.blur(sigmaX: 14, sigmaY: 14),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                decoration: BoxDecoration(
                  color: p.chipBg,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(
                    color: _hovered ? p.brand : p.chipBorder,
                  ),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: p.isDark ? 0.36 : 0.08),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 34,
                      height: 34,
                      decoration: BoxDecoration(
                        color: p.brandSoft,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(widget.icon, size: 18, color: p.brand),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.title,
                          style: GoogleFonts.outfit(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (widget.dotColor != null) ...[
                              _PulseDot(
                                color: widget.dotColor!,
                                controller: widget.controller,
                              ),
                              const SizedBox(width: 5),
                            ],
                            Text(
                              widget.subtitle,
                              style: GoogleFonts.outfit(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: p.inkMuted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      )
          .animate()
          .fadeIn(delay: widget.delay, duration: 420.ms)
          .scale(begin: const Offset(0.9, 0.9), curve: Curves.easeOutBack),
    );
  }
}

class _PulseDot extends StatelessWidget {
  const _PulseDot({required this.color, required this.controller});

  final Color color;
  final AnimationController controller;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = 0.85 + 0.3 * (0.5 + 0.5 * sin(controller.value * 8 * pi));
        return Transform.scale(
          scale: s,
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(
              color: color,
              shape: BoxShape.circle,
              boxShadow: [
                BoxShadow(color: color.withValues(alpha: 0.7), blurRadius: 6),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _OrbitRing extends StatelessWidget {
  const _OrbitRing({
    required this.diameter,
    required this.color,
    this.showComet = false,
    this.cometColor = Colors.amber,
  });

  final double diameter;
  final Color color;
  final bool showComet;
  final Color cometColor;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: diameter,
      height: diameter,
      child: Stack(
        alignment: Alignment.topCenter,
        children: [
          Container(
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(color: color, width: 1.2),
            ),
          ),
          if (showComet)
            Transform.translate(
              offset: const Offset(0, -3.5),
              child: Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(
                  color: cometColor,
                  shape: BoxShape.circle,
                  boxShadow: [
                    BoxShadow(
                      color: cometColor.withValues(alpha: 0.85),
                      blurRadius: 12,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _DashedOrbitPainter extends CustomPainter {
  const _DashedOrbitPainter({required this.color});
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.width / 2;
    final center = Offset(radius, radius);
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round;

    const segments = 24;
    const sweep = (2 * pi) / segments;
    for (int i = 0; i < segments; i++) {
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        i * sweep,
        sweep * 0.45,
        false,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(_DashedOrbitPainter old) => old.color != color;
}

// ─── MOBILE COMPACT AROMA HERO HEADER ────────────────────────────────────────

/// Rich terracotta-amber header shown above the sign-in sheet on narrow screens
/// so mobile users keep the same RasaBhojan hospitality craft as desktop.
class MobileHeroBanner extends StatefulWidget {
  const MobileHeroBanner({super.key, required this.greeting});

  final String greeting;

  @override
  State<MobileHeroBanner> createState() => _MobileHeroBannerState();
}

class _MobileHeroBannerState extends State<MobileHeroBanner>
    with SingleTickerProviderStateMixin {
  late final AnimationController _waveController;

  @override
  void initState() {
    super.initState();
    _waveController = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 10),
    )..repeat();
  }

  @override
  void dispose() {
    _waveController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final topInset = MediaQuery.paddingOf(context).top;

    return Container(
      width: double.infinity,
      padding: EdgeInsets.fromLTRB(24, topInset + 24, 24, 48),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF6D260F),
            Color(0xFFD95312),
            Color(0xFFF59E0B),
          ],
          stops: [0.0, 0.56, 1.0],
        ),
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _waveController,
                  builder: (context, _) => CustomPaint(
                    painter: _MobileAromaWavePainter(_waveController.value),
                  ),
                ),
              ),
            ),
          ),
          Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: const Color(0xFFFFF8F0).withValues(alpha: 0.94),
                  borderRadius: BorderRadius.circular(20),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF3E2723).withValues(alpha: 0.30),
                      blurRadius: 24,
                      offset: const Offset(0, 10),
                    ),
                  ],
                ),
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RasaBhojanCrest(size: 36, lightBackdrop: true),
                    SizedBox(width: 10),
                    RasaBhojanWordmark(fontSize: 20, lightBackdrop: true),
                  ],
                ),
              )
                  .animate()
                  .fadeIn(duration: 380.ms)
                  .scale(begin: const Offset(0.88, 0.88), curve: Curves.easeOutBack),
              const SizedBox(height: 14),
              Text(
                '${widget.greeting},',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 27,
                  fontWeight: FontWeight.w800,
                  letterSpacing: -0.5,
                  color: Colors.white,
                ),
              ).animate().fadeIn(delay: 120.ms, duration: 380.ms),
              const SizedBox(height: 4),
              Text(
                'POS • Kitchen Sync • Floor Tables',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: Colors.white.withValues(alpha: 0.88),
                  letterSpacing: 0.3,
                ),
              ).animate().fadeIn(delay: 200.ms, duration: 380.ms),
            ],
          ),
        ],
      ),
    );
  }
}

class _MobileAromaWavePainter extends CustomPainter {
  const _MobileAromaWavePainter(this.progress);
  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final t = progress * 2 * pi;
    for (int i = 0; i < 2; i++) {
      final path = Path();
      final base = size.height * (0.48 + i * 0.22);
      for (double x = -16; x <= size.width + 16; x += 18) {
        final y = base + sin(x * 0.018 + t + i * 1.4) * 14;
        if (x == -16) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = i == 0 ? 2.0 : 1.4
          ..color = Colors.white.withValues(alpha: i == 0 ? 0.28 : 0.18),
      );
    }
  }

  @override
  bool shouldRepaint(_MobileAromaWavePainter old) => old.progress != progress;
}
