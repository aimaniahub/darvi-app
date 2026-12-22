-- Phase 3: Atomic PostgreSQL RPCs for Sales, Returns, Voids, Purchases, Financials, CRM/Plots & Reports
-- All RPCs are SECURITY DEFINER, set safe search_path, validate auth.uid() & workspace/role via private.*,
-- use FOR UPDATE row locking, server-side document counters, and idempotency keys.

-- 1. Server-controlled unique document number generator (private helper)
CREATE OR REPLACE FUNCTION private.next_document_number(
  p_workspace_id BIGINT,
  p_counter_type TEXT,
  p_prefix TEXT
)
RETURNS TEXT
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_period TEXT := to_char(NOW() AT TIME ZONE 'Asia/Kolkata', 'YYYYMMDD');
  v_seq INTEGER;
BEGIN
  INSERT INTO public.invoice_counters (workspace_id, counter_type, period_key, last_seq)
  VALUES (p_workspace_id, p_counter_type, v_period, 1)
  ON CONFLICT (workspace_id, counter_type, period_key)
  DO UPDATE SET last_seq = public.invoice_counters.last_seq + 1, updated_at = NOW()
  RETURNING last_seq INTO v_seq;

  RETURN p_prefix || v_period || '-' || lpad(v_seq::TEXT, 4, '0');
END;
$$;

REVOKE ALL ON FUNCTION private.next_document_number(BIGINT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.next_document_number(BIGINT, TEXT, TEXT) TO service_role;

-- 2. Atomic POS Sale Creation
CREATE OR REPLACE FUNCTION public.create_pos_sale(
  p_idempotency_key UUID,
  p_customer_id BIGINT DEFAULT NULL,
  p_customer_name TEXT DEFAULT NULL,
  p_customer_phone TEXT DEFAULT NULL,
  p_customer_address TEXT DEFAULT NULL,
  p_items JSONB DEFAULT '[]'::JSONB,
  p_payments JSONB DEFAULT '[]'::JSONB,
  p_order_discount DOUBLE PRECISION DEFAULT 0.0,
  p_payment_method TEXT DEFAULT 'cash',
  p_notes TEXT DEFAULT NULL,
  p_held_bill_id BIGINT DEFAULT NULL,
  p_receipt_text TEXT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_emp_name TEXT;
  v_existing RECORD;
  v_allow_neg BOOLEAN := FALSE;
  v_tax_enabled BOOLEAN := TRUE;
  v_default_tax_rate DOUBLE PRECISION := 0.0;
  v_item JSONB;
  v_prod RECORD;
  v_qty INTEGER;
  v_price DOUBLE PRECISION;
  v_disc DOUBLE PRECISION;
  v_gst_rate DOUBLE PRECISION;
  v_line_sub DOUBLE PRECISION;
  v_line_tax DOUBLE PRECISION;
  v_line_total DOUBLE PRECISION;
  v_subtotal DOUBLE PRECISION := 0.0;
  v_tax_total DOUBLE PRECISION := 0.0;
  v_total_before_round DOUBLE PRECISION := 0.0;
  v_total DOUBLE PRECISION := 0.0;
  v_round_off DOUBLE PRECISION := 0.0;
  v_paid DOUBLE PRECISION := 0.0;
  v_change DOUBLE PRECISION := 0.0;
  v_credit_due DOUBLE PRECISION := 0.0;
  v_invoice_no TEXT;
  v_sale_id BIGINT;
  v_new_stock INTEGER;
  v_rem_batch_qty INTEGER;
  v_batch RECORD;
  v_deduct INTEGER;
  v_pay JSONB;
  v_pay_amt DOUBLE PRECISION;
  v_pay_method TEXT;
  v_acc_id BIGINT;
  v_grp_id UUID := gen_random_uuid();
  v_rule RECORD;
  v_inc_amt DOUBLE PRECISION;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN
    RAISE EXCEPTION 'Unauthorized: active employee session required';
  END IF;
  IF NOT private.has_permission('pos', 'create') THEN
    RAISE EXCEPTION 'Forbidden: POS create permission required';
  END IF;
  IF p_items IS NULL OR jsonb_array_length(p_items) = 0 THEN
    RAISE EXCEPTION 'Cannot create sale with empty cart';
  END IF;

  -- Idempotency check
  IF p_idempotency_key IS NOT NULL THEN
    SELECT id, invoice_no, total, paid, status INTO v_existing
    FROM public.sales
    WHERE idempotency_key = p_idempotency_key AND workspace_id = v_ws
    LIMIT 1;
    IF FOUND THEN
      RETURN jsonb_build_object(
        'sale_id', v_existing.id,
        'invoice_no', v_existing.invoice_no,
        'total', v_existing.total,
        'paid', v_existing.paid,
        'status', v_existing.status,
        'idempotent_replay', TRUE
      );
    END IF;
  END IF;

  SELECT name INTO v_emp_name FROM public.employees WHERE id = v_emp_id;
  SELECT COALESCE(allow_negative_stock, FALSE), COALESCE(tax_enabled, TRUE), COALESCE(tax_rate, 0.0)
  INTO v_allow_neg, v_tax_enabled, v_default_tax_rate
  FROM public.app_settings WHERE workspace_id = v_ws LIMIT 1;

  -- Validate customer belongs to workspace if provided
  IF p_customer_id IS NOT NULL THEN
    PERFORM 1 FROM public.customers WHERE id = p_customer_id AND workspace_id = v_ws FOR UPDATE;
    IF NOT FOUND THEN
      RAISE EXCEPTION 'Customer not found in workspace';
    END IF;
  END IF;

  -- Pass 1: Lock products, validate stock, compute totals
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := COALESCE((v_item->>'qty')::INTEGER, 0);
    IF v_qty <= 0 THEN
      RAISE EXCEPTION 'Item quantity must be positive';
    END IF;

    SELECT * INTO v_prod
    FROM public.products
    WHERE id = (v_item->>'product_id')::BIGINT
      AND workspace_id = v_ws
    FOR UPDATE;

    IF NOT FOUND THEN
      RAISE EXCEPTION 'Product % not found in workspace', (v_item->>'product_id');
    END IF;

    IF NOT v_allow_neg AND v_prod.stock_qty < v_qty THEN
      RAISE EXCEPTION 'Insufficient stock for % (available: %, requested: %)', v_prod.name, v_prod.stock_qty, v_qty;
    END IF;

    v_price := COALESCE((v_item->>'price')::DOUBLE PRECISION, v_prod.price);
    v_disc := GREATEST(COALESCE((v_item->>'discount')::DOUBLE PRECISION, 0.0), 0.0);
    v_gst_rate := CASE WHEN v_tax_enabled THEN COALESCE((v_item->>'gst_rate')::DOUBLE PRECISION, v_prod.gst_rate, 0.0) ELSE 0.0 END;
    v_line_sub := GREATEST((v_price * v_qty) - v_disc, 0.0);
    v_line_tax := round((v_line_sub * v_gst_rate / 100.0)::NUMERIC, 2)::DOUBLE PRECISION;
    v_subtotal := v_subtotal + v_line_sub;
    v_tax_total := v_tax_total + v_line_tax;
  END LOOP;

  v_total_before_round := GREATEST(v_subtotal - GREATEST(COALESCE(p_order_discount, 0.0), 0.0) + v_tax_total, 0.0);
  v_total := round(v_total_before_round::NUMERIC, 0)::DOUBLE PRECISION;
  v_round_off := round((v_total - v_total_before_round)::NUMERIC, 2)::DOUBLE PRECISION;

  -- Sum payments
  IF p_payments IS NOT NULL AND jsonb_array_length(p_payments) > 0 THEN
    FOR v_pay IN SELECT * FROM jsonb_array_elements(p_payments)
    LOOP
      v_pay_amt := GREATEST(COALESCE((v_pay->>'amount')::DOUBLE PRECISION, 0.0), 0.0);
      v_paid := v_paid + v_pay_amt;
    END LOOP;
  END IF;
  v_change := GREATEST(v_paid - v_total, 0.0);
  v_credit_due := GREATEST(v_total - v_paid, 0.0);

  v_invoice_no := private.next_document_number(v_ws, 'INV', 'INV-');

  INSERT INTO public.sales (
    workspace_id, invoice_no, customer_id, employee_id, cashier_name,
    subtotal, discount_total, taxable_amount, tax_total, cgst_total, sgst_total, igst_total,
    round_off, total, paid, change_amount, payment_method, status, notes,
    receipt_text, customer_name, customer_phone, customer_address,
    idempotency_key, created_by
  ) VALUES (
    v_ws, v_invoice_no, p_customer_id, v_emp_id, v_emp_name,
    v_subtotal, COALESCE(p_order_discount, 0.0), GREATEST(v_subtotal - COALESCE(p_order_discount, 0.0), 0.0),
    v_tax_total, round((v_tax_total / 2.0)::NUMERIC, 2)::DOUBLE PRECISION, round((v_tax_total / 2.0)::NUMERIC, 2)::DOUBLE PRECISION, 0.0,
    v_round_off, v_total, v_paid, v_change, COALESCE(p_payment_method, 'cash'), 'completed', p_notes,
    p_receipt_text, p_customer_name, p_customer_phone, p_customer_address,
    p_idempotency_key, auth.uid()
  )
  RETURNING id INTO v_sale_id;

  -- Pass 2: Insert sale_items, deduct stock & FEFO batches, insert stock_movements
  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := (v_item->>'qty')::INTEGER;
    SELECT * INTO v_prod FROM public.products WHERE id = (v_item->>'product_id')::BIGINT;
    v_price := COALESCE((v_item->>'price')::DOUBLE PRECISION, v_prod.price);
    v_disc := GREATEST(COALESCE((v_item->>'discount')::DOUBLE PRECISION, 0.0), 0.0);
    v_gst_rate := CASE WHEN v_tax_enabled THEN COALESCE((v_item->>'gst_rate')::DOUBLE PRECISION, v_prod.gst_rate, 0.0) ELSE 0.0 END;
    v_line_sub := GREATEST((v_price * v_qty) - v_disc, 0.0);
    v_line_tax := round((v_line_sub * v_gst_rate / 100.0)::NUMERIC, 2)::DOUBLE PRECISION;
    v_line_total := v_line_sub + v_line_tax;

    INSERT INTO public.sale_items (
      sale_id, product_id, name_snapshot, cost_snapshot, price_snapshot,
      qty, discount, gst_rate, tax_amount, hsn_code, line_total
    ) VALUES (
      v_sale_id, v_prod.id, v_prod.name, v_prod.cost, v_price,
      v_qty, v_disc, v_gst_rate, v_line_tax, v_prod.hsn_code, v_line_total
    );

    v_new_stock := v_prod.stock_qty - v_qty;
    UPDATE public.products SET stock_qty = v_new_stock, updated_by = auth.uid() WHERE id = v_prod.id;

    -- FEFO batch deduction
    v_rem_batch_qty := v_qty;
    FOR v_batch IN
      SELECT id, quantity FROM public.product_batches
      WHERE workspace_id = v_ws AND product_id = v_prod.id AND quantity > 0 AND status = 'active'
      ORDER BY expiry_date ASC NULLS LAST, id ASC
      FOR UPDATE
    LOOP
      EXIT WHEN v_rem_batch_qty <= 0;
      v_deduct := LEAST(v_batch.quantity, v_rem_batch_qty);
      UPDATE public.product_batches
      SET quantity = quantity - v_deduct,
          status = CASE WHEN quantity - v_deduct <= 0 THEN 'depleted' ELSE status END
      WHERE id = v_batch.id;
      v_rem_batch_qty := v_rem_batch_qty - v_deduct;
    END LOOP;

    INSERT INTO public.stock_movements (
      workspace_id, product_id, type, qty_change, reason, reference_type, reference_id,
      employee_id, unit_cost, balance_after, created_by
    ) VALUES (
      v_ws, v_prod.id, 'sale', -v_qty, 'POS Sale ' || v_invoice_no, 'sale', v_invoice_no,
      v_emp_id, v_prod.cost, v_new_stock, auth.uid()
    );
  END LOOP;

  -- Pass 3: Payments, Account Balances & Double-Entry Ledger
  IF p_payments IS NOT NULL AND jsonb_array_length(p_payments) > 0 THEN
    FOR v_pay IN SELECT * FROM jsonb_array_elements(p_payments)
    LOOP
      v_pay_amt := GREATEST(COALESCE((v_pay->>'amount')::DOUBLE PRECISION, 0.0), 0.0);
      v_pay_method := COALESCE(v_pay->>'payment_method', COALESCE(p_payment_method, 'cash'));
      v_acc_id := NULLIF(v_pay->>'account_id', '')::BIGINT;
      IF v_pay_amt > 0 AND v_pay_method <> 'credit' THEN
        IF v_acc_id IS NULL THEN
          SELECT id INTO v_acc_id FROM public.accounts WHERE workspace_id = v_ws AND is_active = TRUE ORDER BY is_default DESC, id ASC LIMIT 1;
        END IF;

        INSERT INTO public.payments (
          workspace_id, party_type, party_id, account_id, amount, direction,
          payment_method, reference_type, reference_id, reference_no, notes, created_by
        ) VALUES (
          v_ws, 'customer', COALESCE(p_customer_id, 0), v_acc_id, v_pay_amt, 'in',
          v_pay_method, 'sale', v_sale_id, v_invoice_no, 'POS Sale Payment', auth.uid()
        );

        IF v_acc_id IS NOT NULL THEN
          UPDATE public.accounts SET balance = balance + v_pay_amt WHERE id = v_acc_id AND workspace_id = v_ws;
        END IF;

        INSERT INTO public.ledger_entries (
          workspace_id, account_id, entry_type, category, amount, debit, credit,
          transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by
        ) VALUES (
          v_ws, v_acc_id, 'debit', 'sale_receipt', v_pay_amt, v_pay_amt, 0.0,
          v_grp_id, 'customer', p_customer_id, 'sale', v_sale_id, 'Receipt for ' || v_invoice_no, auth.uid()
        );
      END IF;
    END LOOP;
  END IF;

  -- Balancing credit entry for Sales Revenue
  IF v_total > 0 THEN
    INSERT INTO public.ledger_entries (
      workspace_id, account_id, entry_type, category, amount, debit, credit,
      transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by
    ) VALUES (
      v_ws, NULL, 'credit', 'sales_revenue', v_total, 0.0, v_total,
      v_grp_id, 'customer', p_customer_id, 'sale', v_sale_id, 'Sales revenue ' || v_invoice_no, auth.uid()
    );
  END IF;

  -- Update customer receivable if credit due
  IF p_customer_id IS NOT NULL AND v_credit_due > 0 THEN
    UPDATE public.customers
    SET balance = balance + v_credit_due,
        outstanding_balance = outstanding_balance + v_credit_due
    WHERE id = p_customer_id AND workspace_id = v_ws;

    INSERT INTO public.ledger_entries (
      workspace_id, account_id, entry_type, category, amount, debit, credit,
      transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by
    ) VALUES (
      v_ws, NULL, 'debit', 'customer_receivable', v_credit_due, v_credit_due, 0.0,
      v_grp_id, 'customer', p_customer_id, 'sale', v_sale_id, 'Credit receivable ' || v_invoice_no, auth.uid()
    );
  END IF;

  -- Evaluate active incentive rules
  FOR v_rule IN
    SELECT * FROM public.incentive_rules
    WHERE workspace_id = v_ws AND is_active = TRUE
      AND (employee_id IS NULL OR employee_id = v_emp_id)
      AND v_total >= threshold_amount
  LOOP
    v_inc_amt := CASE
      WHEN v_rule.rule_type = 'percentage' THEN round((v_total * v_rule.reward_rate / 100.0)::NUMERIC, 2)::DOUBLE PRECISION
      ELSE v_rule.reward_rate
    END;
    IF v_inc_amt > 0 THEN
      INSERT INTO public.incentive_claims (workspace_id, employee_id, sale_id, amount, description, status)
      VALUES (v_ws, v_emp_id, v_sale_id, v_inc_amt, v_rule.name || ' (' || v_invoice_no || ')', 'pending');
    END IF;
  END LOOP;

  -- Remove held bill if resumed
  IF p_held_bill_id IS NOT NULL THEN
    DELETE FROM public.held_bills WHERE id = p_held_bill_id AND workspace_id = v_ws;
  END IF;

  RETURN jsonb_build_object(
    'sale_id', v_sale_id,
    'invoice_no', v_invoice_no,
    'total', v_total,
    'paid', v_paid,
    'change_amount', v_change,
    'status', 'completed',
    'idempotent_replay', FALSE
  );
END;
$$;

REVOKE ALL ON FUNCTION public.create_pos_sale(UUID, BIGINT, TEXT, TEXT, TEXT, JSONB, JSONB, DOUBLE PRECISION, TEXT, TEXT, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_pos_sale(UUID, BIGINT, TEXT, TEXT, TEXT, JSONB, JSONB, DOUBLE PRECISION, TEXT, TEXT, BIGINT, TEXT) TO authenticated, service_role;

-- 3. Atomic Sales Return
CREATE OR REPLACE FUNCTION public.process_sale_return(
  p_idempotency_key UUID,
  p_sale_id BIGINT,
  p_items JSONB,
  p_refund_account_id BIGINT DEFAULT NULL,
  p_reason TEXT DEFAULT 'Customer return'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_sale RECORD;
  v_item JSONB;
  v_si RECORD;
  v_ret_qty INTEGER;
  v_refund_amt DOUBLE PRECISION := 0.0;
  v_line_refund DOUBLE PRECISION;
  v_new_stock INTEGER;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN
    RAISE EXCEPTION 'Unauthorized';
  END IF;
  IF NOT (private.has_permission('pos', 'edit') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden: return permission required';
  END IF;

  SELECT * INTO v_sale FROM public.sales WHERE id = p_sale_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found';
  END IF;
  IF v_sale.status = 'cancelled' THEN
    RAISE EXCEPTION 'Cannot return a cancelled sale';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_ret_qty := COALESCE((v_item->>'qty')::INTEGER, 0);
    IF v_ret_qty <= 0 THEN CONTINUE; END IF;

    SELECT * INTO v_si FROM public.sale_items
    WHERE sale_id = p_sale_id AND product_id = (v_item->>'product_id')::BIGINT
    FOR UPDATE LIMIT 1;

    IF NOT FOUND OR v_ret_qty > v_si.qty THEN
      RAISE EXCEPTION 'Invalid return quantity for product %', (v_item->>'product_id');
    END IF;

    v_line_refund := round(((v_si.line_total / GREATEST(v_si.qty, 1)) * v_ret_qty)::NUMERIC, 2)::DOUBLE PRECISION;
    v_refund_amt := v_refund_amt + v_line_refund;

    UPDATE public.products
    SET stock_qty = stock_qty + v_ret_qty, updated_by = auth.uid()
    WHERE id = v_si.product_id AND workspace_id = v_ws
    RETURNING stock_qty INTO v_new_stock;

    INSERT INTO public.stock_movements (
      workspace_id, product_id, type, qty_change, reason, reference_type, reference_id,
      employee_id, unit_cost, balance_after, created_by
    ) VALUES (
      v_ws, v_si.product_id, 'return', v_ret_qty, COALESCE(p_reason, 'Sale Return') || ' (' || v_sale.invoice_no || ')',
      'sale_return', v_sale.invoice_no, v_emp_id, v_si.cost_snapshot, v_new_stock, auth.uid()
    );
  END LOOP;

  IF v_refund_amt <= 0 THEN
    RAISE EXCEPTION 'No valid return items provided';
  END IF;

  UPDATE public.sales
  SET status = CASE WHEN v_refund_amt >= v_sale.total THEN 'returned' ELSE 'partially_returned' END,
      notes = COALESCE(notes || E'\n', '') || 'Return: ' || COALESCE(p_reason, 'Customer return'),
      updated_at = NOW()
  WHERE id = p_sale_id;

  IF p_refund_account_id IS NOT NULL THEN
    UPDATE public.accounts SET balance = balance - v_refund_amt WHERE id = p_refund_account_id AND workspace_id = v_ws;
    INSERT INTO public.payments (
      workspace_id, party_type, party_id, account_id, amount, direction,
      payment_method, reference_type, reference_id, reference_no, notes, idempotency_key, created_by
    ) VALUES (
      v_ws, 'customer', COALESCE(v_sale.customer_id, 0), p_refund_account_id, v_refund_amt, 'out',
      'cash', 'sale_return', p_sale_id, v_sale.invoice_no, p_reason, p_idempotency_key, auth.uid()
    );
  END IF;

  INSERT INTO public.ledger_entries (
    workspace_id, account_id, entry_type, category, amount, debit, credit,
    transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by
  ) VALUES
    (v_ws, NULL, 'debit', 'sales_return', v_refund_amt, v_refund_amt, 0.0, v_grp_id, 'customer', v_sale.customer_id, 'sale', p_sale_id, 'Sales return ' || v_sale.invoice_no, auth.uid()),
    (v_ws, p_refund_account_id, 'credit', 'refund_payout', v_refund_amt, 0.0, v_refund_amt, v_grp_id, 'customer', v_sale.customer_id, 'sale', p_sale_id, 'Refund for ' || v_sale.invoice_no, auth.uid());

  RETURN jsonb_build_object('sale_id', p_sale_id, 'refund_amount', v_refund_amt, 'status', 'returned');
END;
$$;

REVOKE ALL ON FUNCTION public.process_sale_return(UUID, BIGINT, JSONB, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.process_sale_return(UUID, BIGINT, JSONB, BIGINT, TEXT) TO authenticated, service_role;

-- 4. Admin Soft-Void Sale (preserves financial history)
CREATE OR REPLACE FUNCTION public.void_sale_with_audit(
  p_sale_id BIGINT,
  p_reason TEXT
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
  v_sale RECORD;
  v_si RECORD;
  v_new_stock INTEGER;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL OR v_role <> 'admin' THEN
    RAISE EXCEPTION 'Forbidden: active administrator required';
  END IF;

  SELECT * INTO v_sale FROM public.sales WHERE id = p_sale_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN
    RAISE EXCEPTION 'Sale not found';
  END IF;
  IF v_sale.status = 'cancelled' THEN
    RETURN jsonb_build_object('sale_id', p_sale_id, 'status', 'cancelled', 'already_voided', TRUE);
  END IF;

  FOR v_si IN SELECT * FROM public.sale_items WHERE sale_id = p_sale_id
  LOOP
    IF v_si.product_id IS NOT NULL THEN
      UPDATE public.products SET stock_qty = stock_qty + v_si.qty, updated_by = auth.uid()
      WHERE id = v_si.product_id AND workspace_id = v_ws
      RETURNING stock_qty INTO v_new_stock;

      INSERT INTO public.stock_movements (
        workspace_id, product_id, type, qty_change, reason, reference_type, reference_id,
        employee_id, unit_cost, balance_after, created_by
      ) VALUES (
        v_ws, v_si.product_id, 'return', v_si.qty, 'Void ' || v_sale.invoice_no || ': ' || COALESCE(p_reason, ''),
        'sale_void', v_sale.invoice_no, v_emp_id, v_si.cost_snapshot, v_new_stock, auth.uid()
      );
    END IF;
  END LOOP;

  UPDATE public.sales
  SET status = 'cancelled',
      cancellation_reason = p_reason,
      cancelled_by = auth.uid(),
      cancelled_at = NOW()
  WHERE id = p_sale_id;

  UPDATE public.incentive_claims
  SET status = 'rejected'
  WHERE sale_id = p_sale_id AND workspace_id = v_ws AND status = 'pending';

  IF v_sale.total > 0 THEN
    INSERT INTO public.ledger_entries (
      workspace_id, entry_type, category, amount, debit, credit,
      transaction_group_id, reference_type, reference_id, description, created_by
    ) VALUES
      (v_ws, 'debit', 'sale_void', v_sale.total, v_sale.total, 0.0, v_grp_id, 'sale', p_sale_id, 'Void ' || v_sale.invoice_no, auth.uid()),
      (v_ws, 'credit', 'sale_void_offset', v_sale.total, 0.0, v_sale.total, v_grp_id, 'sale', p_sale_id, 'Void offset ' || v_sale.invoice_no, auth.uid());
  END IF;

  INSERT INTO public.user_activity_logs (workspace_id, username, module, action, details)
  VALUES (v_ws, (SELECT employee_code FROM public.employees WHERE id = v_emp_id), 'sales', 'void_sale',
          'Voided ' || v_sale.invoice_no || ': ' || COALESCE(p_reason, ''));

  RETURN jsonb_build_object('sale_id', p_sale_id, 'invoice_no', v_sale.invoice_no, 'status', 'cancelled');
END;
$$;

REVOKE ALL ON FUNCTION public.void_sale_with_audit(BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.void_sale_with_audit(BIGINT, TEXT) TO authenticated, service_role;

-- 5. Atomic Purchase Invoice & Supplier Payment
CREATE OR REPLACE FUNCTION public.create_purchase_invoice(
  p_idempotency_key UUID,
  p_supplier_id BIGINT,
  p_items JSONB,
  p_paid DOUBLE PRECISION DEFAULT 0.0,
  p_account_id BIGINT DEFAULT NULL,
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
  v_inv_no TEXT;
  v_pi_id BIGINT;
  v_item JSONB;
  v_prod RECORD;
  v_qty INTEGER;
  v_cost DOUBLE PRECISION;
  v_tax_rate DOUBLE PRECISION;
  v_line_total DOUBLE PRECISION;
  v_subtotal DOUBLE PRECISION := 0.0;
  v_tax_total DOUBLE PRECISION := 0.0;
  v_total DOUBLE PRECISION := 0.0;
  v_new_stock INTEGER;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (private.has_permission('purchases', 'create') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := COALESCE((v_item->>'qty')::INTEGER, 0);
    v_cost := COALESCE((v_item->>'unit_cost')::DOUBLE PRECISION, 0.0);
    v_tax_rate := COALESCE((v_item->>'tax_rate')::DOUBLE PRECISION, 0.0);
    v_subtotal := v_subtotal + (v_qty * v_cost);
    v_tax_total := v_tax_total + round(((v_qty * v_cost) * v_tax_rate / 100.0)::NUMERIC, 2)::DOUBLE PRECISION;
  END LOOP;
  v_total := v_subtotal + v_tax_total;
  v_inv_no := private.next_document_number(v_ws, 'PUR', 'PUR-');

  INSERT INTO public.purchase_invoices (workspace_id, invoice_no, supplier_id, subtotal, tax_total, total, paid, status, notes)
  VALUES (v_ws, v_inv_no, p_supplier_id, v_subtotal, v_tax_total, v_total, COALESCE(p_paid, 0.0),
          CASE WHEN COALESCE(p_paid, 0.0) >= v_total THEN 'paid' ELSE 'pending' END, p_notes)
  RETURNING id INTO v_pi_id;

  FOR v_item IN SELECT * FROM jsonb_array_elements(p_items)
  LOOP
    v_qty := COALESCE((v_item->>'qty')::INTEGER, 0);
    v_cost := COALESCE((v_item->>'unit_cost')::DOUBLE PRECISION, 0.0);
    v_tax_rate := COALESCE((v_item->>'tax_rate')::DOUBLE PRECISION, 0.0);
    v_line_total := (v_qty * v_cost) + round(((v_qty * v_cost) * v_tax_rate / 100.0)::NUMERIC, 2)::DOUBLE PRECISION;

    SELECT * INTO v_prod FROM public.products WHERE id = (v_item->>'product_id')::BIGINT AND workspace_id = v_ws FOR UPDATE;
    IF NOT FOUND THEN RAISE EXCEPTION 'Product not found'; END IF;

    INSERT INTO public.purchase_invoice_items (purchase_invoice_id, product_id, name_snapshot, qty, unit_cost, tax_rate, line_total)
    VALUES (v_pi_id, v_prod.id, v_prod.name, v_qty, v_cost, v_tax_rate, v_line_total);

    UPDATE public.products SET stock_qty = stock_qty + v_qty, cost = v_cost, updated_by = auth.uid()
    WHERE id = v_prod.id RETURNING stock_qty INTO v_new_stock;

    INSERT INTO public.product_batches (workspace_id, product_id, batch_number, cost_price, selling_price, quantity, initial_quantity, supplier_id)
    VALUES (v_ws, v_prod.id, COALESCE(v_item->>'batch_number', v_inv_no), v_cost, v_prod.price, v_qty, v_qty, p_supplier_id);

    INSERT INTO public.stock_movements (workspace_id, product_id, type, qty_change, reason, reference_type, reference_id, employee_id, unit_cost, balance_after, supplier_id, created_by)
    VALUES (v_ws, v_prod.id, 'purchase', v_qty, 'Purchase ' || v_inv_no, 'purchase', v_inv_no, v_emp_id, v_cost, v_new_stock, p_supplier_id, auth.uid());
  END LOOP;

  IF p_supplier_id IS NOT NULL AND (v_total - COALESCE(p_paid, 0.0)) > 0 THEN
    UPDATE public.suppliers SET balance = balance + (v_total - COALESCE(p_paid, 0.0)) WHERE id = p_supplier_id AND workspace_id = v_ws;
  END IF;

  IF COALESCE(p_paid, 0.0) > 0 AND p_account_id IS NOT NULL THEN
    UPDATE public.accounts SET balance = balance - p_paid WHERE id = p_account_id AND workspace_id = v_ws;
    INSERT INTO public.payments (workspace_id, party_type, party_id, account_id, amount, direction, payment_method, reference_type, reference_id, reference_no, idempotency_key, created_by)
    VALUES (v_ws, 'supplier', COALESCE(p_supplier_id, 0), p_account_id, p_paid, 'out', 'cash', 'purchase', v_pi_id, v_inv_no, p_idempotency_key, auth.uid());
  END IF;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by)
  VALUES
    (v_ws, NULL, 'debit', 'inventory_purchase', v_total, v_total, 0.0, v_grp_id, 'supplier', p_supplier_id, 'purchase', v_pi_id, 'Purchase ' || v_inv_no, auth.uid()),
    (v_ws, p_account_id, 'credit', 'purchase_payable_or_paid', v_total, 0.0, v_total, v_grp_id, 'supplier', p_supplier_id, 'purchase', v_pi_id, 'Purchase settlement ' || v_inv_no, auth.uid());

  RETURN jsonb_build_object('purchase_invoice_id', v_pi_id, 'invoice_no', v_inv_no, 'total', v_total);
END;
$$;

REVOKE ALL ON FUNCTION public.create_purchase_invoice(UUID, BIGINT, JSONB, DOUBLE PRECISION, BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.create_purchase_invoice(UUID, BIGINT, JSONB, DOUBLE PRECISION, BIGINT, TEXT) TO authenticated, service_role;

-- 6. Atomic Party Payment (Customer Receipt / Supplier Payout)
CREATE OR REPLACE FUNCTION public.record_party_payment(
  p_idempotency_key UUID,
  p_party_type TEXT,
  p_party_id BIGINT,
  p_account_id BIGINT,
  p_amount DOUBLE PRECISION,
  p_direction TEXT,
  p_payment_method TEXT DEFAULT 'cash',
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
  v_pay_id BIGINT;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be positive'; END IF;
  IF NOT (private.has_permission('parties', 'edit') OR private.has_permission('financials', 'create') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  INSERT INTO public.payments (
    workspace_id, party_type, party_id, account_id, amount, direction,
    payment_method, reference_no, notes, idempotency_key, created_by
  ) VALUES (
    v_ws, p_party_type, p_party_id, p_account_id, p_amount, p_direction,
    COALESCE(p_payment_method, 'cash'), p_reference_no, p_notes, p_idempotency_key, auth.uid()
  )
  RETURNING id INTO v_pay_id;

  IF p_party_type = 'customer' AND p_direction = 'in' THEN
    UPDATE public.customers
    SET balance = GREATEST(balance - p_amount, 0.0),
        outstanding_balance = GREATEST(outstanding_balance - p_amount, 0.0)
    WHERE id = p_party_id AND workspace_id = v_ws;
    UPDATE public.accounts SET balance = balance + p_amount WHERE id = p_account_id AND workspace_id = v_ws;
  ELSIF p_party_type = 'supplier' AND p_direction = 'out' THEN
    UPDATE public.suppliers SET balance = GREATEST(balance - p_amount, 0.0) WHERE id = p_party_id AND workspace_id = v_ws;
    UPDATE public.accounts SET balance = balance - p_amount WHERE id = p_account_id AND workspace_id = v_ws;
  END IF;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, party_type, party_id, reference_type, reference_id, description, created_by)
  VALUES
    (v_ws, p_account_id, CASE WHEN p_direction = 'in' THEN 'debit' ELSE 'credit' END, 'party_payment', p_amount,
     CASE WHEN p_direction = 'in' THEN p_amount ELSE 0.0 END,
     CASE WHEN p_direction = 'out' THEN p_amount ELSE 0.0 END,
     v_grp_id, p_party_type, p_party_id, 'payment', v_pay_id, COALESCE(p_notes, 'Party payment'), auth.uid()),
    (v_ws, NULL, CASE WHEN p_direction = 'in' THEN 'credit' ELSE 'debit' END, 'party_receivable_payable', p_amount,
     CASE WHEN p_direction = 'out' THEN p_amount ELSE 0.0 END,
     CASE WHEN p_direction = 'in' THEN p_amount ELSE 0.0 END,
     v_grp_id, p_party_type, p_party_id, 'payment', v_pay_id, COALESCE(p_notes, 'Party balance offset'), auth.uid());

  RETURN jsonb_build_object('payment_id', v_pay_id, 'amount', p_amount);
END;
$$;

REVOKE ALL ON FUNCTION public.record_party_payment(UUID, TEXT, BIGINT, BIGINT, DOUBLE PRECISION, TEXT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_party_payment(UUID, TEXT, BIGINT, BIGINT, DOUBLE PRECISION, TEXT, TEXT, TEXT, TEXT) TO authenticated, service_role;

-- 7. Approve / Reject Employee Request
CREATE OR REPLACE FUNCTION public.approve_employee_request(
  p_request_id BIGINT,
  p_approve BOOLEAN,
  p_review_note TEXT DEFAULT NULL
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
  v_reviewer TEXT;
  v_req RECORD;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL OR v_role NOT IN ('admin', 'manager') THEN
    RAISE EXCEPTION 'Forbidden: admin or manager required';
  END IF;

  SELECT * INTO v_req FROM public.employee_requests WHERE id = p_request_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Request not found'; END IF;
  IF v_req.status <> 'pending' THEN RAISE EXCEPTION 'Request already processed'; END IF;

  SELECT name INTO v_reviewer FROM public.employees WHERE id = v_emp_id;
  UPDATE public.employee_requests
  SET status = CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END,
      reviewed_by = v_reviewer,
      reviewed_by_user_id = auth.uid(),
      review_note = p_review_note,
      reviewed_at = NOW()
  WHERE id = p_request_id;

  RETURN jsonb_build_object('request_id', p_request_id, 'status', CASE WHEN p_approve THEN 'approved' ELSE 'rejected' END);
END;
$$;

REVOKE ALL ON FUNCTION public.approve_employee_request(BIGINT, BOOLEAN, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.approve_employee_request(BIGINT, BOOLEAN, TEXT) TO authenticated, service_role;

-- 8. Real HR Report Summary (replaces hardcoded 94.5%)
CREATE OR REPLACE FUNCTION public.get_hr_report_summary(
  p_month INTEGER DEFAULT EXTRACT(MONTH FROM CURRENT_DATE)::INTEGER,
  p_year INTEGER DEFAULT EXTRACT(YEAR FROM CURRENT_DATE)::INTEGER
)
RETURNS JSONB
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_ws BIGINT := private.current_workspace_id();
  v_emp_id BIGINT := private.current_employee_id();
  v_role TEXT := private.current_employee_role();
  v_total_emp INTEGER;
  v_present_count INTEGER;
  v_total_att INTEGER;
  v_att_pct DOUBLE PRECISION;
  v_payroll_total DOUBLE PRECISION;
BEGIN
  IF v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;

  SELECT count(*)::INTEGER INTO v_total_emp FROM public.employees WHERE workspace_id = v_ws AND is_active = TRUE;
  SELECT count(*)::INTEGER,
         count(*) FILTER (WHERE status IN ('present', 'half_day', 'late'))::INTEGER
  INTO v_total_att, v_present_count
  FROM public.attendances
  WHERE workspace_id = v_ws
    AND EXTRACT(MONTH FROM attendance_date) = p_month
    AND EXTRACT(YEAR FROM attendance_date) = p_year
    AND (v_role IN ('admin', 'manager') OR employee_id = v_emp_id);

  v_att_pct := CASE WHEN v_total_att > 0 THEN round((v_present_count::NUMERIC * 100.0 / v_total_att)::NUMERIC, 1)::DOUBLE PRECISION ELSE 0.0 END;

  SELECT COALESCE(SUM(net_salary), 0.0) INTO v_payroll_total
  FROM public.payroll_records
  WHERE workspace_id = v_ws AND month = p_month AND year = p_year
    AND (v_role IN ('admin', 'manager') OR employee_id = v_emp_id);

  RETURN jsonb_build_object(
    'active_employees', v_total_emp,
    'attendance_records', v_total_att,
    'present_records', v_present_count,
    'attendance_percentage', v_att_pct,
    'payroll_total', v_payroll_total
  );
END;
$$;

REVOKE ALL ON FUNCTION public.get_hr_report_summary(INTEGER, INTEGER) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_hr_report_summary(INTEGER, INTEGER) TO authenticated, service_role;
