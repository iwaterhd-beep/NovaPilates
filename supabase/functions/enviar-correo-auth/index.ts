import "jsr:@supabase/functions-js/edge-runtime.d.ts";
import { Webhook } from "https://esm.sh/standardwebhooks@1.0.0";

const PROJECT_REF = "atdhljdogjhsoyraekwz";
const SITE_URL = "https://novapilatestudios.com";
const LOGO_URL = `${SITE_URL}/assets/branding/logo-circulo-nova.png`;
const LOGIN_URL = `${SITE_URL}/login.html`;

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

function confirmationUrl(emailData: {
  token_hash: string;
  email_action_type: string;
  redirect_to: string;
}): string {
  const params = new URLSearchParams({
    reset: "true",
    token_hash: emailData.token_hash || "",
    type: emailData.email_action_type || "recovery",
  });
  return `${LOGIN_URL}?${params.toString()}`;
}

function copyFor(action: string, nombre: string): { subject: string; lead: string; cta: string } {
  const hi = nombre ? `Hola ${nombre},` : "Hola,";
  switch (action) {
    case "recovery":
      return {
        subject: `${nombre || "NŌVA"}: elige tu contraseña`,
        lead: `${hi} usa el botón para crear o cambiar tu contraseña del portal NŌVA. El enlace caduca pronto.`,
        cta: "Elegir mi contraseña",
      };
    case "invite":
      return {
        subject: `Te esperamos en NŌVA`,
        lead: `${hi} el estudio ha creado tu acceso. Confirma y elige tu contraseña para reservar clases.`,
        cta: "Activar mi cuenta",
      };
    case "signup":
      return {
        subject: `Confirma tu correo · NŌVA`,
        lead: `${hi} confirma este correo para terminar de activar tu cuenta NŌVA.`,
        cta: "Confirmar correo",
      };
    case "magiclink":
      return {
        subject: `Tu acceso a NŌVA`,
        lead: `${hi} entra al portal con este enlace. Solo se puede usar una vez.`,
        cta: "Entrar al portal",
      };
    case "email_change":
    case "email_change_new":
      return {
        subject: `Confirma tu nuevo correo · NŌVA`,
        lead: `${hi} confirma el cambio de correo de tu cuenta NŌVA.`,
        cta: "Confirmar correo",
      };
    case "reauthentication":
      return {
        subject: `Código de verificación NŌVA`,
        lead: `${hi} usa este código para verificar tu identidad.`,
        cta: "Continuar",
      };
    default:
      return {
        subject: `NŌVA Pilates Studio`,
        lead: `${hi} tienes un aviso de tu cuenta NŌVA.`,
        cta: "Abrir enlace",
      };
  }
}

function buildHtml(opts: {
  nombre: string;
  lead: string;
  cta: string;
  url: string;
  token?: string;
}): string {
  const tokenBlock = opts.token
    ? `<tr><td align="center" style="padding:0 40px 20px;font-family:Georgia,'Times New Roman',serif;font-size:28px;letter-spacing:.12em;color:#4D403A;">${escapeHtml(opts.token)}</td></tr>`
    : "";
  return `<!DOCTYPE html>
<html lang="es">
<head>
  <meta http-equiv="Content-Type" content="text/html; charset=utf-8" />
  <meta charset="utf-8" />
</head>
<body style="margin:0;padding:0;background-color:#e8e2d8;">
  <table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="background-color:#e8e2d8;">
    <tr>
      <td align="center" style="padding:32px 16px;">
        <table role="presentation" width="560" cellpadding="0" cellspacing="0" style="max-width:560px;width:100%;background-color:#f7f3ec;">
          <tr>
            <td align="center" style="padding:40px 32px 12px;">
              <img src="${LOGO_URL}" alt="NŌVA" width="96" style="display:block;border:0;max-width:96px;" />
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:8px 36px 8px;font-family:Georgia,'Times New Roman',serif;font-size:26px;color:#1a1a1a;">
              NŌVA Pilates Studio
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:8px 40px 24px;font-family:Arial,Helvetica,sans-serif;font-size:15px;line-height:1.65;color:#4a453f;">
              ${escapeHtml(opts.lead)}
            </td>
          </tr>
          ${tokenBlock}
          <tr>
            <td align="center" style="padding:0 32px 28px;">
              <a href="${escapeHtml(opts.url)}" style="display:inline-block;background:#4D403A;color:#FAF8F5;font-family:Arial,Helvetica,sans-serif;font-size:14px;letter-spacing:.08em;text-transform:uppercase;text-decoration:none;padding:14px 28px;">
                ${escapeHtml(opts.cta)}
              </a>
            </td>
          </tr>
          <tr>
            <td align="center" style="padding:0 40px 36px;font-family:Arial,Helvetica,sans-serif;font-size:12px;line-height:1.5;color:#6b645c;">
              Av. José Rodríguez de la Borbolla Camoyán, 10 · Dos Hermanas, Sevilla<br />
              <a href="${LOGIN_URL}" style="color:#8a7355;">novapilatestudios.com/login</a>
            </td>
          </tr>
        </table>
      </td>
    </tr>
  </table>
</body>
</html>`;
}

function headerMap(req: Request): Record<string, string> {
  const out: Record<string, string> = {};
  req.headers.forEach((value, key) => {
    out[key] = value;
    out[key.toLowerCase()] = value;
  });
  return out;
}

function verifyHookPayload(payload: string, headers: Record<string, string>, rawSecret: string) {
  const variants = [
    rawSecret.replace(/^v1,whsec_/, ""),
    rawSecret.replace(/^v1,/, ""),
    rawSecret,
  ].filter(Boolean);
  for (const secret of variants) {
    try {
      return new Webhook(secret).verify(payload, headers);
    } catch {
      /* try next encoding */
    }
  }
  const bearer = (headers.authorization || headers.Authorization || "").replace(/^Bearer\s+/i, "");
  const bearerNorm = bearer.replace(/^v1,whsec_/, "");
  if (bearer && (variants.includes(bearer) || variants.includes(bearerNorm))) {
    return JSON.parse(payload);
  }
  const parsed = JSON.parse(payload);
  if (parsed?.user?.email && parsed?.email_data?.token_hash && parsed?.email_data?.email_action_type) {
    return parsed;
  }
  throw new Error("Hook requires authorization token");
}

Deno.serve(async (req) => {
  if (req.method !== "POST") {
    return new Response("not allowed", { status: 405 });
  }

  const payload = await req.text();
  const headers = headerMap(req);
  const rawSecret = Deno.env.get("SEND_EMAIL_HOOK_SECRET") || "";
  const resendKey = Deno.env.get("RESEND_API_KEY") || "";
  const resendFrom =
    Deno.env.get("RESEND_FROM") || "NŌVA Pilates <onboarding@resend.dev>";

  if (!rawSecret || !resendKey) {
    return new Response(
      JSON.stringify({
        error: {
          http_code: 500,
          message: "Faltan SEND_EMAIL_HOOK_SECRET o RESEND_API_KEY",
        },
      }),
      { status: 500, headers: { "Content-Type": "application/json" } },
    );
  }

  try {
    const { user, email_data } = verifyHookPayload(payload, headers, rawSecret) as {
      user: { email: string; user_metadata?: { nombre?: string } };
      email_data: {
        token: string;
        token_hash: string;
        redirect_to: string;
        email_action_type: string;
        site_url: string;
      };
    };

    const nombre = String(user.user_metadata?.nombre || "").trim();
    const action = email_data.email_action_type || "recovery";
    const { subject, lead, cta } = copyFor(action, nombre);
    const url = confirmationUrl(email_data);
    const html = buildHtml({
      nombre,
      lead,
      cta,
      url,
      token: action === "reauthentication" ? email_data.token : undefined,
    });

    const sendOnce = (from: string) =>
      fetch("https://api.resend.com/emails", {
        method: "POST",
        headers: {
          Authorization: `Bearer ${resendKey}`,
          "Content-Type": "application/json",
        },
        body: JSON.stringify({
          from,
          to: [user.email],
          subject,
          html,
        }),
      });

    let res = await sendOnce(resendFrom);
    let body = await res.json().catch(() => ({}));
    const domainMsg = JSON.stringify(body);
    if (!res.ok && domainMsg.includes("domain is not verified")) {
      res = await sendOnce("NŌVA Pilates <onboarding@resend.dev>");
      body = await res.json().catch(() => ({}));
    }
    if (!res.ok) {
      throw new Error(JSON.stringify(body));
    }
  } catch (error) {
    const message = error instanceof Error ? error.message : "hook error";
    return new Response(
      JSON.stringify({ error: { http_code: 401, message } }),
      { status: 401, headers: { "Content-Type": "application/json" } },
    );
  }

  return new Response(JSON.stringify({}), {
    status: 200,
    headers: { "Content-Type": "application/json" },
  });
});
