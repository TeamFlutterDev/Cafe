/// Reading and saving roles and per-user access.
library;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../models/access.dart';
import '../backend/backend.dart';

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
