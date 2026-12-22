# Phase 2 — Stage 2.6: Complete RLS Policy Matrix (50 `public` Tables + `private` Schema)

> **Database**: `cetsckjwkcvrxkibecxj` (`darviapp`, PostgreSQL `17.12.0.000`)  
> **Identity Helpers**: `private.current_employee_id()`, `private.current_workspace_id()`, `private.current_employee_role()`, `private.has_permission(module, action)` (all fail closed for `anon`, inactive employees, or unmapped `auth.uid()`).

---

## 1. Private Schema (Never Exposed to `anon` or `authenticated`)

| Schema.Table | RLS | Access |
|---|---|---|
| `private.employee_credentials` | `ENABLE + FORCE` | `service_role` only; zero grants to `PUBLIC`, `anon`, `authenticated` |
| `private.auth_rate_limits` | `ENABLE + FORCE` | `service_role` only; zero grants to `PUBLIC`, `anon`, `authenticated` |

---

## 2. Public Tables Policy Matrix (7 Batches — 50 Tables)

| Batch | Table | Ownership Path | `SELECT` | `INSERT` | `UPDATE` | `DELETE` |
|---|---|---|---|---|---|---|
| **1** | `workspaces` | `id` | `id = current_workspace_id()` | Denied (admin/seed) | `admin` in workspace | Denied |
| **1** | `employees` | `workspace_id` | `workspace_id = current_workspace_id()` | `admin` in workspace (or `service_role`) | `admin` in workspace (or `service_role`) | Denied (deactivate via `admin-manage-employee`) |
| **1** | `users` | `workspace_id` | Denied (`service_role` only) | Denied | Denied | Denied |
| **2** | `shifts` | `workspace_id` | `workspace_id = current_workspace_id()` | `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `holidays` | `workspace_id` | `workspace_id = current_workspace_id()` | `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `incentive_rules` | `workspace_id` | `workspace_id = current_workspace_id()` | `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `attendances` | `workspace_id`, `employee_id` | Self OR `admin`/`manager`/`attendance:view` | Self OR `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `leave_requests` | `workspace_id`, `employee_id` | Self OR `admin`/`manager` | Self OR `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `employee_requests` | `workspace_id`, `employee_id` | Self OR `admin`/`manager` | Self OR `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `incentive_claims` | `workspace_id`, `employee_id` | Self OR `admin`/`manager`/`payroll:view` | Self OR `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `payroll_records` | `workspace_id`, `employee_id` | Self (`employee_id = current_employee_id()`) OR `admin`/`payroll:approve` | `admin`/`payroll:edit` | `admin`/`payroll:edit` | `admin` |
| **2** | `sales_targets` | `workspace_id`, `employee_id` | Self OR `admin`/`manager` | `admin`/`manager` | `admin`/`manager` | `admin` |
| **2** | `employee_audit_logs` | `workspace_id` | `admin` in workspace | `service_role` / `admin` | Denied (immutable) | Denied (immutable) |
| **3** | `customers` | `workspace_id` | `workspace_id = current_workspace_id()` | `parties:create` or `pos:create` | `parties:edit` or `pos:create` | `admin` |
| **3** | `leads` | `workspace_id` | `crm:view` / `admin` / `manager` / `field_officer` / `agronomist` | Same | Same | `admin`/`manager` |
| **3** | `site_visits` | `workspace_id` | Same as `leads` | Same | Same | `admin`/`manager` |
| **3** | `lead_activities` | `workspace_id` | Same as `leads` | Same | Same | `admin`/`manager` |
| **3** | `crm_follow_ups` | `workspace_id` | Same as `leads` | Same | Same | `admin`/`manager` |
| **3** | `crm_documents` | `workspace_id` | Same as `leads` | Same | Same | `admin`/`manager` |
| **4** | `categories` | `workspace_id` | `workspace_id = current_workspace_id()` | `products:create` / `admin` / `manager` | `products:edit` / `admin` / `manager` | `admin` |
| **4** | `products` | `workspace_id` | `workspace_id = current_workspace_id()` | `products:create` / `admin` / `manager` | `products:edit` / `admin` / `manager` | `admin` |
| **4** | `product_batches` | `workspace_id` | `workspace_id = current_workspace_id()` | `inventory:create` / `purchases:create` / `admin` / `manager` | `inventory:edit` / `pos:create` / `admin` / `manager` | `admin` |
| **4** | `stock_movements` | `workspace_id` | `workspace_id = current_workspace_id()` | `inventory:create` / `pos:create` / `purchases:create` / `admin` / `manager` | Denied (immutable) | Denied (immutable) |
| **4** | `suppliers` | `workspace_id` | `workspace_id = current_workspace_id()` | `parties:create` / `purchases:create` / `admin` / `manager` | `parties:edit` / `admin` / `manager` | `admin` |
| **4** | `purchases` | `workspace_id` | `purchases:view` / `admin` / `manager` | `purchases:create` / `admin` / `manager` | `purchases:edit` / `admin` / `manager` | `admin` |
| **4** | `purchase_invoices` | `workspace_id` | `purchases:view` / `admin` / `manager` | `purchases:create` / `admin` / `manager` | `purchases:edit` / `admin` / `manager` | `admin` |
| **4** | `purchase_invoice_items` | via `purchase_invoices.workspace_id` | Parent workspace match + `purchases:view` | Parent workspace match + `purchases:create` | Parent workspace match + `purchases:edit` | `admin` |
| **4** | `purchase_returns` | `workspace_id` | `purchases:view` / `admin` / `manager` | `purchases:create` / `admin` / `manager` | `purchases:edit` / `admin` / `manager` | `admin` |
| **4** | `purchase_return_items` | via `purchase_returns.workspace_id` | Parent workspace match + `purchases:view` | Parent workspace match + `purchases:create` | Parent workspace match + `purchases:edit` | `admin` |
| **5** | `sales` | `workspace_id`, `employee_id` | Self OR `admin`/`manager`/`reports:view` | `pos:create` (with own `employee_id` unless admin/manager) | `admin`/`manager` | Denied (use soft-void) |
| **5** | `sale_items` | via `sales.workspace_id` | Parent `sales` access | Parent `sales` + `pos:create` | `admin`/`manager` | Denied |
| **5** | `held_bills` | `workspace_id`, `employee_id` | Self OR `admin`/`manager` | Self (`pos:create`) | Self OR `admin`/`manager` | Self OR `admin`/`manager` |
| **5** | `accounts` | `workspace_id` | `workspace_id = current_workspace_id()` | `financials:create` / `admin` | `financials:edit` / `admin` | Denied |
| **5** | `payments` | `workspace_id` | `financials:view` / `parties:view` / `admin` / `manager` | `financials:create` / `pos:create` / `parties:edit` / `admin` | `admin`/`manager` | Denied |
| **5** | `party_payment_allocations` | via `payments.workspace_id` | Parent `payments` workspace | Parent `payments` workspace + `financials:create`/`parties:edit` | `admin` | Denied |
| **5** | `ledger_entries` | `workspace_id` | `financials:view` / `reports:view` / `admin` / `manager` | `financials:create` / `pos:create` / `admin` | Denied (immutable) | Denied (immutable) |
| **5** | `expenses` | `workspace_id` | `financials:view` / `admin` / `manager` | `financials:create` / `admin` / `manager` | `financials:edit` / `admin` / `manager` | Denied (soft-cancel) |
| **5** | `payment_transactions` | `workspace_id` | `workspace_id = current_workspace_id()` | Denied (`service_role` only) | Denied (`service_role` only) | Denied |
| **5** | `invoice_counters` | `workspace_id` | Denied (`service_role`/RPC only) | Denied | Denied | Denied |
| **6** | `projects` | `workspace_id` | `workspace_id = current_workspace_id()` | `plots:create` / `admin` / `manager` | `plots:edit` / `admin` / `manager` | `admin` |
| **6** | `plots` | `workspace_id` | `workspace_id = current_workspace_id()` | `plots:create` / `admin` / `manager` | `plots:edit` / `admin` / `manager` | `admin` |
| **6** | `quotations` | `workspace_id` | `quotations:view` / `admin` / `manager` | `quotations:create` / `admin` / `manager` | `quotations:edit` / `admin` / `manager` | `admin` |
| **6** | `quotation_items` | via `quotations.workspace_id` | Parent `quotations` access | Parent `quotations` + `quotations:create` | Parent `quotations` + `quotations:edit` | `admin` |
| **6** | `plot_bookings` | `workspace_id` | `plots:view` / `admin` / `manager` | `plots:create` / `admin` / `manager` | `plots:edit` / `admin` / `manager` | `admin` |
| **6** | `booking_installments` | via `plot_bookings.workspace_id` | Parent `plot_bookings` access | Parent + `plots:create` | Parent + `plots:edit` | `admin` |
| **6** | `delivery_orders` | `workspace_id` | `deliveries:view` / `pos:view` / `admin` / `manager` | `deliveries:create` / `pos:create` / `admin` | `deliveries:edit` / `admin` / `manager` | `admin` |
| **6** | `delivery_order_items` | via `delivery_orders.workspace_id` | Parent `delivery_orders` access | Parent + `deliveries:create`/`pos:create` | Parent + `deliveries:edit` | `admin` |
| **7** | `app_settings` | `workspace_id` | `admin` in workspace | `admin` in workspace | `admin` in workspace | Denied |
| **7** | `role_permissions` | `workspace_id` | `workspace_id = current_workspace_id()` | `admin` in workspace | `admin` in workspace | `admin` in workspace |
| **7** | `user_activity_logs` | `workspace_id` | `admin` in workspace | `workspace_id = current_workspace_id()` | Denied (immutable) | Denied (immutable) |
| **7** | `backup_records` | `workspace_id` | `admin` in workspace | `admin` in workspace | Denied | Denied |

> **Pre-Auth Compatibility Helper**: `public.get_login_directory()` (`SECURITY DEFINER`, granted to `anon, authenticated`) returns only `(id, workspace_id, employee_code, name, designation, role)` for active non-admin employees—zero PINs, hashes, emails, or phones.
