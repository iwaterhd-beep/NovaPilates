async function novaStripeErrorMessage(error, data) {
  if (data?.error) return data.error;
  try {
    const ctx = error?.context;
    if (ctx && typeof ctx.json === 'function') {
      const body = await ctx.json();
      if (body?.error) return body.error;
    }
  } catch (_) {}
  const msg = String(error?.message || '');
  if (/non-2xx|Failed to send|FunctionsHttpError/i.test(msg)) {
    return 'No se pudo abrir el pago con tarjeta.';
  }
  return msg || 'No se pudo abrir el pago con tarjeta.';
}

async function novaPagarMembresia(opts) {
  const session = await getSession();
  if (!session) {
    const next = location.pathname + location.search;
    try { sessionStorage.setItem('nova-stripe-next', next); } catch (_) {}
    location.href = '/login.html?next=' + encodeURIComponent(next);
    return;
  }
  const { data, error } = await novaSupabase.functions.invoke('stripe-checkout', {
    body: {
      tipo_bono_id: opts?.tipoBonoId || null,
      nombre: opts?.nombre || null
    }
  });
  if (error || !data?.url) {
    const msg = await novaStripeErrorMessage(error, data);
    if (typeof showToast === 'function') showToast(msg, 'error');
    else alert(msg);
    return;
  }
  location.href = data.url;
}

window.novaPagarMembresia = novaPagarMembresia;
