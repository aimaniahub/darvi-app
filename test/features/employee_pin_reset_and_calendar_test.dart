import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_pos_inventory/app/app_dependencies.dart';
import 'package:mini_pos_inventory/app/app_scope.dart';
import 'package:mini_pos_inventory/core/models/app_models.dart';
import 'package:mini_pos_inventory/core/state/app_cubit.dart';
import 'package:mini_pos_inventory/data/local/db/app_database.dart';
import 'package:mini_pos_inventory/data/local/seed/seed_data.dart';
import 'package:mini_pos_inventory/features/employees/presentation/widgets/employee_attendance_calendar_view.dart';
import 'package:mini_pos_inventory/features/settings/presentation/cubit/settings_cubit.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late AppDependencies deps;

  setUp(() async {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/path_provider'), (MethodCall methodCall) async {
      return Directory.systemTemp.path;
    });

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(const MethodChannel('com.darvi.billing/bluetooth_printer'), (MethodCall methodCall) async {
      if (methodCall.method == 'getPairedDevices') {
        return <dynamic>[];
      }
      return null;
    });

    db = AppDatabase(NativeDatabase.memory());
    await db.ensureGroup1SchemaTables();
    await db.ensureGroup2SchemaTables();
    await db.ensureGroup3SchemaTables();
    await db.ensureGroup4SchemaTables();
    await db.ensurePhase4_4SchemaTables();
    await db.sanitizeDateTimeColumns();
    await SeedData(db).ensureSeeded();

    deps = AppDependencies.forTesting(database: db);
  });

  tearDown(() async {
    await deps.dispose();
  });

  test('Cashier employee can view settings and reset own PIN or password', () async {
    expect(PermissionMatrix.can(UserRole.cashier, PermissionModule.settings, PermissionAction.view), isTrue);
    expect(PermissionMatrix.can(UserRole.cashier, PermissionModule.settings, PermissionAction.edit), isFalse);
    expect(PermissionMatrix.can(UserRole.fieldOfficer, PermissionModule.settings, PermissionAction.view), isFalse);

    final empId = await deps.employeeRepository.upsertEmployee(
      EmployeeModel(
        id: 0,
        workspaceId: 1,
        employeeCode: 'EMP900',
        name: 'Test Nursery Staff',
        phone: '9876543210',
        role: 'cashier',
        designation: 'Nursery Employee',
        department: 'Nursery',
        loginPin: '1234',
        baseSalary: 15000,
        joiningDate: DateTime(2026, 1, 1),
      ),
      callerRole: UserRole.admin,
    );

    final settingsCubit = SettingsCubit(
      settingsRepository: deps.settingsRepository,
      authRepository: deps.authRepository,
      receiptPdfService: deps.receiptPdfService,
      employeeRepository: deps.employeeRepository,
    );

    // Wrong current PIN fails
    final wrongRes = await settingsCubit.changeOwnPin(
      employeeId: empId,
      currentPin: '9999',
      newPin: 'MyPass@2026',
    );
    expect(wrongRes, isFalse);

    // Valid current PIN updates to custom password
    final okRes = await settingsCubit.changeOwnPin(
      employeeId: empId,
      currentPin: '1234',
      newPin: 'MyPass@2026',
    );
    expect(okRes, isTrue);

    final updatedEmp = await deps.employeeRepository.getEmployee(empId);
    expect(updatedEmp, isNotNull);

    final loggedIn = await deps.appCubit.loginEmployee(
      employee: updatedEmp!,
      pin: 'MyPass@2026',
    );
    expect(loggedIn, isTrue);

    // Can also change back to a numeric PIN
    final pinRes = await settingsCubit.changeOwnPin(
      employeeId: empId,
      currentPin: 'MyPass@2026',
      newPin: '5678',
    );
    expect(pinRes, isTrue);

    final byNewPin = await deps.employeeRepository.getEmployeeByPin('5678');
    expect(byNewPin?.id, empId);

    await settingsCubit.close();
  });

  test('SeedData seeds public holidays for 2026 and 2027', () async {
    final holidays = await deps.employeeRepository.getHolidays();
    expect(holidays.length, greaterThanOrEqualTo(40));
    expect(holidays.any((h) => h.date == '2026-12-25' && h.name.contains('Christmas')), isTrue);
    expect(holidays.any((h) => h.date == '2027-01-26' && h.name.contains('Republic Day')), isTrue);
  });

  testWidgets('EmployeeAttendanceCalendarView renders dropdowns, public holidays, and notations', (tester) async {
    final holidays = await deps.employeeRepository.getHolidays();

    await tester.pumpWidget(
      AppScope(
        dependencies: deps,
        child: BlocProvider<AppCubit>.value(
          value: deps.appCubit,
          child: MaterialApp(
            home: Scaffold(
              body: EmployeeAttendanceCalendarView(
                holidays: holidays,
                leaves: const [],
                onApplyLeave: () {},
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Calendar Notations & Info'), findsOneWidget);
    expect(find.text('Public Holidays'), findsWidgets);
    expect(find.text('Today'), findsOneWidget);
    expect(find.byType(DropdownButton<int>), findsNWidgets(2));
  });
}
