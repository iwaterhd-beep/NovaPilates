import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const SITE_URL = "https://novapilatestudios.com";

function corsFor(req: Request): Record<string, string> {
  const origin = req.headers.get("Origin") || "";
  const allowed = new Set([
    SITE_URL,
    "https://www.novapilatestudios.com",
    "https://nova-pilates.vercel.app",
    "http://localhost:3000",
    "http://127.0.0.1:3000",
  ]);
  return {
    "Access-Control-Allow-Origin": allowed.has(origin) ? origin : SITE_URL,
    "Access-Control-Allow-Headers":
      "authorization, x-client-info, apikey, content-type",
    Vary: "Origin",
  };
}

function json(req: Request, status: number, body: unknown) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsFor(req), "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") {
    return new Response("ok", { headers: corsFor(req) });
  }
  if (req.method !== "POST") return json(req, 405, { error: "Método no permitido" });

  const stripeKey = Deno.env.get("STRIPE_SECRET_KEY") || "";
  const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
  const anon = Deno.env.get("SUPABASE_ANON_KEY") || "";
  const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
  if (!stripeKey || !supabaseUrl || !anon || !service) {
    return json(req, 500, { error: "Falta configurar Stripe en el servidor." });
  }

  const auth = req.headers.get("Authorization") || "";
  const userClient = createClient(supabaseUrl, anon, {
    global: { headers: { Authorization: auth } },
  });
  const { data: userData, error: userErr } = await userClient.auth.getUser();
  if (userErr || !userData.user) return json(req, 401, { error: "Inicia sesión para pagar." });

  const admin = createClient(supabaseUrl, service);
  const { data: perfil } = await admin
    .from("perfiles")
    .select("id,email,nombre,rol,activo")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (!perfil || perfil.activo === false || perfil.rol !== "cliente") {
    return json(req, 403, { error: "Solo una clienta puede pagar su membresía online." });
  }

  let body: { tipo_bono_id?: string; nombre?: string } = {};
  try {
    body = await req.json();
  } catch {
    return json(req, 400, { error: "Petición no válida." });
  }

  const { data: tipos, error: tipoErr } = await admin
    .from("tipos_bono")
    .select("id,nombre,precio,activo,visible_web")
    .eq("activo", true)
    .order("orden");
  if (tipoErr) return json(req, 500, { error: "No se pudieron leer las membresías." });

  const norm = (value: string) =>
    String(value || "")
      .normalize("NFD")
      .replace(/[\u0300-\u036f]/g, "")
      .toLowerCase()
      .replace(/[^a-z0-9]+/g, " ")
      .trim();
  const wanted = norm(body.nombre || "");
  const aliases: Record<string, string[]> = {
    "bono diario": ["bono diario", "diario"],
    essential: ["essential", "nova essential"],
    priority: ["priority", "priority membership", "nova priority"],
  };
  const wantedKeys = new Set<string>([wanted]);
  for (const [key, names] of Object.entries(aliases)) {
    if (names.includes(wanted) || wanted.includes(key)) {
      names.forEach((name) => wantedKeys.add(name));
      wantedKeys.add(key);
    }
  }
  const matches = (tipos || []).filter((row) => {
    if (row.visible_web === false) return false;
    if (body.tipo_bono_id) return row.id === body.tipo_bono_id;
    if (!wanted) return false;
    const name = norm(row.nombre);
    return [...wantedKeys].some((key) => name === key || name.includes(key) || key.includes(name));
  });
  if (matches.length !== 1) {
    return json(req, 404, { error: "Esa membresía no está disponible." });
  }
  const tipo = matches[0];
  const precio = Number(tipo.precio || 0);
  if (!(precio > 0)) return json(req, 400, { error: "Esta membresía no se puede pagar online." });

  const requestedOrigin = req.headers.get("Origin") || "";
  const allowedOrigins = new Set([
    SITE_URL,
    "https://www.novapilatestudios.com",
    "https://nova-pilates.vercel.app",
    "http://localhost:3000",
    "http://127.0.0.1:3000",
  ]);
  const origin = allowedOrigins.has(requestedOrigin) ? requestedOrigin : SITE_URL;
  const params = new URLSearchParams();
  params.set("mode", "payment");
  params.set("success_url", `${origin}/pago-ok.html?session_id={CHECKOUT_SESSION_ID}`);
  params.set("cancel_url", `${origin}/pago-cancelado.html`);
  params.set("customer_email", perfil.email || userData.user.email || "");
  params.set("client_reference_id", perfil.id);
  params.set("locale", "es");
  params.set("line_items[0][quantity]", "1");
  params.set("line_items[0][price_data][currency]", "eur");
  params.set("line_items[0][price_data][unit_amount]", String(Math.round(precio * 100)));
  params.set("line_items[0][price_data][product_data][name]", tipo.nombre);
  params.set("metadata[perfil_id]", perfil.id);
  params.set("metadata[tipo_bono_id]", tipo.id);

  const stripeRes = await fetch("https://api.stripe.com/v1/checkout/sessions", {
    method: "POST",
    headers: {
      Authorization: `Bearer ${stripeKey}`,
      "Content-Type": "application/x-www-form-urlencoded",
    },
    body: params,
  });
  const session = await stripeRes.json();
  if (!stripeRes.ok || !session?.id || !session?.url) {
    return json(req, 502, { error: session?.error?.message || "Stripe no pudo crear el pago." });
  }

  const { error: insErr } = await admin.from("stripe_pagos").insert({
    stripe_session_id: session.id,
    perfil_id: perfil.id,
    tipo_bono_id: tipo.id,
    importe: precio,
    estado: "pendiente",
  });
  if (insErr) return json(req, 500, { error: "No se pudo guardar el pago." });

  return json(req, 200, { url: session.url });
});
