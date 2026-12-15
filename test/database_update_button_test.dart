import 'dart:io';

import 'package:cafe/core/local/app_bootstrap.dart';
import 'package:cafe/core/local/local_schema.dart';
import 'package:cafe/features/admin/presentation/widgets/database_update_button.dart';
import 'package:cafe/features/admin/presentation/widgets/local_schema_update_dialog.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';

import 'local/schema_check_test.dart' show FakeSchemaDb;

/// Keeps a counter, to prove the page is not rebuilt from scratch.
class _Page extends StatefulWidget {
  const _Page();

  @override
  State<_Page> createState() => _PageState();
}

class _PageState extends State<_Page> {
  int taps = 0;

  @override
  Widget build(BuildContext context) => TextButton(
    onPressed: () => setState(() => taps++),
    child: Text('taps $taps'),
  );
}

void main() {
  GoogleFonts.config.allowRuntimeFetching = false;
  final button = find.text('Database update');
  final tables = LocalSchema.tablesIn(
    File('assets/sql/local_schema.sql').readAsStringSync(),
  );

  tearDown(() => activeLocalDb = null);

  Future<void> pumpBar(WidgetTester tester, {VoidCallback? onPressed}) =>
      tester.pumpWidget(
        ProviderScope(
          overrides: [currentAccessProvider.overrideWithValue(Access.admin)],
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => DatabaseUpdateBar(
                  onPressed:
                      onPressed ??
                      () => LocalSchemaUpdateDialog.updateActive(
                        context,
                        activeLocalDb!,
                      ),
                  child: const _Page(),
                ),
              ),
            ),
          ),
        ),
      );

  /// The schema file is read on another isolate, which needs real time.
  Future<void> tapAndCheck(WidgetTester tester) async {
    await tester.runAsync(() async {
      await tester.tap(button);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pumpAndSettle();
  }

  testWidgets('is hidden in Cloud mode', (tester) async {
    await pumpBar(tester);
    expect(button, findsNothing);
    expect(find.text('taps 0'), findsOneWidget);
  });

  testWidgets('appears and goes away without resetting the page', (
    tester,
  ) async {
    final db = activeLocalDb = FakeSchemaDb(tables);
    var pressed = 0;
    await pumpBar(tester, onPressed: () => pressed++);
    expect(button, findsNothing);
    await tester.tap(find.text('taps 0'));
    await tester.pump();

    db.missingSchema.value = {'buffet_session.diet_mode'};
    await tester.pump();
    expect(button, findsOneWidget);
    expect(find.text('taps 1'), findsOneWidget);
    expect(
      tester.getBottomRight(button).dx,
      greaterThan(tester.getCenter(find.byType(Scaffold)).dx),
    );
    await tester.tap(button);
    expect(pressed, 1);

    db.missingSchema.value = const {};
    await tester.pump();
    expect(button, findsNothing);
    expect(find.text('taps 1'), findsOneWidget);
  });

  testWidgets('fits a phone and clears the status bar once', (tester) async {
    tester.view.physicalSize = const Size(375, 700);
    tester.view.devicePixelRatio = 1;
    tester.view.padding = const FakeViewPadding(top: 30);
    addTearDown(tester.view.reset);
    activeLocalDb = FakeSchemaDb(tables)
      ..missingSchema.value = {'buffet_session'};
    await pumpBar(tester);
    expect(tester.getTopLeft(find.byType(OutlinedButton)).dy, 38);
    expect(MediaQuery.paddingOf(tester.element(find.byType(_Page))).top, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opens the update box with what is missing', (tester) async {
    final columns = {...tables['buffet_session']!}
      ..removeAll({'diet_mode', 'child_rate'});
    activeLocalDb = FakeSchemaDb({...tables, 'buffet_session': columns})
      ..missingSchema.value = {'buffet_session.diet_mode'};
    await pumpBar(tester);
    await tapAndCheck(tester);

    expect(find.text('Update local database tables'), findsOneWidget);
    expect(
      find.text('The server is missing 2 fields this app needs.'),
      findsOneWidget,
    );
    expect(find.textContaining('→'), findsNothing);

    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(button, findsOneWidget);
  });

  testWidgets('clears when another device already updated the server', (
    tester,
  ) async {
    activeLocalDb = FakeSchemaDb(tables)
      ..missingSchema.value = {'buffet_session.diet_mode'};
    await pumpBar(tester);
    await tapAndCheck(tester);

    expect(find.text('Update local database tables'), findsNothing);
    expect(button, findsNothing);
    expect(find.textContaining('already up to date'), findsOneWidget);
    await tester.pump(const Duration(seconds: 6));
    await tester.pumpAndSettle();
  });
}
