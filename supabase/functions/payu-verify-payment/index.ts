import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { crypto } from "https://deno.land/std@0.224.0/crypto/mod.ts";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

async function sha512(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const buf = await crypto.subtle.digest("SHA-512", data);
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  try {
    const authHeader = req.headers.get("authorization") ?? req.headers.get("Authorization") ?? "";
    const token = authHeader.startsWith("Bearer ") ? authHeader.slice(7).trim() : "";
    if (!token) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { txnid } = await req.json();
    const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
    const supabaseKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
    const sb = createClient(supabaseUrl, supabaseKey, {
      auth: { persistSession: false, autoRefreshToken: false },
    });

    const { data: userRes, error: uErr } = await sb.auth.getUser(token);
    if (uErr || !userRes?.user?.id) {
      return new Response(JSON.stringify({ error: "Unauthorized" }), {
        status: 401,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }
    const { data: caller } = await sb
      .from("employees")
      .select("id, workspace_id, is_active")
      .eq("auth_user_id", userRes.user.id)
      .maybeSingle();
    if (!caller || !caller.is_active) {
      return new Response(JSON.stringify({ error: "Forbidden" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const { data: existing } = await sb
      .from("payment_transactions")
      .select("*")
      .eq("txnid", txnid)
      .maybeSingle();

    if (existing && existing.workspace_id !== caller.workspace_id) {
      return new Response(JSON.stringify({ error: "Forbidden" }), {
        status: 403,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    if (existing?.status === "success") {
      return new Response(JSON.stringify({
        status: "success",
        txnid,
        mihpayid: existing.mihpayid,
        bankRefNum: existing.bank_ref_num,
        mode: existing.payment_method,
      }), { headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }

    const env = Deno.env.get("PAYU_ENV") ?? "test";
    const key = Deno.env.get("PAYU_KEY") ?? "";
    const salt = Deno.env.get("PAYU_SALT") ?? "";
    if (!key || !salt) {
      return new Response(JSON.stringify({ error: "PayU secrets not configured" }), {
        status: 500,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    const command = "verify_payment";
    const hash = await sha512(`${key}|${command}|${txnid}|${salt}`);
    const verifyUrl = env === "prod"
      ? "https://info.payu.in/merchant/postservice.php?form=2"
      : "https://test.payu.in/merchant/postservice.php?form=2";

    const res = await fetch(verifyUrl, {
      method: "POST",
      headers: { "Content-Type": "application/x-www-form-urlencoded" },
      body: new URLSearchParams({ key, command, var1: txnid, hash }).toString(),
    });
    const json = await res.json().catch(() => null);
    const txnDetail = json?.transaction_details?.[txnid];
    const payuStatus = String(txnDetail?.status ?? "").toLowerCase();

    if (payuStatus === "success") {
      const payuAmount = Number(txnDetail?.amt ?? existing?.amount ?? 0);
      if (existing && Math.abs(payuAmount - Number(existing.amount)) > 0.01) {
        return new Response(JSON.stringify({ status: "failed", error: "Amount mismatch" }), {
          status: 400,
          headers: { ...corsHeaders, "Content-Type": "application/json" },
        });
      }

      await sb.from("payment_transactions").update({
        status: "success",
        mihpayid: txnDetail?.mihpayid ?? null,
        bank_ref_num: txnDetail?.bank_ref_num ?? null,
        raw_response: txnDetail,
        updated_at: new Date().toISOString(),
      }).eq("txnid", txnid);

      return new Response(JSON.stringify({
        status: "success",
        txnid,
        mihpayid: txnDetail?.mihpayid,
        bankRefNum: txnDetail?.bank_ref_num,
        mode: txnDetail?.mode ?? "UPI",
      }), { headers: { ...corsHeaders, "Content-Type": "application/json" } });
    }
    if (payuStatus === "failure" || payuStatus === "failed") {
      await sb.from("payment_transactions").update({
        status: "failed",
        raw_response: txnDetail,
        updated_at: new Date().toISOString(),
      }).eq("txnid", txnid);
      return new Response(JSON.stringify({ status: "failed", txnid }), {
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
    }

    return new Response(JSON.stringify({ status: existing?.status ?? "pending", txnid }), {
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
