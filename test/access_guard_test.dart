import 'package:cafe/core/access/access_guard.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late bool? result;

  Future<void> pump(WidgetTester tester, Access access) async {
    result = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentAccessProvider.overrideWithValue(access),
          approverCheckProvider.overrideWithValue(
            (username, password, key) async =>
                username == 'boss' && password == 'ok' ? null : 'Wrong password',
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async =>
                    result = await ensureAccess(context, 'tab.reprint'),
                child: const Text('go'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('go'));
    await tester.pumpAndSettle();
  }

  testWidgets('allowed actions run without asking', (tester) async {
    await pump(tester, const Access({'tab.reprint': AccessLevel.allow}));
    expect(result, isTrue);
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('denied actions are refused with a message', (tester) async {
    await pump(tester, const Access({}));
    expect(result, isFalse);
    expect(find.textContaining('do not have access'), findsOneWidget);
  });

  testWidgets('"ask" continues only after a manager approves', (tester) async {
    await pump(tester, const Access({'tab.reprint': AccessLevel.ask}));
    expect(find.text('Manager approval'), findsOneWidget);

    await tester.enterText(find.byKey(const ValueKey('approve-user')), 'boss');
    await tester.enterText(find.byKey(const ValueKey('approve-pass')), 'bad');
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(find.text('Wrong password'), findsOneWidget);
    expect(result, isNull);

    await tester.enterText(find.byKey(const ValueKey('approve-pass')), 'ok');
    await tester.tap(find.text('Approve'));
    await tester.pumpAndSettle();
    expect(result, isTrue);
  });

  testWidgets('cancelling the approval refuses the action', (tester) async {
    await pump(tester, const Access({'tab.reprint': AccessLevel.ask}));
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(result, isFalse);
  });
}
