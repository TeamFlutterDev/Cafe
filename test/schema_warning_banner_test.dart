import 'package:cafe/core/services/supabase_service.dart';
import 'package:cafe/core/widgets/schema_warning_banner.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget host() => const MaterialApp(
  home: Scaffold(body: SchemaWarningBanner(child: Text('content'))),
);

void main() {
  tearDown(() => SupabaseService.schemaWarnings.value = const {});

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
}
