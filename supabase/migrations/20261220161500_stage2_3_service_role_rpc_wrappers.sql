-- Stage 2.3b: Service-role-only PostgREST RPC wrappers for private PIN auth helpers

CREATE OR REPLACE FUNCTION public.internal_check_rate_limit(
  p_key TEXT,
  p_max_attempts INTEGER DEFAULT 25,
  p_window_seconds INTEGER DEFAULT 60
)
RETURNS BOOLEAN
LANGUAGE sql
SECURITY DEFINER
SET search_path = private, pg_temp
AS $$
  SELECT private.check_rate_limit(p_key, p_max_attempts, p_window_seconds);
$$;

REVOKE ALL ON FUNCTION public.internal_check_rate_limit(TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_check_rate_limit(TEXT, INTEGER, INTEGER) TO service_role;

CREATE OR REPLACE FUNCTION public.internal_attempt_employee_pin_login(
  p_employee_id BIGINT DEFAULT NULL,
  p_employee_code TEXT DEFAULT NULL,
  p_pin TEXT DEFAULT ''
)
RETURNS TABLE (
  status TEXT,
  reason TEXT,
  employee_id BIGINT,
  auth_user_id UUID,
  workspace_id BIGINT,
  employee_code TEXT,
  name TEXT,
  role TEXT,
  designation TEXT,
  failed_attempts INTEGER,
  locked_until TIMESTAMPTZ
)
LANGUAGE sql
SECURITY DEFINER
SET search_path = private, pg_temp
AS $$
  SELECT * FROM private.attempt_employee_pin_login(p_employee_id, p_employee_code, p_pin);
$$;

REVOKE ALL ON FUNCTION public.internal_attempt_employee_pin_login(BIGINT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_attempt_employee_pin_login(BIGINT, TEXT, TEXT) TO service_role;
