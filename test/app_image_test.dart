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
}
