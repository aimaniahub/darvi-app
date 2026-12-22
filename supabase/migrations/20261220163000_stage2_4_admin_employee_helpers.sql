-- Stage 2.4: Service-role-only SQL helpers for admin-manage-employee

CREATE OR REPLACE FUNCTION public.internal_set_employee_pin(
  p_employee_id BIGINT,
  p_new_pin TEXT
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, public, extensions, pg_temp
AS $$
DECLARE
  v_pin TEXT := trim(COALESCE(p_new_pin, ''));
  v_active BOOLEAN;
BEGIN
  IF length(v_pin) < 4 OR length(v_pin) > 32 THEN
    RAISE EXCEPTION 'PIN must be between 4 and 32 characters';
  END IF;

  SELECT is_active INTO v_active
  FROM public.employees
  WHERE id = p_employee_id
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Employee not found';
  END IF;

  INSERT INTO private.employee_credentials (
    employee_id, pin_hash, hash_algorithm, failed_attempts, locked_until, credential_status
  )
  VALUES (
    p_employee_id,
    extensions.crypt(v_pin, extensions.gen_salt('bf', 10)),
    'bcrypt',
    0,
    NULL,
    CASE WHEN v_active THEN 'active' ELSE 'revoked' END
  )
  ON CONFLICT (employee_id) DO UPDATE
  SET pin_hash = EXCLUDED.pin_hash,
      hash_algorithm = 'bcrypt',
      failed_attempts = 0,
      locked_until = NULL,
      credential_status = CASE WHEN v_active THEN 'active' ELSE 'revoked' END;
END;
$$;

REVOKE ALL ON FUNCTION public.internal_set_employee_pin(BIGINT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_set_employee_pin(BIGINT, TEXT) TO service_role;

CREATE OR REPLACE FUNCTION public.internal_revoke_employee_sessions(
  p_auth_user_id UUID
)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = auth, pg_temp
AS $$
BEGIN
  IF p_auth_user_id IS NULL THEN
    RETURN;
  END IF;

  DELETE FROM auth.refresh_tokens WHERE user_id = p_auth_user_id::text;
  DELETE FROM auth.sessions WHERE user_id = p_auth_user_id;
END;
$$;

REVOKE ALL ON FUNCTION public.internal_revoke_employee_sessions(UUID) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_revoke_employee_sessions(UUID) TO service_role;

CREATE OR REPLACE FUNCTION public.internal_reset_employee_lockout(
  p_employee_id BIGINT
)
RETURNS VOID
LANGUAGE sql
SECURITY DEFINER
SET search_path = private, pg_temp
AS $$
  SELECT private.reset_employee_lockout(p_employee_id);
$$;

REVOKE ALL ON FUNCTION public.internal_reset_employee_lockout(BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_reset_employee_lockout(BIGINT) TO service_role;

CREATE OR REPLACE FUNCTION public.internal_count_active_workspace_admins(
  p_workspace_id BIGINT
)
RETURNS INTEGER
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public, pg_temp
AS $$
DECLARE
  v_cnt INTEGER;
BEGIN
  PERFORM 1
  FROM public.employees
  WHERE workspace_id = p_workspace_id
    AND role = 'admin'
    AND is_active = TRUE
  FOR UPDATE;

  SELECT count(*)::INTEGER INTO v_cnt
  FROM public.employees
  WHERE workspace_id = p_workspace_id
    AND role = 'admin'
    AND is_active = TRUE;

  RETURN v_cnt;
END;
$$;

REVOKE ALL ON FUNCTION public.internal_count_active_workspace_admins(BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.internal_count_active_workspace_admins(BIGINT) TO service_role;
