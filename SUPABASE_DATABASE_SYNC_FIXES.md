# Darvi Billing (`mini_pos_inventory`) — Complete Supabase Database, Synchronization, Security & Architecture Audit

> **Audit Stage**: Stage A — Deep Research & Technical Reconstruction (Read-Only Analysis; No Destructive Database or Source Changes Applied)  
> **Project Root**: `d:\Mini-POS-Inventory-Flutter-main\Mini-POS-Inventory-Flutter-main`  
> **Supabase Project Ref (Live & App Config)**: `cetsckjwkcvrxkibecxj` (`darviapp`, `ap-south-1`, PostgreSQL `17.12.0.000`, `ACTIVE_HEALTHY`)  
> **Live Database & Codebase Inspection Scope**: Full live inspection of `cetsckjwkcvrxkibecxj` completed via `supabase_mcp` (`list_tables`, `list_migrations`, `list_extensions`, `list_edge_functions`, `get_edge_function`, `get_advisors`, and read-only `execute_sql` across `public`, `storage`, `auth`, and `pg_catalog`), cross-referenced against all Flutter source files (`lib/`, `pubspec.yaml`, `supabase/migrations/001_darvi_schema.sql`). Zero destructive SQL or source changes were executed (Stage A read-only).

---

## 1. Executive Summary

### 1.1 Current Architecture
The Flutter application (`mini_pos_inventory` / "Darvi Billing") is architected as a **local-first SQLite/Drift application with an optional, best-effort, fire-and-forget Supabase mirror** (`SupabaseSyncService`).
- `lib/app/app_dependencies.dart` opens a local SQLite database (`mini_pos_inventory.sqlite` via `AppDatabase`), runs local `SeedData(db).ensureSeeded()`, instantiates **17 `Local*Repository` classes** bound exclusively to Drift SQLite, and then runs `syncService.hydrateFromRemote().timeout(const Duration(seconds: 8))` inside a `try/catch` that swallows all network/schema failures.
- All UI Cubits, Pages, Dialogs, and `LiveNotificationService` read from and write to local SQLite first (or run raw `AppDatabase.customSelect` SQL directly inside presentation widgets/cubits).
- Supabase sync executes outside database transactions via `unawaited(...)` HTTP calls in repositories, cubits, or `SupabaseSyncService`, catching and discarding exceptions via `debugPrint('Supabase ... skipped: $e')`.

### 1.2 Overall Database Connectivity
- **Primary persistence is 100% SQLite (PROHIBITED)**: 34 Drift `Table` classes + 14 dynamically created SQLite tables (`app_database.dart:11-1741`) plus local JSON backup archives (`darvi_backups/*.json` via `LocalSettingsRepository` and `SettingsCubit`).
- **SharedPreferences**: Confirmed `0` occurrences across `lib/`.
- **Broken Write Parity**: Numerous core mutations **never sync to Supabase at all** (sales returns, user creation/updates/credential resets, employee updates if routed through auth, customer collections, supplier payouts, account money-in/out payments, expense edits/cancellations, purchase invoice items & payments/edits/cancellations, quotation line items, quotation-to-sale conversion, booking expired releases & commission claims, CRM follow-up status updates & lead conversion).
- **Schema & Repo Drift**: Local `supabase/migrations/001_darvi_schema.sql` defines **13 tables**, whereas the live remote Supabase database (`cetsckjwkcvrxkibecxj`) has **49 `public` tables** across **8 applied remote migrations** (`20261207131534`–`20261216134642`) and **5 deployed Edge Functions** (`payu-config`, `payu-create-qr`, `payu-verify-payment`, `payu-generate-hash`, `payu-webhook`)—**none of which are committed to local `supabase/`**.

### 1.3 Main Synchronization Problems
1. **Local Sequential Invoice & Hold Numbers Collide and Overwrite Remotely**: `LocalSalesRepository.checkout` computes `INV-YYYYMMDD-0001` from local SQLite row count, and `pushSale` uses `.upsert(..., onConflict: 'invoice_no')`. Two concurrent cashiers generate identical invoice numbers and silently overwrite each other's financial records in PostgreSQL.
2. **Non-Atomic Multi-Table Financial Writes**: Sales (`sales`, `sale_items`, `products.stock_qty`, `product_batches`, `stock_movements`, `payments`, `ledger_entries`, `customers.balance`, `incentive_claims`), Purchases, Bookings, and Expenses are executed as sequential SQLite updates followed by disconnected, partial, unawaited Supabase REST upserts. No PostgreSQL RPC transactions exist.
3. **Destructive Sync-on-Every-Change Loop & Truncation**: `startRealtimeSync()` opens 30 Realtime channels and invokes full `hydrateFromRemote()` on any row change with a 500ms debounce, capped at `limit(100)` / `limit(200)` per table and hardcoded to `workspace_id = 1`.
4. **Silently Swallowed Errors & Premature Success UI**: Offline or rejected Supabase writes never propagate to the user; POS, Inventory, HR, Parties, and CRM display success snackbars and invoices based solely on local SQLite commits.
5. **5 Modules Have Zero Realtime Refresh**: `PlotCubit`, `CrmCubit`, `QuotationCubit`, `BookingCubit`, and `DeliveryCubit` never listen to `SupabaseSyncService.onTableChanged`.

### 1.4 Major Risks
- **P0 Financial Loss / Corruption**: Overwritten invoices on `onConflict: 'invoice_no'`, missing sales returns/cancellations remotely, unbalanced Supabase `ledger_entries` (non-account rows skipped in `local_ledger_repository.dart`), negative stock / overselling under concurrency, hardcoded `'Simulate Paid'` bypass button in `PayuQrPaymentDialog`, and hardcoded fake `94.5%` HR attendance metric (`local_reports_repository.dart:542`).
- **P0 Security & Authorization Collapse**: Zero `Supabase.instance.client.auth` session management. `001_darvi_schema.sql` uses `FOR ALL USING (true) WITH CHECK (true)` for everyone (even missing `ENABLE ROW LEVEL SECURITY` on `attendances` and `leave_requests`), syncs employee `login_pin` + `app_settings.admin_password` + `cashier_pin` in plaintext to every device using the anon key, downgrades admin employees to `cashier` in `AppCubit.loginEmployee` (`app_cubit.dart:95`), ignores non-admin roles in `PermissionMatrix.can()` (`app_models.dart:2482`), and spoofs `callerRole: UserRole.admin` inside `EmployeePayoutsPage` (`employee_payouts_page.dart:63`).

---

## 2. Existing Project Architecture

### 2.1 Folder Structure (`lib/` and `supabase/`)

```text
lib/
├── main.dart                                   # Entry point; calls SupabaseSyncService.initializeIfConfigured()
├── app/
│   ├── app.dart                                # DarviBillingApp & DarviAppBootstrap (local SQLite repair/reset)
│   ├── app_dependencies.dart                   # Initializes SQLite AppDatabase, SeedData, 17 Local*Repositories, initial sync
│   ├── app_scope.dart                          # InheritedWidget exposing AppDependencies
│   ├── splash_screen.dart                      # Bootstrap/error/reset-DB splash UI
│   ├── router/app_router.dart                  # GoRouter with 20 route paths + AppCubit role guards
│   └── theme/app_theme.dart
├── core/
│   ├── config/supabase_config.dart             # Hardcoded projectRef, url, anonKey
│   ├── errors/app_exception.dart
│   ├── l10n/app_localizations.dart
│   ├── models/
│   │   ├── app_models.dart                     # Domain models, enums, HashHelper, PermissionMatrix
│   │   └── employee_request_model.dart         # Bill/Quotation approval payload model
│   ├── services/
│   │   ├── supabase_sync_service.dart          # 1988 lines: remote hydration, 30-table realtime listener, push*
│   │   ├── supabase_sync_extensions.dart       # 1178 lines: extended hydration & push* for ERP/CRM tables
│   │   ├── payu_payment_service.dart           # PayU SDK + Supabase Edge Functions + payment_transactions RT
│   │   ├── live_notification_service.dart      # Raw SQLite queries for badge/alert counts
│   │   ├── barcode_scanner_service_impl.dart
│   │   ├── esc_pos_generator.dart
│   │   ├── file_export_service.dart            # Local CSV/PDF exports via path_provider + share_plus
│   │   ├── quotation_pdf_service.dart
│   │   ├── receipt_pdf_service.dart
│   │   ├── stub_services.dart                  # FakeSyncService & StubPrinterService (unused placeholders)
│   │   ├── thermal_printer_service.dart        # Bluetooth SPP + Clenter localhost HTTP/TCP
│   │   └── whatsapp_share_service.dart         # A4 PDF generation + Android MethodChannel WhatsApp share
│   ├── state/{app_cubit.dart, view_state.dart} # Local auth state & role routing state
│   ├── theme/* & utils/{formatters.dart, money_calculator.dart}
│   └── widgets/*                               # Shared Kite/Darvi UI kit
├── data/
│   ├── local/
│   │   ├── db/{app_database.dart, app_database.g.dart} # Drift SQLite schema (34 Tables + 14 custom tables)
│   │   └── seed/seed_data.dart                 # Local default workspaces, accounts, shifts, admin, 20 products, holidays
│   └── repositories/                           # 17 Local*Repository implementations + local_repositories.dart barrel
├── domain/
│   ├── entities/app_entities.dart
│   └── repositories/repositories.dart          # 18 abstract repository/service contracts
└── features/
    ├── auth/presentation/pages/login_page.dart
    ├── shell/presentation/pages/app_shell_page.dart
    ├── dashboard/presentation/{cubit/*, pages/*, widgets/*}
    ├── pos/presentation/{cubit/*, pages/*, widgets/*}
    ├── products/presentation/{cubit/*, pages/*, widgets/*}
    ├── purchases/presentation/{cubit/*, pages/*}
    ├── parties/presentation/{cubit/*, pages/*}
    ├── financials/presentation/{cubit/*, pages/*}
    ├── employees/presentation/{cubit/*, pages/*, widgets/*}
    ├── requests/presentation/pages/{admin_requests_page.dart, employee_requests_page.dart, employee_payouts_page.dart}
    ├── plots/presentation/{cubit/*, pages/*, widgets/*}
    ├── crm/presentation/{cubit/*, pages/*, widgets/*}
    ├── quotations/presentation/{cubit/*, pages/*, widgets/*}
    ├── bookings/presentation/{cubit/*, pages/*, widgets/*}
    ├── deliveries/presentation/{cubit/*, pages/*, widgets/*}
    ├── reports/presentation/{cubit/*, pages/*}
    ├── invoices/presentation/{cubit/*, pages/*}
    ├── settings/presentation/{cubit/*, pages/*}
    └── shared/widgets/barcode_scanner_page.dart

supabase/
└── migrations/001_darvi_schema.sql             # Partial 13-table schema; missing 17+ tables, RLS, RPCs, Edge Functions
```

### 2.2 Modules, State Management & Database Integration Summary
- **State Management**: `flutter_bloc` (`AppCubit`, `DashboardCubit`, `PosCubit`, `ProductsCubit`, `PurchasesCubit`, `PartiesCubit`, `FinancialsCubit`, `EmployeesCubit`, `ReportsCubit`, `InvoiceDetailCubit`, `SettingsCubit`, `PlotCubit`, `CrmCubit`, `QuotationCubit`, `BookingCubit`, `DeliveryCubit`), plus stateful `StatefulWidget` pages (`LoginPage`, `AppShellPage`, `AdminRequestsPage`, `EmployeeRequestsPage`, `EmployeePayoutsPage`, `BilledInvoicesAnalyticsPage`, `EmployeeAttendanceCalendarView`).
- **Repositories**: All 17 repository implementations in `lib/data/repositories/` take `AppDatabase` (SQLite) as their primary store. None query Supabase directly for UI reads; all UI reads come from SQLite (`local_*.dart` or raw `db.customSelect(...)` inside cubits/widgets).

---

## 3. Complete Screen Inventory

This inventory covers every routed screen, shell, secondary view, modal bottom sheet, and action dialog.

| # | Screen / View / Dialog | File Path | Purpose | Permitted Roles (UI/Router) | Actions & Secondary Dialogs | Backend / DB Dependencies & Sync Status |
|---|---|---|---|---|---|---|
| 1 | **Bootstrap & Splash Screen** | `lib/app/app.dart`, `lib/app/splash_screen.dart` | Open SQLite DB, seed defaults, run initial 8s remote hydrate, start realtime | Unauthenticated / System | Retry Startup, Reset & Repair (`_resetAndRepairDb` deletes SQLite file!) | Reads/writes SQLite + calls `SupabaseSyncService.hydrateFromRemote` & `startRealtimeSync` |
| 2 | **Login Page** | `lib/features/auth/presentation/pages/login_page.dart` | Mode selector (Nursery Employee vs Admin), employee list lookup, PIN/password login | Public (`/login`) | Sign In as Employee (code/dropdown + PIN), Sign In as Admin (password) | Reads SQLite `employees` & `app_settings` via `LocalAuthRepository` / `AppCubit`. **Zero Supabase Auth**; PIN/password checked in Dart |
| 3 | **App Shell & Live Alerts Drawer** | `lib/features/shell/presentation/pages/app_shell_page.dart` | Navigation sidebar/bottom nav, workspace indicator, Live Alerts bell drawer, Logout | Authenticated (route-filtered) | Navigate across routes, Open Live Alerts drawer, Logout | `AppShellPage` directly calls `LiveNotificationService(deps.database).load` querying SQLite `products`, `employee_requests`, `plot_bookings`, `crm_follow_ups`, `attendances` |
| 4 | **Home Dashboard** | `lib/features/dashboard/presentation/pages/home_dashboard_page.dart`, `widgets/*`, `dashboard_cubit.dart` | Executive KPIs, revenue charts, quick actions, recent sales/bookings/low stock/follow-ups | All authenticated (`/home`) | Period switch (`7`/`14`/`30` days), Refresh, Quick navigation tiles | Reads SQLite via repos + raw `db.customSelect` (`payments`, `sale_items`). Subscribes to `onTableChanged`. `changePeriod` drops `isAdmin`/`employeeId` filters! |
| 5 | **POS Workspace & Checkout** | `lib/features/pos/presentation/pages/pos_page.dart`, `pos_workspace_view.dart`, `pos_header.dart`, `pos_customer_card.dart`, `product_tile.dart`, `cart_item_tile.dart` | Product catalog search/category/barcode, cart management, batch FEFO selector, held bills | `pos` create (`/pos`) | Tap/Scan Barcode (`BarcodeScannerPage`), Batch Selector (`PosBatchSelectorDialog`), Edit Discount/Price (`CartItemTile`), Park/Hold Bill, Load Held Bill (`PosHeldBillsDialog`), Edit Cashier Name dialog, Clear Cart | Reads SQLite (`products`, `categories`, `customers`, `held_bills`). Hold Bill writes SQLite + unawaited `pushHeldBill`. **Cashier name edit is in-memory only**; `pos_header.dart:26` hardcodes subtitle `'Agri Tech Hubli'` |
| 6 | **POS Checkout Review & PayU QR** | `lib/features/pos/presentation/widgets/pos_checkout_review_view.dart`, `payu_qr_payment_dialog.dart` | Order discount, customer select/quick add, GST breakdown, Cash/UPI/Card/PayU/Split payment, Employee Bill Request submit | `pos` create (`/pos`) | Quick Add Customer dialog, Apply Discount, Select Account, Launch `PayuQrPaymentDialog` (UPI QR + `'Simulate Paid'` dev bypass), Confirm Sale / Submit for Admin Approval | Writes SQLite `sales`, `sale_items`, `products`, `product_batches`, `stock_movements`, `payments`, `ledger_entries`, `customers`, `incentive_claims`, `employee_requests`. Unawaited `pushCustomer`, `pushSale`, `pushEmployeeRequest`; **zero atomic RPC** |
| 7 | **POS Invoice Preview & Receipt** | `lib/features/pos/presentation/widgets/pos_invoice_preview_view.dart`, `pos_thermal_receipt_preview.dart` | Post-checkout 58mm/80mm thermal receipt preview, Bluetooth/Clenter/System print, WhatsApp PDF | `pos` (`/pos` sub-view) | Thermal Print, System PDF Print, Share via `WhatsAppShareService`, New Sale | Reads `BusinessProfileModel`/`AppSettingsModel` from SQLite; generates local PDF/ESC-POS |
| 8 | **Barcode Scanner** | `lib/features/shared/widgets/barcode_scanner_page.dart` | Camera barcode/QR scan returning raw string to POS or Products | `pos` / `products` (pushed modal) | Torch toggle, Switch camera, Auto-pop on detect | Device camera only (`MobileScannerController`) |
| 9 | **Products & Catalog** | `lib/features/products/presentation/pages/products_page.dart` | Product list/grid, filters, detail sheet, Add/Edit product, Image upload, Stock op, Categories, Bulk Dialog | `products` (`/products`) | Search/Category/Stock filters, Grid/List toggle, Detail Sheet (Adjust/Edit/Deactivate/Delete), Editor Sheet (pick camera/gallery or URL -> Storage upload + local fallback), Category Manager Dialog, Launch `BulkInventoryDialog` | Reads/writes SQLite via `LocalProductRepository` + direct `SupabaseSyncService().uploadProductImage()` from UI (`products_page.dart:1563`) |
| 10 | **Inventory Operations Hub** | `lib/features/products/presentation/pages/inventory_operations_page.dart` | 4-tab inventory control: Stock Overview, Batch & Expiry FEFO, Stock Movement Ledger, Reorder & Low Stock | `inventory` (`/inventory`) | Adjust/Inward/Write-off modals, Batch tracking view, Movement type filters, Bulk Restock (`BulkInventoryDialog`) | SQLite `products`, `product_batches`, `stock_movements`. Bug: movement filter checks `'adjustment'` (`line 737`), DB saves `'adjust'` |
| 11 | **Bulk Inventory Dialog** | `lib/features/products/presentation/widgets/bulk_inventory_dialog.dart` | Multi-row Stock Inward, Multi-row Quick Product Entry, CSV/TSV Paste Importer | Modal from `/products` & `/inventory` | Add rows, Pick expiry date, Parse CSV, Commit Bulk Inward / Bulk Create / CSV Import | SQLite batch loops via `ProductsCubit` -> `LocalProductRepository` -> unawaited per-item `push*` |
| 12 | **Purchases & Inward Stock** | `lib/features/purchases/presentation/pages/purchases_page.dart` | Supplier bills KPIs, invoice table, recent inward view, debit notes, GST summary | `purchases` (`/purchases`) | Create Multi-Item Purchase Bill sheet, Inline Register Supplier dialog, Bill Details 5-tab sheet, Record Payment dialog (**hardcodes account IDs 1,2,3!**), Issue Debit Note dialog, Edit Invoice dialog, Cancel Invoice dialog, GST Report dialog | SQLite `purchase_invoices`, `purchase_invoice_items`, `product_batches`, `stock_movements`, `purchase_returns`, `payments`, `ledger_entries`. **Items, payments, edits, and cancellations DO NOT sync to Supabase** |
| 13 | **Parties (Customers & Suppliers)** | `lib/features/parties/presentation/pages/parties_page.dart` | Customer receivables & Supplier payables directory, profile sheets, statements | `parties` (`/parties`) | Customer/Supplier tabs, Search/Balance/Active filters, Profile Detail Sheet (Invoices/Receipts/Ledger), Add/Edit Party sheet, Collect Receivable dialog, Disburse to Supplier dialog, Adjust Opening Bal dialog, Deactivate/Delete | SQLite `customers`, `suppliers`, `payments`, `party_payment_allocations`, `ledger_entries`. **Collections, payouts, deletes NEVER sync to Supabase**; `upsert*` omits fields (`code`, Customer `gstin`, Supplier `email`, etc.) |
| 14 | **Financials & Accounts** | `lib/features/financials/presentation/pages/financials_page.dart` | 5 tabs: Accounts Dashboard, Cashbook Journal, Operating Expenses, Double-Entry Ledger, Reconciliation & P&L | `financials` (`/financials`) | Create/Edit/Deactivate Account, Inter-Account Transfer, Record Money Received, Record Money Paid, Add/Edit/Cancel Expense | SQLite `accounts`, `payments`, `expenses`, `ledger_entries`. **Money In/Out (`recordPayment`), Expense edits, Expense cancellations NEVER sync; non-account ledger entries skipped** |
| 15 | **Employees, Attendance & Payroll** | `lib/features/employees/presentation/pages/employees_page.dart`, `employee_attendance_calendar_view.dart` | Admin 3-tab HR hub (Directory, Attendance & Leaves, Payroll & Incentives); Employee 1-tab calendar (`/attendance`) | Admin (`/employees`), All staff (`/attendance`) | Admin: Add/Edit/Delete Employee, Role change (RBAC), Toggle Active, Employee Profile Sheet, Manual Attendance, Correct Attendance, Shifts & Holidays dialogs, Run Payroll, Disburse Salary, Payslip View, Incentive Rules & Targets dialogs, Approve/Payout Claims. Employee: Monthly calendar (`customSelect` SQLite) + Apply Leave dialog | Mixed: `EmployeesCubit` calls `pushEmployee`/`deleteEmployeeRemote`/`pushHoliday` directly; `LocalEmployeeRepository` skips employee sync & `deleteShift` & `saveHoliday`; **`employee_attendance_calendar_view.dart:80` executes raw SQLite `customSelect`** |
| 16 | **Admin Employee Requests** | `lib/features/requests/presentation/pages/admin_requests_page.dart` | Review pending/approved/rejected employee bill checkouts & quotation requests | Admin (`/employees` / Admin flow) | Filter by status, Open Review Sheet, Approve (creates final sale/quotation) or Reject with Admin Note | SQLite `employee_requests` + `sales` + stock + `pushEmployeeRequest`/`pushSale`. **No realtime subscription**; no multi-admin concurrency lock |
| 17 | **Employee My Requests** | `lib/features/requests/presentation/pages/employee_requests_page.dart` | Employee views own submitted bills/quotations, approval notes, prints approved bills, shows UPI QR | Non-admin / Staff | Filter by status, Print 58mm Bluetooth/PDF, Show UPI QR dialog | SQLite `employee_requests` filtered in Dart by `displayName`! **No realtime subscription** |
| 18 | **Employee Payouts & Incentives** | `lib/features/requests/presentation/pages/employee_payouts_page.dart` | Employee personal salary slips, monthly units sold, earned incentives, active schemes | `payroll` (`/employee-payouts`) | Pull-to-refresh, view breakdown | Calls `getPayrollRecords(callerRole: UserRole.admin)` (**RBAC spoofing in UI!**) and filters in Dart memory |
| 19 | **Plots & Projects Management** | `lib/features/plots/presentation/pages/plots_page.dart`, `plot_detail_sheet.dart`, `plot_editor_dialog.dart`, `project_editor_dialog.dart` | Vikshha farmland projects & plots inventory, facing/status filters, plot history | `plots` (`/plots`) | Create/Edit Project, Create/Edit Plot, View Plot Detail Sheet, Status change, Delete Plot, Book Plot / Create Quotation shortcuts | SQLite `projects`, `plots`. **Partial remote push** (`amenities`, `legal_status`, `gps_coordinates`, `facing`, `price_per_sq_ft`, `image_path`, `document_path` omitted). **Zero `PlotCubit` realtime subscription** |
| 20 | **CRM Leads & Follow-ups** | `lib/features/crm/presentation/pages/crm_page.dart`, `lead_detail_sheet.dart`, `lead_editor_dialog.dart`, `site_visit_dialog.dart` | Investor pipeline, stage/source/priority filters, follow-up alerts, site visits, lead-to-customer conversion | `crm` (`/crm`) | Add/Edit Lead (duplicate phone check), Lead Detail Sheet, Change Stage, Convert to Customer, Schedule Site Visit, Schedule/Complete Follow-up, Log Activity, Send Quotation, Delete Lead | SQLite `leads`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`, `customers`. **Updates to follow-ups, site visits, docs delete, lead conversion NEVER sync; `pushCrmSubRecord` has mismatched columns; zero `CrmCubit` realtime** |
| 21 | **Quotations & Estimates** | `lib/features/quotations/presentation/pages/quotations_page.dart`, `quotation_detail_sheet.dart`, `quotation_editor_dialog.dart` | Multi-item product/plot quotes, GST calculation, PDF share/print, Convert to Sale | `quotations` (`/quotations`) | Create Quotation, Share/Print PDF, Change Status, Convert to Sale (account + mode dialog) | SQLite `quotations`, `quotation_items`, `sales`, `ledger_entries`. **`createQuotation` fails to push `quotation_items`; `convertQuotationToSale` NEVER syncs; zero `QuotationCubit` realtime** |
| 22 | **Plot Bookings & Reservations** | `lib/features/bookings/presentation/pages/bookings_page.dart`, `booking_detail_sheet.dart`, `booking_editor_dialog.dart` | Plot advance booking, installment milestones, installment collection, cancellation & refund | `bookings` (`/bookings`) | Book Plot, View Booking Detail & Installments, Pay Installment dialog, Cancel Booking & Refund dialog | SQLite `plot_bookings`, `booking_installments`, `plots`, `payments`, `ledger_entries`. **`releaseExpiredReservations`, `updateAgreementStatus`, `claimSalesCommission` never sync; zero `BookingCubit` realtime** |
| 23 | **Shipping & Deliveries** | `lib/features/deliveries/presentation/pages/deliveries_page.dart`, `delivery_detail_sheet.dart`, `delivery_editor_dialog.dart` | Dispatch consignments, vehicle/tracking metadata, status workflow, Proof of Delivery | `deliveries` (`/deliveries`) | Dispatch Order, Status change, Mark as Delivered (PoD text dialog) | SQLite `delivery_orders`, `delivery_order_items`. **Omits `items`, `tracking_number`, `shipping_charges`, `dispatch_date`, `proof_of_delivery` in `pushDeliveryOrder`; zero `DeliveryCubit` realtime** |
| 24 | **Reports & Analytics** | `lib/features/reports/presentation/pages/reports_page.dart`, `reports_cubit.dart` | 6-tab analytics (Sales, Purchases, Inventory, Financials/Trial Balance, GST, HR) + Vikshha summary + CSV/PDF export | `reports` (`/reports`) | Date presets/range, Export CSV (5 kinds), Export/Print Comprehensive PDF, Tap invoice row -> Invoice Detail | SQLite via `LocalReportsRepository` + Vikshha repos. **Hardcodes HR attendance `94.5%`**; reads un-updated `accounts.currentBalance` for Trial Balance; ignores cancelled purchases/expenses in comprehensive summary |
| 25 | **Billed Invoices Analytics** | `lib/features/reports/presentation/pages/billed_invoices_analytics_page.dart` | Staff-wise & category-wise billed invoice analytics, direct thermal reprint | Authenticated (`/billed-invoices`) | Filter by staff/category/date/sort/search, Print Again, View Invoice Detail | Subscribes to `'sales'` directly -> calls `refreshFromRemoteNow()` -> runs **3 raw SQLite `db.customSelect` queries** bypassing repositories |
| 26 | **Invoice Detail & Return** | `lib/features/invoices/presentation/pages/invoice_detail_page.dart`, `invoice_detail_cubit.dart` | Single invoice items/totals breakdown, Seznik 58mm direct connect/print, receipt preview/PDF, Admin partial/full return | Authenticated (`/reports/invoice/:id`) | Receipt Preview Dialog, Share PDF, Scan/Connect/Print Seznik, WhatsApp Share, Submit Return | SQLite `sales`, `sale_items`, `stock_movements`. **Return items NEVER push to Supabase**; employee ownership check is Dart-only (`allowedEmployeeId`) and dropped on post-return reload |
| 27 | **Settings, Access Control & Invoice Deletion** | `lib/features/settings/presentation/pages/settings_page.dart`, `settings_cubit.dart` | Admin 7-tab system settings (Profile, Tax/Invoice, Printer, Local Backups, Staff/Access, RBAC Matrix & Audit, Delete Invoices); Non-admin 2-tab (Reset PIN, Printer) | Authenticated (`/settings`) | Update Business Profile & Upload Logo (**local file only!**), Update App Settings, Connect/Test Printer, **Create/Validate/Share/Restore Local SQLite JSON Backups**, Edit/Disable/Reset Staff PIN, **Delete Invoices (`_InvoiceManagementSection`)**, Employee Self-Reset PIN | SQLite + unawaited `pushBusinessProfile`/`pushAppSettings`/`pushEmployee`. **RBAC matrix tab is 100% read-only (`pushRolePermission` never called)**. Backup/Restore violates prohibited local JSON persistence |

---

## 4. Database Audit (Live `cetsckjwkcvrxkibecxj` vs Repo vs Flutter)

### 4.1 Live Supabase Inspection Summary & Migration Drift
- **Project**: `cetsckjwkcvrxkibecxj` (`darviapp`, `ap-south-1`, PostgreSQL `17.12.0.000`).
- **Live Remote Migrations (8 applied, 0 in local git `supabase/migrations/`)**:
  1. `20261207131534` `create_role_permissions_and_columns`
  2. `20261207131603` `create_core_inventory_financial_hr_tables`
  3. `20261207131605` `create_plots_crm_quotations_deliveries_and_rls_realtime`
  4. `20261207134253` `add_receipt_text_to_sales`
  5. `20261208132712` `add_customer_phone_address_to_sales`
  6. `20261209134105` `add_workspace_receipt_profile_columns`
  7. `20261214123704` `setup_products_realtime_and_storage`
  8. `20261216134642` `create_payment_transactions_table`
- **Live Database Objects Summary**:
  - `public` tables: **49** (all have `rls_enabled = true`, `rls_forced = false`).
  - `public` views / materialized views: **0**.
  - `public` table triggers: **0**.
  - `public` functions: **1** (`public.rls_auto_enable()` event trigger function only — **0 business RPCs**).
  - `public` CHECK constraints: **0** (only `PRIMARY KEY`, `FOREIGN KEY`, and `UNIQUE` constraints exist).
  - `public` secondary indexes: **0** non-PK/non-Unique indexes; Supabase Performance Advisor flags **101 `unindexed_foreign_keys`**.
  - `auth.users`: **0 rows** (`active_auth_users = 0`).
  - `storage.buckets`: **1** (`product-images`, `public = true`, `file_size_limit = null`, `allowed_mime_types = null`).
  - `supabase_realtime` publication: **22** `public` tables included; **18** `public` tables excluded.

### 4.2 Live Tables Inventory, Row Counts & Schema/Sync Mismatches

| Table (`public.*`) | Live Rows | In `supabase_realtime`? | Key Constraints (Live DB) | Confirmed Mismatches, Missing Links & Anomalies |
|---|---:|:---:|---|---|
| `workspaces` | 1 | No | PK `id` | Has `email`, `state`, `state_code`, `receipt_slogan`, `receipt_terms`, `invoice_prefix`, `logo_path`, `paper_width_mm`, `reprint_count`; lacks `invoice_suffix`, `payment_terms`, `round_off_mode`, `updated_at` |
| `app_settings` | 1 | No | PK `id`, FK `workspace_id` | Stores plaintext `cashier_pin` and `admin_password`; lacks `UNIQUE (workspace_id)` |
| `role_permissions` | 64 | Yes | PK `id`, FK `workspace_id`, UQ `(workspace_id, role, module)` | Populated remotely, but Flutter `PermissionMatrix.can()` (`app_models.dart:2482`) reads `cashier` overrides for ALL non-admin roles and UI never writes to it |
| `users` | 0 | No | PK `id`, FK `workspace_id`, UQ `username` | Unused duplicate identity table alongside `employees`; stores `password_hash`, `pin_hash`, `salt` |
| `user_activity_logs` | 14 | No | PK `id`, FK `workspace_id`, FK `user_id -> users(id)` | `user_id` references unused `users` table (0 rows) instead of `auth.users` or `employees` |
| `employees` | 7 | Yes | PK `id`, FK `workspace_id`, UQ `employee_code` | Stores plaintext `login_pin`; **missing `auth_user_id UUID`** (`auth.users` has 0 rows); **`shift_id BIGINT` has NO FK to `shifts(id)`** (all 7 rows have `shift_id = null`) |
| `shifts` | 0 | No | PK `id`, FK `workspace_id` | Live column is `grace_minutes`; `supabase_sync_extensions.dart` maps `grace_period_minutes` (`grace_minutes` mismatch!) |
| `holidays` | 48 | No | PK `id`, FK `workspace_id` | Missing `UNIQUE (workspace_id, holiday_date)` |
| `attendances` | 7 | Yes | PK `id`, FK `workspace_id`, FK `employee_id`, UQ `(employee_id, attendance_date)` | **Live anomaly**: all 7 rows have `check_in IS NULL OR check_out IS NULL`. Lacks `shift_id`, `break_minutes`, `correction_reason`, `corrected_by` |
| `leave_requests` | 0 | Yes | PK `id`, FK `workspace_id`, FK `employee_id` | Missing `approved_by` / `reviewed_by` actor attribution |
| `payroll_records` | 0 | Yes | PK `id`, FK `workspace_id`, FK `employee_id` | Missing `UNIQUE (workspace_id, employee_id, year, month)` |
| `incentive_rules` | 1 | Yes | PK `id`, FK `workspace_id`, `target_product_id`, `target_category_id`, `employee_id` | Live columns are `threshold_amount`, `target_product_id`, `target_category_id`; sync/Drift expects `product_id`, `target_quantity` |
| `sales_targets` | 0 | No | PK `id`, FK `workspace_id`, FK `employee_id` | Not in `supabase_realtime`; missing `UNIQUE (workspace_id, employee_id, year, month)` |
| `incentive_claims` | 0 | Yes | PK `id`, FK `workspace_id`, `employee_id`, `sale_id` | Relies on `Future.delayed(1500ms)` in `supabase_sync_service.dart:1302` to guess `sale_id` |
| `employee_audit_logs` | 0 | No | PK `id`, FK `workspace_id`, FK `employee_id` | Never written by Flutter (`LocalEmployeeRepository` only writes SQLite) |
| `employee_requests` | 0 | Yes | PK `id`, FK `workspace_id`, FK `employee_id` | Uses `reviewed_by TEXT` string instead of UUID; missing `request_no` / `sale_id` |
| `categories` | 6 | Yes | PK `id`, FK `workspace_id` | Missing `UNIQUE (workspace_id, lower(name))` |
| `products` | 65 | Yes | PK `id`, FK `workspace_id`, FK `category_id`, UQ `sku` | Global `UNIQUE (sku)` instead of `(workspace_id, sku)`; `stock_qty` has no `CHECK (stock_qty >= 0)` |
| `product_batches` | 0 | Yes | PK `id`, FK `workspace_id`, FK `product_id` | Live columns `quantity`, `initial_quantity`; **`supplier_id BIGINT` has NO FK to `suppliers(id)`** |
| `stock_movements` | 0 | Yes | PK `id`, FK `workspace_id`, FK `product_id`, FK `employee_id` | **`supplier_id BIGINT` has NO FK to `suppliers(id)`**; `reference_id` is untyped `TEXT` |
| `customers` | 3 | Yes | PK `id`, FK `workspace_id` | **Confirmed live data bug**: has BOTH `outstanding_balance` AND `balance` (`id=3` "Hubli Farmers Association" has `balance = 500`, `outstanding_balance = 0`!) |
| `suppliers` | 1 | No | PK `id`, FK `workspace_id` | Not in `supabase_realtime`; `pushSupplier` omits `email` |
| `accounts` | 3 | Yes | PK `id`, FK `workspace_id` | Balances (`15000`, `125000`, `42000`) have **0 linked `ledger_entries`** |
| `sales` | 5 | Yes | PK `id`, FK `workspace_id`, `customer_id`, `employee_id`, UQ `invoice_no` | **Confirmed live data bug**: 2 of 5 sales (`id=14`, `id=15`) have **0 `sale_items`**; all 5 have `customer_id = null`, **0 `stock_movements`**, **0 `ledger_entries`**. Global `UNIQUE (invoice_no)` + client `onConflict` overwrite risk; lacks `idempotency_key` |
| `sale_items` | 6 | Yes | PK `id`, FK `sale_id` (`CASCADE`), FK `product_id` (`SET NULL`) | Missing `gst_rate`, `tax_amount`, `hsn_code` |
| `held_bills` | 0 | No | PK `id`, FK `workspace_id`, `customer_id`, `employee_id` | Live uses `hold_no`, `cart_json`, `subtotal`; SQLite uses `reference_note`, `cart_data`, `total_amount`. Missing `UNIQUE (workspace_id, hold_no)` |
| `purchases` | 0 | No | PK `id`, FK `workspace_id`, `supplier_id`, `product_id` | **Duplicate table** alongside `purchase_invoices` |
| `purchase_invoices` | 0 | No | PK `id`, FK `workspace_id`, FK `supplier_id`, UQ `invoice_no` | Not in `supabase_realtime` |
| `purchase_invoice_items` | 0 | No | PK `id`, FK `purchase_invoice_id`, FK `product_id` | Never pushed by Flutter sync |
| `purchase_returns` | 0 | No | PK `id`, FK `workspace_id`, `purchase_invoice_id`, `supplier_id`, UQ `return_no` | Push-only in Flutter (no hydrate) |
| `purchase_return_items` | 0 | No | PK `id`, FK `purchase_return_id`, FK `product_id` | Never pushed by Flutter sync |
| `payments` | 0 | No | PK `id`, FK `workspace_id`, FK `account_id` | `party_id` is polymorphic `BIGINT` with no FK; never hydrated by Flutter |
| `party_payment_allocations` | 0 | No | PK `id`, FK `payment_id` | `invoice_id` has no FK |
| `ledger_entries` | 10 | No | PK `id`, FK `workspace_id`, FK `account_id` | **Confirmed live data corruption**: ALL 10 rows have `account_id = null`, `entry_type = 'debit'` for `category = 'payment_in'`, and `reference_id IN (1..5)` (local SQLite IDs that do NOT exist in `sales` `id=11,14,15,16,17`!) |
| `expenses` | 0 | No | PK `id`, FK `workspace_id`, FK `account_id` | Not in `supabase_realtime`; omits `vendor_payee`, `tax_amount`, `reference_no`, `is_cancelled` |
| `projects` | 0 | No | PK `id`, FK `workspace_id`, UQ `code` | Not in `supabase_realtime` |
| `plots` | 0 | Yes | PK `id`, FK `workspace_id`, FK `project_id`, UQ `unique_plot_id` | Missing `facing`, `price_per_sq_ft`, `legal_status` |
| `leads` | 0 | Yes | PK `id`, FK `workspace_id`, FK `assigned_employee_id` | Missing `alternate_phone`, `city`, `district`, `priority`, `interested_plot_size` |
| `site_visits` | 0 | No | PK `id`, FK `workspace_id`, `lead_id`, `project_id`, `plot_id`, `employee_id` | Live column is `visit_date`; SQLite expects `scheduled_date`; no hydrate |
| `lead_activities` | 0 | No | PK `id`, FK `workspace_id`, `lead_id`, `employee_id` | No hydrate in Flutter |
| `crm_follow_ups` | 0 | No | PK `id`, FK `workspace_id`, `lead_id`, `employee_id` | Live column is `due_date`; SQLite expects `scheduled_date`; no hydrate |
| `crm_documents` | 0 | No | PK `id`, FK `workspace_id`, `lead_id` | Live column is `doc_type`; SQLite expects `document_type`; no Storage bucket |
| `quotations` | 0 | Yes | PK `id`, FK `workspace_id`, `customer_id`, `lead_id`, `plot_id`, `employee_id`, UQ `quotation_no` | Flutter pushes `quotations` without `quotation_items` |
| `quotation_items` | 0 | No | PK `id`, FK `quotation_id`, FK `product_id` | Never pushed by Flutter |
| `plot_bookings` | 0 | Yes | PK `id`, FK `workspace_id`, `plot_id`, `customer_id`, `lead_id`, `employee_id`, UQ `booking_no` | Zero Cubit realtime in Flutter |
| `booking_installments` | 0 | No | PK `id`, FK `booking_id` | Not in `supabase_realtime` |
| `delivery_orders` | 0 | Yes | PK `id`, FK `workspace_id`, `sale_id`, `customer_id`, `employee_id`, UQ `delivery_no` | Zero Cubit realtime in Flutter |
| `delivery_order_items` | 0 | No | PK `id`, FK `delivery_order_id`, FK `product_id` | Never pushed by Flutter |
| `payment_transactions` | 0 | Yes | PK `id`, UQ `txnid` | Missing `workspace_id` and `sale_id` FKs; open `anon` read/write policy |

*(Total: **49** `public` base tables on live `cetsckjwkcvrxkibecxj`.)*

### 4.3 Live Production Data Anomalies & Database Design Flaws (Confirmed)
1. **Partial Non-Atomic Sales in Production (`public.sales` & `public.sale_items`)**:
   - 2 of 5 live sales (`id=14` `INV-20261217-0001`, `id=15` `INV-20261219-0001`) exist in `sales` with **`item_count = 0`** in `sale_items`.
   - All 5 live sales have **`stock_movement_count = 0`** and **`ledger_count = 0`**.
2. **Broken Ledger Referential Integrity (`public.ledger_entries`)**:
   - All 10 live `ledger_entries` have `account_id = NULL`, `entry_type = 'debit'` for `category = 'payment_in'`, and `reference_id IN (1, 2, 3, 4, 5)` — stale local SQLite IDs that do not match any row in `public.sales` (`id IN (11, 14, 15, 16, 17)`).
   - Meanwhile, all 3 `public.accounts` (`Cash Counter` = 15000, `Darvi Agri Bank A/C` = 125000, `Darvi Nursery UPI` = 42000) have `0` ledger entries.
3. **Duplicate / Diverged Customer Balance (`public.customers`)**:
   - `customers` has both `balance` and `outstanding_balance`; `id=3` (`Hubli Farmers Association`) already shows `balance = 500` vs `outstanding_balance = 0`.
4. **Incomplete Attendance Records (`public.attendances`)**:
   - All 7 live attendance rows have `check_in IS NULL OR check_out IS NULL`.
5. **Wide-Open RLS & Missing Auth (`auth.users = 0`)**:
   - Every single table in `public` has `rls_enabled = true` (`rls_forced = false`), but **all 49 policies** (`darvi_app_access_*` for `{public}` and `Allow anon read write payment_transactions` for `{anon, authenticated}`) use `qual = true`, `with_check = true`.
   - `auth.users` has **0 rows**, proving Supabase Auth is completely unused in production.
6. **Duplicate & Unconstrained Structures**:
   - Duplicate tables: `purchases` vs `purchase_invoices`; `users` (0 rows) vs `employees` (7 rows).
   - Missing FKs: `employees.shift_id`, `product_batches.supplier_id`, `stock_movements.supplier_id`, `party_payment_allocations.invoice_id`.
   - `101` unindexed foreign keys (`unindexed_foreign_keys` advisor) and `0` `CHECK` constraints across all 49 `public` tables.
   - Hardcoded `.eq('workspace_id', 1)` in `supabase_sync_service.dart` and `supabase_sync_extensions.dart` breaks Workspace 2 (`Vikshha Farmlands`).

---

## 5. Screen-to-Database Mapping & Connectivity Matrix

### 5.1 Phase Two Connectivity Matrix (Actual Code Findings)

| Screen | Operation | Current Data Source | Expected Supabase Table / RPC | Status | Missing Logic |
|---|---|---|---|---|---|
| **Login** | Employee / Admin auth | Local SQLite `employees` / `app_settings` + `HashHelper` | Supabase Auth (`auth.users`) + `employees` | **Disconnected** | No `supabase.auth.signInWithPassword`; hardcoded admin email; admin downgraded to cashier in `loginEmployee` |
| **Shell Alerts** | Load badge & alerts | Raw SQLite via `LiveNotificationService` | `products`, `employee_requests`, `plot_bookings`, `crm_follow_ups`, `attendances` | **Local Only** | Bypasses repositories; queries SQLite directly inside `FutureBuilder` |
| **Dashboard** | KPIs, charts, feeds | SQLite repos + raw `db.customSelect` | SQL Views / RPCs (`get_dashboard_metrics`) | **Local Read Only** | `changePeriod` drops employee scope; reads SQLite directly; wrong booking status `'active'` check |
| **POS Billing** | Create sale & invoice | SQLite + unawaited `pushSale` & `syncProductStocks` | RPC `create_pos_sale` -> `sales`, `sale_items`, `products`, `product_batches`, `stock_movements`, `payments`, `ledger_entries`, `incentive_claims` | **Broken / Non-Atomic** | Invoice number collides across devices (`onConflict: 'invoice_no'` overwrites!); UI succeeds before Supabase write; no offline block |
| **POS Hold Bill** | Park / resume bill | SQLite `held_bills` + `pushHeldBill` | `held_bills` (UUID/server hold_no) | **Broken** | `HOLD-$id` collides across devices; column mismatch (`cart_data` vs `cart_json`) |
| **PayU QR Dialog** | Collect UPI QR payment | Edge functions + `payment_transactions` + `'Simulate Paid'` | `payu-create-qr`, `payu-verify-payment`, `payment_transactions` | **Incomplete / Unsafe** | Edge functions/table absent from repo; **`'Simulate Paid'` button bypasses real payment!** |
| **Invoice Detail** | Return items | SQLite `LocalSalesRepository.returnItems` | RPC `process_sale_return` -> `sales`, `sale_items`, `stock_movements`, `payments`, `ledger_entries`, `incentive_claims` | **Not Synced** | **Returns NEVER push to Supabase**; employee check is client-side only |
| **Invoice Delete** | Delete invoice (`Settings` Tab 6) | SQLite + `deleteSaleRemote` | Restricted RPC `void_sale_with_audit` (soft-void / reversal) | **Dangerous** | Physically destroys financial history (`DELETE` instead of immutable reversal/credit note) |
| **Products** | CRUD, stock ops, image upload | SQLite + `pushProduct` / Storage `product-images` | `products`, `categories`, `product_batches`, `stock_movements`, Storage | **Partial / Non-Atomic** | UI calls `SupabaseSyncService` directly; falls back to local file path if upload fails; un-translated IDs |
| **Inventory** | Batches, movements, write-offs | SQLite `LocalProductRepository` | RPC `adjust_stock` / `inward_stock` -> `stock_movements`, `product_batches`, `products` | **Partial / Buggy** | Filter checks `'adjustment'` vs `'adjust'`; batch vs product qty desync risk |
| **Purchases** | Bills, items, payments, returns | SQLite + partial `pushPurchaseInvoice` | RPC `create_purchase_bill`, `record_purchase_payment`, `create_purchase_return`, `cancel_purchase_bill` | **Critically Incomplete** | **`purchase_invoice_items`, supplier payments, invoice edits, invoice cancellations NEVER sync**; hardcoded accounts `[1,2,3]` |
| **Parties** | Customers/Suppliers, receipts, payouts | SQLite + partial `pushCustomer`/`pushSupplier` | `customers`, `suppliers`, RPC `record_party_payment` | **Critically Incomplete** | **Collections, payouts, deletes NEVER sync**; partial fields synced; `outstanding_balance` vs `balance` mismatch |
| **Financials** | Accounts, cashbook, expenses, P&L | SQLite `LocalAccountRepository`, `LocalExpenseRepository`, `LocalLedgerRepository` | `accounts`, `expenses`, RPC `post_transfer`, `post_expense`, `post_payment` | **Broken / Unbalanced** | **`recordMoneyReceived`, `recordMoneyPaid`, `updateExpense`, `cancelExpense` NEVER sync**; non-account ledger rows skipped |
| **Employees** | Directory, PINs, Roles, Holidays | SQLite + Cubit `unawaited(pushEmployee)` | `employees`, `holidays`, Edge Function/RPC for auth user provisioning | **Split / Insecure** | Sync logic split between Cubit & Repo; plaintext `login_pin` synced; `deleteEmployee` queries non-existent column locally |
| **Attendance** | Clock in/out, employee calendar | SQLite `attendances` + **raw `customSelect` in widget** | `attendances`, `shifts`, `leave_requests` | **Bypassed / Insecure** | Calendar reads SQLite directly; RLS disabled on `attendances` & `leave_requests` in SQL migration |
| **Requests & Payouts** | Bill approvals, own payouts | SQLite `employee_requests`, `payroll_records`, `incentive_claims` | `employee_requests`, `payroll_records`, `incentive_claims`, RPC `approve_employee_request` | **Insecure / No RT** | `EmployeePayoutsPage` spoofs `callerRole: UserRole.admin`; no realtime updates on Request pages; concurrent approval race |
| **Plots & CRM** | Projects, plots, leads, visits, follow-ups | SQLite + partial `push*` | `projects`, `plots`, `leads`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`, Storage | **Disconnected Sub-tables** | Follow-up updates, site visit status, doc deletes, lead conversion NEVER sync; column mismatches; zero Cubit realtime |
| **Quotations** | Create, PDF, Convert to Sale | SQLite + partial `pushQuotation` | `quotations`, `quotation_items`, RPC `convert_quotation_to_sale` | **Broken** | **`quotation_items` NEVER pushed; `convertQuotationToSale` NEVER syncs**; zero Cubit realtime |
| **Bookings** | Reserve/book, pay EMI, cancel | SQLite + partial `pushPlotBooking` | `plot_bookings`, `booking_installments`, RPC `book_plot` / `pay_installment` / `cancel_booking` | **Partial / No RT** | Expiring reservations, agreement status, commission claims NEVER sync; zero Cubit realtime |
| **Deliveries** | Dispatch, tracking, mark delivered | SQLite + partial `pushDeliveryOrder` | `delivery_orders`, `delivery_order_items` | **Incomplete / No RT** | Items, tracking, shipping charges, dispatch date, proof of delivery omitted remotely; zero Cubit realtime |
| **Reports** | Analytics, GST, Trial Balance, HR | SQLite `LocalReportsRepository` + **raw `customSelect` in BilledInvoices** | Postgres Views / RPCs (`report_gst`, `report_pnl`, `report_hr`) | **Inaccurate / Local** | **HR attendance hardcoded `94.5%`**; Trial Balance uses stale `accounts.currentBalance`; ignores cancelled flags |
| **Settings** | Profile, logo, backups, RBAC, users | SQLite + local JSON files + local image files | `workspaces`, `app_settings`, `role_permissions`, Storage `business-logos` | **Violates Architecture** | JSON backup/restore is prohibited local storage; logo saved as local path; RBAC matrix is read-only |

### 5.2 Detailed Screen-by-Screen Database Relationship Map

For every screen below: **A. Identification**, **B. Reads**, **C. Writes**, **D. Synchronization**, **E. Integrity**, **F. UI Behavior**.

#### 1. Login Screen (`LoginPage`)
- **A**: `lib/features/auth/presentation/pages/login_page.dart` | Route: `/login` | Module: Auth | Permitted: Public.
- **B (Target)**: Query only public workspace branding if needed; post-auth fetch current employee profile (`employees` where `auth_user_id = auth.uid()`). Never fetch full employee list or PINs unauthenticated.
- **C (Target)**: `supabase.auth.signInWithPassword(...)` or Edge Function PIN exchange issuing Supabase JWT, followed by audit insert into `user_activity_logs`.
- **D**: Check existing `supabase.auth.currentSession` on startup; listen to `onAuthStateChange` to sign out across tabs/tokens.
- **E**: Rate-limit failed logins server-side; enforce `is_active = true` in RLS + Auth claims; remove hardcoded `'darvigroup@gmail.com'`.
- **F**: Loading spinner on Sign In, clear credential/network error banner, offline disabled state ("Connect to internet to sign in").

#### 2. Home Dashboard (`HomeDashboardPage`)
- **A**: `lib/features/dashboard/presentation/pages/home_dashboard_page.dart` + `dashboard_cubit.dart` | Route: `/home` | Module: Dashboard | Permitted: All authenticated (scoped by role).
- **B (Target)**: RPC `get_dashboard_summary(p_workspace_id, p_days, p_employee_id)` returning KPIs (`today_sales`, `month_sales`, `avg_bill`, `today_collections`, `receivables`, `payables`, `monthly_expenses`, `low_stock_count`, `inventory_valuation`, revenue time series, top products, recent sales, recent bookings (`status IN ('booked','confirmed')`), low-stock list, pending follow-ups). Remove raw `db.customSelect` (`dashboard_cubit.dart:80`).
- **C**: Read-only (quick-action navigation only).
- **D**: Fetch on mount, pull-to-refresh, preserve `isAdmin` / `employeeId` inside `changePeriod()`, subscribe selectively to `sales`, `products`, `plot_bookings`, `crm_follow_ups` (with scoped filter for non-admin).
- **E**: Admins view workspace aggregates; Employees see only their own sales & assigned follow-ups enforced by Postgres RLS & RPC.
- **F**: Skeleton loaders on initial fetch, retry card on network failure, non-blocking offline banner.

#### 3. POS Billing Workspace, Review & Preview (`PosPage`, `PosWorkspaceView`, `PosCheckoutReviewView`, `PosInvoicePreviewView`, `PayuQrPaymentDialog`, `PosHeldBillsDialog`, `PosBatchSelectorDialog`)
- **A**: `lib/features/pos/presentation/...` | Route: `/pos` | Module: POS | Permitted: `PermissionMatrix` `pos.create` (Admin, Cashier, Manager).
- **B (Target)**: `products` (active, joined `categories`), `product_batches` (`qty_remaining > 0`), `customers`, `accounts` (active), `held_bills`, `workspaces` & `app_settings` (for GST/terms/prefix).
- **C (Target)**:
  - **Hold Bill**: RPC `upsert_held_bill` generating unique server `hold_no` (`HOLD-YYYYMMDD-NNNN`) & storing `cart_json`.
  - **Delete Held Bill**: `DELETE FROM held_bills WHERE id = ?`.
  - **Quick Add Customer**: `INSERT INTO customers` awaiting DB row response (`id`) before continuing checkout.
  - **PayU QR / Checkout**: Create `payment_transactions` via Edge Function; **remove `'Simulate Paid'` bypass in release builds** (`payu_payment_service.dart` / `payu_qr_payment_dialog.dart`); verify payment server-side via webhook/verification Edge Function before checkout.
  - **Confirm Sale / Checkout**: Single atomic PostgreSQL RPC `create_pos_sale(p_idempotency_key, p_workspace_id, p_customer_id, p_items, p_payments, p_discount, ...)` executing invoice numbering (Postgres `SEQUENCE` / locked counter), `sales` insert, `sale_items` insert, FEFO `product_batches` deduction & `products.stock_qty` check/decrement, `stock_movements` insert, `payments` insert, balanced double-entry `ledger_entries` insert, `customers.balance` update (if credit), `accounts.current_balance` update, `incentive_claims` calculation, and optional `held_bills` cleanup in ONE transaction.
  - **Employee Approval Flow**: `INSERT INTO employee_requests` awaiting confirmation.
- **D**: Realtime subscriptions on `products`, `product_batches`, `customers`, `held_bills`; cancel subscriptions in `PosCubit.close()`.
- **E**: Client-generated UUID `idempotency_key` per cart checkout attempt to prevent double billing on retry; validate `qty <= stock_qty` unless `allow_negative_stock = true`; enforce actual dynamic GST rates per item instead of hardcoded `CGST (9%)`/`SGST (9%)` UI strings (`pos_checkout_review_view.dart`).
- **F**: Full blocking spinner during RPC commit; **never advance to `PosInvoicePreviewView` until Postgres RPC returns confirmed invoice row**; explicit offline block modal ("Cannot complete sale offline — check connection and retry").

#### 4. Products & Inventory (`ProductsPage`, `InventoryOperationsPage`, `BulkInventoryDialog`)
- **A**: `lib/features/products/presentation/...` | Routes: `/products`, `/inventory` | Module: Catalog & Inventory | Permitted: Admin (full CRUD), Cashier/Staff (read/barcode scan based on RLS/Matrix).
- **B (Target)**: `products` + `categories`, `product_batches` (expiring/active), `stock_movements` (joined `products`, `suppliers`, `employees`).
- **C (Target)**:
  - Upload Product Image via repository/service to Supabase Storage bucket `product-images` (RLS authenticated upload); store **only HTTPS URL** in `products.image_path` (abort or leave empty if offline—never save device path `file://...` remotely!).
  - Create/Update/Archive/Delete Product (`products` table; soft-archive when referenced by `sale_items`/`purchase_invoice_items`).
  - Category CRUD (`categories`).
  - Stock Inward / Physical Adjustment / Damage Write-Off / Bulk Inward / CSV Import: Atomic Postgres RPC `record_stock_operation(...)` inserting `product_batches` + `stock_movements` and recalculating/locking `products.stock_qty` in one transaction. Fix `'adjustment'` vs `'adjust'` filter mismatch (`inventory_operations_page.dart:737`).
- **D**: Realtime on `products`, `categories`, `product_batches`, `stock_movements`.
- **E**: Unique SKU per workspace constraint (`UNIQUE (workspace_id, sku)`); role check on stock mutation & delete in RLS.
- **F**: Progress indicator on Storage image upload & bulk CSV import; rollback/report per-row validation errors from RPC.

#### 5. Purchases (`PurchasesPage`)
- **A**: `lib/features/purchases/presentation/pages/purchases_page.dart`, `purchases_cubit.dart` | Route: `/purchases` | Module: Procurement | Permitted: Admin, Manager.
- **B (Target)**: `purchase_invoices` (joined `suppliers`), `purchase_invoice_items`, `product_batches`, `purchase_returns` + `purchase_return_items`, `payments`, `ledger_entries`, `accounts` (dynamically from DB—remove hardcoded `[1, 2, 3]` in `purchases_page.dart:1104, 1261, 1898`), `suppliers`, `products`. Deprecate duplicate `purchases` table.
- **C (Target)**:
  - Inline Register Supplier (`INSERT INTO suppliers`).
  - Create Purchase Bill: Atomic RPC `create_purchase_invoice(...)` writing `purchase_invoices`, `purchase_invoice_items`, `product_batches`, `stock_movements`, `products.stock_qty`, `suppliers.balance`, optional immediate `payments`, `accounts.current_balance`, and double-entry `ledger_entries`.
  - Record Supplier Payment: Atomic RPC `record_supplier_payment(...)` writing `payments`, `party_payment_allocations`, `purchase_invoices.paid_amount/status`, `suppliers.balance`, `accounts.current_balance`, and `ledger_entries`.
  - Purchase Return (Debit Note): Atomic RPC `create_purchase_return(...)` writing `purchase_returns`, `purchase_return_items`, deducting `product_batches`/`products.stock_qty`, logging `stock_movements`, and crediting supplier/account ledger.
  - Edit / Cancel Purchase Invoice: RPC `cancel_purchase_invoice(...)` preserving original record (`is_cancelled = true`) and reversing stock/batches/payables atomically.
- **D**: Pull-to-refresh + Realtime on `purchase_invoices`, `purchase_returns`, `suppliers`, `accounts`.
- **E**: Unique supplier invoice number check per `(workspace_id, supplier_id, invoice_number)`; prevent cancelling invoice if stock already sold or payments > 0 without reversal.
- **F**: Disable submit button while RPC in-flight; explicit failure snackbar keeping modal open so user doesn't lose multi-line bill input.

#### 6. Parties (`PartiesPage`)
- **A**: `lib/features/parties/presentation/pages/parties_page.dart`, `parties_cubit.dart` | Route: `/parties` | Module: Customers & Suppliers | Permitted: Admin, Cashier/Staff (customer add/view; admin delete/adjust).
- **B (Target)**: `customers`, `suppliers`, RPC/Query `get_party_profile(party_type, party_id)` returning sales/purchases, `payments`, `purchase_returns`, `ledger_entries`.
- **C (Target)**:
  - Upsert Customer / Supplier (sync ALL fields including `code`, `gstin`, `email`, `credit_limit`, `credit_period_days`, `opening_balance`, `is_active`, fixing `outstanding_balance` vs `balance` naming).
  - Collect Customer Receivable / Disburse Supplier Payable: Atomic RPC `record_party_payment(...)` updating `payments`, `party_payment_allocations`, `accounts.current_balance`, party balance, and `ledger_entries`.
  - Adjust Opening Balance: RPC inserting audit `ledger_entries` adjustment + updating party `opening_balance`/`balance`.
  - Deactivate / Delete Party: RPC checking FK dependencies (`sales`/`purchase_invoices`/`plot_bookings`), soft-deactivating if referenced or deleting cleanly if unused.
- **D**: Realtime on `customers`, `suppliers`, `payments`, `ledger_entries`.
- **E**: Phone uniqueness / duplicate warning, non-negative credit limits, RLS scoping for employee vs admin.
- **F**: Skeleton loaders, confirmation before deactivate, retain dialog on error.

#### 7. Financials & Accounts (`FinancialsPage`)
- **A**: `lib/features/financials/presentation/pages/financials_page.dart`, `financials_cubit.dart` | Route: `/financials` | Module: Accounting | Permitted: Admin, Manager.
- **B (Target)**: `accounts`, Cashbook view/RPC from `payments` + `ledger_entries`, `expenses`, `ledger_entries` (all double-entry lines), SQL Views for Trial Balance & P&L.
- **C (Target)**:
  - Create / Edit / Deactivate Account (`accounts`; block deactivation via DB check if `current_balance != 0`).
  - Record Money Received / Money Paid / Inter-Account Transfer: Atomic RPC `post_account_transaction(...)` writing `payments`, balanced Dr/Cr `ledger_entries` pair, and updating `accounts.current_balance`.
  - Add / Edit / Cancel Expense: Atomic RPC `record_expense(...)` & `cancel_expense(...)` writing `expenses`, `payments`, balanced `ledger_entries` (and reversing entries on cancel—never deleting).
  - Fix dropdown state bug in `_openExpenseDialog`, `_openMoneyReceivedDialog`, `_openMoneyPaidDialog` where dialogs lack `StatefulBuilder` (`financials_page.dart:1175-1760`).
- **D**: Realtime on `accounts`, `expenses`, `payments`, `ledger_entries`.
- **E**: DB `CHECK` / trigger enforcing `SUM(debit) = SUM(credit)` per `transaction_group_id` on `ledger_entries`.
- **F**: Disable actions offline; show trial balance delta alert directly from DB view.

#### 8. Employees, Attendance & Payroll (`EmployeesPage`, `EmployeeAttendanceCalendarView`)
- **A**: `lib/features/employees/presentation/pages/employees_page.dart`, `employee_attendance_calendar_view.dart`, `employees_cubit.dart` | Routes: `/employees` (Admin), `/attendance` (Employee) | Module: HR & Payroll | Permitted: Admin (all), Employee (own calendar & own leave requests).
- **B (Target)**:
  - Admin: `employees` (joined `shifts`), `attendances`, `leave_requests`, `holidays`, `payroll_records`, `sales_targets`, `incentive_rules`, `incentive_claims`, `employee_audit_logs`.
  - Employee (`/attendance`): `attendances`, `holidays`, `leave_requests` filtered server-side by RLS (`employee_id = current_employee_id()`), eliminating raw `db.customSelect` in `employee_attendance_calendar_view.dart:80`.
- **C (Target)**:
  - Provision / Edit / Deactivate / Delete Employee + Role/PIN reset: Edge Function `admin-manage-employee` (provisions/updates Supabase `auth.users`, syncs `employees` row, hashes/updates credentials securely, assigns role in `app_metadata` or `employees.role`).
  - Record / Correct Attendance: RPC checking shift, `check_out >= check_in`, inserting `employee_audit_logs` on correction.
  - Shifts & Holidays CRUD (`shifts`, `holidays`).
  - Request / Approve / Reject Leave (`leave_requests` + RPC updating attendance if approved).
  - Generate / Disburse Payroll & Incentive Claims: Atomic RPC deducting `accounts.current_balance`, creating `payments` & `ledger_entries`, marking `payroll_records`/`incentive_claims` `'paid'` with `paid_date`.
- **D**: Realtime on `employees`, `attendances`, `leave_requests`, `payroll_records`, `incentive_claims`, `incentive_rules`.
- **E**: Eliminate client-visible `login_pin` columns; unique `(workspace_id, employee_id, attendance_date)` on `attendances`; unique `(workspace_id, employee_id, year, month)` on `payroll_records`.
- **F**: Employee calendar shows sync indicator and error retry; admin dialogs block duplicate payroll run for same period.

#### 9. Admin & Employee Requests (`AdminRequestsPage`, `EmployeeRequestsPage`, `EmployeePayoutsPage`)
- **A**: `lib/features/requests/presentation/pages/*` | Routes: Admin requests / Employee requests / `/employee-payouts` | Module: Approvals & Payouts.
- **B (Target)**:
  - `AdminRequestsPage`: `employee_requests` (all pending/processed in workspace via RLS).
  - `EmployeeRequestsPage`: `employee_requests` where `employee_id = current_employee_id()` (not `displayName` string matching!). Also `sales`/`sale_items` & store UPI `accounts` for approved printing/QR.
  - `EmployeePayoutsPage`: `payroll_records`, `incentive_claims`, `incentive_rules`, and RPC `get_my_incentive_summary()` — **MUST remove `callerRole: UserRole.admin` hack (`employee_payouts_page.dart:63`)** and rely on RLS `employee_id = current_employee_id()`.
- **C (Target)**:
  - `approveRequest`: Atomic Postgres RPC `approve_employee_request(p_request_id, p_admin_note)` using `SELECT ... FOR UPDATE` on `employee_requests` (`WHERE status = 'pending'`) so two admins cannot approve the same bill/quotation twice, atomically creating the final `sale`/`quotation` and updating stock/ledger.
  - `rejectRequest`: `UPDATE employee_requests SET status = 'rejected', admin_note = ..., reviewed_by = auth.uid(), reviewed_at = now() WHERE id = ... AND status = 'pending'`.
- **D**: Add Realtime subscriptions on `employee_requests`, `payroll_records`, `incentive_claims` to both `AdminRequestsPage` and `EmployeeRequestsPage`.
- **E**: RLS ensures employees only create/read their own `employee_requests` and cannot update `status` to `'approved'`.
- **F**: Concurrency conflict message if another admin already approved/rejected the request.

#### 10. Plots & Projects (`PlotsPage`, `PlotDetailSheet`, `PlotEditorDialog`, `ProjectEditorDialog`)
- **A**: `lib/features/plots/presentation/...` | Route: `/plots` | Module: Vikshha Farmland | Permitted: `plots`.
- **B (Target)**: `projects`, `plots`, plot history from `plot_bookings` + `site_visits`.
- **C (Target)**: Upsert `projects` (all columns including `amenities`, `legal_status`, `gps_coordinates`), upsert `plots` (all columns including `facing`, `price_per_sq_ft`, `image_path`, `document_path` uploaded to Storage), update plot status (`available`/`reserved`/`booked`/`sold` — guard against overwriting active booking!), delete unused plot.
- **D**: Add `SupabaseSyncService.onTableChanged` subscription to `PlotCubit` (`projects`, `plots`, `plot_bookings`).
- **E**: Unique `(workspace_id, code)` on `projects`; unique `(workspace_id, unique_plot_id)` on `plots`.
- **F**: Offline lock & error banner; fix `PlotEditorDialog` hardcoding `_facing = 'East'` instead of `widget.plot?.facing`.

#### 11. CRM Leads, Site Visits & Follow-ups (`CrmPage`, `LeadDetailSheet`, `LeadEditorDialog`, `SiteVisitDialog`)
- **A**: `lib/features/crm/presentation/...` | Route: `/crm` | Module: Vikshha CRM | Permitted: `crm`.
- **B (Target)**: `leads`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`, `projects`, `employees` (filtered by RLS for assigned employee vs Admin/Manager).
- **C (Target)**: Upsert `leads` (`duplicate phone` check via Postgres query), delete `leads`, update stage, log `lead_activities`, schedule/update `site_visits`, create/complete `crm_follow_ups`, upload files to Storage `crm-documents` + insert/delete `crm_documents`, atomic RPC `convert_lead_to_customer(p_lead_id)` creating `customers` row + setting `leads.stage = 'converted'` + logging `lead_activities`.
- **D**: Add `SupabaseSyncService.onTableChanged` subscription to `CrmCubit` (`leads`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`).
- **E**: Fix column mismatches (`scheduled_date` vs `visit_date`/`due_date`, `document_type` vs `doc_type`).
- **F**: Fix `LeadEditorDialog` failing to populate `alternatePhone`, `address`, `city`, `district`, `priority`, `interestedPlotSize` when editing an existing lead (`lead_editor_dialog.dart:76-95`).

#### 12. Quotations (`QuotationsPage`, `QuotationDetailSheet`, `QuotationEditorDialog`)
- **A**: `lib/features/quotations/presentation/...` | Route: `/quotations` | Module: Sales & Proposals | Permitted: `quotations`.
- **B (Target)**: `quotations`, `quotation_items`, `customers`, `leads`, `products`, `plots`, `accounts`.
- **C (Target)**: Atomic RPC `create_quotation(...)` inserting `quotations` + all `quotation_items`; status update; atomic RPC `convert_quotation_to_sale(p_quotation_id, p_account_id, p_payment_mode)` checking `status != 'converted'`, creating `sales`, `sale_items`, deducting inventory/updating plot status, inserting `payments` & `ledger_entries`, and setting `quotations.status = 'converted'`.
- **D**: Add Realtime subscription to `QuotationCubit` (`quotations`, `quotation_items`).
- **E**: Prevent double conversion (`WHERE status <> 'converted'`); unique `(workspace_id, quotation_number)`.
- **F**: PDF generation pulls live business profile from Supabase `workspaces`; clear conversion error feedback.

#### 13. Plot Bookings (`BookingsPage`, `BookingDetailSheet`, `BookingEditorDialog`)
- **A**: `lib/features/bookings/presentation/...` | Route: `/bookings` | Module: Farmland Bookings | Permitted: `bookings`.
- **B (Target)**: `plot_bookings`, `booking_installments`, `plots`, `customers`, `leads`, `accounts`.
- **C (Target)**: Atomic RPCs: `reserve_plot(...)`, `create_plot_booking(...)` (updates `plots.status`, inserts `plot_bookings`, `booking_installments`, `payments`, `ledger_entries`, `accounts.current_balance`), `pay_booking_installment(...)`, `cancel_plot_booking(...)` (frees plot, logs cancellation & refund payment/ledger), `release_expired_reservations()`, `claim_booking_commission(...)` (writes `incentive_claims`). Also `update_agreement_status`.
- **D**: Add Realtime subscription to `BookingCubit` (`plot_bookings`, `booking_installments`, `plots`).
- **E**: Server-side lock on `plots` row during reserve/book so two buyers cannot book the same plot simultaneously.
- **F**: Display authoritative balance due including paid installments (note: current `BookingsPage:328` subtracts only `bookingAmount`, ignoring paid installments!).

#### 14. Shipping & Deliveries (`DeliveriesPage`, `DeliveryDetailSheet`, `DeliveryEditorDialog`)
- **A**: `lib/features/deliveries/presentation/...` | Route: `/deliveries` | Module: Logistics | Permitted: `deliveries`.
- **B (Target)**: `delivery_orders`, `delivery_order_items` (joined `products`), `sales`, `customers`, `products`.
- **C (Target)**: Atomic RPC `create_delivery_order(...)` inserting header + items; `UPDATE delivery_orders` for status transitions (`pending` -> `packed` -> `dispatched` -> `in_transit` -> `delivered` / `failed`), `delivered_date`, `proof_of_delivery` (or uploaded image URL).
- **D**: Add Realtime subscription to `DeliveryCubit` (`delivery_orders`, `delivery_order_items`).
- **E**: Validate `sale_id` and `customer_id` FKs; restrict status mutations via RLS.
- **F**: Show product names in `DeliveryDetailSheet` (currently shows `'Product #${itm.productId}'`, `delivery_detail_sheet.dart:241`).

#### 15. Reports, Billed Invoices Analytics & Invoice Detail (`ReportsPage`, `BilledInvoicesAnalyticsPage`, `InvoiceDetailPage`)
- **A**: `lib/features/reports/...`, `lib/features/invoices/...` | Routes: `/reports`, `/billed-invoices`, `/reports/invoice/:id` | Permitted: `reports` (`Admin`/`Manager`), `pos` (own bills).
- **B (Target)**: Replace local aggregation & raw `customSelect` (`billed_invoices_analytics_page.dart:253-273`) with PostgreSQL Views / RPCs (`get_comprehensive_report`, `get_gst_register`, `get_trial_balance`, `get_hr_report_summary`, `get_billed_invoices`). Enforce employee isolation in PostgreSQL RLS instead of Dart `allowedEmployeeId`.
- **C (Target)**: `InvoiceDetailPage` Return Items -> atomic RPC `create_sale_return(...)` persisting return invoice, restocking `products`/`product_batches`, reversing `incentive_claims`, posting refund `payments` & `ledger_entries`.
- **D**: Remove duplicate `subscribeToTable('sales')` in `BilledInvoicesAnalyticsPage:115`; fetch authoritative DB state on global `sales`/`sale_items` change.
- **E**: Compute HR attendance percentage from actual `attendances` rows (eliminate hardcoded `94.5%`!); compute Trial Balance from `ledger_entries`, exclude `is_cancelled = true` & `status = 'cancelled'`.
- **F**: Loading/empty/error states with CSV/PDF export from fetched Supabase report models.

#### 16. Settings (`SettingsPage`)
- **A**: `lib/features/settings/presentation/pages/settings_page.dart`, `settings_cubit.dart` | Route: `/settings` | Module: Settings & Security | Permitted: Admin (all 7 tabs), Employee (PIN reset + Printer tabs).
- **B (Target)**: `workspaces`, `app_settings` (excluding secrets!), `employees`, `role_permissions`, `user_activity_logs`, `sales` (for admin invoice void/management).
- **C (Target)**:
  - Upload business logo to Supabase Storage `business-logos` bucket, save HTTPS URL to `workspaces.logo_path`.
  - Update `workspaces` & `app_settings` awaiting DB confirmation.
  - Edit `role_permissions` interactively via `pushRolePermission` / RPC (making RBAC matrix functional instead of read-only).
  - Replace local SQLite Backup & Restore (`_BackupAndRestoreSection`) with Server-Side JSON/CSV Data Export & Cloud Snapshot Audit (no local restore overwriting DB).
  - Replace destructive `deleteInvoiceCompletely` (`_InvoiceManagementSection`) with auditable `void_sale_with_audit` RPC (or super-admin gated soft-void).
  - Employee & Admin PIN/Password reset via Supabase Auth `updateUser` / Edge Function.
- **D**: Add Realtime listener to `SettingsCubit` for `workspaces`, `app_settings`, `role_permissions`, `employees`.
- **E**: Never download `admin_password`, `cashier_pin`, or `login_pin` to clients.
- **F**: Printer tab (`SSEZNIK2POS` Bluetooth/Clenter) retains device-local printer pairing preference only (permitted session/device preference).

---

## 6. Local Storage Violations (Mandatory Removal)

Per architecture requirements, **SQLite, Drift, Hive, Isar, ObjectBox, SharedPreferences for business persistence, and local JSON persistence for business records are PROHIBITED**. Every permanent record must live in Supabase.

| # | File Path | Line(s) | Storage Mechanism Used | Why It Is Incorrect | Required Supabase Replacement |
|---|---|---|---|---|---|
| 1 | `pubspec.yaml` | `20-23, 52` | `drift`, `sqlite3_flutter_libs`, `drift_dev` | Bundles an entire local relational SQLite DB as primary source of truth | Remove Drift/SQLite business dependencies (or keep strictly unused after full cutover) |
| 2 | `lib/data/local/db/app_database.dart` | `1-1741` (incl. `11-665`, `888-1702`, `_openConnection`) | SQLite `mini_pos_inventory.sqlite` (34 Drift tables + 14 custom tables + local sqlite auto-backup files) | Stores all ERP sales, inventory, accounts, HR, payroll, CRM, plots, bookings, and credentials locally on device | Replace every table read/write with PostgreSQL tables, views, and RPCs via `supabase_flutter` |
| 3 | `lib/app/app.dart` | `59-72, 114-140` | Deletes `mini_pos_inventory.sqlite` & WAL/SHM files | Local DB corruption repair wipes device business data | Remove local DB bootstrap/repair; rely on authenticated Supabase session + API health check |
| 4 | `lib/app/app_dependencies.dart` | `1-260` | Instantiates `AppDatabase`, runs `SeedData`, wires 17 `Local*Repository` classes | Binds entire app to SQLite and only hydrates remote as best-effort background task (`8s` timeout, errors ignored) | Inject `Supabase*Repository` implementations directly backed by `Supabase.instance.client` |
| 5 | `lib/data/local/seed/seed_data.dart` | `1-521` | Seeds workspaces, accounts, shifts, admin user, categories, 20 products, holidays locally | Creates diverging local IDs (`id=1..N`) and hardcoded default admin credentials on every fresh device | Perform workspace onboarding/seeding idempotently once on Supabase server via SQL seed/Edge Function |
| 6 | `lib/data/repositories/local_*.dart` (all 17 files) | Full files | Drift queries & SQLite transactions across Sales, Products, Purchases, Parties, Accounts, Expenses, Ledger, Employees, Requests, Plots, CRM, Quotations, Bookings, Deliveries, Reports, Settings, Auth | Local DB is authoritative; sync to Supabase is secondary, incomplete, unawaited, and ignores failures | Rewrite as `SupabaseSalesRepository`, `SupabaseProductRepository`, etc. calling PostgREST / Postgres RPCs and awaiting server commit |
| 7 | `lib/core/services/live_notification_service.dart` | `14-212` | Queries `AppDatabase` directly (`products`, `employee_requests`, `plot_bookings`, `crm_follow_ups`, `attendances`) | Bypasses repositories and reads stale local SQLite for alerts | Query Supabase RPC/View `get_live_notifications` |
| 8 | `lib/features/dashboard/presentation/cubit/dashboard_cubit.dart` | `44, 80-95` | Raw `AppDatabase.customSelect` on `payments` & `sale_items` | Embeds local SQLite SQLite timestamps/queries inside presentation Cubit | Replace with `ReportsRepository` -> Supabase RPC `get_dashboard_summary` |
| 9 | `lib/features/employees/presentation/widgets/employee_attendance_calendar_view.dart` | `80-84` | Raw `deps.database.customSelect` on local `attendances` | Direct UI SQLite access; bypasses repository and backend RLS | Fetch from `EmployeeRepository` -> Supabase `attendances` filtered by `auth.uid()` / employee |
| 10 | `lib/features/reports/presentation/pages/billed_invoices_analytics_page.dart` | `227, 253-273` | Raw `db.customSelect` on `sales`, `sale_items`, `incentive_claims` | Bypasses repositories and reads local SQLite even after receiving Supabase Realtime event | Fetch via `ReportsRepository` -> Supabase View/RPC `get_billed_invoices` |
| 11 | `lib/data/repositories/local_settings_repository.dart` & `settings_cubit.dart` & `settings_page.dart` | `local_settings_repository.dart` backup methods; `settings_cubit.dart:330-396`; `settings_page.dart:907-1098` | Local JSON backup files in `darvi_backups/*.json` + SQLite `backup_records` table + full DB restore from JSON | Stores complete business dataset in unencrypted local JSON files and overwrites DB locally | Remove local JSON backup/restore of DB; replace with read-only server CSV/PDF financial exports (`FileExportService` share-only) and Postgres automated PITR backups |
| 12 | `lib/features/products/presentation/pages/products_page.dart` | `1570-1587` | Copies product photo to `getApplicationDocumentsDirectory()/product_images/...` and stores device path | Local file path breaks on other devices/admins when synced to Postgres | Require Supabase Storage upload (`product-images` bucket) and persist only HTTPS URL (fail/warn if offline) |
| 13 | `lib/features/settings/presentation/pages/settings_page.dart` | `250-262` | Copies business logo to `darvi_custom_logo.png` in app documents directory and saves local path | Other devices cannot load the custom logo (`File(logoPath).existsSync()` fails cross-device) | Upload logo to Supabase Storage (`business-logos` bucket) and persist HTTPS URL in `workspaces.logo_path` |
| 14 | `lib/core/services/supabase_sync_service.dart` & `supabase_sync_extensions.dart` | `1-1988`, `1-1178` | Two-way local SQLite <-> Supabase sync bridge | Exists only because business data is persisted in SQLite; introduces ID translation bugs, conflicts, and silent failures | Retire local sync bridge once repositories talk directly to Supabase + Realtime stream/invalidate controllers |

*(Note: `ThermalPrinterService` Clenter IP/Bluetooth address pairing in runtime memory and `AppSettings` active UI language are permitted device/session preferences. `FileExportService` & `WhatsAppShareService` generating temporary PDF/CSV files solely for OS share/print dialogs are permitted transient exports as long as they are not treated as business record persistence.)*

---

## 7. Missing Database Operations

Confirmed missing CRUD, RPC, and relationship operations across the Flutter-to-Supabase boundary:

1. **Missing Atomic RPCs (Transaction Integrity)**:
   - `create_pos_sale` (Checkout: invoice sequence + `sales` + `sale_items` + FEFO `product_batches` + `products` + `stock_movements` + `payments` + `ledger_entries` + `customers.balance` + `accounts.current_balance` + `incentive_claims`).
   - `process_sale_return` (`LocalSalesRepository.returnItems` never pushes return sales, return items, restock movements, refunds, or reversed incentive claims).
   - `approve_employee_request` (Concurrency-safe approval with `FOR UPDATE`).
   - `record_stock_operation` (Atomic product batch + stock movement + `products.stock_qty`).
   - `create_purchase_invoice`, `record_purchase_payment`, `create_purchase_return`, `edit_purchase_invoice`, `cancel_purchase_invoice` (Currently `purchase_invoice_items`, supplier payments, edits, and cancellations **never sync to Supabase**!).
   - `record_party_payment` (Customer collections & supplier disbursements in `LocalPartyRepository` **never sync**).
   - `post_account_transaction` & `cancel_expense` (`LocalAccountRepository.recordPayment`, `recordMoneyReceived`, `recordMoneyPaid`, and `LocalExpenseRepository.updateExpense` / `cancelExpense` **never sync**).
   - `convert_quotation_to_sale` (**Never syncs** converted status, created sale, items, payments, or stock deduction).
   - `create_plot_booking`, `pay_booking_installment`, `cancel_plot_booking`, `release_expired_reservations`, `claim_booking_commission` (Expired releases, agreement status, and commission claims **never sync**).
   - `convert_lead_to_customer` (**Never syncs** customer creation + lead stage `'converted'`).
2. **Missing Push / Upsert Operations**:
   - `quotation_items`: `LocalQuotationRepository.createQuotation` calls `pushQuotation` without `items` (`local_quotation_repository.dart`, `supabase_sync_extensions.dart:675`).
   - `delivery_order_items` & delivery metadata (`tracking_number`, `shipping_charges`, `dispatch_date`, `proof_of_delivery`, `customer_phone`) omitted by `LocalDeliveryRepository`.
   - `purchase_return_items`: never pushed in `pushPurchaseReturn`.
   - `role_permissions`: `pushRolePermission` exists (`supabase_sync_extensions.dart:1148`) but is never invoked anywhere in UI/repositories.
   - `users` mutations (`LocalAuthRepository.createUser`, `updateUser`, `setUserActive`, `resetCredentials`): never push to Supabase.
   - `deleteCustomer`, `deleteSupplier` in `LocalPartyRepository`: never delete/deactivate on Supabase.
   - `deleteShift` in `LocalEmployeeRepository`: never deletes on Supabase.
   - `updateFollowUpStatus`, `deleteDocument`, `updateSiteVisitStatus` in `LocalCrmRepository`: never sync to Supabase.
   - `LocalLedgerRepository.postTransaction`: skips pushing all ledger entries where `accountId == null` (`revenue`, `tax_payable`, `customer`, `supplier`, `expense`), leaving Supabase ledger unbalanced.
   - `LocalSettingsRepository.updateSettings` / `updateBusinessProfile`: rely on `SettingsCubit` calling `unawaited(push*)`; if called elsewhere (e.g. from `AppCubit.updateSettings` in `settings_page.dart:463`), settings changes aren't pushed unless also invoked separately!
3. **Missing Remote Hydrations (Reads from Supabase)**:
   - `payments`, `ledger_entries`, `purchase_invoice_items`, `purchase_returns`, `purchase_return_items`, `quotation_items`, `delivery_order_items`, `booking_installments`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`, `user_activity_logs`, `employee_audit_logs`, `party_payment_allocations`: Many child/financial tables are either never hydrated (`payments`, `ledger_entries`, `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`, `purchase_returns`) or only fetched as nested joins on limited parent queries.

---

## 8. Admin and Employee Synchronization

### 8.1 Confirmed Role & Visibility Defects
1. **Hardcoded Role Downgrade on Login (`lib/core/state/app_cubit.dart:95`)**:
   `loginEmployee` authenticates an employee record (even one whose `role == 'admin'`) and then explicitly constructs `AuthSession` with `role: UserRole.cashier`, stripping admin privileges if an admin logs in via Employee mode.
2. **Broken `PermissionMatrix.can()` (`lib/core/models/app_models.dart:2482`)**:
   For every role other than `UserRole.admin` (`cashier`, `manager`, `fieldOfficer`, `agronomist`), `PermissionMatrix.can()` looks up `_dbOverrides[_key(UserRole.cashier, module)]`, ignoring role-specific overrides for managers, field officers, and agronomists.
3. **Client-Only Security & Role Spoofing**:
   - `EmployeePayoutsPage` (`lib/features/requests/presentation/pages/employee_payouts_page.dart:63`) calls `deps.employeeRepository.getPayrollRecords(callerRole: UserRole.admin)` and filters in Dart (`allPayrolls.where((p) => p.employeeId == empId)`). Any caller with access to the DB or modified client gets all employees' salaries.
   - `EmployeeRequestsPage` (`employee_requests_page.dart:45`) filters requests by `displayName` string rather than immutable `employee_id` / `auth_user_id`. If two staff have the same name or rename themselves, requests leak or vanish.
   - `InvoiceDetailPage` (`invoice_detail_page.dart:28`) and `InvoiceDetailCubit` (`invoice_detail_cubit.dart:86`) enforce employee-only access in Dart (`detail.sale.employeeId != allowedEmployeeId`). Furthermore, `submitReturn()` (`line 149`) calls `await load(detail.sale.id)` *without* re-passing `allowedEmployeeId`.
   - `DashboardCubit.changePeriod` (`dashboard_cubit.dart:159-165` area) reloads without forwarding `isAdmin` / `employeeId`, exposing store-wide metrics to a cashier when switching chart periods!
4. **Hardcoded Single Workspace (`workspace_id = 1`)**:
   `SeedData` creates Workspace 1 (`Darvi Group Agri Tech`) and Workspace 2 (`Vikshha Farmlands`), yet `supabase_sync_service.dart` & `supabase_sync_extensions.dart` hardcode `.eq('workspace_id', 1)` in queries and `workspace_id: 1` in inserts.

### 8.2 Required Admin vs Employee Capability Architecture
- **Identity Link**: Every active staff member (`employees`) must link to a real Supabase Auth user via `auth_user_id UUID UNIQUE REFERENCES auth.users(id)`.
- **Centralized Admin Visibility (via RLS + Indexed Queries)**: Admins (`role IN ('admin')` on `employees` for `workspace_id`) can query all employees, attendance, leave requests, payroll, incentive claims, sales, invoices, stock movements, customers, suppliers, payments, expenses, reports, and `user_activity_logs` across the workspace directly from Supabase—with zero dependency on employee devices syncing SQLite.
- **Strict Employee Isolation (via RLS)**: Non-admin roles (`cashier`, `field_officer`, `agronomist`, `manager` scoped appropriately) are restricted in PostgreSQL RLS:
  - `attendances`, `leave_requests`, `payroll_records`, `incentive_claims`: `SELECT` only `employee_id = current_employee_id()` (plus `INSERT` own attendance/leave). Cannot read teammates' salaries or approve their own claims/leaves.
  - `sales`, `sale_items`: Non-admin cashiers see only workspace sales they created (`employee_id = current_employee_id()`) or via an approved manager view; cannot delete/void invoices or alter prices unless `role_permissions` + RPC verify it.
  - `employee_requests`: Employees can `INSERT` own requests (`status = 'pending'`) and `SELECT` own requests; only Admin RLS / `approve_employee_request` RPC can `UPDATE status` to `'approved'` / `'rejected'`.

---

## 9. Sales and Billing Issues

1. **Invoice Number Collisions & Silent Overwrites (`local_sales_repository.dart`, `supabase_sync_service.dart`)**:
   - `_nextInvoiceNo()` generates `INV-YYYYMMDD-0001` by counting local SQLite `sales` rows for today.
   - `pushSale()` calls `.upsert({...}, onConflict: 'invoice_no')`. If Device A and Device B are offline or sync slightly apart, both generate `INV-20261220-0001`, and the second device **silently overwrites** the first device's invoice row remotely!
   - *Fix*: Generate invoice numbers strictly inside Postgres during checkout RPC using an atomic per-workspace/per-day counter table (`invoice_counters`) with row locking, and reject duplicate `invoice_no` inserts (`UNIQUE (workspace_id, invoice_no)`) while using UUID `idempotency_key` for safe retries.
2. **Partial Non-Atomic Sales Persistence**:
   - Currently, `sales`, `sale_items`, `products.stock_qty`, `product_batches.qty_remaining`, `stock_movements`, `payments`, `ledger_entries`, `customers.balance`, and `incentive_claims` are mutated in separate local/remote calls (`PosCubit.checkout` -> `LocalSalesRepository.checkout` -> `unawaited(pushSale)`). Failure midway leaves phantom sales without stock deduction or stock deducted without payment/ledger.
3. **Un-synced Returns (`LocalSalesRepository.returnItems`)**:
   - Creating a return invoice (`RTN-*`), restoring product stock, posting refund ledger entries, and reversing incentive claims only hits SQLite. Supabase never receives return sales or reversed stock/incentives.
4. **Destructive Invoice Deletion (`SettingsPage` -> `deleteInvoiceCompletely`)**:
   - Hard-deleting invoices breaks tax/audit immutability (`INV-*` numbering gaps, erased financial audit trail). Replace with immutable `status = 'cancelled'` / Credit Note reversal RPC (`void_sale_with_audit`) preserving original invoice, timestamps, and reversal ledger lines.
5. **Held Bills Collisions & Column Drift**:
   - `LocalSalesRepository.saveHeldBill` passes `'HOLD-$id'` (`id` = local SQLite auto-increment ID) to `pushHeldBill`. Two devices generate `HOLD-1` and overwrite each other. Remote columns (`hold_no`, `cart_json`, `subtotal`) do not match SQLite (`reference_note`, `cart_data`, `total_amount`).
6. **Hardcoded GST Labels & Incomplete Tax Columns**:
   - `PosCheckoutReviewView` displays hardcoded `'CGST (9%)'` and `'SGST (9%)'` strings even when line items carry 0%, 5%, 12%, or 28% GST slabs (`products.gst_rate`). Meanwhile `001_darvi_schema.sql` lacks `cgst_total`, `sgst_total`, `igst_total`, `round_off`, `taxable_amount` on `sales` and `discount`/`gst_rate` on `sale_items`.
7. **PayU Integration Risks (`payu_payment_service.dart`, `payu_qr_payment_dialog.dart`)**:
   - Dialog includes a `'Simulate Paid'` button that lets a cashier mark an unpaid UPI transaction as paid in the app! Must be gated behind `kDebugMode` + explicit compile flag or removed completely in production, and POS RPC must verify `payment_transactions.status = 'SUCCESS'` (written exclusively by `payu-webhook` / `payu-verify-payment` Edge Function) when `payment_method == 'payu_upi'`.
8. **Customer Attribution Loss**:
   - `PosCubit.checkout` creates/pushes customer (`unawaited`) and immediately fires `unawaited(pushSale)` without awaiting customer resolution; `pushSale` looks up remote customer by phone, which fails if the customer insert hasn't landed yet, leaving `sales.customer_id = NULL` on Supabase.

---

## 10. Inventory Synchronization Issues

1. **Dual Uncoordinated Stock Truth (`products.stock_qty` vs `product_batches.qty_remaining`)**:
   - FEFO deduction updates batches and `products.stock_qty`, whereas manual stock edits (`ProductsPage` editor saving `stock_qty` directly!), failed batch lookups, or unsynced purchase items (`purchase_invoice_items` not pushed!) cause `SUM(product_batches.qty_remaining)` to diverge from `products.stock_qty`.
2. **Concurrent Overselling Without Row Locking**:
   - Two cashiers billing the last 5 units offline/simultaneously in SQLite both pass `stockQty >= qty` check locally and later push conflicting negative/corrupted `stock_qty` overwrites via `syncProductStocksByLocalIds`.
   - *Fix*: Enforce `SELECT ... FOR UPDATE` on `products` (and `product_batches`) inside Postgres RPCs with `CHECK (stock_qty >= 0)` when `allow_negative_stock = false`.
3. **Movement Type Filter Bug (`inventory_operations_page.dart:737`)**:
   - Filter UI matches `'adjustment'`, while `LocalProductRepository.adjustStock` stores `'adjust'`. Filtered ledger hides all stock adjustments!
4. **Supplier FK Translation Bug in `pushStockMovement` (`supabase_sync_service.dart:1685`)**:
   - `pushStockMovement` passes local SQLite `supplierId` directly instead of resolving remote `suppliers.id`, violating FK integrity or attributing movements to the wrong remote supplier.
5. **Product Image Cross-Device Breakage (`products_page.dart:1563-1587`)**:
   - If `uploadProductImage` fails (e.g., offline or storage RLS error), `ProductsPage` copies the file to `appDocuments/product_images/...` and writes the local device path into `products.image_path`, syncing a broken local file path to Supabase.
6. **Missing Atomic Purchase Inward & Debit Note Sync**:
   - Purchase bills add batches and movements locally (`LocalPurchaseRepository.createPurchaseInvoice`), but because `purchase_invoice_items` and `purchase_returns` stock deductions do not sync atomically, remote inventory counts rapidly desync from store devices.

---

## 11. Realtime and Refresh Issues

1. **Thundering Herd Full-Table Re-Hydration (`supabase_sync_service.dart:1003-1080`)**:
   - A single Realtime event on *any* of the 30 subscribed tables triggers a 500ms-debounced `hydrateFromRemote()`, which sequentially queries **all 30 tables** over REST (`limit(100)`/`200`) and wipes/merges local SQLite rows, then emits `'all'` causing every open Bloc/Screen (`DashboardCubit`, `PosCubit`, `ProductsCubit`, `EmployeesCubit`, `ReportsCubit`, `EmployeePayoutsPage`, `BilledInvoicesAnalyticsPage`) to reload simultaneously!
2. **Duplicate Realtime Subscription (`billed_invoices_analytics_page.dart:115`)**:
   - `BilledInvoicesAnalyticsPage` opens a *second* Realtime channel on `'sales'` and forces `refreshFromRemoteNow()`, doubling network churn whenever a sale occurs.
3. **Arbitrary `.limit(100)` / `.limit(200)` Silent Truncation**:
   - `hydrateFromRemote()` fetches at most 100 sales, quotations, requests, deliveries, or 200 attendances (`supabase_sync_service.dart`), silently dropping older business records from reports and customer statements!
4. **Zero Realtime Listeners in 5 Vikshha Modules + Requests + Settings & 27 Excluded Tables in `supabase_realtime`**:
   - Live `pg_publication_tables` includes only **22 tables** (`accounts`, `attendances`, `categories`, `customers`, `delivery_orders`, `employee_requests`, `employees`, `incentive_claims`, `incentive_rules`, `leads`, `leave_requests`, `payment_transactions`, `payroll_records`, `plot_bookings`, `plots`, `product_batches`, `products`, `quotations`, `role_permissions`, `sale_items`, `sales`, `stock_movements`). The remaining **27 `public` tables** (including `workspaces`, `app_settings`, `held_bills`, `expenses`, `payments`, `ledger_entries`, `suppliers`, `purchase_invoices`, `purchase_returns`, `crm_follow_ups`, `site_visits`, `holidays`, `shifts`) are **not published** to `supabase_realtime`.
   - In Flutter, `PlotCubit`, `CrmCubit`, `QuotationCubit`, `BookingCubit`, `DeliveryCubit`, `SettingsCubit`, `AdminRequestsPage`, and `EmployeeRequestsPage` do not listen to `SupabaseSyncService.onTableChanged` (or Supabase Realtime streams). Multi-device updates in CRM, Plots, Bookings, Requests, and Settings never auto-refresh until manual pull-to-refresh.
5. **No Offline Connection Banner or Mutation Guard**:
   - When offline, all writes return `success` from SQLite while `SupabaseSyncService` logs `debugPrint('Supabase ... skipped: $e')`. There is no connectivity/backend-reachability indicator, no retry cue, and no prevention of non-idempotent offline financial commits.
6. **Target Realtime Architecture**:
   - Eliminate global 30-table re-hydration.
   - Instead, each active Cubit/Screen subscribes only to its relevant Postgres Changes channel (filtered by `workspace_id`, and `employee_id` for staff), handles debounced scoped invalidation (`load()` from Postgres with proper pagination/date filters), and cleanly disposes channels in `close()` / `dispose()`.

---

## 12. Security Issues

| Severity | Finding & Location | Impact | Remediation |
|---|---|---|---|
| **P0** | **Zero Supabase Authentication** (`app_cubit.dart:1-164`, `local_auth_repository.dart`, live `auth.users = 0`) | All requests run unauthenticated with public `anonKey`; `auth.uid()` is always `NULL`; live `auth.users` has **0 rows**. | Migrate login exclusively to `Supabase.instance.client.auth` (Email/Password or Phone/Code->Auth Edge Function issuing real JWT). |
| **P0** | **Wide-Open RLS Across All 49 Live Tables & Storage** (`pg_policies` on `cetsckjwkcvrxkibecxj`) | Every one of the **49 `public` tables** has `darvi_app_access_*` (`{public}`) or `Allow anon read write payment_transactions` (`{anon, authenticated}`) with `qual = true, with_check = true`, and `storage.objects` grants `SELECT/INSERT/UPDATE/DELETE` on `product-images` to `{public}`. Anyone with URL + `anonKey` can read/modify/wipe all DB data & files! | Enable & `FORCE` RLS on **every** table in `public`; drop all `USING (true)` policies; restrict `storage.objects` writes to authenticated workspace members; enforce `auth.uid()` + `workspace_id` + `role` checks. |
| **P0** | **Unauthenticated PayU Edge Functions & Webhook Forgery** (`payu-*`, `verify_jwt: false`) | All **5 Edge Functions** (`payu-config`, `payu-create-qr`, `payu-verify-payment`, `payu-generate-hash`, `payu-webhook`) have `verify_jwt: false`. `payu-webhook` performs **zero PayU reverse-hash verification** (any caller can POST `status=success` to forge payment!), `payu-generate-hash` is an open signing oracle, and `payu-*` hardcode test salt fallback (`XvaQ8bmwTUvpd5TaTwyVqxhiVDBW4fOz`). | Enable `verify_jwt: true` on client-called functions (`payu-create-qr`, `payu-verify-payment`, `payu-generate-hash`); verify PayU SHA-512 reverse hash inside `payu-webhook`; remove hardcoded salt fallbacks; commit `supabase/functions/` to git. |
| **P0** | **Plaintext Secrets Synced to All Clients** (`employees.login_pin`, `app_settings.admin_password`/`cashier_pin`) | `employees.login_pin`, `app_settings.admin_password`, and `app_settings.cashier_pin` are pulled over REST by `anon` to every device; `seed_data.dart` hardcodes `'admin123'` / `'9988'`. | Remove `login_pin`, `admin_password`, and `cashier_pin` from client-readable tables/views; handle authentication strictly in Supabase Auth / Edge Functions. |
| **P0** | **Hardcoded `'Simulate Paid'` Payment Bypass** (`payu_qr_payment_dialog.dart`) | Allows marking fake UPI payment as paid without money transfer. | Remove `'Simulate Paid'` from UI/production; validate `payment_transactions` server-side via webhook + RPC. |
| **P0** | **Hardcoded `callerRole: UserRole.admin` Spoofing** (`employee_payouts_page.dart:63`) | Employee screen escalates privilege parameter to bypass repository role guard and pulls all staff payrolls. | Remove `callerRole` Dart parameters as security checks; enforce employee self-only visibility inside PostgreSQL RLS. |
| **P1** | **`PermissionMatrix.can()` Role Bypass** (`app_models.dart:2482`) | Reads `UserRole.cashier` overrides for ALL non-admin roles (`manager`, `fieldOfficer`, `agronomist`). | Key overrides by actual `role.value`; enforce module permissions server-side in RLS & RPCs, not only in Dart. |
| **P1** | **Admin Downgrade on Employee Login** (`app_cubit.dart:95`) | Employee with `role = 'admin'` logging in via Employee flow is forced to `UserRole.cashier` in session. | Derive session role authoritatively from `employees.role` returned by authenticated Supabase profile. |
| **P1** | **Security Advisor Alert on `public.rls_auto_enable()`** (`get_advisors` security) | `rls_auto_enable()` is `SECURITY DEFINER` (`search_path=pg_catalog`) and executable by `anon` and `authenticated`; zero business RPCs exist. | Revoke `EXECUTE` on `rls_auto_enable()` from `anon`/`authenticated`; set `SECURITY DEFINER SET search_path = public, pg_temp` + `auth.uid()` checks on all new business RPCs. |
| **P1** | **Unrestricted Storage Bucket (`product-images`) & Missing Buckets** | `product-images` (`public: true`) has `file_size_limit = null`, `allowed_mime_types = null`, and `{public}` write/delete policies; `business-logos` & `crm-documents` buckets do not exist yet. | Restrict `product-images` size/MIME + authenticated RLS; create `business-logos` & private `crm-documents` buckets with workspace RLS policies. |
| **P2** | **Hardcoded Supabase Config & Local JSON Backups** (`supabase_config.dart`, `local_settings_repository.dart`) | `supabase_config.dart` embeds config rather than `--dart-define` / environment injection (note: `anonKey` is public-by-design once RLS is locked, `service_role` is NOT in repo, which is good); unencrypted local JSON backups expose full DB on device storage. | Support `--dart-define=SUPABASE_URL` & `--dart-define=SUPABASE_ANON_KEY`; delete local JSON backup feature. |

---

## 13. Required Database Changes (PostgreSQL / Supabase)

*(Stage B target SQL specifications — do NOT run destructive drops until data migration is verified.)*

### 13.1 Core Identity, Multi-Workspace & Settings Additions
1. **Alter `workspaces`**:
   - Add missing business profile & settings columns: `email TEXT`, `state TEXT DEFAULT 'Karnataka'`, `state_code TEXT DEFAULT '29'`, `receipt_slogan TEXT`, `receipt_terms TEXT`, `invoice_prefix TEXT DEFAULT 'DARVI-'`, `invoice_suffix TEXT DEFAULT ''`, `payment_terms TEXT DEFAULT 'Immediate'`, `round_off_mode TEXT DEFAULT 'nearest_one'`, `logo_url TEXT`, `paper_width_mm INT DEFAULT 58`, `reprint_count INT DEFAULT 1`, `updated_at TIMESTAMPTZ DEFAULT now()`.
   - Remove/deprecate local `admin_password`/`cashier_pin` from client-accessible `app_settings` (`CREATE TABLE IF NOT EXISTS app_settings` without password/pin columns, linked `UNIQUE (workspace_id)`).
2. **Alter `employees`**:
   - Add `auth_user_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL`, `shift_id BIGINT REFERENCES shifts(id) ON DELETE SET NULL`, `created_at TIMESTAMPTZ DEFAULT now()`, `updated_at TIMESTAMPTZ DEFAULT now()`.
   - Add `UNIQUE (workspace_id, employee_code)` and `UNIQUE (workspace_id, email)`.
   - **Drop/Stop exposing `login_pin`** in client queries/RLS (move any PIN hash verification to a dedicated `employee_credentials` table with RLS disabled for `authenticated`/`anon` and accessible only to `service_role` Edge Functions).
3. **Create Missing Reference & Security Tables**:
   - `role_permissions` (`id`, `workspace_id`, `role`, `module`, `can_view`, `can_create`, `can_edit`, `can_delete`, `UNIQUE (workspace_id, role, module)`).
   - `user_activity_logs` (`id`, `workspace_id`, `actor_user_id UUID`, `username`, `module`, `action`, `details`, `created_at`).
   - `invoice_counters` (`workspace_id`, `counter_type`, `period_key`, `last_seq INT`, `PRIMARY KEY (workspace_id, counter_type, period_key)`) for race-free `INV-YYYYMMDD-NNNN`, `RTN-*`, `HOLD-*`, `QT-*`, `BK-*`, `DO-*` generation.

### 13.2 Normalized Sales, Inventory, Procurement & Accounting Tables
Ensure **every** table used by the app is defined with explicit `FOREIGN KEY`, `NOT NULL`, `CHECK`, `UNIQUE`, `created_at`, `updated_at`, and `created_by UUID` columns:
- **Inventory**: `categories` (`UNIQUE (workspace_id, lower(name))`), `products` (add `notes`, `mrp`, `brand`, `image_url`, `updated_at`; `UNIQUE (workspace_id, sku)`), `product_batches` (`product_id`, `batch_number`, `cost_price`, `qty_received`, `qty_remaining CHECK (qty_remaining >= 0)`, `expiry_date`, `purchase_invoice_id`), `stock_movements` (`product_id`, `batch_id`, `type CHECK (type IN ('sale','purchase','inward','return','adjust','damage','purchase_return','opening'))`, `qty_change`, `balance_after`, `supplier_id`, `reference_type`, `reference_id`, `created_by`).
- **Sales & Billing**: `sales` (add `idempotency_key UUID UNIQUE`, `customer_name`, `customer_phone`, `customer_address`, `discount_total`, `taxable_amount`, `tax_total`, `cgst_total`, `sgst_total`, `igst_total`, `round_off`, `paid`, `change_amount`, `parent_sale_id REFERENCES sales(id)`, `cancellation_reason`, `cancelled_by UUID`, `cancelled_at`; `UNIQUE (workspace_id, invoice_no)`), `sale_items` (add `discount`, `gst_rate`, `tax_amount`, `hsn_code`), `held_bills` (standardize on `hold_no`, `cart_json JSONB`, `subtotal`, `customer_id`, `reference_note`, `employee_id`, `UNIQUE (workspace_id, hold_no)`), `employee_requests` (`request_no`, `request_type`, `employee_id`, `customer_name`, `customer_phone`, `payload_json JSONB`, `total_amount`, `status CHECK (status IN ('pending','approved','rejected'))`, `sale_id`, `quotation_id`, `admin_note`, `reviewed_by UUID`, `reviewed_at`), `payment_transactions` (for PayU webhook/verification state).
- **Parties & Procurement**: `customers` (**standardize on `balance NUMERIC(14,2)` — migrate `outstanding_balance` cleanly**; add `code`, `alternate_phone`, `customer_type`, `credit_limit`, `credit_period_days`, `opening_balance`, `notes`, `is_active`), `suppliers` (`code`, `contact_person`, `email`, `gstin`, `state`, `payment_terms`, `opening_balance`, `balance`, `is_active`), `purchase_invoices` (**consolidate duplicate `purchases` data here**), `purchase_invoice_items`, `purchase_returns`, `purchase_return_items`.
- **Financials & Double-Entry Ledger**: `accounts` (`code`, `name`, `type`, `account_number`, `bank_name`, `ifsc`, `upi_id`, `opening_balance`, `current_balance`, `is_default`, `is_active`), `payments` (`direction`, `reference_type`, `reference_id`, `party_type`, `party_id`, `account_id`, `payment_mode`, `amount CHECK (amount > 0)`, `reference_no`, `narration`, `created_by`), `party_payment_allocations`, `expenses` (`account_id`, `category`, `vendor_payee`, `amount`, `tax_amount`, `payment_method`, `reference_no`, `notes`, `attachment_url`, `is_cancelled`, `cancellation_reason`, `created_by`), `ledger_entries` (`transaction_group_id UUID`, `transaction_type`, `account_id`, `account_name`, `party_type`, `party_id`, `debit NUMERIC(14,2) CHECK (debit >= 0)`, `credit NUMERIC(14,2) CHECK (credit >= 0)`, `reference_type`, `reference_id`, `narration`, `created_by`). Add a constraint trigger (`DEFERRABLE INITIALLY DEFERRED`) verifying `SUM(debit) = SUM(credit)` per `transaction_group_id`!
- **HR & Payroll**: `shifts`, `holidays`, `attendances` (`UNIQUE (workspace_id, employee_id, attendance_date)`, `CHECK (check_out IS NULL OR check_out >= check_in)`), `leave_requests`, `payroll_records` (`UNIQUE (workspace_id, employee_id, year, month)`), `sales_targets`, `incentive_rules`, `incentive_claims`, `employee_audit_logs`.
- **Vikshha Real Estate & CRM**: `projects` (`UNIQUE (workspace_id, code)`), `plots` (`UNIQUE (workspace_id, unique_plot_id)`), `leads`, `site_visits` (standardize `scheduled_date`), `lead_activities`, `crm_follow_ups` (standardize `scheduled_date`), `crm_documents` (standardize `document_type`, Storage URL), `quotations` (`UNIQUE (workspace_id, quotation_number)`), `quotation_items`, `plot_bookings` (`UNIQUE (workspace_id, booking_number)`), `booking_installments`, `delivery_orders` (`UNIQUE (workspace_id, delivery_number)`), `delivery_order_items`.

### 13.3 Indexes, Triggers, RLS Helpers & Policies
- **Indexes**: B-Tree indexes on every FK (`workspace_id`, `employee_id`, `customer_id`, `supplier_id`, `product_id`, `sale_id`, `plot_id`, `lead_id`), date columns (`created_at`, `attendance_date`, `invoice_date`), status columns, and `(workspace_id, sku)` / `(workspace_id, invoice_no)`.
- **Triggers**: Generic `set_updated_at()` trigger on all mutable tables; `check_ledger_group_balance()` deferred constraint trigger on `ledger_entries`.
- **Auth & Role Helper Functions** (`SECURITY DEFINER SET search_path = public, pg_temp`):
  - `current_employee()` / `current_employee_id()`: looks up `employees WHERE auth_user_id = auth.uid() AND is_active = true`.
  - `current_workspace_id()`: returns `(current_employee()).workspace_id`.
  - `has_workspace_role(TEXT[])`: checks `(current_employee()).role = ANY($1)`.
  - `has_module_permission(p_module TEXT, p_action TEXT)`: checks `admin` bypass or `role_permissions` override + defaults.
- **RLS Policy Pattern (NO `USING (true)`)**:
  - Enable `ALTER TABLE ... ENABLE ROW LEVEL SECURITY` and `FORCE ROW LEVEL SECURITY` on **100% of tables**.
  - **Workspace Config & Shared Catalogs (`workspaces`, `categories`, `products`, `product_batches`, `shifts`, `holidays`, `incentive_rules`)**: `SELECT` for authenticated users in `workspace_id = current_workspace_id()`; `INSERT/UPDATE/DELETE` restricted to `has_workspace_role(ARRAY['admin','manager'])` (strictly per `role_permissions`).
  - **HR/Sensitive (`attendances`, `leave_requests`, `payroll_records`, `incentive_claims`, `employee_audit_logs`, `employee_requests`)**: Admins see all in workspace; employees see/insert **only rows where `employee_id = current_employee_id()`**; approval status columns updatable only by Admin/RPC.
  - **Financials & Procurement (`accounts`, `payments`, `ledger_entries`, `expenses`, `purchase_invoices*`, `purchase_returns*`)**: `SELECT`/`INSERT`/`UPDATE` gated by `has_module_permission(...)`; prefer writes exclusively via transactional `SECURITY DEFINER` RPCs (deny direct client `INSERT/UPDATE/DELETE` on `ledger_entries`, `accounts`, `stock_movements`).
  - **Sales (`sales`, `sale_items`)**: Admins/Managers see all in workspace; Cashiers see only `employee_id = current_employee_id()`. Direct client writes disabled -> force through `create_pos_sale`, `process_sale_return`, `void_sale_with_audit` RPCs.

### 13.4 Transactional PostgreSQL RPCs & Edge Functions
Create idempotent, `FOR UPDATE`-locked RPCs (all validating `auth.uid()` and workspace membership):
1. `create_pos_sale(p_idempotency_key UUID, p_customer_id BIGINT, p_items JSONB, p_payments JSONB, p_order_discount NUMERIC, p_payu_txn_id TEXT, p_held_bill_id BIGINT, ...)`
2. `process_sale_return(p_idempotency_key UUID, p_sale_id BIGINT, p_items JSONB, p_refund_account_id BIGINT, p_reason TEXT)`
3. `void_sale_with_audit(p_sale_id BIGINT, p_reason TEXT)` (Admin only; marks cancelled + posts reversing stock/ledger/incentives—never hard-deletes)
4. `approve_employee_request(p_request_id BIGINT, p_admin_note TEXT)`
5. `record_stock_operation(p_product_id BIGINT, p_op_type TEXT, p_qty INT, p_cost NUMERIC, p_batch_no TEXT, p_expiry DATE, p_reason TEXT)`
6. `create_purchase_invoice(...)`, `record_purchase_payment(...)`, `create_purchase_return(...)`, `cancel_purchase_invoice(...)`
7. `record_party_payment(...)` & `adjust_party_opening_balance(...)`
8. `post_account_transaction(...)`, `record_expense(...)`, `cancel_expense(...)`
9. `create_quotation(...)`, `convert_quotation_to_sale(...)`
10. `create_plot_booking(...)`, `pay_booking_installment(...)`, `cancel_plot_booking(...)`, `release_expired_reservations(...)`, `claim_booking_commission(...)`
11. `convert_lead_to_customer(...)`
12. `get_dashboard_summary(...)`, `get_comprehensive_report(...)`, `get_gst_register(...)`, `get_trial_balance(...)`, `get_hr_report_summary(...)`, `get_billed_invoices(...)`, `get_live_notifications(...)`
13. **Edge Functions** (stored under `supabase/functions/`):
    - `employee-pin-login`: verifies employee code + PIN server-side against hashed credentials and returns a real Supabase Auth session (or short-lived custom auth token/sign-in flow).
    - `admin-manage-employee`: uses `service_role` securely server-side to create/disable/reset password/PIN for `auth.users` + `employees`.
    - Audit/commit existing `payu-config`, `payu-create-qr`, `payu-verify-payment`, `payu-generate-hash`, `payu-webhook` into `supabase/functions/` so deployment is reproducible.

### 13.5 Storage Buckets & Realtime Publication
- **Buckets**: `product-images` (public read, authenticated workspace-member write), `business-logos` (public read, admin write), `crm-documents` (private bucket, signed URL + workspace/lead member RLS).
- **Realtime Publication (`supabase_realtime`)**: Enable selectively on core collaborative tables: `products`, `product_batches`, `categories`, `customers`, `suppliers`, `sales`, `held_bills`, `employee_requests`, `attendances`, `leave_requests`, `payroll_records`, `incentive_claims`, `incentive_rules`, `accounts`, `purchase_invoices`, `plots`, `leads`, `crm_follow_ups`, `quotations`, `plot_bookings`, `delivery_orders`, `role_permissions`, `workspaces`. (Omit high-volume append-only audit logs if not needed live in UI, or subscribe selectively by `workspace_id`).

---

## 14. Required Flutter Code Changes

### 14.1 Dependency & Bootstrap Refactoring
- **`pubspec.yaml` & `lib/app/app_dependencies.dart` & `lib/app/app.dart`**:
  - Replace `Local*Repository` wiring in `AppDependencies.create()` with `Supabase*Repository` implementations.
  - Remove `AppDatabase`, SQLite WAL/reset-repair deletion, and `SeedData(db).ensureSeeded()`.
  - Remove `SupabaseSyncService.hydrateFromRemote()` and `SupabaseSyncExtensions`.
- **`lib/core/config/supabase_config.dart`**:
  - Support `String.fromEnvironment('SUPABASE_URL')` / `SUPABASE_ANON_KEY` (with build-time validation) rather than forcing a single unconfigurable hardcoded dev project.
- **Add Connectivity & Backend Error Gate (`lib/core/services/connectivity_service.dart` / `AppCubit`)**:
  - Track network + Supabase reachability; expose a global offline status banner in `AppShellPage`; block financial/inventory submissions offline with an explicit warning (never pretend success).

### 14.2 Auth & RBAC Overhaul
- **`lib/core/state/app_cubit.dart` & `lib/features/auth/presentation/pages/login_page.dart`**:
  - Switch `loginAdmin`, `loginEmployee`, and `logout` to `Supabase.instance.client.auth` + `employees` profile fetch by `auth_user_id`.
  - Remove `loginEmployee` line 95 role downgrade to `UserRole.cashier`.
  - Remove hardcoded `darvigroup@gmail.com` in `loginAdmin`.
  - Listen to `onAuthStateChange` to handle token expiry and cross-session sign-outs cleanly.
- **`lib/core/models/app_models.dart`**:
  - Fix `PermissionMatrix.can()` (line 2482) to look up overrides by `role.value` instead of hardcoding `UserRole.cashier`.
  - Load `role_permissions` directly from Supabase on session start and subscribe to changes.

### 14.3 Repository Layer Rewrite (17 Repositories -> Supabase-Native)
Replace all `Local*Repository` files with `Supabase*Repository` files implementing `lib/domain/repositories/repositories.dart`:
- Decouple domain entities from Drift (`app_database.dart`): replace Drift-generated `Project`, `Plot`, `Lead`, `SiteVisit`, `Quotation`, `PlotBooking`, `DeliveryOrder`, `Sale`, `Product` references in Cubits/Pages with pure immutable domain models in `lib/domain/entities/` or `lib/core/models/`.
- Every write method must `await` Supabase REST or `client.rpc(...)` confirmation and throw typed `AppException` / `NetworkException` on error—zero `unawaited(...)`, zero swallowed errors.
- Pass `p_idempotency_key` (UUID v4) from UI/Cubit checkout/payment actions so retries never duplicate transactions.

### 14.4 Presentation, Cubit & Realtime Updates
- **Remove Direct DB Access in UI/Cubits**:
  - `DashboardCubit` (`dashboard_cubit.dart:44, 80`): remove `AppDatabase db` & raw `db.customSelect`; preserve `isAdmin` & `employeeId` in `changePeriod`; fix `b.status == 'active'` check on `PlotBooking`.
  - `EmployeeAttendanceCalendarView` (`employee_attendance_calendar_view.dart:80`): remove `deps.database.customSelect`; call `EmployeeRepository.getMonthlyAttendance(...)`.
  - `BilledInvoicesAnalyticsPage` (`billed_invoices_analytics_page.dart:115, 253-273`): remove `db.customSelect` and duplicate `subscribeToTable('sales')`; call `ReportsRepository`.
  - `LiveNotificationService` (`live_notification_service.dart`): stop querying `AppDatabase`; call `get_live_notifications` RPC.
  - `ProductsPage` (`products_page.dart:1563`): move Storage upload into `ProductRepository.uploadImage()` and fail cleanly if upload fails offline.
- **Fix Role & Data Bugs in UI**:
  - `EmployeePayoutsPage` (`employee_payouts_page.dart:63`): remove `callerRole: UserRole.admin` spoofing; query own records cleanly.
  - `EmployeeRequestsPage` (`employee_requests_page.dart:45`): filter by `employeeId`, not `displayName`.
  - `InvoiceDetailCubit` (`invoice_detail_cubit.dart:149`): pass `allowedEmployeeId` on post-return `load()` and let `returnItems` hit `process_sale_return` RPC.
  - `PosCheckoutReviewView` (`pos_checkout_review_view.dart`): compute actual CGST/SGST/IGST labels from `InvoiceTotals` / `GstBreakdown` instead of hardcoded `9%`.
  - `PayuQrPaymentDialog` (`payu_qr_payment_dialog.dart`): remove/disable `'Simulate Paid'` bypass in non-dev builds.
  - `PurchasesPage` (`purchases_page.dart:1104, 1261, 1898`): populate accounts dropdowns from `state.accounts` instead of hardcoded `[1, 2, 3]`.
  - `InventoryOperationsPage` (`inventory_operations_page.dart:737`): align movement filter type `'adjust'` vs `'adjustment'`.
  - `FinancialsPage` (`financials_page.dart:1175-1760`): wrap Expense / Money Received / Money Paid dialogs in `StatefulBuilder` so dropdown changes update selected state.
  - `PlotEditorDialog` (`plot_editor_dialog.dart:53`) & `LeadEditorDialog` (`lead_editor_dialog.dart:76-95`): hydrate existing `facing`, `alternatePhone`, `address`, `city`, `district`, `priority`, `interestedPlotSize` in edit mode.
  - `BookingsPage` (`bookings_page.dart:328`): compute remaining plot balance net of paid `booking_installments`.
  - `DeliveryDetailSheet` (`delivery_detail_sheet.dart:241`): display joined product name instead of `'Product #id'`.
  - `SettingsPage`: upload business logo to Storage (`business-logos`), make RBAC matrix editable (`pushRolePermission`), remove `_BackupAndRestoreSection` local SQLite JSON restore, replace `_InvoiceManagementSection` hard-delete with soft-void RPC.
- **Scoped Realtime Subscriptions**:
  - Replace global 30-table `hydrateFromRemote` listener with lightweight scoped Realtime channels in: `DashboardCubit`, `PosCubit`, `ProductsCubit`, `PurchasesCubit`, `PartiesCubit`, `FinancialsCubit`, `EmployeesCubit`, `ReportsCubit`, `PlotCubit`, `CrmCubit`, `QuotationCubit`, `BookingCubit`, `DeliveryCubit`, `SettingsCubit`, `AdminRequestsPage`, `EmployeeRequestsPage`, `EmployeePayoutsPage`. Cancel all subscriptions in `close()` / `dispose()`.

---

## 15. Migration Strategy (Safe, Incremental, Zero Data Loss)

Execute Stage B in **6 non-destructive phases**:

1. **Phase M1 — Pull Remote Migration Baseline & Clean Production Anomalies**:
   - Pull the 8 remote applied migrations (`20261207131534`–`20261216134642`) and 5 Edge Functions (`payu-*`) into local `supabase/` so git matches `cetsckjwkcvrxkibecxj` before any new migration is authored.
   - Reconcile live production anomalies: fix `customers.id = 3` (`balance = 500` vs `outstanding_balance = 0`), backfill/relink the 10 orphaned `ledger_entries` (`reference_id IN (1..5)` and `account_id = NULL`), and audit the 2 itemless sales (`id=14`, `id=15`).
2. **Phase M2 — Additive DDL, FKs & 101 FK Indexes (`002_schema_hardening.sql`)**:
   - Add missing columns (`employees.auth_user_id`, `sales.idempotency_key`, `workspaces.invoice_suffix`/`payment_terms`/`round_off_mode`/`updated_at`, `plots.facing`/`price_per_sq_ft`, `leads` extra fields, `payment_transactions.workspace_id`/`sale_id`), missing FKs (`employees.shift_id`, `product_batches.supplier_id`, `stock_movements.supplier_id`), `CHECK` constraints, `UNIQUE (workspace_id, ...)` constraints, and B-tree indexes for all **101 unindexed foreign keys**.
   - Seed `invoice_counters` from current `MAX` invoice numbers (`INV-20261220-0001`, etc.) so server sequences never collide with legacy bills.
3. **Phase M3 — Auth Provisioning & `auth_user_id` Mapping (`003_auth_and_rls.sql`)**:
   - Provision Supabase `auth.users` accounts for every active `employees` record via an administrative Edge Function; store `auth_user_id` on `employees`; migrate hashed PINs to `employee_credentials` (inaccessible to clients).
   - Enable & force RLS on **all** tables; deploy `current_employee_id()`, `current_workspace_id()`, `has_workspace_role()`, `has_module_permission()` and replace all `USING (true)` policies.
4. **Phase M4 — Transactional RPCs, Triggers & Storage (`004_rpcs_and_triggers.sql`, `005_storage_and_realtime.sql`)**:
   - Deploy all `SECURITY DEFINER` transactional RPCs, `set_updated_at` triggers, `check_ledger_group_balance` constraint trigger, Storage buckets (`product-images`, `business-logos`, `crm-documents`) + policies, and Realtime publication list.
   - Verify every RPC in SQL tests before touching Flutter client writes.
5. **Phase M5 — Flutter Cutover (Auth -> Read Repositories -> Write RPCs -> Realtime)**:
   - Update Auth + `PermissionMatrix` first; switch Repositories module-by-module (or feature-branched) from `Local*` to `Supabase*`; remove raw `customSelect` calls; remove `AppDatabase` / `SeedData` / `SupabaseSyncService`.
   - Re-upload any device-local product images / logos during transition or flag missing remote URLs.
6. **Phase M6 — Lock Down & Legacy Cleanup (`006_hardening.sql`)**:
   - Drop legacy plaintext `login_pin`, `admin_password`, `cashier_pin` columns after verifying all clients are upgraded and authenticating via Supabase Auth.
   - Drop legacy `darvi_app_access_*` policies if any remain and verify Supabase Advisors (`security` + `performance` lints).

---

## 16. Testing Plan (Actual Backend Verification Required)

All Stage B tests must assert **actual PostgreSQL rows, balances, and RLS rejections**, not just Flutter widget state.

| Category | Test Case | Expected Backend & Cross-Device Result |
|---|---|---|
| **Employee Auth & Isolation** | Employee A signs in via `/login`; attempts REST `SELECT` on `payroll_records` or `sales` belonging to Employee B | Auth JWT issued; Postgres returns ONLY Employee A's payroll and sales; Employee B's rows return 0 rows (`RLS` enforced) |
| **Privilege Escalation** | Non-admin user calls `update` on `employee_requests.status = 'approved'`, updates `role_permissions`, or invokes `void_sale_with_audit` RPC | PostgreSQL rejects with `42501 insufficient_privilege` / RPC raises authorization error |
| **Concurrent POS Checkout** | Device A & Device B simultaneously submit sales for the same item (`stock = 5`, A asks 4, B asks 4) | Postgres locks product row; Device A succeeds (`INV-YYYYMMDD-0001`, stock=1); Device B gets unique number failure `Insufficient stock`; zero negative stock or overwritten invoice |
| **Idempotent Checkout Retry** | POS submits `create_pos_sale` with UUID `idempotency_key`, connection drops before response, user taps Retry | Postgres detects existing `idempotency_key` and returns the already-created `sale`; stock deducted **once**, payment recorded **once** |
| **Atomic Checkout Rollback** | Simulate FK/constraint failure during `ledger_entries` or `stock_movements` step of sale | Whole `create_pos_sale` transaction rolls back: `0` rows in `sales`, `sale_items`, `payments`, `stock_movements`; stock unchanged |
| **Sales Return & Void** | Admin processes partial return on `InvoiceDetailPage`; Admin soft-voids mistaken bill in `SettingsPage` | Original `sales` row preserved (`partially_returned`/`cancelled`), return/credit rows added, `products.stock_qty` incremented, `incentive_claims` adjusted/reversed, other devices update via Realtime |
| **Purchases & Parties Sync** | Create Purchase Bill (2 items + partial payment) -> Record Balance Payment -> Issue Debit Note | All rows exist in `purchase_invoices`, `purchase_invoice_items`, `product_batches`, `stock_movements`, `payments`, `purchase_returns`, `ledger_entries` (`SUM(dr)==SUM(cr)`), `suppliers.balance == 0` |
| **Financials Double-Entry** | Transfer Cash -> Bank; Record & Cancel Expense; Collect Customer Receivable | `accounts.current_balance` matches `SUM(debit - credit)` in `ledger_entries`; Cancelled expense retains record with `is_cancelled = true` and balanced reversal rows |
| **Cross-Device Sync & Restart** | Employee creates sale & customer on Device 1 -> Admin updates product price on Device 2 -> Both restart apps | Admin dashboard & Billed Invoices immediately show new sale; Device 1 sees updated product price after restart and live; zero data vanishes on restart |
| **Vikshha E2E Workflows** | Create Plot -> Create Lead -> Schedule Follow-up -> Convert Lead -> Create Quotation -> Convert to Sale / Book Plot -> Dispatch Delivery | All sub-tables (`crm_follow_ups`, `quotation_items`, `booking_installments`, `delivery_order_items`) persist remotely and broadcast Realtime updates to sibling devices |
| **Offline & Expiry Failures** | Disable network -> attempt POS checkout, stock inward, or booking -> verify UI & DB | UI shows offline banner & blocks commit with error message; zero phantom invoices created; auth token expiry redirects cleanly to `/login` |

---

## 17. Implementation Priority

### P0 — Critical Financial Integrity, Security Vulnerabilities & Data Loss
1. Enable & force RLS across all tables; drop `USING (true)` policies; remove plaintext `login_pin` / `admin_password` / `cashier_pin` exposure.
2. Implement real `Supabase Auth` login flow (`auth_user_id` mapping on `employees`), fix `loginEmployee` role downgrade & `PermissionMatrix.can()` role lookup, remove `EmployeePayoutsPage` `UserRole.admin` spoofing.
3. Reconcile & deploy complete remote PostgreSQL schema (`002_complete_schema.sql`) fixing `customers.balance`, `held_bills`, `crm_follow_ups`/`site_visits`/`crm_documents` column mismatches, and consolidating `purchases` vs `purchase_invoices`.
4. Implement atomic Postgres RPCs for `create_pos_sale` (server-side invoice sequence + idempotency key + FEFO locking), `process_sale_return`, `void_sale_with_audit`, `approve_employee_request`, and `create_purchase_invoice` / `record_supplier_payment` / `create_purchase_return`.
5. Remove `'Simulate Paid'` production bypass in `PayuQrPaymentDialog` and deploy PayU Edge Functions (`payu-*`) + `payment_transactions` verification.

### P1 — Missing Database Connectivity & Core Workflow Repairs
6. Replace all 17 `Local*Repository` implementations with direct `Supabase*Repository` classes (`await` server confirmations; propagate errors; remove SQLite `AppDatabase`, `SeedData`, and local JSON backup/restore).
7. Remove raw `db.customSelect` calls in `DashboardCubit`, `EmployeeAttendanceCalendarView`, `BilledInvoicesAnalyticsPage`, and `LiveNotificationService`.
8. Fix missing remote pushes: `purchase_invoice_items`, `quotation_items`, `convertQuotationToSale`, `recordCustomerCollection`, `recordSupplierPayout`, `recordMoneyReceived`/`Paid`, `updateExpense`/`cancelExpense`, `deleteCustomer`/`Supplier`, `deleteShift`, CRM sub-records, `delivery_order_items`, and balanced `ledger_entries`.
9. Fix Reports accuracy (`local_reports_repository.dart`: compute real HR attendance % instead of hardcoded `94.5%`, fix Trial Balance calculation, filter cancelled purchases/expenses) and purchase UI hardcoded accounts `[1, 2, 3]`.
10. Switch Product Images, Business Logos, and CRM Documents to Supabase Storage buckets (`product-images`, `business-logos`, `crm-documents`) with proper Storage RLS policies.

### P2 — Cross-Device Synchronization & Realtime
11. Eliminate 30-table `hydrateFromRemote()` thundering herd & `.limit(100)`/`200` truncation; implement scoped per-module Realtime channels + server-side pagination/date filters.
12. Add missing Realtime listeners to `PlotCubit`, `CrmCubit`, `QuotationCubit`, `BookingCubit`, `DeliveryCubit`, `SettingsCubit`, `AdminRequestsPage`, and `EmployeeRequestsPage`, removing duplicate `sales` channel in `BilledInvoicesAnalyticsPage`.
13. Implement workspace-aware filtering (`workspace_id` from `current_workspace_id()`, removing hardcoded `= 1`) and global offline banner + explicit retry UX.

### P3 — Performance, Maintainability & Architecture Polish
14. Remove Drift/SQLite packages (`drift`, `sqlite3_flutter_libs`, `drift_dev`) from `pubspec.yaml` and decouple domain models from Drift-generated classes.
15. Make Settings RBAC Matrix interactive (`role_permissions`), fix UI state/form bugs (`FinancialsPage` dropdowns, `PlotEditorDialog` facing, `LeadEditorDialog` fields, `InventoryOperationsPage` `'adjust'` filter, `PosCheckoutReviewView` GST labels, `BookingsPage` installment balance), and centralize automated integration tests against a staging Supabase project.

---

## 18. Final Completion Checklist (Stage B Verification Gate)

- [x] Supabase project `cetsckjwkcvrxkibecxj` live schema, RLS, Edge Functions, Storage, Realtime & Advisors audited via MCP.
- [ ] Remote 8 migrations & 5 Edge Functions pulled into git; live data anomalies (`ledger_entries`, itemless `sales`, `customers.balance`) reconciled.
- [ ] Every screen has a defined Supabase PostgreSQL / RPC / Storage data source (zero hardcoded metrics like `94.5%` HR attendance).
- [ ] Every permanent business operation is persisted & awaited in Supabase before UI confirmation.
- [ ] Zero SQLite/Drift business tables, `AppDatabase`, `SeedData`, `Local*Repository`, or raw `customSelect` queries remain.
- [ ] Zero `SharedPreferences` or local JSON backup persistence of business records remains.
- [ ] Every active employee maps to `auth.users` via `employees.auth_user_id`; zero plaintext PINs or passwords synced to clients.
- [ ] RLS is enabled and forced on 100% of tables; zero `USING (true)` policies remain; employees cannot access peer payroll, attendance, or sales.
- [ ] Admin dashboards, reports, requests, and employee analytics query real workspace-wide Supabase records.
- [ ] `PermissionMatrix` respects all roles (`admin`, `manager`, `cashier`, `field_officer`, `agronomist`) and matches backend RLS.
- [ ] POS sales, returns, soft-voids, purchases, payments, expenses, transfers, quotations, and plot bookings execute inside atomic `SECURITY DEFINER` Postgres RPCs with idempotency keys and row locking.
- [ ] Server-side counters prevent `INV-*`, `HOLD-*`, `QT-*`, `BK-*`, `DO-*` collisions across devices.
- [ ] Financial history is never silently overwritten or deleted (voids/cancellations preserve records with reversals).
- [ ] Stock movements (`stock_movements`) reconcile atomically with `products.stock_qty` and `product_batches`.
- [ ] Product images, business logos, and CRM documents use Supabase Storage HTTPS/signed URLs across devices.
- [ ] Scoped Realtime subscriptions keep Admin and Employee devices synchronized across all 13 modules with clean disposal.
- [ ] Offline state displays an explicit banner and blocks unconfirmed financial mutations without faking success.
- [ ] PayU Edge Functions are committed and `'Simulate Paid'` bypass is removed from production builds.
- [ ] Automated backend-verified E2E, RBAC, concurrency, and failure tests pass cleanly against Supabase.
