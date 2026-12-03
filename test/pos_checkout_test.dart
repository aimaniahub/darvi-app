import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:drift/native.dart';

import 'package:mini_pos_inventory/app/theme/app_theme.dart';
import 'package:mini_pos_inventory/core/services/thermal_printer_service.dart';
import 'package:mini_pos_inventory/core/services/receipt_pdf_service.dart';
import 'package:mini_pos_inventory/data/local/db/app_database.dart';
import 'package:mini_pos_inventory/data/local/seed/seed_data.dart';
import 'package:mini_pos_inventory/data/repositories/local_account_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_ledger_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_party_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_product_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_sales_repository.dart';
import 'package:mini_pos_inventory/data/repositories/local_settings_repository.dart';
import 'package:mini_pos_inventory/domain/repositories/repositories.dart';
import 'package:mini_pos_inventory/features/pos/presentation/cubit/pos_cubit.dart';
import 'package:mini_pos_inventory/features/pos/presentation/widgets/pos_checkout_review_view.dart';

class _MockScannerService implements BarcodeScannerService {
  @override
  Future<String?> scanBarcode() async => null;
}

class _MockPrinterService implements PrinterService {
  @override
  Future<void> printReceiptPdfBytes(List<int> bytes) async {}
}

void main() {
  testWidgets('Diagnose PosCheckoutReviewView build', (tester) async {
    late PosCubit cubit;
    await tester.runAsync(() async {
      final db = AppDatabase(NativeDatabase.memory());
      await SeedData(db).ensureSeeded();

      final ledgerRepo = LocalLedgerRepository(db);
      final salesRepo = LocalSalesRepository(db, ledgerRepo);
      final productRepo = LocalProductRepository(db);
      final partyRepo = LocalPartyRepository(db, ledgerRepo);
      final accountRepo = LocalAccountRepository(db, ledgerRepo);
      final settingsRepo = LocalSettingsRepository(db);
      final scannerService = _MockScannerService();
      final printerService = _MockPrinterService();
      final pdfService = ReceiptPdfService(printerService: printerService);

      cubit = PosCubit(
        productRepository: productRepo,
        salesRepository: salesRepo,
        settingsRepository: settingsRepo,
        partyRepository: partyRepo,
        accountRepository: accountRepo,
        scannerService: scannerService,
        receiptPdfService: pdfService,
      );

      await cubit.load();
      if (cubit.state.products.isNotEmpty) {
        cubit.addProductToCart(cubit.state.products.first);
      }
      cubit.setViewMode(PosViewMode.checkoutReview);
    });

    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(size: Size(360, 780)),
        child: MaterialApp(
          theme: AppTheme.light(),
          home: BlocProvider.value(
            value: cubit,
            child: const PosCheckoutReviewView(),
          ),
        ),
      ),
    );

    await tester.pump();
    final exc = tester.takeException();
    print('EXCEPTION: $exc');

    expect(find.text('Cart & Checkout Review'), findsOneWidget);
    expect(find.text('Complete Sale'), findsOneWidget);
  });
}
