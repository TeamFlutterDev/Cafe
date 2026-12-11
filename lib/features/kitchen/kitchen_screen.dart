import 'dart:async';
import 'dart:math' as math;
import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../core/backend/backend.dart';
import '../../core/services/device_settings_service.dart';
import '../../core/utils/api_helper.dart';
import '../../core/utils/first_letter_caps_formatter.dart';
import '../../core/widgets/shell_menu_button.dart';
import '../../models/models.dart';
import '../../providers/providers.dart';
import 'kitchen_alerts.dart';
import 'widgets/kds_prep_rail.dart';
import 'widgets/kds_style.dart';
import 'widgets/kds_ticket_card.dart';
import '../../core/access/access_guard.dart';

enum _KdsView { grid, board }

/// Chef-grade Kitchen Display System (KDS) for managing KOT queues,
/// aggregated All-Day prep batches, SLA urgency timers, and bump/recall.
class KitchenScreen extends ConsumerStatefulWidget {
  final String companyId;
  const KitchenScreen({super.key, required this.companyId});

  @override
  ConsumerState<KitchenScreen> createState() => _KitchenScreenState();
}

class _KitchenScreenState extends ConsumerState<KitchenScreen> {
  final ValueNotifier<DateTime> _clock = ValueNotifier<DateTime>(DateTime.now());
  final TextEditingController _searchCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();

  Timer? _ticker;
  AudioPlayer? _chimePlayer;
  int _tickCount = 0;

  /// Chime / sound and compact density choices saved on THIS device.
  DeviceSettings _device = const DeviceSettings();
  bool get _compact => _device.kitchenCompactMode;
  int get _targetCols => _device.kitchenCompactColumns;
  int get _itemCap => _device.kitchenCompactItemCap;

  final Set<String> _expandedKots = {};

  /// Minutes after which a waiting ticket turns red (company setting).
  int _lateMinutes = 15;

  /// Tickets that arrived while this screen was open and haven't been
  /// acknowledged yet (the chime repeats for these when that setting is on).
  final Set<String> _ringing = {};
  final Set<String> _seenLocally = {};
  DateTime? _lastRepeat;
  bool _sortUrgentFirst = true;
  bool _showPrepRail = true;
  bool _mobileSearchOpen = false;
  bool _mobilePrepExpanded = false;
  _KdsView _view = _KdsView.grid;
  String _filter = KotStatus.pending; // pending | in_progress | done | urgent | all
  String _searchQuery = '';
  String? _highlightedDish;

  final Set<String> _bumpedIds = {};
  final List<KotMaster> _bumpedHistory = [];
  Set<String>? _knownKotIds;
  final Set<String> _busyKots = {};
  final Set<String> _busyItems = {};

  @override
  void initState() {
    super.initState();
    // Orders may have arrived while this screen was closed.
    // Deferred: providers can't be invalidated while the tree is building.
    Future.microtask(() {
      if (mounted) ref.invalidate(activeKotsProvider(widget.companyId));
    });
    unawaited(_loadDevice());
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted) return;
      _clock.value = DateTime.now();
      _tickCount++;
      if (_tickCount % 20 == 0) {
        ref.invalidate(activeKotsProvider(widget.companyId));
        // Pick up sound changes made in Settings meanwhile.
        unawaited(_loadDevice());
      }
      _repeatChimeIfUnseen();
    });
  }

  Future<void> _loadDevice() async {
    try {
      final d = await DeviceSettingsService.load();
      final changed =
          d.kitchenChimeEnabled != _device.kitchenChimeEnabled ||
          d.kitchenChimeSound != _device.kitchenChimeSound ||
          d.kitchenCancelSound != _device.kitchenCancelSound ||
          d.repeatChimeUntilSeen != _device.repeatChimeUntilSeen ||
          d.kitchenCompactMode != _device.kitchenCompactMode ||
          d.kitchenCompactColumns != _device.kitchenCompactColumns ||
          d.kitchenCompactItemCap != _device.kitchenCompactItemCap;
      if (mounted && changed) setState(() => _device = d);
    } catch (e) {
      // Keep the defaults if local settings can't be read.
      debugPrint('Kitchen device settings unavailable: $e');
    }
  }

  void _updateDevice(DeviceSettings next) {
    setState(() => _device = next);
    unawaited(
      DeviceSettingsService.save(next).catchError((Object e) {
        debugPrint('Kitchen device settings save failed: $e');
      }),
    );
  }

  void _toggleChime() {
    _updateDevice(
      _device.copyWith(kitchenChimeEnabled: !_device.kitchenChimeEnabled),
    );
  }

  /// The kitchen has acknowledged this ticket: stop its repeating chime here
  /// and (best effort) on every other kitchen screen.
  void _markSeen(KotMaster kot) {
    _seenLocally.add(kot.id);
    _ringing.remove(kot.id);
    if (kot.seenAt == null) {
      unawaited(Backend.markKotSeen(kot.id).catchError((Object _) {}));
    }
  }

  void _repeatChimeIfUnseen() {
    if (_ringing.isEmpty) return;
    final active = _activeFloorKots(
      ref.read(activeKotsProvider(widget.companyId)).value ?? const [],
    );
    final ringing = stillRinging(_ringing, active, seenLocally: _seenLocally);
    _ringing
      ..clear()
      ..addAll(ringing);
    final now = DateTime.now();
    if (ringing.isEmpty ||
        !_device.repeatChimeUntilSeen ||
        !_device.kitchenChimeEnabled ||
        !repeatChimeDue(_lastRepeat, now)) {
      return;
    }
    _lastRepeat = now;
    final anyCancel = active.any((k) => ringing.contains(k.id) && k.isCancel);
    unawaited(_playSound(alertSoundAsset(_device, isCancel: anyCancel)));
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _chimePlayer?.dispose();
    _clock.dispose();
    _searchCtrl.dispose();
    _searchFocus.dispose();
    super.dispose();
  }

  void _handleIncomingKots(List<KotMaster> kots) {
    final ids = kots.map((k) => k.id).toSet();
    final previous = _knownKotIds;
    _knownKotIds = ids;
    if (previous == null) return;

    final added = kots.where((k) => !previous.contains(k.id)).toList();
    final arrivals = classifyArrivals(added);
    if (arrivals.isEmpty || !_device.kitchenChimeEnabled || !mounted) return;

    // A CANCEL slip gets the (different) cancel alert so it isn't missed.
    unawaited(
      _playSound(
        alertSoundAsset(_device, isCancel: arrivals.cancels.isNotEmpty),
      ),
    );
    _lastRepeat = DateTime.now();
    _ringing.addAll(added.map((k) => k.id));

    if (arrivals.cancels.isNotEmpty) {
      final c = arrivals.cancels.first;
      final where = (c.tableName ?? '').isEmpty ? '' : ' · Table ${c.tableName}';
      AppFeedback.warn(
        context,
        'CANCEL ${c.kotNumber}$where — stop making these items',
      );
    }
    if (arrivals.orders.isNotEmpty) {
      AppFeedback.success(
        context,
        arrivals.orders.length == 1
            ? 'New order ${arrivals.orders.first.kotNumber} fired to kitchen!'
            : '${arrivals.orders.length} new orders fired to kitchen!',
      );
    }
  }

  Future<void> _playSound(String asset) async {
    try {
      final player = _chimePlayer ??= AudioPlayer();
      await player.stop();
      await player.play(AssetSource(asset));
    } catch (e) {
      // A missing sound must not block the new-order message.
      debugPrint('Kitchen sound failed: $e');
    }
  }

  Future<void> _advanceKot(KotMaster kot, String newStatus) async {
    if (_busyKots.contains(kot.id)) return;
    setState(() => _busyKots.add(kot.id));
    try {
      if (!await ensureAccess(context, 'kit.status') || !mounted) return;
      _markSeen(kot);
      final futures = <Future<void>>[
        Backend.updateKotStatus(kot.id, newStatus),
      ];
      if (newStatus == KotStatus.inProgress) {
        for (final item in kot.items) {
          if (item.status == KotItemStatus.pending) {
            futures.add(Backend.updateKotItemStatus(item.id, KotItemStatus.inProgress));
          }
        }
      } else if (newStatus == KotStatus.done) {
        for (final item in kot.items) {
          if (item.status != KotItemStatus.done &&
              item.status != KotItemStatus.voided) {
            futures.add(Backend.updateKotItemStatus(item.id, KotItemStatus.done));
          }
        }
      }
      await Future.wait(futures).timeout(const Duration(seconds: 20));
      ref.invalidate(activeKotsProvider(widget.companyId));
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) setState(() => _busyKots.remove(kot.id));
    }
  }

  Future<void> _stepBackKot(KotMaster kot) async {
    if (_busyKots.contains(kot.id)) return;
    setState(() => _busyKots.add(kot.id));
    final targetStatus = kot.status == KotStatus.done
        ? KotStatus.inProgress
        : KotStatus.pending;
    try {
      if (!await ensureAccess(context, 'kit.status') || !mounted) return;
      final futures = <Future<void>>[
        Backend.updateKotStatus(kot.id, targetStatus),
      ];
      for (final item in kot.items) {
        if (kot.status == KotStatus.done && item.status == KotItemStatus.done) {
          futures.add(Backend.updateKotItemStatus(item.id, KotItemStatus.inProgress));
        } else if (kot.status == KotStatus.inProgress &&
            item.status == KotItemStatus.inProgress) {
          futures.add(Backend.updateKotItemStatus(item.id, KotItemStatus.pending));
        }
      }
      await Future.wait(futures).timeout(const Duration(seconds: 20));
      ref.invalidate(activeKotsProvider(widget.companyId));
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) setState(() => _busyKots.remove(kot.id));
    }
  }

  Future<void> _cycleItem(KotMaster kot, KotItem item) async {
    if (_busyItems.contains(item.id) || _busyKots.contains(kot.id)) return;
    setState(() => _busyItems.add(item.id));
    try {
      if (!await ensureAccess(context, 'kit.status') || !mounted) return;
      _markSeen(kot);
      final nextItemStatus = switch (item.status) {
        KotItemStatus.pending => KotItemStatus.inProgress,
        KotItemStatus.inProgress => KotItemStatus.done,
        KotItemStatus.done => KotItemStatus.pending,
        _ => null,
      };
      if (nextItemStatus == null) return;

      final futures = <Future<void>>[
        Backend.updateKotItemStatus(item.id, nextItemStatus),
      ];
      if (nextItemStatus == KotItemStatus.inProgress &&
          kot.status == KotStatus.pending) {
        futures.add(Backend.updateKotStatus(kot.id, KotStatus.inProgress));
      }
      await Future.wait(futures).timeout(const Duration(seconds: 20));
      ref.invalidate(activeKotsProvider(widget.companyId));
    } catch (e) {
      if (mounted) AppFeedback.toastError(context, e);
    } finally {
      if (mounted) setState(() => _busyItems.remove(item.id));
    }
  }

  void _bumpKot(KotMaster kot) {
    _markSeen(kot);
    setState(() {
      _bumpedIds.add(kot.id);
      _bumpedHistory.removeWhere((k) => k.id == kot.id);
      _bumpedHistory.add(kot);
    });
    AppFeedback.success(
      context,
      '${kot.kotNumber} bumped off pass (tap Recall to undo)',
    );
  }

  void _recallLastBumped() {
    if (_bumpedHistory.isEmpty) {
      AppFeedback.warn(context, 'No bumped tickets to recall');
      return;
    }
    final kot = _bumpedHistory.removeLast();
    setState(() => _bumpedIds.remove(kot.id));
    AppFeedback.success(context, 'Recalled ${kot.kotNumber} to Ready');
  }

  List<KotMaster> _activeFloorKots(List<KotMaster> raw) {
    return raw
        .where((k) => k.status != KotStatus.cancelled && !_bumpedIds.contains(k.id))
        .toList();
  }

  List<KotMaster> _filterAndSort(List<KotMaster> active, DateTime now) {
    final q = _searchQuery.trim().toLowerCase();
    final filtered = active.where((k) {
      if (_filter == 'urgent') {
        if (computeSlaTier(k, now, lateMinutes: _lateMinutes) != SlaTier.urgent) {
          return false;
        }
      } else if (_filter != 'all' && k.status != _filter) {
        return false;
      }

      if (q.isNotEmpty) {
        final itemHay = k.items
            .map((i) => '${i.itemNameSnapshot} ${i.notes ?? ''}')
            .join(' ');
        final hay =
            '${k.kotNumber} ${k.tableName ?? 'takeaway'} $itemHay'.toLowerCase();
        if (!hay.contains(q)) return false;
      }
      return true;
    }).toList();

    filtered.sort((a, b) {
      final ta = a.createdAt ?? DateTime(0);
      final tb = b.createdAt ?? DateTime(0);
      return _sortUrgentFirst ? ta.compareTo(tb) : tb.compareTo(ta);
    });
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<AsyncValue<List<KotMaster>>>(
      activeKotsProvider(widget.companyId),
      (_, next) {
        if (next.hasValue) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _handleIncomingKots(next.value!);
          });
        }
      },
    );

    final t = KdsTokens.of(context);
    _lateMinutes =
        ref.watch(companySettingsProvider(widget.companyId)).value?.kotLateMinutes ??
        _lateMinutes;
    final kotsAsync = ref.watch(activeKotsProvider(widget.companyId));
    final activeKots = _activeFloorKots(kotsAsync.value ?? const []);
    final prepItems = aggregateActivePrep(activeKots);
    final displayPrepRail = _showPrepRail && prepItems.isNotEmpty;

    return CallbackShortcuts(
      bindings: {
        const SingleActivator(LogicalKeyboardKey.slash): () {
          final ancestor = FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>();
          if (ancestor == null) _searchFocus.requestFocus();
        },
        const SingleActivator(LogicalKeyboardKey.keyR): () {
          final ancestor = FocusManager.instance.primaryFocus?.context
              ?.findAncestorWidgetOfExactType<EditableText>();
          if (ancestor == null) _recallLastBumped();
        },
      },
      child: Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          child: LayoutBuilder(
            builder: (context, constraints) {
              final availWidth = constraints.maxWidth;
              final isMobile = availWidth < 600;
              final isWideRail = availWidth >= 1020;
              final floorWidth =
                  (displayPrepRail && isWideRail) ? availWidth - 268.0 : availWidth;
              final floorPad = _compact ? 12.0 : (isMobile ? 12.0 : 16.0);
              final gridLayout = computeKdsGridLayout(
                contentWidth: floorWidth - floorPad * 2,
                compact: _compact,
                targetCols: _targetCols,
              );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _buildHeader(
                    context,
                    t,
                    activeKots,
                    prepItems.length,
                    availWidth,
                    gridLayout,
                  ),
                  if (_compact && !isMobile)
                    _buildCompactConfigBar(t, availWidth, gridLayout),
                  _buildSubBar(t, activeKots, availWidth),
                  Expanded(
                    child: !displayPrepRail
                        ? _buildFloor(t, kotsAsync, activeKots)
                        : isWideRail
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KdsPrepRail(
                                t: t,
                                items: prepItems,
                                highlightedDish: _highlightedDish,
                                onToggleDish: (d) =>
                                    setState(() => _highlightedDish = d),
                                onClose: () => setState(() {
                                  _showPrepRail = false;
                                  _highlightedDish = null;
                                }),
                                vertical: true,
                              ),
                              Expanded(child: _buildFloor(t, kotsAsync, activeKots)),
                            ],
                          )
                        : isMobile
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildMobilePrepAccordion(t, prepItems),
                              Expanded(child: _buildFloor(t, kotsAsync, activeKots)),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              KdsPrepRail(
                                t: t,
                                items: prepItems,
                                highlightedDish: _highlightedDish,
                                onToggleDish: (d) =>
                                    setState(() => _highlightedDish = d),
                                onClose: () => setState(() {
                                  _showPrepRail = false;
                                  _highlightedDish = null;
                                }),
                                vertical: false,
                              ),
                              Expanded(child: _buildFloor(t, kotsAsync, activeKots)),
                            ],
                          ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(
    BuildContext context,
    KdsTokens t,
    List<KotMaster> activeKots,
    int prepDishCount,
    double availWidth,
    KdsGridLayout gridLayout,
  ) {
    final isMobile = availWidth < 600;
    final compactHeader = availWidth < 680;
    final showTelemetry = availWidth >= 1060;
    final now = _clock.value;

    final urgentCount = activeKots
        .where(
          (k) => computeSlaTier(k, now, lateMinutes: _lateMinutes) == SlaTier.urgent,
        )
        .length;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          color: t.surface,
          border: Border(bottom: BorderSide(color: t.border)),
        ),
        child: Row(
          children: [
            ShellMenuButton(color: t.ink),
            Container(
              width: 32,
              height: 32,
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFFEA580C), Color(0xFFF97316)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(9),
              ),
              child: const Icon(
                Icons.soup_kitchen_rounded,
                color: Colors.white,
                size: 18,
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'Kitchen Pass & KOT Monitor',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: t.heading(16),
                  ),
                  const SizedBox(height: 1),
                  Row(
                    children: [
                      Container(
                        width: 6,
                        height: 6,
                        decoration: BoxDecoration(
                          color: t.ready,
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Flexible(
                        child: Text(
                          '${activeKots.length} Active · $urgentCount Late',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.body(
                            11,
                            weight: FontWeight.w700,
                            color: urgentCount > 0 ? t.urgent : t.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(width: 6),
            _toolButton(
              t,
              icon: Icons.search_rounded,
              active: _mobileSearchOpen || _searchQuery.isNotEmpty,
              tooltip: 'Search KOTs',
              onTap: () => setState(() {
                _mobileSearchOpen = !_mobileSearchOpen;
                if (!_mobileSearchOpen && _searchQuery.isEmpty) {
                  _searchFocus.unfocus();
                }
              }),
            ),
            const SizedBox(width: 5),
            _toolButton(
              t,
              icon: Icons.undo_rounded,
              active: _bumpedHistory.isNotEmpty,
              tooltip: 'Bring back last bumped ticket (R)',
              onTap: _recallLastBumped,
            ),
            const SizedBox(width: 5),
            _toolButton(
              t,
              icon: Icons.tune_rounded,
              active: _compact || !_device.kitchenChimeEnabled,
              tooltip: 'Kitchen controls & refresh',
              onTap: () => _openMobileKdsSettings(context, t, gridLayout),
            ),
          ],
        ),
      );
    }

    final dated = activeKots.where((k) => k.createdAt != null).toList();
    final avgSecs = dated.isEmpty
        ? 0
        : (dated.fold<int>(
                0,
                (s, k) => s + now.difference(k.createdAt!).inSeconds.clamp(0, 86400),
              ) ~/
              dated.length);
    final avgWait =
        '${(avgSecs ~/ 60).toString().padLeft(2, '0')}:${(avgSecs % 60).toString().padLeft(2, '0')}';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: compactHeader ? 12 : 20,
        vertical: 12,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              ShellMenuButton(color: t.ink),
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(
                  gradient: const LinearGradient(
                    colors: [Color(0xFFEA580C), Color(0xFFF97316)],
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.soup_kitchen_rounded, color: Colors.white, size: 22),
              ),
              const SizedBox(width: 12),
              Flexible(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 2,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          'KITCHEN DISPLAY SYSTEM',
                          style: t.body(11.5, weight: FontWeight.w700, color: t.muted)
                              .copyWith(letterSpacing: 0.9),
                        ),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(color: t.ready, shape: BoxShape.circle),
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Live · 20s Sync',
                              style: t.body(11.5, weight: FontWeight.w700, color: t.ready),
                            ),
                          ],
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'Kitchen Pass & KOT Monitor',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.heading(compactHeader ? 19 : 22),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (showTelemetry)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _telemetryChip(t, 'ACTIVE', '${activeKots.length}', t.ink),
                const SizedBox(width: 8),
                _telemetryChip(t, 'AVG WAIT', avgWait, t.brand),
                const SizedBox(width: 8),
                _telemetryChip(
                  t,
                  'OVERDUE 10M+',
                  '$urgentCount',
                  urgentCount > 0 ? t.urgent : t.ready,
                ),
              ],
            ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              if (!compactHeader)
                ValueListenableBuilder<DateTime>(
                  valueListenable: _clock,
                  builder: (_, dt, _) => Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
                    decoration: BoxDecoration(
                      color: t.surface2,
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: t.border),
                    ),
                    child: Text(
                      DateFormat('hh:mm:ss a').format(dt),
                      style: t.mono(12.5, weight: FontWeight.w700),
                    ),
                  ),
                ),
              if (prepDishCount > 0)
                _toolButton(
                  t,
                  icon: _showPrepRail
                      ? Icons.view_sidebar_rounded
                      : Icons.view_sidebar_outlined,
                  label: compactHeader ? null : 'All-Day Prep ($prepDishCount)',
                  active: _showPrepRail,
                  tooltip: _showPrepRail
                      ? 'Hide All-Day Prep panel'
                      : 'Show All-Day Prep panel',
                  onTap: () => setState(() {
                    _showPrepRail = !_showPrepRail;
                    if (!_showPrepRail) _highlightedDish = null;
                  }),
                ),
              _toolButton(
                t,
                icon: _device.kitchenChimeEnabled
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                label: compactHeader
                    ? null
                    : (_device.kitchenChimeEnabled ? 'Chime On' : 'Muted'),
                active: _device.kitchenChimeEnabled,
                tooltip: 'Play sound alert when new KOT arrives',
                onTap: _toggleChime,
              ),
              _toolButton(
                t,
                icon: Icons.grid_view_rounded,
                label: compactHeader
                    ? null
                    : (_compact ? 'Compact (${gridLayout.cols} cols)' : 'Compact'),
                active: _compact,
                tooltip: 'Toggle compact card density',
                onTap: () => _updateDevice(
                  _device.copyWith(kitchenCompactMode: !_compact),
                ),
              ),
              _toolButton(
                t,
                icon: Icons.undo_rounded,
                label: compactHeader
                    ? null
                    : (_bumpedHistory.isEmpty
                        ? 'Recall'
                        : 'Recall (${_bumpedHistory.length})'),
                active: _bumpedHistory.isNotEmpty,
                tooltip: 'Bring back last bumped ticket (R)',
                onTap: _recallLastBumped,
              ),
              _toolButton(
                t,
                icon: Icons.refresh_rounded,
                tooltip: 'Refresh active KOTs',
                onTap: () => ref.invalidate(activeKotsProvider(widget.companyId)),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _telemetryChip(KdsTokens t, String label, String value, Color valColor) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
      decoration: BoxDecoration(
        color: t.surface2,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: t.body(11.5, weight: FontWeight.w700, color: t.muted)
                .copyWith(letterSpacing: 0.4),
          ),
          Text(value, style: t.mono(15, weight: FontWeight.w800, color: valColor)),
        ],
      ),
    );
  }

  Widget _toolButton(
    KdsTokens t, {
    required IconData icon,
    String? label,
    bool active = false,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          height: 36,
          padding: EdgeInsets.symmetric(horizontal: label == null ? 10 : 12),
          decoration: BoxDecoration(
            color: active ? t.brandSoft : t.surface2,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: active ? t.brand : t.border),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: active ? t.brandInk : t.ink),
              if (label != null) ...[
                const SizedBox(width: 6),
                Text(
                  label,
                  style: t.body(
                    12.5,
                    weight: FontWeight.w600,
                    color: active ? t.brandInk : t.ink,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildCompactConfigBar(
    KdsTokens t,
    double availWidth,
    KdsGridLayout gridLayout,
  ) {
    final cols = gridLayout.cols;
    final cardW = gridLayout.cardWidth.round();
    final isClamped = cols < _targetCols;
    final readout = isClamped
        ? 'Card: ${cardW}px (clamped $_targetCols→$cols cols at min 150px)'
        : 'Card width: ~${cardW}px';

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: availWidth < 600 ? 12 : 20,
        vertical: 8,
      ),
      decoration: BoxDecoration(
        color: t.surface2,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              // Columns per row stepper + slider
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'COLUMNS PER ROW',
                      style: t
                          .body(11, weight: FontWeight.w700, color: t.muted)
                          .copyWith(letterSpacing: 0.4),
                    ),
                    const SizedBox(width: 8),
                    _stepButton(
                      t,
                      icon: Icons.remove_rounded,
                      enabled: _targetCols > kKdsMinCompactCols,
                      tooltip: 'Fewer columns',
                      onTap: () => _updateDevice(
                        _device.copyWith(kitchenCompactColumns: _targetCols - 1),
                      ),
                    ),
                    SizedBox(
                      width: 24,
                      child: Text(
                        '$_targetCols',
                        textAlign: TextAlign.center,
                        style: t.mono(13, weight: FontWeight.w800),
                      ),
                    ),
                    _stepButton(
                      t,
                      icon: Icons.add_rounded,
                      enabled: _targetCols < kKdsMaxCompactCols,
                      tooltip: 'More columns',
                      onTap: () => _updateDevice(
                        _device.copyWith(kitchenCompactColumns: _targetCols + 1),
                      ),
                    ),
                    if (availWidth >= 520) ...[
                      const SizedBox(width: 4),
                      SizedBox(
                        width: 112,
                        height: 24,
                        child: SliderTheme(
                          data: SliderTheme.of(context).copyWith(
                            trackHeight: 3,
                            thumbShape: const RoundSliderThumbShape(
                              enabledThumbRadius: 6,
                            ),
                            overlayShape: const RoundSliderOverlayShape(
                              overlayRadius: 12,
                            ),
                          ),
                          child: Slider(
                            min: kKdsMinCompactCols.toDouble(),
                            max: kKdsMaxCompactCols.toDouble(),
                            divisions: kKdsMaxCompactCols - kKdsMinCompactCols,
                            value: _targetCols.toDouble(),
                            activeColor: t.brand,
                            inactiveColor: t.surface3,
                            onChanged: (v) => _updateDevice(
                              _device.copyWith(
                                kitchenCompactColumns: v.round(),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              // Items cap / card selector
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: t.border),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      'ITEMS CAP / CARD',
                      style: t
                          .body(11, weight: FontWeight.w700, color: t.muted)
                          .copyWith(letterSpacing: 0.4),
                    ),
                    const SizedBox(width: 8),
                    for (final (capVal, capLabel) in const [
                      (0, 'All'),
                      (4, '4 + more'),
                      (3, '3 + more'),
                    ]) ...[
                      _capOptionButton(
                        t,
                        label: capLabel,
                        active: _itemCap == capVal,
                        onTap: () => _updateDevice(
                          _device.copyWith(kitchenCompactItemCap: capVal),
                        ),
                      ),
                      if (capVal != 3) const SizedBox(width: 4),
                    ],
                  ],
                ),
              ),
            ],
          ),
          // Card width readout + limit explanation
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: t.surface,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(
                    color: isClamped ? t.pending : t.borderStrong,
                  ),
                ),
                child: Text(
                  readout,
                  style: t.mono(
                    11,
                    weight: FontWeight.w700,
                    color: isClamped ? t.pending : t.ink,
                  ),
                ),
              ),
              if (availWidth >= 960)
                Text(
                  'App limit: 4–10 cols (min 150px card width auto-enforced)',
                  style: t.body(11.5, color: t.muted),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stepButton(
    KdsTokens t, {
    required IconData icon,
    required bool enabled,
    required String tooltip,
    required VoidCallback onTap,
  }) {
    return Tooltip(
      message: tooltip,
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(6),
        child: Opacity(
          opacity: enabled ? 1.0 : 0.35,
          child: Container(
            width: 24,
            height: 24,
            decoration: BoxDecoration(
              color: t.surface2,
              borderRadius: BorderRadius.circular(6),
              border: Border.all(color: t.borderStrong),
            ),
            child: Icon(icon, size: 15, color: t.ink),
          ),
        ),
      ),
    );
  }

  Widget _capOptionButton(
    KdsTokens t, {
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: active ? t.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(6),
        ),
        child: Text(
          label,
          style: t.body(
            11.5,
            weight: FontWeight.w600,
            color: active ? Colors.white : t.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildSubBar(
    KdsTokens t,
    List<KotMaster> activeKots,
    double availWidth,
  ) {
    final now = _clock.value;
    final pending = activeKots.where((k) => k.status == KotStatus.pending).length;
    final fire = activeKots.where((k) => k.status == KotStatus.inProgress).length;
    final done = activeKots.where((k) => k.status == KotStatus.done).length;
    final urgent = activeKots
        .where(
          (k) => computeSlaTier(k, now, lateMinutes: _lateMinutes) == SlaTier.urgent,
        )
        .length;

    final tabs = [
      (KotStatus.pending, 'Queued', pending, t.pending, t.pendingBg),
      (KotStatus.inProgress, 'On Fire', fire, t.fire, t.fireBg),
      (KotStatus.done, 'Ready / Pass', done, t.ready, t.readyBg),
      ('urgent', 'Urgent ${_lateMinutes}m+', urgent, t.urgent, t.urgentBg),
      ('all', 'All Tickets', activeKots.length, t.ink, t.bg),
    ];

    final showViewSwitch = availWidth >= 780;
    final isMobile = availWidth < 600;

    if (isMobile) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
        decoration: BoxDecoration(
          color: t.surface,
          border: Border(bottom: BorderSide(color: t.border)),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (final (key, label, count, fg, bg) in tabs) ...[
                    _statusTab(
                      t,
                      label: label,
                      count: count,
                      selected: _filter == key,
                      activeFg: key == 'all' ? bg : fg,
                      activeBg: key == 'all' ? fg : bg,
                      activeBorder: fg,
                      onTap: () => setState(() => _filter = key),
                    ),
                    const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
            if (_mobileSearchOpen || _searchQuery.isNotEmpty) ...[
              const SizedBox(height: 7),
              SizedBox(
                height: 36,
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: const [FirstLetterCapsFormatter()],
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: t.body(12.5),
                  decoration: InputDecoration(
                    hintText: 'Filter KOT #, table, or dish...',
                    hintStyle: t.body(12.5, color: t.muted),
                    prefixIcon: Icon(
                      Icons.search_rounded,
                      size: 16,
                      color: t.muted,
                    ),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.close_rounded,
                              size: 15,
                              color: t.muted,
                            ),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: t.surface2,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.brand, width: 1.5),
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      );
    }

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: availWidth < 600 ? 12 : 20,
        vertical: 10,
      ),
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 12,
        runSpacing: 10,
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final (key, label, count, fg, bg) in tabs) ...[
                  _statusTab(
                    t,
                    label: label,
                    count: count,
                    selected: _filter == key,
                    activeFg: key == 'all' ? bg : fg,
                    activeBg: key == 'all' ? fg : bg,
                    activeBorder: fg,
                    onTap: () => setState(() => _filter = key),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SizedBox(
                width: availWidth < 600
                    ? math.max(160.0, availWidth - 180.0)
                    : 230.0,
                height: 36,
                child: TextField(
                  controller: _searchCtrl,
                  focusNode: _searchFocus,
                  textCapitalization: TextCapitalization.sentences,
                  inputFormatters: const [FirstLetterCapsFormatter()],
                  onChanged: (v) => setState(() => _searchQuery = v),
                  style: t.body(12.5),
                  decoration: InputDecoration(
                    hintText: 'Filter KOT #, table, or dish...',
                    hintStyle: t.body(12.5, color: t.muted),
                    prefixIcon: Icon(Icons.search_rounded, size: 16, color: t.muted),
                    suffixIcon: _searchQuery.isNotEmpty
                        ? IconButton(
                            icon: Icon(Icons.close_rounded, size: 15, color: t.muted),
                            onPressed: () {
                              _searchCtrl.clear();
                              setState(() => _searchQuery = '');
                            },
                          )
                        : null,
                    isDense: true,
                    filled: true,
                    fillColor: t.surface2,
                    contentPadding: const EdgeInsets.symmetric(vertical: 8),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.border),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.border),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: BorderSide(color: t.brand, width: 1.5),
                    ),
                  ),
                ),
              ),
              _toolButton(
                t,
                icon: Icons.swap_vert_rounded,
                label: _sortUrgentFirst ? 'Urgent First' : 'Newest First',
                tooltip: 'Toggle ticket sort order',
                onTap: () => setState(() => _sortUrgentFirst = !_sortUrgentFirst),
              ),
              if (showViewSwitch)
                Container(
                  padding: const EdgeInsets.all(3),
                  decoration: BoxDecoration(
                    color: t.surface2,
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: t.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _viewSwitchBtn(
                        t,
                        label: 'Ticket Grid',
                        active: _view == _KdsView.grid,
                        onTap: () => setState(() => _view = _KdsView.grid),
                      ),
                      _viewSwitchBtn(
                        t,
                        label: '3-Lane Pass',
                        active: _view == _KdsView.board,
                        onTap: () => setState(() => _view = _KdsView.board),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _statusTab(
    KdsTokens t, {
    required String label,
    required int count,
    required bool selected,
    required Color activeFg,
    required Color activeBg,
    required Color activeBorder,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: selected ? activeBg : t.surface2,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: selected ? activeBorder : t.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              label,
              style: t.body(
                12.5,
                weight: FontWeight.w700,
                color: selected ? activeFg : t.muted,
              ),
            ),
            const SizedBox(width: 7),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
              decoration: BoxDecoration(
                color: t.muted.withValues(alpha: 0.18),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '$count',
                style: t.mono(
                  11.5,
                  weight: FontWeight.w800,
                  color: selected ? activeFg : t.muted,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildMobilePrepAccordion(
    KdsTokens t,
    List<PrepDishSummary> prepItems,
  ) {
    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () =>
                setState(() => _mobilePrepExpanded = !_mobilePrepExpanded),
            borderRadius: BorderRadius.circular(10),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
              decoration: BoxDecoration(
                color: t.surface2,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: _highlightedDish != null ? t.brand : t.border,
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.soup_kitchen_outlined, size: 15, color: t.brand),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _highlightedDish != null
                          ? 'All-Day Prep (${prepItems.length}) · $_highlightedDish'
                          : 'All-Day Prep (${prepItems.length} dishes)',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.body(12, weight: FontWeight.w700),
                    ),
                  ),
                  if (_highlightedDish != null) ...[
                    GestureDetector(
                      onTap: () => setState(() => _highlightedDish = null),
                      child: Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: Text(
                          'Clear',
                          style: t.body(
                            11.5,
                            weight: FontWeight.w700,
                            color: t.brand,
                          ),
                        ),
                      ),
                    ),
                  ],
                  Icon(
                    _mobilePrepExpanded
                        ? Icons.keyboard_arrow_up_rounded
                        : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: t.muted,
                  ),
                ],
              ),
            ),
          ),
          if (_mobilePrepExpanded) ...[
            const SizedBox(height: 6),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: [
                  for (var i = 0; i < prepItems.length; i++) ...[
                    _mobilePrepChip(t, prepItems[i]),
                    if (i < prepItems.length - 1) const SizedBox(width: 6),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _mobilePrepChip(KdsTokens t, PrepDishSummary item) {
    final active = _highlightedDish == item.name;
    return InkWell(
      onTap: () => setState(
        () => _highlightedDish = active ? null : item.name,
      ),
      borderRadius: BorderRadius.circular(9),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
        decoration: BoxDecoration(
          color: active ? t.brandSoft : t.surface2,
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: active ? t.brand : t.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              item.name,
              style: t.body(
                11.5,
                weight: FontWeight.w600,
                color: active ? t.brandInk : t.ink,
              ),
            ),
            const SizedBox(width: 6),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
              decoration: BoxDecoration(
                color: t.brand,
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${item.totalQty}×',
                style: t.mono(10.5, weight: FontWeight.w800, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openMobileKdsSettings(
    BuildContext context,
    KdsTokens t,
    KdsGridLayout gridLayout,
  ) {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: t.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (sheetCtx) => StatefulBuilder(
        builder: (sheetCtx, setSheetState) {
          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 18),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Kitchen Mobile Controls',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: t.heading(17),
                        ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.close_rounded, size: 20),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => Navigator.of(sheetCtx).pop(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: Icon(
                      _device.kitchenChimeEnabled
                          ? Icons.volume_up_rounded
                          : Icons.volume_off_rounded,
                      color: t.brand,
                    ),
                    title: Text(
                      'New KOT Chime Sound',
                      style: t.body(13, weight: FontWeight.w600),
                    ),
                    value: _device.kitchenChimeEnabled,
                    activeTrackColor: t.brand,
                    onChanged: (_) {
                      _toggleChime();
                      setSheetState(() {});
                    },
                  ),
                  SwitchListTile.adaptive(
                    contentPadding: EdgeInsets.zero,
                    dense: true,
                    secondary: Icon(Icons.grid_view_rounded, color: t.brand),
                    title: Text(
                      'Compact Ticket Cards (${gridLayout.cols} cols)',
                      style: t.body(13, weight: FontWeight.w600),
                    ),
                    value: _compact,
                    activeTrackColor: t.brand,
                    onChanged: (v) {
                      _updateDevice(
                        _device.copyWith(kitchenCompactMode: v),
                      );
                      setSheetState(() {});
                    },
                  ),
                  if (_compact) ...[
                    const SizedBox(height: 6),
                    Text(
                      'ITEMS CAP / CARD',
                      style: t
                          .body(11, weight: FontWeight.w700, color: t.muted)
                          .copyWith(letterSpacing: 0.4),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      children: [
                        for (final (capVal, capLabel) in const [
                          (0, 'All'),
                          (4, '4 + more'),
                          (3, '3 + more'),
                        ])
                          Expanded(
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 2),
                              child: _capOptionButton(
                                t,
                                label: capLabel,
                                active: _itemCap == capVal,
                                onTap: () {
                                  _updateDevice(
                                    _device.copyWith(
                                      kitchenCompactItemCap: capVal,
                                    ),
                                  );
                                  setSheetState(() {});
                                },
                              ),
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          style: OutlinedButton.styleFrom(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            setState(
                              () => _sortUrgentFirst = !_sortUrgentFirst,
                            );
                            setSheetState(() {});
                          },
                          icon: const Icon(Icons.swap_vert_rounded, size: 16),
                          label: Text(
                            _sortUrgentFirst ? 'Urgent First' : 'Newest First',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: t.brand,
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 10,
                            ),
                            minimumSize: Size.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          onPressed: () {
                            ref.invalidate(
                              activeKotsProvider(widget.companyId),
                            );
                            Navigator.of(sheetCtx).pop();
                          },
                          icon: const Icon(Icons.refresh_rounded, size: 16),
                          label: const Text(
                            'Refresh KOTs',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _viewSwitchBtn(
    KdsTokens t, {
    required String label,
    required bool active,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(7),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
        decoration: BoxDecoration(
          color: active ? t.brand : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
        ),
        child: Text(
          label,
          style: t.body(
            12,
            weight: FontWeight.w700,
            color: active ? Colors.white : t.muted,
          ),
        ),
      ),
    );
  }

  Widget _buildFloor(
    KdsTokens t,
    AsyncValue<List<KotMaster>> kotsAsync,
    List<KotMaster> activeKots,
  ) {
    return kotsAsync.when(
      loading: () => Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: t.brand),
            const SizedBox(height: 14),
            Text('Fetching kitchen orders...', style: t.body(13, color: t.muted)),
          ],
        ),
      ),
      error: (e, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.wifi_off_rounded, size: 42, color: t.urgent),
              const SizedBox(height: 12),
              Text('Failed to load KOTs', style: t.heading(18)),
              const SizedBox(height: 6),
              Text('$e', textAlign: TextAlign.center, style: t.body(12.5, color: t.muted)),
              const SizedBox(height: 12),
              ElevatedButton(
                onPressed: () => ref.invalidate(activeKotsProvider(widget.companyId)),
                style: ElevatedButton.styleFrom(backgroundColor: t.brand, foregroundColor: Colors.white),
                child: const Text('Retry'),
              ),
            ],
          ),
        ),
      ),
      data: (_) {
        final visible = _filterAndSort(activeKots, _clock.value);

        return RefreshIndicator(
          onRefresh: () async =>
              ref.invalidate(activeKotsProvider(widget.companyId)),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final floorW = constraints.maxWidth;
              final padH = _compact ? 12.0 : (floorW < 600 ? 12.0 : 16.0);
              final padV = _compact ? 10.0 : (floorW < 600 ? 12.0 : 16.0);

              if (visible.isEmpty) {
                return SingleChildScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  child: SizedBox(
                    height: math.max(320, constraints.maxHeight),
                    child: _buildEmptyState(t),
                  ),
                );
              }

              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: EdgeInsets.fromLTRB(padH, padV, padH, _compact ? 20 : 36),
                child: _view == _KdsView.board && floorW >= 780
                    ? _buildKanbanBoard(t, visible, floorW - padH * 2)
                    : _buildMasonryGrid(visible, floorW - padH * 2),
              );
            },
          ),
        );
      },
    );
  }

  Widget _buildMasonryGrid(List<KotMaster> kots, double contentWidth) {
    final layout = computeKdsGridLayout(
      contentWidth: contentWidth,
      compact: _compact,
      targetCols: _targetCols,
    );
    final cols = layout.cols;
    final gap = layout.gap;
    final isUltra = _compact && layout.isUltra;

    if (cols == 1) {
      return Column(
        children: [
          for (var i = 0; i < kots.length; i++) ...[
            _ticketWidget(kots[i], isUltra: isUltra),
            if (i < kots.length - 1) SizedBox(height: gap),
          ],
        ],
      );
    }

    // Balance columns by estimated card weight (line count + notes) so columns
    // fill evenly without forcing fixed aspect ratios or hidden scrollboxes.
    final buckets = List.generate(cols, (_) => <KotMaster>[]);
    final heights = List.filled(cols, 0);

    for (final kot in kots) {
      var minIdx = 0;
      for (var c = 1; c < cols; c++) {
        if (heights[c] < heights[minIdx]) minIdx = c;
      }
      buckets[minIdx].add(kot);
      final capped = _compact &&
          _itemCap > 0 &&
          !_expandedKots.contains(kot.id) &&
          kot.items.length > _itemCap;
      final visibleCount = capped ? _itemCap + 1 : kot.items.length;
      final notesWeight = kot.items
          .take(capped ? _itemCap : kot.items.length)
          .where((it) => it.notes != null && it.notes!.trim().isNotEmpty)
          .length;
      heights[minIdx] += _compact
          ? 76 + visibleCount * 28 + notesWeight * 12
          : 130 + kot.items.length * 52 + notesWeight * 28;
    }

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var c = 0; c < cols; c++) ...[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < buckets[c].length; i++) ...[
                  _ticketWidget(buckets[c][i], isUltra: isUltra),
                  if (i < buckets[c].length - 1) SizedBox(height: gap),
                ],
              ],
            ),
          ),
          if (c < cols - 1) SizedBox(width: gap),
        ],
      ],
    );
  }

  Widget _buildKanbanBoard(
    KdsTokens t,
    List<KotMaster> visible,
    double contentWidth,
  ) {
    final queued = visible.where((k) => k.status == KotStatus.pending).toList();
    final cooking = visible.where((k) => k.status == KotStatus.inProgress).toList();
    final ready = visible.where((k) => k.status == KotStatus.done).toList();
    final laneCardWidth = (contentWidth - 28) / 3 - 24;
    final isUltra = _compact && laneCardWidth <= kKdsUltraCompactCardWidth;

    final lanes = [
      ('Queued', t.pending, queued),
      ('On the Fire', t.fire, cooking),
      ('Ready for Pickup', t.ready, ready),
    ];

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        for (var i = 0; i < lanes.length; i++) ...[
          Expanded(
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: t.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: t.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 10),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Row(
                          children: [
                            Container(
                              width: 8,
                              height: 8,
                              decoration: BoxDecoration(
                                color: lanes[i].$2,
                                shape: BoxShape.circle,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              lanes[i].$1.toUpperCase(),
                              style: t.body(12.5, weight: FontWeight.w800, color: lanes[i].$2)
                                  .copyWith(letterSpacing: 0.6),
                            ),
                          ],
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                          decoration: BoxDecoration(
                            color: t.surface2,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Text(
                            '${lanes[i].$3.length}',
                            style: t.mono(11.5, weight: FontWeight.w800, color: t.muted),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Divider(height: 1, color: t.border),
                  const SizedBox(height: 12),
                  if (lanes[i].$3.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 28),
                      child: Center(
                        child: Text('No tickets', style: t.body(12.5, color: t.subtle)),
                      ),
                    )
                  else
                    for (var idx = 0; idx < lanes[i].$3.length; idx++) ...[
                      _ticketWidget(lanes[i].$3[idx], isUltra: isUltra),
                      if (idx < lanes[i].$3.length - 1) const SizedBox(height: 12),
                    ],
                ],
              ),
            ),
          ),
          if (i < lanes.length - 1) const SizedBox(width: 14),
        ],
      ],
    );
  }

  Widget _ticketWidget(KotMaster kot, {bool isUltra = false}) {
    return KdsTicketCard(
      key: ValueKey(kot.id),
      kot: kot,
      t: KdsTokens.of(context),
      clockListenable: _clock,
      compact: _compact,
      highlightedDish: _highlightedDish,
      onAdvanceKot: (next) => _advanceKot(kot, next),
      onStepBackKot: () => _stepBackKot(kot),
      onBumpKot: () => _bumpKot(kot),
      onCycleItem: (item) => _cycleItem(kot, item),
      isBusy: _busyKots.contains(kot.id),
      busyItemIds: _busyItems,
      lateMinutes: _lateMinutes,
      onSeen: () => _markSeen(kot),
      itemCap: _compact ? _itemCap : 0,
      isUltra: isUltra,
      isExpanded: _expandedKots.contains(kot.id),
      onToggleExpand: () => setState(() {
        if (!_expandedKots.remove(kot.id)) {
          _expandedKots.add(kot.id);
        }
      }),
    );
  }

  Widget _buildEmptyState(KdsTokens t) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 64,
              height: 64,
              decoration: BoxDecoration(color: t.readyBg, shape: BoxShape.circle),
              child: Icon(Icons.done_all_rounded, size: 32, color: t.ready),
            ),
            const SizedBox(height: 16),
            Text('Kitchen Pass Clear!', style: t.heading(22)),
            const SizedBox(height: 6),
            Text(
              _filter == 'all'
                  ? 'No active orders right now.'
                  : 'No active tickets match the selected filter.',
              textAlign: TextAlign.center,
              style: t.body(14, color: t.muted),
            ),
          ],
        ),
      ),
    );
  }
}
