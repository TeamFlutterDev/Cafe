import 'package:cafe/features/kitchen/kitchen_screen.dart';
import 'package:cafe/features/kitchen/widgets/kds_prep_rail.dart';
import 'package:cafe/features/kitchen/widgets/kds_style.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

List<KotMaster> _sampleKots(DateTime now) => [
  KotMaster(
    id: 'k1',
    companyId: 'c1',
    billId: 'b1',
    kotNumber: 'KOT-101',
    tableName: 'T-04',
    coverNumber: 2,
    status: KotStatus.inProgress,
    createdBy: 'u1',
    isPrinted: true,
    createdAt: now.subtract(const Duration(minutes: 12, seconds: 20)),
    items: [
      KotItem(
        id: 'ki1',
        kotId: 'k1',
        billItemId: 'bi1',
        itemNameSnapshot: 'Ghee Roast Masala Dosa',
        qty: 2,
        notes: 'Extra crisp, chutney separate',
        status: KotItemStatus.inProgress,
      ),
      KotItem(
        id: 'ki2',
        kotId: 'k1',
        billItemId: 'bi2',
        itemNameSnapshot: 'Madras Filter Coffee',
        qty: 2,
        status: KotItemStatus.done,
      ),
    ],
  ),
  KotMaster(
    id: 'k2',
    companyId: 'c1',
    billId: 'b2',
    kotNumber: 'KOT-102',
    status: KotStatus.pending,
    createdBy: 'u2',
    createdAt: now.subtract(const Duration(minutes: 3)),
    items: [
      KotItem(
        id: 'ki3',
        kotId: 'k2',
        billItemId: 'bi3',
        itemNameSnapshot: 'Ghee Roast Masala Dosa',
        qty: 3,
        status: KotItemStatus.pending,
      ),
      KotItem(
        id: 'ki4',
        kotId: 'k2',
        billItemId: 'bi4',
        itemNameSnapshot: 'Paneer Tikka Panini',
        qty: 1,
        notes: 'No onion',
        status: KotItemStatus.pending,
      ),
    ],
  ),
  KotMaster(
    id: 'k3',
    companyId: 'c1',
    billId: 'b3',
    kotNumber: 'KOT-103',
    tableName: 'T-01',
    coverNumber: 1,
    status: KotStatus.done,
    createdBy: 'u1',
    createdAt: now.subtract(const Duration(minutes: 7)),
    items: [
      KotItem(
        id: 'ki5',
        kotId: 'k3',
        billItemId: 'bi5',
        itemNameSnapshot: 'Classic Club Sandwich',
        qty: 2,
        status: KotItemStatus.done,
      ),
    ],
  ),
];

void main() {
  test('computeSlaTier, formatElapsedMmSs, and aggregateActivePrep work accurately', () {
    final now = DateTime(2026, 12, 4, 19, 30, 0);
    final kots = _sampleKots(now);

    expect(computeSlaTier(kots[0], now), SlaTier.urgent);
    expect(computeSlaTier(kots[1], now), SlaTier.fresh);
    expect(computeSlaTier(kots[2], now), SlaTier.fresh); // done stays fresh
    expect(formatElapsedMmSs(kots[0].createdAt, now), '12:20');

    final prep = aggregateActivePrep(kots);
    // Dosa: 2 (in_progress) + 3 (pending) = 5 across 2 KOTs; Coffee is done so excluded
    expect(prep.first.name, 'Ghee Roast Masala Dosa');
    expect(prep.first.totalQty, 5);
    expect(prep.first.kotIds.length, 2);
    expect(prep.any((p) => p.name == 'Madras Filter Coffee'), isFalse);
  });

  testWidgets('KitchenScreen renders desktop KDS, 3-Lane Pass, highlight, bump and recall', (tester) async {
    final now = DateTime.now();
    final kots = _sampleKots(now);

    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeKotsProvider('c1').overrideWith((ref) async => kots),
        ],
        child: const MaterialApp(
          home: KitchenScreen(companyId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kitchen Pass & KOT Monitor'), findsOneWidget);

    // Defaults to Queued tab (only KOT-102 is pending), with Queued first and All Tickets last.
    expect(find.text('KOT-102'), findsOneWidget);
    expect(find.text('KOT-101'), findsNothing);
    expect(find.text('KOT-103'), findsNothing);
    final queuedX = tester.getTopLeft(find.text('Queued')).dx;
    final onFireX = tester.getTopLeft(find.text('On Fire')).dx;
    final readyX = tester.getTopLeft(find.text('Ready / Pass')).dx;
    final allX = tester.getTopLeft(find.text('All Tickets')).dx;
    expect(queuedX, lessThan(onFireX));
    expect(onFireX, lessThan(readyX));
    expect(readyX, lessThan(allX));

    // Tap All Tickets to view all active KOTs
    await tester.tap(find.text('All Tickets'));
    await tester.pumpAndSettle();

    expect(find.text('KOT-101'), findsOneWidget);
    expect(find.text('KOT-102'), findsOneWidget);
    expect(find.text('KOT-103'), findsOneWidget);
    expect(find.text('5×'), findsOneWidget); // All-Day Prep Dosa total
    expect(find.text('ALL-DAY PREP'), findsOneWidget);
    expect(find.text('Extra crisp, chutney separate'), findsOneWidget);

    // Close and re-open All-Day Prep manually
    await tester.tap(find.byTooltip('Close All-Day Prep'));
    await tester.pumpAndSettle();
    expect(find.text('ALL-DAY PREP'), findsNothing);

    await tester.tap(find.text('All-Day Prep (2)'));
    await tester.pumpAndSettle();
    expect(find.text('ALL-DAY PREP'), findsOneWidget);

    // Switch to 3-Lane Pass
    await tester.tap(find.text('3-Lane Pass'));
    await tester.pumpAndSettle();
    expect(find.text('QUEUED'), findsWidgets);
    expect(find.text('ON THE FIRE'), findsOneWidget);
    expect(find.text('READY FOR PICKUP'), findsOneWidget);

    for (final label in ['Start Preparing', 'Mark All Ready', 'Bump / Served']) {
      final textWidget = tester.widget<Text>(find.text(label));
      expect(textWidget.style?.color, Colors.white);
      expect(textWidget.style?.fontSize, 14);
    }

    // Bump KOT-103 off pass and Recall it back
    await tester.tap(find.text('Bump / Served'));
    await tester.pumpAndSettle();
    expect(find.text('KOT-103'), findsNothing);
    expect(find.text('Recall (1)'), findsOneWidget);

    await tester.tap(find.text('Recall (1)'));
    await tester.pumpAndSettle();
    expect(find.text('KOT-103'), findsOneWidget);

    // KitchenScreen follows the app's Theme brightness (Light vs Dark)
    final lightScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(lightScaffold.backgroundColor, const Color(0xFFF3F0EB));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeKotsProvider('c1').overrideWith((ref) async => kots),
        ],
        child: MaterialApp(
          theme: ThemeData.dark(),
          home: const KitchenScreen(companyId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final darkScaffold = tester.widget<Scaffold>(find.byType(Scaffold));
    expect(darkScaffold.backgroundColor, const Color(0xFF0B0D12));
    expect(tester.takeException(), isNull);
  });

  testWidgets('All-Day Prep hides automatically when there are no active items', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1400, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeKotsProvider('c1').overrideWith((ref) async => const []),
        ],
        child: const MaterialApp(
          home: KitchenScreen(companyId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kitchen Pass Clear!'), findsOneWidget);
    expect(find.text('ALL-DAY PREP'), findsNothing);
    expect(find.textContaining('All-Day Prep ('), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('KitchenScreen renders cleanly on 390px mobile viewport', (tester) async {
    final kots = _sampleKots(DateTime.now());

    await tester.binding.setSurfaceSize(const Size(390, 844));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeKotsProvider('c1').overrideWith((ref) async => kots),
        ],
        child: const MaterialApp(
          home: KitchenScreen(companyId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Kitchen Pass & KOT Monitor'), findsOneWidget);
    expect(find.text('KOT-102'), findsOneWidget);
    expect(find.text('KOT-101'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('computeKdsGridLayout enforces 4-10 cols and 150px minimum card width', () {
    final normal = computeKdsGridLayout(
      contentWidth: 1376,
      compact: false,
      targetCols: 7,
    );
    expect(normal.cols, 4);
    expect(normal.gap, 14.0);

    final compact7 = computeKdsGridLayout(
      contentWidth: 1376,
      compact: true,
      targetCols: 7,
    );
    expect(compact7.cols, 7);
    expect(compact7.gap, 8.0);
    expect(compact7.cardWidth, closeTo(189.7, 0.2));
    expect(compact7.isUltra, isFalse);

    final compact8 = computeKdsGridLayout(
      contentWidth: 1376,
      compact: true,
      targetCols: 8,
    );
    expect(compact8.cols, 8);
    expect(compact8.cardWidth, closeTo(165.0, 0.2));
    expect(compact8.isUltra, isTrue);

    // 10 columns on 1376px clamps to 8 so cardWidth stays >= 150px.
    final clamped10 = computeKdsGridLayout(
      contentWidth: 1376,
      compact: true,
      targetCols: 10,
    );
    expect(clamped10.cols, 8);
    expect(clamped10.cardWidth, greaterThanOrEqualTo(kKdsMinCompactCardWidth));

    // On a 1920px wall display, 10 columns fit above 150px each.
    final wall10 = computeKdsGridLayout(
      contentWidth: 1896,
      compact: true,
      targetCols: 10,
    );
    expect(wall10.cols, 10);
    expect(wall10.cardWidth, greaterThanOrEqualTo(kKdsMinCompactCardWidth));
  });

  testWidgets('Configurable Compact mode handles 24 orders, column stepper, and item cap', (tester) async {
    SharedPreferences.setMockInitialValues({});
    final now = DateTime.now();
    final manyKots = List.generate(24, (i) {
      final n = 201 + i;
      final itemCount = i == 0 ? 6 : 3;
      return KotMaster(
        id: 'mk-$n',
        companyId: 'c1',
        billId: 'mb-$n',
        kotNumber: 'KOT-$n',
        tableName: i.isEven ? 'T${i + 1}' : null,
        status: KotStatus.pending,
        createdBy: 'u1',
        createdAt: now.subtract(Duration(minutes: i == 0 ? 9 : (i % 8) + 1)),
        items: List.generate(
          itemCount,
          (j) => KotItem(
            id: 'mi-$n-$j',
            kotId: 'mk-$n',
            billItemId: 'mbi-$n-$j',
            itemNameSnapshot: 'Dish ${j + 1} Special',
            qty: j == 0 ? 2 : 1,
            notes: (i == 0 && j == 0) ? 'Less spicy' : null,
            status: KotItemStatus.pending,
          ),
        ),
      );
    });

    await tester.binding.setSurfaceSize(const Size(1440, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          activeKotsProvider('c1').overrideWith((ref) async => manyKots),
        ],
        child: const MaterialApp(
          home: KitchenScreen(companyId: 'c1'),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Compact starts off; config bar is hidden.
    expect(find.text('COLUMNS PER ROW'), findsNothing);

    // Enable Compact mode -> defaults to 7 cols and 4 + more cap.
    await tester.tap(find.text('Compact'));
    await tester.pumpAndSettle();

    expect(find.text('COLUMNS PER ROW'), findsOneWidget);
    expect(find.text('ITEMS CAP / CARD'), findsOneWidget);
    expect(find.text('Compact (7 cols)'), findsOneWidget);
    expect(find.text('KOT-201'), findsOneWidget);
    expect(find.text('KOT-224'), findsOneWidget);
    expect(find.text('⚑ Less spicy'), findsOneWidget);

    // 6-item KOT-201 is capped at 4 items with "+2 more items ▼" pill.
    final moreTwo = find.text('+2 more items ▼');
    expect(moreTwo, findsOneWidget);
    await tester.ensureVisible(moreTwo);
    await tester.tap(moreTwo);
    await tester.pumpAndSettle();
    expect(find.text('Show less ▲'), findsOneWidget);

    // Collapse back, then switch cap to "3 + more" -> "+3 more items ▼".
    await tester.tap(find.text('Show less ▲'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('3 + more'));
    await tester.pumpAndSettle();
    expect(find.text('+3 more items ▼'), findsOneWidget);

    // Switch cap to "All" -> no more pill.
    await tester.tap(find.text('All'));
    await tester.pumpAndSettle();
    expect(find.textContaining('more items'), findsNothing);

    // Close All-Day Prep and step up columns to 8 (ultra-compact <=185px), 9, and 10 (clamped to 9 at 150px min).
    await tester.tap(find.byTooltip('Close All-Day Prep'));
    await tester.pumpAndSettle();

    await tester.tap(find.byTooltip('More columns'));
    await tester.pumpAndSettle();
    expect(find.text('Compact (8 cols)'), findsOneWidget);

    await tester.tap(find.byTooltip('More columns'));
    await tester.tap(find.byTooltip('More columns'));
    await tester.pumpAndSettle();
    expect(find.textContaining('clamped 10→9 cols at min 150px'), findsOneWidget);

    // Step down back to 7 columns.
    await tester.tap(find.byTooltip('Fewer columns'));
    await tester.tap(find.byTooltip('Fewer columns'));
    await tester.tap(find.byTooltip('Fewer columns'));
    await tester.pumpAndSettle();
    expect(find.text('Compact (7 cols)'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
