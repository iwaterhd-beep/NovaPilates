import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { createClient } from "jsr:@supabase/supabase-js@2";

const SITE_URL = "https://novapilatestudios.com";
const LOGO_URL = `${SITE_URL}/assets/branding/logo-circulo-nova.png`;
const LOGIN_URL = `${SITE_URL}/login.html`;
const MAPS_URL =
  "https://www.google.com/maps/search/?api=1&query=Av.+Jos%C3%A9+Rodr%C3%ADguez+de+la+Borbolla+Camoy%C3%A1n+10+Dos+Hermanas+Sevilla";
const INSTAGRAM = "https://www.instagram.com/novapilatestudios/";
const FALLBACK_FROM = "NŌVA Pilates <onboarding@resend.dev>";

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

function escapeHtml(value: string): string {
  return Array.from(String(value || ""))
    .map((ch) => {
      const c = ch.codePointAt(0) || 0;
      if (ch === "&") return "&amp;";
      if (ch === "<") return "&lt;";
      if (ch === ">") return "&gt;";
      if (ch === '"') return "&quot;";
      if (c === 10 || c === 13 || c === 9 || (c >= 32 && c <= 126)) return ch;
      return `&#${c};`;
    })
    .join("");
}

function emailParagraphs(value: string): string {
  return escapeHtml(value)
    .replace(/\r\n/g, "\n")
    .split(/\n{2,}/)
    .map((p) => p.replace(/\n/g, "<br />"))
    .join("<br /><br />");
}

function firstName(nombre: string): string {
  const t = String(nombre || "").trim();
  if (!t) return "";
  return t.split(/\s+/)[0];
}

function layout(opts: {
  preheader: string;
  title: string;
  greeting: string;
  lead: string;
  bullets?: string[];
  note?: string;
  cta?: string;
  ctaUrl?: string;
}): string {
  const bullets = (opts.bullets || [])
    .map(
      (b) =>
        `<tr><td style="padding:0 0 12px;font-family:Arial,Helvetica,sans-serif;font-size:14px;line-height:1.5;color:#2c2c2c;"><span style="color:#8a7355;">●</span>&nbsp;&nbsp;${escapeHtml(b)}</td></tr>`,
    )
    .join("");
  const bulletsBlock = bullets
    ? `<tr><td style="padding:0;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#ebe4d8;"><tr><td style="padding:24px 36px;"><table role="presentation" width="100%" cellpadding="0" cellspacing="0">${bullets}</table></td></tr></table></td></tr>`
    : "";
  const note = opts.note
    ? `<tr><td align="center" style="padding:20px 40px 8px;font-family:Arial,Helvetica,sans-serif;font-size:14px;line-height:1.65;color:#4a453f;">${escapeHtml(opts.note)}</td></tr>`
    : "";
  const cta = opts.cta && opts.ctaUrl
    ? `<tr><td align="center" style="padding:24px 32px 8px;"><a href="${escapeHtml(opts.ctaUrl)}" style="display:inline-block;background:#4D403A;color:#FAF8F5;font-family:Arial,Helvetica,sans-serif;font-size:13px;letter-spacing:.08em;text-transform:uppercase;text-decoration:none;padding:14px 28px;">${escapeHtml(opts.cta)}</a></td></tr>`
    : "";

  return `<!DOCTYPE html>
<html lang="es">
<head>
  <meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
  <meta charset="utf-8" />
</head>
<body style="margin:0;padding:0;background-color:#e8e2d8;-webkit-text-size-adjust:100%;">
  <div style="display:none;max-height:0;overflow:hidden;">${escapeHtml(opts.preheader)}</div>
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#e8e2d8;">
    <tr>
      <td align="center" style="padding:32px 16px;">
        <table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;width:100%;background-color:#f7f3ec;">
          <tr>
            <td align="center" style="padding:40px 32px 12px;">
              <img src="${LOGO_URL}" alt="${escapeHtml("NŌVA")}" width="96" style="display:block;border:0;max-width:96px;" />
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:8px 36px 4px;font-family:Georgia,'Times New Roman',serif;font-size:28px;line-height:1.25;color:#1a1a1a;">
              ${escapeHtml(opts.title)}
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:16px 40px 8px;font-family:Georgia,'Times New Roman',serif;font-size:17px;color:#2c2c2c;">
              ${escapeHtml(opts.greeting)}
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:0 40px 24px;font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.65;color:#4a453f;">
              ${emailParagraphs(opts.lead)}
            </td>
          </tr>
          ${bulletsBlock}
          ${note}
          ${cta}
          <tr>
            <td align="center" style="padding:28px 32px 12px;font-family:Georgia,'Times New Roman',serif;font-size:15px;line-height:1.6;color:#2c2c2c;">
              ${escapeHtml("Un abrazo,")}<br />${escapeHtml("El equipo de NŌVA")}
            </td>
          </tr>
          <tr>
            <td style="padding:0;">
              <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#ebe4d8;">
                <tr>
                  <td align="center" style="padding:24px 24px 6px;font-family:Georgia,'Times New Roman',serif;font-size:16px;letter-spacing:.1em;color:#1a1a1a;">${escapeHtml("NŌVA")}</td>
                </tr>
                <tr>
                  <td align="center" style="padding:0 24px 12px;font-family:Arial,Helvetica,sans-serif;font-size:12px;color:#6b645c;">
                    ${escapeHtml("Av. José Rodríguez de la Borbolla Camoyán, 10 · Dos Hermanas")}
                  </td>
                </tr>
                <tr>
                  <td align="center" style="padding:0 24px 24px;font-family:Arial,Helvetica,sans-serif;font-size:13px;">
                    <a href="${INSTAGRAM}" style="color:#4a453f;text-decoration:none;">Instagram</a>
                    <span style="color:#c4b8a8;"> · </span>
                    <a href="${MAPS_URL}" style="color:#4a453f;text-decoration:none;">${escapeHtml("Cómo llegar")}</a>
                    <span style="color:#c4b8a8;"> · </span>
                    <a href="${LOGIN_URL}" style="color:#4a453f;text-decoration:none;">Portal</a>
                  </td>
                </tr>
              </table>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

function mailBienvenida(nombre: string) {
  const n = firstName(nombre) || "tú";
  return {
    subject: `${n}, tu ficha en NŌVA ya está lista`,
    html: layout({
      preheader: "Ya puedes entrar al portal, elegir tu contraseña y reservar.",
      title: "Te damos la bienvenida",
      greeting: `Hola ${n},`,
      lead:
        "Hemos abierto tu ficha en el estudio. A partir de ahora reservas, bonos y clases van en el mismo sitio: el portal NŌVA, desde el móvil o el ordenador, cuando te vaya bien.",
      bullets: [
        "Entra con este mismo correo",
        "Pulsa Recuperar para elegir tu contraseña (solo el primer acceso)",
        "Reserva la clase que encaje con tu semana, no hace falta avisar por WhatsApp",
        "Si algo no cuadra, escríbenos y lo vemos juntas",
      ],
      cta: "Entrar al portal",
      ctaUrl: LOGIN_URL,
    }),
  };
}

function mailBono(opts: {
  nombre: string;
  bono: string;
  sesiones?: string;
  vence?: string;
}) {
  const n = firstName(opts.nombre) || "tú";
  const bullets = [`Membresía: ${opts.bono}`];
  if (opts.sesiones) bullets.push(`Sesiones: ${opts.sesiones}`);
  if (opts.vence) bullets.push(`Válida hasta el ${opts.vence}`);
  bullets.push("Reserva desde el portal cuando te venga bien");
  return {
    subject: `${n}, tu ${opts.bono} ya está activa`,
    html: layout({
      preheader: `Tu ${opts.bono} ya figura en tu cuenta. Puedes reservar cuando quieras.`,
      title: "Membresía al día",
      greeting: `Hola ${n},`,
      lead:
        "Ya tienes tu bono renovado en el estudio. Lo verás en el portal al entrar: sesiones, caducidad y próximas clases, sin tener que preguntar en recepción.",
      bullets,
      note: "Si tenías otra membresía anterior, queda sustituida por esta.",
      cta: "Reservar una clase",
      ctaUrl: `${SITE_URL}/mis-clases.html`,
    }),
  };
}

function mailTicket(opts: {
  nombre: string;
  numero: string;
  total: string;
  metodo: string;
  lineas: string[];
}) {
  const n = firstName(opts.nombre) || "tú";
  const bullets = opts.lineas.slice(0, 24);
  bullets.push(`Total ${opts.total} · ${opts.metodo}`);
  return {
    subject: `Tu ticket ${opts.numero} · NŌVA`,
    html: layout({
      preheader: `Ticket ${opts.numero}. Total ${opts.total}.`,
      title: "Tu ticket",
      greeting: `Hola ${n},`,
      lead:
        "Este es el justificante de tu cobro en el estudio. Si algo no cuadra, escríbenos o coméntalo en recepción.",
      bullets,
      note: opts.numero ? `N.º ${opts.numero}` : "",
      cta: "Abrir el portal",
      ctaUrl: LOGIN_URL,
    }),
  };
}

function mailAviso(opts: { nombre: string; titulo: string; mensaje: string }) {
  const n = firstName(opts.nombre);
  const greeting = n ? `Hola ${n},` : "Hola,";
  return {
    subject: opts.titulo,
    html: layout({
      preheader: opts.mensaje.slice(0, 110),
      title: opts.titulo,
      greeting,
      lead: opts.mensaje,
      cta: "Abrir el portal",
      ctaUrl: LOGIN_URL,
    }),
  };
}

async function sendResend(opts: {
  to: string;
  subject: string;
  html: string;
}): Promise<{ ok: boolean; id?: string; error?: unknown }> {
  const key = Deno.env.get("RESEND_API_KEY") || "";
  const from =
    Deno.env.get("RESEND_FROM") || FALLBACK_FROM;
  if (!key) return { ok: false, error: "Falta RESEND_API_KEY" };

  const post = (fromAddr: string) =>
    fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: {
        Authorization: `Bearer ${key}`,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        from: fromAddr,
        to: [opts.to],
        subject: opts.subject,
        html: opts.html,
      }),
    });

  let res = await post(from);
  let body = await res.json().catch(() => ({}));
  if (!res.ok && JSON.stringify(body).includes("domain is not verified")) {
    res = await post(FALLBACK_FROM);
    body = await res.json().catch(() => ({}));
  }
  if (!res.ok) return { ok: false, error: body };
  return { ok: true, id: body?.id };
}

function sleep(ms: number) {
  return new Promise((r) => setTimeout(r, ms));
}

Deno.serve(async (req: Request) => {
  const corsHeaders = corsFor(req);
  const json = (status: number, body: Record<string, unknown>) =>
    new Response(JSON.stringify(body), {
      status,
      headers: { ...corsHeaders, "Content-Type": "application/json" },
    });

  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { error: "Method not allowed" });

  try {
    const body = await req.json().catch(() => ({}));
    const tipo = String(body?.tipo || "").trim();

    const supabaseUrl = Deno.env.get("SUPABASE_URL") || "";
    const anon = Deno.env.get("SUPABASE_ANON_KEY") || "";
    const service = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") || "";
    if (!supabaseUrl || !anon) return json(500, { error: "Faltan variables de entorno" });

    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return json(401, { error: "Falta Authorization" });
    const asUser = createClient(supabaseUrl, anon, {
      global: { headers: { Authorization: authHeader } },
    });
    const {
      data: { user },
      error: userErr,
    } = await asUser.auth.getUser();
    if (userErr || !user) return json(401, { error: "Sesión no válida" });
    const { data: staff } = await asUser
      .from("perfiles")
      .select("rol")
      .eq("id", user.id)
      .maybeSingle();
    if (!staff || !["admin", "empleado"].includes(staff.rol)) {
      return json(403, { error: "Solo el estudio puede enviar estos correos" });
    }

    if (tipo === "bienvenida") {
      const email = String(body.email || "").trim().toLowerCase();
      const nombre = String(body.nombre || "").trim() || "clienta";
      if (!email.includes("@")) return json(400, { error: "Email inválido" });
      const mail = mailBienvenida(nombre);
      const sent = await sendResend({ to: email, ...mail });
      if (!sent.ok) return json(502, { error: "No se pudo enviar", detail: sent.error });
      return json(200, { ok: true, id: sent.id });
    }

    if (tipo === "bono") {
      const email = String(body.email || "").trim().toLowerCase();
      const nombre = String(body.nombre || "").trim() || "clienta";
      const bono = String(body.bono || "membresía").trim();
      const sesiones = body.sesiones != null && body.sesiones !== ""
        ? String(body.sesiones)
        : "";
      const vence = String(body.vence || "").trim();
      if (!email.includes("@")) return json(400, { error: "Email inválido" });
      const mail = mailBono({ nombre, bono, sesiones, vence });
      const sent = await sendResend({ to: email, ...mail });
      if (!sent.ok) return json(502, { error: "No se pudo enviar", detail: sent.error });
      return json(200, { ok: true, id: sent.id });
    }

    if (tipo === "ticket") {
      const email = String(body.email || "").trim().toLowerCase();
      const nombre = String(body.nombre || "").trim() || "clienta";
      const numero = String(body.numero || "").trim().slice(0, 40);
      const total = String(body.total || "").trim().slice(0, 40);
      const metodo = String(body.metodo || "").trim().slice(0, 40);
      const lineasIn = Array.isArray(body.lineas) ? body.lineas : [];
      const lineas = lineasIn
        .map((x) => String(x || "").trim())
        .filter(Boolean)
        .slice(0, 24)
        .map((x) => x.slice(0, 120));
      if (!email.includes("@") || email === "mostrador@novapilatestudios.com") {
        return json(400, { error: "Email inválido" });
      }
      if (!lineas.length || !total) return json(400, { error: "Ticket incompleto" });
      const mail = mailTicket({ nombre, numero, total, metodo, lineas });
      const sent = await sendResend({ to: email, ...mail });
      if (!sent.ok) return json(502, { error: "No se pudo enviar", detail: sent.error });
      return json(200, { ok: true, id: sent.id });
    }

    if (tipo === "aviso" || tipo === "broadcast") {
      const titulo = String(body.titulo || "").trim();
      const mensaje = String(body.mensaje || "").trim();
      if (!titulo || !mensaje) return json(400, { error: "Faltan título y mensaje" });
      if (titulo.length > 120 || mensaje.length > 4000) {
        return json(400, { error: "El texto es demasiado largo" });
      }

      if (tipo === "aviso") {
        const email = String(body.email || "").trim().toLowerCase();
        const nombre = String(body.nombre || "").trim();
        if (!email.includes("@")) return json(400, { error: "Email inválido" });
        const mail = mailAviso({ nombre, titulo, mensaje });
        const sent = await sendResend({ to: email, ...mail });
        if (!sent.ok) return json(502, { error: "No se pudo enviar", detail: sent.error });
        return json(200, { ok: true, id: sent.id });
      }

      if (staff.rol !== "admin") {
        return json(403, { error: "Solo administración envía a todas las clientas" });
      }
      if (!service) return json(500, { error: "Falta service role" });
      const admin = createClient(supabaseUrl, service);
      const { data: alumnos, error: listErr } = await admin
        .from("perfiles")
        .select("email,nombre,activo,rol")
        .eq("rol", "cliente");
      if (listErr) return json(500, { error: listErr.message });
      const dest = (alumnos || []).filter(
        (p) =>
          p.activo !== false &&
          typeof p.email === "string" &&
          p.email.includes("@") &&
          p.email.toLowerCase() !== "mostrador@novapilatestudios.com",
      );
      let enviados = 0;
      let fallidos = 0;
      for (const p of dest) {
        const mail = mailAviso({
          nombre: p.nombre || "",
          titulo,
          mensaje,
        });
        const sent = await sendResend({ to: p.email, ...mail });
        if (sent.ok) enviados += 1;
        else fallidos += 1;
        await sleep(180);
      }
      return json(200, { ok: true, enviados, fallidos, total: dest.length });
    }

    return json(400, { error: "tipo no válido" });
  } catch (err) {
    return json(500, {
      error: err instanceof Error ? err.message : "Error interno",
    });
  }
});
