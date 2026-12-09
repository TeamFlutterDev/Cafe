/// Stores and caches uploaded item/variant/user photos in Local mode's `media`
/// table (MySQL + on-device SQLite mirror + small in-memory cache).
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:uuid/uuid.dart';

import 'local_db.dart';
import 'offline_db.dart';
import 'offline_sync_models.dart';

class LocalMediaStore {
  LocalMediaStore._();

  static const _uuid = Uuid();
  static const String scheme = 'local-media://';
  static final Map<String, Uint8List> _memCache = {};

  static bool isLocalMediaUrl(String? url) =>
      url != null && url.trim().startsWith(scheme);

  static String? parseMediaId(String url) {
    final trimmed = url.trim();
    if (!trimmed.startsWith(scheme)) return null;
    final uri = Uri.tryParse(trimmed);
    if (uri == null) return null;
    if (uri.host.isNotEmpty) return uri.host;
    final path = uri.path.replaceFirst(RegExp(r'^/+'), '');
    return path.isEmpty ? null : path;
  }

  static String? parseHashPrefix(String url) =>
      Uri.tryParse(url.trim())?.queryParameters['h'];

  static void clearMemoryCache() => _memCache.clear();

  static String _mimeFor(String ext) {
    final clean = ext.trim().toLowerCase().replaceAll('.', '');
    return switch (clean) {
      'jpg' || 'jpeg' => 'image/jpeg',
      'webp' => 'image/webp',
      'gif' => 'image/gif',
      _ => 'image/png',
    };
  }

  static Future<String> saveToMysql({
    required LocalDb db,
    required String ownerType,
    required String ownerId,
    required List<int> bytes,
    required String extension,
    String? companyId,
    OfflineDb? offlineDb,
  }) async {
    if (bytes.isEmpty) {
      throw const LocalDbException('Choose a non-empty image file.');
    }
    final raw = bytes is Uint8List ? bytes : Uint8List.fromList(bytes);
    final hash = sha256.convert(raw).toString();
    final mime = _mimeFor(extension);
    final b64 = base64Encode(raw);

    final Map<String, dynamic>? existing;
    try {
      existing = await db.one(
        'SELECT id FROM media WHERE owner_type = :t AND owner_id = :o',
        {'t': ownerType, 'o': ownerId},
      );
    } on Object catch (e) {
      if (isMissingMysqlTableError(e)) {
        throw const LocalDbException(
          'Local database needs an update before uploading images.',
        );
      }
      rethrow;
    }
    final id = (existing?['id'] as String?) ?? _uuid.v4();
    await db.exec(
      'INSERT INTO media (id, company_id, owner_type, owner_id, hash, mime, bytes_len, data_b64) '
      'VALUES (:id, :c, :t, :o, :h, :m, :l, :d) '
      'ON DUPLICATE KEY UPDATE company_id = VALUES(company_id), hash = VALUES(hash), '
      'mime = VALUES(mime), bytes_len = VALUES(bytes_len), data_b64 = VALUES(data_b64)',
      {
        'id': id,
        'c': companyId,
        't': ownerType,
        'o': ownerId,
        'h': hash,
        'm': mime,
        'l': raw.length,
        'd': b64,
      },
    );

    final url = '$scheme$id?h=${hash.substring(0, 12)}';
    _memCache[url] = raw;

    if (offlineDb != null) {
      await offlineDb.save('media', {
        'id': id,
        'company_id': companyId,
        'owner_type': ownerType,
        'owner_id': ownerId,
        'hash': hash,
        'mime': mime,
        'bytes_len': raw.length,
        'data_b64': b64,
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      }, upsert: true);
    }

    return url;
  }

  static Future<Uint8List?> loadBytes(
    String url, {
    OfflineDb? offlineDb,
    LocalDb? localDb,
  }) async {
    final trimmed = url.trim();
    final cached = _memCache[trimmed];
    if (cached != null) return cached;

    final id = parseMediaId(trimmed);
    if (id == null) return null;
    final expectedHash = parseHashPrefix(trimmed);

    if (offlineDb != null) {
      final row = await offlineDb.one(
        'SELECT hash, data_b64 FROM media WHERE id = :id',
        {'id': id},
      );
      if (row != null) {
        final rowHash = (row['hash'] as String?) ?? '';
        final b64 = row['data_b64'] as String?;
        if (b64 != null &&
            (expectedHash == null || rowHash.startsWith(expectedHash))) {
          final bytes = base64Decode(b64);
          _memCache[trimmed] = bytes;
          return bytes;
        }
      }
    }

    if (localDb != null) {
      try {
        final row = await localDb.one(
          'SELECT id, company_id, owner_type, owner_id, hash, mime, bytes_len, data_b64 '
          'FROM media WHERE id = :id',
          {'id': id},
        );
        final b64 = row?['data_b64'] as String?;
        if (row != null && b64 != null) {
          final bytes = base64Decode(b64);
          _memCache[trimmed] = bytes;
          if (offlineDb != null) {
            await offlineDb.save('media', {
              'id': row['id'],
              'company_id': row['company_id'],
              'owner_type': row['owner_type'],
              'owner_id': row['owner_id'],
              'hash': row['hash'],
              'mime': row['mime'],
              'bytes_len': row['bytes_len'],
              'data_b64': b64,
              'updated_at': DateTime.now().toUtc().toIso8601String(),
            }, upsert: true);
          }
          return bytes;
        }
      } on Object {
        // Offline or missing: fall back to any cached SQLite copy or error fallback.
      }
    }

    return null;
  }
}
