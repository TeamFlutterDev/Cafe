import 'package:flutter/foundation.dart';

import '../../local/app_bootstrap.dart';
import '../../local/app_mode.dart';
import '../../local/local_media_store.dart';
import '../../local/offline_sync_models.dart';
import '../../local/password_hasher.dart';
import 'local_backend_base.dart';

bool _verifyOnIsolate(List<String> args) =>
    PasswordHasher.verify(args[0], args[1]);
String _hashOnIsolate(String password) => PasswordHasher.hash(password);

/// The restaurant this device was set up for, or null if it is not known.
Future<String?> _deviceCompanyId() async {
  try {
    return await AppModeStore.loadCompanyId();
  } on Object {
    // Preferences unavailable (tests): fall back to an unscoped lookup.
    return null;
  }
}

/// Sign-in, users and their permissions.
mixin LocalAuthApi on LocalBackendBase {
  Future<void> init() async {
    // Nothing to start: the connection is made on first use.
  }

  Future<Map<String, dynamic>> signInWithUserMaster({
    required String input,
    required String password,
    bool forceLogin = false,
  }) async {
    final trimmed = input.trim();
    // A device belongs to one restaurant: only its users may sign in here.
    final deviceCompany = await _deviceCompanyId();
    final row = await db.one(
      'SELECT * FROM user_profiles WHERE (username = :i OR user_email = :i)'
      '${deviceCompany == null ? '' : ' AND company_id = :c'} LIMIT 1',
      {'i': trimmed, if (deviceCompany != null) 'c': deviceCompany},
    );
    // The same wording as Cloud mode, thrown as text like it is there.
    if (row == null) {
      throw 'No account found for "$trimmed". Check your username or email.';
    }
    if (!(row['user_active'] as bool? ?? true)) {
      throw 'This account is deactivated. Contact your administrator.';
    }
    final ok = await compute(_verifyOnIsolate, [
      password,
      row['password_hash'] as String? ?? '',
    ]);
    if (!ok) throw 'Incorrect password. Please try again.';
    if ((row['is_login'] as bool? ?? false) && !forceLogin) {
      throw 'ALREADY_LOGGED_IN';
    }
    // Truncate to milliseconds so `last_login` matches MySQL DATETIME(3)
    // when AuthNotifier.validateSession compares instants.
    final now = DateTime.fromMillisecondsSinceEpoch(
      DateTime.now().millisecondsSinceEpoch,
      isUtc: true,
    );
    try {
      await db.exec(
        'UPDATE user_profiles SET is_login = 1, last_login = :t WHERE id = :id',
        {'t': now, 'id': row['id']},
      );
      return {
        ...withoutSecrets(row),
        'is_login': true,
        'last_login': now.toIso8601String(),
      };
    } on Object {
      return withoutSecrets(row); // never block a login on the stamp
    }
  }

  Future<void> setLoginStatus(String userId, bool isLogin) async {
    await db.exec('UPDATE user_profiles SET is_login = :l WHERE id = :id', {
      'l': isLogin,
      'id': userId,
    });
  }

  Future<Map<String, dynamic>?> getUserSessionStatus(String userId) => db.one(
    'SELECT user_active, is_login, last_login FROM user_profiles WHERE id = :id',
    {'id': userId},
  );

  Future<void> signOut() async {
    // There is no server-side session to end; the app clears its own state.
  }

  Future<bool> changePassword({
    required String userId,
    required String currentPassword,
    required String newPassword,
  }) async {
    final row = await db.one(
      'SELECT password_hash FROM user_profiles WHERE id = :id',
      {'id': userId},
    );
    if (row == null) return false;
    final ok = await compute(_verifyOnIsolate, [
      currentPassword,
      row['password_hash'] as String? ?? '',
    ]);
    if (!ok) return false;
    final hash = await compute(_hashOnIsolate, newPassword);
    final n = await db.exec(
      'UPDATE user_profiles SET password_hash = :h WHERE id = :id',
      {'h': hash, 'id': userId},
    );
    return n > 0;
  }

  Future<List<Map<String, dynamic>>> getUsersForCompany(
    String companyId,
  ) async {
    final rows = await db.rows(
      'SELECT * FROM user_profiles WHERE company_id = :c ORDER BY user_name',
      {'c': companyId},
    );
    return [for (final r in rows) withoutSecrets(r)];
  }

  Future<Map<String, dynamic>?> getUserPermissions(String userId) =>
      db.one('SELECT * FROM user_permission WHERE user_id = :u', {'u': userId});

  Future<List<Map<String, dynamic>>> getAccessRoles(String companyId) async {
    try {
      return await db.rows(
        'SELECT * FROM access_role WHERE company_id = :c ORDER BY role_name',
        {'c': companyId},
      );
    } on Object catch (e) {
      if (isMissingMysqlTableError(e)) return const [];
      rethrow;
    }
  }

  Future<void> saveAccessRole(Map<String, dynamic> role) async {
    await db.save('access_role', role, upsert: true);
  }

  Future<Map<String, dynamic>?> getUserAccess(String userId) async {
    try {
      return await db.one('SELECT * FROM user_access WHERE user_id = :u', {
        'u': userId,
      });
    } on Object catch (e) {
      if (isMissingMysqlTableError(e)) return null;
      rethrow;
    }
  }

  Future<List<Map<String, dynamic>>> getUserAccessRows(
    List<String> userIds,
  ) async {
    try {
      return await rowsIn(
        'SELECT * FROM user_access WHERE user_id IN ({in})',
        userIds,
      );
    } on Object catch (e) {
      if (isMissingMysqlTableError(e)) return const [];
      rethrow;
    }
  }

  Future<void> saveUserAccess({
    required String userId,
    required String? roleKey,
    required Map<String, String> overrides,
  }) async {
    await db.save('user_access', {
      'user_id': userId,
      'role_key': roleKey,
      'overrides': overrides,
    }, upsert: true);
  }

  Future<Map<String, dynamic>?> verifyPassword({
    required String companyId,
    required String username,
    required String password,
  }) async {
    final row = await db.one(
      'SELECT * FROM user_profiles WHERE company_id = :c AND username = :u '
      'AND user_active = 1',
      {'c': companyId, 'u': username.trim()},
    );
    if (row == null) return null;
    final ok = await compute(_verifyOnIsolate, [
      password,
      row['password_hash'] as String? ?? '',
    ]);
    return ok ? withoutSecrets(row) : null;
  }

  Future<void> upsertUserWithPermissions({
    required Map<String, dynamic> userData,
    required Map<String, dynamic> permissionData,
    required bool isNew,
  }) async {
    final user = Map<String, dynamic>.of(userData);
    final plain = (user.remove('password') as String?) ?? '';
    final userId = user['id'] as String;
    if (plain.isNotEmpty) {
      user['password_hash'] = await compute(_hashOnIsolate, plain);
    } else if (isNew) {
      throw 'Enter a password for the new user.';
    }

    await db.transaction((tx) async {
      if (isNew) {
        await db.save('user_profiles', user, via: tx);
      } else {
        await db.updateWhere('user_profiles', user, 'id = :id', {
          'id': userId,
        }, via: tx);
      }
      final perm = Map<String, dynamic>.of(permissionData)
        ..['user_id'] = userId
        // Local MySQL `user_permission` does not yet define `can_manage_roles`.
        ..remove('can_manage_roles');
      final existing = await tx.one(
        'SELECT id FROM user_permission WHERE user_id = :u',
        {'u': userId},
      );
      perm['id'] =
          (existing?['id'] as String?) ?? (perm['id'] as String?) ?? newId();
      await db.save('user_permission', perm, via: tx, upsert: true);
    });
  }

  Future<String> uploadAvatar(
    String userId,
    List<int> bytes,
    String extension,
  ) async {
    final row = await db.one(
      'SELECT company_id FROM user_profiles WHERE id = :id LIMIT 1',
      {'id': userId},
    );
    return LocalMediaStore.saveToMysql(
      db: db,
      ownerType: 'user',
      ownerId: userId,
      bytes: bytes,
      extension: extension,
      companyId: row?['company_id'] as String?,
      offlineDb: activeOfflineDb,
    );
  }

  Future<void> forceLogoutUser(String userId) async {
    await db.exec(
      'UPDATE user_profiles SET user_active = 0, is_login = 0 WHERE id = :id',
      {'id': userId},
    );
  }

  Future<void> updateOwnProfile({
    required String userId,
    required String userName,
    String? phone,
    String? email,
    String? avatarUrl,
  }) async {
    await db.exec(
      'UPDATE user_profiles SET user_name = :n, mob_number = :p, '
      'user_email = :e, avatar_url = :a WHERE id = :id',
      {'n': userName, 'p': phone, 'e': email, 'a': avatarUrl, 'id': userId},
    );
  }

  // ─── Role master (RBAC) is a Cloud feature ───────────────────────────────

  Future<List<Map<String, dynamic>>> getRoles(String companyId) async =>
      const [];

  Future<Map<String, dynamic>?> getRoleByName(
    String companyId,
    String roleName,
  ) async => null;

  Future<void> upsertRole(Map<String, dynamic> data) =>
      unsupported('Role management');

  Future<void> deleteRole(String roleId) => unsupported('Role management');

  // ─── Company self-registration is a Cloud feature ──────────────────────────

  Future<Map<String, dynamic>> requestCompanyRegistration({
    required Map<String, dynamic> company,
    required Map<String, dynamic> owner,
  }) => unsupported('Company registration');

  Future<Map<String, dynamic>> verifyCompanyRegistrationOtp({
    required String registrationId,
    required String code,
  }) => unsupported('Company registration');

  Future<void> registerSuperAdminDevice(String token, {String? label}) =>
      unsupported('Company registration');

  Future<List<Map<String, dynamic>>> listCompanyRegistrations({
    int limit = 50,
  }) => unsupported('Company registration');

  Future<Map<String, dynamic>> approveCompanyRegistration(
    String registrationId,
  ) => unsupported('Company registration');
}
