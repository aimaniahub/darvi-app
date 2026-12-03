import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:mini_pos_inventory/app/theme/app_theme.dart';
import 'package:mini_pos_inventory/core/widgets/widgets.dart';
import 'package:mini_pos_inventory/features/shell/presentation/pages/app_shell_page.dart';

void main() {
  group('DARVI REBUILD — MOBILE UI / UX RESPONSIVE & DESIGN SYSTEM QA TESTS', () {
    // -------------------------------------------------------------------------
    // TEST 1: Theme Consistency & Color Tokens
    // -------------------------------------------------------------------------
    test('1. Brand and Semantic Color Tokens adhere to Forest Green palette', () {
      expect(AppColors.primary, const Color(0xFF245B46));
      expect(AppColors.primaryDark, const Color(0xFF174333));
      expect(AppColors.primaryContainer, const Color(0xFFE8F2EC));
      expect(AppColors.background, const Color(0xFFF5F7F6));
      expect(AppColors.surface, Colors.white);
      expect(AppColors.textPrimary, const Color(0xFF202B25));
      expect(AppColors.textSecondary, const Color(0xFF68756E));
      expect(AppColors.border, const Color(0xFFE2E8E4));
      expect(AppColors.success, const Color(0xFF24865B));
      expect(AppColors.warning, const Color(0xFFC78325));
      expect(AppColors.error, const Color(0xFFC44747));
      expect(AppColors.info, const Color(0xFF3977A8));

      final theme = AppTheme.light();
      expect(theme.colorScheme.primary, AppColors.primary);
      expect(theme.colorScheme.surface, AppColors.surface);
      expect(theme.scaffoldBackgroundColor, AppColors.background);
    });

    // -------------------------------------------------------------------------
    // TEST 2: AppShell Navigation Bar & Drawer for all Registered Routes
    // -------------------------------------------------------------------------
    testWidgets('2. AppShell Mobile NavigationBar highlights correct index & Drawer contains all routes', (tester) async {
      tester.view.physicalSize = const Size(390, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(390, 1200)),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const AppShellPage(
              currentPath: '/home',
              child: Scaffold(body: Center(child: Text('Home Screen Body'))),
            ),
          ),
        ),
      );
      await tester.pump();

      // Verify bottom navigation items are present
      expect(find.byType(NavigationBar), findsOneWidget);
      expect(find.text('Home'), findsOneWidget);
      expect(find.text('Billing'), findsOneWidget);
      expect(find.text('Stock'), findsOneWidget);
      expect(find.text('CRM'), findsOneWidget);
      expect(find.text('Menu'), findsOneWidget);

      // Open drawer via Menu action
      await tester.tap(find.text('Menu'));
      await tester.pumpAndSettle();

      // Verify every major registered module is in drawer
      expect(find.text('OPERATIONS'), findsOneWidget);
      expect(find.text('Dashboard'), findsOneWidget);
      expect(find.text('POS Billing'), findsOneWidget);
      expect(find.text('Deliveries & Logistics'), findsOneWidget);
      expect(find.text('Quotations'), findsOneWidget);

      expect(find.text('CATALOG & INVENTORY'), findsOneWidget);
      expect(find.text('Products Catalog'), findsOneWidget);
      expect(find.text('Stock & Inventory Central'), findsOneWidget);
      expect(find.text('Purchases & Inward Stock'), findsOneWidget);

      expect(find.text('VIKSHHA FARMLANDS'), findsOneWidget);
      expect(find.text('Farmland CRM & Leads'), findsOneWidget);
      expect(find.text('Projects & Plots'), findsOneWidget);
      expect(find.text('Plot Bookings & Deeds'), findsOneWidget);

      expect(find.text('FINANCIALS & HR'), findsOneWidget);
      expect(find.text('Accounts & Ledger'), findsOneWidget);
      expect(find.text('Customers & Suppliers'), findsOneWidget);
      expect(find.text('Employees, Attendance & Payroll'), findsOneWidget);
      expect(find.text('Reports & Business Analytics'), findsOneWidget);

      // Scroll to view remaining items
      await tester.drag(find.byType(ListView), const Offset(0, -500));
      await tester.pumpAndSettle();

      expect(find.text('SYSTEM'), findsOneWidget);
      expect(find.text('System Settings'), findsOneWidget);
      expect(find.text('Logout Session'), findsOneWidget);
    });

    // -------------------------------------------------------------------------
    // TEST 3: Dashboard 2x2 Metric Grid Responsiveness
    // -------------------------------------------------------------------------
    testWidgets('3. DarviMetricGrid renders 2x2 grid without overflowing on standard phone (360dp)', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(360, 640)),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(AppSpacing.md),
                child: DarviMetricGrid(
                  childAspectRatio: 1.4,
                  cards: [
                    DarviStatCard(
                      title: "Today's Sales",
                      value: "₹45,820",
                      trend: "+12.4%",
                      icon: DarviIcons.billing,
                    ),
                    DarviStatCard(
                      title: "Total Invoices",
                      value: "128",
                      trend: "+8",
                      icon: DarviIcons.quotations,
                    ),
                    DarviStatCard(
                      title: "Low Stock Items",
                      value: "5 Products",
                      trendColor: AppColors.error,
                      icon: DarviIcons.warning,
                    ),
                    DarviStatCard(
                      title: "Receivables Due",
                      value: "₹18,400",
                      icon: DarviIcons.accounts,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text("Today's Sales"), findsOneWidget);
      expect(find.text("₹45,820"), findsOneWidget);
      expect(find.text("Low Stock Items"), findsOneWidget);
      expect(find.byType(DarviStatCard), findsNWidgets(4));
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // TEST 4: POS Workspace Responsive Testing at 320, 360, 390, 430, 600, 840 dp
    // -------------------------------------------------------------------------
    for (final width in [320.0, 360.0, 390.0, 430.0, 600.0, 840.0]) {
      testWidgets('4. POS components render without overflow at width: ${width.toInt()} dp', (tester) async {
        await tester.pumpWidget(
          MediaQuery(
            data: MediaQueryData(size: Size(width, 700)),
            child: MaterialApp(
              theme: AppTheme.light(),
              home: Scaffold(
                appBar: DarviPageHeader(
                  title: 'POS Billing',
                  subtitle: 'Store: Darvi Rural Hub',
                  actions: [
                    IconButton(
                      icon: const Icon(DarviIcons.barcode),
                      onPressed: () {},
                    ),
                  ],
                ),
                body: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(8.0),
                      child: DarviSearchField(
                        hintText: 'Search products by name or SKU...',
                        controller: TextEditingController(),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8.0),
                      child: DarviFilterChips(
                        options: const ['All', 'Bio Fertilizers', 'Seeds', 'Pesticides', 'Tools'],
                        selectedOption: 'Bio Fertilizers',
                        onSelected: (_) {},
                      ),
                    ),
                    Expanded(
                      child: GridView.count(
                        crossAxisCount: width < 360 ? 1 : (width >= 600 ? 3 : 2),
                        padding: const EdgeInsets.all(8),
                        childAspectRatio: 0.85,
                        children: [
                          DarviProductCard(
                            name: 'Organic Neem Seed Meal Fertilizer Cake',
                            price: 650.0,
                            stockQty: 45.0,
                            categoryName: 'Bio Fertilizers',
                            onTap: () {},
                          ),
                          DarviProductCard(
                            name: 'Trichoderma Viride Bio Fungicide 1KG',
                            price: 320.0,
                            stockQty: 18.0,
                            categoryName: 'Bio Pesticides',
                            onTap: () {},
                          ),
                        ],
                      ),
                    ),
                    DarviStickyActionBar(
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text('2 items in cart', style: TextStyle(fontSize: 12, color: AppColors.textSecondary)),
                              DarviAmountText(amount: 970.0, fontSize: 18),
                            ],
                          ),
                          DarviPrimaryButton(
                            label: 'Checkout',
                            isFullWidth: false,
                            icon: DarviIcons.forward,
                            onPressed: () {},
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );

        expect(find.text('POS Billing'), findsOneWidget);
        expect(find.text('Organic Neem Seed Meal Fertilizer Cake'), findsOneWidget);
        expect(find.text('Checkout'), findsOneWidget);
        expect(tester.takeException(), isNull);
      });
    }

    // -------------------------------------------------------------------------
    // TEST 5: Compact Checkout Review & Line Items
    // -------------------------------------------------------------------------
    testWidgets('5. Checkout Review handles compact width (320dp) with GST breakdown', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(320, 600)),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: const Scaffold(
              body: SingleChildScrollView(
                padding: EdgeInsets.all(12),
                child: Column(
                  children: [
                    DarviTaxBreakdown(
                      taxableAmount: 1000.0,
                      cgst: 90.0,
                      sgst: 90.0,
                    ),
                    SizedBox(height: 12),
                    DarviCheckoutTotalCard(
                      subtotal: 1000.0,
                      tax: 180.0,
                      discount: 50.0,
                      roundOff: 0.0,
                      total: 1130.0,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Taxable Amount'), findsOneWidget);
      expect(find.text('CGST'), findsOneWidget);
      expect(find.text('SGST'), findsOneWidget);
      expect(find.text('Total Amount Due'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // TEST 6: Large Rupee Amounts & Long Customer Names
    // -------------------------------------------------------------------------
    testWidgets('6. Long names and large rupee figures (₹99,99,99,999.00) do not throw RenderFlex overflow', (tester) async {
      const largeAmount = 999999999.00;
      const longName = 'Sri Sri Siddharoodha Swamiji Organic Sugarcane & Cotton Farmers Cooperative Society Ltd.';

      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(size: Size(360, 640)),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: Padding(
                padding: const EdgeInsets.all(16.0),
                child: Column(
                  children: [
                    DarviDataListTile(
                      title: longName,
                      subtitle: 'GSTIN: 29AABCS1429B1Z8 • Phone: +91 98765 43210',
                      badge: const DarviStatusBadge(label: 'VIP PARTY', type: DarviBadgeType.success),
                      trailing: const DarviAmountText(amount: largeAmount, fontSize: 14),
                    ),
                    const SizedBox(height: 12),
                    const DarviCheckoutTotalCard(
                      subtotal: largeAmount,
                      tax: 18000000.0,
                      discount: 500000.0,
                      roundOff: 0.0,
                      total: largeAmount,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('VIP PARTY'), findsOneWidget);
      expect(find.byType(DarviDataListTile), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // TEST 7: Keyboard Open in Forms
    // -------------------------------------------------------------------------
    testWidgets('7. Form inputs reflow safely when software keyboard is open (viewInsets.bottom = 280)', (tester) async {
      await tester.pumpWidget(
        MediaQuery(
          data: const MediaQueryData(
            size: Size(360, 640),
            viewInsets: EdgeInsets.only(bottom: 280),
          ),
          child: MaterialApp(
            theme: AppTheme.light(),
            home: Scaffold(
              body: SingleChildScrollView(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    const DarviTextField(label: 'Customer Name'),
                    const SizedBox(height: 12),
                    const DarviTextField(label: 'Phone Number', keyboardType: TextInputType.phone),
                    const SizedBox(height: 12),
                    const DarviAmountField(label: 'Advance Payment Tendered'),
                    const SizedBox(height: 16),
                    DarviPrimaryButton(label: 'Save Customer', onPressed: () {}),
                  ],
                ),
              ),
            ),
          ),
        ),
      );

      expect(find.text('Customer Name'), findsOneWidget);
      expect(find.text('Save Customer'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    // -------------------------------------------------------------------------
    // TEST 8: Printer Status & Thermal ESC/POS Options
    // -------------------------------------------------------------------------
    testWidgets('8. SSEZNIK2POS 58mm printer connection status card renders properly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: const Scaffold(
            body: Padding(
              padding: EdgeInsets.all(16.0),
              child: Column(
                children: [
                  DarviPrinterStatusCard(
                    printerName: 'SSEZNIK2POS-58',
                    isConnected: true,
                    connectionType: 'Bluetooth Classic SPP',
                    paperFormat: '58mm (32 col)',
                  ),
                  SizedBox(height: 12),
                  DarviPrinterStatusCard(
                    printerName: 'Cleanter Companion Bridge',
                    isConnected: false,
                    connectionType: 'TCP / HTTP Bridge (8080)',
                    paperFormat: '58mm / 80mm',
                  ),
                ],
              ),
            ),
          ),
        ),
      );

      expect(find.text('SSEZNIK2POS-58'), findsOneWidget);
      expect(find.text('READY'), findsOneWidget);
      expect(find.text('OFFLINE'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });
}
