import 'package:cafe/core/local/app_bootstrap.dart';
import 'package:cafe/core/local/local_db.dart';
import 'package:cafe/core/services/supabase_service.dart';
import 'package:cafe/core/widgets/schema_warning_banner.dart';
import 'package:cafe/core/widgets/shell_notifications.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host() => const MaterialApp(
  home: Scaffold(body: SchemaWarningBanner(child: Text('content'))),
);

void main() {
  tearDown(() {
    SupabaseService.schemaWarnings.value = const {};
    activeLocalDb = null;
  });

  testWidgets('shows nothing while the database is up to date', (t) async {
    await t.pumpWidget(host());
    expect(find.text('content'), findsOneWidget);
    expect(find.textContaining('Database update needed'), findsNothing);
  });

  testWidgets('lists the missing columns and can be dismissed', (t) async {
    SupabaseService.schemaWarnings.value = {'waiter_id', 'pax'};
    await t.pumpWidget(host());
    expect(find.textContaining('Database update needed'), findsOneWidget);
    expect(find.textContaining('pax, waiter_id'), findsOneWidget);

    await t.tap(find.byTooltip('Dismiss'));
    await t.pump();
    expect(find.textContaining('Database update needed'), findsNothing);
  });

  testWidgets('comes back when a new missing column is found', (t) async {
    SupabaseService.schemaWarnings.value = {'pax'};
    await t.pumpWidget(host());
    await t.tap(find.byTooltip('Dismiss'));
    await t.pump();

    SupabaseService.schemaWarnings.value = {'pax', 'round_off'};
    await t.pump();
    expect(find.textContaining('round_off'), findsOneWidget);
  });

  testWidgets('also surfaces LocalDb unknownColumns in Local mode', (t) async {
    final db = LocalDb(
      const LocalDbConfig(host: '127.0.0.1', database: 'cafe', user: 'u', password: 'p'),
    );
    activeLocalDb = db;
    await t.pumpWidget(host());
    expect(find.textContaining('Local database update needed'), findsNothing);

    db.noteUnknown('item_master', ['new_col']);
    await t.pump();
    expect(find.textContaining('Local database update needed'), findsOneWidget);
    expect(find.textContaining('item_master.new_col'), findsOneWidget);
  });

  testWidgets('ignores Supabase warnings when in Local mode', (t) async {
    final db = LocalDb(
      const LocalDbConfig(host: '127.0.0.1', database: 'cafe', user: 'u', password: 'p'),
    );
    activeLocalDb = db;
    await t.pumpWidget(host());

    SupabaseService.schemaWarnings.value = {'waiter_id'};
    await t.pump();
    expect(find.textContaining('Database update needed'), findsNothing);
    expect(find.textContaining('Local database update needed'), findsNothing);
  });

  testWidgets('Update now asks the shell to open the update in Local mode', (t) async {
    final db = LocalDb(
      const LocalDbConfig(host: '127.0.0.1', database: 'cafe', user: 'u', password: 'p'),
    );
    activeLocalDb = db;
    var tappedUpdate = false;

    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: NotificationListener<OpenLocalSchemaUpdateNotification>(
            onNotification: (_) {
              tappedUpdate = true;
              return true;
            },
            child: const SchemaWarningBanner(child: Text('content')),
          ),
        ),
      ),
    );

    // An older version alone is shown by the Database update button instead.
    db.schemaOutdated.value = true;
    await t.pump();
    expect(find.textContaining('Local database update needed'), findsNothing);

    db.noteUnknown('item_master', ['new_col']);
    await t.pump();
    expect(find.text('Update now'), findsOneWidget);

    await t.tap(find.text('Update now'));
    await t.pump();
    expect(tappedUpdate, isTrue);

    db.clearSchemaCache();
    await t.pump();
    expect(find.textContaining('Local database update needed'), findsNothing);
  });

  testWidgets('does not show Update now button in Cloud mode', (t) async {
    SupabaseService.schemaWarnings.value = {'waiter_id'};
    await t.pumpWidget(host());
    expect(find.textContaining('Database update needed'), findsOneWidget);
    expect(find.text('Update now'), findsNothing);
  });
}
