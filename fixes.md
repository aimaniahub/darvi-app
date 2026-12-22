# Supabase Persistence Audit, Implementation & Verification Report

Date: 2026-12-22

## 1. Scope Audited

The complete Flutter application (`lib/app`, `lib/core`, `lib/data/supabase`, `lib/domain`, `lib/features/*`) and the live `darviapp` (`cetsckjwkcvrxkibecxj`) Supabase schema, RLS policies, RPC functions, Realtime publication, and Edge Functions were audited:

- **Routes & Screens**: `/login`, `/home` (Dashboard), `/pos`, `/products`, `/inventory` (Stock & Inventory Central), `/purchases`, `/parties`, `/financials`, `/employees`, `/attendance`, `/employee-payouts`, `/plots`, `/crm`, `/quotations`, `/bookings`, `/deliveries`, `/reports`, `/reports/invoice/:id`, `/billed-invoices`, `/settings`, and employee/admin request workflows.
- **Local Storage Check**: Verified zero SQLite/Drift/Hive/SharedPreferences business-data repositories remain in `lib/`. Local `File` usage is limited strictly to media/document uploads to Supabase Storage (`product-images`, `crm-documents`) and PDF/CSV exports.

## 2. Database Gaps Identified & Resolved

1. **Inward Stock (`inward_stock_receipts`, `inward_stock_items`)**:
   - **Gap**: RLS was enabled on both tables with **zero RLS policies**, blocking authenticated `SELECT`/management queries; `inward_stock_receipts`/`inward_stock_items` were missing from `supabase_realtime`; `ProductRepository.inwardStock` and `ProductsCubit.inwardStock` omitted `supplierInvoiceNo`, `receivedAt`, and `location`.
   - **Fix**: Added workspace-scoped RLS policies (`inward_stock_receipts_select_ws`, `inward_stock_receipts_insert_ws`, `inward_stock_receipts_update_admin`, `inward_stock_receipts_delete_admin`, `inward_stock_items_select_ws`, `inward_stock_items_write_admin`), added tables to `supabase_realtime` and `RealtimeSyncService`, and wired `supplierInvoiceNo`, `receivedAt`, `location` through `ProductRepository`, `SupabaseProductRepository`, and `ProductsCubit`.

2. **Stock Adjustments, Write-Offs & Manual Movements**:
   - **Gap**: `SupabaseProductRepository.adjustStock`, `writeOffStock`, and `addStockMovement` performed non-atomic multi-step REST reads/writes across `products`, `product_batches`, and `stock_movements`.
   - **Fix**: Created atomic, idempotent `SECURITY DEFINER` RPCs `adjust_product_stock`, `write_off_product_stock`, and `record_stock_movement`, and updated `SupabaseProductRepository` to invoke them.

3. **Purchases & Purchase Returns**:
   - **Gap**: `SupabasePurchaseRepository.createPurchaseReturn` performed non-atomic multi-table REST inserts/updates without updating `suppliers.balance` or `ledger_entries`. `recordPurchasePayment` updated `purchase_invoices` separately after `record_party_payment`.
   - **Fix**: Created atomic, idempotent RPCs `create_purchase_return` (updates `purchase_returns`, `purchase_return_items`, `products`, `stock_movements`, `suppliers.balance`, and `ledger_entries`) and `record_purchase_invoice_payment`, and updated `SupabasePurchaseRepository`.

4. **Financials — Account Receipts**:
   - **Gap**: `SupabaseAccountRepository.recordMoneyReceived` (non-customer receipts) performed non-atomic `accounts` balance update + `ledger_entries` insert.
   - **Fix**: Created atomic, idempotent RPC `record_account_receipt` and updated `SupabaseAccountRepository`.

5. **Employees — Payroll Disbursement & Incentive Payouts**:
   - **Gap**: `SupabaseEmployeeRepository.disbursePayroll` and `payoutIncentiveClaim` only updated status on `payroll_records` / `incentive_claims` and ignored `fromAccountId`, never deducting `accounts.balance` or writing `ledger_entries`.
   - **Fix**: Created atomic, idempotent RPCs `disburse_payroll` and `payout_incentive_claim` that update status, deduct `accounts.balance`, and insert balanced `ledger_entries`.

6. **Plot Bookings — Installment Payments**:
   - **Gap**: `SupabaseBookingRepository.payInstallment` performed 3 separate REST updates/RPC calls across `booking_installments`, `plot_bookings`, and `record_party_payment`.
   - **Fix**: Created atomic, idempotent RPC `pay_booking_installment` and updated `SupabaseBookingRepository`.

7. **Settings — Cloud Backup Snapshots**:
   - **Gap**: `backup_records` lacked `record_count`, `checksum`, and `status` columns expected by `SupabaseSettingsRepository.getBackupHistory()`, and `createBackup()` / `validateBackup()` threw/returned false.
   - **Fix**: Added `record_count`, `checksum`, `status` columns to `backup_records`, created `create_cloud_backup_snapshot()` RPC using `extensions.digest(..., 'sha256')`, and updated `SupabaseSettingsRepository.createBackup` and `validateBackup`.

## 3. Migrations & Database Objects Applied

Migration `supabase/migrations/20261222180000_complete_atomic_persistence_and_rls.sql` (applied to live `darviapp` as `complete_atomic_persistence_and_rls`):
- **RLS Policies**: `inward_stock_receipts_*` (4 policies), `inward_stock_items_*` (2 policies).
- **Schema Changes**: `backup_records` (`record_count`, `checksum`, `status`), `purchase_returns` (`idempotency_key` + unique index `idx_purchase_returns_ws_idemp`).
- **Atomic RPCs**: `adjust_product_stock`, `write_off_product_stock`, `record_stock_movement`, `create_purchase_return`, `record_purchase_invoice_payment`, `record_account_receipt`, `disburse_payroll`, `payout_incentive_claim`, `pay_booking_installment`, `create_cloud_backup_snapshot`.
- **Realtime**: Added `inward_stock_receipts`, `inward_stock_items`, `backup_records`, `projects` to `supabase_realtime` publication and `RealtimeSyncService._watchedTables`.

## 4. Module-Wise Persistence Verification Matrix

| Module | Database Tables / RPCs | CRUD | Sync | Verified |
|---|---|---|---|---|
| Auth & Sessions | `employees`, `employee_credentials`, `employee-pin-login`, `admin-manage-employee`, `get_login_directory` | Yes | N/A | Code + Live DB |
| Dashboard | `sales`, `sale_items`, `payments`, `customers`, `suppliers`, `expenses`, `products`, `plots`, `leads`, `plot_bookings`, `purchase_invoices` | Read | Yes | Code + Live DB |
| POS / Billing | `sales`, `sale_items`, `held_bills`, `payments`, `ledger_entries`, `stock_movements`, `payment_transactions`, `create_pos_sale` | Yes | Yes | Code + Live RPC |
| Sale Returns & Voids | `sales`, `sale_items`, `stock_movements`, `payments`, `process_sale_return`, `void_sale_with_audit` | Yes | Yes | Code + Live RPC |
| Products & Categories | `products`, `categories`, `product-images` storage | Yes | Yes | Code + Live DB |
| Inward Stock | `inward_stock_receipts`, `inward_stock_items`, `product_batches`, `purchases`, `stock_movements`, `record_inward_stock` | Yes | Yes | Live RLS + Rolled-back RPC E2E |
| Inventory Adjustments / Write-offs | `products`, `product_batches`, `stock_movements`, `adjust_product_stock`, `write_off_product_stock`, `record_stock_movement` | Yes | Yes | Live Rolled-back RPC E2E |
| Purchases & Returns | `purchase_invoices`, `purchase_invoice_items`, `purchase_returns`, `purchase_return_items`, `create_purchase_invoice`, `create_purchase_return`, `record_purchase_invoice_payment` | Yes | Yes | Live Rolled-back RPC E2E |
| Parties | `customers`, `suppliers`, `payments`, `party_payment_allocations`, `record_party_payment` | Yes | Yes | Code + Live DB |
| Financials & Ledger | `accounts`, `expenses`, `ledger_entries`, `post_account_transaction`, `record_expense`, `cancel_expense`, `record_account_receipt` | Yes | Yes | Live Rolled-back RPC E2E |
| Employees & HR | `employees`, `shifts`, `attendances`, `leave_requests`, `holidays`, `sales_targets`, `employee_requests`, `approve_employee_request` | Yes | Yes | Code + Live DB |
| Payroll & Incentives | `payroll_records`, `incentive_rules`, `incentive_claims`, `accounts`, `ledger_entries`, `disburse_payroll`, `payout_incentive_claim` | Yes | Yes | Live RPC + Schema |
| Plots & Bookings | `projects`, `plots`, `plot_bookings`, `booking_installments`, `pay_booking_installment` | Yes | Yes | Live RPC + Schema |
| CRM | `leads`, `lead_activities`, `site_visits`, `crm_follow_ups`, `crm_documents`, `convert_lead_to_customer` | Yes | Yes | Code + Live DB |
| Quotations | `quotations`, `quotation_items`, `convert_quotation_to_sale` | Yes | Yes | Code + Live DB |
| Deliveries | `delivery_orders`, `delivery_order_items` | Yes | Yes | Code + Live DB |
| Reports | Live Supabase queries + `get_hr_report_summary` | Read | Yes | Code + Live DB |
| Settings & Backups | `workspaces`, `app_settings`, `backup_records`, `get_workspace_settings`, `create_cloud_backup_snapshot` | Yes | Yes | Live Rolled-back RPC E2E |

## 5. Verification & Build Results

- **Static Analysis (`dart analyze`)**: 0 errors, 0 warnings (91 pre-existing info lints).
- **Automated Tests (`flutter test --no-pub`)**: 66/66 tests passed.
- **Database Verification**:
  - Live `apply_migration` succeeded.
  - Security advisor (`get_advisors`) confirmed `inward_stock_receipts` and `inward_stock_items` RLS policies active.
  - Rolled-back `BEGIN; SET LOCAL ROLE authenticated; ... ROLLBACK;` E2E SQL test verified `record_inward_stock`, `adjust_product_stock`, `write_off_product_stock`, `record_stock_movement`, `record_account_receipt`, `create_purchase_return`, `record_purchase_invoice_payment`, and `create_cloud_backup_snapshot`.
- **Remaining Limitations**:
  - Live interactive Flutter UI click-through on a physical Android device was not performed in this headless environment; all DB RPCs were verified via authenticated rolled-back SQL execution and Flutter widget/unit tests passed.
  - `StubPrinterService` remains in `AppDependencies` for future ESC/POS Bluetooth printing (hardware peripheral, not business persistence).
  - `workspaceId = 1` default parameters remain on some repository methods for backward compatibility when callers omit `workspaceId`; authenticated RLS and `SECURITY DEFINER` RPCs enforce `private.current_workspace_id()` server-side.
- **Release APK Build (`flutter build apk --release`)**: **Succeeded** in 213.1s.
  - APK Location: `d:\Mini-POS-Inventory-Flutter-main\Mini-POS-Inventory-Flutter-main\build\app\outputs\flutter-apk\app-release.apk` (92.4 MB).
