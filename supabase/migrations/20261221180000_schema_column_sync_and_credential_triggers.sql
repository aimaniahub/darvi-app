-- Comprehensive Schema Column Sync & Manual Credential Sync Triggers
-- Ensures 100% column parity across all Flutter screens, repositories, RPCs, and live DB.

SET lock_timeout = '10s';

-- 1. sales_targets (fixes Attendance/HR screen)
ALTER TABLE public.sales_targets
  ADD COLUMN IF NOT EXISTS target_type TEXT NOT NULL DEFAULT 'revenue',
  ADD COLUMN IF NOT EXISTS current_amount DOUBLE PRECISION NOT NULL DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS start_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS end_date TIMESTAMPTZ;

UPDATE public.sales_targets
SET
  start_date = COALESCE(start_date, make_timestamptz(COALESCE(year, 2026), GREATEST(LEAST(COALESCE(month, 1), 12), 1), 1, 0, 0, 0, 'Asia/Kolkata')),
  end_date = COALESCE(end_date, (make_timestamptz(COALESCE(year, 2026), GREATEST(LEAST(COALESCE(month, 1), 12), 1), 1, 0, 0, 0, 'Asia/Kolkata') + INTERVAL '1 month - 1 second'))
WHERE start_date IS NULL OR end_date IS NULL;

-- 2. leave_requests & attendances
ALTER TABLE public.leave_requests
  ADD COLUMN IF NOT EXISTS total_days DOUBLE PRECISION NOT NULL DEFAULT 1.0,
  ADD COLUMN IF NOT EXISTS approved_by TEXT,
  ADD COLUMN IF NOT EXISTS approver_remarks TEXT;

ALTER TABLE public.attendances
  ADD COLUMN IF NOT EXISTS notes TEXT;

-- 3. expenses & cancel_expense sync
ALTER TABLE public.expenses
  ADD COLUMN IF NOT EXISTS status TEXT NOT NULL DEFAULT 'active',
  ADD COLUMN IF NOT EXISTS notes TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

UPDATE public.expenses
SET
  status = CASE WHEN COALESCE(is_cancelled, FALSE) THEN 'cancelled' ELSE 'active' END,
  notes = COALESCE(notes, description)
WHERE status IS NULL OR notes IS NULL;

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
  v_exp RECORD;
  v_grp_id UUID := gen_random_uuid();
BEGIN
  IF private.current_employee_id() IS NULL OR v_ws IS NULL THEN RAISE EXCEPTION 'Unauthorized'; END IF;
  IF NOT (private.has_permission('financials', 'delete') OR private.current_employee_role() IN ('admin', 'manager')) THEN
    RAISE EXCEPTION 'Forbidden';
  END IF;

  SELECT * INTO v_exp FROM public.expenses WHERE id = p_expense_id AND workspace_id = v_ws FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'Expense not found'; END IF;
  IF COALESCE(v_exp.is_cancelled, FALSE) OR v_exp.status = 'cancelled' THEN
    RAISE EXCEPTION 'Expense already cancelled';
  END IF;

  UPDATE public.expenses
  SET is_cancelled = TRUE,
      status = 'cancelled',
      cancellation_reason = p_reason,
      cancelled_at = NOW(),
      updated_at = NOW()
  WHERE id = p_expense_id;

  IF v_exp.account_id IS NOT NULL THEN
    UPDATE public.accounts SET balance = balance + v_exp.amount WHERE id = v_exp.account_id AND workspace_id = v_ws;
  END IF;

  INSERT INTO public.ledger_entries (workspace_id, account_id, entry_type, category, amount, debit, credit, transaction_group_id, reference_type, reference_id, description, created_by)
  VALUES
    (v_ws, v_exp.account_id, 'debit', 'expense_reversal', v_exp.amount, v_exp.amount, 0.0, v_grp_id, 'expense_cancel', p_expense_id, 'Cancelled: ' || COALESCE(p_reason, ''), auth.uid()),
    (v_ws, NULL, 'credit', 'expense_reversal', v_exp.amount, 0.0, v_exp.amount, v_grp_id, 'expense_cancel', p_expense_id, 'Cancelled: ' || COALESCE(p_reason, ''), auth.uid());

  RETURN jsonb_build_object('expense_id', p_expense_id, 'status', 'cancelled');
END;
$$;

-- 4. held_bills
ALTER TABLE public.held_bills
  ADD COLUMN IF NOT EXISTS items_json JSONB,
  ADD COLUMN IF NOT EXISTS customer_name TEXT,
  ADD COLUMN IF NOT EXISTS customer_phone TEXT,
  ADD COLUMN IF NOT EXISTS order_discount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS tax_enabled BOOLEAN DEFAULT FALSE,
  ADD COLUMN IF NOT EXISTS tax_rate DOUBLE PRECISION DEFAULT 0.18,
  ADD COLUMN IF NOT EXISTS total_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS item_count INTEGER DEFAULT 0;

-- 5. purchase_invoices & purchase_returns
ALTER TABLE public.purchase_invoices
  ADD COLUMN IF NOT EXISTS invoice_date TIMESTAMPTZ DEFAULT NOW(),
  ADD COLUMN IF NOT EXISTS total_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS paid_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

UPDATE public.purchase_invoices
SET
  invoice_date = COALESCE(invoice_date, created_at, NOW()),
  total_amount = COALESCE(NULLIF(total_amount, 0.0), total, 0.0),
  paid_amount = COALESCE(NULLIF(paid_amount, 0.0), paid, 0.0);

ALTER TABLE public.purchase_returns
  ADD COLUMN IF NOT EXISTS debit_note_number TEXT,
  ADD COLUMN IF NOT EXISTS return_date TIMESTAMPTZ DEFAULT NOW(),
  ADD COLUMN IF NOT EXISTS subtotal DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS tax_total DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS status TEXT DEFAULT 'completed';

UPDATE public.purchase_returns
SET
  debit_note_number = COALESCE(debit_note_number, return_no),
  return_date = COALESCE(return_date, created_at, NOW()),
  subtotal = COALESCE(NULLIF(subtotal, 0.0), total_amount, 0.0);

-- 6. employee_requests & incentive_claims
ALTER TABLE public.employee_requests
  ADD COLUMN IF NOT EXISTS reference_no TEXT,
  ADD COLUMN IF NOT EXISTS customer_id BIGINT,
  ADD COLUMN IF NOT EXISTS customer_name TEXT,
  ADD COLUMN IF NOT EXISTS customer_phone TEXT,
  ADD COLUMN IF NOT EXISTS total_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS admin_note TEXT;

UPDATE public.employee_requests
SET
  reference_no = COALESCE(reference_no, request_no),
  total_amount = COALESCE(NULLIF(total_amount, 0.0), amount, 0.0),
  admin_note = COALESCE(admin_note, review_note);

ALTER TABLE public.incentive_claims
  ADD COLUMN IF NOT EXISTS notes TEXT;

UPDATE public.incentive_claims
SET notes = COALESCE(notes, description)
WHERE notes IS NULL;

-- 7. CRM, Plots, Quotations, Bookings, Deliveries & Workspaces
ALTER TABLE public.leads
  ADD COLUMN IF NOT EXISTS next_follow_up_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS interested_project_id BIGINT,
  ADD COLUMN IF NOT EXISTS interested_plot_id BIGINT;

UPDATE public.leads
SET next_follow_up_date = COALESCE(next_follow_up_date, next_follow_up)
WHERE next_follow_up_date IS NULL;

ALTER TABLE public.site_visits
  ADD COLUMN IF NOT EXISTS scheduled_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS conducted_by_employee_id BIGINT,
  ADD COLUMN IF NOT EXISTS next_follow_up_date TIMESTAMPTZ;

UPDATE public.site_visits
SET
  scheduled_date = COALESCE(scheduled_date, visit_date),
  conducted_by_employee_id = COALESCE(conducted_by_employee_id, employee_id);

ALTER TABLE public.crm_follow_ups
  ADD COLUMN IF NOT EXISTS customer_id BIGINT,
  ADD COLUMN IF NOT EXISTS scheduled_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS remarks TEXT;

UPDATE public.crm_follow_ups
SET
  scheduled_date = COALESCE(scheduled_date, due_date),
  remarks = COALESCE(remarks, notes);

ALTER TABLE public.crm_documents
  ADD COLUMN IF NOT EXISTS entity_type TEXT DEFAULT 'lead',
  ADD COLUMN IF NOT EXISTS entity_id BIGINT,
  ADD COLUMN IF NOT EXISTS document_type TEXT,
  ADD COLUMN IF NOT EXISTS file_size INTEGER DEFAULT 0,
  ADD COLUMN IF NOT EXISTS uploaded_by BIGINT;

UPDATE public.crm_documents
SET
  entity_id = COALESCE(entity_id, lead_id),
  document_type = COALESCE(document_type, doc_type);

ALTER TABLE public.projects
  ADD COLUMN IF NOT EXISTS amenities TEXT,
  ADD COLUMN IF NOT EXISTS legal_status TEXT,
  ADD COLUMN IF NOT EXISTS address TEXT,
  ADD COLUMN IF NOT EXISTS gps_coordinates TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

ALTER TABLE public.plots
  ADD COLUMN IF NOT EXISTS image_path TEXT,
  ADD COLUMN IF NOT EXISTS document_path TEXT;

ALTER TABLE public.quotations
  ADD COLUMN IF NOT EXISTS quotation_number TEXT,
  ADD COLUMN IF NOT EXISTS customer_name TEXT,
  ADD COLUMN IF NOT EXISTS customer_phone TEXT,
  ADD COLUMN IF NOT EXISTS cgst_total DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS sgst_total DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS igst_total DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS total_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS terms TEXT,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

UPDATE public.quotations
SET
  quotation_number = COALESCE(quotation_number, quotation_no),
  total_amount = COALESCE(NULLIF(total_amount, 0.0), total, 0.0);

ALTER TABLE public.quotation_items
  ADD COLUMN IF NOT EXISTS plot_id BIGINT;

ALTER TABLE public.plot_bookings
  ADD COLUMN IF NOT EXISTS booking_number TEXT,
  ADD COLUMN IF NOT EXISTS total_plot_value DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS booking_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS discount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS total_paid DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS balance_amount DOUBLE PRECISION DEFAULT 0.0,
  ADD COLUMN IF NOT EXISTS reservation_expires_at TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS agreement_status TEXT DEFAULT 'pending',
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

UPDATE public.plot_bookings
SET
  booking_number = COALESCE(booking_number, booking_no),
  total_plot_value = COALESCE(NULLIF(total_plot_value, 0.0), total_amount, 0.0),
  booking_amount = COALESCE(NULLIF(booking_amount, 0.0), token_amount, 0.0),
  total_paid = COALESCE(NULLIF(total_paid, 0.0), paid_amount, 0.0),
  balance_amount = GREATEST(COALESCE(NULLIF(total_plot_value, 0.0), total_amount, 0.0) - COALESCE(NULLIF(total_paid, 0.0), paid_amount, 0.0), 0.0);

ALTER TABLE public.booking_installments
  ADD COLUMN IF NOT EXISTS installment_number INTEGER,
  ADD COLUMN IF NOT EXISTS paid_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS payment_mode TEXT,
  ADD COLUMN IF NOT EXISTS reference_no TEXT;

UPDATE public.booking_installments
SET
  installment_number = COALESCE(installment_number, installment_no),
  paid_date = COALESCE(paid_date, paid_at);

ALTER TABLE public.delivery_orders
  ADD COLUMN IF NOT EXISTS delivery_number TEXT,
  ADD COLUMN IF NOT EXISTS transporter_name TEXT,
  ADD COLUMN IF NOT EXISTS vehicle_number TEXT,
  ADD COLUMN IF NOT EXISTS expected_delivery_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS delivered_date TIMESTAMPTZ,
  ADD COLUMN IF NOT EXISTS updated_at TIMESTAMPTZ DEFAULT NOW();

UPDATE public.delivery_orders
SET
  delivery_number = COALESCE(delivery_number, delivery_no),
  transporter_name = COALESCE(transporter_name, driver_name),
  vehicle_number = COALESCE(vehicle_number, vehicle_no),
  expected_delivery_date = COALESCE(expected_delivery_date, scheduled_date),
  delivered_date = COALESCE(delivered_date, delivered_at);

ALTER TABLE public.delivery_order_items
  ADD COLUMN IF NOT EXISTS unit TEXT DEFAULT 'Unit';

ALTER TABLE public.workspaces
  ADD COLUMN IF NOT EXISTS currency TEXT DEFAULT 'INR';

-- 8. Sync ADMIN001 with app_settings.admin_password, unlock ADMIN001, and keep DB edits synced
DO $$
DECLARE
  v_admin_pwd TEXT;
  v_admin_id BIGINT;
BEGIN
  SELECT admin_password INTO v_admin_pwd FROM public.app_settings WHERE workspace_id = 1 LIMIT 1;
  SELECT id INTO v_admin_id FROM public.employees WHERE employee_code = 'ADMIN001' LIMIT 1;

  IF v_admin_id IS NOT NULL AND v_admin_pwd IS NOT NULL AND length(trim(v_admin_pwd)) > 0 THEN
    UPDATE public.employees
    SET login_pin = trim(v_admin_pwd), updated_at = NOW()
    WHERE id = v_admin_id;

    UPDATE private.employee_credentials
    SET
      pin_hash = extensions.crypt(trim(v_admin_pwd), extensions.gen_salt('bf', 10)),
      credential_status = 'active',
      failed_attempts = 0,
      locked_until = NULL,
      updated_at = NOW()
    WHERE employee_id = v_admin_id;
  END IF;
END $$;

CREATE OR REPLACE FUNCTION private.sync_employee_pin_to_credentials()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $$
BEGIN
  IF NEW.login_pin IS NOT NULL AND length(trim(NEW.login_pin)) > 0 AND (TG_OP = 'INSERT' OR NEW.login_pin IS DISTINCT FROM OLD.login_pin) THEN
    INSERT INTO private.employee_credentials (employee_id, pin_hash, hash_algorithm, credential_status, failed_attempts, locked_until, updated_at)
    VALUES (
      NEW.id,
      extensions.crypt(trim(NEW.login_pin), extensions.gen_salt('bf', 10)),
      'bcrypt',
      CASE WHEN NEW.is_active THEN 'active' ELSE 'revoked' END,
      0,
      NULL,
      NOW()
    )
    ON CONFLICT (employee_id) DO UPDATE SET
      pin_hash = EXCLUDED.pin_hash,
      credential_status = CASE WHEN NEW.is_active THEN 'active' ELSE 'revoked' END,
      failed_attempts = 0,
      locked_until = NULL,
      updated_at = NOW();
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_employee_pin ON public.employees;
CREATE TRIGGER trg_sync_employee_pin
AFTER INSERT OR UPDATE OF login_pin ON public.employees
FOR EACH ROW
EXECUTE FUNCTION private.sync_employee_pin_to_credentials();

CREATE OR REPLACE FUNCTION private.sync_admin_password_to_credentials()
RETURNS TRIGGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, private, extensions, pg_temp
AS $$
BEGIN
  IF NEW.admin_password IS NOT NULL AND length(trim(NEW.admin_password)) > 0 AND NEW.admin_password IS DISTINCT FROM OLD.admin_password THEN
    UPDATE public.employees
    SET login_pin = trim(NEW.admin_password), updated_at = NOW()
    WHERE workspace_id = NEW.workspace_id AND employee_code = 'ADMIN001';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_sync_admin_password ON public.app_settings;
CREATE TRIGGER trg_sync_admin_password
AFTER UPDATE OF admin_password ON public.app_settings
FOR EACH ROW
EXECUTE FUNCTION private.sync_admin_password_to_credentials();
