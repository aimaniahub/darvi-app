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

async function callPayuS2s(
  payuUrl: string,
  params: Record<string, string>,
): Promise<Record<string, unknown> | null> {
  const res = await fetch(payuUrl, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams(params).toString(),
  });
  return await res.json().catch(() => null);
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

    const body = await req.json();
    const { txnid, amount, productinfo, firstname, phone, email = "customer@darvigroup.in" } = body;
    const numericAmount = Number(amount);
    if (!txnid || !Number.isFinite(numericAmount) || numericAmount <= 0) {
      return new Response(JSON.stringify({ error: "Invalid transaction parameters" }), {
        status: 400,
        headers: { ...corsHeaders, "Content-Type": "application/json" },
      });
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

    const amtStr = numericAmount.toFixed(2);
    const hashStr = `${key}|${txnid}|${amtStr}|${productinfo}|${firstname}|${email}|||||||||||${salt}`;
    const hash = await sha512(hashStr);
    const payuUrl = env === "prod" ? "https://secure.payu.in/_payment" : "https://test.payu.in/_payment";
    const webhookUrl = `${supabaseUrl}/functions/v1/payu-webhook`;

    const baseParams = {
      key,
      txnid,
      amount: amtStr,
      productinfo,
      firstname,
      email,
      phone,
      surl: webhookUrl,
      furl: webhookUrl,
      txn_s2s_flow: "4",
      s2s_client_ip: "127.0.0.1",
      s2s_device_info: "Mozilla/5.0",
      hash,
    };

    let qrString = "";
    let providerMode = "";
    let rawResponse: unknown = null;

    const dbqrJson = await callPayuS2s(payuUrl, { ...baseParams, pg: "DBQR", bankcode: "UPIDBQR" });
    rawResponse = dbqrJson;
    const dbqrResult = dbqrJson?.result as Record<string, unknown> | null;
    if (dbqrResult?.qrString) {
      qrString = String(dbqrResult.qrString);
      providerMode = "dbqr";
    }

    if (!qrString) {
      const intentJson = await callPayuS2s(payuUrl, { ...baseParams, pg: "UPI", bankcode: "INTENT" });
      rawResponse = intentJson;
      const intentResult = intentJson?.result as Record<string, unknown> | null;
      if (intentResult?.intentURIData) {
        const uriData = String(intentResult.intentURIData);
        qrString = uriData.startsWith("upi://") ? uriData : `upi://pay?${uriData}`;
        providerMode = "upi_intent";
      }
    }

    if (!qrString) {
      const errDetail = (rawResponse as Record<string, unknown> | null)?.message ?? "PayU QR could not be generated.";
      return new Response(
        JSON.stringify({ error: String(errDetail).replace(/<[^>]*>/g, " ").trim(), rawResponse }),
        { status: 400, headers: { ...corsHeaders, "Content-Type": "application/json" } },
      );
    }

    await sb.from("payment_transactions").upsert({
      txnid,
      workspace_id: caller.workspace_id,
      amount: numericAmount,
      payment_method: "upi",
      status: "pending",
      provider: "payu",
      provider_mode: providerMode,
      qr_string: qrString,
      customer_name: firstname,
      customer_phone: phone,
      raw_response: rawResponse,
    }, { onConflict: "txnid" });

    return new Response(
      JSON.stringify({ txnid, qrString, providerMode }),
      { headers: { ...corsHeaders, "Content-Type": "application/json" } },
    );
  } catch (err) {
    return new Response(JSON.stringify({ error: String(err) }), {
      status: 500,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });
  }
});
