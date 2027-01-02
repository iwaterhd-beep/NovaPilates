import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

async function firmaValida(payload: string, header: string, secret: string) {
  const items = header.split(",").map((part) => part.trim().split("="));
  const timestamp = items.find((item) => item[0] === "t")?.[1] || "";
  const firmas = items.filter((item) => item[0] === "v1").map((item) => item[1]);
  if (!timestamp || !firmas.length) return false;
  const edad = Math.abs(Date.now() / 1000 - Number(timestamp));
  if (!Number.isFinite(edad) || edad > 300) return false;

  const key = await crypto.subtle.importKey(
    "raw",
    new TextEncoder().encode(secret),
    { name: "HMAC", hash: "SHA-256" },
    false,
    ["sign"],
  );
  const signed = await crypto.subtle.sign(
    "HMAC",
    key,
    new TextEncoder().encode(`${timestamp}.${payload}`),
  );
  const hex = Array.from(new Uint8Array(signed))
    .map((b) => b.toString(16).padStart(2, "0"))
    .join("");
  return firmas.some((firma) => firma === hex);
}

Deno.serve(async (req) => {
  if (req.method !== "POST") return new Response("Método no permitido", { status: 405 });

  const secret = Deno.env.get("STRIPE_WEBHOOK_SECRET") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  if (!secret || !supabaseUrl || !service) {
    return new Response("Webhook sin configurar", { status: 500 });
  }

  const payload = await req.text();
  const header = req.headers.get("stripe-signature") || "";
  if (!(await firmaValida(payload, header, secret))) {
    return new Response("Firma no válida", { status: 400 });
  }

  const event = JSON.parse(payload);
  if (event.type !== "checkout.session.completed") {
    return new Response(JSON.stringify({ received: true }), {
      headers: { "Content-Type": "application/json" },
    });
  }

  const session = event.data?.object || {};
  if (session.payment_status !== "paid") {
    return new Response(JSON.stringify({ received: true }), {
      headers: { "Content-Type": "application/json" },
    });
  }

  const admin = createClient(supabaseUrl, service);
  const { error } = await admin.rpc("stripe_cumplir_pago", {
    p_session_id: session.id,
    p_importe_centimos: Number(session.amount_total || 0),
  });
  if (error) return new Response(error.message, { status: 500 });

  return new Response(JSON.stringify({ received: true }), {
    headers: { "Content-Type": "application/json" },
  });
});
