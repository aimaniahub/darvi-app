import 'package:flutter/material.dart';

import '../core/services/barcode_scanner_service_impl.dart';
import '../core/services/file_export_service.dart';
import '../core/services/realtime_sync_service.dart';
import '../core/services/receipt_pdf_service.dart';
import '../core/services/stub_services.dart';
import '../core/services/supabase_client_provider.dart';
import '../core/state/app_cubit.dart';
import '../data/supabase/supabase_repositories.dart';
import '../domain/repositories/repositories.dart';

class AppDependencies {
  AppDependencies._({
    required this.rootNavigatorKey,
    required this.authRepository,
    required this.settingsRepository,
    required this.productRepository,
    required this.salesRepository,
    required this.reportsRepository,
    required this.partyRepository,
    required this.ledgerRepository,
    required this.accountRepository,
    required this.purchaseRepository,
    required this.expenseRepository,
    required this.employeeRepository,
    required this.plotRepository,
    required this.crmRepository,
    required this.quotationRepository,
    required this.bookingRepository,
    required this.deliveryRepository,
    required this.employeeRequestRepository,
    required this.syncService,
    required this.printerService,
    required this.barcodeScannerService,
    required this.fileExportService,
    required this.receiptPdfService,
    required this.appCubit,
  });

  final GlobalKey<NavigatorState> rootNavigatorKey;
  final AuthRepository authRepository;
  final SettingsRepository settingsRepository;
  final ProductRepository productRepository;
  final SalesRepository salesRepository;
  final ReportsRepository reportsRepository;
  final PartyRepository partyRepository;
  final LedgerRepository ledgerRepository;
  final AccountRepository accountRepository;
  final PurchaseRepository purchaseRepository;
  final ExpenseRepository expenseRepository;
  final EmployeeRepository employeeRepository;
  final PlotRepository plotRepository;
  final CrmRepository crmRepository;
  final QuotationRepository quotationRepository;
  final BookingRepository bookingRepository;
  final DeliveryRepository deliveryRepository;
  final EmployeeRequestRepository employeeRequestRepository;
  final RealtimeSyncService syncService;
  final PrinterService printerService;
  final BarcodeScannerService barcodeScannerService;
  final FileExportService fileExportService;
  final ReceiptPdfService receiptPdfService;
  final AppCubit appCubit;

  factory AppDependencies.forTesting({
    GlobalKey<NavigatorState>? rootNavigatorKey,
    required AuthRepository authRepository,
    required SettingsRepository settingsRepository,
    required ProductRepository productRepository,
    required SalesRepository salesRepository,
    required ReportsRepository reportsRepository,
    required PartyRepository partyRepository,
    required LedgerRepository ledgerRepository,
    required AccountRepository accountRepository,
    required PurchaseRepository purchaseRepository,
    required ExpenseRepository expenseRepository,
    required EmployeeRepository employeeRepository,
    required PlotRepository plotRepository,
    required CrmRepository crmRepository,
    required QuotationRepository quotationRepository,
    required BookingRepository bookingRepository,
    required DeliveryRepository deliveryRepository,
    required EmployeeRequestRepository employeeRequestRepository,
    RealtimeSyncService? syncService,
    required PrinterService printerService,
    required BarcodeScannerService barcodeScannerService,
    required FileExportService fileExportService,
    required ReceiptPdfService receiptPdfService,
    required AppCubit appCubit,
  }) {
    return AppDependencies._(
      rootNavigatorKey: rootNavigatorKey ?? GlobalKey<NavigatorState>(),
      authRepository: authRepository,
      settingsRepository: settingsRepository,
      productRepository: productRepository,
      salesRepository: salesRepository,
      reportsRepository: reportsRepository,
      partyRepository: partyRepository,
      ledgerRepository: ledgerRepository,
      accountRepository: accountRepository,
      purchaseRepository: purchaseRepository,
      expenseRepository: expenseRepository,
      employeeRepository: employeeRepository,
      plotRepository: plotRepository,
      crmRepository: crmRepository,
      quotationRepository: quotationRepository,
      bookingRepository: bookingRepository,
      deliveryRepository: deliveryRepository,
      employeeRequestRepository: employeeRequestRepository,
      syncService: syncService ?? RealtimeSyncService(),
      printerService: printerService,
      barcodeScannerService: barcodeScannerService,
      fileExportService: fileExportService,
      receiptPdfService: receiptPdfService,
      appCubit: appCubit,
    );
  }

  static Future<AppDependencies> create() async {
    final rootNavigatorKey = GlobalKey<NavigatorState>();
    await SupabaseClientProvider.initialize();

    final authRepository = SupabaseAuthRepository();
    final settingsRepository = SupabaseSettingsRepository();
    final productRepository = SupabaseProductRepository();
    final salesRepository = SupabaseSalesRepository();
    final reportsRepository = SupabaseReportsRepository();
    final partyRepository = SupabasePartyRepository();
    final ledgerRepository = SupabaseLedgerRepository();
    final accountRepository = SupabaseAccountRepository();
    final purchaseRepository = SupabasePurchaseRepository();
    final expenseRepository = SupabaseExpenseRepository();
    final employeeRepository = SupabaseEmployeeRepository();
    final plotRepository = SupabasePlotRepository();
    final crmRepository = SupabaseCrmRepository();
    final quotationRepository = SupabaseQuotationRepository();
    final bookingRepository = SupabaseBookingRepository();
    final deliveryRepository = SupabaseDeliveryRepository();
    final employeeRequestRepository = SupabaseEmployeeRequestRepository();

    final syncService = RealtimeSyncService();
    final barcodeScannerService = RouteBarcodeScannerService(rootNavigatorKey);
    final fileExportService = FileExportService();
    final printerService = StubPrinterService();
    final receiptPdfService = ReceiptPdfService(printerService: printerService);

    final appCubit = AppCubit(
      authRepository: authRepository,
      settingsRepository: settingsRepository,
      syncService: syncService,
    )..initialize();

    return AppDependencies._(
      rootNavigatorKey: rootNavigatorKey,
      authRepository: authRepository,
      settingsRepository: settingsRepository,
      productRepository: productRepository,
      salesRepository: salesRepository,
      reportsRepository: reportsRepository,
      partyRepository: partyRepository,
      ledgerRepository: ledgerRepository,
      accountRepository: accountRepository,
      purchaseRepository: purchaseRepository,
      expenseRepository: expenseRepository,
      employeeRepository: employeeRepository,
      plotRepository: plotRepository,
      crmRepository: crmRepository,
      quotationRepository: quotationRepository,
      bookingRepository: bookingRepository,
      deliveryRepository: deliveryRepository,
      employeeRequestRepository: employeeRequestRepository,
      syncService: syncService,
      printerService: printerService,
      barcodeScannerService: barcodeScannerService,
      fileExportService: fileExportService,
      receiptPdfService: receiptPdfService,
      appCubit: appCubit,
    );
  }

  Future<void> dispose() async {
    syncService.dispose();
    await appCubit.close();
  }
}
