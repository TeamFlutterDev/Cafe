import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../core/local/app_bootstrap.dart';
import '../../core/local/app_mode.dart';
import '../../core/local/local_db.dart';
import '../../core/local/local_setup.dart';
import '../../core/theme/app_colors.dart';
import '../../core/utils/first_letter_caps_formatter.dart';
import 'setup_pin_dialog.dart';

typedef SetupTestConnectionFn = Future<ConnectionReport> Function(
  LocalDbConfig config,
);
typedef SetupInstallSchemaFn = Future<void> Function(LocalDbConfig config);
typedef SetupCreateRestaurantFn = Future<({String companyId, List<RegisteredDevice> devices})>
    Function(
      LocalDbConfig config, {
      required String companyName,
      required String companyCode,
      required bool hasGst,
      required String adminName,
      required String adminUsername,
      required String adminPassword,
    });
typedef SetupUseExistingFn = Future<({String companyId, List<RegisteredDevice> devices})>
    Function(LocalDbConfig config);
typedef SetupRegisterDeviceFn = Future<RegisteredDevice> Function(
  LocalDbConfig config, {
  required String companyId,
  required String name,
  required bool desktop,
  required String platform,
});
typedef SetupReuseDeviceFn = Future<RegisteredDevice> Function(
  LocalDbConfig config, {
  required String deviceId,
  required String name,
  required String platform,
});
typedef SetupProvisionAppUserFn = Future<LocalDbConfig> Function(
  LocalDbConfig adminConfig, {
  required String appUser,
  required String appPassword,
});
typedef SetupChooseCloudFn = Future<void> Function();
typedef SetupFinishLocalFn = Future<void> Function({
  required LocalDbConfig config,
  required String companyId,
  required RegisteredDevice device,
});

/// First-launch setup: pick Cloud or the restaurant's own server (Local).
/// Cloud finishes at once. Local goes: our team's PIN → server details and
/// "Test connection" (installing the tables / creating the restaurant on a
/// brand-new server) → register this device → summary.
class SetupFlow extends StatefulWidget {
  const SetupFlow({
    super.key,
    required this.onDone,
    this.onCancel,
    this.onChooseCloud,
    this.onTestConnection,
    this.onInstallSchema,
    this.onCreateRestaurant,
    this.onUseExistingRestaurant,
    this.onRegisterDevice,
    this.onReuseDevice,
    this.onProvisionAppUser,
    this.onFinishLocal,
    this.savedCompanyId,
    this.savedDeviceId,
  });

  /// Called once the choice is saved; the app then starts normally.
  final VoidCallback onDone;

  /// Set when an already set-up device is changing server; null on first launch.
  final VoidCallback? onCancel;
  final SetupChooseCloudFn? onChooseCloud;
  final SetupTestConnectionFn? onTestConnection;
  final SetupInstallSchemaFn? onInstallSchema;
  final SetupCreateRestaurantFn? onCreateRestaurant;
  final SetupUseExistingFn? onUseExistingRestaurant;
  final SetupRegisterDeviceFn? onRegisterDevice;
  final SetupReuseDeviceFn? onReuseDevice;
  final SetupProvisionAppUserFn? onProvisionAppUser;
  final SetupFinishLocalFn? onFinishLocal;
  final String? savedCompanyId;
  final String? savedDeviceId;

  @override
  State<SetupFlow> createState() => _SetupFlowState();
}

enum _Step { welcome, pin, server, device, done }

class _SetupFlowState extends State<SetupFlow> {
  _Step _step = _Step.welcome;
  LocalDbConfig? _config;
  String? _companyId;
  List<RegisteredDevice> _existingDevices = const [];
  RegisteredDevice? _registeredDevice;
  bool _choosingCloud = false;

  Future<void> _chooseCloud() async {
    if (_choosingCloud) return;
    setState(() => _choosingCloud = true);
    try {
      await (widget.onChooseCloud ?? AppBootstrap.chooseCloud)().timeout(
        const Duration(seconds: 15),
      );
      if (mounted) widget.onDone();
    } on Object catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.toString())),
        );
      }
    } finally {
      if (mounted) setState(() => _choosingCloud = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: switch (_step) {
                _Step.welcome => _Welcome(
                  onCancel: widget.onCancel,
                  onCloud: _chooseCloud,
                  onLocal: () => setState(() => _step = _Step.pin),
                  choosingCloud: _choosingCloud,
                ),
                _Step.pin => SetupPinPad(
                  onCancel: () => setState(() => _step = _Step.welcome),
                  onVerified: () => setState(() => _step = _Step.server),
                ),
                _Step.server => _ServerStep(
                  onBack: () => setState(() => _step = _Step.welcome),
                  onTestConnection: widget.onTestConnection,
                  onInstallSchema: widget.onInstallSchema,
                  onCreateRestaurant: widget.onCreateRestaurant,
                  onUseExistingRestaurant: widget.onUseExistingRestaurant,
                  onReady: (config, companyId, devices) => setState(() {
                    _config = config;
                    _companyId = companyId;
                    _existingDevices = devices;
                    _step = _Step.device;
                  }),
                ),
                _Step.device => _DeviceStep(
                  config: _config!,
                  companyId: _companyId!,
                  existingDevices: _existingDevices,
                  onRegisterDevice: widget.onRegisterDevice,
                  onReuseDevice: widget.onReuseDevice,
                  onProvisionAppUser: widget.onProvisionAppUser,
                  onFinishLocal: widget.onFinishLocal,
                  savedCompanyId: widget.savedCompanyId,
                  savedDeviceId: widget.savedDeviceId,
                  onBack: () => setState(() => _step = _Step.server),
                  onRegistered: (device) => setState(() {
                    _registeredDevice = device;
                    _step = _Step.done;
                  }),
                ),
                _Step.done => _DoneStep(
                  device: _registeredDevice!,
                  onContinue: widget.onDone,
                ),
              },
            ),
          ),
        ),
      ),
    );
  }
}

// ─── Shared bits ─────────────────────────────────────────────────────────────

class _Heading extends StatelessWidget {
  const _Heading(this.title, this.subtitle);
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.headlineSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      ),
      const SizedBox(height: 6),
      Text(
        subtitle,
        style: Theme.of(context).textTheme.bodyMedium?.copyWith(
          color: AppColors.textWhiteMuted,
        ),
      ),
      const SizedBox(height: 20),
    ],
  );
}

class _Message extends StatelessWidget {
  const _Message(this.text, {required this.ok});
  final String text;
  final bool ok;

  @override
  Widget build(BuildContext context) {
    final color = ok ? AppColors.success : AppColors.error;
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Text(text),
    );
  }
}

// ─── Welcome ─────────────────────────────────────────────────────────────────

class _Welcome extends StatelessWidget {
  const _Welcome({
    required this.onCloud,
    required this.onLocal,
    this.onCancel,
    this.choosingCloud = false,
  });
  final VoidCallback? onCancel;
  final VoidCallback onCloud;
  final VoidCallback onLocal;
  final bool choosingCloud;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const _Heading(
          'Welcome to RasaBhojan',
          'Where is your restaurant data kept?',
        ),
        _ChoiceCard(
          icon: Icons.cloud_outlined,
          title: 'Cloud',
          text: 'The usual sign-in. Nothing changes.',
          loading: choosingCloud,
          onTap: choosingCloud ? null : onCloud,
        ),
        if (!kIsWeb) ...[
          const SizedBox(height: 12),
          _ChoiceCard(
            icon: Icons.storage_outlined,
            title: 'Local server',
            text: "The restaurant's own computer. Needs our team's PIN.",
            onTap: choosingCloud ? null : onLocal,
          ),
        ],
        if (onCancel != null) ...[
          const SizedBox(height: 12),
          TextButton(
            onPressed: choosingCloud ? null : onCancel,
            child: const Text('Cancel and keep the current server'),
          ),
        ],
      ],
    );
  }
}

class _ChoiceCard extends StatelessWidget {
  const _ChoiceCard({
    required this.icon,
    required this.title,
    required this.text,
    required this.onTap,
    this.loading = false,
  });
  final IconData icon;
  final String title;
  final String text;
  final VoidCallback? onTap;
  final bool loading;

  @override
  Widget build(BuildContext context) => Card(
    child: ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      leading: Icon(icon, size: 30, color: AppColors.primaryAmber),
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w700)),
      subtitle: Text(text),
      trailing: loading
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          : const Icon(Icons.chevron_right),
      onTap: onTap,
    ),
  );
}

// ─── Server details ──────────────────────────────────────────────────────────

class _ServerStep extends StatefulWidget {
  const _ServerStep({
    required this.onBack,
    required this.onReady,
    this.onTestConnection,
    this.onInstallSchema,
    this.onCreateRestaurant,
    this.onUseExistingRestaurant,
  });

  final VoidCallback onBack;
  final void Function(
    LocalDbConfig config,
    String companyId,
    List<RegisteredDevice> devices,
  ) onReady;
  final SetupTestConnectionFn? onTestConnection;
  final SetupInstallSchemaFn? onInstallSchema;
  final SetupCreateRestaurantFn? onCreateRestaurant;
  final SetupUseExistingFn? onUseExistingRestaurant;

  @override
  State<_ServerStep> createState() => _ServerStepState();
}

class _ServerStepState extends State<_ServerStep> {
  final _host = TextEditingController(text: '127.0.0.1');
  final _port = TextEditingController(text: '3306');
  final _database = TextEditingController(text: 'cafe');
  final _user = TextEditingController(text: 'root');
  final _password = TextEditingController();

  final _restaurant = TextEditingController();
  final _code = TextEditingController();
  final _adminName = TextEditingController();
  final _adminUser = TextEditingController();
  final _adminPass = TextEditingController();
  bool _hasGst = true;

  bool _busy = false;
  String? _busyAction;
  String? _error;
  ConnectionReport? _report;

  @override
  void initState() {
    super.initState();
    _prefillSaved();
  }

  Future<void> _prefillSaved() async {
    try {
      final saved = await AppModeStore.loadLocalConfig();
      if (!mounted || saved == null) return;
      _host.text = saved.host;
      _port.text = '${saved.port}';
      _database.text = saved.database;
      _user.text = saved.user;
    } on Object {
      // Ignore in tests or when preferences aren't initialized yet.
    }
  }

  @override
  void dispose() {
    for (final c in [
      _host,
      _port,
      _database,
      _user,
      _password,
      _restaurant,
      _code,
      _adminName,
      _adminUser,
      _adminPass,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  LocalDbConfig get _config => LocalDbConfig(
    host: _host.text.trim(),
    port: int.tryParse(_port.text.trim()) ?? 3306,
    database: _database.text.trim(),
    user: _user.text.trim(),
    password: _password.text,
  );

  Future<void> _run(String action, Future<void> Function() job) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _busyAction = action;
      _error = null;
    });
    try {
      await job();
    } on LocalDbException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _error = 'Server took too long to respond. Please try again.',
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

  Future<ConnectionReport> _callTest(LocalDbConfig cfg) =>
      (widget.onTestConnection ?? LocalSetup.testConnection)(
        cfg,
      ).timeout(const Duration(seconds: 20));

  Future<void> _test() => _run('test', () async {
    if (_host.text.trim().isEmpty ||
        _database.text.trim().isEmpty ||
        _user.text.trim().isEmpty) {
      throw const LocalDbException(
        'Enter the server address, database name, and user name.',
      );
    }
    final report = await _callTest(_config);
    if (mounted) setState(() => _report = report);
  });

  Future<void> _install() => _run('install', () async {
    final installFn = widget.onInstallSchema ?? LocalSetup.installSchema;
    await installFn(_config).timeout(const Duration(seconds: 30));
    final report = await _callTest(_config);
    if (mounted) setState(() => _report = report);
  });

  Future<void> _createRestaurant() => _run('create', () async {
    if (widget.onCreateRestaurant != null) {
      final res = await widget.onCreateRestaurant!(
        _config,
        companyName: _restaurant.text,
        companyCode: _code.text,
        hasGst: _hasGst,
        adminName: _adminName.text.trim().isEmpty
            ? 'Admin'
            : _adminName.text.trim(),
        adminUsername: _adminUser.text,
        adminPassword: _adminPass.text,
      ).timeout(const Duration(seconds: 20));
      if (mounted) widget.onReady(_config, res.companyId, res.devices);
      return;
    }
    final db = LocalDb(_config, poolSize: 1);
    try {
      final id = await LocalSetup.createRestaurant(
        db,
        companyName: _restaurant.text,
        companyCode: _code.text,
        hasGst: _hasGst,
        adminName: _adminName.text.trim().isEmpty
            ? 'Admin'
            : _adminName.text.trim(),
        adminUsername: _adminUser.text,
        adminPassword: _adminPass.text,
      ).timeout(const Duration(seconds: 20));
      final devices = await LocalSetup.devices(
        db,
        id,
      ).timeout(const Duration(seconds: 20));
      if (mounted) widget.onReady(_config, id, devices);
    } finally {
      await db.close();
    }
  });

  Future<void> _useExisting() => _run('existing', () async {
    if (widget.onUseExistingRestaurant != null) {
      final res = await widget.onUseExistingRestaurant!(
        _config,
      ).timeout(const Duration(seconds: 20));
      if (mounted) widget.onReady(_config, res.companyId, res.devices);
      return;
    }
    final db = LocalDb(_config, poolSize: 1);
    try {
      final row = await db
          .one('SELECT id FROM company_master ORDER BY created_at LIMIT 1')
          .timeout(const Duration(seconds: 20));
      if (row == null) {
        throw const LocalDbException('No restaurant found on this server.');
      }
      final companyId = row['id'] as String;
      final devices = await LocalSetup.devices(
        db,
        companyId,
      ).timeout(const Duration(seconds: 20));
      if (mounted) widget.onReady(_config, companyId, devices);
    } finally {
      await db.close();
    }
  });

  Widget _field(
    TextEditingController c,
    String label, {
    bool obscure = false,
    TextInputType? type,
    bool clearsConnection = false,
    String? hint,
  }) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: TextField(
      controller: c,
      obscureText: obscure,
      keyboardType: type,
      enabled: !_busy,
      autocorrect: false,
      enableSuggestions: false,
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        border: const OutlineInputBorder(),
      ),
      onChanged: (_) {
        if (clearsConnection && (_report != null || _error != null)) {
          setState(() {
            _report = null;
            _error = null;
          });
        }
      },
    ),
  );

  @override
  Widget build(BuildContext context) {
    final report = _report;
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading(
            'Server details',
            'The computer running MySQL 8. On that PC itself, use 127.0.0.1.',
          ),
          _field(
            _host,
            'Server address (IP)',
            type: TextInputType.url,
            clearsConnection: true,
          ),
          Row(
            children: [
              Expanded(
                child: _field(
                  _port,
                  'Port',
                  type: TextInputType.number,
                  clearsConnection: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                flex: 2,
                child: _field(
                  _database,
                  'Database name',
                  clearsConnection: true,
                ),
              ),
            ],
          ),
          _field(_user, 'MySQL user', clearsConnection: true),
          _field(
            _password,
            'MySQL password',
            obscure: true,
            clearsConnection: true,
          ),
          FilledButton.icon(
            onPressed: _busy ? null : _test,
            icon: _busyAction == 'test'
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.wifi_tethering),
            label: const Text('Test connection'),
          ),
          if (_error != null) _Message(_error!, ok: false),
          if (report != null) ...[
            _Message(
              'Connected to MySQL ${report.serverVersion} (${report.database}) '
              'in ${report.latencyMs} ms.',
              ok: true,
            ),
            const SizedBox(height: 12),
            ..._afterConnect(report),
          ],
          const SizedBox(height: 8),
          TextButton(
            onPressed: _busy ? null : widget.onBack,
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }

  List<Widget> _afterConnect(ConnectionReport report) {
    if (!report.schemaInstalled || report.schemaOutdated) {
      return [
        Text(
          report.schemaInstalled
              ? 'The tables are from an older version. Update them to continue.'
              : 'This database is empty. Install the RasaBhojan tables to continue.',
        ),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : _install,
          child: _busyAction == 'install'
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(report.schemaInstalled ? 'Update tables' : 'Install tables'),
        ),
      ];
    }
    if (report.hasRestaurant) {
      final name = (report.existingCompanyName ?? '').trim();
      final code = (report.existingCompanyCode ?? '').trim();
      final label = name.isNotEmpty
          ? 'Restaurant found: $name${code.isNotEmpty ? ' ($code)' : ''}.'
          : 'A restaurant already exists on this server.';
      return [
        Text(label),
        const SizedBox(height: 8),
        FilledButton(
          onPressed: _busy ? null : _useExisting,
          child: _busyAction == 'existing'
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : const Text('Use this restaurant'),
        ),
      ];
    }
    return [
      const Text(
        'Create the restaurant and its first admin.',
        style: TextStyle(fontWeight: FontWeight.w600),
      ),
      const SizedBox(height: 10),
      _field(_restaurant, 'Restaurant name'),
      _field(_code, 'Short code (e.g. CAFE)'),
      SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('Charges GST'),
        value: _hasGst,
        onChanged: _busy ? null : (v) => setState(() => _hasGst = v),
      ),
      _field(_adminName, 'Admin name'),
      _field(_adminUser, 'Admin user name'),
      _field(_adminPass, 'Admin password (6+ characters)', obscure: true),
      FilledButton(
        onPressed: _busy ? null : _createRestaurant,
        child: _busyAction == 'create'
            ? const SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: Colors.white,
                ),
              )
            : const Text('Create restaurant'),
      ),
    ];
  }
}

// ─── Register this device ────────────────────────────────────────────────────

class _DeviceStep extends StatefulWidget {
  const _DeviceStep({
    required this.config,
    required this.companyId,
    required this.existingDevices,
    required this.onBack,
    required this.onRegistered,
    this.onRegisterDevice,
    this.onReuseDevice,
    this.onProvisionAppUser,
    this.onFinishLocal,
    this.savedCompanyId,
    this.savedDeviceId,
  });

  final LocalDbConfig config;
  final String companyId;
  final List<RegisteredDevice> existingDevices;
  final VoidCallback onBack;
  final ValueChanged<RegisteredDevice> onRegistered;
  final SetupRegisterDeviceFn? onRegisterDevice;
  final SetupReuseDeviceFn? onReuseDevice;
  final SetupProvisionAppUserFn? onProvisionAppUser;
  final SetupFinishLocalFn? onFinishLocal;
  final String? savedCompanyId;
  final String? savedDeviceId;

  @override
  State<_DeviceStep> createState() => _DeviceStepState();
}

class _DeviceStepState extends State<_DeviceStep> {
  final _name = TextEditingController();
  final _appUser = TextEditingController(text: 'pos_app');
  final _appPassword = TextEditingController();
  late bool _desktop = !kIsWeb &&
      const {
        TargetPlatform.windows,
        TargetPlatform.macOS,
        TargetPlatform.linux,
      }.contains(defaultTargetPlatform);
  String? _reuseDeviceId;
  bool _useRestrictedUser = false;
  bool _busy = false;
  String? _error;

  String get _predictedCode => LocalSetup.nextDeviceCode(
    widget.existingDevices.map((d) => d.code),
    desktop: _desktop,
  );

  @override
  void initState() {
    super.initState();
    _name.text = _desktop ? 'Counter 1' : 'Waiter Phone';
    _initSavedDevice();
  }

  Future<void> _initSavedDevice() async {
    String? savedCo = widget.savedCompanyId;
    String? savedDev = widget.savedDeviceId;
    if (savedCo == null || savedDev == null) {
      try {
        savedCo ??= await AppModeStore.loadCompanyId();
        savedDev ??= await AppModeStore.loadDeviceId();
      } on Object {
        // Ignore when preferences aren't available.
      }
    }
    if (!mounted || savedCo != widget.companyId || savedDev == null) return;
    final match = widget.existingDevices
        .where((d) => d.id == savedDev)
        .firstOrNull;
    if (match != null) {
      setState(() {
        _reuseDeviceId = match.id;
        _name.text = match.name;
      });
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _appUser.dispose();
    _appPassword.dispose();
    super.dispose();
  }

  Future<void> _register() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final platform = kIsWeb ? 'web' : defaultTargetPlatform.name;
      var activeConfig = widget.config;
      if (_useRestrictedUser) {
        if (widget.onProvisionAppUser != null) {
          activeConfig = await widget.onProvisionAppUser!(
            widget.config,
            appUser: _appUser.text,
            appPassword: _appPassword.text,
          ).timeout(const Duration(seconds: 20));
        } else {
          final adminDb = LocalDb(widget.config, poolSize: 1);
          try {
            activeConfig = await LocalSetup.provisionAppUser(
              adminDb,
              adminConfig: widget.config,
              appUser: _appUser.text,
              appPassword: _appPassword.text,
            ).timeout(const Duration(seconds: 20));
          } finally {
            await adminDb.close();
          }
        }
      }

      final RegisteredDevice device;
      final reuseId = _reuseDeviceId;
      if (reuseId != null) {
        if (widget.onReuseDevice != null) {
          device = await widget.onReuseDevice!(
            widget.config,
            deviceId: reuseId,
            name: _name.text,
            platform: platform,
          ).timeout(const Duration(seconds: 20));
        } else {
          final db = LocalDb(widget.config, poolSize: 1);
          try {
            device = await LocalSetup.reuseDevice(
              db,
              deviceId: reuseId,
              name: _name.text,
              platform: platform,
            ).timeout(const Duration(seconds: 20));
          } finally {
            await db.close();
          }
        }
      } else if (widget.onRegisterDevice != null) {
        device = await widget.onRegisterDevice!(
          widget.config,
          companyId: widget.companyId,
          name: _name.text,
          desktop: _desktop,
          platform: platform,
        ).timeout(const Duration(seconds: 20));
      } else {
        final db = LocalDb(widget.config, poolSize: 1);
        try {
          device = await LocalSetup.registerDevice(
            db,
            companyId: widget.companyId,
            name: _name.text,
            desktop: _desktop,
            platform: platform,
          ).timeout(const Duration(seconds: 20));
        } finally {
          await db.close();
        }
      }
      await (widget.onFinishLocal ?? AppBootstrap.finishLocalSetup)(
        config: activeConfig,
        companyId: widget.companyId,
        device: device,
      ).timeout(const Duration(seconds: 20));
      if (mounted) widget.onRegistered(device);
    } on LocalDbException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on TimeoutException {
      if (mounted) {
        setState(
          () => _error = 'Server took too long to respond. Please try again.',
        );
      }
    } on Object catch (e) {
      if (mounted) setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final reused = widget.existingDevices
        .where((d) => d.id == _reuseDeviceId)
        .firstOrNull;
    final code = reused?.code ?? _predictedCode;
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _Heading(
            'Register this device',
            'Gives it a bill prefix (P = phone, D = desktop), so bills from different devices never clash.',
          ),
          TextField(
            controller: _name,
            enabled: !_busy,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [
              LengthLimitingTextInputFormatter(40),
              const FirstLetterCapsFormatter(),
            ],
            decoration: const InputDecoration(
              labelText: 'Device name (e.g. Counter 1)',
              border: OutlineInputBorder(),
            ),
          ),
          if (reused == null) ...[
            const SizedBox(height: 12),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(
                  value: false,
                  icon: Icon(Icons.phone_android_outlined),
                  label: Text('Phone / tablet'),
                ),
                ButtonSegment(
                  value: true,
                  icon: Icon(Icons.desktop_windows_outlined),
                  label: Text('Desktop PC'),
                ),
              ],
              selected: {_desktop},
              onSelectionChanged: _busy
                  ? null
                  : (s) => setState(() => _desktop = s.first),
            ),
          ],
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    reused != null
                        ? 'Bill prefix (reusing existing registration)'
                        : 'Bill prefix (automatic)',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: AppColors.textWhiteMuted,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    code,
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primaryAmber,
                    ),
                  ),
                  if (reused != null)
                    TextButton(
                      onPressed: _busy
                          ? null
                          : () => setState(() => _reuseDeviceId = null),
                      style: TextButton.styleFrom(
                        padding: EdgeInsets.zero,
                        minimumSize: const Size(0, 32),
                      ),
                      child: const Text('Register as a new device instead'),
                    ),
                ],
              ),
            ),
          ),
          if (widget.existingDevices.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text(
              'Already registered',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            Text(
              'Tap a device below to reuse its registration',
              style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: AppColors.textWhiteMuted,
              ),
            ),
            const SizedBox(height: 6),
            for (final d in widget.existingDevices)
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: InkWell(
                  borderRadius: BorderRadius.circular(8),
                  onTap: _busy
                      ? null
                      : () => setState(() {
                          _reuseDeviceId = d.id;
                          _name.text = d.name;
                        }),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 4,
                    ),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: AppColors.primaryAmber.withValues(
                              alpha: _reuseDeviceId == d.id ? 0.35 : 0.16,
                            ),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            d.code,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(child: Text(d.name)),
                        if (_reuseDeviceId == d.id)
                          const Icon(
                            Icons.check_circle_rounded,
                            size: 18,
                            color: AppColors.success,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
          ],
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Use restricted daily MySQL user (pos_app)'),
                    subtitle: const Text(
                      'Creates a limited MySQL login for daily POS use instead of saving admin credentials.',
                    ),
                    value: _useRestrictedUser,
                    onChanged: _busy
                        ? null
                        : (v) => setState(() => _useRestrictedUser = v),
                  ),
                  if (_useRestrictedUser) ...[
                    const SizedBox(height: 8),
                    TextField(
                      controller: _appUser,
                      enabled: !_busy,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Restricted MySQL user',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _appPassword,
                      enabled: !_busy,
                      obscureText: true,
                      autocorrect: false,
                      decoration: const InputDecoration(
                        labelText: 'Restricted MySQL password (6+ characters)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                  ],
                ],
              ),
            ),
          ),
          if (_error != null) _Message(_error!, ok: false),
          const SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : _register,
            child: _busy
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(
                    reused != null
                        ? 'Keep ${reused.code} and continue'
                        : 'Register and continue',
                  ),
          ),
          TextButton(
            onPressed: _busy ? null : widget.onBack,
            child: const Text('Back'),
          ),
        ],
      ),
    );
  }
}

// ─── All set ─────────────────────────────────────────────────────────────────

class _DoneStep extends StatelessWidget {
  const _DoneStep({required this.device, required this.onContinue});

  final RegisteredDevice device;
  final VoidCallback onContinue;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: CircleAvatar(
            radius: 36,
            backgroundColor: AppColors.success,
            child: const Icon(Icons.check_rounded, size: 40, color: Colors.white),
          ),
        ),
        const SizedBox(height: 16),
        Text(
          'All set',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 8),
        Text(
          '${device.name} is registered as ${device.code}. Sign in with your admin or staff account to continue.',
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.bodyMedium?.copyWith(
            color: AppColors.textWhiteMuted,
          ),
        ),
        const SizedBox(height: 24),
        FilledButton(
          onPressed: onContinue,
          child: const Text('Go to login'),
        ),
      ],
    );
  }
}
