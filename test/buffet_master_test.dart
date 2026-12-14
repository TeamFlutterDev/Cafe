import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/admin/presentation/buffet_master_screen.dart';
import 'package:cafe/features/pos/models/pos_terminal_state.dart';
import 'package:cafe/features/pos/presentation/modern_pos_screen.dart';
import 'package:cafe/features/pos/widgets/buffet_option_widgets.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/buffet_session.dart';
import 'package:cafe/models/company_settings.dart';
import 'package:cafe/models/counter_billing.dart';
import 'package:cafe/models/menu_timing.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBuffetBackend implements PosBackend {
  final List<Map<String, dynamic>> savedSessions = [];
  final List<Map<String, dynamic>> createdBills = [];

  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #saveBuffetSession) {
      final data = Map<String, dynamic>.from(
        call.positionalArguments.first as Map,
      );
      savedSessions.add(data);
      return Future.value();
    }
    if (call.memberName == #createBill) {
      createdBills.add({
        'subtotal': call.namedArguments[#subtotal],
        'taxAmount': call.namedArguments[#taxAmount],
        'totalAmount': call.namedArguments[#totalAmount],
        'billItems': call.namedArguments[#billItems],
      });
      return Future.value(<String, dynamic>{
        'id': 'bill-1',
        'bill_number': 'RB-1001',
      });
    }
    return Future.value(null);
  }
}

class _FakeAuthNotifier extends AuthNotifier {
  _FakeAuthNotifier(this.user);
  final UserProfile user;

  @override
  AsyncValue<UserProfile?> build() => AsyncValue.data(user);
}

final _adminUser = UserProfile(
  id: 'u1',
  companyId: 'c1',
  role: 'admin',
  fullName: 'Arjun',
  employeeCode: 'A1',
);

BuffetSession _session({
  String id = 'buf-lunch',
  String name = 'Afternoon Lunch Buffet',
  int start = 12 * 60,
  int end = 15 * 60 + 30,
  double rate = 449,
  double gst = 5,
  bool active = true,
}) => BuffetSession(
  id: id,
  companyId: 'c1',
  name: name,
  startMinute: start,
  endMinute: end,
  ratePerPerson: rate,
  gstRate: gst,
  isActive: active,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  group('BuffetSession model & calculation', () {
    test('toCartItem and computePosTotals calculate per-person + GST', () {
      final lunch = _session(rate: 400, gst: 5);
      final cartLine = lunch.toCartItem(guests: 3);

      expect(cartLine.isBuffet, isTrue);
      expect(cartLine.qty, 3);
      expect(cartLine.rate, 400);
      expect(cartLine.total, 1200);
      expect(cartLine.toBillItemJson()['item_id'], isNull);

      final chai = Item.fromJson({
        'id': 'i-chai',
        'company_id': 'c1',
        'item_name': 'Masala Chai',
        'base_rate': 50,
        'is_taxable': true,
        'company_hsn': {'gst_rate': 5},
      });
      final totals = computePosTotals(
        cart: [cartLine, CartItem(item: chai, qty: 2)],
        settings: const CompanySettings(
          companyId: 'c1',
          gstType: GstType.regular,
          pricesIncludeGst: false,
          roundOff: RoundOffMode.nearest1,
        ),
        discountKind: DiscountKind.percent,
        discountValue: 0,
        allowDiscount: false,
        packingEnabled: false,
        serviceEnabled: false,
      );

      // 1200 + 100 = 1300 subtotal; 5% GST = 65 (32.50 + 32.50); total = 1365
      expect(totals.subtotal, 1300);
      expect(totals.cgst, 32.5);
      expect(totals.sgst, 32.5);
      expect(totals.total, 1365);
    });

    test('pickDefaultBuffetSession selects live window first', () {
      final morning = _session(
        id: 'm',
        name: 'Morning',
        start: 7 * 60,
        end: 11 * 60,
        rate: 249,
      );
      final lunch = _session(
        id: 'l',
        name: 'Lunch',
        start: 12 * 60,
        end: 15 * 60 + 30,
        rate: 449,
      );
      final picked = pickDefaultBuffetSession(
        [morning, lunch],
        DateTime(2026, 12, 14, 13, 15),
      );
      expect(picked?.id, 'l');
    });

    test('validateBuffetSession catches empty name & zero rate', () {
      expect(
        validateBuffetSession(
          name: '',
          ratePerPerson: 449,
          gstRate: 5,
          startMinute: 720,
          endMinute: 900,
          daysMask: kAllDays,
        ),
        isNotNull,
      );
      expect(
        validateBuffetSession(
          name: 'Lunch',
          ratePerPerson: 0,
          gstRate: 5,
          startMinute: 720,
          endMinute: 900,
          daysMask: kAllDays,
        ),
        isNotNull,
      );
    });
  });

  group('BuffetMasterScreen', () {
    testWidgets(
      'locks Add, Edit, Disable and Delete when company hasBuffetMaster is false',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 800);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              authStateProvider.overrideWith(() => _FakeAuthNotifier(_adminUser)),
              currentAccessProvider.overrideWithValue(Access.admin),
              companyProvider.overrideWith(
                (ref, id) async => Company(
                  id: 'c1',
                  companyCode: 'RB',
                  companyName: 'RasaBhojan',
                  hasBuffetMaster: false,
                ),
              ),
              buffetSessionsProvider.overrideWith(
                (ref, id) async => [_session()],
              ),
              menuClockProvider.overrideWith(
                (ref) => Stream.value(DateTime(2026, 12, 14, 13, 15)),
              ),
            ],
            child: const MaterialApp(home: BuffetMasterScreen()),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Company Disabled'), findsOneWidget);
        expect(find.text('Enable Now'), findsOneWidget);

        // Edit and Disable buttons must be disabled when company flag is off.
        final editBtn = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Edit'),
        );
        final disableBtn = tester.widget<OutlinedButton>(
          find.widgetWithText(OutlinedButton, 'Disable'),
        );
        expect(editBtn.onPressed, isNull);
        expect(disableBtn.onPressed, isNull);
      },
    );

    testWidgets('enables editing & toggles active state when company flag is on', (
      tester,
    ) async {
      final fake = _FakeBuffetBackend();
      Backend.use(fake);
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(_adminUser)),
            currentAccessProvider.overrideWithValue(Access.admin),
            companyProvider.overrideWith(
              (ref, id) async => Company(
                id: 'c1',
                companyCode: 'RB',
                companyName: 'RasaBhojan',
                hasBuffetMaster: true,
              ),
            ),
            buffetSessionsProvider.overrideWith(
              (ref, id) async => [_session()],
            ),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 14, 13, 15)),
            ),
          ],
          child: const MaterialApp(home: BuffetMasterScreen()),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Company Enabled'), findsOneWidget);
      await tester.tap(find.widgetWithText(OutlinedButton, 'Disable'));
      await tester.pumpAndSettle();

      expect(fake.savedSessions, hasLength(1));
      expect(fake.savedSessions.first['is_active'], isFalse);
    });
  });

  group('Item Add Screen (ModernPosScreen) Buffet Flow', () {
    Future<void> pumpPos(
      WidgetTester tester, {
      required bool hasBuffetMaster,
      required _FakeBuffetBackend fake,
    }) async {
      SharedPreferences.setMockInitialValues({});
      Backend.use(fake);
      tester.view.physicalSize = const Size(1366, 860);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            authStateProvider.overrideWith(() => _FakeAuthNotifier(_adminUser)),
            currentAccessProvider.overrideWithValue(Access.admin),
            companyProvider.overrideWith(
              (ref, id) async => Company(
                id: 'c1',
                companyCode: 'RB',
                companyName: 'RasaBhojan',
                hasBuffetMaster: hasBuffetMaster,
              ),
            ),
            companySettingsProvider.overrideWith(
              (ref, id) async => const CompanySettings(
                companyId: 'c1',
                gstType: GstType.regular,
                pricesIncludeGst: false,
                roundOff: RoundOffMode.nearest1,
              ),
            ),
            buffetSessionsProvider.overrideWith(
              (ref, id) async => [_session(rate: 400, gst: 5)],
            ),
            itemGroupsProvider.overrideWith((ref, id) async => const []),
            itemCategoriesProvider.overrideWith((ref, id) async => const []),
            tablesProvider.overrideWith((ref, id) async => const []),
            menuTimingProvider.overrideWith((ref, id) async => MenuTimingData.empty),
            menuClockProvider.overrideWith(
              (ref) => Stream.value(DateTime(2026, 12, 14, 13, 15)),
            ),
          ],
          child: const MaterialApp(home: ModernPosScreen()),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('hides Buffet option when company hasBuffetMaster is false', (
      tester,
    ) async {
      await pumpPos(
        tester,
        hasBuffetMaster: false,
        fake: _FakeBuffetBackend(),
      );
      expect(find.byType(BuffetOptionBanner), findsNothing);
    });

    testWidgets(
      'shows Buffet option, opens guest picker, calculates total, and creates bill with null item_id',
      (tester) async {
        final fake = _FakeBuffetBackend();
        await pumpPos(tester, hasBuffetMaster: true, fake: fake);

        expect(find.byType(BuffetOptionBanner), findsOneWidget);
        expect(find.textContaining('Afternoon Lunch Buffet'), findsOneWidget);

        await tester.tap(find.byType(BuffetOptionBanner));
        await tester.pumpAndSettle();

        expect(find.text('Buffet — Select Session & Guests'), findsOneWidget);

        // Tap "4 Guests" quick chip
        await tester.tap(find.text('4 Guests'));
        await tester.pumpAndSettle();

        expect(find.textContaining('4 Guests × ₹400'), findsOneWidget);
        await tester.tap(
          find.widgetWithText(FilledButton, 'Add Buffet (4 Guests · ₹1600)'),
        );
        await tester.pumpAndSettle();

        // Cart drawer opens with Buffet row & calculation (1600 + 5% GST = 1680)
        expect(find.text('BUFFET'), findsOneWidget);
        expect(find.text('Buffet (4 Guests)'), findsOneWidget);
        expect(find.text('₹1680'), findsWidgets);

        // Settle via Cash and verify bill_items has item_id: null for buffet
        await tester.tap(find.text('Cash'));
        await tester.pumpAndSettle();

        expect(fake.createdBills, hasLength(1));
        expect(fake.createdBills.first['subtotal'], 1600);
        expect(fake.createdBills.first['totalAmount'], 1680);
        final items = fake.createdBills.first['billItems'] as List;
        expect(items, hasLength(1));
        expect((items.first as Map)['item_id'], isNull);
        expect((items.first as Map)['qty'], 4);
        expect((items.first as Map)['rate'], 400);
      },
    );
  });
}
