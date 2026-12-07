import 'package:cafe/core/local/app_mode.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('AppModeStore', () {
    test('nothing is chosen on a brand-new device', () async {
      expect(await AppModeStore.loadMode(), isNull);
      expect(await AppModeStore.loadLocalConfig(), isNull);
    });

    test('remembers the chosen mode', () async {
      await AppModeStore.saveMode(AppMode.local);
      expect(await AppModeStore.loadMode(), AppMode.local);
      await AppModeStore.saveMode(AppMode.cloud);
      expect(await AppModeStore.loadMode(), AppMode.cloud);
    });

    test('remembers the server details, company and device', () async {
      await AppModeStore.saveLocalConfig(
        const LocalDbConfig(
          host: '192.168.1.10',
          port: 3307,
          database: 'rasabhojan',
          user: 'pos_app',
          password: 'pw',
        ),
        companyId: 'c1',
        deviceId: 'd1',
      );
      final c = await AppModeStore.loadLocalConfig();
      expect(c!.host, '192.168.1.10');
      expect(c.port, 3307);
      expect(c.database, 'rasabhojan');
      expect(c.user, 'pos_app');
      expect(c.password, 'pw');
      expect(await AppModeStore.loadCompanyId(), 'c1');
      expect(await AppModeStore.loadDeviceId(), 'd1');
    });

    test('clearing forgets everything, password included', () async {
      await AppModeStore.saveMode(AppMode.local);
      await AppModeStore.saveLocalConfig(
        const LocalDbConfig(host: 'h', database: 'd', user: 'u', password: 'pw'),
        companyId: 'c1',
      );
      await AppModeStore.clear();
      expect(await AppModeStore.loadMode(), isNull);
      expect(await AppModeStore.loadLocalConfig(), isNull);
      expect(await AppModeStore.loadCompanyId(), isNull);
    });

    test('an already signed-in Cloud device is recognised', () async {
      expect(await AppModeStore.looksLikeExistingCloudInstall(), isFalse);
      SharedPreferences.setMockInitialValues({'user_permissions': '{}'});
      expect(await AppModeStore.looksLikeExistingCloudInstall(), isTrue);
    });

    test('the default port is 3306', () async {
      SharedPreferences.setMockInitialValues({
        'local_db_host': 'h',
        'local_db_name': 'd',
        'local_db_user': 'u',
      });
      expect((await AppModeStore.loadLocalConfig())!.port, 3306);
    });
  });

  group('SetupPin', () {
    test('a configured hash decides, whatever the build type', () {
      final hash = SetupPin.hashOf('4821');
      expect(SetupPin.verify('4821', configuredHash: hash, debug: false), isTrue);
      expect(SetupPin.verify('4821', configuredHash: hash, debug: true), isTrue);
      expect(SetupPin.verify('1234', configuredHash: hash, debug: true), isFalse);
      expect(SetupPin.verify('0000', configuredHash: hash), isFalse);
    });

    test('with no hash, only debug builds accept 1234', () {
      expect(SetupPin.verify('1234', configuredHash: '', debug: true), isTrue);
      expect(SetupPin.verify('1234', configuredHash: '', debug: false), isFalse);
      expect(SetupPin.verify('9999', configuredHash: '', debug: true), isFalse);
    });

    test('the hash does not reveal the PIN directly', () {
      expect(SetupPin.hashOf('1234'), isNot(contains('1234')));
      expect(SetupPin.hashOf('1234'), hasLength(64));
      expect(SetupPin.hashOf('1234'), isNot(SetupPin.hashOf('1235')));
    });
  });
}
