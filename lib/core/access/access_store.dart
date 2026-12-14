/// Reading and saving roles and per-user access.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/access.dart';
import '../../models/master_lists.dart' show isMissingTableError;
import '../backend/backend.dart';
import '../utils/api_helper.dart' show ApiException;

/// The server has no roles feature yet (no table or no endpoint), which also
/// means nobody has an assigned role.
bool isRolesNotSetUp(Object e) =>
    isMissingTableError(e) ||
    '$e'.contains("doesn't exist") ||
    (e is ApiException && (e.code == '404' || e.code == 'NOT_FOUND'));

class AccessStore {
  const AccessStore();

  /// Saved roles only; [mergeRoles] adds the built-in ones.
  Future<List<AccessRole>> roles(String companyId) async => [
    for (final row in await Backend.getAccessRoles(companyId))
      AccessRole.fromRow(row),
  ];

  Future<void> saveRole(String companyId, AccessRole role) =>
      Backend.saveAccessRole(role.toRow(companyId));

  Future<({String? roleKey, Map<String, AccessLevel> overrides})> userAccess(
    String userId,
  ) async {
    final row = await Backend.getUserAccess(userId);
    return (
      roleKey: row?['role_key'] as String?,
      overrides: levelsFrom(row?['overrides']),
    );
  }

  /// The assigned role of each of [userIds]; users on their stored built-in
  /// role are left out.
  Future<Map<String, String>> roleKeys(List<String> userIds) async {
    try {
      return {
        for (final row in await Backend.getUserAccessRows(userIds))
          if (row['role_key'] case final String key)
            row['user_id'] as String: key,
      };
    } catch (e) {
      if (isRolesNotSetUp(e)) return const {};
      rethrow;
    }
  }

  Future<void> saveUserAccess(
    String userId,
    String? roleKey,
    Map<String, AccessLevel> overrides,
  ) => Backend.saveUserAccess(
    userId: userId,
    roleKey: roleKey,
    overrides: levelsToJson(overrides),
  );
}

final accessStoreProvider = Provider<AccessStore>((ref) => const AccessStore());
