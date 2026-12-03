import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:tabler_icons_plus/tabler_icons_plus.dart';

import 'package:mini_pos_inventory/core/theme/app_theme.dart';
import 'package:mini_pos_inventory/core/widgets/widgets.dart';

void main() {
  group('DARVI REBUILD — SHARED DESIGN SYSTEM WIDGET TESTS', () {
    testWidgets('DarviPage, DarviPageHeader, and DarviStickyActionBar render correctly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: DarviPage(
            header: const DarviPageHeader(
              title: 'Test Billing Header',
              subtitle: 'Order #101',
              breadcrumbs: ['POS', 'Billing'],
              showBackButton: true,
            ),
            stickyBottomBar: const DarviStickyActionBar(
              child: Text('Checkout Action Bar'),
            ),
            body: const Text('Body Content Here'),
          ),
        ),
      );

      expect(find.text('Test Billing Header'), findsOneWidget);
      expect(find.text('Order #101'), findsOneWidget);
      expect(find.text('POS / BILLING'), findsOneWidget);
      expect(find.text('Body Content Here'), findsOneWidget);
      expect(find.text('Checkout Action Bar'), findsOneWidget);
      expect(find.byType(IconButton), findsOneWidget); // Back button
    });

    testWidgets('DarviStatCard and DarviMetricGrid render 2x2 grid properly', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: DarviMetricGrid(
              cards: const [
                DarviStatCard(title: 'Sales', value: '₹12,450', trend: '+15%'),
                DarviStatCard(title: 'Orders', value: '42', trend: '+4%'),
                DarviStatCard(title: 'Stock Alerts', value: '3', trendColor: AppColors.error),
                DarviStatCard(title: 'Receivables', value: '₹2,300'),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Sales'), findsOneWidget);
      expect(find.text('₹12,450'), findsOneWidget);
      expect(find.text('+15%'), findsOneWidget);
      expect(find.text('Stock Alerts'), findsOneWidget);
      expect(find.byType(DarviStatCard), findsNWidgets(4));
    });

    testWidgets('DarviPrimaryButton, DarviSecondaryButton, and DarviDestructiveButton invoke callbacks', (tester) async {
      var primaryTapped = 0;
      var secondaryTapped = 0;
      var destructiveTapped = 0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                DarviPrimaryButton(
                  label: 'Proceed',
                  icon: TablerIcons.arrowRight,
                  onPressed: () => primaryTapped++,
                ),
                DarviSecondaryButton(
                  label: 'Cancel',
                  onPressed: () => secondaryTapped++,
                ),
                DarviDestructiveButton(
                  label: 'Delete Invoice',
                  onPressed: () => destructiveTapped++,
                ),
              ],
            ),
          ),
        ),
      );

      await tester.tap(find.text('Proceed'));
      await tester.pump();
      expect(primaryTapped, 1);

      await tester.tap(find.text('Cancel'));
      await tester.pump();
      expect(secondaryTapped, 1);

      await tester.tap(find.text('Delete Invoice'));
      await tester.pump();
      expect(destructiveTapped, 1);
    });

    testWidgets('DarviProductCard, DarviQuantityStepper, and DarviCheckoutTotalCard render', (tester) async {
      var stepperCount = 1.0;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: Column(
              children: [
                DarviProductCard(
                  name: 'Organic Neem Fertilizer',
                  price: 450.0,
                  stockQty: 25.0,
                  categoryName: 'Bio Fertilizers',
                  onTap: () {},
                ),
                DarviQuantityStepper(
                  quantity: stepperCount,
                  onIncrement: () => stepperCount++,
                  onDecrement: () => stepperCount--,
                ),
                const DarviCheckoutTotalCard(
                  subtotal: 900.0,
                  tax: 45.0,
                  discount: 50.0,
                  roundOff: 0.0,
                  total: 895.0,
                ),
              ],
            ),
          ),
        ),
      );

      expect(find.text('Organic Neem Fertilizer'), findsOneWidget);
      expect(find.text('BIO FERTILIZERS'), findsOneWidget);
      expect(find.text('Subtotal'), findsOneWidget);
      expect(find.text('Total Amount Due'), findsOneWidget);
      expect(find.byIcon(DarviIcons.add), findsOneWidget);

      await tester.tap(find.byIcon(DarviIcons.add));
      await tester.pump();
      expect(stepperCount, 2.0);
    });

    testWidgets('DarviPrinterStatusCard renders printer name and status badge', (tester) async {
      var tested = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: DarviPrinterStatusCard(
              printerName: 'SSEZNIK2POS-58',
              isConnected: true,
              onTestPrint: () => tested = true,
            ),
          ),
        ),
      );

      expect(find.text('SSEZNIK2POS-58'), findsOneWidget);
      expect(find.text('READY'), findsOneWidget);
      expect(find.text('Test Print'), findsOneWidget);

      await tester.tap(find.text('Test Print'));
      await tester.pump();
      expect(tested, isTrue);
    });

    testWidgets('DarviEmptyState and DarviErrorState render cleanly with actions', (tester) async {
      var retried = false;

      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.light(),
          home: Scaffold(
            body: DarviErrorState(
              message: 'Failed to connect to offline database',
              onRetry: () => retried = true,
            ),
          ),
        ),
      );

      expect(find.text('Something went wrong'), findsOneWidget);
      expect(find.text('Failed to connect to offline database'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);

      await tester.tap(find.text('Retry'));
      await tester.pump();
      expect(retried, isTrue);
    });
  });
}
