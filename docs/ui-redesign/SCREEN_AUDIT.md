# Darvi Billing — Complete Mobile UI / UX Screen Audit

**Audit Date:** 2026-11-21  
**Target Platform:** Android Mobile Phones (320dp - 430dp) & Tablets (600dp - 840dp+)  
**Design System Architecture:** Material 3 Base + Tabler Icons Plus + Feature-first Clean Architecture  
**Offline-first Engine:** Drift SQLite + BLoC / Cubit  

---

## Executive Summary

A comprehensive repository-wide inspection of the `darvi-app` Flutter codebase was conducted across all 21 screens, dialogs, bottom sheets, navigation patterns, and state handlers. 

The baseline inspection confirms:
- **Zero broken business logic:** 190/190 automated tests pass cleanly across drift persistence, tax calculations, ledger entries, and thermal ESC/POS byte generators.
- **Visual & Layout Debt:** Screens currently feature divergent styling (some older cards use arbitrary borders, varying button heights 38-50px, inconsistent font scales, non-standardized padding 8-24px, and occasional lack of system navigation bar inset padding).
- **Mobile-first Opportunity:** Several data tables (Purchases, Financials, Employees, Reports) perform well on desktop (>=1024dp) but need responsive card reflows on narrow mobile screens (320dp - 390dp) to prevent horizontal scrolling and clipped text.
- **Unified POS Flow:** The POS billing workspace, checkout review, and thermal invoice confirmation flow is solid functionally, but needs a polished commercial look with high-contrast forest green accents, unified numeric stepper controls, and clean sticky checkout docks.

---

## Complete Screen Inventory & Audit

### 1. Authentication & Cashier Login
* **Route:** `/login`
* **File:** `lib/features/auth/presentation/pages/login_page.dart`
* **Data Source:** `AppCubit` (PIN & password authentication against `authRepository`)
* **Primary Actions:** Cashier PIN login, Admin Password login, toggle numeric inputs.
* **Loading State:** Circular indicator on primary button, inputs disabled.
* **Empty State:** N/A (Static form).
* **Error State:** Red error message banner for invalid credentials.
* **Responsive Issues:** Centered card max width 460dp is good on desktop, but on compact mobile (<360dp) margins can feel tight.
* **Required Modernization:** Standardize branded hero header with leaf accent, clean numeric pin inputs, clear visual distinction between Cashier fast-access vs Admin manager authentication, and full adherence to `DarviPrimaryButton` and `DarviTextField`.

### 2. Main Dashboard
* **Route:** `/home`
* **File:** `lib/features/dashboard/presentation/pages/home_dashboard_page.dart`
* **Data Source:** `DashboardCubit` (aggregated metrics across sales, inventory, CRM, expenses)
* **Primary Actions:** Date/period selection (Today, Week, Month, Year), Quick navigation to POS, Inventory, CRM, etc., View low stock & lead alerts.
* **Loading State:** `AppLoadingSkeleton` with multi-card placeholders.
* **Empty State:** `AppEmptyState` with refresh CTA.
* **Error State:** Banner with retry button.
* **Responsive Issues:** KPI grid must strictly follow 2x2 layout on mobile phones (320-430dp) with readable metric labels and tabular rupee typography.
* **Required Modernization:** Refine 2x2 KPI grid (`DarviMetricGrid`), unified `DarviStatCard` with subtle borders, clean quick action chips, recent sales stream, and notification sheet.

### 3. POS Billing Workspace (Priority 1)
* **Route:** `/pos` (ViewMode: `workspace`)
* **File:** `lib/features/pos/presentation/widgets/pos_workspace_view.dart`
* **Data Source:** `PosCubit` (Products catalog, categories, active cart state)
* **Primary Actions:** Search by name/SKU/barcode, Barcode camera scan, Category chip filtering, Grid/List view toggle, Add item to cart, Stepper increment/decrement, Park/Hold bill, Proceed to checkout.
* **Loading State:** `LoadingSkeleton` during initial catalog load.
* **Empty State:** Empty cart graphic with "Search products or scan barcode" helper text.
* **Error State:** SnackBar notifications on stock ceiling or validation errors.
* **Responsive Issues:** On phones (<600dp), bottom cart dock must float safely above system navigation bar without obscuring the last product item in the scroll view.
* **Required Modernization:** Rapid-tap quantity steppers, high-contrast category scroll chips, product card image fallbacks with stock badges, and sticky bottom dock with item count and real-time total.

### 4. POS Cart & Checkout Review
* **Route:** `/pos` (ViewMode: `checkoutReview`)
* **File:** `lib/features/pos/presentation/widgets/pos_checkout_review_view.dart`
* **Data Source:** `PosCubit` (Cart calculations, customer lookup, accounts, tax breakups)
* **Primary Actions:** Customer select/quick-add, Line item quantity & price override, Bill discount toggle, Payment method select (Cash, UPI, Card, Credit, Split), Cash tendered input, Complete Checkout.
* **Loading State:** Concurrency lock with loading spinner on Complete Sale button.
* **Empty State:** Cart empty redirect to workspace.
* **Error State:** In-line balance/limit validation & error SnackBars.
* **Responsive Issues:** Long scroll on mobile phones needs clear collapsible sections (Order Items -> GST Summary -> Payment Details) so the primary "Complete Sale" action remains sticky and accessible.
* **Required Modernization:** Polish itemized summary card, explicit GST breakdown (Taxable value, CGST/SGST/IGST), rounded final amount, split-payment multi-row editor, and sticky checkout button.

### 5. Invoice Preview & SSEZNIK2POS Thermal Printing
* **Route:** `/pos` (ViewMode: `invoicePreview`)
* **File:** `lib/features/pos/presentation/widgets/pos_invoice_preview_view.dart`
* **Data Source:** `PosCubit` & `ThermalPrinterService`
* **Primary Actions:** Print 58mm thermal receipt, Test print, Connect Bluetooth printer, Share A4 PDF, Start New Sale.
* **Loading State:** Printing progress indicator; disabled duplicate print buttons.
* **Empty State:** Fallback if invoice details are missing.
* **Error State:** Connection error banner with "Retry Connection" CTA.
* **Responsive Issues:** Thermal receipt preview must scale cleanly to mobile width without overflow.
* **Required Modernization:** Highlight printer connection badge (Bluetooth SPP / Clenter Companion), prominent "Print Receipt Now" button, A4 PDF preview switch, and "Start New Sale" primary action.

### 6. Products Catalog
* **Route:** `/products`
* **File:** `lib/features/products/presentation/pages/products_page.dart`
* **Data Source:** `ProductsCubit` (`productRepository`)
* **Primary Actions:** Search, category filter, sort columns, create/edit product dialog, barcode generator.
* **Loading State:** Shimmer skeleton cards.
* **Empty State:** "No products found" with "Add Product" button.
* **Error State:** Error banner with reload action.
* **Responsive Issues:** Desktop data table overflows on phones <720dp.
* **Required Modernization:** Adaptive view switching: responsive card list on mobile (<650dp) with SKU, category, stock badge, and price; full Sortable Table on tablet/desktop (>=650dp).

### 7. Stock & Inventory Central
* **Route:** `/inventory`
* **File:** `lib/features/products/presentation/pages/inventory_operations_page.dart`
* **Data Source:** `ProductsCubit` (Batches, stock ledger, stock adjustments)
* **Primary Actions:** Tab navigation (Overview, Low Stock, Batches FIFO/FEFO, Movement Ledger), Stock adjustment dialog.
* **Loading State:** Tab-level loading skeleton.
* **Empty State:** Empty ledger state with filter reset action.
* **Error State:** SnackBar error feedback.
* **Responsive Issues:** 4 tabs need horizontal scrollable TabBar on compact screens. 2x2 metric overview on phones.
* **Required Modernization:** 2x2 stock valuation cards, batch expiry indicators, mobile-friendly stock movement cards.

### 8. Purchases & Inward Stock
* **Route:** `/purchases`
* **File:** `lib/features/purchases/presentation/pages/purchases_page.dart`
* **Data Source:** `PurchasesCubit` (`purchaseRepository`, `partyRepository`, `accountRepository`)
* **Primary Actions:** Search, filter by supplier, new purchase invoice dialog with line-item tax & batch entry, record supplier payment.
* **Loading State:** Skeleton KPI and list view.
* **Empty State:** "No purchase orders or inward stock recorded".
* **Error State:** SnackBar and empty state with retry.
* **Responsive Issues:** Purchase invoice table needs card conversion on mobile screens.
* **Required Modernization:** 2x2 purchase summary metrics, responsive mobile purchase invoice tiles with payment status badges (PAID, PARTIAL, DUE).

### 9. Parties (Customers & Suppliers)
* **Route:** `/parties`
* **File:** `lib/features/parties/presentation/pages/parties_page.dart`
* **Data Source:** `PartiesCubit` (`partyRepository`, `ledgerRepository`)
* **Primary Actions:** Tab toggle (Customers / Suppliers), Search by name/phone/GSTIN, Add customer/supplier dialog, View ledger history, Adjust credit limits.
* **Loading State:** Skeleton list loader.
* **Empty State:** "No parties registered" with "Add Party" CTA.
* **Error State:** Error card with retry.
* **Responsive Issues:** Phone numbers and GSTINs can overflow narrow list items.
* **Required Modernization:** Clear segmented tabs, party cards with phone click-to-call, outstanding balance chips, and ledger action.

### 10. Financials & Accounts
* **Route:** `/financials`
* **File:** `lib/features/financials/presentation/pages/financials_page.dart`
* **Data Source:** `FinancialsCubit` (`accountRepository`, `expenseRepository`, `ledgerRepository`)
* **Primary Actions:** Tabs (Accounts & Balances, Cashbook / Daybook, Expenses, Double-Entry Ledger, Fund Transfers), Add expense, Transfer funds.
* **Loading State:** Loading skeletons for balances and ledger transactions.
* **Empty State:** "No transactions recorded in this period".
* **Error State:** Error banner with retry.
* **Responsive Issues:** 5 sub-tabs with heavy financial tables.
* **Required Modernization:** 2x2 account balance grid, responsive daybook list tiles with debit/credit color indicators, clean expense modal.

### 11. Employees, Attendance & Payroll
* **Route:** `/employees`
* **File:** `lib/features/employees/presentation/pages/employees_page.dart`
* **Data Source:** `EmployeesCubit` (`employeeRepository`)
* **Primary Actions:** Tabs (Staff Directory, Daily Attendance Register, Payroll & Payslips, Sales Commission & Targets), Mark attendance, Generate payroll, Record payout.
* **Loading State:** Skeleton employee list.
* **Empty State:** "No employees added".
* **Error State:** SnackBar and error dialog.
* **Responsive Issues:** Sub-tabs and multi-column salary calculation tables.
* **Required Modernization:** Clean staff profile cards with role badges, 1-tap attendance toggle chips, and mobile-friendly payslip summary cards.

### 12. Farmland CRM & Leads
* **Route:** `/crm`
* **File:** `lib/features/crm/presentation/pages/crm_page.dart`
* **Data Source:** `CrmCubit` (`crmRepository`)
* **Primary Actions:** Pipeline stage filter (New, Contacted, Interested, Site Visit, Negotiation, Converted, Lost), Add lead, Schedule site visit, Convert to booking.
* **Loading State:** Shimmer pipeline list.
* **Empty State:** "No leads found in this stage".
* **Error State:** Banner with retry.
* **Responsive Issues:** Horizontal stage filters must scroll smoothly without truncation.
* **Required Modernization:** Stage badge chips with semantic colors, responsive lead tiles with follow-up date alerts and direct call/WhatsApp triggers.

### 13. Projects & Plots
* **Route:** `/plots`
* **File:** `lib/features/plots/presentation/pages/plots_page.dart`
* **Data Source:** `PlotCubit` (`plotRepository`)
* **Primary Actions:** Project selection, Status filter (Available, Reserved, Booked, Sold), Add project/plot dialog, View plot details, Create quote.
* **Loading State:** Grid skeleton.
* **Empty State:** "No plots registered in this project".
* **Error State:** Banner with retry.
* **Responsive Issues:** Plot grid needs adaptive column count (2 columns on mobile, 4 on tablet/desktop).
* **Required Modernization:** 2-column plot cards with status badges, acreage, pricing in ₹, and quick booking action.

### 14. Quotations
* **Route:** `/quotations`
* **File:** `lib/features/quotations/presentation/pages/quotations_page.dart`
* **Data Source:** `QuotationCubit` (`quotationRepository`)
* **Primary Actions:** Search, Filter by status (Draft, Sent, Accepted, Converted, Expired), Create quotation dialog, Export PDF, Convert to sale/booking.
* **Loading State:** Shimmer list.
* **Empty State:** "No quotations created yet".
* **Error State:** Banner with retry.
* **Responsive Issues:** Line item tables inside dialogs must wrap cleanly on narrow phones.
* **Required Modernization:** Responsive quote cards with total value, validity countdown chip, and action menu.

### 15. Bookings & Deeds
* **Route:** `/bookings`
* **File:** `lib/features/bookings/presentation/pages/bookings_page.dart`
* **Data Source:** `BookingCubit` (`bookingRepository`)
* **Primary Actions:** Search, Filter by status (Booked, Agreement Done, Registered, Cancelled), New booking dialog, Payment milestone tracker, Record milestone payment.
* **Loading State:** Shimmer list.
* **Empty State:** "No bookings found".
* **Error State:** Banner with retry.
* **Responsive Issues:** Payment schedule rows can overflow on mobile.
* **Required Modernization:** Booking cards with milestone progress bar, payment status badges, and receipt actions.

### 16. Deliveries & Logistics
* **Route:** `/deliveries`
* **File:** `lib/features/deliveries/presentation/pages/deliveries_page.dart`
* **Data Source:** `DeliveryCubit` (`deliveryRepository`)
* **Primary Actions:** Filter by status (Pending, Packed, Dispatched, In Transit, Delivered, Returned), New dispatch dialog, Update delivery status, Record proof of delivery.
* **Loading State:** Shimmer list.
* **Empty State:** "No active shipments or deliveries".
* **Error State:** Banner with retry.
* **Responsive Issues:** Delivery address and driver details need flexible layout.
* **Required Modernization:** Shipment tracking cards with step progress indicator, driver contact info, and status update bottom sheet.

### 17. Reports Central
* **Route:** `/reports`
* **File:** `lib/features/reports/presentation/pages/reports_page.dart`
* **Data Source:** `ReportsCubit` (`reportsRepository`)
* **Primary Actions:** Date range selection, Tabs (Sales, Purchases, Inventory, Tax GST, Financials, Employee Performance), Export CSV, Export PDF, View invoice detail.
* **Loading State:** Full report loading skeleton.
* **Empty State:** "No transaction data in selected date range".
* **Error State:** Error state with retry.
* **Responsive Issues:** Metric grids and wide tables overflow on mobile.
* **Required Modernization:** 2x2 KPI summary grid on mobile, responsive invoice list cards with clickable navigation to `/reports/invoice/:id`.

### 18. Invoice Detail
* **Route:** `/reports/invoice/:id`
* **File:** `lib/features/invoices/presentation/pages/invoice_detail_page.dart`
* **Data Source:** `InvoiceDetailCubit` (`salesRepository`)
* **Primary Actions:** Print receipt, Share PDF, View return / credit note status, Back navigation.
* **Loading State:** `LoadingSkeleton`.
* **Empty State:** "Invoice not found" with back navigation.
* **Error State:** Error message card.
* **Responsive Issues:** Multi-item invoice breakdown needs card reflow on narrow phones.
* **Required Modernization:** Professional invoice card with tax breakdown, payment ledger trail, and sticky action bar.

### 19. Settings & Printers
* **Route:** `/settings`
* **File:** `lib/features/settings/presentation/pages/settings_page.dart`
* **Data Source:** `SettingsCubit` (`settingsRepository`, `authRepository`)
* **Primary Actions:** Sub-tabs (Business Profile & Logo, Invoicing & GST, Thermal Printer SSEZNIK2POS, Backup & Restore, User Access Control, Security & Audit), Bluetooth scan & pair, Print test ticket.
* **Loading State:** In-place section loader.
* **Empty State:** N/A (Forms and configured lists).
* **Error State:** SnackBar error feedback.
* **Responsive Issues:** TabBar with 6 items must scroll horizontally cleanly on mobile; printer status cards need clear connection indicators.
* **Required Modernization:** Clear section cards, prominent SSEZNIK2POS printer management with live Bluetooth status badge, safe backup/restore confirmation dialogs.

### 20. Barcode Scanner Viewfinder
* **Route:** Dialog / Full-screen modal
* **File:** `lib/features/shared/widgets/barcode_scanner_page.dart`
* **Data Source:** `MobileScannerController`
* **Primary Actions:** Scan barcode, Torch toggle, Cancel / Back.
* **Loading State:** Camera stream initialization.
* **Empty State:** Viewfinder overlay with targeting box.
* **Error State:** Camera permission denied fallback.
* **Responsive Issues:** Viewfinder box needs responsive sizing based on screen aspect ratio.
* **Required Modernization:** Modern scanning reticle with animated laser line, torch toggle button, and instant barcode recognition.

### 21. App Shell & Navigation Drawer
* **Route:** Shell wrapper for all `/` routes
* **File:** `lib/features/shell/presentation/pages/app_shell_page.dart`
* **Data Source:** `GoRouter` path & `AppCubit`
* **Primary Actions:** Mobile Bottom Navigation (Home, Billing, Stock, CRM, Menu), EndDrawer categorized navigation with all 16 business routes, Brand header with GSTIN.
* **Loading State:** N/A.
* **Empty State:** N/A.
* **Error State:** N/A.
* **Responsive Issues:** Bottom navigation bar must respect safe areas so floating checkout bars do not collide with Android navigation gestures.
* **Required Modernization:** Adaptive navigation bar (5 destinations on mobile, responsive rail/drawer on tablet), auto-close drawer on route push, and synchronized selected index.

---

## Conclusion & Action Plan

With this 21-screen audit complete, we proceed to:
1. **Phase 2:** Establish centralized design tokens in `lib/core/theme/` and build standard reusable components in `lib/core/widgets/darvi_widgets.dart`.
2. **Phase 3:** Standardize `AppShellPage` for seamless mobile navigation and safe-area inset management.
3. **Phase 4:** Polish the core cashier journey (`PosWorkspaceView`, `PosCheckoutReviewView`, `PosInvoicePreviewView`).
4. **Phases 5-7:** Modernize catalog, business modules, reports and settings.
5. **Phase 8:** Add responsive widget tests, run analyzer, and test suite.
