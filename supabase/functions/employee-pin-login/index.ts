import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function jsonResponse(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return jsonResponse({ error: "Method not allowed" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const anonKey = Deno.env.get("SUPABASE_ANON_KEY") ?? "";
    if (!supabaseUrl || !serviceRoleKey || !anonKey) {
      return jsonResponse({ error: "Auth service misconfigured" }, 500);
    }

    const body = await req.json().catch(() => null);
    if (!body || typeof body !== "object") {
      return jsonResponse({ error: "Invalid credentials" }, 401);
    }

    const rawEmpId = (body as Record<string, unknown>).employeeId;
    const rawEmpCode = (body as Record<string, unknown>).employeeCode;
    const rawPin = (body as Record<string, unknown>).pin;

    const employeeId = typeof rawEmpId === "number" && Number.isInteger(rawEmpId)
      ? rawEmpId
      : (typeof rawEmpId === "string" && /^\d+$/.test(rawEmpId.trim()) ? Number(rawEmpId.trim()) : null);
    const employeeCode = typeof rawEmpCode === "string" ? rawEmpCode.trim() : null;
    const pin = typeof rawPin === "string" ? rawPin.trim() : "";

    if ((!employeeId && !employeeCode) || !pin || pin.length > 32) {
      return jsonResponse({ error: "Invalid credentials" }, 401);
    }

    const sbAdmin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const ip = (req.headers.get("x-forwarded-for") ?? req.headers.get("cf-connecting-ip") ?? "unknown")
      .split(",")[0]
      .trim();

    const { data: ipAllowed, error: rlErr } = await sbAdmin.rpc("internal_check_rate_limit", {
      p_key: `ip:${ip}`,
      p_max_attempts: 25,
      p_window_seconds: 60,
    });
    if (rlErr || ipAllowed === false) {
      return jsonResponse({ error: "Too many login attempts. Please try again later." }, 429);
    }

    const targetKey = employeeId ? `emp_id:${employeeId}` : `emp_code:${employeeCode!.toLowerCase()}`;
    const { data: targetAllowed } = await sbAdmin.rpc("internal_check_rate_limit", {
      p_key: targetKey,
      p_max_attempts: 15,
      p_window_seconds: 60,
    });
    if (targetAllowed === false) {
      return jsonResponse({ error: "Too many login attempts. Please try again later." }, 429);
    }

    const { data: attemptRows, error: attemptErr } = await sbAdmin.rpc(
      "internal_attempt_employee_pin_login",
      {
        p_employee_id: employeeId,
        p_employee_code: employeeCode,
        p_pin: pin,
      },
    );

    if (attemptErr || !Array.isArray(attemptRows) || attemptRows.length === 0) {
      return jsonResponse({ error: "Invalid credentials" }, 401);
    }

    const result = attemptRows[0] as {
      status: string;
      reason: string;
      employee_id: number | null;
      auth_user_id: string | null;
      workspace_id: number | null;
      employee_code: string | null;
      name: string | null;
      role: string | null;
      designation: string | null;
    };

    if (result.status !== "ok" || !result.auth_user_id) {
      if (result.workspace_id) {
        await sbAdmin.from("user_activity_logs").insert({
          workspace_id: result.workspace_id,
          username: result.employee_code ?? employeeCode ?? "unknown",
          module: "auth",
          action: result.status === "locked" ? "login_locked" : "login_failed",
          details: `PIN login denied (${result.reason})`,
        });
      }
      return jsonResponse({ error: "Invalid credentials" }, 401);
    }

    const { data: userRes, error: userErr } = await sbAdmin.auth.admin.getUserById(result.auth_user_id);
    const internalEmail = userRes?.user?.email;
    if (userErr || !internalEmail) {
      return jsonResponse({ error: "Invalid credentials" }, 401);
    }

    const { data: linkData, error: linkErr } = await sbAdmin.auth.admin.generateLink({
      type: "magiclink",
      email: internalEmail,
    });
    const hashedToken = linkData?.properties?.hashed_token;
    if (linkErr || !hashedToken) {
      return jsonResponse({ error: "Failed to issue session" }, 500);
    }

    const sbAnon = createClient(supabaseUrl, anonKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });
    const { data: otpData, error: otpErr } = await sbAnon.auth.verifyOtp({
      token_hash: hashedToken,
      type: "magiclink",
    });

    if (otpErr || !otpData?.session || !otpData?.user) {
      return jsonResponse({ error: "Failed to issue session" }, 500);
    }

    await sbAdmin.from("user_activity_logs").insert({
      workspace_id: result.workspace_id,
      username: result.employee_code,
      module: "auth",
      action: "login_success",
      details: `PIN login succeeded for ${result.employee_code} (role=${result.role})`,
    });

    return jsonResponse({
      session: {
        access_token: otpData.session.access_token,
        refresh_token: otpData.session.refresh_token,
        expires_in: otpData.session.expires_in,
        expires_at: otpData.session.expires_at,
        token_type: otpData.session.token_type,
      },
      user: {
        id: otpData.user.id,
        email: otpData.user.email,
      },
      employee: {
        id: result.employee_id,
        auth_user_id: result.auth_user_id,
        workspace_id: result.workspace_id,
        employee_code: result.employee_code,
        name: result.name,
        role: result.role,
        designation: result.designation,
      },
    });
  } catch (_) {
    return jsonResponse({ error: "Invalid credentials" }, 401);
  }
});
