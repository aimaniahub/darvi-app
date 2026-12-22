-- Phase 1: Additive Schema Hardening, Missing Columns, FKs, Constraints, Indexes & Data Reconciliation
-- Safe, non-destructive migration. Does not drop legacy columns or lock out current client before Phase 2 Auth cutover.

-- 1. Workspaces & App Settings
ALTER TABLE public.workspaces
  ADD COLUMN IF NOT EXISTS invoice_suffix TEXT DEFAULT '',
  ADD COLUMN IF NOT EXISTS payment_terms TEXT DEFAULT 'Immediate',
  ADD COLUMN IF NOT EXISTS round_off_mode TEXT DEFAULT 'nearest_one',
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'app_settings_workspace_id_key') THEN
    ALTER TABLE public.app_settings ADD CONSTRAINT app_settings_workspace_id_key UNIQUE (workspace_id);
  END IF;
END $$;

-- 2. Employees, Shifts, Holidays, Attendance, Payroll, Targets & Requests
ALTER TABLE public.employees
  ADD COLUMN IF NOT EXISTS auth_user_id UUID UNIQUE REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'employees_shift_id_fkey') THEN
    ALTER TABLE public.employees
      ADD CONSTRAINT employees_shift_id_fkey FOREIGN KEY (shift_id) REFERENCES public.shifts(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'holidays_workspace_date_key') THEN
    ALTER TABLE public.holidays ADD CONSTRAINT holidays_workspace_date_key UNIQUE (workspace_id, holiday_date);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'payroll_records_workspace_emp_period_key') THEN
    ALTER TABLE public.payroll_records ADD CONSTRAINT payroll_records_workspace_emp_period_key UNIQUE (workspace_id, employee_id, year, month);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'sales_targets_workspace_emp_period_key') THEN
    ALTER TABLE public.sales_targets ADD CONSTRAINT sales_targets_workspace_emp_period_key UNIQUE (workspace_id, employee_id, year, month);
  END IF;
END $$;

ALTER TABLE public.attendances
  ADD COLUMN IF NOT EXISTS shift_id BIGINT REFERENCES public.shifts(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS break_minutes INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS correction_reason TEXT,
  ADD COLUMN IF NOT EXISTS corrected_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'attendances_checkout_gte_checkin') THEN
    ALTER TABLE public.attendances
      ADD CONSTRAINT attendances_checkout_gte_checkin CHECK (check_out IS NULL OR check_in IS NULL OR check_out >= check_in);
  END IF;
END $$;

-- 3. Inventory: Categories, Products, Batches & Stock Movements
CREATE UNIQUE INDEX IF NOT EXISTS categories_workspace_lower_name_key
  ON public.categories (workspace_id, lower(name));

ALTER TABLE public.products
  ADD COLUMN IF NOT EXISTS is_batch_tracked BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'products_workspace_sku_key') THEN
    ALTER TABLE public.products ADD CONSTRAINT products_workspace_sku_key UNIQUE (workspace_id, sku);
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'product_batches_supplier_id_fkey') THEN
    ALTER TABLE public.product_batches
      ADD CONSTRAINT product_batches_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES public.suppliers(id) ON DELETE SET NULL;
  END IF;
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'product_batches_qty_non_negative') THEN
    ALTER TABLE public.product_batches
      ADD CONSTRAINT product_batches_qty_non_negative CHECK (quantity >= 0 AND initial_quantity >= 0);
  END IF;
END $$;

ALTER TABLE public.stock_movements
  ADD COLUMN IF NOT EXISTS batch_id BIGINT REFERENCES public.product_batches(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS reference_type TEXT,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'stock_movements_supplier_id_fkey') THEN
    ALTER TABLE public.stock_movements
      ADD CONSTRAINT stock_movements_supplier_id_fkey FOREIGN KEY (supplier_id) REFERENCES public.suppliers(id) ON DELETE SET NULL;
  END IF;
END $$;

-- 4. Server-Controlled Document Counters, Sales, Sale Items, Held Bills & Payment Transactions
CREATE TABLE IF NOT EXISTS public.invoice_counters (
  workspace_id BIGINT NOT NULL REFERENCES public.workspaces(id) ON DELETE CASCADE,
  counter_type TEXT NOT NULL,
  period_key TEXT NOT NULL,
  last_seq INTEGER NOT NULL DEFAULT 0,
  updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  PRIMARY KEY (workspace_id, counter_type, period_key)
);

-- Seed INV counters from existing sales so server-generated numbers never collide
INSERT INTO public.invoice_counters (workspace_id, counter_type, period_key, last_seq)
SELECT
  s.workspace_id,
  'INV',
  substring(s.invoice_no FROM '^INV-(\d{8})-\d+$'),
  MAX((substring(s.invoice_no FROM '^INV-\d{8}-(\d+)$'))::INTEGER)
FROM public.sales s
WHERE s.invoice_no ~ '^INV-\d{8}-\d+$'
GROUP BY s.workspace_id, substring(s.invoice_no FROM '^INV-(\d{8})-\d+$')
ON CONFLICT (workspace_id, counter_type, period_key)
DO UPDATE SET last_seq = GREATEST(public.invoice_counters.last_seq, EXCLUDED.last_seq);

ALTER TABLE public.sales
  ADD COLUMN IF NOT EXISTS idempotency_key UUID UNIQUE,
  ADD COLUMN IF NOT EXISTS taxable_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS parent_sale_id BIGINT REFERENCES public.sales(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
  ADD COLUMN IF NOT EXISTS cancelled_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

ALTER TABLE public.sale_items
  ADD COLUMN IF NOT EXISTS gst_rate DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS tax_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS hsn_code TEXT;

ALTER TABLE public.held_bills
  ADD COLUMN IF NOT EXISTS reference_note TEXT;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'held_bills_workspace_hold_no_key') THEN
    ALTER TABLE public.held_bills ADD CONSTRAINT held_bills_workspace_hold_no_key UNIQUE (workspace_id, hold_no);
  END IF;
END $$;

ALTER TABLE public.payment_transactions
  ADD COLUMN IF NOT EXISTS workspace_id BIGINT NOT NULL DEFAULT 1 REFERENCES public.workspaces(id) ON DELETE CASCADE,
  ADD COLUMN IF NOT EXISTS sale_id BIGINT REFERENCES public.sales(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'payment_transactions_amount_positive') THEN
    ALTER TABLE public.payment_transactions ADD CONSTRAINT payment_transactions_amount_positive CHECK (amount > 0);
  END IF;
END $$;

-- 5. Customers, Suppliers, Accounts, Payments, Expenses & Double-Entry Ledger
ALTER TABLE public.customers
  ADD COLUMN IF NOT EXISTS code TEXT,
  ADD COLUMN IF NOT EXISTS alternate_phone TEXT,
  ADD COLUMN IF NOT EXISTS customer_type TEXT NOT NULL DEFAULT 'retail',
  ADD COLUMN IF NOT EXISTS credit_period_days INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS opening_balance DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

-- Reconcile existing customer balance divergence (e.g. id=3 balance=500 vs outstanding_balance=0)
UPDATE public.customers
SET outstanding_balance = balance
WHERE outstanding_balance = 0 AND balance <> 0;

ALTER TABLE public.suppliers
  ADD COLUMN IF NOT EXISTS code TEXT,
  ADD COLUMN IF NOT EXISTS contact_person TEXT,
  ADD COLUMN IF NOT EXISTS state TEXT,
  ADD COLUMN IF NOT EXISTS payment_terms TEXT,
  ADD COLUMN IF NOT EXISTS opening_balance DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS is_active BOOLEAN NOT NULL DEFAULT TRUE,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

ALTER TABLE public.accounts
  ADD COLUMN IF NOT EXISTS code TEXT,
  ADD COLUMN IF NOT EXISTS bank_name TEXT,
  ADD COLUMN IF NOT EXISTS ifsc TEXT,
  ADD COLUMN IF NOT EXISTS opening_balance DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ NOT NULL DEFAULT NOW();

ALTER TABLE public.payments
  ADD COLUMN IF NOT EXISTS reference_type TEXT,
  ADD COLUMN IF NOT EXISTS reference_id BIGINT,
  ADD COLUMN IF NOT EXISTS idempotency_key UUID UNIQUE,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'payments_amount_positive') THEN
    ALTER TABLE public.payments ADD CONSTRAINT payments_amount_positive CHECK (amount > 0);
  END IF;
END $$;

ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS vendor_payee TEXT,
  ADD COLUMN IF NOT EXISTS tax_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS reference_no TEXT,
  ADD COLUMN IF NOT EXISTS attachment_url TEXT,
  ADD COLUMN IF NOT EXISTS is_cancelled BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS cancellation_reason TEXT,
  ADD COLUMN IF NOT EXISTS cancelled_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

DO $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM pg_constraint WHERE conname = 'expenses_amount_positive') THEN
    ALTER TABLE public.expenses ADD CONSTRAINT expenses_amount_positive CHECK (amount > 0);
  END IF;
END $$;

ALTER TABLE public.ledger_entries
  ADD COLUMN IF NOT EXISTS transaction_group_id UUID,
  ADD COLUMN IF NOT EXISTS party_type TEXT,
  ADD COLUMN IF NOT EXISTS party_id BIGINT,
  ADD COLUMN IF NOT EXISTS debit DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS credit DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS is_legacy_orphaned BOOLEAN NOT NULL DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS created_by UUID REFERENCES auth.users(id) ON DELETE SET NULL;

-- Mark pre-existing orphaned local-SQLite-ID ledger rows without deleting historical records
UPDATE public.ledger_entries le
SET is_legacy_orphaned = TRUE
WHERE le.account_id IS NULL
  AND le.reference_type = 'sale'
  AND le.reference_id IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM public.sales s WHERE s.id = le.reference_id);

-- 6. Employee Requests & Vikshha Plots, CRM, Quotations, Bookings, Deliveries
ALTER TABLE public.employee_requests
  ADD COLUMN IF NOT EXISTS request_no TEXT,
  ADD COLUMN IF NOT EXISTS sale_id BIGINT REFERENCES public.sales(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS quotation_id BIGINT REFERENCES public.quotations(id) ON DELETE SET NULL,
  ADD COLUMN IF NOT EXISTS reviewed_by_user_id UUID REFERENCES auth.users(id) ON DELETE SET NULL;

ALTER TABLE public.plots
  ADD COLUMN IF NOT EXISTS facing TEXT,
  ADD COLUMN IF NOT EXISTS price_per_sq_ft DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS legal_status TEXT,
  ADD COLUMN IF NOT EXISTS amenities TEXT;

ALTER TABLE public.leads
  ADD COLUMN IF NOT EXISTS alternate_phone TEXT,
  ADD COLUMN IF NOT EXISTS address TEXT,
  ADD COLUMN IF NOT EXISTS city TEXT,
  ADD COLUMN IF NOT EXISTS district TEXT,
  ADD COLUMN IF NOT EXISTS priority TEXT NOT NULL DEFAULT 'medium',
  ADD COLUMN IF NOT EXISTS interested_plot_size TEXT;

ALTER TABLE public.delivery_orders
  ADD COLUMN IF NOT EXISTS tracking_number TEXT,
  ADD COLUMN IF NOT EXISTS shipping_charges DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS dispatch_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS proof_of_delivery TEXT;

-- 7. Generic updated_at Trigger
CREATE OR REPLACE FUNCTION public.set_updated_at()
RETURNS TRIGGER
LANGUAGE plpgsql
SET search_path = public, pg_temp
AS $$
BEGIN
  NEW.updated_at = NOW();
  RETURN NEW;
END;
$$;

DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOREACH tbl IN ARRAY ARRAY[
    'workspaces', 'app_settings', 'employees', 'attendances', 'products',
    'customers', 'suppliers', 'accounts', 'sales', 'plots', 'leads', 'payment_transactions'
  ]
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_trigger
      WHERE tgname = 'trg_' || tbl || '_set_updated_at'
        AND tgrelid = ('public.' || tbl)::regclass
    ) THEN
      EXECUTE format(
        'CREATE TRIGGER %I BEFORE UPDATE ON public.%I FOR EACH ROW EXECUTE FUNCTION public.set_updated_at();',
        'trg_' || tbl || '_set_updated_at',
        tbl
      );
    END IF;
  END LOOP;
END $$;

-- 8. Covering B-Tree Indexes for Unindexed Foreign Keys & Reporting Queries
CREATE INDEX IF NOT EXISTS idx_accounts_workspace_id ON public.accounts (workspace_id);
CREATE INDEX IF NOT EXISTS idx_app_settings_workspace_id ON public.app_settings (workspace_id);
CREATE INDEX IF NOT EXISTS idx_attendances_workspace_id ON public.attendances (workspace_id);
CREATE INDEX IF NOT EXISTS idx_attendances_employee_date ON public.attendances (employee_id, attendance_date);
CREATE INDEX IF NOT EXISTS idx_backup_records_workspace_id ON public.backup_records (workspace_id);
CREATE INDEX IF NOT EXISTS idx_booking_installments_booking_id ON public.booking_installments (booking_id);
CREATE INDEX IF NOT EXISTS idx_categories_workspace_id ON public.categories (workspace_id);
CREATE INDEX IF NOT EXISTS idx_crm_documents_workspace_id ON public.crm_documents (workspace_id);
CREATE INDEX IF NOT EXISTS idx_crm_documents_lead_id ON public.crm_documents (lead_id);
CREATE INDEX IF NOT EXISTS idx_crm_follow_ups_workspace_id ON public.crm_follow_ups (workspace_id);
CREATE INDEX IF NOT EXISTS idx_crm_follow_ups_lead_id ON public.crm_follow_ups (lead_id);
CREATE INDEX IF NOT EXISTS idx_crm_follow_ups_employee_id ON public.crm_follow_ups (employee_id);
CREATE INDEX IF NOT EXISTS idx_customers_workspace_id ON public.customers (workspace_id);
CREATE INDEX IF NOT EXISTS idx_delivery_order_items_delivery_order_id ON public.delivery_order_items (delivery_order_id);
CREATE INDEX IF NOT EXISTS idx_delivery_order_items_product_id ON public.delivery_order_items (product_id);
CREATE INDEX IF NOT EXISTS idx_delivery_orders_workspace_id ON public.delivery_orders (workspace_id);
CREATE INDEX IF NOT EXISTS idx_delivery_orders_sale_id ON public.delivery_orders (sale_id);
CREATE INDEX IF NOT EXISTS idx_delivery_orders_customer_id ON public.delivery_orders (customer_id);
CREATE INDEX IF NOT EXISTS idx_delivery_orders_employee_id ON public.delivery_orders (employee_id);
CREATE INDEX IF NOT EXISTS idx_employee_audit_logs_workspace_id ON public.employee_audit_logs (workspace_id);
CREATE INDEX IF NOT EXISTS idx_employee_audit_logs_employee_id ON public.employee_audit_logs (employee_id);
CREATE INDEX IF NOT EXISTS idx_employee_requests_workspace_id ON public.employee_requests (workspace_id);
CREATE INDEX IF NOT EXISTS idx_employee_requests_employee_id ON public.employee_requests (employee_id);
CREATE INDEX IF NOT EXISTS idx_employees_workspace_id ON public.employees (workspace_id);
CREATE INDEX IF NOT EXISTS idx_employees_shift_id ON public.employees (shift_id);
CREATE INDEX IF NOT EXISTS idx_expenses_workspace_id ON public.expenses (workspace_id);
CREATE INDEX IF NOT EXISTS idx_expenses_account_id ON public.expenses (account_id);
CREATE INDEX IF NOT EXISTS idx_expenses_workspace_created ON public.expenses (workspace_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_held_bills_workspace_id ON public.held_bills (workspace_id);
CREATE INDEX IF NOT EXISTS idx_held_bills_customer_id ON public.held_bills (customer_id);
CREATE INDEX IF NOT EXISTS idx_held_bills_employee_id ON public.held_bills (employee_id);
CREATE INDEX IF NOT EXISTS idx_holidays_workspace_id ON public.holidays (workspace_id);
CREATE INDEX IF NOT EXISTS idx_incentive_claims_workspace_id ON public.incentive_claims (workspace_id);
CREATE INDEX IF NOT EXISTS idx_incentive_claims_employee_id ON public.incentive_claims (employee_id);
CREATE INDEX IF NOT EXISTS idx_incentive_claims_sale_id ON public.incentive_claims (sale_id);
CREATE INDEX IF NOT EXISTS idx_incentive_rules_workspace_id ON public.incentive_rules (workspace_id);
CREATE INDEX IF NOT EXISTS idx_incentive_rules_target_product_id ON public.incentive_rules (target_product_id);
CREATE INDEX IF NOT EXISTS idx_incentive_rules_target_category_id ON public.incentive_rules (target_category_id);
CREATE INDEX IF NOT EXISTS idx_incentive_rules_employee_id ON public.incentive_rules (employee_id);
CREATE INDEX IF NOT EXISTS idx_lead_activities_workspace_id ON public.lead_activities (workspace_id);
CREATE INDEX IF NOT EXISTS idx_lead_activities_lead_id ON public.lead_activities (lead_id);
CREATE INDEX IF NOT EXISTS idx_lead_activities_employee_id ON public.lead_activities (employee_id);
CREATE INDEX IF NOT EXISTS idx_leads_workspace_id ON public.leads (workspace_id);
CREATE INDEX IF NOT EXISTS idx_leads_assigned_employee_id ON public.leads (assigned_employee_id);
CREATE INDEX IF NOT EXISTS idx_leave_requests_workspace_id ON public.leave_requests (workspace_id);
CREATE INDEX IF NOT EXISTS idx_leave_requests_employee_id ON public.leave_requests (employee_id);
CREATE INDEX IF NOT EXISTS idx_ledger_entries_workspace_id ON public.ledger_entries (workspace_id);
CREATE INDEX IF NOT EXISTS idx_ledger_entries_account_id ON public.ledger_entries (account_id);
CREATE INDEX IF NOT EXISTS idx_ledger_entries_workspace_created ON public.ledger_entries (workspace_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_party_payment_allocations_payment_id ON public.party_payment_allocations (payment_id);
CREATE INDEX IF NOT EXISTS idx_payments_workspace_id ON public.payments (workspace_id);
CREATE INDEX IF NOT EXISTS idx_payments_account_id ON public.payments (account_id);
CREATE INDEX IF NOT EXISTS idx_payments_workspace_created ON public.payments (workspace_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_payroll_records_workspace_id ON public.payroll_records (workspace_id);
CREATE INDEX IF NOT EXISTS idx_payroll_records_employee_id ON public.payroll_records (employee_id);
CREATE INDEX IF NOT EXISTS idx_plot_bookings_workspace_id ON public.plot_bookings (workspace_id);
CREATE INDEX IF NOT EXISTS idx_plot_bookings_plot_id ON public.plot_bookings (plot_id);
CREATE INDEX IF NOT EXISTS idx_plot_bookings_customer_id ON public.plot_bookings (customer_id);
CREATE INDEX IF NOT EXISTS idx_plot_bookings_lead_id ON public.plot_bookings (lead_id);
CREATE INDEX IF NOT EXISTS idx_plot_bookings_employee_id ON public.plot_bookings (employee_id);
CREATE INDEX IF NOT EXISTS idx_plots_workspace_id ON public.plots (workspace_id);
CREATE INDEX IF NOT EXISTS idx_plots_project_id ON public.plots (project_id);
CREATE INDEX IF NOT EXISTS idx_product_batches_workspace_id ON public.product_batches (workspace_id);
CREATE INDEX IF NOT EXISTS idx_product_batches_product_id ON public.product_batches (product_id);
CREATE INDEX IF NOT EXISTS idx_product_batches_supplier_id ON public.product_batches (supplier_id);
CREATE INDEX IF NOT EXISTS idx_products_workspace_id ON public.products (workspace_id);
CREATE INDEX IF NOT EXISTS idx_products_category_id ON public.products (category_id);
CREATE INDEX IF NOT EXISTS idx_projects_workspace_id ON public.projects (workspace_id);
CREATE INDEX IF NOT EXISTS idx_purchase_invoice_items_invoice_id ON public.purchase_invoice_items (purchase_invoice_id);
CREATE INDEX IF NOT EXISTS idx_purchase_invoice_items_product_id ON public.purchase_invoice_items (product_id);
CREATE INDEX IF NOT EXISTS idx_purchase_invoices_workspace_id ON public.purchase_invoices (workspace_id);
CREATE INDEX IF NOT EXISTS idx_purchase_invoices_supplier_id ON public.purchase_invoices (supplier_id);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_return_id ON public.purchase_return_items (purchase_return_id);
CREATE INDEX IF NOT EXISTS idx_purchase_return_items_product_id ON public.purchase_return_items (product_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_workspace_id ON public.purchase_returns (workspace_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_invoice_id ON public.purchase_returns (purchase_invoice_id);
CREATE INDEX IF NOT EXISTS idx_purchase_returns_supplier_id ON public.purchase_returns (supplier_id);
CREATE INDEX IF NOT EXISTS idx_purchases_workspace_id ON public.purchases (workspace_id);
CREATE INDEX IF NOT EXISTS idx_purchases_supplier_id ON public.purchases (supplier_id);
CREATE INDEX IF NOT EXISTS idx_purchases_product_id ON public.purchases (product_id);
CREATE INDEX IF NOT EXISTS idx_quotation_items_quotation_id ON public.quotation_items (quotation_id);
CREATE INDEX IF NOT EXISTS idx_quotation_items_product_id ON public.quotation_items (product_id);
CREATE INDEX IF NOT EXISTS idx_quotations_workspace_id ON public.quotations (workspace_id);
CREATE INDEX IF NOT EXISTS idx_quotations_customer_id ON public.quotations (customer_id);
CREATE INDEX IF NOT EXISTS idx_quotations_lead_id ON public.quotations (lead_id);
CREATE INDEX IF NOT EXISTS idx_quotations_plot_id ON public.quotations (plot_id);
CREATE INDEX IF NOT EXISTS idx_quotations_employee_id ON public.quotations (employee_id);
CREATE INDEX IF NOT EXISTS idx_sale_items_sale_id ON public.sale_items (sale_id);
CREATE INDEX IF NOT EXISTS idx_sale_items_product_id ON public.sale_items (product_id);
CREATE INDEX IF NOT EXISTS idx_sales_workspace_id ON public.sales (workspace_id);
CREATE INDEX IF NOT EXISTS idx_sales_customer_id ON public.sales (customer_id);
CREATE INDEX IF NOT EXISTS idx_sales_employee_id ON public.sales (employee_id);
CREATE INDEX IF NOT EXISTS idx_sales_workspace_created ON public.sales (workspace_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_sales_targets_workspace_id ON public.sales_targets (workspace_id);
CREATE INDEX IF NOT EXISTS idx_sales_targets_employee_id ON public.sales_targets (employee_id);
CREATE INDEX IF NOT EXISTS idx_shifts_workspace_id ON public.shifts (workspace_id);
CREATE INDEX IF NOT EXISTS idx_site_visits_workspace_id ON public.site_visits (workspace_id);
CREATE INDEX IF NOT EXISTS idx_site_visits_lead_id ON public.site_visits (lead_id);
CREATE INDEX IF NOT EXISTS idx_site_visits_project_id ON public.site_visits (project_id);
CREATE INDEX IF NOT EXISTS idx_site_visits_plot_id ON public.site_visits (plot_id);
CREATE INDEX IF NOT EXISTS idx_site_visits_employee_id ON public.site_visits (employee_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_workspace_id ON public.stock_movements (workspace_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_product_id ON public.stock_movements (product_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_employee_id ON public.stock_movements (employee_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_supplier_id ON public.stock_movements (supplier_id);
CREATE INDEX IF NOT EXISTS idx_stock_movements_workspace_created ON public.stock_movements (workspace_id, created_at DESC);
CREATE INDEX IF NOT EXISTS idx_suppliers_workspace_id ON public.suppliers (workspace_id);
CREATE INDEX IF NOT EXISTS idx_user_activity_logs_workspace_id ON public.user_activity_logs (workspace_id);
CREATE INDEX IF NOT EXISTS idx_user_activity_logs_user_id ON public.user_activity_logs (user_id);
CREATE INDEX IF NOT EXISTS idx_users_workspace_id ON public.users (workspace_id);
CREATE INDEX IF NOT EXISTS idx_payment_transactions_workspace_id ON public.payment_transactions (workspace_id);
CREATE INDEX IF NOT EXISTS idx_payment_transactions_sale_id ON public.payment_transactions (sale_id);
