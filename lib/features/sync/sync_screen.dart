/// Sync & Offline queue UI:
/// - `showSyncQueueDialog`: compact modal opened from the top-bar status pill
///   so cashiers never leave their active POS / Tables screen.
/// - `SyncScreen`: full-screen wrapper used when opened from the sidebar.
///
/// Shows Waiting items, all Failed items with Retry, Success items from the
/// last 10 minutes only, and registered Devices inside a bounded tabbed view
/// without excessive scrolling.
library;

import 'package:flutter/material.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/offline_sync_models.dart';
import '../../core/local/sync_engine.dart';
import '../../core/utils/api_helper.dart';
import '../../core/widgets/shell_menu_button.dart';
import 'sync_widgets.dart';

/// Opens the Sync & Queue modal dialog over the current screen.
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
      final isDark = Theme.of(dialogContext).brightness == Brightness.dark;
      final bg = isDark ? const Color(0xFF1A1816) : const Color(0xFFFBF9F6);

      return Dialog(
        backgroundColor: bg,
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
            maxWidth: 740,
            maxHeight: (size.height * 0.84).clamp(420.0, 660.0),
          ),
          child: SyncQueuePanel(
            engine: engine,
            onClose: () => Navigator.of(dialogContext).pop(),
          ),
        ),
      );
    },
  );
}

class SyncScreen extends StatelessWidget {
  const SyncScreen({super.key, this.engine});

  final SyncEngine? engine;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF141312) : const Color(0xFFF6F3EF);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        backgroundColor: bg,
        elevation: 0,
        leading: Navigator.of(context).canPop()
            ? null
            : const ShellMenuButton(),
        title: const Text(
          'Sync & Offline',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 920),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(16),
              child: Material(
                color: isDark ? const Color(0xFF1A1816) : Colors.white,
                child: SyncQueuePanel(engine: engine),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

enum _SyncTab { waiting, failed, success, devices }

class SyncQueuePanel extends StatefulWidget {
  const SyncQueuePanel({
    super.key,
    this.engine,
    this.onClose,
  });

  final SyncEngine? engine;
  final VoidCallback? onClose;

  @override
  State<SyncQueuePanel> createState() => _SyncQueuePanelState();
}

class _SyncQueuePanelState extends State<SyncQueuePanel> {
  SyncEngine? get _engine => widget.engine ?? activeSyncEngine;
  bool _syncRequested = false;
  final Set<String> _retryingIds = <String>{};
  _SyncTab? _selectedTab;

  @override
  void initState() {
    super.initState();
    _engine?.refreshSnapshot();
  }

  _SyncTab _resolveTab(SyncSnapshot snap) {
    if (_selectedTab != null) return _selectedTab!;
    if (snap.failedCount > 0 && snap.waitingCount == 0) {
      return _SyncTab.failed;
    }
    if (snap.waitingCount > 0) return _SyncTab.waiting;
    if (snap.recentSyncedCount > 0) return _SyncTab.success;
    return _SyncTab.waiting;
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
          'Retry failed — check the error reason below.',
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

  void _showRulesDialog() {
    const rules = [
      'Synced: nothing waiting.',
      'N waiting: saved on this device, will send automatically (every 30–60 s, after each KOT/bill, when Wi-Fi returns).',
      'Success (10m): shows items synced in the last 10 minutes only.',
      'Failed: never deleted automatically; fix the issue and tap Retry.',
      'Offline: orders and bills still work; data stays safe on this device.',
    ];
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text(
          'Sync Rules',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 17),
        ),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final r in rules)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('•  '),
                      Expanded(
                        child: Text(
                          r,
                          style: const TextStyle(fontSize: 13, height: 1.4),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Got it'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    if (engine == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Text('Sync is available in Local server mode.'),
        ),
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    return ValueListenableBuilder<SyncSnapshot>(
      valueListenable: engine.status,
      builder: (context, snap, _) {
        final tab = _resolveTab(snap);
        final v = syncStatusVisual(snap);

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Header ───────────────────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 14, 12),
              child: LayoutBuilder(
                builder: (context, c) {
                  final compactHeader = c.maxWidth < 460;
                  final titleGroup = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: v.bg,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          snap.isOffline
                              ? Icons.wifi_off_rounded
                              : snap.failedCount > 0
                                  ? Icons.error_outline_rounded
                                  : Icons.sync_rounded,
                          color: v.fg,
                          size: 20,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Flexible(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Wrap(
                              spacing: 8,
                              runSpacing: 4,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                const Text(
                                  'Sync & Queue',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 3,
                                  ),
                                  decoration: BoxDecoration(
                                    color: v.bg,
                                    borderRadius: BorderRadius.circular(999),
                                  ),
                                  child: Text(
                                    v.label,
                                    style: TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: v.fg,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Sent ${formatRelativeSyncTime(snap.lastPushAt)} · '
                              'Received ${formatRelativeSyncTime(snap.lastPullAt)}',
                              style: TextStyle(fontSize: 12, color: muted),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                    ],
                  );

                  final actions = Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      FilledButton.icon(
                        onPressed:
                            (_syncRequested || snap.syncing) ? null : _syncNow,
                        style: FilledButton.styleFrom(
                          backgroundColor: const Color(0xFFEA580C),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 14,
                            vertical: 10,
                          ),
                          visualDensity: VisualDensity.compact,
                        ),
                        icon: snap.syncing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            : const Icon(Icons.sync_rounded, size: 17),
                        label: Text(snap.syncing ? 'Syncing…' : 'Sync now'),
                      ),
                      const SizedBox(width: 4),
                      IconButton(
                        onPressed: _showRulesDialog,
                        tooltip: 'Sync rules',
                        icon: Icon(
                          Icons.help_outline_rounded,
                          size: 20,
                          color: muted,
                        ),
                      ),
                      if (widget.onClose != null)
                        IconButton(
                          onPressed: widget.onClose,
                          tooltip: 'Close',
                          icon: Icon(Icons.close_rounded, size: 20, color: muted),
                        ),
                    ],
                  );

                  if (compactHeader) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            Expanded(child: titleGroup),
                            if (widget.onClose != null)
                              IconButton(
                                onPressed: widget.onClose,
                                tooltip: 'Close',
                                icon: Icon(
                                  Icons.close_rounded,
                                  size: 20,
                                  color: muted,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            FilledButton.icon(
                              onPressed: (_syncRequested || snap.syncing)
                                  ? null
                                  : _syncNow,
                              style: FilledButton.styleFrom(
                                backgroundColor: const Color(0xFFEA580C),
                                visualDensity: VisualDensity.compact,
                              ),
                              icon: snap.syncing
                                  ? const SizedBox(
                                      width: 14,
                                      height: 14,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white,
                                      ),
                                    )
                                  : const Icon(Icons.sync_rounded, size: 17),
                              label: Text(
                                snap.syncing ? 'Syncing…' : 'Sync now',
                              ),
                            ),
                            const SizedBox(width: 4),
                            IconButton(
                              onPressed: _showRulesDialog,
                              tooltip: 'Sync rules',
                              icon: Icon(
                                Icons.help_outline_rounded,
                                size: 20,
                                color: muted,
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  }

                  return Row(
                    children: [
                      Expanded(child: titleGroup),
                      const SizedBox(width: 12),
                      actions,
                    ],
                  );
                },
              ),
            ),
            if (snap.isOffline)
              const OfflineNoticeBanner(
                kind: OfflineBannerKind.error,
                message:
                    'Offline — orders and bills still work and are saved on this device.',
              ),
            if (snap.schemaMismatch)
              const OfflineNoticeBanner(
                kind: OfflineBannerKind.error,
                icon: Icons.system_update_rounded,
                message:
                    'Update app — server schema version is newer than this app.',
              ),
            // ── Segmented Tabs ───────────────────────────────────────────────
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: border),
                  bottom: BorderSide(color: border),
                ),
              ),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _SyncTabChip(
                      label: 'Waiting',
                      count: snap.waitingCount,
                      selected: tab == _SyncTab.waiting,
                      activeColor: const Color(0xFFD97706),
                      activeBg: const Color(0xFFFEF3C7),
                      activeFg: const Color(0xFF92400E),
                      onTap: () => setState(() => _selectedTab = _SyncTab.waiting),
                    ),
                    const SizedBox(width: 8),
                    _SyncTabChip(
                      label: 'Failed',
                      count: snap.failedCount,
                      selected: tab == _SyncTab.failed,
                      activeColor: const Color(0xFFDC2626),
                      activeBg: const Color(0xFFFEE2E2),
                      activeFg: const Color(0xFF991B1B),
                      onTap: () => setState(() => _selectedTab = _SyncTab.failed),
                    ),
                    const SizedBox(width: 8),
                    _SyncTabChip(
                      label: 'Success (10m)',
                      count: snap.recentSyncedCount,
                      selected: tab == _SyncTab.success,
                      activeColor: const Color(0xFF16A34A),
                      activeBg: const Color(0xFFDCFCE7),
                      activeFg: const Color(0xFF166534),
                      onTap: () => setState(() => _selectedTab = _SyncTab.success),
                    ),
                    const SizedBox(width: 8),
                    _SyncTabChip(
                      label: 'Devices',
                      count: snap.devices.length,
                      selected: tab == _SyncTab.devices,
                      activeColor: const Color(0xFF57534E),
                      activeBg: isDark
                          ? const Color(0xFF2D2B28)
                          : const Color(0xFFE7E2DC),
                      activeFg: isDark ? Colors.white : const Color(0xFF1C1917),
                      onTap: () => setState(() => _selectedTab = _SyncTab.devices),
                    ),
                  ],
                ),
              ),
            ),
            // ── Bounded Scrollable Tab Content ───────────────────────────────
            Expanded(
              child: switch (tab) {
                _SyncTab.waiting => _WaitingTab(items: snap.pendingItems),
                _SyncTab.failed => _FailedTab(
                    items: snap.failedItems,
                    retryingIds: _retryingIds,
                    onRetry: _retryFailed,
                  ),
                _SyncTab.success => _SuccessTab(items: snap.recentSyncedItems),
                _SyncTab.devices => _DevicesTab(devices: snap.devices),
              },
            ),
          ],
        );
      },
    );
  }
}

class _SyncTabChip extends StatelessWidget {
  const _SyncTabChip({
    required this.label,
    required this.count,
    required this.selected,
    required this.activeColor,
    required this.activeBg,
    required this.activeFg,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final Color activeColor;
  final Color activeBg;
  final Color activeFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final idleBg = isDark ? const Color(0xFF262321) : const Color(0xFFF3EFEA);
    final idleFg = isDark ? const Color(0xFFD6D3D1) : const Color(0xFF57534E);

    return Material(
      color: selected ? activeBg : idleBg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
              color: selected
                  ? activeColor.withValues(alpha: 0.45)
                  : Colors.transparent,
            ),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? activeFg : idleFg,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                decoration: BoxDecoration(
                  color: selected
                      ? activeColor.withValues(alpha: 0.18)
                      : (isDark ? Colors.white10 : Colors.black.withValues(alpha: 0.06)),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    color: selected ? activeFg : idleFg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _WaitingTab extends StatelessWidget {
  const _WaitingTab({required this.items});

  final List<SyncOutboxItem> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _EmptyTabState(
        icon: Icons.check_circle_outline_rounded,
        iconColor: Color(0xFF16A34A),
        title: 'Nothing waiting',
        subtitle: 'Everything on this device is synced to the server.',
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        return _OutboxItemCard(
          item: item,
          accentColor: const Color(0xFFD97706),
          badgeBg: const Color(0xFFFEF3C7),
          badgeFg: const Color(0xFF92400E),
          trailingText: formatRelativeSyncTime(item.createdAt),
        );
      },
    );
  }
}

class _FailedTab extends StatelessWidget {
  const _FailedTab({
    required this.items,
    required this.retryingIds,
    required this.onRetry,
  });

  final List<SyncOutboxItem> items;
  final Set<String> retryingIds;
  final void Function(String outboxId) onRetry;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _EmptyTabState(
        icon: Icons.verified_outlined,
        iconColor: Color(0xFF16A34A),
        title: 'No failed items',
        subtitle: 'Failed items are kept here in full until retried.',
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF221F1D) : Colors.white;
    final border = isDark ? const Color(0xFF332E2A) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final item = items[index];
        final isRetrying = retryingIds.contains(item.id);
        return Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFFCA5A5).withValues(alpha: 0.7)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  _EntityBadge(
                    label: item.entityType,
                    bg: const Color(0xFFFEE2E2),
                    fg: const Color(0xFF991B1B),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      item.displayNumber,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    '${item.attempts} ${item.attempts == 1 ? 'try' : 'tries'}',
                    style: TextStyle(fontSize: 11.5, color: muted),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: isRetrying ? null : () => onRetry(item.id),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      side: BorderSide(color: border),
                    ),
                    icon: isRetrying
                        ? const SizedBox(
                            width: 13,
                            height: 13,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 15),
                    label: const Text('Retry'),
                  ),
                ],
              ),
              if (item.details.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  item.details,
                  style: TextStyle(fontSize: 12.5, color: muted),
                ),
              ],
              const SizedBox(height: 8),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 7,
                ),
                decoration: BoxDecoration(
                  color: const Color(0xFFFEE2E2).withValues(alpha: isDark ? 0.15 : 0.7),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  item.lastError ?? 'Failed to sync',
                  style: TextStyle(
                    fontSize: 12,
                    color: isDark
                        ? const Color(0xFFFCA5A5)
                        : const Color(0xFF991B1B),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _SuccessTab extends StatelessWidget {
  const _SuccessTab({required this.items});

  final List<SyncOutboxItem> items;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFA8A29E)
        : const Color(0xFF78716C);

    if (items.isEmpty) {
      return const _EmptyTabState(
        icon: Icons.history_rounded,
        iconColor: Color(0xFF78716C),
        title: 'No recent successes',
        subtitle: 'Only items synced in the last 10 minutes are shown here.',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            'Showing items synced in the last 10 minutes',
            style: TextStyle(fontSize: 12, color: muted),
          ),
        ),
        Expanded(
          child: ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final item = items[index];
              return _OutboxItemCard(
                item: item,
                accentColor: const Color(0xFF16A34A),
                badgeBg: const Color(0xFFDCFCE7),
                badgeFg: const Color(0xFF166534),
                trailingText: formatRelativeSyncTime(item.syncedAt ?? item.createdAt),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _DevicesTab extends StatelessWidget {
  const _DevicesTab({required this.devices});

  final List<DeviceInfo> devices;

  @override
  Widget build(BuildContext context) {
    if (devices.isEmpty) {
      return const _EmptyTabState(
        icon: Icons.devices_rounded,
        iconColor: Color(0xFF78716C),
        title: 'No devices registered yet',
        subtitle: 'Devices connected to this local server will appear here.',
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF221F1D) : Colors.white;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: devices.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final d = devices[index];
        final age = d.lastSeenAt == null
            ? null
            : DateTime.now().toUtc().difference(d.lastSeenAt!.toUtc());
        final (statusLabel, statusBg, statusFg) = d.lastSeenAt == null
            ? ('Never', const Color(0xFFFEF3C7), const Color(0xFF92400E))
            : age!.inMinutes < 2
                ? ('online', const Color(0xFFDCFCE7), const Color(0xFF166534))
                : age.inMinutes < 15
                    ? (
                        formatRelativeSyncTime(d.lastSeenAt),
                        const Color(0xFFFEF3C7),
                        const Color(0xFF92400E),
                      )
                    : (
                        formatRelativeSyncTime(d.lastSeenAt),
                        const Color(0xFFFEE2E2),
                        const Color(0xFF991B1B),
                      );

        return Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      d.isCurrentDevice ? '${d.name} (this)' : d.name,
                      style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${d.deviceCode} · ${d.platform}'
                      '${d.appVersion != null ? ' · v${d.appVersion}' : ''}',
                      style: TextStyle(fontSize: 12, color: muted),
                    ),
                  ],
                ),
              ),
              if (d.waitingCount > 0) ...[
                Container(
                  margin: const EdgeInsets.only(right: 8),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: const Color(0xFFFEF3C7),
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    '${d.waitingCount} waiting',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF92400E),
                    ),
                  ),
                ),
              ],
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusBg,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  statusLabel,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: statusFg,
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _OutboxItemCard extends StatelessWidget {
  const _OutboxItemCard({
    required this.item,
    required this.accentColor,
    required this.badgeBg,
    required this.badgeFg,
    required this.trailingText,
  });

  final SyncOutboxItem item;
  final Color accentColor;
  final Color badgeBg;
  final Color badgeFg;
  final String trailingText;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF221F1D) : Colors.white;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
      decoration: BoxDecoration(
        color: cardBg,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: accentColor,
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 10),
          _EntityBadge(
            label: item.entityType,
            bg: badgeBg,
            fg: badgeFg,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.displayNumber,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
                if (item.details.isNotEmpty)
                  Text(
                    item.details,
                    style: TextStyle(fontSize: 12, color: muted),
                    overflow: TextOverflow.ellipsis,
                  ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            trailingText,
            style: TextStyle(fontSize: 11.5, color: muted),
          ),
        ],
      ),
    );
  }
}

class _EntityBadge extends StatelessWidget {
  const _EntityBadge({
    required this.label,
    required this.bg,
    required this.fg,
  });

  final String label;
  final Color bg;
  final Color fg;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}

class _EmptyTabState extends StatelessWidget {
  const _EmptyTabState({
    required this.icon,
    required this.iconColor,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final Color iconColor;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).brightness == Brightness.dark
        ? const Color(0xFFA8A29E)
        : const Color(0xFF78716C);

    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 34, color: iconColor),
            const SizedBox(height: 10),
            Text(
              title,
              style: const TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 12.5, color: muted),
            ),
          ],
        ),
      ),
    );
  }
}
