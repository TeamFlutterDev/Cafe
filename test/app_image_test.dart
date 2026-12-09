import 'dart:convert';

import 'package:cafe/core/local/local_media_store.dart';
import 'package:cafe/core/local/offline_db.dart';
import 'package:cafe/core/widgets/app_image.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('isAssetImagePath detects bundled asset prefixes', () {
    expect(isAssetImagePath('assets/images/menu/dosa_plain.jpg'), isTrue);
    expect(isAssetImagePath('asset://assets/images/menu/dosa_plain.jpg'), isTrue);
    expect(isAssetImagePath('https://example.com/a.jpg'), isFalse);
    expect(isAssetImagePath(null), isFalse);
    expect(isAssetImagePath(''), isFalse);
  });

  test('appImageProvider returns AssetImage or NetworkImage appropriately', () {
    expect(appImageProvider(null), isNull);
    expect(appImageProvider('  '), isNull);
    expect(
      appImageProvider('assets/images/menu/group_dosa.jpg'),
      isA<AssetImage>().having(
        (i) => i.assetName,
        'assetName',
        'assets/images/menu/group_dosa.jpg',
      ),
    );
    expect(
      appImageProvider('asset://assets/images/menu/group_dosa.jpg'),
      isA<AssetImage>().having(
        (i) => i.assetName,
        'assetName',
        'assets/images/menu/group_dosa.jpg',
      ),
    );
    expect(
      appImageProvider('https://example.com/food.png'),
      isA<NetworkImage>(),
    );
    expect(
      appImageProvider('local-media://m1?h=abcdef123456'),
      isA<LocalMediaImageProvider>().having(
        (p) => p.url,
        'url',
        'local-media://m1?h=abcdef123456',
      ),
    );
  });

  test('LocalMediaStore parses local-media URLs and loads cached SQLite bytes', () async {
    LocalMediaStore.clearMemoryCache();
    expect(LocalMediaStore.isLocalMediaUrl('local-media://id-1?h=abc123'), isTrue);
    expect(LocalMediaStore.parseMediaId('local-media://id-1?h=abc123'), 'id-1');
    expect(LocalMediaStore.parseHashPrefix('local-media://id-1?h=abc123'), 'abc123');

    final offlineDb = await OfflineDb.openInMemory();
    final sampleBytes = [137, 80, 78, 71, 13, 10, 26, 10];
    await offlineDb.save('media', {
      'id': 'id-1',
      'company_id': 'c1',
      'owner_type': 'item',
      'owner_id': 'itm-1',
      'hash': 'abc123def456',
      'mime': 'image/png',
      'bytes_len': sampleBytes.length,
      'data_b64': base64Encode(sampleBytes),
      'updated_at': DateTime.now().toUtc().toIso8601String(),
    });

    final loaded = await LocalMediaStore.loadBytes(
      'local-media://id-1?h=abc123',
      offlineDb: offlineDb,
    );
    expect(loaded, sampleBytes);
    await offlineDb.close();
  });

  testWidgets('AppImage renders local asset and blank fallback', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            AppImage(
              url: 'assets/images/menu/group_dosa.jpg',
              width: 48,
              height: 48,
              fallback: Icon(Icons.broken_image),
            ),
            AppImage(
              url: '',
              width: 48,
              height: 48,
              fallback: Icon(Icons.fastfood),
            ),
          ],
        ),
      ),
    );

    expect(find.byType(Image), findsOneWidget);
    expect(find.byIcon(Icons.fastfood), findsOneWidget);
  });

  testWidgets('AppImage wraps local-media:// with ResizeImage when memCacheWidth is set', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: AppImage(
          url: 'local-media://m1?h=abcdef123456',
          memCacheWidth: 360,
          fallback: Icon(Icons.fastfood),
        ),
      ),
    );
    final img = tester.widget<Image>(find.byType(Image));
    expect(img.image, isA<ResizeImage>());
    final resized = img.image as ResizeImage;
    expect(resized.width, 360);
    expect(resized.imageProvider, isA<LocalMediaImageProvider>());
  });

  test('LocalMediaStore in-memory LRU cache bounds memory and preserves hits', () async {
    LocalMediaStore.clearMemoryCache();
    final offlineDb = await OfflineDb.openInMemory();
    final sampleBytes = [137, 80, 78, 71, 13, 10, 26, 10];
    for (var i = 0; i < 130; i++) {
      await offlineDb.save('media', {
        'id': 'id-$i',
        'company_id': 'c1',
        'owner_type': 'item',
        'owner_id': 'itm-$i',
        'hash': 'hash${i.toString().padLeft(8, '0')}',
        'mime': 'image/png',
        'bytes_len': sampleBytes.length,
        'data_b64': base64Encode(sampleBytes),
        'updated_at': DateTime.now().toUtc().toIso8601String(),
      });
      final loaded = await LocalMediaStore.loadBytes(
        'local-media://id-$i?h=hash${i.toString().padLeft(8, '0')}',
        offlineDb: offlineDb,
      );
      expect(loaded, sampleBytes);
    }
    // Entry 0 should have been evicted (> 120 entries), whereas recent entries
    // remain in the RAM LRU cache even without a database argument.
    expect(
      await LocalMediaStore.loadBytes(
        'local-media://id-0?h=hash${0.toString().padLeft(8, '0')}',
      ),
      isNull,
    );
    expect(
      await LocalMediaStore.loadBytes(
        'local-media://id-129?h=hash${129.toString().padLeft(8, '0')}',
      ),
      sampleBytes,
    );
    await offlineDb.close();
  });
}
