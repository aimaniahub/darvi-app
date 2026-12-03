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
import 'package:mini_pos_inventory/data/repositories/local_employee_request_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_ledger_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_product_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_quotation_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_sales_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_settings_repository.dart';
import 'package:mini_pos_inventory/features/shell/presentation/pages/app_shell_page.dart';

void main() {
  test('Employee PIN 1234 logs in as cashier (not admin), Admin password logs in as admin', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedData(db).ensureSeeded();
    final authRepo = LocalAuthRepository(db);

    final empRole = await authRepo.loginWithPin('1234');
    expect(empRole, UserRole.cashier);

    final empRole2 = await authRepo.loginWithPin('1111');
    expect(empRole2, UserRole.cashier);

    final adminRole = await authRepo.loginAsAdmin('admin123');
    expect(adminRole, UserRole.admin);

    await db.close();
  });

  test('Employee bill request -> Admin approve -> Sale created & status approved', () async {
    final db = AppDatabase(NativeDatabase.memory());
    await SeedData(db).ensureSeeded();
    final ledgerRepo = LocalLedgerRepository(db);
    final salesRepo = LocalSalesRepository(db, ledgerRepo);
    final quotationRepo = LocalQuotationRepository(db, ledgerRepo);
    final productRepo = LocalProductRepository(db);
    final reqRepo = LocalEmployeeRequestRepository(db, salesRepo, quotationRepo);

    final products = await productRepo.getProducts();
    expect(products.isNotEmpty, true);
    final p = products.first;

    final cart = [
      CartItem(
        productId: p.id,
        name: p.name,
        sku: p.sku,
        cost: p.cost,
        price: p.price,
        qty: 1,
      ),
    ];

    final reqId = await reqRepo.submitBillRequest(
      employeeName: 'Employee',
      customerName: 'Ramesh Farmer',
      checkoutInput: SaleCheckoutInput(
        items: cart,
        paid: p.price,
        paymentMethod: PaymentMethod.cash,
      ),
      cartItems: cart,
      subtotal: p.price,
      discountTotal: 0,
      taxTotal: 0,
      totalAmount: p.price,
    );

    final pending = await reqRepo.getRequests(statusFilter: 'pending');
    expect(pending.length, 1);
    expect(pending.first.id, reqId);
    expect(pending.first.customerName, 'Ramesh Farmer');

    await reqRepo.approveRequest(pending.first, adminNote: 'Approved for billing');

    final approved = await reqRepo.getRequests(statusFilter: 'approved');
    expect(approved.length, 1);
    expect(approved.first.adminNote, 'Approved for billing');
    expect(approved.first.saleId, isNotNull);

    await db.close();
  });

  testWidgets('AppShellPage hides Admin modules when logged in as Employee', (tester) async {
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
              child: Scaffold(body: Center(child: Text('Employee Home'))),
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('Requests'), findsOneWidget);
    expect(find.text('Attendance'), findsOneWidget);
    expect(find.text('Stock'), findsNothing);
    expect(find.text('CRM'), findsNothing);

    await tester.tap(find.text('Menu'));
    await tester.pumpAndSettle();

    expect(find.text('My Requests & Billed Customers'), findsOneWidget);
    expect(find.text('My Attendance & Leave'), findsOneWidget);
    expect(find.text('Accounts & Ledger'), findsNothing);
    expect(find.text('System Settings'), findsNothing);

    await tester.runAsync(() async {
      await appCubit.close();
      await db.close();
    });
  });
}
