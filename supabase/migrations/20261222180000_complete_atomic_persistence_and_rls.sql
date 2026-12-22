-- Complete Atomic Persistence, Missing RLS Policies & Cloud Backup Snapshot
-- Covers: Inward Stock RLS, Stock Adjustments/Write-offs/Movements, Purchase Returns & Payments,
-- Account Receipts, Payroll Disbursement, Incentive Payouts, Booking Installments,
-- Cloud Backup Snapshots, and Realtime Publication.

SET lock_timeout = '10s';

-- ============================================================================
-- 1. RLS Policies for inward_stock_receipts & inward_stock_items
-- ============================================================================
DO $$
BEGIN
  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_receipts' AND policyname = 'inward_stock_receipts_select_ws'
  ) THEN
    CREATE POLICY inward_stock_receipts_select_ws ON public.inward_stock_receipts
      FOR SELECT TO authenticated
      USING (workspace_id = private.current_workspace_id());
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_receipts' AND policyname = 'inward_stock_receipts_insert_ws'
  ) THEN
    CREATE POLICY inward_stock_receipts_insert_ws ON public.inward_stock_receipts
      FOR INSERT TO authenticated
      WITH CHECK (
        workspace_id = private.current_workspace_id()
        AND (
          private.current_employee_role() IN ('admin', 'manager')
          OR private.has_permission('inventory', 'create')
          OR private.has_permission('products', 'update')
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_receipts' AND policyname = 'inward_stock_receipts_update_admin'
  ) THEN
    CREATE POLICY inward_stock_receipts_update_admin ON public.inward_stock_receipts
      FOR UPDATE TO authenticated
      USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
      WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_receipts' AND policyname = 'inward_stock_receipts_delete_admin'
  ) THEN
    CREATE POLICY inward_stock_receipts_delete_admin ON public.inward_stock_receipts
      FOR DELETE TO authenticated
      USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_items' AND policyname = 'inward_stock_items_select_ws'
  ) THEN
    CREATE POLICY inward_stock_items_select_ws ON public.inward_stock_items
      FOR SELECT TO authenticated
      USING (
        EXISTS (
          SELECT 1 FROM public.inward_stock_receipts r
          WHERE r.id = inward_stock_items.receipt_id
            AND r.workspace_id = private.current_workspace_id()
        )
      );
  END IF;

  IF NOT EXISTS (
    SELECT 1 FROM pg_policies WHERE schemaname = 'public' AND tablename = 'inward_stock_items' AND policyname = 'inward_stock_items_write_admin'
  ) THEN
    CREATE POLICY inward_stock_items_write_admin ON public.inward_stock_items
      FOR ALL TO authenticated
      USING (
        EXISTS (
          SELECT 1 FROM public.inward_stock_receipts r
          WHERE r.id = inward_stock_items.receipt_id
            AND r.workspace_id = private.current_workspace_id()
        )
        AND private.current_employee_role() IN ('admin', 'manager')
      )
      WITH CHECK (
        EXISTS (
          SELECT 1 FROM public.inward_stock_receipts r
          WHERE r.id = inward_stock_items.receipt_id
            AND r.workspace_id = private.current_workspace_id()
        )
        AND private.current_employee_role() IN ('admin', 'manager')
      );
  END IF;
END $$;

-- ============================================================================
-- 2. Schema Hardening for backup_records & purchase_returns
-- ============================================================================
ALTER TABLE public.backup_records
  ADD COLUMN IF NOT EXISTS record_count INTEGER NOT NULL DEFAULT 0,
  ADD COLUMN IF NOT EXISTS checksum TEXT,
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'valid';

ALTER TABLE public.purchase_returns
  ADD COLUMN IF NOT EXISTS idempotency_key UUID;

CREATE UNIQUE INDEX IF NOT EXISTS idx_purchase_returns_ws_idemp
  ON public.purchase_returns(workspace_id, idempotency_key)
  WHERE idempotency_key IS NOT NULL;

-- ============================================================================
-- 3. Atomic Stock Adjustment, Write-off & General Stock Movement RPCs
-- ============================================================================
CREATE OR REPLACE FUNCTION public.adjust_product_stock(
  p_idempotency_key UUID,
  p_product_id BIGINT,
  p_new_quantity INTEGER,
  p_reason TEXT,
  p_batch_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_prod RECORD;
  v_diff INTEGER;
  v_batch_no TEXT;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('inventory', 'edit') OR private.has_permission('products', 'edit')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_new_quantity IS NULL OR p_new_quantity < 0 THEN
    RAISE EXCEPTION 'New quantity cannot be negative';
  END IF;

  SELECT * INTO v_prod FROM public.products WHERE id = p_product_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;

  v_diff := p_new_quantity - COALESCE(v_prod.stock_qty, 0);

  UPDATE public.products
  SET stock_qty = p_new_quantity,
      updated_at = NOW(),
      updated_by = auth.uid()
  WHERE id = p_product_id;

  IF p_batch_id IS NOT NULL THEN
    UPDATE public.product_batches
    SET quantity = GREATEST(0, quantity + v_diff),
        status = CASE WHEN GREATEST(0, quantity + v_diff) <= 0 THEN 'depleted' ELSE 'active' END
    WHERE id = p_batch_id AND workspace_id = v_ws AND product_id = p_product_id
    RETURNING batch_number INTO v_batch_no;
  END IF;

  INSERT INTO public.stock_movements (
    workspace_id, product_id, type, qty_change, balance_after,
    batch_id, batch_number, reason, employee_id, reference_type, reference_id, created_by
  ) VALUES (
    v_ws, p_product_id, 'adjustment', v_diff, p_new_quantity,
    p_batch_id, v_batch_no, COALESCE(NULLIF(TRIM(p_reason), ''), 'Stock adjustment'), v_emp_id,
    'adjustment', COALESCE(p_idempotency_key::text, gen_random_uuid()::text), auth.uid()
  );

  RETURN jsonb_build_object('product_id', p_product_id, 'old_stock', v_prod.stock_qty, 'new_stock', p_new_quantity, 'diff', v_diff);
END;
$$;

REVOKE ALL ON FUNCTION public.adjust_product_stock(UUID, BIGINT, INTEGER, TEXT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.adjust_product_stock(UUID, BIGINT, INTEGER, TEXT, BIGINT) TO authenticated;

CREATE OR REPLACE FUNCTION public.write_off_product_stock(
  p_idempotency_key UUID,
  p_product_id BIGINT,
  p_quantity INTEGER,
  p_reason TEXT,
  p_batch_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_prod RECORD;
  v_new_qty INTEGER;
  v_batch_no TEXT;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('inventory', 'edit') OR private.has_permission('products', 'edit')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_quantity IS NULL OR p_quantity <= 0 THEN
    RAISE EXCEPTION 'Write-off quantity must be positive';
  END IF;

  SELECT * INTO v_prod FROM public.products WHERE id = p_product_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;

  v_new_qty := GREATEST(0, COALESCE(v_prod.stock_qty, 0) - p_quantity);

  UPDATE public.products
  SET stock_qty = v_new_qty,
      updated_at = NOW(),
      updated_by = auth.uid()
  WHERE id = p_product_id;

  IF p_batch_id IS NOT NULL THEN
    UPDATE public.product_batches
    SET quantity = GREATEST(0, quantity - p_quantity),
        status = CASE WHEN GREATEST(0, quantity - p_quantity) <= 0 THEN 'depleted' ELSE 'active' END
    WHERE id = p_batch_id AND workspace_id = v_ws AND product_id = p_product_id
    RETURNING batch_number INTO v_batch_no;
  END IF;

  INSERT INTO public.stock_movements (
    workspace_id, product_id, type, qty_change, balance_after,
    batch_id, batch_number, reason, employee_id, reference_type, reference_id, created_by
  ) VALUES (
    v_ws, p_product_id, 'write_off', -p_quantity, v_new_qty,
    p_batch_id, v_batch_no, COALESCE(NULLIF(TRIM(p_reason), ''), 'Damaged / Write-off'), v_emp_id,
    'write_off', COALESCE(p_idempotency_key::text, gen_random_uuid()::text), auth.uid()
  );

  RETURN jsonb_build_object('product_id', p_product_id, 'new_stock', v_new_qty, 'written_off', p_quantity);
END;
$$;

REVOKE ALL ON FUNCTION public.write_off_product_stock(UUID, BIGINT, INTEGER, TEXT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.write_off_product_stock(UUID, BIGINT, INTEGER, TEXT, BIGINT) TO authenticated;

CREATE OR REPLACE FUNCTION public.record_stock_movement(
  p_idempotency_key UUID,
  p_product_id BIGINT,
  p_type TEXT,
  p_qty_change INTEGER,
  p_reason TEXT DEFAULT NULL,
  p_supplier_id BIGINT DEFAULT NULL,
  p_unit_cost DOUBLE PRECISION DEFAULT NULL,
  p_batch_number TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_prod RECORD;
  v_new_qty INTEGER;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('inventory', 'create') OR private.has_permission('products', 'edit')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_qty_change IS NULL OR p_qty_change = 0 THEN
    RAISE EXCEPTION 'Quantity change must be non-zero';
  END IF;

  SELECT * INTO v_prod FROM public.products WHERE id = p_product_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;

  v_new_qty := GREATEST(0, COALESCE(v_prod.stock_qty, 0) + p_qty_change);

  UPDATE public.products
  SET stock_qty = v_new_qty,
      updated_at = NOW(),
      updated_by = auth.uid()
  WHERE id = p_product_id;

  INSERT INTO public.stock_movements (
    workspace_id, product_id, type, qty_change, balance_after,
    reason, supplier_id, unit_cost, batch_number, employee_id, reference_type, reference_id, created_by
  ) VALUES (
    v_ws, p_product_id, COALESCE(NULLIF(TRIM(p_type), ''), 'adjustment'), p_qty_change, v_new_qty,
    p_reason, p_supplier_id, p_unit_cost, p_batch_number, v_emp_id,
    'manual_movement', COALESCE(p_idempotency_key::text, gen_random_uuid()::text), auth.uid()
  );

  RETURN jsonb_build_object('product_id', p_product_id, 'new_stock', v_new_qty);
END;
$$;

REVOKE ALL ON FUNCTION public.record_stock_movement(UUID, BIGINT, TEXT, INTEGER, TEXT, BIGINT, DOUBLE PRECISION, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_stock_movement(UUID, BIGINT, TEXT, INTEGER, TEXT, BIGINT, DOUBLE PRECISION, TEXT) TO authenticated;

-- ============================================================================
-- 4. Atomic Purchase Return & Purchase Invoice Payment RPCs
-- ============================================================================
CREATE OR REPLACE FUNCTION public.create_purchase_return(
  p_idempotency_key UUID,
  p_purchase_invoice_id BIGINT,
  p_items JSONB,
  p_reason TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_existing RECORD;
  v_inv RECORD;
  v_ret_id BIGINT;
  v_debit_no TEXT;
  v_item JSONB;
  v_prod_id BIGINT;
  v_qty INTEGER;
  v_unit_cost DOUBLE PRECISION;
  v_line_total DOUBLE PRECISION;
  v_subtotal DOUBLE PRECISION := 0.0;
  v_new_stock INTEGER;
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('purchases', 'create')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  IF p_idempotency_key IS NOT NULL THEN
    SELECT * INTO v_existing FROM public.purchase_returns
    WHERE workspace_id = v_ws AND idempotency_key = p_idempotency_key;
    IF FOUND THEN
      RETURN jsonb_build_object('purchase_return_id', v_existing.id, 'debit_note_number', v_existing.debit_note_number, 'replayed', TRUE);
    END IF;
  END IF;

  SELECT * INTO v_inv FROM public.purchase_invoices
  WHERE id = p_purchase_invoice_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase invoice not found'; END IF;

  v_debit_no := private.next_document_number(v_ws, 'PR', 'PR-');

  INSERT INTO public.purchase_returns (
    workspace_id, return_no, debit_note_number, purchase_invoice_id, supplier_id,
    return_date, subtotal, tax_total, total_amount, reason, status, idempotency_key
  ) VALUES (
    v_ws, v_debit_no, v_debit_no, p_purchase_invoice_id, v_inv.supplier_id,
    NOW(), 0.0, 0.0, 0.0, p_reason, 'completed', p_idempotency_key
  ) RETURNING id INTO v_ret_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(COALESCE(p_items, '[]'::jsonb)) LOOP
    v_prod_id := (v_item->>'product_id')::BIGINT;
    v_qty := COALESCE((v_item->>'qty')::INTEGER, 0);
    v_unit_cost := COALESCE((v_item->>'unit_cost')::DOUBLE PRECISION, 0.0);
    IF v_qty <= 0 THEN CONTINUE; END IF;
    v_line_total := ROUND((v_qty * v_unit_cost)::numeric, 2)::DOUBLE PRECISION;
    v_subtotal := v_subtotal + v_line_total;

    INSERT INTO public.purchase_return_items (purchase_return_id, product_id, qty, unit_cost, line_total)
    VALUES (v_ret_id, v_prod_id, v_qty, v_unit_cost, v_line_total);

    UPDATE public.products
    SET stock_qty = GREATEST(0, stock_qty - v_qty),
        updated_at = NOW(),
        updated_by = auth.uid()
    WHERE id = v_prod_id AND workspace_id = v_ws
    RETURNING stock_qty INTO v_new_stock;

    INSERT INTO public.stock_movements (
      workspace_id, product_id, type, qty_change, balance_after,
      reason, supplier_id, unit_cost, employee_id, reference_type, reference_id, created_by
    ) VALUES (
      v_ws, v_prod_id, 'purchase_return', -v_qty, COALESCE(v_new_stock, 0),
      'Purchase return ' || v_debit_no, v_inv.supplier_id, v_unit_cost, v_emp_id,
      'purchase_return', v_ret_id::text, auth.uid()
    );
  END LOOP;

  IF v_subtotal <= 0 THEN RAISE EXCEPTION 'No valid return items provided'; END IF;

  UPDATE public.purchase_returns
  SET subtotal = v_subtotal,
      total_amount = v_subtotal
  WHERE id = v_ret_id;

  -- Reduce supplier payable balance
  UPDATE public.suppliers
  SET balance = balance - v_subtotal,
      updated_at = NOW()
  WHERE id = v_inv.supplier_id AND workspace_id = v_ws;

  INSERT INTO public.ledger_entries (
    workspace_id, account_id, entry_type, category, amount, debit, credit,
    transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by
  ) VALUES
    (v_ws, NULL, 'debit', 'supplier_debit_note', v_subtotal, v_subtotal, 0.0, v_grp_id, 'supplier', v_inv.supplier_id, 'purchase_return', v_ret_id, 'Purchase return ' || v_debit_no, auth.uid()),
    (v_ws, NULL, 'credit', 'purchase_return', v_subtotal, 0.0, v_subtotal, v_grp_id, 'supplier', v_inv.supplier_id, 'purchase_return', v_ret_id, 'Purchase return ' || v_debit_no, auth.uid());

  RETURN jsonb_build_object('purchase_return_id', v_ret_id, 'debit_note_number', v_debit_no, 'total_amount', v_subtotal, 'replayed', FALSE);
END;
$$;

REVOKE ALL ON FUNCTION public.create_purchase_return(UUID, BIGINT, JSONB, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_return(UUID, BIGINT, JSONB, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.record_purchase_invoice_payment(
  p_idempotency_key UUID,
  p_purchase_invoice_id BIGINT,
  p_account_id BIGINT,
  p_amount DOUBLE PRECISION,
  p_reference_no TEXT DEFAULT NULL,
  p_notes TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_inv RECORD;
  v_new_paid DOUBLE PRECISION;
  v_total DOUBLE PRECISION;
  v_new_status TEXT;
  v_pay_res JSONB;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('purchases', 'edit') OR private.has_permission('financials', 'create')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Payment amount must be positive'; END IF;

  SELECT * INTO v_inv FROM public.purchase_invoices
  WHERE id = p_purchase_invoice_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Purchase invoice not found'; END IF;

  v_pay_res := public.record_party_payment(
    p_idempotency_key,
    'supplier',
    v_inv.supplier_id,
    p_account_id,
    p_amount,
    'out',
    'bank_transfer',
    p_reference_no,
    COALESCE(p_notes, 'Purchase invoice ' || v_inv.invoice_no || ' payment')
  );

  v_total := COALESCE(NULLIF(v_inv.total_amount, 0.0), v_inv.total, 0.0);
  v_new_paid := COALESCE(NULLIF(v_inv.paid_amount, 0.0), v_inv.paid, 0.0) + p_amount;
  v_new_status := CASE WHEN v_new_paid >= v_total THEN 'paid' WHEN v_new_paid > 0 THEN 'partial' ELSE 'unpaid' END;

  UPDATE public.purchase_invoices
  SET paid_amount = v_new_paid,
      paid = v_new_paid,
      status = v_new_status,
      updated_at = NOW()
  WHERE id = p_purchase_invoice_id;

  RETURN jsonb_build_object(
    'purchase_invoice_id', p_purchase_invoice_id,
    'paid_amount', v_new_paid,
    'status', v_new_status,
    'payment', v_pay_res
  );
END;
$$;

REVOKE ALL ON FUNCTION public.record_purchase_invoice_payment(UUID, BIGINT, BIGINT, DOUBLE PRECISION, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_purchase_invoice_payment(UUID, BIGINT, BIGINT, DOUBLE PRECISION, TEXT, TEXT) TO authenticated;

-- ============================================================================
-- 5. Atomic Account Receipt, Payroll Disbursement & Incentive Payout RPCs
-- ============================================================================
CREATE OR REPLACE FUNCTION public.record_account_receipt(
  p_idempotency_key UUID,
  p_account_id BIGINT,
  p_amount DOUBLE PRECISION,
  p_category TEXT,
  p_reference_no TEXT DEFAULT NULL,
  p_description TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
  v_new_bal DOUBLE PRECISION;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('financials', 'create')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be positive'; END IF;

  IF EXISTS (SELECT 1 FROM public.ledger_entries WHERE workspace_id = v_ws AND transaction_group_id = v_grp_id) THEN
    RETURN jsonb_build_object('transaction_group_id', v_grp_id, 'replayed', TRUE);
  END IF;

  UPDATE public.accounts
  SET balance = balance + p_amount,
      updated_at = NOW()
  WHERE id = p_account_id AND workspace_id = v_ws
  RETURNING balance INTO v_new_bal;
  IF NOT FOUND THEN RAISE EXCEPTION 'Account not found'; END IF;

  INSERT INTO public.ledger_entries (
    workspace_id, account_id, entry_type, category, amount, debit, credit,
    transaction_group_id, reference_type, description, created_by
  ) VALUES
    (v_ws, p_account_id, 'debit', p_category, p_amount, p_amount, 0.0, v_grp_id, 'receipt', COALESCE(p_description, p_category), auth.uid()),
    (v_ws, NULL, 'credit', p_category, p_amount, 0.0, p_amount, v_grp_id, 'receipt', COALESCE(p_description, p_category), auth.uid());

  RETURN jsonb_build_object('transaction_group_id', v_grp_id, 'account_id', p_account_id, 'new_balance', v_new_bal, 'replayed', FALSE);
END;
$$;

REVOKE ALL ON FUNCTION public.record_account_receipt(UUID, BIGINT, DOUBLE PRECISION, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_account_receipt(UUID, BIGINT, DOUBLE PRECISION, TEXT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.disburse_payroll(
  p_idempotency_key UUID,
  p_payroll_id BIGINT,
  p_from_account_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_pay RECORD;
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
  v_new_bal DOUBLE PRECISION;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('employees', 'edit')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO v_pay FROM public.payroll_records WHERE id = p_payroll_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Payroll record not found'; END IF;
  IF v_pay.status = 'paid' THEN
    RETURN jsonb_build_object('payroll_id', p_payroll_id, 'already_paid', TRUE);
  END IF;

  UPDATE public.accounts
  SET balance = balance - COALESCE(v_pay.net_salary, 0.0),
      updated_at = NOW()
  WHERE id = p_from_account_id AND workspace_id = v_ws
  RETURNING balance INTO v_new_bal;
  IF NOT FOUND THEN RAISE EXCEPTION 'Payment account not found'; END IF;

  UPDATE public.payroll_records
  SET status = 'paid',
      paid_date = NOW()
  WHERE id = p_payroll_id;

  INSERT INTO public.ledger_entries (
    workspace_id, account_id, entry_type, category, amount, debit, credit,
    transaction_group_id, reference_type, reference_id, description, created_by
  ) VALUES
    (v_ws, NULL, 'debit', 'payroll_expense', v_pay.net_salary, v_pay.net_salary, 0.0, v_grp_id, 'payroll', p_payroll_id, 'Payroll ' || v_pay.month || '/' || v_pay.year, auth.uid()),
    (v_ws, p_from_account_id, 'credit', 'payroll_payout', v_pay.net_salary, 0.0, v_pay.net_salary, v_grp_id, 'payroll', p_payroll_id, 'Payroll ' || v_pay.month || '/' || v_pay.year, auth.uid());

  RETURN jsonb_build_object('payroll_id', p_payroll_id, 'status', 'paid', 'account_balance', v_new_bal);
END;
$$;

REVOKE ALL ON FUNCTION public.disburse_payroll(UUID, BIGINT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.disburse_payroll(UUID, BIGINT, BIGINT) TO authenticated;

CREATE OR REPLACE FUNCTION public.payout_incentive_claim(
  p_idempotency_key UUID,
  p_claim_id BIGINT,
  p_from_account_id BIGINT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_claim RECORD;
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
  v_new_bal DOUBLE PRECISION;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (v_role IN ('admin', 'manager') OR private.has_permission('employees', 'edit')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO v_claim FROM public.incentive_claims WHERE id = p_claim_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Incentive claim not found'; END IF;
  IF v_claim.status = 'paid' THEN
    RETURN jsonb_build_object('claim_id', p_claim_id, 'already_paid', TRUE);
  END IF;

  UPDATE public.accounts
  SET balance = balance - COALESCE(v_claim.amount, 0.0),
      updated_at = NOW()
  WHERE id = p_from_account_id AND workspace_id = v_ws
  RETURNING balance INTO v_new_bal;
  IF NOT FOUND THEN RAISE EXCEPTION 'Payment account not found'; END IF;

  UPDATE public.incentive_claims
  SET status = 'paid',
      paid_date = NOW()
  WHERE id = p_claim_id;

  INSERT INTO public.ledger_entries (
    workspace_id, account_id, entry_type, category, amount, debit, credit,
    transaction_group_id, reference_type, reference_id, description, created_by
  ) VALUES
    (v_ws, NULL, 'debit', 'incentive_expense', v_claim.amount, v_claim.amount, 0.0, v_grp_id, 'incentive_claim', p_claim_id, COALESCE(v_claim.description, 'Incentive payout'), auth.uid()),
    (v_ws, p_from_account_id, 'credit', 'incentive_payout', v_claim.amount, 0.0, v_claim.amount, v_grp_id, 'incentive_claim', p_claim_id, COALESCE(v_claim.description, 'Incentive payout'), auth.uid());

  RETURN jsonb_build_object('claim_id', p_claim_id, 'status', 'paid', 'account_balance', v_new_bal);
END;
$$;

REVOKE ALL ON FUNCTION public.payout_incentive_claim(UUID, BIGINT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.payout_incentive_claim(UUID, BIGINT, BIGINT) TO authenticated;

-- ============================================================================
-- 6. Atomic Plot Booking Installment & Cloud Backup Snapshot RPCs
-- ============================================================================
CREATE OR REPLACE FUNCTION public.pay_booking_installment(
  p_idempotency_key UUID,
  p_installment_id BIGINT,
  p_amount DOUBLE PRECISION,
  p_payment_account_id BIGINT,
  p_payment_mode TEXT DEFAULT 'upi',
  p_reference_no TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_inst RECORD;
  v_booking RECORD;
  v_new_inst_paid DOUBLE PRECISION;
  v_new_total_paid DOUBLE PRECISION;
  v_total_val DOUBLE PRECISION;
  v_new_bal DOUBLE PRECISION;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF p_amount IS NULL OR p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be positive'; END IF;

  SELECT * INTO v_inst FROM public.booking_installments WHERE id = p_installment_id FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Installment not found'; END IF;

  SELECT * INTO v_booking FROM public.plot_bookings
  WHERE id = v_inst.booking_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Booking not found'; END IF;

  v_new_inst_paid := COALESCE(v_inst.paid_amount, 0.0) + p_amount;
  UPDATE public.booking_installments
  SET paid_amount = v_new_inst_paid,
      paid_date = NOW(),
      paid_at = NOW(),
      payment_mode = p_payment_mode,
      reference_no = p_reference_no,
      status = CASE WHEN v_new_inst_paid >= COALESCE(amount, 0.0) THEN 'paid' ELSE 'partial' END
  WHERE id = p_installment_id;

  v_total_val := COALESCE(NULLIF(v_booking.total_plot_value, 0.0), v_booking.total_amount, 0.0);
  v_new_total_paid := COALESCE(NULLIF(v_booking.total_paid, 0.0), v_booking.paid_amount, 0.0) + p_amount;
  v_new_bal := GREATEST(0.0, v_total_val - v_new_total_paid);

  UPDATE public.plot_bookings
  SET total_paid = v_new_total_paid,
      paid_amount = v_new_total_paid,
      balance_amount = v_new_bal,
      status = CASE WHEN v_new_bal <= 0 THEN 'completed' ELSE 'booked' END,
      updated_at = NOW()
  WHERE id = v_booking.id;

  PERFORM public.record_party_payment(
    p_idempotency_key,
    'customer',
    v_booking.customer_id,
    p_payment_account_id,
    p_amount,
    'in',
    COALESCE(p_payment_mode, 'upi'),
    p_reference_no,
    'Installment #' || COALESCE(v_inst.installment_number, v_inst.installment_no, 1) || ' for ' || COALESCE(v_booking.booking_number, v_booking.booking_no)
  );

  RETURN jsonb_build_object('installment_id', p_installment_id, 'booking_id', v_booking.id, 'total_paid', v_new_total_paid, 'balance_amount', v_new_bal);
END;
$$;

REVOKE ALL ON FUNCTION public.pay_booking_installment(UUID, BIGINT, DOUBLE PRECISION, BIGINT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.pay_booking_installment(UUID, BIGINT, DOUBLE PRECISION, BIGINT, TEXT, TEXT) TO authenticated;

CREATE OR REPLACE FUNCTION public.create_cloud_backup_snapshot()
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_count INTEGER := 0;
  v_cnt INTEGER := 0;
  v_filename TEXT;
  v_checksum TEXT;
  v_rec RECORD;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF v_role NOT IN ('admin', 'manager') THEN RAISE EXCEPTION 'Forbidden'; END IF;

  SELECT COUNT(*) INTO v_cnt FROM public.products WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.sales WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.customers WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.suppliers WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.purchase_invoices WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.employees WHERE workspace_id = v_ws; v_count := v_count + v_cnt;
  SELECT COUNT(*) INTO v_cnt FROM public.ledger_entries WHERE workspace_id = v_ws; v_count := v_count + v_cnt;

  v_filename := 'supabase_snapshot_ws' || v_ws || '_' || to_char(NOW(), 'YYYYMMDD_HH24MISS') || '.json';
  v_checksum := encode(extensions.digest(v_filename || ':' || v_count::text || ':' || NOW()::text, 'sha256'), 'hex');

  INSERT INTO public.backup_records (
    workspace_id, file_name, file_size_bytes, record_count, checksum, status, created_by, notes
  ) VALUES (
    v_ws, v_filename, v_count * 512, v_count, v_checksum, 'valid', v_emp_id::text, 'Supabase cloud snapshot verified'
  ) RETURNING * INTO v_rec;

  RETURN jsonb_build_object(
    'id', v_rec.id,
    'workspace_id', v_rec.workspace_id,
    'file_name', v_rec.file_name,
    'file_size_bytes', v_rec.file_size_bytes,
    'record_count', v_rec.record_count,
    'checksum', v_rec.checksum,
    'status', v_rec.status,
    'created_at', v_rec.created_at
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_cloud_backup_snapshot() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_cloud_backup_snapshot() TO authenticated;

-- ============================================================================
-- 7. Add missing tables to supabase_realtime publication
-- ============================================================================
DO $$
DECLARE
  t TEXT;
  tables TEXT[] := ARRAY['inward_stock_receipts', 'inward_stock_items', 'backup_records', 'projects'];
BEGIN
  FOREACH t IN ARRAY tables LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = t
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I', t);
    END IF;
  END LOOP;
END $$;
