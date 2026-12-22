# Darvi Group Agri Tech — Complete Screens, UI/UX Structure, DB Logic & Upgrade Plan

> **Architecture**: Offline-First Drift (SQLite) + Supabase PostgreSQL (`cetsckjwkcvrxkibecxj`) with Realtime Sync (`SupabaseSyncService`).
> **Scope**: All 22+ UI screens — covering **UI Structure & Overflow Fixes**, **Responsive Design System**, **Role-Based Access (Admin/Manager vs. Employee)**, **DB Persistence & Live Sync**, **Calculations**, and **Recommended Feature Upgrades**.

---

## 1. Global UI/UX & Overflow Audit (Design System Standardization)

### 1.1 Widget System Consolidation (Eliminate Duplication)
Currently `lib/core/widgets/` contains overlapping widget sets (`app_button.dart` vs `buttons.dart`, `app_card.dart` vs `cards.dart`, `app_text_field.dart` vs `fields.dart`, `app_empty_state.dart`/`app_loading_state.dart` vs `states.dart`, plus `darvi_widgets.dart`).
- **Standardization Plan**:
  - Unify on a single canonical design system (`AppColors`, `AppSpacing`, `AppRadii`, `AppTypography`) with consistent 12px/16px card padding, 1px `AppColors.border` strokes, and 8px/12px/16px spacing rhythm.
  - Keep `AppHeader` (`kAppHeaderHeight = 64.0`) as the single global app bar, and `AppStatGrid` (which uses `IntrinsicHeight` + `Row`/`Column`) as the single KPI grid primitive.

### 1.2 Critical Overflow & Layout Hotspots Identified Across Files
1. **Hardcoded Fixed-Width Dialogs & Sheets (Overflow on Mobile `< 480px`)**:
   - **Found in**:
     - `booking_editor_dialog.dart` (`width: 540`)
     - `lead_editor_dialog.dart` (`width: 560`), `site_visit_dialog.dart` (`width: 460`), `crm_page.dart` (`width: 520, height: 400`)
     - `delivery_editor_dialog.dart` (`width: 560`)
     - `plot_editor_dialog.dart` (`width: 520`), `project_editor_dialog.dart` (`width: 520`)
     - `employees_page.dart` (5 dialogs with `width: 420–480`)
     - `financials_page.dart` (5 dialogs with `width: 440`)
     - `parties_page.dart` (3 dialogs with `width: 440`)
     - `purchases_page.dart` (5 dialogs with `width: 360–550`)
     - `products_page.dart` (`width: 380`), `inventory_operations_page.dart` (`width: 360`), `employee_requests_page.dart` (`width: 360`)
     - `pos_batch_selector_dialog.dart` (`width: 480`), `pos_customer_card.dart` (`width: 420`), `pos_held_bills_dialog.dart` (`width: 500`)
   - **Fix Pattern**: Replace fixed `SizedBox(width: X)` / `Container(width: X)` with:
     ```dart
     ConstrainedBox(
       constraints: BoxConstraints(
         maxWidth: 520,
         maxHeight: MediaQuery.sizeOf(context).height * 0.85,
       ),
       child: SingleChildScrollView(child: ...),
     )
     ```
     And use `insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24)` on `AlertDialog` / `Dialog`.

2. **Fixed `childAspectRatio` Grids (Vertical RenderFlex Overflow on Narrow Screens / Large Font Scales)**:
   - **Found in**: `DarviMetricGrid` (`darvi_widgets.dart`) used by `home_dashboard_page.dart` (`1.5`), `employee_payouts_page.dart` (`1.5`), `billed_invoices_analytics_page.dart` (`1.75 / 1.85`); plus `pos_workspace_view.dart` (`0.74`), `products_page.dart` (`0.72`), `employee_attendance_calendar_view.dart` (`1.15`).
   - **Fix Pattern**:
     - For KPI / Metric grids: Replace `GridView.builder(childAspectRatio: ...)` inside `DarviMetricGrid` with `AppStatGrid`'s `IntrinsicHeight` + `Row` layout so cards expand naturally with text scaling and never overflow.
     - For Product/POS grids: Use `SliverGridDelegateWithMaxCrossAxisExtent` with `mainAxisExtent` (bounded card height) and `maxLines: 2, overflow: TextOverflow.ellipsis` on titles.

3. **DataTable Row Height Clipping & Horizontal Crowding**:
   - **Found in**: `AppDataTable` (`app_data_table.dart`) sets `dataRowMaxHeight: 60` and pages pass `minWidth: 650..980`.
   - **Fix Pattern**: Increase `dataRowMaxHeight: double.infinity` (or `76`) when cells contain stacked title+subtitle or badges, wrap cell `Text` with `overflow: TextOverflow.ellipsis`, and on `< 720px` viewports render clean mobile summary cards (`DarviContentCard`) instead of wide tables.

4. **Header Actions & Sub-Tab Crowding on Mobile (`< 600px`)**:
   - **Found in**: `employees_page.dart`, `financials_page.dart`, `purchases_page.dart`, `settings_page.dart`.
   - **Fix Pattern**: Limit `AppHeader.actions` to at most 2 primary icon/compact buttons on `< 600px` (moving secondary actions into a `PopupMenuButton` or sticky bottom action bar), and wrap all sub-tab chip rows in `SingleChildScrollView(scrollDirection: Axis.horizontal)` with `EdgeInsets.symmetric(horizontal: 16)`.

---

## 2. Global Architecture & Live DB Sync Flow

### 2.1 Dual-Store Persistence Pattern
1. **Local Primary Store (Drift SQLite)**: Every screen reads from and writes to local SQLite first (`AppDatabase`) for instant offline responsiveness.
2. **Remote Cloud Store (Supabase Postgres)**: Repositories push mutations via `SupabaseSyncService`, resolving local SQLite auto-increment IDs to Supabase IDs using stable business keys:
   - `employees` -> `employee_code`
   - `products` -> `sku`
   - `categories` -> `name`
   - `sales` -> `invoice_no`
   - `accounts` -> `name`
   - `customers` / `leads` -> `phone` (or `name` for Walk-in)
   - `projects` -> `code` | `plots` -> `unique_plot_id`
3. **Live Realtime Hydration**: `SupabaseSyncService.startRealtimeSync()` subscribes to `postgres_changes` across 29 tables, debounces (`500ms`), hydrates local SQLite (`hydrateFromRemote()`), and broadcasts table names on `SupabaseSyncService.onTableChanged` so active Cubits & pages auto-reload live.

### 2.2 Clean Data & No-Duplicate Guarantees
- **No Dummy Employees**: `SeedData` seeds only `ADMIN001` as an offline fallback; `CSH001`/`MGR001` dummy records are not seeded and are cleaned up on hydration if absent from Supabase.
- **No Dummy CRM/Bell Data**: `_cleanupDummyCrmAndBellData()` removes legacy sample leads, follow-ups, and site visits.
- **Unique Key Upserts**: Sync uses `sku`, `employee_code`, `invoice_no`, `hold_no`, `unique_plot_id`, and `(employee_id, month, year)` to prevent duplicate rows across devices.

---

## 3. Core Financial, Tax, Stock & Incentive Calculations

### 3.1 POS Billing & GST Calculation (`MoneyCalculator` + `LocalSalesRepository`)
- **Line Net Total**: $\text{Line Net} = (\text{Unit Price} \times \text{Qty}) - \text{Line Discount}$
- **GST Split**: `cgst_total = tax / 2`, `sgst_total = tax / 2` (or `igst_total` for inter-state), `round_off = round(grandTotal) - rawGrandTotal`, `change_amount = max(0, paid - total)`.
- **Double-Entry Ledger Posting on Sale**:
  - **Debit**: Payment Asset Account (`Cash` / `Bank` / `UPI`) for `paid` amount.
  - **Credit**: Sales Revenue (`total`), GST Output Liability (`tax_total`).
  - If `paid < total` (credit sale): **Debit** Customer Receivable (`total - paid`) and increment `customers.outstanding_balance`.

### 3.2 Dynamic Product-Sold & Incentive Calculation (`LocalSalesRepository` + `LocalEmployeeRepository`)
1. **Per-Sale Auto-Claim (at POS Checkout)**:
   - Evaluates active `incentive_rules` in priority order:
     1. Employee + Product rule (`target_product_id == item.productId && employee_id == employeeId`)
     2. Product-wide rule (`target_product_id == item.productId && employee_id == null`)
     3. Category rule (`target_category_id == product.categoryId`)
     4. Global revenue/bonus rule (`target_product_id == null && target_category_id == null && netRevenue >= threshold_amount`)
   - **Fixed per unit**: $\text{Incentive} = \text{reward\_rate} \times \text{qty}$
   - **Percentage**: $\text{Incentive} = \text{itemNetTotal} \times \frac{\text{reward\_rate}}{100}$
   - Inserts into `incentive_claims` (`status = 'approved'`) and syncs to Supabase via `pushIncentiveClaim` (resolving `employee_code` & `invoice_no`).
2. **Dynamic Attribution & Units Sold Summary (`calculateSalesAttributed` & `getEmployeeIncentiveSummary`)**:
   - Joins `sale_items` with `sales` (`status = 'completed'` vs `'returned'`) and `products`.
   - Computes `unitsSold`, `netRevenue`, `productBreakdown` (`productName`, `sku`, `unitsSold`, `revenue`, `incentiveEarned`), `incentiveEarned`, `incentivePaid`, and `incentiveApprovedUnpaid`.
3. **Return Reversal**:
   - Returning/canceling an invoice reverses pending/approved claims to `'rejected'` and paid claims to `'reversed'` with offsetting double-entry ledger entries, syncing status back to Supabase.

### 3.3 Monthly Payroll Calculation (`LocalEmployeeRepository`)
$$\text{Net Salary} = (\text{Basic Salary} + \text{Incentive Amount} + \text{Allowances}) - \text{Deductions}$$
- **Auto-Fill**: Run Payroll dialog auto-loads `unitsSoldMonth` and `incentiveEarnedMonth` for the selected `(month, year)`.
- **Disbursement Double-Entry**: Debit Salary Expense (`party_type = 'employee'`), Credit Asset Account (`Cash`/`Bank`/`UPI`), and sync `payroll_records` to Supabase.

---

## 4. Screen-by-Screen UI Structure, Overflow Fixes, DB Logic & Upgrade Plan

### 4.1 Login & App Shell (`login_page.dart` `/login`, `app_shell_page.dart`)
- **DB Tables**: `employees`, `users`, `user_activity_logs`, `app_settings`, plus badge counts from `products`, `employee_requests`, `leave_requests`, `payroll_records`, `incentive_claims`.
- **UI Structure & Overflow Fixes**:
  - `login_page.dart` already bounds width (`maxWidth: 440`); wrap body in `SafeArea` + `SingleChildScrollView` so soft keyboard never causes bottom overflow on small phones.
  - `app_shell_page.dart` right-side drawer + mobile `NavigationBar` (4 role tabs + Menu): ensure drawer header text uses `maxLines: 1, overflow: TextOverflow.ellipsis` and `Badge` labels stay compact (`99+`).
- **Upgrades**: Biometric quick-unlock, offline sync queue status pill in drawer header.

---

### 4.2 Home Dashboard (`home_dashboard_page.dart` — `/home`)
- **DB Tables**: `sales`, `sale_items`, `products`, `expenses`, `incentive_claims`, `employee_requests`, `leave_requests`.
- **UI Structure & Overflow Fixes**:
  - Replace `DarviMetricGrid(childAspectRatio: 1.5)` in the employee KPI section with `AppStatGrid` (`IntrinsicHeight`) so 3-line cards (`title + value + subtitle`) never overflow on 360px screens or large font scales.
  - Make `DashboardQuickActions` wrap cleanly (`Wrap` or 2-column responsive grid) instead of horizontal `Row` overflow.
  - Give `DashboardChartsSection` a responsive height (`220` mobile, `280` desktop) with rotated/abbreviated X-axis labels so `fl_chart` labels never collide.
- **Employee vs. Admin Logic & Upgrades**:
  - **Admin**: Store-wide Today/Month Sales, Net Profit, Low Stock, Sales Trend, Top Products, Activity Feed.
  - **Employee**: Live **Units Sold (Month & All-time)**, **Incentives Earned (Month & All-time)**, **My Month Sales**, **Bills Completed**, plus Quick Actions (`New Bill`, `My Payouts`).
  - **Upgrade**: Add **"Next Best Action"** velocity alerts (e.g., *"Stock out in 3 days"*) and a **Monthly Sales Target Progress Bar**.

---

### 4.3 POS Billing (`pos_page.dart` + `pos_*` widgets — `/pos`)
- **DB Tables**: `products`, `categories`, `customers`, `accounts`, `sales`, `sale_items`, `stock_movements`, `ledger_entries`, `incentive_rules`, `incentive_claims`, `held_bills`, `payment_transactions`.
- **UI Structure & Overflow Fixes**:
  - `pos_workspace_view.dart` (`childAspectRatio: 0.74`): switch to `mainAxisExtent: 215` (with `maxLines: 2, overflow: TextOverflow.ellipsis` on product name) so cards never clip price/stock badges on narrow tablets/phones.
  - `pos_batch_selector_dialog.dart` (`width: 480`), `pos_customer_card.dart` (`width: 420`), `pos_held_bills_dialog.dart` (`width: 500`): replace fixed `width` with `ConstrainedBox(maxWidth: ...)` + `SingleChildScrollView`.
  - `pos_header.dart`: collapse secondary buttons (Hold Bill, Recall, Discount) into a clean horizontal scroll or overflow menu on `< 600px`.
  - `cart_item_tile.dart`: use `Expanded` on item title and compact `DarviQuantityStepper` so long plant names never push the stepper off-screen.
- **Upgrades**: Live **Cart Incentive Preview** badge before checkout + **Multi-Tender Split Payment** (Cash + UPI).

---

### 4.4 Products & Inventory Operations (`products_page.dart` `/products`, `inventory_operations_page.dart` `/inventory`)
- **DB Tables**: `products`, `categories`, `product_batches`, `stock_movements`, `suppliers`.
- **UI Structure & Overflow Fixes**:
  - `products_page.dart` (`childAspectRatio: 0.72` & dialog `width: 380` & table `minWidth: 860`): use `mainAxisExtent` on product cards, `ConstrainedBox(maxWidth: 440)` on dialogs, and card list fallback on `< 720px`.
  - `inventory_operations_page.dart` (3 tables `minWidth: 780..840`, dialog `width: 360`): add horizontal `SingleChildScrollView` around filter chips and responsive `ConstrainedBox` on adjustment/inward dialogs.
- **Upgrades**: Sales-velocity **Safety Stock** alerts + hydrate `product_batches` & `stock_movements` in `SupabaseSyncService`.

---

### 4.5 Purchases & Suppliers (`purchases_page.dart` — `/purchases`)
- **DB Tables**: `purchase_invoices`, `purchase_invoice_items`, `purchase_returns`, `purchase_return_items`, `suppliers`, `products`, `stock_movements`, `ledger_entries`.
- **UI Structure & Overflow Fixes**:
  - 5 dialogs have hardcoded `width: 360..550` (`purchases_page.dart:1076, 1208, 1402, 2033, 2102`) — convert all to `ConstrainedBox(maxWidth: 550)` + `SingleChildScrollView`.
  - Invoice line-item editor rows: stack Qty/Rate/GST into 2 clean rows on `< 600px` instead of squeezing 5 inputs into one `Row`.
- **Upgrades**: Sync `purchase_invoice_items` & `purchase_return_items` to Supabase.

---

### 4.6 Parties (`parties_page.dart` — `/parties`) & Financials (`financials_page.dart` — `/financials`)
- **DB Tables**: `customers`, `suppliers`, `accounts`, `payments`, `party_payment_allocations`, `ledger_entries`, `expenses`.
- **UI Structure & Overflow Fixes**:
  - `parties_page.dart`: 3 dialogs with `width: 440` and 2 tables with `minWidth: 980` — make dialogs responsive with `ConstrainedBox(maxWidth: 440)` and show mobile ledger cards below `720px`.
  - `financials_page.dart`: 5 dialogs with `width: 440` and 4 tables with `minWidth: 800..840` — wrap sub-tabs in horizontal scroll, use `AppStatGrid` for cash/bank/UPI account balances, and make transfer/expense dialogs scrollable.
- **Upgrades**: Receivable/Payable **Aging Buckets (0–30, 31–60, 61–90+ days)** and full Supabase sync for collections, payouts, transfers, and expense edits.

---

### 4.7 Employees, Attendance, Payroll & Incentives (`employees_page.dart` — `/employees`, `/attendance`)
- **DB Tables**: `employees`, `shifts`, `attendances`, `leave_requests`, `holidays`, `payroll_records`, `sales_targets`, `incentive_rules`, `incentive_claims`, `employee_audit_logs`, `sales`, `sale_items`.
- **UI Structure & Overflow Fixes**:
  - 6 `AppDataTable`s (`minWidth: 800..950`) and 5 dialogs (`width: 420..480`) + `employee_attendance_calendar_view.dart` (`childAspectRatio: 1.15`):
    - Ensure calendar grid cells use `Expanded` / bounded padding so day numbers + status dots never overflow on 360px screens.
    - Replace fixed dialog widths (`420..480`) with `ConstrainedBox(maxWidth: 480)` + `SingleChildScrollView`.
    - Wrap `_payrollNavIndex` and `_incentivesNavIndex` action chips in `SingleChildScrollView(scrollDirection: Axis.horizontal)` so chip rows never clip.
    - Attribution Calculator stat pills: already uses `Wrap`, keep consistent spacing.
- **Upgrades**: Tiered commission slabs, staff leaderboard by Units Sold & Net Revenue, and vesting/clawback tracking.

---

### 4.8 Employee Payouts & Requests (`employee_payouts_page.dart` `/employee-payouts`, `employee_requests_page.dart`, `admin_requests_page.dart`)
- **DB Tables**: `payroll_records`, `incentive_claims`, `incentive_rules`, `sales`, `sale_items`, `products`, `employee_requests`.
- **UI Structure & Overflow Fixes**:
  - `employee_payouts_page.dart`: replace `DarviMetricGrid(childAspectRatio: 1.5)` with `AppStatGrid` (`IntrinsicHeight`) so the 3 KPI cards (**Units Sold**, **Incentives Earned**, **Total Paid Salary**) adapt cleanly on 360px phones without vertical overflow.
  - `employee_requests_page.dart`: replace `width: 360` QR/preview dialog with `ConstrainedBox(maxWidth: 380)` + `SingleChildScrollView`.
  - `admin_requests_page.dart`: ensure long item lists inside approval cards are bounded/expandable (`ExpansionTile` or capped preview).
- **Upgrades**: Interactive **Commission Simulator** in `EmployeePayoutsPage`.

---

### 4.9 Plots, CRM, Quotations, Bookings & Deliveries
| Screen | Files | Overflow Hotspots Found | UI & Structural Fix |
| :--- | :--- | :--- | :--- |
| **Plots** | `plots_page.dart`, `plot_editor_dialog.dart`, `project_editor_dialog.dart` | `width: 520` on both dialogs | `ConstrainedBox(maxWidth: 520)` + `SingleChildScrollView`; responsive plot grid (`SliverGridDelegateWithMaxCrossAxisExtent`) |
| **CRM** | `crm_page.dart`, `lead_editor_dialog.dart`, `site_visit_dialog.dart`, `lead_detail_sheet.dart` | `width: 520, height: 400`, `width: 560`, `width: 460` | Responsive `ConstrainedBox` + `SingleChildScrollView`; clean stage filter chips in horizontal scroll |
| **Quotations** | `quotations_page.dart`, `quotation_editor_dialog.dart`, `quotation_detail_sheet.dart` | `maxWidth: 680` (good) — inner line-item `Row`s can crowd on mobile | Stack line-item Qty/Price/Discount into 2 rows on `< 600px` |
| **Bookings** | `bookings_page.dart`, `booking_editor_dialog.dart`, `booking_detail_sheet.dart` | `width: 540` on `booking_editor_dialog.dart` | `ConstrainedBox(maxWidth: 540)` + `SingleChildScrollView`; installment timeline cards with status badges |
| **Deliveries** | `deliveries_page.dart`, `delivery_editor_dialog.dart`, `delivery_detail_sheet.dart` | `width: 560` on `delivery_editor_dialog.dart` | `ConstrainedBox(maxWidth: 560)` + `SingleChildScrollView`; status stepper chips |

- **Upgrades**: Kanban drag-and-drop pipeline in `CrmPage`, automated Buyer-to-Plot matchmaker, and full Supabase hydration for `site_visits`, `lead_activities`, `crm_follow_ups`, `crm_documents`.

---

### 4.10 Reports, Billed Invoices, Invoice Detail & Settings
- **DB Tables**: `sales`, `sale_items`, `products`, `categories`, `incentive_claims`, `expenses`, `plots`, `plot_bookings`, `ledger_entries`, `workspaces`, `app_settings`, `role_permissions`, `backup_records`, `user_activity_logs`.
- **UI Structure & Overflow Fixes**:
  - `billed_invoices_analytics_page.dart`: replace `DarviMetricGrid(childAspectRatio: ...)` with `AppStatGrid` (`IntrinsicHeight`); ensure filter bar (`Employee`, `Category`, `DateRange`, `Sort`) uses `Wrap` with bounded field widths (`minWidth: 150, maxWidth: 220`).
  - `reports_page.dart` (5 tables `minWidth: 650..950`): ensure all report tabs use mobile summary cards `< 720px` and scrollable `AppDataTable` on desktop.
  - `settings_page.dart` (3 tables `minWidth: 700..750`, `maxWidth: 520` on PIN reset): wrap `_SettingsSubTabs` in horizontal `SingleChildScrollView`, and ensure `PermissionMatrix` `DataTable` is wrapped in both horizontal and vertical scroll containers cleanly.
- **Upgrades**: GSTR-1 / GSTR-3B export in `ReportsPage` and cloud `backup_records` sync in `SettingsPage`.
