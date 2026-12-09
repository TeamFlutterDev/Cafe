import 'package:uuid/uuid.dart';

import '../../local/local_db.dart';

/// Shared pieces of the Local (restaurant MySQL) backend.
abstract class LocalBackendBase {
  LocalBackendBase(this.db);

  final LocalDb db;

  static const _uuid = Uuid();

  String newId() => _uuid.v4();

  /// Runs [sql] where `{in}` is replaced by a `(:p0, :p1, …)` list for [ids].
  /// An empty list gives no rows without asking the database.
  Future<List<Map<String, dynamic>>> rowsIn(
    String sql,
    Iterable<String> ids, {
    Map<String, dynamic> params = const {},
    SqlRunner? via,
  }) async {
    final list = ids.toSet().toList();
    if (list.isEmpty) return const [];
    const chunkSize = 400;
    final runner = via ?? db;
    if (list.length <= chunkSize) {
      final names = [for (var i = 0; i < list.length; i++) ':in$i'];
      return runner.rows(
        sql.replaceAll('{in}', names.join(', ')),
        {...params, for (var i = 0; i < list.length; i++) 'in$i': list[i]},
      );
    }
    final out = <Map<String, dynamic>>[];
    for (var start = 0; start < list.length; start += chunkSize) {
      final end = (start + chunkSize < list.length) ? start + chunkSize : list.length;
      final chunk = list.sublist(start, end);
      final names = [for (var i = 0; i < chunk.length; i++) ':in$i'];
      out.addAll(
        await runner.rows(
          sql.replaceAll('{in}', names.join(', ')),
          {...params, for (var i = 0; i < chunk.length; i++) 'in$i': chunk[i]},
        ),
      );
    }
    return out;
  }

  /// A row without secrets the app must never see.
  Map<String, dynamic> withoutSecrets(Map<String, dynamic> row) {
    final copy = Map<String, dynamic>.of(row);
    copy.remove('password_hash');
    return copy;
  }

  /// A failed future for things Local mode does not do (yet), in words a
  /// person can read.
  Future<T> unsupported<T>(String what) =>
      Future<T>.error(UnsupportedError('$what is not available in Local mode yet.'));
}
