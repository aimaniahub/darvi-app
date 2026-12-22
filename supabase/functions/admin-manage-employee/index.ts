import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

const VALID_ROLES = new Set([
  "admin",
  "manager",
  "cashier",
  "field_officer",
  "agronomist",
]);

function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

async function writeAudit(
  sbAdmin: ReturnType<typeof createClient>,
  workspaceId: number,
  targetEmpId: number | null,
  actorCode: string,
  action: string,
  details: string,
) {
  await sbAdmin.from("employee_audit_logs").insert({
    workspace_id: workspaceId,
    employee_id: targetEmpId,
    action,
    details,
    performed_by: actorCode,
  });
  await sbAdmin.from("user_activity_logs").insert({
    workspace_id: workspaceId,
    username: actorCode,
    module: "employees",
    action,
    details,
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  try {
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    if (!supabaseUrl || !serviceRoleKey) {
      return json({ error: "Server misconfigured" }, 500);
    }

    const authHeader = req.headers.get("authorization") ?? req.headers.get("Authorization") ?? "";
    const token = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
    if (!token) return json({ error: "Unauthorized" }, 401);

    const sbAdmin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: userData, error: userErr } = await sbAdmin.auth.getUser(token);
    const callerUid = userData?.user?.id;
    if (userErr || !callerUid) {
      return json({ error: "Unauthorized" }, 401);
    }

    // Resolve caller's authoritative employee record from DB (never trust client claims)
    const { data: caller, error: callerErr } = await sbAdmin
      .from("employees")
      .select("id, workspace_id, employee_code, name, role, is_active, auth_user_id")
      .eq("auth_user_id", callerUid)
      .maybeSingle();

    if (callerErr || !caller || !caller.is_active || caller.role !== "admin") {
      return json({ error: "Forbidden: active administrator required" }, 403);
    }

    const body = await req.json().catch(() => null);
    if (!body || typeof body !== "object") {
      return json({ error: "Invalid request body" }, 400);
    }

    const payload = body as Record<string, unknown>;
    const action = typeof payload.action === "string" ? payload.action.trim() : "";

    // Reject conflicting workspaceId claims
    if (payload.workspaceId !== undefined && payload.workspaceId !== null) {
      const reqWs = Number(payload.workspaceId);
      if (!Number.isInteger(reqWs) || reqWs !== caller.workspace_id) {
        return json({ error: "Forbidden: cross-workspace access denied" }, 403);
      }
    }

    const targetIdRaw = payload.employeeId;
    const targetEmployeeId = typeof targetIdRaw === "number" && Number.isInteger(targetIdRaw)
      ? targetIdRaw
      : (typeof targetIdRaw === "string" && /^\d+$/.test(targetIdRaw.trim()) ? Number(targetIdRaw.trim()) : null);

    // Helper to load & verify target employee belongs to caller's workspace
    async function loadTargetEmployee(empId: number | null) {
      if (!empId) return { error: json({ error: "employeeId is required" }, 400) };
      const { data: target, error: tErr } = await sbAdmin
        .from("employees")
        .select("id, workspace_id, employee_code, name, phone, email, role, designation, department, base_salary, is_active, auth_user_id")
        .eq("id", empId)
        .maybeSingle();
      if (tErr || !target) return { error: json({ error: "Employee not found" }, 404) };
      if (target.workspace_id !== caller.workspace_id) {
        return { error: json({ error: "Forbidden: cross-workspace access denied" }, 403) };
      }
      return { target };
    }

    async function assertNotLastAdmin(target: { id: number; role: string; is_active: boolean }) {
      if (target.role === "admin" && target.is_active) {
        const { data: adminCount, error: cntErr } = await sbAdmin.rpc(
          "internal_count_active_workspace_admins",
          { p_workspace_id: caller.workspace_id },
        );
        if (cntErr) return json({ error: "Failed to verify workspace administrators" }, 500);
        if (typeof adminCount === "number" && adminCount <= 1) {
          return json({ error: "Cannot deactivate or remove the last active administrator in this workspace" }, 400);
        }
      }
      return null;
    }

    if (action === "create_employee") {
      const employeeCode = String(payload.employeeCode ?? "").trim();
      const name = String(payload.name ?? "").trim();
      const phone = String(payload.phone ?? "").trim();
      const email = typeof payload.email === "string" && payload.email.trim() ? payload.email.trim() : null;
      const role = String(payload.role ?? "cashier").trim();
      const designation = String(payload.designation ?? "Staff").trim();
      const department = String(payload.department ?? "Sales").trim();
      const baseSalary = Number(payload.baseSalary ?? 0) || 0;
      const pin = String(payload.pin ?? "").trim();

      if (!employeeCode || !name || !phone || pin.length < 4 || pin.length > 32) {
        return json({ error: "Invalid employee fields or PIN length (4-32)" }, 400);
      }
      if (!VALID_ROLES.has(role)) {
        return json({ error: "Invalid role supplied" }, 400);
      }

      const internalEmail = `emp.${Date.now()}.${employeeCode.toLowerCase().replace(/[^a-z0-9_-]/g, "")}@internal.darvi.local`;
      const { data: createdAuth, error: authErr } = await sbAdmin.auth.admin.createUser({
        email: internalEmail,
        email_confirm: true,
        app_metadata: {
          workspace_id: caller.workspace_id,
          employee_role: role,
          employee_code: employeeCode,
        },
        user_metadata: {
          name,
          employee_code: employeeCode,
        },
      });
      if (authErr || !createdAuth?.user) {
        return json({ error: authErr?.message ?? "Failed to create Auth user" }, 400);
      }

      const authUserId = createdAuth.user.id;
      const { data: createdEmp, error: empErr } = await sbAdmin
        .from("employees")
        .insert({
          workspace_id: caller.workspace_id,
          employee_code: employeeCode,
          name,
          phone,
          email,
          role,
          designation,
          department,
          base_salary: baseSalary,
          is_active: true,
          auth_user_id: authUserId,
          login_pin: "",
          created_by: callerUid,
          updated_by: callerUid,
        })
        .select("id, workspace_id, employee_code, name, phone, email, role, designation, department, base_salary, is_active, auth_user_id, created_at")
        .single();

      if (empErr || !createdEmp) {
        await sbAdmin.auth.admin.deleteUser(authUserId);
        return json({ error: empErr?.message ?? "Failed to create employee" }, 400);
      }

      const { error: pinErr } = await sbAdmin.rpc("internal_set_employee_pin", {
        p_employee_id: createdEmp.id,
        p_new_pin: pin,
      });
      if (pinErr) {
        await sbAdmin.from("employees").delete().eq("id", createdEmp.id);
        await sbAdmin.auth.admin.deleteUser(authUserId);
        return json({ error: "Failed to set employee PIN" }, 500);
      }

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        createdEmp.id,
        caller.employee_code,
        "create_employee",
        `Created employee ${createdEmp.employee_code} (role=${role})`,
      );
      return json({ ok: true, employee: createdEmp }, 201);
    }

    if (action === "reset_pin") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;
      const newPin = String(payload.pin ?? "").trim();
      if (newPin.length < 4 || newPin.length > 32) {
        return json({ error: "PIN must be between 4 and 32 characters" }, 400);
      }

      const { error: pinErr } = await sbAdmin.rpc("internal_set_employee_pin", {
        p_employee_id: target.id,
        p_new_pin: newPin,
      });
      if (pinErr) return json({ error: pinErr.message }, 400);

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        "reset_pin",
        `Reset PIN for ${target.employee_code}`,
      );
      return json({ ok: true, employeeId: target.id });
    }

    if (action === "activate_employee") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;

      await sbAdmin
        .from("employees")
        .update({ is_active: true, updated_by: callerUid })
        .eq("id", target.id);
      if (target.auth_user_id) {
        await sbAdmin.auth.admin.updateUserById(target.auth_user_id, { ban_duration: "none" });
      }
      await sbAdmin.rpc("internal_reset_employee_lockout", { p_employee_id: target.id });

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        "activate_employee",
        `Activated employee ${target.employee_code}`,
      );
      return json({ ok: true, employeeId: target.id, is_active: true });
    }

    if (action === "deactivate_employee" || action === "revoke_access") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;
      const guardErr = await assertNotLastAdmin(target);
      if (guardErr) return guardErr;

      await sbAdmin
        .from("employees")
        .update({ is_active: false, updated_by: callerUid })
        .eq("id", target.id);
      if (target.auth_user_id) {
        await sbAdmin.auth.admin.updateUserById(target.auth_user_id, { ban_duration: "876000h" });
        await sbAdmin.rpc("internal_revoke_employee_sessions", {
          p_auth_user_id: target.auth_user_id,
        });
      }
      // Also set credential_status = revoked via internal_reset_employee_lockout (respects is_active=false)
      await sbAdmin.rpc("internal_reset_employee_lockout", { p_employee_id: target.id });

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        action,
        `${action === "revoke_access" ? "Revoked access" : "Deactivated"} for ${target.employee_code}`,
      );
      return json({ ok: true, employeeId: target.id, is_active: false });
    }

    if (action === "update_role") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;
      const newRole = String(payload.role ?? "").trim();
      if (!VALID_ROLES.has(newRole)) {
        return json({ error: "Invalid role supplied" }, 400);
      }
      if (target.role === "admin" && newRole !== "admin") {
        const guardErr = await assertNotLastAdmin(target);
        if (guardErr) return guardErr;
      }

      await sbAdmin
        .from("employees")
        .update({ role: newRole, updated_by: callerUid })
        .eq("id", target.id);
      if (target.auth_user_id) {
        await sbAdmin.auth.admin.updateUserById(target.auth_user_id, {
          app_metadata: {
            workspace_id: target.workspace_id,
            employee_role: newRole,
            employee_code: target.employee_code,
          },
        });
      }

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        "update_role",
        `Updated role for ${target.employee_code}: ${target.role} -> ${newRole}`,
      );
      return json({ ok: true, employeeId: target.id, role: newRole });
    }

    if (action === "assign_workspace") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;
      const targetWs = Number(payload.targetWorkspaceId);
      if (!Number.isInteger(targetWs) || targetWs !== caller.workspace_id) {
        return json({ error: "Forbidden: cannot assign employee to an unauthorized workspace" }, 403);
      }
      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        "assign_workspace",
        `Confirmed workspace ${targetWs} for ${target.employee_code}`,
      );
      return json({ ok: true, employeeId: target.id, workspaceId: targetWs });
    }

    if (action === "unlock_account") {
      const { target, error: tErr } = await loadTargetEmployee(targetEmployeeId);
      if (tErr || !target) return tErr!;
      await sbAdmin.rpc("internal_reset_employee_lockout", { p_employee_id: target.id });

      await writeAudit(
        sbAdmin,
        caller.workspace_id,
        target.id,
        caller.employee_code,
        "unlock_account",
        `Unlocked account for ${target.employee_code}`,
      );
      return json({ ok: true, employeeId: target.id });
    }

    return json({ error: "Unsupported action" }, 400);
  } catch (err) {
    return json({ error: err instanceof Error ? err.message : "Internal error" }, 500);
  }
});
