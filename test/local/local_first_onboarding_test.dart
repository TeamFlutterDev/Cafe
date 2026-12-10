import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/local/onboarding_store.dart';
import 'package:cafe/core/theme/app_theme.dart';
import 'package:cafe/features/auth/presentation/login_screen.dart';
import 'package:cafe/features/onboarding/first_login_promo_screen.dart';
import 'package:cafe/features/onboarding/onboarding_banner.dart';
import 'package:cafe/features/printing/printing_providers.dart';
import 'package:cafe/features/setup/local_storage_setup_dialog.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _NoopAuth extends AuthNotifier {
  @override
  AsyncValue<UserProfile?> build() => const AsyncValue.data(null);
}

void main() {
  setUpAll(() {
    GoogleFonts.config.allowRuntimeFetching = false;
  });

  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  group('ServerDiscoveryReport outcome classification', () {
    test('detects noDatabaseFound, emptyDatabase, singleRestaurant, and multipleRestaurants', () {
      const noDb = ServerDiscoveryReport(serverVersion: '8.0.39', latencyMs: 5);
      expect(noDb.outcome, DatabaseDiscoveryOutcome.noDatabaseFound);

      const err1049Manual = ServerDiscoveryReport(
        serverVersion: '8.0.39',
        latencyMs: 5,
        requestedManualDatabase: 'new_pos',
        manualDatabaseMissing: true,
      );
      expect(err1049Manual.outcome, DatabaseDiscoveryOutcome.noDatabaseFound);

      const emptyDb = ServerDiscoveryReport(
        serverVersion: '8.0.39',
        latencyMs: 6,
        emptyDbs: [DiscoveredDatabase(name: 'client_pos_db', tableCount: 0)],
      );
      expect(emptyDb.outcome, DatabaseDiscoveryOutcome.emptyDatabase);

      const noCo = ServerDiscoveryReport(
        serverVersion: '8.0.39',
        latencyMs: 6,
        rasaBhojanDbs: [
          DiscoveredDatabase(
            name: 'fresh_pos',
            tableCount: 25,
            schemaVersion: kLocalSchemaVersion,
            companyCount: 0,
          ),
        ],
      );
      expect(noCo.outcome, DatabaseDiscoveryOutcome.schemaInstalledNoCompany);

      const single = ServerDiscoveryReport(
        serverVersion: '8.0.39',
        latencyMs: 8,
        rasaBhojanDbs: [
          DiscoveredDatabase(
            name: 'flagship_pos',
            tableCount: 25,
            schemaVersion: kLocalSchemaVersion,
            companyCount: 1,
            companyId: 'co-1',
            companyName: 'RasaBhojan Flagship',
            companyCode: 'RBF',
          ),
        ],
        ignoredOtherDbs: ['wordpress', 'test_db'],
      );
      expect(single.outcome, DatabaseDiscoveryOutcome.singleRestaurant);

      const multi = ServerDiscoveryReport(
        serverVersion: '8.0.39',
        latencyMs: 9,
        rasaBhojanDbs: [
          DiscoveredDatabase(
            name: 'branch_1',
            tableCount: 25,
            schemaVersion: kLocalSchemaVersion,
            companyCount: 1,
            companyId: 'co-1',
            companyName: 'Branch 1',
            companyCode: 'B1',
          ),
          DiscoveredDatabase(
            name: 'branch_2',
            tableCount: 25,
            schemaVersion: kLocalSchemaVersion,
            companyCount: 1,
            companyId: 'co-2',
            companyName: 'Branch 2',
            companyCode: 'B2',
          ),
        ],
      );
      expect(multi.outcome, DatabaseDiscoveryOutcome.multipleRestaurants);
    });
  });

  group('LocalStorageSetupDialog scenarios', () {
    Future<void> enterPin1234(WidgetTester t) async {
      for (final d in ['1', '2', '3', '4']) {
        await t.tap(find.text(d));
        await t.pump();
      }
      await t.tap(find.byIcon(Icons.check));
      await t.pumpAndSettle();
    }

    testWidgets('Scenario 1A (Blank MySQL): Create DB + Tables -> Minimal Company & Admin -> Silent D1 Unlock', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      var dbCreated = false;
      var assignedDesktop = false;
      var markedFresh = false;
      LocalSetupCompletionResult? result;

      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => Center(
                child: ElevatedButton(
                  onPressed: () async {
                    result = await showDialog<LocalSetupCompletionResult>(
                      context: ctx,
                      builder: (_) => Dialog(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
                          child: LocalStorageSetupDialog(
                            isDesktopOverride: true,
                            onDiscoverServer: (cfg) async {
                              if (!dbCreated) {
                                return const ServerDiscoveryReport(
                                  serverVersion: '8.0.39',
                                  latencyMs: 7,
                                );
                              }
                              return ServerDiscoveryReport(
                                serverVersion: '8.0.39',
                                latencyMs: 5,
                                rasaBhojanDbs: [
                                  DiscoveredDatabase(
                                    name: cfg.database,
                                    tableCount: 25,
                                    schemaVersion: kLocalSchemaVersion,
                                    companyCount: 0,
                                  ),
                                ],
                              );
                            },
                            onCreateDatabaseAndInstall: (srv, {required databaseName}) async {
                              dbCreated = true;
                              return srv.copyWith(database: databaseName);
                            },
                            onCreateCompany: (
                              cfg, {
                              required companyName,
                              required companyCode,
                              required hasGst,
                              required adminName,
                              required adminUsername,
                              required adminPassword,
                            }) async => 'co-fresh-1',
                            onAutoAssignDevice: (
                              cfg, {
                              required companyId,
                              required desktop,
                              required platform,
                              savedCompanyId,
                              savedDeviceId,
                            }) async {
                              assignedDesktop = desktop;
                              return const RegisteredDevice(
                                id: 'dev-1',
                                code: 'D1',
                                name: 'Counter 1',
                              );
                            },
                            onFinishLocal: ({required config, required companyId, required device}) async {},
                            onMarkOnboarding: (cid, {required fresh}) async => markedFresh = fresh,
                            onStartApp: () async => true,
                          ),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Setup'),
                ),
              ),
            ),
          ),
        ),
      );

      await t.tap(find.text('Open Setup'));
      await t.pumpAndSettle();
      await enterPin1234(t);

      // Connects WITHOUT entering a DB name first
      await t.tap(find.text('Connect & Auto-Detect Restaurant'));
      await t.pumpAndSettle();
      expect(find.text('New Database Name'), findsOneWidget);

      await t.enterText(
        find.widgetWithText(TextField, 'New Database Name'),
        'spice_garden_pos',
      );
      await t.tap(find.text('Create Database & Install All Tables (1-Click)'));
      await t.pumpAndSettle();

      // Moves directly to minimal Company & Admin step
      expect(find.text('Create Restaurant & First Admin'), findsOneWidget);
      await t.enterText(
        find.widgetWithText(TextField, 'Restaurant / Cafe Name'),
        'Spice Garden',
      );
      await t.enterText(find.widgetWithText(TextField, 'Short Code'), 'SGC');
      await t.enterText(find.widgetWithText(TextField, 'Admin Full Name'), 'Rajesh');
      await t.enterText(
        find.widgetWithText(TextField, 'Admin Password (6+ chars)'),
        'admin123',
      );
      await t.ensureVisible(find.text('Create & Unlock Login'));
      await t.tap(find.text('Create & Unlock Login'));
      await t.pumpAndSettle();

      expect(dbCreated, isTrue);
      expect(assignedDesktop, isTrue);
      expect(markedFresh, isTrue);
      expect(result?.device.code, 'D1');
      expect(result?.prefillAdminUsername, 'admin');
    });

    testWidgets('Scenario 2 & 3: Existing Server auto-detects and Multi-DB lets user pick restaurant', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      LocalSetupCompletionResult? picked;

      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  picked = await showDialog<LocalSetupCompletionResult>(
                    context: ctx,
                    builder: (_) => Dialog(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
                        child: LocalStorageSetupDialog(
                          initialPinVerified: true,
                          isDesktopOverride: false,
                          onDiscoverServer: (_) async => const ServerDiscoveryReport(
                            serverVersion: '8.0.39',
                            latencyMs: 6,
                            rasaBhojanDbs: [
                              DiscoveredDatabase(
                                name: 'branch_korm',
                                tableCount: 25,
                                schemaVersion: kLocalSchemaVersion,
                                companyCount: 1,
                                companyId: 'co-k',
                                companyName: 'RasaBhojan Koramangala',
                                companyCode: 'RBK',
                                itemCount: 42,
                                tableMasterCount: 8,
                              ),
                              DiscoveredDatabase(
                                name: 'branch_indr',
                                tableCount: 25,
                                schemaVersion: kLocalSchemaVersion,
                                companyCount: 1,
                                companyId: 'co-i',
                                companyName: 'RasaBhojan Indiranagar',
                                companyCode: 'RBI',
                                itemCount: 36,
                                tableMasterCount: 6,
                              ),
                            ],
                          ),
                          onAutoAssignDevice: (
                            cfg, {
                            required companyId,
                            required desktop,
                            required platform,
                            savedCompanyId,
                            savedDeviceId,
                          }) async => const RegisteredDevice(
                            id: 'dev-p1',
                            code: 'P1',
                            name: 'Waiter Phone 1',
                          ),
                          onFinishLocal: ({required config, required companyId, required device}) async {},
                          onMarkOnboarding: (_, {required fresh}) async {},
                          onStartApp: () async => true,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open Multi'),
              ),
            ),
          ),
        ),
      );

      await t.tap(find.text('Open Multi'));
      await t.pumpAndSettle();

      await t.tap(find.text('Connect & Auto-Detect Restaurant'));
      await t.pumpAndSettle();

      expect(find.text('RasaBhojan Koramangala (RBK)'), findsOneWidget);
      expect(find.text('RasaBhojan Indiranagar (RBI)'), findsOneWidget);

      await t.tap(find.text('RasaBhojan Indiranagar (RBI)'));
      await t.pumpAndSettle();
      final useBtn = find.text('Use "RasaBhojan Indiranagar" & Unlock Login');
      await t.ensureVisible(useBtn);
      await t.tap(useBtn);
      await t.pumpAndSettle();

      expect(picked?.config.database, 'branch_indr');
      expect(picked?.device.code, 'P1');
      expect(picked?.isFreshCompanySetup, isFalse);
    });

    testWidgets('Scenario 1B (Empty DB 0 tables): lists empty DBs, installs tables, moves to Company & Admin', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      var installedInDb = '';

      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: Builder(
              builder: (ctx) => ElevatedButton(
                onPressed: () async {
                  await showDialog<LocalSetupCompletionResult>(
                    context: ctx,
                    builder: (_) => Dialog(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 620, maxHeight: 740),
                        child: LocalStorageSetupDialog(
                          initialPinVerified: true,
                          isDesktopOverride: true,
                          onDiscoverServer: (cfg) async {
                            if (installedInDb.isEmpty) {
                              return const ServerDiscoveryReport(
                                serverVersion: '8.0.39',
                                latencyMs: 5,
                                emptyDbs: [
                                  DiscoveredDatabase(name: 'client_pos_db', tableCount: 0),
                                  DiscoveredDatabase(name: 'cafe_branch_2', tableCount: 0),
                                ],
                              );
                            }
                            return ServerDiscoveryReport(
                              serverVersion: '8.0.39',
                              latencyMs: 5,
                              rasaBhojanDbs: [
                                DiscoveredDatabase(
                                  name: installedInDb,
                                  tableCount: 25,
                                  schemaVersion: kLocalSchemaVersion,
                                  companyCount: 0,
                                ),
                              ],
                            );
                          },
                          onInstallTables: (cfg) async => installedInDb = cfg.database,
                        ),
                      ),
                    ),
                  );
                },
                child: const Text('Open Empty DB'),
              ),
            ),
          ),
        ),
      );

      await t.tap(find.text('Open Empty DB'));
      await t.pumpAndSettle();

      await t.tap(find.text('Connect & Auto-Detect Restaurant'));
      await t.pumpAndSettle();

      expect(find.text('client_pos_db'), findsOneWidget);
      expect(find.text('cafe_branch_2'), findsOneWidget);

      await t.tap(find.text('cafe_branch_2'));
      await t.pumpAndSettle();

      final installBtn = find.text('Install Database Tables in "cafe_branch_2" (1-Click)');
      await t.ensureVisible(installBtn);
      await t.tap(installBtn);
      await t.pumpAndSettle();

      expect(installedInDb, 'cafe_branch_2');
      expect(find.text('Create Restaurant & First Admin'), findsOneWidget);
    });
  });

  group('OnboardingStore, Promo & WorkspaceOnboardingBanner', () {
    test('First-login promo plays once for admin after fresh setup and never after logout', () async {
      await OnboardingStore.markFreshSetup('co-1');
      expect(
        await OnboardingStore.consumeFirstLoginPromoIfNeeded(
          companyId: 'co-1',
          isAdmin: false,
        ),
        isFalse,
      );
      expect(
        await OnboardingStore.consumeFirstLoginPromoIfNeeded(
          companyId: 'co-1',
          isAdmin: true,
        ),
        isTrue,
      );
      // Logout and log back in -> must not replay
      expect(
        await OnboardingStore.consumeFirstLoginPromoIfNeeded(
          companyId: 'co-1',
          isAdmin: true,
        ),
        isFalse,
      );
    });

    testWidgets('FirstLoginPromoOverlay renders 6 scenes and skips cleanly', (t) async {
      t.view.physicalSize = const Size(1280, 800);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      var finished = false;
      await t.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: FirstLoginPromoOverlay(
            enableAudio: false,
            onFinish: () => finished = true,
          ),
        ),
      );

      expect(find.text('1. Reveal'), findsOneWidget);
      expect(find.text('5. Reports & Print'), findsOneWidget);

      await t.tap(find.text('2. POS Terminal'));
      await t.pump(const Duration(milliseconds: 200));
      expect(find.textContaining('POS TERMINAL'), findsOneWidget);

      await t.tap(find.text('Skip Promo → Setup Guide'));
      await t.pump();
      expect(finished, isTrue);
    });

    testWidgets('WorkspaceOnboardingBanner guides fresh empty cafes and hides for existing cafes', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      await OnboardingStore.markFreshSetup('co-new');
      String? navigatedId;

      await t.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(() => _NoopAuth()),
            allItemsProvider('co-new').overrideWith((_) async => const []),
            tablesProvider('co-new').overrideWith((_) async => const []),
            companyUsersProvider('co-new').overrideWith((_) async => const []),
            printersProvider('co-new').overrideWith((_) async => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: WorkspaceOnboardingBanner(
                companyId: 'co-new',
                onNavigateToSection: (id, {groupId}) => navigatedId = id,
                onWatchPromo: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Welcome to RasaBhojan! Get your first bill ready in 3 minutes.'), findsOneWidget);
      await t.tap(find.text('Add Menu Items →'));
      await t.pump();
      expect(navigatedId, 'items');

      // Existing cafe with menu items -> hidden
      await OnboardingStore.markExistingSetup('co-existing');
      await t.pumpWidget(
        ProviderScope(
          key: const ValueKey('co-existing'),
          overrides: [
            authStateProvider.overrideWith(() => _NoopAuth()),
            allItemsProvider('co-existing').overrideWith(
              (_) async => [
                Item(
                  id: 'i1',
                  companyId: 'co-existing',
                  itemCode: 'MD1',
                  itemName: 'Masala Dosa',
                  baseRate: 110,
                ),
              ],
            ),
            tablesProvider('co-existing').overrideWith((_) async => const []),
            companyUsersProvider('co-existing').overrideWith((_) async => const []),
            printersProvider('co-existing').overrideWith((_) async => const []),
          ],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: WorkspaceOnboardingBanner(
                companyId: 'co-existing',
                onNavigateToSection: (_, {groupId}) {},
                onWatchPromo: () {},
              ),
            ),
          ),
        ),
      );
      await t.pumpAndSettle();

      expect(find.text('Welcome to RasaBhojan! Get your first bill ready in 3 minutes.'), findsNothing);
    });

    testWidgets('LoginScreen unlocks immediately after LocalStorageSetupDialog completes', (t) async {
      t.view.physicalSize = const Size(1280, 900);
      t.view.devicePixelRatio = 1.0;
      addTearDown(() {
        t.view.resetPhysicalSize();
        t.view.resetDevicePixelRatio();
      });

      await t.pumpWidget(
        ProviderScope(
          overrides: [authStateProvider.overrideWith(() => _NoopAuth())],
          child: MaterialApp(
            theme: AppTheme.lightTheme,
            home: LoginScreen(
              isLocalConfigured: false,
              onConfigureLocalStorage: (_) async => const LocalSetupCompletionResult(
                config: LocalDbConfig(
                  host: '127.0.0.1',
                  database: 'spice_garden_pos',
                  user: 'root',
                  password: '',
                ),
                companyId: 'co-1',
                companyName: 'Spice Garden',
                device: RegisteredDevice(
                  id: 'dev-1',
                  code: 'D1',
                  name: 'Counter 1',
                ),
                isFreshCompanySetup: true,
                prefillAdminUsername: 'admin',
              ),
            ),
          ),
        ),
      );
      await t.pump(const Duration(milliseconds: 700));

      expect(find.text('Sign In (Setup Required)'), findsOneWidget);
      await t.tap(find.text('Configure Local Storage'));
      await t.pump(const Duration(milliseconds: 500));

      expect(find.text('Local Storage Configured'), findsOneWidget);
      expect(find.text('Sign In'), findsOneWidget);
      expect(find.text('admin'), findsOneWidget);
    });
  });
}
