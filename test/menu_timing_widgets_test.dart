import 'package:cafe/features/orders/widgets/counter_style.dart';
import 'package:cafe/features/pos/widgets/menu_timing_chip.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

MenuSession session(String id, String name, int start, int end, int order) =>
    MenuSession(
      id: id,
      companyId: 'co',
      name: name,
      startMinute: start,
      endMinute: end,
      sortOrder: order,
      color: '#D97706',
    );

final morning = session('m', 'Morning', 420, 690, 1);
final night = session('n', 'Night', 1140, 1410, 2);

// Monday 8:30 am — Morning is running.
final clock = DateTime(2026, 12, 7, 8, 30);

Widget host(MenuTimingData data, {DateTime? now}) => ProviderScope(
  overrides: [
    menuTimingProvider('co').overrideWith((ref) async => data),
    menuClockProvider.overrideWith((ref) => Stream.value(now ?? clock)),
  ],
  child: const MaterialApp(
    home: Scaffold(body: MenuTimingChip(companyId: 'co')),
  ),
);

void main() {
  testWidgets('shows nothing when the restaurant has no timings', (t) async {
    await t.pumpWidget(host(MenuTimingData.empty));
    await t.pump();
    expect(find.byType(PopupMenuButton<String>), findsNothing);
  });

  testWidgets('shows the running timing and when it ends', (t) async {
    await t.pumpWidget(
      host(MenuTimingData(sessions: [morning, night], itemSessions: const {})),
    );
    await t.pump();
    expect(find.text('Morning menu · till 11:30 am'), findsOneWidget);
  });

  testWidgets('says so between timings', (t) async {
    await t.pumpWidget(
      host(
        MenuTimingData(sessions: [morning, night], itemSessions: const {}),
        now: DateTime(2026, 12, 7, 17),
      ),
    );
    await t.pump();
    expect(find.text('No timing now · all-day items'), findsOneWidget);
  });

  testWidgets('switching to another menu is remembered', (t) async {
    await t.pumpWidget(
      host(MenuTimingData(sessions: [morning, night], itemSessions: const {})),
    );
    await t.pump();

    await t.tap(find.byType(PopupMenuButton<String>));
    await t.pumpAndSettle();
    await t.tap(find.text('Night').last);
    await t.pumpAndSettle();

    expect(find.text('Night menu · switched'), findsOneWidget);
  });

  testWidgets('the counter header carries the timing chip on the right', (
    t,
  ) async {
    t.view.physicalSize = const Size(1280, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      ProviderScope(
        overrides: [
          menuTimingProvider('co').overrideWith(
            (ref) async =>
                MenuTimingData(sessions: [morning, night], itemSessions: const {}),
          ),
          menuClockProvider.overrideWith((ref) => Stream.value(clock)),
        ],
        child: const MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                CounterAppBar(
                  userName: 'Admin',
                  trailing: MenuTimingChip(companyId: 'co'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await t.pump();

    final chip = find.text('Morning menu · till 11:30 am');
    expect(chip, findsOneWidget);
    expect(
      t.getTopLeft(chip).dx,
      greaterThan(t.getTopLeft(find.text('Main system')).dx),
    );
    expect(
      t.getTopLeft(chip).dx,
      lessThan(t.getTopLeft(find.text('Logged in:')).dx),
    );
  });

  group('MenuTimingView', () {
    final data = MenuTimingData(
      sessions: [morning, night],
      itemSessions: {
        'idli': {'m'},
      },
    );

    test('does nothing when no timing is configured', () {
      final view = MenuTimingView(
        timing: MenuTimingData.empty,
        now: clock,
        pickedSessionId: null,
      );
      expect(view.isConfigured, isFalse);
      expect(view.showsInGrid('idli'), isTrue);
      expect(view.isOutOfTime('idli'), isFalse);
    });

    test('hides out-of-time items from the grid but flags them', () {
      final late = MenuTimingView(
        timing: data,
        now: DateTime(2026, 12, 7, 13),
        pickedSessionId: null,
      );
      expect(late.showsInGrid('idli'), isFalse);
      expect(late.isOutOfTime('idli'), isTrue);
      expect(late.showsInGrid('coffee'), isTrue);
    });

    test('a manual switch lists that menu but keeps the real-clock flag', () {
      final switched = MenuTimingView(
        timing: data,
        now: DateTime(2026, 12, 7, 20),
        pickedSessionId: 'm',
      );
      expect(switched.showsInGrid('idli'), isTrue);
      expect(switched.isOutOfTime('idli'), isTrue);
    });
  });

  group('OutOfTimeMark', () {
    testWidgets('leaves in-time tiles untouched', (t) async {
      await t.pumpWidget(
        const MaterialApp(
          home: OutOfTimeMark(outOfTime: false, child: Text('Dosa')),
        ),
      );
      expect(find.byIcon(Icons.schedule_rounded), findsNothing);
    });

    testWidgets('marks out-of-time tiles and keeps them tappable', (t) async {
      var taps = 0;
      await t.pumpWidget(
        MaterialApp(
          home: OutOfTimeMark(
            outOfTime: true,
            child: GestureDetector(
              onTap: () => taps++,
              child: const SizedBox(width: 120, height: 80, child: Text('Pongal')),
            ),
          ),
        ),
      );
      expect(find.byIcon(Icons.schedule_rounded), findsOneWidget);
      await t.tap(find.text('Pongal'));
      expect(taps, 1);
    });
  });
}
