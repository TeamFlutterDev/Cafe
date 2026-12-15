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
  String dietMode = BuffetDietModes.both,
  int start = 12 * 60,
  int end = 15 * 60 + 30,
  double rate = 449,
  double weekendAdultRate = 0,
  double childRate = 0,
  double weekendChildRate = 0,
  double nonVegAdultRate = 0,
  double weekendNonVegAdultRate = 0,
  double nonVegChildRate = 0,
  double weekendNonVegChildRate = 0,
  bool kidsUnder5Free = true,
  int groupBuyPaid = 0,
  int groupFreeCount = 0,
  double gst = 5,
  bool active = true,
}) => BuffetSession(
  id: id,
  companyId: 'c1',
  name: name,
  dietMode: dietMode,
  startMinute: start,
  endMinute: end,
  ratePerPerson: rate,
  weekendAdultRate: weekendAdultRate,
  childRate: childRate,
  weekendChildRate: weekendChildRate,
  nonVegAdultRate: nonVegAdultRate,
  weekendNonVegAdultRate: weekendNonVegAdultRate,
  nonVegChildRate: nonVegChildRate,
  weekendNonVegChildRate: weekendNonVegChildRate,
  kidsUnder5Free: kidsUnder5Free,
  groupBuyPaid: groupBuyPaid,
  groupFreeCount: groupFreeCount,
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

    test('validateBuffetSession catches empty name, zero rate & half group offer', () {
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
      expect(
        validateBuffetSession(
          name: 'Lunch',
          ratePerPerson: 499,
          groupBuyPaid: 5,
          groupFreeCount: 0,
          gstRate: 5,
          startMinute: 720,
          endMinute: 900,
          daysMask: kAllDays,
        ),
        isNotNull,
      );
    });

    test('tiered breakdown computes Adult/Child/Kids<5 Free, Comp & 5+1 Group Offer', () {
      final lunch = _session(
        rate: 499,
        weekendAdultRate: 599,
        childRate: 299,
        weekendChildRate: 349,
        kidsUnder5Free: true,
        groupBuyPaid: 5,
        groupFreeCount: 1,
      );

      // 6 Adults + 1 Child + 1 Kid <5 on Monday -> 5+1 gives 1 adult free
      final monBd = lunch.calculateBreakdown(
        adults: 6,
        children: 1,
        infants: 1,
        now: DateTime(2026, 12, 14, 13, 0), // Monday
      );
      expect(monBd.adultRate, 499);
      expect(monBd.childRate, 299);
      expect(monBd.groupFreeAdults, 1);
      expect(monBd.paidAdults, 5);
      expect(monBd.netAdultAmt, 5 * 499);
      expect(monBd.childAmt, 299);
      expect(monBd.netBuffetTotal, 2794);
      expect(monBd.totalCovers, 8);
      expect(monBd.freeCovers, 2); // 1 group + 1 infant
      expect(monBd.groupSavings, 499);

      // 5 Adults needs 1 more to unlock 5+1 free
      final fiveBd = lunch.calculateBreakdown(adults: 5, isWeekend: false);
      expect(fiveBd.groupFreeAdults, 0);
      expect(fiveBd.neededForNextFree, 1);

      // 7 Adults with 1 Comp -> 6 eligible -> 1 free -> 5 paid adults
      final compBd = lunch.calculateBreakdown(
        adults: 7,
        comp: 1,
        isWeekend: true, // Sunday weekend rates
      );
      expect(compBd.adultRate, 599);
      expect(compBd.groupFreeAdults, 1);
      expect(compBd.paidAdults, 5);
      expect(compBd.netAdultAmt, 5 * 599);

      // CartItem serialization preserves null item_id, exact rate/total & summary note
      final cartItem = lunch.toCartItem(
        guests: 6,
        children: 1,
        infants: 1,
        isWeekend: false,
      );
      expect(cartItem.buffetTotalCovers, 8);
      expect(cartItem.qty, 1);
      expect(cartItem.total, 2794);
      final billJson = cartItem.toBillItemJson();
      expect(billJson['item_id'], isNull);
      expect(billJson['rate'], 2794);
      expect(billJson['notes'], contains('5+1 Free'));
      expect(billJson['notes'], contains('1 Child'));
      expect(billJson['notes'], contains('1 <5y Free'));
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
      List<BuffetSession>? sessions,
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
              (ref, id) async => sessions ?? [_session(rate: 400, gst: 5)],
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

        // Wide screen: adult and child cards share one row.
        expect(
          tester.getTopLeft(find.text('Adults (13+ yrs)')).dy,
          tester.getTopLeft(find.text('Children (5–12 yrs)')).dy,
        );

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

    testWidgets(
      'supports Adult, Child, Kids<5 Free & 5+1 Group Offer inside guest picker & checkout',
      (tester) async {
        final fake = _FakeBuffetBackend();
        await pumpPos(
          tester,
          hasBuffetMaster: true,
          fake: fake,
          sessions: [
            _session(
              rate: 499,
              childRate: 299,
              kidsUnder5Free: true,
              groupBuyPaid: 5,
              groupFreeCount: 1,
              gst: 5,
            ),
          ],
        );

        await tester.tap(find.byType(BuffetOptionBanner));
        await tester.pumpAndSettle();

        // Tap 6 quick chip for Adults (unlocks 5+1 Free!)
        await tester.tap(find.text('6'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('5+1 Free Applied: 1 Adult FREE'),
          findsOneWidget,
        );

        // Tap 1 quick chip in Children row (there are multiple ChoiceChips '1'; take the 2nd one)
        await tester.tap(find.text('1').at(1));
        await tester.pumpAndSettle();

        // Add Buffet: 6 Adults (1 free -> 5*499=2495) + 1 Child (299) = ₹2794
        await tester.tap(
          find.widgetWithText(FilledButton, 'Add Buffet (7 Covers · ₹2794)'),
        );
        await tester.pumpAndSettle();

        expect(find.text('5+1 FREE'), findsNWidgets(2));
        expect(find.text('Buffet (7 Guests · 1 Free)'), findsOneWidget);
        expect(find.text('Buffet Offer / Comp Saved'), findsOneWidget);

        // Cash settlement verifies subtotal = 2794 & breakdown notes sent
        await tester.tap(find.text('Cash'));
        await tester.pumpAndSettle();

        expect(fake.createdBills, hasLength(1));
        expect(fake.createdBills.first['subtotal'], 2794);
        final items = fake.createdBills.first['billItems'] as List;
        expect((items.first as Map)['item_id'], isNull);
        expect((items.first as Map)['notes'], contains('5+1 Free'));
      },
    );

    testWidgets(
      'supports Veg & Non-Veg mixed table covers inside guest picker & checkout',
      (tester) async {
        final fake = _FakeBuffetBackend();
        await pumpPos(
          tester,
          hasBuffetMaster: true,
          fake: fake,
          sessions: [
            _session(
              dietMode: BuffetDietModes.both,
              rate: 399,
              childRate: 249,
              nonVegAdultRate: 549,
              nonVegChildRate: 349,
              kidsUnder5Free: true,
              groupBuyPaid: 5,
              groupFreeCount: 1,
              gst: 5,
            ),
          ],
        );

        expect(find.text('VEG + NON-VEG'), findsOneWidget);
        await tester.tap(find.byType(BuffetOptionBanner));
        await tester.pumpAndSettle();

        expect(find.text('VEG BUFFET'), findsOneWidget);
        expect(find.text('NON-VEG BUFFET'), findsOneWidget);

        // Initial Veg Adults = 2 (default). Tap "4 NV" quick chip for Non-Veg Adults -> 6 Adults unlocks 5+1!
        await tester.tap(find.text('4 NV'));
        await tester.pumpAndSettle();

        expect(
          find.textContaining('5+1 Free Applied: 1 Veg Adult FREE (Saved ₹399)'),
          findsOneWidget,
        );

        // 1 Veg Adult (399) + 4 Non-Veg Adults (2196) = ₹2595
        await tester.tap(
          find.widgetWithText(FilledButton, 'Add Buffet (6 Covers · ₹2595)'),
        );
        await tester.pumpAndSettle();

        expect(find.text('Buffet (6 Guests · 1 Free)'), findsOneWidget);

        await tester.tap(find.text('Cash'));
        await tester.pumpAndSettle();

        expect(fake.createdBills, hasLength(1));
        expect(fake.createdBills.first['subtotal'], 2595);
        final items = fake.createdBills.first['billItems'] as List;
        expect((items.first as Map)['item_id'], isNull);
        expect((items.first as Map)['notes'], contains('Veg Adult'));
        expect((items.first as Map)['notes'], contains('Non-Veg Adult'));
      },
    );
  });

  group('Veg & Non-Veg Buffet breakdown unit tests', () {
    test('deducts lowest-rate adult first on mixed Veg + Non-Veg 5+1 group offer', () {
      final lunch = _session(
        dietMode: BuffetDietModes.both,
        rate: 399,
        childRate: 249,
        nonVegAdultRate: 549,
        nonVegChildRate: 349,
        groupBuyPaid: 5,
        groupFreeCount: 1,
      );

      final bd = lunch.calculateBreakdown(
        adults: 2,
        children: 1,
        nonVegAdults: 4,
        infants: 1,
        isWeekend: false,
      );
      expect(bd.totalVegCovers, 3);
      expect(bd.totalNonVegCovers, 4);
      expect(bd.totalCovers, 8);
      expect(bd.freeVegAdults, 1);
      expect(bd.freeNonVegAdults, 0);
      expect(bd.paidVegAdults, 1);
      expect(bd.paidNonVegAdults, 4);
      expect(bd.groupSavings, 399);
      expect(bd.netBuffetTotal, 399 + 4 * 549 + 249);
    });

    test('Pure Veg and Non-Veg Only modes enforce diet category rates', () {
      final pureVeg = _session(
        dietMode: BuffetDietModes.veg,
        rate: 249,
        nonVegAdultRate: 549,
      );
      final vegBd = pureVeg.calculateBreakdown(adults: 2, nonVegAdults: 3, isWeekend: false);
      expect(vegBd.totalNonVegCovers, 0);
      expect(vegBd.netBuffetTotal, 2 * 249);

      final nonVegOnly = _session(
        dietMode: BuffetDietModes.nonVeg,
        rate: 249,
        nonVegAdultRate: 599,
      );
      final nvBd = nonVegOnly.calculateBreakdown(adults: 2, isWeekend: false);
      expect(nvBd.totalVegCovers, 0);
      expect(nvBd.nonVegAdults, 2);
      expect(nvBd.netBuffetTotal, 2 * 599);
    });
  });
}
