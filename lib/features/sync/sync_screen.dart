/// Sync & Offline screen matching `docs/web-view/sync_offline_preview.html`.
/// Uses the unified [AdminPageHeader] + [AdminTokens] styling of Store & Admin
/// modules, shows live connection & outbox KPIs, grouped waiting queue,
/// failed-item recovery with Retry, connected devices, and offline rules.
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/offline_sync_models.dart';
import '../../core/local/sync_engine.dart';
import '../../core/utils/api_helper.dart';
import '../../core/utils/first_letter_caps_formatter.dart';
import '../admin/presentation/widgets/admin_ui.dart';
import 'sync_widgets.dart';

enum _QueueFilter { all, waiting, failed }

/// Opens the Sync & Offline modal dialog over the current screen
/// so cashiers do not leave their active POS / Tables screen.
Future<void> showSyncQueueDialog(
  BuildContext context, {
  SyncEngine? engine,
}) {
  return showDialog<void>(
    context: context,
    barrierDismissible: true,
    builder: (dialogContext) {
      final size = MediaQuery.sizeOf(dialogContext);
      final isCompact = size.width < 600;
      final t = AdminTokens.of(dialogContext);

      return Dialog(
        backgroundColor: t.bg,
        surfaceTintColor: Colors.transparent,
        insetPadding: EdgeInsets.symmetric(
          horizontal: isCompact ? 12 : 28,
          vertical: isCompact ? 16 : 28,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
        ),
        clipBehavior: Clip.antiAlias,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: 1080,
            maxHeight: (size.height * 0.88).clamp(440.0, 760.0),
          ),
          child: SyncScreen(
            engine: engine,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      );
    },
  );
}

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, this.engine, this.onClose});

  final SyncEngine? engine;
  final VoidCallback? onClose;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  SyncEngine? get _engine => widget.engine ?? activeSyncEngine;
  bool _syncRequested = false;
  final Set<String> _retryingIds = <String>{};
  _QueueFilter _filter = _QueueFilter.all;
  bool _grouped = true;
  final Set<String> _expandedGroups = <String>{};
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    _engine?.refreshSnapshot();
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncNow() async {
    final engine = _engine;
    if (engine == null || _syncRequested || engine.status.value.syncing) return;
    setState(() => _syncRequested = true);
    try {
      await engine.syncNow().timeout(const Duration(seconds: 45));
      if (!mounted) return;
      final snap = engine.status.value;
      if (snap.schemaMismatch) {
        AppFeedback.error(
          context,
          'Update app — server schema version is newer than this app.',
        );
      } else if (engine.lastSyncError != null) {
        AppFeedback.error(context, engine.lastSyncError!);
      } else if (snap.isOffline) {
        AppFeedback.warn(
          context,
          'Server not reachable — will retry automatically',
        );
      } else {
        AppFeedback.success(context, 'Synced');
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _syncRequested = false);
    }
  }

  Future<void> _retryFailed(String outboxId) async {
    final engine = _engine;
    if (engine == null || _retryingIds.contains(outboxId)) return;
    setState(() => _retryingIds.add(outboxId));
    try {
      await engine.retryFailed(outboxId).timeout(const Duration(seconds: 45));
      if (!mounted) return;
      final snap = engine.status.value;
      final stillFailed = snap.failedItems.any((item) => item.id == outboxId);
      if (snap.schemaMismatch) {
        AppFeedback.error(
          context,
          'Update app — server schema version is newer than this app.',
        );
      } else if (engine.lastSyncError != null) {
        AppFeedback.error(context, engine.lastSyncError!);
      } else if (snap.isOffline) {
        AppFeedback.warn(
          context,
          'Queued for retry — server not reachable right now.',
        );
      } else if (stillFailed) {
        AppFeedback.error(
          context,
          'Retry failed — check the error reason in the queue.',
        );
      } else {
        AppFeedback.success(context, 'Retried queued item.');
      }
    } catch (e) {
      if (mounted) AppFeedback.error(context, e);
    } finally {
      if (mounted) setState(() => _retryingIds.remove(outboxId));
    }
  }

  Future<void> _retryAllFailed(SyncSnapshot snap) async {
    for (final item in snap.failedItems) {
      if (!mounted) return;
      await _retryFailed(item.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final engine = _engine;
    if (engine == null) {
      return Scaffold(
        backgroundColor: t.bg,
        body: SafeArea(
          bottom: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(28, 24, 28, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                AdminPageHeader(
                  eyebrow: 'STORE & ADMIN • LOCAL SYNC',
                  title: 'Sync & Offline',
                  subtitle:
                      'Outbox queue, failed item recovery, connected terminals & offline safety rules.',
                  actions: [
                    if (widget.onClose != null)
                      AdminButton(
                        label: 'Close',
                        icon: Icons.close_rounded,
                        onPressed: widget.onClose,
                      ),
                  ],
                ),
                const SizedBox(height: 24),
                AdminCard(
                  child: Text(
                    'Sync is available in Local server mode.',
                    style: GoogleFonts.inter(fontSize: 14, color: t.muted),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: ValueListenableBuilder<SyncSnapshot>(
          valueListenable: engine.status,
          builder: (context, snap, _) {
            return LayoutBuilder(
              builder: (context, c) {
                final isWide = c.maxWidth >= 980;
                final pad = c.maxWidth >= 600 ? 32.0 : 16.0;
                final busy = _syncRequested || snap.syncing;

                return RefreshIndicator(
                  onRefresh: _syncNow,
                  child: SingleChildScrollView(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.fromLTRB(
                      pad,
                      24,
                      pad,
                      32 + MediaQuery.paddingOf(context).bottom,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        AdminPageHeader(
                          eyebrow: 'STORE & ADMIN • LOCAL SYNC',
                          title: 'Sync & Offline',
                          subtitle:
                              'Outbox queue, failed item recovery, connected terminals & offline safety rules.',
                          statusBadge: SyncStatusPill(snapshot: snap),
                          actions: [
                            AdminButton(
                              label: 'Refresh',
                              icon: Icons.refresh_rounded,
                              onPressed: busy
                                  ? null
                                  : () => engine.refreshSnapshot(),
                            ),
                            if (snap.failedCount > 0)
                              AdminButton(
                                label: 'Retry failed (${snap.failedCount})',
                                icon: Icons.replay_rounded,
                                onPressed: busy
                                    ? null
                                    : () => _retryAllFailed(snap),
                              ),
                            AdminButton(
                              label: snap.syncing ? 'Syncing…' : 'Sync now',
                              icon: Icons.sync_rounded,
                              primary: true,
                              loading: busy,
                              onPressed: busy ? null : _syncNow,
                            ),
                            if (widget.onClose != null)
                              AdminButton(
                                label: 'Close',
                                icon: Icons.close_rounded,
                                onPressed: widget.onClose,
                              ),
                          ],
                        ),
                        if (snap.isOffline) ...[
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(12),
                            child: const OfflineNoticeBanner(
                              kind: OfflineBannerKind.error,
                              message:
                                  'Offline — orders and bills still work and are saved on this device. Table status may be out of date.',
                            ),
                          ),
                        ],
                        const SizedBox(height: 20),
                        _KpiGrid(
                          snap: snap,
                          deviceCode: engine.store.effectiveDeviceCode,
                          isWide: isWide,
                        ),
                        const SizedBox(height: 18),
                        if (isWide)
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(
                                child: Column(
                                  crossAxisAlignment:
                                      CrossAxisAlignment.stretch,
                                  children: [
                                    _buildQueueCard(t, snap),
                                    const SizedBox(height: 16),
                                    DevicesTableCard(devices: snap.devices),
                                  ],
                                ),
                              ),
                              const SizedBox(width: 18),
                              SizedBox(
                                width: 330,
                                child: _SideColumn(engine: engine, snap: snap),
                              ),
                            ],
                          )
                        else ...[
                          _buildQueueCard(t, snap),
                          const SizedBox(height: 16),
                          DevicesTableCard(devices: snap.devices),
                          const SizedBox(height: 16),
                          _SideColumn(engine: engine, snap: snap),
                        ],
                      ],
                    ),
                  ),
                );
              },
            );
          },
        ),
      ),
    );
  }

  Widget _buildQueueCard(AdminTokens t, SyncSnapshot snap) {
    final q = _query.trim().toLowerCase();
    bool matches(SyncOutboxItem item) =>
        q.isEmpty ||
        '${item.entityType} ${item.displayNumber} ${item.details} ${item.lastError ?? ''}'
            .toLowerCase()
            .contains(q);

    final pending = snap.pendingItems.where(matches).toList();
    final failed = snap.failedItems.where(matches).toList();
    final showFailed =
        _filter == _QueueFilter.failed ||
        (_filter == _QueueFilter.all && snap.failedItems.isNotEmpty);
    final showWaiting =
        _filter == _QueueFilter.waiting || _filter == _QueueFilter.all;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
            decoration: BoxDecoration(
              color: t.subtle,
              border: Border(bottom: BorderSide(color: t.border)),
            ),
            child: Wrap(
              spacing: 12,
              runSpacing: 10,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                _QueueFilterBar(
                  filter: _filter,
                  waitingCount: snap.waitingCount,
                  failedCount: snap.failedCount,
                  onChanged: (next) => setState(() => _filter = next),
                ),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SizedBox(
                      width: 190,
                      height: 36,
                      child: TextField(
                        controller: _searchCtrl,
                        textCapitalization: TextCapitalization.sentences,
                        inputFormatters: const [FirstLetterCapsFormatter()],
                        onChanged: (v) => setState(() => _query = v),
                        style: GoogleFonts.inter(fontSize: 12.5, color: t.text),
                        decoration: InputDecoration(
                          hintText: 'Search KOT, bill, details…',
                          hintStyle: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: t.muted,
                          ),
                          prefixIcon: Icon(
                            Icons.search_rounded,
                            size: 16,
                            color: t.muted,
                          ),
                          filled: true,
                          fillColor: t.surface,
                          isDense: true,
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 8,
                          ),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                            borderSide: BorderSide(color: t.inputBorder),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                            borderSide: const BorderSide(
                              color: AdminTokens.primary,
                              width: 1.5,
                            ),
                          ),
                        ),
                      ),
                    ),
                    if (showWaiting)
                      InkWell(
                        borderRadius: BorderRadius.circular(9),
                        onTap: () => setState(() => _grouped = !_grouped),
                        child: Container(
                          height: 36,
                          padding: const EdgeInsets.symmetric(horizontal: 11),
                          decoration: BoxDecoration(
                            color: _grouped ? t.accentTint : t.surface,
                            borderRadius: BorderRadius.circular(9),
                            border: Border.all(
                              color: _grouped
                                  ? AdminTokens.primary.withValues(alpha: 0.4)
                                  : t.inputBorder,
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.layers_outlined,
                                size: 15,
                                color: _grouped ? t.accentText : t.muted,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Group by KOT/Bill',
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: _grouped ? t.accentText : t.text,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (showFailed) ...[
                  Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Failed', style: adminHeadingStyle(t, size: 15.5)),
                      Text(
                        '— never deleted; fix and retry',
                        style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (failed.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        q.isEmpty
                            ? 'No failed items.'
                            : 'No failed items match "$q".',
                        style: GoogleFonts.inter(fontSize: 13, color: t.muted),
                      ),
                    )
                  else
                    for (final item in failed) ...[
                      _FailedItemCard(
                        item: item,
                        retrying: _retryingIds.contains(item.id),
                        onRetry: () => _retryFailed(item.id),
                      ),
                      const SizedBox(height: 10),
                    ],
                  if (showWaiting) ...[
                    const SizedBox(height: 8),
                    Divider(height: 1, color: t.border),
                    const SizedBox(height: 16),
                  ],
                ],
                if (showWaiting) ...[
                  Text(
                    'Waiting to send',
                    style: adminHeadingStyle(t, size: 15.5),
                  ),
                  const SizedBox(height: 10),
                  if (pending.isEmpty)
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 22,
                      ),
                      decoration: BoxDecoration(
                        color: t.subtle,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: t.border),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 34,
                            height: 34,
                            decoration: BoxDecoration(
                              color: const Color(0xFFDCFCE7),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(
                              Icons.check_rounded,
                              size: 18,
                              color: Color(0xFF166534),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Text(
                              q.isEmpty
                                  ? 'Nothing waiting — everything is on the server.'
                                  : 'No waiting items match "$q".',
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                color: t.muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else if (_grouped)
                    ..._buildGroupedWaiting(t, pending)
                  else
                    for (final item in pending) ...[
                      _WaitingSingleCard(item: item),
                      const SizedBox(height: 8),
                    ],
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _buildGroupedWaiting(
    AdminTokens t,
    List<SyncOutboxItem> pending,
  ) {
    final groups = <String, List<SyncOutboxItem>>{};
    for (final item in pending) {
      final key = '${item.entityType}::${item.displayNumber}';
      groups.putIfAbsent(key, () => []).add(item);
    }
    return [
      for (final entry in groups.entries) ...[
        if (entry.value.length == 1)
          _WaitingSingleCard(item: entry.value.first)
        else
          _WaitingGroupCard(
            groupKey: entry.key,
            items: entry.value,
            expanded: _expandedGroups.contains(entry.key),
            onToggle: () => setState(() {
              if (_expandedGroups.contains(entry.key)) {
                _expandedGroups.remove(entry.key);
              } else {
                _expandedGroups.add(entry.key);
              }
            }),
          ),
        const SizedBox(height: 8),
      ],
    ];
  }
}

class _KpiGrid extends StatelessWidget {
  const _KpiGrid({
    required this.snap,
    required this.deviceCode,
    required this.isWide,
  });

  final SyncSnapshot snap;
  final String deviceCode;
  final bool isWide;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final dbHost = activeLocalDb?.config.host;
    final (connValue, connColor, connSub) = snap.schemaMismatch
        ? (
            'Update app',
            AdminTokens.danger,
            'Server database uses a newer schema',
          )
        : snap.isOffline
        ? ('Offline', AdminTokens.danger, 'Saving locally on $deviceCode')
        : (
            'Connected',
            AdminTokens.success,
            dbHost != null ? 'LAN MySQL · $dbHost' : 'LAN server reachable',
          );

    final uniqueOrders = {
      for (final p in snap.pendingItems) '${p.entityType}::${p.displayNumber}',
    }.length;

    final cards = [
      _KpiCard(
        label: 'SERVER CONNECTION',
        value: connValue,
        valueColor: connColor,
        sub: connSub,
      ),
      _KpiCard(
        label: 'LAST SYNCED',
        value:
            '${formatRelativeSyncTime(snap.lastPushAt)} / ${formatRelativeSyncTime(snap.lastPullAt)}',
        valueColor: t.text,
        sub:
            'Sent ${formatRelativeSyncTime(snap.lastPushAt)} · Received ${formatRelativeSyncTime(snap.lastPullAt)}',
      ),
      _KpiCard(
        label: 'WAITING TO SEND',
        value: '${snap.waitingCount} item${snap.waitingCount == 1 ? '' : 's'}',
        valueColor: snap.waitingCount > 0
            ? const Color(0xFFB45309)
            : AdminTokens.success,
        sub: snap.waitingCount == 0
            ? 'Everything sent to server'
            : '$uniqueOrders grouped entry${uniqueOrders == 1 ? '' : 's'} on $deviceCode',
      ),
      _KpiCard(
        label: 'NEEDS ATTENTION',
        value: '${snap.failedCount} failed',
        valueColor: snap.failedCount > 0
            ? AdminTokens.danger
            : AdminTokens.success,
        sub: snap.failedCount > 0
            ? 'Never deleted — fix & retry'
            : 'Zero sync errors',
        alert: snap.failedCount > 0,
      ),
    ];

    if (isWide) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < cards.length; i++) ...[
            Expanded(child: cards[i]),
            if (i != cards.length - 1) const SizedBox(width: 14),
          ],
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, c) {
        final twoCols = c.maxWidth >= 340;
        final w = twoCols ? (c.maxWidth - 10) / 2 : c.maxWidth;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [for (final card in cards) SizedBox(width: w, child: card)],
        );
      },
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.sub,
    this.alert = false,
  });

  final String label;
  final String value;
  final Color valueColor;
  final String sub;
  final bool alert;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
      decoration: BoxDecoration(
        color: alert
            ? (t.isDark ? const Color(0xFF2B1817) : const Color(0xFFFEF2F2))
            : t.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: alert
              ? AdminTokens.danger.withValues(alpha: 0.32)
              : t.border,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: adminLabelStyle(t)),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.spaceGrotesk(
              fontSize: 21,
              fontWeight: FontWeight.w700,
              color: valueColor,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            sub,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _QueueFilterBar extends StatelessWidget {
  const _QueueFilterBar({
    required this.filter,
    required this.waitingCount,
    required this.failedCount,
    required this.onChanged,
  });

  final _QueueFilter filter;
  final int waitingCount;
  final int failedCount;
  final ValueChanged<_QueueFilter> onChanged;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final tabs = [
      (_QueueFilter.all, 'All', waitingCount + failedCount, false),
      (_QueueFilter.waiting, 'Waiting', waitingCount, false),
      (_QueueFilter.failed, 'Failed', failedCount, failedCount > 0),
    ];
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: t.border),
      ),
      child: Wrap(
        spacing: 4,
        runSpacing: 4,
        children: [
          for (final tab in tabs)
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onChanged(tab.$1),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: filter == tab.$1 ? t.text : Colors.transparent,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab.$2,
                      style: GoogleFonts.inter(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: filter == tab.$1 ? t.surface : t.muted,
                      ),
                    ),
                    const SizedBox(width: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: tab.$4
                            ? (filter == tab.$1
                                  ? AdminTokens.danger
                                  : const Color(0xFFFEE2E2))
                            : (filter == tab.$1
                                  ? t.surface.withValues(alpha: 0.18)
                                  : t.subtle),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        '${tab.$3}',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: tab.$4
                              ? (filter == tab.$1
                                    ? Colors.white
                                    : const Color(0xFF991B1B))
                              : (filter == tab.$1 ? t.surface : t.muted),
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
}

class _WaitingSingleCard extends StatelessWidget {
  const _WaitingSingleCard({required this.item});

  final SyncOutboxItem item;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.border),
      ),
      child: Row(
        children: [
          _EntityBadge(label: item.entityType),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.displayNumber,
                  style: TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  item.details,
                  style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            formatRelativeSyncTime(item.createdAt),
            style: GoogleFonts.inter(fontSize: 12, color: t.muted),
          ),
        ],
      ),
    );
  }
}

class _WaitingGroupCard extends StatelessWidget {
  const _WaitingGroupCard({
    required this.groupKey,
    required this.items,
    required this.expanded,
    required this.onToggle,
  });

  final String groupKey;
  final List<SyncOutboxItem> items;
  final bool expanded;
  final VoidCallback onToggle;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final first = items.first;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EntityBadge(label: first.entityType),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              first.displayNumber,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                fontWeight: FontWeight.w700,
                                color: t.text,
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: const Color(0xFFFEF3C7),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${items.length} updates',
                                style: GoogleFonts.inter(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                  color: const Color(0xFF92400E),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'Latest: ${first.details}',
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            color: t.muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatRelativeSyncTime(first.createdAt),
                    style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton(
                    onPressed: onToggle,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 30),
                      side: BorderSide(color: t.border),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                    child: Text(
                      expanded ? 'Hide ▲' : 'Details ▼',
                      style: GoogleFonts.inter(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                        color: t.text,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
          if (expanded) ...[
            const SizedBox(height: 10),
            Divider(height: 1, color: t.border),
            const SizedBox(height: 8),
            for (final sub in items)
              Container(
                margin: const EdgeInsets.only(bottom: 5),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                decoration: BoxDecoration(
                  color: t.subtle,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        sub.details,
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: t.muted,
                        ),
                      ),
                    ),
                    Text(
                      formatRelativeSyncTime(sub.createdAt),
                      style: GoogleFonts.inter(fontSize: 11.5, color: t.muted),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _FailedItemCard extends StatelessWidget {
  const _FailedItemCard({
    required this.item,
    required this.retrying,
    required this.onRetry,
  });

  final SyncOutboxItem item;
  final bool retrying;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: t.isDark ? const Color(0xFF281716) : const Color(0xFFFFF8F8),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: AdminTokens.danger.withValues(alpha: 0.32)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 10,
            runSpacing: 8,
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _EntityBadge(label: item.entityType, isError: true),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            item.displayNumber,
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              color: t.text,
                            ),
                          ),
                          Text(
                            '· ${item.attempts} attempts',
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: t.muted,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        item.details,
                        style: GoogleFonts.inter(
                          fontSize: 12.5,
                          color: t.muted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    formatRelativeSyncTime(item.createdAt),
                    style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton(
                    onPressed: retrying ? null : onRetry,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AdminTokens.primary,
                      side: BorderSide(
                        color: AdminTokens.primary.withValues(alpha: 0.45),
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      minimumSize: const Size(0, 32),
                    ),
                    child: retrying
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Text('Retry'),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFFFEE2E2),
              borderRadius: BorderRadius.circular(9),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.warning_amber_rounded,
                  size: 16,
                  color: Color(0xFF991B1B),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    item.lastError ?? 'Failed to sync',
                    style: GoogleFonts.inter(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF991B1B),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _EntityBadge extends StatelessWidget {
  const _EntityBadge({required this.label, this.isError = false});

  final String label;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final bg = isError ? const Color(0xFFFEE2E2) : const Color(0xFFFEF3C7);
    final fg = isError ? const Color(0xFF991B1B) : const Color(0xFF92400E);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(7),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontFamily: 'monospace',
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _SideColumn extends StatelessWidget {
  const _SideColumn({required this.engine, required this.snap});

  final SyncEngine engine;
  final SyncSnapshot snap;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _TerminalCard(engine: engine, snap: snap),
        const SizedBox(height: 16),
        const _RulesCard(),
      ],
    );
  }
}

class _TerminalCard extends StatelessWidget {
  const _TerminalCard({required this.engine, required this.snap});

  final SyncEngine engine;
  final SyncSnapshot snap;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final current = snap.devices.where((d) => d.isCurrentDevice).firstOrNull;
    final code = engine.store.effectiveDeviceCode;
    final cfg = activeLocalDb?.config;

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Wrap(
              spacing: 8,
              runSpacing: 6,
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('This Terminal', style: adminHeadingStyle(t, size: 16)),
                    const SizedBox(height: 2),
                    Text(
                      'Local-first sync configuration',
                      style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFDCFCE7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    'SQLite + LAN',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFF166534),
                    ),
                  ),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: Column(
              children: [
                _KvRow(
                  label: 'Device prefix',
                  value: current != null ? '$code · ${current.name}' : code,
                  mono: true,
                ),
                if (cfg != null) ...[
                  Divider(height: 18, color: t.border),
                  _KvRow(
                    label: 'Server host',
                    value: '${cfg.host}:${cfg.port}',
                    mono: true,
                  ),
                ],
                Divider(height: 18, color: t.border),
                const _KvRow(
                  label: 'Auto-sync interval',
                  value: 'Every 30–60 s + on KOT/Bill',
                ),
                Divider(height: 18, color: t.border),
                const _KvRow(
                  label: 'Offline login window',
                  value: '7 days since last sync',
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value, this.mono = false});

  final String label;
  final String value;
  final bool mono;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return Row(
      children: [
        Text(label, style: GoogleFonts.inter(fontSize: 12.5, color: t.muted)),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            overflow: TextOverflow.ellipsis,
            style: mono
                ? TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  )
                : GoogleFonts.inter(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
          ),
        ),
      ],
    );
  }
}

class _RulesCard extends StatelessWidget {
  const _RulesCard();

  static const _rules = [
    (
      '1',
      'Waiting items: saved on this device and sent automatically (every 30–60 s, after each KOT/bill, and when Wi-Fi returns).',
    ),
    (
      '2',
      'Offline mode: orders, bills, and recipe stock deductions still work and stay safe on this device.',
    ),
    (
      '3',
      'Master edits: editing items, recipes, prices, users, or tables needs the server connection.',
    ),
    (
      '4',
      'Failed rows: never deleted (e.g. duplicate bill number). Check the error reason and tap Retry.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);

    return Container(
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 16, 18, 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'How Sync & Offline Works',
                  style: adminHeadingStyle(t, size: 16),
                ),
                const SizedBox(height: 2),
                Text(
                  'Always-safe billing guarantees',
                  style: GoogleFonts.inter(fontSize: 12, color: t.muted),
                ),
              ],
            ),
          ),
          Divider(height: 1, color: t.border),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 16),
            child: Column(
              children: [
                for (var i = 0; i < _rules.length; i++) ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 22,
                        height: 22,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: t.accentTint,
                          borderRadius: BorderRadius.circular(7),
                        ),
                        child: Text(
                          _rules[i].$1,
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            color: t.accentText,
                          ),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _rules[i].$2,
                          style: GoogleFonts.inter(
                            fontSize: 12.5,
                            height: 1.45,
                            color: t.muted,
                          ),
                        ),
                      ),
                    ],
                  ),
                  if (i != _rules.length - 1) Divider(height: 18, color: t.border),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}
