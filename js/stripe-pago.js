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
    const msg = data?.error || error?.message || 'No se pudo abrir el pago con tarjeta.';
    if (typeof showToast === 'function') showToast(msg, 'error');
    else alert(msg);
    return;
  }
  location.href = data.url;
}

window.novaPagarMembresia = novaPagarMembresia;
