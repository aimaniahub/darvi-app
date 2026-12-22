-- Stage 2.6 Batch 1: Identity & Workspace Tables (workspaces, employees, users) + get_login_directory()

-- Safe pre-auth directory for LoginPage dropdown (no PINs, hashes, emails, or phones)
CREATE OR REPLACE FUNCTION public.get_login_directory()
RETURNS TABLE (
  id BIGINT,
  workspace_id BIGINT,
  employee_code TEXT,
  name TEXT,
  designation TEXT,
  role TEXT
)
LANGUAGE sql
STABLE
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
  SELECT e.id, e.workspace_id, e.employee_code, e.name, e.designation, e.role
  FROM public.employees e
  WHERE e.is_active = TRUE
    AND e.role <> 'admin'
  ORDER BY e.name ASC;
$$;

REVOKE ALL ON FUNCTION public.get_login_directory() FROM PUBLIC;
GRANT EXECUTE ON FUNCTION public.get_login_directory() TO anon, authenticated, service_role;

-- 1. public.workspaces
ALTER TABLE public.workspaces ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.workspaces FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_workspaces" ON public.workspaces;

CREATE POLICY workspaces_select_own ON public.workspaces
  FOR SELECT TO authenticated
  USING (id = private.current_workspace_id());

CREATE POLICY workspaces_update_admin ON public.workspaces
  FOR UPDATE TO authenticated
  USING (id = private.current_workspace_id() AND private.current_employee_role() = 'admin')
  WITH CHECK (id = private.current_workspace_id() AND private.current_employee_role() = 'admin');

-- 2. public.employees
ALTER TABLE public.employees ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.employees FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_employees" ON public.employees;

CREATE POLICY employees_select_workspace ON public.employees
  FOR SELECT TO authenticated
  USING (workspace_id = private.current_workspace_id());

CREATE POLICY employees_insert_admin ON public.employees
  FOR INSERT TO authenticated
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND private.current_employee_role() = 'admin'
  );

CREATE POLICY employees_update_admin ON public.employees
  FOR UPDATE TO authenticated
  USING (
    workspace_id = private.current_workspace_id()
    AND private.current_employee_role() = 'admin'
  )
  WITH CHECK (
    workspace_id = private.current_workspace_id()
    AND private.current_employee_role() = 'admin'
  );

-- 3. public.users (legacy unused table; deny all client access)
ALTER TABLE public.users ENABLE ROW LEVEL SECURITY;
ALTER TABLE public.users FORCE ROW LEVEL SECURITY;
DROP POLICY IF EXISTS "darvi_app_access_users" ON public.users;
