-- Stage 2.5: Database Identity & Permission Helper Functions
-- Resolves identity strictly from auth.uid() -> public.employees(auth_user_id) with is_active = true.
-- Fails closed (NULL / FALSE) for anon, missing employee, or inactive employee.

GRANT USAGE ON SCHEMA private TO authenticated;

CREATE OR REPLACE FUNCTION private.current_employee_id()
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT e.id
  FROM public.employees e
  WHERE e.auth_user_id = auth.uid()
    AND e.is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.current_workspace_id()
RETURNS BIGINT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT e.workspace_id
  FROM public.employees e
  WHERE e.auth_user_id = auth.uid()
    AND e.is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.current_employee_role()
RETURNS TEXT
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT e.role
  FROM public.employees e
  WHERE e.auth_user_id = auth.uid()
    AND e.is_active = TRUE
  LIMIT 1;
$$;

CREATE OR REPLACE FUNCTION private.has_permission(
  p_module TEXT,
  p_action TEXT
)
RETURNS BOOLEAN
LANGUAGE plpgsql
STABLE
SECURITY DEFINER
SET search_path = public, private, pg_temp
AS $$
DECLARE
  v_ws BIGINT;
  v_role TEXT;
  v_allowed BOOLEAN := FALSE;
BEGIN
  v_ws := private.current_workspace_id();
  v_role := private.current_employee_role();

  IF v_ws IS NULL OR v_role IS NULL THEN
    RETURN FALSE;
  END IF;

  IF v_role = 'admin' THEN
    RETURN TRUE;
  END IF;

  IF v_role NOT IN ('manager', 'cashier', 'field_officer', 'agronomist') THEN
    RETURN FALSE;
  END IF;

  SELECT CASE lower(trim(COALESCE(p_action, '')))
    WHEN 'view' THEN rp.can_view
    WHEN 'create' THEN rp.can_create
    WHEN 'edit' THEN rp.can_edit
    WHEN 'delete' THEN rp.can_delete
    WHEN 'approve' THEN rp.can_approve
    WHEN 'export' THEN rp.can_export
    WHEN 'manage_settings' THEN rp.can_manage_settings
    ELSE FALSE
  END
  INTO v_allowed
  FROM public.role_permissions rp
  WHERE rp.workspace_id = v_ws
    AND rp.role = v_role
    AND rp.module = p_module
  LIMIT 1;

  RETURN COALESCE(v_allowed, FALSE);
END;
$$;

REVOKE ALL ON FUNCTION private.current_employee_id() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.current_employee_id() TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.current_workspace_id() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.current_workspace_id() TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.current_employee_role() FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.current_employee_role() TO authenticated, service_role;

REVOKE ALL ON FUNCTION private.has_permission(TEXT, TEXT) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION private.has_permission(TEXT, TEXT) TO authenticated, service_role;
