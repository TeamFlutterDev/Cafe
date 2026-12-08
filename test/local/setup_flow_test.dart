import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/theme/app_theme.dart';
import 'package:cafe/features/setup/setup_flow.dart';
import 'package:cafe/features/setup/setup_pin_dialog.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  Widget wrap(Widget child) => MaterialApp(
    theme: AppTheme.darkTheme,
    home: child,
  );

  testWidgets('first launch has no Cancel button', (t) async {
    await t.pumpWidget(wrap(SetupFlow(onDone: () {})));
    expect(find.textContaining('Cancel'), findsNothing);
  });

  testWidgets('changing server can be cancelled without choosing anything', (t) async {
    var cancelled = false;
    var cloudChosen = false;
    await t.pumpWidget(
      wrap(
        SetupFlow(
          onDone: () {},
          onCancel: () => cancelled = true,
          onChooseCloud: () async => cloudChosen = true,
        ),
      ),
    );
    await t.tap(find.text('Cancel and keep the current server'));
    await t.pumpAndSettle();
    expect(cancelled, isTrue);
    expect(cloudChosen, isFalse);
  });

  testWidgets('Cloud choice finishes setup immediately', (t) async {
    var cloudChosen = false;
    var done = false;
    await t.pumpWidget(
      wrap(
        SetupFlow(
          onChooseCloud: () async => cloudChosen = true,
          onDone: () => done = true,
        ),
      ),
    );

    expect(find.text('Welcome to RasaBhojan'), findsOneWidget);
    await t.tap(find.text('Cloud'));
    await t.pumpAndSettle();

    expect(cloudChosen, isTrue);
    expect(done, isTrue);
  });

  testWidgets(
    'Local setup: PIN → server → install tables → create restaurant → device → done',
    (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      var schemaInstalled = false;
      var done = false;
      LocalDbConfig? testedCfg;
      String? createdName;
      String? createdAdmin;
      RegisteredDevice? finishedDevice;

      await t.pumpWidget(
        wrap(
          SetupFlow(
            onTestConnection: (cfg) async {
              testedCfg = cfg;
              return ConnectionReport(
                serverVersion: '8.0.39',
                database: cfg.database,
                latencyMs: 4,
                schemaVersion: schemaInstalled ? kLocalSchemaVersion : 0,
                companyCount: 0,
              );
            },
            onInstallSchema: (cfg) async => schemaInstalled = true,
            onCreateRestaurant: (
              cfg, {
              required companyName,
              required companyCode,
              required hasGst,
              required adminName,
              required adminUsername,
              required adminPassword,
            }) async {
              createdName = companyName;
              createdAdmin = adminUsername;
              return (
                companyId: 'comp-1',
                devices: const [
                  RegisteredDevice(id: 'dev-0', code: 'D1', name: 'Main PC'),
                ],
              );
            },
            onRegisterDevice: (
              cfg, {
              required companyId,
              required name,
              required desktop,
              required platform,
            }) async => RegisteredDevice(
              id: 'dev-1',
              code: desktop ? 'D2' : 'P1',
              name: name,
            ),
            onFinishLocal: ({
              required config,
              required companyId,
              required device,
            }) async => finishedDevice = device,
            onDone: () => done = true,
          ),
        ),
      );

      // 1. Choose Local server
      await t.tap(find.text('Local server'));
      await t.pumpAndSettle();

      // 2. Wrong PIN shows error; 1234 succeeds
      await t.tap(find.text('9'));
      await t.pump();
      await t.tap(find.byIcon(Icons.check));
      await t.pumpAndSettle();
      expect(find.text('That PIN is not right.'), findsOneWidget);

      for (final d in ['1', '2', '3', '4']) {
        await t.tap(find.text(d));
        await t.pump();
      }
      await t.tap(find.byIcon(Icons.check));
      await t.pumpAndSettle();

      // 3. Server details → Test connection (empty DB)
      expect(find.text('Server details'), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Database name'),
        'rasabhojan',
      );
      await t.enterText(
        find.widgetWithText(TextField, 'MySQL password'),
        'secret',
      );
      await t.tap(find.text('Test connection'));
      await t.pumpAndSettle();

      expect(testedCfg?.database, 'rasabhojan');
      expect(testedCfg?.password, 'secret');
      expect(find.text('Install tables'), findsOneWidget);

      // 4. Install tables → Create restaurant form appears
      await t.tap(find.text('Install tables'));
      await t.pumpAndSettle();
      expect(
        find.text('Create the restaurant and its first admin.'),
        findsOneWidget,
      );

      // Regression check: typing in restaurant/admin fields must NOT clear the report
      await t.enterText(
        find.widgetWithText(TextField, 'Restaurant name'),
        'RasaBhojan Cafe',
      );
      await t.pump();
      expect(
        find.text('Create the restaurant and its first admin.'),
        findsOneWidget,
      );

      await t.enterText(
        find.widgetWithText(TextField, 'Short code (e.g. CAFE)'),
        'CAFE',
      );
      await t.enterText(find.widgetWithText(TextField, 'Admin name'), 'Aarav');
      await t.enterText(
        find.widgetWithText(TextField, 'Admin user name'),
        'aarav',
      );
      await t.enterText(
        find.widgetWithText(TextField, 'Admin password (6+ characters)'),
        'secret123',
      );
      await t.ensureVisible(find.text('Create restaurant'));
      await t.tap(find.text('Create restaurant'));
      await t.pumpAndSettle();

      expect(createdName, 'RasaBhojan Cafe');
      expect(createdAdmin, 'aarav');

      // 5. Device step shows existing device, predicted next prefix, and type toggle
      expect(find.text('Register this device'), findsOneWidget);
      expect(find.text('Already registered'), findsOneWidget);
      expect(find.text('Main PC'), findsOneWidget);
      expect(find.text('P1'), findsOneWidget); // test platform defaults to Android
      await t.tap(find.text('Desktop PC'));
      await t.pump();
      expect(find.text('D2'), findsOneWidget); // next after D1

      await t.enterText(
        find.widgetWithText(TextField, 'Device name (e.g. Counter 1)'),
        'Counter 2',
      );
      await t.tap(find.text('Register and continue'));
      await t.pumpAndSettle();

      // 6. Done step
      expect(find.text('All set'), findsOneWidget);
      expect(find.textContaining('D2'), findsOneWidget);
      expect(finishedDevice?.code, 'D2');
      await t.tap(find.text('Go to login'));
      await t.pump();
      expect(done, isTrue);
    },
  );

  testWidgets('Changing MySQL password clears stale connection report', (t) async {
    t.view.physicalSize = const Size(1280, 900);
    t.view.devicePixelRatio = 1.0;
    addTearDown(() {
      t.view.resetPhysicalSize();
      t.view.resetDevicePixelRatio();
    });

    await t.pumpWidget(
      wrap(
        SetupFlow(
          onTestConnection: (cfg) async => const ConnectionReport(
            serverVersion: '8.0.39',
            database: 'cafe',
            latencyMs: 3,
            schemaVersion: kLocalSchemaVersion,
            companyCount: 1,
            existingCompanyName: 'RasaBhojan Cafe',
            existingCompanyCode: 'CAFE',
          ),
          onDone: () {},
        ),
      ),
    );

    await t.tap(find.text('Local server'));
    await t.pumpAndSettle();
    for (final d in ['1', '2', '3', '4']) {
      await t.tap(find.text(d));
      await t.pump();
    }
    await t.tap(find.byIcon(Icons.check));
    await t.pumpAndSettle();

    await t.tap(find.text('Test connection'));
    await t.pumpAndSettle();
    expect(find.text('Restaurant found: RasaBhojan Cafe (CAFE).'), findsOneWidget);

    await t.enterText(
      find.widgetWithText(TextField, 'MySQL password'),
      'changed',
    );
    await t.pump();
    expect(find.text('Restaurant found: RasaBhojan Cafe (CAFE).'), findsNothing);
  });

  testWidgets('showSetupPinDialog returns true after valid PIN', (t) async {
    bool? result;
    await t.pumpWidget(
      wrap(
        Builder(
          builder: (ctx) => Scaffold(
            body: ElevatedButton(
              onPressed: () async => result = await showSetupPinDialog(ctx),
              child: const Text('Open PIN'),
            ),
          ),
        ),
      ),
    );

    await t.tap(find.text('Open PIN'));
    await t.pumpAndSettle();
    for (final d in ['1', '2', '3', '4']) {
      await t.tap(find.text(d));
      await t.pump();
    }
    await t.tap(find.byIcon(Icons.check));
    await t.pumpAndSettle();

    expect(result, isTrue);
  });

  testWidgets(
    'Re-running Local setup reuses existing device code and saves restricted pos_app user',
    (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      var registeredNew = false;
      String? reusedId;
      LocalDbConfig? savedCfg;
      RegisteredDevice? finishedDevice;

      await t.pumpWidget(
        wrap(
          SetupFlow(
            savedCompanyId: 'comp-1',
            savedDeviceId: 'dev-1',
            onTestConnection: (cfg) async => ConnectionReport(
              serverVersion: '8.0.39',
              database: cfg.database,
              latencyMs: 3,
              schemaVersion: kLocalSchemaVersion,
              companyCount: 1,
              existingCompanyName: 'RasaBhojan Cafe',
              existingCompanyCode: 'CAFE',
            ),
            onUseExistingRestaurant: (_) async => (
              companyId: 'comp-1',
              devices: const [
                RegisteredDevice(id: 'dev-1', code: 'D1', name: 'Counter 1'),
              ],
            ),
            onRegisterDevice: (_, {required companyId, required name, required desktop, required platform}) async {
              registeredNew = true;
              return RegisteredDevice(id: 'dev-2', code: 'D2', name: name);
            },
            onReuseDevice: (_, {required deviceId, required name, required platform}) async {
              reusedId = deviceId;
              return RegisteredDevice(id: deviceId, code: 'D1', name: name);
            },
            onProvisionAppUser: (adminCfg, {required appUser, required appPassword}) async =>
                adminCfg.copyWith(user: appUser, password: appPassword),
            onFinishLocal: ({required config, required companyId, required device}) async {
              savedCfg = config;
              finishedDevice = device;
            },
            onDone: () {},
          ),
        ),
      );

      await t.tap(find.text('Local server'));
      await t.pumpAndSettle();
      for (final d in ['1', '2', '3', '4']) {
        await t.tap(find.text(d));
        await t.pump();
      }
      await t.tap(find.byIcon(Icons.check));
      await t.pumpAndSettle();

      await t.tap(find.text('Test connection'));
      await t.pumpAndSettle();
      await t.tap(find.text('Use this restaurant'));
      await t.pumpAndSettle();

      // Saved device D1 is pre-selected to reuse (not D2).
      expect(find.text('Bill prefix (reusing existing registration)'), findsOneWidget);
      expect(find.text('Keep D1 and continue'), findsOneWidget);

      // Enable restricted pos_app MySQL login.
      await t.ensureVisible(find.text('Use restricted daily MySQL user (pos_app)'));
      await t.tap(find.text('Use restricted daily MySQL user (pos_app)'));
      await t.pumpAndSettle();
      await t.enterText(
        find.widgetWithText(TextField, 'Restricted MySQL password (6+ characters)'),
        'posSecret1',
      );
      await t.ensureVisible(find.text('Keep D1 and continue'));
      await t.tap(find.text('Keep D1 and continue'));
      await t.pumpAndSettle();

      expect(registeredNew, isFalse);
      expect(reusedId, 'dev-1');
      expect(finishedDevice?.code, 'D1');
      expect(savedCfg?.user, 'pos_app');
      expect(savedCfg?.password, 'posSecret1');
    },
  );
}
