-- Stage 2.3: 1:1 Auth Identity Provisioning & Atomic Row-Locked PIN Verification Helpers

-- 1. Rate-limiting table in private schema
CREATE TABLE IF NOT EXISTS private.auth_rate_limits (
  rate_key TEXT PRIMARY KEY,
  window_start TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  attempt_count INTEGER NOT NULL DEFAULT 0 CHECK (attempt_count >= 0)
);

ALTER TABLE private.auth_rate_limits ENABLE ROW LEVEL SECURITY;
ALTER TABLE private.auth_rate_limits FORCE ROW LEVEL SECURITY;
REVOKE ALL ON TABLE private.auth_rate_limits FROM PUBLIC, anon, authenticated;
GRANT ALL ON TABLE private.auth_rate_limits TO service_role;

-- 2. Atomic rate-limit checker (service_role only)
CREATE OR REPLACE FUNCTION private.check_rate_limit(
  p_key TEXT,
  p_max_attempts INTEGER DEFAULT 25,
  p_window_seconds INTEGER DEFAULT 60
)
RETURNS BOOLEAN
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, pg_temp
AS $$
DECLARE
  v_now TIMESTAMPTZ := NOW();
  v_rec private.auth_rate_limits%ROWTYPE;
BEGIN
  INSERT INTO private.auth_rate_limits (rate_key, window_start, attempt_count)
  VALUES (p_key, v_now, 0)
  ON CONFLICT (rate_key) DO NOTHING;

  SELECT * INTO v_rec
  FROM private.auth_rate_limits
  WHERE rate_key = p_key
  FOR UPDATE;

  IF v_rec.window_start + make_interval(secs => p_window_seconds) <= v_now THEN
    UPDATE private.auth_rate_limits
    SET window_start = v_now, attempt_count = 1
    WHERE rate_key = p_key;
    RETURN TRUE;
  END IF;

  IF v_rec.attempt_count >= p_max_attempts THEN
    RETURN FALSE;
  END IF;

  UPDATE private.auth_rate_limits
  SET attempt_count = attempt_count + 1
  WHERE rate_key = p_key;

  RETURN TRUE;
END;
$$;

REVOKE ALL ON FUNCTION private.check_rate_limit(TEXT, INTEGER, INTEGER) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.check_rate_limit(TEXT, INTEGER, INTEGER) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION private.check_rate_limit(TEXT, INTEGER, INTEGER) TO service_role;

-- 3. Atomic, row-locked PIN verification with failed-attempt tracking & 15-minute lockout
CREATE OR REPLACE FUNCTION private.attempt_employee_pin_login(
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
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, public, extensions, pg_temp
AS $$
DECLARE
  v_emp public.employees%ROWTYPE;
  v_cred private.employee_credentials%ROWTYPE;
  v_pin TEXT := trim(COALESCE(p_pin, ''));
  v_new_attempts INTEGER;
  v_lock_until TIMESTAMPTZ;
BEGIN
  IF v_pin = '' THEN
    RETURN QUERY SELECT
      'denied'::TEXT, 'invalid_credentials'::TEXT,
      NULL::BIGINT, NULL::UUID, NULL::BIGINT, NULL::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT,
      0, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  -- Resolve & lock employee row + credential row atomically
  IF p_employee_id IS NOT NULL THEN
    SELECT e.* INTO v_emp
    FROM public.employees e
    WHERE e.id = p_employee_id
    FOR UPDATE;
  ELSIF p_employee_code IS NOT NULL AND trim(p_employee_code) <> '' THEN
    SELECT e.* INTO v_emp
    FROM public.employees e
    WHERE lower(e.employee_code) = lower(trim(p_employee_code))
    FOR UPDATE;
  ELSE
    RETURN QUERY SELECT
      'denied'::TEXT, 'invalid_credentials'::TEXT,
      NULL::BIGINT, NULL::UUID, NULL::BIGINT, NULL::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT,
      0, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  IF NOT FOUND THEN
    RETURN QUERY SELECT
      'denied'::TEXT, 'unknown_employee'::TEXT,
      NULL::BIGINT, NULL::UUID, NULL::BIGINT, NULL::TEXT, NULL::TEXT, NULL::TEXT, NULL::TEXT,
      0, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  SELECT ec.* INTO v_cred
  FROM private.employee_credentials ec
  WHERE ec.employee_id = v_emp.id
  FOR UPDATE;

  IF NOT FOUND THEN
    RETURN QUERY SELECT
      'denied'::TEXT, 'missing_credential'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      0, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  IF NOT v_emp.is_active OR v_cred.credential_status = 'revoked' THEN
    RETURN QUERY SELECT
      'denied'::TEXT, 'inactive_employee'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      v_cred.failed_attempts, v_cred.locked_until;
    RETURN;
  END IF;

  IF v_cred.locked_until IS NOT NULL AND v_cred.locked_until > NOW() THEN
    RETURN QUERY SELECT
      'locked'::TEXT, 'account_locked'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      v_cred.failed_attempts, v_cred.locked_until;
    RETURN;
  END IF;

  -- Verify salted bcrypt PIN hash
  IF v_cred.pin_hash = extensions.crypt(v_pin, v_cred.pin_hash) THEN
    UPDATE private.employee_credentials
    SET failed_attempts = 0,
        locked_until = NULL,
        credential_status = 'active',
        last_login_at = NOW()
    WHERE id = v_cred.id;

    RETURN QUERY SELECT
      'ok'::TEXT, 'authenticated'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      0, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;

  -- Wrong PIN: atomically increment failed_attempts and lock after 5 consecutive failures
  v_new_attempts := v_cred.failed_attempts + 1;
  IF v_new_attempts >= 5 THEN
    v_lock_until := NOW() + INTERVAL '15 minutes';
    UPDATE private.employee_credentials
    SET failed_attempts = v_new_attempts,
        locked_until = v_lock_until,
        credential_status = 'locked'
    WHERE id = v_cred.id;

    RETURN QUERY SELECT
      'locked'::TEXT, 'account_locked'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      v_new_attempts, v_lock_until;
    RETURN;
  ELSE
    UPDATE private.employee_credentials
    SET failed_attempts = v_new_attempts,
        credential_status = 'active',
        locked_until = NULL
    WHERE id = v_cred.id;

    RETURN QUERY SELECT
      'denied'::TEXT, 'invalid_credentials'::TEXT,
      v_emp.id, v_emp.auth_user_id, v_emp.workspace_id, v_emp.employee_code, v_emp.name, v_emp.role, v_emp.designation,
      v_new_attempts, NULL::TIMESTAMPTZ;
    RETURN;
  END IF;
END;
$$;

REVOKE ALL ON FUNCTION private.attempt_employee_pin_login(BIGINT, TEXT, TEXT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.attempt_employee_pin_login(BIGINT, TEXT, TEXT) TO service_role;

-- 4. Admin/service_role lockout reset helper
CREATE OR REPLACE FUNCTION private.reset_employee_lockout(p_employee_id BIGINT)
RETURNS VOID
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = private, public, pg_temp
AS $$
DECLARE
  v_active BOOLEAN;
BEGIN
  SELECT is_active INTO v_active FROM public.employees WHERE id = p_employee_id;
  IF NOT FOUND THEN
    RETURN;
  END IF;

  UPDATE private.employee_credentials
  SET failed_attempts = 0,
      locked_until = NULL,
      credential_status = CASE WHEN v_active THEN 'active' ELSE 'revoked' END
  WHERE employee_id = p_employee_id;
END;
$$;

REVOKE ALL ON FUNCTION private.reset_employee_lockout(BIGINT) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION private.reset_employee_lockout(BIGINT) TO service_role;

-- 5. Provision 1:1 auth.users identities for all 7 existing employees
DO $$
DECLARE
  v_emp RECORD;
  v_uid UUID;
  v_email TEXT;
  v_now TIMESTAMPTZ := NOW();
BEGIN
  FOR v_emp IN
    SELECT * FROM public.employees WHERE auth_user_id IS NULL ORDER BY id
  LOOP
    v_uid := gen_random_uuid();
    v_email := format(
      'emp.%s.%s@internal.darvi.local',
      v_emp.id,
      lower(regexp_replace(v_emp.employee_code, '[^a-zA-Z0-9_-]', '', 'g'))
    );

    INSERT INTO auth.users (
      instance_id,
      id,
      aud,
      role,
      email,
      encrypted_password,
      email_confirmed_at,
      raw_app_meta_data,
      raw_user_meta_data,
      created_at,
      updated_at,
      banned_until,
      confirmation_token,
      email_change,
      email_change_token_new,
      recovery_token
    )
    VALUES (
      '00000000-0000-0000-0000-000000000000'::uuid,
      v_uid,
      'authenticated',
      'authenticated',
      v_email,
      extensions.crypt(gen_random_uuid()::text || gen_random_uuid()::text, extensions.gen_salt('bf', 10)),
      v_now,
      jsonb_build_object(
        'provider', 'email',
        'providers', jsonb_build_array('email'),
        'employee_id', v_emp.id,
        'workspace_id', v_emp.workspace_id,
        'employee_role', v_emp.role
      ),
      jsonb_build_object(
        'employee_id', v_emp.id,
        'employee_code', v_emp.employee_code,
        'name', v_emp.name,
        'workspace_id', v_emp.workspace_id,
        'role', v_emp.role
      ),
      v_now,
      v_now,
      CASE WHEN v_emp.is_active THEN NULL ELSE '2099-12-31T23:59:59Z'::timestamptz END,
      '',
      '',
      '',
      ''
    );

    INSERT INTO auth.identities (
      id,
      user_id,
      identity_data,
      provider,
      provider_id,
      last_sign_in_at,
      created_at,
      updated_at
    )
    VALUES (
      gen_random_uuid(),
      v_uid,
      jsonb_build_object(
        'sub', v_uid::text,
        'email', v_email,
        'email_verified', true,
        'phone_verified', false
      ),
      'email',
      v_uid::text,
      v_now,
      v_now,
      v_now
    );

    UPDATE public.employees
    SET auth_user_id = v_uid
    WHERE id = v_emp.id;
  END LOOP;
END $$;
