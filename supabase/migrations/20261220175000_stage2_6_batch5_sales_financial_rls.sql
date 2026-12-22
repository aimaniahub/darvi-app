-- Stage 2.6 Batch 5: Sales & Financial Records
-- (sales, sale_items, held_bills, accounts, payments, party_payment_allocations,
--  ledger_entries, expenses, payment_transactions, invoice_counters)

SET lock_timeout = '10s';

-- 1. sales
ALTER TABLE public.sales ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_sales" ON public.sales;

CREATE POLICY sales_select_scoped ON public.sales
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
      OR private.has_permission('reports', 'view')
    )
  );

CREATE POLICY sales_insert_pos ON public.sales
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
    AND (
      employee_id IS NULL
      OR employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY sales_update_mgr ON public.sales
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 2. sale_items (ownership via parent sales)
ALTER TABLE public.sale_items ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sale_items FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_sale_items" ON public.sale_items;

CREATE POLICY sale_items_select_scoped ON public.sale_items
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_id
        AND s.workspace_id = private.current_workspace_id()
        AND (
          s.employee_id = private.current_employee_id()
          OR private.current_employee_role() IN ('admin', 'manager')
          OR private.has_permission('reports', 'view')
        )
    )
  );

CREATE POLICY sale_items_insert_pos ON public.sale_items
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_id
        AND s.workspace_id = private.current_workspace_id()
        AND (
          s.employee_id = private.current_employee_id()
          OR private.current_employee_role() IN ('admin', 'manager')
        )
    )
    AND (private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY sale_items_update_mgr ON public.sale_items
  FOR UPDATE TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_id
        AND s.workspace_id = private.current_workspace_id()
    )
    AND private.current_employee_role() IN ('admin', 'manager')
  )
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.sales s
      WHERE s.id = sale_id
        AND s.workspace_id = private.current_workspace_id()
    )
  );

-- 3. held_bills
ALTER TABLE public.held_bills ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.held_bills FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_held_bills" ON public.held_bills;

CREATE POLICY held_bills_select_scoped ON public.held_bills
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY held_bills_insert_scoped ON public.held_bills
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('pos', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
    AND (employee_id IS NULL OR employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY held_bills_update_scoped ON public.held_bills
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY held_bills_delete_scoped ON public.held_bills
  FOR DELETE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

-- 4. accounts
ALTER TABLE public.accounts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.accounts FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_accounts" ON public.accounts;

CREATE POLICY accounts_select_ws ON public.accounts
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY accounts_insert_fin ON public.accounts
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'create') OR private.current_employee_role() = 'admin')
  );

CREATE POLICY accounts_update_fin ON public.accounts
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'edit') OR private.current_employee_role() = 'admin')
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'edit') OR private.current_employee_role() = 'admin')
  );

-- 5. payments
ALTER TABLE public.payments ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payments FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_payments" ON public.payments;

CREATE POLICY payments_select_fin ON public.payments
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      private.has_permission('financials', 'view')
      OR private.has_permission('parties', 'view')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY payments_insert_fin ON public.payments
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      private.has_permission('financials', 'create')
      OR private.has_permission('pos', 'create')
      OR private.has_permission('parties', 'edit')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY payments_update_mgr ON public.payments
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

-- 6. party_payment_allocations (via parent payments)
ALTER TABLE public.party_payment_allocations ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.party_payment_allocations FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_party_payment_allocations" ON public.party_payment_allocations;

CREATE POLICY party_payment_allocations_select_fin ON public.party_payment_allocations
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.id = payment_id AND p.workspace_id = private.current_workspace_id()
    )
  );

CREATE POLICY party_payment_allocations_insert_fin ON public.party_payment_allocations
  FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (
      SELECT 1 FROM public.payments p
      WHERE p.id = payment_id AND p.workspace_id = private.current_workspace_id()
    )
    AND (
      private.has_permission('financials', 'create')
      OR private.has_permission('parties', 'edit')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

-- 7. ledger_entries (immutable)
ALTER TABLE public.ledger_entries ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.ledger_entries FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_ledger_entries" ON public.ledger_entries;

CREATE POLICY ledger_entries_select_fin ON public.ledger_entries
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      private.has_permission('financials', 'view')
      OR private.has_permission('reports', 'view')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY ledger_entries_insert_fin ON public.ledger_entries
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      private.has_permission('financials', 'create')
      OR private.has_permission('pos', 'create')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

-- 8. expenses
ALTER TABLE public.expenses ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.expenses FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_expenses" ON public.expenses;

CREATE POLICY expenses_select_fin ON public.expenses
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'view') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY expenses_insert_fin ON public.expenses
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'create') OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY expenses_update_fin ON public.expenses
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.has_permission('financials', 'edit') OR private.current_employee_role() IN ('admin', 'manager'))
  );

-- 9. payment_transactions (read by workspace; write ONLY by service_role Edge Functions)
ALTER TABLE public.payment_transactions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payment_transactions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "Allow anon read write payment_transactions" ON public.payment_transactions;
DROP POLICY IF EXISTS "darvi_app_access_payment_transactions" ON public.payment_transactions;

CREATE POLICY payment_transactions_select_ws ON public.payment_transactions
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

-- 10. invoice_counters (RPC / service_role only)
ALTER TABLE public.invoice_counters ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.invoice_counters FORCE ROW LEVEL SECURITY;
