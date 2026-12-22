-- Stage 2.6 Batch 2: Employees & HR Tables
-- (shifts, holidays, incentive_rules, attendances, leave_requests, employee_requests,
--  incentive_claims, payroll_records, sales_targets, employee_audit_logs)

SET lock_timeout = '10s';

-- 1. shifts
ALTER TABLE public.shifts ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.shifts FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_shifts" ON public.shifts;

CREATE POLICY shifts_select_ws ON public.shifts
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY shifts_write_mgr ON public.shifts
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY shifts_update_mgr ON public.shifts
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY shifts_delete_admin ON public.shifts
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. holidays
ALTER TABLE public.holidays ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.holidays FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_holidays" ON public.holidays;

CREATE POLICY holidays_select_ws ON public.holidays
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY holidays_insert_mgr ON public.holidays
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY holidays_update_mgr ON public.holidays
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY holidays_delete_admin ON public.holidays
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 3. incentive_rules
ALTER TABLE public.incentive_rules ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.incentive_rules FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_incentive_rules" ON public.incentive_rules;

CREATE POLICY incentive_rules_select_ws ON public.incentive_rules
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY incentive_rules_insert_mgr ON public.incentive_rules
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY incentive_rules_update_mgr ON public.incentive_rules
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY incentive_rules_delete_admin ON public.incentive_rules
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 4. attendances (self OR admin/manager/attendance:view)
ALTER TABLE public.attendances ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.attendances FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_attendances" ON public.attendances;

CREATE POLICY attendances_select_scoped ON public.attendances
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
      OR private.has_permission('attendance', 'edit')
    )
  );

CREATE POLICY attendances_insert_scoped ON public.attendances
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY attendances_update_scoped ON public.attendances
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY attendances_delete_admin ON public.attendances
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 5. leave_requests
ALTER TABLE public.leave_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.leave_requests FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_leave_requests" ON public.leave_requests;

CREATE POLICY leave_requests_select_scoped ON public.leave_requests
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY leave_requests_insert_scoped ON public.leave_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      (employee_id = private.current_employee_id() AND status = 'pending')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY leave_requests_update_mgr ON public.leave_requests
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY leave_requests_delete_admin ON public.leave_requests
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 6. employee_requests
ALTER TABLE public.employee_requests ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_requests FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_employee_requests" ON public.employee_requests;

CREATE POLICY employee_requests_select_scoped ON public.employee_requests
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY employee_requests_insert_scoped ON public.employee_requests
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (
      (employee_id = private.current_employee_id() AND status = 'pending')
      OR private.current_employee_role() IN ('admin', 'manager')
    )
  );

CREATE POLICY employee_requests_update_mgr ON public.employee_requests
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY employee_requests_delete_admin ON public.employee_requests
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 7. incentive_claims
ALTER TABLE public.incentive_claims ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.incentive_claims FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_incentive_claims" ON public.incentive_claims;

CREATE POLICY incentive_claims_select_scoped ON public.incentive_claims
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() IN ('admin', 'manager')
      OR private.has_permission('payroll', 'approve')
    )
  );

CREATE POLICY incentive_claims_insert_scoped ON public.incentive_claims
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY incentive_claims_update_mgr ON public.incentive_claims
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY incentive_claims_delete_admin ON public.incentive_claims
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 8. payroll_records (STRICT employee privacy: self-only or admin/payroll:approve)
ALTER TABLE public.payroll_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.payroll_records FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_payroll_records" ON public.payroll_records;

CREATE POLICY payroll_records_select_scoped ON public.payroll_records
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (
      employee_id = private.current_employee_id()
      OR private.current_employee_role() = 'admin'
      OR private.has_permission('payroll', 'approve')
    )
  );

CREATE POLICY payroll_records_insert_admin ON public.payroll_records
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.current_employee_role() = 'admin' OR private.has_permission('payroll', 'edit'))
  );

CREATE POLICY payroll_records_update_admin ON public.payroll_records
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (private.current_employee_role() = 'admin' OR private.has_permission('payroll', 'edit'))
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND (private.current_employee_role() = 'admin' OR private.has_permission('payroll', 'edit'))
  );

CREATE POLICY payroll_records_delete_admin ON public.payroll_records
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 9. sales_targets
ALTER TABLE public.sales_targets ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.sales_targets FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_sales_targets" ON public.sales_targets;

CREATE POLICY sales_targets_select_scoped ON public.sales_targets
  FOR SELECT TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND (employee_id = private.current_employee_id() OR private.current_employee_role() IN ('admin', 'manager'))
  );

CREATE POLICY sales_targets_insert_mgr ON public.sales_targets
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY sales_targets_update_mgr ON public.sales_targets
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'))
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() IN ('admin', 'manager'));

CREATE POLICY sales_targets_delete_admin ON public.sales_targets
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 10. employee_audit_logs (admin read, immutable)
ALTER TABLE public.employee_audit_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employee_audit_logs FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_employee_audit_logs" ON public.employee_audit_logs;

CREATE POLICY employee_audit_logs_select_admin ON public.employee_audit_logs
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY employee_audit_logs_insert_admin ON public.employee_audit_logs
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');
