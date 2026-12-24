// NŌVA PILATES STUDIO - cliente Supabase
// Seguridad: solo la clave pública "anon" / JWT anon. Nunca uses service_role en el navegador.
const SUPABASE_URL = 'https://atdhljdogjhsoyraekwz.supabase.co';
const SUPABASE_ANON_KEY = 'sb_publishable_9LhLb5rNaX7hyPRASDU8Rg_nmAGe7XD';
const novaSupabase = supabase.createClient(SUPABASE_URL, SUPABASE_ANON_KEY, {
  auth: {
    persistSession: true,
    autoRefreshToken: true,
    detectSessionInUrl: true,
    storage: window.localStorage
  }
});

function novaIsLocalDemo() {
  const host = location.hostname;
  return (host === 'localhost' || host === '127.0.0.1') &&
    new URLSearchParams(location.search).get('demo') === '1';
}

function novaDemoProfile() {
  return {
    id: '00000000-0000-0000-0000-000000000001',
    nombre: 'Marta',
    apellidos: 'López',
    email: 'marta.lopez@email.com',
    telefono: '+34 600 123 456',
    fecha_nacimiento: '1994-04-12',
    direccion: 'Calle Ejemplo 8',
    ciudad: 'Dos Hermanas',
    cp: '41703',
    dni: '12345678A',
    telefono_emergencia: '+34 600 000 000',
    rol: 'cliente',
    activo: true,
    created_at: '2026-09-01T10:00:00',
    updated_at: '2026-12-01T10:00:00'
  };
}

function novaDemoBonos() {
  return [
    {
      id: 'demo-bono',
      sesiones_totales: 8,
      sesiones_usadas: 3,
      fecha_inicio: '2026-11-15',
      fecha_fin: '2026-12-31',
      activo: true,
      tipo_bono: { nombre: 'Essential', ilimitado: false }
    },
    {
      id: 'demo-bono-old',
      sesiones_totales: 8,
      sesiones_usadas: 8,
      fecha_inicio: '2026-10-01',
      fecha_fin: '2026-10-31',
      activo: false,
      tipo_bono: { nombre: 'Bono Diario', ilimitado: false }
    }
  ];
}

function novaDemoAt(daysFromToday, hour, minute) {
  const d = new Date();
  d.setDate(d.getDate() + daysFromToday);
  d.setHours(hour, minute || 0, 0, 0);
  return d.toISOString();
}

function novaDemoClases() {
  const mk = (id, titulo, disc, sala, days, hour, minute) => ({
    id,
    titulo,
    fecha_hora: novaDemoAt(days, hour, minute),
    duracion_min: 55,
    aforo_max: 8,
    disciplina: { nombre: disc, color_hex: '#4D403A' },
    sala: { nombre: sala }
  });
  return [
    mk('demo-c1', 'Reformer amanecer', 'Reformer', 'Sala 1', 0, 8, 0),
    mk('demo-c2', 'Essential en esterilla', 'Suelo', 'Sala 2', 0, 10, 0),
    mk('demo-c3', 'Reformer atardecer', 'Reformer', 'Sala 1', 0, 18, 30),
    mk('demo-c4', 'Sculpt suave', 'Sculpt', 'Sala 2', 1, 9, 0),
    mk('demo-c5', 'Reformer flow', 'Reformer', 'Sala 1', 1, 19, 0),
    mk('demo-c6', 'Mat consciente', 'Suelo', 'Sala 2', 2, 8, 30),
    mk('demo-c7', 'Reformer prime', 'Reformer', 'Sala 1', 3, 18, 0)
  ];
}

function novaDemoReservas() {
  const clases = novaDemoClases();
  const next = clases.find((c) => new Date(c.fecha_hora) > new Date()) || clases[0];
  const past = {
    id: 'demo-past',
    titulo: 'Reformer flow',
    fecha_hora: novaDemoAt(-4, 18, 0),
    duracion_min: 55,
    disciplina: { nombre: 'Reformer' },
    sala: { nombre: 'Sala 1' },
    instructora: { nombre: 'Lucía' }
  };
  return [
    {
      id: 'demo-res-1',
      estado: 'confirmada',
      lista_espera: false,
      posicion_espera: null,
      fecha_reserva: novaDemoAt(-1, 12, 0),
      clase_id: next.id,
      clase: next
    },
    {
      id: 'demo-res-2',
      estado: 'asistida',
      lista_espera: false,
      posicion_espera: null,
      fecha_reserva: novaDemoAt(-5, 10, 0),
      clase_id: 'demo-past',
      clase: past
    }
  ];
}

function novaDemoNotifs() {
  const pid = novaDemoProfile().id;
  return [
    {
      id: 'demo-n1',
      titulo: 'Tu plaza está confirmada',
      mensaje: 'Reformer atardecer · hoy 18:30. Llega 5 minutos antes para cambiarte con calma.',
      leida: false,
      created_at: novaDemoAt(0, 9, 12),
      tipo: 'recordatorio',
      perfil_id: pid
    },
    {
      id: 'demo-n2',
      titulo: 'Horario de Navidad',
      mensaje: 'Consulta en el portal las clases de estas fechas. El estudio vuelve a pleno ritmo después de Reyes.',
      leida: true,
      created_at: novaDemoAt(-2, 11, 0),
      tipo: 'aviso',
      perfil_id: null
    }
  ];
}

function novaKeepDemoLinks() {
  if (!novaIsLocalDemo()) return;
  document.querySelectorAll('a[href]').forEach((a) => {
    const href = a.getAttribute('href') || '';
    if (!href || href.startsWith('http') || href.startsWith('mailto:') || href.startsWith('#') || href.includes('demo=1')) return;
    if (!/(dashboard_cliente|calendario|mis-clases|bono|tienda-cliente|notificaciones|perfil)\.html/.test(href)) return;
    a.setAttribute('href', href.includes('?') ? `${href}&demo=1` : `${href}?demo=1`);
  });
}

if (typeof document !== 'undefined') {
  if (document.readyState === 'loading') {
    document.addEventListener('DOMContentLoaded', novaKeepDemoLinks);
  } else {
    novaKeepDemoLinks();
  }
}

function goLogin() {
  window.location.replace('/login.html');
}

function mapSupabaseError(err) {
  if (typeof friendlyError === 'function') return friendlyError(err);
  return (err && err.message) || 'Ha ocurrido un error. Inténtalo de nuevo.';
}

async function getSession() {
  if (novaIsLocalDemo()) {
    const p = novaDemoProfile();
    return { user: { id: p.id, email: p.email } };
  }
  const { data: { session } } = await novaSupabase.auth.getSession();
  return session;
}

async function getCurrentUser() {
  if (novaIsLocalDemo()) {
    const p = novaDemoProfile();
    return { id: p.id, email: p.email };
  }
  const { data: { user }, error } = await novaSupabase.auth.getUser();
  if (error || !user) return null;
  return user;
}

async function getUserProfile(userId) {
  if (novaIsLocalDemo()) return novaDemoProfile();
  const { data, error } = await novaSupabase
    .from('perfiles')
    .select('*')
    .eq('id', userId)
    .single();
  if (error) throw error;
  return data;
}

async function requireAuth(rolesPermitidos = null) {
  const user = await getCurrentUser();
  if (!user) {
    goLogin();
    return null;
  }

  const profile = await getUserProfile(user.id);
  if (profile?.activo === false) {
    await novaSupabase.auth.signOut();
    window.location.replace('/login.html?cuenta=inactiva');
    return null;
  }

  if (!rolesPermitidos) return user;

  const roles = Array.isArray(rolesPermitidos) ? rolesPermitidos : [rolesPermitidos];
  if (!roles.includes(profile?.rol)) {
    goLogin();
    return null;
  }
  return profile;
}

async function signOut() {
  if (novaIsLocalDemo()) {
    window.location.replace('/login.html');
    return;
  }
  await novaSupabase.auth.signOut();
  goLogin();
}

async function getBonoActivo(perfilId) {
  if (novaIsLocalDemo()) return novaDemoBonos().find((b) => b.activo) || null;
  const hoy = new Date().toISOString().split('T')[0];
  const { data, error } = await novaSupabase
    .from('bonos_activos')
    .select('id, sesiones_totales, sesiones_usadas, fecha_inicio, fecha_fin, activo, tipo_bono:tipo_bono_id(nombre, ilimitado)')
    .eq('perfil_id', perfilId)
    .eq('activo', true)
    .gte('fecha_fin', hoy)
    .lte('fecha_inicio', hoy)
    .order('fecha_fin', { ascending: true });

  if (error) throw error;
  const rows = data || [];
  const membresia = rows.find((b) => !/diario/i.test(b.tipo_bono?.nombre || '') && Number(b.sesiones_totales) !== 1);
  return membresia || rows[0] || null;
}

async function getBonosVigentes(perfilId) {
  if (novaIsLocalDemo()) return (novaDemoBonos() || []).filter((b) => b.activo);
  const hoy = new Date().toISOString().split('T')[0];
  const { data, error } = await novaSupabase
    .from('bonos_activos')
    .select('id, sesiones_totales, sesiones_usadas, fecha_inicio, fecha_fin, activo, tipo_bono:tipo_bono_id(nombre, ilimitado)')
    .eq('perfil_id', perfilId)
    .eq('activo', true)
    .gte('fecha_fin', hoy)
    .lte('fecha_inicio', hoy)
    .order('fecha_fin', { ascending: true });
  if (error) throw error;
  return data || [];
}

async function crearReservaSegura(claseId) {
  const { data, error } = await novaSupabase.rpc('crear_reserva_segura', { p_clase_id: claseId });
  if (error) throw error;
  return data;
}

async function cancelarReservaSegura(reservaId) {
  const { data, error } = await novaSupabase.rpc('cancelar_reserva_segura', { p_reserva_id: reservaId });
  if (error) throw error;
  return data;
}

async function getReservasUsuario(perfilId) {
  const { data, error } = await novaSupabase
    .from('reservas')
    .select('id, estado, fecha_reserva, fecha_cancelacion, clase_id')
    .eq('perfil_id', perfilId)
    .order('fecha_reserva', { ascending: false });

  if (error) throw error;
  return data ?? [];
}
