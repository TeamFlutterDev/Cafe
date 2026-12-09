/// Stores and caches uploaded item/variant/user photos in Local mode's `media`
/// table (MySQL + on-device SQLite mirror + disk cache + bounded LRU memory cache).
library;

import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'local_db.dart';
import 'offline_db.dart';
import 'offline_sync_models.dart';

Uint8List _decodeB64(String b64) => base64Decode(b64);
String _encodeB64(Uint8List raw) => base64Encode(raw);

class LocalMediaStore {
  LocalMediaStore._();

  static const _uuid = Uuid();
  static const String scheme = 'local-media://';

  // Bounded LRU in-memory cache so 400+ images never exhaust RAM.
  static const int _maxCacheEntries = 120;
  static const int _maxCacheBytes = 24 * 1024 * 1024;
  static final LinkedHashMap<String, Uint8List> _memCache = LinkedHashMap();
  static int _memCacheBytes = 0;

  static final Map<String, Future<Uint8List?>> _inFlight = {};
  static Future<Directory?>? _diskCacheDirFuture;

  @visibleForTesting
  static bool disableDiskCache = false;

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

  static void clearMemoryCache() {
    _memCache.clear();
    _memCacheBytes = 0;
  }

  static Uint8List? _memGet(String key) {
    final hit = _memCache.remove(key);
    if (hit == null) return null;
    // Move to most-recently-used tail.
    _memCache[key] = hit;
    return hit;
  }

  static void _memPut(String key, Uint8List bytes) {
    final existing = _memCache.remove(key);
    if (existing != null) _memCacheBytes -= existing.length;

    if (bytes.length > _maxCacheBytes ~/ 2) return;
    _memCache[key] = bytes;
    _memCacheBytes += bytes.length;

    while (_memCache.length > _maxCacheEntries ||
        _memCacheBytes > _maxCacheBytes) {
      final oldestKey = _memCache.keys.first;
      final oldest = _memCache.remove(oldestKey);
      if (oldest != null) _memCacheBytes -= oldest.length;
    }
  }

  static Future<Directory?> _diskCacheDir() {
    if (kIsWeb || disableDiskCache) return Future.value(null);
    if (Platform.environment.containsKey('FLUTTER_TEST')) {
      return Future.value(null);
    }
    return _diskCacheDirFuture ??= () async {
      try {
        final base = await getApplicationSupportDirectory().timeout(
          const Duration(milliseconds: 150),
        );
        final dir = Directory('${base.path}${Platform.pathSeparator}local_media_cache');
        if (!await dir.exists()) {
          await dir.create(recursive: true);
        }
        return dir;
      } on Object {
        // Tests or headless environments without path_provider plugin.
        return null;
      }
    }();
  }

  static File? _diskFile(Directory? dir, String id, String? hashPrefix) {
    if (dir == null) return null;
    final safeId = id.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    final safeHash = (hashPrefix ?? 'v0').replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    return File('${dir.path}${Platform.pathSeparator}${safeId}_$safeHash.bin');
  }

  static Future<Uint8List?> _readDisk(String id, String? hashPrefix) async {
    try {
      final dir = await _diskCacheDir();
      final f = _diskFile(dir, id, hashPrefix);
      if (f == null || !await f.exists()) return null;
      final bytes = await f.readAsBytes();
      return bytes.isEmpty ? null : bytes;
    } on Object {
      return null;
    }
  }

  static Future<void> _writeDisk(
    String id,
    String? hashPrefix,
    Uint8List bytes,
  ) async {
    try {
      final dir = await _diskCacheDir();
      final f = _diskFile(dir, id, hashPrefix);
      if (f == null) return;
      await f.writeAsBytes(bytes, flush: false);
    } on Object {
      // Best-effort disk cache.
    }
  }

  static Future<Uint8List> _decodeBase64Async(String b64) =>
      b64.length > 16384 ? compute(_decodeB64, b64) : Future.value(base64Decode(b64));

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
    final hashPrefix = hash.substring(0, 12);
    final mime = _mimeFor(extension);
    final b64 = raw.length > 16384
        ? await compute(_encodeB64, raw)
        : base64Encode(raw);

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

    final url = '$scheme$id?h=$hashPrefix';
    _memPut(url, raw);
    await _writeDisk(id, hashPrefix, raw);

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
  }) {
    final trimmed = url.trim();
    final cached = _memGet(trimmed);
    if (cached != null) return SynchronousFuture(cached);

    return _inFlight[trimmed] ??= _loadBytesUncached(
      trimmed,
      offlineDb: offlineDb,
      localDb: localDb,
    ).whenComplete(() {
      _inFlight.remove(trimmed);
    });
  }

  static Future<Uint8List?> _loadBytesUncached(
    String trimmed, {
    OfflineDb? offlineDb,
    LocalDb? localDb,
  }) async {
    final id = parseMediaId(trimmed);
    if (id == null) return null;
    final expectedHash = parseHashPrefix(trimmed);

    final fromDisk = await _readDisk(id, expectedHash);
    if (fromDisk != null) {
      _memPut(trimmed, fromDisk);
      return fromDisk;
    }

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
          final bytes = await _decodeBase64Async(b64);
          _memPut(trimmed, bytes);
          await _writeDisk(id, expectedHash, bytes);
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
          final bytes = await _decodeBase64Async(b64);
          _memPut(trimmed, bytes);
          await _writeDisk(id, expectedHash, bytes);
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

  /// Batch-fetches any `local-media://` images missing from local SQLite/disk
  /// cache in chunks of 25 from MySQL so 400+ item menus never trigger 400
  /// per-tile queries and work offline immediately after sync.
  ///
  /// When [maxFetch] is set, only the first [maxFetch] missing images (in
  /// [urls] order) are fetched upfront so large catalogs don't saturate MySQL
  /// or disk I/O on first login; remaining images load on-demand via
  /// [loadBytes]. Optional [batchDelay] yields between batches.
  static Future<int> prefetchUrls(
    Iterable<String?> urls, {
    required OfflineDb? offlineDb,
    required LocalDb? localDb,
    int? maxFetch,
    Duration batchDelay = Duration.zero,
  }) async {
    if (localDb == null || offlineDb == null) return 0;

    final wanted = <String, String?>{};
    for (final raw in urls) {
      if (!isLocalMediaUrl(raw)) continue;
      final trimmed = raw!.trim();
      final id = parseMediaId(trimmed);
      if (id == null) continue;
      wanted[id] = parseHashPrefix(trimmed);
    }
    if (wanted.isEmpty) return 0;

    // Check which IDs already exist in SQLite with matching hash.
    final ids = wanted.keys.toList();
    final existingHash = <String, String>{};
    const checkChunk = 400;
    for (var i = 0; i < ids.length; i += checkChunk) {
      final chunk = ids.sublist(
        i,
        i + checkChunk < ids.length ? i + checkChunk : ids.length,
      );
      final names = [for (var j = 0; j < chunk.length; j++) ':id$j'];
      final rows = await offlineDb.rows(
        'SELECT id, hash FROM media WHERE id IN (${names.join(', ')})',
        {for (var j = 0; j < chunk.length; j++) 'id$j': chunk[j]},
      );
      for (final r in rows) {
        final id = r['id'] as String?;
        final h = r['hash'] as String?;
        if (id != null && h != null) existingHash[id] = h;
      }
    }

    final missing = <String>[
      for (final e in wanted.entries)
        if (!existingHash.containsKey(e.key) ||
            (e.value != null && !existingHash[e.key]!.startsWith(e.value!)))
          e.key,
    ];
    if (missing.isEmpty) return 0;

    final toFetch = (maxFetch != null && maxFetch >= 0 && missing.length > maxFetch)
        ? missing.sublist(0, maxFetch)
        : missing;
    if (toFetch.isEmpty) return 0;

    var fetched = 0;
    const batchSize = 25;
    for (var i = 0; i < toFetch.length; i += batchSize) {
      final chunk = toFetch.sublist(
        i,
        i + batchSize < toFetch.length ? i + batchSize : toFetch.length,
      );
      final names = [for (var j = 0; j < chunk.length; j++) ':id$j'];
      List<Map<String, dynamic>> rows;
      try {
        rows = await localDb.rows(
          'SELECT id, company_id, owner_type, owner_id, hash, mime, bytes_len, data_b64 '
          'FROM media WHERE id IN (${names.join(', ')})',
          {for (var j = 0; j < chunk.length; j++) 'id$j': chunk[j]},
        );
      } on Object catch (e) {
        if (isOfflineError(e) || isMissingMysqlTableError(e)) break;
        rethrow;
      }
      if (rows.isEmpty) continue;
      final nowIso = DateTime.now().toUtc().toIso8601String();
      await offlineDb.transaction((tx) async {
        for (final row in rows) {
          final b64 = row['data_b64'] as String?;
          if (b64 == null) continue;
          await offlineDb.save('media', {
            'id': row['id'],
            'company_id': row['company_id'],
            'owner_type': row['owner_type'],
            'owner_id': row['owner_id'],
            'hash': row['hash'],
            'mime': row['mime'],
            'bytes_len': row['bytes_len'],
            'data_b64': b64,
            'updated_at': nowIso,
          }, via: tx, upsert: true);
          fetched++;
        }
      });
      // Decode & warm disk cache for each fetched item without holding them all in RAM.
      for (final row in rows) {
        final id = row['id'] as String?;
        final b64 = row['data_b64'] as String?;
        final hash = row['hash'] as String?;
        if (id == null || b64 == null) continue;
        final hp = (hash != null && hash.length >= 12) ? hash.substring(0, 12) : null;
        try {
          final bytes = await _decodeBase64Async(b64);
          await _writeDisk(id, hp, bytes);
        } on Object {
          // Ignore malformed entry.
        }
      }
      if (batchDelay > Duration.zero && i + batchSize < toFetch.length) {
        await Future<void>.delayed(batchDelay);
      }
    }
    return fetched;
  }
}
