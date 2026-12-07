import 'package:dbcrypt/dbcrypt.dart';
import 'package:flutter/foundation.dart';

/// bcrypt for Local-mode passwords. Supabase mode keeps its own scheme; in
/// Local mode only the hash is ever stored in the restaurant's MySQL.
class PasswordHasher {
  PasswordHasher._();

  /// Work factor 10: slow enough to resist guessing, quick enough on a
  /// phone. Tests lower it so they run fast.
  @visibleForTesting
  static int defaultRounds = 10;

  static String hash(String password, {int? rounds}) {
    final crypt = DBCrypt();
    return crypt.hashpw(password, crypt.gensaltWithRounds(rounds ?? defaultRounds));
  }

  static bool verify(String password, String hash) {
    if (hash.isEmpty) return false;
    try {
      return DBCrypt().checkpw(password, hash);
    } on Object {
      return false; // a malformed hash never matches
    }
  }
}
