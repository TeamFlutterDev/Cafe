import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/local/app_bootstrap.dart';
import 'package:cafe/core/local/app_mode.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/core/local/local_setup.dart';
import 'package:cafe/core/services/device_settings_service.dart';
import 'package:cafe/core/utils/api_helper.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'backend_env.dart';
import 'mysql_env.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AppBootstrap', () {
    test('a fresh device with no history needs setup', () async {
      SharedPreferences.setMockInitialValues({});
      expect(await AppBootstrap.start(), isFalse);
    });

    test('a device already signed in to Cloud is never asked', () async {
      for (final key in ['user_session', 'user_permissions']) {
        SharedPreferences.setMockInitialValues({key: '{}'});
        expect(await AppModeStore.looksLikeExistingCloudInstall(), isTrue);
      }
    });

    test('Local mode without saved server details needs setup', () async {
      SharedPreferences.setMockInitialValues({'app_mode': 'local'});
      expect(await AppBootstrap.start(), isFalse);
    });

    const saved = LocalDbConfig(host: 'h', database: 'd', user: 'u', password: 'p');

    test('asking to change server erases nothing, so it can be cancelled', () async {
      SharedPreferences.setMockInitialValues({'app_mode': 'local', 'user_session': '{}'});
      await AppModeStore.saveLocalConfig(saved);
      final before = AppBootstrap.setupRequested.value;
      AppBootstrap.requestServerChange();
      expect(AppBootstrap.setupRequested.value, before + 1);
      expect(await AppModeStore.loadMode(), AppMode.local);
      expect((await AppModeStore.loadLocalConfig())!.host, 'h');
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('user_session'), isTrue);
    });

    test('finishing a change drops the old server sign-in', () async {
      SharedPreferences.setMockInitialValues({
        'app_mode': 'local',
        'user_session': '{}',
        'session_last_login': 'x',
        'user_permissions': '{}',
      });
      await AppBootstrap.chooseCloud();
      expect(await AppModeStore.loadMode(), AppMode.cloud);
      expect(await AppModeStore.looksLikeExistingCloudInstall(), isFalse);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('session_last_login'), isFalse);
    });

    test('sameInstant tolerates MySQL DATETIME(3) millisecond truncation', () {
      expect(
        AuthNotifier.sameInstant(
          '2026-12-07T07:14:30.123Z',
          '2026-12-07T07:14:30.123456Z',
        ),
        isTrue,
      );
      expect(
        AuthNotifier.sameInstant(
          '2026-12-07T07:14:30.123Z',
          '2026-12-07T07:14:31.123Z',
        ),
        isFalse,
      );
    });

    test('LocalSchema.split handles Windows CRLF and no trailing newline', () {
      const script = '-- comment\r\nCREATE TABLE a (id INT);\r\nINSERT INTO a VALUES (1);';
      expect(LocalSchema.split(script), [
        'CREATE TABLE a (id INT)',
        'INSERT INTO a VALUES (1)',
      ]);
    });

    test('safeApiCall preserves LocalDbException and UnsupportedError messages', () async {
      await expectLater(
        safeApiCall<void>(() async => throw const LocalDbException('Can’t reach the database server.')),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.network)
              .having((e) => e.userMessage, 'userMessage', 'Can’t reach the database server.'),
        ),
      );
      await expectLater(
        safeApiCall<void>(() async => throw UnsupportedError('Item pictures is not available in Local mode yet.')),
        throwsA(
          isA<ApiException>()
              .having((e) => e.type, 'type', ApiErrorType.clientError)
              .having((e) => e.userMessage, 'userMessage', contains('not available in Local mode')),
        ),
      );
    });

    group('against a real MySQL', skip: mysqlSkipReason, () {
      test('finishing setup makes the app start on Local and sign in through Backend', () async {
        final e = await Env.create(menu: false);
        final config = testMysqlConfig()!;
        final device = await LocalSetup.registerDevice(e.db, companyId: e.companyId, name: 'Counter 1', desktop: false);
        await AppBootstrap.finishLocalSetup(config: config, companyId: e.companyId, device: device);

        expect(device.code, 'P1');
        expect((await DeviceSettingsService.load()).deviceCode, 'P1');
        expect(await AppModeStore.loadMode(), AppMode.local);

        expect(await AppBootstrap.start(), isTrue);
        final user = await Backend.signInWithUserMaster(input: 'aarav', password: 'secret123');
        expect(user['company_id'], e.companyId);
        final tables = await Backend.getTables(e.companyId);
        expect(tables.map((t) => t['table_number']), ['T1', 'T2']);
        final seen = await e.db.one('SELECT last_seen_at FROM devices WHERE id = :i', {'i': device.id});
        expect(seen!['last_seen_at'], isNotNull);

        await activeLocalDb?.close();
        await e.dispose();
      });
    });
  });
}
