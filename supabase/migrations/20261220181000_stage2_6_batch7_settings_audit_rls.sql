-- Stage 2.6 Batch 7: Settings, Permissions & Audit Tables + Safe get_workspace_settings()
-- (app_settings, role_permissions, user_activity_logs, backup_records)

SET lock_timeout = '10s';

-- Safe non-secret settings RPC for authenticated staff (never exposes admin_password or cashier_pin)
CREATE OR REPLACE FUNCTION public.get_workspace_settings()
RETURNS TABLE (
  id BIGINT,
  workspace_id BIGINT,
  store_name TEXT,
  currency TEXT,
  tax_enabled BOOLEAN,
  tax_rate DOUBLE PRECISION,
  receipt_header TEXT,
  receipt_footer TEXT,
  language TEXT,
  allow_negative_stock BOOLEAN,
  updated_at TIMESTAMPTZ
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
  SELECT
    s.id, s.workspace_id, s.store_name, s.currency, s.tax_enabled, s.tax_rate,
    s.receipt_header, s.receipt_footer, s.language, s.allow_negative_stock, s.updated_at
  FROM public.app_settings s
  WHERE s.workspace_id = private.current_workspace_id()
  LIMIT 1;
$$;

REVOKE ALL ON FUNCTION public.get_workspace_settings() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.get_workspace_settings() TO authenticated, service_role;

-- 1. app_settings (admin only; non-admins use get_workspace_settings())
ALTER TABLE public.app_settings ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.app_settings FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_app_settings" ON public.app_settings;

CREATE POLICY app_settings_select_admin ON public.app_settings
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY app_settings_insert_admin ON public.app_settings
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY app_settings_update_admin ON public.app_settings
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin')
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. role_permissions
ALTER TABLE public.role_permissions ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.role_permissions FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_role_permissions" ON public.role_permissions;

CREATE POLICY role_permissions_select_ws ON public.role_permissions
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY role_permissions_insert_admin ON public.role_permissions
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY role_permissions_update_admin ON public.role_permissions
  FOR UPDATE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin')
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY role_permissions_delete_admin ON public.role_permissions
  FOR DELETE TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 3. user_activity_logs (admin read, workspace append, immutable)
ALTER TABLE public.user_activity_logs ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.user_activity_logs FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_user_activity_logs" ON public.user_activity_logs;

CREATE POLICY user_activity_logs_select_admin ON public.user_activity_logs
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY user_activity_logs_insert_ws ON public.user_activity_logs
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id());

-- 4. backup_records
ALTER TABLE public.backup_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.backup_records FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_backup_records" ON public.backup_records;

CREATE POLICY backup_records_select_admin ON public.backup_records
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

CREATE POLICY backup_records_insert_admin ON public.backup_records
  FOR INSERT TO authenticated
  WITH CHECK (workspace_id = private.current_workspace_id() AND private.current_employee_role() = 'admin');
