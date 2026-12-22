-- Phase 3b: Remaining Atomic RPCs (Financials, Plots/Bookings, Quotations, CRM, Dashboard, Trial Balance) + Scoped Realtime Publication

CREATE OR REPLACE FUNCTION public.post_account_transaction(
  p_idempotency_key UUID,
  p_from_account_id BIGINT,
  p_to_account_id BIGINT,
  p_amount DOUBLE PRECISION,
  p_description TEXT DEFAULT 'Account transfer'
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (private.has_permission('financials', 'create') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be positive'; END IF;
  IF p_from_account_id = p_to_account_id THEN RAISE EXCEPTION 'Source and destination accounts must differ'; END IF;

  PERFORM 1 FROM public.accounts WHERE id = p_from_account_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Source account not found'; END IF;
  PERFORM 1 FROM public.accounts WHERE id = p_to_account_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Destination account not found'; END IF;

  UPDATE public.accounts SET balance = balance - p_amount WHERE id = p_from_account_id;
  UPDATE public.accounts SET balance = balance + p_amount WHERE id = p_to_account_id;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, reference_type, description, created_by)
  VALUES
    (v_ws, p_to_account_id, 'debit', 'transfer_in', p_amount, p_amount, 0.0, v_grp_id, 'transfer', p_description, auth.uid()),
    (v_ws, p_from_account_id, 'credit', 'transfer_out', p_amount, 0.0, p_amount, v_grp_id, 'transfer', p_description, auth.uid());

  RETURN jsonb_build_object('transaction_group_id', v_grp_id, 'amount', p_amount);
END;
$$;

REVOKE ALL ON FUNCTION public.post_account_transaction(UUID, BIGINT, BIGINT, DOUBLE PRECISION, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.post_account_transaction(UUID, BIGINT, BIGINT, DOUBLE PRECISION, TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.record_expense(
  p_idempotency_key UUID,
  p_category TEXT,
  p_amount DOUBLE PRECISION,
  p_account_id BIGINT,
  p_payment_method TEXT DEFAULT 'cash',
  p_vendor_payee TEXT DEFAULT NULL,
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
  v_exp_id BIGINT;
  v_grp_id UUID := COALESCE(p_idempotency_key, gen_random_uuid());
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (private.has_permission('financials', 'create') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;
  IF p_amount <= 0 THEN RAISE EXCEPTION 'Amount must be positive'; END IF;

  INSERT INTO public.expenses (workspace_id, category, amount, account_id, payment_method, vendor_payee, description, created_by)
  VALUES (v_ws, p_category, p_amount, p_account_id, COALESCE(p_payment_method, 'cash'), p_vendor_payee, p_description, auth.uid())
  RETURNING id INTO v_exp_id;

  IF p_account_id IS NOT NULL THEN
    UPDATE public.accounts SET balance = balance - p_amount WHERE id = p_account_id AND workspace_id = v_ws;
  END IF;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, reference_type, reference_id, description, created_by)
  VALUES
    (v_ws, NULL, 'debit', 'expense_' || lower(p_category), p_amount, p_amount, 0.0, v_grp_id, 'expense', v_exp_id, COALESCE(p_description, p_category), auth.uid()),
    (v_ws, p_account_id, 'credit', 'expense_payout', p_amount, 0.0, p_amount, v_grp_id, 'expense', v_exp_id, COALESCE(p_description, p_category), auth.uid());

  RETURN jsonb_build_object('expense_id', v_exp_id, 'amount', p_amount);
END;
$$;

REVOKE ALL ON FUNCTION public.record_expense(UUID, TEXT, DOUBLE PRECISION, BIGINT, TEXT, TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.record_expense(UUID, TEXT, DOUBLE PRECISION, BIGINT, TEXT, TEXT, TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.cancel_expense(
  p_expense_id BIGINT,
  p_reason TEXT
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_ws BIGINT := private.current_workspace_id();
  v_role TEXT := private.current_employee_role();
  v_exp RECORD;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF v_ws IS NULL OR v_role NOT IN ('admin', 'manager') THEN RAISE EXCEPTION 'Forbidden'; END IF;

  SELECT * INTO v_exp FROM public.expenses WHERE id = p_expense_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Expense not found'; END IF;
  IF v_exp.is_cancelled THEN RETURN jsonb_build_object('expense_id', p_expense_id, 'already_cancelled', TRUE); END IF;

  UPDATE public.expenses
  SET is_cancelled = TRUE, cancellation_reason = p_reason, cancelled_at = NOW()
  WHERE id = p_expense_id;

  IF v_exp.account_id IS NOT NULL THEN
    UPDATE public.accounts SET balance = balance + v_exp.amount WHERE id = v_exp.account_id AND workspace_id = v_ws;
  END IF;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, reference_type, reference_id, description, created_by)
  VALUES
    (v_ws, v_exp.account_id, 'debit', 'expense_reversal', v_exp.amount, v_exp.amount, 0.0, v_grp_id, 'expense', p_expense_id, 'Cancel expense: ' || COALESCE(p_reason, ''), auth.uid()),
    (v_ws, NULL, 'credit', 'expense_reversal_offset', v_exp.amount, 0.0, v_exp.amount, v_grp_id, 'expense', p_expense_id, 'Cancel expense offset', auth.uid());

  RETURN jsonb_build_object('expense_id', p_expense_id, 'is_cancelled', TRUE);
END;
$$;

REVOKE ALL ON FUNCTION public.cancel_expense(BIGINT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.cancel_expense(BIGINT, TEXT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.convert_lead_to_customer(p_lead_id BIGINT)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_emp_id BIGINT := private.current_employee_id();
  v_ws BIGINT := private.current_workspace_id();
  v_lead RECORD;
  v_cust_id BIGINT;
BEGIN
  IF v_emp_id IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;

  SELECT * INTO v_lead FROM public.leads WHERE id = p_lead_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Lead not found'; END IF;

  INSERT INTO public.customers (workspace_id, name, phone, email, address, notes)
  VALUES (v_ws, v_lead.name, v_lead.phone, v_lead.email, v_lead.address, 'Converted from lead #' || v_lead.id)
  RETURNING id INTO v_cust_id;

  UPDATE public.leads SET status = 'converted', updated_at = NOW() WHERE id = p_lead_id;
  INSERT INTO public.lead_activities (workspace_id, lead_id, employee_id, activity_type, notes)
  VALUES (v_ws, p_lead_id, v_emp_id, 'converted', 'Converted to customer #' || v_cust_id);

  RETURN jsonb_build_object('lead_id', p_lead_id, 'customer_id', v_cust_id);
END;
$$;

REVOKE ALL ON FUNCTION public.convert_lead_to_customer(BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.convert_lead_to_customer(BIGINT) TO authenticated, service_role;

CREATE OR REPLACE FUNCTION public.convert_quotation_to_sale(
  p_quotation_id BIGINT,
  p_idempotency_key UUID,
  p_payment_method TEXT DEFAULT 'cash',
  p_account_id BIGINT DEFAULT NULL
)
RETURNS JSONB
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_ws BIGINT := private.current_workspace_id();
  v_qt RECORD;
  v_items JSONB;
  v_sale_res JSONB;
BEGIN
  IF v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  SELECT * INTO v_qt FROM public.quotations WHERE id = p_quotation_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Quotation not found'; END IF;
  IF v_qt.status = 'converted' THEN RAISE EXCEPTION 'Quotation already converted'; END IF;

  SELECT jsonb_agg(jsonb_build_object(
    'product_id', qi.product_id,
    'qty', qi.qty,
    'price', qi.unit_price,
    'discount', qi.discount,
    'gst_rate', qi.tax_rate
  )) INTO v_items
  FROM public.quotation_items qi
  WHERE qi.quotation_id = p_quotation_id AND qi.product_id IS NOT NULL;

  IF v_items IS NULL OR jsonb_array_length(v_items) = 0 THEN
    RAISE EXCEPTION 'Quotation has no product items to convert';
  END IF;

  v_sale_res := public.create_pos_sale(
    p_idempotency_key,
    v_qt.customer_id,
    NULL, NULL, NULL,
    v_items,
    jsonb_build_array(jsonb_build_object('amount', v_qt.total, 'payment_method', p_payment_method, 'account_id', p_account_id)),
    v_qt.discount_total,
    p_payment_method,
    'Converted from ' || v_qt.quotation_no,
    NULL,
    NULL
  );

  UPDATE public.quotations SET status = 'converted' WHERE id = p_quotation_id;
  RETURN v_sale_res;
END;
$$;

REVOKE ALL ON FUNCTION public.convert_quotation_to_sale(BIGINT, UUID, TEXT, BIGINT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.convert_quotation_to_sale(BIGINT, UUID, TEXT, BIGINT) TO authenticated, service_role;

-- Update supabase_realtime publication for remaining collaborative tables
DO $$
DECLARE
  tbl TEXT;
BEGIN
  FOR tbl IN
    SELECT unnest(ARRAY[
      'workspaces', 'held_bills', 'expenses', 'payments', 'suppliers',
      'purchase_invoices', 'purchase_returns', 'crm_follow_ups', 'site_visits',
      'holidays', 'shifts'
    ])
  LOOP
    IF NOT EXISTS (
      SELECT 1 FROM pg_publication_tables
      WHERE pubname = 'supabase_realtime' AND schemaname = 'public' AND tablename = tbl
    ) THEN
      EXECUTE format('ALTER PUBLICATION supabase_realtime ADD TABLE public.%I;', tbl);
    END IF;
  END LOOP;
END $$;
