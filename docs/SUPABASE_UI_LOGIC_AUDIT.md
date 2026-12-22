# Darvi UI, Logic and Supabase Audit

## Current architecture

The Flutter app now uses Supabase repositories as its data source. The old Drift/SQLite repository files are removed from the working tree, and the dependency factory creates only `Supabase*Repository` implementations. UI state such as cart contents, filters and open dialogs remains in memory, but business records are written to Supabase.

The live project is `darviapp` (`cetsckjwkcvrxkibecxj`, `ap-south-1`). The public schema contains 49 business tables covering identity/workspaces, products/inventory, POS/sales, purchases, parties/ledger, HR/payroll, CRM, plots/bookings, quotations and deliveries. RLS is enabled across the exposed business tables and workspace policies are present for the main workflows.

## Screen and data map

| Area | Screens/routes | Primary tables/RPCs | Status |
|---|---|---|---|
| Auth | `/login` | `employees`, `role_permissions`, `employee-pin-login`, `get_login_directory` | Live; employee identity is now preserved in the session |
| Dashboard | `/home` | `sales`, `products`, `expenses`, `employee_requests`, reports repository | Live Supabase reads; verify role-specific KPI expectations |
| POS | `/pos` | `products`, `customers`, `held_bills`, `create_pos_sale` | Atomic DB sale, payment, stock and ledger path |
| Inventory | `/products`, `/inventory` | `products`, `categories`, `product_batches`, `stock_movements` | Live; stock changes should always use movement APIs |
| Purchases | `/purchases` | `purchase_invoices`, items, suppliers, `create_purchase_invoice` | Live; verify purchase return accounting and duplicate-item handling |
| Parties/financials | `/parties`, `/financials` | `customers`, `suppliers`, `payments`, `ledger_entries`, `accounts` | Live; reconciliation and settlement edge cases remain |
| HR | `/employees`, `/attendance`, `/employee-payouts` | employees, shifts, attendance, leave, payroll, incentives | Live; role/RLS coverage exists |
| CRM/farmlands | `/crm`, `/plots`, `/quotations`, `/bookings`, `/deliveries` | leads, visits, follow-ups, documents, projects, plots, quotations, bookings, deliveries | Live repositories and routes |
| Reports | `/reports`, `/billed-invoices`, `/reports/invoice/:id` | sales/items, products, purchases, ledger, expenses | Live; tax/accounting report completeness remains a product backlog item |
| Settings | `/settings` | workspaces, app_settings, backups, activity logs, role permissions | Cloud-backed; local backup/restore is intentionally disabled |

## Defects fixed in this pass

1. Cashier login previously called the Supabase login flow, then discarded the returned employee/session details and created a synthetic session. Sales could therefore lose the authenticated employee attribution and workspace context. `AppCubit.loginCashier` now retains the returned `AuthSession` and reloads workspace settings.
2. The invoice return UI sent `sale_item_id`, while the live function looked up a row by product id. The database function now uses the sale-item id contract shared by the UI and repository.
3. Returns could be repeated beyond the sold quantity. `sale_items.returned_qty` is now tracked, the function locks and validates each line, and the UI disables quantities already returned. Sale status is `partially_returned` until all lines are returned.
4. Privileged SECURITY DEFINER RPCs are no longer executable by `anon`. `get_login_directory()` remains intentionally available to `anon` because it is required before authentication and returns only safe directory fields.

## Remaining high-priority work

- Replace remaining repository method defaults of `workspaceId = 1` with a single authenticated workspace context; callers currently need to pass the active session workspace consistently.
- Add integration tests that sign in through the employee Edge Function and exercise POS sale, purchase, return, expense and party-payment RPCs against a test workspace.
- Complete accounting semantics for returns: refund/credit settlement policy must be explicit for unpaid, partially paid and overpaid invoices.
- Audit every editor/dialog at widths below 600px with Flutter golden or widget tests; the source has many dense rows and data tables that need bounded scroll/Wrap layouts.
- Remove hard-coded business values from PDF/receipt services and read them from `workspaces`/`app_settings`.
- Review the four RLS-enabled/no-policy tables (`users`, `invoice_counters`, and the two private credential/rate-limit tables). They are currently protected by RLS/no-policy or private schema, but should be documented as internal-only and kept out of direct Data API usage.

## Verification

- Live database migration `harden_sale_returns` applied successfully.
- Live database migration `restrict_security_definer_rpcs` applied successfully.
- Verified `sale_items.returned_qty` exists and `process_sale_return` has the expected five-argument signature.
- Supabase health advisors report no health lints. Security advisors still report the intentional anonymous login-directory function and the expected authenticated execution of transactional SECURITY DEFINER RPCs; those RPCs perform their own session, workspace and permission checks.
- Flutter/Dart binaries are not installed in this environment, so local `flutter analyze` and widget tests could not be executed here.

## Follow-up fixes from dashboard failure

- `plot_bookings` reads now sort by the live `booking_date` column instead of the nonexistent `created_at` column.
- Plot history uses `booking_date` as well.
- All `record_party_payment` callers now send the live RPC keys `p_payment_method` and `p_direction` (`in` for customer receipts, `out` for supplier payments).
- Purchase creation now sends the live `create_purchase_invoice` parameters (`p_paid`) and no longer sends obsolete `p_invoice_no`/`p_paid_amount` keys.
- Quotation PDF generation now reads the active workspace business profile when available instead of always printing a hard-coded company name, GSTIN, address and phone.
