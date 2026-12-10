/// Sync pill, offline banners, and shared devices table for Local mode.
/// Matches `docs/web-view/local_mode_setup_preview.html` (Tab ②).
library;

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/local_connectivity.dart';
import '../../core/local/offline_sync_models.dart';
import '../../core/local/sync_engine.dart';
import '../../core/utils/api_helper.dart';
import '../../core/widgets/shell_notifications.dart';
import '../admin/presentation/widgets/admin_ui.dart';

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

/// Visual colors and label for a [SyncSnapshot] status badge.
({Color bg, Color fg, Color dot, String label}) syncStatusVisual(
  SyncSnapshot snapshot,
) {
  if (snapshot.schemaMismatch) {
    return (
      bg: const Color(0xFFFEE2E2),
      fg: const Color(0xFF991B1B),
      dot: const Color(0xFFDC2626),
      label: 'Update app',
    );
  }
  switch (snapshot.state) {
    case SyncConnectionState.synced:
      return (
        bg: const Color(0xFFDCFCE7),
        fg: const Color(0xFF166534),
        dot: const Color(0xFF16A34A),
        label: 'Synced',
      );
    case SyncConnectionState.waiting:
      final total = snapshot.waitingCount + snapshot.failedCount;
      if (snapshot.failedCount > 0 && snapshot.waitingCount == 0) {
        return (
          bg: const Color(0xFFFEE2E2),
          fg: const Color(0xFF991B1B),
          dot: const Color(0xFFDC2626),
          label: '${snapshot.failedCount} failed',
        );
      }
      return (
        bg: const Color(0xFFFEF3C7),
        fg: const Color(0xFF92400E),
        dot: const Color(0xFFD97706),
        label: '$total waiting',
      );
    case SyncConnectionState.offline:
      return (
        bg: const Color(0xFFFEE2E2),
        fg: const Color(0xFF991B1B),
        dot: const Color(0xFFDC2626),
        label: 'Offline',
      );
  }
}

/// Interactive pill showing `Synced`, `N waiting`, `N failed`, `Offline`, or
/// `Update app`.
class SyncStatusPill extends StatelessWidget {
  const SyncStatusPill({
    super.key,
    required this.snapshot,
    this.onTap,
    this.compact = false,
  });

  final SyncSnapshot snapshot;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final v = syncStatusVisual(snapshot);
    final radius = BorderRadius.circular(compact ? 9 : 999);

    return Material(
      color: v.bg,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          height: compact ? 33 : null,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 11,
            vertical: compact ? 0 : 5,
          ),
          decoration: compact
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: v.dot.withValues(alpha: 0.28)),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 7 : 8,
                height: compact ? 7 : 8,
                decoration: BoxDecoration(color: v.dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                v.label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: v.fg,
                ),
              ),
              if (snapshot.syncing) ...[
                const SizedBox(width: 6),
                SizedBox(
                  width: 11,
                  height: 11,
                  child: CircularProgressIndicator(
                    strokeWidth: 1.8,
                    color: v.fg,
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

/// Compact Local-mode sync / connection status pill for screen headers
/// (`PosTopBar`, `CounterAppBar`, etc.). Renders nothing in Cloud mode.
///
/// - On the Main Server (`SyncEngine` active), shows `Synced`/`N waiting`/
///   `Offline` and dispatches [OpenSyncNotification] on tap.
/// - On Remote IP devices (`LocalServerMonitor` active), shows `Connected`/
///   `Disconnected` and re-checks server connectivity on tap.
class LocalSyncStatusChip extends StatelessWidget {
  const LocalSyncStatusChip({
    super.key,
    this.engineOverride,
    this.monitorOverride,
    this.onTap,
    this.compact = true,
    this.margin,
  });

  final SyncEngine? engineOverride;
  final LocalServerMonitor? monitorOverride;
  final VoidCallback? onTap;
  final bool compact;
  final EdgeInsetsGeometry? margin;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LocalServerMonitor?>(
      valueListenable: AppBootstrap.serverMonitorNotifier,
      builder: (context, activeMonitor, _) {
        final monitor = monitorOverride ?? activeMonitor;
        if (monitor != null) {
          return ValueListenableBuilder<bool>(
            valueListenable: monitor.connected,
            builder: (context, isConnected, _) => ValueListenableBuilder<bool>(
              valueListenable: monitor.checking,
              builder: (context, isChecking, _) {
                final snap = SyncSnapshot(
                  state: isConnected
                      ? SyncConnectionState.synced
                      : SyncConnectionState.offline,
                  syncing: isChecking,
                );
                final pill = Tooltip(
                  message: isConnected
                      ? 'Remote · ${monitor.host}:${monitor.port} — Connected (tap to re-check)'
                      : 'Remote · ${monitor.host}:${monitor.port} — Disconnected (tap to retry)',
                  child: _RemoteStatusPill(
                    connected: isConnected,
                    checking: isChecking,
                    compact: compact,
                    onTap:
                        onTap ??
                        () async {
                          final ok = await monitor.checkNow();
                          if (!context.mounted) return;
                          if (ok) {
                            AppFeedback.success(
                              context,
                              'Connected to main server (${monitor.host})',
                            );
                          } else {
                            AppFeedback.warn(
                              context,
                              monitor.disconnectedMessage,
                            );
                          }
                        },
                  ),
                );
                assert(snap.state != SyncConnectionState.waiting);
                return margin == null ? pill : Padding(padding: margin!, child: pill);
              },
            ),
          );
        }

        return ValueListenableBuilder<SyncEngine?>(
          valueListenable: AppBootstrap.syncEngineNotifier,
          builder: (context, activeEngine, _) {
            final engine = engineOverride ?? activeEngine;
            if (engine == null) return const SizedBox.shrink();
            return ValueListenableBuilder<SyncSnapshot>(
              valueListenable: engine.status,
              builder: (context, snap, _) {
                final pill = Tooltip(
                  message:
                      'Local · ${engine.store.effectiveDeviceCode} — Open Sync & Offline',
                  child: SyncStatusPill(
                    snapshot: snap,
                    compact: compact,
                    onTap:
                        onTap ??
                        () => const OpenSyncNotification().dispatch(context),
                  ),
                );
                return margin == null
                    ? pill
                    : Padding(padding: margin!, child: pill);
              },
            );
          },
        );
      },
    );
  }
}

class _RemoteStatusPill extends StatelessWidget {
  const _RemoteStatusPill({
    required this.connected,
    required this.checking,
    required this.compact,
    this.onTap,
  });

  final bool connected;
  final bool checking;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final bg = connected ? const Color(0xFFDCFCE7) : const Color(0xFFFEE2E2);
    final fg = connected ? const Color(0xFF166534) : const Color(0xFF991B1B);
    final dot = connected ? const Color(0xFF16A34A) : const Color(0xFFDC2626);
    final label = connected ? 'Connected' : 'Disconnected';
    final radius = BorderRadius.circular(compact ? 9 : 999);

    return Material(
      color: bg,
      borderRadius: radius,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: Container(
          height: compact ? 33 : null,
          padding: EdgeInsets.symmetric(
            horizontal: compact ? 10 : 11,
            vertical: compact ? 0 : 5,
          ),
          decoration: compact
              ? BoxDecoration(
                  borderRadius: radius,
                  border: Border.all(color: dot.withValues(alpha: 0.28)),
                )
              : null,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: compact ? 7 : 8,
                height: compact ? 7 : 8,
                decoration: BoxDecoration(color: dot, shape: BoxShape.circle),
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: fg,
                ),
              ),
              if (checking) ...[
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

/// Persistent non-blocking top banner shown on Remote IP devices when the
/// main server cannot be reached. Includes an inline Retry button.
class RemoteServerStatusBanner extends StatelessWidget {
  const RemoteServerStatusBanner({
    super.key,
    this.monitorOverride,
  });

  final LocalServerMonitor? monitorOverride;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LocalServerMonitor?>(
      valueListenable: AppBootstrap.serverMonitorNotifier,
      builder: (context, activeMonitor, _) {
        final monitor = monitorOverride ?? activeMonitor;
        if (monitor == null) return const SizedBox.shrink();
        return ValueListenableBuilder<bool>(
          valueListenable: monitor.connected,
          builder: (context, isConnected, _) {
            if (isConnected) return const SizedBox.shrink();
            return ValueListenableBuilder<bool>(
              valueListenable: monitor.checking,
              builder: (context, isChecking, _) => OfflineNoticeBanner(
                kind: OfflineBannerKind.error,
                icon: Icons.wifi_off_rounded,
                message:
                    'No connection to main server (${monitor.host}:${monitor.port}) — orders & actions are paused until connected.',
                trailing: OutlinedButton(
                  onPressed: isChecking ? null : () => monitor.checkNow(),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: const Color(0xFF991B1B),
                    side: const BorderSide(color: Color(0xFFFCA5A5)),
                    backgroundColor: Colors.white.withValues(alpha: 0.7),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 4,
                    ),
                    minimumSize: const Size(0, 28),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: isChecking
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(
                            strokeWidth: 1.8,
                            color: Color(0xFF991B1B),
                          ),
                        )
                      : const Text(
                          'Retry now',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Shell wrapper in Local mode that surfaces:
/// - the critical schema-mismatch "Update app" notice on the Main Server, and
/// - the persistent non-blocking disconnected banner on Remote IP devices.
class LocalSyncShellBar extends StatelessWidget {
  const LocalSyncShellBar({
    super.key,
    required this.child,
    this.engineOverride,
    this.monitorOverride,
    this.onOpenSync,
  });

  final Widget child;
  final SyncEngine? engineOverride;
  final LocalServerMonitor? monitorOverride;
  final VoidCallback? onOpenSync;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<LocalServerMonitor?>(
      valueListenable: AppBootstrap.serverMonitorNotifier,
      builder: (context, activeMonitor, _) {
        final monitor = monitorOverride ?? activeMonitor;
        if (monitor != null) {
          return Column(
            children: [
              RemoteServerStatusBanner(monitorOverride: monitor),
              Expanded(child: child),
            ],
          );
        }

        return ValueListenableBuilder<SyncEngine?>(
          valueListenable: AppBootstrap.syncEngineNotifier,
          builder: (context, activeEngine, _) {
            final engine = engineOverride ?? activeEngine;
            if (engine == null) return child;
            return ValueListenableBuilder<SyncSnapshot>(
              valueListenable: engine.status,
              builder: (context, snap, _) {
                if (!snap.schemaMismatch) return child;
                return Column(
                  children: [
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
    this.trailing,
  });

  final OfflineBannerKind kind;
  final String message;
  final IconData? icon;
  final Widget? trailing;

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
          if (trailing != null) ...[
            const SizedBox(width: 10),
            trailing!,
          ],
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
    final t = AdminTokens.of(context);

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: t.surface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: t.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              runSpacing: 4,
              children: [
                Text('Devices', style: adminHeadingStyle(t, size: 17)),
                if (subtitle != null)
                  Text(
                    subtitle!,
                    style: GoogleFonts.inter(fontSize: 12.5, color: t.muted),
                  ),
              ],
            ),
          ),
          Divider(height: 1, color: t.border),
          if (devices.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Text(
                'No devices registered yet.',
                style: GoogleFonts.inter(fontSize: 13, color: t.muted),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: DataTable(
                headingRowHeight: 38,
                headingRowColor: WidgetStatePropertyAll(t.subtle),
                dataRowMinHeight: 44,
                dataRowMaxHeight: 50,
                columnSpacing: 22,
                headingTextStyle: adminLabelStyle(t),
                columns: const [
                  DataColumn(label: Text('DEVICE')),
                  DataColumn(label: Text('PREFIX')),
                  DataColumn(label: Text('TYPE')),
                  DataColumn(label: Text('LAST SEEN')),
                  DataColumn(label: Text('WAITING')),
                  DataColumn(label: Text('APP')),
                ],
                rows: [
                  for (final d in devices)
                    DataRow(
                      cells: [
                        DataCell(
                          Text(
                            d.isCurrentDevice ? '${d.name} (this)' : d.name,
                            style: GoogleFonts.inter(
                              fontWeight: FontWeight.w700,
                              fontSize: 13,
                              color: t.text,
                            ),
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
                        DataCell(
                          Text(
                            d.platform,
                            style: GoogleFonts.inter(
                              fontSize: 13,
                              color: t.muted,
                            ),
                          ),
                        ),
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
