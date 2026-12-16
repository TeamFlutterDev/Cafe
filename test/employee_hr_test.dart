import 'package:cafe/core/backend/backend.dart';
import 'package:cafe/core/backend/pos_backend.dart';
import 'package:cafe/features/employees/presentation/employee_hr_hub_screen.dart';
import 'package:cafe/features/employees/presentation/staff_self_checkin_screen.dart';
import 'package:cafe/features/employees/widgets/top_attendance_bar.dart';
import 'package:cafe/models/access.dart';
import 'package:cafe/models/employee_hr.dart';
import 'package:cafe/models/models.dart';
import 'package:cafe/providers/cash_register_provider.dart';
import 'package:cafe/providers/employee_hr_provider.dart';
import 'package:cafe/providers/providers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FakeBackend implements PosBackend {
  @override
  dynamic noSuchMethod(Invocation call) {
    if (call.memberName == #getUsersForCompany) {
      return Future.value(<Map<String, dynamic>>[]);
    }
    if (call.memberName == #getBills) {
      return Future.value(<Map<String, dynamic>>[]);
    }
    return Future.value(null);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  GoogleFonts.config.allowRuntimeFetching = false;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    Backend.use(_FakeBackend());
  });

  group('Employee HR calculations', () {
    test('monthly & daily wage earned respects autoAttendanceSalary & off/leave', () {
      const monthly = EmployeeRecord(
        id: 'e1',
        companyId: 'c1',
        code: 'EMP-001',
        name: 'Arjun Kumar',
        designation: 'Head Barista',
        department: 'Beverage Bar',
        phone: '9845022101',
        shift: 'Morning',
        doj: '2026-01-01',
        payType: EmployeePayType.monthly,
        salary: 30000,
        monthSummary: EmployeeMonthSummary(
          present: 10,
          half: 2,
          weeklyOff: 2,
          paidLeave: 1,
        ),
      );

      // Paid days = 10 + 1 (half) + 2 (weeklyOff) + 1 (paidLeave) = 14 / 30 => 14,000
      expect(
        computeAttendanceEarned(monthly, const HrPayrollSettings(autoAttendanceSalary: true)),
        14000,
      );
      // Auto attendance OFF => full monthly salary
      expect(
        computeAttendanceEarned(monthly, const HrPayrollSettings(autoAttendanceSalary: false)),
        30000,
      );

      const daily = EmployeeRecord(
        id: 'e2',
        companyId: 'c1',
        code: 'EMP-002',
        name: 'Rohan Das',
        designation: 'Kitchen Helper',
        department: 'Kitchen',
        phone: '9611233091',
        shift: 'Evening',
        doj: '2026-01-01',
        payType: EmployeePayType.daily,
        salary: 500,
        monthSummary: EmployeeMonthSummary(present: 12, half: 1),
      );

      expect(
        computeAttendanceEarned(daily, const HrPayrollSettings(autoAttendanceSalary: true)),
        6250,
      );
    });

    test('autoDeductAdvance toggle changes netBalance', () {
      const emp = EmployeeRecord(
        id: 'e1',
        companyId: 'c1',
        code: 'EMP-001',
        name: 'Arjun',
        designation: 'Barista',
        department: 'Bar',
        phone: '999',
        shift: 'Morning',
        doj: '2026-01-01',
        salary: 30000,
        monthSummary: EmployeeMonthSummary(present: 15),
      );
      final entries = [
        const EmployeeLedgerEntry(
          id: 'l1',
          employeeId: 'e1',
          dateIso: '2026-12-05',
          type: LedgerEntryType.advance,
          title: 'Advance',
          mode: 'Cash (Register)',
          debit: 2000,
        ),
      ];

      final withDeduct = computeEmployeeLedgerStats(
        emp,
        entries,
        const HrPayrollSettings(autoDeductAdvance: true),
      );
      expect(withDeduct.advanceDeducted, 2000);
      expect(withDeduct.netBalance, 13000);

      final withoutDeduct = computeEmployeeLedgerStats(
        emp,
        entries,
        const HrPayrollSettings(autoDeductAdvance: false),
      );
      expect(withoutDeduct.advanceDeducted, 0);
      expect(withoutDeduct.netBalance, 15000);
    });

    test('maskAadhaarNumber and formatRupees format Indian values', () {
      expect(maskAadhaarNumber('4512 8890 4821', masked: true), 'XXXX XXXX 4821');
      expect(maskAadhaarNumber('4512 8890 4821', masked: false), '4512 8890 4821');
      expect(formatRupees(125000), '₹1,25,000');
      expect(formatRupees(22000), '₹22,000');
    });
  });

  group('EmployeeHrNotifier flows', () {
    test('split-shift clock, salary revision, cash register sync & settings', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      // Load register & HR state
      final cashNotifier = container.read(cashRegisterProvider('c1').notifier);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await cashNotifier.openRegister(
        openingFloat: 5000,
        shiftLabel: 'Morning',
        denoms: const {},
        staffName: 'Admin',
      );

      final hrNotifier = container.read(employeeHrProvider('c1').notifier);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      const emp = EmployeeRecord(
        id: 'emp_1',
        companyId: 'c1',
        code: 'EMP-001',
        name: 'Arjun Kumar',
        designation: 'Head Barista',
        department: 'Beverage Bar',
        phone: '9845022101',
        shift: 'Morning (08:00 – 16:00)',
        doj: '2026-01-01',
        salary: 20000,
      );
      await hrNotifier.upsertEmployee(emp, isNew: true, actorName: 'Admin');

      // Check-In -> Check-Out -> Split Check-In
      final today = isoDateToday();
      await hrNotifier.clockEmployee(
        'emp_1',
        checkIn: true,
        source: 'Top-Bar Kiosk',
        actorName: 'Admin',
      );
      expect(container.read(employeeHrProvider('c1')).attendanceFor('emp_1', today).isCheckedIn, isTrue);

      await hrNotifier.clockEmployee(
        'emp_1',
        checkIn: false,
        source: 'Top-Bar Kiosk',
        actorName: 'Admin',
      );
      expect(container.read(employeeHrProvider('c1')).attendanceFor('emp_1', today).isCheckedOut, isTrue);

      await hrNotifier.clockEmployee(
        'emp_1',
        checkIn: true,
        source: 'Top-Bar Kiosk',
        actorName: 'Admin',
      );
      final recAfterSplit = container.read(employeeHrProvider('c1')).attendanceFor('emp_1', today);
      expect(recAfterSplit.isCheckedIn, isTrue);
      expect(recAfterSplit.sessions.length, 2);

      // Revise salary & check Activity Log
      await hrNotifier.reviseSalary(
        empId: 'emp_1',
        newType: EmployeePayType.daily,
        newSalary: 750,
        effectiveDate: today,
        reason: 'Festival shift upgrade',
        actorName: 'Admin',
      );
      final revised = container.read(employeeHrProvider('c1')).employees.first;
      expect(revised.payType, EmployeePayType.daily);
      expect(revised.salary, 750);
      expect(
        container.read(employeeHrProvider('c1')).activityLog.any(
          (a) => a.category == HrActivityCategory.salary && a.title.contains('Salary Revised'),
        ),
        isTrue,
      );

      // Cash advance logs into Cash Register
      final res = await hrNotifier.postLedgerEntry(
        empId: 'emp_1',
        type: LedgerEntryType.advance,
        amount: 1500,
        mode: 'Cash (Register)',
        dateIso: today,
        note: 'Medical advance',
        actorName: 'Admin',
      );
      expect(res.cashLogged, isTrue);
      expect(res.voucherId, isNotNull);
      final openReg = container.read(cashRegisterProvider('c1')).openSession!;
      expect(openReg.movements.length, 1);
      expect(openReg.movements.first.amount, 1500);
    });
  });

  group('Employee HR responsive UI widgets', () {
    final adminUser = UserProfile.fromJson({
      'id': 'u_admin',
      'company_id': 'c1',
      'user_role': 'admin',
      'user_name': 'Store Admin',
      'employee_code': 'ADM-1',
    });

    final staffUser = UserProfile.fromJson({
      'id': 'u_staff',
      'company_id': 'c1',
      'user_role': 'waiter',
      'user_name': 'Arjun Kumar',
      'employee_code': 'EMP-001',
    });

    testWidgets('Admin Top-Bar opens Kiosk & smart-toggles Check In -> Check Out', (tester) async {
      tester.view.physicalSize = const Size(1280, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          currentAccessProvider.overrideWithValue(Access.admin),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        final hrNotifier = container.read(employeeHrProvider('c1').notifier);
        await hrNotifier.load();
        await hrNotifier.upsertEmployee(
          const EmployeeRecord(
            id: 'e1',
            companyId: 'c1',
            code: 'EMP-001',
            name: 'Priya Nair',
            designation: 'Barista',
            department: 'Beverage Bar',
            phone: '9845011111',
            shift: 'Morning (08:00 – 16:00)',
            doj: '2026-01-01',
            salary: 18000,
          ),
          isNew: true,
          actorName: 'Store Admin',
        );
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: Scaffold(
              body: Column(
                children: [
                  EmployeeAttendanceTopBar(user: adminUser),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Staff Check In / Out'), findsOneWidget);
      await tester.tap(find.text('Staff Check In / Out'));
      await tester.pumpAndSettle();

      expect(find.text('Quick Staff Check-In / Check-Out'), findsOneWidget);
      expect(find.textContaining('Check In Now'), findsOneWidget);

      await tester.tap(find.textContaining('Check In Now'));
      await tester.pumpAndSettle();

      // Now already checked in -> smart button switched to Check Out Now!
      expect(find.textContaining('Check Out Now'), findsOneWidget);
    });

    testWidgets('Staff self-login screen hides past history & salary ledger by default', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          currentAccessProvider.overrideWithValue(
            const Access({'tab.view': AccessLevel.allow}, isAdmin: false),
          ),
        ],
      );
      addTearDown(container.dispose);
      await tester.runAsync(() async {
        await container.read(employeeHrProvider('c1').notifier).load();
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: StaffSelfCheckInScreen(user: staffUser),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Hello, Arjun Kumar'), findsOneWidget);
      expect(find.text("Today's Shift Session"), findsOneWidget);
      expect(find.text('Check In Now'), findsOneWidget);
      // Must NOT show ledger or past attendance metrics on staff login by default
      expect(find.textContaining('Salary & Advance Ledger'), findsNothing);
      expect(find.textContaining('Late'), findsNothing);
    });

    testWidgets('EmployeeHrHubScreen renders cleanly on mobile (390x844) across all tabs', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      final container = ProviderContainer(
        overrides: [
          currentAccessProvider.overrideWithValue(Access.admin),
          companyProvider.overrideWith(
            (ref, id) async => Company(
              id: 'c1',
              companyName: 'Brew & Bean Cafe',
              companyCode: 'BB01',
              createdAt: DateTime(2026, 1, 1),
            ),
          ),
        ],
      );
      addTearDown(container.dispose);

      await tester.runAsync(() async {
        final hrNotifier = container.read(employeeHrProvider('c1').notifier);
        await hrNotifier.load();
        await hrNotifier.upsertEmployee(
          const EmployeeRecord(
            id: 'e1',
            companyId: 'c1',
            code: 'EMP-001',
            name: 'Arjun Kumar',
            designation: 'Head Barista',
            department: 'Beverage Bar',
            phone: '9845022101',
            shift: 'Morning (08:00 – 16:00)',
            doj: '2026-01-01',
            aadhaar: '4512 8890 4821',
            pan: 'BGLPK4821M',
            salary: 22000,
          ),
          isNew: true,
          actorName: 'Store Admin',
        );
      });

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            home: EmployeeHrHubScreen(user: adminUser),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('Arjun Kumar'), findsWidgets);

      for (final tab in [
        'Employees & KYC',
        'Attendance Report',
        'Salary & Ledger',
        'Activity Log',
        'Controls',
      ]) {
        final target = find.text(tab).first;
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'No overflow on $tab');
      }
    });
  });
}
