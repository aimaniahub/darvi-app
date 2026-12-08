import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mini_pos_inventory/app/theme/app_theme.dart';
import 'package:mini_pos_inventory/core/models/app_models.dart';
import 'package:mini_pos_inventory/core/state/app_cubit.dart';
import 'package:mini_pos_inventory/data/local/db/app_database.dart';
import 'package:mini_pos_inventory/data/local/seed/seed_data.dart';
import 'package:mini_pos_inventory/data/repositories/local_auth_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_employee_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_ledger_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_product_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_sales_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_settings_repository.dart';
import 'package:mini_pos_inventory/features/shell/presentation/pages/app_shell_page.dart';

void main() {
  test('Nursery PIN 1234 logs in as cashier (not admin), Admin password logs in as admin', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedData(db).ensureSeeded();
    final authRepo = LocalAuthRepository(db);

    final empRole = await authRepo.loginWithPin('1234');
    expect(empRole, UserRole.cashier);

    await db.into(db.employees).insert(
          EmployeesCompanion.insert(
            workspaceId: 1,
            employeeCode: 'NUR-TEST',
            name: 'Nursery Staff',
            phone: '9986890777',
            role: 'cashier',
            designation: 'Nursery Staff',
            department: const Value('Nursery'),
            loginPin: '5678',
          ),
        );
    final empRole2 = await authRepo.loginWithPin('5678');
    expect(empRole2, UserRole.cashier);

    final adminRole = await authRepo.loginAsAdmin('admin123');
    expect(adminRole, UserRole.admin);

    await db.close();
  });

  test('Per-product 2.4% incentive rule auto-credits Nursery staff on direct POS sale', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedData(db).ensureSeeded();
    final ledgerRepo = LocalLedgerRepository(db);
    final salesRepo = LocalSalesRepository(db, ledgerRepo);
    final empRepo = LocalEmployeeRepository(db, ledgerRepo);
    final productRepo = LocalProductRepository(db);

    final empId = await db.into(db.employees).insert(
          EmployeesCompanion.insert(
            workspaceId: 1,
            employeeCode: 'NUR001',
            name: 'Hubli Nursery 1',
            phone: '9986890777',
            role: 'cashier',
            designation: 'Nursery Staff',
            department: const Value('Nursery'),
            loginPin: '1234',
          ),
        );

    final catId = await db.into(db.categories).insert(
          CategoriesCompanion.insert(
            name: 'Saplings',
          ),
        );
    final prodId = await db.into(db.products).insert(
          ProductsCompanion.insert(
            categoryId: Value(catId),
            name: 'Sandalwood Sapling',
            sku: 'SND-001',
            cost: 500.0,
            price: 1000.0,
            stockQty: 50,
          ),
        );

    await empRepo.createIncentiveRule(
      IncentiveRuleModel(
        id: 0,
        workspaceId: 1,
        name: 'Sandalwood Sapling 2.4% Nursery Incentive',
        ruleType: 'percentage_revenue',
        rewardRate: 2.4,
        targetProductId: prodId,
        employeeId: empId,
        isActive: true,
      ),
    );

    final cart = [
      CartItem(
        productId: prodId,
        name: 'Sandalwood Sapling',
        sku: 'SND-001',
        cost: 500.0,
        price: 1000.0,
        qty: 2,
      ),
    ];

    final result = await salesRepo.checkout(
      SaleCheckoutInput(
        items: cart,
        paid: 2000.0,
        paymentMethod: PaymentMethod.cash,
        employeeId: empId,
        cashierName: 'Hubli Nursery 1',
      ),
    );

    final claims = await empRepo.getIncentiveClaims();
    final saleClaim = claims.where((c) => c.saleId == result.saleId).firstOrNull;
    expect(saleClaim, isNotNull);
    expect(saleClaim!.employeeId, empId);
    expect(saleClaim.status, 'approved');
    expect(saleClaim.amount, closeTo(48.0, 0.01)); // 2.4% of 2000 = 48.0

    await db.close();
  });

  testWidgets('AppShellPage shows Nursery navigation and hides Admin modules', (tester) async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedData(db).ensureSeeded();
    final appCubit = AppCubit(
      authRepository: LocalAuthRepository(db),
      settingsRepository: LocalSettingsRepository(db),
    );
    await tester.runAsync(() async {
      await appCubit.loginCashier('1234');
    });
    expect(appCubit.isAdmin, false);

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(390, 900)),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: BlocProvider.value(
            value: appCubit,
            child: const AppShellPage(
              currentPath: '/home',
              child: Scaffold(body: Center(child: Text('Nursery Home'))),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Payouts'), findsOneWidget);
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Stock'), findsNothing);
    expect(find.text('CRM'), findsNothing);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();

    expect(find.text('My Payouts & Incentives'), findsOneWidget);
    expect(find.text('My Attendance & Leave'), findsOneWidget);
    expect(find.text('Billed Invoices & Analytics'), findsNothing);
    expect(find.text('Accounts & Ledger'), findsNothing);
    expect(find.text('System Settings'), findsNothing);

    await tester.runAsync(() async {
      await appCubit.close();
      await db.close();
    });
  });
}
