/// Sync screen matching `docs/web-view/local_mode_setup_preview.html` (Tab ②).
/// Shows last sent/received times, waiting-to-send outbox rows, failed rows
/// with Retry, Sync now button, registered devices, and plain-English rules.
library;

import 'package:flutter/material.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/offline_sync_models.dart';
import '../../core/local/sync_engine.dart';
import '../../core/utils/api_helper.dart';
import '../../core/widgets/shell_menu_button.dart';
import 'sync_widgets.dart';

class SyncScreen extends StatefulWidget {
  const SyncScreen({super.key, this.engine});

  final SyncEngine? engine;

  @override
  State<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends State<SyncScreen> {
  SyncEngine? get _engine => widget.engine ?? activeSyncEngine;
  bool _syncRequested = false;
  final Set<String> _retryingIds = <String>{};

  @override
  void initState() {
    super.initState();
    _engine?.refreshSnapshot();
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
          'Retry failed — check the error reason in the table.',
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

  @override
  Widget build(BuildContext context) {
    final engine = _engine;
    if (engine == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Sync')),
        body: const Center(
          child: Text('Sync is available in Local server mode.'),
        ),
      );
    }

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
      body: ValueListenableBuilder<SyncSnapshot>(
        valueListenable: engine.status,
        builder: (context, snap, _) {
          return LayoutBuilder(
            builder: (context, c) {
              final isWide = c.maxWidth >= 980;
              final pad = c.maxWidth >= 600 ? 28.0 : 16.0;
              final main = _MainSyncColumn(
                snap: snap,
                onSyncNow: (_syncRequested || snap.syncing) ? null : _syncNow,
                retryingIds: _retryingIds,
                onRetryFailed: _retryFailed,
              );
              const rules = _RulesCard();

              return RefreshIndicator(
                onRefresh: _syncNow,
                child: ListView(
                  padding: EdgeInsets.fromLTRB(pad, 12, pad, 32),
                  children: [
                    if (snap.isOffline) ...[
                      const OfflineNoticeBanner(
                        kind: OfflineBannerKind.error,
                        message:
                            'Offline — orders and bills still work and are saved on this device. Table status may be out of date.',
                      ),
                      const SizedBox(height: 12),
                    ],
                    if (isWide)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 3, child: main),
                          const SizedBox(width: 20),
                          const SizedBox(width: 310, child: rules),
                        ],
                      )
                    else ...[
                      main,
                      const SizedBox(height: 16),
                      rules,
                    ],
                  ],
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _MainSyncColumn extends StatelessWidget {
  const _MainSyncColumn({
    required this.snap,
    required this.onSyncNow,
    required this.retryingIds,
    required this.onRetryFailed,
  });

  final SyncSnapshot snap;
  final VoidCallback? onSyncNow;
  final Set<String> retryingIds;
  final void Function(String outboxId) onRetryFailed;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final cardBg = isDark ? const Color(0xFF1F1D1B) : Colors.white;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    final (badgeLabel, badgeBg, badgeFg) = snap.schemaMismatch
        ? ('Update app', const Color(0xFFFEE2E2), const Color(0xFF991B1B))
        : switch (snap.state) {
            SyncConnectionState.synced => (
              'All sent',
              const Color(0xFFDCFCE7),
              const Color(0xFF166534),
            ),
            SyncConnectionState.waiting => (
              'Sending soon',
              const Color(0xFFFEF3C7),
              const Color(0xFF92400E),
            ),
            SyncConnectionState.offline => (
              'Server not reachable',
              const Color(0xFFFEE2E2),
              const Color(0xFF991B1B),
            ),
          };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: cardBg,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Wrap(
                spacing: 10,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Wrap(
                    spacing: 10,
                    runSpacing: 6,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text(
                        'Sync',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 9,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: badgeBg,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          badgeLabel,
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: badgeFg,
                          ),
                        ),
                      ),
                    ],
                  ),
                  FilledButton.icon(
                    onPressed: onSyncNow,
                    style: FilledButton.styleFrom(
                      backgroundColor: const Color(0xFFEA580C),
                    ),
                    icon: snap.syncing
                        ? const SizedBox(
                            width: 15,
                            height: 15,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: Colors.white,
                            ),
                          )
                        : const Icon(Icons.sync_rounded, size: 18),
                    label: Text(snap.syncing ? 'Syncing…' : 'Sync now'),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _StatBox(
                    label: 'Last sent',
                    value: formatRelativeSyncTime(snap.lastPushAt),
                  ),
                  _StatBox(
                    label: 'Last received',
                    value: formatRelativeSyncTime(snap.lastPullAt),
                  ),
                  _StatBox(
                    label: 'Waiting',
                    value: '${snap.waitingCount}',
                  ),
                  _StatBox(
                    label: 'Failed',
                    value: '${snap.failedCount}',
                  ),
                ],
              ),
              const SizedBox(height: 20),
              const Text(
                'Waiting to send',
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              if (snap.pendingItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'Nothing waiting — everything is on the server.',
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 34,
                    dataRowMinHeight: 40,
                    dataRowMaxHeight: 46,
                    columnSpacing: 20,
                    columns: const [
                      DataColumn(label: Text('Type')),
                      DataColumn(label: Text('Number')),
                      DataColumn(label: Text('Details')),
                      DataColumn(label: Text('Saved')),
                    ],
                    rows: [
                      for (final item in snap.pendingItems)
                        DataRow(
                          cells: [
                            DataCell(Text(item.entityType)),
                            DataCell(
                              Text(
                                item.displayNumber,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            DataCell(Text(item.details)),
                            DataCell(
                              Text(formatRelativeSyncTime(item.createdAt)),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
              const SizedBox(height: 20),
              Wrap(
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                children: [
                  const Text(
                    'Failed',
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  Text(
                    '— never deleted; fix and retry',
                    style: TextStyle(fontSize: 12, color: muted),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (snap.failedItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Text(
                    'No failed items.',
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                )
              else
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: DataTable(
                    headingRowHeight: 34,
                    dataRowMinHeight: 44,
                    dataRowMaxHeight: 56,
                    columnSpacing: 18,
                    columns: const [
                      DataColumn(label: Text('Type')),
                      DataColumn(label: Text('Number')),
                      DataColumn(label: Text('Reason')),
                      DataColumn(label: Text('Tries')),
                      DataColumn(label: Text('')),
                    ],
                    rows: [
                      for (final item in snap.failedItems)
                        DataRow(
                          cells: [
                            DataCell(Text(item.entityType)),
                            DataCell(
                              Text(
                                item.displayNumber,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            DataCell(
                              ConstrainedBox(
                                constraints: const BoxConstraints(maxWidth: 260),
                                child: Text(
                                  item.lastError ?? 'Failed to sync',
                                  style: const TextStyle(
                                    color: Color(0xFFDC2626),
                                    fontSize: 12.5,
                                  ),
                                ),
                              ),
                            ),
                            DataCell(
                              Text(
                                '${item.attempts}',
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 12.5,
                                ),
                              ),
                            ),
                            DataCell(
                              OutlinedButton(
                                onPressed: retryingIds.contains(item.id)
                                    ? null
                                    : () => onRetryFailed(item.id),
                                child: retryingIds.contains(item.id)
                                    ? const SizedBox(
                                        width: 14,
                                        height: 14,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Text('Retry'),
                              ),
                            ),
                          ],
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        DevicesTableCard(devices: snap.devices),
      ],
    );
  }
}

class _StatBox extends StatelessWidget {
  const _StatBox({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF282523) : const Color(0xFFF6F3EF);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);
    return Container(
      width: 145,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: muted)),
          const SizedBox(height: 4),
          Text(
            value,
            style: const TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}

class _RulesCard extends StatelessWidget {
  const _RulesCard();

  static const _rules = [
    'Synced: nothing waiting.',
    'N waiting: saved on this device, will send automatically (every 30–60 s, after each KOT/bill, when Wi-Fi returns).',
    'Offline: server not reachable. Orders and bills still work; data stays safe on the device.',
    'Editing items, prices, users or tables needs the server; otherwise a banner explains why.',
    'Reports offline show only this device’s data, with a banner.',
    'Offline login works for 7 days since the last sync.',
    'A failed row (e.g. duplicate bill number from a misconfigured device) is shown with the reason and a Retry.',
  ];

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF1F1D1B) : Colors.white;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF57534E);

    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Rules',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 10),
          for (final r in _rules)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('• ', style: TextStyle(color: muted)),
                  Expanded(
                    child: Text(
                      r,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.45,
                        color: muted,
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
