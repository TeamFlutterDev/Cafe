import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/app_mode.dart';
import '../../core/local/local_db.dart';
import '../../core/local/local_setup.dart';
import '../../core/local/onboarding_store.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/first_letter_caps_formatter.dart';

typedef DiscoverServerFn =
    Future<ServerDiscoveryReport> Function(LocalDbConfig cfg);
typedef CreateDbAndInstallFn =
    Future<LocalDbConfig> Function(
      LocalDbConfig serverConfig, {
      required String databaseName,
    });
typedef InstallTablesFn = Future<void> Function(LocalDbConfig cfg);
typedef CreateMinimalCompanyFn =
    Future<String> Function(
      LocalDbConfig cfg, {
      required String companyName,
      required String companyCode,
      required bool hasGst,
      required String adminName,
      required String adminUsername,
      required String adminPassword,
    });
typedef AutoAssignDeviceFn =
    Future<RegisteredDevice> Function(
      LocalDbConfig cfg, {
      required String companyId,
      required bool desktop,
      required String platform,
      String? savedCompanyId,
      String? savedDeviceId,
    });
typedef FinishLocalConfigFn =
    Future<void> Function({
      required LocalDbConfig config,
      required String companyId,
      required RegisteredDevice device,
    });

/// Returned when Local Storage setup finishes and Login is ready to unlock.
class LocalSetupCompletionResult {
  const LocalSetupCompletionResult({
    required this.config,
    required this.companyId,
    required this.companyName,
    required this.device,
    required this.isFreshCompanySetup,
    this.prefillAdminUsername,
  });

  final LocalDbConfig config;
  final String companyId;
  final String companyName;
  final RegisteredDevice device;
  final bool isFreshCompanySetup;
  final String? prefillAdminUsername;

  String get statusSummary =>
      '${config.host}:${config.port} / ${config.database} · '
      '$companyName · ${device.name} (${device.code})';
}

/// Two-step Local Storage Setup dialog launched from the top of the Login
/// screen:
/// 1. Local MySQL connection & `information_schema` auto-discovery (handles
///    Error 1049 DB creation, 0-table schemas, single-restaurant auto-detect,
///    and multi-restaurant picker)
/// 2. Minimal Company & First Admin creation (only for brand-new/empty DBs),
///    followed by silent background device code assignment (`D1`/`P1`).
class LocalStorageSetupDialog extends StatefulWidget {
  const LocalStorageSetupDialog({
    super.key,
    this.onDiscoverServer,
    this.onCreateDatabaseAndInstall,
    this.onInstallTables,
    this.onCreateCompany,
    this.onAutoAssignDevice,
    this.onFinishLocal,
    this.onStartApp,
    this.onMarkOnboarding,
    this.isDesktopOverride,
  });

  final DiscoverServerFn? onDiscoverServer;
  final CreateDbAndInstallFn? onCreateDatabaseAndInstall;
  final InstallTablesFn? onInstallTables;
  final CreateMinimalCompanyFn? onCreateCompany;
  final AutoAssignDeviceFn? onAutoAssignDevice;
  final FinishLocalConfigFn? onFinishLocal;
  final Future<bool> Function()? onStartApp;
  final Future<void> Function(String companyId, {required bool fresh})?
  onMarkOnboarding;
  final bool? isDesktopOverride;

  static Future<LocalSetupCompletionResult?> show(
    BuildContext context,
  ) => showDialog<LocalSetupCompletionResult>(
    context: context,
    barrierDismissible: false,
    builder: (_) => Dialog(
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 20),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
        child: const LocalStorageSetupDialog(),
      ),
    ),
  );

  @override
  State<LocalStorageSetupDialog> createState() =>
      _LocalStorageSetupDialogState();
}

enum _SetupWizardStep { server, company }

class _LocalStorageSetupDialogState extends State<LocalStorageSetupDialog> {
  _SetupWizardStep _step = _SetupWizardStep.server;

  // Step 1: MySQL Server controls (NO DB name required upfront)
  final _hostCtrl = TextEditingController(text: '127.0.0.1');
  final _portCtrl = TextEditingController(text: '3306');
  final _userCtrl = TextEditingController(text: 'root');
  final _passCtrl = TextEditingController();
  final _manualDbCtrl = TextEditingController();
  final _newDbNameCtrl = TextEditingController();
  bool _showManualDb = false;

  // Step 2: Minimal Company & Admin
  final _coNameCtrl = TextEditingController();
  final _coCodeCtrl = TextEditingController();
  final _admNameCtrl = TextEditingController();
  final _admUserCtrl = TextEditingController(text: 'admin');
  final _admPassCtrl = TextEditingController();
  bool _hasGst = true;

  bool _busy = false;
  String? _busyAction;
  String? _error;
  ServerDiscoveryReport? _discovery;
  String? _activeDbName;
  bool _createNewInMulti = false;
  bool _joiningExisting = false;
  String? _selectedCompanyId;

  @override
  void initState() {
    super.initState();
    _prefillSaved();
  }

  Future<void> _prefillSaved() async {
    try {
      final saved = await AppModeStore.loadLocalConfig();
      if (!mounted || saved == null) return;
      _hostCtrl.text = saved.host;
      _portCtrl.text = '${saved.port}';
      _userCtrl.text = saved.user;
    } on Object {
      // Ignore when preferences aren't available in tests.
    }
  }

  @override
  void dispose() {
    for (final c in [
      _hostCtrl,
      _portCtrl,
      _userCtrl,
      _passCtrl,
      _manualDbCtrl,
      _newDbNameCtrl,
      _coNameCtrl,
      _coCodeCtrl,
      _admNameCtrl,
      _admUserCtrl,
      _admPassCtrl,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  bool get _isDesktopDevice {
    if (widget.isDesktopOverride != null) return widget.isDesktopOverride!;
    if (kIsWeb) return MediaQuery.sizeOf(context).width >= 800;
    return const {
      TargetPlatform.windows,
      TargetPlatform.macOS,
      TargetPlatform.linux,
    }.contains(defaultTargetPlatform);
  }

  LocalDbConfig _serverConfig({String database = ''}) => LocalDbConfig(
    host: _hostCtrl.text.trim(),
    port: int.tryParse(_portCtrl.text.trim()) ?? 3306,
    database: database,
    user: _userCtrl.text.trim(),
    password: _passCtrl.text,
  );

  Future<void> _runBusy(String action, Future<void> Function() task) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = action;
      _error = null;
    });
    try {
      await task();
    } on LocalDbException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _error =
              'MySQL took too long to respond. Verify IP, port 3306, and firewall.',
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _busyAction = null;
        });
      }
    }
  }

  Future<void> _connectAndDiscover({String? explicitDb}) =>
      _runBusy('discover', () async {
        final host = _hostCtrl.text.trim();
        final user = _userCtrl.text.trim();
        if (host.isEmpty || user.isEmpty) {
          throw const LocalDbException(
            'Enter Server Address (IP) and MySQL User to connect.',
          );
        }
        final dbInput =
            explicitDb ?? (_showManualDb ? _manualDbCtrl.text.trim() : '');
        final fn = widget.onDiscoverServer ?? LocalSetup.discoverServer;
        final report = await fn(
          _serverConfig(database: dbInput),
        ).timeout(const Duration(seconds: 20));
        if (!mounted) return;
        setState(() {
          _discovery = report;
          _createNewInMulti = false;
          if (report.outcome == DatabaseDiscoveryOutcome.singleRestaurant ||
              report.outcome == DatabaseDiscoveryOutcome.multipleRestaurants ||
              report.outcome ==
                  DatabaseDiscoveryOutcome.schemaInstalledNoCompany) {
            _activeDbName = report.primaryDb?.name;
          } else if (report.outcome == DatabaseDiscoveryOutcome.emptyDatabase) {
            _activeDbName = report.emptyDbs.first.name;
          } else {
            _activeDbName = dbInput.isNotEmpty ? dbInput : null;
            if (report.requestedManualDatabase != null &&
                _newDbNameCtrl.text.isEmpty) {
              _newDbNameCtrl.text = report.requestedManualDatabase!;
            }
          }
        });
      });

  Future<void> _createDbAndInstallTables() => _runBusy('create_db', () async {
    final dbName = _newDbNameCtrl.text.trim();
    if (dbName.isEmpty) {
      throw const LocalDbException(
        'Enter a Database Name (e.g. spice_garden_pos).',
      );
    }
    final fn =
        widget.onCreateDatabaseAndInstall ??
        LocalSetup.createDatabaseAndInstallTables;
    await fn(
      _serverConfig(),
      databaseName: dbName,
    ).timeout(const Duration(seconds: 30));

    final discoverFn = widget.onDiscoverServer ?? LocalSetup.discoverServer;
    final report = await discoverFn(
      _serverConfig(database: dbName),
    ).timeout(const Duration(seconds: 20));
    if (!mounted) return;
    setState(() {
      _discovery = report;
      _activeDbName = dbName;
      _createNewInMulti = false;
      _step = _SetupWizardStep.company;
    });
  });

  Future<void> _installTablesInto(String dbName) =>
      _runBusy('install_tables', () async {
        final installFn = widget.onInstallTables ?? LocalSetup.installSchema;
        await installFn(
          _serverConfig(database: dbName),
        ).timeout(const Duration(seconds: 30));

        final discoverFn = widget.onDiscoverServer ?? LocalSetup.discoverServer;
        final report = await discoverFn(
          _serverConfig(database: dbName),
        ).timeout(const Duration(seconds: 20));
        if (!mounted) return;
        setState(() {
          _discovery = report;
          _activeDbName = dbName;
          _createNewInMulti = false;
          if (report.outcome ==
              DatabaseDiscoveryOutcome.schemaInstalledNoCompany) {
            _step = _SetupWizardStep.company;
          }
        });
      });

  /// The restaurant the user picked in [db]. With one restaurant it is that
  /// restaurant; with several it is the picked one, or null until one is picked.
  CompanyOption? _pickedCompany(DiscoveredDatabase db) {
    if (db.companies.length < 2) {
      return db.companies.isEmpty ? null : db.companies.first;
    }
    for (final c in db.companies) {
      if (c.id == _selectedCompanyId) return c;
    }
    return null;
  }

  /// Whether the "use this restaurant" button may be pressed for [db].
  bool _canUseDb(DiscoveredDatabase db) =>
      db.companies.length < 2 || _pickedCompany(db) != null;

  /// Restaurant cards shown when [db] holds two or more restaurants.
  List<Widget> _companyChooser(DiscoveredDatabase db) {
    if (db.companies.length < 2) return const [];
    return [
      const SizedBox(height: 12),
      Text(
        'Which restaurant does this device use?',
        style: GoogleFonts.outfit(fontSize: 14, fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 8),
      for (final c in db.companies) ...[
        _DbPickCard(
          title:
              '${c.name ?? c.id}${(c.code ?? '').isNotEmpty ? ' (${c.code})' : ''}',
          subtitle: 'Restaurant in database "${db.name}"',
          selected: _pickedCompany(db)?.id == c.id,
          onTap: _busy ? null : () => setState(() => _selectedCompanyId = c.id),
        ),
        const SizedBox(height: 8),
      ],
    ];
  }

  Future<void> _useExistingRestaurant(DiscoveredDatabase target) =>
      _runBusy('use_existing', () async {
        final picked = _pickedCompany(target);
        if (target.companies.length > 1 && picked == null) {
          throw const LocalDbException('Select a restaurant first.');
        }
        var companyId = picked?.id ?? target.companyId ?? '';
        final cfg = _serverConfig(database: target.name);
        if (companyId.isEmpty) {
          final db = LocalDb(cfg, poolSize: 1);
          try {
            final row = await db.one(
              'SELECT id FROM company_master ORDER BY created_at LIMIT 1',
            );
            companyId = (row?['id'] as String?) ?? '';
          } finally {
            await db.close();
          }
        }
        if (companyId.isEmpty) {
          throw const LocalDbException('No restaurant found in this database.');
        }
        _joiningExisting = true;
        await _completeDeviceAndSave(
          cfg: cfg,
          companyId: companyId,
          companyName: picked?.name ?? target.companyName ?? target.name,
          isFreshCompany: false,
        );
      });

  Future<void> _createMinimalCompany() => _runBusy('create_company', () async {
    final coName = _coNameCtrl.text.trim();
    final coCode = _coCodeCtrl.text.trim();
    final admName = _admNameCtrl.text.trim().isEmpty
        ? 'Admin'
        : _admNameCtrl.text.trim();
    final admUser = _admUserCtrl.text.trim();
    final admPass = _admPassCtrl.text;

    if (coName.isEmpty) {
      throw const LocalDbException('Enter Restaurant / Cafe Name.');
    }
    if (coCode.isEmpty) {
      throw const LocalDbException('Enter Short Code (letters & numbers).');
    }
    if (admUser.length < 3) {
      throw const LocalDbException(
        'Admin username needs at least 3 characters.',
      );
    }
    if (admPass.length < 6) {
      throw const LocalDbException(
        'Admin password needs at least 6 characters.',
      );
    }

    final dbName = _activeDbName ?? '';
    if (dbName.isEmpty) {
      throw const LocalDbException('Select or create a database first.');
    }
    final cfg = _serverConfig(database: dbName);

    final String companyId;
    if (widget.onCreateCompany != null) {
      companyId = await widget
          .onCreateCompany!(
            cfg,
            companyName: coName,
            companyCode: coCode,
            hasGst: _hasGst,
            adminName: admName,
            adminUsername: admUser,
            adminPassword: admPass,
          )
          .timeout(const Duration(seconds: 20));
    } else {
      final db = LocalDb(cfg, poolSize: 1);
      try {
        companyId = await LocalSetup.createRestaurant(
          db,
          companyName: coName,
          companyCode: coCode,
          hasGst: _hasGst,
          adminName: admName,
          adminUsername: admUser,
          adminPassword: admPass,
        ).timeout(const Duration(seconds: 20));
      } finally {
        await db.close();
      }
    }

    _joiningExisting = false;
    await _completeDeviceAndSave(
      cfg: cfg,
      companyId: companyId,
      companyName: coName,
      isFreshCompany: true,
      prefillUsername: admUser,
    );
  });

  Future<void> _completeDeviceAndSave({
    required LocalDbConfig cfg,
    required String companyId,
    required String companyName,
    required bool isFreshCompany,
    String? prefillUsername,
  }) async {
    final desktop = _isDesktopDevice;
    final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;

    String? savedCo;
    String? savedDev;
    try {
      savedCo = await AppModeStore.loadCompanyId();
      savedDev = await AppModeStore.loadDeviceId();
    } on Object {
      // Ignore if preferences unavailable in tests.
    }

    final RegisteredDevice device;
    if (widget.onAutoAssignDevice != null) {
      device = await widget
          .onAutoAssignDevice!(
            cfg,
            companyId: companyId,
            desktop: desktop,
            platform: platform,
            savedCompanyId: savedCo,
            savedDeviceId: savedDev,
          )
          .timeout(const Duration(seconds: 20));
    } else {
      final db = LocalDb(cfg, poolSize: 1);
      try {
        device = await LocalSetup.autoAssignDevice(
          db,
          companyId: companyId,
          desktop: desktop,
          platform: platform,
          savedCompanyId: savedCo,
          savedDeviceId: savedDev,
        ).timeout(const Duration(seconds: 20));
      } finally {
        await db.close();
      }
    }

    await (widget.onFinishLocal ?? AppBootstrap.finishLocalSetup)(
      config: cfg,
      companyId: companyId,
      device: device,
    ).timeout(const Duration(seconds: 20));

    if (widget.onMarkOnboarding != null) {
      await widget.onMarkOnboarding!(companyId, fresh: isFreshCompany);
    } else if (isFreshCompany) {
      await OnboardingStore.markFreshSetup(companyId);
    } else {
      await OnboardingStore.markExistingSetup(companyId);
    }

    await (widget.onStartApp ?? AppBootstrap.start)().timeout(
      const Duration(seconds: 20),
    );

    if (!mounted) return;
    Navigator.of(context).pop(
      LocalSetupCompletionResult(
        config: cfg,
        companyId: companyId,
        companyName: companyName,
        device: device,
        isFreshCompanySetup: isFreshCompany,
        prefillAdminUsername: prefillUsername,
      ),
    );
  }

  void _clearDiscovery() {
    if (_discovery != null || _error != null) {
      setState(() {
        _discovery = null;
        _error = null;
        _createNewInMulti = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showCompanyBadge =
        _step == _SetupWizardStep.company ||
        (!_joiningExisting &&
            _discovery?.outcome != DatabaseDiscoveryOutcome.singleRestaurant &&
            (_discovery?.outcome !=
                    DatabaseDiscoveryOutcome.multipleRestaurants ||
                _createNewInMulti));

    return Scaffold(
      backgroundColor: cs.surface,
      body: Column(
        children: [
          // Top Stepper Header
          Container(
            padding: const EdgeInsets.fromLTRB(18, 14, 10, 14),
            decoration: BoxDecoration(
              border: Border(bottom: BorderSide(color: cs.outlineVariant)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _StepBadge(
                        label: '1. MySQL & DB',
                        active: _step == _SetupWizardStep.server,
                        done: _step == _SetupWizardStep.company,
                      ),
                      if (showCompanyBadge)
                        _StepBadge(
                          label: '2. Company & Admin',
                          active: _step == _SetupWizardStep.company,
                          done: false,
                        ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Close setup',
                  onPressed: _busy ? null : () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),

          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: switch (_step) {
                _SetupWizardStep.server => _buildServerStep(context),
                _SetupWizardStep.company => _buildCompanyStep(context),
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildServerStep(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final discovery = _discovery;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          'Connect to Local MySQL',
          style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Enter IP, Port, and MySQL login — existing databases are auto-detected automatically.',
          style: GoogleFonts.outfit(fontSize: 13, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _hostCtrl,
                enabled: !_busy,
                onChanged: (_) => _clearDiscovery(),
                decoration: const InputDecoration(
                  labelText: 'Server Address (IP)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _portCtrl,
                enabled: !_busy,
                keyboardType: TextInputType.number,
                onChanged: (_) => _clearDiscovery(),
                decoration: const InputDecoration(
                  labelText: 'Port',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _userCtrl,
                enabled: !_busy,
                onChanged: (_) => _clearDiscovery(),
                decoration: const InputDecoration(
                  labelText: 'MySQL User',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _passCtrl,
                enabled: !_busy,
                obscureText: true,
                onChanged: (_) => _clearDiscovery(),
                decoration: const InputDecoration(
                  labelText: 'MySQL Password (Optional)',
                  hintText: 'Blank if none',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() => _showManualDb = !_showManualDb),
            icon: Icon(
              _showManualDb ? Icons.expand_less : Icons.settings_outlined,
              size: 16,
            ),
            label: const Text(
              'Restricted MySQL user? Specify database name manually',
              style: TextStyle(fontSize: 12.5),
            ),
          ),
        ),
        if (_showManualDb) ...[
          const SizedBox(height: 4),
          TextField(
            controller: _manualDbCtrl,
            enabled: !_busy,
            onChanged: (_) => _clearDiscovery(),
            decoration: const InputDecoration(
              labelText: 'Manual Database Name (Optional)',
              hintText: 'Leave blank for auto-discovery',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
        ],
        const SizedBox(height: 8),
        FilledButton.tonalIcon(
          onPressed: _busy ? null : () => _connectAndDiscover(),
          icon: _busyAction == 'discover'
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.radar_rounded),
          label: const Text('Connect & Auto-Detect Restaurant'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _StatusBanner(text: _error!, isError: true),
        ],
        if (discovery != null) ...[
          const SizedBox(height: 14),
          ..._buildDiscoveryResult(context, discovery),
        ],
      ],
    );
  }

  List<Widget> _buildDiscoveryResult(
    BuildContext context,
    ServerDiscoveryReport report,
  ) {
    final outcome = _createNewInMulti
        ? DatabaseDiscoveryOutcome.noDatabaseFound
        : report.outcome;

    switch (outcome) {
      case DatabaseDiscoveryOutcome.singleRestaurant:
        final r = report.primaryDb!;
        final ignoredText = report.ignoredOtherDbs.isNotEmpty
            ? ' · Ignored unrelated DBs (${report.ignoredOtherDbs.take(3).join(', ')})'
            : '';
        return [
          _StatusBanner(
            isOk: true,
            text:
                'Connected to MySQL ${report.serverVersion} in ${report.latencyMs} ms$ignoredText.\n'
                '${r.companies.length > 1 ? 'Found ${r.companies.length} restaurants in this database.' : 'Auto-detected restaurant: ${r.companyName ?? r.name}${(r.companyCode ?? '').isNotEmpty ? ' (${r.companyCode})' : ''}'} '
                '[DB: ${r.name}]${r.companies.length > 1 ? '' : ' — no DB name entry needed!'}',
          ),
          if (r.schemaOutdated) ...[
            const SizedBox(height: 10),
            FilledButton.icon(
              onPressed: _busy ? null : () => _installTablesInto(r.name),
              icon: const Icon(Icons.system_update_alt_rounded),
              label: Text('Update Tables in "${r.name}"'),
            ),
          ],
          ..._companyChooser(r),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy || !_canUseDb(r)
                ? null
                : () => _useExistingRestaurant(r),
            icon: _busyAction == 'use_existing'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.arrow_forward_rounded),
            label: const Text('Use This Restaurant & Unlock Login'),
          ),
        ];

      case DatabaseDiscoveryOutcome.multipleRestaurants:
        final chosen = report.rasaBhojanDbs.firstWhere(
          (d) => d.name == _activeDbName,
          orElse: () => report.rasaBhojanDbs.first,
        );
        return [
          _StatusBanner(
            isOk: true,
            text:
                'Found ${report.rasaBhojanDbs.length} RasaBhojan databases on MySQL ${report.serverVersion}. '
                'Select which restaurant this device connects to:',
          ),
          const SizedBox(height: 10),
          for (final db in report.rasaBhojanDbs) ...[
            _DbPickCard(
              title:
                  '${db.companyName ?? db.name}${(db.companyCode ?? '').isNotEmpty ? ' (${db.companyCode})' : ''}',
              subtitle:
                  'DB: ${db.name} · ${db.itemCount} items, ${db.tableMasterCount} tables',
              selected: chosen.name == db.name,
              onTap: _busy
                  ? null
                  : () => setState(() => _activeDbName = db.name),
            ),
            const SizedBox(height: 8),
          ],
          _DbPickCard(
            title: '+ Create a New Database',
            subtitle:
                'Set up another brand-new restaurant on this MySQL server',
            selected: false,
            accentBadge: 'New DB',
            onTap: _busy
                ? null
                : () => setState(() => _createNewInMulti = true),
          ),
          ..._companyChooser(chosen),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy || !_canUseDb(chosen)
                ? null
                : () => _useExistingRestaurant(chosen),
            icon: _busyAction == 'use_existing'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.arrow_forward_rounded),
            label: Text(
              'Use "${_pickedCompany(chosen)?.name ?? chosen.companyName ?? chosen.name}" & Unlock Login',
            ),
          ),
        ];

      case DatabaseDiscoveryOutcome.emptyDatabase:
        final active = report.emptyDbs.firstWhere(
          (d) => d.name == _activeDbName,
          orElse: () => report.emptyDbs.first,
        );
        return [
          _StatusBanner(
            text:
                'Connected to MySQL ${report.serverVersion}. Found empty database schema with 0 tables — install RasaBhojan tables:',
          ),
          const SizedBox(height: 10),
          for (final db in report.emptyDbs) ...[
            _DbPickCard(
              title: db.name,
              subtitle: 'Empty schema · 0 tables installed',
              selected: active.name == db.name,
              accentBadge: 'Empty DB',
              onTap: _busy
                  ? null
                  : () => setState(() => _activeDbName = db.name),
            ),
            const SizedBox(height: 8),
          ],
          FilledButton.icon(
            onPressed: _busy ? null : () => _installTablesInto(active.name),
            icon: _busyAction == 'install_tables'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_done_rounded),
            label: Text(
              'Install Database Tables in "${active.name}" (1-Click)',
            ),
          ),
          const SizedBox(height: 6),
          TextButton(
            onPressed: _busy
                ? null
                : () => setState(() => _createNewInMulti = true),
            child: const Text('+ Create a brand-new database instead'),
          ),
        ];

      case DatabaseDiscoveryOutcome.schemaInstalledNoCompany:
        final readyDb = report.primaryDb!;
        return [
          _StatusBanner(
            isOk: true,
            text:
                'Database "${readyDb.name}" has tables installed (schema v${readyDb.schemaVersion}), but 0 restaurants registered yet.',
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy
                ? null
                : () => setState(() {
                    _activeDbName = readyDb.name;
                    _step = _SetupWizardStep.company;
                  }),
            icon: const Icon(Icons.arrow_forward_rounded),
            label: const Text('Next: Company & Admin'),
          ),
        ];

      case DatabaseDiscoveryOutcome.noDatabaseFound:
        return [
          _StatusBanner(
            text: _createNewInMulti
                ? 'Create an additional RasaBhojan database on this MySQL server:'
                : 'No existing RasaBhojan database found on MySQL ${report.serverVersion}. Enter a database name below to create DB & install tables in 1 click:',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _newDbNameCtrl,
            enabled: !_busy,
            decoration: const InputDecoration(
              labelText: 'New Database Name',
              hintText: 'e.g. spice_garden_pos',
              border: OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _createDbAndInstallTables,
            icon: _busyAction == 'create_db'
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.bolt_rounded),
            label: const Text('Create Database & Install All Tables (1-Click)'),
          ),
          if (_createNewInMulti) ...[
            const SizedBox(height: 6),
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() => _createNewInMulti = false),
              child: const Text('← Back to detected restaurants'),
            ),
          ],
        ];
    }
  }

  Widget _buildCompanyStep(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusBanner(
          isOk: true,
          text:
              'Database "${_activeDbName ?? ''}" is ready! Enter minimal restaurant & first admin details to unlock Login. Device code (D1/P1) is assigned automatically.',
        ),
        const SizedBox(height: 14),
        Text(
          'Create Restaurant & First Admin',
          style: GoogleFonts.outfit(fontSize: 20, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          'Address, GSTIN & menu items can be completed right after sign-in.',
          style: GoogleFonts.outfit(fontSize: 13, color: cs.onSurfaceVariant),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              flex: 2,
              child: TextField(
                controller: _coNameCtrl,
                enabled: !_busy,
                inputFormatters: [FirstLetterCapsFormatter()],
                decoration: const InputDecoration(
                  labelText: 'Restaurant / Cafe Name',
                  hintText: 'e.g. Spice Garden Cafe',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _coCodeCtrl,
                enabled: !_busy,
                textCapitalization: TextCapitalization.characters,
                decoration: const InputDecoration(
                  labelText: 'Short Code',
                  hintText: 'e.g. SGC',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Charges GST?'),
          subtitle: const Text(
            'GSTIN & tax slabs can be completed after login in Company Master',
          ),
          value: _hasGst,
          onChanged: _busy ? null : (v) => setState(() => _hasGst = v),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _admNameCtrl,
          enabled: !_busy,
          inputFormatters: [FirstLetterCapsFormatter()],
          decoration: const InputDecoration(
            labelText: 'Admin Full Name',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: _admUserCtrl,
                enabled: !_busy,
                decoration: const InputDecoration(
                  labelText: 'Admin Username',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _admPassCtrl,
                enabled: !_busy,
                obscureText: true,
                decoration: const InputDecoration(
                  labelText: 'Admin Password (6+ chars)',
                  border: OutlineInputBorder(),
                ),
              ),
            ),
          ],
        ),
        if (_error != null) ...[
          const SizedBox(height: 12),
          _StatusBanner(text: _error!, isError: true),
        ],
        const SizedBox(height: 16),
        Row(
          children: [
            TextButton(
              onPressed: _busy
                  ? null
                  : () => setState(() {
                      _error = null;
                      _step = _SetupWizardStep.server;
                    }),
              child: const Text('Back'),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: _busy ? null : _createMinimalCompany,
              icon: _busyAction == 'create_company'
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(
                        strokeWidth: 2,
                        color: Colors.white,
                      ),
                    )
                  : const Icon(Icons.lock_open_rounded),
              label: const Text('Create & Unlock Login'),
            ),
          ],
        ),
      ],
    );
  }
}

class _StepBadge extends StatelessWidget {
  const _StepBadge({
    required this.label,
    required this.active,
    required this.done,
  });

  final String label;
  final bool active;
  final bool done;

  @override
  Widget build(BuildContext context) {
    final bg = active
        ? AppColors.primaryOrange.withValues(alpha: 0.14)
        : (done
              ? AppColors.success.withValues(alpha: 0.14)
              : Theme.of(context).colorScheme.surfaceContainerHighest);
    final fg = active
        ? AppColors.primaryOrange
        : (done
              ? AppColors.success
              : Theme.of(context).colorScheme.onSurfaceVariant);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(
          color: (active || done)
              ? fg.withValues(alpha: 0.35)
              : Colors.transparent,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: fg),
      ),
    );
  }
}

class _StatusBanner extends StatelessWidget {
  const _StatusBanner({
    required this.text,
    this.isOk = false,
    this.isError = false,
  });

  final String text;
  final bool isOk;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    final color = isError
        ? AppColors.error
        : (isOk ? AppColors.success : AppColors.warning);
    final icon = isError
        ? Icons.error_outline_rounded
        : (isOk
              ? Icons.check_circle_outline_rounded
              : Icons.warning_amber_rounded);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.32)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: color, size: 18),
          const SizedBox(width: 9),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(fontSize: 12.5, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}

class _DbPickCard extends StatelessWidget {
  const _DbPickCard({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    this.accentBadge,
  });

  final String title;
  final String subtitle;
  final bool selected;
  final VoidCallback? onTap;
  final String? accentBadge;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: selected
              ? AppColors.primaryOrange.withValues(alpha: 0.08)
              : cs.surfaceContainerLowest,
          border: Border.all(
            color: selected ? AppColors.primaryOrange : cs.outlineVariant,
            width: selected ? 1.6 : 1,
          ),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    subtitle,
                    style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: selected
                    ? AppColors.primaryOrange
                    : AppColors.primaryOrange.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                accentBadge ?? (selected ? 'Selected' : 'Select'),
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: FontWeight.w700,
                  color: selected ? Colors.white : AppColors.primaryOrange,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
