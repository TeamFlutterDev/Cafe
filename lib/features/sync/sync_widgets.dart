/// Sync pill, offline banners, and shared devices table for Local mode.
/// Matches `docs/web-view/local_mode_setup_preview.html` (Tab ②).
library;

import 'package:flutter/material.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/offline_sync_models.dart';
import '../../core/local/sync_engine.dart';
import 'sync_screen.dart';

String formatRelativeSyncTime(DateTime? dt, {DateTime? now}) {
  if (dt == null) return 'Never';
  final ref = (now ?? DateTime.now().toUtc());
  final diff = ref.difference(dt.toUtc());
  if (diff.inSeconds < 15) return 'just now';
  if (diff.inSeconds < 60) return '${diff.inSeconds} s ago';
  if (diff.inMinutes < 60) return '${diff.inMinutes} min ago';
  if (diff.inHours < 24) return '${diff.inHours} h ago';
  return '${diff.inDays} d ago';
}

/// Interactive pill showing `🟢 Synced`, `🟠 N waiting`, or `🔴 Offline`.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({
    super.key,
    required this.snapshot,
    this.onTap,
  });

  final SyncSnapshot snapshot;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final Color bg;
    final Color fg;
    final Color dot;
    final String label;

    if (snapshot.schemaMismatch) {
      bg = const Color(0xFFFEE2E2);
      fg = const Color(0xFF991B1B);
      dot = const Color(0xFFDC2626);
      label = 'Update app';
    } else {
      switch (snapshot.state) {
        case SyncConnectionState.synced:
          bg = const Color(0xFFDCFCE7);
          fg = const Color(0xFF166534);
          dot = const Color(0xFF16A34A);
          label = 'Synced';
        case SyncConnectionState.waiting:
          bg = const Color(0xFFFEF3C7);
          fg = const Color(0xFF92400E);
          dot = const Color(0xFFD97706);
          final total = snapshot.waitingCount + snapshot.failedCount;
          label = snapshot.failedCount > 0 && snapshot.waitingCount == 0
              ? '${snapshot.failedCount} failed'
              : '$total waiting';
        case SyncConnectionState.offline:
          bg = const Color(0xFFFEE2E2);
          fg = const Color(0xFF991B1B);
          dot = const Color(0xFFDC2626);
          label = 'Offline';
      }
    }

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(999),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(999),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ).copyWith(color: fg),
              ),
              if (snapshot.syncing) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: fg,
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Top strip shown above shell content in Local mode so the sync pill is
/// always one tap away, plus the "Update app" notice on schema mismatch.
class LocalSyncShellBar extends StatelessWidget {
  const LocalSyncShellBar({
    super.key,
    required this.child,
    this.engineOverride,
    this.onOpenSync,
  });

  final Widget child;
  final SyncEngine? engineOverride;
  final VoidCallback? onOpenSync;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SyncEngine?>(
      valueListenable: AppBootstrap.syncEngineNotifier,
      builder: (context, activeEngine, _) {
        final engine = engineOverride ?? activeEngine;
        if (engine == null) return child;
        return ValueListenableBuilder<SyncSnapshot>(
          valueListenable: engine.status,
          builder: (context, snap, _) {
            return Column(
              children: [
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                  decoration: BoxDecoration(
                    color: Theme.of(context).brightness == Brightness.dark
                        ? const Color(0xFF1A1918)
                        : const Color(0xFFFAF7F4),
                    border: Border(
                      bottom: BorderSide(
                        color: Theme.of(context).dividerColor.withValues(alpha: 0.35),
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(Icons.storage_rounded, size: 14, color: Color(0xFF78716C)),
                      const SizedBox(width: 6),
                      Text(
                        'Local · ${engine.store.effectiveDeviceCode}',
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: Color(0xFF78716C),
                        ),
                      ),
                      const Spacer(),
                      SyncStatusPill(
                        snapshot: snap,
                        onTap: onOpenSync ??
                            () => Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => SyncScreen(engine: engine),
                              ),
                            ),
                      ),
                    ],
                  ),
                ),
                if (snap.schemaMismatch)
                  const OfflineNoticeBanner(
                    kind: OfflineBannerKind.error,
                    icon: Icons.system_update_rounded,
                    message:
                        'Update app — the restaurant database uses a newer schema version. Syncing is paused until this device is updated.',
                  ),
                Expanded(child: child),
              ],
            );
          },
        );
      },
    );
  }
}

enum OfflineBannerKind { error, warning, info }

class OfflineNoticeBanner extends StatelessWidget {
  const OfflineNoticeBanner({
    super.key,
    required this.kind,
    required this.message,
    this.icon,
  });

  final OfflineBannerKind kind;
  final String message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final (bg, fg, border, defaultIcon) = switch (kind) {
      OfflineBannerKind.error => (
        const Color(0xFFFEE2E2),
        const Color(0xFF991B1B),
        const Color(0xFFFCA5A5),
        Icons.wifi_off_rounded,
      ),
      OfflineBannerKind.warning => (
        const Color(0xFFFEF3C7),
        const Color(0xFF92400E),
        const Color(0xFFFCD34D),
        Icons.edit_off_rounded,
      ),
      OfflineBannerKind.info => (
        const Color(0xFFE0F2FE),
        const Color(0xFF075985),
        const Color(0xFF7DD3FC),
        Icons.info_outline_rounded,
      ),
    };

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
      decoration: BoxDecoration(
        color: bg,
        border: Border(bottom: BorderSide(color: border)),
      ),
      child: Row(
        children: [
          Icon(icon ?? defaultIcon, size: 17, color: fg),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              message,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: fg,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Shows [OfflineNoticeBanner] only when Local mode is currently offline.
class LocalOfflineBanner extends StatelessWidget {
  const LocalOfflineBanner({
    super.key,
    required this.kind,
    required this.message,
    this.icon,
    this.engineOverride,
  });

  final OfflineBannerKind kind;
  final String message;
  final IconData? icon;
  final SyncEngine? engineOverride;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<SyncEngine?>(
      valueListenable: AppBootstrap.syncEngineNotifier,
      builder: (context, active, _) {
        final engine = engineOverride ?? active;
        if (engine == null) return const SizedBox.shrink();
        return ValueListenableBuilder<SyncSnapshot>(
          valueListenable: engine.status,
          builder: (context, snap, _) {
            if (!snap.isOffline) return const SizedBox.shrink();
            return OfflineNoticeBanner(kind: kind, message: message, icon: icon);
          },
        );
      },
    );
  }
}

/// Devices table shared between the Sync screen and `Admin → Settings → Devices`.
class DevicesTableCard extends StatelessWidget {
  const DevicesTableCard({
    super.key,
    required this.devices,
    this.subtitle = '— admin, Settings → Devices',
  });

  final List<DeviceInfo> devices;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final border = isDark ? const Color(0xFF2D2B28) : const Color(0xFFE7E2DC);
    final muted = isDark ? const Color(0xFFA8A29E) : const Color(0xFF78716C);

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1F1D1B) : Colors.white,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 6,
            children: [
              Text(
                'Devices',
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null)
                Text(
                  subtitle!,
                  style: TextStyle(fontSize: 13, color: muted),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (devices.isEmpty)
            Text(
              'No devices registered yet.',
              style: TextStyle(fontSize: 13, color: muted),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 36,
                dataRowMinHeight: 42,
                dataRowMaxHeight: 48,
                columnSpacing: 22,
                columns: const [
                  DataColumn(label: Text('Device')),
                  DataColumn(label: Text('Prefix')),
                  DataColumn(label: Text('Type')),
                  DataColumn(label: Text('Last seen')),
                  DataColumn(label: Text('Waiting')),
                  DataColumn(label: Text('App')),
                ],
                rows: [
                  for (final d in devices)
                    DataRow(
                      cells: [
                        DataCell(
                          Text(
                            d.isCurrentDevice ? '${d.name} (this)' : d.name,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        DataCell(
                          Text(
                            d.deviceCode,
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        DataCell(Text(d.platform)),
                        DataCell(_lastSeenBadge(d.lastSeenAt)),
                        DataCell(
                          Text(
                            '${d.waitingCount}',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                        DataCell(
                          Text(
                            d.appVersion ?? '—',
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 12.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _lastSeenBadge(DateTime? lastSeenAt) {
    if (lastSeenAt == null) {
      return const _StatusChip(
        label: 'Never',
        bg: Color(0xFFFEF3C7),
        fg: Color(0xFF92400E),
      );
    }
    final age = DateTime.now().toUtc().difference(lastSeenAt.toUtc());
    if (age.inMinutes < 2) {
      return const _StatusChip(
        label: 'online',
        bg: Color(0xFFDCFCE7),
        fg: Color(0xFF166534),
      );
    }
    if (age.inMinutes < 15) {
      return _StatusChip(
        label: formatRelativeSyncTime(lastSeenAt),
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFF92400E),
      );
    }
    return _StatusChip(
      label: formatRelativeSyncTime(lastSeenAt),
      bg: const Color(0xFFFEE2E2),
      fg: const Color(0xFF991B1B),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({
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
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: fg,
        ),
      ),
    );
  }
}
