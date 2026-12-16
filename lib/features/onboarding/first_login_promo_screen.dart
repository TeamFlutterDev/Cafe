import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:cafe/core/widgets/money_text.dart';

/// 15-second (6 × 2.5s) Light-UI product promo shown once after the very first
/// Admin login on a freshly created local restaurant DB (and replayable anytime
/// from the workspace setup guide).
class FirstLoginPromoOverlay extends StatefulWidget {
  const FirstLoginPromoOverlay({
    super.key,
    required this.onFinish,
    this.enableAudio = true,
  });

  final VoidCallback onFinish;
  final bool enableAudio;

  @override
  State<FirstLoginPromoOverlay> createState() => _FirstLoginPromoOverlayState();
}

class _FirstLoginPromoOverlayState extends State<FirstLoginPromoOverlay>
    with TickerProviderStateMixin {
  static const _totalMs = 15000;
  static const _sceneCount = 6;
  static const _sceneMs = 2500;
  static const _sceneLabels = [
    '1. Reveal',
    '2. POS Terminal',
    '3. Tables & KOT',
    '4. Kitchen Monitor',
    '5. Reports & Print',
    '6. End Card',
  ];

  Timer? _ticker;
  int _elapsedMs = 0;
  int _activeScene = 0;
  bool _paused = false;
  bool _soundOn = true;
  AudioPlayer? _bellPlayer;
  late final AnimationController _sceneAnimCtrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: _sceneMs),
  );

  @override
  void initState() {
    super.initState();
    _sceneAnimCtrl.forward();
    _startTicker();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _sceneAnimCtrl.dispose();
    final player = _bellPlayer;
    _bellPlayer = null;
    if (player != null) {
      unawaited(player.dispose().catchError((Object _) {}));
    }
    super.dispose();
  }

  void _startTicker() {
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
      if (_paused || !mounted) return;
      final nextElapsed = _elapsedMs + 100;
      if (nextElapsed >= _totalMs) {
        _ticker?.cancel();
        widget.onFinish();
        return;
      }
      final nextScene = (nextElapsed ~/ _sceneMs).clamp(0, _sceneCount - 1);
      final sceneChanged = nextScene != _activeScene;
      setState(() {
        _elapsedMs = nextElapsed;
        _activeScene = nextScene;
      });
      if (sceneChanged) {
        _sceneAnimCtrl.forward(from: 0);
        if (nextScene == 3) unawaited(_playDingDong());
      }
    });
  }

  Future<void> _playDingDong({bool force = false}) async {
    if (!widget.enableAudio || (!_soundOn && !force)) return;
    try {
      final player = _bellPlayer ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource('sounds/ding_dong.wav'));
    } catch (_) {
      // Headless tests / hosts without an audio backend ignore gracefully.
    }
  }

  void _selectScene(int idx) {
    final target = idx.clamp(0, _sceneCount - 1);
    setState(() {
      _activeScene = target;
      _elapsedMs = target * _sceneMs;
    });
    _sceneAnimCtrl.forward(from: 0);
    if (target == 3) unawaited(_playDingDong());
  }

  void _replay() {
    setState(() {
      _paused = false;
      _elapsedMs = 0;
      _activeScene = 0;
    });
    _sceneAnimCtrl.forward(from: 0);
    _startTicker();
  }

  @override
  Widget build(BuildContext context) {
    final secsLeft = ((_totalMs - _elapsedMs) / 1000).ceil().clamp(0, 15);
    final progress = (_elapsedMs / _totalMs).clamp(0.0, 1.0);
    final isWide = MediaQuery.sizeOf(context).width >= 820;

    return Material(
      color: const Color(0xFFF7F5F2),
      child: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Padding(
              padding: EdgeInsets.all(isWide ? 20 : 10),
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: const Color(0xFFE0D5C8), width: 1.5),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1C1917).withValues(alpha: 0.14),
                      blurRadius: 40,
                      offset: const Offset(0, 18),
                    ),
                  ],
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    LinearProgressIndicator(
                      value: progress,
                      minHeight: 5,
                      backgroundColor: const Color(0xFFF1EDE8),
                      valueColor: const AlwaysStoppedAnimation(Color(0xFFEA580C)),
                    ),
                    _buildTopBar(context, secsLeft, isWide),
                    Expanded(
                      child: CustomPaint(
                        painter: const _WhiteGridPainter(),
                        child: Padding(
                          padding: EdgeInsets.symmetric(
                            horizontal: isWide ? 28 : 14,
                            vertical: isWide ? 20 : 12,
                          ),
                          child: AnimatedBuilder(
                            animation: _sceneAnimCtrl,
                            builder: (context, _) => _buildSceneBody(
                              isWide: isWide,
                              t: _sceneAnimCtrl.value,
                            ),
                          ),
                        ),
                      ),
                    ),
                    _buildFooter(context),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildTopBar(BuildContext context, int secsLeft, bool isWide) {
    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: isWide ? 20 : 12,
        vertical: 10,
      ),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(bottom: BorderSide(color: Color(0xFFE8E2DA))),
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 8,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF8F00), Color(0xFFEA580C)],
                  ),
                ),
                alignment: Alignment.center,
                child: const Icon(
                  Icons.restaurant_rounded,
                  color: Colors.white,
                  size: 18,
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'RasaBhojan POS · Feature Highlights',
                    style: GoogleFonts.outfit(
                      fontWeight: FontWeight.w800,
                      fontSize: 14,
                      color: const Color(0xFF1C1917),
                    ),
                  ),
                  Text(
                    '15s Quick Tour · ${secsLeft}s left',
                    style: GoogleFonts.outfit(
                      fontSize: 11.5,
                      color: const Color(0xFF78716C),
                    ),
                  ),
                ],
              ),
            ],
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              OutlinedButton.icon(
                onPressed: () {
                  setState(() => _soundOn = !_soundOn);
                  if (_soundOn) unawaited(_playDingDong(force: true));
                },
                icon: Icon(
                  _soundOn
                      ? Icons.notifications_active_outlined
                      : Icons.notifications_off_outlined,
                  size: 16,
                ),
                label: Text(_soundOn ? 'Ding-Dong: ON' : 'Ding-Dong: OFF'),
              ),
              OutlinedButton.icon(
                onPressed: () => unawaited(_playDingDong(force: true)),
                icon: const Icon(Icons.volume_up_rounded, size: 16),
                label: const Text('Test Ding-Dong'),
              ),
              OutlinedButton.icon(
                onPressed: () => setState(() => _paused = !_paused),
                icon: Icon(
                  _paused ? Icons.play_arrow_rounded : Icons.pause_rounded,
                  size: 16,
                ),
                label: Text(_paused ? 'Resume' : 'Pause'),
              ),
              OutlinedButton.icon(
                onPressed: _replay,
                icon: const Icon(Icons.replay_rounded, size: 16),
                label: const Text('Replay'),
              ),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                ),
                onPressed: widget.onFinish,
                child: const Text('Skip Promo → Setup Guide'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      decoration: const BoxDecoration(
        color: Colors.white,
        border: Border(top: BorderSide(color: Color(0xFFE8E2DA))),
      ),
      child: Row(
        children: [
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < _sceneLabels.length; i++) ...[
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(_sceneLabels[i]),
                        selected: _activeScene == i,
                        onSelected: (_) => _selectScene(i),
                        selectedColor: const Color(0xFFFFF1E8),
                        labelStyle: TextStyle(
                          fontSize: 11.5,
                          fontWeight: FontWeight.w700,
                          color: _activeScene == i
                              ? const Color(0xFFEA580C)
                              : const Color(0xFF57534E),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          TextButton(
            onPressed: widget.onFinish,
            child: const Text('Skip Tour →'),
          ),
        ],
      ),
    );
  }

  Widget _buildSceneBody({required bool isWide, required double t}) {
    switch (_activeScene) {
      case 0:
        return _splitLayout(
          isWide: isWide,
          textFirst: false,
          badge: 'INTRODUCING RASABHOJAN v2',
          title: 'One Cafe POS.\nEvery Counter. Zero Lag.',
          lines: const [
            'Windows counter PC + Waiter phones synced on Local LAN',
            'Fast 80mm thermal print, Floor Covers & Kitchen Ding-Dong',
            'Runs 100% on your Local MySQL — never stops offline',
          ],
          devices: _buildRevealDevices(isWide, t),
        );
      case 1:
        return _splitLayout(
          isWide: isWide,
          textFirst: true,
          badge: '01 · POS TERMINAL',
          title: 'Tap, Settle & Print Bills in 3 Seconds',
          lines: const [
            'Morning / Afternoon / Dinner item timing filters',
            'Tap Settle & Print for instant 80mm bill out on PC & Mobile',
            'Works seamlessly offline with automatic outbox sync',
          ],
          devices: _buildPosPrintDevices(isWide, t),
        );
      case 2:
        return _splitLayout(
          isWide: isWide,
          textFirst: false,
          badge: '02 · TABLES & COVERS',
          title: 'Smart Table Floor & Split Covers',
          lines: const [
            'Live Free, Occupied & Bill Printed seat status across tables',
            'Tap any table to open Cover dialog, add items & Send KOT',
            'Edit sent items anytime — auto-sends Cancel KOT slip',
          ],
          devices: _buildTableDialogDevices(isWide, t),
        );
      case 3:
        return _splitLayout(
          isWide: isWide,
          textFirst: true,
          badge: '03 · KITCHEN MONITOR',
          title: 'Instant KOT Tickets & Real Ding-Dong Bell',
          lines: const [
            'Live Pending, Preparing & Ready lanes in Light UI',
            'Red Cancel alert cards highlight voided items immediately',
            'Plays ding_dong.wav bell alert until chef marks Seen',
          ],
          devices: _buildKitchenDevices(isWide, t),
        );
      case 4:
        return _splitLayout(
          isWide: isWide,
          textFirst: false,
          badge: '04 · REPORTS & PRINT',
          title: 'Live Waiter & Table Sales Reports',
          lines: const [
            'Column-by-column Waiter, Covers & Net Sales breakdown',
            '1-click A4/A5 PDF print & formatted Excel (.xlsx) export',
            'Device-wise bill series (D1/P1) prevent offline collisions',
          ],
          devices: _buildReportsDevices(isWide, t),
        );
      default:
        return Center(
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Container(
                width: 66,
                height: 66,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(20),
                  gradient: const LinearGradient(
                    colors: [Color(0xFFFF8F00), Color(0xFFEA580C)],
                  ),
                ),
                child: const Icon(
                  Icons.rocket_launch_rounded,
                  color: Colors.white,
                  size: 32,
                ),
              ),
              const SizedBox(height: 16),
              Text(
                'Ready to Launch Your Cafe',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: isWide ? 32 : 24,
                  fontWeight: FontWeight.w800,
                  color: const Color(0xFF1C1917),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Next: add your Company Details & Menu Items in 3 minutes.',
                textAlign: TextAlign.center,
                style: GoogleFonts.outfit(
                  fontSize: 15,
                  color: const Color(0xFF57534E),
                ),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFFEA580C),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 24,
                    vertical: 14,
                  ),
                ),
                onPressed: widget.onFinish,
                icon: const Icon(Icons.arrow_forward_rounded),
                label: const Text('Start Guided Setup →'),
              ),
            ],
          ),
        );
    }
  }

  Widget _splitLayout({
    required bool isWide,
    required bool textFirst,
    required String badge,
    required String title,
    required List<String> lines,
    required Widget devices,
  }) {
    final textCol = Column(
      mainAxisAlignment: MainAxisAlignment.center,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
          decoration: BoxDecoration(
            color: const Color(0xFFFFF1E8),
            borderRadius: BorderRadius.circular(999),
            border: Border.all(color: const Color(0xFFFDBA74)),
          ),
          child: Text(
            badge,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              color: Color(0xFFEA580C),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Text(
          title,
          style: GoogleFonts.outfit(
            fontSize: isWide ? 28 : 20,
            fontWeight: FontWeight.w800,
            height: 1.15,
            color: const Color(0xFF1C1917),
          ),
        ),
        const SizedBox(height: 12),
        for (final line in lines) ...[
          Container(
            width: double.infinity,
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.92),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: const Color(0xFFE8E2DA)),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.check_circle_rounded,
                  size: 16,
                  color: Color(0xFF15803D),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    line,
                    style: const TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: Color(0xFF44403C),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    );

    if (!isWide) {
      return SingleChildScrollView(
        child: Column(
          children: [textCol, const SizedBox(height: 14), devices],
        ),
      );
    }

    return Row(
      children: [
        if (textFirst) ...[
          Expanded(flex: 5, child: textCol),
          const SizedBox(width: 24),
          Expanded(flex: 6, child: Center(child: devices)),
        ] else ...[
          Expanded(flex: 6, child: Center(child: devices)),
          const SizedBox(width: 24),
          Expanded(flex: 5, child: textCol),
        ],
      ],
    );
  }

  Widget _buildRevealDevices(bool isWide, double t) {
    final modules = const [
      ('Quick Bill', '3-sec 80mm Print', Color(0xFFEA580C)),
      ('Tables & Covers', 'Split & Edit KOT', Color(0xFF4F46E5)),
      ('KDS + Bell', 'Ding-Dong Alerts', Color(0xFFD97706)),
      ('Reports', 'Excel & A4 PDF', Color(0xFF15803D)),
    ];
    return _LightDeviceFrame(
      title: 'RasaBhojan Command Hub · LAN Sync Ready',
      showDesktop: isWide,
      child: Column(
        children: [
          Expanded(
            child: GridView.count(
              crossAxisCount: 2,
              mainAxisSpacing: 8,
              crossAxisSpacing: 8,
              childAspectRatio: isWide ? 2.1 : 1.55,
              children: [
                for (var i = 0; i < modules.length; i++)
                  AnimatedOpacity(
                    opacity: t > i * 0.14 ? 1 : 0.15,
                    duration: const Duration(milliseconds: 220),
                    child: Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(color: const Color(0xFFE8E2DA)),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            modules[i].$1,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w800,
                              color: modules[i].$3,
                            ),
                          ),
                          Text(
                            modules[i].$2,
                            style: const TextStyle(
                              fontSize: 10.5,
                              color: Color(0xFF78716C),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFDCFCE7),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF86EFAC)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Expanded(
                  child: Text(
                    'Counter D1 ↔ MySQL ↔ Mobile P1',
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF15803D),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Text(
                  '${((t * 100) % 100).round()}% Sync',
                  style: const TextStyle(
                    fontSize: 10,
                    fontWeight: FontWeight.w800,
                    color: Color(0xFF15803D),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPosPrintDevices(bool isWide, double t) {
    final clicked = t > 0.15;
    final billOut = ((t - 0.20) / 0.35).clamp(0.0, 1.0);
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _LightDeviceFrame(
          title: 'POS Terminal · Quick Bill',
          showDesktop: isWide,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _MiniRow(left: '2x Masala Dosa', right: '₹220'),
              const _MiniRow(left: '2x Filter Coffee', right: '₹90'),
              const _MiniRow(left: 'CGST + SGST (5%)', right: '₹15.50'),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  gradient: LinearGradient(
                    colors: clicked
                        ? [const Color(0xFF15803D), const Color(0xFF16A34A)]
                        : [const Color(0xFFFF8F00), const Color(0xFFEA580C)],
                  ),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    MoneyText(
                      clicked ? 'Printed Bill ✓  ₹326' : 'Settle & Print  ₹326',
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        // External 80mm thermal printer mouth with paper bill sliding out
        Container(
          width: 170,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
          decoration: const BoxDecoration(
            color: Color(0xFF1E293B),
            borderRadius: BorderRadius.vertical(bottom: Radius.circular(8)),
          ),
          child: const Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '80mm THERMAL',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 9,
                  fontWeight: FontWeight.w800,
                ),
              ),
              Icon(Icons.circle, color: Color(0xFF22C55E), size: 7),
            ],
          ),
        ),
        ClipRect(
          child: Align(
            alignment: Alignment.topCenter,
            heightFactor: billOut,
            child: Container(
              width: 146,
              padding: const EdgeInsets.all(7),
              decoration: BoxDecoration(
                color: Colors.white,
                border: Border.all(color: const Color(0xFFD6D3D1)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 10,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Column(
                children: [
                  Text(
                    'RASABHOJAN #D1-104',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.w800),
                  ),
                  SizedBox(height: 2),
                  _MiniRow(left: 'Masala Dosa x2', right: '220'),
                  _MiniRow(left: 'Coffee x2', right: '90'),
                  _MiniRow(left: 'PAID ✓', right: '₹326'),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildTableDialogDevices(bool isWide, double t) {
    final dialogOpen = t > 0.22;
    final kotSent = t > 0.72;
    return _LightDeviceFrame(
      title: 'Tables & KOT · Floor',
      showDesktop: isWide,
      child: Stack(
        children: [
          GridView.count(
            crossAxisCount: 3,
            mainAxisSpacing: 6,
            crossAxisSpacing: 6,
            children: [
              _MiniTableTile(code: 'T1', status: 'Free', color: const Color(0xFF15803D)),
              _MiniTableTile(
                code: 'T2',
                status: 'Cover 1&2',
                color: const Color(0xFFDC2626),
                highlighted: t > 0.08 && !dialogOpen,
              ),
              _MiniTableTile(code: 'T3', status: 'Printed', color: const Color(0xFFD97706)),
              _MiniTableTile(code: 'T4', status: 'Free', color: const Color(0xFF15803D)),
              _MiniTableTile(code: 'T5', status: '₹290', color: const Color(0xFFDC2626)),
              _MiniTableTile(code: 'T6', status: 'Free', color: const Color(0xFF15803D)),
            ],
          ),
          if (dialogOpen)
            Container(
              color: Colors.black.withValues(alpha: 0.28),
              alignment: Alignment.center,
              child: Container(
                margin: const EdgeInsets.all(10),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFFDBA74), width: 1.5),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const _MiniRow(left: 'Table T2 · Cover 1', right: '₹575'),
                    const Divider(height: 10),
                    const _MiniRow(left: '+1 Masala Dosa', right: 'Added ✓'),
                    const _MiniRow(left: '+1 Filter Coffee', right: 'Added ✓'),
                    const SizedBox(height: 8),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(8),
                        color: kotSent
                            ? const Color(0xFF15803D)
                            : const Color(0xFFEA580C),
                      ),
                      alignment: Alignment.center,
                      child: Text(
                        kotSent ? 'KOT Sent to Kitchen ✓' : 'Send KOT →',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildKitchenDevices(bool isWide, double t) {
    return _LightDeviceFrame(
      title: 'Kitchen Monitor · Ding-Dong 🔔',
      showDesktop: isWide,
      child: const Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _KdsTicketCard(
            title: 'K-0014 · Table T2',
            items: '2x Noodles, 1x Filter Coffee',
            color: Color(0xFFEA580C),
            badge: 'NEW BELL 🔔',
          ),
          SizedBox(height: 6),
          _KdsTicketCard(
            title: 'CANCEL K-0012 · T1',
            items: '1x Cold Coffee Cancelled',
            color: Color(0xFFDC2626),
            badge: 'VOID ALERT',
          ),
          SizedBox(height: 6),
          _KdsTicketCard(
            title: 'K-0011 · Table T3 Ready',
            items: '2x Masala Dosa · Ready to serve',
            color: Color(0xFF15803D),
            badge: 'READY ✓',
          ),
        ],
      ),
    );
  }

  Widget _buildReportsDevices(bool isWide, double t) {
    final fill = (t / 0.55).clamp(0.0, 1.0);
    final salesVal = (28450 * fill).round();
    final billsVal = (94 * fill).round();
    return _LightDeviceFrame(
      title: 'Sales Reports · Waiter & Table Breakdown',
      showDesktop: isWide,
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: _MiniStat(label: 'Net Sales', value: '₹$salesVal'),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _MiniStat(label: 'Bills', value: '$billsVal bills'),
              ),
            ],
          ),
          const SizedBox(height: 8),
          _ProgressReportRow(name: 'Rajesh (W1)', amount: 14200, ratio: 0.86 * fill),
          const SizedBox(height: 6),
          _ProgressReportRow(name: 'Ananya (W2)', amount: 9850, ratio: 0.62 * fill),
          const SizedBox(height: 6),
          _ProgressReportRow(name: 'Counter Direct', amount: 4400, ratio: 0.30 * fill),
        ],
      ),
    );
  }
}

class _WhiteGridPainter extends CustomPainter {
  const _WhiteGridPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final bg = Paint()..color = Colors.white;
    canvas.drawRect(Offset.zero & size, bg);
    final line = Paint()
      ..color = const Color(0xFFD6C7B6).withValues(alpha: 0.45)
      ..strokeWidth = 1;
    const step = 34.0;
    for (double x = 0; x <= size.width; x += step) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), line);
    }
    for (double y = 0; y <= size.height; y += step) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), line);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _LightDeviceFrame extends StatelessWidget {
  const _LightDeviceFrame({
    required this.title,
    required this.showDesktop,
    required this.child,
  });

  final String title;
  final bool showDesktop;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: showDesktop ? 420 : 280,
      height: showDesktop ? 255 : 230,
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: const Color(0xFF1F2937),
        borderRadius: BorderRadius.circular(showDesktop ? 16 : 24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1C1917).withValues(alpha: 0.25),
            blurRadius: 28,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Container(
        decoration: BoxDecoration(
          color: const Color(0xFFF7F5F2),
          borderRadius: BorderRadius.circular(showDesktop ? 11 : 18),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: const BoxDecoration(
                color: Colors.white,
                border: Border(bottom: BorderSide(color: Color(0xFFE8E2DA))),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      title,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 10.5,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFF1C1917),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: Padding(padding: const EdgeInsets.all(9), child: child),
            ),
          ],
        ),
      ),
    );
  }
}

class _MiniRow extends StatelessWidget {
  const _MiniRow({required this.left, required this.right});
  final String left;
  final String right;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(
            child: MoneyText(
              left,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 9.8,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1C1917),
              ),
            ),
          ),
          const SizedBox(width: 6),
          MoneyText(
            right,
            style: const TextStyle(
              fontSize: 9.8,
              fontWeight: FontWeight.w800,
              color: Color(0xFFEA580C),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniTableTile extends StatelessWidget {
  const _MiniTableTile({
    required this.code,
    required this.status,
    required this.color,
    this.highlighted = false,
  });

  final String code;
  final String status;
  final Color color;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlighted ? const Color(0xFFEA580C) : color.withValues(alpha: 0.35),
          width: highlighted ? 2 : 1,
        ),
      ),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            code,
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w800),
          ),
          MoneyText(
            status,
            style: TextStyle(
              fontSize: 9.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _KdsTicketCard extends StatelessWidget {
  const _KdsTicketCard({
    required this.title,
    required this.items,
    required this.color,
    required this.badge,
  });

  final String title;
  final String items;
  final Color color;
  final String badge;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.09),
        borderRadius: BorderRadius.circular(8),
        border: Border(left: BorderSide(color: color, width: 4)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: color,
                  ),
                ),
                Text(
                  items,
                  style: const TextStyle(
                    fontSize: 10,
                    color: Color(0xFF57534E),
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badge,
              style: TextStyle(
                fontSize: 9,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _MiniStat extends StatelessWidget {
  const _MiniStat({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE8E2DA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 9.5, color: Color(0xFF78716C)),
          ),
          MoneyText(
            value,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w800,
              color: Color(0xFFEA580C),
            ),
          ),
        ],
      ),
    );
  }
}

class _ProgressReportRow extends StatelessWidget {
  const _ProgressReportRow({
    required this.name,
    required this.amount,
    required this.ratio,
  });

  final String name;
  final int amount;
  final double ratio;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0xFFE8E2DA)),
      ),
      child: Column(
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                name,
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
              MoneyText(
                '₹${(amount * (ratio / 0.86).clamp(0.0, 1.0)).round()}',
                style: const TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w800,
                  color: Color(0xFFEA580C),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          LinearProgressIndicator(
            value: ratio.clamp(0.0, 1.0),
            minHeight: 5,
            borderRadius: BorderRadius.circular(999),
            backgroundColor: const Color(0xFFE8E2DA),
            valueColor: const AlwaysStoppedAnimation(Color(0xFF15803D)),
          ),
        ],
      ),
    );
  }
}
