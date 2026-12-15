import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../../core/backend/backend.dart';
import '../../../core/local/app_bootstrap.dart';
import '../../../core/local/local_db.dart';
import '../../../core/local/local_schema.dart';
import '../../../core/local/local_setup.dart';
import '../../../core/local/offline_sync_models.dart';
import '../../../core/services/device_settings_service.dart';
import '../../../core/utils/api_helper.dart';
import '../../../models/company_settings.dart';
import '../../../models/master_lists.dart';
import '../../../providers/providers.dart';
import '../../sync/sync_screen.dart';
import '../../sync/sync_widgets.dart';
import 'widgets/admin_ui.dart';
import 'widgets/local_schema_update_dialog.dart';
import 'widgets/settings_numbering_tab.dart';
import 'widgets/settings_other_tab.dart';
import '../../../core/access/access_guard.dart';

/// Admin Settings screen (Step 3: Bill & KOT numbers + Tax & other settings).
///
/// Mirrors tabs ① and ⑤ of the locked `docs/web-view/settings_config_preview.html`.
/// Printers, KOT routing and receipt layout (tabs ②–④) are scheduled for Step 8.
class SettingsScreen extends ConsumerStatefulWidget {
  const SettingsScreen({
    super.key,
    this.loadCompany,
    this.saveCompany,
    this.loadSettings,
    this.saveSettings,
    this.loadNumberSeries,
    this.loadDeviceSettings,
    this.saveDeviceSettings,
    this.openSchemaUpdateRequest,
    this.loadLocalSchemaStatus,
    this.applyLocalSchemaUpdate,
  });

  final Future<Map<String, dynamic>?> Function(String companyId)? loadCompany;
  final Future<void> Function(String companyId, Map<String, dynamic> data)?
  saveCompany;
  final Future<Map<String, dynamic>?> Function(String companyId)? loadSettings;
  final Future<void> Function(Map<String, dynamic> data)? saveSettings;
  final Future<List<Map<String, dynamic>>> Function(String companyId)?
  loadNumberSeries;
  final Future<DeviceSettings> Function()? loadDeviceSettings;
  final Future<void> Function(DeviceSettings settings)? saveDeviceSettings;
  final ValueNotifier<bool>? openSchemaUpdateRequest;
  final Future<LocalSchemaStatus> Function()? loadLocalSchemaStatus;
  final Future<LocalSchemaStatus> Function(LocalDbConfig? adminOverride)?
  applyLocalSchemaUpdate;

  @override
  ConsumerState<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends ConsumerState<SettingsScreen> {
  final _formKey = GlobalKey<FormState>();

  int _tabIndex = 0;
  bool _loading = false;
  bool _saving = false;
  bool _dirty = false;
  bool _sqlMissing = false;
  bool _checkingSchema = false;
  Object? _loadError;
  LocalSchemaStatus? _localSchemaStatus;

  CompanySettings? _settings;
  DeviceSettings _deviceSettings = const DeviceSettings();
  List<Map<String, dynamic>> _numberSeries = const [];
  String _initialGstin = '';
  bool _initialHasGst = true;
  String _initialDeviceCode = '';

  // Numbering controllers
  final _billPrefixCtrl = TextEditingController();
  final _takeawayPrefixCtrl = TextEditingController();
  final _kotPrefixCtrl = TextEditingController();
  final _deviceCodeCtrl = TextEditingController();

  // Other settings controllers
  final _gstinCtrl = TextEditingController();
  final _fssaiCtrl = TextEditingController();
  final _serviceChargeCtrl = TextEditingController();
  final _packingChargeCtrl = TextEditingController();
  final _maxDiscountCtrl = TextEditingController();
  final _paidTableMinCtrl = TextEditingController();
  final _upiIdCtrl = TextEditingController();
  final _kotLateMinCtrl = TextEditingController();
  final _offlineLoginDaysCtrl = TextEditingController();

  /// Keeps the schema status right when the update is run from the top bar.
  LocalDb? _watchedDb;

  @override
  void initState() {
    super.initState();
    widget.openSchemaUpdateRequest?.addListener(_onSchemaUpdateRequested);
    if (widget.openSchemaUpdateRequest?.value == true) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _onSchemaUpdateRequested();
      });
    }
    _watchedDb = activeLocalDb;
    _watchedDb?.missingSchema.addListener(_refreshLocalSchemaStatus);
    _load();
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.openSchemaUpdateRequest != widget.openSchemaUpdateRequest) {
      oldWidget.openSchemaUpdateRequest?.removeListener(_onSchemaUpdateRequested);
      widget.openSchemaUpdateRequest?.addListener(_onSchemaUpdateRequested);
    }
  }

  @override
  void dispose() {
    _watchedDb?.missingSchema.removeListener(_refreshLocalSchemaStatus);
    widget.openSchemaUpdateRequest?.removeListener(_onSchemaUpdateRequested);
    _billPrefixCtrl.dispose();
    _takeawayPrefixCtrl.dispose();
    _kotPrefixCtrl.dispose();
    _deviceCodeCtrl.dispose();
    _gstinCtrl.dispose();
    _fssaiCtrl.dispose();
    _serviceChargeCtrl.dispose();
    _packingChargeCtrl.dispose();
    _maxDiscountCtrl.dispose();
    _paidTableMinCtrl.dispose();
    _upiIdCtrl.dispose();
    _kotLateMinCtrl.dispose();
    _offlineLoginDaysCtrl.dispose();
    super.dispose();
  }

  String? get _companyId => ref.read(authStateProvider).value?.companyId;

  Future<void> _load() async {
    final companyId = _companyId;
    if (companyId == null || _loading) return;
    setState(() {
      _loading = true;
      _loadError = null;
    });

    try {
      final fetchCompany = widget.loadCompany ?? Backend.getCompany;
      final fetchDevice =
          widget.loadDeviceSettings ?? DeviceSettingsService.load;
      final fetchSettings = widget.loadSettings ?? Backend.getCompanySettings;
      final fetchSeries = widget.loadNumberSeries ?? Backend.getNumberSeries;

      final companyFuture = fetchCompany(companyId);
      final deviceFuture = fetchDevice();
      final company = await companyFuture.timeout(const Duration(seconds: 15));
      final device = await deviceFuture;

      final fallbackCode = company?['company_code'] as String?;
      final fallbackGst = company?['has_gst'] as bool? ?? true;
      final companyGstin = (company?['gstin'] as String? ?? '').trim();

      var sqlMissing = false;
      Map<String, dynamic>? row;
      List<Map<String, dynamic>> series = const [];

      try {
        row = await fetchSettings(companyId).timeout(const Duration(seconds: 15));
        series = await fetchSeries(companyId).timeout(const Duration(seconds: 15));
      } catch (e) {
        if (isMissingTableError(e)) {
          sqlMissing = true;
        } else {
          rethrow;
        }
      }

      final loaded = row != null
          ? CompanySettings.fromJson(
              row,
              fallbackCompanyCode: fallbackCode,
              fallbackHasGst: fallbackGst,
            )
          : CompanySettings.defaultsFor(
              companyId,
              companyCode: fallbackCode,
              hasGst: fallbackGst,
            );

      if (!mounted) return;
      _applyToControllers(loaded, device, companyGstin);
      setState(() {
        _sqlMissing = sqlMissing;
        _settings = loaded;
        _deviceSettings = device;
        _numberSeries = series;
        _initialGstin = companyGstin;
        _initialHasGst = fallbackGst;
        _initialDeviceCode = device.deviceCode;
        _dirty = false;
        _changedAreas.clear();
      });
      if (widget.loadLocalSchemaStatus != null || activeLocalDb != null) {
        unawaited(_refreshLocalSchemaStatus());
      }
    } on TimeoutException catch (e) {
      if (mounted) setState(() => _loadError = e);
    } catch (e) {
      if (mounted) setState(() => _loadError = e);
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _applyToControllers(
    CompanySettings s,
    DeviceSettings d,
    String companyGstin,
  ) {
    _billPrefixCtrl.text = s.billPrefix;
    _takeawayPrefixCtrl.text = s.takeawayPrefix;
    _kotPrefixCtrl.text = s.kotPrefix;
    _deviceCodeCtrl.text = d.deviceCode;
    _gstinCtrl.text = companyGstin;
    _fssaiCtrl.text = s.fssaiNo ?? '';
    _serviceChargeCtrl.text = _formatNum(s.serviceChargePercent);
    _packingChargeCtrl.text = _formatNum(s.packingCharge);
    _maxDiscountCtrl.text = _formatNum(s.maxDiscountPercent);
    _paidTableMinCtrl.text = '${s.paidTableVisibleMinutes}';
    _upiIdCtrl.text = s.upiId ?? '';
    _kotLateMinCtrl.text = '${s.kotLateMinutes}';
    _offlineLoginDaysCtrl.text = '${s.offlineLoginDays}';
  }

  String _formatNum(double v) =>
      v == v.roundToDouble() ? v.toInt().toString() : v.toString();

  Future<void> _save() async {
    final s = _settings;
    final companyId = _companyId;
    if (s == null || companyId == null || _saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      for (final area in _changedAreas) {
        if (!await ensureAccess(context, area) || !mounted) return;
      }
      final localDb = activeLocalDb;
      final engine = activeSyncEngine;
      if (localDb != null &&
          engine != null &&
          _deviceSettings.deviceCode != _initialDeviceCode) {
        if (engine.isOffline) {
          throw Exception('Connect to the server before changing this device code.');
        }
        await LocalSetup.updateDeviceCodeIfUnique(
          localDb,
          companyId: companyId,
          deviceId: engine.store.deviceId,
          deviceCode: _deviceSettings.deviceCode,
        ).timeout(const Duration(seconds: 10));
      }
      final persistDevice =
          widget.saveDeviceSettings ?? DeviceSettingsService.save;
      await persistDevice(_deviceSettings);

      final persistSettings = widget.saveSettings ?? Backend.saveCompanySettings;
      var sqlStillMissing = false;
      try {
        await persistSettings(s.toJson()).timeout(const Duration(seconds: 15));
      } catch (e) {
        if (isMissingTableError(e)) {
          sqlStillMissing = true;
        } else {
          rethrow;
        }
      }

      if (sqlStillMissing) {
        if (!mounted) return;
        setState(() => _sqlMissing = true);
        AppFeedback.warn(
          context,
          'Saved this device’s settings. Run Step 3 SQL in Supabase to save '
          'restaurant-wide settings.',
        );
        return;
      }

      // Keep company_master GST flags/GSTIN aligned when changed here so old
      // screens and bill headers stay consistent.
      final nextGstin = _gstinCtrl.text.trim();
      final nextHasGst = s.gstType != GstType.none;
      if (nextGstin != _initialGstin || nextHasGst != _initialHasGst) {
        final updateCompany = widget.saveCompany ?? Backend.updateCompany;
        await updateCompany(companyId, {
          'has_gst': nextHasGst,
          'gstin': nextGstin,
        }).timeout(const Duration(seconds: 15));
      }

      ref.invalidate(companyProvider(companyId));
      ref.invalidate(companySettingsProvider(companyId));

      if (!mounted) return;
      setState(() {
        _sqlMissing = false;
        _initialGstin = nextGstin;
        _initialHasGst = nextHasGst;
        _initialDeviceCode = _deviceSettings.deviceCode;
        _dirty = false;
      });
      AppFeedback.success(context, 'Settings saved');
    } catch (e) {
      if (mounted) AppFeedback.error(context, e, onRetry: _save);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  /// Which permissions the unsaved changes need.
  final Set<String> _changedAreas = {};

  void _updateSettings(CompanySettings next) {
    setState(() {
      _settings = next;
      _dirty = true;
    });
  }

  void _updateDeviceSettings(DeviceSettings next) {
    setState(() {
      _deviceSettings = next;
      _dirty = true;
    });
  }

  String get _serverSummary {
    final cfg = activeLocalDb?.config;
    if (cfg == null) return 'Cloud (Supabase)';
    if (activeLocalServerMonitor != null) {
      return 'Remote Terminal · ${cfg.host}:${cfg.port} / ${cfg.database} (live server required)';
    }
    return 'Main Server · ${cfg.host}:${cfg.port} / ${cfg.database}';
  }

  Future<void> _changeServer() async {
    if (!await ensureAccess(context, 'set.server') || !mounted) return;
    await ref.read(authStateProvider.notifier).signOut();
    AppBootstrap.requestServerChange();
  }

  void _onSchemaUpdateRequested() {
    final req = widget.openSchemaUpdateRequest;
    if (req == null || !req.value || !mounted) return;
    req.value = false;
    setState(() => _tabIndex = 1);
    unawaited(_openLocalSchemaUpdate());
  }

  Future<LocalSchemaStatus?> _fetchLocalSchemaStatus() async {
    if (widget.loadLocalSchemaStatus != null) {
      return widget.loadLocalSchemaStatus!();
    }
    final db = activeLocalDb;
    if (db == null) return null;
    return LocalSetup.inspectSchema(db).timeout(const Duration(seconds: 10));
  }

  Future<void> _refreshLocalSchemaStatus() async {
    if (_checkingSchema || !mounted) return;
    setState(() => _checkingSchema = true);
    try {
      final status = await _fetchLocalSchemaStatus();
      if (!mounted) return;
      setState(() => _localSchemaStatus = status);
    } on Object catch (e) {
      if (!mounted) return;
      final db = activeLocalDb;
      setState(() {
        _localSchemaStatus = LocalSchemaStatus(
          installedVersion: 0,
          requiredVersion: kLocalSchemaVersion,
          canAlterInPlace: false,
          unknownColumns: db?.unknownColumns.value ?? const {},
          error: e.toString(),
        );
      });
    } finally {
      if (mounted) setState(() => _checkingSchema = false);
    }
  }

  Future<void> _openLocalSchemaUpdate() async {
    if (!await ensureAccess(context, 'set.server') || !mounted) return;
    var status = _localSchemaStatus;
    if (status == null) {
      await _refreshLocalSchemaStatus();
      if (!mounted) return;
      status = _localSchemaStatus;
    }
    if (status == null) return;
    final db = activeLocalDb;
    final currentConfig =
        db?.config ??
        const LocalDbConfig(
          host: 'localhost',
          database: 'cafe',
          user: 'pos_app',
          password: '',
        );

    final updated = await LocalSchemaUpdateDialog.show(
      context,
      currentConfig: currentConfig,
      status: status,
      onApply: (adminOverride) {
        if (widget.applyLocalSchemaUpdate != null) {
          return widget.applyLocalSchemaUpdate!(adminOverride);
        }
        return LocalSetup.applySchemaInPlace(
          db!,
          adminOverride: adminOverride,
        ).timeout(const Duration(seconds: 30));
      },
    );
    if (updated == null || !mounted) return;
    setState(() => _localSchemaStatus = updated);
    if (activeSyncEngine != null) {
      unawaited(activeSyncEngine!.syncNow());
    }
    AppFeedback.success(
      context,
      'Local database updated to v${updated.installedVersion}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final s = _settings;

    return Scaffold(
      backgroundColor: t.bg,
      body: SafeArea(
        bottom: false,
        child: Column(
          children: [
            Expanded(
              child: LayoutBuilder(
                builder: (context, c) {
                  final pad = c.maxWidth >= 600 ? 32.0 : 16.0;
                  final isWide = c.maxWidth >= 980;
                  return Form(
                    key: _formKey,
                    child: RefreshIndicator(
                      onRefresh: _load,
                      child: ListView(
                        padding: EdgeInsets.fromLTRB(pad, 24, pad, 32),
                        children: [
                          AdminPageHeader(
                            title: 'Settings',
                            subtitle:
                                'Bill & KOT numbering, tax, charges, ordering, '
                                'payments & more.',
                            actions: [
                              AdminButton(
                                label: 'Refresh',
                                icon: Icons.refresh_rounded,
                                onPressed: _loading ? null : _load,
                              ),
                            ],
                          ),
                          const SizedBox(height: 18),
                          _buildTabBar(t),
                          const SizedBox(height: 20),
                          if (_loading && s == null)
                            const Padding(
                              padding: EdgeInsets.all(48),
                              child: Center(child: CircularProgressIndicator()),
                            )
                          else if (_loadError != null && s == null)
                            _ErrorBanner(
                              error: _loadError!,
                              onRetry: _load,
                            )
                          else if (s != null) ...[
                            if (_sqlMissing) ...[
                              const _SqlMissingBanner(),
                              const SizedBox(height: 16),
                            ],
                            if (_tabIndex == 2)
                              _buildDevicesTab(t)
                            else if (_tabIndex == 0)
                              SettingsNumberingTab(
                                settings: s,
                                deviceCode: _deviceSettings.deviceCode,
                                numberSeries: _numberSeries,
                                billPrefixController: _billPrefixCtrl,
                                takeawayPrefixController: _takeawayPrefixCtrl,
                                kotPrefixController: _kotPrefixCtrl,
                                deviceCodeController: _deviceCodeCtrl,
                                onSettingsChanged: (next) {
                                  _changedAreas.add('set.numbers');
                                  _updateSettings(next);
                                },
                                onDeviceCodeChanged: (code) {
                                  _changedAreas.add('set.numbers');
                                  _updateDeviceSettings(
                                    _deviceSettings.copyWith(deviceCode: code),
                                  );
                                },
                                isWide: isWide,
                              )
                            else
                              SettingsOtherTab(
                                settings: s,
                                deviceSettings: _deviceSettings,
                                gstinController: _gstinCtrl,
                                fssaiController: _fssaiCtrl,
                                serviceChargeController: _serviceChargeCtrl,
                                packingChargeController: _packingChargeCtrl,
                                maxDiscountController: _maxDiscountCtrl,
                                paidTableMinutesController: _paidTableMinCtrl,
                                upiIdController: _upiIdCtrl,
                                kotLateMinutesController: _kotLateMinCtrl,
                                offlineLoginDaysController:
                                    _offlineLoginDaysCtrl,
                                onSettingsChanged: (next) {
                                  _changedAreas.add('set.tax');
                                  _updateSettings(next);
                                },
                                onDeviceSettingsChanged: _updateDeviceSettings,
                                onGstinChanged: () => setState(() {
                                  _changedAreas.add('set.tax');
                                  _dirty = true;
                                }),
                                isWide: isWide,
                                serverSummary: _serverSummary,
                                onChangeServer: kIsWeb ? null : _changeServer,
                                localSchemaStatus: _localSchemaStatus,
                                checkingLocalSchema: _checkingSchema,
                                onCheckLocalSchema: _refreshLocalSchemaStatus,
                                onUpdateLocalSchema: _openLocalSchemaUpdate,
                              ),
                          ],
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            if (s != null && _tabIndex != 2)
              AdminSaveBar(
                dirty: _dirty,
                saving: _saving,
                onDiscard: _load,
                onSave: _save,
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildDevicesTab(AdminTokens t) {
    final monitor = activeLocalServerMonitor;
    if (monitor != null) {
      return ValueListenableBuilder<bool>(
        valueListenable: monitor.connected,
        builder: (context, ok, _) => ValueListenableBuilder<bool>(
          valueListenable: monitor.checking,
          builder: (context, checking, _) => AdminCard(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Remote Terminal (Live Connection Required)',
                  style: GoogleFonts.inter(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: t.text,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  ok
                      ? 'Connected directly to Main Server at ${monitor.host}:${monitor.port}. Nothing is stored locally.'
                      : 'Disconnected from Main Server at ${monitor.host}:${monitor.port}. All orders and edits are paused until connected.',
                  style: GoogleFonts.inter(fontSize: 13.5, color: t.muted),
                ),
                const SizedBox(height: 14),
                AdminButton(
                  label: checking ? 'Checking…' : 'Check server connection',
                  icon: Icons.wifi_tethering_rounded,
                  onPressed: checking
                      ? null
                      : () async {
                          final reachable = await monitor.checkNow();
                          if (!context.mounted) return;
                          if (reachable) {
                            AppFeedback.success(
                              context,
                              'Connected to ${monitor.host}:${monitor.port}',
                            );
                          } else {
                            AppFeedback.warn(context, monitor.disconnectedMessage);
                          }
                        },
                ),
              ],
            ),
          ),
        ),
      );
    }
    final engine = activeSyncEngine;
    if (engine == null) {
      return const AdminCard(
        padding: EdgeInsets.all(20),
        child: Text('Devices list is available in Local server mode.'),
      );
    }
    return ValueListenableBuilder<SyncSnapshot>(
      valueListenable: engine.status,
      builder: (context, snap, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DevicesTableCard(devices: snap.devices, subtitle: null),
          const SizedBox(height: 14),
          Align(
            alignment: Alignment.centerLeft,
            child: AdminButton(
              label: 'Open Sync & Offline',
              icon: Icons.sync_rounded,
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(builder: (_) => SyncScreen(engine: engine)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTabBar(AdminTokens t) {
    final hasDevicesTab =
        AppBootstrap.isLocalMode || AppBootstrap.syncEngineNotifier.value != null;
    final tabs = [
      (idx: 0, label: 'Bill & KOT numbers'),
      (idx: 1, label: 'Tax & other settings'),
      if (hasDevicesTab) (idx: 2, label: 'Devices'),
    ];
    return Container(
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: t.border)),
      ),
      child: Wrap(
        spacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          for (final tab in tabs)
            InkWell(
              onTap: () => setState(() => _tabIndex = tab.idx),
              child: Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 11,
                ),
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _tabIndex == tab.idx
                          ? AdminTokens.primary
                          : Colors.transparent,
                      width: 3,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      tab.label,
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                        color:
                            _tabIndex == tab.idx ? AdminTokens.primary : t.muted,
                      ),
                    ),
                    if (tab.idx == 1 &&
                        (_localSchemaStatus?.needsUpdate ?? false)) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 2,
                        ),
                        decoration: BoxDecoration(
                          color: t.accentTint,
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          'DB update',
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: t.accentText,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
            child: Text(
              'Printers, KOT routing & receipt layout are under Admin → Printing',
              style: GoogleFonts.inter(fontSize: 12, color: t.muted),
            ),
          ),
        ],
      ),
    );
  }
}

class _SqlMissingBanner extends StatelessWidget {
  const _SqlMissingBanner();

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    return AdminCard(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.storage_rounded, size: 22, color: t.accentText),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              'Showing defaults — Step 3 SQL has not been run in Supabase yet. '
              'You can preview numbering and save per-device settings now; run '
              '“Step 3 — Settings & Bill/KOT Numbering” in '
              'docs/superpowers/specs/2026-12-05-supabase-additive-changes.md '
              '(§11) to save restaurant-wide settings.',
              style: GoogleFonts.inter(
                fontSize: 13,
                height: 1.45,
                color: t.muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner({required this.error, required this.onRetry});

  final Object error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final t = AdminTokens.of(context);
    final isLocal = AppBootstrap.isLocalMode;
    return AdminCard(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Couldn’t load settings', style: adminHeadingStyle(t)),
          const SizedBox(height: 6),
          Text(
            isLocal
                ? 'Could not reach the local MySQL server. Check Wi-Fi and that MySQL is running.'
                : 'Check the internet connection and try again.',
            style: GoogleFonts.inter(fontSize: 13, color: t.muted),
          ),
          const SizedBox(height: 14),
          AdminButton(
            label: 'Retry',
            icon: Icons.refresh_rounded,
            onPressed: onRetry,
          ),
        ],
      ),
    );
  }
}
