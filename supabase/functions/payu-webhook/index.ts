import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";
import { crypto } from "https://deno.land/std@0.224.0/crypto/mod.ts";

async function sha512(input: string): Promise<string> {
  const data = new TextEncoder().encode(input);
  const buf = await crypto.subtle.digest("SHA-512", data);
  return Array.from(new Uint8Array(buf)).map((b) => b.toString(16).padStart(2, "0")).join("");
}

Deno.serve(async (req: Request) => {
  try {
    const salt = Deno.env.get("PAYU_SALT") ?? "";
    const configuredKey = Deno.env.get("PAYU_KEY") ?? "";
    if (!salt || !configuredKey) {
      return new Response("PayU secrets not configured", { status: 500 });
    }

    const contentType = req.headers.get("content-type") ?? "";
    let payload: Record<string, string> = {};
    if (contentType.includes("application/json")) {
      payload = await req.json();
    } else {
      const form = await req.formData();
      form.forEach((v, k) => {
        payload[k] = String(v);
      });
    }

    const txnid = payload.txnid ?? "";
    const key = payload.key ?? "";
    const status = (payload.status ?? "").toLowerCase();
    const receivedHash = (payload.hash ?? "").toLowerCase();
    if (!txnid || !receivedHash || key !== configuredKey) {
      return new Response("Invalid webhook payload", { status: 401 });
    }

    // PayU official reverse hash:
    // sha512(SALT|status||||||udf5|udf4|udf3|udf2|udf1|email|firstname|productinfo|amount|txnid|key)
    // With additionalCharges: sha512(additionalCharges|SALT|status|...)
    const baseReverse = `${salt}|${status}||||||${payload.udf5 ?? ""}|${payload.udf4 ?? ""}|${payload.udf3 ?? ""}|${payload.udf2 ?? ""}|${payload.udf1 ?? ""}|${payload.email ?? ""}|${payload.firstname ?? ""}|${payload.productinfo ?? ""}|${payload.amount ?? ""}|${txnid}|${key}`;
    const reverseStr = payload.additionalCharges
      ? `${payload.additionalCharges}|${baseReverse}`
      : baseReverse;
    const expectedHash = (await sha512(reverseStr)).toLowerCase();
    if (expectedHash !== receivedHash) {
      return new Response("Invalid PayU signature", { status: 401 });
    }

    const sb = createClient(
      Deno.env.get("SUPABASE_URL") ?? "",
      Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "",
      { auth: { persistSession: false, autoRefreshToken: false } },
    );

    const { data: existing } = await sb
      .from("payment_transactions")
      .select("id, amount, status")
      .eq("txnid", txnid)
      .maybeSingle();

    if (!existing) {
      return new Response("Unknown transaction", { status: 404 });
    }
    if (existing.status === "success") {
      return new Response("OK", { status: 200 });
    }

    const payloadAmount = Number(payload.amount ?? 0);
    if (Math.abs(payloadAmount - Number(existing.amount)) > 0.01) {
      return new Response("Amount mismatch", { status: 400 });
    }

    const mappedStatus = status === "success"
      ? "success"
      : (status === "failure" || status === "failed" ? "failed" : "pending");

    await sb.from("payment_transactions").update({
      payment_method: (payload.mode ?? "upi").toLowerCase(),
      status: mappedStatus,
      mihpayid: payload.mihpayid ?? null,
      bank_ref_num: payload.bank_ref_num ?? null,
      raw_response: payload,
      updated_at: new Date().toISOString(),
    }).eq("txnid", txnid);

    return new Response("OK", { status: 200 });
  } catch (err) {
    return new Response(String(err), { status: 500 });
  }
});
